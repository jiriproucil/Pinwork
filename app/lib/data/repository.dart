import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/config.dart';
import 'backend.dart';
import 'models.dart';

class Limits {
  static const title = 120;
  static const location = 80;
  static const who = 60;
  static const bulk = 300;
  static const description = 4000;
  static const note = 8000;
  static const photosPerRecord = 20;
}

class ValidationError implements Exception {
  final String message;
  ValidationError(this.message);
  @override
  String toString() => message;
}

/// Jediné místo, přes které jdou všechny zápisy.
/// (Až přijde synchronizace, doplní se sem protokol změn.)
class Repository extends ChangeNotifier {
  final Backend backend;
  final AppConfig config;
  Repository(this.backend, this.config);

  final _uuid = const Uuid();
  final _companies = <String, String>{};
  Map<String, String> get companies => Map.unmodifiable(_companies);
  String _companyId = Record.originalCompany;
  String get companyId => _companyId;
  String get organization => _companies[_companyId] ?? '';

  String codePattern(RecordType type) =>
      '${companyCodePrefix(_companies, companyId, language)}${type.prefixFor(language)}-YYYY-0001';

  Future<void> selectCompany(String id) async {
    if (!_companies.containsKey(id)) throw StateError('Unknown company');
    await backend.writeSetting('activeCompany', id);
    _companyId = id;
    notifyListeners();
  }

