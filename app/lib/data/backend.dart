import 'dart:typed_data';

import 'models.dart';

abstract interface class BackupStorage {
  Future<void> createBackup(String path);
  Future<void> restoreBackup(String path);
}

/// Nízkoúrovňové úložiště. Na Windows/Android/iOS je to SQLite + soubory,
/// ve webovém náhledu jen paměť (data se po zavření ztratí).
abstract class Backend {
  /// Serializes changes to the shared desktop notification queue across app instances.
  Future<void> withReminderLock(Future<void> Function() action);
  Future<String?> readSetting(String key);
  Future<void> writeSetting(String key, String value);
  Future<Map<String, String>> loadCompanies();
  Future<void> open();
  Future<String> deviceId();
  Future<List<Record>> loadRecords();
  Future<List<Photo>> loadPhotos();

  /// Vrátí další pořadové číslo pro prefix a rok (atomicky).
  Future<int> nextSeq(String prefix, int year);

  /// Uloží záznam a jeho změněné fotky v jedné transakci.
  Future<void> saveRecord(Record record, List<Photo> photos);

  /// Uloží víc záznamů najednou (hromadné změny) v jedné transakci.
  Future<void> saveRecords(List<Record> records);

  Future<void> writePhotoFiles(String uuid, PreparedPhoto photo);
  Future<void> discardPhotoFiles(String uuid);
  Future<Uint8List?> readPhoto(String uuid, {bool thumb = false});
  Future<bool> codeExists(String companyId, String code);
}
