import 'package:flutter/material.dart';

import '../../widgets/add_button.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/premium.dart';
import '../../widgets/status_pill.dart';
import 'compta_common.dart';

/// Journaux : brouillons à vérifier puis valider, écritures figées, écritures ignorées.
class EcrituresTab extends StatefulWidget {
  final ComptaApi api;
  const EcrituresTab({super.key, required this.api});
  @override
  State<EcrituresTab> createState() => _EcrituresTabState();
}

class _EcrituresTabState extends State<EcrituresTab> {
  static const _lot = 100;
  String _statut = 'brouillon';
  String _journal = '';
  int _affichees = _lot;

  Future<dynamic> _charger() async {
    final resultats = await Future.wait([widget.api.lire('/ecritures'), widget.api.lire('/plan')]);
    return {'ecritures': resultats[0], 'plan': resultats[1]};
  }

  Future<void> _proposer(Future<void> Function() recharger) async {
    Map? bilan;
    final ok = await executer(context, () async {
      bilan = await widget.api.envoyer('/ecritures/proposer', {}) as Map;
    });
    if (!ok || !mounted) return;
    final problemes = [...liste(bilan!['ecarts']), ...liste(bilan!['ignorees'])];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Propositions'),
        content: SingleChildScrollView(
          child: Text([
            '${bilan!['creees']} nouvelle(s), ${bilan!['modifiees']} actualisée(s), ${bilan!['supprimees']} retirée(s).',
            for (final p in problemes) '• ${p['libelle'] == null ? '' : '${p['libelle']} : '}${p['raison']}',
          ].join('\n\n')),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
      ),
    );
    await recharger();
  }

  Future<void> _action(String chemin, Map<String, dynamic> data, String succes, Future<void> Function() recharger) async {
    await executer(context, () => widget.api.envoyer(chemin, data), succes: succes);
    // Recharger même après un échec : la révision affichée peut être périmée.
    if (mounted) await recharger();
  }

  Future<void> _valider(List<Map<String, dynamic>> ecritures, Future<void> Function() recharger) async {
    // La numérotation suit l'ordre chronologique.
    final lot = ([...ecritures]..sort((a, b) => '${a['date_ecriture']}'.compareTo('${b['date_ecriture']}'))).take(500).toList();
    final ok = await confirmer(
      context,
      'Valider ${lot.length} écriture(s) ?',
      'Une écriture validée ne peut plus être modifiée. Une erreur se corrige par contre-passation.',
      'Confirmer',
    );
    if (!ok || !mounted) return;
    await _action('/ecritures/valider', {
      'ecritures': [for (final e in lot) {'id': e['id'], 'revision': e['revision']}],
    }, 'Écritures validées', recharger);
  }

  Future<void> _saisir(Map plan, Future<void> Function() recharger, [Map<String, dynamic>? existante]) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _SaisieEcriture(api: widget.api, plan: plan, existante: existante),
    );
    if (ok == true && mounted) await recharger();
  }

  Widget _carte(Map<String, dynamic> e, Map plan, Future<void> Function() recharger) {
    final statut = e['statut'];
    final theme = Theme.of(context);
    final discret = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return CarteP(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          StatusPill(label: '${(plan['journaux'] as Map)[e['journal']]}', color: Colors.teal),
          Text('${dateLongue(e['date_ecriture'])}${e['numero'] == null ? '' : ' · N° ${e['numero']}'}', style: discret),
        ]),
        const SizedBox(height: 8),
        Text('${e['libelle']}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        TableauComptable(
          titre: 'Compte',
          colonnes: const ['Débit', 'Crédit'],
          lignes: [
            for (final l in liste(e['lignes'])) ('${l['compte']} ${l['libelle'] ?? ''}', [l['debit'], l['credit']], null),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
          if (statut == 'brouillon') ...[
            TextButton(
              onPressed: () => _action('/ecritures/${e['id']}/ignorer', {'revision': e['revision']}, 'Écriture ignorée', recharger),
              child: const Text('Ignorer'),
            ),
            OutlinedButton(onPressed: () => _saisir(plan, recharger, e), child: const Text('Modifier')),
            FilledButton(onPressed: () => _valider([e], recharger), child: const Text('Valider')),
          ],
          if (statut == 'ignoree')
            OutlinedButton(
              onPressed: () => _action('/ecritures/${e['id']}/retablir', {'revision': e['revision']}, 'Écriture rétablie', recharger),
              child: const Text('Rétablir'),
            ),
          if (statut == 'validee')
            TextButton(
              onPressed: () => _action('/ecritures/${e['id']}/contrepasser', {}, 'Contre-passation ajoutée aux brouillons', recharger),
              child: const Text('Contre-passer'),
            ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Chargeur(
        charger: _charger,
        contenu: (context, donnees, recharger) {
          final plan = donnees['plan'] as Map;
          final filtrees = liste(donnees['ecritures'])
              .where((e) => e['statut'] == _statut && (_journal.isEmpty || e['journal'] == _journal))
              .toList();
          return [
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
              if (_statut == 'brouillon' && filtrees.isNotEmpty)
                IconButton.filledTonal(
                  tooltip: 'Tout valider',
                  icon: const Icon(Icons.done_all),
                  onPressed: () => _valider(filtrees, recharger),
                ),
              IconButton.filledTonal(
                tooltip: 'Proposer les écritures',
                icon: const Icon(Icons.auto_fix_high),
                onPressed: () => _proposer(recharger),
              ),
              AddButton(tooltip: 'Nouvelle écriture', icon: Icons.menu_book, onPressed: () => _saisir(plan, recharger)),
            ]),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                for (final (valeur, libelle) in const [('brouillon', 'Brouillons'), ('validee', 'Validées'), ('ignoree', 'Ignorées')])
                  ButtonSegment(value: valeur, label: FittedBox(fit: BoxFit.scaleDown, child: Text(libelle, maxLines: 1))),
              ],
              selected: {_statut},
              onSelectionChanged: (s) => setState(() {
                _statut = s.first;
                _affichees = _lot;
              }),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 320,
                child: DropdownButtonFormField<String>(
                  initialValue: _journal,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Journal'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Tous les journaux')),
                    for (final j in (plan['journaux'] as Map).entries)
                      DropdownMenuItem(value: '${j.key}', child: Text('${j.value}')),
                  ],
                  onChanged: (v) => setState(() {
                    _journal = v ?? '';
                    _affichees = _lot;
                  }),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (filtrees.isEmpty) const EmptyState(icon: Icons.menu_book_outlined, title: 'Aucune écriture.'),
            Grille(largeurMin: 440, colonnesMax: 2, children: [
              for (final e in filtrees.take(_affichees)) _carte(e, plan, recharger),
            ]),
            if (filtrees.length > _affichees)
              TextButton(
                onPressed: () => setState(() => _affichees += _lot),
                child: Text('Afficher plus (${filtrees.length - _affichees} restantes)'),
              ),
          ];
        },
      );
}

