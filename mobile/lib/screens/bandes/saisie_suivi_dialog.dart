import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/bande.dart';
import '../../providers/bandes_provider.dart';
import '../../utils/finance.dart';
import '../../utils/number_input.dart';
import '../../widgets/iso_calendar_picker.dart';
import '../../widgets/number_field.dart';

String _nombre(double v) => v == 0 ? '' : montantSaisie(v);

double? _decimal(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

/// Saisie construite à partir d'une ligne d'historique (`_id` ou `id`).
SuiviJournalier saisieDepuisLigne(Map<String, dynamic> row) =>
    SuiviJournalier.fromJson({...row, '_id': (row['_id'] ?? row['id'])?.toString()});

/// Saisie complète depuis le serveur : une ligne d'historique (poids, climat) n'en montre qu'une partie,
/// alors qu'une même saisie peut aussi porter des morts ou de l'aliment.
Future<SuiviJournalier> saisieComplete(BandesProvider provider, String bandeId, Map<String, dynamic> row) async {
  final partielle = saisieDepuisLigne(row);
  final tous = await provider.getSuivis(bandeId);
  for (final e in tous.whereType<Map>()) {
    if ((e['_id'] ?? '').toString() == partielle.id) return SuiviJournalier.fromJson(Map<String, dynamic>.from(e));
  }
  throw StateError('Saisie introuvable. Actualisez l’historique avant de réessayer.');
}

Future<bool> showModifierSaisieDepuisLigne(BuildContext context, String bandeId, Map<String, dynamic> row) async {
  return showModifierSaisieDialog(context, bandeId, saisieDepuisLigne(row));
}

/// Corriger ou supprimer une saisie du suivi (poids, alimentation, mortalité, climat).
/// Seuls les champs présents dans la saisie sont proposés. Renvoie true si quelque chose a changé.
Future<bool> showModifierSaisieDialog(BuildContext context, String bandeId, SuiviJournalier s) async {
  if (s.id == null || s.id!.isEmpty) return false;
  late final SuiviJournalier complete;
  try {
    complete = await saisieComplete(context.read<BandesProvider>(), bandeId, {'_id': s.id, 'date': s.date.toIso8601String()});
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Impossible de charger la saisie : $e')));
    }
    return false;
  }
  if (!context.mounted) return false;
  if (complete.revision == null || complete.revision!.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Version de la saisie indisponible : actualisez l’application.')));
    return false;
  }
  final r = await showDialog<bool>(context: context, builder: (_) => _SaisieDialog(bandeId: bandeId, saisie: complete));
  return r == true;
}

class _SaisieDialog extends StatefulWidget {
  final String bandeId;
  final SuiviJournalier saisie;

  const _SaisieDialog({required this.bandeId, required this.saisie});

  @override
  State<_SaisieDialog> createState() => _SaisieDialogState();
}

class _SaisieDialogState extends State<_SaisieDialog> {
  late DateTime _date = widget.saisie.date.toLocal();
  late final _morts = TextEditingController(text: widget.saisie.mortaliteJour == 0 ? '' : '${widget.saisie.mortaliteJour}');
  late final _aliment = TextEditingController(text: _nombre(widget.saisie.alimentationKg));
  late final _eau = TextEditingController(text: _nombre(widget.saisie.eauLitres));
  late final _poids = TextEditingController(text: _nombre(widget.saisie.poidsMotenG));
  late final _temp = TextEditingController(text: widget.saisie.temperature == 0 ? '' : '${widget.saisie.temperature}');
  late final _hum = TextEditingController(text: widget.saisie.humidite == 0 ? '' : '${widget.saisie.humidite}');
  late final _obs = TextEditingController(text: widget.saisie.observations);
  bool _envoi = false;

  SuiviJournalier get _s => widget.saisie;
  bool get _aMort => _s.mortaliteJour > 0;
  bool get _aAliment => _s.alimentationKg > 0 || _s.eauLitres > 0;
  bool get _aPoids => _s.poidsMotenG > 0;
  bool get _aClimat => _s.temperature != 0 || _s.humidite != 0;

