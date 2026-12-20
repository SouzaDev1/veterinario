import 'package:sqflite/sqflite.dart';

import '../core/ids.dart';
import '../core/reproduction/protocol_schedule.dart';
import 'health_stock_repository.dart';
import 'veterinary_repository.dart';

class ReproductionSettings {
  const ReproductionSettings({
    required this.id,
    required this.d8OffsetDays,
    required this.d10OffsetDays,
    required this.diagnosisAfterInseminationDays,
    required this.gestationDays,
  });

  final String id;
  final int d8OffsetDays;
  final int d10OffsetDays;
  final int diagnosisAfterInseminationDays;
  final int gestationDays;

  factory ReproductionSettings.fromRow(Map<String, Object?> row) =>
      ReproductionSettings(
        id: row['id']! as String,
        d8OffsetDays: row['d8_offset_days']! as int,
        d10OffsetDays: row['d10_offset_days']! as int,
        diagnosisAfterInseminationDays:
            row['diagnosis_after_insemination_days']! as int,
        gestationDays: row['gestation_days']! as int,
      );
}

class ReproductionProtocol {
  const ReproductionProtocol({
    required this.id,
    required this.animalId,
    required this.farmId,
    required this.earTag,
    required this.farmName,
    required this.startDate,
    required this.state,
  });

  final String id;
  final String animalId;
  final String farmId;
  final String earTag;
  final String farmName;
  final DateTime startDate;
  final String state;

  factory ReproductionProtocol.fromRow(Map<String, Object?> row) =>
      ReproductionProtocol(
        id: row['id']! as String,
        animalId: row['animal_id']! as String,
        farmId: row['farm_id']! as String,
        earTag: row['ear_tag']! as String,
        farmName: row['farm_name']! as String,
        startDate: _parseDate(row['start_date']! as String),
        state: row['state']! as String,
      );
}

class ReproductionStep {
  const ReproductionStep({
    required this.id,
    required this.protocolId,
    required this.code,
    required this.dueDate,
    this.completedOn,
  });

  final String id;
  final String protocolId;
  final String code;
  final DateTime dueDate;
  final DateTime? completedOn;

  factory ReproductionStep.fromRow(Map<String, Object?> row) =>
      ReproductionStep(
        id: row['id']! as String,
        protocolId: row['protocol_id']! as String,
        code: row['code']! as String,
        dueDate: _parseDate(row['due_date']! as String),
        completedOn: row['completed_at'] == null
            ? null
            : _parseDate(row['completed_at']! as String),
      );
}

enum PregnancyResult {
  pregnant('pregnant'),
  empty('empty'),
  repeatProtocol('repeat_protocol');

  const PregnancyResult(this.databaseValue);

  final String databaseValue;
}

class ReproductionTask {
  const ReproductionTask({
    required this.title,
    required this.dueDate,
    required this.farmName,
    this.earTag,
    this.protocolId,
    this.stepCode,
  });

  final String title;
  final DateTime dueDate;
  final String farmName;
  final String? earTag;
  final String? protocolId;
  final String? stepCode;
}

class ReproductionRepository {
  ReproductionRepository(this._database);

  final Database _database;

