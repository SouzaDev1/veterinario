import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/reproduction/protocol_schedule.dart';
import '../../data/health_stock_repository.dart';
import '../../data/reproduction_repository.dart';
import '../../data/veterinary_repository.dart';

class ReproductionScreen extends StatefulWidget {
  const ReproductionScreen({required this.database, super.key});

  final Database database;

  @override
  State<ReproductionScreen> createState() => _ReproductionScreenState();
}

class _ReproductionScreenState extends State<ReproductionScreen> {
  late final VeterinaryRepository _animalsRepository;
  late final ReproductionRepository _repository;
  List<AnimalRecord> _animals = [];
  List<ReproductionProtocol> _protocols = [];
  List<ReproductionTask> _tasks = [];
  ReproductionSettings? _settings;
  Object? _loadError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _animalsRepository = VeterinaryRepository(widget.database);
    _repository = ReproductionRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final settings = await _repository.getSettings();
      final animals = await _animalsRepository.getAnimals();
      final protocols = await _repository.getProtocols();
      final tasks = await _repository.getPendingTasks();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _animals = animals;
        _protocols = protocols;
        _tasks = tasks;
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

  Future<void> _startProtocol() async {
    final eligibleAnimals = _animals
        .where((animal) => animal.status == AnimalStatus.empty)
        .toList();
    if (eligibleAnimals.isEmpty) {
      _showMessage('Cadastre um animal com situação Vazia para iniciar.');
      return;
    }
    var selectedAnimalId = eligibleAnimals.first.id;
    final dates = calculateProtocolDates(
      DateTime.now(),
      d8OffsetDays: _settings!.d8OffsetDays,
      d10OffsetDays: _settings!.d10OffsetDays,
    );
    final started = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Iniciar protocolo'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedAnimalId,
                  decoration: const InputDecoration(labelText: 'Animal'),
                  items: [
                    for (final animal in eligibleAnimals)
                      DropdownMenuItem(
                        value: animal.id,
                        child: Text('${animal.earTag} · ${animal.farmName}'),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedAnimalId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text('D0  ${_formatDate(dates.d0)}'),
                Text('D8  ${_formatDate(dates.d8)}'),
                Text('D10  ${_formatDate(dates.d10)}'),
                const SizedBox(height: 8),
                const Text(
                  'O D0 será registrado para hoje. Confira o animal e as datas.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ),
    );
    if (started != true) return;
    try {
      await _repository.startProtocol(
        animalId: selectedAnimalId,
        startDate: DateTime.now(),
      );
      await _load();
    } catch (error) {
      _showMessage('Não foi possível iniciar: $error');
    }
  }

  Future<void> _editSettings() async {
    final current = _settings!;
    final d8 = TextEditingController(text: '${current.d8OffsetDays}');
    final d10 = TextEditingController(text: '${current.d10OffsetDays}');
    final diagnosis = TextEditingController(
      text: '${current.diagnosisAfterInseminationDays}',
    );
    final gestation = TextEditingController(text: '${current.gestationDays}');
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Configurar reprodução'),
        content: SizedBox(
          width: 380,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _daysField(d8, 'Intervalo até D8 (dias)'),
                _daysField(d10, 'Intervalo até D10 (dias)'),
                _daysField(diagnosis, 'Diagnóstico após IA (dias)'),
                _daysField(gestation, 'Gestação até o parto (dias)'),
                const SizedBox(height: 8),
                const Text(
                  'As alterações valem para protocolos iniciados daqui em diante.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              try {
                await _repository.saveSettings(
                  d8OffsetDays: int.parse(d8.text),
                  d10OffsetDays: int.parse(d10.text),
                  diagnosisAfterInseminationDays: int.parse(diagnosis.text),
                  gestationDays: int.parse(gestation.text),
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
    d8.dispose();
    d10.dispose();
    diagnosis.dispose();
    gestation.dispose();
    if (saved == true) await _load();
  }

  Widget _daysField(TextEditingController controller, String label) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          controller: controller,
          decoration: InputDecoration(labelText: label),
          keyboardType: TextInputType.number,
          validator: (value) {
            final days = int.tryParse(value ?? '');
            return days == null || days < 1 ? 'Informe dias válidos' : null;
          },
        ),
      );

  Future<void> _completeStep(
    ReproductionProtocol protocol,
    ReproductionStep step,
  ) async {
    if (step.code == 'D10') {
      await _recordInsemination(protocol);
      return;
    }
    List<StockItemRecord> stockItems;
    try {
      stockItems = await HealthStockRepository(widget.database).getStock(
        farmId: protocol.farmId,
      );
    } catch (error) {
      if (mounted) {
        _showMessage('Não foi possível carregar o estoque: $error');
      }
      return;
    }
    if (!mounted) return;

    final quantity = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var selectedDate = DateTime.now();
    String? stockItemId;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Concluir ${step.code} · ${protocol.earTag}'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final selected = await showDatePicker(
                          context: dialogContext,
                          initialDate: selectedDate,
                          firstDate: DateTime(1950),
                          lastDate: DateTime.now(),
                        );
                        if (selected != null) {
                          setDialogState(() => selectedDate = selected);
                        }
                      },
                      icon: const Icon(Icons.calendar_today),
                      label: Text('Data: ${_formatDate(selectedDate)}'),
                    ),
                    DropdownButtonFormField<String?>(
                      initialValue: stockItemId,
                      decoration: const InputDecoration(
                        labelText: 'Insumo usado no estoque (opcional)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Sem baixa automática'),
                        ),
                        for (final item in stockItems)
                          DropdownMenuItem<String?>(
                            value: item.id,
                            child: Text(
                              '${item.productName} · '
                              '${_formatQuantity(item.quantityOnHand)} ${item.unit}',
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        setDialogState(() {
                          stockItemId = value;
                          quantity.clear();
                        });
                      },
                    ),
                    if (stockItemId != null)
                      TextFormField(
                        controller: quantity,
                        decoration: InputDecoration(
                          labelText:
                              'Quantidade (${_selectedStockUnit(stockItems, stockItemId)})',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: _positiveNumberValidator,
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Concluir etapa'),
            ),
          ],
        ),
      ),
    );
    final usedQuantity =
        stockItemId == null ? null : _parseNumber(quantity.text);
    quantity.dispose();
    if (saved != true) return;
    try {
      await _repository.completeStep(
        protocolId: protocol.id,
        code: step.code,
        completedOn: selectedDate,
        stockItemId: stockItemId,
        quantityUsed: usedQuantity,
      );
      if (!mounted) return;
      await _load();
    } catch (error) {
      if (mounted) {
        _showMessage('Não foi possível registrar a etapa: $error');
      }
    }
  }

  Future<void> _recordInsemination(ReproductionProtocol protocol) async {
    final bull = TextEditingController();
    final batch = TextEditingController();
    final inseminator = TextEditingController();
    final quantity = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var occurredOn = DateTime.now();
    String? stockItemId;
    List<StockItemRecord> stockItems;
    try {
      stockItems = await HealthStockRepository(widget.database).getStock(
        farmId: protocol.farmId,
      );
    } catch (error) {
      if (mounted) {
        _showMessage('Não foi possível carregar o estoque: $error');
      }
      bull.dispose();
      batch.dispose();
      inseminator.dispose();
      quantity.dispose();
      return;
    }
    if (!mounted) {
      bull.dispose();
      batch.dispose();
      inseminator.dispose();
      quantity.dispose();
      return;
    }
    final recorded = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Registrar IA · ${protocol.earTag}'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: bull,
                      decoration: const InputDecoration(
                        labelText: 'Touro ou sêmen',
                      ),
                      validator: _requiredValidator,
                    ),
                    TextFormField(
                      controller: batch,
                      decoration: const InputDecoration(labelText: 'Partida'),
                      validator: _requiredValidator,
                    ),
                    TextFormField(
                      controller: inseminator,
                      decoration: const InputDecoration(
                        labelText: 'Inseminador',
                      ),
                      validator: _requiredValidator,
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final selected = await showDatePicker(
                          context: dialogContext,
                          initialDate: occurredOn,
                          firstDate: DateTime(1950),
                          lastDate: DateTime.now(),
                        );
                        if (selected != null) {
                          setDialogState(() => occurredOn = selected);
                        }
                      },
                      icon: const Icon(Icons.calendar_today),
                      label: Text('Data da IA: ${_formatDate(occurredOn)}'),
                    ),
                    DropdownButtonFormField<String?>(
                      initialValue: stockItemId,
                      decoration: const InputDecoration(
                        labelText: 'Sêmen/insumo no estoque (opcional)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Sem baixa automática'),
                        ),
                        for (final item in stockItems)
                          DropdownMenuItem<String?>(
                            value: item.id,
                            child: Text(
                              '${item.productName} · '
                              '${_formatQuantity(item.quantityOnHand)} ${item.unit}',
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        setDialogState(() {
                          stockItemId = value;
                          quantity.clear();
                        });
                      },
                    ),
                    if (stockItemId != null)
                      TextFormField(
                        controller: quantity,
                        decoration: InputDecoration(
                          labelText:
                              'Quantidade (${_selectedStockUnit(stockItems, stockItemId)})',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: _positiveNumberValidator,
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                try {
                  await _repository.recordInsemination(
                    protocolId: protocol.id,
                    occurredOn: occurredOn,
                    bullOrSemen: bull.text,
                    semenBatch: batch.text,
                    inseminator: inseminator.text,
                    stockItemId: stockItemId,
                    quantityUsed:
                        stockItemId == null ? null : _parseNumber(quantity.text),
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
              child: const Text('Registrar inseminação'),
            ),
          ],
        ),
      ),
    );
    bull.dispose();
    batch.dispose();
    inseminator.dispose();
    quantity.dispose();
    if (recorded == true && mounted) await _load();
  }

  Future<void> _recordDiagnosis(ReproductionTask task) async {
    if (task.protocolId == null) return;
    final result = await showDialog<PregnancyResult>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Diagnóstico · ${task.earTag}'),
        content: const Text('Selecione o resultado confirmado pelo veterinário.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          for (final result in PregnancyResult.values)
            FilledButton.tonal(
              onPressed: () => Navigator.pop(dialogContext, result),
              child: Text(switch (result) {
                PregnancyResult.pregnant => 'Prenhe',
                PregnancyResult.empty => 'Vazia',
                PregnancyResult.repeatProtocol => 'Repetir protocolo',
              }),
            ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    final examinedOn = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
    );
    if (examinedOn == null) return;
    try {
      await _repository.recordDiagnosis(
        protocolId: task.protocolId!,
        examinedOn: examinedOn,
        result: result,
      );
      await _load();
    } catch (error) {
      _showMessage('Não foi possível registrar o diagnóstico: $error');
    }
  }

  Future<void> _recordCalving(ReproductionTask task) async {
    if (task.protocolId == null) return;
    final tag = TextEditingController();
    final breed = TextEditingController();
    final lot = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var occurredOn = DateTime.now();
    final registered = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Registrar parto · ${task.earTag}'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: tag,
                    decoration: const InputDecoration(
                      labelText: 'Brinco da cria',
                    ),
                    validator: _requiredValidator,
                  ),
                  TextFormField(
                    controller: breed,
                    decoration: const InputDecoration(labelText: 'Raça'),
                    validator: _requiredValidator,
                  ),
                  TextFormField(
                    controller: lot,
                    decoration: const InputDecoration(labelText: 'Lote'),
                    validator: _requiredValidator,
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: dialogContext,
                        initialDate: occurredOn,
                        firstDate: DateTime(1950),
                        lastDate: DateTime.now(),
                      );
                      if (selected != null) {
                        setDialogState(() => occurredOn = selected);
                      }
                    },
                    icon: const Icon(Icons.calendar_today),
                    label: Text('Data do parto: ${_formatDate(occurredOn)}'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                try {
                  await _repository.recordCalving(
                    protocolId: task.protocolId!,
                    occurredOn: occurredOn,
                    calfEarTag: tag.text,
                    calfBreed: breed.text,
                    calfLot: lot.text,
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
              child: const Text('Salvar parto e cria'),
            ),
          ],
        ),
      ),
    );
    tag.dispose();
    breed.dispose();
    lot.dispose();
    if (registered == true) await _load();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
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
              const Text('Não foi possível carregar reprodução.'),
              const SizedBox(height: 8),
              Text(_loadError.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _load,
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }
    final eligible = _animals.any(
      (animal) => animal.status == AnimalStatus.empty,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 112),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Reprodução',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ),
            IconButton(
              tooltip: 'Configurar intervalos',
              onPressed: _editSettings,
              icon: const Icon(Icons.tune),
            ),
            IconButton.filledTonal(
              tooltip: 'Iniciar protocolo',
              onPressed: eligible ? _startProtocol : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'D8: ${_settings!.d8OffsetDays} dias · '
              'D10: ${_settings!.d10OffsetDays} dias · '
              'Diagnóstico: ${_settings!.diagnosisAfterInseminationDays} dias · '
              'Gestação: ${_settings!.gestationDays} dias',
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('Protocolos ativos', style: Theme.of(context).textTheme.titleLarge),
        if (_protocols.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.autorenew),
              title: Text('Nenhum protocolo ativo'),
              subtitle: Text('Inicie um protocolo para acompanhar D0, D8 e D10.'),
            ),
          )
        else
          for (final protocol in _protocols) _protocolCard(protocol),
        const SizedBox(height: 16),
        Text('Próximos eventos', style: Theme.of(context).textTheme.titleLarge),
        if (_tasks.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.event_available),
              title: Text('Nenhuma pendência reprodutiva'),
            ),
          )
        else
          for (final task in _tasks) _taskCard(task),
      ],
    );
  }

  Widget _protocolCard(ReproductionProtocol protocol) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${protocol.earTag} · ${protocol.farmName}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              Text('Iniciado em ${_formatDate(protocol.startDate)}'),
              const SizedBox(height: 8),
              FutureBuilder<List<ReproductionStep>>(
                future: _repository.getSteps(protocol.id),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Text('Falha ao carregar etapas: ${snapshot.error}');
                  }
                  if (!snapshot.hasData) {
                    return const LinearProgressIndicator();
                  }
                  final steps = snapshot.data!;
                  return Column(
                    children: [
                      for (final step in steps)
                        _stepRow(protocol, step, steps),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );

  Widget _stepRow(
    ReproductionProtocol protocol,
    ReproductionStep step,
    List<ReproductionStep> steps,
  ) {
    final previous = switch (step.code) {
      'D8' => steps.firstWhere((item) => item.code == 'D0'),
      'D10' => steps.firstWhere((item) => item.code == 'D8'),
      _ => null,
    };
    final progress = getProtocolStepProgress(
      dueDate: step.dueDate,
      today: DateTime.now(),
      completedOn: step.completedOn,
      prerequisiteCompleted: previous == null || previous.completedOn != null,
    );
    final label = switch (progress.status) {
      ProtocolStepStatus.completed => 'Feito',
      ProtocolStepStatus.blocked => 'Aguardando etapa anterior',
      ProtocolStepStatus.overdue => 'Atrasado',
      ProtocolStepStatus.today => 'Hoje',
      ProtocolStepStatus.upcoming => 'Em ${progress.daysRemaining} dias',
    };
    final canComplete = step.completedOn == null &&
        progress.status != ProtocolStepStatus.blocked;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        progress.status == ProtocolStepStatus.completed
            ? Icons.check_circle
            : Icons.schedule,
        color: progress.status == ProtocolStepStatus.overdue
            ? Theme.of(context).colorScheme.error
            : null,
      ),
      title: Text('${step.code} · ${_formatDate(step.dueDate)}'),
      subtitle: Text(label),
      trailing: canComplete
          ? TextButton(
              onPressed: () => _completeStep(protocol, step),
              child: Text(step.code == 'D10' ? 'Registrar IA' : 'Marcar feito'),
            )
          : null,
    );
  }

  Widget _taskCard(ReproductionTask task) => Card(
        child: ListTile(
          leading: Icon(
            task.title == 'Parto previsto'
                ? Icons.child_friendly
                : task.title == 'Diagnóstico de prenhez'
                    ? Icons.fact_check
                    : Icons.event,
          ),
          title: Text('${task.title} · ${task.earTag ?? ''}'),
          subtitle: Text(
            '${task.farmName} · ${_formatDate(task.dueDate)}',
            style: TextStyle(
              color: calendarDate(task.dueDate).isBefore(
                calendarDate(DateTime.now()),
              )
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          ),
          trailing: switch (task.title) {
            'Diagnóstico de prenhez' => TextButton(
                onPressed: () => _recordDiagnosis(task),
                child: const Text('Registrar'),
              ),
            'Parto previsto' => TextButton(
                onPressed: () => _recordCalving(task),
                child: const Text('Registrar parto'),
              ),
            _ => null,
          },
        ),
      );
}

String? _requiredValidator(String? value) =>
    value == null || value.trim().isEmpty ? 'Campo obrigatório' : null;

double? _parseNumber(String value) =>
    double.tryParse(value.trim().replaceAll(',', '.'));

String? _positiveNumberValidator(String? value) {
  final number = _parseNumber(value ?? '');
  return number == null || !number.isFinite || number <= 0
      ? 'Informe uma quantidade maior que zero'
      : null;
}

String _selectedStockUnit(
  List<StockItemRecord> stockItems,
  String? stockItemId,
) =>
    stockItems.firstWhere((item) => item.id == stockItemId).unit;

String _formatQuantity(double value) => value
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.year}';
