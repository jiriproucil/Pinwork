import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend.dart';
import 'package:pinwork/data/backend_sqlite.dart';
import 'package:pinwork/data/desktop_backup.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final photo = PreparedPhoto(
    img.encodeJpg(img.Image(width: 32, height: 24)),
    img.encodeJpg(img.Image(width: 8, height: 6)),
  );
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
      await source.setOrganization('Dílna');
      final original = await source.save(draft: draft, newPhotos: [photo]);
      final id = original.photos.single.uuid;
      await source.addCompany('Sklad');
      final second = await source.save(draft: draft..title = 'Řemen');
      expect(second.code, 'Sklad-${original.localCode}');
      expect(
        source.codePattern(defaultConfig.type('task')),
        'Sklad-UKOL-YYYY-0001',
      );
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
      final generation = await localDb.profileGeneration();
      await expectLater(target.restoreBackup(zip.path), throwsA(anything));
      expect(await localDb.profileGeneration(), generation);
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
        target.createBackup(beforeRestore.path),
        target.restoreBackup(zip.path),
      ]);
      final previous = ZipDecoder().decodeBytes(
        await beforeRestore.readAsBytes(),
      );
      final displacedId = displaced.photos.single.uuid;
      expect(previous.findFile('photos/$displacedId.jpg')!.content, photo.full);
      expect(
        previous.findFile('photos/${displacedId}_t.jpg')!.content,
        photo.thumb,
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        final before = await localDb.profileGeneration();
        await target.restoreBackup(zip.path);
        expect(await localDb.profileGeneration(), isNot(before));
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
      expect(
        (await target.save(draft: draft)).code,
        'Dílna-TASK-${original.createdAt.toLocal().year}-0002',
      );

      // Reconstruct a missing counter from records and preserve a higher
      // reserved counter even if there is no corresponding record yet.
      final year = original.createdAt.toLocal().year;
      manifest['sequences'] = [
        {
          'prefix': defaultConfig.type('task').sequenceFor(second.companyId),
          'year': year,
          'last': 7,
        },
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

  group('Backup integrity', () {
    late Directory root;
    late SqliteBackend db;
    late Repository repo;
    late File zip;
    final draft = RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = 'Kontrola skladu'
      ..due = '2028-02-29T14:30';

    setUp(() async {
      root = await Directory.systemTemp.createTemp('pinwork-integrity-');
      addTearDown(() => root.delete(recursive: true));
      db = SqliteBackend(dataDirectory: root);
      repo = Repository(db, defaultConfig);
      await repo.init();
      addTearDown(db.close);
      zip = File(p.join(root.path, 'original.zip'));
    });

    Future<void> changeZip(void Function(Archive, dynamic) mutate) async {
      final archive = ZipDecoder().decodeBytes(
        await zip.readAsBytes(),
        verify: true,
      );
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('pinwork.json')!.content),
      );
      mutate(archive, manifest);
      archive.add(ArchiveFile.string('pinwork.json', jsonEncode(manifest)));
      await zip.writeAsBytes(ZipEncoder().encode(archive));
    }

    test('invalid fields never replace the local profile', () async {
      final saved = await repo.save(draft: draft);
      await db.createBackup(zip.path);
      final original = await zip.readAsBytes();
      await repo.save(draft: draft);
      final generation = await db.profileGeneration();
      for (final (key, value) in [
        ('title', null),
        ('title', '  '),
        ('uuid', ''),
        ('due', '2026-12-10T12:XX'),
        ('due', '2026-02-30'),
        ('assigned', '2026-02-29'),
        ('type', 'unknown'),
        ('priority', 'unknown'),
        ('status', 'Schváleno'),
        ('term', 'unknown'),
        ('created_at', '2026-02-30T00:00:00Z'),
        ('updated_at', 'not-a-date'),
        ('company_id', 'missing'),
      ]) {
        await zip.writeAsBytes(original);
        await changeZip((_, m) => m['records'].single[key] = value);
        await expectLater(
          repo.restoreBackup(zip.path),
          throwsA(
            isA<BackupRecordException>().having(
              (e) => e.recordCode,
              'code',
              saved.code,
            ),
          ),
          reason: key,
        );
        expect(await db.loadRecords(), hasLength(2));
        expect(await db.profileGeneration(), generation);
      }
      await zip.writeAsBytes(original);
      await changeZip((_, m) {
        expect(m['version'], 1);
        m['records'].single.remove('company_id');
        m['records'].single.remove('assigned');
      });
      await repo.restoreBackup(zip.path);
      expect(repo.records.single.due, draft.due);
      expect(repo.records.single.companyId, Record.originalCompany);
    });

    test('an unreadable counter cannot replace a restorable backup', () async {
      await repo.save(draft: draft);
      await db.createBackup(zip.path);
      final original = await zip.readAsBytes();
      final sql = await databaseFactoryFfi.openDatabase(
        p.join(root.path, 'pinwork.db'),
      );
      // SQLite's INTEGER affinity permits a text value in a damaged profile.
      await sql.update('sequences', {'last': 'unknown'});
      await expectLater(
        db.createBackup(zip.path),
        throwsA(isA<FormatException>()),
      );
      expect(await zip.readAsBytes(), original);
      await repo.restoreBackup(zip.path);
      expect((await repo.save(draft: draft)).code, endsWith('-0002'));
    });

    test('invalid numbering in a ZIP leaves the profile intact', () async {
      await db.createBackup(zip.path);
      final saved = await repo.save(draft: draft);
      final generation = await db.profileGeneration();
      await changeZip((_, m) {
        m['sequences'].add({
          'prefix': defaultConfig.type('task').sequenceKey,
          'year': saved.createdAt.toLocal().year,
          'last': -2,
        });
      });
      await expectLater(
        repo.restoreBackup(zip.path),
        throwsA(isA<FormatException>()),
      );
      expect(await db.profileGeneration(), generation);
      expect((await db.loadRecords()).single.uuid, saved.uuid);
    });

    test('records missing a company fail full and partial export', () async {
      await repo.save(draft: draft);
      await db.createBackup(zip.path);
      final original = await zip.readAsBytes();
      final sql = await databaseFactoryFfi.openDatabase(
        p.join(root.path, 'pinwork.db'),
      );
      await sql.update('records', {'company_id': 'missing'});
      await expectLater(
        db.createBackup(zip.path),
        throwsA(isA<BackupRecordException>()),
      );
      expect(await zip.readAsBytes(), original);
      final recovery = File(p.join(root.path, 'recovery.zip'));
      await expectLater(
        db.createRecoveryBackup(recovery.path),
        throwsA(isA<BackupRecordException>()),
      );
      expect(await recovery.exists(), isFalse);
    });

    test(
      'case-only UUID changes keep both files through the next backup',
      () async {
        final saved = await repo.save(draft: draft, newPhotos: [photo]);
        final id = saved.photos.single.uuid;
        await db.createBackup(zip.path);
        await changeZip((archive, m) {
          m['photos'].single['uuid'] = id.toUpperCase();
          for (final suffix in ['.jpg', '_t.jpg']) {
            final entry = archive.findFile('photos/$id$suffix')!;
            final bytes = entry.content;
            archive.removeFile(entry);
            archive.add(
              ArchiveFile.bytes('photos/${id.toUpperCase()}$suffix', bytes),
            );
          }
        });
        await repo.restoreBackup(zip.path);
        final restored = repo.records.single.photos.single.uuid;
        expect(restored, id);
        expect(await db.readPhoto(restored), photo.full);
        expect(await db.readPhoto(restored, thumb: true), photo.thumb);
        await db.createBackup(zip.path);
      },
    );

    test(
      'a corrupt JPEG or thumbnail in a valid ZIP aborts before restore',
      () async {
        final saved = await repo.save(draft: draft, newPhotos: [photo]);
        final id = saved.photos.single.uuid;
        await db.createBackup(zip.path);
        final original = await zip.readAsBytes();
        await repo.save(draft: draft);
        for (final suffix in ['.jpg', '_t.jpg']) {
          await zip.writeAsBytes(original);
          await changeZip((archive, _) {
            archive.add(
              ArchiveFile.bytes('photos/$id$suffix', [0xff, 0xd8, 0xff, 0xd9]),
            );
          });
          await expectLater(
            repo.restoreBackup(zip.path),
            throwsA(
              isA<BackupPhotoException>().having(
                (e) => e.recordCode,
                'code',
                saved.code,
              ),
            ),
          );
          expect(await db.loadRecords(), hasLength(2));
          expect(await db.readPhoto(id), photo.full);
          expect(await db.readPhoto(id, thumb: true), photo.thumb);
        }
      },
    );

    test(
      'a JPEG with a frame but no image scan is not a usable photo',
      () async {
        final saved = await repo.save(draft: draft, newPhotos: [photo, photo]);
        final id = saved.photos.first.uuid;
        await db.createBackup(zip.path);
        final original = await zip.readAsBytes();
        // Remove the start of scan and everything following it, keeping the
        // frame header and end-of-image marker. A lenient decoder fills zeros.
        final scan = latin1.decode(photo.full).indexOf('\xff\xda');
        expect(scan, greaterThan(0));
        final noScan = [...photo.full.take(scan), 0xff, 0xd9];
        await File(p.join(root.path, 'photos', '$id.jpg')).writeAsBytes(noScan);
        final rejected = throwsA(isA<BackupPhotoException>());
        await expectLater(db.createBackup(zip.path), rejected);
        expect(await zip.readAsBytes(), original);
        final recovery = File(p.join(root.path, 'recovery.zip'));
        expect(await db.createRecoveryBackup(recovery.path), 1);
        await changeZip((archive, _) {
          archive.add(ArchiveFile.bytes('photos/$id.jpg', noScan));
        });
        await expectLater(repo.restoreBackup(zip.path), rejected);
        expect(await db.loadPhotos(), hasLength(2));
        await repo.restoreBackup(recovery.path);
        expect(repo.records.single.photos.single.uuid, saved.photos.last.uuid);
      },
    );

    test(
      'recovery saves only intact pairs to a separate restorable ZIP',
      () async {
        final saved = await repo.save(
          draft: draft,
          newPhotos: [photo, photo, photo],
        );
        await db.createBackup(zip.path);
        final original = await zip.readAsBytes();
        final ids = saved.photos.map((p) => p.uuid).toList();
        await File(p.join(root.path, 'photos', '${ids[0]}.jpg'))
            .writeAsBytes(photo.full.take(10).toList());
        await File(p.join(root.path, 'photos', '${ids[1]}_t.jpg')).delete();
        await expectLater(
          db.createBackup(zip.path),
          throwsA(
            isA<BackupPhotoException>().having(
              (e) => e.recordCode,
              'code',
              saved.code,
            ),
          ),
        );
        await expectLater(
          db.createRecoveryBackup(zip.path),
          throwsA(isA<FileSystemException>()),
        );
        expect(await zip.readAsBytes(), original);
        final recovery = File(p.join(root.path, 'recovery.zip'));
        expect(await db.createRecoveryBackup(recovery.path), 2);
        expect(await db.loadPhotos(), hasLength(3));
        final archive = ZipDecoder().decodeBytes(
          await recovery.readAsBytes(),
          verify: true,
        );
        expect(
          archive.files.map((file) => file.name),
          unorderedEquals([
            'pinwork.json',
            'photos/${ids[2]}.jpg',
            'photos/${ids[2]}_t.jpg',
          ]),
        );
        await repo.restoreBackup(recovery.path);
        expect(repo.records.single.photos.single.uuid, ids[2]);
        expect(await db.readPhoto(ids[2]), photo.full);
        expect(await db.readPhoto(ids[2], thumb: true), photo.thumb);
      },
    );
  }, skip: !(Platform.isWindows || Platform.isLinux));

  test(
    'the SQL snapshot ends before ZIP encoding and excludes later writes',
    () async {
      final root = await Directory.systemTemp.createTemp('pinwork-snapshot-');
      addTearDown(() => root.delete(recursive: true));
      final backend = SqliteBackend(dataDirectory: root);
      final repo = Repository(backend, defaultConfig);
      await repo.init();
      addTearDown(backend.close);
      final draft = RecordDraft(
        type: 'task',
        status: 'Čeká',
        priority: 'Střední',
      )..title = 'Before snapshot';
      await repo.save(draft: draft);
      final db = await databaseFactoryFfi.openDatabase(
        p.join(root.path, 'pinwork.db'),
      );
      final observed = _AfterTransaction(db, () async {
        final stage = root.listSync().whereType<Directory>().singleWhere(
          (dir) => p.basename(dir.path).startsWith('.pinwork-'),
        );
        expect(stage.listSync(), isEmpty);
        await repo.save(draft: draft..title = 'After snapshot');
      });
      final zip = File(p.join(root.path, 'snapshot.zip'));
      await DesktopBackup(
        observed,
        Directory(p.join(root.path, 'photos')),
      ).create(zip.path);
      expect(repo.records, hasLength(2));
      final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('pinwork.json')!.content),
      );
      expect(manifest['version'], 1);
      expect(manifest['records'].single['title'], 'Before snapshot');
    },
    skip: !(Platform.isWindows || Platform.isLinux),
  );
}

class _AfterTransaction implements Database {
  _AfterTransaction(this.db, this.afterCommit);
  final Database db;
  final Future<void> Function() afterCommit;

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction) action, {
    bool? exclusive,
  }) async {
    final result = await db.transaction(action, exclusive: exclusive);
    await afterCommit();
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
