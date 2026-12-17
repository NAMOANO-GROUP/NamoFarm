import 'package:flutter/material.dart';
import '../widgets/brand_logo.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/stocks_provider.dart';
import '../models/stock.dart';
import '../widgets/iso_calendar_picker.dart';
import '../utils/money_format.dart';
import '../widgets/filter_styles.dart';
import '../widgets/number_field.dart';
import '../widgets/add_button.dart';
import '../widgets/app_form.dart';
import '../widgets/empty_state.dart';

class StocksScreen extends StatefulWidget {
  /// true quand l'écran est affiché comme onglet d'un autre module (Achats) : pas de barre de titre propre.
  final bool embedded;
  const StocksScreen({super.key, this.embedded = false});

  @override
  State<StocksScreen> createState() => _StocksScreenState();
}

class _StocksScreenState extends State<StocksScreen> {
  String _categoryFilter = '';

  static const List<Map<String, String>> _categoryOptions = [
    {'value': '', 'label': 'Toutes catégories'},
    {'value': 'aliment', 'label': 'Aliments'},
    {'value': 'medicament', 'label': 'Médicaments'},
    {'value': 'vitamine', 'label': 'Vitamines'},
    {'value': 'desinfectant', 'label': 'Désinfectants'},
    {'value': 'materiel', 'label': 'Matériel'},
    {'value': 'autre', 'label': 'Autres'},
  ];

  double? _parseDecimal(String value) {
    final normalized = value.replaceAll('\u00A0', '').replaceAll(' ', '').trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    return double.tryParse(normalized);
  }

