import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namofarm/widgets/bandes/effectif_chart.dart';

void main() {
  final jours = [
    const JourEffectif(age: 1, vivants: 395, morts: 4, vendus: 0, mortsJour: 4),
    const JourEffectif(age: 40, vivants: 290, morts: 109, vendus: 0, mortsJour: 10),
    const JourEffectif(age: 73, vivants: 197, morts: 202, vendus: 0),
  ];

  test('résumé et détail d’un jour', () {
    expect(resumeEffectif(jours), '399 au départ · 197 vivants (49,4 %) · 202 morts (50,6 %) · 0 vendu');
    expect(detailJourEffectif(jours[1]), 'J40 : 290 vivants\n109 morts cumulés (+10 ce jour)');
    expect(resumeEffectif(const [JourEffectif(age: 5, vivants: 80, morts: 10, vendus: 10)]),
        '100 au départ · 80 vivants (80 %) · 10 morts (10 %) · 10 vendus (10 %)');
  });

  testWidgets('aires vivants / morts sous la ligne de l’effectif initial', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(height: 240, child: EffectifChart(jours: jours)))));
    await tester.pumpAndSettle();
    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    expect(data.lineBarsData.last.spots.every((s) => s.y == 399), isTrue);
    expect(data.lineBarsData.first.spots.last.y, 197);
    expect(data.betweenBarsData, hasLength(1), reason: 'pas d’aire Vendus sans vente');
    expect(tester.takeException(), isNull);
  });
}
