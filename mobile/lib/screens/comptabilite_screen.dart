import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../widgets/brand_logo.dart';
import 'compta/compta_common.dart';
import 'compta/ecritures_tab.dart';
import 'compta/etats_tab.dart';
import 'compta/factures_tabs.dart';

/// Comptabilité : factures, créances et dettes, journaux, états financiers.
class ComptabiliteScreen extends StatelessWidget {
  final ComptaApi api;
  const ComptabiliteScreen({super.key, this.api = const ComptaApiServeur()});

  Future<void> _reglages(BuildContext context) async {
    Map? p;
    if (!await executer(context, () async => p = await api.lire('/parametres') as Map) || !context.mounted) return;
    Champ texte(String cle, String libelle, [TypeChamp type = TypeChamp.texte]) => Champ(cle, libelle, valeur: p![cle], type: type);
    final saisie = await formulaire(
      context,
      'Facturation et comptabilité',
      [
        texte('raison_sociale', 'Nom de l’entreprise'),
        texte('ifu', 'IFU'),
        texte('rccm', 'RCCM'),
        texte('regime_imposition', 'Régime d’imposition'),
        texte('adresse', 'Adresse'),
        texte('telephone', 'Téléphone'),
        texte('email', 'E-mail'),
        texte('mentions', 'Mentions au bas des factures'),
        texte('prefixe_facture', 'Préfixe des numéros'),
        texte('delai_paiement_jours', 'Délai de paiement (jours)', TypeChamp.nombre),
        texte('tva_active', 'Appliquer la TVA (incluse dans les prix)', TypeChamp.oui),
        texte('taux_tva', 'Taux de TVA (%)', TypeChamp.nombre),
        texte('date_debut', 'Comptabiliser à partir du', TypeChamp.date),
      ],
      aide: 'Vérifiez avec un comptable les mentions obligatoires, votre régime et le taux de TVA.',
    );
    if (saisie == null || !context.mounted) return;
    await executer(context, () => api.envoyer('/parametres', saisie, modifier: true), succes: 'Réglages enregistrés');
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final admin = auth.isAdmin || auth.isSuperadmin;
    final gestion = admin || auth.user?['role'] == 'gestionnaire_ferme';
    final onglets = <(String, IconData, Widget)>[
      ('Factures', Icons.receipt_outlined, FacturesTab(api: api, ecriture: gestion, admin: admin)),
      ('Créances', Icons.swap_horiz, SuiviTab(api: api, ecriture: gestion, admin: admin)),
      if (gestion) ('Écritures', Icons.menu_book_outlined, EcrituresTab(api: api)),
      if (gestion) ('États', Icons.bar_chart, EtatsTab(api: api)),
    ];
    return DefaultTabController(
      length: onglets.length,
      child: Scaffold(
        appBar: AppBar(
          leading: const BrandLogo(),
          title: const Text('Comptabilité'),
          actions: [
            if (admin)
              IconButton(tooltip: 'Réglages', icon: const Icon(Icons.settings_outlined), onPressed: () => _reglages(context)),
          ],
          bottom: TabBar(
            labelPadding: const EdgeInsets.symmetric(horizontal: 2),
            tabs: [for (final o in onglets) Tab(icon: Icon(o.$2, size: 20), text: o.$1)],
          ),
        ),
        body: TabBarView(children: [for (final o in onglets) o.$3]),
      ),
    );
  }
}
