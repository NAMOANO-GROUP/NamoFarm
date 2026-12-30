import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namofarm/screens/compta/compta_common.dart';
import 'package:namofarm/screens/compta/ecritures_tab.dart';
import 'package:namofarm/screens/compta/etats_tab.dart';
import 'package:namofarm/screens/compta/factures_tabs.dart';
import 'package:namofarm/utils/finance.dart';

class _FauxApi implements ComptaApi {
  final envois = <(String, Map<String, dynamic>)>[];

  @override
  Future<dynamic> lire(String chemin, [Map<String, String>? query]) async => chemin == '/plan'
      ? {
          'comptes': [
            {'numero': '571', 'libelle': 'Caisse'},
            {'numero': '702', 'libelle': 'Ventes de produits finis'},
          ],
          'journaux': {'CA': 'Caisse', 'OD': 'Opérations diverses'},
        }
      : [
          for (final (id, date) in [('recente', '2026-03-02'), ('ancienne', '2026-03-01')])
            {
              'id': id,
              'revision': 1,
              'statut': 'brouillon',
              'journal': 'CA',
              'date_ecriture': date,
              'libelle': 'Vente $id',
              'lignes': [
                {'compte': '571', 'libelle': 'Caisse', 'debit': 5000, 'credit': 0},
                {'compte': '702', 'libelle': 'Ventes de produits finis', 'debit': 0, 'credit': 5000},
              ],
            },
        ];

  @override
  Future<dynamic> envoyer(String chemin, Map<String, dynamic> data, {bool modifier = false}) async {
    envois.add((chemin, data));
    return {};
  }

  @override
  Future<List<int>> pdf(String factureId) async => const [];
}

class _ApiRemplie extends _FauxApi {
  static const _long = 'Coopérative des éleveurs de la région des Hauts-Bassins';
  static const _gros = 987654321;
  static const _poste = {'compte': '605', 'libelle': 'Autres achats et fournitures non stockables', 'montant': _gros};

  @override
  Future<dynamic> lire(String chemin, [Map<String, String>? query]) async => switch (chemin) {
        '/factures' => [
            {'id': 'f', 'numero': 'FAC-2026-00001', 'contenu': {'client': {'nom': _long}}, 'date_facture': '2026-03-01', 'total_ttc': _gros, 'statut': 'emise'},
          ],
        '/suivi' => {
            'a_facturer': [{'commande_id': 'c', 'client': _long, 'montant': _gros, 'date': '2026-03-01'}],
            'creances': [{'numero': 'FAC-2026-00001', 'client': _long, 'montant': _gros, 'date_echeance': '2026-03-01', 'en_retard': true, 'alerte': 'La commande a été modifiée depuis la facture.'}],
            'dettes': [{'id': 'd', 'fournisseur': _long, 'libelle': 'Aliment', 'montant': _gros, 'regle': 0, 'reste': _gros, 'date_echeance': '2026-03-01', 'en_retard': true}],
          },
        _ => {
            'brouillons': 3,
            'sig': [{'code': 'ebe', 'libelle': 'Excédent brut d’exploitation (EBE)', 'montant': -_gros}],
            'compte_resultat': {'produits': [_poste], 'charges': [_poste], 'total_produits': _gros, 'total_charges': _gros, 'resultat': -_gros},
            'bilan': {'actif': [_poste], 'passif': [_poste], 'total_actif': _gros, 'total_passif': _gros},
            'balance': {'comptes': [{..._poste, 'debit': _gros, 'credit': _gros}], 'total_debit': _gros, 'total_credit': _gros},
          },
      };
}

Future<_FauxApi> _ouvrir(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _FauxApi();
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: EcrituresTab(api: api))));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('la validation demande confirmation et suit l’ordre chronologique', (tester) async {
    final api = await _ouvrir(tester);

    await tester.tap(find.byTooltip('Tout valider'));
    await tester.pumpAndSettle();
    expect(api.envois, isEmpty);

    await tester.tap(find.text('Confirmer'));
    await tester.pumpAndSettle();
    final (chemin, data) = api.envois.single;
    expect(chemin, '/ecritures/valider');
    expect((data['ecritures'] as List).map((e) => e['id']), ['ancienne', 'recente']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('une écriture déséquilibrée ne peut pas être enregistrée', (tester) async {
    final api = await _ouvrir(tester);
    await tester.tap(find.byTooltip('Nouvelle écriture'));
    await tester.pumpAndSettle();
    final enregistrer = find.widgetWithText(FilledButton, 'Enregistrer');
    expect(tester.widget<FilledButton>(enregistrer).onPressed, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'Débit').first, '1 000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Crédit').last, '900');
    await tester.pump();
    expect(tester.widget<FilledButton>(enregistrer).onPressed, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'Crédit').last, '1000');
    await tester.pump();
    await tester.tap(enregistrer);
    await tester.pumpAndSettle();
    expect((api.envois.single.$2['lignes'] as List).map((l) => (l['debit'], l['credit'])), [(1000.0, 0.0), (0.0, 1000.0)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('factures, créances et états tiennent sur un téléphone', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _ApiRemplie();
    for (final onglet in [
      FacturesTab(api: api, ecriture: true, admin: true),
      SuiviTab(api: api, ecriture: true, admin: true),
      EtatsTab(api: api),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: onglet)));
      await tester.pumpAndSettle();
      // Les listes sont paresseuses : faire défiler pour mettre chaque carte en page.
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -500));
        await tester.pump();
      }
      expect(tester.takeException(), isNull, reason: '${onglet.runtimeType}');
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('un règlement fournisseur n’est pas modifiable depuis la trésorerie', () {
    final m = Mouvement.fromJson({'nature': 'sortie', 'source': 'reglement_dette', 'referenceType': 'Dette'});
    expect(m.lieAOperation, isTrue);
  });
}
