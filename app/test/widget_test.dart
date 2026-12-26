import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';

void main() {
  test('Record codes follow the creation language and share a yearly sequence', () async {
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    for (final (id, legacy, cs, en) in [
      ('defect', 'Z', 'ZAVADA', 'ISS'),
      ('task', 'U', 'UKOL', 'TASK'),
      ('idea', 'N', 'NAPAD', 'IDEA'),
    ]) {
      await repo.backend.nextSeq(legacy, DateTime.now().year);
      final type = defaultConfig.type(id);
      final draft = RecordDraft(type: id, status: type.statuses.first.name,
          priority: type.defaultPriority)..title = 'Example';
      final first = await repo.save(draft: draft);
      final year = first.createdAt.toLocal().year;
      expect(first.code, '$cs-$year-0002');
      await repo.setLanguage('en');
      expect((await repo.save(existing: first, draft: draft)).code, first.code);
      final second = await repo.save(draft: draft);
      expect(second.code, '$en-$year-0003');
      await repo.setLanguage('cs');
      expect((await repo.save(existing: second, draft: draft)).code, second.code);
      expect((await repo.save(draft: draft)).code, '$cs-$year-0004');
    }
  });
  test('Workspace and locale survive repository reopening', () async {
    final backend = MemoryBackend();
    final first = Repository(backend, defaultConfig);
    await first.init();
    await first.setOrganization('Example Ltd');
    await first.setLanguage('en');
    await first.setAppearance('dark');
    final second = Repository(backend, defaultConfig);
    await second.init();
    expect(second.organization, 'Example Ltd');
    expect(second.language, 'en');
    expect(second.appearance, 'dark');
    await expectLater(
      second.setLanguage('de'),
      throwsA(isA<ValidationError>()),
    );
  });
  test(
    'Relative issue deadlines are overdue; completed records are not',
    () async {
      final backend = MemoryBackend();
      final repo = Repository(backend, defaultConfig);
      await repo.init();
      final draft =
          RecordDraft(type: 'defect', status: 'Čeká', priority: 'Střední')
            ..title = 'Leak'
            ..term = 'Do týdne';
      final created = await repo.save(draft: draft);
      final past = Record.fromMap({
        ...created.toMap(),
        'created_at': DateTime.now()
            .subtract(const Duration(days: 9))
            .toUtc()
            .toIso8601String(),
      });
      expect(repo.isOverdue(past), isTrue);
      final done = Record.fromMap({...past.toMap(), 'status': 'Hotovo'});
      expect(repo.isOverdue(done), isFalse);
      final undated = await repo.save(
        draft: RecordDraft(type: 'idea', status: 'Nový', priority: 'Střední')
          ..title = 'Idea',
      );
      expect(repo.isOverdue(undated), isFalse);
    },
  );
  testWidgets(
    'English navigation, create task, save and show user content unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = Repository(MemoryBackend(), defaultConfig);
      await repo.init();
      await repo.setLanguage('en');
      await tester.pumpWidget(PinworkApp(repo: repo));
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsWidgets);
      expect(find.text('Create your first record'), findsOneWidget);
      await tester.tap(find.text('New record'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New task'));
      await tester.pumpAndSettle();
      expect(find.text('Title *'), findsOneWidget);
      expect(find.text('Status'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Úkol');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repo.records.single.title, 'Úkol');
      expect(repo.records.single.type, 'task');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Compact layout and language switching preserve the screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    await tester.pumpWidget(PinworkApp(repo: repo));
    await tester.pumpAndSettle();
    await repo.setLanguage('en');
    await tester.pumpAndSettle();
    expect(find.text('Overview'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Language can be changed in Settings without losing company input', (tester) async {
    tester.view.physicalSize = const Size(1440, 960);tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final repo = Repository(MemoryBackend(), defaultConfig);await repo.init();
    await tester.pumpWidget(PinworkApp(repo: repo));await tester.pumpAndSettle();
    await tester.tap(find.text('Nastavení'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Example Company');
    await tester.tap(find.text('Čeština'));await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);await tester.pumpAndSettle();
    expect(repo.language, 'en');expect(find.text('Save settings'), findsOneWidget);
    await tester.tap(find.text('Save settings'));await tester.pumpAndSettle();
    expect(repo.organization, 'Example Company');expect(tester.takeException(), isNull);
  });

}
