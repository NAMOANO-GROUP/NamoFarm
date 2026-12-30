// Écritures des séries de tâches (colonne serie_id, scripts/sql/add_series_taches.sql).
const { randomUUID } = require('crypto');
const {
  lireDate,
  normaliserConfig,
  genererOccurrences,
  normalizeChecklist,
  resetChecklist,
  isMissingColumnError,
} = require('./task_utils');
const { lireToutesPages } = require('./pagination');

const MESSAGE_MIGRATION = 'Exécutez add_series_taches.sql dans Supabase.';
const CHAMPS_CONTENU = ['titre', 'message', 'type', 'bande_id', 'priorite', 'source', 'assigne_a'];

class ErreurSerie extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function verifier(result, status = 400) {
  if (!result.error) return result.data;
  const migration = ['serie_id', 'assigne_a', 'checklist', 'progression']
    .some((colonne) => isMissingColumnError(result.error, colonne));
  if (migration) throw new ErreurSerie(503, MESSAGE_MIGRATION);
  throw new ErreurSerie(status, result.error.message);
}

function generer(options) {
  const resultat = genererOccurrences(options);
  if (resultat.erreur) throw new ErreurSerie(400, resultat.erreur);
  return resultat;
}

/** Ligne à insérer pour une occurrence (mêmes clés partout, requis par l'insertion groupée). */
function ligneOccurrence(modele, occurrence, config, serieId) {
  return {
    company_id: modele.company_id,
    titre: modele.titre,
    message: modele.message,
    type: modele.type,
    date_echeance: occurrence.date_echeance,
    date_fin: occurrence.date_fin,
    toute_journee: modele.toute_journee === true,
    bande_id: modele.bande_id || null,
    recurrence: modele.recurrence,
    recurrence_config: config,
    priorite: modele.priorite || 'moyenne',
    source: modele.source || 'todo',
    automatique: false,
    statut: 'active',
    assigne_a: modele.assigne_a || '',
    checklist: resetChecklist(modele.checklist),
    progression: 'a_faire',
    serie_id: serieId,
    updated_at: new Date().toISOString(),
  };
}

const parEcheance = (a, b) => new Date(a.date_echeance).getTime() - new Date(b.date_echeance).getTime();

async function inserer(api, lignes) {
  if (!lignes.length) return [];
  return verifier(await api.from('alertes').insert(lignes).select('*')).sort(parEcheance);
}

/** Supprime par identifiants, en lots pour ne pas dépasser la longueur d'URL acceptée. */
async function supprimerIds(api, companyId, ids) {
  let supprimes = 0;
  for (let i = 0; i < ids.length; i += 150) {
    const result = await api.from('alertes').delete().eq('company_id', companyId).in('id', ids.slice(i, i + 150));
    if (result.error) return { error: result.error, supprimes };
    supprimes = i + 150;
  }
  return { error: null, supprimes };
}

async function creerSerie(api, payload) {
  const { occurrences, config } = generer({
    dateEcheance: payload.date_echeance,
    dateFin: payload.date_fin,
    recurrence: payload.recurrence,
    recurrenceConfig: payload.recurrence_config,
  });
  const serieId = randomUUID();
  const lignes = occurrences.map((o) => ligneOccurrence(payload, o, config, serieId));
  Object.assign(lignes[0], {
    statut: payload.statut, checklist: payload.checklist, progression: payload.progression,
  });
  const creees = await inserer(api, lignes);
  return { premiere: creees[0], nombre: creees.length };
}

async function mettreAJourLigne(api, companyId, id, updates) {
  return verifier(await api.from('alertes').update(updates)
    .eq('company_id', companyId).eq('id', id).select('*').single());
}

