// Vérifie le script SQL de comptabilité sur un PostgreSQL embarqué et les routes qui l'utilisent.
const test = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const supabase = require('../services/supabase');
const scope = require('../services/company_scope');

const COMPANY = '11111111-1111-1111-1111-111111111111';
const COMMANDE = '22222222-2222-2222-2222-222222222222';
let tables;
const rpcs = [];

scope.getCompanyIdForUser = async () => COMPANY;
supabase.getAdminClient = () => ({
  rpc(name, args) { rpcs.push({ name, args }); return Promise.resolve({ data: { id: 'x', ...args.p_facture }, error: null }); },
  from(table) {
    let rows = tables[table] || [];
    let inserted;
    const query = {
      select() { return query; },
      eq(k, v) { rows = rows.filter((r) => r[k] === v); return query; },
      gt(k, v) { rows = rows.filter((r) => r[k] > v); return query; },
      order() { return query; },
      limit() { return query; },
      insert(data) { inserted = data; tables[table].push(...[data].flat()); return query; },
      single() { return Promise.resolve({ data: inserted, error: null }); },
      maybeSingle() { return Promise.resolve({ data: rows[0] || null, error: null }); },
      then(resolve, reject) { return Promise.resolve({ data: structuredClone(rows), error: null }).then(resolve, reject); },
    };
    return query;
  },
});

const app = express();
app.use(express.json());
app.use((req, _res, next) => {
  req.user = { id: 'u', role: req.get('x-role') || 'admin', permissions: [] };
  next();
});
app.use('/compta', require('../routes/comptabilite'));
let server;
let url;
test.before(async () => {
  server = await new Promise((resolve) => { const s = app.listen(0, '127.0.0.1', () => resolve(s)); });
  url = `http://127.0.0.1:${server.address().port}/compta`;
});
test.after(() => new Promise((resolve) => server.close(resolve)));
test.beforeEach(() => {
  rpcs.length = 0;
  tables = {
    commandes: [{ id: COMMANDE, company_id: COMPANY, statut: 'confirmee', montant_total: 5000, produits: [{ nom: 'Œufs', quantite: 2, prixUnitaire: 2500 }] }],
    compta_parametres: [],
    compta_ecritures: [],
  };
});

const request = (path, { method = 'GET', body, role = 'admin' } = {}) => fetch(url + path, {
  method, headers: { 'content-type': 'application/json', 'x-role': role }, ...(body ? { body: JSON.stringify(body) } : {}),
});

test('facture : entreprise obligatoire, montant calculé par le serveur', async () => {
  const demande = { method: 'POST', body: { commandeId: COMMANDE, total_ttc: 1 } };
  assert.equal((await request('/factures', demande)).status, 400);
  assert.equal(rpcs.length, 0);
  tables.compta_parametres.push({ company_id: COMPANY, valeurs: { raison_sociale: 'NamoFarm' } });
  assert.equal((await request('/factures', demande)).status, 201);
  assert.equal(rpcs[0].args.p_facture.total_ttc, 5000);
  assert.equal(rpcs[0].args.p_facture.montant_tva, 0);
});

test('accès et écritures : rôle sans droit refusé, déséquilibre refusé', async () => {
  assert.equal((await request('/factures', { role: 'technicien' })).status, 403);
  assert.equal((await request('/ecritures', { role: 'commercial' })).status, 403);
  assert.equal((await request('/etats', { role: 'commercial' })).status, 403);
  const body = { journal: 'OD', date_ecriture: '2026-01-01', libelle: 'Test', lignes: [{ compte: '571', debit: 10 }, { compte: '702', credit: 9 }] };
  assert.equal((await request('/ecritures', { method: 'POST', body })).status, 400);
  body.lignes[1].credit = 10;
  assert.equal((await request('/ecritures', { method: 'POST', body })).status, 201);
  assert.equal(tables.compta_ecritures.length, 1);
});
