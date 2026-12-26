import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/l10n.dart';
import '../data/models.dart';
import '../data/repository.dart';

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
    if (fields.contains(ReportField.company) && repo.organization.isNotEmpty)
      pw.Text(repo.organization),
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
        ReportField.assigned => dateValue(r.assigned),
        ReportField.due => dateValue(
          repo.dueKey(r).length >= 10 ? repo.dueKey(r) : '',
        ),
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
    final grids = <pw.Widget>[];
    for (var offset = 0; offset < photos.length; offset += 4) {
      final cells = <pw.Widget>[];
      for (final photo in photos.skip(offset).take(4)) {
        final bytes = await repo.photoBytes(photo.uuid);
        cells.add(
          pw.Expanded(
            child: pw.Container(
              height: 186,
              padding: const pw.EdgeInsets.all(2),
              child: bytes == null
                  ? pw.Center(
                      child: pw.Text(translate('Fotografie není dostupná.')),
                    )
                  : pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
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
                translate('Fotografie'),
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
  if (onePerPage && records.isNotEmpty) return doc.save();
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
  return doc.save();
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
