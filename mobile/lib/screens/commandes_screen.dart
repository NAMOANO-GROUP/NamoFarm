import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/auth_provider.dart';
import '../providers/bandes_provider.dart';
import '../providers/commandes_provider.dart';
import '../providers/clients_provider.dart';
import '../models/commande.dart';
import '../services/api_service.dart';
import '../utils/money_format.dart';
import '../utils/csv_export.dart';
import '../widgets/iso_calendar_picker.dart';
import '../widgets/filter_styles.dart';
import '../widgets/international_phone_field.dart';
import '../widgets/status_pill.dart';
import '../widgets/number_field.dart';
import '../widgets/async_button.dart';
import '../utils/number_input.dart';
import '../utils/prophylaxie.dart';

/// « 6 × 3 000 FCFA = 18 000 FCFA » sous les champs : une inversion quantité / prix se voit tout de suite.
class TotalCommandeApercu extends StatelessWidget {
  final TextEditingController quantite;
  final TextEditingController prix;

  const TotalCommandeApercu({super.key, required this.quantite, required this.prix});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([quantite, prix]),
        builder: (context, _) {
          final q = parseInteger(quantite.text) ?? 0;
          final p = parseAmount(prix.text) ?? 0;
          if (q <= 0 || p <= 0) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${formatAmount(q).replaceAll(',00', '')} × ${formatAmountFcfa(p)} = ${formatAmountFcfa(q * p)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          );
        },
      );
}

class CommandesScreen extends StatefulWidget {
  final bool embedded;
  const CommandesScreen({super.key, this.embedded = false});

  @override
  State<CommandesScreen> createState() => _CommandesScreenState();
}

class _CommandesScreenState extends State<CommandesScreen> {
  late final TextEditingController _searchController;
  bool _creatingOrder = false;
  bool _creatingClient = false;
  bool _showHistoriqueCommandes = false;

