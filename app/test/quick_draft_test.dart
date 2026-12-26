import 'package:flutter_test/flutter_test.dart';
import 'package:pinwork/core/config.dart';
import 'package:pinwork/data/repository.dart';
import 'package:pinwork/ui/quick_draft.dart';

void main() {
  test('searches and unrelated commands are left to the caller', () {
    for (final input in [
      '',
      'úkol',
      'vrata | kdo=Jan',
      '/tasks',
      '/úkoly',
      '/hotovo UKOL-2026-0001',
      '/otevrene',
      '/po-terminu',
      '/foo',
    ]) {
      expect(quickDraft(defaultConfig, input), isNull, reason: input);
    }
  });

  test('Czech commands normalize only names and predefined values', () {
    final draft = quickDraft(
      defaultConfig,
      '  /ÚKOL Kontrola vrat | Kdo = Jan Čáp | termín=2026-12-15 09:00 '
      '| priorita=VYSOKA | lokalita=Sklad | popis=A=B | poznámka=Řádek 1\r\nŘádek 2 ',
    )!;
    expect(draft.type, 'task');
    expect(draft.title, 'Kontrola vrat');
    expect(draft.status, 'Čeká');
    expect(draft.who, 'Jan Čáp');
    expect(draft.due, '2026-12-15T09:00');
    expect(draft.priority, 'Vysoká');
    expect(draft.location, 'Sklad');
    expect(draft.description, 'A=B');
    expect(draft.note, 'Řádek 1\nŘádek 2');
  });

  test('English commands use the same internal values and defaults', () {
    final draft = quickDraft(
      defaultConfig,
      '/issue Gate | assignee=Pat | due=2028-02-29 | priority=Critical '
      '| location=Yard | description=Broken | notes=Check hinge',
    )!;
    expect(draft.type, 'defect');
    expect(draft.status, 'Čeká');
    expect(draft.who, 'Pat');
    expect(draft.due, '2028-02-29');
    expect(draft.priority, 'Kritická');
    expect(draft.location, 'Yard');
    expect(draft.description, 'Broken');
    expect(draft.note, 'Check hinge');
    for (final command in ['/napad', '/nápad', '/idea']) {
      final idea = quickDraft(defaultConfig, '$command A')!;
      expect(idea.type, 'idea');
      expect(idea.status, 'Nový');
      expect(idea.priority, 'Střední');
    }
    expect(
      quickDraft(defaultConfig, '/task A | priority=low')!.priority,
      'Nízká',
    );
    expect(
      quickDraft(defaultConfig, '/zavada A | priorita=high')!.priority,
      'Vysoká',
    );
    expect(
      quickDraft(defaultConfig, '/závada A | priorita=medium')!.priority,
      'Střední',
    );
  });

  test('invalid fields never silently disappear from a draft', () {
    for (final input in [
      '/ukol',
      '/task | assignee=Pat',
      '/task A |',
      '/task A | notes',
      '/task A | =B',
      '/task A | location= ',
      '/task A | status=Done',
      '/task A | kdo=Jan | ASSIGNEE=Pat',
      '/idea A | due=2027-01-01',
      '/nápad A | kdo=Jan',
      '/task A | priority=urgent',
      '/task A | due=2027-02-29',
      '/task A | due=2027-02-01 24:00',
      '/task A | due=2027-02-01T10:00Z',
      '/zavada A | termin=2027-02-01 09:00',
      '/task A\nB',
      '/task A | notes=Pat\x00Sam',
    ]) {
      expect(
        () => quickDraft(defaultConfig, input),
        throwsA(isA<ValidationError>()),
        reason: input,
      );
    }
  });

  test('field limits count graphemes and reject overflows', () {
    for (final entry in {
      '/ukol ': Limits.title,
      '/ukol A | kdo=': Limits.who,
      '/ukol A | lokalita=': Limits.location,
      '/ukol A | popis=': Limits.description,
      '/ukol A | poznamka=': Limits.note,
    }.entries) {
      final input = '${entry.key}${'👍🏽' * entry.value}';
      expect(quickDraft(defaultConfig, input), isNotNull);
      expect(
        () => quickDraft(defaultConfig, '${input}x'),
        throwsA(isA<ValidationError>()),
      );
    }
  });
}
