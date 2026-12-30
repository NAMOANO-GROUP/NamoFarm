const express = require('express');
const { getAdminClient } = require('../services/supabase');
const { getCompanyIdForUser } = require('../services/company_scope');
const { lireToutesPages } = require('../services/pagination');
const { requireRole } = require('../middleware/auth');
const { PARAMETRES_DEFAUT, calculerPaie, calculerSoldes, moisAPreparer } = require('../services/rh_calculs');

const router = express.Router();
router.use(requireRole(['admin', 'gestionnaire_ferme']));

function dateValide(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(date.getTime()) && date.getUTCFullYear() > 0 && date.toISOString().slice(0, 10) === value;
}

function montant(value) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > 999999999999.99) return null;
  const centimes = Math.round(value * 100);
  return Math.abs(value * 100 - centimes) < 0.00001 ? centimes / 100 : null;
}

function erreur(res, error) {
  if (['42P01', 'PGRST205'].includes(error.code)) {
    return res.status(503).json({ message: 'Exécutez add_rh_personnel_paie.sql dans Supabase.' });
  }
  if (error.code === '23505') return res.status(409).json({ message: 'Une paie existe déjà pour ce salarié et ce mois.' });
  return res.status(500).json({ message: error.message });
}

const revisionValide = (value) => Number.isSafeInteger(value) && value >= 1 && value < 2147483647;

async function company(req) {
  const api = getAdminClient();
  return { api, companyId: await getCompanyIdForUser(api, req.user.id || req.user._id) };
}

