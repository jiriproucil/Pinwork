import 'package:sqflite/sqflite.dart';

import '../core/config.dart';

/// Preserve reserved numbers and bring each counter up to the highest stored
/// number, including soft-deleted records and codes in the other language.
Future<void> seedCompanySequences(DatabaseExecutor db) async {
  final suffix = RegExp(r'-(\d{4})-(\d{4,})$');
  final types = {for (final t in defaultConfig.types) t.id: t};
  final maxima = <(String, int), int>{};
  for (final row in await db.query('records', columns: ['company_id', 'type', 'code'])) {
    final match = suffix.firstMatch(row['code'] as String);
    final type = types[row['type']];
    if (match == null || type == null) continue;
    final key = (type.sequenceFor(row['company_id'] as String), int.parse(match[1]!));
    final number = int.tryParse(match[2]!);
    if (number != null && number > (maxima[key] ?? 0)) maxima[key] = number;
  }
  for (final entry in maxima.entries) {
    await db.rawInsert('''
      INSERT INTO sequences(prefix, year, last) VALUES (?, ?, ?)
      ON CONFLICT(prefix, year) DO UPDATE SET last = max(last, excluded.last)
    ''', [entry.key.$1, entry.key.$2, entry.value]);
  }
}
