function recalculerQuantite(mouvements = []) {
  const ordonnes = mouvements
    .map((mouvement, index) => ({ mouvement, index }))
    .sort((a, b) => {
      const diff = new Date(a.mouvement.date).getTime() - new Date(b.mouvement.date).getTime();
      return diff || a.index - b.index;
    });
  let quantite = 0;
  for (const { mouvement } of ordonnes) {
    if (mouvement.type === 'creation' || mouvement.type === 'ajustement') {
      quantite = Number(mouvement.quantite || 0);
    } else if (mouvement.type === 'entree') {
      quantite += Number(mouvement.quantite || 0);
    } else if (mouvement.type === 'sortie') {
      quantite -= Number(mouvement.quantite || 0);
    }
  }
  return quantite;
}

function historiqueStockCoherent(row, mouvements) {
  const quantite = Number(row.quantite_actuelle);
  const calculee = recalculerQuantite(mouvements);
  return Number.isFinite(quantite) && Number.isFinite(calculee) && Math.abs(quantite - calculee) < 0.000001;
}

const messageInventaire = 'Historique incomplet ou incohérent : vérifiez la quantité réelle et enregistrez un ajustement d’inventaire avant toute entrée ou sortie.';

module.exports = { recalculerQuantite, historiqueStockCoherent, messageInventaire };
