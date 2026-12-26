import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';

void main() {
  testWidgets('Evidence filters issues by status and defaults to pending', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    final titles = ['Kapající kohoutek', 'Oprava kliky', 'Výměna žárovky'];
    final statuses = ['Čeká', 'V řešení', 'Hotovo'];
    for (var i = 0; i < statuses.length; i++) {
      await repo.save(
        draft: RecordDraft(
          type: 'defect',
          status: statuses[i],
          priority: 'Střední',
        )..title = titles[i],
      );
    }
    await tester.pumpWidget(PinworkApp(repo: repo));
    await tester.tap(find.text('Evidence'));
    await tester.pumpAndSettle();

    Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
    expect(chip('Nehotové'), findsNothing);
    expect(tester.widget<ChoiceChip>(chip('Čeká')).selected, isTrue);
    for (final filter in [...statuses, 'Vše']) {
      await tester.tap(chip(filter));
      await tester.pumpAndSettle();
      for (var i = 0; i < titles.length; i++) {
        final visible = filter == 'Vše' || statuses[i] == filter;
        expect(find.text(titles[i]), visible ? findsOneWidget : findsNothing);
      }
    }
    await repo.setLanguage('en');
    await tester.pumpAndSettle();
    expect(chip('Open'), findsNothing);
    for (final label in ['Pending', 'In progress', 'Done', 'All']) {
      expect(chip(label), findsOneWidget);
    }
  });

  testWidgets('Settings creates workspaces and the switcher matches its button width', (tester) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    await tester.pumpWidget(PinworkApp(repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nastavení'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Přidat firmu'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Druhá firma');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Přidat firmu'));
    await tester.pumpAndSettle();
    expect(repo.organization, 'Druhá firma');
    final trigger = find.widgetWithText(OutlinedButton, 'Druhá firma');
    final triggerRect = tester.getRect(trigger);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final item = find.widgetWithText(MenuItemButton, 'Moje firma');
    expect(find.widgetWithText(MenuItemButton, 'Přidat firmu'), findsOneWidget);
    final panel = find.ancestor(of: item, matching: find.byType(Material)).first;
    expect(tester.getRect(panel).width, triggerRect.width);
    expect(tester.getRect(panel).left, triggerRect.left);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(repo.organization, isEmpty);
  });

  for (final fixedDate in [true, false]) {
    testWidgets('Issue repair deadline accepts a calendar date or preset ($fixedDate)', (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = Repository(MemoryBackend(), defaultConfig);
      await repo.init();
      await repo.setLanguage('en');
      await tester.pumpWidget(PinworkApp(repo: repo));
      await tester.tap(find.text('New record'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New issue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Leak');
      final deadline = find.descendant(
        of: find.byWidgetPredicate((w) => w is InputDecorator && w.decoration.labelText == 'Repair deadline'),
        matching: find.byType(DropdownButton<String>),
      );
      Future<void> choose(String label) async {
        await tester.ensureVisible(deadline);
        await tester.tap(deadline);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }
      await choose('Within a week');
      await choose('Choose a calendar date');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      if (!fixedDate) await choose('Within a week');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final record = repo.records.single;
      expect(record.term, fixedDate ? '' : 'Do týdne');
      expect(record.due, fixedDate ? isoDay(DateTime.now()) : '');
    });
  }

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
    await expectLater(first.setOrganization('  '), throwsA(isA<ValidationError>()));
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
      Finder field(String label) => find.byWidgetPredicate(
        (widget) => widget is InputDecorator && widget.decoration.labelText == label,
      );
      final priority = field('Priority');
      expect(tester.getSize(priority).width, tester.getSize(field('Location')).width);
      await tester.ensureVisible(priority);
      await tester.tap(priority);
      await tester.pumpAndSettle();
      await tester.tap(find.text('High').last);
      await tester.pumpAndSettle();
      final dueDate = find.widgetWithText(InkWell, 'Due date').first;
      await tester.ensureVisible(dueDate);
      await tester.tap(dueDate);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final dueTime = find.widgetWithText(InkWell, 'Due time (optional)').first;
      await tester.ensureVisible(dueTime);
      await tester.tap(dueTime);
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repo.records.single.title, 'Úkol');
      expect(repo.records.single.priority, 'Vysoká');
      expect(repo.records.single.type, 'task');
      expect(repo.records.single.who, isEmpty);
      expect(repo.records.single.due, matches(RegExp(r'T\d{2}:\d{2}$')));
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
