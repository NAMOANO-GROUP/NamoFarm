const test = require('node:test');
const assert = require('node:assert/strict');
const c = require('../services/compta_calculs');

const commande = {
  id: 'c1', montant_total: 12000,
  produits: [{ nom: 'Poulet', quantite: 4, prixUnitaire: 2500 }],
  livraisons: [{ fraisLivraison: 2000 }],
};
const facture = (extra = {}) => {
  const lignes = c.lignesFacture(commande);
  return { id: 'f1', numero: 'FAC-2026-0001', commande_id: 'c1', date_facture: '2026-03-01', statut: 'emise', contenu: { lignes }, ...c.totauxFacture(lignes, 0), ...extra };
};
const vente = { id: 'm1', nature: 'entree', source: 'vente', montant: 12000, date_mouvement: '2026-03-02T10:00:00Z', reference_type: 'Commande', reference_id: 'c1' };
const comptes = (entry) => Object.fromEntries(entry.lignes.map((l) => [l.compte, l.debit || -l.credit]));
const parOrigine = (result) => Object.fromEntries(result.propositions.map((p) => [p.origine_cle, comptes(p)]));
const validees = (result) => result.propositions.map((p, i) => ({ ...p, id: `e${i}`, statut: 'validee', numero: i + 1 }));

test('facture : livraison incluse et TVA extraite du prix payé', () => {
  assert.deepEqual(c.lignesFacture(commande).map((l) => l.montant), [10000, 2000]);
  assert.deepEqual(c.totauxFacture(c.lignesFacture(commande), 18), { total_ht: 10169, montant_tva: 1831, total_ttc: 12000 });
});

test('vente facturée : le produit n’est compté qu’une fois', () => {
  const result = c.proposerEcritures({ factures: [facture()], mouvements: [vente] });
  assert.deepEqual(parOrigine(result), {
    'facture:f1': { 411: 12000, 702: -10000, 707: -2000 },
    'mouvement:m1': { 571: 12000, 411: -12000 },
  });
});

test('vente au comptant validée puis facturée : pas de double produit', () => {
  const comptant = c.proposerEcritures({ mouvements: [vente] });
  assert.deepEqual(parOrigine(comptant), { 'mouvement:m1': { 571: 12000, 702: -12000 } });
  const apres = c.proposerEcritures({ factures: [facture()], mouvements: [vente], existantes: validees(comptant) });
  assert.equal(apres.propositions.some((p) => p.origine_cle === 'facture:f1'), false);
  assert.equal(apres.ignorees.length, 1);
});

test('TVA active : une vente sans facture n’est pas comptabilisée', () => {
  const result = c.proposerEcritures({ mouvements: [vente], parametres: { tva_active: true } });
  assert.equal(result.propositions.length, 0);
  assert.equal(result.ignorees.length, 1);
});

test('facture annulée après validation : contre-passation proposée', () => {
  const avant = c.proposerEcritures({ factures: [facture()] });
  const apres = c.proposerEcritures({ factures: [facture({ statut: 'annulee', annulee_le: '2026-03-05T00:00:00Z' })], existantes: validees(avant) });
  assert.deepEqual(parOrigine(apres)['facture:f1:annulation'], { 411: -12000, 702: 10000, 707: 2000 });
  assert.equal(c.comparerEcritures(validees(avant), apres.propositions).ecarts.length, 0);
});

test('synchronisation : seuls les brouillons non retouchés sont actualisés ou retirés', () => {
  const { propositions } = c.proposerEcritures({ mouvements: [vente] });
  const changees = c.proposerEcritures({ mouvements: [{ ...vente, montant: 9000 }] }).propositions;
  const brouillon = { ...propositions[0], id: 'e1', revision: 1, statut: 'brouillon', modifiee: false };
  assert.equal(c.comparerEcritures([brouillon], propositions).aCreer.length, 0);
  assert.equal(c.comparerEcritures([brouillon], changees).aModifier.length, 1);
  assert.deepEqual(c.comparerEcritures([brouillon], []).aSupprimer, ['e1']);
  for (const protege of [{ ...brouillon, modifiee: true }, { ...brouillon, statut: 'ignoree' }, { ...brouillon, statut: 'validee' }]) {
    const plan = c.comparerEcritures([protege], changees);
    assert.equal(plan.aCreer.length + plan.aModifier.length + plan.aSupprimer.length, 0);
    assert.equal(plan.ecarts.length, protege.statut === 'validee' ? 1 : 0);
  }
});

test('paie validée : la dépense de salaire solde la dette sans doubler la charge', () => {
  const paie = { id: 'p1', statut: 'validee', mois: '2026-03-01', salaire_base: 100000, primes: 0, retenues: 0, cnss_salariale: 5500, cnss_patronale: 16000, iuts: 4500 };
  const depense = { id: 'm2', nature: 'sortie', source: 'depense', type: 'Salaire Prime etc', montant: 90000, date_mouvement: '2026-03-31' };
  const result = parOrigine(c.proposerEcritures({ paies: [paie], mouvements: [depense] }));
  assert.deepEqual(result['paie:p1'], { 661: 100000, 664: 16000, 422: -90000, 431: -21500, 447: -4500 });
  assert.deepEqual(result['mouvement:m2'], { 422: 90000, 571: -90000 });
});

test('états : bilan équilibré, SIG cohérents avec le compte de résultat', () => {
  const ecriture = (date, debit, credit, montant) => ({
    statut: 'validee', date_ecriture: date, journal: 'OD',
    lignes: c.normaliserLignes([{ compte: debit, debit: montant }, { compte: credit, credit: montant }]),
  });
  const ecritures = [
    ecriture('2025-12-31', '571', '462', 50000),
    ecriture('2026-01-10', '411', '702', 100000),
    ecriture('2026-01-11', '602', '571', 40000),
    ecriture('2026-01-12', '661', '422', 20000),
    ecriture('2026-01-13', '681', '281', 5000),
    ecriture('2026-01-14', '671', '571', 1000),
    { ...ecriture('2026-01-15', '571', '702', 999), statut: 'brouillon' },
  ];
  const sig = Object.fromEntries(c.soldesGestion(ecritures, '2026-01-01', '2026-12-31').map((s) => [s.code, s.montant]));
  assert.equal(sig.chiffre_affaires, 100000);
  assert.equal(sig.valeur_ajoutee, 60000);
  assert.equal(sig.ebe, 40000);
  assert.equal(sig.resultat_exploitation, 35000);
  assert.equal(sig.resultat_net, 34000);
  assert.equal(c.compteResultat(ecritures, '2026-01-01', '2026-12-31').resultat, 34000);
  const bilan = c.bilan(ecritures, '2026-12-31');
  assert.equal(bilan.total_actif, bilan.total_passif);
  assert.equal(c.grandLivre(ecritures, '571', '2026-01-01').report, 50000);
  assert.equal(c.grandLivre(ecritures, '571', '2026-01-01').solde, 9000);
});

test('écriture déséquilibrée ou compte inconnu refusés', () => {
  assert.equal(c.normaliserLignes([{ compte: '571', debit: 10 }, { compte: '702', credit: 9 }]), null);
  assert.equal(c.normaliserLignes([{ compte: '999', debit: 10 }, { compte: '702', credit: 10 }]), null);
});
