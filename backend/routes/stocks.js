const express = require('express');
const crypto = require('crypto');
const { recalculerQuantite, historiqueStockCoherent, messageInventaire } = require('../services/stock_inventaire');
const { getAdminClient } = require('../services/supabase');
const { getCompanyIdForUser } = require('../services/company_scope');
const { requirePermission, requireAdmin } = require('../middleware/auth');
const { lireToutesPages } = require('../services/pagination');

const router = express.Router();

function extractMissingColumn(error) {
  const message = (error?.message || '').toString();
  const match = message.match(/Could not find the '([^']+)' column/i);
  return match?.[1] || '';
}

const STOCK_COLUMN_ALIASES = {
  company_id: 'companyId',
  quantite_actuelle: 'quantiteActuelle',
  seuil_alerte: 'seuilAlerte',
  prix_unitaire: 'prixUnitaire',
  date_creation_stock: 'dateCreationStock',
  date_expiration: 'dateExpiration',
  mouvements: 'mouvement',
  updated_at: 'updatedAt',
  created_at: 'createdAt',
};

function getUserName(req) {
  const prenom = (req.user?.prenom || '').toString().trim();
  const nom = (req.user?.nom || '').toString().trim();
  if (prenom || nom) {
    return {
      quiNom: nom || prenom,
      quiPrenom: prenom || nom,
    };
  }

  const full = (req.user?.nomComplet || req.user?.fullName || '').toString().trim();
  if (full) {
    const parts = full.split(/\s+/).filter(Boolean);
    if (parts.length === 1) return { quiNom: parts[0], quiPrenom: parts[0] };
    return { quiNom: parts.slice(1).join(' '), quiPrenom: parts[0] };
  }
  const email = (req.user?.email || '').toString();
  const local = email.includes('@') ? email.split('@')[0] : email;
  return { quiNom: local || 'Utilisateur', quiPrenom: local || 'Utilisateur' };
}

function getActorLabel(req) {
  const prenom = (req.user?.prenom || '').toString().trim();
  const nom = (req.user?.nom || '').toString().trim();
  const full = `${prenom} ${nom}`.trim();
  if (full) return full;
  return req.user?.email || req.user?.nomComplet || req.user?.nom || 'Utilisateur';
}

async function insertStockCompat(client, payload) {
  let candidate = { ...payload };
  let lastMissingColumn = '';

  for (let i = 0; i < 20; i += 1) {
    const result = await client.from('stocks').insert(candidate).select('*').single();
    if (!result.error) return result;

    const missingColumn = extractMissingColumn(result.error);
    if (!missingColumn) return result;
    lastMissingColumn = missingColumn;

    const alias = STOCK_COLUMN_ALIASES[missingColumn];
    if (alias && Object.prototype.hasOwnProperty.call(candidate, missingColumn) && !Object.prototype.hasOwnProperty.call(candidate, alias)) {
      candidate[alias] = candidate[missingColumn];
    }

    if (!Object.prototype.hasOwnProperty.call(candidate, missingColumn)) {
      return result;
    }

    delete candidate[missingColumn];
  }

  return {
    data: null,
    error: { message: `Creation stock impossible: schema incompatible apres tentatives de fallback (derniere colonne: ${lastMissingColumn || 'inconnue'})` },
  };
}

function parseNumberInput(value) {
  if (typeof value === 'number') return value;
  const normalized = (value ?? '').toString().trim().replace(',', '.');
  return Number(normalized);
}

