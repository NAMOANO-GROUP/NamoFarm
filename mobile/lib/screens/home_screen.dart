import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'tableau_de_bord_screen.dart';
import 'bandes_screen.dart';
import 'reproduction_screen.dart';
import 'sante_screen.dart';
import 'cheptel_screen.dart';
import 'alertes_screen.dart';
import 'achats_screen.dart';
import 'crm_screen.dart';
import 'finance_screen.dart';
import 'planification_screen.dart';
import 'profile_screen.dart';
import 'config_screen.dart';
import 'help_screen.dart';
import 'rh_screen.dart';
import 'comptabilite_screen.dart';
import '../config.dart';
import '../models/alerte.dart';
import '../utils/crm_labels.dart';
import '../widgets/recurrence_picker.dart' show kMoisFr;
import '../providers/alertes_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/nav_hub_provider.dart';
import '../providers/nav_order_provider.dart';

class _ModuleItem {
  /// Identifiant stable (ordre personnalisé enregistré sur l'appareil).
  final String id;
  final Widget page;
  final NavigationDestination desktopDestination;
  final NavigationDestination mobileDestination;
  final String permission;
  final List<String> anyPermissions;
  final bool adminOnly;
  final bool alwaysVisible;
  final List<String> roles;

  const _ModuleItem({
    required this.id,
    required this.page,
    required this.desktopDestination,
    required this.mobileDestination,
    required this.permission,
    this.anyPermissions = const [],
    this.adminOnly = false,
    this.alwaysVisible = false,
    this.roles = const [],
  });
}

class _ErpDomain {
  final String title;
  final IconData icon;
  final Color color;
  final List<String> moduleIds;

  const _ErpDomain({
    required this.title,
    required this.icon,
    required this.color,
    required this.moduleIds,
  });
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _currentId;

  NavHubProvider? _navHub;

