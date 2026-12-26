import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/workspace.dart';

bool get _useCommand => defaultTargetPlatform == TargetPlatform.macOS;

SingleActivator primaryShortcut(LogicalKeyboardKey key, {bool shift = false}) =>
    SingleActivator(
      key,
      control: !_useCommand,
      meta: _useCommand,
      shift: shift,
      includeRepeats: false,
    );

String shortcutLabel(String key) => _useCommand ? '⌘$key' : 'Ctrl+$key';

/// Copy only explicit result fields. Never include file paths, device IDs,
/// images, deleted records or notes from a whole list of search results.
Future<void> copyRecords(
  Repository repo,
  List<Record> records, {
  bool details = false,
}) async {
  final workspace = Workspace(repo);
  // Another window can edit or delete a record without refreshing this view.
  final stored = await repo.backend.loadRecords();
  await repo.verifyProfile(records: records);
  workspace.check(repo);
  final current = {
    for (final r in stored)
      if (r.companyId == repo.companyId && r.deletedAt == null)
        r.uuid: r.updatedAt,
  };
  if (records.any(
    (r) =>
        r.companyId != repo.companyId ||
        r.deletedAt != null ||
        r.updatedAt != current[r.uuid],
  )) {
    throw const StorageConflict.record();
  }
  final now = DateTime.now();
  Map<String, Object?> entry(Record r) {
    final deadline = repo.dueKey(r);
    return {
      'code': r.code,
      'localCode': r.localCode,
      'type': r.type,
      'title': r.title,
      'status': r.status,
      'priority': r.priority,
      'location': r.location,
      'assignee': r.who,
      'due': deadline.length >= 10 ? deadline : null,
      'open': repo.isOpen(r),
      'overdue': repo.isOverdue(r, now),
      'photoCount': r.photos.length,
      if (details) ...{
        'description': r.description,
        'notes': r.note,
        'assigned': r.assigned,
        'term': r.term,
        'createdAt': r.createdAt.toIso8601String(),
        'updatedAt': r.updatedAt.toIso8601String(),
        'resolvedAt': r.resolvedAt?.toIso8601String(),
      },
    };
  }

  final text = const JsonEncoder.withIndent('  ').convert({
    'company': repo.companyLabel(repo.companyId),
    'count': records.length,
    'records': records.map(entry).toList(),
  });
  await Clipboard.setData(ClipboardData(text: text));
}

/// Zpřístupní repozitář celé aplikaci a překreslí ji při změně dat.
class RepoScope extends InheritedNotifier<Repository> {
  const RepoScope({super.key, required Repository repo, required super.child})
    : super(notifier: repo);

  static Repository of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RepoScope>()!.notifier!;

  /// Bez odběru změn – použitelné i v initState a v obsluze událostí.
  static Repository read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RepoScope>()!.notifier!;
}

String formatDate(DateTime? d) {
  if (d == null) return '';
  final l = d.toLocal();
  return '${l.day}. ${l.month}. ${l.year} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String nowStamp() => formatDate(DateTime.now());

/// RRRR-MM-DD → „12. 11. 2026“.
String formatDay(String iso, [BuildContext? context]) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  final day = context == null
      ? '${d.day}. ${d.month}. ${d.year}'
      : MaterialLocalizations.of(context).formatShortDate(d);
  if (iso.length != 16) return day;
  final time = context == null
      ? iso.substring(11)
      : TimeOfDay.fromDateTime(d).format(context);
  return '$day $time';
}

const urgentColor = Color(0xFFC62D1F);

/// Štítek s pevným termínem: „do 15. 11. 2026“, po uplynutí červeně „po termínu …“.
Widget? dueTag(BuildContext context, Repository repo, Record r) {
  if (r.due.isEmpty) return null;
  final late = repo.isOverdue(r);
  return Tag(
    '${tr(context, late ? 'po termínu' : 'do')} ${formatDay(r.due, context)}',
    late ? urgentColor : const Color(0xFF2F6FA8),
  );
}

