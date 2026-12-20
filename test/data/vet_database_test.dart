import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:veterinario/data/vet_database.dart';

void main() {
  late Database database;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE stock_items (id TEXT PRIMARY KEY NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE protocol_steps (id TEXT PRIMARY KEY NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE inseminations (id TEXT PRIMARY KEY NOT NULL)',
          );
          await db.execute('''
            CREATE TABLE stock_movements (
              id TEXT PRIMARY KEY NOT NULL,
              stock_item_id TEXT NOT NULL,
              quantity_delta REAL NOT NULL,
              reason TEXT NOT NULL,
              treatment_id TEXT,
              created_at TEXT NOT NULL
            )
          ''');
          await db.insert('stock_movements', {
            'id': 'existing',
            'stock_item_id': 'item',
            'quantity_delta': -1,
            'reason': 'Tratamento anterior',
            'created_at': '2026-01-01T00:00:00.000Z',
          });
        },
      ),
    );
  });

  tearDown(() => database.close());

  test(
    'version 3 migration preserves movements and adds event links',
    () async {
      await VetDatabase.upgradeSchema(database, 3, 4);

      final movements = await database.query('stock_movements');
      expect(movements, hasLength(1));
      expect(movements.single['reason'], 'Tratamento anterior');
      expect(movements.single['protocol_step_id'], isNull);
      expect(movements.single['insemination_id'], isNull);
      final indexes = await database.rawQuery(
        "PRAGMA index_list('stock_movements')",
      );
      expect(
        indexes.map((index) => index['name']),
        containsAll([
          'movements_protocol_step_stock_idx',
          'movements_insemination_stock_idx',
        ]),
      );
    },
  );
}
