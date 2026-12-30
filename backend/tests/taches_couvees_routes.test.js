const test = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const supabase = require('../services/supabase');
const scope = require('../services/company_scope');

let rows;
let calls;
let rpcError;
let echecs;
let nextId;

supabase.getAdminClient = () => ({
  from(table) {
    const filtres = [];
    let action = 'select';
    let valeurs;
    let max = Infinity;
    const filtrer = (test_) => { filtres.push(test_); return query; };
    const executer = () => {
      if (echecs[action]) return { data: null, error: { message: echecs[action] } };
      if (action === 'insert') {
        const creees = [valeurs].flat().map((v) => ({ id: `n${String(nextId += 1).padStart(4, '0')}`, ...v }));
        rows[table].push(...creees);
        return { data: structuredClone(creees), error: null };
      }
      const trouvees = rows[table].filter((r) => filtres.every((f) => f(r)));
      if (action === 'update') trouvees.forEach((r) => Object.assign(r, valeurs));
      if (action === 'delete') rows[table] = rows[table].filter((r) => !trouvees.includes(r));
      const page = [...trouvees].sort((a, b) => String(a.id).localeCompare(String(b.id))).slice(0, max);
      return { data: structuredClone(page), error: null };
    };
    const un = async () => {
      const { data, error } = executer();
      return { data: data?.[0] ?? null, error };
    };
    const query = {
      select() { return query; },
      order() { return query; },
      limit(n) { max = n; return query; },
      eq(key, value) { return filtrer((r) => r[key] === value); },
      is(key, value) { return filtrer((r) => r[key] === value); },
      neq(key, value) { return filtrer((r) => r[key] !== value); },
      gt(key, value) { return filtrer((r) => r[key] > value); },
      in(key, values) { return filtrer((r) => values.includes(r[key])); },
      insert(data) { action = 'insert'; valeurs = data; return query; },
      update(data) { action = 'update'; valeurs = data; return query; },
      delete() { action = 'delete'; return query; },
      single: un,
      maybeSingle: un,
      then(resolve, reject) { return Promise.resolve(executer()).then(resolve, reject); },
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
  echecs = {};
  nextId = 0;
});

async function creerSerie() {
  rows.alertes = [];
  const res = await request('/alertes', 'POST', {
    titre: 'Pesée', message: 'M', dateEcheance: '2026-03-02T08:00:00', recurrence: 'quotidien',
    recurrenceConfig: { nombre: 4 }, checklist: [{ titre: 'A', fait: true }],
  });
  assert.equal(res.status, 201);
  return res.json();
}

test('série : création complète, modification par portée et suppression des seules actives', async () => {
  const premiere = await creerSerie();
  assert.equal(premiere.nombreOccurrences, 4);
  assert.ok(premiere.serieId);
  assert.deepEqual(rows.alertes.map((r) => r.checklist[0].fait), [true, false, false, false]);

  rows.alertes[0].statut = 'faite';
  rows.alertes[2].message = 'Exception';
  const corps = { titre: 'Pesée hebdo', message: 'M', dateEcheance: rows.alertes[1].date_echeance };
  let res = await request(`/alertes/${rows.alertes[1].id}?portee=serie`, 'PUT', corps);
  assert.equal(res.status, 200);
  assert.deepEqual(rows.alertes.map((r) => r.titre), ['Pesée', 'Pesée hebdo', 'Pesée hebdo', 'Pesée hebdo']);
  assert.equal(rows.alertes[2].message, 'Exception');

  res = await request(`/alertes/${rows.alertes[1].id}`, 'PUT', { titre: 'Seule', recurrence: 'aucune' });
  assert.equal((await res.json()).recurrence, 'quotidien');
  assert.equal(rows.alertes[2].titre, 'Pesée hebdo');

  res = await request(`/alertes/${rows.alertes[1].id}?portee=serie`, 'DELETE');
  assert.equal(res.status, 200);
  assert.deepEqual(rows.alertes.map((r) => r.statut), ['faite']);
});

test('série : replanification sans recréer un jour terminé, annulée si la suppression échoue', async () => {
  await creerSerie();
  rows.alertes[2].statut = 'faite';
  const url_ = `/alertes/${rows.alertes[1].id}?portee=serie`;
  const corps = { dateEcheance: '2026-03-03T10:00:00.000Z' };
  const avant = rows.alertes.map((r) => r.id);

  echecs.delete = 'panne';
  let res = await request(url_, 'PUT', corps);
  assert.equal(res.status, 500);
  // Le faux client refuse aussi le nettoyage : les anciennes lignes restent intactes.
  assert.deepEqual(rows.alertes.slice(0, 4).map((r) => r.id), avant);
  rows.alertes.length = 4;

  echecs = {};
  res = await request(url_, 'PUT', corps);
  assert.equal(res.status, 200);
  assert.equal((await res.json()).dateEcheance, '2026-03-02T10:00:00.000Z');
  assert.deepEqual(
    rows.alertes.map((r) => `${r.statut} ${r.date_echeance.slice(5, 13)}`).sort(),
    ['active 03-02T10', 'active 03-03T10', 'active 03-05T10', 'faite 03-04T08'],
  );
});

test('série : terminer sans créer de suivante, et migration manquante signalée', async () => {
  rows.alertes[0].serie_id = 's1';
  let res = await request('/alertes/a1/fait', 'PUT');
  assert.equal((await res.json()).prochaineId, null);
  assert.equal(calls[0].args.p_prochaine, null);

  echecs.insert = "Could not find the 'serie_id' column of 'alertes' in the schema cache";
  res = await request('/alertes', 'POST', { titre: 'T', dateEcheance: '2026-03-02T08:00:00', recurrence: 'mensuel' });
  assert.equal(res.status, 503);
  assert.match((await res.json()).message, /add_series_taches/);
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
