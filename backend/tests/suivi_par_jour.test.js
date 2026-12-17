const test = require('node:test');
const assert = require('node:assert/strict');
const { ageAuJour, suiviParJour, tendancesRecentes } = require('../services/suivi_par_jour');

const ouverture = '2026-10-05T08:00:00.000Z';

test('âge à la date de la saisie, et non numéro de saisie', () => {
  assert.equal(ageAuJour(ouverture, '2026-12-17T18:00:00.000Z'), 73);
  assert.equal(ageAuJour(ouverture, '2026-10-05T20:00:00.000Z'), 0, 'jour d’arrivée = J0');
  assert.equal(ageAuJour(ouverture, '2026-10-06T07:00:00.000Z'), 1, 'lendemain = J1, distinct de l’arrivée');
});

test('plusieurs saisies le même jour ne font qu’un jour', () => {
  const jours = suiviParJour(ouverture, [
    { date: '2026-12-15T08:00:00.000Z', alimentationKg: 14, eauLitres: 40 },
    { date: '2026-12-15T09:00:00.000Z', mortaliteJour: 1 },
    { date: '2026-12-15T10:00:00.000Z', poidsMotenG: 700, poidsMinG: 600, poidsMaxG: 800 },
    { date: '2026-12-14T08:00:00.000Z', alimentationKg: 14 },
    { date: '2026-12-15T11:00:00.000Z', mortaliteJour: 2 },
  ]);
  assert.deepEqual(jours.map((j) => j.age), [70, 71]);
  const j71 = jours[1];
  assert.equal(j71.alimentKg, 14);
  assert.equal(j71.cumulKg, 28);
  assert.equal(j71.mortalite, 3);
  assert.equal(j71.poids, 700);
  assert.equal(j71.poidsMin, 600);
  assert.equal(j71.poidsMax, 800);
  assert.equal(jours[0].poids, 0);
});

test('tendances : gain entre les deux dernières pesées, moyennes sur 7 jours', () => {
  const jours = [
    { age: 60, poids: 500, alimentKg: 10, mortalite: 0 },
    { age: 70, poids: 600, alimentKg: 14, mortalite: 7 },
    { age: 72, poids: 0, alimentKg: 14, mortalite: 0 },
  ];
  const t = tendancesRecentes(jours, 73);
  assert.equal(t.gainJour, 10);
  assert.equal(t.consoJour, 4);
  assert.equal(t.mortaliteJour, 1);
});
