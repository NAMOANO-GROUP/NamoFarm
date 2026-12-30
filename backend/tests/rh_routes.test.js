const test = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const supabase = require('../services/supabase');
const scope = require('../services/company_scope');

let tables;
let calls;
scope.getCompanyIdForUser = async (_api, id) => id === 'other-user' ? 'other' : 'company';
supabase.getAdminClient = () => ({
  from(table) {
    let rows = tables[table];
    let mutation;
    let limit = Infinity;
    const query = {
      select() { return query; },
      eq(k, v) { rows = rows.filter((row) => row[k] === v); return query; },
      gt(k, v) { rows = rows.filter((row) => row[k] > v); return query; },
      order(k) { rows = [...rows].sort((a, b) => String(a[k]).localeCompare(String(b[k]))); return query; },
      limit(n) { limit = Math.min(n, 2); return query; },
      insert(data) { mutation = { type: 'insert', data }; return query; },
      update(data) { mutation = { type: 'update', data }; return query; },
      upsert(data) { mutation = { type: 'upsert', data }; return query; },
      single() { return Promise.resolve(run(true)); },
      maybeSingle() { return Promise.resolve(run(true)); },
      then(resolve, reject) { return Promise.resolve(run(false)).then(resolve, reject); },
    };
    function run(single) {
      calls.push({ table, mutation });
      if (mutation?.type === 'upsert') {
        tables[table] = [...tables[table].filter((r) => r.company_id !== mutation.data.company_id), mutation.data];
        return { data: mutation.data, error: null };
      }
      if (mutation?.type === 'insert') {
        if (table === 'rh_evenements' && tables[table].some((e) => e.employe_id === mutation.data.employe_id && e.seq === mutation.data.seq)) {
          return { data: null, error: { code: '23505', message: 'duplicate' } };
        }
        if (table === 'rh_paies' && tables.rh_paies.some((p) => p.company_id === mutation.data.company_id && p.employe_id === mutation.data.employe_id && p.mois === mutation.data.mois)) {
          return { data: null, error: { code: '23505', message: 'duplicate' } };
        }
        if (table === 'rh_paies' && !tables.rh_employes.some((e) => e.company_id === mutation.data.company_id && e.id === mutation.data.employe_id)) {
          return { data: null, error: { code: '23503', message: 'foreign key' } };
        }
        const defauts = table === 'rh_paies' ? { statut: 'brouillon', revision: 1 } : {};
        const row = { ...defauts, ...mutation.data, id: `new${tables[table].length}`, updated_at: '2026-01-01T00:00:00Z' };
        tables[table].push(row);
        return { data: row, error: null };
      }
      if (mutation?.type === 'update' && rows[0]) Object.assign(rows[0], mutation.data);
      return { data: single ? (rows[0] || null) : structuredClone(rows.slice(0, limit)), error: null };
    }
    return query;
  },
});
const app = express();
app.use(express.json());
app.use((req, _res, next) => {
  req.user = { id: req.get('x-user') || 'user', role: req.get('x-role') || 'admin' };
  next();
});
app.use('/rh', require('../routes/rh'));
let server;
let url;
test.before(async () => {
  server = await new Promise((resolve) => { const s = app.listen(0, '127.0.0.1', () => resolve(s)); });
  url = `http://127.0.0.1:${server.address().port}/rh`;
});
test.after(() => new Promise((resolve, reject) => server.close((err) => err ? reject(err) : resolve())));
test.beforeEach(() => {
  calls = [];
  tables = {
    rh_employes: [
      { id: 'a', company_id: 'company', nom: 'A', prenom: 'Un', updated_at: 'v1', revision: 2 },
      { id: 'b', company_id: 'company', nom: 'B', prenom: 'Deux', updated_at: 'v1' },
      { id: 'c', company_id: 'company', nom: 'C', prenom: 'Trois', updated_at: 'v1' },
      { id: 'd', company_id: 'other', nom: 'D', prenom: 'Autre', updated_at: 'v1' },
    ],
    rh_paies: [],
    rh_parametres: [],
    rh_evenements: [],
  };
});

function request(path, { method = 'GET', body, role = 'admin', user = 'user' } = {}) {
  return fetch(url + path, { method, headers: { 'content-type': 'application/json', 'x-role': role, 'x-user': user }, ...(body ? { body: JSON.stringify(body) } : {}) });
}

test('salariés : accès restreint, isolation entreprise et pagination', async () => {
  assert.equal((await request('/employes', { role: 'commercial' })).status, 403);
  assert.equal(calls.length, 0);
  let res = await request('/employes', { role: 'gestionnaire_ferme' });
  assert.equal(res.status, 200);
  assert.deepEqual((await res.json()).map((e) => e.id), ['a', 'b', 'c']);
  res = await request('/employes', { user: 'other-user' });
  assert.deepEqual((await res.json()).map((e) => e.id), ['d']);
});

