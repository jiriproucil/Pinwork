import 'package:flutter/material.dart';

import '../data/models.dart';

/// Stav záznamu. [isFinal] = koncový stav (hotovo, zamítnuto…) – nepočítá se do „nehotových“.
class StatusDef {
  final String name;
  final Color color;
  final bool isFinal;
  const StatusDef(this.name, this.color, {this.isFinal = false});
}

class PriorityDef {
  final String name;
  final Color color;
  const PriorityDef(this.name, this.color);
}

/// Lhůta (Ihned, Do týdne…). [days] = počet dní od vytvoření, null = bez pevného data.
class TermDef {
  final String name;
  final int? days;
  const TermDef(this.name, this.days);
}

/// Volitelná pole formuláře – každý typ záznamu si vybere, která zobrazí.
enum RecordField {
  term, // lhůta (Ihned / Do týdne / …)
  assigned, // datum předání k řešení
  who, // kdo to má na starost
  due, // pevné datum „termín do“
}

/// Typ záznamu (Závada, Úkol, Nápad, …). Další typ = jen další položka v [AppConfig.types].
class RecordType {
  final String id; // interní klíč, nikdy se nemění
  final String name; // „Závady“ – název záložky
  final String singular; // „Závada“
  final String newLabel; // „Nová závada“
  final String sequenceKey; // Původní klíč číselné řady uložený v databázi.
  final String prefix;
  final String? englishPrefix;
  final IconData icon;
  final Color color;
  final List<StatusDef> statuses;
  final Set<RecordField> fields;
  final String defaultPriority;
  final String titleHint;
  final String termLabel; // „Termín opravy“
  final String assignedLabel; // „Předáno k řešení“

  const RecordType({
    required this.id,
    required this.name,
    required this.singular,
    required this.newLabel,
    required this.prefix,
    required this.sequenceKey,
    this.englishPrefix,
    required this.icon,
    required this.color,
    required this.statuses,
    this.fields = const {},
    this.defaultPriority = 'Střední',
    this.titleHint = '',
    this.termLabel = 'Termín',
    this.assignedLabel = 'Zadáno',
  });

  String prefixFor(String language) =>
      language == 'en' ? (englishPrefix ?? prefix) : prefix;

  String sequenceFor(String companyId) =>
      companyId == Record.originalCompany ? sequenceKey : '$companyId:$sequenceKey';

  bool has(RecordField f) => fields.contains(f);
  StatusDef status(String name) =>
      statuses.firstWhere((s) => s.name == name, orElse: () => statuses.first);
  bool isFinal(String status) =>
      statuses.any((s) => s.name == status && s.isFinal);
}

/// Konfigurace organizace. Pinwork je obecný – každá firma nebo člověk si název, typy, stavy
/// a lhůty nastaví sám (průvodce prvním spuštěním / Nastavení). Tady je jen výchozí nabídka.
class AppConfig {
  final String orgName;
  final String appName;
  final List<RecordType> types;
  final List<PriorityDef> priorities;
  final List<TermDef> terms; // první = urgentní (červeně)

  const AppConfig({
    required this.orgName,
    required this.appName,
    required this.types,
    required this.priorities,
    required this.terms,
  });

  RecordType type(String id) =>
      types.firstWhere((t) => t.id == id, orElse: () => types.first);
  PriorityDef priority(String name) => priorities.firstWhere(
    (p) => p.name == name,
    orElse: () => priorities[priorities.length ~/ 2],
  );
  int priorityIndex(String name) {
    final i = priorities.indexWhere((p) => p.name == name);
    return i < 0 ? priorities.length : i;
  }

  TermDef? term(String name) => terms.where((t) => t.name == name).firstOrNull;
  List<String> get termNames => [for (final t in terms) t.name];
}

const _red = Color(0xFFC62D1F);
const _blue = Color(0xFF2F6FA8);
const _grey = Color(0xFF6B756A);
const _green = Color(0xFF2E8A4A);
const _orange = Color(0xFFD06F12);

const _workStatuses = [
  StatusDef('Čeká', _grey),
  StatusDef('V řešení', _blue),
  StatusDef('Hotovo', _green, isFinal: true),
];

const defaultConfig = AppConfig(
  orgName: '',
  appName: 'Pinwork',
  priorities: [
    PriorityDef('Kritická', _red),
    PriorityDef('Vysoká', _orange),
    PriorityDef('Střední', _blue),
    PriorityDef('Nízká', _grey),
  ],
  terms: [
    TermDef('Ihned', 0),
    TermDef('Do týdne', 7),
    TermDef('Do 14 dnů', 14),
    TermDef('Do měsíce', 30),
    TermDef('Plánovaná (dlouhodobá)', null),
  ],
  types: [
    RecordType(
      id: 'defect',
      name: 'Závady',
      singular: 'Závada',
      newLabel: 'Nová závada',
      sequenceKey: 'Z',
      prefix: 'ZAVADA',
      englishPrefix: 'ISS',
      icon: Icons.build_outlined,
      color: Color(0xFFA0522D),
      statuses: _workStatuses,
      fields: {
        RecordField.term,
        RecordField.assigned,
        RecordField.who,
        RecordField.due,
      },
      titleHint: 'např. Kapající kohoutek v kuchyňce',
      termLabel: 'Termín opravy',
      assignedLabel: 'Předáno k řešení',
    ),
    RecordType(
      id: 'task',
      name: 'Úkoly',
      singular: 'Úkol',
      newLabel: 'Nový úkol',
      sequenceKey: 'U',
      prefix: 'UKOL',
      englishPrefix: 'TASK',
      icon: Icons.task_alt,
      color: Color(0xFF1F8A8A),
      statuses: _workStatuses,
      fields: {RecordField.who, RecordField.due},
      titleHint: 'např. Objednat materiál',
    ),
    RecordType(
      id: 'idea',
      name: 'Nápady',
      singular: 'Nápad',
      newLabel: 'Nový nápad',
      sequenceKey: 'N',
      prefix: 'NAPAD',
      englishPrefix: 'IDEA',
      icon: Icons.lightbulb_outline,
      color: Color(0xFF7B4FC0),
      statuses: [
        StatusDef('Nový', _grey),
        StatusDef('Schváleno', _blue),
        StatusDef('Zamítnuto', _red, isFinal: true),
        StatusDef('Hotovo', _green, isFinal: true),
      ],
      titleHint: 'např. Lavička u vchodu',
    ),
  ],
);
