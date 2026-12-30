const test = require('node:test');
const assert = require('node:assert/strict');
const { PARAMETRES_DEFAUT: p, calculerPaie, calculerSoldes, moisAPreparer } = require('../services/rh_calculs');

const soldes = (date, evenements = [], aujourdhui = '2026-12-30', feries = []) =>
  calculerSoldes({ date_embauche: date }, evenements, feries, aujourdhui);
const saisie = (type, debut, fin = debut, id = `${type}-${debut}`) => ({ id, type, date_debut: debut, date_fin: fin });

test('cotisations : plafond CNSS, tranches progressives et réduction pour charges', () => {
  // imposable = 200 000 - 11 000 (CNSS) - 50 000 (25 %) = 139 000
  const r = calculerPaie({ salaire_base: 200000, primes: 0, retenues: 1000 }, {}, p);
  assert.deepEqual(r, { cnss_salariale: 11000, cnss_patronale: 32000, iuts: 16366, net: 171634 });
  assert.equal(calculerPaie({ salaire_base: 200000, primes: 0, retenues: 0 }, { charges: 6 }, p).iuts, 14075);
  assert.equal(calculerPaie({ salaire_base: 2000000, primes: 0, retenues: 0 }, {}, p).cnss_salariale, 44000);
});

test('congés : mois terminés seulement, embauche en cours de mois et absence non payée', () => {
  assert.equal(soldes('2026-10-01').conges, 3);
  assert.equal(soldes('2026-10-02').conges, 1.5);
  assert.equal(soldes('2026-10-01', [saisie('absence_non_payee', '2026-11-10')]).conges, 1.5);
});

test('report : 5 jours au plus au 1er janvier, perdus au 1er mars', () => {
  assert.equal(soldes('2026-01-01', [], '2026-12-31').conges, 16.5);
  assert.deepEqual(soldes('2026-01-01', [], '2027-01-01'), { conges: 5, report: 5, rtt: 0, manque: 0 });
  assert.equal(soldes('2026-01-01', [], '2027-03-01').conges, 3);
});

test('consommation : jours ouvrables, solde insuffisant et RTT du dimanche', () => {
  // Du samedi 7 au lundi 9 novembre : le dimanche n'est pas décompté, le férié non plus.
  const conge = saisie('conge', '2026-11-07', '2026-11-09');
  assert.equal(soldes('2026-09-01', [conge]).conges, 2.5);
  assert.equal(soldes('2026-09-01', [conge], '2026-12-30', ['2026-11-09']).conges, 3.5);
  assert.equal(soldes('2026-11-01', [conge]).manque, 2);
  const dimanche = saisie('dimanche_travaille', '2026-11-08');
  assert.equal(soldes('2026-11-01', [dimanche, saisie('rtt', '2026-11-10')]).rtt, 0);
  assert.equal(soldes('2026-11-01', [dimanche, saisie('rtt', '2026-11-06')]).manque, 1);
  assert.equal(soldes('2026-11-01', [dimanche, { id: 'x', type: 'annulation', annule_id: dimanche.id }]).rtt, 0);
});

test('paies à préparer : jusqu’au mois courant ou au mois de sortie', () => {
  const employe = { salaire_base: 1, paie_depuis: '2026-11-01' };
  assert.deepEqual(moisAPreparer(employe, '2027-01-15'), ['2026-11-01', '2026-12-01', '2027-01-01']);
  assert.deepEqual(moisAPreparer({ ...employe, date_sortie: '2026-12-10' }, '2027-01-15'), ['2026-11-01', '2026-12-01']);
  assert.deepEqual(moisAPreparer({ ...employe, salaire_base: null }, '2027-01-15'), []);
});
