import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// Un jour de l'évolution de l'effectif (série `effectif` de /dashboard/bandes/:id/suivi).
class JourEffectif {
  final int age;
  final int vivants;
  final int morts;
  final int vendus;
  final int mortsJour;

  const JourEffectif({required this.age, required this.vivants, required this.morts, required this.vendus, this.mortsJour = 0});

  int get initial => vivants + morts + vendus;

  factory JourEffectif.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num? ?? 0).round();
    return JourEffectif(age: n('age'), vivants: n('vivants'), morts: n('morts'), vendus: n('vendus'), mortsJour: n('mortsJour'));
  }
}

String _pct(int n, int total) => total <= 0 ? '0 %' : '${(n * 100 / total).toStringAsFixed(n * 100 % total == 0 ? 0 : 1)} %';

/// Résumé affiché en tête : « 399 au départ · 197 vivants (49,4 %) · 202 morts (50,6 %) · 0 vendu ».
String resumeEffectif(List<JourEffectif> jours) {
  if (jours.isEmpty) return '';
  final d = jours.last;
  final total = d.initial;
  String p(int n) => _pct(n, total).replaceAll('.', ',');
  return [
    '$total au départ',
    '${d.vivants} vivant${d.vivants > 1 ? 's' : ''} (${p(d.vivants)})',
    '${d.morts} mort${d.morts > 1 ? 's' : ''} (${p(d.morts)})',
    '${d.vendus} vendu${d.vendus > 1 ? 's' : ''}${d.vendus > 0 ? ' (${p(d.vendus)})' : ''}',
  ].join(' · ');
}

/// Détail d'un jour au toucher / survol.
String detailJourEffectif(JourEffectif d) => [
      'J${d.age} : ${d.vivants} vivants',
      '${d.morts} morts cumulés${d.mortsJour > 0 ? ' (+${d.mortsJour} ce jour)' : ''}',
      if (d.vendus > 0) '${d.vendus} vendus',
    ].join('\n');

const couleurVivants = Colors.green;
const couleurVendus = Colors.blue;
const couleurMorts = Colors.red;

/// Aires empilées : vivants (bas), vendus, morts (haut). Le haut reste l'effectif initial (pointillés).
class EffectifChart extends StatelessWidget {
  final List<JourEffectif> jours;

  const EffectifChart({super.key, required this.jours});

  @override
  Widget build(BuildContext context) {
    if (jours.isEmpty) return const Center(child: Text('Pas de données'));
    final initial = jours.first.initial.toDouble();
    final aVendus = jours.any((j) => j.vendus > 0);
    final premier = jours.first.age.toDouble();
    final dernier = jours.last.age.toDouble();
    final width = MediaQuery.sizeOf(context).width;
    final cible = width < 360 ? 4 : (width < 500 ? 6 : 8);
    const pas = [1.0, 2.0, 5.0, 7.0, 10.0, 14.0, 20.0, 30.0];
    final xStep = pas.firstWhere((p) => p >= dernier / cible, orElse: () => 60);

    LineChartBarData ligne(List<FlSpot> spots, Color couleur, {BarAreaData? dessous, List<int>? tirets, double epaisseur = 0}) =>
        LineChartBarData(
          spots: spots,
          isCurved: false,
          color: couleur,
          barWidth: epaisseur,
          dotData: const FlDotData(show: false),
          belowBarData: dessous ?? BarAreaData(show: false),
          dashArray: tirets,
        );

    final vivants = [for (final j in jours) FlSpot(j.age.toDouble(), j.vivants.toDouble())];
    final avecVendus = [for (final j in jours) FlSpot(j.age.toDouble(), (j.vivants + j.vendus).toDouble())];
    final total = [for (final j in jours) FlSpot(j.age.toDouble(), initial)];

    // 0 = vivants, 1 = vivants + vendus, 2 = effectif initial.
    final barres = [
      ligne(vivants, couleurVivants, epaisseur: 2, dessous: BarAreaData(show: true, color: couleurVivants.withValues(alpha: 0.45))),
      ligne(avecVendus, couleurVendus),
      ligne(total, Colors.white70, epaisseur: 1.5, tirets: [6, 4]),
    ];

    return LineChart(
      LineChartData(
        minX: premier,
        maxX: dernier <= premier ? premier + 1 : dernier,
        minY: 0,
        maxY: initial <= 0 ? 1 : initial * 1.05,
        lineBarsData: barres,
        betweenBarsData: [
          if (aVendus) BetweenBarsData(fromIndex: 0, toIndex: 1, color: couleurVendus.withValues(alpha: 0.45)),
          BetweenBarsData(fromIndex: 1, toIndex: 2, color: couleurMorts.withValues(alpha: 0.45)),
        ],
        gridData: const FlGridData(show: true),
        borderData: FlBorderData(show: true),
        lineTouchData: LineTouchData(
          handleBuiltInTouches: true,
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (spots) => [
              for (final s in spots)
                s.barIndex == 0
                    ? LineTooltipItem(
                        detailJourEffectif(jours.firstWhere((j) => j.age == s.x.round(), orElse: () => jours.last)),
                        const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      )
                    : null,
            ],
          ),
        ),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            axisNameWidget: const Text('sujets', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (v, meta) =>
                  v == meta.min || v > initial ? const SizedBox.shrink() : Text(v.toStringAsFixed(0), style: const TextStyle(fontSize: 9)),
            ),
          ),
          bottomTitles: AxisTitles(
            axisNameWidget: const Text('Jours', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: xStep,
              getTitlesWidget: (v, meta) => v < premier || v > dernier + 0.5
                  ? const SizedBox.shrink()
                  : Padding(padding: const EdgeInsets.only(top: 2), child: Text(v.toStringAsFixed(0), style: const TextStyle(fontSize: 9))),
            ),
          ),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
      ),
    );
  }
}
