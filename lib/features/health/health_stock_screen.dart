import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/reproduction/protocol_schedule.dart';
import '../../data/health_stock_repository.dart';
import '../../data/veterinary_repository.dart';

class HealthStockScreen extends StatefulWidget {
  const HealthStockScreen({required this.database, super.key});

  final Database database;

  @override
  State<HealthStockScreen> createState() => _HealthStockScreenState();
}

class _HealthStockScreenState extends State<HealthStockScreen> {
  late final VeterinaryRepository _records;
  late final HealthStockRepository _repository;
  List<FarmRecord> _farms = [];
  List<AnimalRecord> _animals = [];
  List<StockItemRecord> _stock = [];
  List<TreatmentRecord> _treatments = [];
  Object? _loadError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _records = VeterinaryRepository(widget.database);
    _repository = HealthStockRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final farms = await _records.getFarms();
      final animals = await _records.getAnimals();
      final stock = await _repository.getStock();
      final treatments = await _repository.getTreatments();
      if (!mounted) return;
      setState(() {
        _farms = farms;
        _animals = animals;
        _stock = stock;
        _treatments = treatments;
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
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Saúde e estoque'),
          actions: [
            IconButton(
              tooltip: 'Adicionar produto ao estoque',
              onPressed: _farms.isEmpty ? null : _addStockItem,
              icon: const Icon(Icons.add_box_outlined),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? _errorState()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      children: [
                        Text(
                          'Estoque',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (_farms.isEmpty)
                          const Card(
                            child: ListTile(
                              title: Text('Cadastre uma fazenda primeiro'),
                              subtitle: Text(
                                'Os produtos e tratamentos ficam vinculados à fazenda.',
                              ),
                            ),
                          )
                        else if (_stock.isEmpty)
                          const Card(
                            child: ListTile(
                              leading: Icon(Icons.inventory_2_outlined),
                              title: Text('Nenhum produto cadastrado'),
                              subtitle: Text(
                                'Use o botão no topo para cadastrar um item.',
                              ),
                            ),
                          )
                        else
                          for (final item in _stock) _stockCard(item),
                        const SizedBox(height: 16),
                        Text(
                          'Tratamentos e carências',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (_treatments.isEmpty)
                          const Card(
                            child: ListTile(
                              leading: Icon(Icons.medical_services_outlined),
                              title: Text('Nenhum tratamento registrado'),
                              subtitle: Text(
                                'Registre produto, dose, via e carências para ver as datas de liberação.',
                              ),
                            ),
                          )
                        else
                          for (final treatment in _treatments)
                            _treatmentCard(treatment),
                      ],
                    ),
                  ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _animals.isEmpty ? null : _addTreatment,
          icon: const Icon(Icons.medical_services_outlined),
          label: const Text('Registrar tratamento'),
        ),
      );

  Widget _errorState() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Não foi possível carregar saúde e estoque.'),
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

  Widget _stockCard(StockItemRecord item) => Card(
        child: ListTile(
          leading: Icon(
            item.isLow ? Icons.warning_amber_rounded : Icons.inventory_2_outlined,
            color: item.isLow ? Theme.of(context).colorScheme.error : null,
          ),
          title: Text(item.productName),
          subtitle: Text(
            '${item.farmName} · ${item.category} · '
            'Estoque: ${_formatQuantity(item.quantityOnHand)} ${item.unit} · '
            'mínimo: ${_formatQuantity(item.minimumQuantity)} ${item.unit}'
            '${item.isLow ? '\nESTOQUE BAIXO' : ''}',
            style: TextStyle(
              color: item.isLow ? Theme.of(context).colorScheme.error : null,
            ),
          ),
          isThreeLine: item.isLow,
          trailing: PopupMenuButton<String>(
            tooltip: 'Movimentar estoque',
            onSelected: (action) => _adjustStock(item, action == 'add'),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'add',
                child: Text('Registrar entrada'),
              ),
              PopupMenuItem(
                value: 'remove',
                child: Text('Registrar saída'),
              ),
            ],
          ),
        ),
      );

  Widget _treatmentCard(TreatmentRecord treatment) {
    final today = calendarDate(DateTime.now());
    final milkWithheld = treatment.milkWithdrawalDays > 0 &&
        calendarDate(treatment.milkReleaseOn).isAfter(today);
    final meatWithheld = treatment.meatWithdrawalDays > 0 &&
        calendarDate(treatment.meatReleaseOn).isAfter(today);
    final warningColor = milkWithheld || meatWithheld
        ? Theme.of(context).colorScheme.error
        : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              milkWithheld || meatWithheld
                  ? Icons.warning_amber_rounded
                  : Icons.medical_services_outlined,
              color: warningColor,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${treatment.product} · ${treatment.earTag}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('${treatment.farmName} · ${treatment.dose} · ${treatment.route}'),
                  Text('Aplicado: ${_formatDate(treatment.treatedOn)}'),
                  Text(
                    'Leite liberado a partir de '
                    '${_formatDate(treatment.milkReleaseOn)}'
                    '${milkWithheld ? ' · CARÊNCIA' : ''}',
                    style: TextStyle(color: milkWithheld ? warningColor : null),
                  ),
                  Text(
                    'Carne liberada a partir de '
                    '${_formatDate(treatment.meatReleaseOn)}'
                    '${meatWithheld ? ' · CARÊNCIA' : ''}',
                    style: TextStyle(color: meatWithheld ? warningColor : null),
                  ),
                  if (treatment.notes != null) Text(treatment.notes!),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addStockItem() async {
    final product = TextEditingController();
    final category = TextEditingController();
    final unit = TextEditingController();
    final quantity = TextEditingController(text: '0');
    final minimum = TextEditingController(text: '0');
    final formKey = GlobalKey<FormState>();
    var farmId = _farms.first.id;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cadastrar produto'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: farmId,
                    decoration: const InputDecoration(labelText: 'Fazenda'),
                    items: [
                      for (final farm in _farms)
                        DropdownMenuItem(
                          value: farm.id,
                          child: Text(farm.name),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) farmId = value;
                    },
                  ),
                  TextFormField(
                    controller: product,
                    decoration: const InputDecoration(labelText: 'Produto'),
                    validator: _requiredValidator,
                  ),
                  TextFormField(
                    controller: category,
                    decoration: const InputDecoration(labelText: 'Categoria'),
                    validator: _requiredValidator,
                  ),
                  TextFormField(
                    controller: unit,
                    decoration: const InputDecoration(
                      labelText: 'Unidade (frasco, ml, dose...)',
                    ),
                    validator: _requiredValidator,
                  ),
                  TextFormField(
                    controller: quantity,
                    decoration: const InputDecoration(
                      labelText: 'Quantidade inicial',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: _nonNegativeNumberValidator,
                  ),
                  TextFormField(
                    controller: minimum,
                    decoration: const InputDecoration(
                      labelText: 'Quantidade mínima',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: _nonNegativeNumberValidator,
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
                await _repository.addStockItem(
                  farmId: farmId,
                  productName: product.text,
                  category: category.text,
                  unit: unit.text,
                  quantityOnHand: _parseNumber(quantity.text)!,
                  minimumQuantity: _parseNumber(minimum.text)!,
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
    product.dispose();
    category.dispose();
    unit.dispose();
    quantity.dispose();
    minimum.dispose();
    if (saved == true) await _load();
  }

  Future<void> _adjustStock(StockItemRecord item, bool add) async {
    final quantity = TextEditingController();
    final reason = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(add ? 'Registrar entrada' : 'Registrar saída'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Disponível: ${_formatQuantity(item.quantityOnHand)} ${item.unit}'),
              TextFormField(
                controller: quantity,
                decoration: InputDecoration(labelText: 'Quantidade (${item.unit})'),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: _positiveNumberValidator,
              ),
              TextFormField(
                controller: reason,
                decoration: const InputDecoration(labelText: 'Motivo'),
                validator: _requiredValidator,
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
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              try {
                final amount = _parseNumber(quantity.text)!;
                await _repository.adjustStock(
                  stockItemId: item.id,
                  quantityDelta: add ? amount : -amount,
                  reason: reason.text,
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
    quantity.dispose();
    reason.dispose();
    if (saved == true) await _load();
  }

  Future<void> _addTreatment() async {
    final product = TextEditingController();
    final dose = TextEditingController();
    final route = TextEditingController();
    final quantity = TextEditingController();
    final milkDays = TextEditingController(text: '0');
    final meatDays = TextEditingController(text: '0');
    final notes = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var animalId = _animals.first.id;
    String? stockItemId;
    var treatedOn = DateTime.now();

    List<StockItemRecord> stockForAnimal(String selectedAnimalId) {
      final animal = _animals.firstWhere((record) => record.id == selectedAnimalId);
      return _stock.where((item) => item.farmId == animal.farmId).toList();
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Registrar tratamento'),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: animalId,
                      decoration: const InputDecoration(labelText: 'Animal'),
                      items: [
                        for (final animal in _animals)
                          DropdownMenuItem(
                            value: animal.id,
                            child: Text('${animal.earTag} · ${animal.farmName}'),
                          ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() {
                          animalId = value;
                          stockItemId = null;
                          product.clear();
                          quantity.clear();
                        });
                      },
                    ),
                    DropdownButtonFormField<String?>(
                      initialValue: stockItemId,
                      decoration: const InputDecoration(
                        labelText: 'Baixar do estoque (opcional)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Sem baixa automática'),
                        ),
                        for (final item in stockForAnimal(animalId))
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
                          final selected = value == null
                              ? null
                              : _stock.firstWhere((item) => item.id == value);
                          product.text = selected?.productName ?? '';
                        });
                      },
                    ),
                    TextFormField(
                      controller: product,
                      readOnly: stockItemId != null,
                      decoration: const InputDecoration(labelText: 'Produto'),
                      validator: _requiredValidator,
                    ),
                    if (stockItemId != null)
                      TextFormField(
                        controller: quantity,
                        decoration: const InputDecoration(
                          labelText: 'Quantidade retirada do estoque',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: _positiveNumberValidator,
                      ),
                    TextFormField(
                      controller: dose,
                      decoration: const InputDecoration(labelText: 'Dose'),
                      validator: _requiredValidator,
                    ),
                    TextFormField(
                      controller: route,
                      decoration: const InputDecoration(labelText: 'Via'),
                      validator: _requiredValidator,
                    ),
                    TextFormField(
                      controller: milkDays,
                      decoration: const InputDecoration(
                        labelText: 'Carência do leite (dias)',
                      ),
                      keyboardType: TextInputType.number,
                      validator: _nonNegativeIntegerValidator,
                    ),
                    TextFormField(
                      controller: meatDays,
                      decoration: const InputDecoration(
                        labelText: 'Carência da carne (dias)',
                      ),
                      keyboardType: TextInputType.number,
                      validator: _nonNegativeIntegerValidator,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () async {
                          final selected = await showDatePicker(
                            context: dialogContext,
                            initialDate: treatedOn,
                            firstDate: DateTime(1950),
                            lastDate: DateTime.now(),
                          );
                          if (selected != null) {
                            setDialogState(() => treatedOn = selected);
                          }
                        },
                        icon: const Icon(Icons.calendar_today),
                        label: Text('Aplicado em ${_formatDate(treatedOn)}'),
                      ),
                    ),
                    TextFormField(
                      controller: notes,
                      decoration: const InputDecoration(
                        labelText: 'Observações (opcional)',
                      ),
                      maxLines: 2,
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
                  await _repository.addTreatment(
                    animalId: animalId,
                    stockItemId: stockItemId,
                    product: product.text,
                    dose: dose.text,
                    route: route.text,
                    quantityUsed: stockItemId == null
                        ? null
                        : _parseNumber(quantity.text),
                    milkWithdrawalDays: int.parse(milkDays.text),
                    meatWithdrawalDays: int.parse(meatDays.text),
                    treatedOn: treatedOn,
                    notes: notes.text,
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
    product.dispose();
    dose.dispose();
    route.dispose();
    quantity.dispose();
    milkDays.dispose();
    meatDays.dispose();
    notes.dispose();
    if (saved == true) await _load();
  }
}

String? _requiredValidator(String? value) =>
    value == null || value.trim().isEmpty ? 'Campo obrigatório.' : null;

String? _nonNegativeIntegerValidator(String? value) {
  final number = int.tryParse(value ?? '');
  return number == null || number < 0 ? 'Informe zero ou mais dias.' : null;
}

String? _nonNegativeNumberValidator(String? value) {
  final number = _parseNumber(value ?? '');
  return number == null || !number.isFinite || number < 0
      ? 'Informe uma quantidade válida.'
      : null;
}

String? _positiveNumberValidator(String? value) {
  final number = _parseNumber(value ?? '');
  return number == null || !number.isFinite || number <= 0
      ? 'Informe uma quantidade maior que zero.'
      : null;
}

double? _parseNumber(String value) =>
    double.tryParse(value.trim().replaceAll(',', '.'));

String _formatQuantity(double value) => value
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';
