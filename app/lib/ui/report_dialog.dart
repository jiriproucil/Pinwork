import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../core/l10n.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/workspace.dart';
import '../report/pdf_report.dart';
import 'common.dart';

class ReportDialog extends StatefulWidget {
  const ReportDialog({super.key});
  @override
  State<ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<ReportDialog> {
  late final Repository repo;
  late final Workspace workspace;
  late final List<Record> records;
  late final Set<String> selected;
  late final Set<ReportField> fields;
  final omittedPhotos = <String>{};
  bool onePerPage = false;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    repo = RepoScope.read(context);
    workspace = Workspace(repo);
    records = repo.records;
    selected = records.map((r) => r.uuid).toSet();
    final saved = repo.reportFields;
    onePerPage = saved?.contains('onePerPage') ?? false;
    fields = ReportField.values
        .where(
          (f) => saved == null
              ? ![
                  ReportField.uuid,
                  ReportField.device,
                  ReportField.signature,
                  ReportField.handwrittenNote,
                ].contains(f)
              : saved.contains(f.name),
        )
        .toSet();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      workspace.check(repo);
      final now = DateTime.now();
      final location = await getSaveLocation(
        suggestedName: 'Pinwork-${isoDay(now)}.pdf',
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PDF',
            extensions: ['pdf'],
            uniformTypeIdentifiers: ['com.adobe.pdf'],
          ),
        ],
      );
      if (location == null || !mounted) return;
      workspace.check(repo);
      final bytes = await buildReport(
        repo,
        records.where((r) => selected.contains(r.uuid)).toList(),
        fields,
        omittedPhotos,
        now,
        onePerPage: onePerPage,
      );
      workspace.check(repo);
      final path = location.path;
      await XFile.fromData(bytes, mimeType: 'application/pdf').saveTo(path);
      if (!mounted) return;
      var message = 'PDF bylo uloženo.';
      try {
        await repo.saveReportFields({
          ...fields.map((f) => f.name),
          if (onePerPage) 'onePerPage',
        });
      } catch (_) {
        message = 'PDF bylo uloženo, ale výběr polí se nepodařilo zapamatovat.';
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final text = tr(context, message);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text('$text $path')));
    } on ValidationError catch (e) {
      if (mounted) setState(() => error = e.message);
    } on StorageConflict catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Report se nepodařilo uložit.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget selectionBar(int count, int total, void Function(bool) change) =>
      CheckboxListTile(
        tristate: true,
        value: count == 0
            ? false
            : count == total
            ? true
            : null,
        onChanged: (_) => setState(() => change(count != total)),
        title: Text('${tr(context, 'Vybrat vše')} ($count/$total)'),
      );

  Widget recordTile(Record r) {
    final checked = selected.contains(r.uuid);
    final tile = CheckboxListTile(
      value: checked,
      title: Text(r.title),
      subtitle: Text(r.code),
      onChanged: (v) =>
          setState(() => v! ? selected.add(r.uuid) : selected.remove(r.uuid)),
    );
    if (!fields.contains(ReportField.photos) || r.photos.isEmpty) return tile;
    return Column(
      children: [
        tile,
        if (checked)
          ExpansionTile(
            title: Text('${tr(context, 'Fotografie')} (${r.photos.length})'),
            children: [
              for (final (i, p) in r.photos.indexed)
                CheckboxListTile(
                  secondary: SizedBox(
                    width: 48,
                    child: PhotoImage(p.uuid, fit: BoxFit.contain),
                  ),
                  title: Text('${tr(context, 'Fotografie')} ${i + 1}'),
                  value: !omittedPhotos.contains(p.uuid),
                  onChanged: (v) => setState(
                    () => v!
                        ? omittedPhotos.remove(p.uuid)
                        : omittedPhotos.add(p.uuid),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: const LText('PDF report'),
      content: SizedBox(
        width: 530,
        height: 470,
        child: AbsorbPointer(
          absorbing: saving,
          child: DefaultTabController(
            length: 2,
            child: Column(
              children: [
                TabBar(
                  tabs: [
                    Tab(text: tr(context, 'Záznamy')),
                    Tab(text: tr(context, 'Obsah reportu')),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      Column(
                        children: [
                          selectionBar(selected.length, records.length, (all) {
                            selected.clear();
                            if (all) {
                              selected.addAll(records.map((r) => r.uuid));
                            }
                          }),
                          Expanded(
                            child: ListView.builder(
                              itemCount: records.length,
                              itemBuilder: (_, i) => recordTile(records[i]),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        children: [
                          CheckboxListTile(
                            value: onePerPage,
                            title: const LText(
                              'Každý záznam na jednu stránku A4',
                            ),
                            onChanged: (v) => setState(() => onePerPage = v!),
                          ),
                          selectionBar(
                            fields.length,
                            ReportField.values.length,
                            (all) {
                              fields.clear();
                              if (all) fields.addAll(ReportField.values);
                            },
                          ),
                          Expanded(
                            child: ListView(
                              children: [
                                for (final f in ReportField.values)
                                  CheckboxListTile(
                                    value: fields.contains(f),
                                    title: LText(f.label),
                                    onChanged: (v) => setState(
                                      () =>
                                          v! ? fields.add(f) : fields.remove(f),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (saving) const LinearProgressIndicator(),
                if (error != null)
                  LText(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const LText('Zavřít'),
        ),
        FilledButton.icon(
          onPressed: saving || selected.isEmpty || fields.isEmpty ? null : save,
          icon: const Icon(Icons.file_download_outlined),
          label: const LText('Uložit PDF'),
        ),
      ],
    ),
  );
}
