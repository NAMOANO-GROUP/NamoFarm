import 'package:flutter/material.dart';

import '../../widgets/premium.dart';
import 'compta_common.dart';

/// États calculés sur les écritures validées : SIG, résultat, bilan et balance.
class EtatsTab extends StatefulWidget {
  final ComptaApi api;
  const EtatsTab({super.key, required this.api});
  @override
  State<EtatsTab> createState() => _EtatsTabState();
}

class _EtatsTabState extends State<EtatsTab> {
  int _annee = DateTime.now().year;

  Map<String, String> get _periode => {'debut': '$_annee-01-01', 'fin': '$_annee-12-31'};

  Widget _bloc(String titre, Object? postes, Object? total) => CarteP(
        child: TableauComptable(
          titre: titre,
          colonnes: const ['Montant'],
          lignes: [
            for (final p in liste(postes)) ('${p['compte'] ?? ''} ${p['libelle']}'.trim(), [p['montant']], null),
          ],
          total: [total],
        ),
      );

  void _grandLivre(String compte) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('Grand livre $compte · $_annee')),
        body: Chargeur(
          charger: () => widget.api.lire('/grand-livre', {'compte': compte, ..._periode}),
          contenu: (context, g, _) => [
            TitreSection('${g['compte']} ${g['libelle']}', sousTitre: 'Solde = débit − crédit'),
            CarteP(child: LigneValeur('Solde au début', montant(g['report']))),
            for (final m in liste(g['mouvements']))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: CarteP(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${m['libelle']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${dateLongue(m['date'])} · n° ${m['numero']}', style: Theme.of(context).textTheme.bodySmall),
                    LigneValeur(nombre(m['debit']) > 0 ? 'Débit' : 'Crédit',
                        montant(nombre(m['debit']) > 0 ? m['debit'] : m['credit'])),
                    LigneValeur('Solde', montant(m['solde']), fort: true),
                  ]),
                ),
              ),
            const SizedBox(height: 12),
            CarteP(child: LigneValeur('Solde final', montant(g['solde']), fort: true)),
          ],
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(tooltip: 'Année précédente', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _annee--)),
          Text('Exercice $_annee', style: Theme.of(context).textTheme.titleMedium),
          IconButton(tooltip: 'Année suivante', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _annee++)),
        ]),
        Expanded(
          child: Chargeur(
            key: ValueKey(_annee),
            charger: () => widget.api.lire('/etats', _periode),
            contenu: (context, d, _) {
              final resultat = d['compte_resultat'] as Map;
              final bilan = d['bilan'] as Map;
              final balance = d['balance'] as Map;
              final net = nombre(resultat['resultat']);
              return [
                if (nombre(d['brouillons']) > 0) ...[
                  Bandeau('${d['brouillons']} écriture(s) en brouillon ne sont pas comptées : validez-les dans « Écritures ».',
                      icone: Icons.warning_amber, couleur: Colors.orange),
                  const SizedBox(height: 12),
                ],
                Grille(largeurMin: 260, children: [
                  Indicateur(
                    libelle: net < 0 ? 'Résultat (perte)' : 'Résultat (bénéfice)',
                    valeur: montant(net),
                    icone: net < 0 ? Icons.trending_down : Icons.trending_up,
                    couleur: net < 0 ? Colors.red : Colors.green,
                  ),
                  Indicateur(libelle: 'Produits', valeur: montant(resultat['total_produits']), icone: Icons.call_received),
                  Indicateur(
                      libelle: 'Charges',
                      valeur: montant(resultat['total_charges']),
                      icone: Icons.call_made,
                      couleur: Colors.orange),
                ]),
                const TitreSection('Soldes intermédiaires de gestion'),
                CarteP(
                  child: Column(children: [
                    for (final s in liste(d['sig']))
                      LigneValeur('${s['libelle']}', montant(s['montant']),
                          fort: s['code'] == 'resultat_net',
                          couleur: nombre(s['montant']) < 0 ? teinte(context, Colors.red) : null),
                  ]),
                ),
                const TitreSection('Compte de résultat'),
                Grille(largeurMin: 420, colonnesMax: 2, children: [
                  _bloc('Charges', resultat['charges'], resultat['total_charges']),
                  _bloc('Produits', resultat['produits'], resultat['total_produits']),
                ]),
                TitreSection('Bilan au 31 décembre $_annee'),
                Grille(largeurMin: 420, colonnesMax: 2, children: [
                  _bloc('Actif', bilan['actif'], bilan['total_actif']),
                  _bloc('Passif', bilan['passif'], bilan['total_passif']),
                ]),
                const TitreSection('Balance et grand livre', sousTitre: 'Touchez un compte pour voir ses mouvements.'),
                CarteP(
                  child: TableauComptable(
                    titre: 'Compte',
                    colonnes: const ['Débit', 'Crédit'],
                    lignes: [
                      for (final c in liste(balance['comptes']))
                        ('${c['compte']} ${c['libelle']}', [c['debit'], c['credit']], () => _grandLivre('${c['compte']}')),
                    ],
                    total: [balance['total_debit'], balance['total_credit']],
                  ),
                ),
                const SizedBox(height: 16),
                const Bandeau('Présentation SYSCOHADA simplifiée. La variation des stocks et les amortissements sont à saisir. '
                    'Faites contrôler par un comptable avant toute déclaration.'),
              ];
            },
          ),
        ),
      ]);
}
