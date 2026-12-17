const express = require('express');
const { getAdminClient, logAudit } = require('../services/supabase');
const { getCompanyIdForUser } = require('../services/company_scope');
const { requirePermission } = require('../middleware/auth');
const { lireToutesPages } = require('../services/pagination');
const { chargerChiffresAffaires, avecChiffresAffaires } = require('../services/client_chiffre_affaires');

const router = express.Router();

function normalizeInternationalPhone(value) {
  const input = String(value || '').trim();
  if (!input) return '';

  const match = input.match(/^\+(\d{1,4})\s*(.*)$/);
  if (!match) return null;

  const countryCode = `+${match[1]}`;
  const localDigits = (match[2] || '').replace(/\D/g, '');
  if (localDigits.length < 6) return null;

  const grouped = localDigits.match(/.{1,2}/g) || [];
  return `${countryCode} ${grouped.join(' ')}`.trim();
}

function extractMissingColumn(error) {
  const message = (error?.message || '').toString();
  const match = message.match(/Could not find the '([^']+)' column/i);
  return match?.[1] || '';
}

function str(value) {
  return (value ?? '').toString().trim();
}

function pickFirstNonEmpty(...values) {
  for (const value of values) {
    const candidate = str(value);
    if (candidate) return candidate;
  }
  return '';
}

// The production `clients` table only guarantees base columns (nom, prenom, telephone,
// email, statut, notes...). Dedicated columns for adresse / type_client /
// commentaire_activite / entreprise may not exist. To avoid silently losing those
// fields (compat fallback strips unknown columns), we persist them inside the always-
// present `notes` column as a small JSON envelope, while ALSO writing the canonical
// columns for forward-compat once a migration adds them.
const CLIENT_EXT_MARKER = '_cx';

function encodeClientNotes(ext) {
  const notes = str(ext.notes);
  const adresse = str(ext.adresse);
  const typeClient = str(ext.typeClient);
  const commentaireActivite = str(ext.commentaireActivite);
  const entreprise = str(ext.entreprise);
  const hasExtended = adresse || commentaireActivite || entreprise
    || (typeClient && typeClient !== 'particulier');
  if (!hasExtended) return notes;
  return JSON.stringify({
    [CLIENT_EXT_MARKER]: 1,
    notes,
    adresse,
    typeClient: typeClient || 'particulier',
    commentaireActivite,
    entreprise,
  });
}

function decodeClientNotes(raw) {
  const empty = { notes: '', adresse: '', typeClient: '', commentaireActivite: '', entreprise: '' };
  const value = raw == null ? '' : String(raw);
  const trimmed = value.trim();
  if (!trimmed.startsWith('{')) return { ...empty, notes: value };
  try {
    const obj = JSON.parse(trimmed);
    if (obj && obj[CLIENT_EXT_MARKER] === 1) {
      return {
        notes: str(obj.notes),
        adresse: str(obj.adresse),
        typeClient: str(obj.typeClient),
        commentaireActivite: str(obj.commentaireActivite),
        entreprise: str(obj.entreprise),
      };
    }
  } catch (_) {
    // Not an envelope, treat as plain notes.
  }
  return { ...empty, notes: value };
}

async function insertClientCompat(client, payload) {
  let candidate = { ...payload };
  let lastMissingColumn = '';

  for (let i = 0; i < 15; i += 1) {
    const result = await client.from('clients').insert(candidate).select('*').single();
    if (!result.error) return result;

    const missingColumn = extractMissingColumn(result.error);
    if (!missingColumn) return result;
    lastMissingColumn = missingColumn;

    if (!Object.prototype.hasOwnProperty.call(candidate, missingColumn)) {
      return result;
    }

    delete candidate[missingColumn];
  }

  return {
    data: null,
    error: { message: `Creation client impossible: schema incompatible apres tentatives de fallback (derniere colonne: ${lastMissingColumn || 'inconnue'})` },
  };
}

async function updateClientCompat(client, companyId, clientId, updates) {
  let candidate = { ...updates };
  let lastMissingColumn = '';

  for (let i = 0; i < 15; i += 1) {
    const result = await client
      .from('clients')
      .update(candidate)
      .eq('company_id', companyId)
      .eq('id', clientId)
      .select('*')
      .single();

    if (!result.error) return result;

    const missingColumn = extractMissingColumn(result.error);
    if (!missingColumn) return result;
    lastMissingColumn = missingColumn;

    if (!Object.prototype.hasOwnProperty.call(candidate, missingColumn)) {
      return result;
    }

    delete candidate[missingColumn];
  }

  return {
    data: null,
    error: {
      message: `Modification client impossible: schema incompatible apres tentatives de fallback (derniere colonne: ${lastMissingColumn || 'inconnue'})`,
    },
  };
}

