import 'dart:async';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';
import 'package:pinwork/ui/home_page.dart';
import 'package:pinwork/ui/record_form.dart';

Future<void> showApp(WidgetTester tester, Repository repo) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(PinworkApp(repo: repo));
  await tester.pumpAndSettle();
}

RecordDraft task() =>
    RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = 'Kontrola vrat';

void main() {
  testWidgets(
    'a failed preference write restores the selected language or appearance',
    (tester) async {
      final backend = _FailPreferenceWrites();
      final repo = Repository(backend, defaultConfig);
      await repo.init();
      await showApp(tester, repo);
      await tester.tap(find.text('Nastavení'));
      await tester.pumpAndSettle();
      for (final (initial, choice) in [
        ('Čeština', 'English'),
        ('Světlý', 'Tmavý'),
      ]) {
        await tester.tap(find.text(initial));
        await tester.pumpAndSettle();
        await tester.tap(find.text(choice).last);
        await tester.pumpAndSettle();
        expect(find.text(initial).hitTestable(), findsOneWidget);
        expect(find.text(choice).hitTestable(), findsNothing);
      }
      expect(backend.writes, ['language', 'appearance']);
      expect(repo.language, 'cs');
      expect(repo.appearance, 'light');
    },
  );

  testWidgets('backup completion closes its own progress route', (
    tester,
  ) async {
    final backend = _PendingBackup();
    final repo = Repository(backend, defaultConfig);
    await repo.init();
    final previous = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = _SelectBackup();
    addTearDown(() => FileSelectorPlatform.instance = previous);
    await showApp(tester, repo);
    await tester.tap(find.text('Nastavení'));
    await tester.pumpAndSettle();
    final button = find.text('Vytvořit zálohu');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final progress = find.text('Vytvářím zálohu…');
    expect(progress, findsOneWidget);
    final context = tester.element(progress);
    final navigator = Navigator.of(context);
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(title: Text('Další dialog')),
      ),
    );
    await tester.pump();
    backend.finish.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Další dialog'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(progress, findsNothing);
    expect(button, findsOneWidget);
    expect(find.text('Záloha byla uložena.'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('system back waits for an edited record to finish saving', (
    tester,
  ) async {
    final backend = _DelayedRecordSave();
    final repo = Repository(backend, defaultConfig);
    await repo.init();
    final original = await repo.save(draft: task());
    await showApp(tester, repo);
    unawaited(
      openForm(
        tester.element(find.byType(HomePage)),
        type: defaultConfig.type('task'),
        existing: original,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Upraveno');
    backend.waitForSave = Completer<void>();
    await tester.tap(find.text('Uložit'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(RecordFormPage), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    backend.waitForSave!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(RecordFormPage), findsNothing);
    expect(repo.records.single.title, 'Upraveno');
  });

  testWidgets(
    'detail follows the visible photo when earlier or later photos are removed',
    (tester) async {
      final repo = Repository(MemoryBackend(), defaultConfig);
      await repo.init();
      final bytes = img.encodeJpg(img.Image(width: 4, height: 4));
      final original = await repo.save(
        draft: RecordDraft(type: 'defect', status: 'Čeká', priority: 'Střední')
          ..title = 'Dveře',
        newPhotos: List.filled(4, PreparedPhoto(bytes, bytes)),
      );
      await showApp(tester, repo);
      await tester.tap(find.text('Evidence'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dveře'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byIcon(Icons.chevron_right).last);
        await tester.pumpAndSettle();
      }
      expect(find.text('3 / 4'), findsOneWidget);
      final edited = await repo.save(
        existing: original,
        draft: RecordDraft.from(original),
        removedPhotos: {original.photos.first.uuid},
      );
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      await repo.save(
        existing: edited,
        draft: RecordDraft.from(edited),
        removedPhotos: {edited.photos[1].uuid, edited.photos.last.uuid},
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      final pager = tester.widget<PageView>(find.byType(PageView));
      expect(pager.controller!.page, 0);
    },
  );
}

class _FailPreferenceWrites extends MemoryBackend {
  final writes = <String>[];
  @override
  Future<void> writeSetting(String key, String value) async {
    writes.add(key);
    throw StateError('Write failed');
  }
}

class _PendingBackup extends MemoryBackend implements BackupStorage {
  final finish = Completer<void>();
  @override
  Future<void> createBackup(String path) => finish.future;
  @override
  Future<void> restoreBackup(String path) => throw UnimplementedError();
}

class _SelectBackup extends FileSelectorPlatform {
  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => FileSaveLocation('example.zip');
}

class _DelayedRecordSave extends MemoryBackend {
  Completer<void>? waitForSave;
  @override
  Future<void> saveRecord(Record record, List<Photo> photos) async {
    await waitForSave?.future;
    await super.saveRecord(record, photos);
  }
}
