import 'dart:typed_data';

Map<String, String> companyLabels(
  Map<String, String> companies,
  String language,
) {
  final fallback = language == 'en' ? 'My company' : 'Moje firma';
  final labels = {
    for (final e in companies.entries)
      e.key: e.value.isEmpty ? fallback : e.value,
  };
  final groups = <String, List<String>>{};
  for (final e in labels.entries) {
    groups.putIfAbsent(e.value.toLowerCase(), () => []).add(e.key);
  }
  // Reserve literal names first. A company called "Sklad [1]" must not collide
  // with an automatically numbered "Sklad", regardless of insertion order.
  final used = groups.keys.toSet();
  for (final ids in groups.values.where((ids) => ids.length > 1)) {
    var n = 1;
    for (final id in ids..sort()) {
      String candidate;
      do {
        candidate = '${labels[id]} [${n++}]';
      } while (!used.add(candidate.toLowerCase()));
      labels[id] = candidate;
    }
  }
  return labels;
}

String companyCodePrefix(
  Map<String, String> companies,
  String id,
  String language,
) {
  if (companies.length < 2) return '';
  final label = companyLabels(companies, language)[id];
  return label == null ? '' : '$label-';
}

/// Fotka záznamu. Soubor je neměnný – jen přibude nebo se označí jako smazaný.
class Photo {
  final String uuid;
  final String recordUuid;
  final int position;
  final DateTime createdAt;
  final DateTime? deletedAt;

  const Photo({
    required this.uuid,
    required this.recordUuid,
    required this.position,
    required this.createdAt,
    this.deletedAt,
  });

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'record_uuid': recordUuid,
    'position': position,
    'created_at': createdAt.toIso8601String(),
    'deleted_at': deletedAt?.toIso8601String(),
  };

  static Photo fromMap(Map<String, Object?> m) => Photo(
    uuid: m['uuid'] as String,
    recordUuid: m['record_uuid'] as String,
    position: (m['position'] as num).toInt(),
    createdAt: DateTime.parse(m['created_at'] as String),
    deletedAt: _date(m['deleted_at']),
  );
}

/// Jeden záznam (závada, úkol, nápad…).
/// [uuid] je interní klíč (připraveno na synchronizaci), [code] je čitelné ID Z-2026-0001.
class Record {
  static const originalCompany = 'original';
  // Local snapshot identity. Never persist this value in a row or a backup.
  final String? profileGeneration;
  final String companyId;
  final String uuid;
  final String localCode;
  final String companyPrefix;
  String get code => '$companyPrefix$localCode';
  final String type;
  final String title;
  final String location;
  final String status;
  final String priority;
  final String term;
  final String description;
  final String note;
  final String who; // kdo to má na starost
  final String due; // místní termín RRRR-MM-DD, u úkolu také RRRR-MM-DDTHH:MM
  final String assigned; // datum zadání RRRR-MM-DD nebo ''
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? resolvedAt;
  final DateTime? deletedAt;
  final String deviceId;
  final List<Photo> photos;

  const Record({
    this.profileGeneration,
    this.companyId = originalCompany,
    required this.uuid,
    required String code,
    this.companyPrefix = '',
    required this.type,
    required this.title,
    required this.location,
    required this.status,
    required this.priority,
    required this.term,
    required this.description,
    required this.note,
    this.who = '',
    this.due = '',
    this.assigned = '',
    required this.createdAt,
    required this.updatedAt,
    required this.resolvedAt,
    required this.deletedAt,
    required this.deviceId,
    this.photos = const [],
  }) : localCode = code;

  Record copyWith({
    List<Photo>? photos,
    String? companyPrefix,
    String? profileGeneration,
  }) => Record(
    profileGeneration: profileGeneration ?? this.profileGeneration,
    companyId: companyId,
    uuid: uuid,
    code: localCode,
    companyPrefix: companyPrefix ?? this.companyPrefix,
    type: type,
    title: title,
    location: location,
    status: status,
    priority: priority,
    term: term,
    description: description,
    note: note,
    who: who,
    due: due,
    assigned: assigned,
    createdAt: createdAt,
    updatedAt: updatedAt,
    resolvedAt: resolvedAt,
    deletedAt: deletedAt,
    deviceId: deviceId,
    photos: photos ?? this.photos,
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'company_id': companyId,
    'code': localCode,
    'type': type,
    'title': title,
    'location': location,
    'status': status,
    'priority': priority,
    'term': term,
    'description': description,
    'note': note,
    'who': who,
    'due': due,
    'assigned': assigned,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'resolved_at': resolvedAt?.toIso8601String(),
    'deleted_at': deletedAt?.toIso8601String(),
    'device_id': deviceId,
  };

  static Record fromMap(Map<String, Object?> m) => Record(
    uuid: m['uuid'] as String,
    companyId: m['company_id'] as String? ?? originalCompany,
    code: m['code'] as String,
    type: m['type'] as String,
    title: (m['title'] ?? '') as String,
    location: (m['location'] ?? '') as String,
    status: (m['status'] ?? '') as String,
    priority: (m['priority'] ?? '') as String,
    term: (m['term'] ?? '') as String,
    description: (m['description'] ?? '') as String,
    note: (m['note'] ?? '') as String,
    who: (m['who'] ?? '') as String,
    due: (m['due'] ?? '') as String,
    assigned: (m['assigned'] ?? '') as String,
    createdAt: DateTime.parse(m['created_at'] as String),
    updatedAt: DateTime.parse(m['updated_at'] as String),
    resolvedAt: _date(m['resolved_at']),
    deletedAt: _date(m['deleted_at']),
    deviceId: (m['device_id'] ?? '') as String,
  );
}

/// Data z formuláře – co uživatel vyplnil.
class RecordDraft {
  String type;
  String title = '';
  String location = '';
  String status;
  String priority;
  String term = '';
  String description = '';
  String note = '';
  String who = '';
  String due = '';
  String assigned = '';

  RecordDraft({
    required this.type,
    required this.status,
    required this.priority,
  });

  RecordDraft.from(Record r)
    : type = r.type,
      title = r.title,
      location = r.location,
      status = r.status,
      priority = r.priority,
      term = r.term,
      description = r.description,
      note = r.note,
      who = r.who,
      due = r.due,
      assigned = r.assigned;
}

/// Nová fotka připravená k uložení (už zmenšená na JPEG).
class PreparedPhoto {
  final Uint8List full; // max 1600 px
  final Uint8List thumb; // max 400 px
  const PreparedPhoto(this.full, this.thumb);
}

DateTime? _date(Object? v) =>
    v == null || v == '' ? null : DateTime.parse(v as String);
