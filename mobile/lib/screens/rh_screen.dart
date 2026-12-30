import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/api_service.dart';
import '../utils/money_format.dart';
import '../widgets/brand_logo.dart';

class EmployeRh {
  final String id, nom, prenom, poste, telephone, dateEmbauche;
  final int revision, charges;
  final double? salaireBase;
  final double primesFixes, retenuesFixes;
  final bool cadre;
  final String dateSortie;
  const EmployeRh({required this.id, required this.nom, required this.prenom, required this.poste, required this.telephone, required this.dateEmbauche, required this.revision,
    this.salaireBase, this.primesFixes = 0, this.retenuesFixes = 0, this.charges = 0, this.cadre = false, this.dateSortie = ''});

  factory EmployeRh.fromJson(Map<String, dynamic> json) => EmployeRh(
    id: json['id'].toString(), nom: json['nom'].toString(), prenom: json['prenom'].toString(),
    poste: (json['poste'] ?? '').toString(), telephone: (json['telephone'] ?? '').toString(),
    dateEmbauche: json['date_embauche'].toString(), revision: json['revision'] as int,
    salaireBase: json['salaire_base'] == null ? null : _nombre(json['salaire_base']),
    primesFixes: _nombre(json['primes_fixes']), retenuesFixes: _nombre(json['retenues_fixes']),
    charges: _nombre(json['charges']).toInt(), cadre: json['cadre'] == true,
    dateSortie: (json['date_sortie'] ?? '').toString(),
  );
}

double _nombre(Object? value) => double.tryParse('${value ?? 0}') ?? 0;

class PaieRh {
  final String id, mois;
  final double base, primes, retenues, cnss, cnssPatronale, iuts, net;
  final int revision;
  final bool validee, tauxConfirmes;
  const PaieRh({required this.id, required this.mois, required this.base, required this.primes, required this.retenues,
    required this.net, this.cnss = 0, this.cnssPatronale = 0, this.iuts = 0, this.revision = 1, this.validee = false, this.tauxConfirmes = false});

  factory PaieRh.fromJson(Map<String, dynamic> json) => PaieRh(
    id: json['id'].toString(), mois: json['mois'].toString(),
    base: _nombre(json['salaire_base']), primes: _nombre(json['primes']), retenues: _nombre(json['retenues']),
    cnss: _nombre(json['cnss_salariale']), cnssPatronale: _nombre(json['cnss_patronale']), iuts: _nombre(json['iuts']),
    net: _nombre(json['net']), revision: _nombre(json['revision']).toInt(),
    validee: json['statut'] == 'validee', tauxConfirmes: json['taux_confirmes'] == true,
  );
}

abstract class RhApi {
  Future<List<EmployeRh>> employes();
  Future<void> enregistrerEmploye(Map<String, dynamic> data, {String? id});
  Future<List<PaieRh>> paies(String id);
  Future<void> creerPaie(String id, Map<String, dynamic> data);
  Future<void> modifierPaie(String id, String paieId, Map<String, dynamic> data);
  Future<void> preparerPaies();
  Future<Map<String, dynamic>> parametres();
  Future<void> enregistrerParametres(Map<String, dynamic> data);
  Future<Map<String, dynamic>> conges(String id);
  Future<void> ajouterEvenement(String id, Map<String, dynamic> data);
  Future<void> annulerEvenement(String id, String evenementId);
}

