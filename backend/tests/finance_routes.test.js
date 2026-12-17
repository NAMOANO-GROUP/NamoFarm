const test = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const ExcelJS = require('exceljs');
const supabase = require('../services/supabase');
const scope = require('../services/company_scope');

let tables;
let calls;
let rpcError;
let tableErrors;

supabase.logAudit = async () => {};
scope.getCompanyIdForUser = async () => 'company';
supabase.getAdminClient = () => ({
  from(table) {
    let rows = tables[table] || [];
    let mutation = null;
    let limit = Infinity;
    const query = {
      select() { return query; },
      eq(key, value) { rows = rows.filter((row) => row[key] === value); return query; },
      lte(key, value) { rows = rows.filter((row) => row[key] <= value); return query; },
      gte(key, value) { rows = rows.filter((row) => row[key] >= value); return query; },
      gt(key, value) { rows = rows.filter((row) => row[key] > value); return query; },
      in(key, values) { rows = rows.filter((row) => values.includes(row[key])); return query; },
      order(key, options) {
        rows = [...rows].sort((a, b) => String(a[key]).localeCompare(String(b[key])) * (options?.ascending === false ? -1 : 1));
        return query;
      },
      limit(n) { limit = Math.min(n, 2); return query; },
      update(data) { mutation = { type: 'update', data }; return query; },
      delete() { mutation = { type: 'delete' }; return query; },
      async maybeSingle() {
        const result = execute();
        return { data: result.data?.[0] || null, error: result.error };
      },
      then(resolve, reject) { return Promise.resolve(execute()).then(resolve, reject); },
    };
    function execute() {
      if (tableErrors[table]) return { data: null, error: tableErrors[table] };
      if (mutation) {
        calls.push({ table, ...mutation });
        if (mutation.type === 'update') rows.forEach((row) => Object.assign(row, mutation.data));
      }
      return { data: structuredClone(rows.slice(0, limit)), count: rows.length, error: null };
    }
    return query;
  },
  async rpc(name, args) {
    calls.push({ name, args });
    if (rpcError) return { data: null, error: rpcError };
    if (name === 'enregistrer_mouvement_stock_atomique') {
      return { data: { ...tables.stocks[0], mouvements: args.p_mouvements_apres, quantite_actuelle: args.p_quantite_apres, prix_unitaire: args.p_prix_apres }, error: null };
    }
    if (name === 'enregistrer_mouvement_cheptel_atomique') {
      return { data: { ...tables.cheptels[0], mouvements: args.p_mouvements_apres, effectif_actuel: args.p_effectif_apres }, error: null };
    }
    if (name === 'enregistrer_commande_atomique') {
      return { data: { ...tables.commandes[0], statut: args.p_mode === 'paiement' ? 'payee' : tables.commandes[0].statut, produits: args.p_produits || tables.commandes[0].produits, montant_total: args.p_montant, historique_actions: args.p_historique }, error: null };
    }
    if (name === 'masquer_historique_stock') {
      tables.stocks[0].mouvements = tables.stocks[0].mouvements.map((m) => ({ ...m, historiqueMasque: true }));
      return { data: structuredClone(tables.stocks[0]), error: null };
    }
    throw new Error(`RPC inattendue : ${name}`);
  },
});

const app = express();
app.use(express.json());
app.use((req, res, next) => { req.user = { id: 'user', role: req.get('x-test-role') || 'admin' }; next(); });
app.use('/finance', require('../routes/finance'));
app.use('/stocks', require('../routes/stocks'));
app.use('/cheptel', require('../routes/cheptel'));
app.use('/commandes', require('../routes/commandes'));
app.use('/dashboard', require('../routes/dashboard'));
app.use('/reports', require('../routes/reports'));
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
  tables = {
    stocks: [{ id: 's1', company_id: 'company', nom: 'Aliment', categorie: 'stock', quantite_actuelle: 10, prix_unitaire: 2, mouvements: [{ type: 'creation', quantite: 10, date: '2020-01-01' }] }],
    cheptels: [{ id: 'c1', company_id: 'company', nom: 'Cheptel', effectif_actuel: 10, mouvements: [{ type: 'ajustement', quantite: 10, date: '2020-01-01' }] }],
    bandes: [{ id: 'b1', company_id: 'company', nom: 'Bande', nombre_actuel: 10 }],
    commandes: [{ id: 'o1', company_id: 'company', statut: 'en_attente', bande_id: 'b1', produits: [{ quantite: 2, prixUnitaire: 10 }], montant_total: 20, livraisons: [{ fraisLivraison: 5 }], historique_actions: [], vente_comptabilisee: false }],
    tresorerie_mouvements: [], clients: [],
  };
  calls = [];
  rpcError = null;
  tableErrors = {};
});

