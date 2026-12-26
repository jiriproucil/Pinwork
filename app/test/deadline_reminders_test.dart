import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/backend_memory.dart';
import 'package:pinwork/data/deadline_reminders.dart';
import 'package:pinwork/data/models.dart';
import 'package:pinwork/data/repository.dart';

class _FailedLedgerBackend extends MemoryBackend {
  @override
  Future<void> writeSetting(String key, String value) async {
    if (key == 'scheduledDeadlines') throw StateError('Failed ledger write');
    await super.writeSetting(key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cz.pinwork/deadlines');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DateTime now;
  late Repository repo;
  late DeadlineReminders service;
  late bool allowed;
  late bool failPut;
  late bool pendingUnavailable;
  late Duration cancelDelay;
  final pending = <String, Map>{};
  final delivered = <Map>[];

  RecordDraft draft(String due) =>
      RecordDraft(type: 'task', status: 'Čeká', priority: 'Střední')
        ..title = 'A&B <oprava>'
        ..due = due;

  setUp(() async {
    now = DateTime(2028, 2, 29, 10);
    repo = Repository(MemoryBackend(), defaultConfig);
    await repo.init();
    allowed = true;
    failPut = false;
    pendingUnavailable = false;
    cancelDelay = Duration.zero;
    pending.clear();
    delivered.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'authorize':
          return allowed;
        case 'pending':
          return pendingUnavailable ? null : pending.keys.toList();
        case 'cancel':
          for (final id in call.arguments as List) {
            pending.remove(id);
          }
          now = now.add(cancelDelay);
          return null;
        case 'put':
          if (failPut) throw PlatformException(code: 'queue');
          final args = call.arguments as Map;
          if ((args['at'] as int) > now.millisecondsSinceEpoch) {
            pending[args['id'] as String] = args;
          } else {
            delivered.add(args);
          }
          return null;
        default:
          throw StateError(call.method);
      }
    });
    service = DeadlineReminders(repo, clock: () => now);
    repo.refreshReminders = service.refresh;
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'today is delivered once across restart and changes to its text',
    () async {
      await repo.setOrganization('Servis');
      await repo.save(draft: draft(''));
      await repo.save(draft: draft('2028-02-28'));
      final r = await repo.save(draft: draft('2028-02-29'));
      expect(delivered.single['title'], 'Termín dnes · Servis');
      expect(delivered.single['body'], contains('A&B <oprava>'));
      expect(
        delivered.single['at'],
        DateTime(2028, 2, 29, 9).millisecondsSinceEpoch,
      );
      final reopened = Repository(repo.backend, defaultConfig);
      await reopened.init();
      await DeadlineReminders(reopened, clock: () => now).refresh();
      await repo.setLanguage('en');
      await repo.setRemindersEnabled(false);
      await repo.setRemindersEnabled(true);
      await repo.save(
        existing: r,
        draft: RecordDraft.from(r)..title = 'Edited',
      );
      expect(delivered, hasLength(1));
      await repo.save(
        existing: repo.byUuid(r.uuid)!,
        draft: draft('2028-02-29T11:45'),
      );
      expect(pending.values.single['title'], 'Due today · 11:45 · Servis');
      // Simulate OS delivery while the app is closed.
      pending.clear();
      now = DateTime(2028, 2, 29, 12);
      await service.refresh();
      expect(delivered, hasLength(1));
    },
  );

  test('reschedules across companies and cancels on completion, deletion or disable', () async {
    final a = await repo.save(draft: draft('2028-03-01'));
    final oldId = pending.keys.single;
    await repo.save(existing: a, draft: draft('2028-03-02'));
    expect(pending, hasLength(1));
    expect(pending.containsKey(oldId), isFalse);
    await repo.addCompany('B');
    final b = await repo.save(draft: draft('2028-03-01T11:30'));
    expect(
      pending.values.any((r) => r['title'] == 'Termín dnes · 11:30 · B'),
      isTrue,
    );
    expect(pending, hasLength(2));
    await repo.setStatusMany([b], 'Hotovo');
    expect(pending, hasLength(1));
    await repo.setRemindersEnabled(false);
    expect(pending, isEmpty);
    await repo.selectCompany(Record.originalCompany);
    await repo.setRemindersEnabled(true);
    expect(
      pending.values.single['at'],
      DateTime(2028, 3, 2, 9).millisecondsSinceEpoch,
    );
    await repo.delete(repo.byUuid(a.uuid)!);
    expect(pending, isEmpty);
  });

  test(
    'disabling reminders clears the OS queue after a failed first ledger write',
    () async {
      final other = Repository(_FailedLedgerBackend(), defaultConfig);
      await other.init();
      other.refreshReminders = DeadlineReminders(
        other,
        clock: () => now,
      ).refresh;
      await other.save(draft: draft('2028-03-01'));
      expect(other.reminderIssue.value, isNotNull);
      expect(await other.backend.readSetting('scheduledDeadlines'), isNull);
      expect(pending, hasLength(1));
      await other.setRemindersEnabled(false);
      expect(pending, isEmpty);
      expect(other.reminderIssue.value, isNull);
    },
  );