class _Ligne {
  String compte, debit, credit;
  _Ligne([this.compte = '571', this.debit = '', this.credit = '']);
}

class _SaisieEcriture extends StatefulWidget {
  final ComptaApi api;
  final Map plan;
  final Map<String, dynamic>? existante;
  const _SaisieEcriture({required this.api, required this.plan, this.existante});
  @override
  State<_SaisieEcriture> createState() => _SaisieEcritureState();
}

class _SaisieEcritureState extends State<_SaisieEcriture> {
  late String _journal = '${widget.existante?['journal'] ?? 'OD'}';
  late String _date = '${widget.existante?['date_ecriture'] ?? isoJour(DateTime.now())}';
  late String _libelle = '${widget.existante?['libelle'] ?? ''}';
  late final List<_Ligne> _lignes = widget.existante == null
      ? [_Ligne(), _Ligne('702')]
      : [
          for (final l in liste(widget.existante!['lignes']))
            _Ligne('${l['compte']}', _saisi(l['debit']), _saisi(l['credit'])),
        ];
  bool _envoi = false;

  static String _saisi(Object? v) {
    final n = nombre(v);
    if (n == 0) return '';
    return n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();
  }

  static double _lu(String s) => double.tryParse(s.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.')) ?? 0;

  double get _debit => _lignes.fold(0, (s, l) => s + _lu(l.debit));
  double get _credit => _lignes.fold(0, (s, l) => s + _lu(l.credit));
  bool get _equilibree => _debit > 0 && (_debit - _credit).abs() < 0.005;

  Future<void> _enregistrer() async {
    setState(() => _envoi = true);
    final existante = widget.existante;
    final ok = await executer(
      context,
      () => widget.api.envoyer(
        existante == null ? '/ecritures' : '/ecritures/${existante['id']}',
        {
          'journal': _journal,
          'date_ecriture': _date,
          'libelle': _libelle,
          'piece': existante?['piece'] ?? '',
          if (existante != null) 'revision': existante['revision'],
          'lignes': [for (final l in _lignes) {'compte': l.compte, 'debit': _lu(l.debit), 'credit': _lu(l.credit)}],
        },
        modifier: existante != null,
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _envoi = false);
    }
  }

  Widget _montantChamp(String libelle, String valeur, ValueChanged<String> change) => TextFormField(
        initialValue: valeur,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: libelle),
        onChanged: (v) => setState(() => change(v)),
      );