  Future<bool> _confirmerVenteSanitaire(Commande commande) async {
    String? message;
    try {
      final result = await ApiService.getAvertissementSanitaireCommande(commande.id!);
      message = messageAvertissementSanitaire(result);
    } catch (e) {
      message = 'La vérification sanitaire a échoué : ${e.toString().replaceFirst('Exception: ', '')}\n\nVérifiez le registre et la notice du produit avant de poursuivre.';
    }
    if (!mounted) return false;
    if (message == null) return true;
    return await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Vérification sanitaire'),
        content: SingleChildScrollView(child: Text(message!)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmer malgré tout')),
        ],
      ),
    ) ?? false;
  }

  static const List<Map<String, String>> _statusOptions = [
    {'value': '', 'label': 'Toutes'},
    {'value': 'en_attente', 'label': 'En attente'},
    {'value': 'confirmee', 'label': 'Confirmées'},
    {'value': 'en_preparation', 'label': 'En préparation'},
    {'value': 'payee', 'label': 'Payées'},
    {'value': 'annulee', 'label': 'Annulées'},
  ];

  double _parseDecimal(String value) {
    final normalized = value.replaceAll('\u00A0', '').replaceAll(' ', '').trim().replaceAll(',', '.');
    if (normalized.isEmpty) return 0;
    return double.tryParse(normalized) ?? 0;
  }

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<CommandesProvider>();
      _searchController.text = provider.searchQuery;
      provider.chargerCommandes();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildContent();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Commandes'),
      ),
      body: _buildContent(),
    );
  }

  Widget _buildContent() {
    return Consumer<CommandesProvider>(
      builder: (context, provider, child) {
        final commandesActives = provider.commandesActivesPage;
        final commandesHistorique = provider.commandesHistoriquePage;
        if (provider.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_searchController.text != provider.searchQuery) {
          _searchController.value = _searchController.value.copyWith(
            text: provider.searchQuery,
            selection: TextSelection.collapsed(offset: provider.searchQuery.length),
            composing: TextRange.empty,
          );
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _searchController,
                      onChanged: provider.rechercher,
                      style: kFilterTextStyle,
                      decoration: filterDecoration(
                        'Rechercher',
                        hintText: 'Client, produit, montant...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 1,
                    child: DropdownButtonFormField<String>(
                      initialValue: provider.selectedStatuts.length == 1
                          ? provider.selectedStatuts.first
                          : '',
                      isExpanded: true,
                      isDense: true,
                      style: kFilterTextStyle.copyWith(color: Theme.of(context).colorScheme.onSurface),
                      decoration: filterDecoration('Statut'),
                      items: _statusOptions
                          .map(
                            (opt) => DropdownMenuItem<String>(
                              value: opt['value'],
                              child: Text(opt['label'] ?? '', style: kFilterTextStyle),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        provider.clearStatutsFilter();
                        if (value != null && value.isNotEmpty) {
                          provider.toggleStatut(value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Nouvelle commande',
                    onPressed: _showNouvelleCommandeDialog,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add_shopping_cart, size: 18),
                  ),
                ],
              ),
            ),
            if (widget.embedded)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Rafraîchir',
                      onPressed: () => context.read<CommandesProvider>().chargerCommandes(),
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: commandesActives.isEmpty && commandesHistorique.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.shopping_cart_outlined, size: 64, color: Colors.grey),
                          SizedBox(height: 16),
                          Text('Aucune commande', style: TextStyle(fontSize: 18, color: Colors.grey)),
                        ],
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (commandesActives.isNotEmpty) ...[
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Commandes actives',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (_peutSupprimer && provider.commandesActivesFiltrees.where((c) => c.statut == 'annulee').length > 1)
                                TextButton.icon(
                                  onPressed: () => _supprimerAnnulees(
                                    provider.commandesActivesFiltrees.where((c) => c.statut == 'annulee').toList(),
                                  ),
                                  style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                                  label: Text(
                                    'Supprimer les annulées (${provider.commandesActivesFiltrees.where((c) => c.statut == 'annulee').length})',
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...commandesActives.map(_buildCommandeCard),
                          if (provider.hasMoreActives)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: TextButton.icon(
                                  onPressed: provider.chargerPlusActives,
                                  icon: const Icon(Icons.expand_more),
                                  label: const Text('Charger plus'),
                                ),
                              ),
                            ),
                        ],
                        if (commandesHistorique.isNotEmpty) ...[
                          if (commandesActives.isNotEmpty) const SizedBox(height: 16),
                          Card(
                            child: ExpansionTile(
                              key: const ValueKey('commandes-historique-tile'),
                              initiallyExpanded: _showHistoriqueCommandes,
                              onExpansionChanged: (expanded) {
                                setState(() => _showHistoriqueCommandes = expanded);
                              },
                              title: Text(
                                'Historique des commandes payées (${commandesHistorique.length})',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              subtitle: const Text('Cliquer pour afficher ou masquer l\'historique'),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () => exportCsvToClipboard(
                                          context,
                                          loader: ApiService.exportHistoriqueCommandesCsv,
                                          label: 'Historique commandes',
                                        ),
                                        icon: const Icon(Icons.download_outlined),
                                        label: const Text('Exporter CSV'),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton.icon(
                                        onPressed: () => _showEffacerHistoriqueCommandesDialog(),
                                        icon: const Icon(Icons.delete_sweep),
                                        label: const Text('Masquer historique'),
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                  child: Column(
                                    children: [
                                      ...commandesHistorique.map(_buildCommandeCard),
                                      if (provider.hasMoreHistorique)
                                        Center(
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 8),
                                            child: TextButton.icon(
                                              onPressed: provider.chargerPlusHistorique,
                                              icon: const Icon(Icons.expand_more),
                                              label: const Text('Charger plus'),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCommandeCard(Commande commande) {
    final provider = context.read<CommandesProvider>();
    final isHistorique = provider.isCommandeHistorique(commande);
    MaterialColor statutColor;
    String statutLabel;

    switch (commande.statut) {
      case 'en_attente':
        statutColor = Colors.orange;
        statutLabel = 'En attente';
        break;
      case 'confirmee':
        statutColor = Colors.blue;
        statutLabel = 'Confirmée';
        break;
      case 'en_preparation':
        statutColor = Colors.purple;
        statutLabel = 'En préparation';
        break;
      case 'livree':
        statutColor = Colors.purple;
        statutLabel = 'Livrée';
        break;
      case 'annulee':
        statutColor = Colors.red;
        statutLabel = 'Annulée';
        break;
      case 'payee':
        statutColor = Colors.teal;
        statutLabel = 'Payée';
        break;
      default:
        statutColor = Colors.grey;
        statutLabel = commande.statut;
    }

    final produitPrincipal = commande.produits.isNotEmpty ? commande.produits.first : null;
    final nomProduit = (produitPrincipal?.nom ?? 'Produit').toUpperCase();
    final quantiteTotale = commande.produits.fold<int>(0, (sum, p) => sum + p.quantite);
    final derniereLivraison = commande.livraisons.isNotEmpty ? commande.livraisons.last : null;
    String livraisonStatutLabel = '-';
    if (derniereLivraison != null) {
      switch (derniereLivraison.statutLivraison) {
        case 'planifiee':
          livraisonStatutLabel = 'Planifiee';
          break;
        case 'en_cours':
          livraisonStatutLabel = 'En cours';
          break;
        case 'livree':
          livraisonStatutLabel = 'Livree';
          break;
        default:
          livraisonStatutLabel = derniereLivraison.statutLivraison;
      }
    }
    final montantLivraison = commande.fraisLivraisonTotal > 0
        ? commande.fraisLivraisonTotal
        : (derniereLivraison?.fraisLivraison ?? 0);
    final dateCommande = commande.createdAt != null
        ? DateFormat('dd/MM/yyyy').format(commande.createdAt!)
        : '-';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    nomProduit,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                StatusPill(label: statutLabel, color: statutColor),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${commande.clientNom.isNotEmpty ? commande.clientNom : 'Client'} • $dateCommande',
            ),
            const SizedBox(height: 6),
            Text(
              'Quantité: ${formatAmount(quantiteTotale)} | Montant: ${formatAmountFcfa(commande.montantTotal)}',
              style: const TextStyle(color: Colors.grey),
            ),
            if (derniereLivraison != null)
              Text(
                'Livraison: $livraisonStatutLabel | Montant livraison: ${formatAmountFcfa(montantLivraison)}',
                style: const TextStyle(color: Colors.grey),
              ),
            if (commande.bandeId == null || commande.bandeId!.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber, size: 16, color: Colors.orange.shade700),
                    const SizedBox(width: 4),
                    Text('Sans bande (non compté par bande)',
                        style: TextStyle(color: Colors.orange.shade800, fontSize: 12, fontWeight: FontWeight.w600)),
                  ],
                ),
              )
            else if (commande.bandeNom.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Bande: ${commande.bandeNom}', style: const TextStyle(color: Colors.teal, fontSize: 12)),
              ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (isHistorique) ...[
                  const Chip(label: Text('Historique')),
                  if (context.read<AuthProvider>().isAdmin)
                    OutlinedButton.icon(
                      onPressed: () => _showCorrectionCommandeDialog(commande),
                      icon: const Icon(Icons.build_outlined, size: 16),
                      label: const Text('Corriger'),
                    ),
                ] else ...[
                  PopupMenuButton<String>(
                    onSelected: (statut) async {
                      final bandes = context.read<BandesProvider>();
                      if (statut == 'payee' && !await _confirmerVenteSanitaire(commande)) return;
                      if (!mounted) return;
                      final ok = await provider.mettreAJourStatut(commande.id!, statut);
                      // Une commande payée liée à une bande retire les animaux vendus de son effectif.
                      final sortie = ok && statut == 'payee' && (commande.bandeId ?? '').isNotEmpty;
                      if (sortie) await bandes.chargerBandesActives();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(ok
                              ? (sortie ? 'Commande payée · effectif de la bande mis à jour' : 'Statut mis à jour')
                              : 'Erreur statut commande: ${provider.lastError ?? 'cause inconnue'}'),
                        ),
                      );
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(value: 'confirmee', child: Text('Confirmer')),
                      const PopupMenuItem(value: 'en_preparation', child: Text('En préparation')),
                      const PopupMenuItem(value: 'payee', child: Text('Déclarer / Payée')),
                      const PopupMenuItem(value: 'annulee', child: Text('Annuler')),
                    ],
                    child: const Chip(label: Text('Changer statut')),
                  ),
                  const SizedBox(width: 8),
                  if (commande.bandeId == null || commande.bandeId!.isEmpty) ...[
                    OutlinedButton.icon(
                      onPressed: () => _associerBande(commande),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      icon: const Icon(Icons.link, size: 16, color: Colors.orange),
                      label: const Text('Associer bande'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  OutlinedButton.icon(
                    onPressed: () => _showAjouterLivraisonDialog(commande),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    icon: const Icon(Icons.local_shipping, size: 16),
                    label: const Text('Livraisons'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _showAjouterCommentaireCommandeDialog(commande.id!),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    icon: const Icon(Icons.comment, size: 16),
                    label: const Text('Commenter'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _showModifierCommandeDialog(commande),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    icon: const Icon(Icons.edit, size: 16),
                    label: const Text('Modifier'),
                  ),
                  if (commande.statut == 'annulee' && _peutSupprimer)
                    IconButton(
                      tooltip: 'Supprimer la commande annulée',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _supprimerAnnulees([commande]),
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool get _peutSupprimer => context.read<AuthProvider>().hasPermission('commandes.delete');

  /// Supprime des commandes annulées après confirmation.
  Future<void> _supprimerAnnulees(List<Commande> commandes) async {
    final ids = [for (final c in commandes) if (c.id != null && c.statut == 'annulee') c.id!];
    if (ids.isEmpty) return;
    final un = ids.length == 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(un ? 'Supprimer la commande annulée ?' : 'Supprimer ${ids.length} commandes annulées ?'),
        content: Text(un
            ? '« ${commandes.first.produits.isNotEmpty ? commandes.first.produits.first.nom : 'Commande'} » de ${commandes.first.clientNom} sera retirée de la liste. Action définitive.'
            : 'Elles seront retirées de la liste. Action définitive.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final provider = context.read<CommandesProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final n = await provider.supprimerCommandes(ids);
    messenger.showSnackBar(SnackBar(
      content: Text(n == ids.length
          ? (un ? 'Commande supprimée' : '$n commandes supprimées')
          : '$n sur ${ids.length} supprimée(s) : ${provider.lastError ?? 'erreur'}'),
    ));
  }

  void _showNouvelleCommandeDialog() {
    final produitNomController = TextEditingController();
    final produitQteController = TextEditingController();
    final produitPrixController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouvelle Commande'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Produit:', style: TextStyle(fontWeight: FontWeight.bold)),
              TextField(controller: produitNomController, decoration: const InputDecoration(labelText: 'Nom du produit')),
              NumberField(controller: produitQteController, label: 'Quantité (nombre de sujets)', decimal: false),
              NumberField(controller: produitPrixController, label: 'Prix unitaire (FCFA)'),
              TotalCommandeApercu(quantite: produitQteController, prix: produitPrixController),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () {
              if (produitNomController.text.isEmpty) return;
              final qte = parseInteger(produitQteController.text) ?? 0;
              final prix = _parseDecimal(produitPrixController.text);
              Navigator.pop(ctx);
              _selectBandePuisClientPourCommande(
                produitNomController.text,
                qte,
                prix,
              );
            },
            child: const Text('Suivant'),
          ),
        ],
      ),
    );
  }

  Future<void> _selectBandePuisClientPourCommande(String produitNom, int quantite, double prix) async {
    List<Map<String, dynamic>> bandesActives = const [];
    try {
      final rawBandes = await ApiService.getBandesActives();
      bandesActives = rawBandes
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      bandesActives = const [];
    }

    if (!mounted) return;

    if (bandesActives.isEmpty) {
      _selectClientPourCommande(produitNom, quantite, prix, null);
      return;
    }

    String selectedBandeId = (bandesActives.first['id'] ?? bandesActives.first['_id'] ?? '').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Sélectionner une bande'),
          content: DropdownButtonFormField<String>(
            initialValue: selectedBandeId,
            decoration: const InputDecoration(labelText: 'Bande (recommandée pour le suivi par bande)'),
            items: [
              const DropdownMenuItem<String>(
                value: '',
                child: Text('Sans bande'),
              ),
              ...bandesActives.map((b) {
                final id = (b['id'] ?? b['_id'] ?? '').toString();
                final nom = (b['nom'] ?? 'Bande').toString();
                final batiment = (b['batiment'] ?? '').toString();
                final label = batiment.isNotEmpty ? '$nom - $batiment' : nom;
                return DropdownMenuItem<String>(
                  value: id,
                  child: Text(label),
                );
              }),
            ],
            onChanged: (value) {
              setDialogState(() {
                selectedBandeId = value ?? '';
              });
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Annuler')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Suivant')),
          ],
        ),
      ),
    );

    if (!mounted || confirmed != true) return;
    _selectClientPourCommande(produitNom, quantite, prix, selectedBandeId.isEmpty ? null : selectedBandeId);
  }

  Future<void> _associerBande(Commande commande) async {
    if (commande.id == null) return;
    List<Map<String, dynamic>> bandesActives = const [];
    try {
      final raw = await ApiService.getBandesActives();
      bandesActives = raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      bandesActives = const [];
    }
    if (!mounted) return;
    if (bandesActives.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aucune bande active disponible')));
      return;
    }
    String selectedBandeId = (bandesActives.first['id'] ?? bandesActives.first['_id'] ?? '').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Associer une bande'),
          content: DropdownButtonFormField<String>(
            initialValue: selectedBandeId,
            decoration: const InputDecoration(labelText: 'Bande'),
            items: bandesActives.map((b) {
              final id = (b['id'] ?? b['_id'] ?? '').toString();
              final nom = (b['nom'] ?? 'Bande').toString();
              final batiment = (b['batiment'] ?? '').toString();
              final label = batiment.isNotEmpty ? '$nom - $batiment' : nom;
              return DropdownMenuItem<String>(value: id, child: Text(label));
            }).toList(),
            onChanged: (value) => setDialogState(() => selectedBandeId = value ?? ''),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Annuler')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Associer')),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true || selectedBandeId.isEmpty) return;
    final provider = context.read<CommandesProvider>();
    final ok = await provider.mettreAJourCommande(commande.id!, {'bandeId': selectedBandeId});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Bande associée à la commande' : 'Erreur: ${provider.lastError ?? ''}')),
    );
  }

  Future<void> _showEffacerHistoriqueCommandesDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Masquer l\'historique des commandes ?'),
        content: const Text('Les commandes payées seront masquées de cette liste, mais conservées pour les calculs.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Masquer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final provider = context.read<CommandesProvider>();
    final ok = await provider.effacerHistoriqueCommandes();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Historique des commandes masqué' : 'Masquage impossible: ${provider.lastError ?? 'cause inconnue'}')),
    );
  }

  void _selectClientPourCommande(String produitNom, int quantite, double prix, String? bandeId) {
    context.read<ClientsProvider>().chargerClients();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sélectionner un client'),
        content: SizedBox(
          width: double.maxFinite,
          height: 300,
          child: Consumer<ClientsProvider>(
            builder: (context, provider, child) {
              if (provider.clients.isEmpty) {
                return const Center(child: Text('Aucun client disponible'));
              }
              return ListView.builder(
                itemCount: provider.clients.length,
                itemBuilder: (_, index) {
                  final client = provider.clients[index];
                  return ListTile(
                    title: Text(client.nomComplet),
                    subtitle: Text(client.telephone),
                    onTap: () async {
                      if (_creatingOrder) return;
                      setState(() => _creatingOrder = true);
                      Navigator.pop(ctx);
                      final montant = quantite * prix;
                      final ok = await context.read<CommandesProvider>().creerCommande({
                        'clientId': client.id,
                        if (bandeId != null && bandeId.isNotEmpty) 'bandeId': bandeId,
                        'produits': [
                          {'nom': produitNom, 'quantite': quantite, 'prixUnitaire': prix}
                        ],
                        'montantTotal': montant,
                      });
                      if (mounted) setState(() => _creatingOrder = false);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(ok ? 'Commande créée' : 'Erreur création commande')),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              final newClientId = await _showQuickAddClientDialog();
              if (!mounted) return;
              if (newClientId != null && newClientId.isNotEmpty) {
                final montant = quantite * prix;
                final ok = await context.read<CommandesProvider>().creerCommande({
                  'clientId': newClientId,
                  if (bandeId != null && bandeId.isNotEmpty) 'bandeId': bandeId,
                  'produits': [
                    {'nom': produitNom, 'quantite': quantite, 'prixUnitaire': prix}
                  ],
                  'montantTotal': montant,
                });
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(ok ? 'Commande créée avec le nouveau client' : 'Client créé mais commande non enregistrée')),
                );
              } else {
                context.read<ClientsProvider>().chargerClients();
              }
            },
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Nouveau client'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        ],
      ),
    );
  }

  Future<String?> _showQuickAddClientDialog() async {
    final rootContext = context;
    final prenom = TextEditingController();
    final nom = TextEditingController();
    final telephone = TextEditingController();
    final email = TextEditingController();
    final adresse = TextEditingController();
    final activite = TextEditingController();
    final entreprise = TextEditingController();
    String typeClient = 'particulier';
    String? createdClientId;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Nouveau client'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: prenom, decoration: const InputDecoration(labelText: 'Prénom *')),
                TextField(controller: nom, decoration: const InputDecoration(labelText: 'Nom *')),
                InternationalPhoneField(controller: telephone, labelText: 'Téléphone *'),
                TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
                TextField(controller: adresse, decoration: const InputDecoration(labelText: 'Adresse *')),
                DropdownButtonFormField<String>(
                  initialValue: typeClient,
                  items: const [
                    DropdownMenuItem(value: 'particulier', child: Text('Particulier')),
                    DropdownMenuItem(value: 'pro', child: Text('Professionnel (Pro)')),
                  ],
                  onChanged: (v) => setDialogState(() => typeClient = v ?? 'particulier'),
                  decoration: const InputDecoration(labelText: 'Type client *'),
                ),
                TextField(
                  controller: activite,
                  decoration: const InputDecoration(labelText: 'Activité / commentaire *'),
                  maxLines: 2,
                ),
                TextField(controller: entreprise, decoration: const InputDecoration(labelText: 'Entreprise')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                if (_creatingClient) return;
                if (prenom.text.trim().isEmpty ||
                    nom.text.trim().isEmpty ||
                    adresse.text.trim().isEmpty ||
                    activite.text.trim().isEmpty) {
                  return;
                }
                if (!isValidInternationalPhone(telephone.text.trim())) {
                  ScaffoldMessenger.of(rootContext).showSnackBar(
                    const SnackBar(content: Text('Téléphone invalide. Exemple: +221 77 12 34 56')),
                  );
                  return;
                }
                setState(() => _creatingClient = true);
                final clientsProvider = rootContext.read<ClientsProvider>();
                final navigator = Navigator.of(dialogContext);
                final messenger = ScaffoldMessenger.of(rootContext);
                final newClientId = await clientsProvider.ajouterClientEtRetourId({
                  'prenom': prenom.text.trim(),
                  'nom': nom.text.trim(),
                  'telephone': telephone.text.trim(),
                  'email': email.text.trim(),
                  'adresse': adresse.text.trim(),
                  'typeClient': typeClient,
                  'commentaireActivite': activite.text.trim(),
                  if (entreprise.text.trim().isNotEmpty) 'entreprise': entreprise.text.trim(),
                  'statut': 'prospect',
                });
                final ok = newClientId != null && newClientId.isNotEmpty;
                if (ok) {
                  createdClientId = newClientId;
                }
                if (mounted) setState(() => _creatingClient = false);
                navigator.pop();
                messenger.showSnackBar(
                  SnackBar(content: Text(ok ? 'Client ajouté' : 'Erreur création client')),
                );
              },
              child: const Text('Créer'),
            ),
          ],
        ),
      ),
    );

    return createdClientId;
  }

  void _showAjouterCommentaireCommandeDialog(String commandeId) {
    final commentaireController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Commentaire commande'),
        content: TextField(
          controller: commentaireController,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Commentaire',
            hintText: 'Saisir un échange client...',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () {
              if (commentaireController.text.trim().isEmpty) return;
              Navigator.pop(ctx);
              context.read<CommandesProvider>().ajouterCommentaire(commandeId, commentaireController.text.trim());
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
  }

  /// Correction d'une commande payée (erreur de saisie) : quantité et prix ; l'effectif de la bande suit.
  void _showCorrectionCommandeDialog(Commande commande) {
    final rootContext = context;
    final p = commande.produits.isNotEmpty ? commande.produits.first : null;
    final nomCtrl = TextEditingController(text: p?.nom ?? '');
    final quantiteCtrl = TextEditingController(text: '${p?.quantite ?? 0}');
    final prixCtrl = TextEditingController(text: formatAmount(p?.prixUnitaire ?? 0).replaceAll(',00', ''));

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Corriger la commande payée'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                (commande.bandeId ?? '').isEmpty
                    ? 'Le montant encaissé en Finance sera mis à jour.'
                    : 'Le montant encaissé et l’effectif de la bande ${commande.bandeNom} seront mis à jour.',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              TextField(controller: nomCtrl, decoration: const InputDecoration(labelText: 'Produit')),
              NumberField(controller: quantiteCtrl, label: 'Quantité (nombre de sujets)', decimal: false),
              NumberField(controller: prixCtrl, label: 'Prix unitaire (FCFA)'),
              TotalCommandeApercu(quantite: quantiteCtrl, prix: prixCtrl),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Annuler')),
          AsyncButton(
            label: const Text('Corriger'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(rootContext);
              final navigator = Navigator.of(dialogContext);
              final provider = rootContext.read<CommandesProvider>();
              final bandes = rootContext.read<BandesProvider>();
              final quantite = parseInteger(quantiteCtrl.text) ?? 0;
              final prix = parseAmount(prixCtrl.text) ?? 0;
              if (commande.id == null || nomCtrl.text.trim().isEmpty || quantite <= 0 || prix <= 0) {
                messenger.showSnackBar(const SnackBar(content: Text('Renseigne un produit, une quantité et un prix valides')));
                return;
              }
              final ok = await provider.corrigerCommande(commande.id!, {
                'produits': [
                  {'nom': nomCtrl.text.trim(), 'quantite': quantite, 'prixUnitaire': prix}
                ],
                'montantTotal': quantite * prix,
              });
              if ((commande.bandeId ?? '').isNotEmpty) await bandes.chargerBandesActives();
              if (!mounted) return;
              if (ok) navigator.pop();
              messenger.showSnackBar(
                SnackBar(content: Text(ok ? 'Commande corrigée' : 'Correction impossible : ${provider.lastError ?? ''}')),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showModifierCommandeDialog(Commande commande) {
    final rootContext = context;
    final produitPrincipal = commande.produits.isNotEmpty ? commande.produits.first : null;
    final nomProduitCtrl = TextEditingController(text: produitPrincipal?.nom ?? '');
    final quantiteCtrl = TextEditingController(text: (produitPrincipal?.quantite ?? 0).toString());
    final prixCtrl = TextEditingController(text: (produitPrincipal?.prixUnitaire ?? 0).toStringAsFixed(2));
    final notesCtrl = TextEditingController(text: commande.notes);
    DateTime? dateLivraison = commande.dateLivraison;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Modifier commande'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nomProduitCtrl,
                  decoration: const InputDecoration(labelText: 'Nom du produit *'),
                ),
                NumberField(controller: quantiteCtrl, label: 'Quantité (nombre de sujets) *', decimal: false),
                NumberField(controller: prixCtrl, label: 'Prix unitaire (FCFA) *'),
                TotalCommandeApercu(quantite: quantiteCtrl, prix: prixCtrl),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Date de livraison'),
                  subtitle: Text(dateLivraison == null ? '-' : DateFormat('dd/MM/yyyy').format(dateLivraison!)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final picked = await showIsoDatePicker(
                      context: dialogContext,
                      initialDate: dateLivraison ?? DateTime.now(),
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setDialogState(() => dateLivraison = picked);
                    }
                  },
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setDialogState(() => dateLivraison = null),
                    icon: const Icon(Icons.clear),
                    label: const Text('Effacer la date'),
                  ),
                ),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annuler'),
            ),
            AsyncButton(
              label: const Text('Enregistrer'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(rootContext);
                final navigator = Navigator.of(dialogContext);

                final nomProduit = nomProduitCtrl.text.trim();
                final quantite = parseInteger(quantiteCtrl.text) ?? 0;
                final prix = _parseDecimal(prixCtrl.text);
                if (commande.id == null || commande.id!.isEmpty) {
                  messenger.showSnackBar(const SnackBar(content: Text('Commande invalide')));
                  return;
                }
                if (nomProduit.isEmpty || quantite <= 0 || prix <= 0) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Renseigne un produit, une quantité et un prix valides')),
                  );
                  return;
                }

                final payload = {
                  'produits': [
                    {'nom': nomProduit, 'quantite': quantite, 'prixUnitaire': prix}
                  ],
                  'montantTotal': quantite * prix,
                  'dateLivraison': dateLivraison?.toIso8601String(),
                  'notes': notesCtrl.text.trim(),
                };

                final ok = await rootContext.read<CommandesProvider>().mettreAJourCommande(commande.id!, payload);
                if (!mounted) return;
                navigator.pop();
                messenger.showSnackBar(
                  SnackBar(content: Text(ok ? 'Commande modifiée' : 'Erreur modification commande')),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showAjouterLivraisonDialog(Commande commande) {
    DateTime datePrevue = DateTime.now();
    DateTime? dateReelle;
    String statut = 'planifiee';
    final fraisCtrl = TextEditingController();
    final commentairesCtrl = TextEditingController();

    Future<void> choisirDatePrevue(StateSetter setDialogState) async {
      final picked = await showIsoDatePicker(
        context: context,
        initialDate: datePrevue,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (picked != null) {
        setDialogState(() => datePrevue = picked);
      }
    }

    Future<void> choisirDateReelle(StateSetter setDialogState) async {
      final picked = await showIsoDatePicker(
        context: context,
        initialDate: dateReelle ?? datePrevue,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (picked != null) {
        setDialogState(() => dateReelle = picked);
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Ajouter une livraison'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Date livraison prévue *'),
                  subtitle: Text(DateFormat('dd/MM/yyyy').format(datePrevue)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () => choisirDatePrevue(setDialogState),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Date livraison réelle'),
                  subtitle: Text(dateReelle == null ? '-' : DateFormat('dd/MM/yyyy').format(dateReelle!)),
                  trailing: const Icon(Icons.event_available),
                  onTap: () => choisirDateReelle(setDialogState),
                ),
                DropdownButtonFormField<String>(
                  initialValue: statut,
                  decoration: const InputDecoration(labelText: 'Statut livraison'),
                  items: const [
                    DropdownMenuItem(value: 'planifiee', child: Text('Planifiée')),
                    DropdownMenuItem(value: 'en_cours', child: Text('En cours')),
                    DropdownMenuItem(value: 'livree', child: Text('Livrée')),
                    DropdownMenuItem(value: 'annulee', child: Text('Annulée')),
                  ],
                  onChanged: (value) => setDialogState(() => statut = value ?? 'planifiee'),
                ),
                TextField(
                  controller: fraisCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Frais de livraison'),
                ),
                TextField(
                  controller: commentairesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Commentaires'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await context.read<CommandesProvider>().ajouterLivraison(commande.id!, {
                  'dateLivraisonPrevue': datePrevue.toIso8601String(),
                  'dateLivraisonReelle': dateReelle?.toIso8601String(),
                  'statutLivraison': statut,
                  'fraisLivraison': _parseDecimal(fraisCtrl.text),
                  'commentaires': commentairesCtrl.text.trim(),
                });
              },
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );

  }
}
