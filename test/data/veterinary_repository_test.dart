import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:veterinario/data/vet_database.dart';
import 'package:veterinario/data/veterinary_repository.dart';

void main() {
  late Database database;
  late VeterinaryRepository repository;
  late String farmId;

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
    repository = VeterinaryRepository(database);
    await repository.saveVeterinarian(
      salutation: 'Dra.',
      fullName: 'Ana Veterinária',
      phone: '11999990000',
    );
    await repository.addFarm(name: 'Fazenda Verde', clientName: 'João');
    farmId = (await repository.getFarms()).single.id;
  });

  tearDown(() => database.close());

  test('preserves leading zeroes and rejects duplicate tags per farm', () async {
    await repository.addAnimal(
      farmId: farmId,
      earTag: ' 0046 ',
      breed: 'Holandesa',
      lot: 'Lote 2',
      status: AnimalStatus.empty,
    );

    expect(
      (await repository.getAnimals()).single.earTag,
      '0046',
    );
    await expectLater(
      repository.addAnimal(
        farmId: farmId,
        earTag: '0046',
        breed: 'Jersey',
        lot: 'Lote 3',
        status: AnimalStatus.empty,
      ),
      throwsA(isA<DuplicateEarTagException>()),
    );
  });

  test('searches by breed, lot, farm and case-insensitive ear tag', () async {
    await repository.addAnimal(
      farmId: farmId,
      earTag: '0460',
      breed: 'Holandesa',
      lot: 'Primíparas',
      status: AnimalStatus.pregnant,
    );

    expect((await repository.getAnimals(search: '046')).single.earTag, '0460');
    expect((await repository.getAnimals(search: 'holandesa')).length, 1);
    expect((await repository.getAnimals(search: 'primíparas')).length, 1);
    expect((await repository.getAnimals(search: 'fazenda verde')).length, 1);
    expect((await repository.getAnimals(search: 'prenhe')).length, 1);
    expect(await repository.getAnimals(search: 'inexistente'), isEmpty);
  });

  test('updates fields and archives without deleting the stored record', () async {
    await repository.addAnimal(
      farmId: farmId,
      earTag: '012',
      breed: 'Jersey',
      lot: 'A',
      status: AnimalStatus.empty,
      birthDate: DateTime(2023, 5, 6, 18),
    );
    final animal = (await repository.getAnimals()).single;

    await repository.updateAnimal(
      id: animal.id,
      farmId: farmId,
      earTag: animal.earTag,
      breed: animal.breed,
      lot: 'B',
      status: AnimalStatus.lactating,
      birthDate: animal.birthDate,
    );
    final updated = (await repository.getAnimals()).single;
    expect(updated.lot, 'B');
    expect(updated.status, AnimalStatus.lactating);
    expect(updated.birthDate, DateTime(2023, 5, 6));

    await repository.archiveAnimal(animal.id);
    expect(await repository.getAnimals(), isEmpty);
    final stored = await database.query(
      'animals',
      where: 'id = ?',
      whereArgs: [animal.id],
    );
    expect(stored, hasLength(1));
    expect(stored.single['archived_at'], isNotNull);
  });
}
