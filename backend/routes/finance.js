const express = require('express');
const { getAdminClient } = require('../services/supabase');
const { getCompanyIdForUser } = require('../services/company_scope');
const { requirePermission, requireAdmin } = require('../middleware/auth');
const { parseBorneDate } = require('../services/finance_dates');
const { lireToutesPages } = require('../services/pagination');

const router = express.Router();
const COMMANDES_COMPANY_COLUMNS = ['company_id', 'companyId'];

function erreurMasquageFinance(res, error) {
  const message = (error?.message || '').toString().toLowerCase();
  if (message.includes('historique_masque')
      && (['42703', 'PGRST204'].includes(error?.code) || /does not exist|could not find/.test(message))) {
    return res.status(503).json({ message: 'Exécutez le script SQL add_masquage_finance.sql dans Supabase.' });
  }
  return res.status(500).json({ message: error.message });
}

function csvEscape(value) {
  const raw = value == null ? '' : String(value);
  return `"${raw.replace(/"/g, '""')}"`;
}

function toCsv(rows) {
  return rows.map((row) => row.map(csvEscape).join(',')).join('\n');
}

function isMissingCategorieColumnError(error) {
  const message = (error?.message || '').toString().toLowerCase();
  return message.includes("could not find the 'categorie' column")
    || (message.includes('categorie') && message.includes('schema cache'));
}

function extractMissingColumn(error) {
  const message = (error?.message || '').toString();
  const match = message.match(/Could not find the '([^']+)' column/i);
  return match?.[1] || '';
}

function toLegacyTresoreriePayload(payload) {
  const mapped = { ...payload };
  if (Object.prototype.hasOwnProperty.call(mapped, 'company_id')) {
    mapped.companyId = mapped.company_id;
    delete mapped.company_id;
  }
  if (Object.prototype.hasOwnProperty.call(mapped, 'qui_nom')) {
    mapped.quiNom = mapped.qui_nom;
    delete mapped.qui_nom;
  }
  if (Object.prototype.hasOwnProperty.call(mapped, 'qui_prenom')) {
    mapped.quiPrenom = mapped.qui_prenom;
    delete mapped.qui_prenom;
  }
  if (Object.prototype.hasOwnProperty.call(mapped, 'date_mouvement')) {
    mapped.date = mapped.date_mouvement;
    delete mapped.date_mouvement;
  }
  if (Object.prototype.hasOwnProperty.call(mapped, 'reference_type')) {
    mapped.referenceType = mapped.reference_type;
    delete mapped.reference_type;
  }
  if (Object.prototype.hasOwnProperty.call(mapped, 'reference_id')) {
    mapped.referenceId = mapped.reference_id;
    delete mapped.reference_id;
  }
  if (Object.prototype.hasOwnProperty.call(mapped, 'externe_cle')) {
    mapped.externeCle = mapped.externe_cle;
    delete mapped.externe_cle;
  }
  return mapped;
}

function withCategoryHint(payload) {
  const cloned = { ...payload };
  const categoryHint = (cloned.categorie || '').toString().trim();
  if (!categoryHint) return cloned;
  const originalComment = (cloned.commentaire || '').toString().trim();
  cloned.commentaire = `[Categorie: ${categoryHint}]${originalComment ? ` ${originalComment}` : ''}`;
  return cloned;
}

async function insertTresorerieCompat(api, payload) {
  let candidate = { ...payload };
  let legacyAttempted = false;

  for (let i = 0; i < 6; i += 1) {
    const result = await api
      .from('tresorerie_mouvements')
      .insert(candidate)
      .select('*')
      .single();

    if (!result.error) {
      if (result.data) {
        result.data = { ...result.data, categorie: result.data.categorie || candidate.categorie || '' };
      }
      return result;
    }

    const missingColumn = extractMissingColumn(result.error);
    if (!missingColumn) {
      return result;
    }

    if (!legacyAttempted && missingColumn.includes('_')) {
      candidate = toLegacyTresoreriePayload(candidate);
      legacyAttempted = true;
      continue;
    }

    if (!Object.prototype.hasOwnProperty.call(candidate, missingColumn)) {
      return result;
    }

    if (missingColumn === 'categorie') {
      candidate = withCategoryHint(candidate);
    }

    delete candidate[missingColumn];
  }

  return {
    data: null,
    error: { message: 'Insertion tresorerie impossible: schema incompatible apres tentatives de fallback' },
  };
}

// Même logique de repli que l'insertion, pour les mises à jour (noms de colonnes variables).
async function updateTresorerieCompat(api, companyId, id, payload) {
  let candidate = { ...payload };
  let legacyAttempted = false;

  for (let i = 0; i < 6; i += 1) {
    const result = await api
      .from('tresorerie_mouvements')
      .update(candidate)
      .eq('company_id', companyId)
      .eq('id', id)
      .select('*')
      .maybeSingle();

    if (!result.error) return result;

    const missingColumn = extractMissingColumn(result.error);
    if (!missingColumn) return result;

    if (!legacyAttempted && missingColumn.includes('_')) {
      candidate = toLegacyTresoreriePayload(candidate);
      legacyAttempted = true;
      continue;
    }

    if (!Object.prototype.hasOwnProperty.call(candidate, missingColumn)) return result;

    if (missingColumn === 'categorie') {
      candidate = withCategoryHint(candidate);
    }

    delete candidate[missingColumn];
  }

  return {
    data: null,
    error: { message: 'Mise a jour tresorerie impossible: schema incompatible apres tentatives de fallback' },
  };
}