class RhApiServeur implements RhApi {
  const RhApiServeur();
  @override
  Future<List<EmployeRh>> employes() async => (await ApiService.getEmployesRh())
      .map((e) => EmployeRh.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  @override
  Future<void> enregistrerEmploye(Map<String, dynamic> data, {String? id}) async {
    if (id == null) {
      await ApiService.creerEmployeRh(data);
    } else {
      await ApiService.modifierEmployeRh(id, data);
    }
  }
  @override
  Future<List<PaieRh>> paies(String id) async => (await ApiService.getPaiesRh(id))
      .map((e) => PaieRh.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  @override
  Future<void> creerPaie(String id, Map<String, dynamic> data) async {
    await ApiService.creerPaieRh(id, data);
  }
  @override
  Future<void> modifierPaie(String id, String paieId, Map<String, dynamic> data) => ApiService.modifierPaieRh(id, paieId, data);
  @override
  Future<void> preparerPaies() => ApiService.preparerPaiesRh();
  @override
  Future<Map<String, dynamic>> parametres() => ApiService.getParametresRh();
  @override
  Future<void> enregistrerParametres(Map<String, dynamic> data) => ApiService.enregistrerParametresRh(data);
  @override
  Future<Map<String, dynamic>> conges(String id) => ApiService.getCongesRh(id);
  @override
  Future<void> ajouterEvenement(String id, Map<String, dynamic> data) => ApiService.ajouterEvenementRh(id, data);
  @override
  Future<void> annulerEvenement(String id, String evenementId) => ApiService.annulerEvenementRh(id, evenementId);
}

class RhScreen extends StatefulWidget {
  final RhApi api;
  const RhScreen({super.key, this.api = const RhApiServeur()});

  @override
  State<RhScreen> createState() => _RhScreenState();
}

class _RhScreenState extends State<RhScreen> {
  List<EmployeRh> _employes = [];
  String? _erreur;
  bool _chargement = true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    setState(() { _chargement = true; _erreur = null; });
    try {
      // Un échec de la préparation automatique ne doit pas masquer les dossiers.
      String? erreurPreparation;
      try {
        await widget.api.preparerPaies();
      } catch (e) {
        erreurPreparation = _message(e);
      }
      final employes = await widget.api.employes();
      if (mounted) setState(() { _employes = employes; _erreur = erreurPreparation; });
    } catch (e) {
      if (mounted) setState(() => _erreur = _message(e));
    } finally {
      if (mounted) setState(() => _chargement = false);
    }
  }

  Future<void> _formulaire({EmployeRh? employe}) async {
    final modifie = await showDialog<bool>(
      context: context,
      builder: (_) => _EmployeDialog(api: widget.api, employe: employe),
    );
    if (modifie == true && mounted) await _charger();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: const BrandLogo(), title: const Text('Ressources humaines'),
      actions: [
        IconButton(tooltip: 'Paramètres de paie', icon: const Icon(Icons.tune), onPressed: () => Navigator.push(context,
          MaterialPageRoute<void>(builder: (_) => _ParametresScreen(api: widget.api)))),
        IconButton(tooltip: 'Ajouter un salarié', onPressed: () => _formulaire(), icon: const Icon(Icons.person_add_outlined)),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _charger,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Personnel', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('Paies préparées automatiquement en brouillon, congés et RTT calculés. Aucun paiement ni écriture financière.'),
          if (_erreur != null) ...[
            const SizedBox(height: 12),
            Text('Erreur : $_erreur', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            TextButton(onPressed: _charger, child: const Text('Réessayer')),
          ],
          if (_chargement) const Center(child: CircularProgressIndicator())
          else if (_employes.isEmpty && _erreur == null)
            const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Text('Aucun salarié enregistré.'))
          else
            for (final employe in _employes)
              Card(child: ListTile(
                title: Text('${employe.prenom} ${employe.nom}'),
                subtitle: Text(employe.poste.isEmpty ? 'Poste non renseigné' : employe.poste),
                leading: const Icon(Icons.person_outline),
                trailing: IconButton(tooltip: 'Modifier le salarié', icon: const Icon(Icons.edit_outlined), onPressed: () => _formulaire(employe: employe)),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute<void>(
                    builder: (_) => _DossierScreen(employe: employe, api: widget.api),
                  ));
                },
              )),
        ],
      ),
    ),
  );
}

class _EmployeDialog extends StatefulWidget {
  final RhApi api;
  final EmployeRh? employe;
  const _EmployeDialog({required this.api, this.employe});
  @override
  State<_EmployeDialog> createState() => _EmployeDialogState();
}

