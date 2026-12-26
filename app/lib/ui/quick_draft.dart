import 'package:flutter/widgets.dart' show StringCharacters;

import '../core/config.dart';
import '../core/l10n.dart';
import '../core/search.dart';
import '../data/date_validation.dart';
import '../data/models.dart';
import '../data/repository.dart';

/// Returns null for a search or a different command. A recognized command
/// either produces a complete draft or reports an error without saving it.
RecordDraft? quickDraft(AppConfig config, String input) {
  final line = input.trim();
  final command = RegExp(r'^/[^\s|]+').stringMatch(line);
  if (command == null) return null;
  final id = switch (normalizeSearch(command)) {
    '/ukol' || '/task' => 'task',
    '/zavada' || '/issue' => 'defect',
    '/napad' || '/idea' => 'idea',
    _ => null,
  };
  if (id == null) return null;
  final type = config.type(id);
  if (type.id != id) throw ValidationError('Záznam obsahuje neplatné údaje.');

  final parts = line.substring(command.length).split('|');
  final title = parts.first.trim();
  if (title.isEmpty) throw ValidationError('Vyplňte název.');
  final fields = {'Název': title};
  for (final part in parts.skip(1)) {
    final separator = part.indexOf('=');
    final name = separator < 0 ? '' : part.substring(0, separator).trim();
    final value = part.substring(separator + 1).trim();
    if (name.isEmpty || value.isEmpty) {
      throw ValidationError('Za oddělovačem | zadejte pole=hodnota.');
    }
    final key = switch (normalizeSearch(name)) {
      'kdo' || 'assignee' => 'Kdo',
      'termin' || 'due' => 'Termín',
      'priorita' || 'priority' => 'Priorita',
      'lokalita' || 'location' => 'Lokalita',
      'popis' || 'description' => 'Popis',
      'poznamka' || 'notes' => 'Poznámka',
      _ => throw ValidationError('Neznámé pole příkazu.'),
    };
    if (fields.containsKey(key)) {
      throw ValidationError('Každé pole zadejte jen jednou.');
    }
    if ((key == 'Kdo' && !type.has(RecordField.who)) ||
        (key == 'Termín' && !type.has(RecordField.due))) {
      throw ValidationError('Tento typ záznamu zadané pole nepodporuje.');
    }
    fields[key] = value;
  }

  final due = fields['Termín']?.replaceFirst(' ', 'T') ?? '';
  if (due.isNotEmpty && !isValidDue(due, allowTime: id == 'task')) {
    throw ValidationError('Neplatný termín.');
  }
  final priority = normalizeSearch(fields['Priorita'] ?? type.defaultPriority);
  final selected = config.priorities
      .where(
        (p) =>
            normalizeSearch(p.name) == priority ||
            normalizeSearch(english[p.name] ?? '') == priority,
      )
      .firstOrNull;
  if (selected == null) throw ValidationError('Neplatná priorita.');

  String text(String key, int limit, {bool multiline = false}) {
    final value = (fields[key] ?? '').replaceAll('\r\n', '\n');
    if (RegExp(r'[\x00-\x09\x0B-\x1F\x7F]').hasMatch(value) ||
        (!multiline && value.contains('\n'))) {
      throw ValidationError('Záznam obsahuje neplatné údaje.');
    }
    if (value.characters.length > limit) {
      throw ValidationError('$key: text je příliš dlouhý (max. $limit znaků).');
    }
    return value;
  }

  return RecordDraft(
      type: id,
      status: type.statuses.first.name,
      priority: selected.name,
    )
    ..title = text('Název', Limits.title)
    ..who = text('Kdo', Limits.who)
    ..due = due
    ..location = text('Lokalita', Limits.location)
    ..description = text('Popis', Limits.description, multiline: true)
    ..note = text('Poznámka', Limits.note, multiline: true);
}
