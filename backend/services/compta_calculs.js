// Comptabilité SYSCOHADA simplifiée : calculs purs, sans accès à la base.
// Les montants sont additionnés en centimes pour éviter les écarts d'arrondi.

const PLAN_COMPTABLE = Object.entries({
  101: 'Capital social',
  103: 'Capital personnel',
  104: 'Compte de l’exploitant',
  121: 'Report à nouveau',
  162: 'Emprunts auprès des établissements de crédit',
  231: 'Bâtiments',
  241: 'Matériel et outillage',
  245: 'Matériel de transport',
  246: 'Actifs biologiques (reproducteurs)',
  281: 'Amortissements des immobilisations',
  311: 'Marchandises',
  321: 'Matières premières (aliments)',
  331: 'Autres approvisionnements',
  361: 'Produits finis',
  401: 'Fournisseurs',
  411: 'Clients',
  421: 'Personnel, avances et retenues',
  422: 'Personnel, rémunérations dues',
  431: 'Sécurité sociale (CNSS)',
  4431: 'TVA facturée',
  4441: 'TVA due',
  4452: 'TVA récupérable',
  447: 'Impôts retenus à la source (IUTS)',
  462: 'Associés, comptes courants',
  521: 'Banques',
  552: 'Monnaie électronique (mobile money)',
  571: 'Caisse',
  601: 'Achats de marchandises',
  602: 'Achats de matières premières',
  603: 'Variation des stocks achetés',
  604: 'Achats stockés de fournitures consommables',
  605: 'Autres achats',
  618: 'Frais de transport',
  622: 'Locations',
  624: 'Entretien et réparations',
  625: 'Primes d’assurance',
  627: 'Publicité',
  628: 'Télécommunications',
  631: 'Frais bancaires',
  632: 'Honoraires et intermédiaires',
  633: 'Formation du personnel',
  638: 'Autres charges externes',
  646: 'Impôts et taxes',
  658: 'Charges diverses',
  661: 'Rémunérations du personnel',
  664: 'Charges sociales',
  671: 'Intérêts des emprunts',
  681: 'Dotations aux amortissements',
  701: 'Ventes de marchandises',
  702: 'Ventes de produits finis (animaux, œufs)',
  706: 'Services vendus',
  707: 'Produits accessoires (livraison)',
  718: 'Subventions d’exploitation',
  736: 'Variation des stocks de produits',
  758: 'Produits divers',
  771: 'Intérêts et produits financiers',
  812: 'Valeurs comptables des cessions d’immobilisations',
  822: 'Produits des cessions d’immobilisations',
  831: 'Charges hors activités ordinaires',
  841: 'Produits hors activités ordinaires',
  891: 'Impôts sur le résultat',
}).map(([numero, libelle]) => ({ numero, libelle })).sort((a, b) => a.numero.localeCompare(b.numero));

const LIBELLES = new Map(PLAN_COMPTABLE.map((c) => [c.numero, c.libelle]));
const JOURNAUX = { VE: 'Ventes', AC: 'Achats', CA: 'Caisse', OD: 'Opérations diverses' };

const COMPTES_DEPENSE = {
  alimentation: '602', 'achat de sujet': '602', prophylaxie: '604', 'vétérinaire': '632', veterinaire: '632',
  'salaire prime etc': '661', transport: '618', materiel: '605', consomable: '604', fourniture: '605',
  travaux: '624', prestation: '632', communication: '628', formation: '633', immobilier: '622', divers: '658',
};

const centimes = (value) => Math.round(Number(value || 0) * 100);
const francs = (value) => value / 100;
const jour = (value) => String(value || '').slice(0, 10);

function ligne(compte, debit, credit) {
  return { compte, libelle: LIBELLES.get(compte) || compte, debit: francs(debit), credit: francs(credit) };
}
// Lignes à partir de [compte, débit en centimes] et [compte, crédit en centimes], sans lignes nulles.
function lignes(debits, credits) {
  return [
    ...debits.filter(([, m]) => m > 0).map(([c, m]) => ligne(c, m, 0)),
    ...credits.filter(([, m]) => m > 0).map(([c, m]) => ligne(c, 0, m)),
  ];
}