class _EmployeDialogState extends State<_EmployeDialog> {
  final form = GlobalKey<FormState>();
  late final nom = TextEditingController(text: widget.employe?.nom);
  late final prenom = TextEditingController(text: widget.employe?.prenom);
  late final poste = TextEditingController(text: widget.employe?.poste);
  late final telephone = TextEditingController(text: widget.employe?.telephone);
  late final date = TextEditingController(text: widget.employe?.dateEmbauche ?? DateFormat('yyyy-MM-dd').format(DateTime.now()));
  late final salaire = TextEditingController(text: _texteMontant(widget.employe?.salaireBase));
  late final primes = TextEditingController(text: _texteMontant(widget.employe?.primesFixes ?? 0));
  late final retenues = TextEditingController(text: _texteMontant(widget.employe?.retenuesFixes ?? 0));
  late final charges = TextEditingController(text: '${widget.employe?.charges ?? 0}');
  late final sortie = TextEditingController(text: widget.employe?.dateSortie);
  late bool cadre = widget.employe?.cadre ?? false;
  bool saving = false;
  String? erreur;

  @override
  void dispose() {
    for (final controller in [nom, prenom, poste, telephone, date, salaire, primes, retenues, charges, sortie]) { controller.dispose(); }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate() || saving) return;
    setState(() { saving = true; erreur = null; });
    try {
      await widget.api.enregistrerEmploye({
        'nom': nom.text.trim(), 'prenom': prenom.text.trim(), 'poste': poste.text.trim(),
        'telephone': telephone.text.trim(), 'date_embauche': date.text.trim(),
        'salaire_base': _montant(salaire.text), 'primes_fixes': _montant(primes.text),
        'retenues_fixes': _montant(retenues.text), 'charges': int.parse(charges.text.trim()),
        'cadre': cadre, 'date_sortie': sortie.text.trim(),
        if (widget.employe != null) 'revision': widget.employe!.revision,
      }, id: widget.employe?.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => erreur = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.employe == null ? 'Nouveau salarié' : 'Modifier le salarié'),
    content: SizedBox(width: 420, child: Form(key: form, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: prenom, decoration: const InputDecoration(labelText: 'Prénom *'), validator: _obligatoire),
        TextFormField(controller: nom, decoration: const InputDecoration(labelText: 'Nom *'), validator: _obligatoire),
        TextFormField(controller: poste, decoration: const InputDecoration(labelText: 'Poste')),
        TextFormField(controller: telephone, decoration: const InputDecoration(labelText: 'Téléphone')),
        TextFormField(controller: date, decoration: const InputDecoration(labelText: 'Date d’embauche (AAAA-MM-JJ) *'), validator: _date),
        TextFormField(controller: salaire, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Salaire de base mensuel (FCFA)', helperText: 'Active la paie automatique'),
          validator: (v) => (v ?? '').trim().isEmpty ? null : _montantObligatoire(v)),
        TextFormField(controller: primes, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Primes fixes (FCFA)'), validator: _montantObligatoire),
        TextFormField(controller: retenues, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Retenues fixes (FCFA)'), validator: _montantObligatoire),
        TextFormField(controller: charges, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Personnes à charge (IUTS)'),
          validator: (v) => (int.tryParse((v ?? '').trim()) ?? -1) >= 0 ? null : 'Nombre entier requis'),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Cadre'), value: cadre, onChanged: (v) => setState(() => cadre = v)),
        TextFormField(controller: sortie, decoration: const InputDecoration(labelText: 'Date de sortie (facultative)'),
          validator: (v) => (v ?? '').trim().isEmpty ? null : _date(v)),
        if (erreur != null) Text(erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    )))),
    actions: [
      TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(onPressed: saving ? null : save, child: const Text('Enregistrer')),
    ],
  );
}

