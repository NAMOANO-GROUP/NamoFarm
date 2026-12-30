# NamoFarm Backend

Ce dossier contiendra le code serveur (backend) de l'application NamoFarm.

Fonctionnalités prévues :
- Gestion des bandes (ouverture, fermeture, historique)
- Gestion des clients (CRM)
- Prise de commandes
- API REST pour communication avec le web et le mobile

Prochaines étapes :
1. Initialiser un projet backend (ex : FastAPI, Django, ou Express.js)
2. Définir les modèles de données (Bandes, Clients, Commandes)
3. Créer les routes API

## CRM

Routes sous `/api/crm` (`routes/crm.js`), logique métier pure dans `services/crm_insights.js` :

- `GET /dashboard` : indicateurs (CA du mois et du mois précédent, relances, meilleurs clients, ventes mensuelles).
- `GET /pipeline` / `POST /pipeline/:clientId` : affaires par étape avec montant, probabilité, date de clôture prévue ;
  le score (0-100) est calculé automatiquement (engagement, commandes, CA, récence du dernier contact).
- `GET /suggestions` : relances proposées automatiquement (sortie de bande prochaine, réachat attendu, client actif sans contact).
- `GET|POST|PUT|DELETE /taches` : tâches avec sous-étapes (`checklist`).

Base existante : exécuter `scripts/sql/add_crm_taches_checklist.sql` dans le SQL Editor Supabase pour activer la checklist
(sans cette migration, les tâches sont enregistrées sans checklist).

## Todo (alertes)

Routes sous `/api/alertes` (`routes/alertes.js`), utilitaires partagés avec le CRM dans `services/task_utils.js`
(checklist, récurrence, écriture tolérante aux colonnes non migrées).

