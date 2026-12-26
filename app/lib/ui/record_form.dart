import '../core/l10n.dart';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/config.dart';
import '../data/image_prep.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/workspace.dart';
import 'common.dart';

/// Otevře formulář pro nový záznam daného typu nebo úpravu existujícího.
Future<void> openForm(
  BuildContext context, {
  required RecordType type,
  Record? existing,
}) {
  final workspace = Workspace(RepoScope.read(context));
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          RecordFormPage(type: type, existing: existing, workspace: workspace),
    ),
  );
}

/// Nová fotka ve formuláři – zmenšuje se hned po přidání, uloží se s formulářem.
class _Pending {
  final String key;
  final String name;
  PreparedPhoto? prepared;
  bool failed = false;
  _Pending(this.key, this.name);
}

const _imageExt = [
  'jpg',
  'jpeg',
  'png',
  'webp',
  'gif',
  'bmp',
  'tif',
  'tiff',
  'heic',
  'heif',
];

class RecordFormPage extends StatefulWidget {
  final RecordType type;
  final Record? existing;
  final Workspace workspace;
  const RecordFormPage({
    super.key,
    required this.type,
    required this.workspace,
    this.existing,
  });

  @override
  State<RecordFormPage> createState() => _RecordFormPageState();
}

class _RecordFormPageState extends State<RecordFormPage> {
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _locationFocus = FocusNode();
  final _desc = TextEditingController();
  final _note = TextEditingController();
  final _who = TextEditingController();
  final _whoFocus = FocusNode();
  late String _status;
  late String _priority;
  String _term = '';
  String _due = '';
  String _assigned = '';

  Record? _existing;
  final _pending = <_Pending>[];
  final _removed = <String>{};
  bool _dirty = false;
  bool _saving = false;
  bool _dragging = false;
  String? _error;
  int _formKey = 0; // změnou se po vyčištění formuláře znovu sestaví pole

  final _picker = ImagePicker();
  late final bool _hasCamera =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  bool get _isDesktop =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  RecordType get type => widget.type;

  @override
  void initState() {
    super.initState();
    _existing = widget.existing;
    _fill(_existing);
    for (final c in [_title, _location, _who, _desc, _note]) {
      c.addListener(_markDirty);
    }
  }

  void _fill(Record? r) {
    _title.text = r?.title ?? '';
    _desc.text = r?.description ?? '';
    _note.text = r?.note ?? '';
    _location.text = r?.location ?? '';
    _status = r?.status ?? type.statuses.first.name;
    _priority = r?.priority ?? type.defaultPriority;
    _term = r?.term ?? '';
    _who.text = r?.who ?? '';
    _due = r?.due ?? '';
    _assigned = r?.assigned ?? '';
    _pending.clear();
    _removed.clear();
    _dirty = false;
    _error = null;
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _locationFocus.dispose();
    _who.dispose();
    _whoFocus.dispose();
    _desc.dispose();
    _note.dispose();
    super.dispose();
  }

  List<Photo> get _keptPhotos => (_existing?.photos ?? const <Photo>[])
      .where((p) => !_removed.contains(p.uuid))
      .toList();

  int get _photoTotal => _keptPhotos.length + _pending.length;

  /* ---------------- fotky ---------------- */

  Future<void> _addFiles(Iterable<XFile> files) async {
    var skipped = 0;
    for (final file in files) {
      if (!mounted || _saving) return;
      final name = file.name;
      if (_photoTotal >= Limits.photosPerRecord) {
        _toast('Maximální počet fotek je ${Limits.photosPerRecord}.');
        break;
      }
      final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
      if (ext.isNotEmpty && !_imageExt.contains(ext)) {
        skipped++;
        continue;
      }
      final p = _Pending(UniqueKey().toString(), name);
      setState(() {
        _pending.add(p);
        _dirty = true;
      });
      try {
        final prepared = await preparePhoto(await file.readAsBytes());
        if (!mounted) return;
        if (prepared == null) {
          _pending.remove(p);
          _toast(
            ext == 'heic' || ext == 'heif'
                ? '$name: formát HEIC zatím neumím převést. Uložte fotku jako JPEG.'
                : '$name: fotku nejde načíst.',
          );
        } else {
          p.prepared = prepared;
        }
      } catch (_) {
        p.failed = true;
      }
      if (mounted) setState(() {});
    }
    if (skipped > 0) _toast('Některé soubory nejsou obrázky a byly vynechány.');
  }

