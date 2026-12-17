const test = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');

const supabase = require('../services/supabase');
const scope = require('../services/company_scope');
let commande;
let appels;
let conflit;

supabase.getAdminClient = () => ({
  from() {
    const query = {
      select() { return query; },
      eq() { return query; },
      async maybeSingle() { return { data: structuredClone(commande), error: null }; },
    };
    return query;
  },
  async rpc(name, args) {
    appels.push({ name, args: structuredClone(args) });
    if (conflit) return { error: { code: '40001', message: 'Commande modifiée' } };
    if (args.p_supprimer) return { data: commande, error: null };
    commande = { ...commande, ...args.p_modifications };
    return { data: structuredClone(commande), error: null };
  },
});
supabase.logAudit = async () => {};
scope.getCompanyIdForUser = async () => 'company';
const app = express();
app.use(express.json());
app.use((req, res, next) => { req.user = { id: 'user', role: 'admin' }; next(); });
app.use('/commandes', require('../routes/commandes'));

let server;
let url;
test.before(async () => {
  server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  url = `http://127.0.0.1:${server.address().port}/commandes/c1`;
});
test.after(() => new Promise((resolve, reject) => server.close((err) => err ? reject(err) : resolve())));
test.beforeEach(() => {
  commande = {
    id: 'c1', company_id: 'company', statut: 'en_attente',
    produits: [{ nom: 'Poulet', quantite: 1, prixUnitaire: 100 }],
    montant_total: 100, livraisons: [], historique_actions: [], commentaires: [],
  };
  appels = [];
  conflit = false;
});

test('ajoute une livraison sans altérer la copie utilisée pour détecter les conflits', async () => {
  const res = await fetch(`${url}/livraisons`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ dateLivraisonPrevue: '2026-12-20', fraisLivraison: 10 }),
  });
  assert.equal(res.status, 201);
  assert.equal(appels[0].name, 'modifier_commande_non_payee_atomique');
  assert.deepEqual(appels[0].args.p_commande_avant.livraisons, []);
  assert.deepEqual(appels[0].args.p_commande_avant.historique_actions, []);
  assert.equal(appels[0].args.p_modifications.montant_total, 110);
});

test('refuse la suppression si la commande a changé après sa lecture', async () => {
  conflit = true;
  const res = await fetch(url, { method: 'DELETE' });
  assert.equal(res.status, 409);
  assert.equal(appels[0].args.p_supprimer, true);
});