function mapMouvement(row) {
  return {
    _id: row.id,
    nature: row.nature,
    source: row.source,
    quiNom: row.qui_nom || row.quiNom || '',
    quiPrenom: row.qui_prenom || row.quiPrenom || '',
    categorie: row.categorie || row.category || '',
    type: row.type || '',
    montant: Number(row.montant || 0),
    date: row.date_mouvement || row.date,
    commentaire: row.commentaire || '',
    referenceType: row.reference_type || row.referenceType || null,
    referenceId: row.reference_id || row.referenceId || null,
    externeCle: row.externe_cle || row.externeCle || null,
    // Bande affectée : via reference (dépenses) ou colonne dédiée si présente.
    bandeId: (row.reference_type && row.reference_type.toString().toLowerCase() === 'bande')
      ? (row.reference_id ? String(row.reference_id) : null)
      : (row.bande_id || row.bandeId || null),
    createdAt: row.created_at,
  };
}

function mouvementLie(row) {
  const source = (row.source || '').toString().toLowerCase();
  const reference = (row.reference_type || row.referenceType || '').toString().toLowerCase();
  return ['vente', 'vente_commande_payee', 'stock_entree', 'stock_sortie', 'vente_cheptel', 'achat_cheptel'].includes(source)
    || ['commande', 'stock', 'cheptel'].includes(reference);
}

function inWeekdays(rowDate, weekdays) {
  if (!weekdays.length) return true;
  const d = new Date(rowDate);
  const jsDay = d.getDay();
  const iso = jsDay === 0 ? 7 : jsDay;
  return weekdays.includes(iso);
}

function normalizeMonthKey(value) {
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return null;
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
}

function shiftMonth(date, offset) {
  const d = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), 1, 0, 0, 0, 0));
  d.setUTCMonth(d.getUTCMonth() + offset);
  return d;
}

function toIsoDate(value) {
  const d = value ? new Date(value) : null;
  if (!d || Number.isNaN(d.getTime())) return null;
  return d.toISOString();
}

function isPaidCommande(row) {
  const status = (row?.statut || row?.status || '').toString().toLowerCase();
  return status === 'payee';
}

async function fetchCommandesCompat(api, companyId) {
  let lastError = null;
  for (const companyColumn of COMMANDES_COMPANY_COLUMNS) {
    const result = await lireToutesPages(() => api
      .from('commandes')
      .select('*')
      .eq(companyColumn, companyId));

    if (!result.error) {
      return { data: result.data || [], error: null };
    }

    const missing = extractMissingColumn(result.error);
    if (missing === companyColumn) {
      lastError = result.error;
      continue;
    }

    return { data: [], error: result.error };
  }

  return { data: [], error: lastError };
}

// Coût analytique de consommation (aliment + prophylaxie) attribué à chaque bande.
// Les sorties de stock liées à une bande ne génèrent pas de mouvement de trésorerie
// (l'argent sort à l'achat du stock), mais leur VALEUR consommée doit être imputée
// à la bande pour un coût de revient exact. Retourne une Map bandeId -> montant.
async function fetchConsommationByBande(api, companyId) {
  const consoByBande = new Map();
  const stocksRes = await lireToutesPages(() => api
    .from('stocks')
    .select('id,mouvements')
    .eq('company_id', companyId));
  if (stocksRes.error) throw new Error(`Impossible de charger la consommation de stock : ${stocksRes.error.message}`);

  for (const stock of stocksRes.data || []) {
    const mouvements = Array.isArray(stock.mouvements) ? stock.mouvements : [];
    for (const mvt of mouvements) {
      if ((mvt?.type || '') !== 'sortie') continue;
      const bandeId = mvt.bandeId || mvt.bande_id;
      if (!bandeId) continue;
      const valeur = Number(mvt.quantite || 0) * Number(mvt.coutUnitaire || 0);
      if (!valeur) continue;
      const key = String(bandeId);
      consoByBande.set(key, (consoByBande.get(key) || 0) + valeur);
    }
  }
  return consoByBande;
}

