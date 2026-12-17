const { lireToutesPages } = require('./pagination');

function chiffresAffairesClients(commandes) {
  const totaux = new Map();
  for (const commande of commandes) {
    if (commande.statut !== 'payee') continue;
    const clientId = commande.client_id || commande.client_snapshot?._id;
    if (!clientId) continue;
    const montant = Number(commande.montant_total);
    if (!Number.isFinite(montant)) throw new Error(`Montant invalide pour la commande ${commande.id}`);
    const cle = String(clientId);
    totaux.set(cle, (totaux.get(cle) || 0) + montant);
  }
  return totaux;
}

async function chargerChiffresAffaires(api, companyId) {
  const result = await lireToutesPages(() => api.from('commandes').select('*')
    .eq('company_id', companyId).eq('statut', 'payee'));
  if (result.error) throw new Error(`Calcul du CA client impossible : ${result.error.message}`);
  return chiffresAffairesClients(result.data);
}

function avecChiffresAffaires(clients, totaux) {
  return clients.map((client) => ({
    ...client,
    chiffre_affaires_cumul: totaux.get(String(client.id)) || 0,
    chiffreAffairesCumul: totaux.get(String(client.id)) || 0,
  }));
}

module.exports = { chiffresAffairesClients, chargerChiffresAffaires, avecChiffresAffaires };
