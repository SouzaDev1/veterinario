import 'dart:math';

import 'package:sqflite/sqflite.dart';

enum AnimalStatus {
  empty('empty', 'Vazia'),
  inProtocol('in_protocol', 'Em protocolo'),
  inseminated('inseminated', 'Inseminada'),
  pregnant('pregnant', 'Prenhe'),
  lactating('lactating', 'Em lactação'),
  calf('calf', 'Cria');

  const AnimalStatus(this.databaseValue, this.label);

  final String databaseValue;
  final String label;

  static AnimalStatus fromDatabase(String value) =>
      AnimalStatus.values.firstWhere(
        (status) => status.databaseValue == value,
      );
}

class VeterinarianProfile {
  const VeterinarianProfile({
    required this.id,
    required this.salutation,
    required this.fullName,
    required this.phone,
  });

  final String id;
  final String salutation;
  final String fullName;
  final String phone;

  factory VeterinarianProfile.fromRow(Map<String, Object?> row) =>
      VeterinarianProfile(
        id: row['id']! as String,
        salutation: row['salutation']! as String,
        fullName: row['full_name']! as String,
        phone: row['phone']! as String,
      );
}

class FarmRecord {
  const FarmRecord({
    required this.id,
    required this.name,
    required this.clientName,
  });

  final String id;
  final String name;
  final String clientName;

  factory FarmRecord.fromRow(Map<String, Object?> row) => FarmRecord(
        id: row['id']! as String,
        name: row['name']! as String,
        clientName: row['client_name']! as String,
      );
}

class AnimalRecord {
  const AnimalRecord({
    required this.id,
    required this.farmId,
    required this.farmName,
    required this.earTag,
    required this.breed,
    required this.lot,
    required this.status,
    this.birthDate,
  });

  final String id;
  final String farmId;
  final String farmName;
  final String earTag;
  final String breed;
  final String lot;
  final AnimalStatus status;
  final DateTime? birthDate;

  factory AnimalRecord.fromRow(Map<String, Object?> row) => AnimalRecord(
        id: row['id']! as String,
        farmId: row['farm_id']! as String,
        farmName: row['farm_name']! as String,
        earTag: row['ear_tag']! as String,
        breed: row['breed']! as String,
        lot: row['lot']! as String,
        status: AnimalStatus.fromDatabase(row['status']! as String),
        birthDate: row['birth_date'] == null
            ? null
            : DateTime.parse(row['birth_date']! as String),
      );
}

class DuplicateEarTagException implements Exception {
  const DuplicateEarTagException();

  @override
  String toString() => 'Este brinco já está cadastrado nesta fazenda.';
}

class VeterinaryRepository {
  VeterinaryRepository(this._database);

  final Database _database;

  Future<VeterinarianProfile?> getVeterinarian() async {
    final rows = await _database.query(
      'veterinarian_profiles',
      orderBy: 'created_at',
      limit: 1,
    );
    return rows.isEmpty ? null : VeterinarianProfile.fromRow(rows.first);
  }

