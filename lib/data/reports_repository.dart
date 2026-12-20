import 'package:sqflite/sqflite.dart';

import '../core/reproduction/protocol_schedule.dart';
import 'veterinary_repository.dart';

enum ReportKind {
  monthlyAppointments,
  pregnancyRates,
  protocolStatus,
  animalCard;

  String get title => switch (this) {
        ReportKind.monthlyAppointments => 'Atendimentos',
        ReportKind.pregnancyRates => 'Taxa de prenhez',
        ReportKind.protocolStatus => 'Situação dos protocolos',
        ReportKind.animalCard => 'Ficha do animal',
      };
}

class ReportData {
  const ReportData({
    required this.kind,
    required this.veterinarianName,
    required this.farmName,
    required this.clientName,
    required this.period,
    required this.headers,
    required this.rows,
    required this.summary,
  });

  final ReportKind kind;
  final String veterinarianName;
  final String farmName;
  final String clientName;
  final String period;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> summary;
}

class ReportsRepository {
  ReportsRepository(this._database);

  final Database _database;

  Future<ReportData> createReport({
    required ReportKind kind,
    required String farmId,
    required DateTime fromDate,
    required DateTime throughDate,
    String? animalId,
  }) async {
    final start = calendarDate(fromDate);
    final end = calendarDate(throughDate);
    if (end.isBefore(start)) {
      throw ArgumentError('O fim do período não pode anteceder o início.');
    }

    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) {
      throw StateError('Cadastre o perfil do veterinário primeiro.');
    }
    final farms = await _database.query(
      'farms',
      columns: ['name', 'client_name'],
      where: 'id = ? AND veterinarian_id = ? AND archived_at IS NULL',
      whereArgs: [farmId, profile.id],
      limit: 1,
    );
    if (farms.isEmpty) throw StateError('Fazenda não encontrada.');

    final farm = farms.single;
    final content = switch (kind) {
      ReportKind.monthlyAppointments => await _appointments(
          farmId: farmId,
          start: start,
          end: end,
        ),
      ReportKind.pregnancyRates => await _pregnancyRates(
          farmId: farmId,
          start: start,
          end: end,
        ),
      ReportKind.protocolStatus => await _protocolStatus(
          farmId: farmId,
          start: start,
          end: end,
        ),
      ReportKind.animalCard => await _animalCard(
          farmId: farmId,
          animalId: animalId,
        ),
    };

