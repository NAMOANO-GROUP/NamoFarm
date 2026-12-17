const { lireToutesPages } = require('./pagination');

async function chargerVentesDatees(api, companyId) {
  const commandes = await lireToutesPages(() => api.from('commandes').select('*')
    .eq('company_id', companyId).eq('statut', 'payee'));
  if (commandes.error) throw new Error(`Impossible de charger les commandes : ${commandes.error.message}`);
  const mouvements = await lireToutesPages(() => api.from('tresorerie_mouvements')
    .select('id,source,nature,date_mouvement,reference_type,reference_id,externe_cle')
    .eq('company_id', companyId));
  if (mouvements.error) throw new Error(`Impossible de charger les dates de paiement : ${mouvements.error.message}`);

  const byId = new Map();
  const byKey = new Map();
  const byReference = new Map();
  function ajouter(index, key, mouvement) {
    if (!key) return;
    if (!index.has(key)) index.set(key, []);
    index.get(key).push(mouvement);
  }
  for (const m of mouvements.data || []) {
    ajouter(byId, String(m.id || ''), m);
    ajouter(byKey, String(m.externe_cle || ''), m);
    if (String(m.reference_type || '').toLowerCase() === 'commande') {
      ajouter(byReference, String(m.reference_id || ''), m);
    }
  }
  const liens = (commandes.data || []).map((commande) => {
    const id = String(commande.id);
    const candidats = new Map();
    for (const mouvement of [
      ...(byId.get(String(commande.dernier_mouvement_tresorerie_id || '')) || []),
      ...(byKey.get(`commande:${id}:payee`) || []),
      ...(byReference.get(id) || []),
    ]) candidats.set(String(mouvement.id), mouvement);
    return { commande, candidats: [...candidats.values()] };
  });
  const proprietaires = new Map();
  for (const lien of liens) {
    for (const m of lien.candidats) {
      const id = String(m.id);
      proprietaires.set(id, (proprietaires.get(id) || 0) + 1);
    }
  }

  return liens.map(({ commande, candidats }) => {
    const creation = new Date(commande.created_at);
    if (!commande.created_at || Number.isNaN(creation.getTime())) {
      throw new Error(`Date de création invalide pour la commande ${commande.id}.`);
    }
    const m = candidats.length === 1 ? candidats[0] : null;
    const paiement = m?.date_mouvement ? new Date(m.date_mouvement) : null;
    const autreCle = /^commande:(.+):payee$/i.exec(String(m?.externe_cle || ''));
    const fiable = m && proprietaires.get(String(m.id)) === 1
      && m.nature === 'entree' && m.source === 'vente'
      && (!commande.dernier_mouvement_tresorerie_id || String(commande.dernier_mouvement_tresorerie_id) === String(m.id))
      && ((!m.reference_type && !m.reference_id)
        || (String(m.reference_type || '').toLowerCase() === 'commande'
          && (!m.reference_id || String(m.reference_id) === String(commande.id))))
      && (!autreCle || autreCle[1] === String(commande.id))
      && paiement && !Number.isNaN(paiement.getTime())
      && paiement.toISOString().slice(0, 10) >= creation.toISOString().slice(0, 10);
    return { commande, date: fiable ? paiement : creation, estimee: !fiable };
  });
}

module.exports = { chargerVentesDatees };
