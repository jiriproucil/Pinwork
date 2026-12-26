import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../core/search.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/workspace.dart';
import 'common.dart';
import 'quick_draft.dart';
import 'record_detail.dart';
import 'record_form.dart';

/// The dialog only selects an action. All changes still go through the normal
/// company switcher or the record form and its conflict checks.
Future<void> showQuickActions(
  BuildContext context,
  ValueChanged<String> switchCompany,
) async {
  final repo = RepoScope.read(context);
  final workspace = Workspace(repo);
  final route = ModalRoute.of(context)!;
  final choice = await showDialog<_Choice>(
    context: context,
    builder: (_) => _QuickPanel(workspace),
  );
  if (!context.mounted || !route.isCurrent || !workspace.matches(repo)) return;
  switch (choice) {
    case _Company(:final id):
      if (id != repo.companyId) switchCompany(id);
    case _Hit(:final record):
      final current = repo.byUuid(record.uuid);
      if (current != null) openDetail(context, current);
    case _Preview(:final draft, :final existing):
      final saved = await openForm(
        context,
        type: repo.config.type(draft.type),
        existing: existing,
        initialDraft: draft,
      );
      if (saved != null &&
          context.mounted &&
          route.isCurrent &&
          workspace.matches(repo) &&
          repo.byUuid(saved.uuid) != null) {
        openDetail(context, saved, justSaved: true);
      }
    case _Hint() || null:
      return;
  }
}

sealed class _Choice {}

class _Hit extends _Choice {
  final Record record;
  _Hit(this.record);
}

class _Preview extends _Choice {
  final RecordDraft draft;
  final Record? existing;
  _Preview(this.draft, [this.existing]);
}

class _Company extends _Choice {
  final String id, name;
  _Company(this.id, this.name);
}

class _Hint extends _Choice {
  final String command, title;
  final IconData icon;
  _Hint(this.command, this.title, this.icon);
}

List<_Choice> _choices(Repository repo, String input) {
  final text = input.trim();
  if (text.startsWith('/') && text.contains(RegExp(r'[\r\n\u2028\u2029]'))) {
    throw ValidationError('Zadejte jeden příkaz na jednom řádku.');
  }
  if (text.isEmpty || text == '/') {
    final en = repo.language == 'en';
    return [
      _Hint(
        en ? '/open' : '/otevrene',
        'Otevřené záznamy',
        Icons.inbox_outlined,
      ),
      _Hint(
        en ? '/overdue' : '/po-terminu',
        'Po termínu',
        Icons.event_busy_outlined,
      ),
      _Hint(en ? '/task' : '/ukol', 'Nový úkol', Icons.task_alt),
      _Hint(en ? '/issue' : '/zavada', 'Nová závada', Icons.build_outlined),
      _Hint(en ? '/idea' : '/napad', 'Nový nápad', Icons.lightbulb_outline),
      _Hint(en ? '/done' : '/hotovo', 'Dokončit podle kódu', Icons.done_all),
      _Hint(
        en ? '/company' : '/firma',
        'Přepnout firmu',
        Icons.business_outlined,
      ),
    ];
  }
  final draft = quickDraft(repo.config, text);
  if (draft != null) return [_Preview(draft)];
  final command = text.startsWith('/') ? text.split(RegExp(r'\s')).first : '';
  final argument = text.substring(command.length).trim();
  final q = normalizeSearch(argument);
  bool Function(Record) include;
  switch (normalizeSearch(command)) {
    case '/firma' || '/company':
      final companies = [
        for (final e in repo.companyDisplayNames.entries)
          if (normalizeSearch(e.value).contains(q)) _Company(e.key, e.value),
      ];
      if (companies.isEmpty) throw ValidationError('Firma nenalezena.');
      for (final company in companies) {
        if (company.name.toLowerCase() == argument.toLowerCase()) {
          return [company];
        }
      }
      return companies;
    case '/hotovo' || '/done':
      // Never use fuzzy search, a code fragment or another company's record.
      final matches = repo.records
          .where(
            (r) =>
                r.code.toLowerCase() == argument.toLowerCase() ||
                r.localCode.toLowerCase() == argument.toLowerCase(),
          )
          .toList();
      if (argument.isEmpty || matches.length != 1) {
        throw ValidationError('Zadejte přesný kód záznamu v aktivní firmě.');
      }
      final original = matches.single;
      if (!repo.isOpen(original)) {
        throw ValidationError('Záznam je už uzavřený.');
      }
      if (!repo.config.type(original.type).isFinal('Hotovo')) {
        throw ValidationError('Neplatný stav.');
      }
      return [
        _Preview(RecordDraft.from(original)..status = 'Hotovo', original),
      ];
    case '/otevrene' || '/open':
      include = repo.isOpen;
    case '/po-terminu' || '/overdue':
      include = repo.isOverdue;
    case '':
      include = (_) => true;
    default:
      throw ValidationError('Neznámý příkaz. Pro nabídku zadejte /.');
  }

  final records = repo.records
      .where((r) => include(r) && matchesSearch(r, q))
      .toList();
  final exact = {
    if (q.isNotEmpty)
      for (final r in records)
        if (normalizeSearch(r.localCode) == q || normalizeSearch(r.code) == q)
          r.uuid,
  };
  records.sort((a, b) {
    if (exact.contains(a.uuid) != exact.contains(b.uuid)) {
      return exact.contains(a.uuid) ? -1 : 1;
    }
    final priority = repo.config
        .priorityIndex(a.priority)
        .compareTo(repo.config.priorityIndex(b.priority));
    if (priority != 0) return priority;
    final due = repo.compareDue(a, b);
    return due == 0 ? b.updatedAt.compareTo(a.updatedAt) : due;
  });
  return records.map(_Hit.new).toList();
}

