import '../core/l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/config.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'common.dart';
import 'record_form.dart';

/// Otevře detail jako „okno v okně“, které se plynule zvětší z karty v galerii.
void openDetail(
  BuildContext cardContext,
  Record record, {
  bool justSaved = false,
}) {
  final box = cardContext.findRenderObject() as RenderBox?;
  final from = box != null && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  Navigator.of(cardContext).push(
    PageRouteBuilder(
      opaque: false,
      barrierDismissible: true,
      barrierLabel: tr(cardContext, 'Zavřít'),
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 340),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (c, anim, _) => _DetailOverlay(
        uuid: record.uuid,
        from: from,
        animation: anim,
        justSaved: justSaved,
      ),
    ),
  );
}

class _DetailOverlay extends StatelessWidget {
  final String uuid;
  final bool justSaved;
  final Rect? from;
  final Animation<double> animation;
  const _DetailOverlay({
    required this.uuid,
    required this.justSaved,
    required this.from,
    required this.animation,
  });

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(
      parent: animation,
      curve: Curves.fastOutSlowIn,
      reverseCurve: Curves.easeInCubic,
    );
    return LayoutBuilder(
      builder: (context, c) {
        final screen = Offset.zero & c.biggest;
        final narrow = c.maxWidth < 640;
        final margin = narrow ? 8.0 : 32.0;
        final w = (c.maxWidth - 2 * margin).clamp(0.0, 960.0);
        final h = c.maxHeight - 2 * margin;
        final to = Rect.fromCenter(center: screen.center, width: w, height: h);
        final start =
            from ??
            Rect.fromCenter(
              center: screen.center,
              width: w * 0.6,
              height: h * 0.6,
            );

        return AnimatedBuilder(
          animation: curve,
          builder: (context, child) {
            final t = curve.value;
            final rect = Rect.lerp(start, to, t)!;
            return Stack(
              children: [
                Positioned.fromRect(
                  rect: rect,
                  child: Material(
                    elevation: 12 * t,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(12 + 4 * t),
                    color: Theme.of(context).colorScheme.surface,
                    child: Opacity(
                      opacity: ((t - 0.25) / 0.75).clamp(0.0, 1.0),
                      // obsah má pevnou cílovou velikost, aby se během animace nepřeskládával
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        minWidth: to.width,
                        maxWidth: to.width,
                        minHeight: to.height,
                        maxHeight: to.height,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
          child: _DetailContent(uuid: uuid, justSaved: justSaved),
        );
      },
    );
  }
}

class _DetailContent extends StatefulWidget {
  final String uuid;
  final bool justSaved;
  const _DetailContent({required this.uuid, required this.justSaved});

  @override
  State<_DetailContent> createState() => _DetailContentState();
}

class _DetailContentState extends State<_DetailContent> {
  bool _deleting = false;
  late String? _feedback = widget.justSaved ? 'Uloženo' : null;

  Future<void> _delete(Repository repo, Record record) async {
    if (_deleting) return;
    final route = ModalRoute.of(context)!;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirm(
      context,
      '${tr(context, 'Smazat')} ${record.code} „${record.title}“?',
      'Smazat',
      danger: true,
    );
    if (!confirmed || !mounted || _deleting) return;
    setState(() => _deleting = true);
    try {
      await repo.delete(record);
    } catch (error) {
      if (mounted) setState(() => _deleting = false);
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: LText(
              error is StorageConflict
                  ? error.message
                  : 'Záznam se nepodařilo smazat.',
            ),
          ),
        );
      }
      return;
    }
    if (!mounted || !route.isActive) return;
    final message = '${record.code} ${tr(context, 'smazáno')}';
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    final r = repo.byUuid(widget.uuid);
    if (r == null) {
      // Another window may have deleted the record under an open edit form.
      // Keep that draft open, but do not leave an empty detail behind it.
      if (!_deleting) {
        final route = ModalRoute.of(context)!;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && route.isActive && repo.byUuid(widget.uuid) == null) {
            Navigator.of(context).removeRoute(route);
          }
        });
      }
      return const SizedBox.shrink();
    }
    final cfg = repo.config;
    final type = cfg.type(r.type);
    final prio = cfg.priority(r.priority);
    final st = type.status(r.status);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    final route = ModalRoute.of(context)!;

    void edit() async {
      if (_deleting || !route.isCurrent) return;
      final saved = await openForm(context, type: type, existing: r);
      if (mounted && saved != null) setState(() => _feedback = 'Uloženo');
    }

    void copy() async {
      if (_deleting || !route.isCurrent) return;
      String message;
      try {
        await copyRecords(repo, [r], details: true);
        message = 'Zkopírováno';
      } on StorageConflict catch (error) {
        message = error.message;
      } catch (_) {
        message = 'Kopírování se nezdařilo.';
      }
      if (mounted) setState(() => _feedback = message);
    }

