import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../utils/money_format.dart';
import '../../widgets/premium.dart';

abstract class ComptaApi {
  Future<dynamic> lire(String chemin, [Map<String, String>? query]);
  Future<dynamic> envoyer(String chemin, Map<String, dynamic> data, {bool modifier = false});
  Future<List<int>> pdf(String factureId);
}

class ComptaApiServeur implements ComptaApi {
  const ComptaApiServeur();
  @override
  Future<dynamic> lire(String chemin, [Map<String, String>? query]) => ApiService.lireCompta(chemin, query);
  @override
  Future<dynamic> envoyer(String chemin, Map<String, dynamic> data, {bool modifier = false}) =>
      ApiService.envoyerCompta(chemin, data, modifier: modifier);
  @override
  Future<List<int>> pdf(String factureId) => ApiService.downloadBytes('/comptabilite/factures/$factureId/pdf');
}

double nombre(Object? value) => double.tryParse('${value ?? 0}') ?? 0;

String montant(Object? value) => formatAmountFcfa(nombre(value));

List<Map<String, dynamic>> liste(Object? value) =>
    ((value as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

String dateFr(Object? value) {
  final s = '${value ?? ''}';
  return s.length < 10 ? s : s.substring(0, 10).split('-').reversed.join('/');
}

String isoJour(DateTime d) => d.toIso8601String().substring(0, 10);

String messageErreur(Object e) => e.toString().replaceFirst('Exception: ', '');

void annoncer(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}

/// Exécute une action et affiche son résultat ; renvoie vrai en cas de réussite.
Future<bool> executer(BuildContext context, Future<void> Function() action, {String? succes}) async {
  try {
    await action();
    if (context.mounted && succes != null) annoncer(context, succes);
    return true;
  } catch (e) {
    if (context.mounted) annoncer(context, messageErreur(e));
    return false;
  }
}

Future<bool> confirmer(BuildContext context, String titre, String message, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titre),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Retour')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

enum TypeChamp { texte, nombre, date, choix, oui }

class Champ {
  final String cle, libelle;
  final Object? valeur;
  final TypeChamp type;
  final Map<String, String> choix;
  const Champ(this.cle, this.libelle, {this.valeur, this.type = TypeChamp.texte, this.choix = const {}});
}

/// Formulaire simple ; renvoie les valeurs saisies, ou null si abandonné.
Future<Map<String, dynamic>?> formulaire(BuildContext context, String titre, List<Champ> champs, {String? aide}) =>
    showDialog<Map<String, dynamic>>(context: context, builder: (_) => _Formulaire(titre, champs, aide));

class _Formulaire extends StatefulWidget {
  final String titre;
  final List<Champ> champs;
  final String? aide;
  const _Formulaire(this.titre, this.champs, this.aide);
  @override
  State<_Formulaire> createState() => _FormulaireState();
}

class _FormulaireState extends State<_Formulaire> {
  late final Map<String, dynamic> _valeurs = {
    for (final c in widget.champs) c.cle: c.type == TypeChamp.oui ? c.valeur == true : '${c.valeur ?? ''}',
  };

  Widget _champ(Champ c) {
    switch (c.type) {
      case TypeChamp.oui:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c.libelle),
          value: _valeurs[c.cle] as bool,
          onChanged: (v) => setState(() => _valeurs[c.cle] = v),
        );
      case TypeChamp.choix:
        return DropdownButtonFormField<String>(
          initialValue: _valeurs[c.cle] as String,
          isExpanded: true,
          decoration: InputDecoration(labelText: c.libelle),
          items: [
            for (final e in c.choix.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => _valeurs[c.cle] = v,
        );
      case TypeChamp.date:
        final valeur = _valeurs[c.cle] as String;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c.libelle),
          subtitle: Text(valeur.isEmpty ? 'Choisir' : dateFr(valeur)),
          trailing: valeur.isEmpty
              ? const Icon(Icons.calendar_today_outlined)
              : IconButton(
                  tooltip: 'Effacer la date',
                  icon: const Icon(Icons.clear),
                  onPressed: () => setState(() => _valeurs[c.cle] = ''),
                ),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: DateTime.tryParse(valeur) ?? DateTime.now(),
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (d != null && mounted) setState(() => _valeurs[c.cle] = isoJour(d));
          },
        );
      case TypeChamp.texte:
      case TypeChamp.nombre:
        return TextFormField(
          initialValue: _valeurs[c.cle] as String,
          keyboardType: c.type == TypeChamp.nombre ? const TextInputType.numberWithOptions(decimal: true) : null,
          decoration: InputDecoration(labelText: c.libelle),
          onChanged: (v) => _valeurs[c.cle] = v,
        );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titre),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.aide != null) Bandeau(widget.aide!),
              for (final c in widget.champs) Padding(padding: const EdgeInsets.only(top: 12), child: _champ(c)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
          FilledButton(
            onPressed: () => Navigator.pop(context, <String, dynamic>{
              for (final c in widget.champs)
                c.cle: c.type == TypeChamp.nombre
                    ? double.tryParse((_valeurs[c.cle] as String).replaceAll(RegExp(r'\s'), '').replaceAll(',', '.'))
                    : _valeurs[c.cle],
            }),
            child: const Text('Enregistrer'),
          ),
        ],
      );
}

