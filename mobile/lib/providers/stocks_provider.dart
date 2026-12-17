import 'package:flutter/material.dart';
import '../models/stock.dart';
import '../services/api_service.dart';

class StocksProvider with ChangeNotifier {
  List<Stock> _stocks = [];
  bool _isLoading = false;
  String? _lastError;
  bool _dernierMouvementPlanifie = false;

  List<Stock> get stocks => _stocks;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;
  bool get dernierMouvementPlanifie => _dernierMouvementPlanifie;

  Future<void> chargerStocks() async {
    _isLoading = true;
    _lastError = null;
    notifyListeners();
    try {
      final data = await ApiService.getStocks();
      _stocks = data.map((json) => Stock.fromJson(json)).toList();
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<bool> creerStock(Map<String, dynamic> data) async {
    try {
      _lastError = null;
      await ApiService.creerStock(data);
      await chargerStocks();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> modifierStock(String stockId, Map<String, dynamic> data) async {
    try {
      _lastError = null;
      await ApiService.modifierStock(stockId, data);
      await chargerStocks();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> ajouterMouvement(String stockId, Map<String, dynamic> data) async {
    try {
      _lastError = null;
      _dernierMouvementPlanifie = false;
      final result = await ApiService.ajouterMouvement(stockId, data);
      _dernierMouvementPlanifie = result['mouvementPlanifie'] == true;
      await chargerStocks();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> chargerMouvementsPlanifies() async {
    final data = await ApiService.getMouvementsStockPlanifies();
    return data.map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> agirSurMouvementPlanifie(String id, String action) async {
    await ApiService.agirSurMouvementStockPlanifie(id, action);
  }

  Future<bool> supprimerMouvement(String stockId, String mouvementId) async {
    try {
      _lastError = null;
      await ApiService.supprimerMouvementStock(stockId, mouvementId);
      await chargerStocks();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> effacerHistorique(String stockId) async {
    try {
      _lastError = null;
      await ApiService.effacerHistoriqueStock(stockId);
      await chargerStocks();
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<List<Stock>> chargerArchives() async {
    final data = await ApiService.getStocksArchives();
    return data.map((json) => Stock.fromJson(json)).toList();
  }

  Future<bool> archiverStock(String stockId) async {
    try {
      _lastError = null;
      await ApiService.archiverStock(stockId);
      await chargerStocks();
      if (_lastError != null) throw Exception('Stock archivé, mais actualisation impossible : $_lastError');
      return true;
    } catch (e) {
      debugPrint('Erreur: $e');
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> retablirStock(String stockId) async {
    try {
      _lastError = null;
      await ApiService.retablirStock(stockId);
      await chargerStocks();
      if (_lastError != null) throw Exception('Stock rétabli, mais actualisation impossible : $_lastError');
      return true;
    } catch (e) {
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }
}
