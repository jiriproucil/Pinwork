import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_sqlite.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';
import 'package:pinwork/ui/record_form.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Keyboard commands preview and save a task in desktop SQLite', (
    tester,
  ) async {
    final root = await Directory.systemTemp.createTemp('pinwork-commands-');
    addTearDown(() => root.delete(recursive: true));
    final db = SqliteBackend(dataDirectory: root);
    final repo = Repository(db, defaultConfig);
    await repo.init();
    addTearDown(db.close);
    await repo.addCompany('Ukázková dílna');
    await tester.pumpWidget(PinworkApp(repo: repo));
    await tester.pumpAndSettle();

    Future<void> shortcut(LogicalKeyboardKey key) async {
      final modifier = Platform.isMacOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      try {
        await tester.sendKeyEvent(key);
      } finally {
        await tester.sendKeyUpEvent(modifier);
      }
      await tester.pumpAndSettle();
    }

    Future<void> preview(String command) async {
      await shortcut(LogicalKeyboardKey.keyK);
      final field = find.byType(TextField);
      final input = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(input.focusNode.hasFocus, isTrue);
      await tester.enterText(field, command);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(RecordFormPage), findsOneWidget);
      expect(find.text('Kontrola skladu'), findsOneWidget);
    }

    await preview(
      '/ukol Kontrola skladu | kdo=Jana | priorita=vysoka '
      '| termin=2028-01-21 09:00',
    );
    expect(await db.loadRecords(), isEmpty);
    await shortcut(LogicalKeyboardKey.keyS);
    expect(find.byType(RecordFormPage), findsNothing);
    expect(find.text('Upravit'), findsOneWidget);
    expect(find.text('Kontrola skladu').hitTestable(), findsOneWidget);
    final task = repo.records.single;
    expect(task.type, 'task');
    expect(task.status, 'Čeká');
    expect(task.companyId, repo.companyId);

    await shortcut(LogicalKeyboardKey.keyE);
    expect(find.byType(RecordFormPage), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Upravit'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Upravit'), findsNothing);
    await preview('/hotovo ${task.localCode}');
    expect((await db.loadRecords()).single.status, 'Čeká');
    await shortcut(LogicalKeyboardKey.keyS);
    expect(find.text('Upravit'), findsOneWidget);
    expect(repo.records.single.status, 'Hotovo');

    final stored = (await db.loadRecords()).single;
    expect(stored.uuid, task.uuid);
    expect(stored.localCode, task.localCode);
    expect(stored.companyId, task.companyId);
    expect(stored.status, 'Hotovo');
    expect(stored.resolvedAt, isNotNull);
    expect(stored.title, 'Kontrola skladu');
    expect(stored.who, 'Jana');
    expect(stored.priority, 'Vysoká');
    expect(stored.due, '2028-01-21T09:00');
  });
}
