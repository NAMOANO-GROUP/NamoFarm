import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namofarm/screens/rh_screen.dart';

class _Api implements RhApi {
  final List<EmployeRh> liste = [];
  final List<Map<String, dynamic>> salaires = [];
  String? erreur;

  @override
  Future<List<EmployeRh>> employes() async {
    if (erreur != null) throw Exception(erreur);
    return liste;
  }

  @override
  Future<void> enregistrerEmploye(Map<String, dynamic> data, {String? id}) async {
    if (erreur != null) throw Exception(erreur);
    final e = EmployeRh(
      id: id ?? 'e1', nom: data['nom'], prenom: data['prenom'], poste: data['poste'],
      telephone: data['telephone'], dateEmbauche: data['date_embauche'], revision: 1,
      salaireBase: data['salaire_base'],
    );
    if (id == null) { liste.add(e); } else { liste[liste.indexWhere((item) => item.id == id)] = e; }
  }

  @override
  Future<List<PaieRh>> paies(String id) async => salaires.map(PaieRh.fromJson).toList();

  @override
  Future<void> creerPaie(String id, Map<String, dynamic> data) async {
    salaires.add({'id': 'p1', 'revision': 1, 'statut': 'brouillon', 'net': 90000, 'taux_confirmes': true, ...data});
  }

  Map<String, dynamic>? correction, evenement;
  @override
  Future<void> modifierPaie(String id, String paieId, Map<String, dynamic> data) async {
    correction = data;
    salaires.single['statut'] = data['valider'] == true ? 'validee' : 'brouillon';
  }
  @override
  Future<void> preparerPaies() async {}
  @override
  Future<Map<String, dynamic>> parametres() async => {
    'verifie': false,
    'valeurs': {
      'cnss_salarie': 5.5, 'cnss_employeur': 16, 'cnss_plafond': 800000, 'cnss_deductible_max': 8,
      'abattement_cadre': 20, 'abattement_non_cadre': 25, 'reductions_charges': [8, 10, 12, 14],
      'tranches': [{'jusqua': 30000, 'taux': 0}, {'jusqua': null, 'taux': 25}], 'jours_feries': ['2027-01-01'],
    },
  };
  Map<String, dynamic>? reglages;
  @override
  Future<void> enregistrerParametres(Map<String, dynamic> data) async => reglages = data;
  @override
  Future<Map<String, dynamic>> conges(String id) async => {'conges': 4.5, 'report': 0, 'rtt': 1, 'evenements': []};
  @override
  Future<void> ajouterEvenement(String id, Map<String, dynamic> data) async => evenement = data;
  @override
  Future<void> annulerEvenement(String id, String evenementId) async {}
}

void main() {
  testWidgets('Les paramètres affichés sont renvoyés avec la confirmation des taux', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    await tester.pumpWidget(MaterialApp(home: RhScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Paramètres de paie'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ces taux ont été vérifiés'));
    await tester.tap(find.text('Ces taux ont été vérifiés'));
    await tester.ensureVisible(find.text('Enregistrer les paramètres'));
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    expect(api.reglages!['verifie'], isTrue);
    expect(api.reglages!['valeurs'], (await api.parametres())['valeurs']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Création de salarié, paie validée et saisie de congé', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    await tester.pumpWidget(MaterialApp(home: RhScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Aucun salarié enregistré.'), findsOneWidget);
    await tester.tap(find.byTooltip('Ajouter un salarié'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Prénom *'), 'Awa');
    await tester.enterText(find.widgetWithText(TextFormField, 'Nom *'), 'Test');
    await tester.enterText(find.widgetWithText(TextFormField, 'Date d’embauche (AAAA-MM-JJ) *'), '2026-02-30');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(find.text('Date invalide'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Date d’embauche (AAAA-MM-JJ) *'), '2026-02-28');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(find.text('Awa Test'), findsOneWidget);
    await tester.tap(find.text('Awa Test'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ajouter une paie'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Salaire de base (FCFA)'), '100000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Primes (FCFA)'), '5000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Retenues (FCFA)'), '2000');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(api.salaires.single['salaire_base'], 100000);
    expect(api.salaires.single['primes'], 5000);
    expect(api.salaires.single['retenues'], 2000);
    await tester.ensureVisible(find.text('Valider'));
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmer'));
    await tester.pumpAndSettle();
    expect(api.correction!['valider'], isTrue);
    expect(api.correction!['net_attendu'], 90000);
    expect(find.textContaining('Validée'), findsOneWidget);
    expect(find.text('Corriger'), findsNothing);

    await tester.tap(find.text('Congés et RTT'));
    await tester.pumpAndSettle();
    expect(find.text('Congés disponibles'), findsOneWidget);
    expect(find.text('4,5 j'), findsOneWidget);
    await tester.tap(find.byTooltip('Ajouter une saisie'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Date (AAAA-MM-JJ) *'), '2026-12-28');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(api.evenement, {'type': 'conge', 'date_debut': '2026-12-28', 'date_fin': '2026-12-28'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Une erreur de chargement est visible et réessayable', (tester) async {
    final api = _Api()..erreur = 'Serveur indisponible';
    await tester.pumpWidget(MaterialApp(home: RhScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Serveur indisponible'), findsOneWidget);
    api.erreur = null;
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun salarié enregistré.'), findsOneWidget);
  });
}
