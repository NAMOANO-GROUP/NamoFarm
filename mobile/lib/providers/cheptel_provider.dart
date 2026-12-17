import 'package:flutter/material.dart';
import '../models/cheptel.dart';
import '../services/api_service.dart';

class CheptelProvider with ChangeNotifier {
  List<Cheptel> _cheptels = [];
  List<Cheptel> _archives = [];
  bool _isLoading = false;
  String? _lastError;

  List<Cheptel> get cheptels => _cheptels;
  List<Cheptel> get archives => _archives;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;

  /// Version la plus récente d'un troupeau (rechargée après chaque saisie).
  Cheptel? cheptelParId(String? id) {
    for (final c in _cheptels) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> charger() async {
    _isLoading = true;
    _lastError = null;
    notifyListeners();
    try {
      final data = await Future.wait([ApiService.getCheptels(), ApiService.getCheptelsArchives()]);
      _cheptels = data[0].whereType<Map>().map((e) => Cheptel.fromJson(Map<String, dynamic>.from(e))).toList();
      _archives = data[1].whereType<Map>().map((e) => Cheptel.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (e) {
      _lastError = e.toString().replaceFirst('Exception: ', '');
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<bool> _run(Future<void> Function() action) async {
    try {
      _lastError = null;
      await action();
      await charger();
      if (_lastError != null) {
        _lastError = 'Opération effectuée, mais actualisation impossible : $_lastError';
        notifyListeners();
        return false;
      }
      return true;
    } catch (e) {
      _lastError = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> creerCheptel(Map<String, dynamic> data) => _run(() => ApiService.creerCheptel(data));
  Future<bool> mettreAJourCheptel(String id, Map<String, dynamic> data) => _run(() => ApiService.mettreAJourCheptel(id, data));
  Future<bool> archiverCheptel(String id) => _run(() => ApiService.archiverCheptel(id));
  Future<bool> retablirCheptel(String id) => _run(() => ApiService.retablirCheptel(id));
  Future<bool> ajouterMouvement(String id, Map<String, dynamic> data) => _run(() => ApiService.ajouterMouvementCheptel(id, data));
  Future<bool> supprimerMouvement(String id, String mvtId) => _run(() => ApiService.supprimerMouvementCheptel(id, mvtId));
}
