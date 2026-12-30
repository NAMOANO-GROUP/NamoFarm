import 'package:flutter/material.dart';

import '../../utils/csv_export.dart';
import '../../widgets/add_button.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/premium.dart';
import '../../widgets/status_pill.dart';
import 'compta_common.dart';

/// Factures émises et création depuis les commandes.
class FacturesTab extends StatelessWidget {
  final ComptaApi api;
  final bool ecriture, admin;
  const FacturesTab({super.key, required this.api, required this.ecriture, required this.admin});

  Future<dynamic> _charger() async {
    final resultats = await Future.wait([api.lire('/factures'), api.lire('/suivi')]);
    return {'factures': resultats[0], 'aFacturer': (resultats[1] as Map)['a_facturer']};
  }

  Future<void> _facturer(BuildContext context, Map<String, dynamic> commande, Future<void> Function() recharger) async {
    final ok = await confirmer(
      context,
      'Émettre la facture ?',
      '${commande['client']} : ${montant(commande['montant'])}.\n'
          'Le numéro est définitif : une facture ne peut plus être modifiée, seulement annulée.',
      'Émettre',
    );
    if (!ok || !context.mounted) return;
    if (await executer(context, () => api.envoyer('/factures', {'commandeId': commande['commande_id']}), succes: 'Facture émise')) {
      await recharger();
    }
  }

  Future<void> _annuler(BuildContext context, Map<String, dynamic> facture, Future<void> Function() recharger) async {
    final saisie = await formulaire(context, 'Annuler ${facture['numero']}', const [Champ('motif', 'Motif de l’annulation')]);
    if (saisie == null || !context.mounted) return;
    if (await executer(context, () => api.envoyer('/factures/${facture['id']}/annuler', saisie), succes: 'Facture annulée')) {
      await recharger();
    }
  }

  Widget _facture(BuildContext context, Map<String, dynamic> f, Future<void> Function() recharger) {
    final theme = Theme.of(context);
    final annulee = f['statut'] == 'annulee';
    return CarteP(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text('${f['numero']}', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
          ),
          annulee
              ? const StatusPill(label: 'Annulée', color: Colors.red)
              : const StatusPill(label: 'Émise', color: Colors.green),
        ]),
        const SizedBox(height: 6),
        Text('${(f['contenu'] as Map?)?['client']?['nom'] ?? ''}',
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        Text(dateLongue(f['date_facture']), style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(montant(f['total_ttc']),
              style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800, decoration: annulee ? TextDecoration.lineThrough : null)),
        ),
        if (annulee) Text('Motif : ${f['motif_annulation'] ?? ''}'),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
          if (admin && f['statut'] == 'emise')
            TextButton(onPressed: () => _annuler(context, f, recharger), child: const Text('Annuler la facture')),
          FilledButton.tonalIcon(
            onPressed: () => shareReportFile(context,
                loader: () => api.pdf('${f['id']}'), filename: '${f['numero']}.pdf', mimeType: 'application/pdf'),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('PDF'),
          ),
        ]),
      ]),
    );
  }

  Widget _commande(BuildContext context, Map<String, dynamic> c, Future<void> Function() recharger) => CarteP(
        accent: teinte(context, Colors.orange),
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${c['client']}'.isEmpty ? 'Client comptant' : '${c['client']}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(montant(c['montant']), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text(dateLongue(c['date']), style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          if (ecriture) FilledButton(onPressed: () => _facturer(context, c, recharger), child: const Text('Facturer')),
        ]),
      );

  @override
  Widget build(BuildContext context) => Chargeur(
        charger: _charger,
        contenu: (context, donnees, recharger) {
          final factures = liste(donnees['factures']);
          final aFacturer = liste(donnees['aFacturer']);
          final emises = factures.where((f) => f['statut'] == 'emise');
          return [
            Grille(largeurMin: 260, colonnesMax: 2, children: [
              Indicateur(
                libelle: 'Total facturé',
                valeur: montant(emises.fold<double>(0, (s, f) => s + nombre(f['total_ttc']))),
                detail: '${emises.length} facture(s) émise(s)',
                icone: Icons.receipt_long_outlined,
              ),
              Indicateur(
                libelle: 'Reste à facturer',
                valeur: montant(aFacturer.fold<double>(0, (s, c) => s + nombre(c['montant']))),
                detail: '${aFacturer.length} commande(s)',
                icone: Icons.pending_actions_outlined,
                couleur: aFacturer.isEmpty ? Colors.green : Colors.orange,
              ),
            ]),
            if (aFacturer.isNotEmpty) ...[
              const TitreSection('Commandes à facturer'),
              Grille(children: [for (final c in aFacturer) _commande(context, c, recharger)]),
            ],
            const TitreSection('Factures'),
            if (factures.isEmpty)
              const EmptyState(
                icon: Icons.receipt_outlined,
                title: 'Aucune facture.',
                subtitle: 'Elles se créent depuis les commandes.',
              ),
            Grille(children: [for (final f in factures) _facture(context, f, recharger)]),
          ];
        },
      );
}

