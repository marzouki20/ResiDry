import 'dart:io';

import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../features/laundry_companies/data/sample_laundry_data.dart';
import '../features/laundry_companies/domain/models/machine.dart';
import '../features/laundry_companies/domain/models/maintenance_report.dart';
import '../features/laundry_companies/domain/models/societe_lavage.dart';
import '../features/residents/mock/residents_mock_data.dart';
import '../models/residence.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  Database? _database;
  String? _overrideDbPath;

  /// Configures an isolated database path (e.g. `inMemoryDatabasePath`) for tests.
  Future<void> configurePathForTesting(String path) async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
    _overrideDbPath = path;
  }

  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      databaseFactory = databaseFactoryFfi;
    }

    final String path;
    if (_overrideDbPath != null) {
      path = _overrideDbPath!;
    } else {
      final databasePath = await getDatabasesPath();
      path = '$databasePath/residry.db';
    }

    _database = await openDatabase(
      path,
      version: 6,
      onCreate: (database, _) async {
        await _createUsersTable(database);
        await _createSocietesTable(database);
        await _createMachinesTable(database);
        await _seedInitialSocietes(database);
        await _createResidentsTable(database);
        await _createResidencesTable(database);
        await _seedResidents(database);
        await _seedResidences(database);
        await _createMaintenanceReportsTable(database);
      },
      onUpgrade: (database, oldVersion, _) async {
        if (oldVersion < 2) {
          await _createUsersTable(database);
        }
        if (oldVersion >= 2 && oldVersion < 3) {
          await database.execute(
            "ALTER TABLE users ADD COLUMN password TEXT NOT NULL DEFAULT ''",
          );
        }
        if (oldVersion < 4) {
          await _createSocietesTable(database);
          await _createMachinesTable(database);
          await _seedInitialSocietes(database);
          await _createResidentsTable(database);
          await _seedResidents(database);
        }
        if (oldVersion < 5) {
          try {
            await database.execute(
              "ALTER TABLE machines ADD COLUMN programmeActuel TEXT",
            );
          } catch (_) {}
          await _createResidencesTable(database);
          await _seedResidences(database);
        }
        if (oldVersion < 6) {
          await _createMaintenanceReportsTable(database);
        }
      },
    );
    return _database!;
  }

  Future<void> _createUsersTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT NOT NULL UNIQUE,
        password TEXT NOT NULL,
        role TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createSocietesTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS societes (
        id TEXT PRIMARY KEY,
        nom TEXT NOT NULL,
        adresse TEXT NOT NULL,
        telephone TEXT NOT NULL,
        email TEXT NOT NULL,
        statut TEXT NOT NULL,
        datePartenariat TEXT NOT NULL,
        noteEvaluation REAL NOT NULL,
        capaciteMaxKg INTEGER NOT NULL,
        iotHealthScore INTEGER NOT NULL,
        description TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createMachinesTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS machines (
        id TEXT PRIMARY KEY,
        societeId TEXT NOT NULL,
        nom TEXT NOT NULL,
        type TEXT NOT NULL,
        statut TEXT NOT NULL,
        capaciteKg REAL NOT NULL,
        progressionCycle REAL NOT NULL,
        tempsRestantMinutes INTEGER NOT NULL,
        temperatureC REAL NOT NULL,
        vibrationLevel REAL NOT NULL,
        consommationKwh REAL NOT NULL,
        santeIot INTEGER NOT NULL,
        programmeActuel TEXT,
        FOREIGN KEY (societeId) REFERENCES societes (id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _seedInitialSocietes(Database database) async {
    for (final s in initialSocietesLavage) {
      await database.insert(
        'societes',
        s.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      for (final m in s.machines) {
        await database.insert(
          'machines',
          m.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
  }

  Future<void> _createResidentsTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS residents (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        first_name TEXT NOT NULL,
        last_name TEXT NOT NULL,
        email TEXT NOT NULL UNIQUE,
        phone TEXT NOT NULL,
        residence_name TEXT NOT NULL,
        residence_address TEXT NOT NULL,
        city TEXT NOT NULL,
        postal_code TEXT NOT NULL,
        apartment_number TEXT NOT NULL,
        floor TEXT NOT NULL,
        status TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createResidencesTable(Database database) async {
    await database.execute('''
      CREATE TABLE residences (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        address TEXT NOT NULL,
        city TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        radius REAL NOT NULL
      )
    ''');
  }

  Future<void> _seedResidents(Database database) async {
    final count = Sqflite.firstIntValue(
      await database.rawQuery('SELECT COUNT(*) FROM residents'),
    );

    if (count != null && count > 0) {
      return;
    }

    final demoResidents = <ResidentProfile>[
      demoResidentProfile,
      secondDemoResidentProfile,
    ];

    for (final resident in demoResidents) {
      await database.insert('residents', resident.toMap()..remove('id'));
    }
  }

  Future<void> _seedResidences(Database database) async {
    final count = Sqflite.firstIntValue(
      await database.rawQuery('SELECT COUNT(*) FROM residences'),
    );
    if (count != null && count > 0) {
      return;
    }

    for (final residence in defaultResidences) {
      await database.insert('residences', residence.toMap());
    }
  }

  // -------------------------------------------------------------
  // USERS CRUD
  // -------------------------------------------------------------
  Future<int> createUser(Map<String, Object?> user) async {
    final database = await this.database;
    return database.insert('users', user);
  }

  Future<Map<String, Object?>?> findUserByEmail(String email) async {
    final database = await this.database;
    final users = await database.query(
      'users',
      where: 'email = ?',
      whereArgs: [email],
      limit: 1,
    );

    return users.isEmpty ? null : users.first;
  }

  // -------------------------------------------------------------
  // SOCIETES & MACHINES CRUD (SQLite Persistance)
  // -------------------------------------------------------------
  Future<List<SocieteLavage>> getAllSocietes() async {
    final db = await database;
    final societesRows = await db.query('societes');
    final machinesRows = await db.query('machines');

    final machinesBySocieteId = <String, List<Machine>>{};
    for (final mRow in machinesRows) {
      final machine = Machine.fromMap(mRow);
      machinesBySocieteId.putIfAbsent(machine.societeId, () => []).add(machine);
    }

    return societesRows.map((sRow) {
      final sId = sRow['id'] as String;
      final machines = machinesBySocieteId[sId] ?? [];
      return SocieteLavage.fromMap(sRow, machines: machines);
    }).toList();
  }

  Future<void> saveSociete(SocieteLavage societe) async {
    final db = await database;
    await db.insert(
      'societes',
      societe.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    for (final m in societe.machines) {
      await saveMachine(m);
    }
  }

  Future<void> deleteSociete(String societeId) async {
    final db = await database;
    await db.delete('machines', where: 'societeId = ?', whereArgs: [societeId]);
    await db.delete('societes', where: 'id = ?', whereArgs: [societeId]);
  }

  Future<void> saveMachine(Machine machine) async {
    final db = await database;
    await db.insert(
      'machines',
      machine.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteMachine(String machineId) async {
    final db = await database;
    await db.delete('machines', where: 'id = ?', whereArgs: [machineId]);
  }

  // -------------------------------------------------------------
  // MAINTENANCE REPORTS CRUD (SQLite Persistance)
  // -------------------------------------------------------------
  Future<void> _createMaintenanceReportsTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS maintenance_reports (
        reportId TEXT PRIMARY KEY,
        machineId TEXT NOT NULL,
        societeId TEXT NOT NULL,
        machineName TEXT NOT NULL,
        machineType TEXT NOT NULL,
        severity TEXT NOT NULL,
        healthScore INTEGER NOT NULL,
        riskScore INTEGER NOT NULL,
        generatedAt TEXT NOT NULL,
        reportJson TEXT NOT NULL
      )
    ''');
  }

  Future<void> saveMaintenanceReport(MaintenanceReport report) async {
    final db = await database;
    await db.insert(
      'maintenance_reports',
      report.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<MaintenanceReport>> getMaintenanceReportsForMachine(
    String machineId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'maintenance_reports',
      where: 'machineId = ?',
      whereArgs: [machineId],
      orderBy: 'generatedAt DESC',
    );
    return rows.map(MaintenanceReport.fromDbMap).toList();
  }

  Future<List<MaintenanceReport>> getMaintenanceReportsForSociete(
    String societeId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'maintenance_reports',
      where: 'societeId = ?',
      whereArgs: [societeId],
      orderBy: 'generatedAt DESC',
    );
    return rows.map(MaintenanceReport.fromDbMap).toList();
  }

  Future<void> deleteMaintenanceReport(String reportId) async {
    final db = await database;
    await db.delete(
      'maintenance_reports',
      where: 'reportId = ?',
      whereArgs: [reportId],
    );
  }

  // -------------------------------------------------------------
  // RESIDENTS CRUD
  // -------------------------------------------------------------
  Future<int> createResident(ResidentProfile resident) async {
    final database = await this.database;
    return database.insert('residents', resident.toMap()..remove('id'));
  }

  Future<List<Residence>> listResidences() async {
    final database = await this.database;
    final rows = await database.query('residences', orderBy: 'name ASC');
    return rows.map(Residence.fromMap).toList();
  }

  Future<List<ResidentProfile>> listResidents() async {
    final database = await this.database;
    final rows = await database.query('residents', orderBy: 'id ASC');
    return rows.map(ResidentProfile.fromMap).toList();
  }

  Future<ResidentProfile?> getResidentByEmail(String email) async {
    final database = await this.database;
    final rows = await database.query(
      'residents',
      where: 'email = ?',
      whereArgs: [email],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return ResidentProfile.fromMap(rows.first);
  }

  Future<int> updateResident(ResidentProfile resident) async {
    final database = await this.database;
    if (resident.id == null) {
      return 0;
    }

    return database.update(
      'residents',
      resident.toMap(),
      where: 'id = ?',
      whereArgs: [resident.id],
    );
  }

  Future<int> deleteResident(int residentId) async {
    final database = await this.database;
    return database.delete(
      'residents',
      where: 'id = ?',
      whereArgs: [residentId],
    );
  }
}
