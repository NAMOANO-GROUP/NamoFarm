const express = require('express');
const crypto = require('crypto');
const { getAdminClient } = require('../services/supabase');
const { getCompanyIdForUser } = require('../services/company_scope');
const { requirePermission, requireAdmin } = require('../middleware/auth');

const router = express.Router();

const ADD_TYPES = new Set(['naissance', 'entree']);
const SUB_TYPES = new Set(['mortalite', 'vente', 'sortie']);
const ALL_TYPES = new Set(['naissance', 'entree', 'mortalite', 'vente', 'sortie', 'ajustement']);

function isMissingTableError(error) {
  const msg = (error?.message || '').toString().toLowerCase();
  return msg.includes('cheptel')
    && (msg.includes('does not exist') || msg.includes('could not find') || msg.includes('schema cache') || msg.includes('relation'));
}

function readMouvements(row) {
  return Array.isArray(row?.mouvements) ? row.mouvements : [];
}

function sortedByDate(mvts) {
  return [...mvts].sort((a, b) => new Date(a.date || 0).getTime() - new Date(b.date || 0).getTime());
}

function recomputeEffectif(mvts) {
  let e = 0;
  for (const m of sortedByDate(mvts)) {
    const q = Number(m.quantite || 0);
    if (m.type === 'ajustement') e = q;
    else if (ADD_TYPES.has(m.type)) e += q;
    else if (SUB_TYPES.has(m.type)) e -= q;
  }
  return e;
}

function computeStats(mvts) {
  let naissances = 0, entrees = 0, morts = 0, ventes = 0, sorties = 0, caVentes = 0, baseAjustements = 0;
  for (const m of mvts) {
    const q = Number(m.quantite || 0);
    switch (m.type) {
      case 'naissance': naissances += q; break;
      case 'entree': entrees += q; break;
      case 'mortalite': morts += q; break;
      case 'vente': ventes += q; caVentes += Number(m.montant || 0); break;
      case 'sortie': sorties += q; break;
      case 'ajustement': baseAjustements += q; break;
      default: break;
    }
  }
  const effectifActuel = recomputeEffectif(mvts);
  const denom = effectifActuel + morts + ventes + sorties;
  const tauxMortalite = denom > 0 ? Number(((morts / denom) * 100).toFixed(2)) : 0;
  return { naissances, entrees, morts, ventes, sorties, caVentes, baseAjustements, effectifActuel, tauxMortalite };
}

function mapMouvement(m) {
  return {
    _id: m._id,
    date: m.date,
    type: m.type,
    quantite: Number(m.quantite || 0),
    montant: Number(m.montant || 0),
    motif: m.motif || '',
    utilisateur: m.utilisateur || '',
  };
}

function mapCheptelRow(row) {
  const mvts = readMouvements(row);
  const stats = computeStats(mvts);
  return {
    _id: row.id,
    nom: row.nom || '',
    espece: row.espece || '',
    notes: row.notes || '',
    effectifActuel: stats.effectifActuel,
    naissances: stats.naissances,
    entrees: stats.entrees,
    morts: stats.morts,
    ventes: stats.ventes,
    sorties: stats.sorties,
    caVentes: stats.caVentes,
    tauxMortalite: stats.tauxMortalite,
    mouvements: sortedByDate(mvts).reverse().map(mapMouvement),
    createdAt: row.created_at || null,
    updatedAt: row.updated_at || null,
  };
}

function getActorLabel(req) {
  const prenom = (req.user?.prenom || '').toString().trim();
  const nom = (req.user?.nom || '').toString().trim();
  const full = `${prenom} ${nom}`.trim();
  return full || req.user?.email || 'Utilisateur';
}

function getUserName(req) {
  const prenom = (req.user?.prenom || '').toString().trim();
  const nom = (req.user?.nom || '').toString().trim();
  if (prenom || nom) return { quiNom: nom || prenom, quiPrenom: prenom || nom };
  const email = (req.user?.email || '').toString();
  const local = email.includes('@') ? email.split('@')[0] : email;
  return { quiNom: local || 'Utilisateur', quiPrenom: local || 'Utilisateur' };
}

