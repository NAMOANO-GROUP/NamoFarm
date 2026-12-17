// Modification et suppression d'une saisie du suivi journalier (poids, alimentation, mortalité, climat).

const crypto = require('crypto');
const CHAMPS_NUMERIQUES = ['mortaliteJour', 'alimentationKg', 'eauLitres', 'poidsMotenG', 'temperature', 'humidite'];

const revisionSuivi = (saisie) => crypto.createHash('sha256').update(JSON.stringify(saisie)).digest('hex');

function identifiantSuivi(saisie, index) {
  return saisie._id || `ancien-${index}-${revisionSuivi(saisie)}`;
}

function num(v) {
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
}

/** Permissions nécessaires selon ce que contient la saisie (avant ou après correction). */
function permissionsSaisie(...entrees) {
  const p = new Set();
  for (const e of entrees) {
    if (!e) continue;
    if (num(e.mortaliteJour) > 0) p.add('bandes.mortalite.create');
    if (num(e.alimentationKg) > 0 || num(e.eauLitres) > 0) p.add('bandes.suivi.create');
    if (num(e.poidsMotenG) > 0) p.add('bandes.poids.create');
    if (num(e.temperature) !== 0 || num(e.humidite) !== 0) p.add('bandes.climat.create');
  }
  if (p.size === 0) p.add('bandes.suivi.create');
  return [...p];
}

/**
 * Applique une correction à une saisie. Seuls les champs présents dans `modifs` changent.
 * Lève une erreur (message en français) si la correction n'est pas valide.
 */
function corrigerSaisie(entree, modifs = {}) {
  const out = { ...entree };
  for (const k of CHAMPS_NUMERIQUES) {
    if (modifs[k] === undefined || modifs[k] === null || modifs[k] === '') continue;
    const v = Number(modifs[k]);
    if (!Number.isFinite(v)) throw new Error(`Valeur invalide pour ${k}`);
    if (k !== 'temperature' && v < 0) throw new Error('Les quantités ne peuvent pas être négatives');
    out[k] = k === 'mortaliteJour' ? Math.round(v) : v;
  }
  if (modifs.observations !== undefined) out.observations = String(modifs.observations ?? '').trim();
  if (modifs.date !== undefined) {
    const d = new Date(modifs.date);
    if (Number.isNaN(d.getTime())) throw new Error('Date invalide');
    out.date = d.toISOString();
  }
  // Poids moyen corrigé à la main : le détail des pesées ne correspond plus.
  if (num(out.poidsMotenG) !== num(entree.poidsMotenG)) {
    delete out.poidsValeurs;
    if (num(out.poidsMotenG) > 0) {
      out.poidsMinG = num(out.poidsMotenG);
      out.poidsMaxG = num(out.poidsMotenG);
    } else {
      delete out.poidsMinG;
      delete out.poidsMaxG;
    }
  }
  if (num(entree.alimentationKg) > 0 && num(out.alimentationKg) <= 0) {
    throw new Error('Pour retirer une saisie d’alimentation, supprimez-la');
  }
  const vide = CHAMPS_NUMERIQUES.every((k) => num(out[k]) === 0);
  if (vide) throw new Error('La saisie ne contient plus aucune valeur : supprimez-la plutôt');
  return out;
}

/**
 * Nouveaux effectifs après la correction (ou la suppression si `apres` est null).
 * Refuse si l'effectif présent devient négatif.
 */
function effectifsApres(bande, avant, apres) {
  const delta = num(apres ? apres.mortaliteJour : 0) - num(avant.mortaliteJour);
  const nombreActuel = num(bande.nombreActuel) - delta;
  const mortaliteTotale = num(bande.mortaliteTotale) + delta;
  if (nombreActuel < 0) throw new Error('Plus de morts que de sujets présents dans la bande');
  if (mortaliteTotale < 0) throw new Error('Mortalité totale incohérente : correction impossible');
  if (bande.nombreInitial != null && nombreActuel + mortaliteTotale > num(bande.nombreInitial)) {
    throw new Error('Effectif et mortalité incohérents : correction impossible');
  }
  return {
    deltaMorts: delta,
    mortaliteTotale,
    nombreActuel,
  };
}

/** Mouvement de stock créé par la saisie d'alimentation (identifiant, sinon date/quantité/bande). */
function trouverMouvementAliment(mouvements, suivi, bandeId) {
  const date = new Date(suivi.date).getTime();
  const candidats = (Array.isArray(mouvements) ? mouvements : [])
    .map((m, index) => ({ m, index }))
    .filter(({ m }) => {
      if (m?.suiviId) return String(m.suiviId) === String(suivi._id);
      return m?.type === 'sortie'
        && String(m.bandeId || '') === String(bandeId)
        && Math.abs(num(m.quantite) - num(suivi.alimentationKg)) < 0.001
        && Math.abs(new Date(m.date || '').getTime() - date) < 1000
        && String(m.motif || '').startsWith('Consommation alimentation - suivi bande ');
    });
  return candidats.length === 1 ? candidats[0].index : -1;
}

module.exports = { identifiantSuivi, revisionSuivi, permissionsSaisie, corrigerSaisie, effectifsApres, trouverMouvementAliment };
