import '../core/l10n.dart';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'common.dart';
import 'record_detail.dart';

String _norm(String s) {
  const from = 'áčďéěíňóřšťúůýžäöü';
  const to = 'acdeeinorstuuyzaou';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

enum SortBy { priority, term, newest, oldest, location }

const _sortLabels = {
  SortBy.priority: 'Podle priority',
  SortBy.term: 'Podle termínu',
  SortBy.newest: 'Nejnovější',
  SortBy.oldest: 'Nejstarší',
  SortBy.location: 'Podle lokality',
};

String _items(int n) =>
    '$n ${n == 1
        ? 'položka'
        : n < 5
        ? 'položky'
        : 'položek'}';
String _itemsGen(int n) => '$n ${n == 1 ? 'položky' : 'položek'}';

/// Galerie záznamů jednoho typu s filtry, hledáním a hromadným výběrem.
class Gallery extends StatefulWidget {
  final RecordType type;
  const Gallery({super.key, required this.type});

  @override
  State<Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<Gallery> with AutomaticKeepAliveClientMixin {
  String _status = '_open'; // _open, _all nebo název stavu
  String _q = '';
  SortBy _sort = SortBy.priority;
  final _selected = <String>{}; // uuid vybraných záznamů
  bool _busy = false;

  @override
  bool get wantKeepAlive => true;

  RecordType get type => widget.type;

  List<Record> _filtered(Repository repo, List<Record> all) {
    final cfg = repo.config;
    final q = _norm(_q.trim());
    final a = all.where((r) {
      if (_status == '_open' && type.isFinal(r.status)) return false;
      if (_status != '_open' && _status != '_all' && r.status != _status) {
        return false;
      }
      if (q.isNotEmpty &&
          !_norm(
            '${r.code} ${r.title} ${r.location} ${r.description} ${r.note} ${r.who}',
          ).contains(q)) {
        return false;
      }
      return true;
    }).toList();
    int pi(Record r) => cfg.priorityIndex(r.priority);
    int byCreated(Record x, Record y) => x.createdAt.compareTo(y.createdAt);

    a.sort(switch (_sort) {
      SortBy.priority => (
        x,
        y,
      ) => pi(x) - pi(y) != 0 ? pi(x) - pi(y) : -byCreated(x, y),
      SortBy.term => (x, y) {
        final c = repo.dueKey(x).compareTo(repo.dueKey(y));
        if (c != 0) return c;
        return pi(x) - pi(y) != 0 ? pi(x) - pi(y) : byCreated(x, y);
      },
      SortBy.newest => (x, y) => -byCreated(x, y),
      SortBy.oldest => byCreated,
      SortBy.location => (x, y) {
        final c = (x.location.isEmpty ? '~' : x.location.toLowerCase())
            .compareTo(y.location.isEmpty ? '~' : y.location.toLowerCase());
        return c != 0 ? c : pi(x) - pi(y);
      },
    });
    return a;
  }

  void _toggle(Record r) => setState(() {
    if (!_selected.remove(r.uuid)) _selected.add(r.uuid);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final repo = RepoScope.of(context);
    final all = repo.ofType(type.id);
    // smazané záznamy z výběru vypadnou samy
    _selected.removeWhere((id) => !all.any((r) => r.uuid == id));
    final list = _filtered(repo, all);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _filters(context, repo, all, list)),
              if (all.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _Empty(
                    icon: type.icon,
                    title: 'Zatím tu nic není',
                    text: 'Přidejte první záznam tlačítkem „${type.newLabel}“.',
                  ),
                )
              else if (list.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: _Empty(
                    icon: Icons.filter_alt_off_outlined,
                    title: 'Nic neodpovídá filtru',
                    text: 'Zkuste jiný stav nebo hledaný text.',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 280,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.74,
                        ),
                    itemCount: list.length,
                    itemBuilder: (c, i) => RecordCard(
                      record: list[i],
                      type: type,
                      selected: _selected.contains(list[i].uuid),
                      selecting: _selected.isNotEmpty,
                      onToggle: () => _toggle(list[i]),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_selected.isNotEmpty) _selectionBar(context, repo, all),
      ],
    );
  }

