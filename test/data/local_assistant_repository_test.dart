import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:veterinario/data/health_stock_repository.dart';
import 'package:veterinario/data/local_assistant_repository.dart';
import 'package:veterinario/data/reproduction_repository.dart';
import 'package:veterinario/data/vet_database.dart';
import 'package:veterinario/data/veterinary_repository.dart';

void main() {
  late Database database;
  late VeterinaryRepository records;
  late ReproductionRepository reproduction;
  late HealthStockRepository healthStock;
  late LocalAssistantRepository assistant;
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
    records = VeterinaryRepository(database);
    reproduction = ReproductionRepository(database);
    healthStock = HealthStockRepository(database);
    assistant = LocalAssistantRepository(database);
    await records.saveVeterinarian(
      salutation: 'Dra.',
      fullName: 'Ana Veterinária',
      phone: '11999990000',
    );
    await records.addFarm(name: 'Fazenda Verde', clientName: 'João');
    farmId = (await records.getFarms()).single.id;
  });

  tearDown(() => database.close());

  test('greets the veterinarian by time and offers relevant help', () async {
    final greeting = await assistant.greeting();

    expect(
      greeting,
      matches(RegExp(r'^(Bom dia|Boa tarde|Boa noite),')),
    );
    expect(greeting, contains('Dra. Ana Veterinária'));
    expect(greeting, contains('Em que posso ajudar?'));
    expect(greeting, contains('somente os dados salvos neste aparelho'));
  });

  test(
    'responds conversationally to greetings without matching "boi"',
    () async {
      final response = await assistant.answer('Oi!');
      final animalQuestion = await assistant.answer('Quantos bois prenhes?');

      expect(response, contains('Em que posso ajudar?'));
      expect(response, contains('Dra. Ana Veterinária'));
      expect(animalQuestion, isNot(contains('Em que posso ajudar?')));
    },
  );

  test('answers pregnancy questions from saved animals only', () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0046',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.pregnant,
    );
    await records.addAnimal(
      farmId: farmId,
      earTag: '0047',
      breed: 'Jersey',
      lot: 'B',
      status: AnimalStatus.empty,
    );

    final response = await assistant.answer('Quantas vacas prenhes?');

    expect(response, contains('Há 1 animal'));
    expect(response, contains('0046'));
    expect(response, isNot(contains('0047')));
  });

  test('finds D8 due tomorrow using local protocol dates', () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0460',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.empty,
    );
    final animalId = (await records.getAnimals()).single.id;
    final today = DateTime.now();
    final startDate = DateTime(today.year, today.month, today.day - 7);
    final protocolId = await reproduction.startProtocol(
      animalId: animalId,
      startDate: startDate,
    );
    await reproduction.completeStep(
      protocolId: protocolId,
      code: 'D0',
      completedOn: startDate,
    );

    final response = await assistant.answer('D8 de amanhã');
    final dayEightResponse = await assistant.answer('Etapa do dia 8 de amanhã');

    expect(response, contains('0460'));
    expect(response, contains('Fazenda Verde'));
    expect(dayEightResponse, contains('0460'));
  });

  test('starts a protocol only after an exact confirmation', () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0460',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.empty,
    );

    final proposal = await assistant.answer('Iniciar protocolo 0460');

    expect(proposal, contains('Nada foi alterado ainda'));
    expect(await reproduction.getProtocols(), isEmpty);

    final result = await assistant.answer('sim!');

    expect(result, contains('Protocolo iniciado para 0460'));
    expect(await reproduction.getProtocols(), hasLength(1));
  });

  test('does not treat a word containing "sim" as confirmation', () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0460',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.empty,
    );

    await assistant.answer('Iniciar protocolo 0460');
    final response = await assistant.answer('assim');

    expect(response, isNot(contains('Protocolo iniciado')));
    expect(await reproduction.getProtocols(), isEmpty);
  });

  test('answers animal status and pregnancy-rate questions from records', () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0046',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.empty,
    );
    await records.addAnimal(
      farmId: farmId,
      earTag: '0047',
      breed: 'Jersey',
      lot: 'B',
      status: AnimalStatus.pregnant,
    );

    final empty = await assistant.answer('Quais vacas estão vazias?');
    final emptyCount = await assistant.answer('Quantas vacas vazias?');
    final rate = await assistant.answer('Qual a taxa de prenhez?');

    expect(empty, contains('0046'));
    expect(empty, isNot(contains('0047')));
    expect(emptyCount, contains('Há 1 animal'));
    expect(rate, contains('Ainda não há diagnósticos registrados'));
  });

  test('answers animal history using saved reproduction events', () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0460',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.empty,
    );
    final animalId = (await records.getAnimals()).single.id;
    final startDate = DateTime(2026, 12, 1);
    final protocolId = await reproduction.startProtocol(
      animalId: animalId,
      startDate: startDate,
    );
    await reproduction.completeStep(
      protocolId: protocolId,
      code: 'D0',
      completedOn: startDate,
    );
    await healthStock.addTreatment(
      animalId: animalId,
      product: 'Produto A',
      dose: '2 ml',
      route: 'Intramuscular',
      milkWithdrawalDays: 2,
      meatWithdrawalDays: 0,
      treatedOn: DateTime(2026, 12, 2),
    );

    final history = await assistant.answer('Histórico da vaca 0460');

    expect(history, contains('D0'));
    expect(history, contains('concluído em 01/12/2026'));
    expect(history, contains('Tratamento em 02/12/2026: Produto A'));
    expect(history, contains('histórico de edições'));
  });

  test('calculates pregnancy rates by lot and bull from diagnoses', () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0460',
      breed: 'Holandesa',
      lot: 'Lote A',
      status: AnimalStatus.empty,
    );
    final animalId = (await records.getAnimals()).single.id;
    final protocolId = await reproduction.startProtocol(
      animalId: animalId,
      startDate: DateTime(2026, 1, 1),
    );
    await reproduction.completeStep(
      protocolId: protocolId,
      code: 'D0',
      completedOn: DateTime(2026, 1, 1),
    );
    await reproduction.completeStep(
      protocolId: protocolId,
      code: 'D8',
      completedOn: DateTime(2026, 1, 9),
    );
    await reproduction.recordInsemination(
      protocolId: protocolId,
      occurredOn: DateTime(2026, 1, 11),
      bullOrSemen: 'Touro Alfa',
      semenBatch: 'Lote S1',
      inseminator: 'Ana',
    );
    await reproduction.recordDiagnosis(
      protocolId: protocolId,
      examinedOn: DateTime(2026, 2, 10),
      result: PregnancyResult.pregnant,
    );

    final byLot = await assistant.answer('Taxa de prenhez por lote');
    final byBull = await assistant.answer('Taxa de prenhez por touro');
    final history = await assistant.answer('Histórico da vaca 0460');

    expect(byLot, contains('Lote A: 100.0%'));
    expect(byBull, contains('Touro Alfa: 100.0%'));
    expect(history, contains('Diagnóstico em 10/02/2026: Prenhe'));
    expect(history, contains('Parto previsto para 21/10/2026'));
  });

  test('explains app workflows and clearly names unavailable features', () async {
    final farmHelp = await assistant.answer('Como cadastrar fazenda?');
    final stockHelp = await assistant.answer('Tem estoque?');

    expect(farmHelp, contains('Cadastrar fazenda'));
    expect(stockHelp, contains('Não há produtos cadastrados'));
  });

  test('answers stock and active milk-withdrawal questions from local records',
      () async {
    await records.addAnimal(
      farmId: farmId,
      earTag: '0460',
      breed: 'Holandesa',
      lot: 'A',
      status: AnimalStatus.lactating,
    );
    final animalId = (await records.getAnimals()).single.id;
    await healthStock.addStockItem(
      farmId: farmId,
      productName: 'Produto A',
      category: 'Medicamento',
      unit: 'ml',
      quantityOnHand: 5,
      minimumQuantity: 6,
    );
    final stockItemId = (await healthStock.getStock()).single.id;
    await healthStock.addTreatment(
      animalId: animalId,
      product: 'Produto A',
      dose: '2 ml',
      route: 'Intramuscular',
      stockItemId: stockItemId,
      quantityUsed: 1,
      milkWithdrawalDays: 2,
      meatWithdrawalDays: 0,
      treatedOn: DateTime.now(),
    );

    final stock = await assistant.answer('Quais produtos estão com estoque baixo?');
    final withdrawal = await assistant.answer('Carência do leite da vaca 0460');

    expect(stock, contains('Produto A'));
    expect(stock, contains('BAIXO'));
    expect(withdrawal, contains('Carências ativas'));
    expect(withdrawal, contains('0460'));
    expect(withdrawal, contains('Produto A'));
  });

  test('does not make up results for unsupported questions', () async {
    final response = await assistant.answer('Qual remédio devo usar?');

    expect(response, contains('Não faço diagnóstico'));
    expect(response, contains('Não uso internet'));
  });
}
