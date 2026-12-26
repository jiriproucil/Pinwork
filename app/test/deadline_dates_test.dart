import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/date_validation.dart';
import 'package:pinwork/data/deadline_reminders.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/main.dart';
import 'package:pinwork/ui/common.dart';
import 'package:pinwork/ui/dashboard.dart';
import 'package:pinwork/ui/record_form.dart';

class _ClockRepo extends Repository {
  _ClockRepo() : super(MemoryBackend(), defaultConfig);

  DateTime now = DateTime(2027, 3, 1, 8, 59, 30);

  @override
  bool isOverdue(Record r, [DateTime? at]) => super.isOverdue(r, at ?? now);
}

RecordDraft _task(String due) =>
    RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
      ..title = 'Kontrola'
      ..due = due;

void main() {
  test('dates use exact calendar values, with time only on tasks', () {
    expect(isValidDay('2028-02-29'), isTrue);
    for (final invalid in [
      '',
      '2027-02-29',
      '2028-02-30T09:00',
      '2028-03-01 09:00',
      '2028-03-01T24:00',
      '2028-03-01T12:60',
      '2028-03-01T12:30Z',
    ]) {
      expect(isValidDue(invalid, allowTime: true), isFalse, reason: invalid);
    }
    expect(isValidDue('2028-02-29T23:59', allowTime: true), isTrue);
    expect(isValidDue('2028-02-29T23:59', allowTime: false), isFalse);
  });

  test('a local DST gap is rejected on entry but remains portable', () async {
    const due = '2027-03-28T02:30';
    // Test runners in other time zones may have a valid local 02:30.
    final exists = DateTime(2027, 3, 28, 2, 30).hour == 2;
    expect(isValidDue(due, allowTime: true, checkLocalTime: false), isTrue);
    expect(isValidDue(due, allowTime: true), exists);
    final repo = _ClockRepo();
    await repo.init();
    if (exists) {
      expect((await repo.save(draft: _task(due))).due, due);
    } else {
      await expectLater(
        repo.save(draft: _task(due)),
        throwsA(isA<ValidationError>()),
      );
      expect(repo.records, isEmpty);
    }
  });

  testWidgets('open overview updates on a clock tick without OS reminders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _ClockRepo();
    await repo.init();
    await repo.setRemindersEnabled(false);
    await repo.save(draft: _task('2027-03-01T09:00'));
    await tester.pumpWidget(
      DeadlineReminderHost(
        repo: repo,
        child: PinworkApp(repo: repo),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Termín:'), findsOneWidget);
    repo.now = repo.now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Po termínu:'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a malformed saved date is not moved to another calendar day', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = MemoryBackend();
    final repo = Repository(db, defaultConfig);
    await repo.init();
    final task = await repo.save(draft: _task(''));
    const invalid = '2028-02-30';
    await db.saveRecord(
      Record.fromMap({...task.toMap(), 'due': invalid}),
      const [],
    );
    final reopened = Repository(db, defaultConfig);
    await reopened.init();
    await tester.pumpWidget(PinworkApp(repo: reopened));
    await tester.pumpAndSettle();
    expect(find.text('Kontrola'), findsOneWidget);
    expect(find.text('Neplatný termín.'), findsOneWidget);
    await tester.tap(find.text('Termíny'));
    await tester.pumpAndSettle();
    expect(find.text('Žádné naplánované termíny.'), findsOneWidget);
    expect(reopened.records.single.due, invalid);
    expect(formatDay(invalid), invalid);
    final context = tester.element(find.byType(DeadlinesPage));
    openForm(
      context,
      type: reopened.config.type('task'),
      existing: reopened.records.single,
    );
    await tester.pumpAndSettle();
    final field = find.byType(DateField);
    await tester.ensureVisible(field);
    expect(find.text(invalid), findsOneWidget);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Uložit'));
    await tester.pumpAndSettle();
    expect(reopened.records.single.due, isoDay(DateTime.now()));
  });

  for (final language in ['cs', 'en']) {
    testWidgets('schedule and task form show the full year in $language', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _ClockRepo();
      await repo.init();
      await repo.setLanguage(language);
      final r = await repo.save(draft: _task('2032-03-01T10:30'));
      await tester.pumpWidget(PinworkApp(repo: repo));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(RecordRow).first);
      expect(formatDay('2027-03-01', context), contains('2027'));
      expect(formatDay('2032-03-01', context), contains('2032'));
      expect(find.textContaining('2032'), findsWidgets);
      openForm(context, type: repo.config.type('task'), existing: r);
      await tester.pumpAndSettle();
      final field = find.byType(DateField);
      await tester.ensureVisible(field);
      expect(
        find.descendant(of: field, matching: find.textContaining('2032')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