  Future<ReproductionSettings> getSettings() async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) {
      throw StateError('Cadastre o perfil do veterinário primeiro.');
    }

    final rows = await _database.query(
      'protocol_configs',
      where: 'veterinarian_id = ?',
      whereArgs: [profile.id],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return ReproductionSettings.fromRow(rows.first);
    }

    final defaults = ReproductionSettings(
      id: newRecordId(),
      d8OffsetDays: 8,
      d10OffsetDays: 10,
      diagnosisAfterInseminationDays: 30,
      gestationDays: 283,
    );
    await _database.insert('protocol_configs', {
      'id': defaults.id,
      'veterinarian_id': profile.id,
      'name': 'Padrão',
      'd8_offset_days': defaults.d8OffsetDays,
      'd10_offset_days': defaults.d10OffsetDays,
      'diagnosis_after_insemination_days':
          defaults.diagnosisAfterInseminationDays,
      'gestation_days': defaults.gestationDays,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    return defaults;
  }

  Future<void> saveSettings({
    required int d8OffsetDays,
    required int d10OffsetDays,
    required int diagnosisAfterInseminationDays,
    required int gestationDays,
  }) async {
    calculateProtocolDates(
      DateTime.now(),
      d8OffsetDays: d8OffsetDays,
      d10OffsetDays: d10OffsetDays,
    );
    if (diagnosisAfterInseminationDays <= 0 || gestationDays <= 0) {
      throw ArgumentError('Diagnóstico e gestação devem ser maiores que zero.');
    }
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) {
      throw StateError('Cadastre o perfil do veterinário primeiro.');
    }
    await _database.insert('protocol_configs', {
      'id': newRecordId(),
      'veterinarian_id': profile.id,
      'name': 'Configuração',
      'd8_offset_days': d8OffsetDays,
      'd10_offset_days': d10OffsetDays,
      'diagnosis_after_insemination_days': diagnosisAfterInseminationDays,
      'gestation_days': gestationDays,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<String> startProtocol({
    required String animalId,
    required DateTime startDate,
  }) async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) {
      throw StateError('Cadastre o perfil do veterinário primeiro.');
    }
    final settings = await getSettings();
    final dates = calculateProtocolDates(
      startDate,
      d8OffsetDays: settings.d8OffsetDays,
      d10OffsetDays: settings.d10OffsetDays,
    );
    final protocolId = newRecordId();

    await _database.transaction((transaction) async {
      final animals = await transaction.rawQuery(
        '''
        SELECT a.id, a.status
        FROM animals a
        JOIN farms f ON f.id = a.farm_id
        WHERE a.id = ? AND a.archived_at IS NULL
          AND f.archived_at IS NULL AND f.veterinarian_id = ?
        ''',
        [animalId, profile.id],
      );
      if (animals.isEmpty) {
        throw StateError('Animal não encontrado nesta conta.');
      }
      final status = animals.first['status']! as String;
      if (status != AnimalStatus.empty.databaseValue) {
        throw StateError(
          'Só é possível iniciar protocolo em animal com situação Vazia.',
        );
      }

      final active = await transaction.query(
        'protocols',
        columns: ['id'],
        where: 'animal_id = ? AND state IN (?, ?)',
        whereArgs: [animalId, 'active', 'inseminated'],
        limit: 1,
      );
      if (active.isNotEmpty) {
        throw StateError('Este animal já possui um ciclo reprodutivo aberto.');
      }

      await transaction.insert('protocols', {
        'id': protocolId,
        'animal_id': animalId,
        'config_id': settings.id,
        'start_date': _formatDate(dates.d0),
        'state': 'active',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      for (final (code, dueDate) in [
        ('D0', dates.d0),
        ('D8', dates.d8),
        ('D10', dates.d10),
      ]) {
        await transaction.insert('protocol_steps', {
          'id': newRecordId(),
          'protocol_id': protocolId,
          'code': code,
          'due_date': _formatDate(dueDate),
        });
      }
      await transaction.update(
        'animals',
        {'status': AnimalStatus.inProtocol.databaseValue},
        where: 'id = ?',
        whereArgs: [animalId],
      );
    });
    return protocolId;
  }

  Future<List<ReproductionProtocol>> getProtocols({
    bool openOnly = true,
  }) async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) return [];
    final rows = await _database.rawQuery(
      '''
      SELECT p.id, p.animal_id, a.farm_id, a.ear_tag, f.name AS farm_name,
             p.start_date, p.state
      FROM protocols p
      JOIN animals a ON a.id = p.animal_id
      JOIN farms f ON f.id = a.farm_id
      WHERE f.veterinarian_id = ? AND f.archived_at IS NULL
        AND a.archived_at IS NULL
        AND (? = 0 OR p.state IN ('active', 'inseminated'))
      ORDER BY p.start_date DESC, a.ear_tag COLLATE NOCASE
      ''',
      [profile.id, openOnly ? 1 : 0],
    );
    return rows.map(ReproductionProtocol.fromRow).toList();
  }

  Future<List<ReproductionStep>> getSteps(String protocolId) async {
    final rows = await _database.query(
      'protocol_steps',
      where: 'protocol_id = ?',
      whereArgs: [protocolId],
      orderBy: 'due_date, code',
    );
    return rows.map(ReproductionStep.fromRow).toList();
  }

  Future<void> completeStep({
    required String protocolId,
    required String code,
    required DateTime completedOn,
    String? stockItemId,
    double? quantityUsed,
  }) async {
    if (code != 'D0' && code != 'D8') {
      throw ArgumentError('D10 é concluído ao registrar a inseminação.');
    }
    _validateOptionalStockUse(stockItemId, quantityUsed);
    await _database.transaction((transaction) async {
      final protocol = await transaction.rawQuery(
        '''
        SELECT p.animal_id, a.farm_id
        FROM protocols p
        JOIN animals a ON a.id = p.animal_id
        JOIN farms f ON f.id = a.farm_id
        WHERE p.id = ? AND p.state = ? AND a.archived_at IS NULL
          AND f.archived_at IS NULL
        ''',
        [protocolId, 'active'],
      );
      if (protocol.isEmpty) {
        throw StateError('Protocolo não está ativo.');
      }
      final steps = await transaction.query(
        'protocol_steps',
        where: 'protocol_id = ?',
        whereArgs: [protocolId],
      );
      final current = steps.where((step) => step['code'] == code);
      if (current.isEmpty) {
        throw StateError('Etapa $code não existe neste protocolo.');
      }
      final step = current.first;
      if (step['completed_at'] != null) {
        throw StateError('Etapa $code já foi registrada.');
      }
      if (code == 'D8') {
        final d0 = steps.firstWhere((step) => step['code'] == 'D0');
        if (d0['completed_at'] == null) {
          throw StateError('Registre D0 antes de concluir D8.');
        }
      }
      await transaction.update(
        'protocol_steps',
        {'completed_at': _formatDate(completedOn)},
        where: 'id = ?',
        whereArgs: [step['id']],
      );
      if (stockItemId != null) {
        await consumeStockItem(
          executor: transaction,
          farmId: protocol.single['farm_id']! as String,
          stockItemId: stockItemId,
          quantity: quantityUsed!,
          reason: 'Consumo etapa $code',
          protocolStepId: step['id']! as String,
        );
      }
    });
  }

  Future<void> recordInsemination({
    required String protocolId,
    required DateTime occurredOn,
    required String bullOrSemen,
    required String semenBatch,
    required String inseminator,
    String? stockItemId,
    double? quantityUsed,
  }) async {
    final bull = bullOrSemen.trim();
    final batch = semenBatch.trim();
    final person = inseminator.trim();
    if (bull.isEmpty || batch.isEmpty || person.isEmpty) {
      throw ArgumentError('Informe sêmen/touro, partida e inseminador.');
    }
    _validateOptionalStockUse(stockItemId, quantityUsed);
    await _database.transaction((transaction) async {
      final rows = await transaction.rawQuery(
        '''
        SELECT p.animal_id, a.farm_id, p.config_id, p.state,
               c.diagnosis_after_insemination_days
        FROM protocols p
        JOIN animals a ON a.id = p.animal_id
        JOIN protocol_configs c ON c.id = p.config_id
        WHERE p.id = ?
        ''',
        [protocolId],
      );
      if (rows.isEmpty || rows.first['state'] != 'active') {
        throw StateError('Protocolo não está ativo.');
      }
      final d8 = await transaction.query(
        'protocol_steps',
        columns: ['completed_at'],
        where: 'protocol_id = ? AND code = ?',
        whereArgs: [protocolId, 'D8'],
        limit: 1,
      );
      if (d8.isEmpty || d8.first['completed_at'] == null) {
        throw StateError('Registre D8 antes da inseminação.');
      }

      final animalId = rows.first['animal_id']! as String;
      final inseminationId = newRecordId();
      final inseminationDate = calendarDate(occurredOn);
      final diagnosisDate = inseminationDate.add(
        Duration(days: rows.first['diagnosis_after_insemination_days']! as int),
      );
      await transaction.insert('inseminations', {
        'id': inseminationId,
        'protocol_id': protocolId,
        'animal_id': animalId,
        'occurred_on': _formatDate(inseminationDate),
        'bull_or_semen': bull,
        'semen_batch': batch,
        'inseminator': person,
      });
      await transaction.insert('pregnancy_diagnoses', {
        'id': newRecordId(),
        'insemination_id': inseminationId,
        'due_date': _formatDate(diagnosisDate),
      });
      if (stockItemId != null) {
        await consumeStockItem(
          executor: transaction,
          farmId: rows.first['farm_id']! as String,
          stockItemId: stockItemId,
          quantity: quantityUsed!,
          reason: 'Inseminação $bull · partida $batch',
          inseminationId: inseminationId,
        );
      }
      await transaction.update(
        'protocol_steps',
        {'completed_at': _formatDate(occurredOn)},
        where: 'protocol_id = ? AND code = ?',
        whereArgs: [protocolId, 'D10'],
      );
      await transaction.update(
        'protocols',
        {'state': 'inseminated'},
        where: 'id = ?',
        whereArgs: [protocolId],
      );
      await transaction.update(
        'animals',
        {'status': AnimalStatus.inseminated.databaseValue},
        where: 'id = ?',
        whereArgs: [animalId],
      );
    });
  }

  Future<void> recordDiagnosis({
    required String protocolId,
    required DateTime examinedOn,
    required PregnancyResult result,
  }) async {
    await _database.transaction((transaction) async {
      final rows = await transaction.rawQuery(
        '''
        SELECT i.id AS insemination_id, i.animal_id, d.id AS diagnosis_id,
               d.examined_on
        FROM inseminations i
        JOIN pregnancy_diagnoses d ON d.insemination_id = i.id
        WHERE i.protocol_id = ?
        ''',
        [protocolId],
      );
      if (rows.isEmpty) {
        throw StateError('Registre a inseminação antes do diagnóstico.');
      }
      if (rows.first['examined_on'] != null) {
        throw StateError('O diagnóstico deste ciclo já foi registrado.');
      }
      await transaction.update(
        'pregnancy_diagnoses',
        {
          'examined_on': _formatDate(examinedOn),
          'result': result.databaseValue,
        },
        where: 'id = ?',
        whereArgs: [rows.first['diagnosis_id']],
      );
      final animalStatus = switch (result) {
        PregnancyResult.pregnant => AnimalStatus.pregnant,
        PregnancyResult.empty || PregnancyResult.repeatProtocol =>
          AnimalStatus.empty,
      };
      await transaction.update(
        'animals',
        {'status': animalStatus.databaseValue},
        where: 'id = ?',
        whereArgs: [rows.first['animal_id']],
      );
      await transaction.update(
        'protocols',
        {'state': 'closed'},
        where: 'id = ?',
        whereArgs: [protocolId],
      );
    });
  }

  Future<String> recordCalving({
    required String protocolId,
    required DateTime occurredOn,
    required String calfEarTag,
    required String calfBreed,
    required String calfLot,
  }) async {
    final tag = calfEarTag.trim();
    final breed = calfBreed.trim();
    final lot = calfLot.trim();
    if (tag.isEmpty || breed.isEmpty || lot.isEmpty) {
      throw ArgumentError('Informe brinco, raça e lote da cria.');
    }
    final calfId = newRecordId();
    await _database.transaction((transaction) async {
      final rows = await transaction.rawQuery(
        '''
        SELECT i.animal_id, i.occurred_on, p.config_id, c.gestation_days
        FROM inseminations i
        JOIN protocols p ON p.id = i.protocol_id
        JOIN protocol_configs c ON c.id = p.config_id
        JOIN pregnancy_diagnoses d ON d.insemination_id = i.id
        WHERE i.protocol_id = ? AND d.result = ?
        ''',
        [protocolId, PregnancyResult.pregnant.databaseValue],
      );
      if (rows.isEmpty) {
        throw StateError('Só é possível registrar parto após diagnóstico prenhe.');
      }
      final inseminatedOn = _parseDate(rows.first['occurred_on']! as String);
      final birthDate = calendarDate(occurredOn);
      if (birthDate.isBefore(inseminatedOn)) {
        throw ArgumentError('A data do parto não pode anteceder a inseminação.');
      }
      final animalId = rows.first['animal_id']! as String;
      final animals = await transaction.query(
        'animals',
        columns: ['farm_id'],
        where: 'id = ?',
        whereArgs: [animalId],
        limit: 1,
      );
      final expectedOn = inseminatedOn.add(
        Duration(days: rows.first['gestation_days']! as int),
      );
      await transaction.insert('animals', {
        'id': calfId,
        'farm_id': animals.single['farm_id'],
        'mother_id': animalId,
        'ear_tag': tag,
        'breed': breed,
        'lot': lot,
        'birth_date': _formatDate(birthDate),
        'status': AnimalStatus.calf.databaseValue,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      await transaction.insert('calvings', {
        'id': newRecordId(),
        'protocol_id': protocolId,
        'animal_id': animalId,
        'calf_id': calfId,
        'expected_on': _formatDate(expectedOn),
        'occurred_on': _formatDate(birthDate),
      });
      await transaction.update(
        'animals',
        {'status': AnimalStatus.lactating.databaseValue},
        where: 'id = ?',
        whereArgs: [animalId],
      );
    });
    return calfId;
  }

  Future<List<ReproductionTask>> getPendingTasks({
    DateTime? throughDate,
  }) async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) return [];
    final cutoff = throughDate == null ? null : _formatDate(throughDate);
    final tasks = <ReproductionTask>[];

    final steps = await _database.rawQuery(
      '''
      SELECT s.protocol_id, s.code, s.due_date, a.ear_tag, f.name AS farm_name
      FROM protocol_steps s
      JOIN protocols p ON p.id = s.protocol_id
      JOIN animals a ON a.id = p.animal_id
      JOIN farms f ON f.id = a.farm_id
      WHERE p.state = 'active' AND s.completed_at IS NULL
        AND f.veterinarian_id = ? AND f.archived_at IS NULL
        AND a.archived_at IS NULL
        AND (? IS NULL OR s.due_date <= ?)
      ''',
      [profile.id, cutoff, cutoff],
    );
    for (final row in steps) {
      final code = row['code']! as String;
      tasks.add(
        ReproductionTask(
          title: 'Etapa $code',
          dueDate: _parseDate(row['due_date']! as String),
          farmName: row['farm_name']! as String,
          earTag: row['ear_tag']! as String,
          protocolId: row['protocol_id']! as String,
          stepCode: code,
        ),
      );
    }

    final diagnoses = await _database.rawQuery(
      '''
      SELECT d.due_date, i.protocol_id, a.ear_tag, f.name AS farm_name
      FROM pregnancy_diagnoses d
      JOIN inseminations i ON i.id = d.insemination_id
      JOIN animals a ON a.id = i.animal_id
      JOIN farms f ON f.id = a.farm_id
      WHERE d.examined_on IS NULL AND f.veterinarian_id = ?
        AND f.archived_at IS NULL AND a.archived_at IS NULL
        AND (? IS NULL OR d.due_date <= ?)
      ''',
      [profile.id, cutoff, cutoff],
    );
    for (final row in diagnoses) {
      tasks.add(
        ReproductionTask(
          title: 'Diagnóstico de prenhez',
          dueDate: _parseDate(row['due_date']! as String),
          farmName: row['farm_name']! as String,
          earTag: row['ear_tag']! as String,
          protocolId: row['protocol_id']! as String,
        ),
      );
    }

    final pregnancies = await _database.rawQuery(
      '''
      SELECT i.occurred_on, p.id AS protocol_id, c.gestation_days,
             a.ear_tag, f.name AS farm_name
      FROM inseminations i
      JOIN protocols p ON p.id = i.protocol_id
      JOIN protocol_configs c ON c.id = p.config_id
      JOIN pregnancy_diagnoses d ON d.insemination_id = i.id
      JOIN animals a ON a.id = i.animal_id
      JOIN farms f ON f.id = a.farm_id
      LEFT JOIN calvings b ON b.protocol_id = p.id
      WHERE d.result = ? AND b.id IS NULL AND f.veterinarian_id = ?
        AND f.archived_at IS NULL AND a.archived_at IS NULL
      ''',
      [PregnancyResult.pregnant.databaseValue, profile.id],
    );
    for (final row in pregnancies) {
      final dueDate = _parseDate(row['occurred_on']! as String).add(
        Duration(days: row['gestation_days']! as int),
      );
      if (cutoff != null && _formatDate(dueDate).compareTo(cutoff) > 0) {
        continue;
      }
      tasks.add(
        ReproductionTask(
          title: 'Parto previsto',
          dueDate: dueDate,
          farmName: row['farm_name']! as String,
          earTag: row['ear_tag']! as String,
          protocolId: row['protocol_id']! as String,
        ),
      );
    }

    tasks.sort((left, right) => left.dueDate.compareTo(right.dueDate));
    return tasks;
  }
}

DateTime _parseDate(String value) {
  final parts = value.split('-').map(int.parse).toList();
  return DateTime.utc(parts[0], parts[1], parts[2]);
}

String _formatDate(DateTime date) {
  final value = calendarDate(date);
  return '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

void _validateOptionalStockUse(String? stockItemId, double? quantityUsed) {
  if (stockItemId == null) {
    if (quantityUsed != null) {
      throw ArgumentError('Selecione um produto antes de informar a baixa.');
    }
    return;
  }
  if (quantityUsed == null || !quantityUsed.isFinite || quantityUsed <= 0) {
    throw ArgumentError('Informe uma quantidade válida para a baixa.');
  }
}