router.get('/rapprochement', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
    const dateFrom = toIsoDate(req.query.dateFrom);
    const dateTo = toIsoDate(req.query.dateTo);

    const mouvementsRes = await lireToutesPages(() => {
      let query = api.from('tresorerie_mouvements').select('*').eq('company_id', companyId);
      if (dateFrom) query = query.gte('date_mouvement', dateFrom);
      if (dateTo) query = query.lte('date_mouvement', dateTo);
      return query;
    });
    if (mouvementsRes.error) return res.status(500).json({ message: mouvementsRes.error.message });

    let caisseNet = 0;
    let banqueNet = 0;
    let nonClassesNet = 0;
    let totalEntrees = 0;
    let totalSorties = 0;
    let nonClassesCount = 0;

    for (const row of mouvementsRes.data || []) {
      const montant = Number(row.montant || 0);
      const sign = row.nature === 'sortie' ? -1 : 1;
      const categorie = (row.categorie || row.category || '').toString().toLowerCase();
      const source = (row.source || '').toString().toLowerCase();
      const cible = `${categorie} ${source}`;

      if (sign > 0) totalEntrees += montant;
      else totalSorties += montant;

      if (cible.includes('caisse')) {
        caisseNet += sign * montant;
      } else if (cible.includes('banque') || cible.includes('bank')) {
        banqueNet += sign * montant;
      } else {
        nonClassesNet += sign * montant;
        nonClassesCount += 1;
      }
    }

    const netGlobal = totalEntrees - totalSorties;
    const ecart = netGlobal - (caisseNet + banqueNet + nonClassesNet);

    return res.json({
      totalEntrees,
      totalSorties,
      netGlobal,
      caisseNet,
      banqueNet,
      nonClassesNet,
      nonClassesCount,
      ecart,
      dateFrom,
      dateTo,
    });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/budget-previsionnel', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
    const horizonMonths = Math.min(Math.max(Number(req.query.months || 6), 1), 24);

    const historyFrom = shiftMonth(new Date(), -12).toISOString();
    const mouvRes = await lireToutesPages(() => api
      .from('tresorerie_mouvements')
      .select('id,nature,montant,date_mouvement')
      .eq('company_id', companyId)
      .gte('date_mouvement', historyFrom)
      .lte('date_mouvement', new Date().toISOString()));

    if (mouvRes.error) return res.status(500).json({ message: mouvRes.error.message });

    const byMonth = new Map();
    for (const row of mouvRes.data || []) {
      const key = normalizeMonthKey(row.date_mouvement);
      if (!key) continue;
      const current = byMonth.get(key) || { entrees: 0, sorties: 0 };
      const montant = Number(row.montant || 0);
      if (row.nature === 'entree') current.entrees += montant;
      else if (row.nature === 'sortie') current.sorties += montant;
      byMonth.set(key, current);
    }

    const months = Array.from(byMonth.values());
    const avgEntrees = months.length ? months.reduce((s, m) => s + m.entrees, 0) / months.length : 0;
    const avgSorties = months.length ? months.reduce((s, m) => s + m.sorties, 0) / months.length : 0;

    const nowMonth = new Date(Date.UTC(new Date().getUTCFullYear(), new Date().getUTCMonth(), 1));
    const projection = [];
    for (let i = 1; i <= horizonMonths; i += 1) {
      const d = shiftMonth(nowMonth, i);
      projection.push({
        mois: `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`,
        entreesPrevues: Number(avgEntrees.toFixed(2)),
        sortiesPrevues: Number(avgSorties.toFixed(2)),
        netPrevu: Number((avgEntrees - avgSorties).toFixed(2)),
      });
    }

    return res.json({
      moisAnalyses: months.length,
      moyenneEntrees: Number(avgEntrees.toFixed(2)),
      moyenneSorties: Number(avgSorties.toFixed(2)),
      projection,
    });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/marge-par-bande', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const bandesRes = await lireToutesPages(() => api
      .from('bandes')
      .select('id,nom,statut,date_ouverture,date_fermeture')
      .eq('company_id', companyId));
    if (bandesRes.error) return res.status(500).json({ message: bandesRes.error.message });

    const commandesRes = await fetchCommandesCompat(api, companyId);
    if (commandesRes.error) return res.status(500).json({ message: commandesRes.error.message });

    const mouvRes = await lireToutesPages(() => api
      .from('tresorerie_mouvements')
      .select('id,nature,montant,reference_type,reference_id,commentaire')
      .eq('company_id', companyId));
    if (mouvRes.error) return res.status(500).json({ message: mouvRes.error.message });

    const revenusByBande = new Map();
    for (const row of commandesRes.data || []) {
      if (!isPaidCommande(row)) continue;
      const bandeId = row.bande_id || row.bandeId;
      if (!bandeId) continue;
      const amount = Number(row.montant_total || row.montantTotal || row.amount_total || 0);
      revenusByBande.set(String(bandeId), (revenusByBande.get(String(bandeId)) || 0) + amount);
    }

    const depensesByBande = new Map();
    for (const row of mouvRes.data || []) {
      if (row.nature !== 'sortie') continue;
      const refType = (row.reference_type || '').toString().toLowerCase();
      const refId = row.reference_id ? String(row.reference_id) : null;
      if (refType === 'bande' && refId) {
        depensesByBande.set(refId, (depensesByBande.get(refId) || 0) + Number(row.montant || 0));
      }
    }

    const consoByBande = await fetchConsommationByBande(api, companyId);

    const marges = (bandesRes.data || []).map((b) => {
      const id = String(b.id);
      const revenus = Number(revenusByBande.get(id) || 0);
      const depensesManuelles = Number(depensesByBande.get(id) || 0);
      const coutConsommation = Number(consoByBande.get(id) || 0);
      const depenses = depensesManuelles + coutConsommation;
      const marge = revenus - depenses;
      const taux = revenus > 0 ? (marge / revenus) * 100 : 0;
      return {
        bandeId: b.id,
        bandeNom: b.nom || '',
        statut: b.statut || 'ouverte',
        dateOuverture: b.date_ouverture || null,
        dateFermeture: b.date_fermeture || null,
        revenus: Number(revenus.toFixed(2)),
        depenses: Number(depenses.toFixed(2)),
        coutConsommation: Number(coutConsommation.toFixed(2)),
        marge: Number(marge.toFixed(2)),
        tauxMarge: Number(taux.toFixed(2)),
      };
    });

    return res.json(marges);
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

