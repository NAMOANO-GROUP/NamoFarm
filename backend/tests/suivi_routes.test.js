const test = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');

const supabase = require('../services/supabase');
const scope = require('../services/company_scope');
let bande;
let stock;
let secondStock;
let rpcCalls;
let rpcError;

supabase.getAdminClient = () => ({
  from(table) {
    let id;
    const query = {
      select() { return query; },
      eq(key, value) { if (key === 'id') id = value; return query; },
      async maybeSingle() { return { data: table === 'bandes' ? bande : (id === 'st2' ? secondStock : stock), error: null }; },
    };
    return query;
  },
  async rpc(name, args) {
    rpcCalls.push({ name, args });
    if (rpcError) return { error: rpcError };
    return {
      data: {
        ...bande,
        suivi_journalier: args.p_suivi_apres,
        nombre_actuel: args.p_nombre_apres,
        mortalite_totale: args.p_mortalite_apres,
        evenements_previsionnels: args.p_evenements_apres,
      },
      error: null,
    };
  },
});
scope.getCompanyIdForUser = async () => 'company';
const router = require('../routes/bandes');
const app = express();
app.use(express.json());
app.use((req, res, next) => { req.user = { id: 'user', role: 'admin' }; next(); });
app.use('/bandes', router);

let server;
let url;
test.before(async () => {
  server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  url = `http://127.0.0.1:${server.address().port}/bandes/b1`;
});
test.after(() => new Promise((resolve, reject) => server.close((err) => err ? reject(err) : resolve())));
test.beforeEach(() => {
  bande = {
    id: 'b1', company_id: 'company', nom: 'Bande',
    date_ouverture: '2026-10-01T00:00:00Z', nombre_initial: 100,
    nombre_actuel: 97, mortalite_totale: 3,
    suivi_journalier: [{ _id: 's1', date: '2026-10-02T00:00:00.000Z', mortaliteJour: 3, alimentationKg: 10, alimentationStockId: 'st1', champHistorique: 'conservé' }],
    evenements_previsionnels: [{ _id: 'e1', statut: 'planifie', description: 'Vaccin', prophylaxieStockId: 'st2', prophylaxieQuantite: 4 }],
  };
  stock = { id: 'st1', categorie: 'aliment', quantite_actuelle: 90, mouvements: [
    { type: 'creation', quantite: 100, date: '2026-10-01' },
    { type: 'sortie', suiviId: 's1', quantite: 10, date: '2026-10-02' },
  ] };
  secondStock = { id: 'st2', nom: 'Autre aliment', categorie: 'aliment', quantite_actuelle: 40, prix_unitaire: 5, mouvements: [{ type: 'creation', quantite: 40, date: '2026-10-01' }] };
  rpcCalls = [];
  rpcError = null;
});

async function revision() {
  const res = await fetch(`${url}/suivis`);
  assert.equal(res.status, 200);
  return (await res.json())[0]._revision;
}

test('correction mixte transmise atomiquement sans perdre les champs historiques', async () => {
  const rev = await revision();
  const res = await fetch(`${url}/suivi/s1`, {
    method: 'PUT', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ revision: rev, mortaliteJour: 2, alimentationKg: 8 }),
  });
  assert.equal(res.status, 200);
  assert.equal(rpcCalls.length, 1);
  const args = rpcCalls[0].args;
  assert.equal(args.p_nombre_apres, 98);
  assert.equal(args.p_stock_quantite_apres, 92);
  assert.equal(args.p_suivi_apres[0].champHistorique, 'conservé');
});

test('la suppression refuse une révision périmée ou un stock inconnu', async () => {
  const rev = await revision();
  bande.suivi_journalier[0].observations = 'modifié ailleurs';
  const stale = await fetch(`${url}/suivi/s1?revision=${rev}`, { method: 'DELETE' });
  assert.equal(stale.status, 409);
  delete bande.suivi_journalier[0].alimentationStockId;
  const latest = await revision();
  const missing = await fetch(`${url}/suivi/s1?revision=${latest}`, { method: 'DELETE' });
  assert.equal(missing.status, 409);
  assert.equal(rpcCalls.length, 0);
});

test('absence de migration SQL signalée explicitement', async () => {
  const rev = await revision();
  rpcError = { code: 'PGRST202', message: 'fonction introuvable' };
  const res = await fetch(`${url}/suivi/s1`, {
    method: 'PUT', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ revision: rev, observations: 'texte corrigé' }),
  });

  assert.equal(res.status, 503);
  assert.match((await res.json()).message, /script SQL/);
});