  Future<void> saveVeterinarian({
    required String salutation,
    required String fullName,
    required String phone,
  }) async {
    final cleanName = fullName.trim();
    final cleanPhone = phone.trim();
    if (cleanName.isEmpty || cleanPhone.isEmpty) {
      throw ArgumentError('Nome e telefone são obrigatórios.');
    }

    final current = await getVeterinarian();
    final values = <String, Object?>{
      'salutation': salutation,
      'full_name': cleanName,
      'phone': cleanPhone,
    };
    if (current == null) {
      await _database.insert('veterinarian_profiles', {
        'id': _newId(),
        ...values,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    } else {
      await _database.update(
        'veterinarian_profiles',
        values,
        where: 'id = ?',
        whereArgs: [current.id],
      );
    }
  }

  Future<List<FarmRecord>> getFarms() async {
    final profile = await getVeterinarian();
    if (profile == null) {
      return [];
    }
    final rows = await _database.query(
      'farms',
      where: 'veterinarian_id = ? AND archived_at IS NULL',
      whereArgs: [profile.id],
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(FarmRecord.fromRow).toList();
  }

  Future<void> addFarm({
    required String name,
    required String clientName,
  }) async {
    final profile = await getVeterinarian();
    if (profile == null) {
      throw StateError('Cadastre o perfil do veterinário primeiro.');
    }
    final cleanName = name.trim();
    final cleanClientName = clientName.trim();
    if (cleanName.isEmpty || cleanClientName.isEmpty) {
      throw ArgumentError('Nome da fazenda e do cliente são obrigatórios.');
    }

    await _database.insert('farms', {
      'id': _newId(),
      'veterinarian_id': profile.id,
      'name': cleanName,
      'client_name': cleanClientName,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<AnimalRecord>> getAnimals({
    String search = '',
    String? farmId,
  }) async {
    final profile = await getVeterinarian();
    if (profile == null) {
      return [];
    }
    final cleanSearch = search.trim();
    final searchPattern = '%${_escapeLike(cleanSearch)}%';
    final rows = await _database.rawQuery(
      '''
      SELECT a.id, a.farm_id, f.name AS farm_name, a.ear_tag, a.breed,
             a.lot, a.status, a.birth_date
      FROM animals a
      JOIN farms f ON f.id = a.farm_id
      WHERE a.archived_at IS NULL
        AND f.archived_at IS NULL
        AND f.veterinarian_id = ?
        AND (? IS NULL OR a.farm_id = ?)
        AND (
          ? = '' OR
          a.ear_tag COLLATE NOCASE LIKE ? ESCAPE '\\' OR
          a.breed COLLATE NOCASE LIKE ? ESCAPE '\\' OR
          a.lot COLLATE NOCASE LIKE ? ESCAPE '\\' OR
          f.name COLLATE NOCASE LIKE ? ESCAPE '\\' OR
          a.status COLLATE NOCASE LIKE ? ESCAPE '\\' OR
          CASE a.status
            WHEN 'empty' THEN 'Vazia'
            WHEN 'in_protocol' THEN 'Em protocolo'
            WHEN 'inseminated' THEN 'Inseminada'
            WHEN 'pregnant' THEN 'Prenhe'
            WHEN 'lactating' THEN 'Em lactação'
            WHEN 'calf' THEN 'Cria'
          END COLLATE NOCASE LIKE ? ESCAPE '\\'
        )
      ORDER BY a.ear_tag COLLATE NOCASE
      ''',
      [
        profile.id,
        farmId,
        farmId,
        cleanSearch,
        searchPattern,
        searchPattern,
        searchPattern,
        searchPattern,
        searchPattern,
        searchPattern,
      ],
    );
    return rows.map(AnimalRecord.fromRow).toList();
  }

  Future<void> addAnimal({
    required String farmId,
    required String earTag,
    required String breed,
    required String lot,
    required AnimalStatus status,
    DateTime? birthDate,
  }) async {
    final cleanEarTag = earTag.trim();
    final cleanBreed = breed.trim();
    final cleanLot = lot.trim();
    if (cleanEarTag.isEmpty || cleanBreed.isEmpty || cleanLot.isEmpty) {
      throw ArgumentError('Brinco, raça e lote são obrigatórios.');
    }

    await _database.transaction((transaction) async {
      final duplicate = await transaction.query(
        'animals',
        columns: ['id'],
        where: 'farm_id = ? AND ear_tag = ? COLLATE NOCASE',
        whereArgs: [farmId, cleanEarTag],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw const DuplicateEarTagException();
      }

      await transaction.insert('animals', {
        'id': _newId(),
        'farm_id': farmId,
        'ear_tag': cleanEarTag,
        'breed': cleanBreed,
        'lot': cleanLot,
        'status': status.databaseValue,
        'birth_date': birthDate == null ? null : _calendarDate(birthDate),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  Future<void> updateAnimal({
    required String id,
    required String farmId,
    required String earTag,
    required String breed,
    required String lot,
    required AnimalStatus status,
    DateTime? birthDate,
  }) async {
    final cleanEarTag = earTag.trim();
    final cleanBreed = breed.trim();
    final cleanLot = lot.trim();
    if (cleanEarTag.isEmpty || cleanBreed.isEmpty || cleanLot.isEmpty) {
      throw ArgumentError('Brinco, raça e lote são obrigatórios.');
    }

    await _database.transaction((transaction) async {
      final duplicate = await transaction.query(
        'animals',
        columns: ['id'],
        where: 'farm_id = ? AND ear_tag = ? COLLATE NOCASE AND id != ?',
        whereArgs: [farmId, cleanEarTag, id],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw const DuplicateEarTagException();
      }

      await transaction.update(
        'animals',
        {
          'farm_id': farmId,
          'ear_tag': cleanEarTag,
          'breed': cleanBreed,
          'lot': cleanLot,
          'status': status.databaseValue,
          'birth_date': birthDate == null ? null : _calendarDate(birthDate),
        },
        where: 'id = ? AND archived_at IS NULL',
        whereArgs: [id],
      );
    });
  }

  Future<void> archiveAnimal(String id) async {
    await _database.update(
      'animals',
      {'archived_at': DateTime.now().toUtc().toIso8601String()},
      where: 'id = ? AND archived_at IS NULL',
      whereArgs: [id],
    );
  }
}

String _calendarDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String _escapeLike(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

String _newId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
