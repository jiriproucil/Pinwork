import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/l10n.dart';
import '../data/date_validation.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/workspace.dart';

pw.MemoryImage? _loadReportPhoto(Uint8List? bytes) {
  if (bytes == null ||
      bytes.length < 4 ||
      bytes[bytes.length - 2] != 0xff ||
      bytes.last != 0xd9) {
    return null;
  }
  try {
    return pw.MemoryImage(_reportPhoto(bytes));
  } catch (_) {
    // A damaged JPEG should get the same placeholder as a missing file.
    // Never fall back to embedding the original with its metadata.
    return null;
  }
}

/// Pinwork stores JPEGs with baked orientation. Removing the EXIF segment
/// from the export copy preserves image quality and leaves local files intact.
Uint8List _reportPhoto(Uint8List jpeg) {
  final orientation = img.decodeJpgExif(jpeg)?.imageIfd.orientation ?? 1;
  final stripped = img.injectJpgExif(jpeg, img.ExifData());
  if (orientation == 1 && stripped != null && !_hasMetadata(stripped)) {
    return stripped;
  }
  // Normalize older rotated JPEGs and nonstandard files with extra APP
  // segments. Only the decoded pixels may go back into the report.
  final decoded = img.decodeJpg(jpeg);
  if (decoded == null) throw const FormatException('Invalid JPEG');
  final pixels = img.bakeOrientation(decoded)
    ..exif = img.ExifData()
    ..iccProfile = null;
  return img.encodeJpg(pixels, quality: 92);
}

bool _hasMetadata(Uint8List bytes) {
  // Additional EXIF/XMP, IPTC and comment markers must not leak into a PDF.
  for (var i = 1; i < bytes.length; i++) {
    if (bytes[i - 1] == 0xff &&
        (bytes[i] == 0xe1 || bytes[i] == 0xed || bytes[i] == 0xfe)) {
      return true;
    }
  }
  return false;
}

enum ReportField {
  company('Název firmy'),
  date('Datum reportu'),
  count('Počet záznamů'),
  pages('Čísla stran'),
  handwrittenNote('Místo pro ruční poznámku'),
  signature('Podpis při dokončení'),
  title('Název'),
  code('Kód záznamu'),
  type('Typ záznamu'),
  status('Stav'),
  priority('Priorita'),
  location('Lokalita'),
  who('Kdo'),
  assigned('Zadáno'),
  term('Lhůta'),
  due('Termín do'),
  created('Vytvořeno'),
  updated('Poslední úprava'),
  resolved('Vyřešeno'),
  description('Popis'),
  note('Poznámka'),
  photos('Fotografie'),
  uuid('UUID záznamu'),
  device('ID zařízení');

  final String label;
  const ReportField(this.label);
  bool get isHeader => index <= pages.index;
}