async function request(path, method = 'GET', body) {
  return fetch(url + path, { method, headers: { 'content-type': 'application/json' }, ...(body ? { body: JSON.stringify(body) } : {}) });
}

test('solde complet malgré la limite serveur, sans mouvement futur', async () => {
  tables.tresorerie_mouvements = [
    { id: '1', company_id: 'company', nature: 'entree', montant: 100, date_mouvement: '2020-01-01' },
    { id: '2', company_id: 'company', nature: 'sortie', montant: 20, date_mouvement: '2020-01-01' },
    { id: '3', company_id: 'company', nature: 'entree', montant: 50, date_mouvement: '2020-01-01' },
    { id: '4', company_id: 'company', nature: 'entree', montant: 500, date_mouvement: '2999-01-01' },
  ];
  const res = await request('/finance/solde');
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { totalEntrees: 150, totalSorties: 20, soldeCaisse: 130 });
});

test('la finance refuse la modification ou suppression des écritures liées', async () => {
  tables.tresorerie_mouvements = [{ id: 'm1', company_id: 'company', source: 'vente', reference_type: 'Bande' }];
  assert.equal((await request('/finance/mouvements/m1', 'PUT', { montant: 5, bandeId: '' })).status, 409);
  assert.equal((await request('/finance/mouvements/m1', 'DELETE')).status, 409);
  assert.equal(calls.length, 0);
});

test('achat de stock et cheptel transmettent les deux écritures à la transaction', async () => {
  const stockRes = await request('/stocks/s1/mouvement', 'POST', { type: 'entree', quantite: 5, coutUnitaire: 3, date: '2020-02-01' });
  assert.equal(stockRes.status, 200);
  assert.equal(calls[0].name, 'enregistrer_mouvement_stock_atomique');
  assert.equal(calls[0].args.p_mouvements_avant.length, 1);
  assert.equal(calls[0].args.p_finance.montant, 15);
  assert.equal(calls[0].args.p_finance.date_mouvement, '2020-02-01T00:00:00.000Z');
  rpcError = { code: 'XX000', message: 'trésorerie indisponible' };
  const cheptelRes = await request('/cheptel/c1/mouvements', 'POST', { type: 'vente', quantite: 2, montant: 100, date: '2020-02-01' });
  assert.equal(cheptelRes.status, 500);
  assert.equal(calls[1].name, 'enregistrer_mouvement_cheptel_atomique');
  assert.equal(calls[1].args.p_finance.montant, 100);
  assert.equal(tables.cheptels[0].effectif_actuel, 10);
});

test('absence de migration transactionnelle signalée sans écriture', async () => {
  rpcError = { code: 'PGRST202', message: 'fonction absente' };
  const res = await request('/stocks/s1/mouvement', 'POST', { type: 'entree', quantite: 5, date: '2020-02-01' });
  assert.equal(res.status, 503);
  assert.match((await res.json()).message, /script SQL/);
  assert.equal(tables.stocks[0].quantite_actuelle, 10);
});