  String _companyName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) throw ValidationError('Zadejte název firmy.');
    if (clean.length > 80) {
      throw ValidationError('Název firmy může mít nejvýše 80 znaků.');
    }
    return clean;
  }

  Future<void> addCompany(String name) async {
    final clean = _companyName(name);
    final id = _uuid.v4();
    await backend.writeSetting('company:$id', clean);
    _companies[id] = clean;
    await selectCompany(id);
    await _reload();
  }
  String language = 'cs';
  String appearance = 'light';
  bool remindersEnabled = true;
  final reminderIssue = ValueNotifier<String?>(null);
  Future<void> Function()? refreshReminders;

  Future<void> setRemindersEnabled(bool enabled) async {
    await backend.writeSetting('deadlineReminders', enabled.toString());
    remindersEnabled = enabled;
    notifyListeners();
    await refreshReminders?.call();
  }
  Future<void> setAppearance(String value) async {
    if (!['light', 'dark', 'system'].contains(value)) {
      throw ValidationError('Unsupported appearance');
    }
    await backend.writeSetting('appearance', value);
    appearance = value;
    notifyListeners();
  }

  Future<void> setLanguage(String value) async {
    if (!['cs', 'en'].contains(value)) {
      throw ValidationError('Unsupported language');
    }
    await backend.writeSetting('language', value);
    language = value;
    await _reload();
  }

  Set<String>? reportFields;

  Future<void> saveReportFields(Set<String> fields) async {
    await backend.writeSetting('reportFields', fields.join(','));
    reportFields = fields;
  }

  List<Record> get records => List.unmodifiable(_records);

  Future<void> setOrganization(String name) async {
    final clean = _companyName(name);
    final id = companyId;
    await backend.writeSetting(id == Record.originalCompany ? 'organization' : 'company:$id', clean);
    _companies[id] = clean;
    await _reload();
  }

  late String _deviceId;
  List<Record> _allRecords = [];
  Iterable<Record> get _records => _allRecords.where((r) => r.companyId == companyId);
  final _thumbCache = <String, Uint8List?>{};
  int restoreGeneration = 0;

  Future<void> init() async {
    await backend.open();
    await _loadState();
  }

  Future<void> restoreBackup(String path) async {
    await (backend as BackupStorage).restoreBackup(path);
    _thumbCache.clear();
    restoreGeneration++;
    await _loadState();
  }

  Future<void> _loadState() async {
    _deviceId = await backend.deviceId();
    _companies.clear();
    _companies[Record.originalCompany] = await backend.readSetting('organization') ?? config.orgName;
    _companies.addAll(await backend.loadCompanies());
    final active = await backend.readSetting('activeCompany');
    _companyId = active != null && _companies.containsKey(active) ? active : Record.originalCompany;
    language = await backend.readSetting('language') == 'en' ? 'en' : 'cs';
    remindersEnabled = await backend.readSetting('deadlineReminders') != 'false';
    final savedAppearance = await backend.readSetting('appearance');
    appearance = ['light', 'dark', 'system'].contains(savedAppearance)
        ? savedAppearance!
        : 'light';
    reportFields = (await backend.readSetting('reportFields'))?.split(',').toSet();
    await _reload();
  }

  Future<void> _reload() async {
    final prefixes = {
      for (final id in _companies.keys) id: companyCodePrefix(_companies, id, language),
    };
    final photos = await backend.loadPhotos();
    final byRecord = <String, List<Photo>>{};
    for (final p in photos.where((p) => p.deletedAt == null)) {
      byRecord.putIfAbsent(p.recordUuid, () => []).add(p);
    }
    _allRecords = (await backend.loadRecords())
        .where((r) => r.deletedAt == null)
        .map(
          (r) => r.copyWith(
            companyPrefix: prefixes[r.companyId],
            photos: (byRecord[r.uuid] ?? [])
              ..sort((a, b) => a.position.compareTo(b.position)),
          ),
        )
        .toList();
    notifyListeners();
    await refreshReminders?.call();
  }

  List<Record> ofType(String type) =>
      _records.where((r) => r.type == type).toList();
  Record? byUuid(String uuid) =>
      _records.where((r) => r.uuid == uuid).firstOrNull;

  /// Všechny dříve použité lokality (pro našeptávač).
  List<String> get locations {
    final s = _records
        .map((r) => r.location)
        .where((l) => l.isNotEmpty)
        .toSet()
        .toList();
    s.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return s;
  }

  /// Lidé, kterým už byl přidělen úkol (pro našeptávač „Kdo“).
  List<String> get people {
    final s = _records
        .map((r) => r.who)
        .where((w) => w.isNotEmpty)
        .toSet()
        .toList();
    s.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return s;
  }

  /// Skutečný termín pro řazení (RRRR-MM-DD): pevné datum, nebo vytvoření + lhůta.
  /// Bez termínu se řadí na konec.
  String dueKey(Record r) {
    if (r.due.isNotEmpty) return r.due;
    final days = config.term(r.term)?.days;
    if (days == null) return r.term.isNotEmpty ? '9998' : '9999';
    final c = r.createdAt.toLocal();
    return isoDay(DateTime(c.year, c.month, c.day + days));
  }

  bool isOpen(Record r) => !config.type(r.type).isFinal(r.status);

  /// Nehotový záznam s pevným termínem, který už uplynul.
  bool isOverdue(Record r, [DateTime? at]) {
    if (!isOpen(r)) return false;
    final due = dueKey(r);
    final now = at ?? DateTime.now();
    if (due.length == 16) return now.isAfter(DateTime.parse(due));
    return due.compareTo(isoDay(now)) < 0;
  }

  int compareDue(Record a, Record b) {
    String sortKey(Record r) {
      final due = dueKey(r);
      return due.length == 10 ? '${due}T24:00' : due;
    }

    return sortKey(a).compareTo(sortKey(b));
  }

  Future<Uint8List?> photoBytes(String photoUuid, {bool thumb = false}) async {
    if (!_records.any((r) => r.photos.any((p) => p.uuid == photoUuid))) {
      return null;
    }
    if (!thumb) return backend.readPhoto(photoUuid);
    if (_thumbCache.containsKey(photoUuid)) return _thumbCache[photoUuid];
    return _thumbCache[photoUuid] = await backend.readPhoto(
      photoUuid,
      thumb: true,
    );
  }

  /// Uloží nový ([existing] == null) nebo upravený záznam včetně fotek.
  Future<Record> save({
    Record? existing,
    required RecordDraft draft,
    List<PreparedPhoto> newPhotos = const [],
    Set<String> removedPhotos = const {},
  }) async {
    final owner = companyId;
    if (existing != null) _checkCompany(existing);
    final d = _validate(draft);
    final type = config.type(d.type);
    final keptCount =
        (existing?.photos.length ?? 0) -
        (existing?.photos.where((p) => removedPhotos.contains(p.uuid)).length ??
            0);
    if (keptCount + newPhotos.length > Limits.photosPerRecord) {
      throw ValidationError(
        'Maximální počet fotek je ${Limits.photosPerRecord}.',
      );
    }

    final now = DateTime.now().toUtc();
    final code = existing?.localCode ?? await _nextCode(owner, type, now);
    final done = type.isFinal(d.status);
    final record = Record(
      companyId: owner,
      uuid: existing?.uuid ?? _uuid.v4(),
      code: code,
      type: d.type,
      title: d.title,
      location: d.location,
      status: d.status,
      priority: d.priority,
      term: d.term,
      description: d.description,
      note: d.note,
      who: d.who,
      due: d.due,
      assigned: d.assigned,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      resolvedAt: done ? (existing?.resolvedAt ?? now) : null,
      deletedAt: null,
      deviceId: _deviceId,
    );

    // nejdřív soubory, pak databáze – kdyby zápis souboru selhal, záznam se neuloží napůl
    final changed = <Photo>[];
    var pos =
        existing?.photos.fold<int>(
          0,
          (m, p) => p.position > m ? p.position : m,
        ) ??
        0;
    for (final _ in newPhotos) {
      changed.add(
        Photo(
          uuid: _uuid.v4(),
          recordUuid: record.uuid,
          position: ++pos,
          createdAt: now,
        ),
      );
    }
    for (final p in existing?.photos ?? const <Photo>[]) {
      if (removedPhotos.contains(p.uuid)) {
        changed.add(
          Photo(
            uuid: p.uuid,
            recordUuid: p.recordUuid,
            position: p.position,
            createdAt: p.createdAt,
            deletedAt: now,
          ),
        );
      }
    }
    final attempted = <String>[];
    try {
      for (var i = 0; i < newPhotos.length; i++) {
        final id = changed[i].uuid;
        attempted.add(id);
        await backend.writePhotoFiles(id, newPhotos[i]);
      }
      await backend.saveRecord(record, changed);
    } catch (_) {
      for (final id in attempted) {
        await backend.discardPhotoFiles(id);
      }
      rethrow;
    }
    await _reload();
    return _allRecords.firstWhere((r) => r.uuid == record.uuid);
  }

  /// Měkké smazání – záznam zůstane v databázi s datem smazání.
  Future<void> delete(Record r) async {
    _checkCompany(r);
    final now = DateTime.now().toUtc();
    await backend.saveRecord(
      Record.fromMap({
        ...r.toMap(),
        'updated_at': now.toIso8601String(),
        'deleted_at': now.toIso8601String(),
        'device_id': _deviceId,
      }),
      const [],
    );
    await _reload();
  }

  /// Hromadná změna stavu. Záznamy, jejichž typ tento stav nemá, se přeskočí.
  /// Vrací počet změněných záznamů.
  Future<int> setStatusMany(Iterable<Record> records, String status) =>
      _bulk(records, (r) {
        final t = config.type(r.type);
        if (r.status == status || !t.statuses.any((s) => s.name == status)) {
          return null;
        }
        final done = t.isFinal(status);
        return {
          'status': status,
          'resolved_at': done
              ? (r.resolvedAt ?? DateTime.now().toUtc()).toIso8601String()
              : null,
        };
      });

  /// Hromadné nastavení (date = RRRR-MM-DD) nebo smazání (date = '') data zadání.
  /// Týká se jen typů, které pole „zadáno“ mají.
  Future<int> setAssignedMany(Iterable<Record> records, String date) {
    if (date.isNotEmpty && !_isDay(date)) {
      throw ValidationError('Neplatné datum zadání.');
    }
    return _bulk(records, (r) {
      if (!config.type(r.type).has(RecordField.assigned) ||
          r.assigned == date) {
        return null;
      }
      return {'assigned': date};
    });
  }

  Future<int> _bulk(
    Iterable<Record> records,
    Map<String, Object?>? Function(Record) change,
  ) async {
    final list = records.toList();
    if (list.length > Limits.bulk) {
      throw ValidationError(
        'Najednou jde změnit nejvýš ${Limits.bulk} záznamů.',
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final out = <Record>[];
    for (final r in list) {
      _checkCompany(r);
      final c = change(r);
      if (c == null) continue;
      out.add(
        Record.fromMap({
          ...r.toMap(),
          ...c,
          'updated_at': now,
          'device_id': _deviceId,
        }),
      );
    }
    if (out.isNotEmpty) {
      await backend.saveRecords(out);
      await _reload();
    }
    return out.length;
  }

  void _checkCompany(Record record) {
    if (record.companyId != companyId) throw StateError('Record belongs to another company');
  }

  Future<String> _nextCode(String owner, RecordType type, DateTime now) async {
    final year = now.toLocal().year;
    final prefix = type.prefixFor(language);
    while (true) {
      final n = await backend.nextSeq(type.sequenceFor(owner), year);
      final code = '$prefix-$year-${n.toString().padLeft(4, '0')}';
      if (!await backend.codeExists(owner, code)) return code;
    }
  }

  RecordDraft _validate(RecordDraft x) {
    String clean(String s, int max, String label, {bool multiline = false}) {
      var v = s.replaceAll('\r\n', '\n');
      v = multiline
          ? v.replaceAll(RegExp(r'[\u0000-\u0009\u000B-\u001F\u007F]'), '')
          : v.replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ');
      v = v.trim();
      if (v.length > max) {
        throw ValidationError(
          '$label: text je příliš dlouhý (max. $max znaků).',
        );
      }
      return v;
    }

    final type = config.type(x.type);
    final d = RecordDraft(type: type.id, status: x.status, priority: x.priority)
      ..title = clean(x.title, Limits.title, 'Název')
      ..location = clean(x.location, Limits.location, 'Lokalita')
      ..description = clean(
        x.description,
        Limits.description,
        'Popis',
        multiline: true,
      )
      ..note = clean(x.note, Limits.note, 'Poznámka', multiline: true)
      // pole, která typ nepoužívá, se neukládají
      ..term = type.has(RecordField.term) ? x.term : ''
      ..who = type.has(RecordField.who) ? clean(x.who, Limits.who, 'Kdo') : ''
      ..due = type.has(RecordField.due) ? x.due.trim() : ''
      ..assigned = type.has(RecordField.assigned) ? x.assigned.trim() : '';
    if (d.title.isEmpty) throw ValidationError('Vyplňte název.');
    final timedTask =
        type.id == 'task' &&
        RegExp(r'^\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d$')
            .hasMatch(d.due) &&
        _isDay(d.due.substring(0, 10));
    if (d.due.isNotEmpty && !_isDay(d.due) && !timedTask) {
      throw ValidationError('Neplatný termín.');
    }
    if (d.assigned.isNotEmpty && !_isDay(d.assigned)) {
      throw ValidationError('Neplatné datum zadání.');
    }
    if (!type.statuses.any((s) => s.name == d.status)) {
      throw ValidationError('Neplatný stav.');
    }
    if (!config.priorities.any((p) => p.name == d.priority)) {
      throw ValidationError('Neplatná priorita.');
    }
    if (d.term.isNotEmpty && config.term(d.term) == null) {
      throw ValidationError('Neplatný termín.');
    }
    return d;
  }
}

/// Datum bez času ve tvaru RRRR-MM-DD (místní čas).
String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

bool _isDay(String s) {
  final date = DateTime.tryParse(s);
  return date != null && isoDay(date) == s;
}
