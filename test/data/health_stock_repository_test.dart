import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:veterinario/data/health_stock_repository.dart';
import 'package:veterinario/data/vet_database.dart';
import 'package:veterinario/data/veterinary_repository.dart';

void main() {
  late Database database;
  late VeterinaryRepository records;
  late HealthStockRepository healthStock;
  late String farmId;
  late String animalId;
  late String stockItemId;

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
    records = VeterinaryRepository(database);
    healthStock = HealthStockRepository(database);
    await records.saveVeterinarian(
      salutation: 'Dr.',
      fullName: 'Carlos',
      phone: '11999990000',
    );
    await records.addFarm(name: 'Fazenda Um', clientName: 'Cliente');
    farmId = (await records.getFarms()).single.id;
    await records.addAnimal(
      farmId: farmId,
      earTag: '0046',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.lactating,
    );
    animalId = (await records.getAnimals()).single.id;
    await healthStock.addStockItem(
      farmId: farmId,
      productName: 'Produto A',
      category: 'Medicamento',
      unit: 'ml',
      quantityOnHand: 10,
      minimumQuantity: 9,
    );
    stockItemId = (await healthStock.getStock()).single.id;
  });

  tearDown(() => database.close());

  test('records milk and meat withdrawal dates and deducts stock atomically',
      () async {
    await healthStock.addTreatment(
      animalId: animalId,
      product: 'Produto A',
      dose: '2 ml',
      route: 'Intramuscular',
      stockItemId: stockItemId,
      quantityUsed: 2,
      milkWithdrawalDays: 3,
      meatWithdrawalDays: 14,
      treatedOn: DateTime(2026, 12, 20),
    );

    final item = (await healthStock.getStock()).single;
    final treatment = (await healthStock.getTreatments()).single;

    expect(item.quantityOnHand, 8);
    expect(item.isLow, isTrue);
    expect(await healthStock.getLowStockItems(), hasLength(1));
    expect(treatment.milkReleaseOn, DateTime(2026, 12, 23));
    expect(treatment.meatReleaseOn, DateTime(2027, 1, 3));
  });

  test('does not record treatment or reduce stock when quantity is insufficient',
      () async {
    await expectLater(
      healthStock.addTreatment(
        animalId: animalId,
        product: 'Produto A',
        dose: '11 ml',
        route: 'Intramuscular',
        stockItemId: stockItemId,
        quantityUsed: 11,
        milkWithdrawalDays: 0,
        meatWithdrawalDays: 0,
        treatedOn: DateTime(2026, 12, 20),
      ),
      throwsA(isA<StateError>()),
    );

    expect((await healthStock.getStock()).single.quantityOnHand, 10);
    expect(await healthStock.getTreatments(), isEmpty);
  });

  test('rejects negative withdrawal periods and prevents negative stock', () async {
    await expectLater(
      healthStock.addTreatment(
        animalId: animalId,
        product: 'Produto A',
        dose: '1 ml',
        route: 'Intramuscular',
        milkWithdrawalDays: -1,
        meatWithdrawalDays: 0,
        treatedOn: DateTime(2026, 12, 20),
      ),
      throwsArgumentError,
    );
    await expectLater(
      healthStock.adjustStock(
        stockItemId: stockItemId,
        quantityDelta: -11,
        reason: 'Correção',
      ),
      throwsA(isA<StateError>()),
    );
    expect((await healthStock.getStock()).single.quantityOnHand, 10);
  });
}
