import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/l10n.dart';
import '../data/backend.dart';
import '../data/deadline_reminders.dart';
import '../data/repository.dart';
import 'common.dart';

class SettingsPage extends StatefulWidget {
  final VoidCallback? onAddCompany;
  const SettingsPage({super.key, required this.onAddCompany});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  TextEditingController? name;
  bool saving = false;
  bool pickingBackup = false;
  final languageField = GlobalKey<FormFieldState<String>>();
  final appearanceField = GlobalKey<FormFieldState<String>>();

  Future<void> _savePreference(
    Future<void> Function() persist, {
    GlobalKey<FormFieldState<String>>? field,
  }) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await persist();
    } catch (_) {
      if (!mounted) return;
      field?.currentState?.reset();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: LText('Nastavení se nepodařilo uložit.')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _backup({required bool restore}) async {
    if (pickingBackup) return;
    final repo = RepoScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    const types = [
      XTypeGroup(label: 'ZIP', extensions: ['zip']),
    ];
    setState(() => pickingBackup = true);
    try {
      final String? path;
      if (restore) {
        path = (await openFile(acceptedTypeGroups: types))?.path;
        if (path == null || !mounted) return;
        final ok = await confirm(
          context,
          '${p.basename(path)}\n\n${tr(context, 'Obnova nahradí všechny firmy, záznamy, fotografie a nastavení na tomto počítači. Pokračovat?')}',
          'Obnovit ze zálohy',
          danger: true,
        );
        if (!ok) return;
      } else {
        final stamp = DateTime.now()
            .toIso8601String()
            .substring(0, 19)
            .replaceAll(':', '-');
        path = (await getSaveLocation(
          suggestedName: 'Pinwork-$stamp.zip',
          acceptedTypeGroups: types,
        ))?.path;
        if (path == null) return;
      }
      if (!mounted) return;
      final progress = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: LText(restore ? 'Obnovuji data…' : 'Vytvářím zálohu…'),
            content: const LinearProgressIndicator(),
          ),
        ),
      );
      unawaited(navigator.push(progress));
      try {
        if (restore) {
          await repo.restoreBackup(path);
        } else {
          await (repo.backend as BackupStorage).createBackup(path);
        }
      } finally {
        if (progress.isActive) navigator.removeRoute(progress);
      }
      if (!messenger.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: LText(
            restore ? 'Data byla obnovena.' : 'Záloha byla uložena.',
          ),
        ),
      );
    } catch (error, stack) {
      debugPrint('Pinwork backup: $error\n$stack');
      if (!messenger.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: LText(
            restore
                ? 'Obnova se nezdařila. Vyberte platnou zálohu vytvořenou v Pinworku.'
                : 'Zálohu se nepodařilo uložit. Zkontrolujte umístění a volné místo.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => pickingBackup = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    name ??= TextEditingController(text: RepoScope.read(context).organization);
  }

  @override
  void dispose() {
    name?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = RepoScope.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 32),
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LText(
                  'Vaše pracovní prostředí',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: name,
                  maxLength: 80,
                  decoration: InputDecoration(
                    labelText: tr(context, 'Název firmy'),
                    hintText: tr(context, 'Moje firma'),
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: saving ? null : widget.onAddCompany,
                    icon: const Icon(Icons.add_business_outlined),
                    label: const LText('Přidat firmu'),
                  ),
                ),
                const SizedBox(height: 20),
                DropdownButtonFormField<String>(
                  key: languageField,
                  initialValue: repo.language,
                  decoration: InputDecoration(
                    labelText: tr(context, 'Jazyk aplikace'),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'cs', child: Text('Čeština')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                  ],
                  onChanged: saving
                      ? null
                      : (v) {
                          if (v != null) {
                            _savePreference(() => repo.setLanguage(v), field: languageField);
                          }
                        },
                ),
                const SizedBox(height: 20),
                DropdownButtonFormField<String>(
                  key: appearanceField,
                  initialValue: repo.appearance,
                  decoration: InputDecoration(labelText: tr(context, 'Vzhled')),
                  items: [
                    for (final v in ['light', 'dark', 'system'])
                      DropdownMenuItem(
                        value: v,
                        child: LText(switch (v) {
                          'light' => 'Světlý',
                          'dark' => 'Tmavý',
                          _ => 'Podle systému',
                        }),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) {
                          if (v != null) {
                            _savePreference(() => repo.setAppearance(v), field: appearanceField);
                          }
                        },
                ),
                if (supportsDeadlineReminders) ...[
                  const SizedBox(height: 20),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const LText('Upozornění na termíny'),
                    subtitle: const LText(
                      'Ve všech firmách. Termíny bez času připomenout v 9:00.',
                    ),
                    value: repo.remindersEnabled,
                    onChanged: saving
                        ? null
                        : (value) => _savePreference(() => repo.setRemindersEnabled(value)),
                  ),
                  ValueListenableBuilder<String?>(
                    valueListenable: repo.reminderIssue,
                    builder: (context, issue, _) => issue == null
                        ? const SizedBox.shrink()
                        : LText(
                            issue,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                  ),
                ],
                const SizedBox(height: 24),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            setState(() => saving = true);
                            try {
                              await repo.setOrganization(name!.text);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: LText('Nastavení uloženo.'),
                                  ),
                                );
                              }
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: LText(
                                      error is ValidationError
                                          ? error.message
                                          : 'Nastavení se nepodařilo uložit.',
                                    ),
                                  ),
                                );
                              }
                            } finally {
                              if (mounted) setState(() => saving = false);
                            }
                          },
                    icon: const Icon(Icons.check),
                    label: LText(saving ? 'Ukládám…' : 'Uložit nastavení'),
                  ),
                ),
                const SizedBox(height: 40),
                const Divider(),
                const SizedBox(height: 20),
                const LText(
                  'Soukromí a data',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                LText(
                  kIsWeb
                      ? 'Web slouží jako náhled. Po obnovení stránky se data ztratí.'
                      : 'Záznamy a fotografie se ukládají lokálně v tomto počítači. Aplikace funguje bez internetu.',
                ),
                if (repo.backend is BackupStorage &&
                    !kIsWeb &&
                    [
                      TargetPlatform.windows,
                      TargetPlatform.macOS,
                    ].contains(defaultTargetPlatform)) ...[
                  const SizedBox(height: 16),
                  const LText(
                    'Jeden soubor ZIP obsahuje všechny firmy, záznamy, fotografie a nastavení.',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: pickingBackup || saving
                            ? null
                            : () => _backup(restore: false),
                        icon: const Icon(Icons.file_download_outlined),
                        label: const LText('Vytvořit zálohu'),
                      ),
                      OutlinedButton.icon(
                        onPressed: pickingBackup || saving
                            ? null
                            : () => _backup(restore: true),
                        icon: const Icon(Icons.restore),
                        label: const LText('Obnovit ze zálohy'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                const LText(
                  'Sdílení mezi kolegy a cloudové zálohy zatím nejsou součástí této verze.',
                ),
                const SizedBox(height: 32),
                const LText(
                  'Typy záznamů',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                for (final type in repo.config.types)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(type.icon, color: type.color),
                    title: LText(type.name),
                    subtitle: Text(repo.codePattern(type)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