// Renvoie les lignes nettoyées, ou null si l'écriture est invalide ou déséquilibrée.
function normaliserLignes(saisie) {
  if (!Array.isArray(saisie) || saisie.length < 2 || saisie.length > 100) return null;
  let debit = 0;
  let credit = 0;
  const result = [];
  for (const item of saisie) {
    const compte = String(item?.compte || '');
    const d = centimes(item?.debit);
    const c = centimes(item?.credit);
    if (!LIBELLES.has(compte) || !Number.isFinite(d) || !Number.isFinite(c)
      || d < 0 || c < 0 || (d > 0) === (c > 0)) return null;
    debit += d;
    credit += c;
    result.push(ligne(compte, d, c));
  }
  return debit === credit ? result : null;
}

function inverserLignes(source) {
  return source.map((l) => ({ ...l, debit: Number(l.credit), credit: Number(l.debit) }));
}

// Lignes de facture à partir d'une commande (prix saisis = prix payés par le client).
function lignesFacture(commande) {
  const liste = (value) => (Array.isArray(value) ? value : []);
  const produits = liste(commande.produits).map((p) => {
    const quantite = Number(p?.quantite || p?.qte || 0);
    const prix = Number(p?.prixUnitaire || p?.prix_unitaire || p?.prix || 0);
    return { designation: String(p?.nom || p?.designation || 'Produit'), quantite, prix_unitaire: prix, montant: francs(centimes(quantite * prix)), livraison: false };
  }).filter((l) => l.montant > 0);
  const frais = liste(commande.livraisons)
    .reduce((s, l) => s + centimes(l?.fraisLivraison || l?.frais_livraison), 0);
  if (!produits.length) {
    const base = centimes(commande.montant_total) - frais;
    if (base > 0) produits.push({ designation: 'Commande', quantite: 1, prix_unitaire: francs(base), montant: francs(base), livraison: false });
  }
  if (frais > 0) produits.push({ designation: 'Frais de livraison', quantite: 1, prix_unitaire: francs(frais), montant: francs(frais), livraison: true });
  return produits;
}

// La TVA est extraite du prix payé, pour que la facture reste égale au montant de la commande.
function totauxFacture(liste, tauxTva) {
  const ttc = liste.reduce((s, l) => s + centimes(l.montant), 0);
  const ht = tauxTva > 0 ? Math.round(ttc / (1 + tauxTva / 100) / 100) * 100 : ttc;
  return { total_ht: francs(ht), montant_tva: francs(ttc - ht), total_ttc: francs(ttc) };
}

const creditsVentes = (entry) => (entry.lignes || []).some((l) => String(l.compte).startsWith('7') && Number(l.credit) > 0);