String? _obligatoire(String? value) => (value ?? '').trim().isEmpty ? 'Champ obligatoire' : null;
String _message(Object e) => e.toString().replaceFirst('Exception: ', '');
String _texteMontant(double? value) => value == null ? '' : value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);
double? _montant(String value) {
  final raw = value.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(raw)) return null;
  return double.tryParse(raw);
}
String? _montantObligatoire(String? value) => _montant(value ?? '') == null ? 'Montant positif valide requis' : null;
String? _date(String? value) {
  final raw = (value ?? '').trim();
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) return 'Date attendue : AAAA-MM-JJ';
  final parsed = DateTime.tryParse(raw);
  if (parsed == null || DateFormat('yyyy-MM-dd').format(parsed) != raw || parsed.year == 0) {
    return 'Date invalide';
  }
  return null;
}

class _DossierScreen extends StatelessWidget {
  final EmployeRh employe;
  final RhApi api;
  const _DossierScreen({required this.employe, required this.api});
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: Text('${employe.prenom} ${employe.nom}'),
        bottom: const TabBar(tabs: [Tab(text: 'Paies'), Tab(text: 'Congés et RTT')]),
      ),
      body: TabBarView(children: [_PaiesVue(employe: employe, api: api), _CongesVue(employe: employe, api: api)]),
    ),
  );
}

class _PaiesVue extends StatefulWidget {
  final EmployeRh employe;
  final RhApi api;
  const _PaiesVue({required this.employe, required this.api});
  @override
  State<_PaiesVue> createState() => _PaiesVueState();
}

class _PaiesVueState extends State<_PaiesVue> {
  late Future<List<PaieRh>> _paies = widget.api.paies(widget.employe.id);
  void _reload() {
    final prochainChargement = widget.api.paies(widget.employe.id);
    setState(() { _paies = prochainChargement; });
  }

  Future<void> _formulaire([PaieRh? paie]) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => _PaieDialog(api: widget.api, employe: widget.employe, paie: paie));
    if (saved == true && mounted) _reload();
  }

  Future<void> _valider(PaieRh paie) async {
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Valider cette paie ?'),
      content: Text('Net à payer : ${formatAmountFcfa(paie.net)}. Elle ne pourra plus être modifiée. Aucun paiement ne sera effectué.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmer')),
      ],
    ));
    if (ok != true) return;
    try {
      await widget.api.modifierPaie(widget.employe.id, paie.id, {
        'salaire_base': paie.base, 'primes': paie.primes, 'retenues': paie.retenues,
        'revision': paie.revision, 'valider': true, 'net_attendu': paie.net,
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_message(e))));
    }
    if (mounted) _reload();
  }

  Widget _carte(PaieRh paie) => Card(child: Padding(
    padding: const EdgeInsets.all(12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${paie.mois.substring(0, 7)} · ${paie.validee ? 'Validée' : 'Brouillon'}', style: Theme.of(context).textTheme.titleMedium),
      Text('Base : ${formatAmountFcfa(paie.base)} · Primes : ${formatAmountFcfa(paie.primes)} · Retenues : ${formatAmountFcfa(paie.retenues)}'),
      Text('CNSS salarié : ${formatAmountFcfa(paie.cnss)} · IUTS : ${formatAmountFcfa(paie.iuts)} · CNSS employeur : ${formatAmountFcfa(paie.cnssPatronale)}'),
      Text('Net à payer : ${formatAmountFcfa(paie.net)}', style: const TextStyle(fontWeight: FontWeight.bold)),
      if (!paie.validee) ...[
        if (!paie.tauxConfirmes)
          Text('Taux CNSS et IUTS à confirmer dans les paramètres.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
        Wrap(spacing: 8, children: [
          TextButton(onPressed: () => _formulaire(paie), child: const Text('Corriger')),
          FilledButton(onPressed: paie.tauxConfirmes ? () => _valider(paie) : null, child: const Text('Valider')),
        ]),
      ],
    ]),
  ));

  @override
  Widget build(BuildContext context) => FutureBuilder<List<PaieRh>>(
    future: _paies,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Chargement impossible : ${snapshot.error}'), TextButton(onPressed: _reload, child: const Text('Réessayer')),
        ]));
      }
      final paies = snapshot.requireData;
      return ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(onPressed: _formulaire, icon: const Icon(Icons.add), label: const Text('Ajouter une paie')),
        const SizedBox(height: 12),
        if (paies.isEmpty) const Text('Aucune paie. Renseignez le salaire sur la fiche pour la préparation automatique.'),
        for (final paie in paies) _carte(paie),
      ]);
    },
  );
}