  Future<void> _pickGallery() async {
    try {
      await _addFiles(await _picker.pickMultiImage());
    } catch (_) {
      _toast('Výběr fotografie se nepodařil.');
    }
  }

  Future<void> _pickCamera() async {
    try {
      final file = await _picker.pickImage(source: ImageSource.camera);
      if (file != null) await _addFiles([file]);
    } catch (_) {
      _toast('Výběr fotografie se nepodařil.');
    }
  }

  /* ---------------- uložení ---------------- */

  Future<void> _save() async {
    if (_saving) return;
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Vyplňte název.');
      return;
    }
    if (_pending.any((p) => p.failed)) {
      _toast(
        'Odeberte fotografie označené jako chybné a zkuste je přidat znovu.',
      );
      return;
    }
    if (_pending.any((p) => p.prepared == null)) {
      _toast('Počkejte, fotky se ještě připravují…');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = RepoScope.read(context);
    final wasNew = _existing == null;
    try {
      widget.workspace.check(repo);
      final draft =
          RecordDraft(type: type.id, status: _status, priority: _priority)
            ..title = _title.text
            ..location = _location.text
            ..term = _term
            ..who = _who.text
            ..due = _due
            ..assigned = _assigned
            ..description = _desc.text
            ..note = _note.text;
      final saved = await repo.save(
        existing: _existing,
        draft: draft,
        newPhotos: [
          for (final p in _pending)
            if (p.prepared != null) p.prepared!,
        ],
        removedPhotos: _removed,
      );
      if (!mounted) return;
      final message = repo.reloadIssue == null
          ? '${tr(context, 'Uloženo')} ${saved.code}'
          : tr(context, repo.reloadIssue!);
      if (wasNew) {
        // formulář se vyčistí pro další zápis
        setState(() {
          _existing = null;
          _fill(null);
          _formKey++;
        });
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                repo.reloadIssue == null
                    ? '$message. ${tr(context, 'Můžete zadat další.')}'
                    : message,
              ),
            ),
          );
      } else {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } on ValidationError catch (e) {
      if (mounted) _showSaveError(e.message);
    } on StorageConflict catch (e) {
      if (mounted) _showSaveError(e.message);
    } catch (e) {
      if (mounted) _showSaveError('Uložení se nepodařilo: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showSaveError(String message) {
    setState(() => _error = message);
    _toast(message);
  }

  void _toast(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: LText(t)));
  }

  /* ---------------- UI ---------------- */

  @override
  Widget build(BuildContext context) {
    final cfg = RepoScope.of(context).config;
    final e = _existing;
    final dirty = _dirty || _pending.isNotEmpty || _removed.isNotEmpty;

    return PopScope(
      canPop: !dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        if (await confirm(
          context,
          tr(context, 'Máte neuložené změny. Opravdu odejít?'),
          'Zahodit změny',
          danger: true,
        )) {
          if (context.mounted) {
            setState(() {
              _dirty = false;
              _pending.clear();
              _removed.clear();
            });
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) Navigator.pop(context);
            });
          }
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            e == null
                ? tr(context, type.newLabel)
                : '${tr(context, 'Úprava')} · ${e.code}',
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: LText(_saving ? 'Ukládám…' : 'Uložit'),
              ),
            ),
          ],
        ),
        body: _lockedWhileSaving(
          DropTarget(
            onDragEntered: (_) => setState(() => _dragging = true),
            onDragExited: (_) => setState(() => _dragging = false),
            onDragDone: (d) {
              setState(() => _dragging = false);
              _addFiles(d.files);
            },
            child: Stack(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(
                      key: ValueKey('form$_formKey'),
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                      children: [
                        _photosSection(context),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _title,
                          enabled: !_saving,
                          maxLength: Limits.title,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: tr(context, 'Název *'),
                            hintText: tr(context, type.titleHint),
                            errorText:
                                _error != null && _title.text.trim().isEmpty
                                ? _error
                                : null,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _locationField(context),
                        const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (c, box) {
                            final status = DropdownButtonFormField<String>(
                              initialValue: _status,
                              decoration: InputDecoration(
                                labelText: tr(context, 'Stav'),
                              ),
                              items: [
                                for (final s in type.statuses)
                                  DropdownMenuItem(
                                    value: s.name,
                                    child: LText(s.name),
                                  ),
                              ],
                              onChanged: (v) => setState(() {
                                _status = v!;
                                _dirty = true;
                              }),
                            );
                            final assigned = DateField(
                              label: type.assignedLabel,
                              value: _assigned,
                              onChanged: (v) => setState(() {
                                _assigned = v;
                                _dirty = true;
                              }),
                            );
                            final due = DateField(
                              label: 'Termín do',
                              value: _due.split('T').first,
                              onChanged: (v) => setState(() {
                                _due = v.isNotEmpty && _due.contains('T')
                                    ? v + _due.substring(10)
                                    : v;
                                _dirty = true;
                              }),
                            );
                            // pole podle typu záznamu, po dvou vedle sebe
                            final fields = <Widget>[
                              status,
                              if (type.has(RecordField.who)) _whoField(context),
                              if (type.has(RecordField.term))
                                _repairDeadline(context, cfg.termNames)
                              else if (type.has(RecordField.due))
                                due,
                              if (type.id == 'task' && _due.isNotEmpty)
                                _timeField(context),
                              if (type.has(RecordField.assigned)) assigned,
                            ];
                            if (box.maxWidth < 520) {
                              return Column(spacing: 16, children: fields);
                            }
                            return Column(
                              spacing: 16,
                              children: [
                                for (var i = 0; i < fields.length; i += 2)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 12,
                                    children: [
                                      Expanded(child: fields[i]),
                                      Expanded(
                                        child: i + 1 < fields.length
                                            ? fields[i + 1]
                                            : const SizedBox(),
                                      ),
                                    ],
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: _priority,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr(context, 'Priorita'),
                          ),
                          items: [
                            for (final priority in cfg.priorities)
                              DropdownMenuItem(
                                value: priority.name,
                                child: Row(
                                  spacing: 8,
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 12,
                                      color: priority.color,
                                    ),
                                    LText(priority.name),
                                  ],
                                ),
                              ),
                          ],
                          onChanged: (value) {
                            if (value == null || value == _priority) return;
                            setState(() {
                              _priority = value;
                              _dirty = true;
                            });
                          },
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _desc,
                          enabled: !_saving,
                          maxLength: Limits.description,
                          minLines: 3,
                          maxLines: 10,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: tr(context, 'Popis'),
                            alignLabelWithHint: true,
                            hintText: tr(
                              context,
                              'Co přesně je špatně, co je potřeba udělat, materiál…',
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _note,
                          enabled: !_saving,
                          maxLength: Limits.note,
                          minLines: 2,
                          maxLines: 10,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: tr(context, 'Poznámka'),
                            alignLabelWithHint: true,
                            hintText: tr(context, 'Průběh, domluva…'),
                            suffixIcon: IconButton(
                              tooltip: tr(context, 'Vložit datum a čas'),
                              icon: const Icon(Icons.more_time),
                              onPressed: () {
                                final line = '${nowStamp()} – ';
                                final t = _note.text.trimRight();
                                _note.text = t.isEmpty ? line : '$t\n$line';
                                _note.selection = TextSelection.collapsed(
                                  offset: _note.text.length,
                                );
                              },
                            ),
                          ),
                        ),
                        if (_error != null &&
                            _title.text.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          LText(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_dragging)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary
                              .withValues(alpha: 0.08),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 3,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Material(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 14,
                            ),
                            child: LText(
                              'Pusťte fotky sem',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _lockedWhileSaving(Widget child) => ExcludeFocus(
    excluding: _saving,
    child: AbsorbPointer(absorbing: _saving, child: child),
  );

  Widget _repairDeadline(BuildContext context, List<String> terms) {
    const calendar = 'calendar';
    final choices = ['', ...terms, calendar];
    Widget label(String choice, {bool selected = false}) {
      if (choice == calendar) {
        return Text(
          selected && _due.isNotEmpty
              ? formatDay(_due, context)
              : tr(context, 'Vybrat datum z kalendáře'),
        );
      }
      return LText(
        choice.isEmpty ? '— neurčeno —' : choice,
        style: choice == terms.firstOrNull
            ? const TextStyle(color: urgentColor, fontWeight: FontWeight.w600)
            : null,
      );
    }

    return InputDecorator(
      decoration: InputDecoration(labelText: tr(context, type.termLabel)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isDense: true,
          isExpanded: true,
          value: _due.isNotEmpty ? calendar : _term,
          items: [
            for (final choice in choices)
              DropdownMenuItem(value: choice, child: label(choice)),
          ],
          selectedItemBuilder: (_) => [
            for (final choice in choices) label(choice, selected: true),
          ],
          onChanged: (choice) async {
            if (choice == null) return;
            String date = '';
            if (choice == calendar) {
              final picked = await pickDay(context, _due);
              if (!mounted || picked == null) return;
              date = isoDay(picked);
            }
            setState(() {
              _due = date;
              _term = choice == calendar ? '' : choice;
              _dirty = true;
            });
          },
        ),
      ),
    );
  }

  Widget _timeField(BuildContext context) {
    final hasTime = _due.contains('T');
    // Keep the selected wall time visible even when the local clock skips it.
    final parsed = hasTime ? DateTime.tryParse('${_due}Z') : null;
    final time = parsed == null
        ? null
        : TimeOfDay(hour: parsed.hour, minute: parsed.minute);
    void setTime(String suffix) => setState(() {
      _due = _due.substring(0, 10) + suffix;
      _dirty = true;
    });
    return InkWell(
      onTap: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: time ?? TimeOfDay.now(),
        );
        if (mounted && picked != null) {
          setTime(
            'T${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
          );
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: tr(context, 'Čas termínu (volitelné)'),
          prefixIcon: const Icon(Icons.schedule),
          suffixIcon: time == null
              ? null
              : IconButton(
                  tooltip: tr(context, 'Vymazat čas'),
                  icon: const Icon(Icons.clear),
                  onPressed: () => setTime(''),
                ),
        ),
        isEmpty: time == null,
        child: Text(time?.format(context) ?? ''),
      ),
    );
  }

  Widget _whoField(BuildContext context) => _suggestField(
    controller: _who,
    focus: _whoFocus,
    options: RepoScope.of(context).people,
    label: 'Kdo to udělá',
    hint: type.id == 'task'
        ? 'Pro sebe nechte prázdné'
        : 'kdo má úkol na starost',
    icon: Icons.person_outline,
    maxLength: Limits.who,
  );

  Widget _locationField(BuildContext context) => _suggestField(
    controller: _location,
    focus: _locationFocus,
    options: RepoScope.of(context).locations,
    label: 'Lokalita',
    hint: 'např. Sklad, 2. patro, hala B',
    icon: Icons.place_outlined,
    maxLength: Limits.location,
  );

  /// Textové pole s našeptávačem dříve zadaných hodnot.
  Widget _suggestField({
    required TextEditingController controller,
    required FocusNode focus,
    required List<String> options,
    required String label,
    required String hint,
    required IconData icon,
    required int maxLength,
  }) {
    final places = options;
    return RawAutocomplete<String>(
      textEditingController: controller,
      focusNode: focus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        if (q.isEmpty) return places;
        return places.where(
          (p) => p.toLowerCase().contains(q) && p.toLowerCase() != q,
        );
      },
      onSelected: (_) => _markDirty(),
      fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextField(
        enabled: !_saving,
        controller: ctrl,
        focusNode: focus,
        maxLength: maxLength,
        decoration: InputDecoration(
          labelText: tr(context, label),
          hintText: tr(context, hint),
          prefixIcon: Icon(icon),
        ),
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260, maxWidth: 520),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final o in options)
                  ListTile(
                    dense: true,
                    title: Text(o),
                    onTap: () => onSelected(o),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _photosSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final kept = _keptPhotos;
    final empty = _photoTotal == 0;
    final canAdd = _photoTotal < Limits.photosPerRecord;

    Widget addButton(IconData icon, String label, VoidCallback onTap) =>
        Material(
          color: empty
              ? scheme.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: empty ? scheme.primary : scheme.outline),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                Icon(
                  icon,
                  size: empty ? 34 : 24,
                  color: empty ? scheme.primary : scheme.outline,
                ),
                LText(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: empty ? 15 : 13,
                    color: empty ? scheme.primary : scheme.outline,
                  ),
                ),
              ],
            ),
          ),
        );

    final buttons = [
      if (_hasCamera)
        addButton(Icons.photo_camera_outlined, 'Vyfotit', _pickCamera),
      addButton(
        Icons.photo_library_outlined,
        _isDesktop ? 'Vybrat soubory' : 'Vybrat z galerie',
        _pickGallery,
      ),
    ];

    final tiles = <Widget>[
      for (final p in kept)
        _PhotoTile(
          image: PhotoImage(p.uuid),
          onRemove: () => setState(() {
            _removed.add(p.uuid);
            _dirty = true;
          }),
        ),
      for (final p in _pending)
        _PhotoTile(
          image: p.prepared != null
              ? Image.memory(p.prepared!.thumb, fit: BoxFit.cover)
              : const PhotoPlaceholder(),
          label: p.failed
              ? 'Chyba'
              : p.prepared == null
              ? 'Připravuji…'
              : 'Nová',
          error: p.failed,
          onRemove: () => setState(() => _pending.remove(p)),
        ),
      if (canAdd && !empty) ...buttons,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Row(
          children: [
            LText('Fotografie', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(width: 6),
            if (!empty)
              LText(
                '($_photoTotal / ${Limits.photosPerRecord})',
                style: TextStyle(color: scheme.outline),
              ),
          ],
        ),
        if (empty)
          SizedBox(
            height: 120,
            child: Row(
              spacing: 10,
              children: [for (final b in buttons) Expanded(child: b)],
            ),
          )
        else
          GridView.extent(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            maxCrossAxisExtent: 120,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: tiles,
          ),
        if (_isDesktop)
          LText(
            'Fotky můžete také přetáhnout myší z Průzkumníka souborů. Zmenší se na max. $fullMaxPx px.',
            style: TextStyle(fontSize: 13, color: scheme.outline),
          ),
      ],
    );
  }
}

class _PhotoTile extends StatelessWidget {
  final Widget image;
  final String? label;
  final bool error;
  final VoidCallback onRemove;
  const _PhotoTile({
    required this.image,
    required this.onRemove,
    this.label,
    this.error = false,
  });

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Stack(
      fit: StackFit.expand,
      children: [
        image,
        if (error)
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.red, width: 3),
            ),
          ),
        Positioned(
          top: 4,
          right: 4,
          child: IconButton.filled(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            style: IconButton.styleFrom(
              backgroundColor: Colors.black54,
              foregroundColor: Colors.white,
            ),
            tooltip: tr(context, 'Odebrat fotku'),
            icon: const Icon(Icons.close),
            onPressed: onRemove,
          ),
        ),
        if (label != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black54,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              child: LText(
                label!,
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ),
      ],
    ),
  );
}
