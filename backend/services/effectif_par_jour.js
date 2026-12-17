// Une série n'est produite que si l'historique permet de reconstituer les effectifs.
const { ageAuJour } = require('./suivi_par_jour');

function effectifParJour(bande, ventes, ageActuel) {
  const initial = Number(bande.nombreInitial);
  const actuel = Number(bande.nombreActuel);
  const mortalite = Number(bande.mortaliteTotale);
  const dernier = Number(ageActuel);
  const debut = new Date(bande.dateOuverture);
  if (![initial, actuel, mortalite, dernier].every(Number.isInteger)
      || initial < 0 || actuel < 0 || mortalite < 0 || dernier < 0
      || Number.isNaN(debut.getTime())) return [];

  const morts = new Array(dernier + 1).fill(0);
  const vendus = new Array(dernier + 1).fill(0);
  const jour = (date) => {
    if (!date) return null;
    const d = new Date(date);
    if (Number.isNaN(d.getTime())) return null;
    const debutJour = Date.UTC(debut.getUTCFullYear(), debut.getUTCMonth(), debut.getUTCDate());
    const dateJour = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
    if (dateJour < debutJour) return null;
    const age = ageAuJour(bande.dateOuverture, date);
    return age <= dernier ? age : null;
  };

  for (const s of Array.isArray(bande.suiviJournalier) ? bande.suiviJournalier : []) {
    const n = Number(s?.mortaliteJour || 0);
    if (!Number.isInteger(n) || n < 0) return [];
    if (!n) continue;
    const age = jour(s.date);
    if (age === null) return [];
    morts[age] += n;
  }
  for (const v of ventes) {
    const n = Number(v?.quantite);
    if (!Number.isInteger(n)) return [];
    if (!n) continue;
    const age = jour(v.date);
    if (age === null) return [];
    vendus[age] += n;
  }

  const out = [];
  let cumMorts = 0;
  let cumVendus = 0;
  for (let age = 0; age <= dernier; age += 1) {
    cumMorts += morts[age];
    cumVendus += vendus[age];
    const vivants = initial - cumMorts - cumVendus;
    if (cumVendus < 0 || vivants < 0) return [];
    out.push({ age, vivants, morts: cumMorts, vendus: cumVendus, mortsJour: morts[age] });
  }
  return cumMorts === mortalite && initial - cumMorts - cumVendus === actuel ? out : [];
}

module.exports = { effectifParJour };