test('paiement et correction transmettent les montants et effectifs à la transaction', async () => {
  const paid = await request('/commandes/o1/statut', 'PUT', { statut: 'payee' });
  assert.equal(paid.status, 200);
  const payment = calls.find((c) => c.name === 'enregistrer_commande_atomique').args;
  assert.equal(payment.p_delta, 2);
  assert.equal(payment.p_finance.montant, 25);
  assert.equal(payment.p_commande_avant.historique_actions.length, 0);
  tables.commandes[0].statut = 'payee';
  tables.commandes[0].historique_actions = payment.p_historique;
  calls = [];
  const corrected = await request('/commandes/o1/correction', 'PUT', { produits: [{ quantite: 3, prixUnitaire: 10 }], montantTotal: 30 });
  assert.equal(corrected.status, 200);
  const correction = calls.find((c) => c.name === 'enregistrer_commande_atomique').args;
  assert.equal(correction.p_delta, 1);
  assert.equal(correction.p_montant, 35);
  assert.equal(correction.p_finance.montant, 35);
});

test('masquage des commandes sans suppression des données', async () => {
  tables.commandes[0].statut = 'payee';
  const res = await request('/commandes/historique/all', 'DELETE');
  assert.equal(res.status, 200);
  assert.equal(tables.commandes.length, 1);
  assert.equal(tables.commandes[0].historique_masque, true);
  assert.equal(calls.some((c) => c.type === 'delete'), false);
  assert.deepEqual(await (await request('/commandes')).json(), []);
});

test('masquage et restauration Finance préservent les calculs, les nouvelles écritures et les autres entreprises', async () => {
  tables.tresorerie_mouvements = [
    { id: '1', company_id: 'company', nature: 'entree', source: 'vente', montant: 100, date_mouvement: '2020-01-01', historique_masque: false },
    { id: '9', company_id: 'autre', nature: 'sortie', montant: 900, date_mouvement: '2020-01-01', historique_masque: false },
  ];
  assert.equal((await request('/finance/mouvements/historique/masquer', 'POST')).status, 200);
  assert.equal(tables.tresorerie_mouvements.length, 2);
  assert.equal(tables.tresorerie_mouvements[0].historique_masque, true);
  assert.equal(tables.tresorerie_mouvements[1].historique_masque, false);
  assert.equal(calls.some((c) => c.type === 'delete'), false);
  assert.deepEqual(await (await request('/finance/mouvements?visiblesSeulement=true')).json(), []);
  assert.equal((await (await request('/finance/mouvements')).json()).length, 1);
  assert.equal((await (await request('/finance/solde')).json()).soldeCaisse, 100);
  tables.tresorerie_mouvements.push({
    id: '2', company_id: 'company', nature: 'sortie', source: 'depense', montant: 20,
    date_mouvement: '2020-02-01', historique_masque: false,
  });
  const journal = await (await request('/finance/mouvements?visiblesSeulement=true')).json();
  assert.deepEqual(journal.map((m) => m._id), ['2']);
  const csv = await (await request('/finance/mouvements/export.csv')).text();
  assert.match(csv, /"2"/);
  assert.doesNotMatch(csv, /"1"/);
  assert.equal((await (await request('/finance/solde')).json()).soldeCaisse, 80);
  assert.equal((await request('/finance/mouvements/historique/retablir', 'POST')).status, 200);
  assert.equal((await (await request('/finance/mouvements?visiblesSeulement=true')).json()).length, 2);
  assert.equal((await (await request('/finance/solde')).json()).soldeCaisse, 80);
});

test('ancienne commande d’effacement masque sans détruire et reste réservée aux administrateurs', async () => {
  tables.tresorerie_mouvements = [
    { id: '1', company_id: 'company', historique_masque: false },
  ];
  const refus = await fetch(url + '/finance/mouvements', { method: 'DELETE', headers: { 'x-test-role': 'viewer' } });
  assert.equal(refus.status, 403);
  const refusRestauration = await fetch(url + '/finance/mouvements/historique/retablir', {
    method: 'POST', headers: { 'x-test-role': 'viewer' },
  });
  assert.equal(refusRestauration.status, 403);
  assert.equal(tables.tresorerie_mouvements[0].historique_masque, false);
  assert.equal((await request('/finance/mouvements', 'DELETE')).status, 200);
  assert.equal(tables.tresorerie_mouvements.length, 1);
  assert.equal(tables.tresorerie_mouvements[0].historique_masque, true);
});

