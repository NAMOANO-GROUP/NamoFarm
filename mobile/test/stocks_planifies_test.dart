import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namofarm/providers/stocks_provider.dart';
import 'package:namofarm/screens/stocks_screen.dart';
import 'package:provider/provider.dart';

class StocksFictifs extends StocksProvider {
  String? erreur;
  final appels = <String>[];

  @override
  String? get lastError => erreur;

  @override
  Future<void> chargerStocks() async {}

  @override
  Future<bool> creerStock(Map<String, dynamic> data) async {
    erreur = 'Création refusée';
    notifyListeners();
    return false;
  }

  @override
  Future<List<Map<String, dynamic>>> chargerMouvementsPlanifies() async => [
        {
          'id': 'p1',
          'nom_stock': 'Aliment',
          'date_prevue': '2026-01-01T10:00:00Z',
          'statut': 'erreur',
          'erreur': 'Stock insuffisant',
          'mouvement': {'type': 'sortie', 'quantite': 5},
        },
      ];

  @override
  Future<void> agirSurMouvementPlanifie(String id, String action) async {
    appels.add('$id:$action');
  }
}

void main() {
  testWidgets('une création de stock refusée reste visible', (tester) async {
    final provider = StocksFictifs();
    await tester.pumpWidget(ChangeNotifierProvider<StocksProvider>.value(
      value: provider,
      child: const MaterialApp(home: StocksScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouveau stock'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nom du produit *'), 'Aliment');
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    expect(find.text('Création refusée'), findsOneWidget);
    expect(find.text('Nouveau Stock'), findsOneWidget);
  });

  testWidgets('un mouvement en échec est visible et peut être relancé', (tester) async {
    final provider = StocksFictifs();
    await tester.pumpWidget(ChangeNotifierProvider<StocksProvider>.value(
      value: provider,
      child: const MaterialApp(home: StocksScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mouvements planifiés'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Stock insuffisant'), findsOneWidget);
    await tester.tap(find.byTooltip('Actions du mouvement'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(provider.appels, ['p1:reessayer']);
  });
}
