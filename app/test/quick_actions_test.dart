import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';
import 'package:pinwork/ui/record_form.dart';
import 'package:pinwork/ui/report_dialog.dart';

Future<Repository> _show(
  WidgetTester t, {
  String language = 'cs',
  Size size = const Size(1440, 960),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final repo = Repository(MemoryBackend(), defaultConfig);
  await repo.init();
  await repo.setLanguage(language);
  await repo.setOrganization('Dílna');
  await t.pumpWidget(PinworkApp(repo: repo));
  await t.pumpAndSettle();
  return repo;
}

RecordDraft _task(String title) =>
    RecordDraft(type: 'task', priority: 'Střední', status: 'Čeká')
      ..title = title;

Future<void> _key(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool primary = false,
  bool shift = false,
}) async {
  final modifier =
      Theme.of(t.element(find.byType(Scaffold).first)).platform ==
          TargetPlatform.macOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  if (primary) await t.sendKeyDownEvent(modifier);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(key);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (primary) await t.sendKeyUpEvent(modifier);
  await t.pumpAndSettle();
}

Future<void> _panel(WidgetTester t) async {
  await _key(t, LogicalKeyboardKey.keyK, primary: true);
  expect(find.bySemanticsIdentifier('pinwork.quick.input'), findsOneWidget);
}

Future<void> _type(WidgetTester t, String query) async {
  await t.enterText(
    find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
    query,
  );
  await t.pumpAndSettle();
}

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

