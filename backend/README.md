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

Ces scripts supposent le schéma standard en `snake_case`. Sans eux, les opérations sécurisées concernées échouent
explicitement. Les anciennes écritures concurrentes ne sont pas toutes protégées par ces transactions. Déployer le
backend corrigé avant l'application : les anciennes versions du backend suppriment les mouvements lors de l'effacement.
En particulier, l'ancienne route de suppression d'un stock reste destructrice tant que l'ancien backend fonctionne,
même après la migration. Les nouvelles applications utilisent une route d'archivage dédiée ; mettre aussi à jour les
anciens clients. L'archivage ne protège pas contre toutes les écritures concurrentes des anciens parcours de saisie.

Tests : `npm test`.
