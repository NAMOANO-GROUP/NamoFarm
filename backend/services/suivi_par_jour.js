// Suivi journalier regroupé par jour d'élevage, pour les courbes de la bande.
// Plusieurs saisies le même jour (pesée, aliment, mortalité, climat) ne forment qu'un seul jour.

const JOUR_MS = 24 * 60 * 60 * 1000;

function minuitUtc(d) {
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
}

/** Âge de la bande à la date de la saisie : jours depuis l'ouverture (J0 = arrivée), comme l'en-tête de la bande. */
function ageAuJour(dateOuverture, date) {
  const debut = new Date(dateOuverture);
  const d = new Date(date);
  if (Number.isNaN(debut.getTime()) || Number.isNaN(d.getTime())) return 0;
  return Math.max(0, Math.round((minuitUtc(d) - minuitUtc(debut)) / JOUR_MS));
}

/** Une entrée par jour d'élevage, triée : aliment et morts additionnés, poids moyen des pesées du jour. */
function suiviParJour(dateOuverture, suivis) {
  const jours = new Map();
  for (const s of Array.isArray(suivis) ? suivis : []) {
    if (!s || !s.date) continue;
    const age = ageAuJour(dateOuverture, s.date);
    const j = jours.get(age) || { age, date: s.date, alimentKg: 0, mortalite: 0, pesees: [], min: null, max: null };
    j.alimentKg += Number(s.alimentationKg || 0);
    j.mortalite += Number(s.mortaliteJour || 0);
    const moy = Number(s.poidsMotenG || 0);
    if (moy > 0) {
      j.pesees.push(moy);
      const mn = Number(s.poidsMinG != null ? s.poidsMinG : moy) || moy;
      const mx = Number(s.poidsMaxG != null ? s.poidsMaxG : moy) || moy;
      j.min = j.min == null ? mn : Math.min(j.min, mn);
      j.max = j.max == null ? mx : Math.max(j.max, mx);
    }
    jours.set(age, j);
  }
  let cumul = 0;
  return [...jours.values()]
    .sort((a, b) => a.age - b.age)
    .map((j) => {
      cumul += j.alimentKg;
      const poids = j.pesees.length ? j.pesees.reduce((a, b) => a + b, 0) / j.pesees.length : 0;
      return {
        age: j.age,
        date: j.date,
        alimentKg: Number(j.alimentKg.toFixed(3)),
        cumulKg: Number(cumul.toFixed(3)),
        mortalite: j.mortalite,
        poids: Number(poids.toFixed(2)),
        poidsMin: j.min == null ? 0 : Number(j.min.toFixed(2)),
        poidsMax: j.max == null ? 0 : Number(j.max.toFixed(2)),
      };
    });
}

/** Moyennes récentes pour la projection à 7 jours : gain de poids par jour, aliment et morts par jour. */
function tendancesRecentes(jours, ageActuel, fenetre = 7) {
  const recents = jours.filter((j) => j.age > ageActuel - fenetre && j.age <= ageActuel);
  const nbJours = Math.max(1, Math.min(fenetre, ageActuel));
  const pesees = jours.filter((j) => j.poids > 0);
  let gainJour = 0;
  if (pesees.length >= 2) {
    const a = pesees[pesees.length - 2];
    const b = pesees[pesees.length - 1];
    gainJour = (b.poids - a.poids) / Math.max(1, b.age - a.age);
  }
  return {
    gainJour,
    consoJour: recents.reduce((s, j) => s + j.alimentKg, 0) / nbJours,
    mortaliteJour: recents.reduce((s, j) => s + j.mortalite, 0) / nbJours,
  };
}

module.exports = { ageAuJour, suiviParJour, tendancesRecentes };
