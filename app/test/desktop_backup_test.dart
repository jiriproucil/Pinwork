import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_sqlite.dart';
import 'package:pinwork/data/desktop_backup.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'A portable ZIP restores all workspaces, files, settings and numbering',
    () async {
      final root = await Directory.systemTemp.createTemp('pinwork-transfer-');
      addTearDown(() => root.delete(recursive: true));
      Future<Repository> open(String name) async {
        final backend = SqliteBackend(
          dataDirectory: Directory(p.join(root.path, name)),
        );
        final repo = Repository(backend, defaultConfig);
        await repo.init();
        addTearDown(backend.close);
        return repo;
      }

      final source = await open('source');
      final target = await open('target');
      final db = source.backend as SqliteBackend;
      final localDb = target.backend as SqliteBackend;
      final localDevice = await localDb.deviceId();
      final zip = File(p.join(root.path, 'Přenos dat.zip'));
      final draft = RecordDraft(
        type: 'task',
        status: 'Čeká',
        priority: 'Střední',
      )..title = 'Čerpadlo';
      final photo = PreparedPhoto(
        Uint8List.fromList([1, 2, 3]),
        Uint8List.fromList([4, 5]),
      );
      await source.setOrganization('Dílna');
      final original = await source.save(draft: draft, newPhotos: [photo]);
      final id = original.photos.single.uuid;
      await source.addCompany('Sklad');
      final second = await source.save(draft: draft..title = 'Řemen');
      expect(second.code, 'Sklad-${original.localCode}');
      expect(source.codePattern(defaultConfig.type('task')), 'Sklad-UKOL-YYYY-0001');
      await source.setAppearance('dark');
      await source.setLanguage('en');
      await source.setRemindersEnabled(false);
      await source.saveReportFields({'location'});
      await db.writeSetting('scheduledDeadlines', '{"source":1}');
      await target.addCompany('Firma před obnovou');
      final displaced = await target.save(draft: draft, newPhotos: [photo]);
      await localDb.writeSetting('scheduledDeadlines', '{"local":2}');
      await db.createBackup(zip.path);

      final valid = await zip.readAsBytes();
      final archive = ZipDecoder().decodeBytes(valid, verify: true);
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('pinwork.json')!.content),
      ) as Map<String, dynamic>;
      expect(manifest['version'], 2);
      expect(original.localCode, second.localCode);
      expect(manifest['settings'], isNot(contains('scheduledDeadlines')));
      expect(archive.findFile('photos/$id.jpg')!.content, photo.full);
      // A database constraint failure occurs after staging the photo files.
      final duplicate = {
        ...manifest,
        'records': [...manifest['records'], manifest['records'].first],
      };
      archive.add(ArchiveFile.string('pinwork.json', jsonEncode(duplicate)));
      await zip.writeAsBytes(ZipEncoder().encode(archive));
      await expectLater(target.restoreBackup(zip.path), throwsA(anything));
      expect(target.organization, 'Firma před obnovou');
      expect((await localDb.loadRecords()).single.uuid, displaced.uuid);
      expect(await localDb.readPhoto(displaced.photos.single.uuid), photo.full);
      expect(await localDb.readPhoto(id), isNull);

      await zip.writeAsBytes(valid.sublist(0, valid.length ~/ 2));
      await expectLater(target.restoreBackup(zip.path), throwsA(anything));
      expect((await localDb.loadRecords()).single.uuid, displaced.uuid);

      await zip.writeAsBytes(valid);
      // Start a backup just before a restore that will remove its only photo.
      final beforeRestore = File(p.join(root.path, 'before-restore.zip'));
      await Future.wait([
        localDb.createBackup(beforeRestore.path),
        target.restoreBackup(zip.path),
      ]);
      final previous = ZipDecoder().decodeBytes(await beforeRestore.readAsBytes());
      final displacedId = displaced.photos.single.uuid;
      expect(previous.findFile('photos/$displacedId.jpg')!.content, photo.full);
      expect(previous.findFile('photos/${displacedId}_t.jpg')!.content, photo.thumb);
      for (var attempt = 0; attempt < 2; attempt++) {
        await target.restoreBackup(zip.path);
        expect(target.companies.values, unorderedEquals(['Dílna', 'Sklad']));
        expect(target.organization, 'Sklad');
        expect(target.records.single.uuid, second.uuid);
        expect(target.appearance, 'dark');
        expect(target.language, 'en');
        expect(target.remindersEnabled, false);
        expect(target.reportFields, {'location'});
        expect(await localDb.deviceId(), localDevice);
        expect(await localDb.readSetting('scheduledDeadlines'), '{"local":2}');
        await target.selectCompany(Record.originalCompany);
        expect(target.records.single.code, 'Dílna-${original.localCode}');
        expect(await target.photoBytes(id), photo.full);
        expect(await target.photoBytes(id, thumb: true), photo.thumb);
      }
      expect(await localDb.readPhoto(displaced.photos.single.uuid), isNull);
      expect((await target.save(draft: draft)).code, 'Dílna-TASK-${original.createdAt.toLocal().year}-0002');

      // Reconstruct a missing counter from records and preserve a higher
      // reserved counter even if there is no corresponding record yet.
      final year = original.createdAt.toLocal().year;
      manifest['sequences'] = [
        {'prefix': defaultConfig.type('task').sequenceFor(second.companyId), 'year': year, 'last': 7},
      ];
      archive.add(ArchiveFile.string('pinwork.json', jsonEncode(manifest)));
      await zip.writeAsBytes(ZipEncoder().encode(archive));
      await target.restoreBackup(zip.path);
      expect((await target.save(draft: draft)).code, 'Sklad-TASK-$year-0008');
      await target.selectCompany(Record.originalCompany);
      expect((await target.save(draft: draft)).code, 'Dílna-TASK-$year-0002');

      // An incomplete source must not overwrite a previously saved backup.
      await zip.writeAsBytes(valid);
      await db.discardPhotoFiles(id);
      await expectLater(db.createBackup(zip.path), throwsA(anything));
      expect(await zip.readAsBytes(), valid);
    },
    skip: !(Platform.isWindows || Platform.isLinux),
  );

  test('the SQL snapshot ends before ZIP encoding and excludes later writes', () async {
    final root = await Directory.systemTemp.createTemp('pinwork-snapshot-');
    addTearDown(() => root.delete(recursive: true));
    final backend = SqliteBackend(dataDirectory: root);
    final repo = Repository(backend, defaultConfig);
    await repo.init();
    addTearDown(backend.close);
    final draft = RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = 'Before snapshot';
    await repo.save(draft: draft);
    final db = await databaseFactoryFfi.openDatabase(p.join(root.path, 'pinwork.db'));
    final observed = _AfterTransaction(db, () async {
      final stage = root.listSync().whereType<Directory>().singleWhere(
        (dir) => p.basename(dir.path).startsWith('.pinwork-'),
      );
      expect(stage.listSync(), isEmpty);
      await repo.save(draft: draft..title = 'After snapshot');
    });
    final zip = File(p.join(root.path, 'snapshot.zip'));
    await DesktopBackup(observed, Directory(p.join(root.path, 'photos'))).create(zip.path);
    expect(repo.records, hasLength(2));
    final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
    final manifest = jsonDecode(utf8.decode(archive.findFile('pinwork.json')!.content));
    expect(manifest['version'], 1);
    expect(manifest['records'].single['title'], 'Before snapshot');
  }, skip: !(Platform.isWindows || Platform.isLinux));
}

class _AfterTransaction implements Database {
  _AfterTransaction(this.db, this.afterCommit);
  final Database db;
  final Future<void> Function() afterCommit;

  @override
  Future<T> transaction<T>(Future<T> Function(Transaction) action, {bool? exclusive}) async {
    final result = await db.transaction(action, exclusive: exclusive);
    await afterCommit();
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