test('les pesées et le climat protègent le suivi existant contre les modifications concurrentes', async () => {
  for (const [path, body] of [['poids', { poidsValeurs: [125] }], ['climat', { temperature: 25 }]]) {
    const res = await fetch(`${url}/${path}`, {
      method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body),
    });
    assert.equal(res.status, 201);
    const args = rpcCalls.at(-1).args;
    assert.deepEqual(args.p_suivi_avant, bande.suivi_journalier);
    assert.equal(args.p_suivi_apres[0].champHistorique, 'conservé');
    assert.equal(args.p_suivi_apres.length, 2);
  }
  rpcError = { code: '40001', message: 'Bande modifiée' };
  const conflict = await fetch(`${url}/poids`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ poidsValeurs: [125] }),
  });
  assert.equal(conflict.status, 409);
});

test('événement sanitaire : instantané conservé et conflit signalé', async () => {
  bande.evenements_sante = [{ _id: 'ancien', champHistorique: 'conservé' }];
  const envoyer = () => fetch(`${url}/sante`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ type: 'vaccination', description: 'Vaccin' }),
  });
  assert.equal((await envoyer()).status, 201);
  assert.equal(rpcCalls[0].name, 'ajouter_evenement_sante_atomique');
  assert.deepEqual(rpcCalls[0].args.p_evenements_avant, bande.evenements_sante);
  assert.equal(rpcCalls[0].args.p_evenements_apres[0].champHistorique, 'conservé');
  rpcError = { code: '40001', message: 'Bande modifiée' };
  assert.equal((await envoyer()).status, 409);
  rpcError = { code: 'PGRST202', message: 'Migration absente' };
  const res = await envoyer();
  assert.equal(res.status, 503);
  assert.match((await res.json()).message, /add_sante_crm_fiabilite/);
});

test('la suppression du poids conserve les autres données de la saisie', async () => {
  bande.suivi_journalier[0].poidsMotenG = 500;
  const res = await fetch(`${url}/poids/s1`, { method: 'DELETE' });
  assert.equal(res.status, 200);
  assert.equal(rpcCalls[0].args.p_suivi_apres[0].champHistorique, 'conservé');
  assert.equal(rpcCalls[0].args.p_suivi_apres[0].poidsMotenG, 0);
});

test('refuse une mortalité supérieure aux sujets présents', async () => {
  const res = await fetch(`${url}/mortalite`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ mortaliteJour: 98 }),
  });
  assert.equal(res.status, 400);
  assert.match((await res.json()).message, /dépasse/);
});

test('création du suivi lie stock et bande atomiquement', async () => {
  const res = await fetch(`${url}/suivi`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ alimentationKg: 4, alimentationStockId: 'st1', mortaliteJour: 2, observations: 'Contrôle' }),
  });
  assert.equal(res.status, 201);
  assert.equal(rpcCalls[0].name, 'corriger_suivi_bande_atomique');
  assert.equal(rpcCalls[0].args.p_stock_mouvements_avant.length, 2);
  assert.equal(rpcCalls[0].args.p_stock_quantite_apres, 86);
  assert.equal(rpcCalls[0].args.p_nombre_apres, 95);
});

test('conflit de mortalité signalé sans écriture partielle', async () => {
  rpcError = { code: '40001', message: 'Bande modifiée' };
  const res = await fetch(`${url}/mortalite`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ mortaliteJour: 2 }),
  });
  assert.equal(res.status, 409);
  assert.equal(bande.nombre_actuel, 97);
});

test('changement alimentaire transmet les deux instantanés sans modifier les tableaux originaux', async () => {
    const res = await fetch(`${url}/suivi/s1/alimentation`, {
      method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ alimentationStockId: 'st2' }),
    });
    assert.equal(res.status, 200);
    assert.equal(rpcCalls[0].name, 'corriger_alimentation_bande_atomique');
    const args = rpcCalls[0].args;
    assert.equal(args.p_ancien_mouvements_avant.length, 2);
    assert.equal(args.p_nouveau_mouvements_avant.length, 1);
    assert.equal(args.p_ancien_quantite_apres, 100);
    assert.equal(args.p_nouveau_quantite_apres, 30);
    assert.equal(args.p_nouveau_mouvements_apres[1].coutUnitaire, 5);
    assert.equal(stock.mouvements.length, 2);
    assert.equal(secondStock.mouvements.length, 1);
  });

  test('même aliment utilise la transaction, et stock insuffisant ou mouvement ambigu sont refusés', async () => {
    const modifier = (id) => fetch(`${url}/suivi/s1/alimentation`, {
      method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ alimentationStockId: id }),
    });
    assert.equal((await modifier('st1')).status, 200);
    assert.equal(rpcCalls[0].args.p_ancien_id, rpcCalls[0].args.p_nouveau_id);
    rpcCalls = [];
    secondStock.quantite_actuelle = 5;
    secondStock.mouvements[0].quantite = 5;
    assert.equal((await modifier('st2')).status, 400);
    stock.mouvements[0].quantite = 110;
    stock.mouvements.push({ type: 'sortie', suiviId: 's1', quantite: 10, date: '2026-10-02' });
    assert.equal((await modifier('st2')).status, 409);
    assert.equal(rpcCalls.length, 0);
  });

