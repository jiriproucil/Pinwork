import 'dart:async';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';
import 'package:pinwork/ui/record_form.dart';
import 'package:pinwork/ui/report_dialog.dart';

class _Delayed extends MemoryBackend {
  Completer<void>? company, save;
  @override
  Future<void> writeSetting(String key, String value) async {
    if (key == 'activeCompany') await company?.future;
    await super.writeSetting(key, value);
  }

  @override
  Future<void> saveRecord(Record r, List<Photo> photos) async {
    await save?.future;
    await super.saveRecord(r, photos);
  }
}

class _BadPhoto extends MemoryBackend
    implements BackupStorage, RecoveryBackupStorage {
  int copies = 0;
  @override
  Future<void> createBackup(String path) async =>
      throw const BackupPhotoException('Z-001');
  @override
  Future<int> createRecoveryBackup(String path) async {
    copies++;
    return 2;
  }

  @override
  Future<void> restoreBackup(String path) => throw UnimplementedError();
}

class _Selector extends FileSelectorPlatform {
  int picks = 0;
  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => FileSaveLocation('example-${++picks}.zip');
}

RecordDraft _task() =>
    RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = 'Check door';
Future<void> _show(
  WidgetTester t,
  Repository r, {
  Size size = const Size(1440, 960),
  Object? error,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(PinworkApp(repo: r, startupError: error));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String label) async {
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'a conflicting deletion preserves the draft and removes its stale detail',
    (t) async {
      final db = MemoryBackend();
      final a = Repository(db, defaultConfig);
      final b = Repository(db, defaultConfig);
      await a.init();
      final record = await a.save(draft: _task());
      await b.init();
      await _show(t, b);
      await _tap(t, 'Check door');
      await _tap(t, 'Upravit');
      await t.enterText(find.byType(TextField).first, 'My draft');
      await a.delete(record);
      await _tap(t, 'Uložit');
      expect(find.text('My draft'), findsOneWidget);
      expect(find.textContaining('Záznam se mezitím změnil'), findsWidgets);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await _tap(t, 'Zahodit změny');
      expect(find.byType(RecordFormPage), findsNothing);
      expect(find.text('Vytvořit první záznam').hitTestable(), findsOneWidget);
      expect(b.records, isEmpty);
    },
  );

  testWidgets('a pending company change blocks creation and export', (t) async {
    final b = _Delayed();
    final r = Repository(b, defaultConfig);
    await r.init();
    await r.setOrganization('Alfa');
    await r.addCompany('Bravo');
    await r.save(draft: _task());
    await _show(t, r);
    b.company = Completer<void>();
    await _tap(t, 'Bravo');
    await _tap(t, 'Alfa');
    expect(r.organization, 'Bravo');
    for (final label in ['PDF report', 'Nový záznam', 'Check door']) {
      expect(find.text(label).hitTestable(), findsNothing);
    }
    b.company!.complete();
    await t.pumpAndSettle();
    expect(r.organization, 'Alfa');
    expect(find.text('Check door'), findsNothing);
    expect(find.text('Nový záznam').hitTestable(), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('stale dialogs refuse to save or export a different workspace', (
    t,
  ) async {
    final r = Repository(MemoryBackend(), defaultConfig);
    await r.init();
    await r.addCompany('Bravo');
    final id = r.companyId;
    await r.save(draft: _task());
    await _show(t, r);
    await _tap(t, 'PDF report');
    await r.selectCompany(Record.originalCompany);
    await t.pumpAndSettle();
    await _tap(t, 'Uložit PDF');
    expect(find.byType(ReportDialog), findsOneWidget);
    expect(find.textContaining('Firma nebo data'), findsWidgets);
    await _tap(t, 'Zavřít');
    await _tap(t, 'Nový záznam');
    await _tap(t, 'Nový úkol');
    await t.enterText(find.byType(TextField).first, 'For Alfa');
    await r.selectCompany(id);
    await t.pumpAndSettle();
    await _tap(t, 'Uložit');
    expect(find.text('For Alfa'), findsOneWidget);
    expect(find.textContaining('Firma nebo data'), findsWidgets);
    expect(r.records.single.title, 'Check door');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'pending save locks editing and restores the fresh form afterwards',
    (t) async {
      final b = _Delayed();
      final r = Repository(b, defaultConfig);
      await r.init();
      await r.setLanguage('en');
      await _show(t, r);
      await _tap(t, 'New record');
      await _tap(t, 'New task');
      expect(find.text('Choose files'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'Check');
      b.save = Completer<void>();
      await t.tap(find.text('Save'));
      await t.pump();
      expect(
        t.widget<TextField>(find.byType(TextField).first).enabled,
        isFalse,
      );
      expect(find.byType(TextField).hitTestable(), findsNothing);
      expect(t.testTextInput.isVisible, isFalse);
      b.save!.complete();
      await t.pumpAndSettle();
      expect(r.records.single.title, 'Check');
      expect(t.widget<TextField>(find.byType(TextField).first).enabled, isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('a pending delete cannot open an editor or pop another dialog', (
    t,
  ) async {
    final b = _Delayed();
    final r = Repository(b, defaultConfig);
    await r.init();
    await r.save(draft: _task());
    await _show(t, r);
    b.save = Completer<void>();
    await _tap(t, 'Check door');
    await _tap(t, 'Smazat');
    await _tap(t, 'Smazat');
    await _tap(t, 'Upravit');
    expect(find.byType(RecordFormPage), findsNothing);
    unawaited(
      showDialog<void>(
        context: t.element(find.text('Upravit')),
        builder: (_) => const AlertDialog(title: Text('Another dialog')),
      ),
    );
    await t.pumpAndSettle();
    b.save!.complete();
    await t.pumpAndSettle();
    expect(find.text('Another dialog'), findsOneWidget);
    expect(r.records, isEmpty);
  });

  testWidgets('closed and filtered lists do not offer a first record', (
    t,
  ) async {
    final r = Repository(MemoryBackend(), defaultConfig);
    await r.init();
    await r.save(
      draft: RecordDraft(type: 'idea', status: 'Zamítnuto', priority: 'Nízká')
        ..title = 'Idea',
    );
    await _show(t, r);
    expect(find.text('Vytvořit první záznam'), findsNothing);
    expect(find.text('Všechny záznamy jsou uzavřené.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(Card, 'Uzavřeno'),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await _tap(t, 'Úkoly');
    expect(find.textContaining('Pro vybraný typ'), findsOneWidget);
  });

  testWidgets(
    'short windows keep Settings reachable and company labels distinct',
    (t) async {
      final r = Repository(MemoryBackend(), defaultConfig);
      await r.init();
      await r.setOrganization('Sklad');
      await r.addCompany('Sklad');
      await r.addCompany('Sklad [1]');
      await _show(t, r, size: const Size(1100, 420));
      expect(t.takeException(), isNull);
      await _tap(t, 'Sklad [1]');
      for (final i in [1, 2, 3]) {
        expect(
          find.widgetWithText(MenuItemButton, 'Sklad [$i]'),
          findsOneWidget,
        );
      }
      await _tap(t, 'Sklad [2]');
      await t.ensureVisible(find.text('Nastavení'));
      await t.pumpAndSettle();
      await _tap(t, 'Nastavení');
      expect(find.text('Vaše pracovní prostředí'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a recovery copy needs confirmation and a second file selection',
    (t) async {
      final b = _BadPhoto();
      final r = Repository(b, defaultConfig);
      await r.init();
      final previous = FileSelectorPlatform.instance;
      final selector = _Selector();
      FileSelectorPlatform.instance = selector;
      addTearDown(() => FileSelectorPlatform.instance = previous);
      await _show(t, r);
      await _tap(t, 'Nastavení');
      await t.ensureVisible(find.text('Vytvořit zálohu'));
      await _tap(t, 'Vytvořit zálohu');
      expect(find.textContaining('Z-001'), findsOneWidget);
      await _tap(t, 'Zpět');
      expect(b.copies, 0);
      await _tap(t, 'Vytvořit zálohu');
      await _tap(t, 'Uložit záchrannou kopii');
      expect(b.copies, 1);
      expect(selector.picks, 3);
      expect(find.textContaining('Vynechané fotografie: 2'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('startup failure uses the system language', (t) async {
    t.binding.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(t.binding.platformDispatcher.clearLocaleTestValue);
    final r = Repository(MemoryBackend(), defaultConfig);
    await _show(t, r, error: StateError('test'));
    expect(find.textContaining('Could not open the database.'), findsOneWidget);
  });
}