/** Une tâche simple devient récurrente : elle est la première occurrence de la nouvelle série. */
async function transformerEnSerie(api, companyId, ligne, updates) {
  if (!('serie_id' in ligne)) throw new ErreurSerie(503, MESSAGE_MIGRATION);
  const modele = { ...ligne, ...updates };
  const { occurrences, config } = generer({
    dateEcheance: modele.date_echeance,
    dateFin: modele.date_fin,
    recurrence: modele.recurrence,
    recurrenceConfig: modele.recurrence_config,
  });
  const serieId = randomUUID();
  const autres = await inserer(api, occurrences.slice(1).map((o) => ligneOccurrence(modele, o, config, serieId)));
  try {
    return await mettreAJourLigne(api, companyId, ligne.id, { ...updates, recurrence_config: config, serie_id: serieId });
  } catch (err) {
    await supprimerIds(api, companyId, autres.map((r) => r.id));
    throw err;
  }
}

const memeDate = (a, b) => (lireDate(a)?.getTime() ?? null) === (lireDate(b)?.getTime() ?? null);
const jourUtc = (date) => Math.floor(date.getTime() / 86400000);
const texteConfig = (config) => JSON.stringify(Object.keys(config).sort().map((k) => [k, config[k]]));

/** Nouvelle planification demandée par rapport à l'occurrence modifiée. */
function planification(ligne, updates) {
  const ancienneRecurrence = ligne.recurrence || 'aucune';
  const recurrence = 'recurrence' in updates ? updates.recurrence || 'aucune' : ancienneRecurrence;
  const ancienne = normaliserConfig(ligne.recurrence_config);
  const config = 'recurrence_config' in updates ? normaliserConfig(updates.recurrence_config) : { ...ancienne };
  if (recurrence === ancienneRecurrence) {
    for (const cle of ['jourMois', 'mois']) {
      if (config[cle] === undefined && ancienne[cle] !== undefined) config[cle] = ancienne[cle];
    }
  }

  const debut = lireDate(ligne.date_echeance);
  const nouveauDebut = 'date_echeance' in updates ? lireDate(updates.date_echeance) : debut;
  if (!nouveauDebut) throw new ErreurSerie(400, 'Date d’échéance invalide.');
  const delta = nouveauDebut.getTime() - debut.getTime();
  const ancienneFin = lireDate(ligne.date_fin);
  let fin = ancienneFin ? new Date(ancienneFin.getTime() + delta) : null;
  if ('date_fin' in updates) fin = lireDate(updates.date_fin);
  const toute = 'toute_journee' in updates ? updates.toute_journee === true : ligne.toute_journee === true;

  const configChangee = texteConfig(config) !== texteConfig(ancienne);
  const change = recurrence !== ancienneRecurrence
    || configChangee
    || delta !== 0
    || ('date_fin' in updates && !memeDate(updates.date_fin, ligne.date_fin))
    || toute !== (ligne.toute_journee === true);

  // Occurrence déplacée d'un jour à l'autre sans toucher à la règle : la règle suit le déplacement.
  const decalage = jourUtc(nouveauDebut) - jourUtc(debut);
  if (!configChangee && recurrence === ancienneRecurrence && decalage !== 0) {
    if (recurrence === 'mensuel' || recurrence === 'annuel') config.jourMois = nouveauDebut.getUTCDate();
    if (recurrence === 'annuel') config.mois = nouveauDebut.getUTCMonth() + 1;
    if (config.joursSemaine) {
      config.joursSemaine = config.joursSemaine.map((j) => ((((j - 1 + decalage) % 7) + 7) % 7) + 1).sort();
    }
  }

  return { change, recurrence, config, delta, toute, duree: fin ? fin.getTime() - nouveauDebut.getTime() : null };
}