function toArray(value) {
  if (Array.isArray(value)) return value;
  if (typeof value === 'string') {
    try {
      const parsed = JSON.parse(value);
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }
  return [];
}

function readStockMouvements(row) {
  return toArray(row?.mouvements ?? row?.mouvement ?? row?.movements ?? []);
}

function mapStockRow(row) {
  const quantiteActuelle = Number(row.quantite_actuelle ?? row.quantiteActuelle ?? 0);
  const seuilAlerte = Number(row.seuil_alerte ?? row.seuilAlerte ?? 0);
  return {
    _id: row.id,
    nom: row.nom,
    categorie: row.categorie,
    unite: row.unite,
    quantiteActuelle,
    seuilAlerte,
    prixUnitaire: Number(row.prix_unitaire ?? row.prixUnitaire ?? 0),
    fournisseur: row.fournisseur || '',
    emplacement: row.emplacement || '',
    dateExpiration: row.date_expiration || row.dateExpiration || null,
    dateCreationStock: row.date_creation_stock || row.dateCreationStock || null,
    notes: row.notes || '',
    enAlerte: quantiteActuelle <= seuilAlerte,
    mouvements: readStockMouvements(row).filter((m) => m?.historiqueMasque !== true),
    createdAt: row.created_at || row.createdAt || null,
    updatedAt: row.updated_at || row.updatedAt || null,
  };
}

function erreurLectureStocks(res, error) {
  if ((error.message || '').includes('est_archive')) {
    return res.status(503).json({ message: 'Exécutez le script SQL add_archivage_stocks_et_correction_aliment.sql dans Supabase.' });
  }
  return res.status(500).json({ message: error.message });
}

router.get('/', requirePermission('stocks.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const result = await lireToutesPages(() => client
      .from('stocks')
      .select('*')
      .eq('company_id', companyId)
      .eq('est_archive', false));

    if (result.error) return erreurLectureStocks(res, result.error);
    const rows = result.data.sort((a, b) => String(a.categorie || '').localeCompare(String(b.categorie || ''))
      || String(a.nom || '').localeCompare(String(b.nom || '')));
    return res.json(rows.map(mapStockRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/categorie/:categorie', requirePermission('stocks.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const result = await lireToutesPages(() => client
      .from('stocks')
      .select('*')
      .eq('company_id', companyId)
      .eq('est_archive', false)
      .eq('categorie', req.params.categorie));

    if (result.error) return erreurLectureStocks(res, result.error);
    return res.json(result.data.sort((a, b) => String(a.nom || '').localeCompare(String(b.nom || ''))).map(mapStockRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/alertes', requirePermission('stocks.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const result = await lireToutesPages(() => client.from('stocks').select('*').eq('company_id', companyId).eq('est_archive', false));
    if (result.error) return erreurLectureStocks(res, result.error);

    const rows = (result.data || []).filter((s) => Number(s.quantite_actuelle || 0) <= Number(s.seuil_alerte || 0));
    return res.json(rows.map(mapStockRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/archives', requirePermission('stocks.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const result = await lireToutesPages(() => client.from('stocks').select('*').eq('company_id', companyId)
      .eq('est_archive', true));
    if (result.error) return erreurLectureStocks(res, result.error);
    return res.json(result.data.sort((a, b) => String(a.nom || '').localeCompare(String(b.nom || ''))).map(mapStockRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/planifies', requirePermission('stocks.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const result = await lireToutesPages(() => client.from('mouvements_stock_planifies').select('*')
      .eq('company_id', companyId).in('statut', ['planifie', 'erreur']));
    if (result.error) {
      if ((result.error.message || '').includes('mouvements_stock_planifies')) {
        return res.status(503).json({ message: 'Exécutez add_mouvements_stock_planifies.sql dans Supabase.' });
      }
      return res.status(500).json({ message: result.error.message });
    }
    return res.json(result.data.sort((a, b) => new Date(a.date_prevue) - new Date(b.date_prevue)));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.put('/planifies/:planifieId/:action', requirePermission('stocks.mouvement.create'), async (req, res) => {
  try {
    const action = req.params.action;
    if (!['annuler', 'reessayer'].includes(action)) return res.status(400).json({ message: 'Action invalide' });
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const result = await client.from('mouvements_stock_planifies')
      .update({ statut: action === 'annuler' ? 'annule' : 'planifie', erreur: null, updated_at: new Date().toISOString() })
      .eq('company_id', companyId).eq('id', req.params.planifieId)
      .in('statut', action === 'annuler' ? ['planifie', 'erreur'] : ['erreur'])
      .select('*').maybeSingle();
    if (result.error) return res.status(500).json({ message: result.error.message });
    if (!result.data) return res.status(409).json({ message: 'Ce mouvement a changé. Actualisez puis réessayez.' });
    return res.json(result.data);
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/:id', requirePermission('stocks.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const result = await client
      .from('stocks')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();

    if (result.error) return res.status(500).json({ message: result.error.message });
    if (!result.data) return res.status(404).json({ message: 'Stock non trouvé' });

    return res.json(mapStockRow(result.data));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.post('/', requirePermission('stocks.create'), async (req, res) => {
  try {
    if (!req.body.date) {
      return res.status(400).json({ message: 'La date est obligatoire' });
    }

    const dateCreation = new Date(req.body.date);
    if (Number.isNaN(dateCreation.getTime())) {
      return res.status(400).json({ message: 'Date invalide' });
    }
    if (dateCreation.getTime() > Date.now()) {
      return res.status(400).json({ message: 'La date de création du stock ne peut pas être future. Planifiez plutôt une entrée.' });
    }

    const quantiteInitiale = parseNumberInput(req.body.quantiteActuelle || 0);
    const seuilAlerte = parseNumberInput(req.body.seuilAlerte || 0);
    const prixUnitaire = parseNumberInput(req.body.prixUnitaire || 0);

    if (Number.isNaN(quantiteInitiale) || quantiteInitiale < 0) return res.status(400).json({ message: 'Quantité initiale invalide' });
    if (Number.isNaN(seuilAlerte) || seuilAlerte < 0) return res.status(400).json({ message: "Seuil d'alerte invalide" });
    if (Number.isNaN(prixUnitaire) || prixUnitaire < 0) return res.status(400).json({ message: 'Prix unitaire invalide' });

    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const auteur = getActorLabel(req);

    const mouvementCreation = {
      _id: crypto.randomUUID(),
      date: dateCreation.toISOString(),
      type: 'creation',
      quantite: quantiteInitiale,
      utilisateur: auteur,
      motif: 'Création du stock',
      fournisseur: req.body.fournisseur || '',
      coutUnitaire: prixUnitaire,
    };

    const payload = {
      company_id: companyId,
      nom: req.body.nom,
      categorie: req.body.categorie,
      unite: req.body.unite,
      quantite_actuelle: quantiteInitiale,
      seuil_alerte: seuilAlerte,
      prix_unitaire: prixUnitaire,
      date_creation_stock: dateCreation.toISOString(),
      fournisseur: req.body.fournisseur || '',
      emplacement: req.body.emplacement || '',
      date_expiration: req.body.dateExpiration || null,
      notes: req.body.notes || '',
      mouvements: [mouvementCreation],
      updated_at: new Date().toISOString(),
    };

    const created = await insertStockCompat(client, payload);
    if (created.error) return res.status(400).json({ message: created.error.message });

    return res.status(201).json(mapStockRow(created.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.post('/:id/mouvement', requirePermission('stocks.mouvement.create'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const stockRes = await client
      .from('stocks')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();

    if (stockRes.error) return res.status(400).json({ message: stockRes.error.message });
    if (!stockRes.data) return res.status(404).json({ message: 'Stock non trouvé' });
    if (stockRes.data.est_archive) return res.status(409).json({ message: 'Rétablissez le stock archivé avant de saisir un mouvement.' });

    if (!req.body.date) return res.status(400).json({ message: 'La date est obligatoire' });
    const dateMouvement = new Date(req.body.date);
    if (Number.isNaN(dateMouvement.getTime())) return res.status(400).json({ message: 'Date invalide' });

    const quantite = parseNumberInput(req.body.quantite);
    if (!Number.isFinite(quantite) || quantite < 0) return res.status(400).json({ message: 'Quantité invalide' });

    const mouvements = [...readStockMouvements(stockRes.data)];
    const type = req.body.type;
    if (!['entree', 'sortie', 'ajustement'].includes(type)) {
      return res.status(400).json({ message: 'Type de mouvement invalide' });
    }
    if (type !== 'ajustement' && !historiqueStockCoherent(stockRes.data, mouvements)) {
      return res.status(409).json({ message: messageInventaire });
    }

    const auteur = getActorLabel(req);
    const coutUnitaireSaisi = req.body.coutUnitaire ?? req.body.prixUnitaire;
    const coutUnitaire = parseNumberInput(coutUnitaireSaisi);

    const mouvement = {
      _id: crypto.randomUUID(),
      date: type === 'ajustement' ? new Date().toISOString() : dateMouvement.toISOString(),
      type,
      quantite,
      utilisateur: auteur,
      bandeId: req.body.bandeId || null,
      motif: req.body.motif || '',
      fournisseur: req.body.fournisseur || '',
      coutUnitaire: Number.isNaN(coutUnitaire) ? Number(stockRes.data.prix_unitaire || 0) : coutUnitaire,
    };

    const updates = {};
    if ((type === 'entree' || type === 'ajustement') && !Number.isNaN(coutUnitaire) && coutUnitaire > 0) {
      updates.prix_unitaire = coutUnitaire;
    }

    const unitPrice = Number(updates.prix_unitaire ?? stockRes.data.prix_unitaire ?? 0);
    const movementAmount = quantite * unitPrice;

    let finance = null;
    if (type === 'entree' && movementAmount > 0) {
      const userName = getUserName(req);
      finance = {
        nature: 'sortie',
        source: 'stock_entree',
        qui_nom: userName.quiNom,
        qui_prenom: userName.quiPrenom,
        categorie: stockRes.data.categorie || 'stock',
        type: stockRes.data.nom || 'Stock',
        montant: movementAmount,
        date_mouvement: dateMouvement.toISOString(),
        commentaire: `Approvisionnement stock - ${stockRes.data.nom || 'Stock'}`,
        reference_type: 'Stock',
        reference_id: req.params.id,
        externe_cle: `stock:${req.params.id}:mouvement:${mouvement._id}`,
      };
    }

    if (type !== 'ajustement' && dateMouvement.getTime() > Date.now()) {
      const planned = await client.rpc('planifier_mouvement_stock', {
        p_company_id: companyId, p_stock_id: req.params.id, p_date_prevue: dateMouvement.toISOString(),
        p_mouvement: mouvement, p_prix_unitaire: updates.prix_unitaire ?? null, p_finance: finance,
      });
      if (planned.error?.code === 'PGRST202') {
        return res.status(503).json({ message: 'Exécutez add_mouvements_stock_planifies.sql dans Supabase.' });
      }
      if (planned.error?.code === '40001') return res.status(409).json({ message: planned.error.message });
      if (planned.error) return res.status(500).json({ message: planned.error.message });
      return res.json({ ...mapStockRow(stockRes.data), mouvementPlanifie: true });
    }

    mouvements.push(mouvement);
    const quantiteActuelle = type === 'ajustement' ? quantite : recalculerQuantite(mouvements);
    if (!Number.isFinite(quantiteActuelle) || quantiteActuelle < 0) {
      return res.status(400).json({ message: 'Mouvement invalide: le stock deviendrait négatif' });
    }

    const saved = await client.rpc('enregistrer_mouvement_stock_atomique', {
      p_company_id: companyId,
      p_stock_id: req.params.id,
      p_mouvements_avant: stockRes.data.mouvements,
      p_quantite_avant: stockRes.data.quantite_actuelle,
      p_prix_avant: stockRes.data.prix_unitaire,
      p_mouvements_apres: mouvements,
      p_quantite_apres: quantiteActuelle,
      p_prix_apres: unitPrice,
      p_finance: finance,
    });
    if (saved.error?.code === 'PGRST202') {
      return res.status(503).json({ message: 'Le script SQL add_mouvements_atomiques.sql doit être exécuté avant de saisir un mouvement.' });
    }
    if (saved.error?.code === '40001') return res.status(409).json({ message: saved.error.message });
    if (saved.error) return res.status(500).json({ message: saved.error.message });
    return res.json(mapStockRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.delete('/:id/mouvements/:mouvementId', requireAdmin, async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const stockRes = await client
      .from('stocks')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();

    if (stockRes.error) return res.status(400).json({ message: stockRes.error.message });
    if (!stockRes.data) return res.status(404).json({ message: 'Stock non trouvé' });

    const mouvements = readStockMouvements(stockRes.data);
    if (stockRes.data.est_archive) return res.status(409).json({ message: 'Rétablissez le stock archivé avant de modifier ses mouvements.' });
    if (!historiqueStockCoherent(stockRes.data, mouvements)) {
      return res.status(409).json({ message: messageInventaire });
    }
    const mouvement = mouvements.find((m) => String(m._id) === String(req.params.mouvementId));
    if (!mouvement) return res.status(404).json({ message: 'Mouvement non trouvé' });
    if (mouvement.suiviId || mouvement.bandeId || mouvement.bande_id
        || (mouvement.type === 'entree' && Number(mouvement.quantite) > 0 && Number(mouvement.coutUnitaire) > 0)) {
      return res.status(409).json({ message: 'Ce mouvement est lié à une bande ou à la trésorerie et ne peut pas être supprimé directement.' });
    }

    const mouvementsRestants = mouvements.filter((m) => String(m._id) !== String(req.params.mouvementId));
    const nouvelleQuantite = recalculerQuantite(mouvementsRestants);
    if (nouvelleQuantite < 0) {
      return res.status(400).json({ message: 'Suppression impossible: le stock deviendrait négatif' });
    }

    const saved = await client.rpc('enregistrer_mouvement_stock_atomique', {
      p_company_id: companyId, p_stock_id: req.params.id,
      p_mouvements_avant: stockRes.data.mouvements, p_quantite_avant: stockRes.data.quantite_actuelle,
      p_prix_avant: stockRes.data.prix_unitaire, p_mouvements_apres: mouvementsRestants,
      p_quantite_apres: nouvelleQuantite, p_prix_apres: stockRes.data.prix_unitaire, p_finance: null,
    });
    if (saved.error?.code === 'PGRST202') return res.status(503).json({ message: 'Exécutez add_mouvements_atomiques.sql dans Supabase.' });
    if (saved.error?.code === '40001') return res.status(409).json({ message: saved.error.message });
    if (saved.error) return res.status(500).json({ message: saved.error.message });
    return res.json(mapStockRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.delete('/:id/mouvements', requireAdmin, async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const saved = await client.rpc('masquer_historique_stock', { p_company_id: companyId, p_stock_id: req.params.id });
    if (saved.error?.code === 'PGRST202') {
      return res.status(503).json({ message: 'Le script SQL add_masquage_historiques.sql doit être exécuté avant de masquer l’historique.' });
    }
    if (saved.error?.code === 'P0002') return res.status(404).json({ message: saved.error.message });
    if (saved.error) return res.status(500).json({ message: saved.error.message });
    return res.json(mapStockRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.get('/:id/mouvements', requirePermission('stocks.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const stockRes = await client
      .from('stocks')
      .select('id,nom,unite,mouvements')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();

    if (stockRes.error) return res.status(500).json({ message: stockRes.error.message });
    if (!stockRes.data) return res.status(404).json({ message: 'Stock non trouvé' });

    const mouvements = readStockMouvements(stockRes.data)
      .filter((m) => m?.historiqueMasque !== true)
      .sort((a, b) => new Date(b.date) - new Date(a.date));

    return res.json({
      stockId: stockRes.data.id,
      nom: stockRes.data.nom,
      unite: stockRes.data.unite,
      mouvements,
    });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.put('/:id', requirePermission('stocks.update'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const updates = { updated_at: new Date().toISOString() };

    if (req.body.nom !== undefined) updates.nom = req.body.nom;
    if (req.body.categorie !== undefined) updates.categorie = req.body.categorie;
    if (req.body.unite !== undefined) updates.unite = req.body.unite;
    if (req.body.quantiteActuelle !== undefined) {
      return res.status(400).json({ message: 'Utilisez un ajustement d’inventaire pour modifier la quantité.' });
    }
    if (req.body.seuilAlerte !== undefined) updates.seuil_alerte = Number(req.body.seuilAlerte || 0);
    if (req.body.prixUnitaire !== undefined) updates.prix_unitaire = Number(req.body.prixUnitaire || 0);
    if (req.body.fournisseur !== undefined) updates.fournisseur = req.body.fournisseur;
    if (req.body.emplacement !== undefined) updates.emplacement = req.body.emplacement;
    if (req.body.dateExpiration !== undefined) updates.date_expiration = req.body.dateExpiration;
    if (req.body.notes !== undefined) updates.notes = req.body.notes;

    const saved = await client
      .from('stocks')
      .update(updates)
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .eq('est_archive', false)
      .select('*')
      .maybeSingle();

    if (saved.error) return res.status(400).json({ message: saved.error.message });
    if (!saved.data) return res.status(404).json({ message: 'Stock non trouvé' });

    return res.json(mapStockRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

async function changerArchivage(req, res, archive) {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const saved = await client
      .from('stocks')
      .update({ est_archive: archive, updated_at: new Date().toISOString() })
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .select('id')
      .maybeSingle();

    if (saved.error?.message?.includes('est_archive')) {
      return res.status(503).json({ message: 'Exécutez le script SQL add_archivage_stocks_et_correction_aliment.sql dans Supabase.' });
    }
    if (saved.error) return res.status(500).json({ message: saved.error.message });
    if (!saved.data) return res.status(404).json({ message: 'Stock non trouvé' });

    return res.json({ message: archive ? 'Stock archivé' : 'Stock rétabli' });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
}

router.post('/:id/archiver', requirePermission('stocks.delete'), (req, res) => changerArchivage(req, res, true));
router.post('/:id/retablir', requirePermission('stocks.delete'), (req, res) => changerArchivage(req, res, false));
router.delete('/:id', requirePermission('stocks.delete'), (req, res) => changerArchivage(req, res, true));

module.exports = router;
