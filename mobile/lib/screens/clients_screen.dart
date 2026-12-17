import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/clients_provider.dart';
import '../models/client.dart';
import '../widgets/international_phone_field.dart';
import '../widgets/filter_styles.dart';
import '../widgets/app_form.dart';
import '../widgets/form_section.dart';
import 'crm/crm_common.dart';

class ClientsScreen extends StatefulWidget {
  const ClientsScreen({super.key});

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  final _searchController = TextEditingController();
  String _typeFilter = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialiserRecherche();
    });
  }

  Future<void> _initialiserRecherche() async {
    final provider = context.read<ClientsProvider>();
    await provider.ensureFiltresRestaures();
    _searchController.text = provider.searchQuery;
    await provider.appliquerRecherchePersistante();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('CRM - Clients'),
        actions: [
          if (context.watch<AuthProvider>().hasPermission('clients.delete'))
            IconButton(
              tooltip: 'Clients archivés',
              onPressed: () => afficherClientsArchives(context),
              icon: const Icon(Icons.archive_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _searchController,
                    style: kFilterTextStyle,
                    decoration: filterDecoration(
                      'Rechercher',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          _searchController.clear();
                          await context.read<ClientsProvider>().viderRecherche();
                        },
                      ),
                    ),
                    onChanged: (value) async {
                      final provider = context.read<ClientsProvider>();
                      await provider.setSearchQuery(value);
                      if (value.length >= 2) {
                        await provider.rechercherClients(value, sauvegarder: false);
                      } else if (value.isEmpty) {
                        await provider.chargerClients();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 1,
                  child: DropdownButtonFormField<String>(
                    initialValue: _typeFilter,
                    isExpanded: true,
                    isDense: true,
                    style: kFilterTextStyle.copyWith(color: Theme.of(context).colorScheme.onSurface),
                    decoration: filterDecoration('Type'),
                    items: const [
                      DropdownMenuItem<String>(value: '', child: Text('Tous', style: kFilterTextStyle)),
                      DropdownMenuItem<String>(value: 'particulier', child: Text('Particulier', style: kFilterTextStyle)),
                      DropdownMenuItem<String>(value: 'pro', child: Text('Professionnel (Pro)', style: kFilterTextStyle)),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _typeFilter = value ?? '';
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Consumer<ClientsProvider>(
              builder: (context, provider, child) {
                if (provider.isLoading) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (provider.lastError != null) {
                  return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Impossible de charger les clients : ${provider.lastError}'),
                    TextButton(onPressed: provider.appliquerRecherchePersistante, child: const Text('Réessayer')),
                  ]));
                }
                final filteredClients = _typeFilter.isEmpty
                    ? provider.clientsPage
                    : provider.clientsPage.where((c) => c.typeClient == _typeFilter).toList();

                if (filteredClients.isEmpty) {
                  return const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.people_outlined, size: 64, color: Colors.grey),
                        SizedBox(height: 16),
                        Text('Aucun client', style: TextStyle(fontSize: 18, color: Colors.grey)),
                      ],
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: filteredClients.length + (provider.hasMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == filteredClients.length) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: TextButton.icon(
                            onPressed: provider.chargerPlus,
                            icon: const Icon(Icons.expand_more),
                            label: const Text('Charger plus'),
                          ),
                        ),
                      );
                    }
                    return _buildClientTile(filteredClients[index]);
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showClientFormDialog(),
        icon: const Icon(Icons.person_add),
        label: const Text('Nouveau Client'),
      ),
    );
  }

  Widget _buildClientTile(Client client) {
    final auth = context.watch<AuthProvider>();
    final role = (auth.user?['role'] ?? '').toString();
    final canDeleteClient = auth.hasPermission('clients.delete') || role == 'gestionnaire_ferme';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Colors.green.shade100,
          child: Text(
            '${client.prenom[0]}${client.nom[0]}',
            style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.bold),
          ),
        ),
        title: Text(client.nomComplet, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(client.telephone),
            Text(client.typeClient == 'pro' ? 'Client Pro' : 'Client Particulier'),
            if (client.entreprise.isNotEmpty) Text(client.entreprise, style: const TextStyle(fontStyle: FontStyle.italic)),
          ],
        ),
        trailing: SizedBox(
          width: canDeleteClient ? 130 : 90,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (canDeleteClient)
                IconButton(
                  tooltip: 'Archiver client',
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  onPressed: () => _confirmDeleteClient(client),
                ),
              IconButton(
                tooltip: 'Modifier client',
                icon: const Icon(Icons.edit),
                onPressed: () => _showClientFormDialog(client: client),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
        onTap: () => _showClientDetails(client),
      ),
    );
  }

  void _showClientDetails(Client client) {
    final auth = context.read<AuthProvider>();
    final role = (auth.user?['role'] ?? '').toString();
    final canDeleteClient = auth.hasPermission('clients.delete') || role == 'gestionnaire_ferme';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        minChildSize: 0.3,
        expand: false,
        builder: (_, scrollController) => SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: CircleAvatar(
                  radius: 36,
                  backgroundColor: Colors.green.shade100,
                  child: Text(
                    '${client.prenom[0]}${client.nom[0]}',
                    style: TextStyle(fontSize: 24, color: Colors.green.shade700),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Center(child: Text(client.nomComplet, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
              if (client.entreprise.isNotEmpty)
                Center(child: Text(client.entreprise, style: const TextStyle(fontSize: 16, color: Colors.grey))),
              const SizedBox(height: 24),
              _infoRow(Icons.phone, 'Téléphone', client.telephone),
              if (client.email.isNotEmpty) _infoRow(Icons.email, 'Email', client.email),
              if (client.adresse.isNotEmpty) _infoRow(Icons.location_on, 'Adresse', client.adresse),
              _infoRow(Icons.badge, 'Type client', client.typeClient == 'pro' ? 'Professionnel' : 'Particulier'),
              if (client.commentaireActivite.isNotEmpty) _infoRow(Icons.work_outline, 'Activité', client.commentaireActivite),
              if (client.notes.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text('Notes', style: TextStyle(fontWeight: FontWeight.bold)),
                Text(client.notes),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showClientFormDialog(client: client);
                  },
                  icon: const Icon(Icons.edit),
                  label: const Text('Modifier le client'),
                ),
              ),
              if (canDeleteClient) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _confirmDeleteClient(client);
                    },
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    label: const Text('Archiver le client', style: TextStyle(color: Colors.redAccent)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteClient(Client client) async {
    final clientId = client.id;
    if (clientId == null || clientId.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Client invalide, recharge la liste puis réessaie')),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Archiver client'),
        content: Text('Archiver "${client.nomComplet}" ? Son historique sera conservé.'),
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

    if (confirm != true || !mounted) return;

    final ok = await context.read<ClientsProvider>().supprimerClient(clientId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Client archivé' : (context.read<ClientsProvider>().lastError ?? 'Archivage impossible'))),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: Colors.green),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
              Text(value, style: const TextStyle(fontSize: 16)),
            ],
          ),
        ],
      ),
    );
  }

  void _showClientFormDialog({Client? client}) {
    final isEdit = client != null;
    final nomController = TextEditingController();
    final prenomController = TextEditingController();
    final telephoneController = TextEditingController();
    final emailController = TextEditingController();
    final adresseController = TextEditingController();
    final entrepriseController = TextEditingController();
    final activiteController = TextEditingController();
    final notesController = TextEditingController();
    String typeClient = client?.typeClient ?? 'particulier';

    if (isEdit) {
      nomController.text = client.nom;
      prenomController.text = client.prenom;
      telephoneController.text = client.telephone;
      emailController.text = client.email;
      adresseController.text = client.adresse;
      entrepriseController.text = client.entreprise;
      activiteController.text = client.commentaireActivite;
      notesController.text = client.notes;
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Modifier Client' : 'Nouveau Client'),
          content: AppFormBody([
            const FormSection('Identité', icon: Icons.person_outline),
            TextField(
              controller: prenomController,
              decoration: const InputDecoration(
                labelText: 'Prénom *',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
            ),
            TextField(
              controller: nomController,
              decoration: const InputDecoration(
                labelText: 'Nom *',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            InternationalPhoneField(controller: telephoneController, labelText: 'Téléphone *'),
            TextField(
              controller: emailController,
              decoration: const InputDecoration(
                labelText: 'Email',
                prefixIcon: Icon(Icons.email_outlined),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            const FormSection('Localisation & activité', icon: Icons.place_outlined),
            TextField(
              controller: adresseController,
              decoration: const InputDecoration(
                labelText: 'Adresse *',
                prefixIcon: Icon(Icons.home_outlined),
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: typeClient,
              decoration: const InputDecoration(
                labelText: 'Type client *',
                prefixIcon: Icon(Icons.group_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'particulier', child: Text('Particulier')),
                DropdownMenuItem(value: 'pro', child: Text('Professionnel (Pro)')),
              ],
              onChanged: (v) => setDialogState(() => typeClient = v ?? 'particulier'),
            ),
            TextField(
              controller: activiteController,
              decoration: const InputDecoration(
                labelText: 'Activité / commentaire *',
                prefixIcon: Icon(Icons.work_outline),
              ),
              maxLines: 2,
            ),
            TextField(
              controller: entrepriseController,
              decoration: const InputDecoration(
                labelText: 'Entreprise',
                prefixIcon: Icon(Icons.business_outlined),
              ),
            ),
            TextField(
              controller: notesController,
              decoration: const InputDecoration(
                labelText: 'Notes',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                if (nomController.text.trim().isEmpty ||
                    prenomController.text.trim().isEmpty ||
                    adresseController.text.trim().isEmpty ||
                    activiteController.text.trim().isEmpty) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Renseigne tous les champs obligatoires (*)')),
                  );
                  return;
                }

                if (!isValidInternationalPhone(telephoneController.text.trim())) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Téléphone invalide. Exemple: +221 77 12 34 56')),
                  );
                  return;
                }

                if (isEdit && (client.id == null || client.id!.isEmpty)) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Client invalide, recharge la liste puis réessaie')),
                  );
                  return;
                }

                final clientsProvider = context.read<ClientsProvider>();
                final navigator = Navigator.of(dialogContext);

                final payload = {
                  'nom': nomController.text.trim(),
                  'prenom': prenomController.text.trim(),
                  'telephone': telephoneController.text.trim(),
                  'email': emailController.text.trim(),
                  'adresse': adresseController.text.trim(),
                  'typeClient': typeClient,
                  'commentaireActivite': activiteController.text.trim(),
                  'entreprise': entrepriseController.text.trim(),
                  'notes': notesController.text.trim(),
                };

                bool ok;
                if (isEdit) {
                  ok = await clientsProvider.mettreAJourClient(client.id!, payload);
                } else {
                  ok = await clientsProvider.ajouterClient(payload);
                }

                if (!mounted) return;
                navigator.pop();
                final errorDetail = clientsProvider.lastError;
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? (isEdit ? 'Client modifié' : 'Client ajouté')
                          : 'Erreur ${isEdit ? 'modification' : 'création'} client${errorDetail != null && errorDetail.isNotEmpty ? ': $errorDetail' : ''}',
                    ),
                  ),
                );
              },
              child: Text(isEdit ? 'Enregistrer' : 'Ajouter'),
            ),
          ],
        ),
      ),
    );
  }
}