test('création et modification : dates invalides et révision périmée refusées', async () => {
  const data = { nom: 'Doe', prenom: 'A', date_embauche: '2026-02-30' };
  assert.equal((await request('/employes', { method: 'POST', body: data })).status, 400);
  data.date_embauche = '2026-02-28';
  assert.equal((await request('/employes', { method: 'POST', body: data })).status, 201);
  const res = await request('/employes/a', { method: 'PUT', body: { ...data, revision: 1 } });
  assert.equal(res.status, 409);
  assert.equal(tables.rh_employes[0].nom, 'A');
  const updated = await request('/employes/a', { method: 'PUT', body: { ...data, revision: 2 } });
  assert.equal(updated.status, 200);
  assert.equal((await updated.json()).revision, 3);
  assert.equal(tables.rh_employes[0].nom, 'Doe');
  assert.equal((await request('/employes/a', { method: 'PUT', body: { ...data, revision: 2 } })).status, 409);
  assert.equal((await request('/employes/d', { method: 'PUT', body: { ...data, revision: 2 } })).status, 409);
  assert.equal(tables.rh_employes[3].nom, 'D');
});

test('paie : validation, unicité et isolation entre entreprises', async () => {
  const data = { mois: '2026-03-01', salaire_base: 100, primes: 20, retenues: 10 };
  for (const invalid of [{ ...data, retenues: 121 }, { ...data, salaire_base: -1 }, { ...data, mois: '2026-03-02' }]) {
    assert.equal((await request('/employes/a/paies', { method: 'POST', body: invalid })).status, 400);
  }
  assert.equal((await request('/employes/d/paies', { method: 'POST', body: data })).status, 404);
  assert.equal((await request('/employes/a/paies', { method: 'POST', body: data, role: 'gestionnaire_ferme' })).status, 201);
  assert.equal((await request('/employes/a/paies', { method: 'POST', body: data })).status, 409);
  assert.equal((await (await request('/employes/a/paies', { user: 'other-user' })).json()).length, 0);
  assert.equal((await request('/employes/a/paies', { role: 'technicien' })).status, 403);
});

test('automatisation : brouillons sans doublon, validation après confirmation des taux puis paie figée', async () => {
  Object.assign(tables.rh_employes[0], { salaire_base: 200000, primes_fixes: 0, retenues_fixes: 1000, paie_depuis: `${new Date().toISOString().slice(0, 7)}-01` });
  assert.equal((await (await request('/automatique', { method: 'POST' })).json()).creees, 1);
  assert.equal((await (await request('/automatique', { method: 'POST' })).json()).creees, 0);
  const [paie] = await (await request('/employes/a/paies')).json();
  assert.equal(paie.statut, 'brouillon');
  assert.equal(paie.taux_confirmes, false);
  const corps = { salaire_base: 200000, primes: 0, retenues: 1000, revision: 1, valider: true, net_attendu: paie.net };
  const chemin = `/employes/a/paies/${paie.id}`;
  assert.equal((await request(chemin, { method: 'PUT', body: corps })).status, 409);
  const { valeurs } = await (await request('/parametres')).json();
  assert.equal((await request('/parametres', { method: 'PUT', body: { valeurs: { ...valeurs, tranches: [] } } })).status, 400);
  assert.equal((await request('/parametres', { method: 'PUT', body: { valeurs, verifie: true } })).status, 200);
  assert.equal((await request(chemin, { method: 'PUT', body: { ...corps, net_attendu: 1 } })).status, 409);
  assert.equal((await request(chemin, { method: 'PUT', body: corps })).status, 200);
  assert.equal(tables.rh_paies[0].iuts, 16366);
  assert.equal((await request(chemin, { method: 'PUT', body: { ...corps, revision: 2 } })).status, 409);
});

test('congés : solde négatif refusé, RTT gagné puis annulation protégée', async () => {
  tables.rh_employes[0].date_embauche = '2025-01-01';
  const saisir = (type, date) => request('/employes/a/evenements', { method: 'POST', body: { type, date_debut: date } });
  assert.equal((await saisir('rtt', '2025-06-03')).status, 400);
  const dimanche = await saisir('dimanche_travaille', '2025-06-01');
  assert.equal(dimanche.status, 201);
  assert.equal((await saisir('dimanche_travaille', '2025-06-01')).status, 400);
  assert.equal((await saisir('rtt', '2025-06-03')).status, 201);
  const annuler = `/employes/a/evenements/${(await dimanche.json()).id}/annuler`;
  assert.equal((await request(annuler, { method: 'POST' })).status, 400);
  const dossier = await (await request('/employes/a/conges')).json();
  assert.equal(dossier.rtt, 0);
  assert.equal(dossier.evenements.length, 2);
  assert.equal((await request('/employes/d/conges')).status, 404);
});