// Propose les écritures correspondant aux opérations. Rien n'est validé ni payé ici.
function proposerEcritures({ factures = [], commandes = [], mouvements = [], dettes = [], paies = [], existantes = [], parametres = {} }) {
  const propositions = new Map();
  const ignorees = [];
  const parOrigine = new Map(existantes.filter((e) => e.origine_cle).map((e) => [e.origine_cle, e]));
  const contrepassee = (e) => parOrigine.has(`contrepassation:${e.id}`);
  const depuis = parametres.date_debut || '';
  const tvaActive = parametres.tva_active === true;
  const ajouter = (origine, journal, date, libelle, piece, detail) => {
    if (jour(date) < depuis || detail.length < 2) return;
    propositions.set(origine, { origine_cle: origine, journal, date_ecriture: jour(date), libelle: String(libelle).slice(0, 200), piece: String(piece || ''), lignes: detail });
  };

  const commandeDe = new Map(commandes.map((c) => [String(c.id), c]));
  const mouvementDeCommande = (m) => (String(m.reference_type || '').toLowerCase() === 'commande' ? String(m.reference_id) : null);

  // Commandes dont la vente au comptant est déjà enregistrée : la facture ne doit pas la compter deux fois.
  const venteComptant = new Set();
  for (const m of mouvements) {
    const commandeId = mouvementDeCommande(m);
    const existante = parOrigine.get(`mouvement:${m.id}`);
    if (commandeId && existante && (existante.statut === 'validee' || existante.modifiee)
      && existante.statut !== 'ignoree' && !contrepassee(existante) && creditsVentes(existante)) venteComptant.add(commandeId);
  }

  const facturees = new Set();
  for (const f of factures) {
    const origine = `facture:${f.id}`;
    const existante = parOrigine.get(origine);
    if (f.statut === 'annulee') {
      // Un brouillon devenu inutile est retiré ; une écriture validée est contre-passée.
      if (existante?.statut === 'validee' && !contrepassee(existante)) {
        ajouter(origine, existante.journal, existante.date_ecriture, existante.libelle, existante.piece, existante.lignes);
        ajouter(`${origine}:annulation`, 'VE', f.annulee_le || f.date_facture, `Annulation facture ${f.numero}`, f.numero, inverserLignes(existante.lignes));
      }
      continue;
    }
    if (f.commande_id && venteComptant.has(String(f.commande_id))) {
      ignorees.push({ origine, raison: `Facture ${f.numero} : vente déjà comptabilisée au comptant.` });
      continue;
    }
    if (jour(f.date_facture) >= depuis && f.commande_id) facturees.add(String(f.commande_id));
    const livraison = (f.contenu?.lignes || []).filter((l) => l.livraison).reduce((s, l) => s + centimes(l.montant), 0);
    const ttc = centimes(f.total_ttc);
    const ht = centimes(f.total_ht);
    const livraisonHt = ttc > 0 ? Math.round(livraison * ht / ttc) : 0;
    ajouter(origine, 'VE', f.date_facture, `Facture ${f.numero} - ${f.contenu?.client?.nom || 'Client'}`, f.numero,
      lignes([['411', ttc]], [['702', ht - livraisonHt], ['707', livraisonHt], ['4431', ttc - ht]]));
  }

  const moisPayes = new Set(paies.filter((p) => p.statut === 'validee').map((p) => jour(p.mois).slice(0, 7)));
  for (const m of mouvements) {
    const origine = `mouvement:${m.id}`;
    const montant = centimes(m.montant);
    if (montant <= 0) continue;
    const source = String(m.source || '').toLowerCase();
    const libelle = m.commentaire || m.type || 'Mouvement de caisse';
    const entree = m.nature === 'entree';
    let debit;
    let credit;
    if (source === 'vente' || source === 'vente_commande_payee') {
      const commandeId = mouvementDeCommande(m);
      debit = '571';
      if (commandeId && facturees.has(commandeId)) credit = '411';
      else if (tvaActive && !venteComptant.has(commandeId)) {
        ignorees.push({ origine, raison: `Vente encaissée sans facture (${commandeDe.get(commandeId)?.client_nom || libelle}) : créez la facture.` });
        continue;
      } else credit = '702';
    } else if (source === 'vente_cheptel') [debit, credit] = ['571', '702'];
    else if (source === 'achat_cheptel') [debit, credit] = ['602', '571'];
    else if (source === 'stock_entree') [debit, credit] = [String(m.categorie || '').toLowerCase() === 'aliment' ? '602' : '604', '571'];
    else if (source === 'approvisionnement') [debit, credit] = ['571', '462'];
    else if (source === 'reglement_dette') [debit, credit] = ['401', '571'];
    else if (source === 'depense') {
      let compte = COMPTES_DEPENSE[String(m.type || '').trim().toLowerCase()] || '658';
      // Si la paie du mois est validée, la dépense règle la dette au lieu de compter le salaire deux fois.
      if (compte === '661' && moisPayes.has(jour(m.date_mouvement).slice(0, 7))) compte = '422';
      [debit, credit] = entree ? ['571', compte] : [compte, '571'];
    } else if (source === 'stock_sortie') continue;
    else [debit, credit] = entree ? ['571', '758'] : ['658', '571'];
    ajouter(origine, 'CA', m.date_mouvement, libelle, m.type, lignes([[debit, montant]], [[credit, montant]]));
  }

  for (const d of dettes) {
    if (d.statut === 'annulee') continue;
    const montant = centimes(d.montant);
    ajouter(`dette:${d.id}`, 'AC', d.date_dette, `${d.fournisseur} - ${d.libelle}`, d.piece,
      lignes([[d.compte_charge, montant]], [['401', montant]]));
  }

  for (const p of paies) {
    if (p.statut !== 'validee') continue;
    const brut = centimes(p.salaire_base) + centimes(p.primes);
    const salariale = centimes(p.cnss_salariale);
    const patronale = centimes(p.cnss_patronale);
    const iuts = centimes(p.iuts);
    const retenues = centimes(p.retenues);
    const [annee, mois] = jour(p.mois).split('-').map(Number);
    const fin = new Date(Date.UTC(annee, mois, 0)).toISOString().slice(0, 10);
    ajouter(`paie:${p.id}`, 'OD', fin, `Paie ${jour(p.mois).slice(0, 7)} - ${p.employe_nom || 'Salarié'}`, '',
      lignes([['661', brut], ['664', patronale]],
        [['422', brut - retenues - salariale - iuts], ['421', retenues], ['431', salariale + patronale], ['447', iuts]]));
  }

  return { propositions: [...propositions.values()], ignorees };
}