  @override
  void initState() {
    super.initState();
    // À l'entrée dans l'app (après connexion) on affiche la page hub.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<NavHubProvider>().reset();
      final auth = context.read<AuthProvider>();
      if (auth.isAdmin || auth.hasPermission('alertes:view')) {
        final alertes = context.read<AlertesProvider?>();
        alertes?.chargerAlertes(period: 'all');
        alertes?.chargerAlertesAutomatiques();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hub = context.read<NavHubProvider>();
    if (!identical(hub, _navHub)) {
      _navHub?.removeListener(_surDemandeModule);
      _navHub = hub..addListener(_surDemandeModule);
    }
  }

  @override
  void dispose() {
    _navHub?.removeListener(_surDemandeModule);
    super.dispose();
  }

  /// Ouverture d'un module demandée depuis une page (ex. Tableau de bord).
  void _surDemandeModule() {
    final id = _navHub?.prendreModuleDemande();
    if (id == null || !mounted) return;
    if (_navHub?.peutOuvrir(id) ?? true) {
      setState(() => _currentId = id);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vous n’avez pas accès à ce module.')));
    }
  }

  final List<_ModuleItem> _modules = const [
    _ModuleItem(
      id: 'profil',
      page: ProfileScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.account_circle_outlined), selectedIcon: Icon(Icons.account_circle), label: 'Profil'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.account_circle_outlined), selectedIcon: Icon(Icons.account_circle), label: 'Profil'),
      permission: 'dashboard:view',
    ),
    _ModuleItem(
      id: 'dashboard',
      page: TableauDeBordScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Tableau de bord'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Tableau de bord'),
      permission: 'dashboard:view',
    ),
    _ModuleItem(
      id: 'bandes',
      page: BandesScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.egg_outlined), selectedIcon: Icon(Icons.egg), label: 'Bandes'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.egg_outlined), selectedIcon: Icon(Icons.egg), label: 'Bandes'),
      permission: 'bandes:view',
    ),
    _ModuleItem(
      id: 'reproduction',
      page: ReproductionScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.egg_alt_outlined), selectedIcon: Icon(Icons.egg_alt), label: 'Couvoir'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.egg_alt_outlined), selectedIcon: Icon(Icons.egg_alt), label: 'Couvoir'),
      permission: 'reproduction:view',
    ),
    _ModuleItem(
      id: 'sante',
      page: SanteScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.vaccines_outlined), selectedIcon: Icon(Icons.vaccines), label: 'Prophylaxie'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.vaccines_outlined), selectedIcon: Icon(Icons.vaccines), label: 'Prophylaxie'),
      permission: 'sante:view',
    ),
    _ModuleItem(
      id: 'cheptel',
      page: CheptelScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.pets_outlined), selectedIcon: Icon(Icons.pets), label: 'Cheptel'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.pets_outlined), selectedIcon: Icon(Icons.pets), label: 'Cheptel'),
      permission: 'cheptel:view',
    ),
    _ModuleItem(
      id: 'achats',
      page: AchatsScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.shopping_basket_outlined), selectedIcon: Icon(Icons.shopping_basket), label: 'Achats'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.shopping_basket_outlined), selectedIcon: Icon(Icons.shopping_basket), label: 'Achats'),
      // Visible dès que l'une des feuilles (stocks, fournisseurs) est autorisée.
      permission: 'stocks:view',
      anyPermissions: AchatsScreen.permissions,
    ),
    _ModuleItem(
      id: 'todo',
      page: AlertesScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.notifications_outlined), selectedIcon: Icon(Icons.notifications), label: 'Todo list'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.notifications_outlined), selectedIcon: Icon(Icons.notifications), label: 'Todo'),
      permission: 'alertes:view',
    ),
    _ModuleItem(
      id: 'crm',
      page: CrmScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.people_outlined), selectedIcon: Icon(Icons.people), label: 'CRM'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.people_outlined), selectedIcon: Icon(Icons.people), label: 'CRM'),
      permission: 'crm:view',
    ),
    _ModuleItem(
      id: 'finance',
      page: FinanceScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet), label: 'Finance'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet), label: 'Finance'),
      permission: 'finance:view',
    ),
    _ModuleItem(
      id: 'comptabilite',
      page: ComptabiliteScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: 'Comptabilité'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: 'Comptabilité'),
      permission: 'finance:view',
    ),
    _ModuleItem(
      id: 'planification',
      page: PlanificationScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.event_note_outlined), selectedIcon: Icon(Icons.event_note), label: 'Planification'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.event_note_outlined), selectedIcon: Icon(Icons.event_note), label: 'Planification'),
      permission: 'dashboard:view',
    ),
    _ModuleItem(
      id: 'rh',
      page: RhScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: 'Personnel et paie'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: 'Personnel et paie'),
      permission: 'rh:view',
      roles: ['admin', 'gestionnaire_ferme'],
    ),
    _ModuleItem(
      id: 'config',
      page: ConfigScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Config'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Config'),
      permission: 'config:view',
      adminOnly: true,
    ),
    _ModuleItem(
      id: 'aide',
      page: HelpScreen(),
      desktopDestination: NavigationDestination(icon: Icon(Icons.help_outline), selectedIcon: Icon(Icons.help), label: 'Aide'),
      mobileDestination: NavigationDestination(icon: Icon(Icons.help_outline), selectedIcon: Icon(Icons.help), label: 'Aide'),
      permission: 'dashboard:view',
      alwaysVisible: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final navHub = context.watch<NavHubProvider>();
    final navOrder = context.watch<NavOrderProvider>();
    final isWide = MediaQuery.of(context).size.width >= 1000;
    final accessibleModules = navOrder.sort<_ModuleItem>(
      _modules.where((m) {
        if (m.alwaysVisible) return true;
        if (m.roles.isNotEmpty) return m.roles.contains(auth.user?['role']) || (auth.isAdmin && m.roles.contains('admin'));
        if (m.adminOnly && !auth.isAdmin) return false;
        if (m.anyPermissions.isNotEmpty) return m.anyPermissions.any(auth.hasPermission);
        return auth.hasPermission(m.permission);
      }).toList(),
      (m) => m.id,
    );

    navHub.modulesAccessibles = {for (final m in accessibleModules) m.id};

    if (accessibleModules.isEmpty) {
      return const Scaffold(body: Center(child: Text('Aucun module autorisé')));
    }

    // Page d'accueil hub : grille de modules affichée après connexion.
    if (navHub.showHub) {
      return _buildHub(context, auth, accessibleModules);
    }

    var currentIndex = accessibleModules.indexWhere((m) => m.id == _currentId);
    if (currentIndex < 0) currentIndex = 0;
    final current = accessibleModules[currentIndex];

    return Scaffold(
      body: isWide
          ? Row(
              children: [
                _buildRail(accessibleModules, current),
                const VerticalDivider(width: 1),
                Expanded(child: KeyedSubtree(key: ValueKey(current.id), child: current.page)),
              ],
            )
          : KeyedSubtree(key: ValueKey(current.id), child: current.page),
      bottomNavigationBar: isWide ? null : _buildBottomNav(accessibleModules, current),
    );
  }

  static const _domains = [
    _ErpDomain(
      title: 'Production',
      icon: Icons.agriculture_outlined,
      color: Color(0xFF1684B9),
      moduleIds: ['bandes', 'cheptel', 'reproduction', 'sante'],
    ),
    _ErpDomain(
      title: 'Comptabilité Finance',
      icon: Icons.account_balance_outlined,
      color: Color(0xFF008577),
      moduleIds: ['finance', 'comptabilite'],
    ),
    _ErpDomain(
      title: 'Logistique Gestion des stocks',
      icon: Icons.local_shipping_outlined,
      color: Color(0xFFC85A21),
      moduleIds: ['achats'],
    ),
    _ErpDomain(
      title: 'Ventes CRM',
      icon: Icons.handshake_outlined,
      color: Color(0xFF1764A8),
      moduleIds: ['crm'],
    ),
    _ErpDomain(
      title: 'Ressources Humaines',
      icon: Icons.groups_outlined,
      color: Color(0xFF86539B),
      moduleIds: ['rh'],
    ),
    _ErpDomain(
      title: 'Management',
      icon: Icons.view_kanban_outlined,
      color: Color(0xFFC63B4B),
      moduleIds: ['planification', 'todo'],
    ),
  ];

  static const _general = _ErpDomain(
    title: 'Général',
    icon: Icons.tune,
    color: Color(0xFF546E7A),
    moduleIds: ['dashboard', 'profil', 'config', 'aide'],
  );

  static const _jours = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];

  void _ouvrirModule(String id) {
    setState(() => _currentId = id);
    context.read<NavHubProvider>().goModule();
  }

  Widget _buildHub(BuildContext context, AuthProvider auth, List<_ModuleItem> modules) {
    final prenom = (auth.user?['prenom'] ?? '').toString().trim();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final byId = {for (final module in modules) module.id: module};
    final alertes = context.watch<AlertesProvider?>();
    final todo = byId.containsKey('todo') && alertes != null
        ? [...alertes.alertes, ...alertes.alertesAutomatiques].where((a) {
            final b = dueBucketFor(a.dateEcheance);
            return b == DueBucket.enRetard || b == DueBucket.aujourdhui;
          }).toList()
        : const <Alerte>[];
    final now = DateTime.now();
    final date = '${_jours[now.weekday - 1]} ${now.day} ${kMoisFr[now.month - 1].toLowerCase()}';

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1000 ? 3 : (constraints.maxWidth >= 650 ? 2 : 1);
            final cardWidth = (constraints.maxWidth - 24 - (columns - 1) * 12) / columns;
            return ListView(
              key: const ValueKey('erp-hub'),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                Row(
                  children: [
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            prenom.isNotEmpty ? 'Bonjour, $prenom' : 'Bonjour',
                            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text('${auth.appName} · $date', style: TextStyle(color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Réorganiser les favoris',
                      icon: const Icon(Icons.swap_vert),
                      onPressed: () => _showReorganiser(context, modules),
                    ),
                  ],
                ),
                if (todo.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _bandeauJour(todo),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final domain in [..._domains, _general])
                      if (domain.moduleIds.any(byId.containsKey))
                        SizedBox(
                          width: cardWidth,
                          child: _domainCard(context, domain, [
                            for (final module in modules)
                              if (domain.moduleIds.contains(module.id)) module,
                          ], badges: {'todo': todo.length}),
                        ),
                  ],
                ),
                const SizedBox(height: 16),
                Center(
                  child: Text('v$kAppVersion', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Résumé du jour, calculé à partir des tâches en retard ou dues aujourd'hui.
  Widget _bandeauJour(List<Alerte> todo) {
    final chiffres = [
      (todo.where((a) => dueBucketFor(a.dateEcheance) == DueBucket.aujourdhui).length, "Tâches aujourd'hui"),
      (todo.where((a) => dueBucketFor(a.dateEcheance) == DueBucket.enRetard).length, 'En retard'),
      (todo.where((a) => a.source == 'sanitaire').length, 'Alertes santé'),
    ];
    return Material(
      key: const ValueKey('hub-aujourdhui'),
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(18),
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF0B5D3B), Color(0xFF2E7D32)]),
        ),
        child: InkWell(
          onTap: () => _ouvrirModule('todo'),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (valeur, libelle) in chiffres)
                  Expanded(
                    child: Column(
                      children: [
                        Text('$valeur',
                            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                        Text(libelle,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _moduleTile(BuildContext context, _ModuleItem module, Color color, int badge) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      key: ValueKey('hub-module-${module.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => _ouvrirModule(module.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(
          children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: isDark ? 0.24 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: IconTheme(
                  data: IconThemeData(size: 26, color: isDark ? _lighten(color) : color),
                  child: module.mobileDestination.icon,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              module.mobileDestination.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _domainCard(BuildContext context, _ErpDomain domain, List<_ModuleItem> modules,
      {Map<String, int> badges = const {}}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('erp-domain-${domain.title}'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            domain.title.toUpperCase(),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              children: [
                for (final module in modules)
                  SizedBox(
                    width: constraints.maxWidth / 4,
                    child: _moduleTile(context, module, domain.color, badges[module.id] ?? 0),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Éclaircit une couleur pour un meilleur contraste sur fond sombre.
  Color _lighten(Color c, [double amount = 0.25]) {
    final hsl = HSLColor.fromColor(c);
    return hsl.withLightness((hsl.lightness + amount).clamp(0.0, 1.0)).toColor();
  }

  /// Barre latérale (grand écran) : comme la barre du bas, les favoris + « Menu ».
  Widget _buildRail(List<_ModuleItem> modules, _ModuleItem current) {
    final favoris = modules.take(kNavFavoris).toList();
    final selected = favoris.indexWhere((m) => m.id == current.id);
    return NavigationRail(
      selectedIndex: selected < 0 ? favoris.length : selected,
      labelType: NavigationRailLabelType.all,
      onDestinationSelected: (i) {
        if (i == favoris.length) {
          context.read<NavHubProvider>().goHub();
        } else {
          setState(() => _currentId = favoris[i].id);
        }
      },
      destinations: [
        for (final m in favoris)
          NavigationRailDestination(
            icon: m.desktopDestination.icon,
            selectedIcon: m.desktopDestination.selectedIcon,
            label: Text(m.desktopDestination.label),
          ),
        const NavigationRailDestination(icon: Icon(Icons.apps_outlined), selectedIcon: Icon(Icons.apps), label: Text('Menu')),
      ],
    );
  }

  /// Barre du bas (téléphone) : les [kNavFavoris] premiers modules + « Menu » qui ouvre la grille.
  Widget _buildBottomNav(List<_ModuleItem> modules, _ModuleItem current) {
    final favoris = modules.take(kNavFavoris).toList();
    final selected = favoris.indexWhere((m) => m.id == current.id);
    return NavigationBar(
      height: 66,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      selectedIndex: selected < 0 ? favoris.length : selected,
      onDestinationSelected: (i) {
        if (i == favoris.length) {
          context.read<NavHubProvider>().goHub();
        } else {
          setState(() => _currentId = favoris[i].id);
        }
      },
      destinations: [
        ...favoris.map((m) => m.mobileDestination),
        const NavigationDestination(icon: Icon(Icons.apps_outlined), selectedIcon: Icon(Icons.apps), label: 'Menu'),
      ],
    );
  }

  /// Feuille de réorganisation des favoris et de l'ordre dans chaque domaine.
  void _showReorganiser(BuildContext context, List<_ModuleItem> modules) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReorganiserSheet(
        items: [for (final m in modules) (id: m.id, destination: m.mobileDestination)],
      ),
    );
  }
}

typedef _ModuleEntry = ({String id, NavigationDestination destination});

class _ReorganiserSheet extends StatefulWidget {
  final List<_ModuleEntry> items;
  const _ReorganiserSheet({required this.items});

  @override
  State<_ReorganiserSheet> createState() => _ReorganiserSheetState();
}

class _ReorganiserSheetState extends State<_ReorganiserSheet> {
  late final List<_ModuleEntry> _items = [...widget.items];

  void _save() => context.read<NavOrderProvider>().setOrder(_items.map((e) => e.id).toList());

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Réorganiser les favoris', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  TextButton(
                    onPressed: () async {
                      await context.read<NavOrderProvider>().reset();
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: const Text('Par défaut'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Maintenez et glissez pour changer l’ordre. Les $kNavFavoris premiers modules apparaissent dans les accès rapides et la barre de navigation.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _items.length,
                onReorder: (oldIndex, newIndex) {
                  setState(() {
                    if (newIndex > oldIndex) newIndex -= 1;
                    _items.insert(newIndex, _items.removeAt(oldIndex));
                  });
                  _save();
                },
                itemBuilder: (context, i) {
                  final e = _items[i];
                  final favori = i < kNavFavoris;
                  return Card(
                    key: ValueKey(e.id),
                    elevation: 0,
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    color: favori ? scheme.primaryContainer.withValues(alpha: 0.45) : null,
                    child: ListTile(
                      leading: IconTheme(
                        data: IconThemeData(color: favori ? scheme.primary : scheme.onSurfaceVariant),
                        child: e.destination.icon,
                      ),
                      title: Text(e.destination.label),
                      subtitle: favori ? const Text('Barre de navigation', style: TextStyle(fontSize: 12)) : null,
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: const Icon(Icons.drag_handle),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Terminé')),
            ),
          ],
        ),
      ),
    );
  }
}