function mapClientRow(row) {
  const decoded = decodeClientNotes(row.notes);
  const adresse = pickFirstNonEmpty(
    row.adresse,
    row.address,
    row.adresse_complete,
    row.adresseComplete,
    row.adresse_client,
    row.adresseClient,
    row.address_client,
    row.addressClient,
    row.adresse_postale,
    row.adressePostale,
    row.localisation,
    decoded.adresse,
  );
  const commentaireActivite = pickFirstNonEmpty(
    row.commentaire_activite,
    row.commentaireActivite,
    row.commentaire,
    row.comment,
    row.activite_entreprise,
    row.activiteEntreprise,
    row.activite,
    row.activite_client,
    row.activiteClient,
    row.activity,
    row.activite_principale,
    row.activitePrincipale,
    row.secteur_activite,
    row.secteurActivite,
    row.categorie_activite,
    row.categorieActivite,
    row.activity_comment,
    row.company_activity,
    decoded.commentaireActivite,
  );
  const entreprise = pickFirstNonEmpty(
    row.entreprise,
    row.company,
    row.societe,
    row.societe_nom,
    decoded.entreprise,
  );

  return {
    _id: row.id,
    nom: row.nom,
    prenom: row.prenom || '',
    telephone: row.telephone || '',
    email: row.email || '',
    adresse,
    typeClient: row.type_client || row.typeClient || decoded.typeClient || 'particulier',
    commentaireActivite,
    entreprise,
    notes: decoded.notes,
    statut: row.statut || row.status || 'prospect',
    createdAt: row.created_at || row.createdAt,
    updatedAt: row.updated_at || row.updatedAt,
    dernierContactLe: row.dernier_contact_le || row.dernierContactLe,
    chiffreAffairesCumul: Number(row.chiffre_affaires_cumul || row.chiffreAffairesCumul || 0),
  };
}

function isFournisseurRow(row) {
  const statut = str(row?.statut || row?.status).toLowerCase();
  return statut === 'fournisseur';
}

async function safeAudit(client, payload) {
  try {
    await logAudit(client, payload);
  } catch (e) {
    console.warn('client audit log failed:', e?.message || e);
  }
}

function erreurClients(res, error) {
  if ((error.message || '').includes('est_archive')) {
    return res.status(503).json({ message: 'Exécutez add_archivage_clients.sql dans Supabase.' });
  }
  return res.status(500).json({ message: error.message });
}