  Widget _filters(
    BuildContext context,
    Repository repo,
    List<Record> all,
    List<Record> shown,
  ) {
    final chips = <(String, String)>[
      ('_open', 'Nehotové'),
      for (final s in type.statuses) (s.name, s.name),
      ('_all', 'Vše'),
    ];
    final muted = Theme.of(context).colorScheme.outline;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (v, label) in chips)
                ChoiceChip(
                  label: LText(label),
                  selected: _status == v,
                  onSelected: (_) => setState(() => _status = v),
                ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: tr(
                      context,
                      'Hledat (název, lokalita, popis, ID, kdo)',
                    ),
                  ),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              PopupMenuButton<SortBy>(
                tooltip: tr(context, 'Řazení'),
                initialValue: _sort,
                onSelected: (v) => setState(() => _sort = v),
                itemBuilder: (c) => [
                  for (final e in _sortLabels.entries)
                    PopupMenuItem(value: e.key, child: LText(e.value)),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sort),
                      const SizedBox(width: 4),
                      LText(_sortLabels[_sort]!),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (all.isNotEmpty)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                LText('Vybrat:', style: TextStyle(fontSize: 13, color: muted)),
                TextButton(
                  onPressed: () => setState(
                    () => _selected.addAll(shown.map((r) => r.uuid)),
                  ),
                  child: const LText('zobrazené'),
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _selected.addAll(
                      all
                          .where((r) => !type.isFinal(r.status))
                          .map((r) => r.uuid),
                    ),
                  ),
                  child: const LText('nehotové'),
                ),
                LText(
                  '${tr(context, '· zobrazeno')} ${shown.length} ${tr(context, ' z ').trim()} ${all.length}',
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// Lišta hromadných akcí nad vybranými záznamy.
  Widget _selectionBar(
    BuildContext context,
    Repository repo,
    List<Record> all,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final picked = all.where((r) => _selected.contains(r.uuid)).toList();
    final n = picked.length;

    Future<void> run(
      Future<int> Function() action,
      String Function(int) done,
    ) async {
      setState(() => _busy = true);
      try {
        final changed = await action();
        if (mounted) setState(_selected.clear);
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: LText(done(changed))));
        }
      } on ValidationError catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: LText(e.message)));
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: LText('Změny se nepodařilo uložit.')),
          );
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }

    return Material(
      color: scheme.inverseSurface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 96, 8),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              LText(
                'Vybráno ${_items(n)}',
                style: TextStyle(
                  color: scheme.onInverseSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              PopupMenuButton<String>(
                enabled: !_busy,
                tooltip: tr(context, 'Změnit stav vybraných'),
                onSelected: (st) async {
                  if (!await confirm(
                    context,
                    Localizations.localeOf(context).languageCode == 'en'
                        ? 'Change status of $n records to ${tr(context, st)}?'
                        : 'Změnit stav ${_itemsGen(n)} na „$st“?',
                    'Změnit stav',
                  )) {
                    return;
                  }
                  await run(
                    () => repo.setStatusMany(picked, st),
                    (c) => Localizations.localeOf(context).languageCode == 'en'
                        ? 'Status ${tr(context, st)} set for $c records.'
                        : 'Stav „$st“ nastaven u ${_itemsGen(c)}.',
                  );
                },
                itemBuilder: (c) => [
                  for (final s in type.statuses)
                    PopupMenuItem(value: s.name, child: LText(s.name)),
                ],
                child: _BarButton(Icons.flag_outlined, 'Změnit stav', scheme),
              ),
              if (type.has(RecordField.assigned))
                InkWell(
                  onTap: _busy
                      ? null
                      : () async {
                          final v = await _askDate(
                            context,
                            Localizations.localeOf(context).languageCode == 'en'
                                ? '${tr(context, type.assignedLabel)} for $n records'
                                : '${type.assignedLabel} pro ${_itemsGen(n)}',
                          );
                          if (v == null) return;
                          await run(
                            () => repo.setAssignedMany(picked, v),
                            (c) => v.isEmpty
                                ? 'Datum smazáno u ${_itemsGen(c)}.'
                                : Localizations.localeOf(context)
                                          .languageCode ==
                                      'en'
                                ? 'Date ${formatDay(v, context)} set for $c records.'
                                : 'Datum ${formatDay(v)} nastaveno u ${_itemsGen(c)}.',
                          );
                        },
                  child: _BarButton(
                    Icons.event_available_outlined,
                    type.assignedLabel,
                    scheme,
                  ),
                ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onInverseSurface,
                ),
                onPressed: () => setState(_selected.clear),
                child: const LText('Zrušit výběr'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Vrátí RRRR-MM-DD, '' (vymazat datum) nebo null (zpět).
  Future<String?> _askDate(BuildContext context, String title) async {
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: LText(title),
        content: const LText(
          'Nastavit datum, nebo ho u vybraných položek vymazat?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const LText('Zpět'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'clear'),
            child: const LText('Vymazat datum'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'pick'),
            child: const LText('Vybrat datum'),
          ),
        ],
      ),
    );
    if (action == 'clear') return '';
    if (action != 'pick' || !context.mounted) return null;
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    return d == null ? null : isoDay(d);
  }
}