class _PaieDialog extends StatefulWidget {
  final RhApi api;
  final EmployeRh employe;
  final PaieRh? paie;
  const _PaieDialog({required this.api, required this.employe, this.paie});
  @override
  State<_PaieDialog> createState() => _PaieDialogState();
}

class _PaieDialogState extends State<_PaieDialog> {
  final form = GlobalKey<FormState>();
  late final mois = TextEditingController(text: widget.paie?.mois.substring(0, 7) ?? DateFormat('yyyy-MM').format(DateTime.now()));
  late final base = TextEditingController(text: _texteMontant(widget.paie?.base ?? widget.employe.salaireBase));
  late final primes = TextEditingController(text: _texteMontant(widget.paie?.primes ?? widget.employe.primesFixes));
  late final retenues = TextEditingController(text: _texteMontant(widget.paie?.retenues ?? widget.employe.retenuesFixes));
  bool saving = false;
  String? erreur;

  @override
  void dispose() {
    for (final controller in [mois, base, primes, retenues]) { controller.dispose(); }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate() || saving) return;
    final b = _montant(base.text)!;
    final p = _montant(primes.text)!;
    final r = _montant(retenues.text)!;
    if (r > b + p) { setState(() => erreur = 'Les retenues dépassent la base et les primes.'); return; }
    setState(() { saving = true; erreur = null; });
    try {
      final montants = {'salaire_base': b, 'primes': p, 'retenues': r};
      final paie = widget.paie;
      if (paie == null) {
        await widget.api.creerPaie(widget.employe.id, {'mois': '${mois.text.trim()}-01', ...montants});
      } else {
        await widget.api.modifierPaie(widget.employe.id, paie.id, {...montants, 'revision': paie.revision});
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => erreur = _message(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.paie == null ? 'Nouvelle paie' : 'Corriger le brouillon'),
    content: SizedBox(width: 420, child: Form(key: form, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        const Text('Montants en FCFA. Aucun paiement ne sera effectué.'),
        TextFormField(controller: mois, enabled: widget.paie == null, decoration: const InputDecoration(labelText: 'Mois (AAAA-MM)'),
          validator: (v) => _date('${(v ?? '').trim()}-01')),
        for (final field in [(base, 'Salaire de base'), (primes, 'Primes'), (retenues, 'Retenues')])
          TextFormField(controller: field.$1, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: '${field.$2} (FCFA)'), validator: _montantObligatoire),
        if (erreur != null) Text(erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    )))),
    actions: [
      TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(onPressed: saving ? null : save, child: const Text('Enregistrer')),
    ],
  );
}

const _typesEvenement = {
  'conge': 'Congé',
  'rtt': 'RTT',
  'absence_non_payee': 'Absence non payée',
  'dimanche_travaille': 'Dimanche travaillé',
};

class _CongesVue extends StatefulWidget {
  final EmployeRh employe;
  final RhApi api;
  const _CongesVue({required this.employe, required this.api});
  @override
  State<_CongesVue> createState() => _CongesVueState();
}

class _CongesVueState extends State<_CongesVue> {
  late Future<Map<String, dynamic>> _dossier = widget.api.conges(widget.employe.id);
  void _reload() {
    final prochainChargement = widget.api.conges(widget.employe.id);
    setState(() { _dossier = prochainChargement; });
  }

  Future<void> _ajouter() async {
    final saved = await showDialog<bool>(context: context, builder: (_) => _EvenementDialog(api: widget.api, employe: widget.employe));
    if (saved == true && mounted) _reload();
  }

