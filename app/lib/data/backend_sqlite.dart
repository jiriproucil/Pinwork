import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show sqfliteFfiInit, databaseFactoryFfi;
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';

import 'backend.dart';
import 'company_sequences.dart';
import 'desktop_backup.dart';
import 'models.dart';

/// SQLite databáze + fotky jako soubory ve složce aplikace.
///
/// Složka dat: `{Application Support}/Pinwork/`
///   pinwork.db
///   `photos/{uuid}.jpg`, `photos/{uuid}_t.jpg`
class SqliteBackend implements Backend, BackupStorage {
  final Directory? dataDirectory;
  SqliteBackend({this.dataDirectory});

  Future<void> close() => _db.close();

  // POSIX file locks exclude other processes, but not another handle in this
  // isolate. Queue local callers before opening the cross-process lock file.
  static final _backups = Lock();
  static final _reminders = Lock();

  @override
  Future<void> createBackup(String path) =>
      _withBackupLock(() => DesktopBackup(_db, _photoDir).create(path));

  @override
  Future<void> restoreBackup(String path) => _withBackupLock(
    () => withReminderLock(() => DesktopBackup(_db, _photoDir).restore(path)),
  );

  Future<void> _withBackupLock(Future<void> Function() action) =>
      _backups.synchronized(() => _withFileLock('backup.lock', action));

  @override
  Future<void> withReminderLock(Future<void> Function() action) =>
      _reminders.synchronized(() => _withFileLock('reminders.lock', action));

