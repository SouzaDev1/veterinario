import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:veterinario/data/agenda_repository.dart';
import 'package:veterinario/data/vet_database.dart';
import 'package:veterinario/data/veterinary_repository.dart';

void main() {
  late Database database;
  late VeterinaryRepository records;
  late AgendaRepository agenda;
  late String farmId;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: VetDatabase.createSchema,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
      ),
    );
    records = VeterinaryRepository(database);
    agenda = AgendaRepository(database);
    await records.saveVeterinarian(
      salutation: 'Dra.',
      fullName: 'Ana',
      phone: '11999990000',
    );
    await records.addFarm(name: 'Fazenda Dois', clientName: 'Cliente');
    farmId = (await records.getFarms()).single.id;
  });

  tearDown(() => database.close());

  test('saves and completes a farm appointment', () async {
    final scheduledAt = DateTime(2026, 11, 12, 14, 30);
    await agenda.addAppointment(
      farmId: farmId,
      scheduledAt: scheduledAt,
      kind: 'Exame clínico',
      notes: 'Levar equipamento',
    );

    final appointment = (await agenda.getAppointments()).single;
    expect(appointment.farmName, 'Fazenda Dois');
    expect(appointment.kind, 'Exame clínico');
    expect(appointment.notes, 'Levar equipamento');
    expect(appointment.scheduledAt, scheduledAt);

    await agenda.completeAppointment(appointment.id);
    expect(await agenda.getAppointments(), isEmpty);
    expect(
      (await agenda.getAppointments(includeCompleted: true)).single.completedAt,
      isNotNull,
    );
    await expectLater(
      agenda.completeAppointment(appointment.id),
      throwsA(isA<StateError>()),
    );
  });

  test('rejects empty appointment type', () async {
    await expectLater(
      agenda.addAppointment(
        farmId: farmId,
        scheduledAt: DateTime(2026, 11, 12),
        kind: '  ',
      ),
      throwsArgumentError,
    );
  });
}