void main() {
  testWidgets(
    'keyboard preview, discard, save, reopen and edit from detail',
    (t) async {
      final repo = await _show(t);
      await _panel(t);
      await _type(t, '/ukol Oprava vrat | termin=2028-02-29 12:00 | kdo=Jana');
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.bySemanticsIdentifier('pinwork.form.title'), findsOneWidget);
      expect(find.bySemanticsIdentifier('pinwork.form.save'), findsOneWidget);
      expect(repo.records, isEmpty);
      await _key(t, LogicalKeyboardKey.escape);
      expect(find.text('Zahodit změny'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyS, primary: true);
      expect(repo.records, isEmpty);
      await t.tap(find.text('Zahodit změny'));
      await t.pumpAndSettle();
      expect(find.byType(RecordFormPage), findsNothing);
      expect(repo.records, isEmpty);
      await _panel(t);
      await _type(t, '/issue Oprava vrat | assignee=Jana | location=Zahrada');
      await _key(t, LogicalKeyboardKey.enter);
      await _key(t, LogicalKeyboardKey.keyS, primary: true);
      final first = repo.records.single;
      expect(first.type, 'defect');
      expect(first.who, 'Jana');
      expect(first.location, 'Zahrada');
      expect(find.bySemanticsIdentifier('pinwork.detail.edit'), findsOneWidget);
      expect(find.textContaining('Uloženo ${first.code}'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyE, primary: true);
      await t.enterText(find.byType(TextField).first, 'Kontrola vrat');
      await _key(t, LogicalKeyboardKey.keyS, primary: true);
      expect(repo.records.single.title, 'Kontrola vrat');
      expect(repo.records.single.uuid, first.uuid);
      await _key(t, LogicalKeyboardKey.escape);
      await _panel(t);
      await _type(t, 'kontrola');
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.bySemanticsIdentifier('pinwork.detail.code'), findsOneWidget);
    },
    variant: TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'English panel searches all statuses, isolates companies and copies only requested JSON',
    (t) async {
      final repo = await _show(t, language: 'en');
      await repo.save(draft: _task('Other company')..due = '2020-03-01');
      await repo.addCompany('Warehouse');
      await repo.save(
        draft: _task('Brána 1')
          ..due = '2020-03-01'
          ..note = 'Private notes',
      );
      await repo.save(
        draft: _task('Brána 2')
          ..status = 'Hotovo'
          ..due = '2020-03-02',
      );
      await repo.save(draft: _task('Brána 3')..priority = 'Vysoká');
      await t.pumpAndSettle();
      final copies = <Map<String, dynamic>>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copies.add(
            jsonDecode(call.arguments['text'] as String)
                as Map<String, dynamic>,
          );
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _panel(t);
      expect(find.text('/open'), findsOneWidget);
      await _type(t, 'brana');
      expect(find.text('Record count · 3'), findsOneWidget);
      await _type(t, '/open brana');
      expect(find.text('Record count · 2'), findsOneWidget);
      await _type(t, '/po-termínu');
      expect(find.text('Record count · 1'), findsOneWidget);
      expect(copies, isEmpty);
      await _key(t, LogicalKeyboardKey.keyC, primary: true, shift: true);
      expect(copies.single['company'], 'Warehouse');
      expect(copies.single['count'], 1);
      final entry = copies.single['records'].single;
      expect(entry['title'], 'Brána 1');
      expect(entry['overdue'], true);
      expect(entry['notes'], isNull);
      expect(entry['device_id'], isNull);
      expect(find.textContaining('Copied'), findsOneWidget);
      await _type(t, '/otevřené');
      await _key(t, LogicalKeyboardKey.arrowDown);
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.bySemanticsIdentifier('pinwork.detail.copy'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyC, primary: true, shift: true);
      expect(copies, hasLength(2));
      expect(copies.last['records'].single['notes'], 'Private notes');
      expect(copies.last['records'].single['title'], 'Brána 1');
      await _key(t, LogicalKeyboardKey.escape);
      await _panel(t);
      await _type(t, '/overdue Missing');
      await _key(t, LogicalKeyboardKey.keyC, primary: true, shift: true);
      expect(copies.last, {'company': 'Warehouse', 'count': 0, 'records': []});
      await _type(t, '/done Unknown');
      await _key(t, LogicalKeyboardKey.keyC, primary: true, shift: true);
      expect(copies, hasLength(3));
    },
    variant: _windows,
  );

  testWidgets('a stale window cannot copy a changed or deleted record', (
    t,
  ) async {
    final repo = await _show(t);
    final task = await repo.save(draft: _task('Old name'));
    final second = Repository(repo.backend, defaultConfig);
    await second.init();
    await t.pumpAndSettle();
    var copies = 0;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copies++;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _panel(t);
    await _type(t, task.code);
    final changed = await second.save(existing: task, draft: _task('New name'));
    await _key(t, LogicalKeyboardKey.keyC, primary: true, shift: true);
    expect(find.textContaining('Záznam se mezitím změnil'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.enter);
    await second.delete(changed);
    await _key(t, LogicalKeyboardKey.keyC, primary: true, shift: true);
    expect(find.textContaining('Záznam se mezitím změnil'), findsOneWidget);
    expect(copies, 0);
  }, variant: _windows);

  testWidgets(
    'pasting two commands cannot splice them into one title or code',
    (t) async {
      final repo = await _show(t);
      final task = await repo.save(draft: _task('Door'));
      await t.pumpAndSettle();
      await _panel(t);
      await _type(t, '/task First\n/idea Second');
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.byType(RecordFormPage), findsNothing);
      expect(
        find.text('Zadejte jeden příkaz na jednom řádku.'),
        findsOneWidget,
      );
      final splitCode = task.localCode.replaceFirst('-', '-\n');
      await _type(t, '/done $splitCode');
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.byType(RecordFormPage), findsNothing);
      expect(repo.records.single.status, 'Čeká');
    },
    variant: _windows,
  );

  testWidgets(
    'a clock tick keeps the company explicitly selected with arrows',
    (t) async {
      final repo = await _show(t);
      await repo.addCompany('Sklad A');
      await repo.addCompany('Sklad B');
      await repo.selectCompany(Record.originalCompany);
      await t.pumpAndSettle();
      await _panel(t);
      await _type(t, '/firma Sklad');
      await _key(t, LogicalKeyboardKey.arrowDown);
      await _key(t, LogicalKeyboardKey.arrowDown);
      repo.refreshClock();
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.enter);
      expect(repo.organization, 'Sklad B');
    },
    variant: _windows,
  );

  testWidgets('a new overdue result keeps the previously selected record', (
    t,
  ) async {
    final repo = await _show(t);
    final original = await repo.save(draft: _task('Door')..due = '2020-03-01');
    await t.pumpAndSettle();
    await _panel(t);
    await _type(t, '/overdue');
    await repo.save(
      draft: _task('Window')
        ..due = '2020-03-02'
        ..priority = 'Vysoká',
    );
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.enter);
    expect(find.text('Úkol · ${original.code}'), findsOneWidget);
  }, variant: _windows);

  testWidgets('a missing selection is not replaced on the next clock tick', (
    t,
  ) async {
    final repo = await _show(t);
    final chosen = await repo.save(draft: _task('Door')..priority = 'Vysoká');
    await repo.save(draft: _task('Window'));
    await t.pumpAndSettle();
    await _panel(t);
    await _type(t, '/open');
    await repo.delete(chosen);
    await t.pumpAndSettle();
    repo.refreshClock();
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.enter);
    expect(find.bySemanticsIdentifier('pinwork.quick.input'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.enter);
    expect(find.bySemanticsIdentifier('pinwork.detail.title'), findsOneWidget);
  }, variant: _windows);

  testWidgets(
    'company switch gives priority to the exact name and asks on ambiguity',
    (t) async {
      final repo = await _show(t);
      await repo.addCompany('Sklad Brno');
      await repo.addCompany('Sklad');
      await repo.selectCompany(Record.originalCompany);
      await t.pumpAndSettle();
      await _panel(t);
      await _type(t, '/firma Skla');
      await _key(t, LogicalKeyboardKey.enter);
      expect(repo.organization, 'Dílna');
      expect(find.textContaining('Vyberte firmu'), findsOneWidget);
      await _type(t, '/company Sklad');
      await _key(t, LogicalKeyboardKey.enter);
      expect(repo.organization, 'Sklad');
      await _panel(t);
      await _type(t, '/firma Skla');
      await _key(t, LogicalKeyboardKey.arrowDown);
      await _key(t, LogicalKeyboardKey.enter);
      expect(repo.organization, 'Sklad Brno');
    },
    variant: _windows,
  );

  testWidgets(
    'completion needs an exact current company code and preserves photos',
    (t) async {
      final repo = await _show(t);
      final other = await repo.save(draft: _task('Unrelated'));
      await repo.addCompany('Sklad');
      final jpeg = img.encodeJpg(img.Image(width: 2, height: 2));
      final task = await repo.save(
        draft: _task('Door')..note = 'Notes',
        newPhotos: [PreparedPhoto(jpeg, jpeg)],
      );
      expect(task.localCode, other.localCode);
      await t.pumpAndSettle();
      await _panel(t);
      for (final value in [
        'Door',
        '${task.localCode}0',
        'Dílna-${other.localCode}',
      ]) {
        await _type(t, '/hotovo $value');
        await _key(t, LogicalKeyboardKey.enter);
        expect(find.textContaining('Zadejte přesný kód'), findsOneWidget);
        expect(repo.records.single.status, 'Čeká');
      }
      await _type(t, '/hotovo ${task.code}');
      await _key(t, LogicalKeyboardKey.enter);
      expect(repo.records.single.status, 'Čeká');
      await _key(t, LogicalKeyboardKey.keyS, primary: true);
      final saved = repo.records.single;
      expect(saved.status, 'Hotovo');
      expect(saved.uuid, task.uuid);
      expect(saved.note, 'Notes');
      expect(saved.photos.single.uuid, task.photos.single.uuid);
      expect(await repo.photoBytes(saved.photos.single.uuid), jpeg);
      await _key(t, LogicalKeyboardKey.escape);
      await _panel(t);
      await _type(t, '/done ${task.localCode}');
      expect(find.text('Záznam je už uzavřený.'), findsOneWidget);
      await _type(t, '/firma Dilna');
      await _key(t, LogicalKeyboardKey.enter);
      expect(repo.records.single.uuid, other.uuid);
      expect(repo.records.single.status, 'Čeká');
      await _panel(t);
      await _type(t, '/otevrene');
      expect(find.text('Počet záznamů · 1'), findsOneWidget);
    },
    variant: _windows,
  );

  testWidgets(
    'a changed workspace invalidates panel and an external edit cannot be overwritten',
    (t) async {
      final repo = await _show(t);
      await repo.addCompany('B');
      final task = await repo.save(draft: _task('First title'));
      final second = Repository(repo.backend, defaultConfig);
      await second.init();
      await t.pumpAndSettle();
      await _panel(t);
      await _type(t, '/hotovo ${task.localCode}');
      await repo.selectCompany(Record.originalCompany);
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.textContaining('Firma nebo data'), findsOneWidget);
      expect(find.byType(RecordFormPage), findsNothing);
      await _key(t, LogicalKeyboardKey.escape);
      await repo.selectCompany(task.companyId);
      await t.pumpAndSettle();
      await _panel(t);
      await _type(t, '/hotovo ${task.localCode}');
      await _key(t, LogicalKeyboardKey.enter);
      await second.save(existing: task, draft: _task('Concurrent edit'));
      await _key(t, LogicalKeyboardKey.keyS, primary: true);
      expect(find.textContaining('Záznam se mezitím změnil'), findsWidgets);
      expect(find.byType(RecordFormPage), findsOneWidget);
      expect(repo.records.single.title, 'Concurrent edit');
      expect(repo.records.single.status, 'Čeká');
    },
    variant: _windows,
  );

  testWidgets(
    'navigation, report, shortcuts in gallery and compact command hints',
    (t) async {
      final repo = await _show(t, size: const Size(540, 480));
      await repo.save(draft: _task('Check'));
      await t.pumpAndSettle();
      await _key(t, LogicalKeyboardKey.digit2, primary: true);
      await t.tap(find.byType(TextField));
      await _panel(t);
      await _key(t, LogicalKeyboardKey.arrowDown);
      await _key(t, LogicalKeyboardKey.arrowDown);
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('/ukol '), findsOneWidget);
      await _type(t, '/ukol Test | kdy=zitra');
      expect(find.text('Neznámé pole příkazu.'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.escape);
      await _key(t, LogicalKeyboardKey.keyN, primary: true);
      expect(find.byType(SimpleDialog), findsOneWidget);
      await _key(t, LogicalKeyboardKey.escape);
      await _key(t, LogicalKeyboardKey.keyP, primary: true);
      expect(find.byType(ReportDialog), findsOneWidget);
    },
    variant: _windows,
  );
}
