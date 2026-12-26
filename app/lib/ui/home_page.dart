import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../data/repository.dart';
import '../data/workspace.dart';
import 'common.dart';
import 'dashboard.dart';
import 'gallery.dart';
import 'quick_actions.dart';
import 'record_form.dart';
import 'report_dialog.dart';
import 'settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int page = 0;
  int type = 0;

  bool get _ready => !changingCompany && ModalRoute.of(context)!.isCurrent;

  void _quickActions() {
    if (!_ready) return;
    showQuickActions(context, (id) => changeCompany(id, fromMenu: false));
  }

  void _report() {
    if (!_ready || RepoScope.read(context).records.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ReportDialog(),
    );
  }

  void create() async {
    if (!_ready) return;
    final repo = RepoScope.read(context);
    final workspace = Workspace(repo);
    final chosen = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const LText('Nový záznam'),
        children: [
          for (var i = 0; i < repo.config.types.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, i),
              child: ListTile(
                leading: Icon(
                  repo.config.types[i].icon,
                  color: repo.config.types[i].color,
                ),
                title: LText(repo.config.types[i].newLabel),
              ),
            ),
        ],
      ),
    );
    if (chosen != null &&
        mounted &&
        !changingCompany &&
        workspace.matches(repo)) {
      await openForm(context, type: repo.config.types[chosen]);
    }
  }

  bool changingCompany = false;

  Future<void> changeCompany(String? id, {bool fromMenu = true}) async {
    if (changingCompany) return;
    final repo = RepoScope.read(context);
    setState(() => changingCompany = true);
    try {
      if (id == null) {
        var name = '';
        final result = await showDialog<String>(
          context: context,
          builder: (dialog) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
              title: const LText('Přidat firmu'),
              content: TextField(
                autofocus: true,
                maxLength: 80,
                decoration: InputDecoration(
                  labelText: tr(context, 'Název firmy'),
                ),
                onChanged: (value) => update(() => name = value.trim()),
                onSubmitted: (_) {
                  if (name.isNotEmpty) Navigator.pop(dialog, name);
                },
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const LText('Zpět'),
                ),
                FilledButton(
                  onPressed: name.isEmpty
                      ? null
                      : () => Navigator.pop(dialog, name),
                  child: const LText('Přidat firmu'),
                ),
              ],
            ),
          ),
        );
        if (result == null) return;
        await repo.addCompany(result);
      } else {
        await repo.selectCompany(id);
      }
      if (fromMenu && mounted && MediaQuery.sizeOf(context).width < 900) {
        Navigator.maybePop(context);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: LText(
              error is StorageConflict
                  ? error.message
                  : 'Změnu firmy se nepodařilo uložit.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => changingCompany = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    final s = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final desktop =
        !kIsWeb &&
        const [
          TargetPlatform.windows,
          TargetPlatform.macOS,
          TargetPlatform.linux,
        ].contains(defaultTargetPlatform);
    final companies = repo.companyDisplayNames;
    final titles = ['Přehled', 'Evidence', 'Termíny', 'Nastavení'];
    const destinations = ['overview', 'records', 'schedule', 'settings'];
    final icons = [
      Icons.space_dashboard_outlined,
      Icons.layers_outlined,
      Icons.calendar_today_outlined,
      Icons.settings_outlined,
    ];
    final navigation = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 30, 24, 28),
          child: Row(
            spacing: 12,
            children: [
              Icon(
                Icons.fact_check_rounded,
                color: Color(0xFF2563EB),
                size: 32,
              ),
              Expanded(
                child: Text(
                  'Pinwork',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LayoutBuilder(
            builder: (context, constraints) => MenuAnchor(
              crossAxisUnconstrained: false,
              style: MenuStyle(
                fixedSize: WidgetStatePropertyAll(
                  Size.fromWidth(constraints.maxWidth),
                ),
              ),
              menuChildren: [
                for (final company in companies.entries)
                  MenuItemButton(
                    onPressed: () => changeCompany(company.key),
                    trailingIcon: company.key == repo.companyId
                        ? const Icon(Icons.check)
                        : null,
                    child: Text(
                      company.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const Divider(height: 1),
                MenuItemButton(
                  onPressed: () => changeCompany(null),
                  leadingIcon: const Icon(Icons.add),
                  child: const LText('Přidat firmu'),
                ),
              ],
              builder: (context, controller, _) => Semantics(
                identifier: 'pinwork.company',
                label: tr(context, 'Aktivní firma'),
                child: OutlinedButton(
                  onPressed: changingCompany
                      ? null
                      : () {
                          if (controller.isOpen) {
                            controller.close();
                          } else {
                            controller.open();
                          }
                        },
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          companies[repo.companyId] ??
                              tr(context, 'Moje firma'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            child: Semantics(
              identifier: 'pinwork.nav.${destinations[i]}',
              child: Tooltip(
                message: shortcutLabel('${i + 1}'),
                child: ListTile(
                  selected: page == i,
                  selectedTileColor: s.primaryContainer,
                  selectedColor: s.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  leading: Icon(icons[i], size: 22),
                  title: LText(titles[i]),
                  onTap: () {
                    setState(() => page = i);
                    if (!wide) Navigator.pop(context);
                  },
                ),
              ),
            ),
          ),
      ],
    );
    final footer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Semantics(
            identifier: 'pinwork.nav.${destinations[3]}',
            child: Tooltip(
              message: shortcutLabel('4'),
              child: ListTile(
                leading: Icon(icons[3]),
                title: LText(titles[3]),
                selected: page == 3,
                onTap: () {
                  setState(() => page = 3);
                  if (!wide) Navigator.pop(context);
                },
              ),
            ),
          ),
        ),
        const Divider(indent: 24, endIndent: 24),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            spacing: 8,
            children: [
              const Icon(Icons.computer_outlined, size: 18),
              Expanded(
                child: LText(
                  kIsWeb
                      ? 'Náhled · data jen v paměti'
                      : 'Data v tomto zařízení',
                  style: TextStyle(fontSize: 12, color: s.outline),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final nav = LayoutBuilder(
      builder: (_, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [navigation, footer],
          ),
        ),
      ),
    );
    final searchLabel =
        "${tr(context, 'Hledání a příkazy')} (${shortcutLabel('K')})";
    final search = Semantics(
      identifier: 'pinwork.quick.open',
      child: MediaQuery.sizeOf(context).width >= 1160
          ? Tooltip(
              message: searchLabel,
              child: TextButton.icon(
                onPressed: changingCompany ? null : _quickActions,
                icon: const Icon(Icons.search),
                label: Text("${tr(context, 'Příkazy')}  ${shortcutLabel('K')}"),
              ),
            )
          : IconButton(
              onPressed: changingCompany ? null : _quickActions,
              icon: const Icon(Icons.search),
              tooltip: searchLabel,
            ),
    );
    final scaffold = Scaffold(
      drawer: wide ? null : Drawer(child: SafeArea(child: nav)),
      appBar: wide
          ? null
          : AppBar(
              title: const Text('Pinwork'),
              actions: [
                search,
                Semantics(
                  identifier: 'pinwork.new',
                  child: IconButton(
                    onPressed: changingCompany ? null : create,
                    tooltip: tr(context, 'Nový záznam'),
                    icon: const Icon(Icons.add),
                  ),
                ),
              ],
            ),
      body: Row(
        children: [
          if (wide)
            Container(
              width: 242,
              decoration: BoxDecoration(
                color: s.surfaceContainerLow,
                border: Border(right: BorderSide(color: s.outlineVariant)),
              ),
              child: Material(color: Colors.transparent, child: nav),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (repo.reloadIssue case final issue?)
                  Material(
                    color: s.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: LText(
                        issue,
                        style: TextStyle(color: s.onErrorContainer),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    wide ? 32 : 20,
                    30,
                    wide ? 32 : 20,
                    24,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LText(
                              titles[page],
                              style: TextStyle(
                                fontSize: wide ? 36 : 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1,
                              ),
                            ),
                            if (page == 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: LText(
                                  'Vše důležité pro váš provoz na jednom místě.',
                                  style: TextStyle(color: s.outline),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (wide)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: search,
                        ),
                      if (page != 3 && desktop)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Semantics(
                            identifier: 'pinwork.report',
                            child: Tooltip(
                              message: shortcutLabel('P'),
                              child: OutlinedButton.icon(
                                icon: const Icon(Icons.picture_as_pdf_outlined),
                                label: const LText('PDF report'),
                                onPressed:
                                    changingCompany || repo.records.isEmpty
                                    ? null
                                    : _report,
                              ),
                            ),
                          ),
                        ),
                      if (wide && page != 3)
                        Semantics(
                          identifier: 'pinwork.new',
                          child: Tooltip(
                            message: shortcutLabel('N'),
                            child: FilledButton.icon(
                              onPressed: changingCompany ? null : create,
                              icon: const Icon(Icons.add),
                              label: const LText('Nový záznam'),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  key: ValueKey((repo.companyId, repo.restoreGeneration)),
                  child: switch (page) {
                    0 => Dashboard(
                      onCreate: create,
                      onEvidence: () => setState(() => page = 1),
                    ),
                    1 => Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Wrap(
                            spacing: 8,
                            children: [
                              for (var i = 0; i < repo.config.types.length; i++)
                                ChoiceChip(
                                  label: LText(repo.config.types[i].name),
                                  selected: type == i,
                                  onSelected: (_) => setState(() => type = i),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Gallery(
                            key: ValueKey(type),
                            type: repo.config.types[type],
                          ),
                        ),
                      ],
                    ),
                    2 => const DeadlinesPage(),
                    _ => SettingsPage(
                      onAddCompany: changingCompany
                          ? null
                          : () => changeCompany(null, fromMenu: false),
                    ),
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
    const pageKeys = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
    ];
    return CallbackShortcuts(
      bindings: {
        primaryShortcut(LogicalKeyboardKey.keyK): _quickActions,
        primaryShortcut(LogicalKeyboardKey.keyN): create,
        if (desktop) primaryShortcut(LogicalKeyboardKey.keyP): _report,
        for (var i = 0; i < pageKeys.length; i++)
          primaryShortcut(pageKeys[i]): () {
            if (_ready) setState(() => page = i);
          },
      },
      child: FocusScope(
        autofocus: true,
        child: ExcludeFocus(
          excluding: changingCompany,
          child: AbsorbPointer(absorbing: changingCompany, child: scaffold),
        ),
      ),
    );
  }
}
