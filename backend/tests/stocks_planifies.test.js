const test = require('node:test');
const assert = require('node:assert/strict');
const { traiterStocksPlanifies } = require('../services/stocks_planifies');

function fakeApi(plans, stocks) {
  const appels = [];
  return {
    appels,
    from(table) {
      let rows = table === 'stocks' ? stocks : plans;
      let changes;
      let limit = Infinity;
      const q = {
        select() { return q; },
        eq(key, value) { rows = rows.filter((row) => row[key] === value); return q; },
        in(key, values) { rows = rows.filter((row) => values.includes(row[key])); return q; },
        lte(key, value) { rows = rows.filter((row) => row[key] <= value); return q; },
        gt(key, value) { rows = rows.filter((row) => row[key] > value); return q; },
        order(key) { rows = [...rows].sort((a, b) => String(a[key]).localeCompare(String(b[key]))); return q; },
        limit(n) { limit = Math.min(n, 2); return q; },
        update(value) { changes = value; return q; },
        async maybeSingle() {
          if (changes && rows[0]) Object.assign(rows[0], changes);
          return { data: rows[0] ? structuredClone(rows[0]) : null, error: null };
        },
        then(resolve, reject) { return Promise.resolve({ data: structuredClone(rows.slice(0, limit)), error: null }).then(resolve, reject); },
      };
      return q;
    },
    async rpc(name, args) {
      appels.push({ name, args });
      const plan = plans.find((row) => row.id === args.p_planifie_id);
      if (plan.statut !== 'planifie') return { data: { statut: plan.statut }, error: null };
      const stock = stocks.find((row) => row.id === args.p_stock_id);
      stock.mouvements = args.p_mouvements_apres;
      stock.quantite_actuelle = args.p_quantite_apres;
      stock.prix_unitaire = args.p_prix_apres;
      plan.statut = 'applique';
      return { data: { statut: 'applique' }, error: null };
    },
  };
}

function plan(id, date, type, quantite) {
  return { id, company_id: 'c1', stock_id: 's1', date_prevue: date, statut: 'planifie',
    mouvement: { _id: id, date, type, quantite }, prix_unitaire: null };
}

test('applique les mouvements échus dans l’ordre sans appliquer les mouvements futurs', async () => {
  const plans = [
    plan('2', '2026-01-03T00:00:00.000Z', 'sortie', 8),
    plan('1', '2026-01-02T00:00:00.000Z', 'entree', 5),
    plan('3', '2026-02-01T00:00:00.000Z', 'entree', 100),
  ];
  const stocks = [{ id: 's1', company_id: 'c1', quantite_actuelle: 5, prix_unitaire: 2,
    mouvements: [{ type: 'creation', date: '2026-01-01T00:00:00.000Z', quantite: 5 }] }];
  const api = fakeApi(plans, stocks);
  await traiterStocksPlanifies(api, 'c1', new Date('2026-01-04T00:00:00Z'));
  assert.deepEqual(api.appels.map((call) => call.args.p_planifie_id), ['1', '2']);
  assert.equal(stocks[0].quantite_actuelle, 2);
  assert.equal(plans[2].statut, 'planifie');
  await traiterStocksPlanifies(api, 'c1', new Date('2026-01-04T00:00:00Z'));
  assert.equal(api.appels.length, 2);
});

test('signale un stock insuffisant et bloque les opérations suivantes du même stock', async () => {
  const plans = [
    plan('1', '2026-01-02T00:00:00.000Z', 'sortie', 6),
    plan('2', '2026-01-03T00:00:00.000Z', 'entree', 10),
  ];
  const stocks = [{ id: 's1', company_id: 'c1', quantite_actuelle: 5, prix_unitaire: 2,
    mouvements: [{ type: 'creation', date: '2026-01-01T00:00:00.000Z', quantite: 5 }] }];
  const api = fakeApi(plans, stocks);
  await traiterStocksPlanifies(api, 'c1', new Date('2026-01-04T00:00:00Z'));
  assert.equal(plans[0].statut, 'erreur');
  assert.match(plans[0].erreur, /insuffisant/);
  assert.equal(plans[1].statut, 'planifie');
  await traiterStocksPlanifies(api, 'c1', new Date('2026-01-04T00:00:00Z'));
  assert.equal(api.appels.length, 0);
});

test('signale une migration manquante sans appliquer le mouvement', async () => {
  const plans = [plan('1', '2026-01-02T00:00:00.000Z', 'entree', 5)];
  const stocks = [{ id: 's1', company_id: 'c1', quantite_actuelle: 5, prix_unitaire: 2,
    mouvements: [{ type: 'creation', date: '2026-01-01T00:00:00.000Z', quantite: 5 }] }];
  const api = fakeApi(plans, stocks);
  api.rpc = async () => ({ error: { code: 'PGRST202', message: 'fonction absente' } });
  await assert.rejects(traiterStocksPlanifies(api, 'c1', new Date('2026-01-04T00:00:00Z')), /add_mouvements_stock_planifies/);
  assert.equal(stocks[0].quantite_actuelle, 5);
  assert.equal(plans[0].statut, 'planifie');
});