    final feedback = _feedback == 'Uloženo' && repo.reloadIssue != null
        ? repo.reloadIssue
        : _feedback;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(height: 6, color: prio.color),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Icon(type.icon, size: 20, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  identifier: 'pinwork.detail.code',
                  liveRegion: true,
                  child: SelectableText(
                    feedback == 'Uloženo' || feedback == 'Zkopírováno'
                        ? '${tr(context, feedback!)} ${r.code} · ${tr(context, type.singular)}'
                        : '${tr(context, type.singular)} · ${r.code}',
                    style: TextStyle(
                      color: muted,
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              Semantics(
                identifier: 'pinwork.detail.copy',
                child: IconButton(
                  tooltip:
                      "${tr(context, 'Kopírovat záznam')} (JSON, ${shortcutLabel('Shift+C')})",
                  icon: const Icon(Icons.copy_outlined),
                  onPressed: _deleting ? null : copy,
                ),
              ),
              Semantics(
                identifier: 'pinwork.detail.close',
                child: IconButton(
                  tooltip: tr(context, 'Zavřít'),
                  icon: const Icon(Icons.close),
                  onPressed: _deleting ? null : () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
        if (feedback != null &&
            feedback != 'Uloženo' &&
            feedback != 'Zkopírováno')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              liveRegion: true,
              child: LText(
                feedback,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              if (r.photos.isNotEmpty) ...[
                _PhotoStrip(photos: r.photos),
                const SizedBox(height: 16),
              ],
              Semantics(
                identifier: 'pinwork.detail.title',
                child: Text(
                  r.title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Tag(r.priority, prio.color),
                  Tag(r.status, st.color),
                  ?termTag(context, repo, r),
                  ?dueTag(context, repo, r),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 32,
                children: [
                  _Field(
                    'Lokalita',
                    r.location.isEmpty ? tr(context, 'neuvedeno') : r.location,
                  ),
                  if (r.who.isNotEmpty) _Field('Kdo', r.who),
                  if (r.due.isNotEmpty)
                    _Field('Termín do', formatDay(r.due, context)),
                  if (r.term.isNotEmpty)
                    _Field(type.termLabel, tr(context, r.term)),
                  if (type.has(RecordField.assigned))
                    _Field(
                      type.assignedLabel,
                      r.assigned.isEmpty
                          ? tr(context, 'zatím ne')
                          : formatDay(r.assigned, context),
                    ),
                ],
              ),
              _Field('Popis', r.description.isEmpty ? '—' : r.description),
              if (r.note.isNotEmpty) _Field('Poznámka', r.note),
              _Field(
                'Historie',
                '${tr(context, 'Vytvořeno')} ${formatDate(r.createdAt)} · ${tr(context, 'upraveno')} ${formatDate(r.updatedAt)}'
                    '${r.resolvedAt != null ? ' · ${tr(context, 'vyřešeno')} ${formatDate(r.resolvedAt)}' : ''}',
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            spacing: 8,
            children: [
              Semantics(
                identifier: 'pinwork.detail.delete',
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  icon: const Icon(Icons.delete_outline),
                  label: const LText('Smazat'),
                  onPressed: _deleting ? null : () => _delete(repo, r),
                ),
              ),
              const Spacer(),
              Semantics(
                identifier: 'pinwork.detail.edit',
                child: Tooltip(
                  message: shortcutLabel('E'),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: const LText('Upravit'),
                    onPressed: _deleting ? null : edit,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return withRecordShortcuts(
      context,
      enabled: !_deleting,
      bindings: {
        primaryShortcut(LogicalKeyboardKey.keyE): edit,
        primaryShortcut(LogicalKeyboardKey.keyC, shift: true): copy,
      },
      child: content,
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final String value;
  const _Field(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        LText(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
        SelectableText(
          value,
          style: const TextStyle(fontSize: 15, height: 1.4),
        ),
      ],
    ),
  );
}

/// Fotky v detailu – listování, klepnutím celá obrazovka se zoomem.
class _PhotoStrip extends StatefulWidget {
  final List<Photo> photos;
  const _PhotoStrip({required this.photos});

  @override
  State<_PhotoStrip> createState() => _PhotoStripState();
}

class _PhotoStripState extends State<_PhotoStrip> {
  final _ctrl = PageController(keepPage: false);
  int _i = 0;

  @override
  void didUpdateWidget(_PhotoStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final photos = widget.photos;
    if (identical(photos, oldWidget.photos)) return;
    final visible = oldWidget.photos[_i].uuid;
    final index = photos.indexWhere((p) => p.uuid == visible);
    final next = index < 0 ? _i.clamp(0, photos.length - 1) : index;
    if (next == _i) return;
    _i = next;
    final target = photos[next].uuid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _ctrl.hasClients &&
          next < widget.photos.length &&
          widget.photos[next].uuid == target) {
        _ctrl.jumpToPage(next);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _go(int d) {
    final n = (_i + d).clamp(0, widget.photos.length - 1);
    _ctrl.animateToPage(
      n,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photos;
    return LayoutBuilder(
      builder: (context, c) {
        final maxH = MediaQuery.sizeOf(context).height * 0.42;
        final h = (c.maxWidth * 0.62).clamp(160.0, maxH < 160 ? 160.0 : maxH);
        return Column(
          children: [
            SizedBox(
              height: h,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  children: [
                    PageView.builder(
                      controller: _ctrl,
                      itemCount: p.length,
                      onPageChanged: (i) => setState(() => _i = i),
                      itemBuilder: (c, i) => GestureDetector(
                        onTap: () => _fullscreen(context, i),
                        child: Container(
                          color: Colors.black,
                          child: PhotoImage(
                            p[i].uuid,
                            thumb: false,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                    if (p.length > 1) ...[
                      if (_i > 0)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _NavBtn(Icons.chevron_left, () => _go(-1)),
                        ),
                      if (_i < p.length - 1)
                        Align(
                          alignment: Alignment.centerRight,
                          child: _NavBtn(Icons.chevron_right, () => _go(1)),
                        ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: LText(
                            '${_i + 1} / ${p.length}',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _fullscreen(BuildContext context, int start) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (c) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
          ),
          body: PageView.builder(
            controller: PageController(initialPage: start),
            itemCount: widget.photos.length,
            itemBuilder: (c, i) => InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: PhotoImage(
                  widget.photos[i].uuid,
                  thumb: false,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _NavBtn(this.icon, this.onTap);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(6),
    child: IconButton.filled(
      style: IconButton.styleFrom(
        backgroundColor: Colors.black45,
        foregroundColor: Colors.white,
      ),
      icon: Icon(icon),
      onPressed: onTap,
    ),
  );
}