  Future<void> _withFileLock(String name, Future<void> Function() action) async {
    final file = File(p.join(_photoDir.parent.path, name));
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.blockingExclusive);
      await action();
    } finally {
      // Closing the handle releases the lock, including on process exit.
      await handle.close();
    }
  }

  @override
  Future<String?> readSetting(String key) async {
    final rows = await _db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['setting:$key'],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  @override
  Future<void> writeSetting(String key, String value) async {
    await _db.insert('meta', {
      'key': 'setting:$key',
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<Map<String, String>> loadCompanies() async {
    const prefix = 'setting:company:';
    final rows = await _db.query('meta', where: 'key LIKE ?', whereArgs: ['$prefix%']);
    return {
      for (final row in rows)
        (row['key'] as String).substring(prefix.length): row['value'] as String,
    };
  }

  late Database _db;
  late Directory _photoDir;

  /// Verze schématu. Nová pole se přidávají jen migrací v [_migrate] – stávající data zůstanou.
  static const _schemaVersion = 4;

  static Future<void> _createRecords(Database db) async {
    await db.execute('''
    CREATE TABLE records (
      uuid TEXT PRIMARY KEY,
      company_id TEXT NOT NULL DEFAULT '${Record.originalCompany}',
      code TEXT NOT NULL,
      type TEXT NOT NULL,
      title TEXT NOT NULL,
      location TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL,
      priority TEXT NOT NULL,
      term TEXT NOT NULL DEFAULT '',
      description TEXT NOT NULL DEFAULT '',
      note TEXT NOT NULL DEFAULT '',
      who TEXT NOT NULL DEFAULT '',
      due TEXT NOT NULL DEFAULT '',
      assigned TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      resolved_at TEXT,
      deleted_at TEXT,
      device_id TEXT NOT NULL
    )''');
  }

  static const _codeIndex = 'CREATE UNIQUE INDEX records_company_code ON records(company_id, code)';

  static Future<void> _migrate(Database db, int from, int to) async {
    if (from < 3) {
      await db.execute("ALTER TABLE records ADD COLUMN company_id TEXT NOT NULL DEFAULT '${Record.originalCompany}'");
    }
    if (from < 2) {
      for (final c in ['who', 'due', 'assigned']) {
        await db.execute(
          "ALTER TABLE records ADD COLUMN $c TEXT NOT NULL DEFAULT ''",
        );
      }
    }
    if (from < 4) {
      await db.execute('PRAGMA defer_foreign_keys = ON');
      // Reinsert into the original parent table name so SQLite can resolve
      // deferred references from photos before this upgrade commits.
      await db.execute('CREATE TEMP TABLE saved_records AS SELECT * FROM records');
      await db.execute('DROP TABLE records');
      await _createRecords(db);
      final columns = (await db.rawQuery('PRAGMA table_info(records)'))
          .map((row) => row['name'] as String).join(', ');
      await db.execute('INSERT INTO records ($columns) SELECT $columns FROM saved_records');
      await db.execute('DROP TABLE saved_records');
      await db.execute(_codeIndex);
      await seedCompanySequences(db);
    }
  }

  @override
  Future<void> open() async {
    final useFfi = Platform.isWindows || Platform.isLinux;
    if (useFfi) {
      sqfliteFfiInit();
    }
    final base =
        dataDirectory ??
        Directory(
          p.join((await getApplicationSupportDirectory()).path, 'Pinwork'),
        );
    _photoDir = Directory(p.join(base.path, 'photos'));
    await _photoDir.create(recursive: true);

    _db = await (useFfi ? databaseFactoryFfi : databaseFactory).openDatabase(
      p.join(base.path, 'pinwork.db'),
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, v) async {
          await _createRecords(db);
          await db.execute(_codeIndex);
          await db.execute('''
          CREATE TABLE photos (
            uuid TEXT PRIMARY KEY,
            record_uuid TEXT NOT NULL REFERENCES records(uuid),
            position INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            deleted_at TEXT
          )''');
          await db.execute('CREATE INDEX photos_record ON photos(record_uuid)');
          await db.execute('''
          CREATE TABLE sequences (
            prefix TEXT NOT NULL,
            year INTEGER NOT NULL,
            last INTEGER NOT NULL,
            PRIMARY KEY (prefix, year)
          )''');
          await db.execute(
            'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await db.insert('meta', {
            'key': 'device_id',
            'value': const Uuid().v4(),
          });
        },
        onUpgrade: _migrate,
      ),
    );
  }

  @override
  Future<String> deviceId() async {
    final r = await _db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['device_id'],
    );
    return r.first['value'] as String;
  }

  @override
  Future<List<Record>> loadRecords() async =>
      (await _db.query('records')).map(Record.fromMap).toList();

  @override
  Future<List<Photo>> loadPhotos() async => (await _db.query(
    'photos',
    orderBy: 'position',
  )).map(Photo.fromMap).toList();

  @override
  Future<int> nextSeq(String prefix, int year) => _db.transaction((tx) async {
    final r = await tx.query(
      'sequences',
      where: 'prefix = ? AND year = ?',
      whereArgs: [prefix, year],
    );
    final next = r.isEmpty ? 1 : (r.first['last'] as int) + 1;
    await tx.insert('sequences', {
      'prefix': prefix,
      'year': year,
      'last': next,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return next;
  });

  // Only an existing UUID is an edit. A conflicting company/code must abort
  // the transaction, including any earlier updates in a bulk save.
  Future<void> _saveRecord(Transaction tx, Record record) async {
    final row = record.toMap();
    final updated = await tx.update(
      'records',
      row,
      where: 'uuid = ?',
      whereArgs: [record.uuid],
    );
    if (updated == 0) await tx.insert('records', row);
  }

  @override
  Future<void> saveRecord(Record record, List<Photo> photos) =>
      _db.transaction((tx) async {
        await _saveRecord(tx, record);
        for (final ph in photos) {
          await tx.insert(
            'photos',
            ph.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      });

  @override
  Future<void> saveRecords(List<Record> records) => _db.transaction((tx) async {
    for (final r in records) {
      await _saveRecord(tx, r);
    }
  });

  @override
  Future<void> writePhotoFiles(String uuid, PreparedPhoto photo) async {
    await File(p.join(_photoDir.path, '$uuid.jpg'))
        .writeAsBytes(photo.full, flush: true);
    await File(p.join(_photoDir.path, '${uuid}_t.jpg'))
        .writeAsBytes(photo.thumb, flush: true);
  }

  @override
  Future<void> discardPhotoFiles(String uuid) async {
    for (final name in ['$uuid.jpg', '${uuid}_t.jpg']) {
      final file = File(p.join(_photoDir.path, name));
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Future<Uint8List?> readPhoto(String uuid, {bool thumb = false}) async {
    final f = File(
      p.join(_photoDir.path, thumb ? '${uuid}_t.jpg' : '$uuid.jpg'),
    );
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<bool> codeExists(String companyId, String code) async => (await _db.query(
    'records',
    columns: ['uuid'],
    where: 'company_id = ? AND code = ?',
    whereArgs: [companyId, code],
  )).isNotEmpty;
}