test('prophylaxie : tâche et stock sont transmis ensemble sans modifier les instantanés', async () => {
  secondStock.categorie = 'medicament';
  const res = await fetch(`${url}/evenements-previsionnels/e1/terminer`, {
    method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify({}),
  });
  assert.equal(res.status, 200);
  const call = rpcCalls[0];
  assert.equal(call.name, 'enregistrer_evenements_bande_atomique');
  assert.equal(call.args.p_evenements_avant[0].statut, 'planifie');
  assert.equal(call.args.p_evenements_apres[0].statut, 'termine');
  assert.equal(call.args.p_mouvements_avant.length, 1);
  assert.equal(call.args.p_mouvements_apres.length, 2);
  assert.equal(call.args.p_quantite_apres, 36);
  assert.equal(secondStock.mouvements.length, 1);
  assert.equal(bande.evenements_previsionnels[0].statut, 'planifie');
});

test('prophylaxie : conflit et migration manquante sont signalés', async () => {
  secondStock.categorie = 'medicament';
  const terminer = () => fetch(`${url}/evenements-previsionnels/e1/terminer`, {
    method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify({}),
  });
  rpcError = { code: '40001', message: 'Stock modifié' };
  assert.equal((await terminer()).status, 409);
  rpcError = { code: 'PGRST202', message: 'fonction introuvable' };
  assert.equal((await terminer()).status, 503);
});

test('prophylaxie : stock insuffisant sans enregistrement partiel', async () => {
  secondStock.categorie = 'medicament';
  secondStock.quantite_actuelle = 3;
  secondStock.mouvements[0].quantite = 3;
  const res = await fetch(`${url}/evenements-previsionnels/e1/terminer`, {
    method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify({}),
  });
  assert.equal(res.status, 400);
  assert.equal(rpcCalls.length, 0);
  assert.equal(bande.evenements_previsionnels[0].statut, 'planifie');
});

test('les saisies antidatées respectent les inventaires ultérieurs', async () => {
    stock.mouvements.push({ type: 'ajustement', quantite: 80, date: '2026-10-10' });
    stock.quantite_actuelle = 80;
    const creation = await fetch(`${url}/suivi`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ alimentationKg: 4, alimentationStockId: 'st1', mortaliteJour: 0, observations: 'Contrôle', date: '2026-10-03' }),
    });
    assert.equal(creation.status, 201);
    assert.equal(rpcCalls.at(-1).args.p_stock_quantite_apres, 80);

    const rev = await revision();
    const correction = await fetch(`${url}/suivi/s1`, {
      method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ revision: rev, alimentationKg: 8 }),
    });
    assert.equal(correction.status, 200);
    assert.equal(rpcCalls.at(-1).args.p_stock_quantite_apres, 80);

    secondStock.mouvements.push({ type: 'ajustement', quantite: 30, date: '2026-10-10' });
    secondStock.quantite_actuelle = 30;
    const changement = await fetch(`${url}/suivi/s1/alimentation`, {
      method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ alimentationStockId: 'st2' }),
    });
    assert.equal(changement.status, 200);
    assert.equal(rpcCalls.at(-1).args.p_ancien_quantite_apres, 80);
    assert.equal(rpcCalls.at(-1).args.p_nouveau_quantite_apres, 30);

    secondStock.categorie = 'medicament';
    const prophylaxie = await fetch(`${url}/evenements-previsionnels/e1/terminer`, {
      method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ dateRealisation: '2026-10-03' }),
    });
    assert.equal(prophylaxie.status, 200);
    assert.equal(rpcCalls.at(-1).args.p_quantite_apres, 30);
});

  test('la correction alimentaire signale migration absente et conflits', async () => {
    const modifier = () => fetch(`${url}/suivi/s1/alimentation`, {
      method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ alimentationStockId: 'st2' }),
    });
    rpcError = { code: 'PGRST202', message: 'fonction introuvable' };
    const missing = await modifier();
    assert.equal(missing.status, 503);
    assert.match((await missing.json()).message, /add_archivage_stocks/);
    rpcError = { code: '40001', message: 'Stock modifié' };
    assert.equal((await modifier()).status, 409);
  });
