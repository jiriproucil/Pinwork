import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'company_sequences.dart';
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
      await Isolate.run(() => _writeZip(staged, photoPath, manifest));
      if (Platform.isMacOS) {
        await const MethodChannel(
          'cz.pinwork/backups',
        ).invokeMethod<void>('save', {'source': staged, 'destination': path});
      } else {
        await File(staged).rename(path);
      }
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
        final old = await tx.query('photos', columns: ['uuid']);
        for (final table in ['photos', 'records', 'sequences']) {
          await tx.delete(table);
        }
        await tx.delete('meta', where: _portableSettings);
        final batch = tx.batch();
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
          final record = Record.fromMap(row);
          if (record.companyId != Record.originalCompany &&
              !settings.containsKey('company:${record.companyId}')) {
            throw _invalid;
          }
          batch.insert('records', record.toMap());
        }
        final keptIds = <String>{};
        for (final row in _rows(manifest, 'photos')) {
          final photo = Photo.fromMap(row);
          final id = await _installPhoto(stage, photo.uuid, installed);
          batch.insert('photos', {...photo.toMap(), 'uuid': id});
          keptIds.add(id);
        }
        await batch.commit(noResult: true);
        await seedCompanySequences(tx);
        if ((await tx.rawQuery('PRAGMA foreign_key_check(photos)'))
            .isNotEmpty) {
          throw _invalid;
        }
        return old
            .map((row) => row['uuid'] as String)
            .where((id) => !keptIds.contains(id))
            .toList();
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
    String id,
    List<File> installed,
  ) async {
    var targetId = id;
    // Photo files are immutable. Reuse an identical local copy. If a file
    // differs, allocate a new pair so rollback can still serve the old photo.
    for (final name in _names(id)) {
      final existing = File(p.join(photos.path, name));
      if (await existing.exists() &&
          !listEquals(
            await existing.readAsBytes(),
            await File(p.join(stage.path, name)).readAsBytes(),
          )) {
        targetId = const Uuid().v4();
        break;
      }
    }
    for (final suffix in ['.jpg', '_t.jpg']) {
      final dest = File(p.join(photos.path, '$targetId$suffix'));
      if (await dest.exists()) continue;
      await File(p.join(stage.path, '$id$suffix')).rename(dest.path);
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

void _writeZip(String path, String photoPath, Map<String, Object> manifest) {
  final zip = ZipFileEncoder()..create(path, level: ZipFileEncoder.store);
  try {
    zip.addArchiveFile(ArchiveFile.string(_manifestName, jsonEncode(manifest)));
    for (final row in manifest['photos'] as List<Map<String, Object?>>) {
      for (final name in _names(row['uuid'] as String)) {
        final file = File(p.join(photoPath, name));
        if (file.lengthSync() == 0) throw _invalid;
        zip.addFileSync(file, 'photos/$name');
      }
    }
  } finally {
    zip.closeSync();
  }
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
    if (manifest['format'] != 'pinwork' || !{1, 2}.contains(manifest['version'])) {
      throw _invalid;
    }
    final seen = <String>{};
    for (final row in _rows(manifest, 'photos')) {
      final id = row['uuid'] as String;
      if (!seen.add(id.toLowerCase())) throw _invalid;
      for (final name in _names(id)) {
        final entry = archive.findFile('photos/$name');
        if (entry == null ||
            !entry.isFile ||
            entry.isSymbolicLink ||
            entry.size == 0) {
          throw _invalid;
        }
        final output = OutputFileStream(p.join(stage, name));
        try {
          entry.writeContent(output);
        } finally {
          output.closeSync();
        }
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
