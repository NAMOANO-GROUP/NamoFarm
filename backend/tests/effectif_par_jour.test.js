const test = require('node:test');
const assert = require('node:assert/strict');
const { effectifParJour } = require('../services/effectif_par_jour');

const base = { dateOuverture: '2026-10-05T08:00:00.000Z', nombreInitial: 100 };

test('reconstitue les effectifs lorsque les événements concordent', () => {
  const bande = {
    ...base, nombreActuel: 84, mortaliteTotale: 8,
    suiviJournalier: [
      { date: '2026-10-07T08:00:00.000Z', mortaliteJour: 5 },
      { date: '2026-10-07T18:00:00.000Z', mortaliteJour: 3 },
    ],
  };
  const jours = effectifParJour(bande, [{ date: '2026-10-09T10:00:00.000Z', quantite: 8 }], 6);
  assert.equal(jours.length, 7);
  assert.equal(jours[0].vivants, 100);
  assert.equal(jours[2].mortsJour, 8);
  assert.equal(jours[4].vendus, 8);
  assert.equal(jours[6].vivants, 84);
});

test('refuse de dater des morts inconnus ou de classer un écart comme vente', () => {
  assert.deepEqual(effectifParJour({ ...base, nombreActuel: 90, mortaliteTotale: 10, suiviJournalier: [] }, [], 10), []);
  assert.deepEqual(effectifParJour({ ...base, nombreActuel: 70, mortaliteTotale: 0, suiviJournalier: [] }, [], 10), []);
});

test('refuse les événements futurs, sans date ou incohérents', () => {
  const bande = { ...base, nombreActuel: 95, mortaliteTotale: 5 };
  for (const date of [null, '2026-10-20T08:00:00.000Z', '2026-10-04T08:00:00.000Z']) {
    assert.deepEqual(effectifParJour({ ...bande, suiviJournalier: [{ date, mortaliteJour: 5 }] }, [], 10), []);
  }
  assert.deepEqual(effectifParJour({ ...base, nombreActuel: 100, mortaliteTotale: 0 }, [{ date: '2026-10-06', quantite: -1 }], 10), []);
});
