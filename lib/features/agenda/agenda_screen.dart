import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/reproduction/protocol_schedule.dart';
import '../../data/agenda_repository.dart';
import '../../data/reproduction_repository.dart';
import '../../data/veterinary_repository.dart';

class AgendaScreen extends StatefulWidget {
  const AgendaScreen({required this.database, super.key});

  final Database database;

  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen> {
  late final ReproductionRepository _repository;
  late final AgendaRepository _appointmentsRepository;
  late final VeterinaryRepository _recordsRepository;
  late Future<List<ReproductionTask>> _tasks;
  List<ManualAppointment> _appointments = [];
  List<FarmRecord> _farms = [];
  Object? _loadError;
  bool _loadingAppointments = true;

  @override
  void initState() {
    super.initState();
    _repository = ReproductionRepository(widget.database);
    _appointmentsRepository = AgendaRepository(widget.database);
    _recordsRepository = VeterinaryRepository(widget.database);
    _tasks = _repository.getPendingTasks();
    _loadAppointments();
  }

  Future<void> _loadAppointments() async {
    setState(() {
      _loadingAppointments = true;
      _loadError = null;
    });
    try {
      final farms = await _recordsRepository.getFarms();
      final appointments = await _appointmentsRepository.getAppointments();
      if (!mounted) return;
      setState(() {
        _farms = farms;
        _appointments = appointments;
        _loadingAppointments = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _loadingAppointments = false;
      });
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _tasks = _repository.getPendingTasks();
    });
    await Future.wait([_tasks, _loadAppointments()]);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Agenda',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Novo atendimento',
                  onPressed: _farms.isEmpty ? null : _addAppointment,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loadingAppointments
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Não foi possível carregar a agenda.'),
                              const SizedBox(height: 8),
                              Text(_loadError.toString()),
                              TextButton(
                                onPressed: _loadAppointments,
                                child: const Text('Tentar novamente'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : FutureBuilder<List<ReproductionTask>>(
                        future: _tasks,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'Não foi possível carregar as etapas.',
                                    ),
                                    const SizedBox(height: 8),
                                    Text(snapshot.error.toString()),
                                    TextButton(
                                      onPressed: _refresh,
                                      child: const Text('Tentar novamente'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }
                          if (!snapshot.hasData) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          final tasks = snapshot.data!;
                          return RefreshIndicator(
                            onRefresh: _refresh,
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                0,
                                16,
                                112,
                              ),
                              children: [
                                Text(
                                  'Atendimentos',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                if (_farms.isEmpty)
                                  const Card(
                                    child: ListTile(
                                      title: Text('Cadastre uma fazenda primeiro'),
                                      subtitle: Text(
                                        'Depois você poderá incluir atendimentos manuais.',
                                      ),
                                    ),
                                  )
                                else if (_appointments.isEmpty)
                                  const Card(
                                    child: ListTile(
                                      leading: Icon(Icons.event_note),
                                      title: Text('Nenhum atendimento manual'),
                                    ),
                                  )
                                else
                                  for (final appointment in _appointments)
                                    _appointmentCard(appointment),
                                const SizedBox(height: 16),
                                Text(
                                  'Reprodução',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                if (tasks.isEmpty)
                                  const Card(
                                    child: ListTile(
                                      leading: Icon(Icons.event_available),
                                      title: Text(
                                        'Nenhuma etapa reprodutiva pendente',
                                      ),
                                      subtitle: Text(
                                        'Etapas, diagnósticos e partos previstos '
                                        'aparecerão aqui.',
                                      ),
                                    ),
                                  )
                                else
                                  for (final task in tasks) _taskCard(task),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      );

  Widget _appointmentCard(ManualAppointment appointment) {
    final overdue = appointment.scheduledAt.isBefore(DateTime.now());
    return Card(
      child: ListTile(
        leading: Icon(
          Icons.event_note,
          color: overdue ? Theme.of(context).colorScheme.error : null,
        ),
        title: Text(appointment.kind),
        subtitle: Text(
          '${appointment.farmName} · ${_formatDateTime(appointment.scheduledAt)}'
          '${overdue ? ' · ATRASADO' : ''}'
          '${appointment.notes == null ? '' : '\n${appointment.notes}'}',
          style: TextStyle(
            color: overdue ? Theme.of(context).colorScheme.error : null,
          ),
        ),
        isThreeLine: appointment.notes != null,
        trailing: IconButton(
          tooltip: 'Concluir atendimento',
          onPressed: () async {
            try {
              await _appointmentsRepository.completeAppointment(appointment.id);
              await _refresh();
            } catch (error) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Não foi possível concluir: $error')),
              );
            }
          },
          icon: const Icon(Icons.check_circle_outline),
        ),
      ),
    );
  }

  Widget _taskCard(ReproductionTask task) {
    final overdue = calendarDate(task.dueDate).isBefore(
      calendarDate(DateTime.now()),
    );
    return Card(
      child: ListTile(
        leading: Icon(
          task.title == 'Parto previsto'
              ? Icons.child_friendly
              : task.title == 'Diagnóstico de prenhez'
                  ? Icons.fact_check
                  : Icons.medical_services_outlined,
          color: overdue ? Theme.of(context).colorScheme.error : null,
        ),
        title: Text('${task.title} · ${task.earTag ?? ''}'),
        subtitle: Text(
          '${task.farmName} · ${_formatDate(task.dueDate)}'
          '${overdue ? ' · ATRASADO' : ''}',
          style: TextStyle(
            color: overdue ? Theme.of(context).colorScheme.error : null,
            fontWeight: overdue ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Future<void> _addAppointment() async {
    var farmId = _farms.first.id;
    var scheduledAt = DateTime.now();
    final kind = TextEditingController();
    final notes = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Novo atendimento'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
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
                      if (value != null) setDialogState(() => farmId = value);
                    },
                  ),
                  TextFormField(
                    controller: kind,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de atendimento',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Campo obrigatório'
                        : null,
                  ),
                  TextFormField(
                    controller: notes,
                    decoration: const InputDecoration(
                      labelText: 'Observações (opcional)',
                    ),
                    maxLines: 2,
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final date = await showDatePicker(
                        context: dialogContext,
                        initialDate: scheduledAt,
                        firstDate: DateTime(1950),
                        lastDate: DateTime(2100),
                      );
                      if (date == null || !dialogContext.mounted) return;
                      final time = await showTimePicker(
                        context: dialogContext,
                        initialTime: TimeOfDay.fromDateTime(scheduledAt),
                      );
                      if (time != null) {
                        setDialogState(() {
                          scheduledAt = DateTime(
                            date.year,
                            date.month,
                            date.day,
                            time.hour,
                            time.minute,
                          );
                        });
                      }
                    },
                    icon: const Icon(Icons.calendar_today),
                    label: Text(_formatDateTime(scheduledAt)),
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
                  await _appointmentsRepository.addAppointment(
                    farmId: farmId,
                    scheduledAt: scheduledAt,
                    kind: kind.text,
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
    kind.dispose();
    notes.dispose();
    if (saved == true) await _refresh();
  }

}

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.year}';

String _formatDateTime(DateTime date) =>
    '${_formatDate(date)} às ${date.hour.toString().padLeft(2, '0')}:'
    '${date.minute.toString().padLeft(2, '0')}';
