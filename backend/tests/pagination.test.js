const test = require('node:test');
const assert = require('node:assert/strict');
const { lireToutesPages } = require('../services/pagination');

test('récupère toutes les pages même si le serveur impose une limite inférieure', async () => {
  const lignes = Array.from({ length: 205 }, (_, i) => ({ id: String(i).padStart(3, '0') }));
  const result = await lireToutesPages(() => {
    let apres = '';
    const q = {
      order() { return q; },
      limit() { return q; },
      gt(_, id) { apres = id; return q; },
      then(resolve) { return Promise.resolve({ data: lignes.filter((l) => l.id > apres).slice(0, 40), error: null }).then(resolve); },
    };
    return q;
  });
  assert.equal(result.error, null);
  assert.deepEqual(result.data, lignes);
});

test('ne renvoie pas un total partiel si une page échoue', async () => {
  let pages = 0;
  const result = await lireToutesPages(() => {
    const q = {
      order() { return q; }, limit() { return q; }, gt() { return q; },
      then(resolve) {
        return Promise.resolve(++pages === 1 ? { data: [{ id: '1' }], error: null } : { data: null, error: { message: 'échec' } }).then(resolve);
      },
    };
    return q;
  });
  assert.equal(result.data, null);
  assert.equal(result.error.message, 'échec');
});