router.get('/employes', async (req, res) => {
  try {
    const { api, companyId } = await company(req);
    const result = await lireToutesPages(() => api.from('rh_employes').select('*').eq('company_id', companyId));
    if (result.error) return erreur(res, result.error);
    return res.json(result.data.sort((a, b) => a.nom.localeCompare(b.nom, 'fr') || a.prenom.localeCompare(b.prenom, 'fr')));
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

const aujourdhui = () => new Date().toISOString().slice(0, 10);
const texte = (value) => (typeof value === 'string' ? value.trim() : '');

// Renvoie les colonnes d'une fiche salarié, ou null si une valeur est invalide.
function fiche(body) {
  const nom = texte(body.nom);
  const prenom = texte(body.prenom);
  const base = body.salaire_base == null ? null : montant(body.salaire_base);
  const primes = montant(body.primes_fixes ?? 0);
  const retenues = montant(body.retenues_fixes ?? 0);
  const charges = body.charges ?? 0;
  const sortie = body.date_sortie || null;
  if (!nom || !prenom || !dateValide(body.date_embauche)
    || (body.salaire_base != null && base === null) || primes === null || retenues === null
    || (base !== null && retenues > base + primes)
    || !Number.isInteger(charges) || charges < 0 || charges > 20
    || (sortie && (!dateValide(sortie) || sortie < body.date_embauche))) return null;
  return {
    nom, prenom, date_embauche: body.date_embauche, poste: texte(body.poste), telephone: texte(body.telephone),
    salaire_base: base, primes_fixes: primes, retenues_fixes: retenues, charges, cadre: body.cadre === true,
    date_sortie: sortie,
  };
}
const FICHE_INVALIDE = 'Nom, prénom et date d’embauche sont obligatoires ; vérifiez les montants et la date de sortie.';

// La préparation automatique commence au mois où le salaire est renseigné, sans recréer le passé.
function debutPaie(colonnes, existant) {
  if (colonnes.salaire_base === null) return null;
  if (existant?.paie_depuis) return existant.paie_depuis;
  const depart = colonnes.date_embauche > aujourdhui() ? colonnes.date_embauche : aujourdhui();
  return `${depart.slice(0, 7)}-01`;
}

async function parametres(api, companyId) {
  const result = await api.from('rh_parametres').select('*').eq('company_id', companyId).maybeSingle();
  if (result.error) return { error: result.error };
  return { valeurs: { ...PARAMETRES_DEFAUT, ...result.data?.valeurs }, verifie: result.data?.verifie === true };
}

async function lireEmploye(api, companyId, id) {
  return api.from('rh_employes').select('*').eq('company_id', companyId).eq('id', id).maybeSingle();
}

router.post('/employes', async (req, res) => {
  try {
    const colonnes = fiche(req.body);
    if (!colonnes) return res.status(400).json({ message: FICHE_INVALIDE });
    const { api, companyId } = await company(req);
    const result = await api.from('rh_employes').insert({
      company_id: companyId, ...colonnes, paie_depuis: debutPaie(colonnes),
    }).select('*').single();
    if (result.error) return erreur(res, result.error);
    return res.status(201).json(result.data);
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

router.put('/employes/:id', async (req, res) => {
  try {
    const colonnes = fiche(req.body);
    if (!colonnes || !revisionValide(req.body.revision)) return res.status(400).json({ message: FICHE_INVALIDE });
    const { api, companyId } = await company(req);
    const existant = await lireEmploye(api, companyId, req.params.id);
    if (existant.error) return erreur(res, existant.error);
    const result = await api.from('rh_employes').update({
      ...colonnes, paie_depuis: debutPaie(colonnes, existant.data),
      updated_at: new Date().toISOString(), revision: req.body.revision + 1,
    }).eq('company_id', companyId).eq('id', req.params.id).eq('revision', req.body.revision).select('*').maybeSingle();
    if (result.error) return erreur(res, result.error);
    if (!result.data) return res.status(409).json({ message: 'Dossier introuvable ou modifié. Actualisez puis réessayez.' });
    return res.json(result.data);
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

router.get('/employes/:id/paies', async (req, res) => {
  try {
    const { api, companyId } = await company(req);
    const result = await lireToutesPages(() => api.from('rh_paies').select('*').eq('company_id', companyId).eq('employe_id', req.params.id));
    if (result.error) return erreur(res, result.error);
    if (!result.data.length) return res.json([]);
    const employe = await lireEmploye(api, companyId, req.params.id);
    if (employe.error) return erreur(res, employe.error);
    const reglages = await parametres(api, companyId);
    if (reglages.error) return erreur(res, reglages.error);
    // Les brouillons suivent les taux courants ; une paie validée reste figée.
    return res.json(result.data.sort((a, b) => b.mois.localeCompare(a.mois)).map((paie) => (
      paie.statut === 'validee'
        ? { ...paie, net: Number(paie.salaire_base) + Number(paie.primes) - Number(paie.retenues) - Number(paie.cnss_salariale) - Number(paie.iuts) }
        : { ...paie, ...calculerPaie(paie, employe.data, reglages.valeurs), taux_confirmes: reglages.verifie }
    )));
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

router.post('/employes/:id/paies', async (req, res) => {
  try {
    const { mois } = req.body;
    const base = montant(req.body.salaire_base);
    const primes = montant(req.body.primes);
    const retenues = montant(req.body.retenues);
    if (!dateValide(mois) || !mois.endsWith('-01') || base === null || primes === null || retenues === null || retenues > base + primes) {
      return res.status(400).json({ message: 'Mois ou montants invalides : vérifiez la base, les primes et les retenues.' });
    }
    const { api, companyId } = await company(req);
    const result = await api.from('rh_paies').insert({
      company_id: companyId, employe_id: req.params.id, mois, salaire_base: base, primes, retenues,
    }).select('*').single();
    if (result.error?.code === '23503') return res.status(404).json({ message: 'Salarié introuvable.' });
    if (result.error) return erreur(res, result.error);
    return res.status(201).json(result.data);
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

router.put('/employes/:id/paies/:paieId', async (req, res) => {
  try {
    const base = montant(req.body.salaire_base);
    const primes = montant(req.body.primes);
    const retenues = montant(req.body.retenues);
    if (base === null || primes === null || retenues === null || retenues > base + primes || !revisionValide(req.body.revision)) {
      return res.status(400).json({ message: 'Montants ou révision invalides.' });
    }
    const { api, companyId } = await company(req);
    const valeurs = { salaire_base: base, primes, retenues };
    if (req.body.valider === true) {
      const employe = await lireEmploye(api, companyId, req.params.id);
      if (employe.error) return erreur(res, employe.error);
      if (!employe.data) return res.status(404).json({ message: 'Salarié introuvable.' });
      const reglages = await parametres(api, companyId);
      if (reglages.error) return erreur(res, reglages.error);
      if (!reglages.verifie) return res.status(409).json({ message: 'Confirmez d’abord les taux CNSS et IUTS dans les paramètres RH.' });
      const { net, ...cotisations } = calculerPaie(valeurs, employe.data, reglages.valeurs);
      if (net < 0) return res.status(400).json({ message: 'Le net à payer serait négatif : réduisez les retenues.' });
      if (net !== req.body.net_attendu) return res.status(409).json({ message: 'Le calcul a changé. Actualisez puis vérifiez la paie.' });
      Object.assign(valeurs, cotisations, { statut: 'validee' });
    }
    const result = await api.from('rh_paies').update({
      ...valeurs, revision: req.body.revision + 1, updated_at: new Date().toISOString(),
    }).eq('company_id', companyId).eq('employe_id', req.params.id).eq('id', req.params.paieId)
      .eq('statut', 'brouillon').eq('revision', req.body.revision).select('*').maybeSingle();
    if (result.error) return erreur(res, result.error);
    if (!result.data) return res.status(409).json({ message: 'Paie déjà validée ou modifiée. Actualisez puis réessayez.' });
    return res.json(result.data);
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

// Appelée à l'ouverture de l'écran RH : crée les brouillons manquants, sans paiement ni écriture financière.
router.post('/automatique', async (req, res) => {
  try {
    const { api, companyId } = await company(req);
    const employes = await lireToutesPages(() => api.from('rh_employes').select('*').eq('company_id', companyId));
    if (employes.error) return erreur(res, employes.error);
    const paies = await lireToutesPages(() => api.from('rh_paies').select('*').eq('company_id', companyId));
    if (paies.error) return erreur(res, paies.error);
    const existantes = new Set(paies.data.map((p) => `${p.employe_id}|${p.mois}`));
    let creees = 0;
    for (const employe of employes.data) {
      for (const mois of moisAPreparer(employe, aujourdhui())) {
        if (existantes.has(`${employe.id}|${mois}`)) continue;
        const result = await api.from('rh_paies').insert({
          company_id: companyId, employe_id: employe.id, mois, salaire_base: Number(employe.salaire_base),
          primes: Number(employe.primes_fixes), retenues: Number(employe.retenues_fixes),
        }).select('*').single();
        if (result.error && result.error.code !== '23505') return erreur(res, result.error);
        if (!result.error) creees += 1;
      }
    }
    return res.json({ creees });
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

router.get('/parametres', async (req, res) => {
  try {
    const { api, companyId } = await company(req);
    const reglages = await parametres(api, companyId);
    if (reglages.error) return erreur(res, reglages.error);
    return res.json(reglages);
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

function parametresValides(v) {
  const taux = (n) => typeof n === 'number' && n >= 0 && n <= 100;
  return !!v && [v.cnss_salarie, v.cnss_employeur, v.cnss_deductible_max, v.abattement_cadre, v.abattement_non_cadre].every(taux)
    && montant(v.cnss_plafond) !== null
    && Array.isArray(v.reductions_charges) && v.reductions_charges.length > 0 && v.reductions_charges.every(taux)
    && Array.isArray(v.tranches) && v.tranches.length > 0
    && v.tranches.every((t, i) => taux(t?.taux) && (i === v.tranches.length - 1
      ? t.jusqua === null
      : montant(t.jusqua) !== null && t.jusqua > (i ? v.tranches[i - 1].jusqua : 0)))
    && Array.isArray(v.jours_feries) && v.jours_feries.every(dateValide);
}

router.put('/parametres', async (req, res) => {
  try {
    const { valeurs } = req.body;
    if (!parametresValides(valeurs)) return res.status(400).json({ message: 'Taux, tranches ou jours fériés invalides.' });
    const { api, companyId } = await company(req);
    const propres = Object.fromEntries(Object.keys(PARAMETRES_DEFAUT).map((cle) => [cle, valeurs[cle]]));
    const result = await api.from('rh_parametres').upsert({
      company_id: companyId, valeurs: propres, verifie: req.body.verifie === true, updated_at: new Date().toISOString(),
    }).select('*').single();
    if (result.error) return erreur(res, result.error);
    return res.json({ valeurs: propres, verifie: result.data.verifie });
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

async function dossierConges(api, companyId, employeId) {
  const employe = await lireEmploye(api, companyId, employeId);
  if (employe.error || !employe.data) return { error: employe.error, employe: null };
  const journal = await lireToutesPages(() => api.from('rh_evenements').select('*').eq('company_id', companyId).eq('employe_id', employeId));
  if (journal.error) return { error: journal.error };
  const reglages = await parametres(api, companyId);
  if (reglages.error) return { error: reglages.error };
  return { employe: employe.data, journal: journal.data, feries: reglages.valeurs.jours_feries };
}

const evenementsActifs = (journal) => {
  const annules = new Set(journal.filter((e) => e.type === 'annulation').map((e) => e.annule_id));
  return journal.filter((e) => e.type !== 'annulation' && !annules.has(e.id));
};

router.get('/employes/:id/conges', async (req, res) => {
  try {
    const { api, companyId } = await company(req);
    const dossier = await dossierConges(api, companyId, req.params.id);
    if (dossier.error) return erreur(res, dossier.error);
    if (!dossier.employe) return res.status(404).json({ message: 'Salarié introuvable.' });
    const { manque, ...soldes } = calculerSoldes(dossier.employe, dossier.journal, dossier.feries, aujourdhui());
    return res.json({ ...soldes, evenements: evenementsActifs(dossier.journal).sort((a, b) => b.date_debut.localeCompare(a.date_debut)) });
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
});

// Ajoute une ligne au journal après vérification que le solde ne devient pas négatif.
async function inscrire(req, res, preparer) {
  try {
    const { api, companyId } = await company(req);
    const dossier = await dossierConges(api, companyId, req.params.id);
    if (dossier.error) return erreur(res, dossier.error);
    if (!dossier.employe) return res.status(404).json({ message: 'Salarié introuvable.' });
    const { ligne, refus } = preparer(dossier);
    if (refus) return res.status(400).json({ message: refus });
    const calculer = (journal) => calculerSoldes(dossier.employe, journal, dossier.feries, aujourdhui()).manque;
    if (calculer([...dossier.journal, { ...ligne, id: 'nouveau' }]) > calculer(dossier.journal)) {
      return res.status(400).json({ message: 'Solde insuffisant : un solde négatif est interdit.' });
    }
    const result = await api.from('rh_evenements').insert({
      ...ligne, company_id: companyId, employe_id: req.params.id,
      seq: dossier.journal.reduce((max, e) => Math.max(max, e.seq), 0) + 1,
    }).select('*').single();
    if (result.error?.code === '23505') return res.status(409).json({ message: 'Une autre saisie vient d’être faite. Réessayez.' });
    if (result.error) return erreur(res, result.error);
    return res.status(201).json(result.data);
  } catch (error) {
    return res.status(500).json({ message: error.message });
  }
}

router.post('/employes/:id/evenements', (req, res) => inscrire(req, res, ({ employe, journal }) => {
  const { type, date_debut: debut } = req.body;
  const fin = req.body.date_fin || debut;
  if (!['conge', 'rtt', 'absence_non_payee', 'dimanche_travaille'].includes(type) || !dateValide(debut) || !dateValide(fin)
    || fin < debut || Date.parse(fin) - Date.parse(debut) > 365 * 86400000) return { refus: 'Type ou dates invalides.' };
  if (debut < employe.date_embauche || (employe.date_sortie && fin > employe.date_sortie)) {
    return { refus: 'Les dates sont hors de la période d’emploi.' };
  }
  const dimanche = type === 'dimanche_travaille';
  if (dimanche && (debut !== fin || new Date(`${debut}T00:00:00Z`).getUTCDay() !== 0 || debut > aujourdhui())) {
    return { refus: 'Choisissez un dimanche déjà travaillé.' };
  }
  const chevauche = evenementsActifs(journal).some((e) => (e.type === 'dimanche_travaille') === dimanche
    && e.date_debut <= fin && debut <= e.date_fin);
  if (chevauche) return { refus: 'Une saisie existe déjà sur ces dates.' };
  return { ligne: { type, date_debut: debut, date_fin: fin } };
}));

router.post('/employes/:id/evenements/:eventId/annuler', (req, res) => inscrire(req, res, ({ journal }) => {
  const cible = evenementsActifs(journal).find((e) => e.id === req.params.eventId);
  if (!cible) return { refus: 'Saisie introuvable ou déjà annulée.' };
  return { ligne: { type: 'annulation', annule_id: cible.id, date_debut: cible.date_debut, date_fin: cible.date_fin } };
}));

module.exports = router;