  DateTime _normalizePickedDate(DateTime picked, {DateTime? fallbackTime}) {
    final base = fallbackTime ?? DateTime.now();
    return DateTime(
      picked.year,
      picked.month,
      picked.day,
      base.hour,
      base.minute,
      base.second,
      base.millisecond,
      base.microsecond,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<StocksProvider>().chargerStocks();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              leading: const BrandLogo(),
              title: const Text('Gestion des Stocks'),
            ),
      body: Consumer<StocksProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (provider.stocks.isEmpty && provider.lastError != null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Impossible de charger les stocks : ${provider.lastError}'),
                  TextButton(onPressed: provider.chargerStocks, child: const Text('Réessayer')),
                ],
              ),
            );
          }
          if (provider.stocks.isEmpty) {
            return Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(children: [
                    TextButton.icon(onPressed: _afficherPlanifies, icon: const Icon(Icons.schedule), label: const Text('Mouvements planifiés')),
                    TextButton.icon(onPressed: _afficherArchives, icon: const Icon(Icons.archive_outlined), label: const Text('Stocks archivés')),
                  ]),
                ),
                Expanded(child: EmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Aucun stock',
                  subtitle: 'Ajoutez aliments, médicaments, etc.',
                  actionLabel: 'Nouveau stock',
                  actionIcon: Icons.add,
                  onAction: _showAjouterStockDialog,
                )),
              ],
            );
          }

          final isDark = Theme.of(context).brightness == Brightness.dark;

          final visibleStocks = _categoryFilter.isEmpty
              ? provider.stocks
              : provider.stocks.where((s) => s.categorie == _categoryFilter).toList();

          // Grouper par catégorie
          final Map<String, List<Stock>> parCategorie = {};
          for (var stock in visibleStocks) {
            parCategorie.putIfAbsent(stock.categorie, () => []).add(stock);
          }

          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(children: [
                  TextButton.icon(onPressed: _afficherPlanifies, icon: const Icon(Icons.schedule), label: const Text('Mouvements planifiés')),
                  TextButton.icon(onPressed: _afficherArchives, icon: const Icon(Icons.archive_outlined), label: const Text('Stocks archivés')),
                ]),
              ),
              // Filtre et bouton d'ajout sur la même ligne (comme Fournisseurs).
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _categoryFilter,
                      isExpanded: true,
                      isDense: true,
                      style: kFilterTextStyle.copyWith(color: Theme.of(context).colorScheme.onSurface),
                      decoration: filterDecoration('Catégorie'),
                      items: _categoryOptions
                          .map(
                            (opt) => DropdownMenuItem<String>(
                              value: opt['value'],
                              child: Text(opt['label'] ?? '', style: kFilterTextStyle),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        setState(() {
                          _categoryFilter = value ?? '';
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  AddButton(
                    tooltip: 'Nouveau stock',
                    icon: Icons.inventory_2_outlined,
                    onPressed: () => _showAjouterStockDialog(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Alertes stock bas
              if (provider.stocks.any((s) => s.enAlerte == true))
                Card(
                  color: isDark
                      ? Colors.orange.shade900.withValues(alpha: 0.35)
                      : Colors.orange.shade50,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: isDark ? Colors.orange.shade400 : Colors.orange.shade300,
                      width: 1.5,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber,
                          color: isDark ? Colors.orange.shade300 : Colors.orange.shade800,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${visibleStocks.where((s) => s.enAlerte == true).length} produit(s) en stock bas',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.orange.shade100 : Colors.orange.shade900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),

              if (visibleStocks.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 32),
                  child: Center(child: Text('Aucun stock pour ce filtre')),
                ),

              // Liste par catégorie
              ...parCategorie.entries.map((entry) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      _categorieLabel(entry.key),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.green.shade300 : Colors.green.shade700,
                      ),
                    ),
                  ),
                  ...entry.value.map((stock) => _buildStockCard(stock)),
                ],
              )),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStockCard(Stock stock) {
    final alerte = stock.enAlerte == true;
    final isWide = MediaQuery.of(context).size.width >= 600;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: alerte
          ? (isDark ? Colors.red.shade900.withValues(alpha: 0.35) : Colors.red.shade50)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: alerte
            ? BorderSide(
                color: isDark ? Colors.red.shade400 : Colors.red.shade400,
                width: 1.5,
              )
            : BorderSide.none,
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: alerte
              ? (isDark ? Colors.red.shade900.withValues(alpha: 0.8) : Colors.red.shade100)
              : (isDark ? Colors.green.shade900.withValues(alpha: 0.5) : Colors.green.shade100),
          child: Icon(
            _categorieIcon(stock.categorie),
            color: alerte
                ? (isDark ? Colors.red.shade200 : Colors.red)
                : (isDark ? Colors.green.shade200 : Colors.green.shade700),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                stock.nom,
                style: const TextStyle(fontWeight: FontWeight.bold),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (alerte) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark ? Colors.red.shade900 : Colors.red.shade100,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark ? Colors.red.shade400 : Colors.red.shade300,
                  ),
                ),
                child: Text(
                  'STOCK BAS',
                  style: TextStyle(
                    color: isDark ? Colors.red.shade100 : Colors.red.shade900,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: Text(
          '${formatAmount(stock.quantiteActuelle)} ${stock.unite} | Seuil: ${formatAmount(stock.seuilAlerte)} ${stock.unite} | PU: ${formatAmountFcfa(stock.prixUnitaire)}',
          style: TextStyle(
            color: alerte
                ? (isDark ? Colors.red.shade200 : Colors.red.shade900)
                : null,
            fontWeight: alerte ? FontWeight.w500 : FontWeight.normal,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: isWide ? _stockActionsRow(stock) : _stockActionsMenu(stock),
      ),
    );
  }

  Widget _stockActionsRow(Stock stock) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.add_circle, color: Colors.green),
          tooltip: 'Entrée',
          onPressed: () => _showMouvementDialog(stock, 'entree'),
        ),
        IconButton(
          icon: const Icon(Icons.remove_circle, color: Colors.red),
          tooltip: 'Sortie',
          onPressed: () => _showMouvementDialog(stock, 'sortie'),
        ),
        IconButton(
          icon: const Icon(Icons.tune, color: Colors.orange),
          tooltip: 'Ajustement',
          onPressed: () => _showMouvementDialog(stock, 'ajustement'),
        ),
        IconButton(
          icon: const Icon(Icons.edit_outlined, color: Colors.blue),
          tooltip: 'Modifier',
          onPressed: () => _showModifierStockDialog(stock),
        ),
        IconButton(
          icon: const Icon(Icons.history, color: Colors.blueGrey),
          tooltip: 'Historique',
          onPressed: () => _showHistoriqueDialog(stock),
        ),
        IconButton(
          icon: const Icon(Icons.archive_outlined),
          tooltip: 'Archiver stock',
          onPressed: () => _confirmerSuppressionStock(stock),
        ),
      ],
    );
  }

  Widget _stockActionsMenu(Stock stock) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      tooltip: 'Actions',
      onSelected: (value) {
        switch (value) {
          case 'entree':
            _showMouvementDialog(stock, 'entree');
            break;
          case 'sortie':
            _showMouvementDialog(stock, 'sortie');
            break;
          case 'ajustement':
            _showMouvementDialog(stock, 'ajustement');
            break;
          case 'modifier':
            _showModifierStockDialog(stock);
            break;
          case 'historique':
            _showHistoriqueDialog(stock);
            break;
          case 'supprimer':
            _confirmerSuppressionStock(stock);
            break;
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'entree',
          child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.add_circle, color: Colors.green), title: Text('Entrée')),
        ),
        PopupMenuItem(
          value: 'sortie',
          child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.remove_circle, color: Colors.red), title: Text('Sortie')),
        ),
        PopupMenuItem(
          value: 'ajustement',
          child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.tune, color: Colors.orange), title: Text('Ajustement')),
        ),
        PopupMenuItem(
          value: 'modifier',
          child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.edit_outlined, color: Colors.blue), title: Text('Modifier')),
        ),
        PopupMenuItem(
          value: 'historique',
          child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.history, color: Colors.blueGrey), title: Text('Historique')),
        ),
        PopupMenuItem(
          value: 'supprimer',
          child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.archive_outlined), title: Text('Archiver')),
        ),
      ],
    );
  }

  Future<void> _confirmerSuppressionStock(Stock stock) async {
    if (stock.id == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Archiver ce stock ?'),
        content: Text('Le stock "${stock.nom}" sera masqué des listes actives. Ses mouvements et ses coûts historiques seront conservés. Vous pourrez le rétablir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Archiver'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final provider = context.read<StocksProvider>();
    final ok = await provider.archiverStock(stock.id!);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Stock archivé'
              : (provider.lastError?.isNotEmpty == true ? provider.lastError! : 'Archivage impossible'),
        ),
      ),
    );
  }

  Future<void> _afficherArchives() async {
    final provider = context.read<StocksProvider>();
    try {
      final archives = await provider.chargerArchives();
      if (!mounted) return;
      final stock = await showDialog<Stock>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Stocks archivés'),
          content: SizedBox(
            width: double.maxFinite,
            child: archives.isEmpty
                ? const Text('Aucun stock archivé.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in archives)
                        ListTile(
                          title: Text(item.nom),
                          trailing: TextButton(
                            onPressed: item.id == null ? null : () => Navigator.pop(ctx, item),
                            child: const Text('Rétablir'),
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
        ),
      );
      if (stock == null || stock.id == null || !mounted) return;
      final ok = await provider.retablirStock(stock.id!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? 'Stock rétabli' : (provider.lastError ?? 'Rétablissement impossible')),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Impossible de charger les archives : ${e.toString().replaceFirst('Exception: ', '')}'),
      ));
    }
  }

  Future<void> _afficherPlanifies() async {
    final provider = context.read<StocksProvider>();
    try {
      final mouvements = await provider.chargerMouvementsPlanifies();
      if (!mounted) return;
      final action = await showDialog<(String, String)>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mouvements planifiés'),
          content: SizedBox(
            width: double.maxFinite,
            child: mouvements.isEmpty
                ? const Text('Aucun mouvement planifié.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in mouvements)
                        ListTile(
                          title: Text('${item['nom_stock']} · ${item['mouvement']['type']} ${item['mouvement']['quantite']}'),
                          subtitle: Text([
                            DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(item['date_prevue'].toString()).toLocal()),
                            if (item['statut'] == 'erreur') 'Échec : ${item['erreur']}',
                          ].join('\n')),
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Actions du mouvement',
                            onSelected: (value) => Navigator.pop(ctx, (item['id'].toString(), value)),
                            itemBuilder: (_) => [
                              if (item['statut'] == 'erreur')
                                const PopupMenuItem(value: 'reessayer', child: Text('Réessayer')),
                              const PopupMenuItem(value: 'annuler', child: Text('Annuler')),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
        ),
      );
      if (action == null || !mounted) return;
      if (action.$2 == 'annuler') {
        final confirme = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Annuler ce mouvement ?'),
            content: const Text('Le mouvement ne sera pas appliqué.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Retour')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Annuler le mouvement')),
            ],
          ),
        );
        if (confirme != true || !mounted) return;
      }
      await provider.agirSurMouvementPlanifie(action.$1, action.$2);
      await provider.chargerStocks();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${action.$2 == 'annuler' ? 'Mouvement annulé' : 'Nouvelle tentative demandée'}'
            '${provider.lastError == null ? '' : ', mais actualisation impossible : ${provider.lastError}'}'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Opération impossible : $e')));
    }
  }

  String _categorieLabel(String cat) {
    switch (cat) {
      case 'aliment': return 'Aliments';
      case 'medicament': return 'Médicaments';
      case 'vitamine': return 'Vitamines';
      case 'desinfectant': return 'Désinfectants';
      case 'materiel': return 'Matériel';
      default: return 'Autres';
    }
  }

  IconData _categorieIcon(String cat) {
    switch (cat) {
      case 'aliment': return Icons.restaurant;
      case 'medicament': return Icons.medication;
      case 'vitamine': return Icons.science;
      case 'desinfectant': return Icons.cleaning_services;
      case 'materiel': return Icons.build;
      default: return Icons.inventory;
    }
  }

  void _showMouvementDialog(Stock stock, String type) {
    final qteCtrl = TextEditingController();
    final motifCtrl = TextEditingController();
    final prixCtrl = TextEditingController(
      text: type == 'entree' || type == 'ajustement' ? stock.prixUnitaire.toStringAsFixed(2) : '',
    );
    DateTime dateMouvement = DateTime.now();

    Future<void> choisirDate(StateSetter setDialogState) async {
      final picked = await showIsoDatePicker(
        context: context,
        initialDate: dateMouvement,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (picked != null) {
        setDialogState(() {
          final jourChoisi = DateUtils.dateOnly(picked);
          dateMouvement = jourChoisi.isAfter(DateUtils.dateOnly(DateTime.now()))
              ? jourChoisi
              : _normalizePickedDate(picked, fallbackTime: dateMouvement);
        });
      }
    }

    String titre;
    if (type == 'entree') {
      titre = 'Entrée de stock';
    } else if (type == 'sortie') {
      titre = 'Sortie de stock';
    } else {
      titre = 'Ajustement de stock';
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(titre),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${stock.nom} (actuel: ${stock.quantiteActuelle} ${stock.unite})'),
              const SizedBox(height: 12),
              if (type != 'ajustement')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Date *'),
                  subtitle: Text(DateFormat('dd/MM/yyyy').format(dateMouvement)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () => choisirDate(setDialogState),
                ),
              if (type != 'ajustement' && dateMouvement.isAfter(DateTime.now()))
                const Text('Ce mouvement sera appliqué à la date prévue.'),
              NumberField(
                controller: qteCtrl,
                label: type == 'ajustement'
                    ? 'Nouvelle quantité (${stock.unite})'
                    : 'Quantité (${stock.unite})',
              ),
              if (type == 'entree' || type == 'ajustement')
                NumberField(
                  controller: prixCtrl,
                  label: 'Prix unitaire (FCFA)',
                ),
              TextField(controller: motifCtrl, decoration: const InputDecoration(labelText: 'Motif')),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                final qte = _parseDecimal(qteCtrl.text);
                final prixUnitaire = _parseDecimal(prixCtrl.text);
                if (stock.id == null) return;
                if (qte == null || qte < 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Quantité invalide')),
                  );
                  return;
                }
                final provider = context.read<StocksProvider>();
                final ok = await provider.ajouterMouvement(stock.id!, {
                  'type': type,
                  'quantite': qte,
                  'motif': motifCtrl.text,
                  'date': (type == 'ajustement' ? DateTime.now() : dateMouvement).toUtc().toIso8601String(),
                  if (prixUnitaire != null && prixUnitaire > 0) 'prixUnitaire': prixUnitaire,
                });
                if (!context.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? '${provider.dernierMouvementPlanifie ? 'Mouvement planifié' : 'Mouvement enregistré'}'
                              '${provider.lastError == null ? '' : ', mais actualisation impossible : ${provider.lastError}'}'
                          : (provider.lastError?.isNotEmpty == true
                              ? provider.lastError!
                              : 'Erreur lors de la mise à jour du stock'),
                    ),
                  ),
                );
              },
              child: const Text('Valider'),
            ),
          ],
        ),
      ),
    );
  }

  void _showHistoriqueDialog(Stock stock) {
    final rootContext = context;
    final mouvements = [...stock.mouvements]
      ..sort((a, b) => b.date.compareTo(a.date));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Historique - ${stock.nom}'),
        content: SizedBox(
          width: double.maxFinite,
          child: mouvements.isEmpty
              ? const Center(child: Text('Aucun mouvement enregistré'))
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: mouvements.length,
                  itemBuilder: (context, index) {
                    final m = mouvements[index];
                    final labelType = m.type == 'entree'
                        ? 'Entrée'
                        : m.type == 'sortie'
                            ? 'Sortie'
                            : m.type == 'ajustement'
                                ? 'Ajustement'
                                : 'Création';
                    return ListTile(
                      dense: true,
                      title: Text('$labelType • ${m.quantite.toStringAsFixed(2)} ${stock.unite}'),
                      subtitle: Text(
                        '${DateFormat('dd/MM/yyyy HH:mm').format(m.date)}\n${m.utilisateur}${m.coutUnitaire > 0 ? ' • ${formatAmountFcfa(m.coutUnitaire)}/u' : ''}${m.motif.isNotEmpty ? ' • ${m.motif}' : ''}',
                      ),
                      isThreeLine: true,
                    );
                  },
                ),
        ),
        actions: [
          if (stock.id != null)
            TextButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(rootContext);
                final navigator = Navigator.of(ctx);
                final ok = await rootContext.read<StocksProvider>().effacerHistorique(stock.id!);
                if (!mounted) return;
                messenger.showSnackBar(
                  SnackBar(content: Text(ok ? 'Historique masqué, données conservées pour les calculs' : 'Masquage impossible')),
                );
                if (ok) {
                  navigator.pop();
                }
              },
              icon: const Icon(Icons.delete_sweep),
              label: const Text('Masquer historique'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        ],
      ),
    );
  }

  void _showAjouterStockDialog() {
    final nomCtrl = TextEditingController();
    final uniteCtrl = TextEditingController(text: 'kg');
    final seuilCtrl = TextEditingController();
    final prixCtrl = TextEditingController();
    String selectedCategorie = 'aliment';
    DateTime dateStock = DateTime.now();

    Future<void> choisirDateStock(StateSetter setDialogState) async {
      final picked = await showIsoDatePicker(
        context: context,
        initialDate: dateStock,
        firstDate: DateTime(2000),
        lastDate: DateTime.now(),
      );
      if (picked != null) {
        setDialogState(() => dateStock = _normalizePickedDate(picked, fallbackTime: dateStock));
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Nouveau Stock'),
          content: AppFormBody([
            TextField(
              controller: nomCtrl,
              decoration: const InputDecoration(
                labelText: 'Nom du produit *',
                prefixIcon: Icon(Icons.inventory_2_outlined),
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: selectedCategorie,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Catégorie',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'aliment', child: Text('Aliment')),
                DropdownMenuItem(value: 'medicament', child: Text('Médicament')),
                DropdownMenuItem(value: 'vitamine', child: Text('Vitamine')),
                DropdownMenuItem(value: 'desinfectant', child: Text('Désinfectant')),
                DropdownMenuItem(value: 'materiel', child: Text('Matériel')),
                DropdownMenuItem(value: 'autre', child: Text('Autre')),
              ],
              onChanged: (v) => setDialogState(() => selectedCategorie = v!),
            ),
            TextField(
              controller: uniteCtrl,
              decoration: const InputDecoration(
                labelText: 'Unité (kg, litres, boîtes...)',
                prefixIcon: Icon(Icons.straighten_outlined),
              ),
            ),
            NumberField(controller: seuilCtrl, label: 'Seuil d\'alerte', prefixIcon: Icons.notifications_active_outlined),
            NumberField(controller: prixCtrl, label: 'Prix unitaire (FCFA)', prefixIcon: Icons.payments_outlined),
            FormDateTile(
              label: 'Date *',
              value: DateFormat('dd/MM/yyyy').format(dateStock),
              onTap: () => choisirDateStock(setDialogState),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                final seuil = _parseDecimal(seuilCtrl.text) ?? 0;
                final prix = _parseDecimal(prixCtrl.text) ?? 0;
                if (nomCtrl.text.isEmpty) return;
                final provider = context.read<StocksProvider>();
                final navigator = Navigator.of(ctx);
                final messenger = ScaffoldMessenger.of(context);
                final ok = await provider.creerStock({
                  'nom': nomCtrl.text,
                  'categorie': selectedCategorie,
                  'unite': uniteCtrl.text,
                  'seuilAlerte': seuil,
                  'prixUnitaire': prix,
                  'date': dateStock.toUtc().toIso8601String(),
                });
                if (!ctx.mounted) return;
                if (ok) navigator.pop();
                messenger.showSnackBar(SnackBar(content: Text(
                  ok
                      ? (provider.lastError == null ? 'Stock ajouté' : 'Stock ajouté, mais actualisation impossible : ${provider.lastError}')
                      : (provider.lastError ?? 'Création du stock impossible'),
                )));
              },
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );
  }

  void _showModifierStockDialog(Stock stock) {
    final nomCtrl = TextEditingController(text: stock.nom);
    final uniteCtrl = TextEditingController(text: stock.unite);
    final seuilCtrl = TextEditingController(text: stock.seuilAlerte.toStringAsFixed(2));
    final prixCtrl = TextEditingController(text: stock.prixUnitaire.toStringAsFixed(2));
    final fournisseurCtrl = TextEditingController(text: stock.fournisseur);
    final emplacementCtrl = TextEditingController(text: stock.emplacement);
    final notesCtrl = TextEditingController(text: stock.notes);
    const categories = ['aliment', 'medicament', 'vitamine', 'desinfectant', 'materiel', 'autre'];
    String selectedCategorie = categories.contains(stock.categorie) ? stock.categorie : 'autre';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Modifier le stock'),
          content: AppFormBody([
            TextField(
              controller: nomCtrl,
              decoration: const InputDecoration(
                labelText: 'Nom du produit *',
                prefixIcon: Icon(Icons.inventory_2_outlined),
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: selectedCategorie,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Catégorie',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'aliment', child: Text('Aliment')),
                DropdownMenuItem(value: 'medicament', child: Text('Médicament')),
                DropdownMenuItem(value: 'vitamine', child: Text('Vitamine')),
                DropdownMenuItem(value: 'desinfectant', child: Text('Désinfectant')),
                DropdownMenuItem(value: 'materiel', child: Text('Matériel')),
                DropdownMenuItem(value: 'autre', child: Text('Autre')),
              ],
              onChanged: (v) => setDialogState(() => selectedCategorie = v!),
            ),
            TextField(
              controller: uniteCtrl,
              decoration: const InputDecoration(
                labelText: 'Unité (kg, litres, boîtes...)',
                prefixIcon: Icon(Icons.straighten_outlined),
              ),
            ),
            NumberField(controller: seuilCtrl, label: 'Seuil d\'alerte', prefixIcon: Icons.notifications_active_outlined),
            NumberField(controller: prixCtrl, label: 'Prix unitaire (FCFA)', prefixIcon: Icons.payments_outlined),
            TextField(
              controller: fournisseurCtrl,
              decoration: const InputDecoration(
                labelText: 'Fournisseur',
                prefixIcon: Icon(Icons.local_shipping_outlined),
              ),
            ),
            TextField(
              controller: emplacementCtrl,
              decoration: const InputDecoration(
                labelText: 'Emplacement',
                prefixIcon: Icon(Icons.place_outlined),
              ),
            ),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Notes',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
              maxLines: 2,
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                if (stock.id == null || nomCtrl.text.trim().isEmpty) return;
                final seuil = _parseDecimal(seuilCtrl.text) ?? stock.seuilAlerte;
                final prix = _parseDecimal(prixCtrl.text) ?? stock.prixUnitaire;
                final provider = context.read<StocksProvider>();
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(ctx);
                final ok = await provider.modifierStock(stock.id!, {
                  'nom': nomCtrl.text.trim(),
                  'categorie': selectedCategorie,
                  'unite': uniteCtrl.text.trim(),
                  'seuilAlerte': seuil,
                  'prixUnitaire': prix,
                  'fournisseur': fournisseurCtrl.text.trim(),
                  'emplacement': emplacementCtrl.text.trim(),
                  'notes': notesCtrl.text.trim(),
                });
                messenger.showSnackBar(
                  SnackBar(content: Text(ok ? 'Stock modifié' : (provider.lastError ?? 'Modification impossible'))),
                );
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }
}