test('une migration Finance absente est signalée sans effacer de données', async () => {
  tables.tresorerie_mouvements = [{ id: '1', company_id: 'company', historique_masque: false }];
  tableErrors.tresorerie_mouvements = { code: '42703', message: 'column historique_masque does not exist' };
  const res = await request('/finance/mouvements/historique/masquer', 'POST');
  assert.equal(res.status, 503);
  assert.match((await res.json()).message, /add_masquage_finance.sql/);
  assert.equal(tables.tresorerie_mouvements.length, 1);
  assert.equal(tables.tresorerie_mouvements[0].historique_masque, false);
  const journal = await request('/finance/mouvements?visiblesSeulement=true');
  assert.equal(journal.status, 503);
});

test('masquage du stock conserve les mouvements et la quantité', async () => {
  const res = await request('/stocks/s1/mouvements', 'DELETE');
  assert.equal(res.status, 200);
  assert.deepEqual((await res.json()).mouvements, []);
  assert.equal(tables.stocks[0].mouvements.length, 1);
  assert.equal(tables.stocks[0].quantite_actuelle, 10);
});

test('le tableau de bord compte seulement les commandes payées dans le chiffre d’affaires', async () => {
  const date = new Date().toISOString();
  tables.commandes = [
    { id: '1', company_id: 'company', statut: 'payee', montant_total: 100, created_at: date, historique_masque: true },
    { id: '2', company_id: 'company', statut: 'en_attente', montant_total: 500, created_at: date },
    { id: '3', company_id: 'company', statut: 'annulee', montant_total: 300, created_at: date },
  ];
  tables.tresorerie_mouvements = [{ id: '1', company_id: 'company', nature: 'sortie', montant: 20, date_mouvement: date }];
  const res = await request('/dashboard/global?period=annee');
  assert.equal(res.status, 200);
  const result = await res.json();
  assert.equal(result.chiffreAffairesTotal, 100);
  assert.equal(result.beneficeNet, 80);
  assert.equal(result.ventesParPeriode[0].total, 100);
});

test('le rapport distingue chiffre d’affaires payé et entrées de trésorerie', async () => {
  tables.commandes = [
    { id: '1', company_id: 'company', statut: 'payee', montant_total: 100 },
    { id: '2', company_id: 'company', statut: 'en_attente', montant_total: 500 },
    { id: '3', company_id: 'company', statut: 'annulee', montant_total: 300 },
  ];
  tables.tresorerie_mouvements = [
    { id: '1', company_id: 'company', nature: 'entree', montant: 150 },
    { id: '2', company_id: 'company', nature: 'sortie', montant: 20 },
  ];
  const res = await request('/reports/global.xlsx');
  assert.equal(res.status, 200);
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(Buffer.from(await res.arrayBuffer()));
  const sheet = workbook.getWorksheet('Synthèse');
  assert.equal(sheet.getCell('B2').value, 100);
  assert.equal(sheet.getCell('B3').value, 150);
  assert.equal(sheet.getCell('B5').value, 80);
});

test('analytique utilise la dernière pesée et conserve un effectif produit nul', async () => {
  tables.bandes[0] = {
    id: 'b1', company_id: 'company', nombre_initial: 10, nombre_actuel: 0, mortalite_totale: 10,
    suivi_journalier: [
      { date: '2020-01-02', poidsMotenG: 2000 },
      { date: '2020-01-03', poidsMotenG: 1500 },
    ],
  };
  const res = await request('/finance/analytique');
  assert.equal(res.status, 200);
  const b = (await res.json()).bandes[0];
  assert.equal(b.effectifProduit, 0);
  assert.equal(b.poidsMoyenKg, 1.5);
  assert.equal(b.coutParKg, null);
});

test('une erreur de lecture du stock ne devient pas un coût nul', async () => {
  tableErrors.stocks = { message: 'lecture stock impossible' };
  const res = await request('/finance/analytique');
  assert.equal(res.status, 500);
  assert.match((await res.json()).message, /lecture stock impossible/);
});
