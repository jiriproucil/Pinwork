import 'dart:typed_data';

import 'models.dart';

class BackupRecordException extends FormatException {
  final String recordCode;
  const BackupRecordException(this.recordCode) : super('Invalid backup record');
}

class BackupPhotoException implements Exception {
  final String recordCode;
  const BackupPhotoException(this.recordCode);
}

abstract interface class RecoveryBackupStorage {
  Future<int> createRecoveryBackup(String path);
}

class StorageConflict implements Exception {
  final String message;
  const StorageConflict.record()
    : message =
          'Záznam se mezitím změnil nebo byl smazán. Načtěte znovu aktuální data.';
  const StorageConflict.profile()
    : message =
          'Data byla obnovena v jiném okně. Zavřete a znovu otevřete Pinwork.';
  @override
  String toString() => message;
}

/// A missing previous value means insert only. An edit must never turn into
/// an insert if the record was removed or the profile was replaced.
class RecordChange {
  final Record? previous;
  final Record value;
  const RecordChange(this.previous, this.value);

  void check(Record? current) {
    final old = previous;
    if (old == null) {
      if (current != null) throw const StorageConflict.record();
      return;
    }
    if (current == null ||
        current.uuid != old.uuid ||
        current.companyId != old.companyId ||
        value.companyId != old.companyId ||
        current.deletedAt != null ||
        !current.updatedAt.isAtSameMomentAs(old.updatedAt)) {
      throw const StorageConflict.record();
    }
  }
}

abstract interface class BackupStorage {
  Future<void> createBackup(String path);
  Future<void> restoreBackup(String path);
}

/// Nízkoúrovňové úložiště. Na Windows/Android/iOS je to SQLite + soubory,
/// ve webovém náhledu jen paměť (data se po zavření ztratí).
abstract class Backend {
  /// This token is local to the database and changes on every restore.
  Future<String> profileGeneration() async => '';
  Future<int> createProfileBackup(
    String generation,
    String path, {
    required bool recovery,
  }) async {
    if (recovery) {
      return (this as RecoveryBackupStorage).createRecoveryBackup(path);
    }
    await (this as BackupStorage).createBackup(path);
    return 0;
  }

  Future<void> restoreProfileBackup(String generation, String path) =>
      (this as BackupStorage).restoreBackup(path);
  Future<void> writeProfileSetting(
    String generation,
    String key,
    String value,
  ) => writeSetting(key, value);

  /// Create the company and select it as one operation.
  Future<void> createCompany(String generation, String id, String name);
  Future<int> nextProfileSeq(String generation, String prefix, int year) =>
      nextSeq(prefix, year);
  Future<void> commitRecords(
    String generation,
    List<RecordChange> changes, {
    List<Photo>? photos,
  });

  /// Serializes changes to the shared desktop notification queue across app instances.
  Future<void> withReminderLock(Future<void> Function() action);
  Future<String?> readSetting(String key);
  Future<void> writeSetting(String key, String value);
  Future<Map<String, String>> loadCompanies();
  Future<void> open();
  Future<String> deviceId();
  Future<List<Record>> loadRecords();
  Future<List<Photo>> loadPhotos();
  Future<(List<Photo>, List<Record>)> loadSnapshot() async =>
      (await loadPhotos(), await loadRecords());

  /// Vrátí další pořadové číslo pro prefix a rok (atomicky).
  Future<int> nextSeq(String prefix, int year);

  Future<void> writePhotoFiles(String uuid, PreparedPhoto photo);
  Future<void> discardPhotoFiles(String uuid);
  Future<Uint8List?> readPhoto(String uuid, {bool thumb = false});
  Future<bool> codeExists(String companyId, String code);
}
