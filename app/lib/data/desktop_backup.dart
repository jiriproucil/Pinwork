import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/config.dart';
import 'backend.dart';
import 'company_sequences.dart';
import 'date_validation.dart';
import 'models.dart';

const _manifestName = 'pinwork.json';
const _portableSettings =
    "key LIKE 'setting:%' AND key != 'setting:scheduledDeadlines'";
const _invalid = FormatException('Invalid Pinwork backup');
final _photoId = RegExp(
  r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
);

class DesktopBackup {
  final Database db;
  final Directory photos;
  DesktopBackup(this.db, this.photos);

  Future<void> create(String path) async {
    await _create(path, recovery: false);
  }

  Future<int> createRecovery(String path) => _create(path, recovery: true);

  Future<int> _create(String path, {required bool recovery}) async {
    if (p.extension(path).toLowerCase() != '.zip') {
      throw const FormatException('Expected .zip');
    }
    // Use the same volume for the final rename. A sandboxed Mac has access to
    // the selected file, so Foundation handles atomic replacement there.
    final temp =
        await (Platform.isMacOS ? Directory.systemTemp : File(path).parent)
            .createTemp('.pinwork-');
    try {
      final staged = p.join(temp.path, 'backup.zip');
      final photoPath = photos.path;
      final manifest = await db.transaction((tx) async {
        final records = await tx.query('records');
        final codes = records.map((row) => row['code']).toSet();
        return {
          'format': 'pinwork',
          // Older releases require globally unique codes when restoring a ZIP.
          'version': codes.length == records.length ? 1 : 2,
          'records': records,
          'photos': await tx.query('photos'),
          'sequences': await tx.query('sequences'),
          'settings': {
            for (final row in await tx.query('meta', where: _portableSettings))
              (row['key'] as String).substring('setting:'.length): row['value'],
          },
        };
      });
      // Normal saves allocate fresh photo IDs. The backup lock keeps restore
      // from reclaiming files referenced by this snapshot while ZIP is written.
      final skipped = await Isolate.run(
        () => _writeZip(staged, photoPath, manifest, recovery: recovery),
      );
      final destination = File(path);
      // A partial recovery must never replace a complete backup. Reserve a
      // fresh path immediately before publication. NSSavePanel can already
      // have created an empty placeholder for the security-scoped URL.
      final reserve =
          recovery &&
          !(Platform.isMacOS &&
              await FileSystemEntity.type(path, followLinks: false) ==
                  FileSystemEntityType.file &&
              await destination.length() == 0);
      if (reserve) await destination.create(exclusive: true);
      try {
        if (Platform.isMacOS) {
          await const MethodChannel(
            'cz.pinwork/backups',
          ).invokeMethod<void>('save', {'source': staged, 'destination': path});
        } else {
          await File(staged).rename(path);
        }
      } catch (_) {
        if (reserve &&
            await destination.exists() &&
            await destination.length() == 0) {
          await _removeTemp(destination);
        }
        rethrow;
      }
      return skipped;
    } finally {
      await _removeTemp(temp);
    }
  }

