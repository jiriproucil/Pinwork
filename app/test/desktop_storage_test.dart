import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend.dart';
import 'package:pinwork/data/backend_sqlite.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/image_prep.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';

void main() {
  test('Windows reminder updates wait for the previous writer', () async {
    final directory = await Directory.systemTemp.createTemp('pinwork-reminders-');
    addTearDown(() => directory.delete(recursive: true));
    final db = SqliteBackend(dataDirectory: directory);
    await db.open();
    addTearDown(db.close);
    final entered = Completer<void>();
    final release = Completer<void>();
    final calls = <int>[];
    final first = db.withReminderLock(() async {
      calls.add(1);
      entered.complete();
      await release.future;
      calls.add(2);
    });
    await entered.future;
    final second = db.withReminderLock(() async => calls.add(3));
    release.complete();
    await Future.wait([first, second]);
    expect(calls, [1, 2, 3]);
  }, skip: !Platform.isWindows);

  for (final version in [1, 2]) {
    test(
      'Upgrading a v$version database retains company records and photos',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'pinwork-companies-',
        );
        addTearDown(() => directory.delete(recursive: true));
        var backend = SqliteBackend(dataDirectory: directory);
        var repo = Repository(backend, defaultConfig);
        await repo.init();
        await repo.setOrganization('Old company');
        final draft =
            RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
              ..title = 'Original task'
              ..who = 'Alex'
              ..due = '2028-04-03';
        final bytes = Uint8List.fromList([1, 2, 3]);
        final original = await repo.save(
          draft: draft,
          newPhotos: [PreparedPhoto(bytes, bytes)],
        );
        await backend.close();
        final legacy = await databaseFactoryFfi.openDatabase(
          '${directory.path}/pinwork.db',
        );
        await legacy.execute('DROP INDEX records_company_code');
        await legacy.execute(
          'CREATE UNIQUE INDEX legacy_code ON records(code)',
        );
        await legacy.execute('ALTER TABLE records DROP COLUMN company_id');
        if (version == 1) {
          for (final column in ['who', 'due', 'assigned']) {
            await legacy.execute('ALTER TABLE records DROP COLUMN $column');
          }
        }
        await legacy.setVersion(version);
        await legacy.close();

        backend = SqliteBackend(dataDirectory: directory);
        repo = Repository(backend, defaultConfig);
        await repo.init();
        expect(repo.organization, 'Old company');
        final migrated = await databaseFactoryFfi.openDatabase(
          '${directory.path}/pinwork.db',
        );
        expect(
          (await migrated.rawQuery('PRAGMA foreign_keys')).single.values.single,
          1,
        );
        expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        expect(repo.records.single.who, version == 1 ? '' : draft.who);
        expect(repo.records.single.due, version == 1 ? '' : draft.due);
        expect(repo.records.single.assigned, isEmpty);
        final photoId = original.photos.single.uuid;
        expect(await repo.photoBytes(photoId), bytes);
        await repo.addCompany('New company');
        expect(repo.records, isEmpty);
        expect(await repo.photoBytes(photoId), isNull);
        await expectLater(repo.delete(original), throwsStateError);
        await repo.save(draft: draft..title = 'New task');
        await backend.close();

        backend = SqliteBackend(dataDirectory: directory);
        addTearDown(() => backend.close());
        repo = Repository(backend, defaultConfig);
        await repo.init();
        expect(repo.organization, 'New company');
        expect(repo.records.single.title, 'New task');
        await repo.selectCompany(Record.originalCompany);
        expect(repo.records.single.uuid, original.uuid);
        expect(await repo.photoBytes(photoId, thumb: true), bytes);
      },
      skip: !(Platform.isWindows || Platform.isLinux),
    );
  }

  test(
    'a code collision rolls back single and bulk writes and preserves photos',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pinwork-collision-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final backend = SqliteBackend(dataDirectory: directory);
      final repo = Repository(backend, defaultConfig);
      await repo.init();
      addTearDown(backend.close);
      final draft = RecordDraft(
        type: 'task',
        status: 'Čeká',
        priority: 'Střední',
      )..title = 'Original';
      final bytes = Uint8List.fromList([1, 2]);
      final first = await repo.save(
        draft: draft,
        newPhotos: [PreparedPhoto(bytes, bytes)],
      );
      final second = await repo.save(draft: draft..title = 'Second');
      final clash = Record.fromMap({
        ...first.toMap(),
        'code': second.localCode,
      });
      final another = Record.fromMap({...first.toMap(), 'uuid': 'new-id'});
      final edit = Record.fromMap({...first.toMap(), 'title': 'Uncommitted'});
      await expectLater(
        backend.commitRecords('', [RecordChange(first, clash)], photos: []),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        backend.commitRecords('', [RecordChange(first, edit), RecordChange(null, another)]),
        throwsA(isA<DatabaseException>()),
      );
      final records = await backend.loadRecords();
      expect(
        {for (final r in records) r.uuid: r.title},
        {first.uuid: 'Original', second.uuid: 'Second'},
      );
      expect((await backend.loadPhotos()).single.recordUuid, first.uuid);
      expect(await backend.readPhoto(first.photos.single.uuid), bytes);
    },
    skip: !(Platform.isWindows || Platform.isLinux),
  );

  test('A migrated company continues its old numbers, even across languages and deletion', () async {
    final directory = await Directory.systemTemp.createTemp('pinwork-codes-');
    addTearDown(() => directory.delete(recursive: true));
    var backend = SqliteBackend(dataDirectory: directory);
    var repo = Repository(backend, defaultConfig);
    await repo.init();
    await repo.addCompany('Pobočka');
    final draft = RecordDraft(type: 'defect', status: 'Čeká', priority: 'Střední')
      ..title = 'Kontrola dveří';
    final original = await repo.save(draft: draft);
    final year = original.createdAt.toLocal().year;
    await repo.delete(original);
    await backend.close();

    final old = await databaseFactoryFfi.openDatabase('${directory.path}/pinwork.db');
    await old.execute('DROP INDEX records_company_code');
    await old.execute('CREATE UNIQUE INDEX legacy_code ON records(code)');
    await old.update('records', {'code': 'ISS-$year-0027'}, where: 'uuid=?', whereArgs: [original.uuid]);
    await old.delete('sequences');
    await old.setVersion(3);
    await old.close();

    backend = SqliteBackend(dataDirectory: directory);
    addTearDown(backend.close);
    repo = Repository(backend, defaultConfig);
    await repo.init();
    expect(repo.records, isEmpty);
    final record = await repo.save(draft: draft);
    expect(record.code, 'Pobočka-ZAVADA-$year-0028');
    await repo.setOrganization('Sever');
    expect(repo.byUuid(record.uuid)!.code, 'Sever-ZAVADA-$year-0028');
    expect((await repo.save(existing: record, draft: draft)).code, 'Sever-ZAVADA-$year-0028');
    await repo.addCompany('Jih');
    expect((await repo.save(draft: draft)).code, 'Jih-ZAVADA-$year-0001');
  }, skip: !(Platform.isWindows || Platform.isLinux));

  test('Optional task time determines ordering and overdue status', () async {
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    final draft = RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = 'Personal task'
      ..due = '2028-02-29';
    final allDay = await repo.save(draft: draft);
    draft.due = '2028-02-29T09:30';
    final timed = await repo.save(draft: draft);
    expect(timed.who, isEmpty);
    expect(RecordDraft.from(timed).due, draft.due);
    expect(repo.compareDue(timed, allDay), lessThan(0));
    expect(repo.isOverdue(timed, DateTime(2028, 2, 29, 9, 29)), isFalse);
    expect(repo.isOverdue(timed, DateTime(2028, 2, 29, 9, 31)), isTrue);
    expect(repo.isOverdue(allDay, DateTime(2028, 2, 29, 23, 59)), isFalse);
    expect(repo.isOverdue(allDay, DateTime(2028, 3, 1)), isTrue);
    draft.due = '2028-02-29T24:01';
    await expectLater(repo.save(draft: draft), throwsA(isA<ValidationError>()));
  });

  test('A failed photo write cleans up the entire new batch', () async {
    final backend = _FailSecondPhoto();
    final repo = Repository(backend, defaultConfig);
    await repo.init();
    final draft = RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = 'Example';
    final photo = PreparedPhoto(Uint8List(1), Uint8List(1));
    await expectLater(
      repo.save(draft: draft, newPhotos: [photo, photo]),
      throwsA(isA<FileSystemException>()),
    );
    expect(await backend.loadRecords(), isEmpty);
    for (final id in backend.attempted) {
      expect(await backend.readPhoto(id), isNull);
      expect(await backend.readPhoto(id, thumb: true), isNull);
    }
    expect(
      (await repo.save(draft: draft, newPhotos: [photo])).photos,
      hasLength(1),
    );
  });
  test(
    'SQLite retains photos, settings, codes and edits across restarts',
    () async {
      final directory = await Directory.systemTemp.createTemp('pinwork-test-');
      addTearDown(() => directory.delete(recursive: true));
      var backend = SqliteBackend(dataDirectory: directory);
      var repo = Repository(backend, defaultConfig);
      await repo.init();
      addTearDown(() => backend.close());

      final input = img.encodePng(img.Image(width: 1700, height: 850));
      final photo = (await preparePhoto(input))!;
      expect(img.decodeJpg(photo.full)!.width, 1600);
      expect(img.decodeJpg(photo.thumb)!.width, 400);
      expect(await preparePhoto(Uint8List(0)), isNull);
      final draft =
          RecordDraft(type: 'defect', status: 'Čeká', priority: 'Střední')
            ..title = 'Závada'
            ..due = '2027-02-29';
      await expectLater(
        repo.save(draft: draft),
        throwsA(isA<ValidationError>()),
      );
      draft.due = '2028-02-29';
      final record = await repo.save(draft: draft, newPhotos: [photo]);
      final id = record.photos.single.uuid;
      await repo.setLanguage('en');
      expect(await repo.setStatusMany([record], 'Hotovo'), 1);
      await backend.close();
      backend = SqliteBackend(dataDirectory: directory);
      repo = Repository(backend, defaultConfig);
      await repo.init();
      final restored = repo.records.single;
      expect(restored.status, 'Hotovo');
      expect(restored.due, '2028-02-29');
      expect(restored.photos.single.uuid, id);
      expect(await repo.photoBytes(id), photo.full);
      expect(await repo.photoBytes(id, thumb: true), photo.thumb);
      final edited = await repo.save(
        existing: restored,
        draft: RecordDraft.from(restored)..title = 'Opraveno',
        removedPhotos: {id},
      );
      expect(edited.photos, isEmpty);
      expect(edited.code, restored.code);
      await repo.delete(edited);
      expect(repo.records, isEmpty);
      expect(
        (await repo.save(draft: draft)).code,
        'ISS-${record.createdAt.toLocal().year}-0002',
      );
    },
    skip: !(Platform.isWindows || Platform.isLinux),
  );
}

class _FailSecondPhoto extends MemoryBackend {
  final attempted = <String>[];

  @override
  Future<void> writePhotoFiles(String uuid, PreparedPhoto photo) async {
    attempted.add(uuid);
    await super.writePhotoFiles(uuid, photo);
    if (attempted.length == 2) throw const FileSystemException('Write failed');
  }
}