  /// Compte, débit et crédit sur une rangée quand la largeur le permet, sinon sur deux.
  Widget _ligne(_Ligne l, List<Map<String, dynamic>> comptes, bool large) {
    final compte = DropdownButtonFormField<String>(
      initialValue: l.compte,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Compte'),
      items: [
        for (final c in comptes)
          DropdownMenuItem(
            value: '${c['numero']}',
            child: Text('${c['numero']} ${c['libelle']}', overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => l.compte = v!,
    );
    final retirer = _lignes.length > 2
        ? IconButton(
            tooltip: 'Retirer la ligne',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _lignes.remove(l)),
          )
        : null;
    final debit = Expanded(child: _montantChamp('Débit', l.debit, (v) => l.debit = v));
    final credit = Expanded(child: _montantChamp('Crédit', l.credit, (v) => l.credit = v));
    const espace = SizedBox(width: 12);
    if (large) {
      return Row(children: [Expanded(flex: 2, child: compte), espace, debit, espace, credit, ?retirer]);
    }
    return Column(children: [
      Row(children: [Expanded(child: compte), ?retirer]),
      const SizedBox(height: 8),
      Row(children: [debit, espace, credit]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final comptes = liste(widget.plan['comptes']);
    final large = MediaQuery.sizeOf(context).width >= 700;
    return AlertDialog(
      title: Text(widget.existante == null ? 'Nouvelle écriture' : 'Modifier le brouillon'),
      content: SizedBox(
        width: large ? 640 : 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: _journal,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Journal'),
              items: [
                for (final j in (widget.plan['journaux'] as Map).entries)
                  DropdownMenuItem(value: '${j.key}', child: Text('${j.value}')),
              ],
              onChanged: (v) => _journal = v!,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Date : ${dateLongue(_date)}'),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final d = await showDatePicker(
                    context: context, initialDate: DateTime.parse(_date), firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (d != null && mounted) setState(() => _date = isoJour(d));
              },
            ),
            const SizedBox(height: 4),
            TextFormField(
              initialValue: _libelle,
              decoration: const InputDecoration(labelText: 'Libellé'),
              onChanged: (v) => _libelle = v,
            ),
            for (final l in _lignes)
              Padding(key: ObjectKey(l), padding: const EdgeInsets.only(top: 12), child: _ligne(l, comptes, large)),
            TextButton.icon(
              onPressed: () => setState(() => _lignes.add(_Ligne())),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter une ligne'),
            ),
            Text('Débit ${montant(_debit)} · Crédit ${montant(_credit)}',
                style: TextStyle(color: _equilibree ? Colors.green.shade700 : Colors.red.shade700)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
        FilledButton(onPressed: _equilibree && !_envoi ? _enregistrer : null, child: const Text('Enregistrer')),
      ],
    );
  }
}
