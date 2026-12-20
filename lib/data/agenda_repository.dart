import 'package:sqflite/sqflite.dart';

import '../core/ids.dart';
import 'veterinary_repository.dart';

class ManualAppointment {
  const ManualAppointment({
    required this.id,
    required this.farmId,
    required this.farmName,
    required this.scheduledAt,
    required this.kind,
    this.notes,
    this.completedAt,
  });

  final String id;
  final String farmId;
  final String farmName;
  final DateTime scheduledAt;
  final String kind;
  final String? notes;
  final DateTime? completedAt;

  factory ManualAppointment.fromRow(Map<String, Object?> row) =>
      ManualAppointment(
        id: row['id']! as String,
        farmId: row['farm_id']! as String,
        farmName: row['farm_name']! as String,
        scheduledAt: DateTime.parse(row['scheduled_at']! as String).toLocal(),
        kind: row['kind']! as String,
        notes: row['notes'] as String?,
        completedAt: row['completed_at'] == null
            ? null
            : DateTime.parse(row['completed_at']! as String).toLocal(),
      );
}

class AgendaRepository {
  AgendaRepository(this._database);

  final Database _database;

  Future<List<ManualAppointment>> getAppointments({
    bool includeCompleted = false,
  }) async {
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) return [];
    final rows = await _database.rawQuery(
      '''
      SELECT a.id, a.farm_id, f.name AS farm_name, a.scheduled_at,
             a.kind, a.notes, a.completed_at
      FROM manual_appointments a
      JOIN farms f ON f.id = a.farm_id
      WHERE f.veterinarian_id = ? AND f.archived_at IS NULL
        AND (? = 1 OR a.completed_at IS NULL)
      ORDER BY a.scheduled_at
      ''',
      [profile.id, includeCompleted ? 1 : 0],
    );
    return rows.map(ManualAppointment.fromRow).toList();
  }

  Future<void> addAppointment({
    required String farmId,
    required DateTime scheduledAt,
    required String kind,
    String? notes,
  }) async {
    final cleanKind = kind.trim();
    if (cleanKind.isEmpty) {
      throw ArgumentError('Informe o tipo de atendimento.');
    }
    final profile = await VeterinaryRepository(_database).getVeterinarian();
    if (profile == null) {
      throw StateError('Cadastre o perfil do veterinário primeiro.');
    }
    final farm = await _database.query(
      'farms',
      columns: ['id'],
      where: 'id = ? AND veterinarian_id = ? AND archived_at IS NULL',
      whereArgs: [farmId, profile.id],
      limit: 1,
    );
    if (farm.isEmpty) {
      throw StateError('Fazenda não encontrada nesta conta.');
    }
    await _database.insert('manual_appointments', {
      'id': newRecordId(),
      'farm_id': farmId,
      'scheduled_at': scheduledAt.toUtc().toIso8601String(),
      'kind': cleanKind,
      'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> completeAppointment(String id) async {
    final count = await _database.update(
      'manual_appointments',
      {'completed_at': DateTime.now().toUtc().toIso8601String()},
      where: 'id = ? AND completed_at IS NULL',
      whereArgs: [id],
    );
    if (count != 1) {
      throw StateError('Atendimento não encontrado ou já concluído.');
    }
  }
}
