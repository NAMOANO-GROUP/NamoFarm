const { lireToutesPages } = require('./pagination');
const { recalculerQuantite, historiqueStockCoherent, messageInventaire } = require('./stock_inventaire');

async function signalerEchec(api, planifie, message) {
  const result = await api.from('mouvements_stock_planifies')
    .update({ statut: 'erreur', erreur: message, updated_at: new Date().toISOString() })
    .eq('company_id', planifie.company_id).eq('id', planifie.id).eq('statut', 'planifie')
    .select('id').maybeSingle();
  if (result.error) throw new Error(`Impossible de signaler l'échec du mouvement planifié : ${result.error.message}`);
  return Boolean(result.data);
}

async function appliquerPlanifie(api, planifie) {
  for (let tentative = 0; tentative < 3; tentative += 1) {
    const stockRes = await api.from('stocks').select('*')
      .eq('company_id', planifie.company_id).eq('id', planifie.stock_id).maybeSingle();
    if (stockRes.error) throw new Error(`Lecture du stock planifié impossible : ${stockRes.error.message}`);
    const stock = stockRes.data;
    if (!stock || stock.est_archive) {
      return !(await signalerEchec(api, planifie, 'Stock introuvable ou archivé. Rétablissez-le avant de réessayer.'));
    }
    const mouvements = Array.isArray(stock.mouvements) ? stock.mouvements : [];
    if (!historiqueStockCoherent(stock, mouvements)) {
      return !(await signalerEchec(api, planifie, messageInventaire));
    }
    const apres = [...mouvements, planifie.mouvement];
    const quantite = recalculerQuantite(apres);
    if (!Number.isFinite(quantite) || quantite < 0) {
      return !(await signalerEchec(api, planifie, 'Stock insuffisant ou historique invalide à la date prévue.'));
    }
    const saved = await api.rpc('appliquer_mouvement_stock_planifie', {
      p_company_id: planifie.company_id, p_planifie_id: planifie.id, p_stock_id: planifie.stock_id,
      p_mouvements_avant: stock.mouvements, p_quantite_avant: stock.quantite_actuelle,
      p_prix_avant: stock.prix_unitaire, p_mouvements_apres: apres, p_quantite_apres: quantite,
      p_prix_apres: planifie.prix_unitaire ?? stock.prix_unitaire,
    });
    if (!saved.error) return saved.data?.statut !== 'erreur';
    if (saved.error.code === '40001') continue;
    if (saved.error.code === 'PGRST202') throw new Error('Exécutez add_mouvements_stock_planifies.sql dans Supabase.');
    return !(await signalerEchec(api, planifie, saved.error.message));
  }
  throw new Error('Le stock change pendant le traitement des mouvements planifiés. Réessayez.');
}

async function traiterStocksPlanifies(api, companyId = null, maintenant = new Date()) {
  const due = await lireToutesPages(() => {
    let query = api.from('mouvements_stock_planifies').select('*')
      .in('statut', ['planifie', 'erreur']).lte('date_prevue', maintenant.toISOString());
    if (companyId) query = query.eq('company_id', companyId);
    return query;
  });
  if (due.error) {
    if ((due.error.message || '').includes('mouvements_stock_planifies')) {
      throw new Error('Exécutez add_mouvements_stock_planifies.sql dans Supabase.');
    }
    throw new Error(`Lecture des mouvements planifiés impossible : ${due.error.message}`);
  }
  due.data.sort((a, b) => new Date(a.date_prevue) - new Date(b.date_prevue) || String(a.id).localeCompare(String(b.id)));
  const bloques = new Set();
  for (const planifie of due.data) {
    const stockKey = `${planifie.company_id}:${planifie.stock_id}`;
    if (planifie.statut === 'erreur') bloques.add(stockKey);
    if (bloques.has(stockKey)) continue;
    if (!(await appliquerPlanifie(api, planifie))) bloques.add(stockKey);
  }
}

module.exports = { traiterStocksPlanifies };