    return ReportData(
      kind: kind,
      veterinarianName: '${profile.salutation} ${profile.fullName}',
      farmName: farm['name']! as String,
      clientName: farm['client_name']! as String,
      period: kind == ReportKind.animalCard
          ? 'Histórico completo'
          : '${_displayDate(start)} a ${_displayDate(end)}',
      headers: content.headers,
      rows: content.rows,
      summary: content.summary,
    );
  }

  Future<_ReportContent> _appointments({
    required String farmId,
    required DateTime start,
    required DateTime end,
  }) async {
    final firstInstant = DateTime(start.year, start.month, start.day)
        .toUtc()
        .toIso8601String();
    final afterLastInstant = DateTime(end.year, end.month, end.day + 1)
        .toUtc()
        .toIso8601String();
    final rows = await _database.rawQuery(
      '''
      SELECT scheduled_at, kind, notes, completed_at
      FROM manual_appointments
      WHERE farm_id = ? AND scheduled_at >= ? AND scheduled_at < ?
      ORDER BY scheduled_at
      ''',
      [farmId, firstInstant, afterLastInstant],
    );
    final data = rows
        .map(
          (row) => [
            _displayDateTime(
              DateTime.parse(row['scheduled_at']! as String).toLocal(),
            ),
            row['kind']! as String,
            row['completed_at'] == null ? 'Pendente' : 'Concluído',
            row['notes'] as String? ?? '',
          ],
        )
        .toList();
    return _ReportContent(
      headers: const ['Data e hora', 'Atendimento', 'Situação', 'Observações'],
      rows: data,
      summary: ['Total de atendimentos: ${data.length}.'],
    );
  }

  Future<_ReportContent> _pregnancyRates({
    required String farmId,
    required DateTime start,
    required DateTime end,
  }) async {
    final rows = await _database.rawQuery(
      '''
      SELECT a.lot, i.bull_or_semen, substr(d.examined_on, 1, 7) AS month,
             d.result
      FROM pregnancy_diagnoses d
      JOIN inseminations i ON i.id = d.insemination_id
      JOIN animals a ON a.id = i.animal_id
      WHERE a.farm_id = ? AND d.examined_on BETWEEN ? AND ?
        AND d.result IS NOT NULL
      ORDER BY d.examined_on, a.lot, i.bull_or_semen
      ''',
      [farmId, _dateKey(start), _dateKey(end)],
    );

    final groups = <String, _RateCount>{};
    final total = _RateCount();
    for (final row in rows) {
      final result = row['result']! as String;
      total.add(result);
      _addRateGroup(groups, 'Lote', row['lot']! as String, result);
      _addRateGroup(
        groups,
        'Touro/sêmen',
        row['bull_or_semen']! as String,
        result,
      );
      final month = row['month']! as String;
      _addRateGroup(
        groups,
        'Mês',
        '${month.substring(5, 7)}/${month.substring(0, 4)}',
        result,
      );
    }

    final data = <List<String>>[
      [
        'Geral',
        'Período',
        '${total.diagnoses}',
        '${total.pregnancies}',
        _rate(total),
      ],
      for (final entry in groups.entries)
        [
          entry.key.split('\u0000').first,
          entry.key.split('\u0000').last,
          '${entry.value.diagnoses}',
          '${entry.value.pregnancies}',
          _rate(entry.value),
        ],
    ];
    return _ReportContent(
      headers: const [
        'Agrupamento',
        'Nome',
        'Diagnósticos',
        'Prenhezes',
        'Taxa (%)',
      ],
      rows: data,
      summary: total.diagnoses == 0
          ? ['Nenhum diagnóstico concluído no período selecionado.']
          : ['Taxa geral de prenhez: ${_rate(total)}%.'],
    );
  }

  Future<_ReportContent> _protocolStatus({
    required String farmId,
    required DateTime start,
    required DateTime end,
  }) async {
    final rows = await _database.rawQuery(
      '''
      SELECT p.start_date, a.ear_tag, a.lot, p.state,
             SUM(CASE WHEN s.completed_at IS NOT NULL THEN 1 ELSE 0 END)
               AS completed_steps,
             COUNT(s.id) AS total_steps
      FROM protocols p
      JOIN animals a ON a.id = p.animal_id
      JOIN farms f ON f.id = a.farm_id
      LEFT JOIN protocol_steps s ON s.protocol_id = p.id
      WHERE f.id = ? AND p.start_date BETWEEN ? AND ?
      GROUP BY p.id
      ORDER BY p.start_date DESC, a.ear_tag COLLATE NOCASE
      ''',
      [farmId, _dateKey(start), _dateKey(end)],
    );
    final data = rows
        .map(
          (row) => [
            _displayIsoDate(row['start_date']! as String),
            row['ear_tag']! as String,
            row['lot']! as String,
            _protocolState(row['state']! as String),
            '${row['completed_steps']}/${row['total_steps']}',
          ],
        )
        .toList();
    return _ReportContent(
      headers: const ['Início', 'Brinco', 'Lote', 'Situação', 'Etapas feitas'],
      rows: data,
      summary: ['Protocolos iniciados no período: ${data.length}.'],
    );
  }

  Future<_ReportContent> _animalCard({
    required String farmId,
    required String? animalId,
  }) async {
    if (animalId == null || animalId.isEmpty) {
      throw ArgumentError('Selecione um animal para gerar a ficha.');
    }
    final animals = await _database.rawQuery(
      '''
      SELECT a.ear_tag, a.breed, a.lot, a.birth_date, a.status,
             a.archived_at, mother.ear_tag AS mother_tag
      FROM animals a
      LEFT JOIN animals mother ON mother.id = a.mother_id
      WHERE a.id = ? AND a.farm_id = ?
      ''',
      [animalId, farmId],
    );
    if (animals.isEmpty) throw StateError('Animal não encontrado na fazenda.');
    final animal = animals.single;
    final data = <List<String>>[
      ['', 'Brinco', animal['ear_tag']! as String],
      ['', 'Raça', animal['breed']! as String],
      ['', 'Lote', animal['lot']! as String],
      [
        '',
        'Situação',
        AnimalStatus.fromDatabase(animal['status']! as String).label,
      ],
      [
        '',
        'Nascimento',
        animal['birth_date'] == null
            ? 'Não informado'
            : _displayIsoDate(animal['birth_date']! as String),
      ],
      ['', 'Mãe', animal['mother_tag'] as String? ?? 'Não informada'],
      ['', 'Arquivado', animal['archived_at'] == null ? 'Não' : 'Sim'],
    ];
    final events = <_AnimalEvent>[];

    final steps = await _database.rawQuery(
      '''
      SELECT s.completed_at, s.code
      FROM protocol_steps s
      JOIN protocols p ON p.id = s.protocol_id
      WHERE p.animal_id = ? AND s.completed_at IS NOT NULL
      ''',
      [animalId],
    );
    for (final row in steps) {
      events.add(
        _AnimalEvent(
          row['completed_at']! as String,
          'Etapa ${row['code']}',
          'Protocolo reprodutivo',
        ),
      );
    }
    final inseminations = await _database.query(
      'inseminations',
      columns: ['occurred_on', 'bull_or_semen', 'semen_batch', 'inseminator'],
      where: 'animal_id = ?',
      whereArgs: [animalId],
    );
    for (final row in inseminations) {
      events.add(
        _AnimalEvent(
          row['occurred_on']! as String,
          'Inseminação',
          '${row['bull_or_semen']} · partida ${row['semen_batch']} · '
              'inseminador ${row['inseminator']}',
        ),
      );
    }
    final diagnoses = await _database.rawQuery(
      '''
      SELECT d.examined_on, d.result
      FROM pregnancy_diagnoses d
      JOIN inseminations i ON i.id = d.insemination_id
      WHERE i.animal_id = ? AND d.examined_on IS NOT NULL
      ''',
      [animalId],
    );
    for (final row in diagnoses) {
      events.add(
        _AnimalEvent(
          row['examined_on']! as String,
          'Diagnóstico',
          _pregnancyResult(row['result'] as String?),
        ),
      );
    }
    final calvings = await _database.rawQuery(
      '''
      SELECT c.occurred_on, calf.ear_tag AS calf_tag
      FROM calvings c
      JOIN animals calf ON calf.id = c.calf_id
      WHERE c.animal_id = ?
      ''',
      [animalId],
    );
    for (final row in calvings) {
      events.add(
        _AnimalEvent(
          row['occurred_on']! as String,
          'Parto',
          'Cria ${row['calf_tag']}',
        ),
      );
    }
    final treatments = await _database.query(
      'treatments',
      columns: [
        'treated_on',
        'product',
        'dose',
        'route',
        'milk_release_on',
        'meat_release_on',
      ],
      where: 'animal_id = ?',
      whereArgs: [animalId],
    );
    for (final row in treatments) {
      events.add(
        _AnimalEvent(
          row['treated_on']! as String,
          'Tratamento',
          '${row['product']} · ${row['dose']} · ${row['route']} · '
              'leite liberado '
              '${_displayIsoDate(row['milk_release_on']! as String)} · '
              'carne liberada '
              '${_displayIsoDate(row['meat_release_on']! as String)}',
        ),
      );
    }
    events.sort((left, right) => left.date.compareTo(right.date));
    data.addAll(
      events.map(
        (event) => [
          _displayIsoDate(event.date),
          event.kind,
          event.details,
        ],
      ),
    );
    return _ReportContent(
      headers: const ['Data', 'Registro', 'Detalhes'],
      rows: data,
      summary: ['Eventos registrados: ${events.length}.'],
    );
  }
}