  test('a broken ledger cannot prevent disabling notifications', () async {
    await repo.save(draft: draft('2028-03-01'));
    expect(pending, hasLength(1));
    await repo.backend.writeSetting('scheduledDeadlines', '{"unfinished":');
    await repo.setRemindersEnabled(false);
    expect(pending, isEmpty);
    expect(repo.reminderIssue.value, isNull);
    expect(await repo.backend.readSetting('scheduledDeadlines'), '{}');
  });

  test(
    'a single invalid entry does not discard valid delivery history',
    () async {
      final today = await repo.save(draft: draft('2028-02-29'));
      expect(delivered, hasLength(1));
      await repo.backend.writeSetting(
        'scheduledDeadlines',
        jsonEncode({today.uuid: delivered.single['at'], 'bad': null}),
      );
      final tomorrow = await repo.save(draft: draft('2028-03-01'));
      expect(pending, hasLength(1));
      expect(delivered, hasLength(1));
      expect(repo.reminderIssue.value, isNull);
      expect(
        jsonDecode((await repo.backend.readSetting('scheduledDeadlines'))!),
        {
          today.uuid: delivered.single['at'],
          tomorrow.uuid: pending.values.single['at'],
        },
      );
    },
  );

  test(
    'changing a title across the due minute delivers the replacement once',
    () async {
      now = DateTime(2028, 2, 29, 8, 59, 59);
      final r = await repo.save(draft: draft('2028-02-29T09:00'));
      expect(pending, hasLength(1));
      cancelDelay = const Duration(seconds: 2);
      await repo.save(
        existing: r,
        draft: RecordDraft.from(r)..title = 'Updated',
      );
      await service.refresh();
      expect(pending, isEmpty);
      expect(delivered.single['body'], contains('Updated'));
    },
  );

  test(
    'an unavailable queue leaves the ledger intact and retries on refresh',
    () async {
      final first = await repo.save(draft: draft('2028-03-01'));
      final ledger = await repo.backend.readSetting('scheduledDeadlines');
      final id = pending.keys.single;
      pendingUnavailable = true;
      await repo.delete(first);
      await repo.save(draft: draft('2028-02-29'));
      expect(await repo.backend.readSetting('scheduledDeadlines'), ledger);
      expect(pending.keys, [id]);
      expect(delivered, isEmpty);
      expect(repo.reminderIssue.value, isNotNull);
      pendingUnavailable = false;
      await service.refresh();
      expect(pending, isEmpty);
      expect(delivered, hasLength(1));
      expect(repo.reminderIssue.value, isNull);
    },
  );

  test('legacy local times match the actual notification clock', () async {
    now = DateTime(2027, 3, 27);
    final r = await repo.save(draft: draft(''));
    final legacy = Record.fromMap({...r.toMap(), 'due': '2027-03-28T02:30'});
    await (repo.backend as MemoryBackend).saveRecord(legacy, const []);
    await service.refresh();
    final request = pending.values.single;
    final at = DateTime.fromMillisecondsSinceEpoch(request['at'] as int);
    expect(request['title'], contains(at.toIso8601String().substring(11, 16)));
  });

  test(
    'invalid legacy dates do not silently schedule a different day',
    () async {
      final r = await repo.save(draft: draft(''));
      for (final due in ['2028-02-30', '2028-02-29T24:00']) {
        final legacy = Record.fromMap({...r.toMap(), 'due': due});
        await (repo.backend as MemoryBackend).saveRecord(legacy, const []);
        await service.refresh();
        expect(pending, isEmpty, reason: due);
        expect(delivered, isEmpty, reason: due);
      }
    },
  );

  test('relative deadlines use the same local day as the schedule', () async {
    final r = await repo.save(
      draft: RecordDraft(type: 'defect', status: 'Čeká', priority: 'Střední')
        ..title = 'Repair'
        ..term = 'Do týdne',
    );
    now = DateTime.parse('${repo.dueKey(r)}T08:00');
    await service.refresh();
    expect(
      pending.values.single['at'],
      DateTime(now.year, now.month, now.day, 9).millisecondsSinceEpoch,
    );
    await repo.save(
      existing: r,
      draft: RecordDraft.from(r)..term = 'Plánovaná (dlouhodobá)',
    );
    expect(pending, isEmpty);
  });

  test(
    'retries a denied or failed notification without losing the saved task',
    () async {
      allowed = false;
      await repo.save(draft: draft('2028-02-29T09:45'));
      expect(repo.records, hasLength(1));
      expect(delivered, isEmpty);
      expect(repo.reminderIssue.value, contains('Povolte'));
      allowed = true;
      failPut = true;
      await service.refresh();
      expect(repo.reminderIssue.value, contains('nepodařilo'));
      failPut = false;
      await service.refresh();
      expect(delivered, hasLength(1));
      expect(repo.reminderIssue.value, isNull);
    },
  );
}
