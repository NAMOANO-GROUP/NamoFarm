// Utilitaires partagés par les tâches (Todo /alertes et relances CRM).

/** Nettoie une checklist reçue de l'application : [{ titre, fait }], 30 éléments max. */
function normalizeChecklist(value) {
  if (!Array.isArray(value)) return [];
  return value
    .map((item) => ({
      titre: (item?.titre || '').toString().trim(),
      fait: item?.fait === true,
    }))
    .filter((item) => item.titre)
    .slice(0, 30);
}

function isMissingColumnError(error, column) {
  const message = (error?.message || '').toString();
  return message.includes(`'${column}'`) && /column/i.test(message);
}

/**
 * Exécute une écriture Supabase ; si une colonne optionnelle (pas encore migrée) est absente,
 * la retire du payload et réessaie, pour que l'application fonctionne avant la migration.
 */
async function writeWithOptionalColumns(run, payload, optionalColumns = []) {
  let current = { ...payload };
  let result = await run(current);
  for (let attempt = 0; attempt < optionalColumns.length && result.error; attempt += 1) {
    const missing = optionalColumns.find((c) => c in current && isMissingColumnError(result.error, c));
    if (!missing) break;
    const { [missing]: _ignored, ...rest } = current;
    current = rest;
    result = await run(current);
  }
  return result;
}

function clampDay(year, monthIndex, day) {
  const last = new Date(year, monthIndex + 1, 0).getDate();
  return Math.min(day, last);
}

/**
 * Prochaine échéance d'une tâche périodique.
 * config: { joursSemaine:[1..7] } (hebdo), { jourMois:1..31 } (mensuel), { mois:1..12, jourMois:1..31 } (annuel).
 */
function nextEcheance(dateIso, recurrence, config = {}) {
  const d = new Date(dateIso);
  if (Number.isNaN(d.getTime())) return null;
  const cfg = config && typeof config === 'object' ? config : {};
  switch ((recurrence || '').toString().toLowerCase()) {
    case 'quotidien':
      d.setDate(d.getDate() + 1);
      return d;
    case 'hebdomadaire': {
      const jours = Array.isArray(cfg.joursSemaine)
        ? cfg.joursSemaine.map(Number).filter((n) => n >= 1 && n <= 7)
        : [];
      if (jours.length === 0) {
        d.setDate(d.getDate() + 7);
        return d;
      }
      // Cherche le prochain jour de la semaine coché (ISO: 1=lundi..7=dimanche).
      for (let i = 1; i <= 7; i += 1) {
        const cand = new Date(d);
        cand.setDate(d.getDate() + i);
        const iso = ((cand.getDay() + 6) % 7) + 1;
        if (jours.includes(iso)) return cand;
      }
      d.setDate(d.getDate() + 7);
      return d;
    }
    case 'bihebdomadaire':
      d.setDate(d.getDate() + 14);
      return d;
    case 'mensuel': {
      const year = d.getFullYear();
      const month = d.getMonth() + 1;
      const jour = Number(cfg.jourMois) >= 1 && Number(cfg.jourMois) <= 31 ? Number(cfg.jourMois) : d.getDate();
      return new Date(year, month, clampDay(year, month, jour), d.getHours(), d.getMinutes());
    }
    case 'annuel': {
      const year = d.getFullYear() + 1;
      const monthIndex = Number(cfg.mois) >= 1 && Number(cfg.mois) <= 12 ? Number(cfg.mois) - 1 : d.getMonth();
      const jour = Number(cfg.jourMois) >= 1 && Number(cfg.jourMois) <= 31 ? Number(cfg.jourMois) : d.getDate();
      return new Date(year, monthIndex, clampDay(year, monthIndex, jour), d.getHours(), d.getMinutes());
    }
    default:
      return null;
  }
}

/** Checklist de la prochaine occurrence d'une tâche périodique : mêmes étapes, toutes à refaire. */
function resetChecklist(value) {
  return normalizeChecklist(value).map((item) => ({ ...item, fait: false }));
}

// Séries de tâches : toutes les occurrences sont créées à l'avance.
const RECURRENCES = ['quotidien', 'hebdomadaire', 'bihebdomadaire', 'mensuel', 'annuel'];
const MAX_OCCURRENCES = 400;
const JOUR_MS = 24 * 60 * 60 * 1000;

/**
 * Lit une date reçue de l'application. Sans fuseau, elle est lue en UTC (comme le fait Supabase),
 * pour que le résultat ne dépende pas du fuseau du serveur.
 */
function lireDate(value) {
  if (value == null || value === '') return null;
  let texte = value instanceof Date ? value.toISOString() : String(value);
  if (/^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?$/.test(texte)) texte += 'Z';
  const date = new Date(texte);
  return Number.isNaN(date.getTime()) ? null : date;
}

function entierEntre(value, min, max) {
  const n = Number(value);
  return Number.isInteger(n) && n >= min && n <= max ? n : null;
}

