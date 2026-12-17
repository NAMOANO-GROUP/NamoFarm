const { lireToutesPages } = require('./pagination');

async function fetchConsommationByBande(api, companyId, dateMax = null) {
  const consoByBande = new Map();
  const stocksRes = await lireToutesPages(() => api
    .from('stocks')
    .select('id,mouvements')
    .eq('company_id', companyId));
  if (stocksRes.error) throw new Error(`Impossible de charger la consommation de stock : ${stocksRes.error.message}`);

  for (const stock of stocksRes.data || []) {
    const mouvements = Array.isArray(stock.mouvements) ? stock.mouvements : [];
    for (const mvt of mouvements) {
      if ((mvt?.type || '') !== 'sortie') continue;
      if (dateMax && mvt.date && new Date(mvt.date) > dateMax) continue;
      const bandeId = mvt.bandeId || mvt.bande_id;
      if (!bandeId) continue;
      const valeur = Number(mvt.quantite || 0) * Number(mvt.coutUnitaire || 0);
      if (!valeur) continue;
      const key = String(bandeId);
      consoByBande.set(key, (consoByBande.get(key) || 0) + valeur);
    }
  }
  return consoByBande;
}

function coutsFixesBande(bande) {
  const effectifProduit = Math.max(0, Number(bande.nombre_initial || 0) - Number(bande.mortalite_totale || 0));
  const coutFixe = Number(bande.cout_fixe_par_sujet || 0) * effectifProduit + Number(bande.cout_fixe_forfait || 0);
  const coutAmortissement = Number(bande.amortissement_par_sujet || 0) * effectifProduit + Number(bande.amortissement_forfait || 0);
  return { effectifProduit, coutFixe, coutAmortissement };
}

module.exports = { fetchConsommationByBande, coutsFixesBande };