class _BarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final ColorScheme scheme;
  const _BarButton(this.icon, this.label, this.scheme);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Icon(icon, size: 18, color: scheme.onSurface),
        LText(
          label,
          style: TextStyle(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// Karta v galerii. Klepnutím se z ní „vysune“ detail, zaškrtávátkem (nebo dlouhým
/// podržením) se vybere pro hromadné akce.
class RecordCard extends StatelessWidget {
  final Record record;
  final RecordType type;
  final bool selected;
  final bool selecting;
  final VoidCallback onToggle;
  const RecordCard({
    super.key,
    required this.record,
    required this.type,
    required this.selected,
    required this.selecting,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    final cfg = repo.config;
    final r = record;
    final prio = cfg.priority(r.priority);
    final st = type.status(r.status);
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.outline;
    final term = termTag(context, repo, r);
    final due = dueTag(context, repo, r);
    final sub = [
      r.location.isEmpty ? tr(context, 'Lokalita neuvedena') : r.location,
      if (r.who.isNotEmpty) r.who,
    ].join(' · ');

    return Card(
      shape: selected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: scheme.primary, width: 2.5),
            )
          : null,
      child: InkWell(
        onTap: selecting ? onToggle : () => openDetail(context, r),
        onLongPress: onToggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 5, color: prio.color),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  r.photos.isEmpty
                      ? PhotoPlaceholder(icon: type.icon)
                      : PhotoImage(r.photos.first.uuid),
                  Positioned(
                    left: 4,
                    top: 4,
                    child: Material(
                      color: Colors.black45,
                      shape: const CircleBorder(),
                      child: Checkbox(
                        value: selected,
                        onChanged: (_) => onToggle(),
                        side: const BorderSide(color: Colors.white, width: 2),
                        shape: const CircleBorder(),
                      ),
                    ),
                  ),
                  if (r.photos.length > 1)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.photo_library_outlined,
                              size: 13,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 3),
                            LText(
                              '${r.photos.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      Tag(r.priority, prio.color),
                      Tag(r.status, st.color),
                      ?term,
                      ?due,
                    ],
                  ),
                  Text(
                    r.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      height: 1.2,
                    ),
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  Text(
                    r.code,
                    style: TextStyle(
                      fontSize: 11,
                      color: muted,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _Empty({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          LText(title, style: Theme.of(context).textTheme.titleMedium),
          LText(text, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
