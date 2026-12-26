import 'package:flutter/material.dart';

import '../core/l10n.dart';
import '../data/models.dart';
import 'common.dart';
import 'record_detail.dart';
import 'workflow_banner.dart';

class Dashboard extends StatefulWidget {
  final VoidCallback onCreate, onEvidence;
  const Dashboard({
    super.key,
    required this.onCreate,
    required this.onEvidence,
  });
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  String? type;
  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    final s = Theme.of(context).colorScheme;
    final all = repo.records;
    final rows =
        all
            .where((r) => repo.isOpen(r) && (type == null || type == r.type))
            .toList()
          ..sort(repo.compareDue);
    final metrics = [
      (
        'Otevřené záznamy',
        all.where(repo.isOpen).length,
        Icons.assignment_outlined,
        s.primary,
      ),
      (
        'Po termínu',
        all.where(repo.isOverdue).length,
        Icons.event_outlined,
        all.any(repo.isOverdue) ? s.error : s.primary,
      ),
      (
        'V řešení',
        all.where((r) => r.status == 'V řešení').length,
        Icons.autorenew,
        s.primary,
      ),
      (
        'Uzavřeno',
        all.where((r) => !repo.isOpen(r)).length,
        Icons.check_circle_outline,
        const Color(0xFF168466),
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 4, 28, 28),
      children: [
        LayoutBuilder(
          builder: (c, box) => Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (label, value, icon, color) in metrics)
                SizedBox(
                  width:
                      (box.maxWidth -
                          (box.maxWidth > 800
                              ? 42
                              : box.maxWidth > 500
                              ? 14
                              : 0)) /
                      (box.maxWidth > 800
                          ? 4
                          : box.maxWidth > 500
                          ? 2
                          : 1),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        spacing: 12,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: .07),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(icon, color: color),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LText(
                                  label,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: s.outline,
                                  ),
                                ),
                                Text(
                                  '$value',
                                  style: const TextStyle(
                                    fontSize: 29,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const LText(
                      'Aktuální záznamy',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.onEvidence,
                      label: const LText('Zobrazit evidenci'),
                      icon: const Icon(Icons.arrow_forward, size: 17),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const LText('Vše'),
                      selected: type == null,
                      onSelected: (_) => setState(() => type = null),
                    ),
                    for (final t in repo.config.types)
                      ChoiceChip(
                        label: LText(t.name),
                        selected: type == t.id,
                        onSelected: (_) => setState(() => type = t.id),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                if (all.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 46),
                    child: Column(
                      children: [
                        Icon(
                          Icons.fact_check_outlined,
                          size: 78,
                          color: s.primary,
                        ),
                        const SizedBox(height: 22),
                        const LText(
                          'Prostor pro dobře odvedenou práci',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        LText(
                          'Přidejte první závadu, úkol nebo nápad.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16, color: s.outline),
                        ),
                        const SizedBox(height: 26),
                        FilledButton(
                          onPressed: widget.onCreate,
                          child: const LText('Vytvořit první záznam'),
                        ),
                      ],
                    ),
                  )
                else if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: LText(
                      type == null
                          ? 'Všechny záznamy jsou uzavřené.'
                          : 'Pro vybraný typ nejsou žádné otevřené záznamy.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  for (final r in rows.take(8)) RecordRow(record: r),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        const WorkflowBanner(),
      ],
    );
  }
}

class RecordRow extends StatelessWidget {
  final Record record;
  const RecordRow({super.key, required this.record});
  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    final type = repo.config.type(record.type);
    final due = repo.deadline(record);
    final late = repo.isOverdue(record);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      onTap: () => openDetail(context, record),
      leading: Icon(type.icon, color: type.color),
      title: Text(record.title),
      subtitle: Text(
        [
          record.code,
          record.location,
          record.who,
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Tag(record.status, type.status(record.status).color),
          if (due != null)
            Text(
              '${tr(context, late ? 'Po termínu' : 'Termín')}: ${formatDay(due, context)}',
              style: TextStyle(
                fontSize: 12,
                color: late ? Theme.of(context).colorScheme.error : null,
              ),
            )
          else if (record.due.isNotEmpty)
            LText(
              'Neplatný termín.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
        ],
      ),
    );
  }
}

class DeadlinesPage extends StatelessWidget {
  const DeadlinesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    final rows =
        repo.records
            .where((r) => repo.isOpen(r) && repo.deadline(r) != null)
            .toList()
          ..sort(repo.compareDue);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      children: [
        const LText(
          'Otevřené záznamy podle termínu',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 20),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(48),
            child: LText(
              'Žádné naplánované termíny.',
              textAlign: TextAlign.center,
            ),
          ),
        for (final r in rows) RecordRow(record: r),
      ],
    );
  }
}
