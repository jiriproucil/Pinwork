import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/backend_sqlite.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RecordDraft task(String title) =>
    RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = title;

Future<(SqliteBackend, Repository, Directory)> openProfile() async {
  final dir = await Directory.systemTemp.createTemp('pinwork-consistency-');
  addTearDown(() => dir.delete(recursive: true));
  final db = SqliteBackend(dataDirectory: dir);
  final repo = Repository(db, defaultConfig);
  await repo.init();
  addTearDown(db.close);
  return (db, repo, dir);
}

void main() {
  final conflict = throwsA(isA<StorageConflict>());
  group('Transactional record and profile checks', () {
    test('a failed switch rolls back creation of the new company', () async {
      final (db, repo, dir) = await openProfile();
      await repo.setOrganization('Dílna');
      final sql = await databaseFactoryFfi.openDatabase(
        '${dir.path}/pinwork.db',
      );
      await sql.execute('''
        CREATE TRIGGER reject_switch BEFORE INSERT ON meta
        WHEN NEW.key = 'setting:activeCompany'
        BEGIN SELECT RAISE(ABORT, 'switch failed'); END
      ''');
      await expectLater(
        repo.addCompany('Pobočka'),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.loadCompanies(), isEmpty);
      expect(repo.companies, {Record.originalCompany: 'Dílna'});
      expect(repo.organization, 'Dílna');
      await sql.execute('DROP TRIGGER reject_switch');
      await repo.addCompany('Pobočka');
      expect(await db.loadCompanies(), {repo.companyId: 'Pobočka'});
      expect(await db.readSetting('activeCompany'), repo.companyId);
    });

    test(
      'a stale row rolls back the batch and cannot undo a deletion',
      () async {
        final (db, a, _) = await openProfile();
        final first = await a.save(draft: task('First'));
        final second = await a.save(draft: task('Second'));
        final b = Repository(db, defaultConfig);
        await b.init();
        final stale = b.byUuid(second.uuid)!;
        final edited = await a.save(
          existing: second,
          draft: task('Changed')..note = 'Important',
        );
        await expectLater(
          b.setStatusMany([b.byUuid(first.uuid)!, stale], 'Hotovo'),
          conflict,
        );
        expect(b.byUuid(first.uuid)!.status, 'Čeká');
        expect(b.byUuid(second.uuid)!.note, 'Important');
        await expectLater(b.delete(stale), conflict);
        await expectLater(
          b.save(existing: stale, draft: task('Lost')),
          conflict,
        );
        final beforeDelete = b.byUuid(second.uuid)!;
        await a.delete(edited);
        await expectLater(b.setStatusMany([beforeDelete], 'Hotovo'), conflict);
        expect(b.byUuid(second.uuid), isNull);
        final row = (await db.loadRecords()).singleWhere(
          (r) => r.uuid == second.uuid,
        );
        expect(row.deletedAt, isNotNull);
        expect(row.title, 'Changed');
      },
    );

    test(
      'a restored profile refuses old settings, records and photos',
      () async {
        final (db, a, dir) = await openProfile();
        final path = '${dir.path}/snapshot.zip';
        final original = await a.save(draft: task('Preserved'));
        expect(await a.createBackup(path), 0);
        final savedBytes = await File(path).readAsBytes();
        final bytes = img.encodeJpg(img.Image(width: 4, height: 4));
        final withPhoto = await a.save(
          draft: task('Removed by restore'),
          newPhotos: [PreparedPhoto(bytes, bytes)],
        );
        final originalWindow = Repository(db, defaultConfig);
        await originalWindow.init();
        await a.addCompany('Warehouse');
        final otherWindow = Repository(db, defaultConfig);
        await otherWindow.init();
        await a.restoreBackup(path);
        await expectLater(otherWindow.verifyProfile(), conflict);
        await expectLater(otherWindow.setOrganization('Other name'), conflict);
        await expectLater(otherWindow.setLanguage('en'), conflict);
        await expectLater(otherWindow.save(draft: task('Invisible')), conflict);
        await expectLater(otherWindow.restoreBackup(path), conflict);
        await expectLater(otherWindow.createBackup(path), conflict);
        await expectLater(
          otherWindow.createBackup(path, recovery: true),
          conflict,
        );
        expect(await File(path).readAsBytes(), savedBytes);
        await expectLater(
          originalWindow.save(
            existing: withPhoto,
            draft: RecordDraft.from(withPhoto),
            removedPhotos: {withPhoto.photos.single.uuid},
            newPhotos: [PreparedPhoto(bytes, bytes)],
          ),
          conflict,
        );
        await expectLater(originalWindow.delete(original), conflict);
        // The restoring window also rejects a pre-restore snapshot, even if
        // both UUID and updated_at happen to match the restored row.
        await expectLater(a.delete(original), conflict);
        expect(await db.loadCompanies(), isEmpty);
        expect(await db.loadPhotos(), isEmpty);
        expect(Directory('${dir.path}/photos').listSync(), isEmpty);
        expect((await db.loadRecords()).single.uuid, original.uuid);
        expect((await a.save(draft: task('New'))).code, endsWith('-0002'));
        final next = '${dir.path}/next.zip';
        await db.createBackup(next);
        await a.restoreBackup(next);
        expect(a.records, hasLength(2));
      },
    );
  }, skip: !(Platform.isWindows || Platform.isLinux));

  test('failed post-commit reads never invite a duplicate save', () async {
    final db = _ReadFailure();
    final repo = Repository(db, defaultConfig);
    await repo.init();
    final bytes = Uint8List.fromList([1, 2]);
    db.failures = 2;
    final created = await repo.save(
      draft: task('Saved'),
      newPhotos: [PreparedPhoto(bytes, bytes)],
    );
    expect(repo.reloadIssue, isNotNull);
    expect((await db.loadRecords()).single.uuid, created.uuid);
    expect(repo.records.single.uuid, created.uuid);
    expect(await repo.photoBytes(created.photos.single.uuid), bytes);
    db.failures = 1;
    await repo.save(existing: created, draft: task('Edited'));
    expect(repo.reloadIssue, isNull);
    expect((await db.loadRecords()).single.title, 'Edited');
    db.failures = 2;
    await repo.setStatusMany(repo.records, 'Hotovo');
    expect(repo.records.single.status, 'Hotovo');
    expect(repo.records.single.photos, hasLength(1));
    db.failures = 2;
    await repo.delete(repo.records.single);
    expect(repo.records, isEmpty);
    expect((await db.loadRecords()).single.deletedAt, isNotNull);
  });

  test(
    'company menu labels and displayed codes avoid literal suffixes',
    () async {
      final repo = Repository(MemoryBackend(), defaultConfig);
      await repo.init();
      await repo.setOrganization('Sklad');
      await repo.save(draft: task('One'));
      for (final name in ['Sklad', 'Sklad [1]', 'SKLAD [2]']) {
        await repo.addCompany(name);
        await repo.save(draft: task(name));
      }
      final labels = <String>{};
      final codes = <String>{};
      for (final id in repo.companies.keys) {
        await repo.selectCompany(id);
        final label = repo.companyLabel(id);
        expect(repo.records.single.code, startsWith('$label-'));
        labels.add(label.toLowerCase());
        codes.add(repo.records.single.code.toLowerCase());
      }
      expect(labels, hasLength(4));
      expect(codes, hasLength(4));
      expect(labels, containsAll(['sklad [1]', 'sklad [2]']));
    },
  );

  test('limits use the same grapheme count as Flutter text fields', () async {
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    final title = '${'x' * 119}🙂';
    await repo.setOrganization('${'p' * 79}👨‍👩‍👧‍👦');
    final stored = await repo.save(draft: task(title)..who = 'e\u0301' * 60);
    expect(stored.title, title);
    expect(stored.who, 'e\u0301' * 60);
    await expectLater(
      repo.save(draft: task('${title}x')),
      throwsA(isA<ValidationError>()),
    );
  });
}

class _ReadFailure extends MemoryBackend {
  int failures = 0;
  @override
  Future<List<Photo>> loadPhotos() async {
    if (failures > 0) {
      failures--;
      throw StateError('Simulated read failure');
    }
    return super.loadPhotos();
  }
}