class _QuickPanel extends StatefulWidget {
  final Workspace workspace;
  const _QuickPanel(this.workspace);
  @override
  State<_QuickPanel> createState() => _QuickPanelState();
}

class _QuickPanelState extends State<_QuickPanel> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  List<_Choice> _items = [];
  int _index = 0;
  String? _error, _copyMessage;
  bool get _hasResults =>
      _error == null && (_items.isEmpty || _items.first is _Hit);
  double get _extent => 68 * MediaQuery.textScalerOf(context).scale(14) / 14;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refresh();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _refresh({bool queryChanged = false}) {
    final repo = RepoScope.of(context);
    final selected = !queryChanged && _index >= 0 && _index < _items.length
        ? _items[_index]
        : null;
    _error = _copyMessage = null;
    try {
      widget.workspace.check(repo);
      _items = _choices(repo, _text.text);
    } on ValidationError catch (error) {
      _error = error.message;
      _items = [];
    }
    // Clock ticks and window activation refresh results between keypresses.
    // Follow the selection by identity, even when a new deadline sorts first.
    _index = switch (selected) {
      _Hit(:final record) => _items.indexWhere(
        (item) => item is _Hit && item.record.uuid == record.uuid,
      ),
      _Company(:final id) => _items.indexWhere(
        (item) => item is _Company && item.id == id,
      ),
      _Hint() when _items.firstOrNull is _Hint => _index,
      null when !queryChanged && _index < 0 => -1,
      // Ambiguous company names require an explicit choice.
      _ => _items.length > 1 && _items.first is _Company ? -1 : 0,
    };
  }

  void _changed() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _refresh(queryChanged: true));
  }

  void _move(int step) {
    if (_items.isEmpty) return;
    setState(() => _index = (_index + step).clamp(0, _items.length - 1));
    if (!_scroll.hasClients) return;
    final height = _scroll.position.viewportDimension;
    final top = _index * _extent;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + _extent > _scroll.offset + height) {
      _scroll.jumpTo(top + _extent - height);
    }
  }

  void _choose(int index) {
    if (index < 0 ||
        index >= _items.length ||
        !ModalRoute.of(context)!.isCurrent) {
      return;
    }
    final choice = _items[index];
    if (choice is _Hint) {
      _text.text = '${choice.command} ';
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
      _focus.requestFocus();
      _changed();
      return;
    }
    Navigator.pop(context, choice);
  }

  Future<void> _copy() async {
    final items = _items;
    if (!_hasResults) return;
    final repo = RepoScope.read(context);
    String message;
    try {
      widget.workspace.check(repo);
      await copyRecords(
        repo,
        items.cast<_Hit>().map((item) => item.record).toList(),
      );
      message = 'Zkopírováno';
    } on StorageConflict catch (error) {
      message = error.message;
    } catch (_) {
      message = 'Kopírování se nezdařilo.';
    }
    if (mounted && identical(items, _items)) {
      setState(() => _copyMessage = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    final theme = Theme.of(context);
    final hits = _hasResults;
    final title =
        _error ??
        switch (_items.firstOrNull) {
          _Hint() => 'Příkazy',
          _Company() =>
            _index < 0
                ? 'Vyberte firmu šipkami nebo kliknutím.'
                : 'Přepnout firmu',
          _Preview() => 'Enter otevře návrh. Uložení potvrďte ve formuláři.',
          _Hit() || null => 'Počet záznamů',
        };
    final summary = [
      tr(context, title),
      if (hits) '${_items.length}',
      if (_copyMessage != null) tr(context, _copyMessage!),
    ].join(' · ');
    // Keep the search field still as the result list grows and shrinks.
    final top = ((MediaQuery.sizeOf(context).height - 650) / 2).clamp(
      18.0,
      170.0,
    );
    return Dialog(
      backgroundColor: theme.colorScheme.surface,
      alignment: Alignment.topCenter,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      insetPadding: EdgeInsets.fromLTRB(14, top, 14, 18),
      constraints: const BoxConstraints(maxWidth: 680, maxHeight: 650),
      child: CallbackShortcuts(
        bindings: {
          primaryShortcut(LogicalKeyboardKey.keyC, shift: true): _copy,
          primaryShortcut(LogicalKeyboardKey.keyK): () {
            _focus.requestFocus();
            _text.selection = TextSelection(
              baseOffset: 0,
              extentOffset: _text.text.length,
            );
          },
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
              child: Row(
                children: [
                  Icon(
                    Icons.business_outlined,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      identifier: 'pinwork.quick.company',
                      label: tr(context, 'Aktivní firma'),
                      child: Text(
                        repo.companyLabel(widget.workspace.companyId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'Zavřít'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1),
                  const SingleActivator(
                    LogicalKeyboardKey.enter,
                    includeRepeats: false,
                  ): () =>
                      _choose(_index),
                  const SingleActivator(
                    LogicalKeyboardKey.numpadEnter,
                    includeRepeats: false,
                  ): () =>
                      _choose(_index),
                },
                child: Semantics(
                  identifier: 'pinwork.quick.input',
                  child: TextField(
                    autofocus: true,
                    // A single-line field silently removes pasted line breaks
                    // before validation, joining commands and even record codes.
                    minLines: 1,
                    maxLines: 2,
                    textInputAction: TextInputAction.done,
                    controller: _text,
                    focusNode: _focus,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      labelText: tr(context, 'Hledání a příkazy'),
                      hintText: tr(
                        context,
                        'Kód, text nebo příkaz začínající /',
                      ),
                    ),
                    onChanged: (_) => _changed(),
                    onEditingComplete: () {},
                    onSubmitted: (_) => _choose(_index),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      identifier: 'pinwork.quick.summary',
                      liveRegion: true,
                      child: Text(
                        summary,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: _error == null
                              ? theme.colorScheme.primary
                              : theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                  if (_items.firstOrNull is _Hint &&
                      MediaQuery.sizeOf(context).width > 520)
                    Flexible(
                      flex: 3,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: LText(
                          'Šipky pro výběr · Enter otevře · Esc zavře',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ),
                  if (hits)
                    Semantics(
                      identifier: 'pinwork.quick.copy',
                      child: IconButton(
                        tooltip:
                            "${tr(context, 'Kopírovat výsledky jako JSON')} (${shortcutLabel('Shift+C')})",
                        onPressed: _copy,
                        icon: const Icon(Icons.copy_outlined, size: 20),
                      ),
                    )
                  else
                    const SizedBox(height: 40),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: _items.isEmpty
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: LText(_helpText(hits)),
                    )
                  : SizedBox(
                      height: _items.length * _extent,
                      child: ListView.builder(
                        controller: _scroll,
                        itemExtent: _extent,
                        itemCount: _items.length,
                        itemBuilder: (_, i) => _row(repo, i),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _helpText(bool results) {
    if (results) return 'Zkuste jiný stav nebo hledaný text.';
    final command = normalizeSearch(_text.text.trim()).split(' ').first;
    return switch (command) {
      '/hotovo' || '/done' => 'Například /hotovo UKOL-2026-0042',
      '/napad' || '/idea' => 'Například /napad Lavička | lokalita=Zahrada',
      '/zavada' ||
      '/issue' => 'Například /zavada Rozbitý zámek | lokalita=Sklad',
      '/ukol' ||
      '/task' => 'Například /ukol Kontrola vrat | kdo=Jana | priorita=vysoka',
      _ => 'Pro zobrazení všech příkazů zadejte /.',
    };
  }

  Widget _row(Repository repo, int i) {
    final choice = _items[i];
    final (icon, title, subtitle) = switch (choice) {
      _Hint(:final command, :final title, :final icon) => (
        icon,
        tr(context, title),
        command,
      ),
      _Company(:final name, :final id) => (
        Icons.business_outlined,
        name,
        tr(context, id == repo.companyId ? 'Aktivní firma' : 'Přepnout firmu'),
      ),
      _Hit(:final record) => (
        repo.config.type(record.type).icon,
        record.title,
        [
          record.localCode,
          tr(context, record.status),
          tr(context, record.priority),
          if (repo.deadline(record) case final due?)
            due.replaceFirst('T', ' ')
          else if (record.due.isNotEmpty)
            tr(context, 'Neplatný termín.'),
          if (record.who.isNotEmpty) record.who,
        ].join(' · '),
      ),
      _Preview(:final draft, :final existing) => (
        Icons.edit_outlined,
        draft.title,
        [
          existing?.localCode ??
              tr(context, repo.config.type(draft.type).newLabel),
          tr(context, draft.status),
          tr(context, draft.priority),
          if (draft.due.isNotEmpty) draft.due.replaceFirst('T', ' '),
          if (draft.who.isNotEmpty) draft.who,
        ].join(' · '),
      ),
    };
    final selected = _index == i;
    return Semantics(
      identifier: 'pinwork.quick.result.$i',
      selected: selected,
      child: ListTile(
        dense: true,
        selected: selected,
        selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
        leading: Icon(icon),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: selected ? const Icon(Icons.keyboard_return, size: 18) : null,
        onTap: () => _choose(i),
      ),
    );
  }
}