  Future<void> _annuler(String id) async {
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Annuler cette saisie ?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Non')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Oui, annuler')),
      ],
    ));
    if (ok != true) return;
    try {
      await widget.api.annulerEvenement(widget.employe.id, id);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_message(e))));
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _dossier,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Chargement impossible : ${snapshot.error}'), TextButton(onPressed: _reload, child: const Text('Réessayer')),
        ]));
      }
      final dossier = snapshot.requireData;
      final report = _nombre(dossier['report']);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('Congés disponibles : ${_texteMontant(_nombre(dossier['conges']))} j', style: Theme.of(context).textTheme.titleLarge),
        if (report > 0) Text('Dont ${_texteMontant(report)} j reportés, à utiliser avant le 1er mars.'),
        Text('RTT disponibles : ${_texteMontant(_nombre(dossier['rtt']))} j', style: Theme.of(context).textTheme.titleLarge),
        const Text('Les saisies futures sont réservées sur les jours déjà acquis.'),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: _ajouter, icon: const Icon(Icons.add), label: const Text('Ajouter une saisie')),
        for (final e in (dossier['evenements'] as List))
          Card(child: ListTile(
            title: Text(_typesEvenement[e['type']] ?? '${e['type']}'),
            subtitle: Text(e['date_debut'] == e['date_fin'] ? '${e['date_debut']}' : '${e['date_debut']} au ${e['date_fin']}'),
            trailing: IconButton(tooltip: 'Annuler la saisie', icon: const Icon(Icons.undo), onPressed: () => _annuler('${e['id']}')),
          )),
      ]);
    },
  );
}

class _EvenementDialog extends StatefulWidget {
  final RhApi api;
  final EmployeRh employe;
  const _EvenementDialog({required this.api, required this.employe});
  @override
  State<_EvenementDialog> createState() => _EvenementDialogState();
}

class _EvenementDialogState extends State<_EvenementDialog> {
  final form = GlobalKey<FormState>();
  final debut = TextEditingController();
  final fin = TextEditingController();
  String type = 'conge';
  bool saving = false;
  String? erreur;

  @override
  void dispose() {
    debut.dispose();
    fin.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate() || saving) return;
    setState(() { saving = true; erreur = null; });
    try {
      final unJour = type == 'dimanche_travaille' || fin.text.trim().isEmpty;
      await widget.api.ajouterEvenement(widget.employe.id, {
        'type': type, 'date_debut': debut.text.trim(), 'date_fin': unJour ? debut.text.trim() : fin.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => erreur = _message(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nouvelle saisie'),
    content: SizedBox(width: 420, child: Form(key: form, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
          initialValue: type, isExpanded: true, decoration: const InputDecoration(labelText: 'Type'),
          items: [for (final t in _typesEvenement.entries) DropdownMenuItem(value: t.key, child: Text(t.value))],
          onChanged: (v) => setState(() => type = v!),
        ),
        TextFormField(controller: debut, decoration: const InputDecoration(labelText: 'Date (AAAA-MM-JJ) *'), validator: _date),
        if (type != 'dimanche_travaille')
          TextFormField(controller: fin, decoration: const InputDecoration(labelText: 'Jusqu’au (facultatif)'),
            validator: (v) => (v ?? '').trim().isEmpty ? null : _date(v)),
        if (erreur != null) Text(erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    )))),
    actions: [
      TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(onPressed: saving ? null : save, child: const Text('Enregistrer')),
    ],
  );
}

const _champsTaux = {
  'cnss_salarie': 'CNSS salarié (%)',
  'cnss_employeur': 'CNSS employeur (%)',
  'cnss_plafond': 'Plafond CNSS mensuel (FCFA)',
  'cnss_deductible_max': 'CNSS déductible maximum (% du salaire de base)',
  'abattement_cadre': 'Abattement cadre (%)',
  'abattement_non_cadre': 'Abattement non cadre (%)',
};

class _ParametresScreen extends StatefulWidget {
  final RhApi api;
  const _ParametresScreen({required this.api});
  @override
  State<_ParametresScreen> createState() => _ParametresScreenState();
}

class _ParametresScreenState extends State<_ParametresScreen> {
  final form = GlobalKey<FormState>();
  final champs = {for (final cle in _champsTaux.keys) cle: TextEditingController()};
  final reductions = TextEditingController();
  final tranches = TextEditingController();
  final feries = TextEditingController();
  bool verifie = false, charge = false, saving = false;
  String? erreur;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    for (final controller in [...champs.values, reductions, tranches, feries]) { controller.dispose(); }
    super.dispose();
  }

