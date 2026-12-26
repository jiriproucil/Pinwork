import '../core/l10n.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';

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
  return '${l.day}. ${l.month}. ${l.year} ${l.hour}:${l.minute.toString().padLeft(2, '0')}';
}

String nowStamp() {
  final l = DateTime.now();
  return '${l.day}. ${l.month}. ${l.year} ${l.hour}:${l.minute.toString().padLeft(2, '0')}';
}

/// RRRR-MM-DD → „12. 11. 2026“.
String formatDay(String iso, [BuildContext? context]) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  final day = context == null
      ? '${d.day}. ${d.month}. ${d.year}'
      : MaterialLocalizations.of(context).formatMediumDate(d);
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