  Future<void> restore(String path) async {
    final stage = await photos.parent.createTemp('.restore-');
    final installed = <File>[];
    try {
      final stagePath = stage.path;
      final manifest = await Isolate.run(() => _unpack(path, stagePath));
      final previousIds = await db.transaction((tx) async {
        final old = (await tx.query(
          'photos',
          columns: ['uuid'],
        )).map((row) => row['uuid'] as String).toList();
        final localIds = {for (final id in old) id.toLowerCase(): id};
        for (final table in ['photos', 'records', 'sequences']) {
          await tx.delete(table);
        }
        await tx.delete('meta', where: _portableSettings);
        final batch = tx.batch();
        // This token belongs to this installation, never to the ZIP.
        batch.insert('meta', {
          'key': 'profile_generation',
          'value': const Uuid().v4(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        final settings = manifest['settings'] as Map<String, dynamic>;
        for (final entry in settings.entries) {
          if (entry.key != 'scheduledDeadlines') {
            batch.insert('meta', {
              'key': 'setting:${entry.key}',
              'value': entry.value as String,
            });
          }
        }
        for (final row in _rows(manifest, 'sequences')) {
          batch.insert('sequences', {
            'prefix': row['prefix'] as String,
            'year': row['year'] as int,
            'last': row['last'] as int,
          });
        }
        for (final row in _rows(manifest, 'records')) {
          batch.insert('records', Record.fromMap(row).toMap());
        }
        for (final row in _rows(manifest, 'photos')) {
          final photo = Photo.fromMap(row);
          final id = await _installPhoto(
            stage,
            photo.uuid,
            localIds[photo.uuid.toLowerCase()] ?? photo.uuid,
            installed,
          );
          batch.insert('photos', {...photo.toMap(), 'uuid': id});
        }
        await batch.commit(noResult: true);
        await seedCompanySequences(tx);
        if ((await tx.rawQuery('PRAGMA foreign_key_check(photos)'))
            .isNotEmpty) {
          throw _invalid;
        }
        // Read back the replacement set inside the transaction. An uppercase
        // UUID may refer to exactly the same files on Windows and macOS.
        final keptIds = {
          for (final row in await tx.query('photos', columns: ['uuid']))
            (row['uuid'] as String).toLowerCase(),
        };
        return old.where((id) => !keptIds.contains(id.toLowerCase())).toList();
      });
      installed.clear(); // The committed records now own these files.
      // Restores are serialized and normal saves only allocate fresh photo IDs.
      for (final id in previousIds.where(_photoId.hasMatch)) {
        for (final name in _names(id)) {
          await _removeTemp(File(p.join(photos.path, name)));
        }
      }
    } finally {
      for (final file in installed) {
        await _removeTemp(file);
      }
      await _removeTemp(stage);
    }
  }

  Future<String> _installPhoto(
    Directory stage,
    String sourceId,
    String targetId,
    List<File> installed,
  ) async {
    // Photo files are immutable. Reuse an identical local copy. If a file
    // differs, allocate a new pair so rollback can still serve the old photo.
    for (final suffix in ['.jpg', '_t.jpg']) {
      final existing = File(p.join(photos.path, '$targetId$suffix'));
      if (await existing.exists() &&
          !listEquals(
            await existing.readAsBytes(),
            await File(p.join(stage.path, '$sourceId$suffix')).readAsBytes(),
          )) {
        targetId = const Uuid().v4();
        break;
      }
    }
    for (final suffix in ['.jpg', '_t.jpg']) {
      final dest = File(p.join(photos.path, '$targetId$suffix'));
      if (await dest.exists()) continue;
      await File(p.join(stage.path, '$sourceId$suffix')).rename(dest.path);
      installed.add(dest);
    }
    return targetId;
  }
}

Iterable<Map<String, dynamic>> _rows(
  Map<String, dynamic> manifest,
  String key,
) => (manifest[key] as List).cast<Map<String, dynamic>>();

List<String> _names(String id) {
  if (!_photoId.hasMatch(id)) throw _invalid;
  return ['$id.jpg', '${id}_t.jpg'];
}

// Run exactly the same checks before publishing a ZIP and before touching
// the current database. Version 1 can omit company_id and optional dates.
Map<String, String> _validateManifest(Map<String, dynamic> manifest) {
  // SQLite column affinity alone does not ensure integer counters. Reject
  // unusable rows before publishing a ZIP or replacing the current profile.
  for (final row in _rows(manifest, 'sequences')) {
    final prefix = row['prefix'];
    final last = row['last'];
    if (prefix is! String ||
        prefix.trim().isEmpty ||
        row['year'] is! int ||
        last is! int ||
        last < 0 ||
        last == 0x7fffffffffffffff) {
      throw _invalid;
    }
  }
  final settings = manifest['settings'] as Map<String, dynamic>;
  final companies = {
    Record.originalCompany: settings['organization'] as String? ?? '',
    for (final entry in settings.entries)
      if (entry.key.startsWith('company:'))
        entry.key.substring('company:'.length): entry.value as String,
  };
  final language = settings['language'] as String? ?? 'cs';
  final labels = companyLabels(companies, language);
  final codes = <String, String>{};
  for (final row in _rows(manifest, 'records')) {
    final label = labels[row['company_id'] ?? Record.originalCompany];
    final localCode = row['code'];
    if (localCode is! String || localCode.trim().isEmpty) throw _invalid;
    final code = labels.length > 1 && label != null
        ? '$label-$localCode'
        : localCode;
    final Record record;
    try {
      record = Record.fromMap(row);
    } on FormatException {
      throw BackupRecordException(code);
    } on TypeError {
      throw BackupRecordException(code);
    }
    final type = defaultConfig.type(record.type);
    if (label == null ||
        record.uuid.trim().isEmpty ||
        record.title.trim().isEmpty ||
        type.id != record.type ||
        !type.statuses.any((s) => s.name == record.status) ||
        !defaultConfig.priorities.any((p) => p.name == record.priority) ||
        (record.term.isNotEmpty && defaultConfig.term(record.term) == null) ||
        (record.assigned.isNotEmpty && !isValidDay(record.assigned)) ||
        (record.due.isNotEmpty &&
            !isValidDue(
              record.due,
              allowTime: type.id == 'task',
              checkLocalTime: false,
            )) ||
        !_validTimestamps(row)) {
      throw BackupRecordException(code);
    }
    codes[record.uuid] = code;
  }
  final seen = <String>{};
  for (final row in _rows(manifest, 'photos')) {
    final photo = Photo.fromMap(row);
    if (!codes.containsKey(photo.recordUuid) ||
        !seen.add(photo.uuid.toLowerCase()) ||
        !_photoId.hasMatch(photo.uuid) ||
        !_validTimestamps(row)) {
      throw _invalid;
    }
  }
  return codes;
}

// DateTime.parse also accepts overflowing components. Keep the date and time
// from the source zone when checking timestamps from older installations.
final _timestamp = RegExp(
  r'^(\d{4}-\d{2}-\d{2})(?:[T ](?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:[.,]\d+)?)?(?:[zZ]|[+-](?:[01]\d|2[0-3]):?[0-5]\d)?)?$',
);

bool _validTimestamps(Map<String, dynamic> row) {
  for (final key in ['created_at', 'updated_at', 'resolved_at', 'deleted_at']) {
    final value = row[key] as String?;
    if (value == null || value.isEmpty) continue;
    final match = _timestamp.firstMatch(value);
    if (match == null || !isValidDay(match[1]!)) return false;
  }
  return true;
}

Uint8List _readJpeg(File file, String code) {
  final Uint8List bytes;
  try {
    bytes = file.readAsBytesSync();
  } on PathNotFoundException {
    throw BackupPhotoException(code);
  }
  // The decoder can tolerate truncated scans. Pinwork's encoder always
  // finishes the file with a JPEG end-of-image marker.
  if (bytes.length < 4 ||
      bytes[bytes.length - 2] != 0xff ||
      bytes.last != 0xd9) {
    throw BackupPhotoException(code);
  }
  // Decoding alone can produce a blank image if the frame has no scan.
  // Only codec failures are recoverable here, never storage or ZIP errors.
  try {
    final decoder = img.JpegDecoder();
    if (decoder.isValidFile(bytes) && decoder.decode(bytes) != null) {
      return bytes;
    }
  } catch (_) {
    throw BackupPhotoException(code);
  }
  throw BackupPhotoException(code);
}

int _writeZip(
  String path,
  String photoPath,
  Map<String, Object> manifest, {
  required bool recovery,
}) {
  final codes = _validateManifest(manifest);
  final zip = ZipFileEncoder()..create(path, level: ZipFileEncoder.store);
  final included = <Map<String, dynamic>>[];
  var skipped = 0;
  try {
    for (final row in _rows(manifest, 'photos')) {
      final code = codes[row['record_uuid']]!;
      // Validate both files before emitting either. Write the same bytes
      // that were decoded, even if a file is replaced during the backup.
      final List<ArchiveFile> pair;
      try {
        pair = [
          for (final name in _names(row['uuid'] as String))
            ArchiveFile.bytes(
              'photos/$name',
              _readJpeg(File(p.join(photoPath, name)), code),
            ),
        ];
      } on BackupPhotoException {
        if (!recovery) rethrow;
        skipped++;
        continue;
      }
      pair.forEach(zip.addArchiveFile);
      included.add(row);
    }
    zip.addArchiveFile(
      ArchiveFile.string(
        _manifestName,
        jsonEncode({...manifest, 'photos': included}),
      ),
    );
  } finally {
    zip.closeSync();
  }
  return skipped;
}

Map<String, dynamic> _unpack(String path, String stage) {
  final input = InputFileStream(path);
  try {
    final archive = ZipDecoder().decodeStream(input, verify: true);
    final header = archive.findFile(_manifestName);
    if (header == null || !header.isFile || header.isSymbolicLink) {
      throw _invalid;
    }
    final manifest =
        jsonDecode(utf8.decode(header.content)) as Map<String, dynamic>;
    if (manifest['format'] != 'pinwork' ||
        !{1, 2}.contains(manifest['version'])) {
      throw _invalid;
    }
    final codes = _validateManifest(manifest);
    for (final row in _rows(manifest, 'photos')) {
      final id = row['uuid'] as String;
      final code = codes[row['record_uuid']]!;
      for (final name in _names(id)) {
        final entry = archive.findFile('photos/$name');
        if (entry == null ||
            !entry.isFile ||
            entry.isSymbolicLink ||
            entry.size == 0) {
          throw BackupPhotoException(code);
        }
        final output = OutputFileStream(p.join(stage, name));
        try {
          entry.writeContent(output);
        } finally {
          output.closeSync();
        }
        _readJpeg(File(p.join(stage, name)), code);
      }
    }
    return manifest;
  } finally {
    input.closeSync();
  }
}

Future<void> _removeTemp(FileSystemEntity entry) async {
  try {
    await entry.delete(recursive: entry is Directory);
  } on FileSystemException {
    // Cleanup is best effort after the database commit or ZIP publication.
  }
}
