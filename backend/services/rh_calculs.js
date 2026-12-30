// Calculs RH sans accès à la base. Les dates sont des chaînes AAAA-MM-JJ (le Burkina Faso est à UTC+0).

// Valeurs proposées, NON vérifiées : l'entreprise doit les confirmer avant de valider une paie.
const PARAMETRES_DEFAUT = {
  cnss_salarie: 5.5,
  cnss_employeur: 16,
  cnss_plafond: 800000,
  cnss_deductible_max: 8,
  abattement_cadre: 20,
  abattement_non_cadre: 25,
  reductions_charges: [8, 10, 12, 14],
  tranches: [
    { jusqua: 30000, taux: 0 },
    { jusqua: 50000, taux: 12.1 },
    { jusqua: 80000, taux: 13.9 },
    { jusqua: 120000, taux: 15.7 },
    { jusqua: 170000, taux: 18.4 },
    { jusqua: 250000, taux: 21.7 },
    { jusqua: null, taux: 25 },
  ],
  jours_feries: [],
};

function calculerPaie({ salaire_base, primes, retenues }, { charges = 0, cadre = false }, p) {
  const base = Number(salaire_base);
  const brut = base + Number(primes);
  const assiette = Math.min(brut, p.cnss_plafond);
  const cnssSalariale = Math.round(assiette * p.cnss_salarie / 100);
  const cnssPatronale = Math.round(assiette * p.cnss_employeur / 100);
  const abattement = base * (cadre ? p.abattement_cadre : p.abattement_non_cadre) / 100;
  const deductible = Math.min(cnssSalariale, base * p.cnss_deductible_max / 100);
  const imposable = Math.max(0, Math.floor((brut - deductible - abattement) / 100) * 100);
  let impot = 0;
  let plancher = 0;
  for (const { jusqua, taux } of p.tranches) {
    const plafond = jusqua ?? Infinity;
    if (imposable > plancher) impot += (Math.min(imposable, plafond) - plancher) * taux / 100;
    plancher = plafond;
  }
  const reduction = charges > 0 ? p.reductions_charges[Math.min(charges, p.reductions_charges.length) - 1] : 0;
  const iuts = Math.round(impot * (1 - reduction / 100));
  return {
    cnss_salariale: cnssSalariale,
    cnss_patronale: cnssPatronale,
    iuts,
    net: Math.round((brut - Number(retenues) - cnssSalariale - iuts) * 100) / 100,
  };
}

const iso = (date) => date.toISOString().slice(0, 10);
const jour = (value) => new Date(`${value}T00:00:00Z`);
const moisSuivant = (mois) => {
  const date = jour(mois);
  date.setUTCMonth(date.getUTCMonth() + 1);
  return iso(date);
};

// Mois dont la paie doit exister : du début de la préparation automatique au mois courant.
function moisAPreparer(employe, aujourdhui) {
  if (employe.salaire_base == null || !employe.paie_depuis) return [];
  const courant = `${aujourdhui.slice(0, 7)}-01`;
  const fin = employe.date_sortie && employe.date_sortie < courant ? employe.date_sortie : courant;
  const mois = [];
  for (let m = employe.paie_depuis; m <= fin; m = moisSuivant(m)) mois.push(m);
  return mois;
}

/**
 * Rejoue jour par jour les acquisitions et consommations.
 * Congés : 1,5 j par mois travaillé terminé ; au 1er janvier 5 j au plus sont reportés,
 * utilisables jusqu'à fin février. RTT : 1 j par dimanche travaillé, compteur distinct.
 */
function calculerSoldes(employe, evenements, feries, aujourdhui) {
  const annules = new Set(evenements.filter((e) => e.type === 'annulation').map((e) => e.annule_id));
  const actifs = evenements.filter((e) => e.type !== 'annulation' && !annules.has(e.id));
  const joursFeries = new Set(feries);
  const embauche = employe.date_embauche;
  const moisEmbauche = `${embauche.slice(0, 7)}-01`;
  const premierMois = embauche.endsWith('-01') ? moisEmbauche : moisSuivant(moisEmbauche);
  const couvre = (type, date) => actifs.some((e) => e.type === type && e.date_debut <= date && date <= e.date_fin);
  const fin = actifs.reduce((max, e) => (e.date_fin > max ? e.date_fin : max), aujourdhui);

  let courant = 0;
  let report = 0;
  let rtt = 0;
  let manque = 0;
  let etat = { conges: 0, report: 0, rtt: 0 };
  let moisPrecedent = null;
  let absenceNonPayee = false;
  for (const d = jour(embauche); iso(d) <= fin; d.setUTCDate(d.getUTCDate() + 1)) {
    const date = iso(d);
    const mois = `${date.slice(0, 7)}-01`;
    if (mois !== moisPrecedent) {
      if (moisPrecedent && moisPrecedent >= premierMois && date <= aujourdhui && !absenceNonPayee) {
        const dernierJour = iso(new Date(d.getTime() - 86400000));
        if (!employe.date_sortie || employe.date_sortie >= dernierJour) courant += 1.5;
      }
      if (date.endsWith('-01-01')) {
        report = Math.min(5, courant);
        courant = 0;
      }
      if (date.endsWith('-03-01')) report = 0;
      moisPrecedent = mois;
      absenceNonPayee = false;
    }
    if (couvre('absence_non_payee', date)) absenceNonPayee = true;
    const ouvrable = d.getUTCDay() !== 0 && !joursFeries.has(date);
    if (couvre('dimanche_travaille', date)) rtt += 1;
    if (ouvrable && couvre('conge', date)) {
      const surReport = Math.min(report, 1);
      report -= surReport;
      const surCourant = Math.min(courant, 1 - surReport);
      courant -= surCourant;
      manque += 1 - surReport - surCourant;
    }
    if (ouvrable && couvre('rtt', date)) {
      if (rtt >= 1) rtt -= 1;
      else manque += 1;
    }
    if (date === aujourdhui) etat = { conges: courant + report, report, rtt };
  }
  return { ...etat, manque };
}

module.exports = { PARAMETRES_DEFAUT, calculerPaie, calculerSoldes, moisAPreparer };
