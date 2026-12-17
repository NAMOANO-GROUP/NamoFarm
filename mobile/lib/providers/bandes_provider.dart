import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/bande.dart';
import '../services/api_service.dart';

class BandesProvider with ChangeNotifier {
  Future<List<dynamic>> getSuivis(String bandeId) => ApiService.getSuivis(bandeId);

  List<Bande> _bandesActives = [];
  List<Bande> _bandesHistorique = [];
  bool _isLoading = false;
  String? _lastError;
  String? _erreurActives;
  String? _erreurHistorique;

  List<Bande> get bandesActives => _bandesActives;
  List<Bande> get bandesHistorique => _bandesHistorique;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;
  String? get erreurActives => _erreurActives;
  String? get erreurHistorique => _erreurHistorique;

  Future<void> chargerBandesActives() async {
    _isLoading = true;
    notifyListeners();
    try {
      final data = await ApiService.getBandesActives();
      _bandesActives = data.map((json) => Bande.fromJson(json)).toList();
      _erreurActives = null;
    } catch (e) {
      debugPrint('Erreur: $e');
      _erreurActives = e.toString().replaceFirst('Exception: ', '');
    }
    _isLoading = false;
    notifyListeners();
  }

  static const _cleRattrapage = 'bandes.rattrapageVentes.v1';