- Champs façon Planner : `assigneA`, `checklist`, `progression` (`a_faire` / `en_cours`).
- `PUT /:id/fait` renvoie `prochaineId` (occurrence suivante d'une tâche périodique) pour permettre l'annulation.
- Les alertes automatiques exposent leur origine (`stockId`, `bandeId`, `crmTacheId`, `clientId`).

Base existante : exécuter `scripts/sql/add_alertes_planner.sql` (sans cette migration, ces trois champs ne sont pas enregistrés).

### Séries récurrentes

`POST /` avec une récurrence crée toutes les occurrences (même `serieId`) et renvoie la première avec
`nombreOccurrences`. `recurrenceConfig.fin` (`AAAA-MM-JJ` incluse) ou `.nombre` borne la série ; sinon un an
(5 ans en annuel), 400 occurrences au maximum.

- `PUT /:id?portee=occurrence|serie` (défaut `occurrence`). En portée série, seuls les champs réellement modifiés
  sont appliqués aux occurrences actives. Un changement de planification les recrée (les exceptions sont perdues,
  les jours déjà faits ou ignorés ne sont pas recréés).
- `DELETE /:id?portee=serie` supprime les occurrences actives et conserve l'historique.
- Terminer une occurrence ne crée pas de suivante.

Exécuter `scripts/sql/add_series_taches.sql` (convertit aussi les tâches récurrentes actives).

## Finance

Routes sous `/api/finance` (`routes/finance.js`).

- `GET /mouvements` et `/mouvements/export.csv` : `dateFrom` / `dateTo` envoyés avec fuseau (ex. `...Z`) sont pris tels
  quels ; sans fuseau, début / fin de journée côté serveur (`services/finance_dates.js`).
- Le solde actuel exclut les mouvements futurs ; le chiffre d'affaires des rapports comprend les commandes payées.
- Le tableau de bord répartit les ventes selon la date de l'encaissement lorsqu'il est identifié sans ambiguïté.
  Sinon, il utilise la date de création de commande et signale cette estimation. Les indicateurs de nombre de
  commandes restent basés sur leur date de création.
- Le coût par kg est indisponible sans pesée réelle ; le poids objectif n'est pas une pesée.
- L'archivage d'un stock le retire des listes actives et des alertes sans effacer ses mouvements ni les coûts
  historiques. Il peut être rétabli depuis « Stocks archivés ».
- Les bandes fermées et les troupeaux archivés restent présents dans les calculs historiques. Ils peuvent être
  rétablis depuis leurs listes d'archives. Un troupeau ne peut être archivé que si son effectif enregistré et son
  historique indiquent zéro animal.
- Si la quantité d'un stock ne correspond pas à ses mouvements, les opérations concernées sont bloquées. Après
  comptage physique, enregistrer un ajustement d'inventaire à la quantité constatée : la quantité ancienne n'est
  pas déduite automatiquement d'un historique incomplet. Les mouvements antidatés sont recalculés dans l'ordre
  chronologique, en tenant compte des inventaires ultérieurs.
- La réalisation d'une tâche de prophylaxie et sa sortie de stock sont enregistrées dans la même transaction.
- Les rapports PDF et Excel excluent les mouvements de trésorerie futurs ; les performances par bande comprennent
  les consommations de stock et les coûts fixes. Le taux d'éclosion concerne les couvées non annulées dont l'éclosion
  est saisie. Les valeurs de fertilité historiques ne peuvent pas être distinguées des valeurs supposées :
  les rapports les indiquent comme non vérifiées.
- Pour les anciennes tâches récurrentes hors série, la tâche et sa prochaine occurrence sont enregistrées ensemble.
  L'annulation refuse de supprimer une occurrence déjà modifiée ; les anciennes tâches sans lien fiable nécessitent
  une vérification manuelle.
- Les pesées et relevés climatiques vérifient l'instantané du suivi avant écriture. Les modifications et suppressions
  de commandes non payées vérifient aussi leur instantané, y compris face à un paiement concurrent.
- Les clients sont archivés et peuvent être rétablis sans supprimer leurs commandes ni leurs interactions. Le CA
  cumulé affiché est calculé à partir des commandes payées associées, y compris celles conservant seulement un
  instantané client. Les anciennes commandes sans identifiant client exploitable ne peuvent pas être attribuées.
- Une entrée ou sortie de stock future est planifiée sans modifier le stock ni la trésorerie immédiatement.
  Le serveur traite les échéances au démarrage, chaque minute et avant les lectures ou opérations concernées ;
  s'il était arrêté, il les traite à sa reprise. Une erreur est visible dans les alertes et les mouvements
  planifiés : il faut la résoudre puis réessayer ou annuler avant de traiter les mouvements suivants du même stock.
  L'application mobile planifie au début du jour choisi, dans le fuseau de l'appareil.
  Les mouvements futurs enregistrés par d'anciennes versions ne sont pas déplacés automatiquement :
  vérifiez-les manuellement avant de déployer.
- Les clôtures de tâches CRM depuis les alertes et leur réouverture sont transactionnelles et liées à l'identifiant
  de la tâche. Les anciennes archives sans lien fiable ne peuvent pas être rouvertes automatiquement.
- Le masquage des historiques de commandes et de stock conserve les données nécessaires aux calculs. Les mouvements
  financiers liés à une opération ne peuvent pas être modifiés ou supprimés directement dans Finance.
- Le masquage de l'historique Finance concerne le journal et son export CSV, pas les calculs. Les administrateurs
  peuvent réafficher les mouvements masqués. Pour préserver les calculs des anciennes applications, `GET /mouvements`
  renvoie tout par défaut ; le journal utilise `visiblesSeulement=true`. Les anciennes applications doivent être
  actualisées pour que le masquage soit visible dans leur journal.

Avant le déploiement, exécuter dans le SQL Editor Supabase :
1. `scripts/sql/add_correction_suivi_atomique.sql` s'il n'a pas déjà été exécuté.
2. `scripts/sql/add_masquage_historiques.sql`.
3. `scripts/sql/add_mouvements_atomiques.sql`.
4. `scripts/sql/add_masquage_finance.sql`.
5. `scripts/sql/add_archivage_stocks_et_correction_aliment.sql` pour l'archivage des stocks, la correction
   transactionnelle du stock alimentaire et le rattrapage transactionnel des effectifs.
6. `scripts/sql/add_archives_elevage_et_prophylaxie_atomique.sql` pour l'archivage des bandes et troupeaux et la
   prophylaxie transactionnelle. Le réexécuter en dernier si `add_mouvements_atomiques.sql` est réexécuté.
7. `scripts/sql/add_taches_recurrentes_atomiques.sql` pour la fin et la réouverture sécurisées des tâches.
8. `scripts/sql/add_archivage_clients.sql` pour l'archivage des clients.
9. `scripts/sql/add_commandes_concurrentes.sql` pour les modifications concurrentes des commandes.
10. `scripts/sql/add_taches_crm_atomiques.sql` pour les tâches CRM dans les alertes.
11. `scripts/sql/add_mouvements_stock_planifies.sql` pour les mouvements de stock futurs.
12. `scripts/sql/add_sante_crm_fiabilite.sql` pour les événements sanitaires concurrents et les interactions CRM.
13. `scripts/sql/add_series_taches.sql` pour les séries de tâches récurrentes. Le réexécuter si
    `add_taches_recurrentes_atomiques.sql` est réexécuté.

Lors du paiement d'une commande, l'application mobile vérifie les traitements de la bande et demande confirmation
si un délai d'attente est en cours, si la bande est inconnue ou si la vérification échoue. La confirmation ne
remplace pas la vérification de la notice et ne constitue pas un blocage côté serveur : les anciennes applications,
les appels directs à l'API et les autres parcours de vente ne présentent pas nécessairement cet avertissement.

Ces scripts supposent le schéma standard en `snake_case`. Sans eux, les opérations sécurisées concernées échouent
explicitement. Les anciennes écritures concurrentes ne sont pas toutes protégées par ces transactions. Déployer le
backend corrigé avant l'application : les anciennes versions du backend suppriment les mouvements lors de l'effacement.
En particulier, les anciennes routes de suppression d'un stock, d'une bande ou d'un troupeau restent destructrices tant que l'ancien backend fonctionne,
même après la migration. Les nouvelles applications utilisent une route d'archivage dédiée ; mettre aussi à jour les
anciens clients. L'archivage ne protège pas contre toutes les écritures concurrentes des anciens parcours de saisie.
L'ancien backend supprime aussi les clients : ne pas l'utiliser après l'activation de l'archivage. Mettre à jour
l'application mobile pour afficher les mouvements planifiés, leurs erreurs et les clients archivés.

Tests : `npm test`.

## Personnel et paie

Exécuter `scripts/sql/add_rh_personnel_paie.sql` avant de déployer le backend. Les dossiers et paies sont réservés
aux administrateurs et gestionnaires de ferme ; les accès directs `anon` et `authenticated` aux tables sont interdits.
Le script est relançable : le réexécuter après chaque mise à jour.

- **Paie** : à l'ouverture de l'écran RH (`POST /api/rh/automatique`), un brouillon est créé pour chaque mois manquant
  à partir du mois où le salaire a été renseigné, avec la base, les primes et les retenues fixes de la fiche (sans
  prorata ni retenue automatique pour absence). Un brouillon se corrige ; une paie validée est figée. Modifier la
  fiche ne change pas les brouillons déjà créés.
- **CNSS / IUTS** : les taux proposés dans `services/rh_calculs.js` **n'ont pas été vérifiés**. Ils sont modifiables dans
  les paramètres RH et aucune paie ne peut être validée tant que l'entreprise ne les a pas confirmés. Les primes sont
  toutes traitées comme imposables ; les exonérations d'indemnités et la taxe patronale d'apprentissage ne sont pas gérées.
- **Congés** : 1,5 jour par mois travaillé terminé (à partir du mois suivant une embauche en cours de mois), annulé par
  une absence non payée ; 5 jours au plus reportés au 1er janvier, utilisables jusqu'à fin février. Décompte du lundi
  au samedi hors jours fériés configurés. Solde initial zéro, jamais négatif.
- **RTT** : 1 jour par dimanche travaillé enregistré, compteur distinct sans expiration.

Une saisie de congé par un administrateur ou gestionnaire vaut approbation. Aucun paiement ni écriture de trésorerie
n'est créé. Les affectations et les demandes par les salariés ne sont pas disponibles.

## Comptabilité

Exécuter `scripts/sql/add_comptabilite.sql` (après `add_mouvements_atomiques.sql`) avant de déployer le backend. Le
script est relançable. Routes sous `/api/comptabilite` ; les écritures et les états sont réservés aux administrateurs
et gestionnaires de ferme.

- **Factures** : créées à la demande depuis une commande, numérotées sans trou par année, avec PDF. Une facture émise
  ne se modifie pas : elle s'annule avec un motif (pas d'avoirs partiels).
- **Créances et dettes** : une créance disparaît quand la commande est marquée payée (pas de paiement partiel client).
  Le règlement d'une dette fournisseur, saisi par l'utilisateur, crée la sortie de trésorerie.
- **Écritures** : proposées à la demande à partir des factures, de la trésorerie, des dettes et des paies validées, en
  brouillon. Seul l'utilisateur les valide ; une écriture validée est figée et se corrige par contre-passation.
- **États** : balance, grand livre, compte de résultat, soldes intermédiaires de gestion et bilan, calculés sur les
  écritures validées.

**Limites** : les entrées de stock sont considérées comme payées comptant (ne pas les ressaisir en dette) ; la
variation des stocks et les amortissements se saisissent à la main ; la TVA est désactivée par défaut, considérée comme
incluse dans les prix, et la TVA déductible sur achats n'est pas ventilée. La présentation SYSCOHADA est simplifiée et
les mentions légales des factures **n'ont pas été vérifiées** : faire contrôler par un comptable.