const empreinte = (e) => JSON.stringify([jour(e.date_ecriture), e.journal,
  [...e.lignes].map((l) => [String(l.compte), centimes(l.debit), centimes(l.credit)]).sort()]);
const AUTOMATIQUE = /^(facture|mouvement|dette|paie):/;

// Compare les propositions à l'existant sans jamais toucher une écriture validée, ignorée ou retouchée.
function comparerEcritures(existantes, propositions) {
  const parOrigine = new Map(existantes.filter((e) => e.origine_cle).map((e) => [e.origine_cle, e]));
  const voulues = new Set(propositions.map((p) => p.origine_cle));
  const contrepassee = (e) => parOrigine.has(`contrepassation:${e.id}`);
  const result = { aCreer: [], aModifier: [], aSupprimer: [], ecarts: [] };
  for (const p of propositions) {
    const e = parOrigine.get(p.origine_cle);
    if (!e) result.aCreer.push(p);
    else if (empreinte(e) === empreinte(p)) continue;
    else if (e.statut === 'brouillon' && !e.modifiee) result.aModifier.push({ ...p, id: e.id, revision: e.revision });
    else if (e.statut === 'validee' && !contrepassee(e)) result.ecarts.push({ id: e.id, libelle: e.libelle, raison: 'L’opération d’origine a changé depuis la validation.' });
  }
  for (const e of existantes) {
    if (!AUTOMATIQUE.test(e.origine_cle || '') || voulues.has(e.origine_cle) || e.origine_cle.endsWith(':annulation')) continue;
    if (e.statut === 'brouillon' && !e.modifiee) result.aSupprimer.push(e.id);
    else if (e.statut === 'validee' && !contrepassee(e)) result.ecarts.push({ id: e.id, libelle: e.libelle, raison: 'L’opération d’origine n’existe plus.' });
  }
  return result;
}

// Totaux par compte (en centimes) des écritures validées comprises entre deux dates.
function cumuls(ecritures, debut, fin) {
  const comptes = new Map();
  for (const e of ecritures) {
    const date = jour(e.date_ecriture);
    if (e.statut !== 'validee' || (debut && date < debut) || (fin && date > fin)) continue;
    for (const l of e.lignes) {
      const total = comptes.get(l.compte) || { debit: 0, credit: 0 };
      total.debit += centimes(l.debit);
      total.credit += centimes(l.credit);
      comptes.set(l.compte, total);
    }
  }
  return new Map([...comptes].sort(([a], [b]) => a.localeCompare(b)));
}

function balance(ecritures, debut, fin) {
  let debit = 0;
  let credit = 0;
  const comptes = [...cumuls(ecritures, debut, fin)].map(([compte, t]) => {
    debit += t.debit;
    credit += t.credit;
    return {
      compte, libelle: LIBELLES.get(compte) || compte, debit: francs(t.debit), credit: francs(t.credit),
      solde_debiteur: francs(Math.max(t.debit - t.credit, 0)), solde_crediteur: francs(Math.max(t.credit - t.debit, 0)),
    };
  });
  return { comptes, total_debit: francs(debit), total_credit: francs(credit) };
}

function grandLivre(ecritures, compte, debut, fin) {
  const avant = debut ? cumuls(ecritures.filter((e) => jour(e.date_ecriture) < debut)).get(compte) : null;
  let solde = avant ? avant.debit - avant.credit : 0;
  const report = francs(solde);
  const mouvements = ecritures
    .filter((e) => e.statut === 'validee' && (!debut || jour(e.date_ecriture) >= debut) && (!fin || jour(e.date_ecriture) <= fin))
    .sort((a, b) => jour(a.date_ecriture).localeCompare(jour(b.date_ecriture)) || (a.numero || 0) - (b.numero || 0))
    .flatMap((e) => e.lignes.filter((l) => l.compte === compte).map((l) => {
      solde += centimes(l.debit) - centimes(l.credit);
      return { date: jour(e.date_ecriture), journal: e.journal, numero: e.numero, libelle: e.libelle, debit: Number(l.debit), credit: Number(l.credit), solde: francs(solde) };
    }));
  return { compte, libelle: LIBELLES.get(compte) || compte, report, mouvements, solde: francs(solde) };
}

// Somme « crédit − débit » (en centimes) des comptes commençant par l'un des préfixes.
function solde(comptes, prefixes) {
  let total = 0;
  for (const [compte, t] of comptes) {
    if (prefixes.some((p) => compte.startsWith(p))) total += t.credit - t.debit;
  }
  return total;
}

