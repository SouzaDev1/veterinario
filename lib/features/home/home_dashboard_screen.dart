import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/reproduction/protocol_schedule.dart';
import '../../data/agenda_repository.dart';
import '../../data/health_stock_repository.dart';
import '../../data/reproduction_repository.dart';
import '../../data/veterinary_repository.dart';

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({
    required this.database,
    required this.onOpenAnimals,
    required this.onOpenReproduction,
    required this.onOpenAgenda,
    required this.onOpenMore,
    super.key,
  });

  final Database database;
  final VoidCallback onOpenAnimals;
  final VoidCallback onOpenReproduction;
  final VoidCallback onOpenAgenda;
  final VoidCallback onOpenMore;

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  late final VeterinaryRepository _records;
  late final ReproductionRepository _reproduction;
  late final AgendaRepository _agenda;
  late final HealthStockRepository _healthStock;
  VeterinarianProfile? _profile;
  List<FarmRecord> _farms = [];
  List<AnimalRecord> _animals = [];
  List<ReproductionTask> _tasks = [];
  List<ManualAppointment> _appointments = [];
  List<StockItemRecord> _lowStock = [];
  List<TreatmentRecord> _treatments = [];
  Object? _loadError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _records = VeterinaryRepository(widget.database);
    _reproduction = ReproductionRepository(widget.database);
    _agenda = AgendaRepository(widget.database);
    _healthStock = HealthStockRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final profile = await _records.getVeterinarian();
      final farms = await _records.getFarms();
      final animals = await _records.getAnimals();
      final tasks = await _reproduction.getPendingTasks(
        throughDate: DateTime.now().add(const Duration(days: 7)),
      );
      final appointments = await _agenda.getAppointments();
      final lowStock = await _healthStock.getLowStockItems();
      final treatments = await _healthStock.getTreatments();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _farms = farms;
        _animals = animals;
        _tasks = tasks;
        _appointments = appointments;
        _lowStock = lowStock;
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
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Não foi possível carregar o resumo.'),
              const SizedBox(height: 8),
              Text(_loadError.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Tentar novamente')),
            ],
          ),
        ),
      );
    }

    final today = calendarDate(DateTime.now());
    final urgentTasks = _tasks
        .where((task) => !calendarDate(task.dueDate).isAfter(today))
        .toList();
    final urgentAppointments = _appointments
        .where(
          (appointment) =>
              !calendarDate(appointment.scheduledAt).isAfter(today),
        )
        .toList();
    final activeAnimalIds = _animals.map((animal) => animal.id).toSet();
    final activeWithdrawals = _treatments.where((treatment) {
      final milkWithheld = treatment.milkWithdrawalDays > 0 &&
          calendarDate(treatment.milkReleaseOn).isAfter(today);
      final meatWithheld = treatment.meatWithdrawalDays > 0 &&
          calendarDate(treatment.meatReleaseOn).isAfter(today);
      return activeAnimalIds.contains(treatment.animalId) &&
          (milkWithheld || meatWithheld);
    }).toList();
    final name = _profile?.fullName.trim();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
        children: [
          Text(
            name == null || name.isEmpty
                ? 'Olá, veterinário(a)'
                : 'Olá, ${_profile!.salutation} $name',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            'Resumo da rotina · ${_formatDate(today)}',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _SummaryCard(
                  icon: Icons.agriculture,
                  label: 'Fazendas',
                  value: '${_farms.length}',
                  onTap: widget.onOpenAnimals,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _SummaryCard(
                  icon: Icons.pets,
                  label: 'Animais',
                  value: '${_animals.length}',
                  onTap: widget.onOpenAnimals,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Urgente hoje',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton(
                onPressed: widget.onOpenAgenda,
                child: const Text('Ver agenda'),
              ),
            ],
          ),
          if (urgentTasks.isEmpty &&
              urgentAppointments.isEmpty &&
              _lowStock.isEmpty &&
              activeWithdrawals.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.check_circle_outline),
                title: Text('Sem pendências atrasadas ou para hoje'),
                subtitle: Text('Novas pendências aparecerão automaticamente.'),
              ),
            )
          else ...[
            for (final appointment in urgentAppointments.take(5))
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.event_note,
                    color: calendarDate(appointment.scheduledAt).isBefore(today)
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                  title: Text(appointment.kind),
                  subtitle: Text(
                    '${appointment.farmName} · '
                    '${_formatDate(appointment.scheduledAt)}',
                  ),
                  onTap: widget.onOpenAgenda,
                ),
              ),
            for (final task in urgentTasks.take(5))
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.event,
                    color: calendarDate(task.dueDate).isBefore(today)
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                  title: Text('${task.title} · ${task.earTag ?? ''}'),
                  subtitle: Text(
                    '${task.farmName} · ${_formatDate(task.dueDate)}',
                  ),
                  onTap: widget.onOpenReproduction,
                ),
              ),
            for (final item in _lowStock.take(5))
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.warning_amber_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text('Estoque baixo · ${item.productName}'),
                  subtitle: Text(
                    '${item.farmName} · ${_formatQuantity(item.quantityOnHand)} '
                    '${item.unit} · mínimo ${_formatQuantity(item.minimumQuantity)}',
                  ),
                  onTap: widget.onOpenMore,
                ),
              ),
            for (final treatment in activeWithdrawals.take(5))
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.warning_amber_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text('Carência · ${treatment.earTag}'),
                  subtitle: Text(
                    '${treatment.product} · ${treatment.farmName} · '
                    '${_withdrawalSummary(treatment, today)}',
                  ),
                  onTap: widget.onOpenMore,
                ),
              ),
          ],
          const SizedBox(height: 16),
          Text('Acesso rápido', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: widget.onOpenAnimals,
            icon: const Icon(Icons.pets),
            label: const Text('Abrir animais'),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: widget.onOpenReproduction,
            icon: const Icon(Icons.autorenew),
            label: const Text('Iniciar ou acompanhar protocolo'),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 12),
                Text(value, style: Theme.of(context).textTheme.headlineSmall),
                Text(label, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      );
}

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.year}';

String _formatQuantity(double value) => value
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

String _withdrawalSummary(TreatmentRecord treatment, DateTime today) {
  final activeWithdrawals = <String>[
    if (treatment.milkWithdrawalDays > 0 &&
        calendarDate(treatment.milkReleaseOn).isAfter(today))
      'Leite liberado a partir de ${_formatDate(treatment.milkReleaseOn)}',
    if (treatment.meatWithdrawalDays > 0 &&
        calendarDate(treatment.meatReleaseOn).isAfter(today))
      'Carne liberada a partir de ${_formatDate(treatment.meatReleaseOn)}',
  ];
  return activeWithdrawals.join(' · ');
}