  Future<void> _charger() async {
    try {
      final data = await widget.api.parametres();
      final v = Map<String, dynamic>.from(data['valeurs'] as Map);
      for (final entry in champs.entries) { entry.value.text = '${v[entry.key]}'; }
      reductions.text = (v['reductions_charges'] as List).join(' ; ');
      tranches.text = (v['tranches'] as List).map((t) => '${t['jusqua'] ?? 'au-delà'} : ${t['taux']}').join('\n');
      feries.text = (v['jours_feries'] as List).join('\n');
      if (mounted) setState(() { verifie = data['verifie'] == true; charge = true; erreur = null; });
    } catch (e) {
      if (mounted) setState(() => erreur = _message(e));
    }
  }

  num _lire(String value) => num.parse(value.trim().replaceAll(',', '.'));

  Future<void> save() async {
    if (!form.currentState!.validate() || saving) return;
    final Map<String, dynamic> valeurs;
    try {
      valeurs = {
        for (final entry in champs.entries) entry.key: _lire(entry.value.text),
        'reductions_charges': reductions.text.split(';').map(_lire).toList(),
        'tranches': [
          for (final ligne in tranches.text.split('\n').where((l) => l.trim().isNotEmpty))
            {
              'jusqua': ligne.split(':').first.trim() == 'au-delà' ? null : _lire(ligne.split(':').first),
              'taux': _lire(ligne.split(':')[1]),
            },
        ],
        'jours_feries': feries.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList(),
      };
    } catch (_) {
      setState(() => erreur = 'Format invalide : vérifiez les tranches et les réductions.');
      return;
    }
    setState(() { saving = true; erreur = null; });
    try {
      await widget.api.enregistrerParametres({'valeurs': valeurs, 'verifie': verifie});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => erreur = _message(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Paramètres de paie')),
    body: !charge
        ? Center(child: erreur == null ? const CircularProgressIndicator() : Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Chargement impossible : $erreur'), TextButton(onPressed: _charger, child: const Text('Réessayer')),
          ]))
        : Form(key: form, child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Les valeurs proposées n’ont pas été vérifiées. Faites-les contrôler par votre comptable.'),
              for (final entry in _champsTaux.entries)
                TextFormField(controller: champs[entry.key], keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: entry.value), validator: _montantObligatoire),
              TextFormField(controller: reductions, decoration: const InputDecoration(labelText: 'Réduction IUTS pour 1, 2, 3, 4 charges (%)'), validator: _obligatoire),
              TextFormField(controller: tranches, minLines: 3, maxLines: null,
                decoration: const InputDecoration(labelText: 'Tranches IUTS (jusqu’à : taux %)'), validator: _obligatoire),
              TextFormField(controller: feries, minLines: 2, maxLines: null,
                decoration: const InputDecoration(labelText: 'Jours fériés (un AAAA-MM-JJ par ligne)')),
              CheckboxListTile(contentPadding: EdgeInsets.zero, value: verifie, onChanged: (v) => setState(() => verifie = v ?? false),
                title: const Text('Ces taux ont été vérifiés')),
              if (erreur != null) Text(erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              FilledButton(onPressed: saving ? null : save, child: const Text('Enregistrer les paramètres')),
            ],
          ))),
  );
}
