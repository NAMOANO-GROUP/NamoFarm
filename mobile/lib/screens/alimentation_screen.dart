import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/bande.dart';
import 'bandes/saisie_suivi_dialog.dart';
import '../providers/bandes_provider.dart';
import '../services/api_service.dart';
import '../widgets/iso_calendar_picker.dart';
import '../widgets/number_field.dart';
import '../utils/number_input.dart';

class AlimentationScreen extends StatefulWidget {
  final Bande bande;

  const AlimentationScreen({super.key, required this.bande});

  @override
  State<AlimentationScreen> createState() => _AlimentationScreenState();
}

class _AlimentationScreenState extends State<AlimentationScreen> {
  DateTime _date = DateTime.now();
  final TextEditingController _alimentationCtrl = TextEditingController();
  final TextEditingController _eauCtrl = TextEditingController();
  final TextEditingController _obsCtrl = TextEditingController();
  bool _loading = false;
  List<Map<String, dynamic>> _historique = [];
  bool _showHistory = false;
  List<Map<String, dynamic>> _stocksAliment = [];
  String? _selectedAlimentStockId;

  @override
  void initState() {
    super.initState();
    _loadStocks();
    _chargerHistorique();
  }

  @override
  void dispose() {
    _alimentationCtrl.dispose();
    _eauCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStocks() async {
    try {
      final data = await ApiService.getStocks();
      if (!mounted) return;

      final normalized = data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final aliments = normalized.where((s) => (s['categorie'] ?? '').toString() == 'aliment').toList();

      setState(() {
        _stocksAliment = aliments;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _stocksAliment = [];
        _selectedAlimentStockId = null;
      });
    }
  }

  String _stockNameById(String? id) {
    if (id == null || id.isEmpty) return '';
    for (final s in _stocksAliment) {
      if (s['_id']?.toString() == id) {
        return (s['nom'] ?? '').toString();
      }
    }
    return '';
  }

  // Dernier aliment utilisé sur cette bande (rappel uniquement, jamais présélectionné).
  String get _dernierAlimentUtilise {
    if (_historique.isEmpty) return '';
    return (_historique.first['alimentationType'] ?? '').toString();
  }

  Future<bool> _confirmerSaisie(double kg) async {
    final stock = _stocksAliment.firstWhere(
      (s) => s['_id']?.toString() == _selectedAlimentStockId,
      orElse: () => <String, dynamic>{},
    );
    final nom = (stock['nom'] ?? '').toString();
    final unite = (stock['unite'] ?? 'kg').toString();
    final dispo = (stock['quantiteActuelle'] as num?)?.toDouble() ?? 0;
    final age = DateUtils.dateOnly(_date).difference(DateUtils.dateOnly(widget.bande.dateOuverture)).inDays;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer l’aliment'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Bande : ${widget.bande.nom} (J$age)'),
            const SizedBox(height: 8),
            Text(nom, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('${kg.toStringAsFixed(2)} $unite seront retirés du stock.'),
            Text('Stock restant : ${(dispo - kg).toStringAsFixed(2)} $unite'),
            if (_dernierAlimentUtilise.isNotEmpty && _dernierAlimentUtilise != nom) ...[
              const SizedBox(height: 10),
              Text(
                'Attention : le dernier aliment utilisé sur cette bande était « $_dernierAlimentUtilise ».',
                style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Corriger')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmer')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _chargerHistorique() async {
    try {
      final data = await ApiService.getSuivis(widget.bande.id!);
      if (!mounted) return;
      final all = data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((row) => (row['alimentationKg'] as num? ?? 0) > 0)
          .toList();
      all.sort((a, b) => DateTime.tryParse((b['date'] ?? '').toString())
          .toString()
          .compareTo(DateTime.tryParse((a['date'] ?? '').toString()).toString()));
      setState(() => _historique = all);
    } catch (_) {
      if (!mounted) return;
      setState(() => _historique = []);
    }
  }

  Future<void> _enregistrer() async {
    final alimentation = parseAmount(_alimentationCtrl.text) ?? 0;
    final observations = _obsCtrl.text.trim();
    if (alimentation <= 0 || observations.isEmpty || _selectedAlimentStockId == null || _selectedAlimentStockId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Renseigne les champs obligatoires: alimentation, type et observations')),
      );
      return;
    }

    if (!await _confirmerSaisie(alimentation) || !mounted) return;

    setState(() => _loading = true);
    final ok = await context.read<BandesProvider>().ajouterSuivi(widget.bande.id!, {
      'date': _date.toIso8601String(),
      'alimentationKg': alimentation,
      'alimentationStockId': _selectedAlimentStockId,
      'alimentationType': _stockNameById(_selectedAlimentStockId),
      'mortaliteJour': 0,
      'eauLitres': parseAmount(_eauCtrl.text) ?? 0,
      'observations': observations,
    });

    if (!mounted) return;
    setState(() => _loading = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Suivi alimentation enregistré' : 'Erreur enregistrement suivi alimentation')),
    );
    if (ok) {
      _alimentationCtrl.clear();
      _eauCtrl.clear();
      _obsCtrl.clear();
      setState(() => _selectedAlimentStockId = null);
      await _loadStocks();
      await _chargerHistorique();
    }
  }

  Future<void> _modifierSaisie(Map<String, dynamic> row) async {
    final changed = await showModifierSaisieDepuisLigne(context, widget.bande.id!, row);
    if (changed && mounted) {
      await _loadStocks();
      await _chargerHistorique();
    }
  }

  Future<void> _modifierAliment(Map<String, dynamic> row) async {
    final suiviId = (row['_id'] ?? row['id'] ?? '').toString();
    final currentStockId = (row['alimentationStockId'] ?? '').toString();
    if (suiviId.isEmpty || currentStockId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ce relevé ancien ne peut pas être réaffecté automatiquement.')),
      );
      return;
    }

    final selectedId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Corriger le type d’aliment'),
        content: DropdownButtonFormField<String>(
          initialValue: _stocksAliment.any((s) => s['_id']?.toString() == currentStockId)
              ? currentStockId
              : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Stock alimentaire'),
          items: _stocksAliment.map((stock) {
            final id = stock['_id']?.toString() ?? '';
            final name = (stock['nom'] ?? 'Aliment').toString();
            return DropdownMenuItem<String>(
              value: id,
              child: Text(name, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
          onChanged: (value) {
            if (value != null) Navigator.pop(dialogContext, value);
          },
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Annuler')),
        ],
      ),
    );
    if (selectedId == null || selectedId == currentStockId || !mounted) return;

    final error = await context.read<BandesProvider>().modifierStockSuiviAlimentation(
          widget.bande.id!,
          suiviId,
          selectedId,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error == null ? 'Type d’aliment corrigé' : 'Erreur: $error')),
    );
    if (error == null) {
      await _loadStocks();
      await _chargerHistorique();
    }
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('dd/MM/yyyy');

    return Scaffold(
      appBar: AppBar(title: Text('Alimentation - ${widget.bande.nom}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Enregistrer le suivi alimentation', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          ListTile(
            title: const Text('Date du suivi'),
            subtitle: Text(df.format(_date)),
            trailing: const Icon(Icons.calendar_today),
            onTap: () async {
              final d = await showIsoDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2000),
                lastDate: DateTime.now().add(const Duration(days: 30)),
              );
              if (d != null) setState(() => _date = d);
            },
          ),
          NumberField(
            controller: _alimentationCtrl,
            label: 'Alimentation (kg) *',
          ),
          DropdownButtonFormField<String>(
            initialValue: _selectedAlimentStockId,
            items: _stocksAliment
                .map(
                  (s) => DropdownMenuItem<String>(
                    value: s['_id']?.toString(),
                    child: Text('${s['nom']} (${s['quantiteActuelle']} ${s['unite']})'),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _selectedAlimentStockId = v),
            decoration: InputDecoration(
              labelText: 'Type d\'alimentation *',
              hintText: 'Choisir le stock d’aliment',
              helperText: _dernierAlimentUtilise.isEmpty ? null : 'Dernier utilisé : $_dernierAlimentUtilise',
            ),
          ),
          TextField(
            controller: _obsCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Observations *'),
          ),
          NumberField(
            controller: _eauCtrl,
            label: 'Eau (litres) (optionnel)',
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _loading ? null : _enregistrer,
            icon: const Icon(Icons.save),
            label: Text(_loading ? 'Enregistrement...' : 'Enregistrer'),
          ),
          const SizedBox(height: 20),
          if (_historique.isEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Historique alimentation', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Aucun suivi alimentation enregistré'),
                  ),
                ),
              ],
            )
          else
            Card(
              child: ExpansionTile(
                initiallyExpanded: _showHistory,
                onExpansionChanged: (expanded) => setState(() => _showHistory = expanded),
                leading: const Icon(Icons.history),
                title: Text('Historique alimentation (${_historique.length})'),
                children: _historique.map((row) {
                  final date = row['date'] != null ? DateTime.tryParse(row['date'].toString()) : null;
                  final stockName = (row['alimentationType'] ?? '').toString();
                  return ListTile(
                    leading: const Icon(Icons.restaurant),
                    title: Text('${row['alimentationKg']} kg • ${stockName.isNotEmpty ? stockName : 'Aliment'}'),
                    subtitle: Text(
                      '${date != null ? df.format(date) : '-'} • Eau: ${(row['eauLitres'] ?? 0).toString()} L${(row['observations'] ?? '').toString().isNotEmpty ? ' • ${row['observations']}' : ''}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Modifier (quantité, eau, date, observations)',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _modifierSaisie(row),
                        ),
                        IconButton(
                          tooltip: 'Changer le type d’aliment',
                          icon: const Icon(Icons.swap_horiz),
                          onPressed: () => _modifierAliment(row),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}