  /// Une seule fois par appareil (administrateur) : retire des bandes les animaux des ventes déjà payées
  /// avant que l'effectif ne suive les ventes. Le serveur ne retire jamais deux fois la même commande.
  /// Renvoie les sujets retirés et les commandes ignorées (quantité supérieure à l'effectif : à corriger).
  Future<({int sujets, int ignorees})> rattraperVentesUneFois() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_cleRattrapage) == true) return (sujets: 0, ignorees: 0);
    final r = await ApiService.rattraperEffectifsBandes();
    await prefs.setBool(_cleRattrapage, true);
    final sujets = (r['sujets'] as num?)?.toInt() ?? 0;
    final ignorees = (r['ignorees'] as List? ?? const []).length;
    if (sujets > 0) await chargerBandesActives();
    return (sujets: sujets, ignorees: ignorees);
  }

  Future<void> chargerHistorique() async {
    _isLoading = true;
    notifyListeners();
    try {
      final data = await ApiService.getBandesHistorique();
      _bandesHistorique = data.map((json) => Bande.fromJson(json)).toList();
      _erreurHistorique = null;
    } catch (e) {
      debugPrint('Erreur: $e');
      _erreurHistorique = e.toString().replaceFirst('Exception: ', '');
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<bool> ouvrirBande(Map<String, dynamic> data) async {
    try {
      await ApiService.creerBande(data);
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      return false;
    }
  }

  Future<bool> fermerBande(String id) async {
    _lastError = null;
    try {
      await ApiService.fermerBande(id);
      await chargerBandesActives();
      await chargerHistorique();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      return false;
    }
  }

  Future<bool> modifierBande(String id, Map<String, dynamic> data) async {
    _lastError = null;
    try {
      await ApiService.mettreAJourBande(id, data);
      await chargerBandesActives();
      await chargerHistorique();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      return false;
    }
  }

  Future<List<Bande>> chargerArchives() async {
    final data = await ApiService.getBandesArchives();
    return data.map((json) => Bande.fromJson(json)).toList();
  }

  Future<bool> archiverBande(String id) async {
    _lastError = null;
    if (id.isEmpty) {
      _lastError = 'ID bande manquant';
      return false;
    }
    try {
      await ApiService.archiverBande(id);
      _bandesHistorique.removeWhere((b) => b.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      return false;
    }
  }

  Future<bool> retablirBande(String id) async {
    var retablie = false;
    try {
      _lastError = null;
      await ApiService.retablirBande(id);
      retablie = true;
      final data = await ApiService.getBandesHistorique();
      _bandesHistorique = data.map((json) => Bande.fromJson(json)).toList();
      _erreurHistorique = null;
      notifyListeners();
      return true;
    } catch (e) {
      final message = e.toString().replaceFirst('Exception: ', '');
      _lastError = retablie ? 'Bande rétablie, mais actualisation impossible : $message' : message;
      return false;
    }
  }

  Future<bool> ajouterSuivi(String bandeId, Map<String, dynamic> data) async {
    try {
      await ApiService.ajouterSuivi(bandeId, data);
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      return false;
    }
  }

  Future<String?> modifierStockSuiviAlimentation(
    String bandeId,
    String suiviId,
    String alimentationStockId,
  ) async {
    _lastError = null;
    try {
      await ApiService.modifierStockSuiviAlimentation(bandeId, suiviId, alimentationStockId);
      await chargerBandesActives();
      return null;
    } catch (e) {
      _lastError = e.toString().replaceFirst('Exception: ', '');
      return _lastError;
    }
  }

  Future<bool> ajouterMortalite(String bandeId, Map<String, dynamic> data) async {
    try {
      await ApiService.ajouterMortalite(bandeId, data);
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      return false;
    }
  }

  Future<bool> ajouterEvenementSante(String bandeId, Map<String, dynamic> data) async {
    try {
      await ApiService.ajouterEvenementSante(bandeId, data);
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      return false;
    }
  }

  Future<bool> ajouterRelevePoids(String bandeId, Map<String, dynamic> data) async {
    try {
      await ApiService.ajouterRelevePoids(bandeId, data);
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      return false;
    }
  }

  /// Corrige une saisie ; renvoie le message d'erreur, ou null si c'est enregistré.
  Future<String?> modifierSaisieSuivi(String bandeId, String suiviId, Map<String, dynamic> data) async {
    try {
      await ApiService.modifierSaisieSuivi(bandeId, suiviId, data);
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
    await Future.wait([chargerBandesActives(), chargerHistorique()]);
    return null;
  }

  /// Supprime une saisie. `stockInchange` : l'aliment n'a pas pu être remis en stock automatiquement.
  Future<({String? erreur, bool stockInchange})> supprimerSaisieSuivi(String bandeId, String suiviId, String revision) async {
    Map<String, dynamic> r;
    try {
      r = await ApiService.supprimerSaisieSuivi(bandeId, suiviId, revision);
    } catch (e) {
      return (erreur: e.toString().replaceFirst('Exception: ', ''), stockInchange: false);
    }
    await Future.wait([chargerBandesActives(), chargerHistorique()]);
    return (erreur: null, stockInchange: r['stockInchange'] == true);
  }

  Future<String?> supprimerRelevePoids(String bandeId, String suiviId) async {
    _lastError = null;
    try {
      await ApiService.supprimerRelevePoids(bandeId, suiviId);
      await chargerBandesActives();
      return null;
    } catch (e) {
      _lastError = e.toString().replaceFirst('Exception: ', '');
      return _lastError;
    }
  }

  Future<bool> ajouterReleveClimat(String bandeId, Map<String, dynamic> data) async {
    try {
      await ApiService.ajouterReleveClimat(bandeId, data);
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      return false;
    }
  }

  Future<bool> ajouterEvenementPrevisionnel(String bandeId, Map<String, dynamic> data) async {
    _lastError = null;
    if (bandeId.isEmpty) {
      _lastError = 'ID bande manquant';
      return false;
    }
    try {
      await ApiService.ajouterEvenementPrevisionnel(bandeId, data);
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      return false;
    }
  }

  Future<bool> terminerEvenementPrevisionnel(
    String bandeId,
    String eventId, {
    String commentairesRealisation = '',
    String? prophylaxieStockId,
    String prophylaxieType = '',
    double prophylaxieQuantite = 0,
  }) async {
    _lastError = null;
    if (bandeId.isEmpty || eventId.isEmpty) {
      _lastError = 'ID bande ou événement manquant';
      return false;
    }
    try {
      await ApiService.terminerEvenementPrevisionnel(bandeId, eventId, {
        'dateRealisation': DateTime.now().toIso8601String(),
        'commentairesRealisation': commentairesRealisation,
        'prophylaxieStockId': prophylaxieStockId,
        'prophylaxieType': prophylaxieType,
        'prophylaxieQuantite': prophylaxieQuantite,
      });
      await chargerBandesActives();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      return false;
    }
  }
}
