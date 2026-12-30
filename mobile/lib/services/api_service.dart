import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config.dart';

class ApiService {
  static String? _authToken;

  static void setAuthToken(String? token) {
    _authToken = token;
  }

  static Map<String, String> _headers({bool jsonBody = false}) {
    final headers = <String, String>{};
    if (jsonBody) headers['Content-Type'] = 'application/json';
    if (_authToken != null && _authToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_authToken';
    }
    return headers;
  }

  static Future<http.Response> _get(String path, {Map<String, String>? query}) {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query == null || query.isEmpty ? null : query);
    return http.get(uri, headers: _headers());
  }

    static Future<String> _getCsv(String path, {Map<String, String>? query}) async {
        final response = await _get(path, query: query);
        if (response.statusCode == 200) {
            return response.body;
        }

        dynamic data;
        try {
            data = _decode(response);
        } catch (_) {
            data = null;
        }

        if (data is Map && data['message'] != null) {
            throw Exception(data['message'].toString());
        }
        throw Exception('Erreur API (${response.statusCode})');
    }

  static Future<http.Response> _post(String path, {Map<String, dynamic>? body}) {
    return http.post(
      Uri.parse('$baseUrl$path'),
      headers: _headers(jsonBody: true),
      body: body == null ? null : json.encode(body),
    );
  }

  static Future<http.Response> _put(String path, {Map<String, dynamic>? body}) {
    return http.put(
      Uri.parse('$baseUrl$path'),
      headers: _headers(jsonBody: true),
      body: body == null ? null : json.encode(body),
    );
  }

  static Future<http.Response> _delete(String path) {
    return http.delete(Uri.parse('$baseUrl$path'), headers: _headers());
  }

  static dynamic _decode(http.Response response) {
    if (response.body.isEmpty) return null;
    return json.decode(response.body);
  }

    static dynamic _ensureSuccess(http.Response response, {List<int> accepted = const [200], String? endpoint}) {
    if (accepted.contains(response.statusCode)) {
      return _decode(response);
    }

        dynamic data;
    try {
            data = _decode(response);
    } catch (_) {
            data = null;
        }

        if (data is Map && data['message'] != null) {
            final msg = data['message'].toString();
            if (endpoint != null && endpoint.isNotEmpty) {
                throw Exception('$msg [$endpoint]');
            }
            throw Exception(msg);
    }

        if (endpoint != null && endpoint.isNotEmpty) {
            throw Exception('Erreur API (${response.statusCode}) [$endpoint]');
        }
        throw Exception('Erreur API (${response.statusCode})');
  }

  // BANDES
  static Future<List<dynamic>> getBandesActives() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/actives')) ?? []);

  static Future<List<dynamic>> getBandesHistorique() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/historique')) ?? []);

  static Future<List<dynamic>> getBandesArchives() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/archives')));

  static Future<String> exportBandesHistoriqueCsv() async =>
      _getCsv('/bandes/historique/export.csv');

  static Future<Map<String, dynamic>> creerBande(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/bandes', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> fermerBande(String id) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/bandes/$id/fermer')));

  static Future<void> archiverBande(String id) async {
    _ensureSuccess(await _post('/bandes/$id/archiver'));
  }

  static Future<void> retablirBande(String id) async {
    _ensureSuccess(await _post('/bandes/$id/retablir'));
  }

  static Future<Map<String, dynamic>> mettreAJourBande(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/bandes/$id', body: data)));

  static Future<Map<String, dynamic>> getStatsBande(String id) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/bandes/$id/stats')));

  static Future<List<dynamic>> getComparaisonBandes() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/comparaison')) ?? []);

  static Future<List<dynamic>> getPerformancesBatiment() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/performances/batiment')) ?? []);

  static Future<Map<String, dynamic>> getSuiviDashboardBande(String bandeId) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/dashboard/bandes/$bandeId/suivi')));

  // SUIVI / SANTE
  static Future<Map<String, dynamic>> ajouterSuivi(String bandeId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/bandes/$bandeId/suivi', body: data), accepted: const [201]));

    static Future<Map<String, dynamic>> modifierStockSuiviAlimentation(
        String bandeId,
        String suiviId,
        String alimentationStockId,
    ) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _put(
                '/bandes/$bandeId/suivi/$suiviId/alimentation',
                body: {'alimentationStockId': alimentationStockId},
            )));

  static Future<Map<String, dynamic>> ajouterMortalite(String bandeId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/bandes/$bandeId/mortalite', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> ajouterRelevePoids(String bandeId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/bandes/$bandeId/poids', body: data), accepted: const [201]));

  static Future<List<dynamic>> getRelevesPoids(String bandeId) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/$bandeId/poids')) ?? []);

  /// Corrige une saisie du suivi (poids, aliment, mortalité, climat) ; l'effectif et le stock suivent.
  static Future<Map<String, dynamic>> modifierSaisieSuivi(String bandeId, String suiviId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/bandes/$bandeId/suivi/$suiviId', body: data)));

  static Future<Map<String, dynamic>> supprimerSaisieSuivi(String bandeId, String suiviId, String revision) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _delete('/bandes/$bandeId/suivi/$suiviId?revision=${Uri.encodeQueryComponent(revision)}')));

  static Future<void> supprimerRelevePoids(String bandeId, String suiviId) async {
    _ensureSuccess(await _delete('/bandes/$bandeId/poids/$suiviId'));
  }

  static Future<Map<String, dynamic>> ajouterReleveClimat(String bandeId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/bandes/$bandeId/climat', body: data), accepted: const [201]));

  static Future<List<dynamic>> getRelevesClimat(String bandeId) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/$bandeId/climat')) ?? []);

  static Future<List<dynamic>> getSuivis(String bandeId) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/$bandeId/suivis')) ?? []);

  static Future<Map<String, dynamic>> ajouterEvenementSante(String bandeId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/bandes/$bandeId/sante', body: data), accepted: const [201]));

  static Future<List<dynamic>> getEvenementsSante(String bandeId) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/bandes/$bandeId/sante')) ?? []);

    static Future<List<dynamic>> getEvenementsPrevisionnels(String bandeId) async {
        if (bandeId.isEmpty) {
            throw Exception('ID bande manquant');
        }
        return List<dynamic>.from(_ensureSuccess(
            await _get('/bandes/$bandeId/evenements-previsionnels'),
            endpoint: 'GET /bandes/$bandeId/evenements-previsionnels',
        ) ?? []);
    }

    static Future<Map<String, dynamic>> ajouterEvenementPrevisionnel(String bandeId, Map<String, dynamic> data) async {
        if (bandeId.isEmpty) {
            throw Exception('ID bande manquant');
        }
        return Map<String, dynamic>.from(_ensureSuccess(
            await _post('/bandes/$bandeId/evenements-previsionnels', body: data),
            accepted: const [201],
            endpoint: 'POST /bandes/$bandeId/evenements-previsionnels',
        ));
    }

  static Future<Map<String, dynamic>> terminerEvenementPrevisionnel(String bandeId, String eventId, Map<String, dynamic> data) async {
    if (bandeId.isEmpty) {
      throw Exception('ID bande manquant');
    }
    if (eventId.isEmpty) {
      throw Exception('ID événement manquant');
    }
    return Map<String, dynamic>.from(_ensureSuccess(
      await _put('/bandes/$bandeId/evenements-previsionnels/$eventId/terminer', body: data),
      endpoint: 'PUT /bandes/$bandeId/evenements-previsionnels/$eventId/terminer',
    ));
  }

  // STOCKS
  static Future<List<dynamic>> getStocks() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/stocks')) ?? []);

  static Future<List<dynamic>> getStocksEnAlerte() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/stocks/alertes')) ?? []);

  static Future<Map<String, dynamic>> creerStock(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/stocks', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> modifierStock(String stockId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/stocks/$stockId', body: data)));

  static Future<List<dynamic>> getStocksArchives() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/stocks/archives')));

  static Future<void> archiverStock(String stockId) async {
    _ensureSuccess(await _post('/stocks/$stockId/archiver'));
  }

  static Future<void> retablirStock(String stockId) async {
    _ensureSuccess(await _post('/stocks/$stockId/retablir'));
  }

  static Future<Map<String, dynamic>> ajouterMouvement(String stockId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/stocks/$stockId/mouvement', body: data)));

  static Future<List<dynamic>> getMouvementsStockPlanifies() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/stocks/planifies')) ?? []);

  static Future<void> agirSurMouvementStockPlanifie(String id, String action) async {
    _ensureSuccess(await _put('/stocks/planifies/$id/$action'));
  }

  static Future<Map<String, dynamic>> supprimerMouvementStock(String stockId, String mouvementId) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _delete('/stocks/$stockId/mouvements/$mouvementId')));

  static Future<Map<String, dynamic>> effacerHistoriqueStock(String stockId) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _delete('/stocks/$stockId/mouvements')));

  // ALERTES
  static Future<List<dynamic>> getAlertesActives({String period = 'all'}) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/alertes/actives', query: {'period': period})) ?? []);

  static Future<List<dynamic>> getAlertesAutomatiques() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/alertes/automatiques')) ?? []);

  static Future<List<dynamic>> getHistoriqueAlertes() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/alertes/historique')) ?? []);

  static Future<String> exportHistoriqueAlertesCsv() async =>
      _getCsv('/alertes/historique/export.csv');

  static Future<List<dynamic>> getHistoriqueAlertesAutomatiques() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/alertes/automatiques/historique')) ?? []);

  static Future<String> exportHistoriqueAlertesAutomatiquesCsv() async =>
      _getCsv('/alertes/automatiques/historique/export.csv');

  static Future<List<dynamic>> getAlertesRetard() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/alertes/retard')) ?? []);

  static Future<Map<String, dynamic>> creerAlerte(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/alertes', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> marquerAlerteFaite(String id, {Map<String, dynamic>? data}) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/alertes/$id/fait', body: data ?? {})));

  /// [serie] : applique à toute la série d'une tâche périodique, sinon à la seule occurrence.
  static Future<Map<String, dynamic>> mettreAJourAlerte(String id, Map<String, dynamic> data, {bool serie = false}) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/alertes/$id${serie ? '?portee=serie' : ''}', body: data)));

  static Future<void> supprimerAlerte(String id, {bool serie = false}) async {
    _ensureSuccess(await _delete('/alertes/$id${serie ? '?portee=serie' : ''}'));
  }

  /// Annule une fin de tâche (et supprime l'occurrence suivante d'une tâche périodique).
  static Future<Map<String, dynamic>> rouvrirAlerte(String id, {String? prochaineId}) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/alertes/$id/rouvrir', body: {'prochaineId': prochaineId})));

    static Future<void> effacerHistoriqueAlertes() async {
        _ensureSuccess(await _delete('/alertes/historique/all'));
    }

  // CLIENTS
  static Future<List<dynamic>> getClients({String? statut, String? q}) async {
    final params = <String, String>{};
    if (statut != null && statut.isNotEmpty) params['statut'] = statut;
    if (q != null && q.isNotEmpty) params['q'] = q;
    return List<dynamic>.from(_ensureSuccess(await _get('/clients', query: params)) ?? []);
  }

  static Future<List<dynamic>> rechercherClients(String query) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/clients/recherche', query: {'q': query})) ?? []);

  static Future<List<dynamic>> getClientsArchives() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/clients/archives')) ?? []);

  static Future<void> retablirClient(String id) async {
    _ensureSuccess(await _put('/clients/$id/retablir'));
  }

  static Future<Map<String, dynamic>> creerClient(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/clients', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourClient(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/clients/$id', body: data)));

    static Future<void> supprimerClient(String id) async {
        _ensureSuccess(await _delete('/clients/$id'));
    }

    // FOURNISSEURS
    static Future<List<dynamic>> getFournisseurs({String? q}) async {
        final params = <String, String>{};
        if (q != null && q.isNotEmpty) params['q'] = q;
        return List<dynamic>.from(_ensureSuccess(await _get('/fournisseurs', query: params)) ?? []);
    }

    static Future<List<dynamic>> rechercherFournisseurs(String query) async =>
            List<dynamic>.from(_ensureSuccess(await _get('/fournisseurs/recherche', query: {'q': query})) ?? []);

    static Future<Map<String, dynamic>> creerFournisseur(Map<String, dynamic> data) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _post('/fournisseurs', body: data), accepted: const [201]));

    static Future<Map<String, dynamic>> mettreAJourFournisseur(String id, Map<String, dynamic> data) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _put('/fournisseurs/$id', body: data)));

    static Future<void> supprimerFournisseur(String id) async {
        _ensureSuccess(await _delete('/fournisseurs/$id'));
    }

  // COMMANDES
  // COMPTABILITE
  static Future<dynamic> lireCompta(String chemin, [Map<String, String>? query]) async =>
      _ensureSuccess(await _get('/comptabilite$chemin', query: query));

  static Future<dynamic> envoyerCompta(String chemin, Map<String, dynamic> data, {bool modifier = false}) async {
    final response = modifier
        ? await _put('/comptabilite$chemin', body: data)
        : await _post('/comptabilite$chemin', body: data);
    return _ensureSuccess(response, accepted: const [200, 201]);
  }

  static Future<List<dynamic>> getEmployesRh() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/rh/employes')));

  static Future<Map<String, dynamic>> creerEmployeRh(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/rh/employes', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> modifierEmployeRh(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/rh/employes/$id', body: data)));

  static Future<List<dynamic>> getPaiesRh(String id) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/rh/employes/$id/paies')));

  static Future<Map<String, dynamic>> creerPaieRh(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/rh/employes/$id/paies', body: data), accepted: const [201]));

  static Future<void> modifierPaieRh(String id, String paieId, Map<String, dynamic> data) async {
    _ensureSuccess(await _put('/rh/employes/$id/paies/$paieId', body: data));
  }

  static Future<void> preparerPaiesRh() async {
    _ensureSuccess(await _post('/rh/automatique', body: const {}));
  }

  static Future<Map<String, dynamic>> getParametresRh() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/rh/parametres')));

  static Future<void> enregistrerParametresRh(Map<String, dynamic> data) async {
    _ensureSuccess(await _put('/rh/parametres', body: data));
  }

  static Future<Map<String, dynamic>> getCongesRh(String id) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/rh/employes/$id/conges')));

  static Future<void> ajouterEvenementRh(String id, Map<String, dynamic> data) async {
    _ensureSuccess(await _post('/rh/employes/$id/evenements', body: data), accepted: const [201]);
  }

  static Future<void> annulerEvenementRh(String id, String evenementId) async {
    _ensureSuccess(await _post('/rh/employes/$id/evenements/$evenementId/annuler', body: const {}), accepted: const [201]);
  }

  static Future<List<dynamic>> getCommandes() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/commandes')) ?? []);

  static Future<Map<String, dynamic>> getAvertissementSanitaireCommande(String id) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/commandes/$id/avertissement-sanitaire')));

  static Future<Map<String, dynamic>> creerCommande(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/commandes', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourCommande(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/commandes/$id', body: data)));

  /// Correction d'une commande déjà payée (admin) : produits et montant ; effectif de la bande ajusté.
  static Future<Map<String, dynamic>> corrigerCommande(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/commandes/$id/correction', body: data)));

  static Future<Map<String, dynamic>> mettreAJourStatutCommande(String id, String statut) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/commandes/$id/statut', body: {'statut': statut})));

  static Future<Map<String, dynamic>> ajouterCommentaireCommande(String commandeId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/commandes/$commandeId/commentaires', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> ajouterLivraisonCommande(String commandeId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/commandes/$commandeId/livraisons', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourLivraisonCommande(String commandeId, String livraisonId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/commandes/$commandeId/livraisons/$livraisonId', body: data)));

  static Future<Map<String, dynamic>> getHistoriqueCommande(String commandeId) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/commandes/historique/$commandeId')));

  static Future<String> exportHistoriqueCommandesCsv() async =>
      _getCsv('/commandes/historique/export.csv');

    static Future<void> effacerHistoriqueCommandes() async {
        _ensureSuccess(await _delete('/commandes/historique/all'));
    }

  /// Supprime une commande non payée (ex. commande annulée).
  static Future<void> supprimerCommande(String id) async {
    _ensureSuccess(await _delete('/commandes/$id'));
  }

  // TRESORERIE / FINANCE
  static Future<Map<String, dynamic>> getSoldeTresorerie() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/finance/solde')));

  /// Répartition de l'argent disponible : caisse 1 (opérations) et caisse 2 (sous-caisse).
  static Future<Map<String, dynamic>> getCaisses() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/finance/caisses')));

  static Future<Map<String, dynamic>> mettreAJourCaisse2(double montant) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/finance/caisses', body: {'caisse2': montant})));

    /// Bornes de filtre : début / fin du jour dans le fuseau de l'appareil, envoyés en UTC.
    static String debutJourUtc(DateTime d) => DateTime(d.year, d.month, d.day).toUtc().toIso8601String();
    static String finJourUtc(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59, 999).toUtc().toIso8601String();

    static Future<List<dynamic>> getMouvementsTresorerie({
        int limit = 200,
        String? period,
        String? source,
        List<String>? sources,
        List<int>? weekdays,
        int? month,
        int? year,
        DateTime? dateFrom,
        DateTime? dateTo,
        bool inclureMasques = false,
    }) async {
        final query = <String, String>{'limit': '$limit'};
        if (!inclureMasques) query['visiblesSeulement'] = 'true';
        if (period != null && period.isNotEmpty) query['period'] = period;
        if (source != null && source.isNotEmpty) query['source'] = source;
        if (sources != null && sources.isNotEmpty) query['sources'] = sources.join(',');
        if (weekdays != null && weekdays.isNotEmpty) query['weekdays'] = weekdays.join(',');
        if (month != null && month >= 1 && month <= 12) query['month'] = '$month';
        if (year != null && year > 0) query['year'] = '$year';
        if (dateFrom != null) query['dateFrom'] = debutJourUtc(dateFrom);
        if (dateTo != null) query['dateTo'] = finJourUtc(dateTo);
        return List<dynamic>.from(_ensureSuccess(await _get('/finance/mouvements', query: query)) ?? []);
    }

  static Future<Map<String, dynamic>> creerDepenseTresorerie(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/finance/depenses', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> creerApprovisionnementTresorerie(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/finance/approvisionnements', body: data), accepted: const [201]));

    static Future<void> masquerHistoriqueMouvementsTresorerie() async {
        _ensureSuccess(await _post('/finance/mouvements/historique/masquer'));
    }

    static Future<void> retablirHistoriqueMouvementsTresorerie() async {
        _ensureSuccess(await _post('/finance/mouvements/historique/retablir'));
    }

    static Future<void> supprimerMouvementTresorerie(String id) async {
        _ensureSuccess(await _delete('/finance/mouvements/$id'));
    }

    static Future<Map<String, dynamic>> modifierMouvementTresorerie(String id, Map<String, dynamic> data) async =>
        Map<String, dynamic>.from(_ensureSuccess(await _put('/finance/mouvements/$id', body: data)) ?? {});

    static Future<String> exportHistoriqueMouvementsTresorerieCsv({
        String? period,
        String? source,
        List<String>? sources,
        List<int>? weekdays,
        int? month,
        int? year,
        DateTime? dateFrom,
        DateTime? dateTo,
    }) async {
        final query = <String, String>{};
        if (period != null && period.isNotEmpty) query['period'] = period;
        if (source != null && source.isNotEmpty) query['source'] = source;
        if (sources != null && sources.isNotEmpty) query['sources'] = sources.join(',');
        if (weekdays != null && weekdays.isNotEmpty) query['weekdays'] = weekdays.join(',');
        if (month != null && month >= 1 && month <= 12) query['month'] = '$month';
        if (year != null && year > 0) query['year'] = '$year';
        if (dateFrom != null) query['dateFrom'] = debutJourUtc(dateFrom);
        if (dateTo != null) query['dateTo'] = finJourUtc(dateTo);
        return _getCsv('/finance/mouvements/export.csv', query: query);
    }

    static Future<Map<String, dynamic>> getRapprochementCaisseBanques({
        DateTime? dateFrom,
        DateTime? dateTo,
    }) async {
        final query = <String, String>{};
        if (dateFrom != null) query['dateFrom'] = dateFrom.toIso8601String();
        if (dateTo != null) query['dateTo'] = dateTo.toIso8601String();
        return Map<String, dynamic>.from(_ensureSuccess(await _get('/finance/rapprochement', query: query)));
    }

    /// Retire des bandes les animaux des commandes déjà payées (une seule fois par commande).
  static Future<Map<String, dynamic>> rattraperEffectifsBandes() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/commandes/rattrapage-effectifs-bandes')) ?? {});

  static Future<Map<String, dynamic>> getBudgetPrevisionnel({int months = 6}) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _get('/finance/budget-previsionnel', query: {'months': '$months'})));

    static Future<List<dynamic>> getMargeParBande() async =>
            List<dynamic>.from(_ensureSuccess(await _get('/finance/marge-par-bande')) ?? []);

    static Future<Map<String, dynamic>> getProjectionTresorerie({int months = 6}) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _get('/finance/projection-tresorerie', query: {'months': '$months'})));

  static Future<Map<String, dynamic>> getDepensesParCategorie({DateTime? dateFrom, DateTime? dateTo}) async {
    final query = <String, String>{};
    if (dateFrom != null) query['dateFrom'] = dateFrom.toIso8601String();
    if (dateTo != null) query['dateTo'] = dateTo.toIso8601String();
    return Map<String, dynamic>.from(_ensureSuccess(await _get('/finance/depenses-par-categorie', query: query)) ?? {});
  }

  static Future<Map<String, dynamic>> getComptabiliteAnalytique() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/finance/analytique')));

  static Future<Map<String, dynamic>> getTendanceMensuelle(int year) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/dashboard/tendance-mensuelle', query: {'year': '$year'})));
  static Future<Map<String, dynamic>> getCrmDashboard() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/crm/dashboard')));

  static Future<List<dynamic>> getInteractionsClient(String clientId) async =>
      List<dynamic>.from(_ensureSuccess(await _get('/crm/clients/$clientId/interactions')) ?? []);

  static Future<Map<String, dynamic>> ajouterInteractionClient(String clientId, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/crm/clients/$clientId/interactions', body: data), accepted: const [201]));

  static Future<List<dynamic>> getTachesCrm() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/crm/taches')) ?? []);

  static Future<Map<String, dynamic>> creerTacheCrm(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/crm/taches', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourTacheCrm(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/crm/taches/$id', body: data)));

  static Future<void> supprimerTacheCrm(String id) async {
    _ensureSuccess(await _delete('/crm/taches/$id'));
  }

    static Future<void> effacerHistoriqueTachesCrm() async {
        _ensureSuccess(await _delete('/crm/taches/historique/all'));
    }

    static Future<String> exportHistoriqueTachesCrmCsv() async =>
            _getCsv('/crm/taches/historique/export.csv');

    static Future<Map<String, dynamic>> getPipelineCommercial() async =>
            Map<String, dynamic>.from(_ensureSuccess(await _get('/crm/pipeline')));

    static Future<Map<String, dynamic>> mettreAJourPipelineClient(String clientId, Map<String, dynamic> data) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _post('/crm/pipeline/$clientId', body: data), accepted: const [201]));

  static Future<List<dynamic>> getSuggestionsCrm() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/crm/suggestions')) ?? []);

  // Dashboard / Reports
    static Future<Map<String, dynamic>> getGlobalDashboard({
        String period = 'mois',
        String? bandeId,
        String? batiment,
        DateTime? date,
        int? month,
        int? year,
        DateTime? dateFrom,
        DateTime? dateTo,
    }) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _get('/dashboard/global', query: {
                'period': period,
                if (bandeId != null && bandeId.isNotEmpty) 'bandeId': bandeId,
                if (batiment != null && batiment.isNotEmpty) 'batiment': batiment,
                if (date != null) 'date': date.toIso8601String(),
                if (month != null) 'month': '$month',
                if (year != null) 'year': '$year',
                if (dateFrom != null) 'dateFrom': dateFrom.toIso8601String(),
                if (dateTo != null) 'dateTo': dateTo.toIso8601String(),
            })));

  static String getGlobalPdfReportUrl() => '$baseUrl/reports/global.pdf';
  static String getGlobalExcelReportUrl() => '$baseUrl/reports/global.xlsx';

  // Authenticated binary download (report needs the Bearer token, so a plain URL
  // open would fail). Returns the raw bytes.
  static Future<List<int>> downloadBytes(String path) async {
    final response = await _get(path);
    if (response.statusCode == 200) return response.bodyBytes;
    dynamic data;
    try {
      data = _decode(response);
    } catch (_) {
      data = null;
    }
    if (data is Map && data['message'] != null) {
      throw Exception(data['message'].toString());
    }
    throw Exception('Erreur API (${response.statusCode})');
  }

  static Future<List<int>> downloadGlobalPdfReport() => downloadBytes('/reports/global.pdf');
  static Future<List<int>> downloadGlobalExcelReport() => downloadBytes('/reports/global.xlsx');

  // AUTH
  static Future<Map<String, dynamic>> inscription(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/auth/inscription', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> onboarding(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/auth/onboarding', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> connexion(String email, String motDePasse) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/auth/connexion', body: {'email': email, 'motDePasse': motDePasse})));

  static Future<Map<String, dynamic>> getProfil() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/auth/profil')));

  static Future<Map<String, dynamic>> updateProfil(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/auth/profil', body: data)));

  static Future<Map<String, dynamic>> changerMotDePasse(String actuel, String nouveau) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/auth/mot-de-passe', body: {
        'motDePasseActuel': actuel,
        'nouveauMotDePasse': nouveau,
      })));

  static Future<Map<String, dynamic>> demanderResetMotDePasse(String email) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/auth/mot-de-passe/oublie', body: {'email': email})));

  static Future<Map<String, dynamic>> reinitialiserMotDePasse(String token, String nouveau) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/auth/mot-de-passe/reinitialiser', body: {
        'token': token,
        'nouveauMotDePasse': nouveau,
      })));

  static Future<void> deconnexion() async {
    _ensureSuccess(await _post('/auth/deconnexion'));
  }

  // USERS ADMIN
  static Future<List<dynamic>> getUtilisateurs() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/users')) ?? []);

  static Future<Map<String, dynamic>> creerUtilisateur(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/users', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> updateUtilisateur(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/users/$id', body: data)));

  static Future<Map<String, dynamic>> activerUtilisateur(String id) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/users/$id/activer')));

  static Future<Map<String, dynamic>> desactiverUtilisateur(String id) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/users/$id/desactiver')));

  static Future<Map<String, dynamic>> resetMotDePasseUtilisateur(String id, {String? motDePasseTemporaire}) async =>
            Map<String, dynamic>.from(_ensureSuccess(await _put(
                '/users/$id/reset-password',
                body: motDePasseTemporaire == null ? {} : {'motDePasseTemporaire': motDePasseTemporaire},
            )));

  static Future<void> supprimerUtilisateur(String id) async {
    _ensureSuccess(await _delete('/users/$id'));
  }

  // CONFIG ADMIN
  static Future<Map<String, dynamic>> getConfig() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/config')));

  static Future<Map<String, dynamic>> updateConfig(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/config', body: data)));

  static Future<List<dynamic>> getAuditLogs() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/config/audit')) ?? []);

    static Future<void> effacerAuditLogs() async {
        _ensureSuccess(await _delete('/config/audit'));
    }

  // CODES D'INSCRIPTION À USAGE UNIQUE (onboarding)
  static Future<List<dynamic>> getOnboardingCodes() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/onboarding-codes')) ?? []);

  static Future<Map<String, dynamic>> genererOnboardingCode(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/onboarding-codes', body: data), accepted: const [201]));

    static Future<void> supprimerOnboardingCode(String id) async {
        _ensureSuccess(await _delete('/onboarding-codes/$id'), endpoint: 'DELETE /onboarding-codes/$id');
    }

  // ROADMAP (planning) — server-side persistence
  static Future<Map<String, dynamic>> getRoadmap() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/roadmap')));

  static Future<Map<String, dynamic>> saveRoadmap(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/roadmap', body: data)));

  // REPRODUCTION / COUVOIR (hatchery)
  static Future<List<dynamic>> getCouvees({String? statut}) async {
    final params = <String, String>{};
    if (statut != null && statut.isNotEmpty) params['statut'] = statut;
    return List<dynamic>.from(_ensureSuccess(await _get('/reproduction', query: params)) ?? []);
  }

  static Future<Map<String, dynamic>> getCouveesStats() async =>
      Map<String, dynamic>.from(_ensureSuccess(await _get('/reproduction/stats')));

  static Future<Map<String, dynamic>> creerCouvee(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/reproduction', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourCouvee(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/reproduction/$id', body: data)));

  static Future<void> supprimerCouvee(String id) async {
    _ensureSuccess(await _delete('/reproduction/$id'));
  }

  // SANTE — protocoles vaccinaux + registre traitements
  static Future<List<dynamic>> getProtocoles() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/sante/protocoles')) ?? []);

  static Future<Map<String, dynamic>> creerProtocole(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/sante/protocoles', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourProtocole(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/sante/protocoles/$id', body: data)));

  static Future<void> supprimerProtocole(String id) async {
    _ensureSuccess(await _delete('/sante/protocoles/$id'));
  }

  static Future<List<dynamic>> getTraitements({String? bandeId}) async {
    final params = <String, String>{};
    if (bandeId != null && bandeId.isNotEmpty) params['bandeId'] = bandeId;
    return List<dynamic>.from(_ensureSuccess(await _get('/sante/traitements', query: params)) ?? []);
  }

  static Future<Map<String, dynamic>> creerTraitement(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/sante/traitements', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourTraitement(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/sante/traitements/$id', body: data)));

  static Future<void> supprimerTraitement(String id) async {
    _ensureSuccess(await _delete('/sante/traitements/$id'));
  }

  // CHEPTEL — effectif permanent + journal de mouvements
  static Future<List<dynamic>> getCheptels() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/cheptel')) ?? []);

  static Future<List<dynamic>> getCheptelsArchives() async =>
      List<dynamic>.from(_ensureSuccess(await _get('/cheptel/archives')));

  static Future<Map<String, dynamic>> creerCheptel(Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/cheptel', body: data), accepted: const [201]));

  static Future<Map<String, dynamic>> mettreAJourCheptel(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _put('/cheptel/$id', body: data)));

  static Future<void> archiverCheptel(String id) async {
    _ensureSuccess(await _post('/cheptel/$id/archiver'));
  }

  static Future<void> retablirCheptel(String id) async {
    _ensureSuccess(await _post('/cheptel/$id/retablir'));
  }

  static Future<Map<String, dynamic>> ajouterMouvementCheptel(String id, Map<String, dynamic> data) async =>
      Map<String, dynamic>.from(_ensureSuccess(await _post('/cheptel/$id/mouvements', body: data), accepted: const [201]));

  static Future<void> supprimerMouvementCheptel(String id, String mvtId) async {
    _ensureSuccess(await _delete('/cheptel/$id/mouvements/$mvtId'));
  }
}
