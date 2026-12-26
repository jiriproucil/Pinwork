import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/report/pdf_report.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('PDF refuses a record edited or deleted in a second window', () async {
    final db = MemoryBackend();
    final first = Repository(db, defaultConfig);
    final other = Repository(db, defaultConfig);
    await first.init();
    final original = await first.save(
      draft: RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
        ..title = 'Kontrola vrat',
    );
    await other.init();
    final edited = await other.save(
      existing: original,
      draft: RecordDraft.from(original)..title = 'Kontrola brány',
    );
    Future<Uint8List> export(Record r) =>
        buildReport(first, [r], {ReportField.title}, {}, DateTime(2026));
    await expectLater(export(original), throwsA(isA<StorageConflict>()));
    await other.delete(edited);
    await expectLater(export(edited), throwsA(isA<StorageConflict>()));
  });

  test('a broken photo does not prevent printing the other photos', () async {
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    final broken = Uint8List.fromList([0xff, 0xd8, 0xff]);
    final valid = img.encodeJpg(img.Image(width: 8, height: 6));
    final record = await repo.save(
      draft: RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
        ..title = 'Kontrola vrat',
      newPhotos: [PreparedPhoto(broken, broken), PreparedPhoto(valid, valid)],
    );
    final bytes = await buildReport(
      repo,
      [record],
      {ReportField.title, ReportField.photos},
      {},
      DateTime(2026),
    );
    expect(
      RegExp(r'/Subtype\s*/Image\b').allMatches(latin1.decode(bytes)),
      hasLength(1),
    );
    expect(await repo.photoBytes(record.photos.first.uuid), broken);
  });

  test('PDF cannot combine a heading with another company’s records', () async {
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    final task = await repo.save(
      draft: RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
        ..title = 'First',
    );
    await repo.addCompany('Other');
    await expectLater(
      buildReport(
        repo,
        [task],
        {ReportField.company, ReportField.title},
        {},
        DateTime(2026),
      ),
      throwsA(isA<ValidationError>()),
    );
  });

  for (final rotated in [false, true]) {
    test(
      'PDF strips GPS and author without changing local JPEG (rotated=$rotated)',
      () async {
        final repo = Repository(MemoryBackend(), defaultConfig);
        await repo.init();
        const marker = 'PrivateMetadataExample';
        final source = img.Image(width: 48, height: 24);
        source.exif.imageIfd.copyright = marker;
        if (rotated) source.exif.imageIfd.orientation = 6;
        source.exif.gpsIfd
          ..gpsLatitudeRef = 'N'
          ..gpsLatitude = 48
          ..gpsLongitudeRef = 'E'
          ..gpsLongitude = 14;
        final jpeg = img.encodeJpg(source);
        final original = Uint8List.fromList(jpeg);
        expect(img.decodeJpgExif(jpeg)!.gpsIfd.gpsLatitude, 48);
        final task = await repo.save(
          draft: RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
            ..title = 'Check',
          newPhotos: [PreparedPhoto(jpeg, jpeg)],
        );
        final bytes = await buildReport(
          repo,
          [task],
          {ReportField.photos},
          {},
          DateTime(2026),
        );
        final raw = latin1.decode(bytes);
        expect(raw, isNot(contains(marker)));
        final start = raw.indexOf('\xff\xd8\xff');
        expect(start, greaterThan(0));
        final end = raw.indexOf('\xff\xd9', start);
        expect(end, greaterThan(start));
        final exported = bytes.sublist(start, end + 2);
        expect(img.decodeJpgExif(exported), isNull);
        final result = img.decodeJpg(exported)!;
        expect((result.width, result.height), rotated ? (24, 48) : (48, 24));
        expect(await repo.photoBytes(task.photos.single.uuid), original);
      },
    );
  }
  test(
    'Report supports selected fields and notes spanning several A4 pages',
    () async {
      final repo = Repository(MemoryBackend(), defaultConfig);
      await repo.init();
      await repo.setOrganization('Dílna U Lípy');
      final issue = await repo.save(
        draft:
            RecordDraft(type: 'defect', status: 'V řešení', priority: 'Vysoká')
              ..title = 'Seřízení dveří do skladu'
              ..location = 'Hala B'
              ..who = 'Jiří Novák'
              ..due = '2026-11-23'
              ..description = 'Dveře při zavírání drhnou o práh. Zkontrolovat panty a seřídit doraz.',
      );
      final task = await repo.save(
        draft: RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
          ..title = 'Převzetí náhradních dílů'
          ..who = 'Eva Malá'
          ..due = '2026-11-24T09:30'
          ..note = 'Při převzetí ověřit počet kusů podle dodacího listu.',
      );
      final date = DateTime(2026, 11, 19);
      final bytes = await buildReport(
        repo,
        [issue, task],
        {
          ReportField.title,
          ReportField.type,
          ReportField.status,
          ReportField.priority,
          ReportField.description,
          ReportField.who,
          ReportField.due,
          ReportField.note,
          ReportField.company,
          ReportField.date,
          ReportField.pages,
          ReportField.location,
        },
        {},
        date,
      );
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      final example = Platform.environment['PINWORK_SAMPLE_PDF'];
      if (example != null) await File(example).writeAsBytes(bytes);
      final long = Record.fromMap({
        ...task.toMap(),
        'note': List.filled(320, 'Příliš žluťoučký kůň.').join('\n'),
      });
      final sheets = await buildReport(
        repo,
        [issue, task],
        {
          ReportField.title,
          ReportField.description,
          ReportField.note,
          ReportField.who,
          ReportField.due,
          ReportField.code,
          ReportField.company,
          ReportField.pages,
          ReportField.signature,
          ReportField.handwrittenNote,
        },
        {},
        date,
        onePerPage: true,
      );
      int pageCount(List<int> pdf) =>
          RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(pdf)).length;
      expect(pageCount(sheets), 2);
      final sheetExample = Platform.environment['PINWORK_SHEET_PDF'];
      if (sheetExample != null) await File(sheetExample).writeAsBytes(sheets);
      expect(
        pageCount(
          await buildReport(
            repo,
            [long],
            ReportField.values.toSet(),
            {},
            date,
            onePerPage: true,
          ),
        ),
        1,
      );
      final multi = await buildReport(
        repo,
        [long],
        {ReportField.note},
        {},
        date,
      );
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(multi)).length,
        greaterThan(1),
      );
    },
  );
  test(
    'Four selected photos fit with all fields; the fifth starts a new sheet',
    () async {
      final repo = Repository(MemoryBackend(), defaultConfig);
      await repo.init();
      await repo.setOrganization('Dílna U Lípy');
      final photos = [
        for (var i = 1; i <= 5; i++)
          img.encodeJpg(
            img.drawString(
              img.fill(
                img.Image(width: 400, height: 300),
                color: img.ColorRgb8(35 + i * 23, 95 + i * 12, 135 + i * 8),
              ),
              'Foto $i',
              font: img.arial48,
              x: 130,
              y: 125,
            ),
          ),
      ];
      final r = await repo.save(
        draft: RecordDraft(type: 'defect', status: 'Hotovo', priority: 'Vysoká')
          ..title = 'Oprava dveří do skladu'
          ..who = 'Jiří Novák'
          ..location = 'Hala B'
          ..assigned = '2026-11-19'
          ..term = 'Do týdne'
          ..due = '2026-11-23'
          ..description = 'Dveře při zavírání drhnou o práh.'
          ..note = 'Po seřízení vyzkoušet zámek.',
        newPhotos: [for (final bytes in photos) PreparedPhoto(bytes, bytes)],
      );
      for (final sheets in [true, false]) {
        for (final count in [4, 5]) {
          final pdf = await buildReport(
            repo,
            [r],
            ReportField.values.toSet(),
            r.photos.skip(count).map((p) => p.uuid).toSet(),
            DateTime(2026, 11, 19),
            onePerPage: sheets,
          );
          final raw = latin1.decode(pdf);
          final pages = RegExp(r'/Type\s*/Page\b').allMatches(raw).length;
          expect(RegExp(r'/Subtype\s*/Image\b').allMatches(raw).length, count);
          if (sheets) expect(pages, count == 4 ? 1 : 2);
          if (count == 5) expect(pages, greaterThanOrEqualTo(2));
          final sample = Platform.environment['PINWORK_GRID_PDF'];
          final continuation = Platform.environment['PINWORK_CONTINUATION_PDF'];
          if (!sheets && count == 5 && continuation != null) {
            await File(continuation).writeAsBytes(pdf);
          }
          if (sheets && count == 4 && sample != null) {
            await File(sample).writeAsBytes(pdf);
          }
        }
      }
    },
  );
}