const posteCompte = (compte, montant) => ({ compte, libelle: LIBELLES.get(compte) || compte, montant: francs(montant) });

function compteResultat(ecritures, debut, fin) {
  const produits = [];
  const charges = [];
  let totalProduits = 0;
  let totalCharges = 0;
  for (const [compte, t] of cumuls(ecritures, debut, fin)) {
    if (!/^[678]/.test(compte)) continue;
    // Classe 8 : les comptes pairs sont des produits, les impairs des charges.
    const estProduit = compte[0] === '7' || (compte[0] === '8' && Number(compte[1]) % 2 === 0);
    const montant = estProduit ? t.credit - t.debit : t.debit - t.credit;
    if (montant === 0) continue;
    (estProduit ? produits : charges).push(posteCompte(compte, montant));
    if (estProduit) totalProduits += montant; else totalCharges += montant;
  }
  return { produits, charges, total_produits: francs(totalProduits), total_charges: francs(totalCharges), resultat: francs(totalProduits - totalCharges) };
}

// Soldes intermédiaires de gestion du SYSCOHADA.
function soldesGestion(ecritures, debut, fin) {
  const c = cumuls(ecritures, debut, fin);
  const s = (...prefixes) => solde(c, prefixes);
  const marge = s('701', '601', '6031');
  const chiffreAffaires = s('70');
  const valeurAjoutee = s('70', '71', '72', '73', '75', '781', '60', '61', '62', '63', '64', '65');
  const ebe = valeurAjoutee + s('66');
  const exploitation = ebe + s('791', '798', '799', '681', '691');
  const financier = s('77', '787', '797', '67', '687', '697');
  const hao = s('81', '82', '83', '84', '85', '86', '88');
  const net = exploitation + financier + hao + s('87', '89');
  return [
    ['marge_commerciale', 'Marge commerciale', marge],
    ['chiffre_affaires', 'Chiffre d’affaires', chiffreAffaires],
    ['valeur_ajoutee', 'Valeur ajoutée', valeurAjoutee],
    ['ebe', 'Excédent brut d’exploitation (EBE)', ebe],
    ['resultat_exploitation', 'Résultat d’exploitation', exploitation],
    ['resultat_financier', 'Résultat financier', financier],
    ['resultat_activites_ordinaires', 'Résultat des activités ordinaires', exploitation + financier],
    ['resultat_hao', 'Résultat hors activités ordinaires', hao],
    ['resultat_net', 'Résultat net', net],
  ].map(([code, libelle, montant]) => ({ code, libelle, montant: francs(montant) }));
}

// Bilan cumulé à une date : l'actif et le passif sont égaux par construction.
function bilan(ecritures, fin) {
  const actif = [];
  const passif = [];
  let totalActif = 0;
  let totalPassif = 0;
  let resultat = 0;
  const ajouter = (liste, rubrique, compte, montant) => liste.push({ rubrique, ...posteCompte(compte, montant) });
  for (const [compte, t] of cumuls(ecritures, null, fin)) {
    const debiteur = t.debit - t.credit;
    const classe = compte[0];
    if (/[678]/.test(classe)) resultat -= debiteur;
    else if (debiteur === 0) continue;
    else if (classe === '1') {
      ajouter(passif, compte.startsWith('16') ? 'Dettes financières' : 'Capitaux propres', compte, -debiteur);
      totalPassif -= debiteur;
    } else if (classe === '2' || classe === '3') {
      ajouter(actif, classe === '2' ? 'Immobilisations' : 'Stocks', compte, debiteur);
      totalActif += debiteur;
    } else if (debiteur > 0) {
      ajouter(actif, classe === '4' ? 'Créances' : 'Trésorerie', compte, debiteur);
      totalActif += debiteur;
    } else {
      ajouter(passif, classe === '4' ? 'Dettes' : 'Découverts', compte, -debiteur);
      totalPassif -= debiteur;
    }
  }
  if (resultat !== 0) passif.push({ rubrique: 'Capitaux propres', compte: '13', libelle: 'Résultat', montant: francs(resultat) });
  return { actif, passif, total_actif: francs(totalActif), total_passif: francs(totalPassif + resultat) };
}

module.exports = {
  PLAN_COMPTABLE, LIBELLES, JOURNAUX, normaliserLignes, inverserLignes, lignesFacture, totauxFacture,
  proposerEcritures, comparerEcritures, balance, grandLivre, compteResultat, soldesGestion, bilan,
};
