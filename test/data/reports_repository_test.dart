import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:veterinario/data/reports_repository.dart';
import 'package:veterinario/data/reproduction_repository.dart';
import 'package:veterinario/data/vet_database.dart';
import 'package:veterinario/data/veterinary_repository.dart';

void main() {
  late Database database;
  late VeterinaryRepository veterinary;
  late String farmId;
  late String animalId;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: VetDatabase.createSchema,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
      ),
    );
    veterinary = VeterinaryRepository(database);
    await veterinary.saveVeterinarian(
      salutation: 'Dra.',
      fullName: 'Ana Veterinária',
      phone: '11999990000',
    );
    await veterinary.addFarm(name: 'Fazenda Um', clientName: 'Cliente Um');
    farmId = (await veterinary.getFarms()).single.id;
    await veterinary.addAnimal(
      farmId: farmId,
      earTag: '0046',
      breed: 'Holandesa',
      lot: 'Lote A',
      status: AnimalStatus.empty,
    );
    animalId = (await veterinary.getAnimals()).single.id;
  });

  tearDown(() => database.close());

  test('appointment report filters by farm and local calendar dates', () async {
    await database.insert('farms', {
      'id': 'farm-other',
      'veterinarian_id': (await veterinary.getVeterinarian())!.id,
      'name': 'Fazenda Dois',
      'client_name': 'Cliente Dois',
      'created_at': DateTime.utc(2026).toIso8601String(),
    });

    await _insertAppointment(
      database,
      id: 'inside',
      farmId: farmId,
      scheduledAt: DateTime(2026, 11, 1, 12),
    );
    await _insertAppointment(
      database,
      id: 'next-day',
      farmId: farmId,
      scheduledAt: DateTime(2026, 11, 2, 0, 1),
    );
    await _insertAppointment(
      database,
      id: 'other-farm',
      farmId: 'farm-other',
      scheduledAt: DateTime(2026, 11, 1, 13),
    );

    final report = await ReportsRepository(database).createReport(
      kind: ReportKind.monthlyAppointments,
      farmId: farmId,
      fromDate: DateTime(2026, 11, 1),
      throughDate: DateTime(2026, 11, 1),
    );

    expect(report.veterinarianName, 'Dra. Ana Veterinária');
    expect(report.farmName, 'Fazenda Um');
    expect(report.rows, hasLength(1));
    expect(report.rows.single[1], 'Visita');
  });

  test('pregnancy report includes the total and lot rate', () async {
    final reproduction = ReproductionRepository(database);
    final protocolId = await reproduction.startProtocol(
      animalId: animalId,
      startDate: DateTime(2026, 11, 1),
    );
    await reproduction.completeStep(
      protocolId: protocolId,
      code: 'D0',
      completedOn: DateTime(2026, 11, 1),
    );
    await reproduction.completeStep(
      protocolId: protocolId,
      code: 'D8',
      completedOn: DateTime(2026, 11, 9),
    );
    await reproduction.recordInsemination(
      protocolId: protocolId,
      occurredOn: DateTime(2026, 11, 11),
      bullOrSemen: 'Touro Alfa',
      semenBatch: 'Lote 12',
      inseminator: 'Marcos',
    );
    await reproduction.recordDiagnosis(
      protocolId: protocolId,
      examinedOn: DateTime(2026, 12, 11),
      result: PregnancyResult.pregnant,
    );

    final report = await ReportsRepository(database).createReport(
      kind: ReportKind.pregnancyRates,
      farmId: farmId,
      fromDate: DateTime(2026, 12, 1),
      throughDate: DateTime(2026, 12, 31),
    );

    expect(report.rows.first, ['Geral', 'Período', '1', '1', '100.0']);
    expect(
      report.rows.any(
        (row) => row[0] == 'Lote' && row[1] == 'Lote A' && row[4] == '100.0',
      ),
      isTrue,
    );
    expect(report.summary, ['Taxa geral de prenhez: 100.0%.']);
  });

  test('animal card rejects an animal from a different farm', () async {
    await expectLater(
      ReportsRepository(database).createReport(
        kind: ReportKind.animalCard,
        farmId: farmId,
        fromDate: DateTime(2026, 1, 1),
        throughDate: DateTime(2026, 1, 31),
        animalId: 'not-this-farm',
      ),
      throwsA(isA<StateError>()),
    );
  });
}

Future<void> _insertAppointment(
  Database database, {
  required String id,
  required String farmId,
  required DateTime scheduledAt,
}) async {
  await database.insert('manual_appointments', {
    'id': id,
    'farm_id': farmId,
    'scheduled_at': scheduledAt.toUtc().toIso8601String(),
    'kind': 'Visita',
    'notes': '',
    'created_at': DateTime.utc(2026).toIso8601String(),
  });
}