Future<Uint8List> buildReport(
  Repository repo,
  List<Record> records,
  Set<ReportField> fields,
  Set<String> omittedPhotos,
  DateTime now, {
  bool onePerPage = false,
}) async {
  final workspace = Workspace(repo);
  if (records.any((r) => r.companyId != workspace.companyId)) {
    throw ValidationError('Firma nebo data se změnily. Otevřete okno znovu.');
  }
  final organization = repo.organization;
  await repo.verifyProfile(records: records);
  workspace.check(repo);
  final en = repo.language == 'en';
  String translate(String s) => en ? english[s] ?? s : s;
  String day(DateTime d) => en ? isoDay(d) : '${d.day}. ${d.month}. ${d.year}';
  String stamp(DateTime? d) {
    if (d == null) return '';
    final local = d.toLocal();
    return '${day(local)} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String dateValue(String value) {
    final d = DateTime.tryParse(value);
    if (d == null) return '';
    return value.length == 16 ? stamp(d) : day(d);
  }

  final regular = pw.Font.ttf(
    await rootBundle.load('assets/report/roboto-regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/report/roboto-bold.ttf'),
  );
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  const blue = PdfColor.fromInt(0xff244c80);
  List<pw.Widget> heading() => [
    pw.Text(
      translate('Report evidence'),
      style: pw.TextStyle(
        fontSize: 24,
        fontWeight: pw.FontWeight.bold,
        color: blue,
      ),
    ),
    if (fields.contains(ReportField.company) && organization.isNotEmpty)
      pw.Text(organization),
    if (fields.contains(ReportField.date))
      pw.Text('${translate(ReportField.date.label)}: ${day(now)}'),
    if (fields.contains(ReportField.count))
      pw.Text('${translate(ReportField.count.label)}: ${records.length}'),
  ];
  final body = <pw.Widget>[...heading()];
  const margin = 38.0;
  List<Photo> selectedPhotos(Record r) => fields.contains(ReportField.photos)
      ? r.photos.where((p) => !omittedPhotos.contains(p.uuid)).toList()
      : [];
  final totalSheets = onePerPage
      ? records.fold<int>(
          0,
          (sum, r) => sum + math.max(1, (selectedPhotos(r).length + 3) ~/ 4),
        )
      : 0;
  var sheet = 0;
  var hasPrintedPhotos = false;
  for (final r in records) {
    if (!onePerPage && fields.every((f) => f.isHeader)) break;
    final details = <pw.Widget>[
      pw.SizedBox(height: 12),
      pw.Divider(color: blue),
    ];
    final metadata = <pw.Widget>[];
    final paragraphs = <pw.Widget>[];
    for (final field in ReportField.values.where(fields.contains)) {
      if (field.isHeader || field == ReportField.photos) continue;
      final value = switch (field) {
        ReportField.title => r.title,
        ReportField.code => r.code,
        ReportField.type => translate(repo.config.type(r.type).singular),
        ReportField.location => r.location,
        ReportField.who => r.who,
        ReportField.status => translate(r.status),
        ReportField.priority => translate(r.priority),
        ReportField.term => translate(r.term),
        ReportField.assigned =>
          r.assigned.isNotEmpty && !isValidDay(r.assigned)
              ? translate('Neplatné datum zadání.')
              : dateValue(r.assigned),
        ReportField.due => switch (repo.deadline(r)) {
          final due? => dateValue(due),
          null => r.due.isEmpty ? '' : translate('Neplatný termín.'),
        },
        ReportField.created => stamp(r.createdAt),
        ReportField.updated => stamp(r.updatedAt),
        ReportField.resolved => stamp(r.resolvedAt),
        ReportField.description => r.description,
        ReportField.note => r.note,
        ReportField.uuid => r.uuid,
        ReportField.device => r.deviceId,
        _ => '',
      };
      if (value.isEmpty) continue;
      if (field == ReportField.title) {
        details.add(
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 15,
              fontWeight: pw.FontWeight.bold,
              color: blue,
            ),
          ),
        );
      } else {
        final textFields =
            field == ReportField.description || field == ReportField.note;
        (textFields ? paragraphs : metadata).add(
          pw.RichText(
            overflow: pw.TextOverflow.span,
            text: pw.TextSpan(
              style: const pw.TextStyle(fontSize: 10, lineSpacing: 2),
              children: [
                pw.TextSpan(
                  text: '${translate(field.label)}: ',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
                pw.TextSpan(text: value),
              ],
            ),
          ),
        );
      }
    }
    if (onePerPage) {
      for (var i = 0; i < metadata.length; i += 2) {
        details.add(
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(child: metadata[i]),
              pw.SizedBox(width: 8),
              i + 1 < metadata.length
                  ? pw.Expanded(child: metadata[i + 1])
                  : pw.Spacer(),
            ],
          ),
        );
      }
    } else {
      details.addAll(metadata);
    }
    details.addAll(paragraphs);
    final photos = selectedPhotos(r);
    final photoHeading = [
      translate('Fotografie'),
      if (!onePerPage && fields.contains(ReportField.code)) r.code,
      if (!onePerPage && fields.contains(ReportField.title)) r.title,
    ].join(' · ');
    final grids = <pw.Widget>[];
    for (var offset = 0; offset < photos.length; offset += 4) {
      final cells = <pw.Widget>[];
      for (final photo in photos.skip(offset).take(4)) {
        final bytes = await repo.photoBytes(photo.uuid);
        workspace.check(repo);
        final image = _loadReportPhoto(bytes);
        cells.add(
          pw.Expanded(
            child: pw.Container(
              height: 186,
              padding: const pw.EdgeInsets.all(2),
              child: image == null
                  ? pw.Center(
                      child: pw.Text(translate('Fotografie není dostupná.')),
                    )
                  : pw.Image(image, fit: pw.BoxFit.contain),
            ),
          ),
        );
      }
      grids.add(
        pw.Container(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.SizedBox(height: 5),
              pw.Text(
                photoHeading,
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              for (var i = 0; i < cells.length; i += 2)
                pw.Row(
                  children: [
                    cells[i],
                    i + 1 < cells.length ? cells[i + 1] : pw.Spacer(),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    final writing = <pw.Widget>[
      if (fields.contains(ReportField.handwrittenNote))
        _writingArea(translate('Ruční poznámka'), lines: 3),
      if (fields.contains(ReportField.signature))
        _writingArea(
          translate('Potvrzuji dokončení úkolu svým podpisem.'),
          lines: 1,
        ),
    ];
    if (onePerPage) {
      for (var group = 0; group == 0 || group < grids.length; group++) {
        final number = ++sheet;
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(margin),
            build: (_) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                ...heading(),
                pw.Expanded(
                  child: pw.FittedBox(
                    fit: pw.BoxFit.scaleDown,
                    alignment: pw.Alignment.topLeft,
                    child: pw.SizedBox(
                      width: PdfPageFormat.a4.width - 2 * margin,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                        children: [
                          ...details,
                          if (grids.isNotEmpty) grids[group],
                        ],
                      ),
                    ),
                  ),
                ),
                ...writing,
                if (fields.contains(ReportField.pages))
                  pw.Align(
                    alignment: pw.Alignment.centerRight,
                    child: pw.Text(
                      '$number / $totalSheets',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
              ],
            ),
          ),
        );
      }
    } else {
      body.addAll([
        if (grids.isNotEmpty && hasPrintedPhotos)
          pw.NewPage()
        else
          pw.NewPage(freeSpace: 72),
        ...details,
      ]);
      for (final (i, grid) in grids.indexed) {
        if (i > 0) body.add(pw.NewPage());
        body.add(grid);
      }
      if (grids.isNotEmpty) hasPrintedPhotos = true;
      body.addAll(writing);
    }
  }
  if (!onePerPage || records.isEmpty) {
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(38),
        maxPages: 100000,
        build: (_) => body,
        footer: fields.contains(ReportField.pages)
            ? (c) => pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(
                  '${c.pageNumber} / ${c.pagesCount}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              )
            : null,
      ),
    );
  }
  final result = await doc.save();
  await repo.verifyExportRecords(records);
  workspace.check(repo);
  return result;
}

pw.Widget _writingArea(String label, {required int lines}) => pw.Container(
  padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Text(
        label,
        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
      ),
      for (var i = 0; i < lines; i++)
        pw.Container(
          height: 26,
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(width: 0.5, color: PdfColors.grey600),
            ),
          ),
        ),
    ],
  ),
);
