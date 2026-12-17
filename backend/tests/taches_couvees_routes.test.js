const test = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const supabase = require('../services/supabase');
const scope = require('../services/company_scope');

let rows;
let calls;
let rpcError;

supabase.getAdminClient = () => ({
  from(table) {
    let result = rows[table];
    let update = null;
    const query = {
      select() { return query; },
      eq(key, value) { result = result.filter((r) => r[key] === value); return query; },
      is(key, value) { result = result.filter((r) => r[key] === value); return query; },
      update(data) { update = data; return query; },
      async maybeSingle() {
        const row = result[0];
        if (row && update) Object.assign(row, update);
        return { data: row ? structuredClone(row) : null, error: null };
      },
    };
    return query;
  },
  async rpc(name, args) {
    calls.push({ name, args });
    if (rpcError) return { error: rpcError };
    return { data: { alerte: { ...rows.alertes[0], statut: 'faite' }, prochaineId: 'next', alreadyDone: false }, error: null };
  },
});
scope.getCompanyIdForUser = async () => 'company';
const app = express();
app.use(express.json());
app.use((req, res, next) => { req.user = { id: 'user', role: 'admin' }; next(); });
app.use('/alertes', require('../routes/alertes'));
app.use('/couvees', require('../routes/couvees'));

let server;
let url;
test.before(async () => {
  server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  url = `http://127.0.0.1:${server.address().port}`;
});
test.after(() => new Promise((resolve, reject) => server.close((err) => err ? reject(err) : resolve())));
test.beforeEach(() => {
  rows = {
    alertes: [{
      id: 'a1', company_id: 'company', statut: 'active', automatique: false, titre: 'Soin',
      date_echeance: '2026-01-01T10:00:00Z', date_fin: '2026-01-01T11:00:00Z',
      updated_at: '2026-01-01T09:00:00Z', recurrence: 'quotidien',
      checklist: [{ titre: 'Vérifier', fait: true }],
    }],
    couvees: [{
      id: 'c1', company_id: 'company', code: 'C1', nb_oeufs_incubes: 10,
      nb_oeufs_fertiles: 7, nb_eclos: 8, nb_poussins_viables: 7,
    }],
  };
  calls = [];
  rpcError = null;
});

function request(path, method, body = {}) {
  return fetch(url + path, { method, headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
}

test('tâche récurrente : transmission atomique de l’occurrence et de sa durée', async () => {
  const res = await request('/alertes/a1/fait', 'PUT');
  assert.equal(res.status, 200);
  assert.equal((await res.json()).prochaineId, 'next');
  assert.equal(calls[0].name, 'terminer_alerte_atomique');
  assert.equal(calls[0].args.p_prochaine.date_echeance, '2026-01-02T10:00:00.000Z');
  assert.equal(calls[0].args.p_prochaine.date_fin, '2026-01-02T11:00:00.000Z');
  assert.equal(calls[0].args.p_prochaine.checklist[0].fait, false);
  assert.equal(rows.alertes[0].statut, 'active');
});

test('tâche : migration manquante ou conflit signalés explicitement', async () => {
  rpcError = { code: 'PGRST202', message: 'fonction absente' };
  let res = await request('/alertes/a1/fait', 'PUT');
  assert.equal(res.status, 503);
  assert.match((await res.json()).message, /add_taches_recurrentes_atomiques/);
  rpcError = { code: '40001', message: 'Tâche modifiée' };
  res = await request('/alertes/a1/rouvrir', 'PUT', { prochaineId: 'next' });
  assert.equal(res.status, 409);
  assert.equal(rows.alertes[0].statut, 'active');
});

test('tâche CRM : clôture et réouverture utilisent leur identifiant sans recherche par titre', async () => {
  let res = await request('/alertes/crm-task-t1/fait', 'PUT');
  assert.equal(res.status, 200);
  assert.equal(calls[0].name, 'terminer_tache_crm_atomique');
  assert.equal(calls[0].args.p_tache_id, 't1');
  rows.alertes[0].automatique = true;
  rows.alertes[0].source = 'crm_tache';
  res = await request('/alertes/a1/rouvrir', 'PUT');
  assert.equal(res.status, 200);
  assert.equal(calls[1].name, 'rouvrir_tache_crm_atomique');
  assert.equal(calls[1].args.p_alerte_id, 'a1');
  rpcError = { code: '40001', message: 'Ancienne archive sans lien' };
  res = await request('/alertes/a1/rouvrir', 'PUT');
  assert.equal(res.status, 409);
});

test('couvée : refuse les valeurs incohérentes et conserve les données mesurées', async () => {
  let res = await request('/couvees/c1', 'PUT', { nbEclos: 11 });
  assert.equal(res.status, 400);
  res = await request('/couvees/c1', 'PUT', { nbPoussinsViables: 9 });
  assert.equal(res.status, 400);
  res = await request('/couvees/c1', 'PUT', { nbOeufsFertiles: 11 });
  assert.equal(res.status, 400);
  rows.couvees[0].nb_eclos = null;
  rows.couvees[0].nb_poussins_viables = null;
  res = await request('/couvees/c1', 'PUT', { nbOeufsIncubes: 6 });
  assert.equal(res.status, 400);
  assert.equal(rows.couvees[0].nb_oeufs_incubes, 10);
  res = await request('/couvees/c1', 'PUT', { nbEclos: 'incorrect' });
  assert.equal(res.status, 400);
  res = await request('/couvees/c1', 'PUT', { nbOeufsIncubes: 12, nbEclos: null, nbPoussinsViables: null });
  assert.equal(res.status, 200);
  assert.equal(rows.couvees[0].nb_eclos, null);
  assert.equal(rows.couvees[0].nb_oeufs_fertiles, 7);
});
