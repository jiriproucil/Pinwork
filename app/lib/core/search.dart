import '../data/models.dart';

/// Both search fields accept Czech text without accents.
String normalizeSearch(String s) {
  const from = 'áčďéěíňóřšťúůýžäöü';
  const to = 'acdeeinorstuuyzaou';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

bool matchesSearch(Record r, String normalizedQuery) =>
    normalizedQuery.isEmpty ||
    normalizeSearch(
      '${r.code} ${r.title} ${r.location} ${r.description} ${r.note} ${r.who}',
    ).contains(normalizedQuery);