// Detailed cost accounting per bande: real cost price per bird/kg, net margin,
// break-even price. Builds on the marge logic but adds the intrinsic bande costs
// (chick cost) and production-based unit costs.
router.get('/analytique', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const colonnesBandes = 'id,nom,statut,type_volaille,nombre_initial,nombre_actuel,mortalite_totale,cout_fixe_par_sujet,amortissement_par_sujet,objectif_poids_g,suivi_journalier,date_ouverture,date_fermeture';
    const lireBandes = (colonnes) =>
      lireToutesPages(() => api.from('bandes').select(colonnes).eq('company_id', companyId));
    let bandesRes = await lireBandes(`${colonnesBandes},cout_fixe_forfait,amortissement_forfait`);
    // Colonnes de forfait pas encore créées (script add_bandes_couts_forfait.sql) : forfaits à zéro.
    if (bandesRes.error && /forfait/i.test(bandesRes.error.message || '')) bandesRes = await lireBandes(colonnesBandes);
    if (bandesRes.error) return res.status(500).json({ message: bandesRes.error.message });

    const commandesRes = await fetchCommandesCompat(api, companyId);
    if (commandesRes.error) return res.status(500).json({ message: commandesRes.error.message });

    const mouvRes = await lireToutesPages(() => api
      .from('tresorerie_mouvements')
      .select('*')
      .eq('company_id', companyId));
    if (mouvRes.error) return res.status(500).json({ message: mouvRes.error.message });

    const revenusByBande = new Map();
    for (const row of commandesRes.data || []) {
      if (!isPaidCommande(row)) continue;
      const bandeId = row.bande_id || row.bandeId;
      if (!bandeId) continue;
      const amount = Number(row.montant_total || row.montantTotal || row.amount_total || 0);
      revenusByBande.set(String(bandeId), (revenusByBande.get(String(bandeId)) || 0) + amount);
    }

    const depensesByBande = new Map();
    const prophylaxieByBande = new Map();
    const achatSujetByBande = new Map();
    for (const row of mouvRes.data || []) {
      if (row.nature !== 'sortie') continue;
      const refType = (row.reference_type || '').toString().toLowerCase();
      const refId = row.reference_id ? String(row.reference_id) : null;
      if (refType === 'bande' && refId) {
        const montant = Number(row.montant || 0);
        const type = (row.type || '').toString().toLowerCase();
        depensesByBande.set(refId, (depensesByBande.get(refId) || 0) + montant);
        if (type === 'prophylaxie') {
          prophylaxieByBande.set(refId, (prophylaxieByBande.get(refId) || 0) + montant);
        } else if (type === 'achat de sujet') {
          achatSujetByBande.set(refId, (achatSujetByBande.get(refId) || 0) + montant);
        }
      }
    }

    function lastPoidsKg(bande) {
      const suivi = Array.isArray(bande.suivi_journalier) ? bande.suivi_journalier : [];
      let dernierG = 0;
      let derniereDate = -Infinity;
      for (const s of suivi) {
        if (!s.date) continue;
        const g = Number(s.poidsMotenG || s.poidsMoyenG || 0);
        const date = new Date(s.date).getTime();
        if (Number.isFinite(g) && g > 0 && !Number.isNaN(date) && date >= derniereDate) {
          dernierG = g;
          derniereDate = date;
        }
      }
      return dernierG > 0 ? dernierG / 1000 : null;
    }

    const consoByBande = await fetchConsommationByBande(api, companyId);

    const bandes = (bandesRes.data || []).map((b) => {
      const id = String(b.id);
      const nombreInitial = Number(b.nombre_initial || 0);
      const nombreActuel = Number(b.nombre_actuel || 0);
      const mortalite = Number(b.mortalite_totale || 0);
      const depensesManuelles = Number(depensesByBande.get(id) || 0);
      const prophylaxie = Number(prophylaxieByBande.get(id) || 0);
      // Coût des poussins = dépenses de type "Achat de sujet" affectées à la bande.
      const coutPoussins = Number(achatSujetByBande.get(id) || 0);
      const autresDepenses = depensesManuelles - prophylaxie - coutPoussins;
      const coutAliment = Number(consoByBande.get(id) || 0);
      // Animaux encore dans la bande (les ventes payées et les morts en sont retirées).
      const effectifVivant = nombreActuel;
      // Animaux élevés jusqu'au bout (vendus ou encore présents) : base des coûts par sujet.
      const effectifProduit = Math.max(0, nombreInitial - mortalite);
      const coutFixeParSujet = Number(b.cout_fixe_par_sujet || 0);
      const amortissementParSujet = Number(b.amortissement_par_sujet || 0);
      const coutFixeForfait = Number(b.cout_fixe_forfait || 0);
      const amortissementForfait = Number(b.amortissement_forfait || 0);
      const coutFixe = coutFixeParSujet * effectifProduit + coutFixeForfait;
      const coutAmortissement = amortissementParSujet * effectifProduit + amortissementForfait;
      const depenses = depensesManuelles + coutAliment;
      const coutTotal = depenses + coutFixe + coutAmortissement;
      const revenus = Number(revenusByBande.get(id) || 0);
      const margeNette = revenus - coutTotal;
      const tauxMarge = revenus > 0 ? (margeNette / revenus) * 100 : 0;
      const tauxMortalite = nombreInitial > 0 ? (mortalite / nombreInitial) * 100 : 0;
      const coutParSujet = effectifProduit > 0 ? coutTotal / effectifProduit : 0;
      const poidsMoyenKg = lastPoidsKg(b);
      const productionKg = poidsMoyenKg == null ? 0 : effectifProduit * poidsMoyenKg;
      const coutParKg = productionKg > 0 ? coutTotal / productionKg : null;
      const suiviAliment = Array.isArray(b.suivi_journalier) ? b.suivi_journalier : [];
      const consoAlimentKg = suiviAliment.reduce((s, j) => s + Number(j.alimentationKg || 0), 0);

      return {
        bandeId: b.id,
        bandeNom: b.nom || '',
        statut: b.statut || 'ouverte',
        typeVolaille: b.type_volaille || '',
        dateOuverture: b.date_ouverture || null,
        dateFermeture: b.date_fermeture || null,
        nombreInitial,
        effectifVivant,
        effectifProduit,
        mortalite,
        tauxMortalite: Number(tauxMortalite.toFixed(2)),
        coutPoussins: Number(coutPoussins.toFixed(2)),
        depenses: Number(depensesManuelles.toFixed(2)),
        prophylaxie: Number(prophylaxie.toFixed(2)),
        autresDepenses: Number(autresDepenses.toFixed(2)),
        coutAliment: Number(coutAliment.toFixed(2)),
        consoAlimentKg: Number(consoAlimentKg.toFixed(2)),
        coutFixe: Number(coutFixe.toFixed(2)),
        coutAmortissement: Number(coutAmortissement.toFixed(2)),
        coutFixeParSujet: Number(coutFixeParSujet.toFixed(2)),
        amortissementParSujet: Number(amortissementParSujet.toFixed(2)),
        coutFixeForfait: Number(coutFixeForfait.toFixed(2)),
        amortissementForfait: Number(amortissementForfait.toFixed(2)),
        coutTotal: Number(coutTotal.toFixed(2)),
        revenus: Number(revenus.toFixed(2)),
        margeNette: Number(margeNette.toFixed(2)),
        tauxMarge: Number(tauxMarge.toFixed(2)),
        // "Break-even price": price you must sell each bird at to cover all costs.
        coutParSujet: Number(coutParSujet.toFixed(2)),
        seuilRentabiliteParSujet: Number(coutParSujet.toFixed(2)),
        poidsMoyenKg: poidsMoyenKg == null ? null : Number(poidsMoyenKg.toFixed(3)),
        coutParKg: coutParKg == null ? null : Number(coutParKg.toFixed(2)),
      };
    });

    const totaux = bandes.reduce(
      (acc, b) => {
        acc.coutTotal += b.coutTotal;
        acc.revenus += b.revenus;
        acc.margeNette += b.margeNette;
        return acc;
      },
      { coutTotal: 0, revenus: 0, margeNette: 0 },
    );
    totaux.coutTotal = Number(totaux.coutTotal.toFixed(2));
    totaux.revenus = Number(totaux.revenus.toFixed(2));
    totaux.margeNette = Number(totaux.margeNette.toFixed(2));
    totaux.tauxMarge = totaux.revenus > 0 ? Number(((totaux.margeNette / totaux.revenus) * 100).toFixed(2)) : 0;

    return res.json({ bandes, totaux });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});


