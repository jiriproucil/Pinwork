import 'dart:convert';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_sqlite.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const fixture = String.fromEnvironment('WINDOWS_BACKUP');
  testWidgets('Restores a v1 ZIP written on Windows', (tester) async {
    final root = await Directory.systemTemp.createTemp('pinwork-interop-');
    addTearDown(() => root.delete(recursive: true));
    final file = File(p.join(root.path, 'Windows.zip'));
    await file.writeAsBytes(base64Decode(fixture));
    final db = SqliteBackend(dataDirectory: root);
    final repo = Repository(db, defaultConfig);
    await repo.init();
    addTearDown(db.close);
    await repo.restoreBackup(file.path);
    expect(repo.companies.values, unorderedEquals(['Dílna', 'Pobočka']));
    expect(repo.organization, 'Pobočka');
    expect(repo.records.single.title, 'Kontrola vrat');
    final id = repo.records.single.photos.single.uuid;
    expect(img.decodeJpg((await repo.photoBytes(id))!)!.width, 8);
    expect(img.decodeJpg((await repo.photoBytes(id, thumb: true))!)!.width, 2);
  }, skip: fixture.isEmpty);
  testWidgets('The desktop app saves and restores a ZIP using native storage', (
    tester,
  ) async {
    final root = await Directory.systemTemp.createTemp('pinwork-native-');
    addTearDown(() => root.delete(recursive: true));
    final source = SqliteBackend(
      dataDirectory: Directory(p.join(root.path, 'source')),
    );
    final target = SqliteBackend(
      dataDirectory: Directory(p.join(root.path, 'target')),
    );
    final original = Repository(source, defaultConfig);
    final restored = Repository(target, defaultConfig);
    await original.init();
    addTearDown(source.close);
    await restored.init();
    addTearDown(target.close);
    await original.addCompany('Pobočka');
    final photo = PreparedPhoto(
      img.encodeJpg(img.Image(width: 8, height: 8)),
      img.encodeJpg(img.Image(width: 2, height: 2)),
    );
    final record = await original.save(
      draft: RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
        ..title = 'Kontrola vrat',
      newPhotos: [photo],
    );
    final path = p.join(root.path, 'Přenos.zip');
    final selector = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = _SelectZip(path);
    addTearDown(() => FileSelectorPlatform.instance = selector);
    Future<void> settings(Repository repo) async {
      await tester.pumpWidget(PinworkApp(key: UniqueKey(), repo: repo));
      await tester.pumpAndSettle();
      if (find.byType(DrawerButton).evaluate().isNotEmpty) {
        await tester.tap(find.byType(DrawerButton));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Nastavení'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) async {
      final button = find.text(label).last;
      await Scrollable.ensureVisible(tester.element(button), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await source.createBackup(path);
    await settings(original);
    await tap('Vytvořit zálohu'); // Replace an existing ZIP.
    expect(find.text('Záloha byla uložena.'), findsOneWidget);
    await settings(restored);
    await tap('Obnovit ze zálohy');
    await tap('Zpět');
    expect(restored.records, isEmpty);
    await tap('Obnovit ze zálohy');
    await tap('Obnovit ze zálohy');
    expect(find.text('Data byla obnovena.'), findsOneWidget);
    expect(restored.organization, 'Pobočka');
    expect(restored.records.single.uuid, record.uuid);
    expect(await restored.photoBytes(record.photos.single.uuid), photo.full);
    expect(
      await restored.photoBytes(record.photos.single.uuid, thumb: true),
      photo.thumb,
    );
  });
}

class _SelectZip extends FileSelectorPlatform {
  _SelectZip(this.path);
  final String path;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => FileSaveLocation(path);

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile(path);
}