  @override
  void dispose() {
    for (final c in [_morts, _aliment, _eau, _poids, _temp, _hum, _obs]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _titre {
    if (_aMort) return 'Modifier la mortalité';
    if (_aAliment) return 'Modifier l’alimentation';
    if (_aPoids) return 'Modifier la pesée';
    if (_aClimat) return 'Modifier le relevé climat';
    return 'Modifier la saisie';
  }

  Future<void> _choisirDate() async {
    final d = await showIsoDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    // On garde l'heure de la saisie d'origine.
    if (d != null) setState(() => _date = DateTime(d.year, d.month, d.day, _date.hour, _date.minute));
  }

  Map<String, dynamic>? _modifs() {
    final m = <String, dynamic>{'revision': _s.revision, 'date': _date.toUtc().toIso8601String(), 'observations': _obs.text.trim()};
    if (_aMort) {
      final n = parseInteger(_morts.text);
      if (n == null || n <= 0) return _erreur('Le nombre de morts doit être supérieur à 0');
      m['mortaliteJour'] = n;
    }
    if (_aAliment) {
      final kg = parseAmount(_aliment.text) ?? 0;
      if (_s.alimentationKg > 0 && kg <= 0) return _erreur('La quantité d’aliment doit être supérieure à 0');
      m['alimentationKg'] = kg;
      m['eauLitres'] = parseAmount(_eau.text) ?? 0;
    }
    if (_aPoids) {
      final g = parseAmount(_poids.text) ?? 0;
      if (g <= 0) return _erreur('Le poids moyen doit être supérieur à 0');
      m['poidsMotenG'] = g;
    }
    if (_aClimat) {
      m['temperature'] = _decimal(_temp.text) ?? 0;
      m['humidite'] = _decimal(_hum.text) ?? 0;
    }
    return m;
  }

  Null _erreur(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    return null;
  }

  Future<void> _enregistrer() async {
    final modifs = _modifs();
    if (modifs == null) return;
    setState(() => _envoi = true);
    final erreur = await context.read<BandesProvider>().modifierSaisieSuivi(widget.bandeId, _s.id!, modifs);
    if (!mounted) return;
    setState(() => _envoi = false);
    if (erreur != null) {
      _erreur('Erreur : $erreur');
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saisie corrigée')));
    Navigator.pop(context, true);
  }

  Future<void> _supprimer() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer cette saisie ?'),
        content: Text([
          if (_aMort) 'Les ${_s.mortaliteJour} mort(s) seront rendus à l’effectif de la bande.',
          if (_s.alimentationKg > 0) 'L’aliment sera remis en stock.',
          if (_s.eauLitres > 0) 'La consommation d’eau sera supprimée.',
          if (_aPoids) 'Le relevé de poids sera supprimé.',
          if (_aClimat) 'Le relevé de température et d’humidité sera supprimé.',
          'Cette action est irréversible.',
        ].join('\n')),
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
    setState(() => _envoi = true);
    final r = await context.read<BandesProvider>().supprimerSaisieSuivi(widget.bandeId, _s.id!, _s.revision!);
    if (!mounted) return;
    setState(() => _envoi = false);
    if (r.erreur != null) {
      _erreur('Erreur : ${r.erreur}');
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(r.stockInchange
          ? 'Saisie supprimée. L’aliment n’a pas pu être remis en stock automatiquement : corrigez le stock.'
          : 'Saisie supprimée'),
    ));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final espace = const SizedBox(height: 8);
    return AlertDialog(
      title: Text(_titre),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Date'),
                subtitle: Text(DateFormat('dd/MM/yyyy').format(_date)),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: _choisirDate,
              ),
              if (_aMort) ...[
                NumberField(key: const ValueKey('saisie-morts'), controller: _morts, label: 'Nombre de morts', decimal: false),
                espace,
              ],
              if (_aAliment) ...[
                NumberField(key: const ValueKey('saisie-aliment'), controller: _aliment, label: 'Aliment (kg)', helperText: _s.alimentationType.isEmpty ? null : _s.alimentationType),
                NumberField(controller: _eau, label: 'Eau (litres)'),
                espace,
              ],
              if (_aPoids) ...[
                NumberField(key: const ValueKey('saisie-poids'), controller: _poids, label: 'Poids moyen (g)'),
                espace,
              ],
              if (_aClimat) ...[
                TextField(
                  controller: _temp,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Température (°C)'),
                ),
                TextField(
                  controller: _hum,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Humidité (%)'),
                ),
                espace,
              ],
              TextField(
                key: const ValueKey('saisie-observations'),
                controller: _obs,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Observations'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _envoi ? null : _supprimer,
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Supprimer'),
        ),
        TextButton(onPressed: _envoi ? null : () => Navigator.pop(context, false), child: const Text('Annuler')),
        FilledButton(onPressed: _envoi ? null : _enregistrer, child: const Text('Enregistrer')),
      ],
    );
  }
}
