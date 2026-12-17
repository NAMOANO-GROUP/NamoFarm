const express = require('express');
const { getAdminClient } = require('../services/supabase');
const { getCompanyIdForUser } = require('../services/company_scope');
const { requirePermission } = require('../middleware/auth');
const { statistiquesCouvees } = require('../services/statistiques_couvees');
const { lireToutesPages } = require('../services/pagination');

const router = express.Router();

const ALLOWED_STATUTS = new Set(['en_incubation', 'mire', 'eclos', 'termine', 'annule']);

function isMissingTableError(error) {
  const msg = (error?.message || '').toString().toLowerCase();
  return msg.includes('couvees')
    && (msg.includes('does not exist') || msg.includes('could not find') || msg.includes('schema cache') || msg.includes('relation'));
}

function num(value) {
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function pct(numerator, denominator) {
  if (!denominator || denominator <= 0 || numerator == null) return null;
  return Number(((numerator / denominator) * 100).toFixed(2));
}

function mapCouveeRow(row) {
  const incubes = Number(row.nb_oeufs_incubes || 0);
  const fertiles = row.nb_oeufs_fertiles == null ? null : Number(row.nb_oeufs_fertiles);
  const eclos = row.nb_eclos == null ? null : Number(row.nb_eclos);
  const viables = row.nb_poussins_viables == null ? null : Number(row.nb_poussins_viables);

  return {
    _id: row.id,
    code: row.code || '',
    race: row.race || '',
    bandeId: row.bande_id || null,
    dateMiseIncubation: row.date_mise_incubation || null,
    nbOeufsIncubes: incubes,
    dateMirage: row.date_mirage || null,
    nbOeufsFertiles: fertiles,
    dateEclosion: row.date_eclosion || null,
    nbEclos: eclos,
    nbPoussinsViables: viables,
    statut: row.statut || 'en_incubation',
    notes: row.notes || '',
    // Key hatchery KPIs.
    tauxFertilite: null,
    tauxEclosion: pct(eclos, incubes),
    tauxEclosionSurIncubes: pct(eclos, incubes),
    tauxViabilite: pct(viables, eclos),
    createdAt: row.created_at || null,
    updatedAt: row.updated_at || null,
  };
}

router.get('/', requirePermission('reproduction.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const statut = (req.query.statut || '').toString().trim();
    const result = await lireToutesPages(() => {
      let query = client.from('couvees').select('*').eq('company_id', companyId);
      if (statut && ALLOWED_STATUTS.has(statut)) query = query.eq('statut', statut);
      return query;
    });
    if (result.error) {
      if (isMissingTableError(result.error)) return res.json([]);
      return res.status(500).json({ message: result.error.message });
    }
    return res.json(result.data.sort((a, b) => new Date(b.date_mise_incubation) - new Date(a.date_mise_incubation)).map(mapCouveeRow));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/stats', requirePermission('reproduction.read'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const result = await lireToutesPages(() => client.from('couvees').select('*').eq('company_id', companyId));
    if (result.error) {
      if (isMissingTableError(result.error)) {
        return res.json({ totalCouvees: 0, totalIncubes: 0, totalFertiles: null, totalEclos: 0, tauxFertiliteMoyen: null, tauxEclosionMoyen: null });
      }
      return res.status(500).json({ message: result.error.message });
    }

    const rows = result.data || [];
    const { totalIncubes, totalEclos, tauxEclosion } = statistiquesCouvees(rows);

    return res.json({
      totalCouvees: rows.length,
      totalIncubes,
      totalFertiles: null,
      totalEclos,
      tauxFertiliteMoyen: null,
      tauxEclosionMoyen: tauxEclosion == null ? null : Number(tauxEclosion.toFixed(2)),
    });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.post('/', requirePermission('reproduction.create'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const code = (req.body.code || '').toString().trim();
    const nbOeufsIncubes = req.body.nbOeufsIncubes == null ? null : num(req.body.nbOeufsIncubes);
    if (!code) return res.status(400).json({ message: 'Le code de la couvée est obligatoire' });
    if (!Number.isInteger(nbOeufsIncubes) || nbOeufsIncubes < 0) return res.status(400).json({ message: "Nombre d'œufs incubés invalide" });

    const payload = {
      company_id: companyId,
      code,
      race: (req.body.race || '').toString().trim(),
      bande_id: req.body.bandeId || null,
      date_mise_incubation: req.body.dateMiseIncubation || new Date().toISOString(),
      nb_oeufs_incubes: nbOeufsIncubes,
      // Tous les œufs mis en incubation sont considérés fertiles (phase mirage supprimée).
      nb_oeufs_fertiles: nbOeufsIncubes,
      statut: 'en_incubation',
      notes: (req.body.notes || '').toString(),
      updated_at: new Date().toISOString(),
    };

    const saved = await client.from('couvees').insert(payload).select('*').single();
    if (saved.error) {
      if (isMissingTableError(saved.error)) {
        return res.status(503).json({ message: "Table 'couvees' absente. Exécutez la migration SQL add_couvees_table.sql." });
      }
      return res.status(400).json({ message: saved.error.message });
    }
    return res.status(201).json(mapCouveeRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.put('/:id', requirePermission('reproduction.update'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const updates = { updated_at: new Date().toISOString() };
    if (req.body.code !== undefined) updates.code = (req.body.code || '').toString().trim();
    if (req.body.race !== undefined) updates.race = (req.body.race || '').toString().trim();
    if (req.body.bandeId !== undefined) updates.bande_id = req.body.bandeId || null;
    if (req.body.dateMiseIncubation !== undefined) updates.date_mise_incubation = req.body.dateMiseIncubation;
    if (req.body.nbOeufsIncubes !== undefined) {
      const incubes = req.body.nbOeufsIncubes == null ? null : num(req.body.nbOeufsIncubes);
      if (!Number.isInteger(incubes) || incubes < 0) return res.status(400).json({ message: "Nombre d'œufs incubés invalide" });
      updates.nb_oeufs_incubes = incubes;
    }
    if (req.body.dateMirage !== undefined) updates.date_mirage = req.body.dateMirage || null;
    if (req.body.dateEclosion !== undefined) updates.date_eclosion = req.body.dateEclosion || null;
    for (const [input, column] of [['nbOeufsFertiles', 'nb_oeufs_fertiles'], ['nbEclos', 'nb_eclos'], ['nbPoussinsViables', 'nb_poussins_viables']]) {
      if (req.body[input] === undefined) continue;
      const value = req.body[input] === null ? null : num(req.body[input]);
      if (value !== null && (!Number.isInteger(value) || value < 0)) return res.status(400).json({ message: 'Nombre de couvée invalide.' });
      if (req.body[input] !== null && value === null) return res.status(400).json({ message: 'Nombre de couvée invalide.' });
      updates[column] = value;
    }
    if (req.body.notes !== undefined) updates.notes = (req.body.notes || '').toString();
    if (req.body.statut !== undefined) {
      const statut = (req.body.statut || '').toString().trim();
      if (!ALLOWED_STATUTS.has(statut)) return res.status(400).json({ message: 'Statut couvée invalide' });
      updates.statut = statut;
    }

    const compteModifie = ['nb_oeufs_incubes', 'nb_oeufs_fertiles', 'nb_eclos', 'nb_poussins_viables'].some((key) => key in updates);
    let avant = null;
    if (compteModifie) {
      const actuel = await client.from('couvees').select('*').eq('company_id', companyId).eq('id', req.params.id).maybeSingle();
      if (actuel.error) return res.status(400).json({ message: actuel.error.message });
      if (!actuel.data) return res.status(404).json({ message: 'Couvée non trouvée' });
      avant = actuel.data;
      const incubes = updates.nb_oeufs_incubes ?? avant.nb_oeufs_incubes;
      const fertiles = 'nb_oeufs_fertiles' in updates ? updates.nb_oeufs_fertiles : avant.nb_oeufs_fertiles;
      const eclos = 'nb_eclos' in updates ? updates.nb_eclos : avant.nb_eclos;
      const viables = 'nb_poussins_viables' in updates ? updates.nb_poussins_viables : avant.nb_poussins_viables;
      if ((fertiles != null && fertiles > incubes)
          || (eclos != null && (!Number.isInteger(eclos) || eclos < 0 || eclos > incubes))
          || (viables != null && (!Number.isInteger(viables) || viables < 0 || eclos == null || viables > eclos))) {
        return res.status(400).json({ message: 'Les œufs fertiles et éclos ne peuvent pas dépasser les incubés ; les viables ne peuvent pas dépasser les éclos.' });
      }
    }

    let query = client.from('couvees').update(updates).eq('company_id', companyId).eq('id', req.params.id);
    if (avant) {
      for (const key of ['nb_oeufs_incubes', 'nb_oeufs_fertiles', 'nb_eclos', 'nb_poussins_viables']) {
        query = avant[key] == null ? query.is(key, null) : query.eq(key, avant[key]);
      }
    }
    const saved = await query.select('*').maybeSingle();

    if (saved.error) return res.status(400).json({ message: saved.error.message });
    if (!saved.data) return res.status(avant ? 409 : 404).json({ message: avant ? 'La couvée a changé. Actualisez puis réessayez.' : 'Couvée non trouvée' });
    return res.json(mapCouveeRow(saved.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.delete('/:id', requirePermission('reproduction.delete'), async (req, res) => {
  try {
    const client = getAdminClient();
    const companyId = await getCompanyIdForUser(client, req.user.id || req.user._id);

    const removed = await client
      .from('couvees')
      .delete()
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .select('id')
      .maybeSingle();

    if (removed.error) return res.status(500).json({ message: removed.error.message });
    if (!removed.data) return res.status(404).json({ message: 'Couvée non trouvée' });
    return res.json({ message: 'Couvée supprimée' });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

module.exports = router;
