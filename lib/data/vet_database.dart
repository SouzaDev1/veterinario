import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class VetDatabase {
  static const _databaseName = 'veterinario.db';
  static const _databaseVersion = 4;

  static Future<Database> open() async {
    final databasePath = await getDatabasesPath();
    return openDatabase(
      path.join(databasePath, _databaseName),
      version: _databaseVersion,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: createSchema,
      onUpgrade: upgradeSchema,
    );
  }

  static Future<void> createSchema(Database database, int _) async {
    await database.execute('''
        CREATE TABLE veterinarian_profiles (
          id TEXT PRIMARY KEY NOT NULL,
          salutation TEXT NOT NULL,
          full_name TEXT NOT NULL,
          phone TEXT NOT NULL,
          created_at TEXT NOT NULL
        )
      ''');
    await database.execute('''
        CREATE TABLE farms (
          id TEXT PRIMARY KEY NOT NULL,
          veterinarian_id TEXT NOT NULL REFERENCES veterinarian_profiles(id) ON DELETE RESTRICT,
          name TEXT NOT NULL,
          client_name TEXT NOT NULL,
          created_at TEXT NOT NULL,
          archived_at TEXT
        )
      ''');
    await database.execute('''
        CREATE TABLE animals (
          id TEXT PRIMARY KEY NOT NULL,
          farm_id TEXT NOT NULL REFERENCES farms(id) ON DELETE RESTRICT,
          mother_id TEXT REFERENCES animals(id) ON DELETE RESTRICT,
          ear_tag TEXT NOT NULL,
          breed TEXT NOT NULL,
          lot TEXT NOT NULL,
          birth_date TEXT,
          status TEXT NOT NULL CHECK (status IN (
            'empty', 'in_protocol', 'inseminated', 'pregnant', 'lactating', 'calf'
          )),
          photo_path TEXT,
          created_at TEXT NOT NULL,
          archived_at TEXT,
          UNIQUE (farm_id, ear_tag)
        )
      ''');
    await database.execute('''
        CREATE TABLE protocol_configs (
          id TEXT PRIMARY KEY NOT NULL,
          veterinarian_id TEXT NOT NULL REFERENCES veterinarian_profiles(id) ON DELETE RESTRICT,
          name TEXT NOT NULL,
          d8_offset_days INTEGER NOT NULL CHECK (d8_offset_days > 0),
          d10_offset_days INTEGER NOT NULL CHECK (d10_offset_days > d8_offset_days),
          diagnosis_after_insemination_days INTEGER NOT NULL
            CHECK (diagnosis_after_insemination_days > 0),
          gestation_days INTEGER NOT NULL CHECK (gestation_days > 0),
          created_at TEXT NOT NULL
        )
      ''');
    await database.execute('''
        CREATE TABLE protocols (
          id TEXT PRIMARY KEY NOT NULL,
          animal_id TEXT NOT NULL REFERENCES animals(id) ON DELETE RESTRICT,
          config_id TEXT NOT NULL REFERENCES protocol_configs(id) ON DELETE RESTRICT,
          start_date TEXT NOT NULL,
          state TEXT NOT NULL CHECK (state IN ('active', 'inseminated', 'closed')),
          created_at TEXT NOT NULL
        )
      ''');
    await database.execute('''
        CREATE TABLE protocol_steps (
          id TEXT PRIMARY KEY NOT NULL,
          protocol_id TEXT NOT NULL REFERENCES protocols(id) ON DELETE RESTRICT,
          code TEXT NOT NULL,
          due_date TEXT NOT NULL,
          completed_at TEXT,
          UNIQUE (protocol_id, code)
        )
      ''');
    await database.execute('''
        CREATE TABLE inseminations (
          id TEXT PRIMARY KEY NOT NULL,
          protocol_id TEXT NOT NULL UNIQUE REFERENCES protocols(id) ON DELETE RESTRICT,
          animal_id TEXT NOT NULL REFERENCES animals(id) ON DELETE RESTRICT,
          occurred_on TEXT NOT NULL,
          bull_or_semen TEXT NOT NULL,
          semen_batch TEXT NOT NULL,
          inseminator TEXT NOT NULL
        )
      ''');
    await database.execute('''
        CREATE TABLE pregnancy_diagnoses (
          id TEXT PRIMARY KEY NOT NULL,
          insemination_id TEXT NOT NULL REFERENCES inseminations(id) ON DELETE RESTRICT,
          due_date TEXT NOT NULL,
          examined_on TEXT,
          result TEXT CHECK (result IN ('pregnant', 'empty', 'repeat_protocol'))
        )
      ''');
    await database.execute('''
        CREATE TABLE calvings (
          id TEXT PRIMARY KEY NOT NULL,
          protocol_id TEXT NOT NULL UNIQUE REFERENCES protocols(id) ON DELETE RESTRICT,
          animal_id TEXT NOT NULL REFERENCES animals(id) ON DELETE RESTRICT,
          calf_id TEXT NOT NULL UNIQUE REFERENCES animals(id) ON DELETE RESTRICT,
          expected_on TEXT NOT NULL,
          occurred_on TEXT NOT NULL
        )
      ''');
    await database.execute('''
        CREATE TABLE manual_appointments (
          id TEXT PRIMARY KEY NOT NULL,
          farm_id TEXT NOT NULL REFERENCES farms(id) ON DELETE RESTRICT,
          scheduled_at TEXT NOT NULL,
          kind TEXT NOT NULL,
          notes TEXT,
          completed_at TEXT,
          created_at TEXT NOT NULL
        )
      ''');
    await _createHealthStockSchema(database);
    await database.execute(
      'CREATE INDEX animals_farm_status_idx ON animals(farm_id, status)',
    );
    await database.execute(
      'CREATE INDEX appointments_schedule_idx ON manual_appointments(scheduled_at)',
    );
    await database.execute(
      'CREATE INDEX steps_due_date_idx ON protocol_steps(due_date)',
    );
  }

  static Future<void> upgradeSchema(
    Database database,
    int oldVersion,
    int _,
  ) async {
    if (oldVersion < 2) {
      await database.execute(
        'ALTER TABLE calvings ADD COLUMN protocol_id TEXT '
        'REFERENCES protocols(id) ON DELETE RESTRICT',
      );
      await database.execute(
        'CREATE UNIQUE INDEX calvings_protocol_idx ON calvings(protocol_id) '
        'WHERE protocol_id IS NOT NULL',
      );
    }
    if (oldVersion < 3) {
      await _createHealthStockSchema(database, includeReproductionLinks: false);
    }
    if (oldVersion < 4) {
      await _addReproductionStockLinks(database);
    }
  }

  static Future<void> _createHealthStockSchema(
    Database database, {
    bool includeReproductionLinks = true,
  }) async {
    final reproductionLinks = includeReproductionLinks
        ? '''
          protocol_step_id TEXT REFERENCES protocol_steps(id) ON DELETE RESTRICT,
          insemination_id TEXT REFERENCES inseminations(id) ON DELETE RESTRICT,
        '''
        : '';
    await database.execute('''
        CREATE TABLE stock_items (
          id TEXT PRIMARY KEY NOT NULL,
          farm_id TEXT NOT NULL REFERENCES farms(id) ON DELETE RESTRICT,
          product_name TEXT NOT NULL,
          category TEXT NOT NULL,
          unit TEXT NOT NULL,
          quantity_on_hand REAL NOT NULL CHECK (quantity_on_hand >= 0),
          minimum_quantity REAL NOT NULL CHECK (minimum_quantity >= 0),
          created_at TEXT NOT NULL
        )
      ''');
    await database.execute('''
        CREATE TABLE stock_movements (
          id TEXT PRIMARY KEY NOT NULL,
          stock_item_id TEXT NOT NULL REFERENCES stock_items(id) ON DELETE RESTRICT,
          quantity_delta REAL NOT NULL CHECK (quantity_delta != 0),
          reason TEXT NOT NULL,
          treatment_id TEXT REFERENCES treatments(id) ON DELETE RESTRICT,
          $reproductionLinks
          created_at TEXT NOT NULL
        )
      ''');
    await database.execute('''
        CREATE TABLE treatments (
          id TEXT PRIMARY KEY NOT NULL,
          animal_id TEXT NOT NULL REFERENCES animals(id) ON DELETE RESTRICT,
          stock_item_id TEXT REFERENCES stock_items(id) ON DELETE RESTRICT,
          product TEXT NOT NULL,
          dose TEXT NOT NULL,
          route TEXT NOT NULL,
          quantity_used REAL CHECK (quantity_used > 0),
          milk_withdrawal_days INTEGER NOT NULL CHECK (milk_withdrawal_days >= 0),
          meat_withdrawal_days INTEGER NOT NULL CHECK (meat_withdrawal_days >= 0),
          treated_on TEXT NOT NULL,
          milk_release_on TEXT NOT NULL,
          meat_release_on TEXT NOT NULL,
          notes TEXT,
          created_at TEXT NOT NULL
        )
      ''');
    await database.execute(
      'CREATE UNIQUE INDEX stock_items_farm_product_idx '
      'ON stock_items(farm_id, product_name COLLATE NOCASE)',
    );
    await database.execute(
      'CREATE INDEX treatments_animal_date_idx '
      'ON treatments(animal_id, treated_on)',
    );
    await database.execute(
      'CREATE INDEX movements_stock_date_idx '
      'ON stock_movements(stock_item_id, created_at)',
    );
    if (includeReproductionLinks) {
      await _createReproductionStockIndexes(database);
    }
  }

  static Future<void> _addReproductionStockLinks(Database database) async {
    await database.execute(
      'ALTER TABLE stock_movements ADD COLUMN protocol_step_id TEXT '
      'REFERENCES protocol_steps(id) ON DELETE RESTRICT',
    );
    await database.execute(
      'ALTER TABLE stock_movements ADD COLUMN insemination_id TEXT '
      'REFERENCES inseminations(id) ON DELETE RESTRICT',
    );
    await _createReproductionStockIndexes(database);
  }

  static Future<void> _createReproductionStockIndexes(
    Database database,
  ) async {
    await database.execute(
      'CREATE UNIQUE INDEX movements_protocol_step_stock_idx '
      'ON stock_movements(protocol_step_id, stock_item_id) '
      'WHERE protocol_step_id IS NOT NULL',
    );
    await database.execute(
      'CREATE UNIQUE INDEX movements_insemination_stock_idx '
      'ON stock_movements(insemination_id, stock_item_id) '
      'WHERE insemination_id IS NOT NULL',
    );
  }
}