/// Štítek lhůty (Ihned, Do týdne…); první lhůta v nastavení je urgentní.
Widget? termTag(BuildContext context, Repository repo, Record r) {
  if (r.term.isEmpty) return null;
  final urgent =
      repo.config.terms.isNotEmpty && r.term == repo.config.terms.first.name;
  return Tag(
    r.term,
    urgent ? urgentColor : Theme.of(context).colorScheme.outline,
  );
}

Future<DateTime?> pickDay(BuildContext context, String value) {
  final now = DateTime.now();
  final initial = DateTime.tryParse(value) ?? now;
  final first = DateTime(now.year - 5);
  final last = DateTime(now.year + 10, 12, 31);
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: initial.isBefore(first) ? initial : first,
    lastDate: initial.isAfter(last) ? initial : last,
  );
}

/// Pole pro výběr data (RRRR-MM-DD, prázdné = nevyplněno) s českým kalendářem.
class DateField extends StatelessWidget {
  final String label;
  final String value;
  final String? helper;
  final ValueChanged<String> onChanged;
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.helper,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () async {
        final picked = await pickDay(context, value);
        if (context.mounted && picked != null) onChanged(isoDay(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: tr(context, label),
          helperText: helper == null ? null : tr(context, helper!),
          helperMaxLines: 2,
          prefixIcon: const Icon(Icons.event_outlined),
          suffixIcon: value.isEmpty
              ? null
              : IconButton(
                  tooltip: tr(context, 'Vymazat datum'),
                  icon: const Icon(Icons.clear),
                  onPressed: () => onChanged(''),
                ),
        ),
        isEmpty: value.isEmpty,
        child: LText(value.isEmpty ? '' : formatDay(value, context)),
      ),
    );
  }
}

String photoCount(int n) =>
    '$n ${n == 1
        ? 'fotka'
        : n < 5
        ? 'fotky'
        : 'fotek'}';

/// Malý barevný štítek (priorita, stav, termín).
class Tag extends StatelessWidget {
  final String text;
  final Color color;
  const Tag(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = dark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: LText(
        tr(context, text).toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: c,
        ),
      ),
    );
  }
}

/// Obrázek fotky načtený z úložiště (náhled nebo plná verze).
class PhotoImage extends StatefulWidget {
  final String photoUuid;
  final bool thumb;
  final BoxFit fit;
  const PhotoImage(
    this.photoUuid, {
    super.key,
    this.thumb = true,
    this.fit = BoxFit.cover,
  });

  @override
  State<PhotoImage> createState() => _PhotoImageState();
}

class _PhotoImageState extends State<PhotoImage> {
  Future<Uint8List?>? _f;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _f ??= RepoScope.of(context)
        .photoBytes(widget.photoUuid, thumb: widget.thumb);
  }

  @override
  void didUpdateWidget(PhotoImage old) {
    super.didUpdateWidget(old);
    if (old.photoUuid != widget.photoUuid || old.thumb != widget.thumb) {
      _f = RepoScope.of(context)
          .photoBytes(widget.photoUuid, thumb: widget.thumb);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _f,
    builder: (context, s) {
      if (s.data != null) {
        return Image.memory(s.data!, fit: widget.fit, gaplessPlayback: true);
      }
      return const PhotoPlaceholder();
    },
  );
}

class PhotoPlaceholder extends StatelessWidget {
  final IconData icon;
  const PhotoPlaceholder({super.key, this.icon = Icons.image_outlined});

  @override
  Widget build(BuildContext context) => Container(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    alignment: Alignment.center,
    child: Icon(icon, size: 36, color: Theme.of(context).colorScheme.outline),
  );
}

Future<bool> confirm(
  BuildContext context,
  String text,
  String okLabel, {
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const LText('Zpět'),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(c).colorScheme.error,
                )
              : null,
          onPressed: () => Navigator.pop(c, true),
          child: LText(okLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}