/// Ce que les clients doivent encore et ce que l'on doit aux fournisseurs.
class SuiviTab extends StatelessWidget {
  final ComptaApi api;
  final bool ecriture, admin;
  const SuiviTab({super.key, required this.api, required this.ecriture, required this.admin});

  Future<void> _nouvelleDette(BuildContext context, Future<void> Function() recharger) async {
    final saisie = await formulaire(
      context,
      'Facture fournisseur à payer',
      [
        const Champ('fournisseur', 'Fournisseur'),
        const Champ('libelle', 'Objet'),
        const Champ('piece', 'N° de la pièce (facultatif)'),
        const Champ('montant', 'Montant (FCFA)', type: TypeChamp.nombre),
        Champ('date_dette', 'Date', type: TypeChamp.date, valeur: isoJour(DateTime.now())),
        const Champ('date_echeance', 'Échéance', type: TypeChamp.date),
        const Champ('compte_charge', 'Nature de l’achat', type: TypeChamp.choix, valeur: '602', choix: {
          '602': 'Aliment et matières premières',
          '604': 'Vétérinaire et consommables',
          '605': 'Autres achats',
          '624': 'Entretien et réparations',
          '622': 'Loyer',
          '241': 'Matériel durable',
          '231': 'Bâtiment',
        }),
      ],
      aide: 'Ne saisissez pas ici un achat déjà enregistré en entrée de stock : il est déjà compté comme payé comptant.',
    );
    if (saisie == null || !context.mounted) return;
    if (await executer(context, () => api.envoyer('/dettes', saisie), succes: 'Dette enregistrée')) await recharger();
  }

  Future<void> _regler(BuildContext context, Map<String, dynamic> dette, Future<void> Function() recharger) async {
    final saisie = await formulaire(
      context,
      'Régler ${dette['fournisseur']}',
      [
        Champ('montant', 'Montant payé (FCFA)', type: TypeChamp.nombre, valeur: nombre(dette['reste']).toStringAsFixed(0)),
        Champ('date', 'Date du paiement', type: TypeChamp.date, valeur: isoJour(DateTime.now())),
      ],
      aide: 'Enregistre une sortie de caisse. L’application n’effectue aucun paiement réel.',
    );
    if (saisie == null || !context.mounted) return;
    if (await executer(context, () => api.envoyer('/dettes/${dette['id']}/reglements', saisie), succes: 'Règlement enregistré')) {
      await recharger();
    }
  }

  Future<void> _annuler(BuildContext context, Map<String, dynamic> dette, Future<void> Function() recharger) async {
    if (!await confirmer(context, 'Annuler cette dette ?', '${dette['fournisseur']} : ${dette['libelle']}', 'Annuler la dette')) return;
    if (!context.mounted) return;
    if (await executer(context, () => api.envoyer('/dettes/${dette['id']}/annuler', {}))) await recharger();
  }

