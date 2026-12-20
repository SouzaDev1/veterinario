import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:veterinario/data/health_stock_repository.dart';
import 'package:veterinario/data/reproduction_repository.dart';
import 'package:veterinario/data/vet_database.dart';
import 'package:veterinario/data/veterinary_repository.dart';

void main() {
  late Database database;
  late VeterinaryRepository animals;
  late ReproductionRepository reproduction;
  late HealthStockRepository healthStock;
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
    animals = VeterinaryRepository(database);
    reproduction = ReproductionRepository(database);
    healthStock = HealthStockRepository(database);
    await animals.saveVeterinarian(
      salutation: 'Dr.',
      fullName: 'Carlos',
      phone: '11999990000',
    );
    await animals.addFarm(name: 'Fazenda Um', clientName: 'Cliente');
    farmId = (await animals.getFarms()).single.id;
    await animals.addAnimal(
      farmId: farmId,
      earTag: '0046',
      breed: 'Holandesa',
      lot: 'Lote A',
      status: AnimalStatus.empty,
    );
    animalId = (await animals.getAnimals()).single.id;
  });

  tearDown(() => database.close());

  test('starts D0/D8/D10 and enforces step order', () async {
    final protocolId = await reproduction.startProtocol(
      animalId: animalId,
      startDate: DateTime(2026, 11, 1, 23, 50),
    );
    final steps = await reproduction.getSteps(protocolId);
    expect(steps.map((step) => step.code), ['D0', 'D8', 'D10']);
    expect(
      steps.map((step) => step.dueDate),
      [
        DateTime.utc(2026, 11, 1),
        DateTime.utc(2026, 11, 9),
        DateTime.utc(2026, 11, 11),
      ],
    );
    await expectLater(
      reproduction.completeStep(
        protocolId: protocolId,
        code: 'D8',
        completedOn: DateTime(2026, 11, 9),
      ),
      throwsA(isA<StateError>()),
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
    await expectLater(
      reproduction.completeStep(
        protocolId: protocolId,
        code: 'D10',
        completedOn: DateTime(2026, 11, 11),
      ),
      throwsArgumentError,
    );
  });

  test('completes insemination, diagnosis, expected calving, and calf record',
      () async {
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

    final diagnosisTask = (await reproduction.getPendingTasks(
      throughDate: DateTime(2026, 12, 11),
    )).single;
    expect(diagnosisTask.title, 'Diagnóstico de prenhez');
    expect(diagnosisTask.dueDate, DateTime.utc(2026, 12, 11));

    await reproduction.recordDiagnosis(
      protocolId: protocolId,
      examinedOn: DateTime(2026, 12, 11),
      result: PregnancyResult.pregnant,
    );
    final expectedCalvingTask = (await reproduction.getPendingTasks()).single;
    expect(expectedCalvingTask.title, 'Parto previsto');
    expect(
      expectedCalvingTask.dueDate,
      DateTime.utc(2026, 11, 11).add(const Duration(days: 283)),
    );

    final calfId = await reproduction.recordCalving(
      protocolId: protocolId,
      occurredOn: expectedCalvingTask.dueDate,
      calfEarTag: 'CRIA-1',
      calfBreed: 'Holandesa',
      calfLot: 'Bezerros',
    );
    final calf = await database.query(
      'animals',
      where: 'id = ?',
      whereArgs: [calfId],
    );
    expect(calf.single['mother_id'], animalId);
    expect(calf.single['status'], AnimalStatus.calf.databaseValue);
    final mother = await database.query(
      'animals',
      columns: ['status'],
      where: 'id = ?',
      whereArgs: [animalId],
    );
    expect(mother.single['status'], AnimalStatus.lactating.databaseValue);
    expect(await reproduction.getPendingTasks(), isEmpty);
  });

  test('rejects invalid protocol settings and duplicate active cycles', () async {
    await expectLater(
      reproduction.saveSettings(
        d8OffsetDays: 10,
        d10OffsetDays: 8,
        diagnosisAfterInseminationDays: 30,
        gestationDays: 283,
      ),
      throwsArgumentError,
    );
    await reproduction.startProtocol(
      animalId: animalId,
      startDate: DateTime(2026, 11, 1),
    );
    await expectLater(
      reproduction.startProtocol(
        animalId: animalId,
        startDate: DateTime(2026, 11, 2),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('deducts selected stock atomically for steps and insemination', () async {
    await healthStock.addStockItem(
      farmId: farmId,
      productName: 'Insumo A',
      category: 'Hormonal',
      unit: 'dose',
      quantityOnHand: 10,
      minimumQuantity: 2,
    );
    final stockItemId = (await healthStock.getStock()).single.id;
    final protocolId = await reproduction.startProtocol(
      animalId: animalId,
      startDate: DateTime(2026, 11, 1),
    );
    final steps = await reproduction.getSteps(protocolId);

    await reproduction.completeStep(
      protocolId: protocolId,
      code: 'D0',
      completedOn: DateTime(2026, 11, 1),
      stockItemId: stockItemId,
      quantityUsed: 1.5,
    );
    expect((await healthStock.getStock()).single.quantityOnHand, 8.5);
    await expectLater(
      reproduction.completeStep(
        protocolId: protocolId,
        code: 'D0',
        completedOn: DateTime(2026, 11, 1),
        stockItemId: stockItemId,
        quantityUsed: 1.5,
      ),
      throwsA(isA<StateError>()),
    );
    expect((await healthStock.getStock()).single.quantityOnHand, 8.5);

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
      stockItemId: stockItemId,
      quantityUsed: 2,
    );

    expect((await healthStock.getStock()).single.quantityOnHand, 6.5);
    final movements = await database.query('stock_movements');
    expect(
      movements.singleWhere((row) => row['protocol_step_id'] != null)
          ['protocol_step_id'],
      steps.firstWhere((step) => step.code == 'D0').id,
    );
    expect(
      movements.singleWhere((row) => row['insemination_id'] != null)
          ['quantity_delta'],
      -2,
    );
  });

  test('rolls back the reproductive event when stock is insufficient', () async {
    await healthStock.addStockItem(
      farmId: farmId,
      productName: 'Insumo A',
      category: 'Hormonal',
      unit: 'dose',
      quantityOnHand: 1,
      minimumQuantity: 0,
    );
    final stockItemId = (await healthStock.getStock()).single.id;
    final protocolId = await reproduction.startProtocol(
      animalId: animalId,
      startDate: DateTime(2026, 11, 1),
    );

    await expectLater(
      reproduction.completeStep(
        protocolId: protocolId,
        code: 'D0',
        completedOn: DateTime(2026, 11, 1),
        stockItemId: stockItemId,
        quantityUsed: 2,
      ),
      throwsA(isA<StateError>()),
    );
    expect((await reproduction.getSteps(protocolId)).first.completedOn, isNull);
    expect((await healthStock.getStock()).single.quantityOnHand, 1);
    expect(await database.query('stock_movements'), hasLength(1));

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
    await expectLater(
      reproduction.recordInsemination(
        protocolId: protocolId,
        occurredOn: DateTime(2026, 11, 11),
        bullOrSemen: 'Touro Alfa',
        semenBatch: 'Lote 12',
        inseminator: 'Marcos',
        stockItemId: stockItemId,
        quantityUsed: 2,
      ),
      throwsA(isA<StateError>()),
    );

    expect(await database.query('inseminations'), isEmpty);
    expect((await reproduction.getProtocols()).single.state, 'active');
    expect((await healthStock.getStock()).single.quantityOnHand, 1);
  });
}
