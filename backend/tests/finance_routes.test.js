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
    if (name === 'planifier_mouvement_stock') {
      return { data: { id: 'plan1', mouvement: args.p_mouvement }, error: null };
    }
    if (name === 'enregistrer_mouvement_stock_atomique') {
      Object.assign(tables.stocks[0], { mouvements: args.p_mouvements_apres, quantite_actuelle: args.p_quantite_apres, prix_unitaire: args.p_prix_apres });
      return { data: structuredClone(tables.stocks[0]), error: null };
    }
    if (name === 'enregistrer_mouvement_cheptel_atomique') {
      return { data: { ...tables.cheptels[0], mouvements: args.p_mouvements_apres, effectif_actuel: args.p_effectif_apres }, error: null };
    }
    if (name === 'archiver_cheptel_atomique') {
      tables.cheptels[0].est_archive = true;
      return { data: structuredClone(tables.cheptels[0]), error: null };
    }
    if (name === 'enregistrer_commande_atomique') {
      return { data: { ...tables.commandes[0], statut: args.p_mode === 'paiement' ? 'payee' : tables.commandes[0].statut, produits: args.p_produits || tables.commandes[0].produits, montant_total: args.p_montant, historique_actions: args.p_historique }, error: null };
    }
    if (name === 'masquer_historique_stock') {
      tables.stocks[0].mouvements = tables.stocks[0].mouvements.map((m) => ({ ...m, historiqueMasque: true }));
      return { data: structuredClone(tables.stocks[0]), error: null };
    }
    if (name === 'rattraper_effectif_commande_atomique') {
      const commande = tables.commandes.find((c) => c.id === args.p_commande_id);
      if (commande.historique_actions.some((h) => h.action === 'effectif_bande_deduit')) {
        return { data: { statut: 'deja_traitee' }, error: null };
      }
      const bande = tables.bandes.find((b) => b.id === args.p_bande_id);
      if (bande.nombre_actuel < args.p_quantite) return { data: { statut: 'insuffisant', bande: bande.nom }, error: null };
      bande.nombre_actuel -= args.p_quantite;
      commande.historique_actions.push({ action: 'effectif_bande_deduit', quantite: args.p_quantite });
      return { data: { statut: 'traitee' }, error: null };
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
app.use('/clients', require('../routes/clients'));
app.use('/fournisseurs', require('../routes/fournisseurs'));
app.use('/crm', require('../routes/crm'));
app.use('/bandes', require('../routes/bandes'));
app.use('/sante', require('../routes/sante'));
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
    stocks: [{ id: 's1', company_id: 'company', nom: 'Aliment', categorie: 'stock', est_archive: false, quantite_actuelle: 10, prix_unitaire: 2, mouvements: [{ type: 'creation', quantite: 10, date: '2020-01-01' }] }],
    cheptels: [{ id: 'c1', company_id: 'company', nom: 'Cheptel', est_archive: false, effectif_actuel: 10, mouvements: [{ type: 'ajustement', quantite: 10, date: '2020-01-01' }] }],
    bandes: [{ id: 'b1', company_id: 'company', nom: 'Bande', est_archive: false, nombre_actuel: 10 }],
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

test('entrée future planifiée sans modifier le stock ni enregistrer la finance immédiatement', async () => {
  const res = await request('/stocks/s1/mouvement', 'POST', {
    type: 'entree', quantite: 5, coutUnitaire: 3, date: '2999-01-01',
  });
  assert.equal(res.status, 200);
  assert.equal((await res.json()).mouvementPlanifie, true);
  assert.equal(calls[0].name, 'planifier_mouvement_stock');
  assert.equal(calls[0].args.p_finance.montant, 15);
  assert.equal(tables.stocks[0].quantite_actuelle, 10);
  assert.equal(tables.tresorerie_mouvements.length, 0);
});

test('la quantité ne peut pas être modifiée sans mouvement d’inventaire', async () => {
  const res = await request('/stocks/s1', 'PUT', { quantiteActuelle: 40 });
  assert.equal(res.status, 400);
  assert.match((await res.json()).message, /ajustement/);
  assert.equal(tables.stocks[0].quantite_actuelle, 10);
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
    { id: '1', company_id: 'company', nature: 'entree', montant: 150, date_mouvement: '2020-01-01' },
    { id: '2', company_id: 'company', nature: 'sortie', montant: 20, date_mouvement: '2020-01-01' },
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

test('rapport : coûts de bande, opérations futures et taux de couvoir', async () => {
  tables.bandes[0] = {
    id: 'b1', company_id: 'company', nom: 'Bande', nombre_initial: 10, nombre_actuel: 9,
    mortalite_totale: 1, cout_fixe_par_sujet: 2, amortissement_par_sujet: 1,
    cout_fixe_forfait: 3, amortissement_forfait: 4,
  };
  tables.commandes[0].statut = 'payee';
  tables.commandes[0].montant_total = 100;
  tables.tresorerie_mouvements = [
    { id: '1', company_id: 'company', nature: 'sortie', montant: 10, date_mouvement: '2020-01-01', reference_type: 'Bande', reference_id: 'b1' },
    { id: '2', company_id: 'company', nature: 'sortie', montant: 500, date_mouvement: '2999-01-01', reference_type: 'Bande', reference_id: 'b1' },
  ];
  tables.stocks[0].mouvements.push({ type: 'sortie', quantite: 5, coutUnitaire: 2, bandeId: 'b1', date: '2020-01-01' });
  tables.couvees = [
    { id: '1', company_id: 'company', statut: 'eclos', nb_oeufs_incubes: 100, nb_eclos: 80 },
    { id: '2', company_id: 'company', statut: 'en_incubation', nb_oeufs_incubes: 100, nb_eclos: null },
    { id: '3', company_id: 'company', statut: 'annule', nb_oeufs_incubes: 100, nb_eclos: 30 },
  ];
  const res = await request('/reports/global.xlsx');
  assert.equal(res.status, 200);
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(Buffer.from(await res.arrayBuffer()));
  const sheet = workbook.getWorksheet('Synthèse');
  assert.equal(sheet.getCell('B4').value, 10);
  assert.equal(sheet.getCell('B5').value, 90);
  assert.equal(sheet.getCell('B17').value, 'Non vérifié');
  assert.equal(sheet.getCell('B18').value, 80);
  const band = workbook.getWorksheet('Performance bandes');
  assert.equal(band.getCell('D2').value, 54);
  assert.equal(band.getCell('E2').value, 46);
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

test('archiver et rétablir un stock conserve ses mouvements et le masque des listes actives', async () => {
  let res = await request('/stocks/s1/archiver', 'POST');
  assert.equal(res.status, 200);
  assert.equal(tables.stocks[0].mouvements.length, 1);
  assert.equal((await (await request('/stocks')).json()).length, 0);
  assert.equal((await (await request('/stocks/archives')).json()).length, 1);
  assert.equal((await request('/stocks/s1/mouvement', 'POST', { type: 'entree', quantite: 1, date: '2025-01-01' })).status, 409);
  res = await request('/stocks/s1/retablir', 'POST');
  assert.equal(res.status, 200);
  assert.equal((await (await request('/stocks')).json()).length, 1);
  assert.equal(tables.stocks[0].quantite_actuelle, 10);
  await request('/stocks/s1', 'DELETE');
  assert.equal(tables.stocks[0].est_archive, true);
  assert.equal(tables.stocks[0].mouvements.length, 1);
});

test('sans pesée, le poids objectif ne crée pas un faux coût au kg', async () => {
  tables.bandes[0] = {
    id: 'b1', company_id: 'company', nombre_initial: 10, nombre_actuel: 10,
    mortalite_totale: 0, objectif_poids_g: 2000, suivi_journalier: [],
    cout_fixe_par_sujet: 100,
  };
  const res = await request('/finance/analytique');
  assert.equal(res.status, 200);
  const b = (await res.json()).bandes[0];
  assert.equal(b.poidsMoyenKg, null);
  assert.equal(b.coutParKg, null);
  assert.equal(b.coutParSujet, 100);
});

test('les ventes suivent la date de paiement fiable et signalent les dates estimées', async () => {
  tables.bandes = [
    { id: 'b1', company_id: 'company', nom: 'B1', batiment: 'A' },
    { id: 'b2', company_id: 'company', nom: 'B2', batiment: 'B' },
  ];
  tables.commandes = [
    { id: 'o1', company_id: 'company', statut: 'payee', bande_id: 'b1', montant_total: 100, created_at: '2025-01-10T12:00:00.000Z' },
    { id: 'o2', company_id: 'company', statut: 'payee', bande_id: 'b1', montant_total: 50, created_at: '2025-02-12T12:00:00.000Z' },
    { id: 'o3', company_id: 'company', statut: 'payee', bande_id: 'b2', montant_total: 60, created_at: '2025-02-02T12:00:00.000Z' },
    { id: 'o4', company_id: 'company', statut: 'payee', bande_id: 'b2', montant_total: 40, created_at: '2024-12-10T12:00:00.000Z' },
  ];
  tables.tresorerie_mouvements = [
    { id: 't1', company_id: 'company', source: 'vente', nature: 'entree', reference_type: 'Commande', reference_id: 'o1', externe_cle: 'commande:o1:payee', date_mouvement: '2025-02-05T12:00:00.000Z' },
    { id: 't2', company_id: 'company', source: 'vente', nature: 'entree', reference_type: 'Commande', reference_id: 'o3', date_mouvement: '2025-03-05T12:00:00.000Z' },
    { id: 't3', company_id: 'company', source: 'vente', nature: 'entree', reference_type: 'Commande', reference_id: 'o3', date_mouvement: '2025-03-06T12:00:00.000Z' },
    { id: 't4', company_id: 'company', source: 'vente', nature: 'entree', reference_type: 'Commande', reference_id: 'o4', date_mouvement: '2025-02-25T12:00:00.000Z' },
  ];
  const january = await (await request('/dashboard/global?year=2025&month=1')).json();
  assert.equal(january.chiffreAffairesTotal, 0);
  assert.equal(january.nbCommandes, 1);
  const february = await (await request('/dashboard/global?year=2025&month=2')).json();
  assert.equal(february.chiffreAffairesTotal, 250);
  assert.equal(february.ventesDatesEstimees, 2);
  assert.equal(february.nbCommandes, 2);
  const filtered = await (await request('/dashboard/global?year=2025&month=2&batiment=A')).json();
  assert.equal(filtered.chiffreAffairesTotal, 150);
  assert.equal(filtered.ventesDatesEstimees, 1);
  const bande = await (await request('/dashboard/global?year=2025&month=2&bandeId=b2')).json();
  assert.equal(bande.chiffreAffairesTotal, 100);
  assert.equal(bande.ventesDatesEstimees, 1);
  const trend = await (await request('/dashboard/tendance-mensuelle?year=2025')).json();
  assert.equal(trend.ventes[0].total, 0);
  assert.equal(trend.ventes[1].total, 250);
  assert.equal(trend.ventes[1].datesEstimees, 2);
  assert.equal(trend.ventes[2].total, 0);
  const previous = await (await request('/dashboard/tendance-mensuelle?year=2024')).json();
  assert.equal(previous.ventes[11].total, 0);
});

test('rattrapage transactionnel : relance sans double retrait et effectif insuffisant signalé', async () => {
  tables.commandes[0].statut = 'payee';
  let res = await request('/commandes/rattrapage-effectifs-bandes', 'POST');
  assert.deepEqual(await res.json(), { commandes: 1, sujets: 2, ignorees: [] });
  assert.equal(tables.bandes[0].nombre_actuel, 8);
  res = await request('/commandes/rattrapage-effectifs-bandes', 'POST');
  assert.deepEqual(await res.json(), { commandes: 0, sujets: 0, ignorees: [] });
  assert.equal(tables.bandes[0].nombre_actuel, 8);
  tables.commandes[0].historique_actions = [];
  tables.commandes[0].produits[0].quantite = 20;
  res = await request('/commandes/rattrapage-effectifs-bandes', 'POST');
  assert.equal((await res.json()).ignorees.length, 1);
  assert.equal(tables.bandes[0].nombre_actuel, 8);
});

test('stock historique incohérent : inventaire obligatoire avant les mouvements', async () => {
  tables.stocks[0].quantite_actuelle = 100;
  tables.stocks[0].mouvements = [];
  const date = new Date(Date.now() + 10000).toISOString();
  let res = await request('/stocks/s1/mouvement', 'POST', { type: 'entree', quantite: 20, date });
  assert.equal(res.status, 409);
  assert.match((await res.json()).message, /inventaire/);
  assert.equal(calls.length, 0);
  res = await request('/stocks/s1/mouvement', 'POST', { type: 'ajustement', quantite: 100, date });
  assert.equal(res.status, 200);
  await new Promise((resolve) => setTimeout(resolve, 5));
  const dateReelle = new Date().toISOString();
  res = await request('/stocks/s1/mouvement', 'POST', { type: 'entree', quantite: 20, date: dateReelle });
  assert.equal(res.status, 200);
  res = await request('/stocks/s1/mouvement', 'POST', { type: 'entree', quantite: 10, date: dateReelle });
  assert.equal(res.status, 200);
  assert.equal(tables.stocks[0].quantite_actuelle, 130);
});

test('bande fermée archivée sans perdre son bilan puis rétablie', async () => {
  Object.assign(tables.bandes[0], { statut: 'fermee', nombre_initial: 10, mortalite_totale: 0 });
  tables.commandes[0].statut = 'payee';
  let res = await request('/bandes/b1/archiver', 'POST');
  assert.equal(res.status, 200);
  assert.equal(tables.bandes[0].est_archive, true);
  assert.equal((await (await request('/bandes/historique')).json()).length, 0);
  assert.equal((await (await request('/bandes/archives')).json()).length, 1);
  const analytique = await (await request('/finance/analytique')).json();
  assert.equal(analytique.bandes[0].revenus, 20);
  res = await request('/bandes/b1/retablir', 'POST');
  assert.equal(res.status, 200);
  assert.equal(tables.bandes[0].est_archive, false);
  assert.equal((await request('/bandes/b1', 'DELETE')).status, 200);
  assert.equal(tables.bandes[0].est_archive, true);
});

test('listes de bandes : migration absente signalée', async () => {
  tableErrors.bandes = { code: '42703', message: 'column bandes.est_archive does not exist' };
  for (const path of ['/bandes/actives', '/bandes/historique', '/bandes/archives']) {
    const res = await request(path);
    assert.equal(res.status, 503);
    assert.match((await res.json()).message, /add_archives_elevage_et_prophylaxie_atomique.sql/);
  }
});

test('archive d’un troupeau : effectif nul obligatoire et historique conservé', async () => {
  let res = await request('/cheptel/c1/archiver', 'POST');
  assert.equal(res.status, 409);
  assert.equal(tables.cheptels[0].est_archive, false);
  tables.cheptels[0].effectif_actuel = 0;
  tables.cheptels[0].mouvements.push({ type: 'sortie', quantite: 10, date: '2020-01-02' });
  res = await request('/cheptel/c1/archiver', 'POST');
  assert.equal(res.status, 200);
  assert.equal((await (await request('/cheptel')).json()).length, 0);
  assert.equal((await (await request('/cheptel/archives')).json())[0].mouvements.length, 2);
  assert.equal((await request('/cheptel/c1/retablir', 'POST')).status, 200);
  assert.equal(tables.cheptels[0].est_archive, false);
  assert.equal((await request('/cheptel/c1', 'DELETE')).status, 200);
  assert.equal(tables.cheptels[0].mouvements.length, 2);
});

test('suppression d’un mouvement de cheptel signale un conflit sans écraser un ajout', async () => {
  tables.cheptels[0].mouvements[0]._id = 'm1';
  rpcError = { code: '40001', message: 'Troupeau modifié' };
  const res = await request('/cheptel/c1/mouvements/m1', 'DELETE');
  assert.equal(res.status, 409);
  assert.equal(calls[0].name, 'enregistrer_mouvement_cheptel_atomique');
  assert.equal(calls[0].args.p_mouvements_avant.length, 1);
  assert.equal(tables.cheptels[0].mouvements.length, 1);
});

test('archiver puis rétablir un client conserve ses commandes et interactions', async () => {
  tables.clients = [{ id: 'c1', company_id: 'company', nom: 'Client', statut: 'actif', est_archive: false }];
  tables.commandes[0].client_id = 'c1';
  tables.crm_interactions = [{ id: 'i1', company_id: 'company', client_id: 'c1', contenu: 'Appel' }];
  let res = await request('/clients/c1', 'DELETE');
  assert.equal(res.status, 200);
  assert.equal(tables.clients[0].est_archive, true);
  assert.equal(tables.commandes[0].client_id, 'c1');
  assert.equal(tables.crm_interactions[0].contenu, 'Appel');
  res = await request('/clients/archives');
  assert.equal((await res.json()).length, 1);
  res = await request('/clients/c1/retablir', 'PUT');
  assert.equal(res.status, 200);
  assert.equal(tables.clients[0].est_archive, false);
});

test('le CA client utilise toutes les commandes payées sans inclure les commandes en attente', async () => {
  tables.clients = [{ id: 'c1', company_id: 'company', nom: 'Client', statut: 'actif', est_archive: false, chiffre_affaires_cumul: 999 }];
  tables.commandes = [
    { id: '1', company_id: 'company', client_id: 'c1', statut: 'payee', montant_total: 100 },
    { id: '2', company_id: 'company', client_id: 'c1', statut: 'payee', montant_total: 50 },
    { id: '3', company_id: 'company', client_id: 'c1', statut: 'en_attente', montant_total: 300 },
    { id: '4', company_id: 'company', client_id: null, client_snapshot: { _id: 'c1' }, statut: 'payee', montant_total: 25 },
  ];
  tables.crm_taches = [];
  tables.crm_interactions = [];
  let res = await request('/clients');
  assert.equal(res.status, 200);
  assert.equal((await res.json())[0].chiffreAffairesCumul, 175);
  res = await request('/crm/dashboard');
  assert.equal(res.status, 200);
  assert.equal((await res.json()).topClients[0].chiffreAffairesCumul, 175);
});

test('les clients et alertes de stock ne sont pas tronqués par la limite serveur', async () => {
  tables.clients = ['c1', 'c2', 'c3'].map((id) => ({
    id, company_id: 'company', nom: id, statut: 'actif', est_archive: false,
  }));
  tables.stocks = ['s1', 's2', 's3'].map((id) => ({
    id, company_id: 'company', nom: id, categorie: 'aliment', est_archive: false,
    quantite_actuelle: 0, seuil_alerte: 1, mouvements: [],
  }));
  let res = await request('/clients');
  assert.equal((await res.json()).length, 3);
  res = await request('/stocks/alertes');
  assert.equal((await res.json()).length, 3);
});

test('fournisseurs, traitements, tâches CRM et bandes restent complets malgré une limite serveur', async () => {
  tables.clients = ['c1', 'c2', 'c3'].map((id) => ({ id, company_id: 'company', nom: id, statut: 'fournisseur' }));
  tables.traitements_sanitaires = ['t1', 't2', 't3'].map((id) => ({ id, company_id: 'company', date_traitement: '2020-01-01', produit: id, delai_attente_jours: 0 }));
  tables.crm_taches = ['t1', 't2', 't3'].map((id) => ({ id, company_id: 'company', client_id: 'c3', titre: id }));
  tables.bandes = ['b1', 'b2', 'b3'].map((id) => ({ id, company_id: 'company', statut: 'fermee', est_archive: false, date_fermeture: '2020-01-01' }));
  for (const path of ['/fournisseurs', '/fournisseurs/recherche?q=c3', '/sante/traitements', '/crm/taches', '/bandes/historique']) {
    const res = await request(path);
    assert.equal(res.status, 200, path);
    const data = await res.json();
    assert.equal(data.length, path.includes('recherche') ? 1 : 3, path);
    if (path === '/crm/taches') assert.equal(data[0].clientId.nom, 'c3');
  }
  tableErrors.traitements_sanitaires = { message: 'Could not find the table traitements_sanitaires in the schema cache' };
  assert.equal((await request('/sante/traitements')).status, 503);
});

test('délai sanitaire invalide refusé et vérification limitée à la bande de commande', async () => {
  for (const value of [-1, 'incorrect', '', null, 1.5, 2147483648]) {
    assert.equal((await request('/sante/traitements', 'POST', { produit: 'A', delaiAttenteJours: value })).status, 400);
    assert.equal((await request('/sante/traitements/t1', 'PUT', { delaiAttenteJours: value })).status, 400);
  }
  tables.traitements_sanitaires = [
    { id: 't1', company_id: 'company', bande_id: 'b1', date_traitement: '2026-01-01', delai_attente_jours: 7, produit: 'A' },
    { id: 't2', company_id: 'company', bande_id: 'b2', date_traitement: '2026-01-01', delai_attente_jours: 7, produit: 'B' },
    { id: 't3', company_id: 'company', bande_id: null, date_traitement: '2026-01-01', delai_attente_jours: 7, produit: 'C' },
  ];
  let res = await request('/commandes/o1/avertissement-sanitaire');
  assert.equal(res.status, 200);
  assert.deepEqual((await res.json()).traitements.map((t) => t.produit), ['A', 'C']);
  tables.commandes[0].bande_id = null;
  res = await request('/commandes/o1/avertissement-sanitaire');
  assert.equal((await res.json()).bandeConnue, false);
  tables.commandes[0].bande_id = 'b1';
  tableErrors.traitements_sanitaires = { message: 'Erreur de lecture' };
  assert.equal((await request('/commandes/o1/avertissement-sanitaire')).status, 503);
});

test('interaction CRM : erreur ou migration absente ne sont pas présentées comme un succès', async () => {
  rpcError = { code: 'PGRST202', message: 'fonction absente' };
  const res = await request('/crm/clients/c1/interactions', 'POST', { type: 'appel', contenu: 'Appel' });
  assert.equal(res.status, 503);
  assert.match((await res.json()).message, /add_sante_crm_fiabilite/);
  assert.equal(calls[0].name, 'enregistrer_interaction_crm_atomique');
  assert.equal(calls[0].args.p_client_id, 'c1');
});