  Widget _creance(BuildContext context, Map<String, dynamic> c) {
    final theme = Theme.of(context);
    final retard = c['en_retard'] == true;
    return CarteP(
      accent: retard ? teinte(context, Colors.red) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${c['client']}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          retard
              ? const StatusPill(label: 'En retard', color: Colors.red, icon: Icons.warning_amber)
              : const StatusPill(label: 'À échoir', color: Colors.blueGrey),
        ]),
        const SizedBox(height: 6),
        Text(montant(c['montant']), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        Text('${c['numero']} · échéance ${dateLongue(c['date_echeance'])}',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        if ('${c['alerte'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Bandeau('${c['alerte']}', icone: Icons.warning_amber, couleur: Colors.orange),
          ),
      ]),
    );
  }

  Widget _dette(BuildContext context, Map<String, dynamic> d, Future<void> Function() recharger) {
    final theme = Theme.of(context);
    final reste = nombre(d['reste']);
    final total = nombre(d['montant']);
    final retard = d['en_retard'] == true;
    return CarteP(
      accent: retard ? teinte(context, Colors.red) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${d['fournisseur']}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          reste <= 0
              ? const StatusPill(label: 'Réglée', color: Colors.green, icon: Icons.check)
              : retard
                  ? const StatusPill(label: 'En retard', color: Colors.red, icon: Icons.warning_amber)
                  : const StatusPill(label: 'À payer', color: Colors.orange),
        ]),
        Text('${d['libelle']}', style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        LigneValeur('Montant', montant(total)),
        LigneValeur('Reste à payer', montant(reste), fort: true),
        if (reste > 0) LigneValeur('Échéance', dateLongue(d['date_echeance'])),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: total <= 0 ? 0 : ((total - reste) / total).clamp(0.0, 1.0),
          minHeight: 6,
          borderRadius: BorderRadius.circular(4),
          semanticsLabel: 'Part réglée',
        ),
        if (reste > 0) ...[
          const SizedBox(height: 10),
          Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
            if (admin && nombre(d['regle']) == 0)
              TextButton(onPressed: () => _annuler(context, d, recharger), child: const Text('Annuler la dette')),
            if (ecriture) FilledButton(onPressed: () => _regler(context, d, recharger), child: const Text('Régler')),
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Chargeur(
        charger: () => api.lire('/suivi'),
        contenu: (context, donnees, recharger) {
          final creances = liste(donnees['creances']);
          final dettes = liste(donnees['dettes']);
          final retards = creances.where((c) => c['en_retard'] == true).length;
          final dettesEnRetard = dettes.where((d) => d['en_retard'] == true).length;
          return [
            Grille(largeurMin: 260, colonnesMax: 2, children: [
              Indicateur(
                libelle: 'Les clients doivent',
                valeur: montant(creances.fold<double>(0, (s, c) => s + nombre(c['montant']))),
                detail: retards == 0 ? 'Aucun retard' : '$retards en retard',
                icone: Icons.call_received,
                couleur: Colors.green,
              ),
              Indicateur(
                libelle: 'Nous devons',
                valeur: montant(dettes.fold<double>(0, (s, d) => s + nombre(d['reste']))),
                detail: dettesEnRetard == 0 ? 'Aucun retard' : '$dettesEnRetard en retard',
                icone: Icons.call_made,
                couleur: Colors.orange,
              ),
            ]),
            const TitreSection('Créances clients', sousTitre: 'Elles disparaissent quand la commande est marquée payée.'),
            if (creances.isEmpty) const EmptyState(icon: Icons.task_alt, title: 'Aucune créance.'),
            Grille(children: [for (final c in creances) _creance(context, c)]),
            TitreSection(
              'Dettes fournisseurs',
              action: ecriture
                  ? AddButton(
                      tooltip: 'Facture fournisseur',
                      icon: Icons.local_shipping,
                      onPressed: () => _nouvelleDette(context, recharger),
                    )
                  : null,
            ),
            if (dettes.isEmpty) const EmptyState(icon: Icons.task_alt, title: 'Aucune dette.'),
            Grille(children: [for (final d in dettes) _dette(context, d, recharger)]),
          ];
        },
      );
}