/// Libellés à gauche et colonnes de montants alignées (devise rappelée dans l'en-tête).
class TableauComptable extends StatelessWidget {
  final String titre;
  final List<String> colonnes;

  /// (libellé, un montant par colonne, action au toucher) ; un montant nul reste vide.
  final List<(String, List<Object?>, VoidCallback?)> lignes;
  final List<Object?>? total;
  const TableauComptable({super.key, required this.titre, required this.colonnes, required this.lignes, this.total});

  static String _chiffre(Object? v) => montant(v).replaceAll(' FCFA', '');

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final theme = Theme.of(context);
        // Sur écran étroit, un texte un peu plus petit garde tous les montants à la même taille.
        final etroit = c.maxWidth < 420;
        // Très étroit ou texte agrandi : les montants passent sous le libellé.
        final empile = colonnes.length > 1 && c.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 270;
        final cliquable = lignes.any((l) => l.$3 != null);
        final largeur = empile
            ? (c.maxWidth - (cliquable ? 18 : 0)) / colonnes.length
            : (c.maxWidth * (colonnes.length > 1 ? 0.31 : 0.4)).clamp(64.0, 150.0);
        Widget rangee(String libelle, List<String> valeurs, {TextStyle? style, VoidCallback? action}) {
          final montants = [
            for (final v in valeurs)
              Container(
                width: largeur,
                padding: const EdgeInsets.only(left: 6),
                alignment: Alignment.topRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(v,
                      style: (style ?? const TextStyle()).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ),
            if (cliquable) SizedBox(width: 18, child: action == null ? null : const Icon(Icons.chevron_right, size: 18)),
          ];
          final contenu = Padding(
            padding: EdgeInsets.symmetric(vertical: action == null ? 5 : 10),
            child: empile
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(libelle, style: style),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: montants),
                  ])
                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Text(libelle, style: style)),
                    ...montants,
                  ]),
          );
          return action == null ? contenu : InkWell(onTap: action, child: contenu);
        }

        final tableau = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          rangee(titre, [for (final col in colonnes) '$col (FCFA)'],
              style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const Divider(height: 1),
          for (final (libelle, valeurs, action) in lignes)
            rangee(libelle, [for (final v in valeurs) nombre(v) == 0 ? '' : _chiffre(v)], action: action),
          if (total != null) ...[
            const Divider(height: 1),
            rangee('Total', [for (final v in total!) _chiffre(v)], style: const TextStyle(fontWeight: FontWeight.w800)),
          ],
        ]);
        return etroit ? DefaultTextStyle.merge(style: const TextStyle(fontSize: 12.5), child: tableau) : tableau;
      });
}

/// Chargement, erreur avec « Réessayer », puis contenu rafraîchissable.
class Chargeur extends StatefulWidget {
  final Future<dynamic> Function() charger;
  final List<Widget> Function(BuildContext context, dynamic donnees, Future<void> Function() recharger) contenu;
  const Chargeur({super.key, required this.charger, required this.contenu});
  @override
  State<Chargeur> createState() => _ChargeurState();
}

class _ChargeurState extends State<Chargeur> {
  dynamic _donnees;
  String? _erreur;
  bool _chargement = true;
  int _demande = 0;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final demande = ++_demande;
    if (mounted) setState(() => _erreur = null);
    try {
      final donnees = await widget.charger();
      if (mounted && demande == _demande) setState(() => _donnees = donnees);
    } catch (e) {
      if (mounted && demande == _demande) setState(() => _erreur = messageErreur(e));
    } finally {
      if (mounted && demande == _demande) setState(() => _chargement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_chargement) return const Center(child: CircularProgressIndicator());
    if (_erreur != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_erreur!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _charger, child: const Text('Réessayer')),
          ]),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _charger,
      child: PageListe(children: widget.contenu(context, _donnees, _charger)),
    );
  }
}
