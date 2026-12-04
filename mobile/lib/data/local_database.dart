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
    _db = await openDatabase(p.join(folder.path, 'escala.db'),
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE employees(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL,role TEXT NOT NULL,store TEXT NOT NULL,shift1_start TEXT NOT NULL,shift1_end TEXT NOT NULL,shift2_start TEXT,shift2_end TEXT,target_hours REAL NOT NULL DEFAULT 42,active INTEGER NOT NULL DEFAULT 1)');
        await db.execute('CREATE TABLE assignments(id INTEGER PRIMARY KEY AUTOINCREMENT,employee_id INTEGER NOT NULL,work_date TEXT NOT NULL,worked INTEGER NOT NULL CHECK(worked IN (0,1)),UNIQUE(employee_id,work_date),FOREIGN KEY(employee_id) REFERENCES employees(id))');
        await db.execute('CREATE TABLE settings(id INTEGER PRIMARY KEY CHECK(id=1),open_days TEXT NOT NULL,target_hours REAL NOT NULL DEFAULT 42)');
        await db.insert('settings', {'id':1,'open_days':'[0,1,2,3,4,5,6]','target_hours':42});
      });
    return _db!;
  }
}
