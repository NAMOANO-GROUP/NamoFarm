const express = require('express');
const { getAdminClient } = require('../services/supabase');
const { getCompanyIdForUser } = require('../services/company_scope');
const { lireToutesPages } = require('../services/pagination');
const { requirePermission, requireAdmin, requireRole } = require('../middleware/auth');
const compta = require('../services/compta_calculs');
const { facturePdf } = require('../services/facture_pdf');

const router = express.Router();
const lecture = requirePermission('finance.read');
const ecriture = requirePermission('finance.write');
// Les écritures et les états contiennent les salaires : mêmes accès que le module RH.
router.use(['/ecritures', '/etats', '/grand-livre'], requireRole(['admin', 'gestionnaire_ferme']));

const PARAMETRES_DEFAUT = {
  raison_sociale: '', ifu: '', rccm: '', regime_imposition: '', adresse: '', telephone: '', email: '',
  mentions: '', prefixe_facture: 'FAC', delai_paiement_jours: 0, tva_active: false, taux_tva: 18, date_debut: '',
};

const texte = (value, max = 200) => (typeof value === 'string' ? value.trim().slice(0, max) : '');
const aujourdhui = () => new Date().toISOString().slice(0, 10);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function dateValide(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function refus(status, message) {
  const error = new Error(message);
  error.status = status;
  return error;
}

// Enveloppe commune : entreprise de l'utilisateur et traduction des erreurs de la base.
function route(handler) {
  return async (req, res) => {
    try {
      const api = getAdminClient();
      const companyId = await getCompanyIdForUser(api, req.user.id || req.user._id);
      await handler(req, res, { api, companyId });
    } catch (error) {
      if (['42P01', 'PGRST205', 'PGRST202'].includes(error.code)) {
        return res.status(503).json({ message: 'Exécutez add_comptabilite.sql dans Supabase.' });
      }
      if (error.code === '23505') return res.status(409).json({ message: 'Cet élément existe déjà. Actualisez puis réessayez.' });
      if (['40001', 'P0001'].includes(error.code)) return res.status(409).json({ message: error.message });
      return res.status(error.status || 500).json({ message: error.message });
    }
  };
}

function lire(result) {
  if (result.error) throw Object.assign(new Error(result.error.message), { code: result.error.code });
  return result.data;
}

const tout = async (api, table, companyId, colonnes = '*') => lire(
  await lireToutesPages(() => api.from(table).select(colonnes).eq('company_id', companyId)),
);

async function un(api, table, companyId, id, message) {
  if (!UUID.test(String(id))) throw refus(404, message);
  const row = lire(await api.from(table).select('*').eq('company_id', companyId).eq('id', id).maybeSingle());
  if (!row) throw refus(404, message);
  return row;
}

async function lireParametres(api, companyId) {
  const row = lire(await api.from('compta_parametres').select('valeurs').eq('company_id', companyId).maybeSingle());
  return { ...PARAMETRES_DEFAUT, ...(row?.valeurs || {}) };
}

function periode(req) {
  const debut = req.query.debut || '';
  const fin = req.query.fin || '';
  if ((debut && !dateValide(debut)) || (fin && !dateValide(fin)) || (debut && fin && fin < debut)) {
    throw refus(400, 'Période invalide.');
  }
  return { debut, fin };
}

router.get('/plan', lecture, (_req, res) => res.json({ comptes: compta.PLAN_COMPTABLE, journaux: compta.JOURNAUX }));

router.get('/parametres', lecture, route(async (_req, res, { api, companyId }) => {
  res.json(await lireParametres(api, companyId));
}));

router.put('/parametres', requireAdmin, route(async (req, res, { api, companyId }) => {
  const valeurs = { ...PARAMETRES_DEFAUT };
  for (const [cle, max] of Object.entries({ raison_sociale: 120, ifu: 40, rccm: 60, regime_imposition: 60, adresse: 200, telephone: 40, email: 100, mentions: 500 })) {
    valeurs[cle] = texte(req.body[cle], max);
  }
  valeurs.prefixe_facture = texte(req.body.prefixe_facture, 10) || 'FAC';
  valeurs.tva_active = req.body.tva_active === true;
  valeurs.taux_tva = Number(req.body.taux_tva ?? 18);
  valeurs.delai_paiement_jours = Number(req.body.delai_paiement_jours ?? 0);
  valeurs.date_debut = texte(req.body.date_debut, 10);
  if (!/^[A-Za-z0-9]+$/.test(valeurs.prefixe_facture)
    || !Number.isFinite(valeurs.taux_tva) || valeurs.taux_tva < 0 || valeurs.taux_tva > 100
    || !Number.isInteger(valeurs.delai_paiement_jours) || valeurs.delai_paiement_jours < 0 || valeurs.delai_paiement_jours > 365
    || (valeurs.date_debut && !dateValide(valeurs.date_debut))) {
    throw refus(400, 'Vérifiez le préfixe (lettres et chiffres), le taux de TVA, le délai et la date de début.');
  }
  lire(await api.from('compta_parametres')
    .upsert({ company_id: companyId, valeurs, updated_at: new Date().toISOString() }, { onConflict: 'company_id' }));
  res.json(valeurs);
}));

router.get('/factures', lecture, route(async (_req, res, { api, companyId }) => {
  const factures = await tout(api, 'compta_factures', companyId);
  res.json(factures.sort((a, b) => b.annee - a.annee || b.sequence - a.sequence));
}));

router.post('/factures', ecriture, route(async (req, res, { api, companyId }) => {
  const commande = await un(api, 'commandes', companyId, req.body.commandeId, 'Commande introuvable.');
  if (commande.statut === 'annulee') throw refus(400, 'Une commande annulée ne peut pas être facturée.');
  const parametres = await lireParametres(api, companyId);
  if (!parametres.raison_sociale) throw refus(400, 'Renseignez d’abord le nom de l’entreprise dans les réglages de facturation.');
  const lignes = compta.lignesFacture(commande);
  const taux = parametres.tva_active ? parametres.taux_tva : 0;
  const totaux = compta.totauxFacture(lignes, taux);
  if (totaux.total_ttc <= 0) throw refus(400, 'La commande n’a aucun montant à facturer.');
  let client = commande.client_snapshot || null;
  if (commande.client_id) {
    client = lire(await api.from('clients').select('nom,prenom,telephone,adresse,entreprise')
      .eq('company_id', companyId).eq('id', commande.client_id).maybeSingle()) || client;
  }
  const date = aujourdhui();
  const echeance = new Date(`${date}T00:00:00Z`);
  echeance.setUTCDate(echeance.getUTCDate() + parametres.delai_paiement_jours);
  const nomClient = client?.entreprise || [client?.prenom, client?.nom].filter(Boolean).join(' ') || 'Client comptant';
  const contenu = {
    client: { nom: nomClient, telephone: client?.telephone || '', adresse: client?.adresse || '' },
    vendeur: Object.fromEntries(['raison_sociale', 'ifu', 'rccm', 'regime_imposition', 'adresse', 'telephone', 'email']
      .map((cle) => [cle, parametres[cle]])),
    mentions: parametres.mentions,
    lignes,
  };
  const result = await api.rpc('compta_emettre_facture', {
    p_company_id: companyId,
    p_prefixe: parametres.prefixe_facture,
    p_facture: { commande_id: commande.id, date_facture: date, date_echeance: echeance.toISOString().slice(0, 10), contenu, taux_tva: taux, ...totaux },
  });
  if (result.error?.code === '23505') throw refus(409, 'Cette commande a déjà une facture.');
  res.status(201).json(lire(result));
}));

router.post('/factures/:id/annuler', requireAdmin, route(async (req, res, { api, companyId }) => {
  const motif = texte(req.body.motif);
  if (!motif) throw refus(400, 'Indiquez le motif de l’annulation.');
  await un(api, 'compta_factures', companyId, req.params.id, 'Facture introuvable.');
  const row = lire(await api.from('compta_factures')
    .update({ statut: 'annulee', motif_annulation: motif, annulee_le: new Date().toISOString() })
    .eq('company_id', companyId).eq('id', req.params.id).eq('statut', 'emise').select('*').maybeSingle());
  if (!row) throw refus(409, 'Cette facture est déjà annulée.');
  res.json(row);
}));

router.get('/factures/:id/pdf', lecture, route(async (req, res, { api, companyId }) => {
  const facture = await un(api, 'compta_factures', companyId, req.params.id, 'Facture introuvable.');
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="${facture.numero}.pdf"`);
  facturePdf(facture, res);
}));

// Créances (factures non encaissées), commandes à facturer et dettes fournisseurs.
router.get('/suivi', lecture, route(async (_req, res, { api, companyId }) => {
  const [factures, commandes, dettes, reglements] = await Promise.all([
    tout(api, 'compta_factures', companyId),
    tout(api, 'commandes', companyId),
    tout(api, 'compta_dettes', companyId),
    tout(api, 'compta_reglements', companyId),
  ]);
  const jour = aujourdhui();
  const parId = new Map(commandes.map((c) => [c.id, c]));
  const emises = factures.filter((f) => f.statut === 'emise');
  const creances = emises.filter((f) => parId.get(f.commande_id)?.statut !== 'payee').map((f) => {
    const commande = parId.get(f.commande_id);
    const montant = commande ? compta.totauxFacture(compta.lignesFacture(commande), 0).total_ttc : 0;
    let alerte = '';
    if (!commande || commande.statut === 'annulee') alerte = 'Commande annulée ou supprimée : annulez la facture.';
    else if (montant !== Number(f.total_ttc)) alerte = 'La commande a été modifiée depuis la facture.';
    return {
      facture_id: f.id, numero: f.numero, client: f.contenu?.client?.nom || '', montant: Number(f.total_ttc),
      date_facture: f.date_facture, date_echeance: f.date_echeance, en_retard: f.date_echeance < jour, alerte,
    };
  }).sort((a, b) => a.date_echeance.localeCompare(b.date_echeance));
  const facturees = new Set(emises.map((f) => f.commande_id));
  const aFacturer = commandes.filter((c) => c.statut !== 'annulee' && !facturees.has(c.id)).map((c) => ({
    commande_id: c.id,
    client: [c.client_snapshot?.prenom, c.client_snapshot?.nom].filter(Boolean).join(' '),
    montant: compta.totauxFacture(compta.lignesFacture(c), 0).total_ttc,
    statut: c.statut,
    date: String(c.created_at || '').slice(0, 10),
  })).filter((c) => c.montant > 0).sort((a, b) => b.date.localeCompare(a.date));
  const listeDettes = dettes.filter((d) => d.statut !== 'annulee').map((d) => {
    const regle = reglements.filter((r) => r.dette_id === d.id).reduce((s, r) => s + Math.round(Number(r.montant) * 100), 0) / 100;
    const reste = Math.round((Number(d.montant) - regle) * 100) / 100;
    return { ...d, montant: Number(d.montant), regle, reste, en_retard: reste > 0 && d.date_echeance < jour };
  }).sort((a, b) => a.date_echeance.localeCompare(b.date_echeance));
  res.json({ creances, a_facturer: aFacturer, dettes: listeDettes });
}));

router.post('/dettes', ecriture, route(async (req, res, { api, companyId }) => {
  const dette = {
    company_id: companyId,
    fournisseur: texte(req.body.fournisseur, 120),
    libelle: texte(req.body.libelle),
    piece: texte(req.body.piece, 60),
    montant: Number(req.body.montant),
    date_dette: req.body.date_dette,
    date_echeance: req.body.date_echeance || req.body.date_dette,
    compte_charge: String(req.body.compte_charge || '605'),
  };
  if (!dette.fournisseur || !dette.libelle || !Number.isFinite(dette.montant) || dette.montant <= 0
    || !dateValide(dette.date_dette) || !dateValide(dette.date_echeance) || dette.date_echeance < dette.date_dette
    || !compta.LIBELLES.has(dette.compte_charge) || !/^[236]/.test(dette.compte_charge)) {
    throw refus(400, 'Vérifiez le fournisseur, l’objet, le montant, les dates et le compte.');
  }
  res.status(201).json(lire(await api.from('compta_dettes').insert(dette).select('*').single()));
}));

router.post('/dettes/:id/annuler', requireAdmin, route(async (req, res, { api, companyId }) => {
  await un(api, 'compta_dettes', companyId, req.params.id, 'Dette introuvable.');
  const reglements = lire(await api.from('compta_reglements').select('id')
    .eq('company_id', companyId).eq('dette_id', req.params.id));
  if (reglements.length) throw refus(409, 'Une dette déjà réglée en partie ne peut pas être annulée.');
  lire(await api.from('compta_dettes').update({ statut: 'annulee' }).eq('company_id', companyId).eq('id', req.params.id));
  res.json({ message: 'Dette annulée' });
}));

// Saisie par l'utilisateur uniquement : enregistre la sortie de caisse correspondante.
router.post('/dettes/:id/reglements', ecriture, route(async (req, res, { api, companyId }) => {
  const dette = await un(api, 'compta_dettes', companyId, req.params.id, 'Dette introuvable.');
  const montant = Number(req.body.montant);
  const date = req.body.date || aujourdhui();
  if (!Number.isFinite(montant) || montant <= 0 || !dateValide(date) || date > aujourdhui()) {
    throw refus(400, 'Montant ou date de règlement invalide.');
  }
  const result = await api.rpc('compta_regler_dette', {
    p_company_id: companyId,
    p_dette_id: dette.id,
    p_montant: montant,
    p_date: date,
    p_finance: {
      nature: 'sortie', source: 'reglement_dette', qui_nom: req.user.nom || '', qui_prenom: req.user.prenom || '',
      categorie: 'TRANSVERSE', type: dette.fournisseur, montant, date_mouvement: `${date}T12:00:00Z`,
      commentaire: `Règlement ${dette.fournisseur} - ${dette.libelle}`,
      reference_type: 'Dette', reference_id: dette.id, externe_cle: `dette:${dette.id}:reglement:${Date.now()}`,
    },
  });
  res.status(201).json(lire(result));
}));

router.get('/ecritures', lecture, route(async (_req, res, { api, companyId }) => {
  const ecritures = await tout(api, 'compta_ecritures', companyId);
  res.json(ecritures.sort((a, b) => b.date_ecriture.localeCompare(a.date_ecriture) || (b.numero || 0) - (a.numero || 0)));
}));

async function paiesValidees(api, companyId) {
  try {
    const [paies, employes] = await Promise.all([
      tout(api, 'rh_paies', companyId),
      tout(api, 'rh_employes', companyId, 'id,nom,prenom'),
    ]);
    const noms = new Map(employes.map((e) => [e.id, `${e.prenom} ${e.nom}`]));
    return paies.map((p) => ({ ...p, employe_nom: noms.get(p.employe_id) }));
  } catch (error) {
    // Le module RH est facultatif.
    if (['42P01', 'PGRST205'].includes(error.code)) return [];
    throw error;
  }
}

router.post('/ecritures/proposer', ecriture, route(async (_req, res, { api, companyId }) => {
  const [parametres, factures, mouvements, dettes, paies, existantes] = await Promise.all([
    lireParametres(api, companyId),
    tout(api, 'compta_factures', companyId),
    tout(api, 'tresorerie_mouvements', companyId),
    tout(api, 'compta_dettes', companyId),
    paiesValidees(api, companyId),
    tout(api, 'compta_ecritures', companyId),
  ]);
  const { propositions, ignorees } = compta.proposerEcritures({ factures, mouvements, dettes, paies, existantes, parametres });
  const plan = compta.comparerEcritures(existantes, propositions);
  if (plan.aCreer.length) {
    lire(await api.from('compta_ecritures').insert(plan.aCreer.map((p) => ({ ...p, company_id: companyId }))));
  }
  for (const { id, revision, ...proposition } of plan.aModifier) {
    lire(await api.from('compta_ecritures')
      .update({ ...proposition, revision: revision + 1, updated_at: new Date().toISOString() })
      .eq('company_id', companyId).eq('id', id).eq('revision', revision).eq('statut', 'brouillon'));
  }
  for (const id of plan.aSupprimer) {
    lire(await api.from('compta_ecritures').delete()
      .eq('company_id', companyId).eq('id', id).eq('statut', 'brouillon').eq('modifiee', false));
  }
  res.json({
    creees: plan.aCreer.length, modifiees: plan.aModifier.length, supprimees: plan.aSupprimer.length,
    ecarts: plan.ecarts, ignorees,
  });
}));

function saisieEcriture(body) {
  const lignes = compta.normaliserLignes(body.lignes);
  const libelle = texte(body.libelle);
  if (!libelle || !dateValide(body.date_ecriture) || !Object.hasOwn(compta.JOURNAUX, body.journal) || !lignes) {
    throw refus(400, 'Indiquez le journal, la date, le libellé et des lignes équilibrées (total débit = total crédit).');
  }
  return { journal: body.journal, date_ecriture: body.date_ecriture, libelle, piece: texte(body.piece, 60), lignes };
}

router.post('/ecritures', ecriture, route(async (req, res, { api, companyId }) => {
  const row = { ...saisieEcriture(req.body), company_id: companyId, modifiee: true };
  res.status(201).json(lire(await api.from('compta_ecritures').insert(row).select('*').single()));
}));

async function changerEcriture(api, companyId, req, changements, statut) {
  const actuelle = await un(api, 'compta_ecritures', companyId, req.params.id, 'Écriture introuvable.');
  const row = actuelle.statut === statut && actuelle.revision === req.body.revision
    ? lire(await api.from('compta_ecritures')
      .update({ ...changements, revision: actuelle.revision + 1, updated_at: new Date().toISOString() })
      .eq('company_id', companyId).eq('id', actuelle.id).eq('revision', actuelle.revision).eq('statut', statut)
      .select('*').maybeSingle())
    : null;
  if (!row) throw refus(409, 'L’écriture a changé ou n’est plus modifiable. Actualisez puis réessayez.');
  return row;
}

router.put('/ecritures/:id', ecriture, route(async (req, res, { api, companyId }) => {
  res.json(await changerEcriture(api, companyId, req, { ...saisieEcriture(req.body), modifiee: true }, 'brouillon'));
}));

router.post('/ecritures/:id/ignorer', ecriture, route(async (req, res, { api, companyId }) => {
  res.json(await changerEcriture(api, companyId, req, { statut: 'ignoree' }, 'brouillon'));
}));

router.post('/ecritures/:id/retablir', ecriture, route(async (req, res, { api, companyId }) => {
  res.json(await changerEcriture(api, companyId, req, { statut: 'brouillon' }, 'ignoree'));
}));

router.post('/ecritures/valider', ecriture, route(async (req, res, { api, companyId }) => {
  const demandes = req.body.ecritures;
  if (!Array.isArray(demandes) || !demandes.length || demandes.length > 500
    || demandes.some((d) => !UUID.test(String(d?.id)) || !Number.isInteger(d?.revision))) {
    throw refus(400, 'Aucune écriture à valider.');
  }
  let validees = 0;
  for (const demande of demandes) {
    const result = await api.rpc('compta_valider_ecriture', {
      p_company_id: companyId, p_id: demande.id, p_revision: demande.revision, p_auteur: req.user.email || '',
    });
    if (result.error && validees) throw refus(409, `${validees} écriture(s) validée(s), puis : ${result.error.message}`);
    lire(result);
    validees += 1;
  }
  res.json({ validees });
}));

// Correction d'une écriture validée : on prépare l'écriture inverse, à valider.
router.post('/ecritures/:id/contrepasser', ecriture, route(async (req, res, { api, companyId }) => {
  const source = await un(api, 'compta_ecritures', companyId, req.params.id, 'Écriture introuvable.');
  if (source.statut !== 'validee') throw refus(400, 'Seule une écriture validée se contre-passe.');
  const result = await api.from('compta_ecritures').insert({
    company_id: companyId, journal: source.journal, date_ecriture: aujourdhui(), piece: source.piece,
    libelle: `Contre-passation n°${source.numero} - ${source.libelle}`.slice(0, 200),
    origine_cle: `contrepassation:${source.id}`, modifiee: true, lignes: compta.inverserLignes(source.lignes),
  }).select('*').single();
  if (result.error?.code === '23505') throw refus(409, 'Cette écriture a déjà une contre-passation.');
  res.status(201).json(lire(result));
}));

router.get('/etats', lecture, route(async (req, res, { api, companyId }) => {
  const { debut, fin } = periode(req);
  const ecritures = await tout(api, 'compta_ecritures', companyId);
  res.json({
    balance: compta.balance(ecritures, debut, fin),
    compte_resultat: compta.compteResultat(ecritures, debut, fin),
    sig: compta.soldesGestion(ecritures, debut, fin),
    bilan: compta.bilan(ecritures, fin),
    brouillons: ecritures.filter((e) => e.statut === 'brouillon').length,
  });
}));

router.get('/grand-livre', lecture, route(async (req, res, { api, companyId }) => {
  const { debut, fin } = periode(req);
  const compte = String(req.query.compte || '');
  if (!compta.LIBELLES.has(compte)) throw refus(400, 'Compte inconnu.');
  res.json(compta.grandLivre(await tout(api, 'compta_ecritures', companyId), compte, debut, fin));
}));

module.exports = router;
