import 'dart:typed_data';

import 'package:uuid/uuid.dart';
import 'package:synchronized/synchronized.dart';

import 'backend.dart';
import 'models.dart';

/// Úložiště v paměti – pro webový náhled a testy.
class MemoryBackend extends Backend {
  @override
  Future<void> withReminderLock(Future<void> Function() action) => action();

  final _settings = <String, String>{};
  @override
  Future<String?> readSetting(String key) async => _settings[key];
  @override
  Future<void> writeSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<void> createCompany(String generation, String id, String name) async {
    _settings.addAll({'company:$id': name, 'activeCompany': id});
  }

  @override
  Future<Map<String, String>> loadCompanies() async => {
    for (final entry in _settings.entries)
      if (entry.key.startsWith('company:')) entry.key.substring(8): entry.value,
  };

  final _records = <String, Record>{};
  final _photos = <String, Photo>{};
  final _files = <String, Uint8List>{};
  final _seq = <String, int>{};
  final _device = const Uuid().v4();

  @override
  Future<void> open() async {}

  @override
  Future<String> deviceId() async => _device;

  @override
  Future<List<Record>> loadRecords() async => _records.values.toList();

  @override
  Future<List<Photo>> loadPhotos() async => _photos.values.toList();

  @override
  Future<int> nextSeq(String prefix, int year) async {
    final k = '$prefix-$year';
    return _seq[k] = (_seq[k] ?? 0) + 1;
  }

  final _writes = Lock();
  @override
  Future<void> commitRecords(
    String generation,
    List<RecordChange> changes, {
    List<Photo>? photos,
  }) => _writes.synchronized(() async {
    for (final change in changes) {
      change.check(_records[change.value.uuid]);
    }
    if (photos != null) {
      await saveRecord(changes.single.value, photos);
    } else {
      await saveRecords([for (final change in changes) change.value]);
    }
  });

  Future<void> saveRecord(Record record, List<Photo> photos) async {
    _records[record.uuid] = record.copyWith(
      photos: const [],
      companyPrefix: '',
    );
    for (final p in photos) {
      _photos[p.uuid] = p;
    }
  }

  Future<void> saveRecords(List<Record> records) async {
    for (final r in records) {
      _records[r.uuid] = r.copyWith(photos: const [], companyPrefix: '');
    }
  }

  @override
  Future<void> writePhotoFiles(String uuid, PreparedPhoto photo) async {
    _files[uuid] = photo.full;
    _files['${uuid}_t'] = photo.thumb;
  }

  @override
  Future<void> discardPhotoFiles(String uuid) async {
    _files.remove(uuid);
    _files.remove('${uuid}_t');
  }

  @override
  Future<Uint8List?> readPhoto(String uuid, {bool thumb = false}) async =>
      _files[thumb ? '${uuid}_t' : uuid];

  @override
  Future<bool> codeExists(String companyId, String code) async => _records
      .values
      .any((r) => r.companyId == companyId && r.localCode == code);
}