router.get('/', requirePermission('clients.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const statut = (req.query.statut || '').toString().trim().toLowerCase();

    const { data, error } = await lireToutesPages(() => client.from('clients').select('*')
      .eq('company_id', companyId).eq('est_archive', false));
    if (error) return erreurClients(res, error);

    const q = (req.query.q || '').toString().trim().toLowerCase();
    let rows = (data || []).filter((row) => !isFournisseurRow(row));
    if (statut) {
      rows = rows.filter((row) => str(row.statut || row.status).toLowerCase() == statut);
    }
    if (q) {
      rows = rows.filter((row) => {
        const fields = [
          row.nom,
          row.prenom,
          row.telephone,
          row.entreprise,
          row.company,
          row.adresse,
          row.address,
          row.commentaire_activite,
          row.commentaireActivite,
          row.activite_entreprise,
          row.activiteEntreprise,
          row.activite,
          row.activity_comment,
          row.company_activity,
        ];
        return fields.some((v) => (v || '').toString().toLowerCase().includes(q));
      });
    }

    rows.sort((a, b) => str(a.nom).localeCompare(str(b.nom)));
    const ca = await chargerChiffresAffaires(client, companyId);
    return res.json(avecChiffresAffaires(rows, ca).map(mapClientRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/recherche', requirePermission('clients.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const { data, error } = await lireToutesPages(() => client.from('clients').select('*')
      .eq('company_id', companyId).eq('est_archive', false));

    if (error) return erreurClients(res, error);

    const q = (req.query.q || '').toString().trim().toLowerCase();
    const rows = (data || [])
      .filter((row) => !isFournisseurRow(row))
      .filter((row) => {
        const fields = [
          row.nom,
          row.prenom,
          row.telephone,
          row.entreprise,
          row.company,
          row.adresse,
          row.address,
          row.commentaire_activite,
          row.commentaireActivite,
          row.activite_entreprise,
          row.activiteEntreprise,
          row.activite,
          row.activity_comment,
          row.company_activity,
        ];
        return fields.some((v) => (v || '').toString().toLowerCase().includes(q));
      });

    rows.sort((a, b) => str(a.nom).localeCompare(str(b.nom)));
    const ca = await chargerChiffresAffaires(client, companyId);
    return res.json(avecChiffresAffaires(rows, ca).map(mapClientRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/archives', requirePermission('clients.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);
    const result = await lireToutesPages(() => client.from('clients').select('*')
      .eq('company_id', companyId).eq('est_archive', true));
    if (result.error) return erreurClients(res, result.error);
    const ca = await chargerChiffresAffaires(client, companyId);
    const rows = result.data.filter((row) => !isFournisseurRow(row));
    rows.sort((a, b) => str(a.nom).localeCompare(str(b.nom)));
    return res.json(avecChiffresAffaires(rows, ca).map(mapClientRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/:id', requirePermission('clients.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const { data, error } = await client
      .from('clients')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();

    if (error) return res.status(500).json({ message: error.message });
    if (!data) return res.status(404).json({ message: 'Client non trouvé' });
    if (isFournisseurRow(data)) return res.status(404).json({ message: 'Client non trouvé' });

    const ca = await chargerChiffresAffaires(client, companyId);
    return res.json(mapClientRow(avecChiffresAffaires([data], ca)[0]));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.post('/', requirePermission('clients.create'), async (req, res) => {
  try {
    const nom = str(req.body.nom);
    const prenom = str(req.body.prenom);
    const telephone = normalizeInternationalPhone(req.body.telephone || '');
    if (!nom || !prenom || !telephone) {
      return res.status(400).json({ message: 'Les champs obligatoires client sont: nom, prenom, telephone' });
    }

    const adresse = pickFirstNonEmpty(req.body.adresse, req.body.address);
    const rawTypeClient = (req.body.typeClient || req.body.type_client || '').toString().trim().toLowerCase();
    const typeClient = rawTypeClient === 'professionnel' ? 'pro' : (rawTypeClient || 'particulier');
    const commentaireActivite = pickFirstNonEmpty(
      req.body.commentaireActivite,
      req.body.commentaire_activite,
      req.body.activiteEntreprise,
      req.body.activite_entreprise,
      req.body.activite,
      req.body.activityComment,
      req.body.companyActivity,
    );
    const entreprise = pickFirstNonEmpty(req.body.entreprise, req.body.company, req.body.societe);

    if (!['pro', 'particulier'].includes(typeClient)) {
      return res.status(400).json({ message: 'typeClient invalide (pro ou particulier)' });
    }

    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const payload = {
      company_id: companyId,
      nom,
      prenom,
      telephone,
      email: str(req.body.email),
      type_client: typeClient,
      statut: str(req.body.statut) || 'prospect',
      // Extended fields live in a notes envelope so they survive minimal prod schemas.
      notes: encodeClientNotes({
        notes: str(req.body.notes),
        adresse,
        typeClient,
        commentaireActivite,
        entreprise,
      }),
      dernier_contact_le: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    };

    if (adresse) payload.adresse = adresse;
    if (commentaireActivite) payload.commentaire_activite = commentaireActivite;
    if (entreprise) payload.entreprise = entreprise;

    const { data, error } = await insertClientCompat(client, payload);
    if (error) return res.status(400).json({ message: error.message });

    await safeAudit(client, {
      userId: req.user.id || req.user._id,
      userEmail: req.user.email,
      action: 'client.create',
      targetType: 'Client',
      targetId: data.id,
      metadata: {
        before: null,
        after: mapClientRow(data),
      },
      ip: '',
    });

    return res.status(201).json(mapClientRow(data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.put('/:id', requirePermission('clients.update'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const existing = await client
      .from('clients')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();

    if (existing.error) return res.status(400).json({ message: existing.error.message });
    if (!existing.data) return res.status(404).json({ message: 'Client non trouvé' });
    if (isFournisseurRow(existing.data)) return res.status(404).json({ message: 'Client non trouvé' });

    if (req.body.typeClient && !['pro', 'particulier'].includes(req.body.typeClient)) {
      return res.status(400).json({ message: 'typeClient invalide (pro ou particulier)' });
    }

    const updates = {
      updated_at: new Date().toISOString(),
    };

    if (req.body.nom !== undefined) updates.nom = req.body.nom;
    if (req.body.prenom !== undefined) updates.prenom = req.body.prenom;
    if (req.body.telephone !== undefined) {
      const telephone = normalizeInternationalPhone(req.body.telephone);
      if (!telephone) return res.status(400).json({ message: 'Téléphone invalide. Format attendu: +221 77 12 34 56' });
      updates.telephone = telephone;
    }
    if (req.body.email !== undefined) updates.email = req.body.email;
    if (req.body.entreprise !== undefined || req.body.company !== undefined || req.body.societe !== undefined) {
      const entreprise = pickFirstNonEmpty(req.body.entreprise, req.body.company, req.body.societe);
      updates.entreprise = entreprise;
    }
    if (req.body.notes !== undefined) updates.notes = req.body.notes;
    if (req.body.statut !== undefined) updates.statut = req.body.statut;

    if (req.body.adresse !== undefined || req.body.address !== undefined) {
      const adresse = pickFirstNonEmpty(req.body.adresse, req.body.address);
      if (!adresse) return res.status(400).json({ message: 'Adresse obligatoire' });
      updates.adresse = adresse;
    }

    if (
      req.body.commentaireActivite !== undefined ||
      req.body.commentaire_activite !== undefined ||
      req.body.activiteEntreprise !== undefined ||
      req.body.activite_entreprise !== undefined ||
      req.body.activite !== undefined ||
      req.body.activityComment !== undefined ||
      req.body.companyActivity !== undefined
    ) {
      const commentaire = pickFirstNonEmpty(
        req.body.commentaireActivite,
        req.body.commentaire_activite,
        req.body.activiteEntreprise,
        req.body.activite_entreprise,
        req.body.activite,
        req.body.activityComment,
        req.body.companyActivity,
      );
      if (!commentaire) return res.status(400).json({ message: 'Commentaire activité obligatoire' });
      updates.commentaire_activite = commentaire;
    }

    if (req.body.typeClient !== undefined) {
      updates.type_client = req.body.typeClient;
    }

    const before = mapClientRow(existing.data);

    // Always re-encode the full extended state into the notes envelope (merging any
    // fields not provided in this partial update) so nothing is lost on minimal schemas.
    updates.notes = encodeClientNotes({
      notes: req.body.notes !== undefined ? str(req.body.notes) : before.notes,
      adresse: updates.adresse !== undefined ? updates.adresse : before.adresse,
      typeClient: updates.type_client !== undefined ? updates.type_client : before.typeClient,
      commentaireActivite: updates.commentaire_activite !== undefined
        ? updates.commentaire_activite
        : before.commentaireActivite,
      entreprise: updates.entreprise !== undefined ? updates.entreprise : before.entreprise,
    });

    const saved = await updateClientCompat(client, companyId, req.params.id, updates);

    if (saved.error) return res.status(400).json({ message: saved.error.message });

    await safeAudit(client, {
      userId: req.user.id || req.user._id,
      userEmail: req.user.email,
      action: 'client.update',
      targetType: 'Client',
      targetId: req.params.id,
      metadata: {
        before,
        after: mapClientRow(saved.data),
      },
      ip: '',
    });

    return res.json(mapClientRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

async function changerArchivage(req, res, archive) {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const existing = await client
      .from('clients')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();

    if (existing.error) return res.status(500).json({ message: existing.error.message });
    if (!existing.data) return res.status(404).json({ message: 'Client non trouvé' });
    if (isFournisseurRow(existing.data)) return res.status(404).json({ message: 'Client non trouvé' });

    const before = mapClientRow(existing.data);

    const saved = await client
      .from('clients')
      .update({ est_archive: archive, updated_at: new Date().toISOString() })
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .select('*')
      .maybeSingle();

    if (saved.error) return erreurClients(res, saved.error);
    if (!saved.data) return res.status(404).json({ message: 'Client non trouvé' });

    await safeAudit(client, {
      userId: req.user.id || req.user._id,
      userEmail: req.user.email,
      action: archive ? 'client.archive' : 'client.restore',
      targetType: 'Client',
      targetId: req.params.id,
      metadata: {
        before,
        after: mapClientRow(saved.data),
      },
      ip: '',
    });

    return res.json({ message: archive ? 'Client archivé' : 'Client rétabli' });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
}

router.delete('/:id', requirePermission('clients.delete'), (req, res) => changerArchivage(req, res, true));
router.put('/:id/retablir', requirePermission('clients.delete'), (req, res) => changerArchivage(req, res, false));

module.exports = router;
module.exports.mapClientRow = mapClientRow;
module.exports.encodeClientNotes = encodeClientNotes;
module.exports.decodeClientNotes = decodeClientNotes;