class _ReportContent {
  const _ReportContent({
    required this.headers,
    required this.rows,
    required this.summary,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final List<String> summary;
}

class _RateCount {
  int diagnoses = 0;
  int pregnancies = 0;

  void add(String result) {
    diagnoses++;
    if (result == 'pregnant') pregnancies++;
  }
}

class _AnimalEvent {
  const _AnimalEvent(this.date, this.kind, this.details);

  final String date;
  final String kind;
  final String details;
}

void _addRateGroup(
  Map<String, _RateCount> groups,
  String dimension,
  String name,
  String result,
) {
  final group = groups.putIfAbsent(
    '$dimension\u0000$name',
    _RateCount.new,
  );
  group.add(result);
}

String _rate(_RateCount count) => count.diagnoses == 0
    ? '0.0'
    : (count.pregnancies * 100 / count.diagnoses).toStringAsFixed(1);

String _protocolState(String state) => switch (state) {
      'active' => 'Ativo',
      'inseminated' => 'Inseminado',
      'closed' => 'Encerrado',
      _ => 'Desconhecido',
    };

String _pregnancyResult(String? result) => switch (result) {
      'pregnant' => 'Prenhe',
      'empty' => 'Vazia',
      'repeat_protocol' => 'Repetir protocolo',
      _ => 'Não informado',
    };

String _dateKey(DateTime date) {
  final day = calendarDate(date);
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

String _displayDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

String _displayIsoDate(String value) {
  final parts = value.split('-');
  if (parts.length != 3) return value;
  return '${parts[2]}/${parts[1]}/${parts[0]}';
}

String _displayDateTime(DateTime date) =>
    '${_displayDate(date)} '
    '${date.hour.toString().padLeft(2, '0')}:'
    '${date.minute.toString().padLeft(2, '0')}';