router.get('/projection-tresorerie', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
    const horizonMonths = Math.min(Math.max(Number(req.query.months || 6), 1), 24);

    const allMouvRes = await lireToutesPages(() => api
      .from('tresorerie_mouvements')
      .select('id,nature,montant,date_mouvement')
      .eq('company_id', companyId)
      .lte('date_mouvement', new Date().toISOString()));
    if (allMouvRes.error) return res.status(500).json({ message: allMouvRes.error.message });

    let soldeActuel = 0;
    for (const row of allMouvRes.data || []) {
      const montant = Number(row.montant || 0);
      soldeActuel += row.nature === 'sortie' ? -montant : montant;
    }

    const recentFrom = shiftMonth(new Date(), -6).toISOString();
    const recent = (allMouvRes.data || []).filter((row) => {
      const t = new Date(row.date_mouvement).getTime();
      return !Number.isNaN(t) && t >= new Date(recentFrom).getTime();
    });

    const monthly = new Map();
    for (const row of recent) {
      const key = normalizeMonthKey(row.date_mouvement);
      if (!key) continue;
      const current = monthly.get(key) || { net: 0 };
      const montant = Number(row.montant || 0);
      current.net += row.nature === 'sortie' ? -montant : montant;
      monthly.set(key, current);
    }

    const values = Array.from(monthly.values()).map((m) => m.net);
    const netMoyenMensuel = values.length ? values.reduce((s, v) => s + v, 0) / values.length : 0;

    const nowMonth = new Date(Date.UTC(new Date().getUTCFullYear(), new Date().getUTCMonth(), 1));
    let soldeProjete = soldeActuel;
    const projection = [];
    for (let i = 1; i <= horizonMonths; i += 1) {
      const d = shiftMonth(nowMonth, i);
      soldeProjete += netMoyenMensuel;
      projection.push({
        mois: `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`,
        variationPrevue: Number(netMoyenMensuel.toFixed(2)),
        soldeProjete: Number(soldeProjete.toFixed(2)),
      });
    }

    return res.json({
      soldeActuel: Number(soldeActuel.toFixed(2)),
      netMoyenMensuel: Number(netMoyenMensuel.toFixed(2)),
      projection,
    });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/mouvements', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const limit = Math.min(Math.max(Number(req.query.limit || 200), 1), 1000);
    const source = (req.query.source || '').toString().trim();
    const sourcesRaw = (req.query.sources || '').toString().trim();
    const period = (req.query.period || '').toString().trim().toLowerCase();
    const year = Number((req.query.year || '').toString().trim());
    const month = Number((req.query.month || '').toString().trim());
    const dateFromRaw = (req.query.dateFrom || '').toString().trim();
    const dateToRaw = (req.query.dateTo || '').toString().trim();
    const weekdays = (req.query.weekdays || '')
      .toString()
      .split(',')
      .map((w) => Number(w.trim()))
      .filter((w) => !Number.isNaN(w) && w >= 1 && w <= 7);

    let fromDate = null;
    let toDate = null;
    const now = new Date();

    if (period === 'semaine' || period === 'mois' || period === 'annee') {
      if (period === 'semaine') {
        const start = new Date(now);
        const day = start.getDay();
        const diffToMonday = day === 0 ? 6 : day - 1;
        start.setDate(start.getDate() - diffToMonday);
        start.setHours(0, 0, 0, 0);
        fromDate = start;
      } else if (period === 'mois') {
        fromDate = new Date(now.getFullYear(), now.getMonth(), 1, 0, 0, 0, 0);
      } else {
        fromDate = new Date(now.getFullYear(), 0, 1, 0, 0, 0, 0);
      }
    }

    if (!Number.isNaN(year) && year >= 2000 && year <= 2100) {
      if (!Number.isNaN(month) && month >= 1 && month <= 12) {
        fromDate = new Date(year, month - 1, 1, 0, 0, 0, 0);
        toDate = new Date(year, month, 0, 23, 59, 59, 999);
      } else {
        fromDate = new Date(year, 0, 1, 0, 0, 0, 0);
        toDate = new Date(year, 11, 31, 23, 59, 59, 999);
      }
    }

    const dateFrom = parseBorneDate(dateFromRaw);
    if (dateFrom) fromDate = dateFrom;
    const dateTo = parseBorneDate(dateToRaw, true);
    if (dateTo) toDate = dateTo;

    let query = api
      .from('tresorerie_mouvements')
      .select('*')
      .eq('company_id', companyId)
      .order('date_mouvement', { ascending: false })
      .order('created_at', { ascending: false });

    if (req.query.visiblesSeulement === 'true') query = query.eq('historique_masque', false);
    if (fromDate) query = query.gte('date_mouvement', fromDate.toISOString());
    if (toDate) query = query.lte('date_mouvement', toDate.toISOString());

    if (sourcesRaw) {
      const sourceList = sourcesRaw.split(',').map((s) => s.trim()).filter(Boolean);
      if (sourceList.length > 0) query = query.in('source', sourceList);
    } else if (source) {
      query = query.eq('source', source);
    }

    query = query.limit(limit);

    const { data, error } = await query;
    if (error) return erreurMasquageFinance(res, error);

    const filtered = (data || []).filter((row) => inWeekdays(row.date_mouvement, weekdays));
    return res.json(filtered.map(mapMouvement));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.get('/mouvements/export.csv', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const source = (req.query.source || '').toString().trim();
    const sourcesRaw = (req.query.sources || '').toString().trim();
    const period = (req.query.period || '').toString().trim().toLowerCase();
    const year = Number((req.query.year || '').toString().trim());
    const month = Number((req.query.month || '').toString().trim());
    const dateFromRaw = (req.query.dateFrom || '').toString().trim();
    const dateToRaw = (req.query.dateTo || '').toString().trim();
    const weekdays = (req.query.weekdays || '')
      .toString()
      .split(',')
      .map((w) => Number(w.trim()))
      .filter((w) => !Number.isNaN(w) && w >= 1 && w <= 7);

    let fromDate = null;
    let toDate = null;
    const now = new Date();

    if (period === 'semaine' || period === 'mois' || period === 'annee') {
      if (period === 'semaine') {
        const start = new Date(now);
        const day = start.getDay();
        const diffToMonday = day === 0 ? 6 : day - 1;
        start.setDate(start.getDate() - diffToMonday);
        start.setHours(0, 0, 0, 0);
        fromDate = start;
      } else if (period === 'mois') {
        fromDate = new Date(now.getFullYear(), now.getMonth(), 1, 0, 0, 0, 0);
      } else {
        fromDate = new Date(now.getFullYear(), 0, 1, 0, 0, 0, 0);
      }
    }

    if (!Number.isNaN(year) && year >= 2000 && year <= 2100) {
      if (!Number.isNaN(month) && month >= 1 && month <= 12) {
        fromDate = new Date(year, month - 1, 1, 0, 0, 0, 0);
        toDate = new Date(year, month, 0, 23, 59, 59, 999);
      } else {
        fromDate = new Date(year, 0, 1, 0, 0, 0, 0);
        toDate = new Date(year, 11, 31, 23, 59, 59, 999);
      }
    }

    const dateFrom = parseBorneDate(dateFromRaw);
    if (dateFrom) fromDate = dateFrom;
    const dateTo = parseBorneDate(dateToRaw, true);
    if (dateTo) toDate = dateTo;

    const { data, error } = await lireToutesPages(() => {
      let query = api.from('tresorerie_mouvements').select('*').eq('company_id', companyId).eq('historique_masque', false);
      if (fromDate) query = query.gte('date_mouvement', fromDate.toISOString());
      if (toDate) query = query.lte('date_mouvement', toDate.toISOString());
      if (sourcesRaw) {
        const sourceList = sourcesRaw.split(',').map((s) => s.trim()).filter(Boolean);
        if (sourceList.length > 0) query = query.in('source', sourceList);
      } else if (source) {
        query = query.eq('source', source);
      }
      return query;
    });
    if (error) return erreurMasquageFinance(res, error);

    const filtered = (data || []).filter((row) => inWeekdays(row.date_mouvement, weekdays))
      .sort((a, b) => new Date(b.date_mouvement) - new Date(a.date_mouvement)
        || new Date(b.created_at || 0) - new Date(a.created_at || 0))
      .map(mapMouvement);
    const header = [
      'id', 'nature', 'source', 'qui_nom', 'qui_prenom', 'categorie', 'type', 'montant', 'date', 'commentaire', 'reference_type', 'reference_id', 'created_at',
    ];
    const rows = filtered.map((m) => [
      m._id,
      m.nature,
      m.source,
      m.quiNom,
      m.quiPrenom,
      m.categorie,
      m.type,
      m.montant,
      m.date,
      m.commentaire,
      m.referenceType,
      m.referenceId,
      m.createdAt,
    ]);

    const csv = toCsv([header, ...rows]);
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="finance_mouvements_${new Date().toISOString().slice(0, 10)}.csv"`);
    return res.status(200).send('\uFEFF' + csv);
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

async function calculerSolde(api, companyId) {
  const { data, error } = await lireToutesPages(() => api
    .from('tresorerie_mouvements')
    .select('id,nature,montant')
    .eq('company_id', companyId)
    .lte('date_mouvement', new Date().toISOString()));
  if (error) throw new Error(error.message);

  let totalEntrees = 0;
  let totalSorties = 0;
  for (const row of data || []) {
    const montant = Number(row.montant || 0);
    if (row.nature === 'entree') totalEntrees += montant;
    if (row.nature === 'sortie') totalSorties += montant;
  }
  return { totalEntrees, totalSorties, soldeCaisse: totalEntrees - totalSorties };
}

router.get('/solde', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
    return res.json(await calculerSolde(api, companyId));
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

const SCRIPT_CAISSES = 'La répartition des caisses n’est pas encore activée : lancez le script SQL add_finance_caisses.sql dans Supabase.';
const tableCaissesAbsente = (error) => /finance_caisses/i.test((error && error.message) || '');

// Deux caisses : la caisse 2 (sous-caisse) a un montant fixe ; la caisse 1 reçoit toutes les opérations.
router.get('/caisses', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
    const { soldeCaisse } = await calculerSolde(api, companyId);
    const row = await api.from('finance_caisses').select('caisse2_montant').eq('company_id', companyId).maybeSingle();
    if (row.error && !tableCaissesAbsente(row.error)) return res.status(500).json({ message: row.error.message });
    const caisse2 = row.error ? 0 : Number(row.data?.caisse2_montant || 0);
    return res.json({ soldeCaisse, caisse1: soldeCaisse - caisse2, caisse2, active: !row.error });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.put('/caisses', requirePermission('finance.write'), async (req, res) => {
  try {
    const caisse2 = Number(req.body.caisse2);
    if (!Number.isFinite(caisse2) || caisse2 < 0) {
      return res.status(400).json({ message: 'Le montant de la caisse 2 doit être un nombre positif.' });
    }
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
    const { soldeCaisse } = await calculerSolde(api, companyId);
    if (caisse2 > Math.max(0, soldeCaisse)) {
      return res.status(400).json({ message: 'La caisse 2 ne peut pas dépasser l’argent disponible.' });
    }
    const saved = await api
      .from('finance_caisses')
      .upsert({ company_id: companyId, caisse2_montant: caisse2, updated_at: new Date().toISOString() }, { onConflict: 'company_id' });
    if (saved.error) {
      return res.status(400).json({ message: tableCaissesAbsente(saved.error) ? SCRIPT_CAISSES : saved.error.message });
    }
    return res.json({ soldeCaisse, caisse1: soldeCaisse - caisse2, caisse2, active: true });
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

// Agrégation des dépenses (sorties) par catégorie, pour l'histogramme finance.
router.get('/depenses-par-categorie', requirePermission('finance.read'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
    const dateFrom = toIsoDate(req.query.dateFrom);
    const dateTo = toIsoDate(req.query.dateTo);

    const { data, error } = await lireToutesPages(() => {
      let query = api.from('tresorerie_mouvements').select('*').eq('company_id', companyId).eq('nature', 'sortie');
      if (dateFrom) query = query.gte('date_mouvement', dateFrom);
      if (dateTo) query = query.lte('date_mouvement', dateTo);
      return query;
    });
    if (error) return res.status(500).json({ message: error.message });

    const byCat = new Map();
    for (const row of data || []) {
      const cat = (row.categorie || row.category || '').toString().trim() || 'Non classé';
      byCat.set(cat, (byCat.get(cat) || 0) + Number(row.montant || 0));
    }
    const categories = [...byCat.entries()]
      .map(([categorie, total]) => ({ categorie, total: Number(total.toFixed(2)) }))
      .sort((a, b) => b.total - a.total);
    const totalDepenses = categories.reduce((s, c) => s + c.total, 0);
    return res.json({ categories, totalDepenses: Number(totalDepenses.toFixed(2)) });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

router.post('/depenses', requirePermission('finance.write'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const quiNom = (req.body.quiNom || '').toString().trim();
    const quiPrenom = (req.body.quiPrenom || '').toString().trim();
    const categorie = (req.body.categorie || '').toString().trim();
    const type = (req.body.type || '').toString().trim();
    const montant = Number(req.body.montant || 0);
    const commentaire = (req.body.commentaire || '').toString().trim();
    const bandeId = (req.body.bandeId || '').toString().trim();
    const date = req.body.date ? new Date(req.body.date) : new Date();

    if (!quiNom || !quiPrenom || !categorie || !type || Number.isNaN(montant) || montant <= 0 || Number.isNaN(date.getTime())) {
      return res.status(400).json({
        message: 'Champs obligatoires: quiNom, quiPrenom, categorie, type, montant (>0), date valide',
      });
    }

    let linkedBande = null;
    if (bandeId) {
      const bandeRes = await api
        .from('bandes')
        .select('id,nom')
        .eq('company_id', companyId)
        .eq('id', bandeId)
        .maybeSingle();

      if (bandeRes.error) return res.status(400).json({ message: bandeRes.error.message });
      if (!bandeRes.data) return res.status(400).json({ message: 'Bande non trouvée' });
      linkedBande = bandeRes.data;
    }

    const { data, error } = await insertTresorerieCompat(api, {
      company_id: companyId,
      nature: 'sortie',
      source: 'depense',
      qui_nom: quiNom,
      qui_prenom: quiPrenom,
      categorie,
      type,
      montant,
      date_mouvement: date.toISOString(),
      commentaire: linkedBande ? `[Bande: ${linkedBande.nom}]${commentaire ? ` ${commentaire}` : ''}` : commentaire,
      reference_type: linkedBande ? 'Bande' : 'manuel',
      reference_id: linkedBande ? linkedBande.id : null,
    });

    if (error) return res.status(400).json({ message: error.message });
    return res.status(201).json(mapMouvement(data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.post('/approvisionnements', requirePermission('finance.write'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const quiNom = (req.body.quiNom || '').toString().trim();
    const quiPrenom = (req.body.quiPrenom || '').toString().trim();
    const montant = Number(req.body.montant || 0);
    const commentaire = (req.body.commentaire || '').toString().trim();
    const date = req.body.date ? new Date(req.body.date) : new Date();

    if (!quiNom || !quiPrenom || Number.isNaN(montant) || montant <= 0 || Number.isNaN(date.getTime())) {
      return res.status(400).json({
        message: 'Champs obligatoires: quiNom, quiPrenom, montant (>0), date valide',
      });
    }

    const { data, error } = await insertTresorerieCompat(api, {
      company_id: companyId,
      nature: 'entree',
      source: 'approvisionnement',
      qui_nom: quiNom,
      qui_prenom: quiPrenom,
      categorie: 'caisse',
      type: 'approvisionnement',
      montant,
      date_mouvement: date.toISOString(),
      commentaire,
      reference_type: 'manuel',
    });

    if (error) return res.status(400).json({ message: error.message });
    return res.status(201).json(mapMouvement(data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.put('/mouvements/:id', requirePermission('finance.write'), async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const existing = await api
      .from('tresorerie_mouvements')
      .select('*')
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .maybeSingle();
    if (existing.error) return res.status(500).json({ message: existing.error.message });
    if (!existing.data) return res.status(404).json({ message: 'Transaction non trouvée' });
    if (mouvementLie(existing.data)) {
      return res.status(409).json({ message: 'Ce mouvement est lié à une opération et ne peut pas être modifié dans Finance.' });
    }

    const updates = {};

    if (req.body.montant !== undefined) {
      const montant = Number(req.body.montant);
      if (Number.isNaN(montant) || montant <= 0) return res.status(400).json({ message: 'Montant invalide' });
      updates.montant = montant;
    }
    if (req.body.nature !== undefined) {
      const nature = (req.body.nature || '').toString().trim();
      if (!['entree', 'sortie'].includes(nature)) return res.status(400).json({ message: 'Nature invalide' });
      updates.nature = nature;
    }
    if (req.body.categorie !== undefined) updates.categorie = (req.body.categorie || '').toString().trim();
    if (req.body.type !== undefined) updates.type = (req.body.type || '').toString().trim();
    if (req.body.commentaire !== undefined) updates.commentaire = (req.body.commentaire || '').toString().trim();
    if (req.body.quiNom !== undefined) updates.qui_nom = (req.body.quiNom || '').toString().trim();
    if (req.body.quiPrenom !== undefined) updates.qui_prenom = (req.body.quiPrenom || '').toString().trim();
    if (req.body.date !== undefined) {
      const d = new Date(req.body.date);
      if (Number.isNaN(d.getTime())) return res.status(400).json({ message: 'Date invalide' });
      updates.date_mouvement = d.toISOString();
    }

    // Affectation à une bande : stockée via reference_type/reference_id (utilisée par l'analytique).
    if (req.body.bandeId !== undefined) {
      const bandeId = (req.body.bandeId || '').toString().trim();
      if (bandeId) {
        const bandeRes = await api
          .from('bandes')
          .select('id,nom')
          .eq('company_id', companyId)
          .eq('id', bandeId)
          .maybeSingle();
        if (bandeRes.error) return res.status(400).json({ message: bandeRes.error.message });
        if (!bandeRes.data) return res.status(400).json({ message: 'Bande non trouvée' });
        updates.reference_type = 'Bande';
        updates.reference_id = bandeId;
      } else {
        updates.reference_type = 'manuel';
        updates.reference_id = null;
      }
    }

    if (Object.keys(updates).length === 0) return res.json(mapMouvement(existing.data));

    const updated = await updateTresorerieCompat(api, companyId, req.params.id, updates);
    if (updated.error) return res.status(400).json({ message: updated.error.message });
    if (!updated.data) return res.status(404).json({ message: 'Transaction non trouvée' });
    return res.json(mapMouvement(updated.data));
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

router.delete('/mouvements/:id', requireAdmin, async (req, res) => {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const existing = await api.from('tresorerie_mouvements').select('*').eq('company_id', companyId).eq('id', req.params.id).maybeSingle();
    if (existing.error) return res.status(500).json({ message: existing.error.message });
    if (!existing.data) return res.status(404).json({ message: 'Transaction non trouvée' });
    if (mouvementLie(existing.data)) {
      return res.status(409).json({ message: 'Ce mouvement est lié à une opération et ne peut pas être supprimé dans Finance.' });
    }

    const deleted = await api
      .from('tresorerie_mouvements')
      .delete()
      .eq('company_id', companyId)
      .eq('id', req.params.id)
      .select('id')
      .maybeSingle();

    if (deleted.error) return res.status(500).json({ message: deleted.error.message });
    if (!deleted.data) return res.status(404).json({ message: 'Transaction non trouvée' });
    return res.json({ message: 'Transaction supprimée' });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

async function changerMasquageHistorique(req, res, masquer) {
  try {
    const api = getAdminClient();
    const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);

    const updated = await api
      .from('tresorerie_mouvements')
      .update({ historique_masque: masquer })
      .eq('company_id', companyId)
      .eq('historique_masque', !masquer);

    if (updated.error) return erreurMasquageFinance(res, updated.error);
    return res.json({ message: masquer ? 'Historique des mouvements masqué' : 'Historique des mouvements réaffiché' });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
}

router.post('/mouvements/historique/masquer', requireAdmin, (req, res) => changerMasquageHistorique(req, res, true));
router.post('/mouvements/historique/retablir', requireAdmin, (req, res) => changerMasquageHistorique(req, res, false));
router.delete('/mouvements', requireAdmin, (req, res) => changerMasquageHistorique(req, res, true));

module.exports = router;
