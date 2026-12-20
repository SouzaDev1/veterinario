import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/reports_repository.dart';
import '../../data/veterinary_repository.dart';
import 'report_export_service.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({required this.database, super.key});

  final Database database;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late final VeterinaryRepository _veterinaryRepository;
  late final ReportsRepository _reportsRepository;
  final _exportService = ReportExportService();
  List<FarmRecord> _farms = [];
  List<AnimalRecord> _animals = [];
  String? _farmId;
  String? _animalId;
  ReportKind _kind = ReportKind.monthlyAppointments;
  late DateTime _fromDate;
  late DateTime _throughDate;
  ReportData? _report;
  Object? _loadError;
  bool _loading = true;
  bool _generating = false;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _fromDate = DateTime(today.year, today.month);
    _throughDate = DateTime(today.year, today.month, today.day);
    _veterinaryRepository = VeterinaryRepository(widget.database);
    _reportsRepository = ReportsRepository(widget.database);
    _loadFarms();
  }

  Future<void> _loadFarms() async {
    try {
      final farms = await _veterinaryRepository.getFarms();
      if (!mounted) return;
      setState(() {
        _farms = farms;
        _farmId = farms.isEmpty ? null : farms.first.id;
        _loading = false;
      });
      await _loadAnimals();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadAnimals() async {
    final farmId = _farmId;
    if (farmId == null) {
      setState(() {
        _animals = [];
        _animalId = null;
      });
      return;
    }
    try {
      final animals = await _veterinaryRepository.getAnimals(farmId: farmId);
      if (!mounted) return;
      setState(() {
        _animals = animals;
        _animalId = animals.any((animal) => animal.id == _animalId)
            ? _animalId
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  Future<void> _selectPeriod() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: _fromDate, end: _throughDate),
      helpText: 'Selecione o período do relatório',
      cancelText: 'Cancelar',
      confirmText: 'Aplicar',
    );
    if (range == null || !mounted) return;
    setState(() {
      _fromDate = range.start;
      _throughDate = range.end;
      _report = null;
    });
  }

  Future<void> _generateReport() async {
    final farmId = _farmId;
    if (farmId == null) return;
    setState(() {
      _generating = true;
      _loadError = null;
    });
    try {
      final report = await _reportsRepository.createReport(
        kind: _kind,
        farmId: farmId,
        fromDate: _fromDate,
        throughDate: _throughDate,
        animalId: _animalId,
      );
      if (!mounted) return;
      setState(() => _report = report);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _export(ReportFormat format) async {
    final report = _report;
    if (report == null) return;
    setState(() => _exporting = true);
    try {
      await _exportService.share(
        report: report,
        format: format,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao exportar: $error')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Relatórios')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null && _farms.isEmpty) {
      return Center(child: Text('Erro ao carregar fazendas: $_loadError'));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        if (_farms.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('Cadastre uma fazenda para gerar relatórios.'),
            ),
          )
        else ...[
          DropdownButtonFormField<String>(
            initialValue: _farmId,
            decoration: const InputDecoration(labelText: 'Fazenda'),
            items: [
              for (final farm in _farms)
                DropdownMenuItem(value: farm.id, child: Text(farm.name)),
            ],
            onChanged: (value) async {
              setState(() {
                _farmId = value;
                _report = null;
              });
              await _loadAnimals();
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<ReportKind>(
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Tipo de relatório'),
            items: [
              for (final kind in ReportKind.values)
                DropdownMenuItem(value: kind, child: Text(kind.title)),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _kind = value;
                _report = null;
              });
            },
          ),
          if (_kind == ReportKind.animalCard) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey(_farmId),
              initialValue: _animalId,
              decoration: const InputDecoration(labelText: 'Animal'),
              items: [
                for (final animal in _animals)
                  DropdownMenuItem(
                    value: animal.id,
                    child: Text('${animal.earTag} · ${animal.breed}'),
                  ),
              ],
              onChanged: (value) => setState(() {
                _animalId = value;
                _report = null;
              }),
            ),
          ] else ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _selectPeriod,
              icon: const Icon(Icons.date_range_outlined),
              label: Text(
                '${_displayDate(_fromDate)} a ${_displayDate(_throughDate)}',
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _generating ? null : _generateReport,
            icon: _generating
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.assessment_outlined),
            label: const Text('Gerar relatório'),
          ),
        ],
        if (_loadError != null) ...[
          const SizedBox(height: 12),
          Text(
            'Não foi possível gerar o relatório: $_loadError',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (_report case final report?) _ReportPreview(
          report: report,
          exporting: _exporting,
          onExportPdf: () => _export(ReportFormat.pdf),
          onExportCsv: () => _export(ReportFormat.csv),
        ),
      ],
    );
  }
}

class _ReportPreview extends StatelessWidget {
  const _ReportPreview({
    required this.report,
    required this.exporting,
    required this.onExportPdf,
    required this.onExportCsv,
  });

  final ReportData report;
  final bool exporting;
  final VoidCallback onExportPdf;
  final VoidCallback onExportCsv;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(report.kind.title,
                      style: Theme.of(context).textTheme.titleLarge),
                  Text('${report.farmName} · ${report.clientName}'),
                  Text('Período: ${report.period}'),
                  Text('Veterinário: ${report.veterinarianName}'),
                  for (final summary in report.summary)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(summary),
                    ),
                ],
              ),
            ),
          ),
          if (report.rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Nenhum registro encontrado neste relatório.'),
            )
          else
            for (final row in report.rows)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0;
                          index < report.headers.length;
                          index++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '${report.headers[index]}: '
                            '${index < row.length ? row[index] : ''}',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: exporting ? null : onExportPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('PDF'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: exporting ? null : onExportCsv,
                  icon: const Icon(Icons.table_view_outlined),
                  label: const Text('CSV'),
                ),
              ),
            ],
          ),
        ],
      );
}

String _displayDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';
