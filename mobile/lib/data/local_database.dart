import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class LocalDatabase {
  LocalDatabase._();
  static final instance = LocalDatabase._();
  Database? _db;
  String? dataDirectory;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final docs = await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(docs.path, 'EscalaInteligente'));
    if (!await folder.exists()) await folder.create(recursive: true);
    dataDirectory = folder.path;
    _db = await openDatabase(
      p.join(folder.path, 'escala.db'),
      version: 6,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE employees(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL,role TEXT NOT NULL,store TEXT NOT NULL,shift1_start TEXT NOT NULL,shift1_end TEXT NOT NULL,shift2_start TEXT,shift2_end TEXT,target_hours REAL NOT NULL DEFAULT 42,active INTEGER NOT NULL DEFAULT 1)');
        await db.execute('CREATE TABLE assignments(id INTEGER PRIMARY KEY AUTOINCREMENT,employee_id INTEGER NOT NULL,work_date TEXT NOT NULL,worked INTEGER NOT NULL CHECK(worked IN (0,1)),UNIQUE(employee_id,work_date),FOREIGN KEY(employee_id) REFERENCES employees(id))');
        await db.execute('CREATE TABLE settings(id INTEGER PRIMARY KEY CHECK(id=1),open_days TEXT NOT NULL,target_hours REAL NOT NULL DEFAULT 42,priority_days TEXT NOT NULL DEFAULT \'[]\',min_staff_per_day INTEGER NOT NULL DEFAULT 1,half_days TEXT NOT NULL DEFAULT \'[]\',extra_week TEXT NOT NULL DEFAULT \'interval\',extra_weekend TEXT NOT NULL DEFAULT \'end\')');
        await _createStoreSettings(db);
        await db.insert('settings', {'id':1,'open_days':'[0,1,2,3,4,5,6]','target_hours':42,'priority_days':'[]','min_staff_per_day':1});
        await _createSwapHistory(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute("ALTER TABLE settings ADD COLUMN priority_days TEXT NOT NULL DEFAULT '[]'");
          await _createSwapHistory(db);
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE settings ADD COLUMN min_staff_per_day INTEGER NOT NULL DEFAULT 1');
        }
        if (oldVersion < 4) {
          // A troca de folga agora envolve dois dias; guarda o segundo no histórico.
          final columns = await db.rawQuery('PRAGMA table_info(swap_logs)');
          if (!columns.any((c) => c['name'] == 'work_date_b')) {
            await db.execute('ALTER TABLE swap_logs ADD COLUMN work_date_b TEXT');
          }
        }
        if (oldVersion < 5) {
          final cols = await db.rawQuery('PRAGMA table_info(settings)');
          if (!cols.any((c) => c['name'] == 'half_days')) {
            await db.execute("ALTER TABLE settings ADD COLUMN half_days TEXT NOT NULL DEFAULT '[]'");
          }
          await _createStoreSettings(db);
        }
        if (oldVersion < 6) {
          // Onde incrementar os minutos extras: semana (intervalo/fim/início) e meio período (fim/início).
          final cols = await db.rawQuery('PRAGMA table_info(settings)');
          if (!cols.any((c) => c['name'] == 'extra_week')) {
            await db.execute("ALTER TABLE settings ADD COLUMN extra_week TEXT NOT NULL DEFAULT 'interval'");
          }
          if (!cols.any((c) => c['name'] == 'extra_weekend')) {
            await db.execute("ALTER TABLE settings ADD COLUMN extra_weekend TEXT NOT NULL DEFAULT 'end'");
          }
        }
      },
    );
    return _db!;
  }

  /// Mínimo de pessoas trabalhando por equipe (loja). Equipe sem linha usa o
  /// padrão da empresa (settings.min_staff_per_day).
  static Future<void> _createStoreSettings(DatabaseExecutor db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS store_settings(store TEXT PRIMARY KEY, min_staff INTEGER NOT NULL CHECK(min_staff>=1))');
  }

  static Future<void> _createSwapHistory(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS swap_logs(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        employee_a_id INTEGER NOT NULL,
        employee_b_id INTEGER NOT NULL,
        work_date TEXT NOT NULL,
        work_date_b TEXT,
        reason TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_swap_logs_date ON swap_logs(work_date DESC)');
  }
}