/** Modification « toute la série ». Retourne la ligne à renvoyer à l'application. */
async function modifierSerie(api, companyId, ligne, updates) {
  const plan = planification(ligne, updates);
  const serieId = ligne.serie_id;

  if (plan.recurrence === 'aucune') {
    verifier(await api.from('alertes').delete()
      .eq('company_id', companyId).eq('serie_id', serieId).eq('statut', 'active').neq('id', ligne.id));
    return mettreAJourLigne(api, companyId, ligne.id, {
      ...updates, recurrence: 'aucune', recurrence_config: {}, serie_id: null,
    });
  }

  const changements = {};
  for (const champ of CHAMPS_CONTENU) {
    if (champ in updates && String(updates[champ] ?? '') !== String(ligne[champ] ?? '')) {
      changements[champ] = updates[champ];
    }
  }
  const titres = (liste) => JSON.stringify(normalizeChecklist(liste).map((e) => e.titre));
  if ('checklist' in updates && titres(updates.checklist) !== titres(ligne.checklist)) {
    changements.checklist = resetChecklist(updates.checklist);
  }

  const directes = { ...updates };
  delete directes.recurrence;
  delete directes.recurrence_config;

  if (plan.change) {
    const lignes = verifier(await lireToutesPages(() => api.from('alertes').select('*')
      .eq('company_id', companyId).eq('serie_id', serieId)));
    const actives = lignes.filter((r) => r.statut === 'active').sort(parEcheance);
    if (actives.length) return regenerer(api, companyId, ligne, updates, plan, lignes, actives, changements);
    // Série entièrement terminée : rien à replanifier.
    for (const champ of ['date_echeance', 'date_fin', 'toute_journee']) delete directes[champ];
  }

  // Les autres occurrences d'abord : en cas d'échec, un nouvel essai détecte encore les différences.
  if (Object.keys(changements).length) {
    verifier(await api.from('alertes').update({ ...changements, updated_at: updates.updated_at })
      .eq('company_id', companyId).eq('serie_id', serieId).eq('statut', 'active').neq('id', ligne.id));
  }
  return mettreAJourLigne(api, companyId, ligne.id, directes);
}

async function regenerer(api, companyId, ligne, updates, plan, lignes, actives, changements) {
  const terminees = lignes.filter((r) => r.statut !== 'active');
  const debut = new Date(lireDate(actives[0].date_echeance).getTime() + plan.delta);
  const { occurrences, config } = generer({
    dateEcheance: debut,
    dateFin: plan.duree === null ? null : new Date(debut.getTime() + plan.duree),
    recurrence: plan.recurrence,
    recurrenceConfig: plan.config,
    nombreMax: plan.config.nombre === undefined ? undefined : Math.max(0, plan.config.nombre - terminees.length),
    joursExclus: new Set(terminees.map((r) => lireDate(r.date_echeance).toISOString().slice(0, 10))),
  });
  if (!occurrences.length) {
    throw new ErreurSerie(400, 'Aucune occurrence à créer : ces dates sont déjà terminées ou le nombre est atteint.');
  }

  const modele = { ...ligne, ...updates, recurrence: plan.recurrence, toute_journee: plan.toute };
  const nouvelles = occurrences.map((o) => ligneOccurrence(modele, o, config, ligne.serie_id));
  if (actives[0].id === ligne.id) {
    nouvelles[0].checklist = normalizeChecklist(modele.checklist);
    nouvelles[0].progression = modele.progression || 'a_faire';
  }
  const creees = await inserer(api, nouvelles);

  const suppression = await supprimerIds(api, companyId, actives.map((r) => r.id));
  if (suppression.error) {
    // Si une partie des anciennes est déjà supprimée, garder les nouvelles : un doublon vaut mieux qu'une perte.
    if (suppression.supprimes === 0) await supprimerIds(api, companyId, creees.map((r) => r.id));
    throw new ErreurSerie(500, `La série n’a pas pu être remplacée : ${suppression.error.message}`);
  }

  if (ligne.statut !== 'active') {
    const contenu = { ...changements, updated_at: updates.updated_at };
    if ('statut' in updates) contenu.statut = updates.statut;
    await mettreAJourLigne(api, companyId, ligne.id, contenu);
  }
  return creees[0];
}

module.exports = {
  MESSAGE_MIGRATION,
  ErreurSerie,
  creerSerie,
  transformerEnSerie,
  modifierSerie,
};
