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
  'Aktivní firma': 'Active company',
  'Přepnout firmu': 'Switch company',
  'Firma nenalezena.': 'Company not found.',
  'Vyberte firmu šipkami nebo kliknutím.':
      'Use the arrow keys or click to select a company.',
  'Vybrat záznam': 'Select record',
  'Hledání a příkazy': 'Search and commands',
  'Kód, text nebo příkaz začínající /': 'Code, text or a command starting with /',
  'Příkazy': 'Commands',
  'Šipky pro výběr · Enter otevře · Esc zavře':
      'Arrows to select · Enter to open · Esc to close',
  'Pro zobrazení všech příkazů zadejte /.': 'Type / to show all commands.',
  'Například /hotovo UKOL-2026-0042': 'Example /done TASK-2026-0042',
  'Například /napad Lavička | lokalita=Zahrada':
      'Example /idea Bench | location=Garden',
  'Například /zavada Rozbitý zámek | lokalita=Sklad':
      'Example /issue Broken lock | location=Warehouse',
  'Dokončit podle kódu': 'Mark as done by code',
  'Zadejte přesný kód záznamu v aktivní firmě.':
      'Enter the exact record code in the active company.',
  'Záznam je už uzavřený.': 'This record is already closed.',
  'Neznámý příkaz. Pro nabídku zadejte /.':
      'Unknown command. Type / to show commands.',
  'Zadejte jeden příkaz na jednom řádku.':
      'Enter a single command on one line.',
  'Enter otevře návrh. Uložení potvrďte ve formuláři.':
      'Press Enter to review the draft, then save it in the form.',
  'Například /ukol Kontrola vrat | kdo=Jana | priorita=vysoka':
      'Example /task Check gate | assignee=Jane | priority=high',
  'Kopírovat výsledky jako JSON': 'Copy results as JSON',
  'Kopírovat záznam': 'Copy record',
  'Zkopírováno': 'Copied',
  'Kopírování se nezdařilo.': 'Could not copy to the clipboard.',
  'Za oddělovačem | zadejte pole=hodnota.':
      'Enter field=value after each | separator.',
  'Neznámé pole příkazu.': 'Unknown command field.',
  'Každé pole zadejte jen jednou.': 'Enter each field only once.',
  'Tento typ záznamu zadané pole nepodporuje.':
      'This field is not supported for this record type.',
  'Nepodařilo se otevřít databázi.': 'Could not open the database.',
  'Vybrat soubory': 'Choose files',
  'Vybrat z galerie': 'Choose from gallery',
  'Uzavřeno': 'Closed',
  'Všechny záznamy jsou uzavřené.': 'All records are closed.',
  'Pro vybraný typ nejsou žádné otevřené záznamy.':
      'No open records of this type.',
  'Firma nebo data se změnily. Otevřete okno znovu.':
      'The company or data changed. Reopen this window.',
  'Záznam se mezitím změnil nebo byl smazán. Načtěte znovu aktuální data.':
      'This record has changed or was deleted. Reload the current data.',
  'Data byla obnovena v jiném okně. Zavřete a znovu otevřete Pinwork.':
      'Data was restored in another window. Close and reopen Pinwork.',
  'Změny byly uloženy, ale nepodařilo se načíst aktuální data. Otevřete Pinwork znovu.': 'Changes were saved, but the latest data could not be loaded. Reopen Pinwork.',
  'Fotografie chybí nebo je poškozená.': 'A photo is missing or damaged.',
  'Záznam v záloze obsahuje neplatné údaje.':
      'A backup record contains invalid data.',
  'Záznam obsahuje neplatné údaje.': 'A record contains invalid data.',
  'Obnova byla zastavena. Původní data zůstala zachována.':
      'Restore stopped. Your original data is unchanged.',
  'Úplnou zálohu nelze vytvořit.': 'A full backup could not be created.',
  'Uložit záchrannou kopii': 'Save recovery copy',
  'Záchranná kopie zachová záznamy a vynechá poškozené nebo neúplné dvojice fotek a náhledů. Vyberte nový soubor ZIP.': 'A recovery copy keeps your records and skips damaged or incomplete photo and thumbnail pairs. Choose a new ZIP file.',
  'Záchranná kopie byla uložena. Vynechané fotografie':
      'Recovery copy saved. Photos skipped',
  'Záchrannou kopii se nepodařilo uložit. Zvolte nový název a zkontrolujte volné místo.': 'Could not save the recovery copy. Choose a new name and check the available space.',
  'Vytvořit zálohu': 'Create backup',
  'Obnovit ze zálohy': 'Restore from backup',
  'Jeden soubor ZIP obsahuje všechny firmy, záznamy, fotografie a nastavení.':
      'One ZIP file contains all companies, records, photos and settings.',
  'Obnova nahradí všechny firmy, záznamy, fotografie a nastavení na tomto počítači. Pokračovat?': 'Restoring will replace all companies, records, photos and settings on this computer. Continue?',
  'Obnovuji data…': 'Restoring data…',
  'Vytvářím zálohu…': 'Creating backup…',
  'Data byla obnovena.': 'Data restored.',
  'Záloha byla uložena.': 'Backup saved.',
  'Obnova se nezdařila. Vyberte platnou zálohu vytvořenou v Pinworku.':
      'Could not restore the backup. Choose a valid backup created in Pinwork.',
  'Zálohu se nepodařilo uložit. Zkontrolujte umístění a volné místo.':
      'Could not save the backup. Check the destination and available space.',
  'Upozornění na termíny': 'Deadline reminders',
  'Ve všech firmách. Termíny bez času připomenout v 9:00.':
      'For all companies. Remind me at 09:00 for deadlines without a time.',
  'Upozornění se nepodařilo aktualizovat.':
      'Could not update deadline reminders.',
  'Povolte oznámení pro Pinwork v nastavení systému.':
      'Allow notifications for Pinwork in system settings.',
  'Každý záznam na jednu stránku A4': 'One A4 page per record',
  'Místo pro ruční poznámku': 'Space for handwritten notes',
  'Podpis při dokončení': 'Completion signature',
  'Ruční poznámka': 'Handwritten notes',
  'Potvrzuji dokončení úkolu svým podpisem.':
      'I confirm that the work is complete.',
  'PDF report': 'PDF report',
  'Report evidence': 'Records report',
  'Datum reportu': 'Report date',
  'Počet záznamů': 'Record count',
  'Čísla stran': 'Page numbers',
  'Název': 'Title',
  'Kód záznamu': 'Record code',
  'Typ záznamu': 'Record type',
  'Lhůta': 'Time frame',
  'Poslední úprava': 'Last updated',
  'Vyřešeno': 'Resolved',
  'UUID záznamu': 'Record UUID',
  'ID zařízení': 'Device ID',
  'Fotografie není dostupná.': 'Photo unavailable.',
  'PDF bylo uloženo.': 'PDF saved.',
  'PDF bylo uloženo, ale výběr polí se nepodařilo zapamatovat.':
      'PDF saved, but field preferences could not be saved.',
  'Report se nepodařilo uložit.': 'Could not save the report.',
  'Vybrat vše': 'Select all',
  'Záznamy': 'Records',
  'Obsah reportu': 'Report contents',
  'Uložit PDF': 'Save PDF',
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
  'Přidat firmu': 'Add company',
  'Změnu firmy se nepodařilo uložit.': 'Could not save the company change.',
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
  'Zadejte název firmy.': 'Enter a company name.',
  'Název firmy může mít nejvýše 80 znaků.':
      'The company name can be up to 80 characters long.',
  'Jazyk aplikace': 'App language',
  'Uložit nastavení': 'Save settings',
  'Nastavení uloženo.': 'Settings saved.',
  'Nastavení se nepodařilo uložit.': 'Could not save settings.',
  'Soukromí a data': 'Privacy and data',
  'Autor': 'Author',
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
  'Kdo:': 'Assignee:',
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
  'V poznámce není místo pro datum a čas.':
      'There is not enough space in the note for the date and time.',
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