router.get('/', requirePermission('cheptel.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const result = await client
      .from('cheptels')
      .select('*')
      .eq('company_id', companyId)
      .eq('est_archive', false)
      .order('nom', { ascending: true });
    if (result.error) {
      if ((result.error.message || '').includes('est_archive')) {
        return res.status(503).json({ message: 'Exécutez add_archives_elevage_et_prophylaxie_atomique.sql dans Supabase.' });
      }
      if (isMissingTableError(result.error)) return res.json([]);
      return res.status(500).json({ message: result.error.message });
    }
    return res.json((result.data || []).map(mapCheptelRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/archives', requirePermission('cheptel.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const result = await client.from('cheptels').select('*').eq('company_id', companyId)
      .eq('est_archive', true).order('nom', { ascending: true });
    if (result.error) {
      if ((result.error.message || '').includes('est_archive')) return res.status(503).json({ message: 'Exécutez add_archives_elevage_et_prophylaxie_atomique.sql dans Supabase.' });
      if (isMissingTableError(result.error)) return res.json([]);
      return res.status(500).json({ message: result.error.message });
    }
    return res.json((result.data || []).map(mapCheptelRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.post('/', requirePermission('cheptel.write'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const nom = (req.body.nom || '').toString().trim();
    if (!nom) return res.status(400).json({ message: 'Le nom du cheptel est obligatoire' });

    const effectifInitial = Number(req.body.effectifInitial || 0);
    const mouvements = [];
    if (effectifInitial > 0) {
      mouvements.push({
        _id: crypto.randomUUID(),
        date: new Date().toISOString(),
        type: 'ajustement',
        quantite: effectifInitial,
        motif: 'Effectif initial',
        utilisateur: getActorLabel(req),
      });
    }

    const payload = {
      company_id: companyId,
      nom,
      espece: (req.body.espece || '').toString().trim(),
      effectif_actuel: recomputeEffectif(mouvements),
      mouvements,
      notes: (req.body.notes || '').toString(),
      updated_at: new Date().toISOString(),
    };

    const saved = await client.from('cheptels').insert(payload).select('*').single();
    if (saved.error) {
      if (isMissingTableError(saved.error)) {
        return res.status(503).json({ message: "Table 'cheptels' absente. Exécutez la migration SQL add_cheptel_table.sql." });
      }
      return res.status(400).json({ message: saved.error.message });
    }
    return res.status(201).json(mapCheptelRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.put('/:id', requirePermission('cheptel.write'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const updates = { updated_at: new Date().toISOString() };
    if (req.body.nom !== undefined) updates.nom = (req.body.nom || '').toString().trim();
    if (req.body.espece !== undefined) updates.espece = (req.body.espece || '').toString().trim();
    if (req.body.notes !== undefined) updates.notes = (req.body.notes || '').toString();

    const saved = await client
      .from('cheptels')
      .update(updates)
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .eq('est_archive', false)
      .select('*')
      .maybeSingle();
    if (saved.error) return res.status(400).json({ message: saved.error.message });
    if (!saved.data) return res.status(404).json({ message: 'Cheptel non trouvé' });
    return res.json(mapCheptelRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

async function changerArchivageCheptel(req, res, archive) {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const current = await client.from('cheptels').select('*')
      .eq('company_id', companyId).eq('id', req.params.id).maybeSingle();
    if (current.error) return res.status(500).json({ message: current.error.message });
    if (!current.data) return res.status(404).json({ message: 'Cheptel non trouvé' });
    if (archive && (Number(current.data.effectif_actuel) !== 0 || recomputeEffectif(readMouvements(current.data)) !== 0)) {
      return res.status(409).json({ message: 'Impossible d’archiver un troupeau tant que son effectif n’est pas nul.' });
    }
    const saved = archive
      ? await client.rpc('archiver_cheptel_atomique', {
        p_company_id: companyId, p_cheptel_id: req.params.id, p_mouvements_avant: current.data.mouvements,
      })
      : await client.from('cheptels').update({ est_archive: false, updated_at: new Date().toISOString() })
        .eq('company_id', companyId).eq('id', req.params.id).select('*').maybeSingle();
    if (saved.error?.code === 'PGRST202' || saved.error?.message?.includes('est_archive')) {
      return res.status(503).json({ message: 'Exécutez add_archives_elevage_et_prophylaxie_atomique.sql dans Supabase.' });
    }
    if (saved.error?.code === '40001') return res.status(409).json({ message: saved.error.message });
    if (saved.error) return res.status(500).json({ message: saved.error.message });
    if (!saved.data) return res.status(404).json({ message: 'Cheptel non trouvé' });
    return res.json({ message: archive ? 'Troupeau archivé' : 'Troupeau rétabli' });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
}

router.post('/:id/archiver', requirePermission('cheptel.delete'), (req, res) => changerArchivageCheptel(req, res, true));
router.post('/:id/retablir', requirePermission('cheptel.delete'), (req, res) => changerArchivageCheptel(req, res, false));
router.delete('/:id', requirePermission('cheptel.delete'), (req, res) => changerArchivageCheptel(req, res, true));

router.post('/:id/mouvements', requirePermission('cheptel.write'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const type = (req.body.type || '').toString();
    if (!ALL_TYPES.has(type)) return res.status(400).json({ message: 'Type de mouvement invalide' });
    const quantite = Number(req.body.quantite || 0);
    if (!Number.isInteger(quantite) || quantite < 0) return res.status(400).json({ message: 'Quantité invalide' });

    const montantRaw = req.body.montant;
    const montant = Number(montantRaw ?? 0);
    if (montantRaw !== undefined && montantRaw !== null && montantRaw !== '' && (!Number.isFinite(montant) || montant < 0)) {
      return res.status(400).json({ message: 'Montant invalide' });
    }

    const current = await client
      .from('cheptels')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();
    if (current.error) return res.status(400).json({ message: current.error.message });
    if (!current.data) return res.status(404).json({ message: 'Cheptel non trouvé' });
    if (current.data.est_archive) return res.status(409).json({ message: 'Rétablissez le troupeau archivé avant de modifier ses mouvements.' });

    const mouvements = [...readMouvements(current.data)];
    const nouveauMvt = {
      _id: crypto.randomUUID(),
      date: req.body.date || new Date().toISOString(),
      type,
      quantite,
      montant,
      motif: (req.body.motif || '').toString(),
      utilisateur: getActorLabel(req),
    };
    mouvements.push(nouveauMvt);

    const effectif = recomputeEffectif(mouvements);
    if (effectif < 0) return res.status(400).json({ message: 'Mouvement invalide: l\'effectif deviendrait négatif' });

    let finance = null;
    if (montant > 0 && (type === 'vente' || type === 'entree')) {
      const { quiNom, quiPrenom } = getUserName(req);
      const isSale = type === 'vente';
      const nomCheptel = current.data.nom || 'Cheptel';
      finance = {
        nature: isSale ? 'entree' : 'sortie',
        source: isSale ? 'vente_cheptel' : 'achat_cheptel',
        qui_nom: quiNom,
        qui_prenom: quiPrenom,
        categorie: 'cheptel',
        type: nomCheptel,
        montant,
        date_mouvement: nouveauMvt.date,
        commentaire: `${isSale ? 'Vente' : 'Achat'} cheptel - ${nomCheptel} (${quantite})`,
        reference_type: 'Cheptel',
        reference_id: req.params.id,
        externe_cle: `cheptel:${req.params.id}:mvt:${nouveauMvt._id}`,
      };
    }

    const saved = await client.rpc('enregistrer_mouvement_cheptel_atomique', {
      p_company_id: companyId,
      p_cheptel_id: req.params.id,
      p_mouvements_avant: current.data.mouvements,
      p_effectif_avant: current.data.effectif_actuel,
      p_mouvements_apres: mouvements,
      p_effectif_apres: effectif,
      p_finance: finance,
    });
    if (saved.error?.code === 'PGRST202') {
      return res.status(503).json({ message: 'Le script SQL add_mouvements_atomiques.sql doit être exécuté avant de saisir un mouvement.' });
    }
    if (saved.error?.code === '40001') return res.status(409).json({ message: saved.error.message });
    if (saved.error) return res.status(500).json({ message: saved.error.message });
    return res.status(201).json(mapCheptelRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.delete('/:id/mouvements/:mvtId', requireAdmin, async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const current = await client
      .from('cheptels')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();
    if (current.error) return res.status(400).json({ message: current.error.message });
    if (!current.data) return res.status(404).json({ message: 'Cheptel non trouvé' });
    if (current.data.est_archive) return res.status(409).json({ message: 'Rétablissez le troupeau archivé avant de modifier ses mouvements.' });

    const ancien = readMouvements(current.data);
    const mouvement = ancien.find((m) => String(m._id) === String(req.params.mvtId));
    if (!mouvement) return res.status(404).json({ message: 'Mouvement non trouvé' });
    if (['vente', 'entree'].includes(mouvement.type) && Number(mouvement.montant) > 0) {
      return res.status(409).json({ message: 'Ce mouvement est lié à la trésorerie et ne peut pas être supprimé directement.' });
    }
    const mouvements = ancien.filter((m) => String(m._id) !== String(req.params.mvtId));
    const effectif = recomputeEffectif(mouvements);
    if (effectif < 0) return res.status(400).json({ message: 'Suppression impossible: l\'effectif deviendrait négatif' });

    const saved = await client.rpc('enregistrer_mouvement_cheptel_atomique', {
      p_company_id: companyId, p_cheptel_id: req.params.id,
      p_mouvements_avant: current.data.mouvements, p_effectif_avant: current.data.effectif_actuel,
      p_mouvements_apres: mouvements, p_effectif_apres: effectif, p_finance: null,
    });
    if (saved.error?.code === 'PGRST202') return res.status(503).json({ message: 'Exécutez add_mouvements_atomiques.sql dans Supabase.' });
    if (saved.error?.code === '40001') return res.status(409).json({ message: saved.error.message });
    if (saved.error) return res.status(500).json({ message: saved.error.message });
    return res.json(mapCheptelRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

module.exports = router;
