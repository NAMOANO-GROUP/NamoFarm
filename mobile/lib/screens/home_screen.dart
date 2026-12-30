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
import '../config.dart';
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
  final String description;
  final IconData icon;
  final Color color;
  final List<String> moduleIds;

  const _ErpDomain({
    required this.title,
    required this.description,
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
      if (mounted) context.read<NavHubProvider>().reset();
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
      description: 'Élevage, reproduction et suivi sanitaire',
      icon: Icons.agriculture_outlined,
      color: Color(0xFF1684B9),
      moduleIds: ['bandes', 'cheptel', 'reproduction', 'sante'],
    ),
    _ErpDomain(
      title: 'Finance et comptabilité',
      description: 'Trésorerie et suivi financier',
      icon: Icons.account_balance_outlined,
      color: Color(0xFF008577),
      moduleIds: ['finance'],
    ),
    _ErpDomain(
      title: 'Achats et gestion des stocks',
      description: 'Approvisionnement, fournisseurs et stocks',
      icon: Icons.inventory_2_outlined,
      color: Color(0xFFC85A21),
      moduleIds: ['achats'],
    ),
    _ErpDomain(
      title: 'Ventes et relation client',
      description: 'Clients, commandes et suivi commercial',
      icon: Icons.handshake_outlined,
      color: Color(0xFF1764A8),
      moduleIds: ['crm'],
    ),
    _ErpDomain(
      title: 'Gestion de projet',
      description: 'Planification, tâches et échéances',
      icon: Icons.view_kanban_outlined,
      color: Color(0xFFC63B4B),
      moduleIds: ['planification', 'todo'],
    ),
    _ErpDomain(
      title: 'Ressources humaines',
      description: 'Gestion du personnel',
      icon: Icons.groups_outlined,
      color: Color(0xFF86539B),
      moduleIds: ['rh'],
    ),
  ];

  Widget _buildHub(BuildContext context, AuthProvider auth, List<_ModuleItem> modules) {
    final prenom = (auth.user?['prenom'] ?? '').toString().trim();
    final scheme = Theme.of(context).colorScheme;
    final byId = {for (final module in modules) module.id: module};
    final tools = ['dashboard', 'profil', 'config', 'aide'].map((id) => byId[id]).whereType<_ModuleItem>().toList();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0B5D3B), Color(0xFF2E7D32)],
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Image.asset('assets/logo/namofarm.png', height: 30,
                      errorBuilder: (_, _, _) => const SizedBox.shrink()),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          auth.appName,
                          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          prenom.isNotEmpty ? 'Bienvenue, $prenom 👋' : 'Bienvenue 👋',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'v$kAppVersion',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Réorganiser les favoris',
                    visualDensity: VisualDensity.compact,
                    color: Colors.white,
                    icon: const Icon(Icons.swap_vert),
                    onPressed: () => _showReorganiser(context, modules),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 1000 ? 3 : (constraints.maxWidth >= 650 ? 2 : 1);
                  final cardWidth = (constraints.maxWidth - 24 - (columns - 1) * 12) / columns;
                  return ListView(
                    key: const ValueKey('erp-hub'),
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                    children: [
                      Text('Votre espace de gestion', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('Retrouvez vos activités par domaine.', style: TextStyle(color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 20),
                      _hubSectionTitle(context, 'Accès rapides', 'Vos favoris de navigation'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [for (final module in modules.take(kNavFavoris)) _moduleChip(context, module)],
                      ),
                      const SizedBox(height: 24),
                      _hubSectionTitle(context, 'Domaines ERP', 'Vos activités, organisées par métier'),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final domain in _domains)
                            if (domain.moduleIds.any(byId.containsKey))
                              SizedBox(
                                width: cardWidth,
                                child: _domainCard(context, domain, [
                                  for (final module in modules)
                                    if (domain.moduleIds.contains(module.id)) module,
                                ]),
                              ),
                        ],
                      ),
                      if (tools.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _hubSectionTitle(context, 'Espace personnel et administration', 'Vos outils généraux'),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, runSpacing: 8, children: [for (final module in tools) _moduleChip(context, module)]),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hubSectionTitle(BuildContext context, String title, String subtitle) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        Text(subtitle, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _moduleChip(BuildContext context, _ModuleItem module) {
    return ActionChip(
      key: ValueKey('hub-module-${module.id}'),
      avatar: IconTheme(
        data: IconThemeData(size: 18, color: Theme.of(context).colorScheme.primary),
        child: module.mobileDestination.icon,
      ),
      label: Text(module.mobileDestination.label),
      onPressed: () {
        setState(() => _currentId = module.id);
        context.read<NavHubProvider>().goModule();
      },
    );
  }

  Widget _domainCard(BuildContext context, _ErpDomain domain, List<_ModuleItem> modules) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final color = isDark ? _lighten(domain.color) : domain.color;
    return Container(
      key: ValueKey('erp-domain-${domain.title}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: domain.color.withValues(alpha: isDark ? 0.45 : 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: domain.color.withValues(alpha: isDark ? 0.24 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(domain.icon, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(domain.title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(domain.description, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, children: [for (final module in modules) _moduleChip(context, module)]),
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
