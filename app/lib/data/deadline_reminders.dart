import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';
import 'repository.dart';

bool get supportsDeadlineReminders =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS);

const _channel = MethodChannel('cz.pinwork/deadlines');
const _ledger = 'scheduledDeadlines';

class DeadlineReminders {
  DeadlineReminders(this.repo, {this.clock = DateTime.now});

  final Repository repo;
  final DateTime Function() clock;
  Future<void>? _running;
  bool _dirty = false;

  Future<void> refresh() {
    _dirty = true;
    return _running ??= _drain();
  }

  Future<void> _drain() async {
    try {
      while (_dirty) {
        _dirty = false;
        try {
          await repo.backend.withReminderLock(_sync);
        } catch (error, stack) {
          debugPrint('Deadline reminders: $error\n$stack');
          repo.reminderIssue.value = 'Upozornění se nepodařilo aktualizovat.';
        }
      }
    } finally {
      _running = null;
    }
  }

  Future<void> _sync() async {
    final db = repo.backend;
    final previous = await db.readSetting(_ledger);
    final accepted = previous == null
        ? <String, int>{}
        : Map<String, int>.from(jsonDecode(previous) as Map);
    final enabled = await db.readSetting('deadlineReminders') != 'false';
    final now = clock();
    final today = DateTime(now.year, now.month, now.day);
    final wanted = <_Reminder>[];
    if (enabled) {
      final en = await db.readSetting('language') == 'en';
      final companies = await db.loadCompanies();
      companies[Record.originalCompany] =
          await db.readSetting('organization') ?? repo.config.orgName;
      for (final record in await db.loadRecords()) {
        if (record.deletedAt != null || !repo.isOpen(record)) continue;
        final due = repo.dueKey(record);
        if (due.length != 10 && due.length != 16) continue;
        final timed = due.length == 16;
        final at = DateTime.tryParse(timed ? due : '${due}T09:00');
        if (at == null || at.isBefore(today)) continue;
        final title = [
          en ? 'Due today' : 'Termín dnes',
          if (timed) due.substring(11),
          if ((companies[record.companyId] ?? '').isNotEmpty)
            companies[record.companyId]!,
        ].join(' · ');
        final prefix = companyCodePrefix(companies, record.companyId, en ? 'en' : 'cs');
        wanted.add(_Reminder(record.uuid, at, title, '$prefix${record.localCode} · ${record.title}'));
      }
    }
    if (wanted.isEmpty && previous == null) {
      repo.reminderIssue.value = null;
      return;
    }

    final scheduled = await _channel.invokeListMethod<String>('pending');
    if (scheduled == null) {
      repo.reminderIssue.value = 'Upozornění se nepodařilo aktualizovat.';
      return;
    }
    final pending = scheduled.toSet();
    final keep = {for (final r in wanted) r.id};
    final cancel = pending.difference(keep);
    if (cancel.isNotEmpty) {
      await _channel.invokeMethod<void>('cancel', cancel.toList());
    }
    final allowed =
        wanted.isEmpty ||
        await _channel.invokeMethod<bool>('authorize') == true;
    var failed = false;
    // Remember only accepted occurrences. A dismissed banner must not reappear
    // after restart, editing its title, or switching companies.
    final next = <String, int>{
      for (final e in accepted.entries)
        if (e.value >= today.millisecondsSinceEpoch &&
            e.value <= now.millisecondsSinceEpoch)
          e.key: e.value,
    };
    wanted.sort((a, b) => a.at.compareTo(b.at));
    for (final r in wanted) {
      final ms = r.at.millisecondsSinceEpoch;
      if (pending.contains(r.id) ||
          (accepted[r.recordId] == ms && !r.at.isAfter(clock()))) {
        next[r.recordId] = ms;
        continue;
      }
      if (!allowed) continue;
      try {
        await _channel.invokeMethod<void>('put', {
          'id': r.id,
          'at': ms,
          'title': r.title,
          'body': r.body,
        });
        next[r.recordId] = ms;
      } on PlatformException catch (error) {
        failed = true;
        debugPrint('Deadline reminder: ${error.code} ${error.message}');
      }
    }
    if (!mapEquals(accepted, next) || previous == null) {
      await db.writeSetting(_ledger, jsonEncode(next));
    }
    repo.reminderIssue.value = !allowed
        ? 'Povolte oznámení pro Pinwork v nastavení systému.'
        : failed
        ? 'Upozornění se nepodařilo aktualizovat.'
        : null;
  }
}

class _Reminder {
  _Reminder(this.recordId, this.at, this.title, this.body);
  final String recordId;
  final DateTime at;
  final String title;
  final String body;
  // A change to the time or displayed content replaces the OS request.
  late final id = const Uuid()
      .v5(
        'fb664e67-bfa4-44dc-a162-dcf541faa263',
        jsonEncode([recordId, at.millisecondsSinceEpoch, title, body]),
      )
      .replaceAll('-', '');
}

class DeadlineReminderHost extends StatefulWidget {
  const DeadlineReminderHost({
    super.key,
    required this.repo,
    required this.child,
  });
  final Repository repo;
  final Widget child;

  @override
  State<DeadlineReminderHost> createState() => _DeadlineReminderHostState();
}

class _DeadlineReminderHostState extends State<DeadlineReminderHost> {
  late final service = DeadlineReminders(widget.repo);
  late final AppLifecycleListener lifecycle;
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    widget.repo.refreshReminders = service.refresh;
    lifecycle = AppLifecycleListener(onResume: service.refresh);
    timer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => service.refresh(),
    );
    unawaited(service.refresh());
  }

  @override
  void dispose() {
    widget.repo.refreshReminders = null;
    timer.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
