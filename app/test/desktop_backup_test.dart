import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_sqlite.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';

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
      );
      expect(manifest['settings'], isNot(contains('scheduledDeadlines')));
      expect(archive.findFile('photos/$id.jpg')!.content, photo.full);
      // A database constraint failure occurs after staging the photo files.
      manifest['records'].add(manifest['records'].first);
      archive.add(ArchiveFile.string('pinwork.json', jsonEncode(manifest)));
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

      // An incomplete source must not overwrite a previously saved backup.
      await db.discardPhotoFiles(id);
      await expectLater(db.createBackup(zip.path), throwsA(anything));
      expect(await zip.readAsBytes(), valid);
    },
    skip: !(Platform.isWindows || Platform.isLinux),
  );
}
