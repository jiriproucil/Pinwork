# Pinwork

[English](#guide-en) · [Česky](#guide-cs) · [JPml.blog](https://jpml.blog/pinwork/)

<a name="guide-en"></a>

## English

Pinwork helps you track issues, plan tasks and collect ideas. If you spot a broken lock during a site inspection, add a photo, the agreed deadline and the name of the person handling the repair. Then print a work order straight from the record.

Pinwork works offline on Windows and macOS. Records and photos stay on your computer. Each company has its own records and schedule.

![Pinwork overview showing open records, work in progress and overdue items](assets/en/overview.png)

*Overview shows which jobs still need attention and which have passed their deadlines.*

### Download and open Pinwork

[Windows x64 ZIP](https://github.com/jiriproucil/Pinwork/releases/latest/download/Pinwork-Windows-x64.zip) · [macOS ZIP](https://github.com/jiriproucil/Pinwork/releases/latest/download/Pinwork-macOS.zip)

You may download, install and use the released program free of charge for personal and professional purposes, including commercial work. This permission excludes modification and redistribution. All other rights are reserved. Third-party components retain their own licenses.

Open the [latest GitHub release](https://github.com/jiriproucil/Pinwork/releases/latest), expand **Assets** and choose the package for your system.

- **Windows x64** · Extract the entire `Pinwork-Windows-x64.zip` archive into one folder. Open `pinwork.exe` there and keep the other files alongside it.
- **macOS** · In Finder, extract `Pinwork-macOS.zip`, drag `Pinwork.app` into **Applications** and open it. This build is signed ad hoc and has not been notarized by Apple.

Pinwork opens in Czech on first launch. Choose **Nastavení → Jazyk aplikace → English**. The language changes immediately. Enter a company name and select **Save settings**. Use **Add company** to create another workspace. To switch companies, select the name in the upper left corner.

### Turn an issue into a work order

1. In **Overview**, select **New record → New issue**.
2. Enter “Broken lock” under **Title** and “Warehouse, rear entrance” under **Location**. Drag a photo into the form or select **Choose files**.
3. Fill in **Assigned to**. Under **Repair deadline**, choose **Within a week** or pick a date from the calendar. Select **Save**. When the saved issue code appears, use the back arrow to return to **Overview**.
4. Go to **Records** and open **PDF report**. The **Records** tab starts with **all company records selected**. Keep only “Broken lock” and the photos you want to print selected.
5. On the **Report contents** tab, select **One A4 page per record**, **Space for handwritten notes** and **Completion signature**. Select **Save PDF**. Print the file and give it to the person handling the repair.

![Search and filter controls for issues, tasks and ideas in Records](assets/en/records.png)

*Search for “lock” in Records. When the repair is complete, open the record and choose **Edit → Status → Done → Save**.*

### Deadlines and keyboard shortcuts

You can set an exact time for a task. For dates without a time, Pinwork schedules reminders for 9 a.m. local time. Use **Settings → Deadline reminders** to turn reminders on or off for all companies. Your system notification settings also affect which reminders appear.

![Schedule of open tasks and repairs in Pinwork](assets/en/schedule.png)

*Schedule combines fixed dates with deadlines calculated from the time allowed for a repair.*

Press **Ctrl+K** on Windows or **Cmd+K** on a Mac. Search for a title or record code, or type `/` to see the commands. Try `/task Check gate | assignee=Jane | priority=high`. Press **Enter** to review the draft, then **Ctrl+S** or **Cmd+S** to save it.

### Back up your work or move it to another computer

Pinwork does not automatically sync changes with colleagues or back up to the cloud. Entering a name in a record does not send that person a message.

1. Choose **Settings → Privacy and data → Create backup**. The ZIP contains all companies, records, photos and settings.
2. Copy the ZIP to the other computer. **Restoring replaces all local Pinwork data.** Back up any work you want to keep on that computer first.
3. Select **Restore from backup**, choose the ZIP without extracting it and confirm.

![Pinwork settings with backup and restore controls](assets/en/settings.png)

*Settings lets you manage companies, language and reminders. Each backup covers every company.*

### Optional build from source

Install Flutter and run `flutter doctor`. On Windows, install Visual Studio with the **Desktop development with C++** workload. Run `Spustit Pinwork.cmd` from the project root. It builds the app on first launch. On a Mac with Xcode, run `bash scripts/build-macos.sh` from the project root. The script creates `dist/Pinwork-macOS.zip`.

---

<a name="guide-cs"></a>

## Česky

Pinwork pomáhá evidovat závady, plánovat úkoly a sbírat nápady. Když při obchůzce najdete rozbitý zámek, můžete k záznamu přidat fotku, domluvený termín i jméno opraváře. Ze stejných údajů pak vytisknete pracovní list.

Aplikace funguje offline ve Windows a na macOS. Záznamy a fotografie zůstávají v počítači. Každá firma má vlastní evidenci a přehled termínů.

![Přehled otevřených záznamů, rozpracovaných oprav a zmeškaných termínů v Pinworku](assets/cs/overview.png)

*Přehled ukazuje, které práce čekají na vyřízení a které už jsou po termínu.*

### Stažení a první spuštění

[ZIP pro Windows x64](https://github.com/jiriproucil/Pinwork/releases/latest/download/Pinwork-Windows-x64.zip) · [ZIP pro macOS](https://github.com/jiriproucil/Pinwork/releases/latest/download/Pinwork-macOS.zip)

Vydaný program si můžete zdarma stáhnout, nainstalovat a používat pro osobní i pracovní účely včetně komerční práce. Povolení nezahrnuje úpravy ani další šíření programu. Ostatní práva zůstávají vyhrazena. Pro součásti třetích stran platí jejich vlastní licence.

V [posledním vydání na GitHubu](https://github.com/jiriproucil/Pinwork/releases/latest) rozbalte **Assets** a vyberte balíček pro svůj systém.

- **Windows x64** · Rozbalte celý archiv `Pinwork-Windows-x64.zip` do jedné složky. V ní spusťte `pinwork.exe`. Ponechte vedle něj i ostatní soubory.
- **macOS** · Ve Finderu rozbalte `Pinwork-macOS.zip`, přetáhněte `Pinwork.app` do složky **Aplikace** a otevřete ji. Tato verze má podpis ad hoc a neprošla notarizací u Applu.

Při prvním spuštění otevřete **Nastavení**, vyplňte **Název firmy** a klikněte na **Uložit nastavení**. Jazyk aplikace se mění ihned po výběru. Další firmu založíte přes **Přidat firmu**. Mezi firmami přepínáte kliknutím na název vlevo nahoře.

### Od hlášení závady k pracovnímu listu

1. Na stránce **Přehled** zvolte **Nový záznam → Nová závada**.
2. Do pole **Název** napište „Rozbitý zámek“ a do pole **Lokalita** třeba „Sklad, zadní vchod“. Fotku přetáhněte do formuláře nebo použijte **Vybrat soubory**.
3. Vyplňte **Kdo to udělá** a v poli **Termín opravy** zvolte **Do týdne** nebo vyberte datum z kalendáře. Klikněte na **Uložit**. Až se zobrazí kód závady, vraťte se šipkou zpět na **Přehled**.
4. V **Evidenci** otevřete **PDF report**. Na kartě **Záznamy** jsou zpočátku vybrané **všechny záznamy firmy**. Nechte označený jen „Rozbitý zámek“ a fotografie, které chcete vytisknout.
5. Na kartě **Obsah reportu** zaškrtněte **Každý záznam na jednu stránku A4**, **Místo pro ruční poznámku** a **Podpis při dokončení**. Zvolte **Uložit PDF**. Soubor můžete vytisknout a předat opraváři.

![Evidence závad, úkolů a nápadů s hledáním a filtry](assets/cs/records.png)

*V Evidenci vyhledejte „zámek“. Po opravě otevřete záznam a zvolte **Upravit → Stav → Hotovo → Uložit**.*

### Termíny a rychlé zadávání

U úkolu můžete k datu přidat přesný čas. U termínů bez času plánuje Pinwork připomínku na 9.00 místního času. V **Nastavení → Upozornění na termíny** můžete připomínky zapnout nebo vypnout pro všechny firmy. Jejich zobrazení závisí také na nastavení oznámení ve vašem systému.

![Termíny otevřených úkolů a oprav v Pinworku](assets/cs/schedule.png)

*V Termínech najdete vedle pevných dat také termíny vypočtené ze zvolené lhůty opravy.*

Stiskněte **Ctrl+K** ve Windows nebo **Cmd+K** na Macu. Zadejte název či kód záznamu nebo napište `/` pro seznam příkazů. Zkuste třeba `/ukol Kontrola vrat | kdo=Jana | priorita=vysoka`. Klávesou **Enter** otevřete návrh a po kontrole ho uložte pomocí **Ctrl+S** nebo **Cmd+S**.

### Záloha a přenos na jiný počítač

Pinwork nesynchronizuje záznamy mezi kolegy a nevytváří automatické zálohy v cloudu. Vyplněním jména v záznamu se nikomu neodešle zpráva.

1. Zvolte **Nastavení → Soukromí a data → Vytvořit zálohu**. ZIP obsahuje všechny firmy, záznamy, fotografie a nastavení.
2. Přeneste ZIP na druhý počítač. **Obnova nahradí všechna místní data Pinworku.** Pokud je chcete zachovat, nejprve je také zazálohujte.
3. Zvolte **Obnovit ze zálohy**, vyberte nerozbalený ZIP a potvrďte obnovu.

![Nastavení Pinworku s volbami pro zálohování a obnovu dat](assets/cs/settings.png)

*V Nastavení spravujete firmy, jazyk a připomínky. Záloha zahrnuje i ostatní firmy.*

### Volitelně pro vývojáře

Pro sestavení ze zdrojů nainstalujte Flutter a spusťte `flutter doctor`. Ve Windows potřebujete také Visual Studio s nástroji pro vývoj desktopových aplikací v C++. V kořenové složce spusťte `Spustit Pinwork.cmd`. Při prvním spuštění sestaví aplikaci. Na Macu s Xcodem spusťte v kořenové složce `bash scripts/build-macos.sh`. Výsledný archiv najdete v `dist/Pinwork-macOS.zip`.

[↑ English](#guide-en) · [↑ Česky](#guide-cs)

---

jiriproucil <j.proucil@gmail.com>
