import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class VetDatabase {
  static const _databaseName = 'veterinario.db';
  static const _databaseVersion = 2;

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
  }
}
