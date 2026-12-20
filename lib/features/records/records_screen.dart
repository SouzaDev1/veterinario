import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/veterinary_repository.dart';
import '../health/health_stock_screen.dart';
import '../reports/reports_screen.dart';

class AnimalRecordsScreen extends StatefulWidget {
  const AnimalRecordsScreen({
    required this.database,
    required this.onManageFarms,
    super.key,
  });

  final Database database;
  final VoidCallback onManageFarms;

  @override
  State<AnimalRecordsScreen> createState() => _AnimalRecordsScreenState();
}

class _AnimalRecordsScreenState extends State<AnimalRecordsScreen> {
  late final VeterinaryRepository _repository;
  List<FarmRecord> _farms = [];
  List<AnimalRecord> _animals = [];
  String _search = '';
  String? _farmId;
  Object? _loadError;
  bool _loading = true;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _repository = VeterinaryRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final farms = await _repository.getFarms();
      final animals = await _repository.getAnimals(
        search: _search,
        farmId: _farmId,
      );
      if (!mounted) return;
      setState(() {
        _farms = farms;
        _animals = animals;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _openAnimalForm({AnimalRecord? animal}) async {
    if (_farms.isEmpty) {
      widget.onManageFarms();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cadastre uma fazenda antes do animal.')),
      );
      return;
    }

    final earTagController = TextEditingController(text: animal?.earTag ?? '');
    final breedController = TextEditingController(text: animal?.breed ?? '');
    final lotController = TextEditingController(text: animal?.lot ?? '');
    var selectedFarmId = animal?.farmId ?? _farms.first.id;
    var selectedStatus = animal?.status ?? AnimalStatus.empty;
    var birthDate = animal?.birthDate;
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(animal == null ? 'Cadastrar animal' : 'Editar animal'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedFarmId,
                      decoration: const InputDecoration(labelText: 'Fazenda'),
                      items: [
                        for (final farm in _farms)
                          DropdownMenuItem(
                            value: farm.id,
                            child: Text(farm.name),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedFarmId = value);
                        }
                      },
                    ),
                    TextFormField(
                      controller: earTagController,
                      decoration: const InputDecoration(labelText: 'Brinco'),
                      textCapitalization: TextCapitalization.characters,
                      validator: _requiredValidator,
                    ),
                    TextFormField(
                      controller: breedController,
                      decoration: const InputDecoration(labelText: 'Raça'),
                      validator: _requiredValidator,
                    ),
                    TextFormField(
                      controller: lotController,
                      decoration: const InputDecoration(labelText: 'Lote'),
                      validator: _requiredValidator,
                    ),
                    DropdownButtonFormField<AnimalStatus>(
                      initialValue: selectedStatus,
                      decoration: const InputDecoration(labelText: 'Situação'),
                      items: [
                        for (final status in AnimalStatus.values)
                          DropdownMenuItem(
                            value: status,
                            child: Text(status.label),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedStatus = value);
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () async {
                          final selected = await showDatePicker(
                            context: dialogContext,
                            initialDate: birthDate ?? DateTime.now(),
                            firstDate: DateTime(1950),
                            lastDate: DateTime.now(),
                          );
                          if (selected != null) {
                            setDialogState(() => birthDate = selected);
                          }
                        },
                        icon: const Icon(Icons.calendar_today),
                        label: Text(
                          birthDate == null
                              ? 'Adicionar nascimento (opcional)'
                              : 'Nascimento: ${_formatDate(birthDate!)}',
                        ),
                      ),
                    ),
                    if (birthDate != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () =>
                              setDialogState(() => birthDate = null),
                          child: const Text('Remover data de nascimento'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                try {
                  if (animal == null) {
                    await _repository.addAnimal(
                      farmId: selectedFarmId,
                      earTag: earTagController.text,
                      breed: breedController.text,
                      lot: lotController.text,
                      status: selectedStatus,
                      birthDate: birthDate,
                    );
                  } else {
                    await _repository.updateAnimal(
                      id: animal.id,
                      farmId: selectedFarmId,
                      earTag: earTagController.text,
                      breed: breedController.text,
                      lot: lotController.text,
                      status: selectedStatus,
                      birthDate: birthDate,
                    );
                  }
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext, true);
                  }
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(content: Text(error.toString())),
                    );
                  }
                }
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );

    earTagController.dispose();
    breedController.dispose();
    lotController.dispose();
    if (saved == true) {
      await _load();
    }
  }

  Future<void> _archiveAnimal(AnimalRecord animal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Arquivar animal?'),
        content: Text(
          'O animal ${animal.earTag} sairá das listas ativas. '
          'O cadastro não será apagado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Arquivar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _repository.archiveAnimal(animal.id);
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível arquivar: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Não foi possível carregar os animais.'),
              const SizedBox(height: 8),
              Text(_loadError.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Tentar novamente')),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Animais',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Cadastrar animal',
                onPressed: _farms.isEmpty ? null : () => _openAnimalForm(),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Buscar brinco, raça, lote ou fazenda',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) {
              _search = value;
              _searchDebounce?.cancel();
              _searchDebounce = Timer(
                const Duration(milliseconds: 250),
                _load,
              );
            },
          ),
        ),
        if (_farms.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButtonFormField<String>(
              initialValue: _farmId ?? '',
              decoration: const InputDecoration(labelText: 'Filtrar fazenda'),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Todas as fazendas'),
                ),
                for (final farm in _farms)
                  DropdownMenuItem(
                    value: farm.id,
                    child: Text(farm.name),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  _farmId = value.isEmpty ? null : value;
                  _load();
                }
              },
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _farms.isEmpty
                  ? _EmptyRecords(
                      icon: Icons.agriculture_outlined,
                      title: 'Cadastre uma fazenda primeiro',
                      message:
                          'Depois você poderá adicionar os animais e buscar '
                          'por brinco, raça, lote ou fazenda.',
                      actionLabel: 'Cadastrar fazenda',
                      onAction: widget.onManageFarms,
                    )
                  : _animals.isEmpty
                      ? _EmptyRecords(
                          icon: Icons.pets_outlined,
                          title: 'Nenhum animal encontrado',
                          message:
                              'Cadastre um animal ou ajuste os filtros de busca.',
                          actionLabel: 'Cadastrar animal',
                          onAction: () => _openAnimalForm(),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                          itemCount: _animals.length,
                          itemBuilder: (context, index) {
                            final animal = _animals[index];
                            return Card(
                              child: ListTile(
                                leading: const CircleAvatar(
                                  child: Icon(Icons.pets),
                                ),
                                title: Text(
                                  animal.earTag,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  '${animal.breed} · ${animal.farmName}\n'
                                  'Lote ${animal.lot} · ${animal.status.label}',
                                ),
                                isThreeLine: true,
                                trailing: PopupMenuButton<String>(
                                  onSelected: (action) {
                                    if (action == 'edit') {
                                      _openAnimalForm(animal: animal);
                                    } else {
                                      _archiveAnimal(animal);
                                    }
                                  },
                                  itemBuilder: (context) => const [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text('Editar'),
                                    ),
                                    PopupMenuItem(
                                      value: 'archive',
                                      child: Text('Arquivar'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}

class FarmManagementScreen extends StatefulWidget {
  const FarmManagementScreen({required this.database, super.key});

  final Database database;

  @override
  State<FarmManagementScreen> createState() => _FarmManagementScreenState();
}

class _FarmManagementScreenState extends State<FarmManagementScreen> {
  late final VeterinaryRepository _repository;
  List<FarmRecord> _farms = [];
  VeterinarianProfile? _profile;
  Object? _loadError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _repository = VeterinaryRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final profile = await _repository.getVeterinarian();
      final farms = await _repository.getFarms();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _farms = farms;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  Future<void> _editProfile() async {
    final name = TextEditingController(text: _profile?.fullName ?? '');
    final phone = TextEditingController(text: _profile?.phone ?? '');
    var salutation = _profile?.salutation ?? 'Dr.';
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Perfil do veterinário'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: salutation,
                  decoration: const InputDecoration(labelText: 'Tratamento'),
                  items: const [
                    DropdownMenuItem(value: 'Dr.', child: Text('Dr.')),
                    DropdownMenuItem(value: 'Dra.', child: Text('Dra.')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => salutation = value);
                    }
                  },
                ),
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nome completo'),
                  validator: _requiredValidator,
                  textCapitalization: TextCapitalization.words,
                ),
                TextFormField(
                  controller: phone,
                  decoration: const InputDecoration(labelText: 'Telefone'),
                  keyboardType: TextInputType.phone,
                  validator: _requiredValidator,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                try {
                  await _repository.saveVeterinarian(
                    salutation: salutation,
                    fullName: name.text,
                    phone: phone.text,
                  );
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext, true);
                  }
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(content: Text(error.toString())),
                    );
                  }
                }
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    phone.dispose();
    if (saved == true) await _load();
  }

  Future<void> _addFarm() async {
    if (_profile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cadastre o perfil do veterinário antes da fazenda.'),
        ),
      );
      await _editProfile();
      if (!mounted) return;
      if (_profile == null) return;
    }

    final name = TextEditingController();
    final client = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cadastrar fazenda'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome da fazenda'),
                validator: _requiredValidator,
                textCapitalization: TextCapitalization.words,
              ),
              TextFormField(
                controller: client,
                decoration: const InputDecoration(labelText: 'Cliente/proprietário'),
                validator: _requiredValidator,
                textCapitalization: TextCapitalization.words,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              try {
                await _repository.addFarm(
                  name: name.text,
                  clientName: client.text,
                );
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, true);
                }
              } catch (error) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text(error.toString())),
                  );
                }
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    name.dispose();
    client.dispose();
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Não foi possível carregar os dados locais.'),
              const SizedBox(height: 8),
              Text(_loadError.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Tentar novamente')),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              foregroundColor:
                  Theme.of(context).colorScheme.onPrimaryContainer,
              child: _profile == null
                  ? const Icon(Icons.person_outline)
                  : Text(_profileInitials(_profile!.fullName)),
            ),
            title: Text(
              _profile == null
                  ? 'Perfil do veterinário'
                  : '${_profile!.salutation} ${_profile!.fullName}',
            ),
            subtitle: Text(
              _profile?.phone ?? 'Adicione seu nome e telefone para começar.',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: _editProfile,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                'Fazendas',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton.filledTonal(
              onPressed: _addFarm,
              tooltip: 'Cadastrar fazenda',
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        if (_farms.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text('Nenhuma fazenda cadastrada.'),
            ),
          )
        else
          for (final farm in _farms)
            Card(
              child: ListTile(
                leading: const Icon(Icons.agriculture_outlined),
                title: Text(farm.name),
                subtitle: Text(farm.clientName),
              ),
            ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.cloud_off_outlined),
            title: const Text('Dados no aparelho'),
            subtitle: const Text(
              'Fazendas, animais, tratamentos e estoque ficam neste aparelho.',
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.medical_services_outlined),
            title: const Text('Saúde e estoque'),
            subtitle: const Text(
              'Registre tratamentos, carências e movimentações de estoque.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      HealthStockScreen(database: widget.database),
                ),
              );
              if (mounted) await _load();
            },
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.assessment_outlined),
            title: const Text('Relatórios'),
            subtitle: const Text(
              'Gere e compartilhe relatórios em PDF ou exporte dados em CSV.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ReportsScreen(database: widget.database),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EmptyRecords extends StatelessWidget {
  const _EmptyRecords({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 44, color: const Color(0xFF14532D)),
              const SizedBox(height: 12),
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: onAction, child: Text(actionLabel)),
            ],
          ),
        ),
      );
}

String? _requiredValidator(String? value) =>
    value == null || value.trim().isEmpty ? 'Campo obrigatório.' : null;

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

String _profileInitials(String fullName) {
  final names = fullName
      .trim()
      .split(RegExp(r'\s+'))
      .where((name) => name.isNotEmpty)
      .toList();
  if (names.isEmpty) return '?';
  return names.length == 1
      ? names.first.substring(0, 1).toUpperCase()
      : '${names.first.substring(0, 1)}'
          '${names.last.substring(0, 1)}'.toUpperCase();
}
