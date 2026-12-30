import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namofarm/providers/auth_provider.dart';
import 'package:namofarm/providers/nav_hub_provider.dart';
import 'package:namofarm/providers/nav_order_provider.dart';
import 'package:namofarm/screens/help_screen.dart';
import 'package:namofarm/screens/home_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Admin extends AuthProvider {
  @override
  bool get isAdmin => true;
}

class _ProductionOnly extends AuthProvider {
  @override
  bool hasPermission(String permission) => permission == 'bandes:view';
}

class _Role extends AuthProvider {
  final String role;
  _Role(this.role);
  @override
  Map<String, dynamic> get user => {'role': role};
  @override
  List<dynamic> get permissions => ['rh.read'];
}

Future<NavOrderProvider> _pumpHome(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Size size = const Size(390, 844),
  AuthProvider? auth,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final order = NavOrderProvider();
  await order.load();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>(create: (_) => auth ?? _Admin()),
      ChangeNotifierProvider(create: (_) => NavHubProvider()),
      ChangeNotifierProvider<NavOrderProvider>.value(value: order),
    ],
    child: MaterialApp(
      theme: ThemeData(brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const HomeScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  return order;
}

Future<void> _ouvrirAide(WidgetTester tester) async {
  final aide = find.byKey(const ValueKey('hub-module-aide'));
  await tester.scrollUntilVisible(aide, 200);
  await tester.ensureVisible(aide);
  await tester.pumpAndSettle();
  await tester.tap(aide);
}

void main() {
  group('applyModuleOrder', () {
    test('respecte l’ordre enregistré puis ajoute les nouveaux modules', () {
      expect(applyModuleOrder(['a', 'b', 'c', 'd'], ['c', 'a']), ['c', 'a', 'b', 'd']);
    });

    test('ignore les modules disparus et les doublons', () {
      expect(applyModuleOrder(['a', 'b'], ['x', 'b', 'b', 'a']), ['b', 'a']);
      expect(applyModuleOrder(['a', 'b'], const []), ['a', 'b']);
    });
  });

  test('NavOrderProvider mémorise l’ordre et garde le rang des modules masqués', () async {
    SharedPreferences.setMockInitialValues({'nav.moduleOrder': ['a', 'z', 'b']});
    final p = NavOrderProvider();
    await p.load();
    expect(p.sort<String>(['a', 'b', 'c'], (s) => s), ['a', 'b', 'c']);

    await p.setOrder(['c', 'b', 'a']);
    expect(p.order, ['c', 'b', 'a', 'z']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('nav.moduleOrder'), ['c', 'b', 'a', 'z']);

    await p.reset();
    expect(prefs.getStringList('nav.moduleOrder'), isNull);
  });

  testWidgets('Accueil ERP : favoris enregistrés et domaines métiers', (tester) async {
    await _pumpHome(tester, prefs: {'nav.moduleOrder': ['aide', 'crm']});

    expect(find.byKey(const ValueKey('erp-domain-Production')), findsOneWidget);
    expect(find.byKey(const ValueKey('erp-domain-Comptabilité Finance')), findsOneWidget);
    expect(find.byKey(const ValueKey('erp-domain-Logistique Gestion des stocks')), findsOneWidget);
    expect(find.byKey(const ValueKey('erp-domain-Ventes CRM')), findsOneWidget);
    expect(find.byKey(const ValueKey('erp-domain-Ressources Humaines')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('erp-domain-Management')), 200);
    expect(find.byKey(const ValueKey('erp-domain-Management')), findsOneWidget);
    // ListView paresseuse : le dernier bloc apparaît en faisant défiler.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('erp-domain-Général')), 300);
    expect(find.text('Personnel et paie'), findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('erp-hub')), const Offset(0, 2000));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Réorganiser les favoris'));
    await tester.pumpAndSettle();
    expect(find.text('Réorganiser les favoris'), findsWidgets);
    expect(find.text('Barre de navigation'), findsNWidgets(kNavFavoris));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Les domaines et modules respectent les permissions', (tester) async {
    await _pumpHome(tester, auth: _ProductionOnly());
    expect(find.byKey(const ValueKey('erp-domain-Production')), findsOneWidget);
    expect(find.byKey(const ValueKey('erp-domain-Comptabilité Finance')), findsNothing);
    expect(find.byKey(const ValueKey('erp-domain-Ventes CRM')), findsNothing);
    expect(find.byKey(const ValueKey('hub-module-bandes')), findsWidgets);
    expect(find.byKey(const ValueKey('hub-module-reproduction')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('La permission RH ne suffit pas pour un commercial', (tester) async {
    await _pumpHome(tester, auth: _Role('commercial'));
    expect(find.byKey(const ValueKey('erp-domain-Ressources Humaines')), findsNothing);
  });

  testWidgets('Le gestionnaire a accès au personnel et à la paie', (tester) async {
    await _pumpHome(tester, auth: _Role('gestionnaire_ferme'));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('hub-module-rh')), 200);
    expect(find.byKey(const ValueKey('erp-domain-Ressources Humaines')), findsOneWidget);
  });

  testWidgets('Accueil lisible en mode sombre sur petit écran avec texte agrandi', (tester) async {
    await _pumpHome(tester, size: const Size(320, 700), textScale: 1.3, brightness: Brightness.dark);
    await tester.drag(find.byKey(const ValueKey('erp-hub')), const Offset(0, -1800));
    await tester.pumpAndSettle();
    expect(find.text('Personnel et paie'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Barre du bas : 4 favoris + Menu qui ramène à la grille', (tester) async {
    await _pumpHome(tester, prefs: {'nav.moduleOrder': ['aide', 'crm', 'bandes', 'finance']});

    await _ouvrirAide(tester);
    await tester.pumpAndSettle();
    expect(find.byType(HelpScreen), findsOneWidget);

    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.destinations, hasLength(kNavFavoris + 1));
    expect(bar.selectedIndex, 0);
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Menu')), findsOneWidget);
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Roadmap')), findsNothing);

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('erp-hub')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Grand écran : barre latérale avec 4 favoris + Menu', (tester) async {
    await _pumpHome(
      tester,
      prefs: {'nav.moduleOrder': ['aide', 'crm', 'bandes', 'finance']},
      size: const Size(1400, 900),
    );

    await _ouvrirAide(tester);
    await tester.pumpAndSettle();
    expect(find.byType(HelpScreen), findsOneWidget);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.destinations, hasLength(kNavFavoris + 1));
    expect(rail.selectedIndex, 0);
    expect(find.descendant(of: find.byType(NavigationRail), matching: find.text('Roadmap')), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('erp-hub')), findsOneWidget);
  });

  testWidgets('Libellé « Tableau de bord » dans la barre du bas sans débordement', (tester) async {
    await _pumpHome(tester, prefs: {'nav.moduleOrder': ['dashboard', 'aide', 'crm', 'finance']});
    await _ouvrirAide(tester);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Tableau de bord')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
