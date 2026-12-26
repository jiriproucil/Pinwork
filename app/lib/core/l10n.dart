import 'package:flutter/material.dart';

/// UI text only. User-entered record fields are rendered with ordinary Text.
String tr(BuildContext context, String source) {
  if (Localizations.localeOf(context).languageCode != 'en') return source;
  final exact = english[source];
  if (exact != null) return exact;
  var result = source;
  // Dynamic application messages keep IDs and numbers intact.
  final keys = english.keys.where((key) => key.length > 3).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final key in keys) {
    result = result.replaceAll(key, english[key]!);
  }
  return result;
}

class LText extends StatelessWidget {
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  const LText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });
  @override
  Widget build(BuildContext context) => Text(
    tr(context, data),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
  );
}

const english = <String, String>{
  'Záznam se nepodařilo smazat.': 'Could not delete the record.',
  'Změny se nepodařilo uložit.': 'Could not save changes.',
  'Výběr fotografie se nepodařil.': 'Could not select a photo.',
  'Odeberte fotografie označené jako chybné a zkuste je přidat znovu.':
      'Remove the photos marked as failed and try adding them again.',
  'Vzhled': 'Appearance',
  'Světlý': 'Light',
  'Tmavý': 'Dark',
  'Podle systému': 'System',
  'Zaznamenejte závadu, úkol nebo nápad.': 'Capture an issue, task or idea.',
  'Určete další kroky a termín.': 'Set the next steps and a deadline.',
  'Dotáhněte záznam do úspěšného konce.':
      'See the record through to completion.',
  'Přehled': 'Overview',
  'Evidence': 'Records',
  'Termíny': 'Schedule',
  'Nastavení': 'Settings',
  'Moje firma': 'My company',
  'Vše důležité pro váš provoz na jednom místě.':
      'Everything your operations need, in one place.',
  'Nový záznam': 'New record',
  'Otevřené záznamy': 'Open records',
  'Po termínu': 'Overdue',
  'V řešení': 'In progress',
  'Dokončeno': 'Completed',
  'Aktuální záznamy': 'Current records',
  'Zobrazit evidenci': 'View records',
  'Vše': 'All',
  'Závady': 'Issues',
  'Úkoly': 'Tasks',
  'Nápady': 'Ideas',
  'Prostor pro dobře odvedenou práci': 'Make room for great work',
  'Přidejte první závadu, úkol nebo nápad.':
      'Add your first issue, task or idea.',
  'Vytvořit první záznam': 'Create your first record',
  'Od záznamu k vyřešení': 'From a record to a resolution',
  'Zachyťte situaci. Přidejte fotky. Mějte přehled.':
      'Capture the situation. Add photos. Stay on top of things.',
  '01 Zachytit': '01 Capture',
  '02 Naplánovat': '02 Plan',
  '03 Vyřešit': '03 Resolve',
  'Data v tomto zařízení': 'Data on this device',
  'Náhled · data jen v paměti': 'Preview · in-memory data',
  'Otevřené záznamy podle termínu': 'Open records by due date',
  'Žádné naplánované termíny.': 'No scheduled deadlines.',
  'Vaše pracovní prostředí': 'Your workspace',
  'Název firmy': 'Company name',
  'Jazyk aplikace': 'App language',
  'Uložit nastavení': 'Save settings',
  'Nastavení uloženo.': 'Settings saved.',
  'Nastavení se nepodařilo uložit.': 'Could not save settings.',
  'Soukromí a data': 'Privacy and data',
  'Web slouží jako náhled. Po obnovení stránky se data ztratí.':
      'The web version is a preview. Reloading the page clears its data.',
  'Záznamy a fotografie se ukládají lokálně v tomto počítači. Aplikace funguje bez internetu.': 'Records and photos are stored locally on this computer. The app works offline.',
  'Sdílení mezi kolegy a cloudové zálohy zatím nejsou součástí této verze.':
      'Team sharing and cloud backups are not included in this version yet.',
  'Typy záznamů': 'Record types',
  'Nová závada': 'New issue',
  'Nový úkol': 'New task',
  'Nový nápad': 'New idea',
  'Závada': 'Issue',
  'Úkol': 'Task',
  'Nápad': 'Idea',
  'Čeká': 'Pending',
  'Hotovo': 'Done',
  'Nový': 'New',
  'Schváleno': 'Approved',
  'Zamítnuto': 'Rejected',
  'Kritická': 'Critical',
  'Vysoká': 'High',
  'Střední': 'Medium',
  'Nízká': 'Low',
  'Ihned': 'Immediately',
  'Do týdne': 'Within a week',
  'Do 14 dnů': 'Within 14 days',
  'Do měsíce': 'Within a month',
  'Plánovaná (dlouhodobá)': 'Long-term plan',
  'Vybrat datum z kalendáře': 'Choose a calendar date',
  'Termín opravy': 'Repair deadline',
  'Předáno k řešení': 'Assigned on',
  'Termín do': 'Due date',
  'Termín': 'Due',
  'Zadáno': 'Assigned on',
  'Nehotové': 'Open',
  'Podle priority': 'By priority',
  'Podle termínu': 'By due date',
  'Nejnovější': 'Newest first',
  'Nejstarší': 'Oldest first',
  'Podle lokality': 'By location',
  'Zatím tu nic není': 'No records yet',
  'Přidejte první záznam tlačítkem': 'Add your first record using',
  'Nic neodpovídá filtru': 'No matching records',
  'Zkuste jiný stav nebo hledaný text.': 'Try another status or search term.',
  'Hledat (název, lokalita, popis, ID, kdo)':
      'Search title, location, description, ID or assignee',
  'Řazení': 'Sort',
  'Vybrat:': 'Select:',
  'zobrazené': 'visible',
  'nehotové': 'open',
  '· zobrazeno': '· showing',
  ' z ': ' of ',
  'Vybráno': 'Selected',
  'položek': 'items',
  'položky': 'items',
  'položka': 'item',
  'Změnit stav vybraných': 'Change selected status',
  'Změnit stav': 'Change status',
  'Zrušit výběr': 'Clear selection',
  'Nastavit datum, nebo ho u vybraných položek vymazat?':
      'Set a date or clear it for the selected records?',
  'Zpět': 'Back',
  'Vymazat datum': 'Clear date',
  'Vybrat datum': 'Choose date',
  'Datum smazáno u': 'Date cleared for',
  'Datum nastaveno u': 'Date set for',
  'Stav změněn u': 'Status changed for',
  'Lokalita neuvedena': 'Location not specified',
  'po termínu': 'overdue',
  'do': 'due',
  'Zavřít': 'Close',
  'Smazat': 'Delete',
  'smazáno': 'deleted',
  'Upravit': 'Edit',
  'Úprava': 'Edit',
  'Lokalita': 'Location',
  'neuvedeno': 'not specified',
  'zatím ne': 'not yet',
  'Pro sebe nechte prázdné': 'Leave empty for yourself',
  'Čas termínu (volitelné)': 'Due time (optional)',
  'Vymazat čas': 'Clear time',
  'Kdo': 'Assignee',
  'Popis': 'Description',
  'Poznámka': 'Notes',
  'Historie': 'History',
  'Vytvořeno': 'Created',
  'upraveno': 'updated',
  'vyřešeno': 'resolved',
  'Uloženo': 'Saved',
  'Můžete zadat další.': 'You can add another record.',
  'Ukládám…': 'Saving…',
  'Uložit': 'Save',
  'Název *': 'Title *',
  'Stav': 'Status',
  '— neurčeno —': '— not specified —',
  'Priorita': 'Priority',
  'Co přesně je špatně, co je potřeba udělat, materiál…':
      'Describe the situation, required work and materials…',
  'Průběh, domluva…': 'Progress, arrangements…',
  'Vložit datum a čas': 'Insert date and time',
  'Pusťte fotky sem': 'Drop photos here',
  'Kdo to udělá': 'Assigned to',
  'kdo má úkol na starost': 'person responsible for this task',
  'např. Sklad, 2. patro, hala B': 'e.g. Warehouse, 2nd floor, hall B',
  'např. Kapající kohoutek v kuchyňce': 'e.g. Leaking tap in the kitchen',
  'např. Objednat materiál': 'e.g. Order materials',
  'např. Lavička u vchodu': 'e.g. Bench by the entrance',
  'Chyba': 'Error',
  'Připravuji…': 'Preparing…',
  'Nová': 'New',
  'Fotografie': 'Photos',
  'Odebrat fotku': 'Remove photo',
  'Galerie': 'Photo library',
  'Vyfotit': 'Take photo',
  'Fotky můžete také přetáhnout myší z Průzkumníka souborů. Zmenší se na max.': 'You can also drag photos from your file manager. They will be resized to a maximum of',
  'Máte neuložené změny. Opravdu odejít?':
      'You have unsaved changes. Leave this page?',
  'Zahodit změny': 'Discard changes',
  'Vyplňte název.': 'Enter a title.',
  'Počkejte, fotky se ještě připravují…':
      'Please wait while photos are being prepared…',
  'Některé soubory nejsou obrázky a byly vynechány.':
      'Some files were skipped because they are not images.',
  'Maximální počet fotek je': 'Maximum number of photos is',
  'formát HEIC zatím neumím převést. Uložte fotku jako JPEG.':
      'HEIC conversion is not supported. Save the photo as JPEG.',
  'fotku nejde načíst.': 'could not load photo.',
  'Uložení se nepodařilo:': 'Could not save:',
  'Neplatné datum zadání.': 'Invalid assignment date.',
  'Neplatný termín.': 'Invalid due date.',
  'Neplatný stav.': 'Invalid status.',
  'Neplatná priorita.': 'Invalid priority.',
  'text je příliš dlouhý (max.': 'text is too long (max.',
  'znaků).': 'characters).',
  'Najednou jde změnit nejvýš': 'The maximum batch size is',
};