/** Forme canonique d'une configuration de récurrence (valeurs vides retirées). */
function normaliserConfig(config) {
  const cfg = config && typeof config === 'object' ? { ...config } : {};
  const jours = Array.isArray(cfg.joursSemaine)
    ? [...new Set(cfg.joursSemaine.map(Number).filter((n) => entierEntre(n, 1, 7)))].sort()
    : [];
  if (jours.length) cfg.joursSemaine = jours;
  else delete cfg.joursSemaine;
  for (const [cle, max] of [['jourMois', 31], ['mois', 12]]) {
    const n = entierEntre(cfg[cle], 1, max);
    if (n) cfg[cle] = n;
    else delete cfg[cle];
  }
  if (cfg.fin == null || cfg.fin === '') delete cfg.fin;
  if (cfg.nombre == null || cfg.nombre === '') delete cfg.nombre;
  else if (Number.isInteger(Number(cfg.nombre))) cfg.nombre = Number(cfg.nombre);
  return cfg;
}

function dateDuMois(debut, annee, moisIndex, jour) {
  const premier = new Date(debut);
  premier.setUTCFullYear(annee, moisIndex, 1);
  const dernier = new Date(Date.UTC(premier.getUTCFullYear(), premier.getUTCMonth() + 1, 0)).getUTCDate();
  premier.setUTCDate(Math.min(jour, dernier));
  return premier;
}

function* datesSerie(debut, recurrence, config) {
  yield debut;
  const jours = recurrence === 'hebdomadaire' ? config.joursSemaine : null;
  const pas = { quotidien: 1, hebdomadaire: jours ? 1 : 7, bihebdomadaire: 14 }[recurrence];
  for (let k = 1; ; k += 1) {
    if (recurrence === 'mensuel') {
      yield dateDuMois(debut, debut.getUTCFullYear(), debut.getUTCMonth() + k, config.jourMois);
    } else if (recurrence === 'annuel') {
      yield dateDuMois(debut, debut.getUTCFullYear() + k, config.mois - 1, config.jourMois);
    } else {
      const date = new Date(debut.getTime() + k * pas * JOUR_MS);
      if (!jours || jours.includes(date.getUTCDay() || 7)) yield date;
    }
  }
}

/**
 * Toutes les occurrences d'une série (fonction pure).
 * La fin vient de `recurrenceConfig.fin` (AAAA-MM-JJ incluse) ou `.nombre`, sinon un an (5 ans en annuel).
 * `joursExclus` : jours (AAAA-MM-JJ) déjà couverts, ni recréés ni comptés. `nombreMax` remplace `nombre`.
 * Retourne { occurrences: [{ date_echeance, date_fin }], config } ou { erreur }.
 */
function genererOccurrences({ dateEcheance, dateFin, recurrence, recurrenceConfig, nombreMax, joursExclus = new Set() }) {
  if (!RECURRENCES.includes(recurrence)) return { erreur: 'Récurrence invalide.' };
  const debut = lireDate(dateEcheance);
  if (!debut) return { erreur: 'Date d’échéance invalide.' };
  const config = normaliserConfig(recurrenceConfig);
  if (recurrence === 'mensuel' || recurrence === 'annuel') config.jourMois ??= debut.getUTCDate();
  if (recurrence === 'annuel') config.mois ??= debut.getUTCMonth() + 1;

  if (config.fin !== undefined) {
    const fin = String(config.fin);
    const date = new Date(`${fin}T00:00:00Z`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(fin) || Number.isNaN(date.getTime()) || !date.toISOString().startsWith(fin)) {
      return { erreur: 'Date de fin de récurrence invalide.' };
    }
    if (fin < debut.toISOString().slice(0, 10)) {
      return { erreur: 'La fin de la récurrence précède la date de début.' };
    }
  }
  if (config.nombre !== undefined && !(Number.isInteger(config.nombre) && config.nombre >= 1)) {
    return { erreur: 'Le nombre d’occurrences doit être un entier positif.' };
  }

  const limite = Math.min(nombreMax ?? config.nombre ?? MAX_OCCURRENCES, MAX_OCCURRENCES);
  let horizon = null;
  if (config.fin === undefined && config.nombre === undefined) {
    horizon = dateDuMois(debut, debut.getUTCFullYear() + (recurrence === 'annuel' ? 5 : 1), debut.getUTCMonth(), debut.getUTCDate());
  }
  const fin = lireDate(dateFin);
  const duree = fin ? fin.getTime() - debut.getTime() : null;

  const occurrences = [];
  let essais = 0;
  for (const date of datesSerie(debut, recurrence, config)) {
    essais += 1;
    if (occurrences.length >= limite || essais > 5000) break;
    if (horizon && date >= horizon) break;
    const jour = date.toISOString().slice(0, 10);
    if (config.fin !== undefined && jour > config.fin) break;
    if (joursExclus.has(jour)) continue;
    occurrences.push({
      date_echeance: date.toISOString(),
      date_fin: duree !== null && duree >= 0 ? new Date(date.getTime() + duree).toISOString() : null,
    });
  }
  return { occurrences, config };
}

module.exports = {
  lireDate,
  normaliserConfig,
  genererOccurrences,
  normalizeChecklist,
  resetChecklist,
  isMissingColumnError,
  writeWithOptionalColumns,
  nextEcheance,
};
