const test = require('node:test');
const assert = require('node:assert/strict');
const s = require('../services/suivi_saisies');

const mort = { _id: 'm1', date: '2026-12-30T08:00:00.000Z', mortaliteJour: 3, observations: 'cannibal' };

test('les anciennes saisies ne peuvent pas être confondues après un décalage', () => {
  const a = { date: '2026-12-01', mortaliteJour: 1 };
  const b = { date: '2026-12-02', mortaliteJour: 2 };
  assert.notEqual(s.identifiantSuivi(a, 0), s.identifiantSuivi(b, 0));
  assert.notEqual(s.identifiantSuivi(b, 0), s.identifiantSuivi(b, 1));
  assert.equal(s.identifiantSuivi({ _id: 'existant' }, 0), 'existant');
});

test('corriger une mortalité : nombre, texte et date', () => {
  const c = s.corrigerSaisie(mort, { mortaliteJour: '2', observations: '  cannibalisme ', date: '2026-12-29T08:00:00.000Z' });
  assert.equal(c.mortaliteJour, 2);
  assert.equal(c.observations, 'cannibalisme');
  assert.equal(c.date, '2026-12-29T08:00:00.000Z');
  assert.equal(mort.mortaliteJour, 3, 'saisie d’origine intacte');
});

test('valeurs refusées', () => {
  assert.throws(() => s.corrigerSaisie(mort, { mortaliteJour: -1 }), /négatives/);
  assert.throws(() => s.corrigerSaisie(mort, { mortaliteJour: 0 }), /supprimez-la/);
  assert.throws(() => s.corrigerSaisie(mort, { date: 'pas une date' }), /Date invalide/);
  assert.throws(() => s.corrigerSaisie({ alimentationKg: 14, eauLitres: 40 }, { alimentationKg: 0 }), /supprimez-la/);
});

test('poids moyen corrigé : le détail des pesées est retiré', () => {
  const p = { _id: 'p1', poidsMotenG: 1200, poidsMinG: 1100, poidsMaxG: 1300, poidsValeurs: [1100, 1300] };
  const c = s.corrigerSaisie(p, { poidsMotenG: 1250 });
  assert.equal(c.poidsMinG, 1250);
  assert.equal(c.poidsValeurs, undefined);
  assert.deepEqual(s.corrigerSaisie(p, { observations: 'ok' }).poidsValeurs, [1100, 1300]);
});

test('effectifs : la différence de morts est reportée sur la bande', () => {
  const bande = { nombreActuel: 100, mortaliteTotale: 10 };
  assert.deepEqual(s.effectifsApres(bande, mort, { ...mort, mortaliteJour: 1 }), { deltaMorts: -2, mortaliteTotale: 8, nombreActuel: 102 });
  assert.deepEqual(s.effectifsApres(bande, mort, null), { deltaMorts: -3, mortaliteTotale: 7, nombreActuel: 103 });
  assert.throws(() => s.effectifsApres({ nombreActuel: 1, mortaliteTotale: 3 }, mort, { ...mort, mortaliteJour: 5 }), /Plus de morts/);
  assert.throws(() => s.effectifsApres({ nombreActuel: 10, mortaliteTotale: 1 }, mort, null), /Mortalité totale incohérente/);
  assert.throws(() => s.effectifsApres({ nombreInitial: 10, nombreActuel: 10, mortaliteTotale: 3 }, mort, null), /Effectif et mortalité incohérents/);
});

test('permissions selon le contenu de la saisie', () => {
  assert.deepEqual(s.permissionsSaisie(mort), ['bandes.mortalite.create']);
  assert.deepEqual(s.permissionsSaisie({ alimentationKg: 14 }, { alimentationKg: 12 }), ['bandes.suivi.create']);
  assert.deepEqual(s.permissionsSaisie({ temperature: 30 }), ['bandes.climat.create']);
});

test('mouvement de stock retrouvé par identifiant ou par date et quantité', () => {
  const suivi = { _id: 'a1', date: '2026-12-15T08:00:00.000Z', alimentationKg: 14 };
  const mvts = [
    { suiviId: 'autre', quantite: 14 },
    { type: 'sortie', bandeId: 'b1', quantite: 14, date: '2026-12-15T08:00:00.000Z', motif: 'Consommation alimentation - suivi bande B' },
  ];
  assert.equal(s.trouverMouvementAliment(mvts, suivi, 'b1'), 1);
  assert.equal(s.trouverMouvementAliment([{ suiviId: 'a1' }], suivi, 'b1'), 0);
  assert.equal(s.trouverMouvementAliment(mvts, suivi, 'b2'), -1);
});
