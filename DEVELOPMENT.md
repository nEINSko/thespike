# The Spike – Entwicklernotizen

Stand: v0.8.9. Die Spieler-Anleitung steht in der [README.md](README.md).

**Grundregel (ab v0.8.8): Das Addon darf nicht stören.** Keine Hooks auf fremde Frames, Tooltips oder Chat (`hooksecurefunc`, `HookScript` auf fremden Frames, `AddTooltipPostCall`, Chatfilter, Events zu Mouseover/Target/Kampflog); nur eigene Frames und eigene Events (Sync, Roster, Berufe). Messungen, die fremde Abläufe berühren, laufen ausschließlich per Schalter (`/spike messen an`, pro Sitzung, nie gespeichert; Standard aus). Jeder Event-Handler läuft in `pcall` (`Core.lua`, `frame:SetScript("OnEvent")`); Fehler gehen nur ins eigene Log, je Event höchstens alle 30 s, nie in den Chat oder in fremde Fehleranzeigen. Der Debug-Abschnitt „Einmischung“ zeigt registrierte Events, Hooks auf Fremdes (Soll: „keine“) und den Messmodus. Die Tests in `tests/mock_measure.lua` (Abschnitt „v0.8.8“) prüfen das; neue Funktionen, die gegen die Regel verstoßen, dürfen nicht ohne Schalter eingebaut werden.

**v0.8.8 Störungsfreiheit:** Anlass: ein Mitglied hatte mit RestedXP Fehler beim Anklicken von Mobs, nach dem Abschalten von The Spike war der Fehler weg. Ursache UNBESTÄTIGT (Fehlertext fehlt). Vorsorglich: `Measure.lua` hängt Tooltip-Post-Call und Chat-/Beschränkungs-Events (CHAT_MSG_CHANNEL/SAY/YELL/GUILD, ADDON_RESTRICTION_STATE_CHANGED) nur noch im Messmodus ein (`ns.Measure.SetMode`); Standard: nichts registriert. Ein Post-Call lässt sich im Client nicht entfernen; nach „aus“ tut er nichts mehr. `ns.Off` meldet Events wieder ab. Die Gildenlisten-Messung (GUILD_ROSTER_UPDATE) liest nur und bleibt. `Comm`-OnUpdate in `pcall`. Handler-Fehler lösen keine Chatzeile mehr aus (vorher eine je Sitzung). Neu: `ns.EventList`, `ns.NoteHook`, Debug-Abschnitt „Einmischung“, Befehl `/spike messen [an|aus]`.

**v0.8.7 Auflagen aus dem Review zu 0.8.6:** (1) `Sync.UpdateRoster` drosselt (10 s) nur, wenn `roster.count > 0`; ein leerer Aufbau zählt nicht als gebaut. `purge` ruft bei `#st.deferred > 0` `Sync.UpdateRoster(false)` auf. (2) `dropStale` verwirft D nur, wenn die Sperre selbst länger als `Comm.STALE_AFTER` dauerte (`lockStart` in `Comm.Pump`), G weiter nach Alter in der Queue; ein verworfenes G wird über `onDrop` in `PumpRequests` höchstens einmal je Besitzer/Stempel neu vorgemerkt (`st.requeued`, Einträge nach 10 min entfernt). (5) `onData` erneuert `pend.t`/`part.t` nur bei neuem Stück; `LIM.maxTransfer` (600 s) begrenzt einen Transfer insgesamt (`pend.first`). Offen gelassen: Aus/Ein ohne neues Hello sowie die übrigen Punkte des ersten Reviews. Datenformat und Protokoll unverändert. Tests: Abschnitt „v0.8.7“ in `tests/mock_sync.lua`.

**v0.8.6 Sync-Fixes:** (A) `onData` erneuert `pending.t` bei jedem Stück; die Frist läuft ab dem letzten Stück. (B) `PumpRequests` pausiert bei `Comm.Locked()`; die Frist einer G-Anfrage zählt erst ab tatsächlichem Versand (`onSent` von `Comm.Send`), `purge` rechnet die Zeit der Sperre nicht mit; nach dem Entsperren verwirft `Comm.Pump` G/D, die länger als `Comm.STALE_AFTER` (90 s) in der Queue lagen (`onDrop` räumt `pending`). (C) `supersededBy` ignoriert `from` (Überbringer, nicht Besitzer); ersetzte Schlüssel werden in `onSets` nicht erneut angefordert (`st.replaced`). (D) `Comm.Clear()` leert alle drei Queues; `Sync.SetEnabled(false)` ruft es auf. (E) `stats.paused` zählt nur Ticks mit wartender Queue. (H) Whisper bei leerem Roster (`roster.count == 0`) wird bis zu 30 s zurückgestellt (`st.deferred`, max. 20) und nach dem Roster-Update erneut geprüft; bei geladenem Roster ohne den Namen weiterhin verworfen. Datenformat und Protokoll unverändert. Tests: Abschnitt „v0.8.6“ in `tests/mock_sync.lua`.

**Bekannte Grenze (Vermutung):** Was schon in der ChatThrottleLib-Queue liegt, kann während einer Chat-Sperre noch rausgehen. Die CTL-Queue gehört ggf. zu einem anderen Addon; `Comm.Pump` hält nur die eigene Queue an.

**v0.8.5 Chat-Sperre:** `Comm.Locked()` fragt `C_ChatInfo.InChatMessagingLockdown` per pcall ab (nur `== true` zählt; Secret-Rückgabe = gesperrt; API fehlt oder wirft = nicht gesperrt). `Comm.Pump` kehrt bei Sperre sofort zurück: Queue bleibt, keine Tokens, keine Retries, keine Chatzeile; Zähler `Comm.stats.paused` (in `/spike debug`), eine Logzeile je Wechsel. `MAX_QUEUE`, Sync-Timeouts und Datenformat unverändert. Tests: `tests/mock_sync.lua`, Abschnitt „v0.8.5“.

**v0.8.2 Messung (nur Debug-Log, keine UI/Chatzeilen, nichts gesendet):** `Measure.lua`, Abschnitt „Messung 0.8.2“ (`ns.MeasureLines`, in `/spike log` und `/spike debug`). Zähler in `db.measure.m082` (`v = 1`, nur Zahlen/Zeitstempel, nie Chattext/Namen/GUIDs). Punkte: Build-Zeile; Gildenliste (je `GUILD_ROSTER_UPDATE`, max. alle 20 s ausgewertet, Zähler je Feld str/Zahl/leer/nil/secret, 2 Beispielzeilen mit `<Name>`); Zauberbuch (C_SpellBook, sonst Classic-Tabs; Treffer nach Namensmuster mit Name/ID/IsSpellKnown); Tooltip (ein `AddTooltipPostCall` pro Sitzung, Zählerzeile); Chat-Sperre (CHAT_MSG_CHANNEL/SAY/YELL/GUILD nur gezählt, `ADDON_RESTRICTION_STATE_CHANGED`, `C_ChatInfo.InChatMessagingLockdown`). Geheime Werte (`issecretvalue`) werden nur klassifiziert, nie verglichen/geformt. Tests: `tests/mock_measure.lua` (Mock-Secret wirft bei jeder Operation).

**v0.8.1 Zutaten-Messung korrigiert:** `GetRecipeSchematic(recipeID, isRecraft [, recipeLevel])` braucht Argument 2; 0.7.1 rief ohne es auf (Spiel lehnte ab, Zusammenfassung sagte fälschlich „nein“). Jetzt `CallSchematic`: (id,false), danach (id,false,nil), (id,false,1); erste erfolgreiche Variante steht im Log („GetRecipeSchematic erfolgreicher Aufruf“). Voller Fehlertext (200 Zeichen) nur beim ersten Fehler je Beruf. Zusammenfassung: „nein“ nur bei erfolgreichem Aufruf ohne Zutaten; Aufrufsfehler → „Aufruf fehlgeschlagen (<Kurzfehler>)“. Je Rezept: Feldnamen oben (max. 12), Zahl `reagentSlotSchematics`, je 3 Slots qty/Anzahl reagents/itemID/Name nur ohne Laden; fehlt das Feld, Namen/Typen der ersten zwei Ebenen. Zusatzzeile „Ergebnis-Item <Beruf>“ (itemID aus GetRecipeItemLink). `db.measure.version = 2`: alte `db.measure.reagents` (0.7.1) werden beim ersten Zugriff geleert. Retail-Struktur der Rückgabe ist UNBESTÄTIGT, bis ein Log aus Forever vorliegt.

**v0.8.0 Update-Hinweis:** `Update.lua` (Logik, `ns.Update`) + `UI/UpdateBanner.lua` (Banner in beiden Fensterstilen, `ns.RefreshUpdateUI`) + roter Punkt in `UI/Minimap.lua`. Quelle ist nur das Hello im Gildensync (`Sync.lua` `onHello` ruft `ns.Update.Seen(sender, version)`; nur GUILD/WHISPER von Mitgliedern, nach allen Sync-Prüfungen, nie eigener Name). Version wird numerisch verglichen (`v`-Präfix/Zusatz ignoriert, Major ≤ 99, Teile ≤ 999), gespeichert als `db.update = { ver, from, at, dismissed }` (nur normalisiertes „X.Y.Z“, Absendername ohne Steuerzeichen). Beim Start (`PLAYER_ENTERING_WORLD`) verworfen, wenn eigene Version gleich/höher. „Verstanden“ setzt `dismissed`; Banner kommt erst bei noch neuerer Version wieder. Genau eine Chatzeile je Version und Sitzung (`announced` nur im Speicher), abschaltbar per `settings.updateChat` (Standard an, bewusste Ausnahme vom Ruhigen Modus). Kein Netzzugriff, keine GitHub-Prüfung: Hinweis nur, wenn ein Mitglied mit neuerer Version online war. Debug: Zeile „Update: eigene …“ in `Sync.DebugLines` (also `/spike debug` und Debug-Log). Nur im Spiel testbar: Banner-Optik/Platz in beiden Stilen, Punkt am Minimap-Button, Tooltip.

**v0.7.1 Messabschnitt Zutaten:** `Reagents.lua` (nur Messung, keine UI, keine Chatzeilen). `ns.ReagentProbe` wird aus `ns.ScanTradeSkill` aufgerufen, nur bei offenem Berufsfenster, je Beruf einmal pro Sitzung (`done[prof]`), max. 3 gelernte + 3 ungelernte Rezepte (kleinste recipeIDs), insgesamt max. 12. Geprüft per pcall/Existenzcheck: GetRecipeSchematic, GetRecipeReagentInfo, GetRecipeNumReagents, GetRecipeReagentItemLink, GetRecipeItemLink, GetRecipeResultItem, Item-/Besitz-APIs. Ergebnis in `db.measure.reagents` (`profs` = Zähler, `lines` = max. 20 Zeilen) und im Debug-Log unter „Zutaten (Messung)“ (auch `/spike debug`). Erste Zeile = Entscheidungsgrundlage („Zutaten-API: ja/teilweise/nein; Quelle; Beispiel“). Ergebnis-Item und Besitz (GetItemCount) je eine Zeile. Zutaten-Feature selbst ist NICHT gebaut; erst nach Auswertung des Logs aus dem Spiel.

**v0.7.0 Berufe-Tab:** `UI/Profs.lua` (aus `Panels.lua` herausgelöst). Übersicht = eigene Kacheln (Buttons ohne Vorlage, Spalten aus Breite, min. 2, Mausrad-Offset), Berufsansicht = zwei `env.NewList`-Listen (Handwerker, Rezepte) + Detailbereich/Anfrage-Knöpfe aus `UI.AttachRecipeExtras`. Kategorien nur, wenn `db.catNames` und Katalog-`cat` vorhanden (lokal, nicht gesynct). Rezept-Icon nur über `C_TradeSkillUI.GetRecipeInfo` (pcall). Berufs-Icon aus `professions[i].icon`, sonst Initialbuchstabe. `tab.list` gibt es im Berufe-Tab nicht mehr (`entries`, `crafterList`, `recipeList`).

Erfasst pro Char Basisdaten, Berufe und gelernte Rezepte und teilt sie per **Gildensync** mit Gildenmitgliedern, die The Spike ebenfalls haben.
Ziel-Client: WoW Forever (Patch 1.60.1, `## Interface: 16001`). Defensiv programmiert: fehlende APIs
führen zu einer Chat-Meldung, nicht zu einem Lua-Fehler.

## Installation
**Mit WowUp (empfohlen):** WowUp → „Addons“ → „Install from URL“ → `https://github.com/nEINSko/thespike` einfügen. WowUp nimmt das ZIP aus dem neuesten GitHub-Release.

**Manuell:**
1. `TheSpike-<version>.zip` entpacken. Der Ordner `TheSpike` kommt nach
   `<WoW-Ordner>/Interface/AddOns/` (Ergebnis: `.../AddOns/TheSpike/TheSpike.toc`).
2. Spiel starten, im Charakterbildschirm unter „AddOns“ aktivieren (ggf. „Load out of date AddOns“).
3. Im Spiel `/spike` eingeben.
4. Falls der Client das Addon nicht lädt: probehalber `TheSpike_Forever.toc` verwenden
   (`TheSpike.toc` löschen, Forever-Datei in `TheSpike.toc` umbenennen) und `/spike debug` melden.

Daten liegen in `WTF/Account/<ACCOUNT>/SavedVariables/TheSpikeDB.lua` (account-weit).

## Befehle
| Befehl | Wirkung |
|---|---|
| `/spike status` | Version, Zahl der Chars, aktueller Char, letzter Scan |
| `/spike chars` | alle gespeicherten Chars mit Berufen und Rezeptzahl |
| `/spike find <Text>` | Fenster auf Tab Rezepte mit Suchbegriff |
| `/spike` | Hauptfenster öffnen/schließen |
| `/spike minimap` | Minimap-Button aus-/einblenden |
| `/spike debug` | Clientversion und welche APIs vorhanden sind |
| `/spike patchnotes` (auch `/spike neu`) | öffnet den Tab Patchnotes |
| `/spike log` | öffnet das Debug-Log-Fenster (fertig markiert, Strg+C) |
| `/spike quellen` | Messung: Herkunftszahlen der Rezepte (Berufe vorher öffnen), steht auch im Debug-Log |
| `/spike ruhig [an|aus]` | Ruhiger Modus (Standard an): keine Routinezeilen im Chat |

## Bedienung (v0.4)
- Fenster: `/spike` oder Linksklick auf den Minimap-Button. Verschiebbar (ziehen), Position wird gespeichert, ESC oder X schließt.
- Tab **Chars**: alle gespeicherten Chars (Klasse in Klassenfarbe, Level, Gilde, Berufe mit Skill, Stand).
- Tab **Berufe**: pro Beruf die Chars mit Skill (bester zuerst) und Rezeptzahl.
- Tab **Rezepte**: Suchfeld (Rezeptname oder Teil davon), Trefferliste „Rezept → wer kann es“. Klick = Details unten, Mouseover = Rezept-Tooltip (Fallback: Name + Beruf).
- **Wer kann das herstellen?** (v0.5): Rezept anklicken, unten stehen alle Könner (eigene + Gilde) mit online/offline, Skill und Alter der Daten, online zuerst. Der Knopf „Anfragen“ öffnet das Flüsterfeld mit einer Vorlage – gesendet wird nie automatisch. Offline: Hinweis und Name zum Kopieren; fehlt das Flüsterfeld, erscheint der Text in einem Kopierfeld.
- **Anfragen per Post** (v0.5.4): Ist ein Könner offline, heißt der Knopf „Per Post anfragen“. The Spike bereitet einen höflichen Brief vor (Empfänger, Betreff, Text). Ist ein Briefkasten offen, wird er sofort ausgefüllt; sonst zeigt ein Kopierfeld den Text, und nach dem Öffnen eines Briefkastens füllt der Knopf „Brief ausfüllen“ (10 Minuten gültig) ihn aus. „Text kopieren“ zeigt nur den Text. The Spike füllt nur aus und sendet nie, hängt nie Gold oder Gegenstände an.
- **Rezepte-Tab (Kurzanleitung)**: Tippe einen Rezeptnamen oder einen Teil davon ins Suchfeld. In der Liste steht, welche Chars es können. Klick auf ein Rezept zeigt unten alle Könner mit online/offline; „Anfragen“ bereitet eine Flüsternachricht vor, die du selbst abschickst. „Nur Lücken“ zeigt Rezepte, die in der Gilde niemand oder nur eine Person herstellen kann (ganz oben: die keiner kann). Es zählen nur Rezepte, die du selbst im Berufsfenster gesehen hast. Ist die Liste leer, öffne zuerst deine Berufe im Spiel.
- **Lücken** (v0.5): Schalter „Nur Lücken“ im Rezepte-Tab zeigt Rezepte, die 0 oder 1 Char kann (0 rot, 1 gelb). Es zählen nur Rezepte, die du selbst im Berufsfenster gesehen hast (lokaler Katalog, max. 3000, nie per Sync gesendet).
- **/spike quellen** (v0.5): reine Messung der Rezept-Herkunft (Zahlenwerte roh, ohne Deutung); gleiche Zeilen im Debug-Log unter „Rezept-Herkunft“.
- Listen: Mausrad oder Scrollbar rechts.
- Minimap-Button: ziehen verschiebt ihn um die Minimap; `/spike minimap` blendet ihn aus/ein.
- Einstellungen in `TheSpikeDB.settings` (Fensterposition, Minimap); `DB_VERSION` bleibt 1.
- `/spike find <Text>` öffnet das Fenster auf dem Rezepte-Tab mit Suchbegriff; `/spike status`, `/spike chars`, `/spike debug` bleiben.

### Rezepte erfassen
Rezepte werden nur gespeichert, wenn du das **eigene** Berufsfenster öffnest: **jeden Beruf einmal öffnen** (Haupt- und Sekundärberufe, bei Unterkategorien reicht ein Öffnen). Der moderne Client lädt die Rezeptdaten oft verzögert; The Spike scannt deshalb nach dem Öffnen bis zu dreimal nach (0,3 s, 1 s, 2,5 s) und zusätzlich bei den Events `TRADE_SKILL_LIST_UPDATE`, `TRADE_SKILL_DATA_SOURCE_CHANGED` und `NEW_RECIPE_LEARNED` (gebündelt, ca. 0,2 s). Leere Scans überschreiben nie vorhandene Daten; verlinkte/Gilden-Berufsfenster werden ignoriert. Im Chat erscheint „<Beruf>: N Rezepte gespeichert“.

`/spike debug` zeigt knapp: aktiver Rezept-Pfad (modern/classic), je Gruppe welche Events der Client kennt (`ok` / `NEIN` / `?`), letzter Scan (Beruf, Anzahl, Quelle, Auslöser, Alter), Anzahl Chars/Rezepte, CharKey und ob `GetRealmName` leer ist (Fallback-Realm), aktiver Fensterstil und ggf. der Fehlertext eines gescheiterten Blizzard-Baus.

### Realm-Hinweis
Liefert `GetRealmName()` in Forever einen leeren Namen, lautet der Char-Key `Forever-<Name>` (`ns.REALM_FALLBACK`). Alte Keys der Form `-Name` werden beim Laden migriert.

### Tests
`PYTHONPATH=<lupa-Pfad> python3 tests/run_tests.py` – Syntaxcheck aller Lua-Dateien und Mock-Lauf (Fake-`CreateFrame`: Fenster, Tabs, Suche, Scrollen, Minimap, leere DB, fehlende Templates) für beide TOCs. Tests sind nicht im ZIP.

### Nur im Spiel testbar
Optik (Rahmen, Schriftgrößen, Spaltenbreiten, abgeschnittene Texte), Scrollen/Slider-Gefühl, Minimap-Button (Position, Ziehen, Icon/Rahmen), Tooltips (Spell-/Enchant-Hyperlink für Rezept-IDs), Suchfeld (Fokus/ESC), Klassenfarben/-namen, Verhalten von `GetRealmName` in Forever.

## Teststeps für Spieler
1. Einloggen: Chatmeldung „The Spike: v0.4.0 geladen“. `/spike chars` zeigt den Char mit Berufen.
2. Berufsfenster öffnen (jeden Beruf einzeln, Verzauberkunst ggf. extra). Erwartet:
   „<Beruf>: N Rezepte gespeichert (…)“. Dann `/spike status` und `/spike find <Teil eines Rezeptnamens>`.
3. `/spike debug` ausführen und die Ausgabe (Zeilen „Vorhanden“/„Fehlt“) an den Entwickler schicken.
4. Bei Warnung „Hinweis: …“: Text melden, plus die `/dump`-Ausgaben unten.
## Fehler melden

1. Im Fenster unten links auf **Debug-Log** klicken (oder `/spike log`).
2. Der Text ist schon markiert: **Strg+C** drücken.
3. Im Chat/Forum mit **Strg+V** einfügen und abschicken.

Das Log enthält Version, Client, Chars, APIs, Scan- und Sync-Status und die letzten Ereignisse, keine Chatnachrichten anderer Spieler. Im Ruhigen Modus (Standard) schreibt The Spike sonst nichts in den Chat.

5. `/reload` oder Ausloggen, danach `/spike chars`: Daten müssen erhalten bleiben.

### /dump-Befehle zum Prüfen der APIs
```
/dump GetBuildInfo()
/dump WOW_PROJECT_ID
/dump GetProfessions
/dump GetProfessions()
/dump GetProfessionInfo(1)
/dump C_TradeSkillUI
/dump C_TradeSkillUI.GetAllRecipeIDs
/dump GetNumSkillLines()
/dump GetNumTradeSkills
/dump GetCraftInfo
/dump C_ChatInfo and C_ChatInfo.SendAddonMessage
/dump ChatThrottleLib
```
Mit offenem Berufsfenster zusätzlich:
```
/dump GetTradeSkillLine()
/dump GetNumTradeSkills()
/dump GetTradeSkillInfo(2)
/dump GetTradeSkillRecipeLink(2)
/dump C_TradeSkillUI.GetAllRecipeIDs()
/dump C_TradeSkillUI.GetRecipeInfo(<ID aus der Liste>)
```
Mit offenem Verzauberer-Fenster (Craft-API):
```
/dump GetNumCrafts()
/dump GetCraftInfo(1)
/dump GetCraftDisplaySkillLine()
```
`/dump X` mit Ausgabe `nil` heißt: API existiert in diesem Client nicht.

## Datenstruktur (`TheSpikeDB`)
```
TheSpikeDB = { version = 1, chars = {
  ["Realm-Name"] = { class, race, level, guild, updated = <unix>,
    professions = { { name, skill, max }, ... },
    recipes = { [Berufsname] = { [recipeID] = "Name" } } } },
  catalog = { [Berufsname] = { [recipeID] = { name, src = sourceType, cat = categoryID, t = Zähler } } } } -- v0.5, nur lokal, additiv
```
Hinweis: Bei der Classic-API wird die ID aus dem Rezept-Link gelesen (Spell-/Enchant-ID);
liefert der Client keinen Link, wird das Rezept übersprungen (`/spike debug` zeigt die Anzahl).

## Aufbau
- `Core.lua` – Namespace, DB-Init, Event-Dispatch (`ns.On`), Char-Basisdaten. Name an EINER Stelle: `ns.DISPLAY_NAME`/`ns.DB_GLOBAL`.
- `Scan.lua` – Berufe- und Rezept-Scan (neue API, Classic-Fallback, Craft-API).
- `Log.lua` – Ringpuffer und Debug-Bericht; `UI/LogWindow.lua` – Log-Fenster.
- `UI/Slash.lua` – Slash-Befehle (`ns.Commands` erweiterbar).
- `Locale.lua` – alle Texte (Deutsch) in `ns.L`.
- `Data.lua` – Datenquelle `ns.GetAllChars()` (UI liest nur darüber; später auch fremde Chars), Indizes, Suche, `ns.Settings()`.
- `UI/Panels.lua` – gemeinsame Tab-Inhalte (Chars, Berufe, Rezepte), Seitenleiste (`UI.NewSidebar`, `UI.NewSplit`), Zahnrad (`UI.NewGear`) und Einstellungen-Ansicht (`UI.BuildSettings`) für beide Fensterstile; Optionen-Eintrag `ns.RegisterBlizzardOptions` (nur wenn API da).
- `UI/MainWindow.lua` – Fenster, Tabs, eigene Listen (Zeilen-Pool + Slider, keine Blizzard-Scroll-Templates).
- `UI/Minimap.lua` – Minimap-Button ohne Libs.
- Später: `Sync.lua` (SendAddonMessage GUILD, ChatThrottleLib, max. 255 Zeichen), Fenster-UI.

## Release erstellen (GitHub)
1. **Patchnotes zuerst:** `CHANGELOG.md` (einzige Quelle, Markdown) oben um die neue Version ergänzen: `## 0.4.3 (TT.MM.JJJJ)` und 1-4 Punkte `- ...`, je höchstens 80 Zeichen, Alltagssprache für Spieler, keine Fachbegriffe, Fehler als „Behoben: ...“. Skript und Tests lehnen alles andere ab.
2. Dann `python3 tools/gen_changelog.py`: erzeugt `Changelog.lua` (mitcommitten; die GitHub-Action führt kein `build.py` aus. `--check` prüft nur). Der Packager nutzt `CHANGELOG.md` danach auch als Text der GitHub-Release-Seite (`.pkgmeta`: `manual-changelog`).
3. Zuletzt Version in `VERSION` erhöhen und in beiden `*.toc` bei `## Version:` angleichen (der Packager ändert die TOC nicht). Tests prüfen: oberste Version in `CHANGELOG.md` = `VERSION` = TOCs.
4. Committen, annotierten Tag setzen und pushen:
   `git tag -a v<version> -m "v<version>"` und `git push origin main v<version>`
5. Die Action `.github/workflows/release.yml` packt mit BigWigsMods/packager das ZIP (`TheSpike-v<version>-forever.zip`)
   plus `release.json` und legt das GitHub-Release an. Voraussetzung: Repo-Einstellung „Workflow permissions“ = Read and write.
Der Workflow bricht ab, wenn Tag, `VERSION` und TOC-Version nicht übereinstimmen.
Umbenennen betrifft: Ordner/`*.toc`-Namen, `## Title`, `## SavedVariables`, `ns.DISPLAY_NAME`, `ns.DB_GLOBAL`, `NAME` in `build.py`, `package-as` in `.pkgmeta`, `SLASH_`-Konstanten.

## Lokal bauen
`./build.sh` (oder `python3 build.py`) → `dist/TheSpike-<version>.zip` mit `TheSpike/` im Root (nur zum lokalen Testen).
Version steht in der Datei `VERSION` und wird beim Bauen in die TOCs im ZIP geschrieben.
Prüfen: `luacheck .` (falls installiert, Konfiguration `.luacheckrc`), sonst `luac -p *.lua UI/*.lua`.

## Fensterstil (v0.3)
- **Blizzard** (Standard, wenn der Client alle Templates hat): ButtonFrameTemplate, Reiter unter dem Fenster, SearchBoxTemplate, ScrollBox-Liste, Größe per Griff unten rechts veränderbar (600x380 bis 1300x900), Position/Größe werden gespeichert, ESC schließt.
- **Einfach**: das flache v0.2-Fenster; automatischer Fallback, wenn Templates fehlen oder der Bau fehlschlägt (eine Chatzeile pro Session).
- Umschalten: `/spike stil blizzard|einfach`, Button im einfachen Fenster, Checkbox „Einfacher Stil“ unten im Blizzard-Fenster. `/spike reset` setzt Position/Größe zurück.
- Klassen-Icons nur, wenn der Atlas `classicon-<klasse>` existiert (sonst Klassenfarbe); Berufsicons aus `GetProfessionInfo`.
- Realm: leeres `GetRealmName()` -> zuletzt bekannter Realm, sonst `Forever`; ein später bekannter Realm führt den Platzhalter-Eintrag ohne Duplikat zusammen.

## Danksagung
Das Vorgehen für den Blizzard-Look (Template-Vorabprüfung per `C_XMLUtil.GetTemplateInfo`, Reiter unter dem Rahmen, ScrollBox-Liste, Fallback auf ein flaches Fenster) ist dem MIT-lizenzierten Addon [Guildon](https://github.com/WoW-Forever-Addons/guildon) von DonCoohd abgeschaut. Der Code ist eigener Code, nichts wurde wörtlich übernommen.

## Gildensync (v0.4)
Kein Server: The Spike tauscht Daten über Addon-Nachrichten im **Gildenkanal** und per **Flüstern** (unsichtbar im Chat) mit anderen Gildenmitgliedern aus, die The Spike haben.

**Was wird geteilt:** Charname (mit Realm-Schlüssel), Klasse, Rasse, Level, Gildenname, Berufe mit Skill und die Rezept-IDs je Beruf. **Nichts** sonst (keine Items, Gold, Positionen). Nichts geht an Spieler außerhalb der Gilde; Nachrichten werden nur von Gildenmitgliedern angenommen. Ohne Gilde passiert nichts. Ausschalten: Haken „Sync aktiv“ im Fenster oder `/spike sync aus` (dann wird nichts gesendet oder angenommen).

**Anzeige:** Tab Chars hat die Spalte „Quelle“ (eigen / von <Name>), Tooltip „Gesynct von <Name>, vor 2 h“. Rezeptsuche und Berufe durchsuchen eigene und Gilden-Chars; ein grüner `*` hinter dem Namen = online (aus dem Gildenroster). Unten im Fenster: Statuszeile, Schalter „Sync aktiv“, Button „Jetzt abgleichen“.

**Befehle:** `/spike sync` (Status), `/spike sync an|aus|jetzt`, `/spike debug` (Prefix, Peers, Queue, Zähler, letzte Störungen).

**Daten:** Eigene Chars bleiben in `db.chars`, fremde liegen getrennt in `db.guild[<Gildenname>][<CharKey>]` (SavedVariables `TheSpikeDB`). Einträge von Spielern, die nicht mehr im Gildenroster stehen, werden nach 30 Tagen ohne Update gelöscht (nur wenn das Roster verlässlich geladen ist).

**Protokoll (Version 1, Prefix `TheSpike`):**
| Typ | Kanal | Inhalt |
|---|---|---|
| `H:<proto>:<addonversion>` | GUILD (Antwort `:r` per WHISPER) | Hello beim Login, 2–10 s zufällig verzögert |
| `S:<besitzer>:<stamp>:<summe>,…` | GUILD / WHISPER | Fingerabdrücke der Sets (nur Änderungen, entprellt) |
| `G:<besitzer>` | WHISPER | Nachfrage nach einem fehlenden/älteren Set |
| `D:<besitzer>:<stamp>:<summe>:<i>/<n>:<daten>` | WHISPER | Antwort in Stücken, Reihenfolge egal |

Daten sind reiner Text (Rezept-IDs als Delta-Liste in Basis 36), werden nie ausgeführt und feldweise geprüft. Prüfsumme, Größen- und Mengenlimits, Rate-Limit je Absender, Selbst-Echo und geheime Werte (`issecretvalue`) werden abgefangen. Versand über ChatThrottleLib, sonst eigene Queue (Burst 10, dann 1 Nachricht/s). Neuere/ältere Protokollversionen ignorieren, was sie nicht verstehen.

**Nur mit echten Spielern prüfbar:** Zustellung GUILD/WHISPER in Forever, tatsächliches Throttling, Roster-Funktionen (`GetGuildRosterInfo`, `C_GuildInfo.GuildRoster`), Verhalten bei leerem `GetRealmName`.

## Anfragen über das Addon (v0.15.0)

Nur Kontaktaufnahme: kein Handel, nichts wird automatisch in Chat oder Post geschrieben. Modul `Requests.lua`, Seite
`UI/ModernChar.lua` ("Mein Charakter", nur Modern-Stil; in den anderen Stilen fällt `SetStyle` auf "chars" zurück).

- **Nachrichten** (Protokoll 1, Prefix wie bisher, WHISPER, nur an Gildenmitglieder, je Nachricht <= 246):
  - `Q:<id>:<rezept>:<menge>:<name>:<zutaten>:<text>` — id 4-8 Zeichen `[0-9a-z]`, rezept 1..9999999, menge 1..99,
    name <= 40, zutaten `item^anzahl~...` (<= 8, anzahl 1..9999, nur Besitz), text <= 60. Keine `: , ; | ^ ~`/Steuerzeichen
    in Textfeldern; `|c |r |H` werden vor dem Senden entfernt.
  - `R:<id>:<code>` — `A` angenommen, `X` erledigt, `D1` beschäftigt, `D2` kann nicht, `D3` später.
  - Hello bekommt am Ende `:REQ` (nur wenn "Anfragen per Addon" an ist **und** der Modern-Stil aktiv ist). Ältere Versionen lesen nur `:r` und ignorieren den
    Rest; unbekannte Typen Q/R ignorieren sie still (kein Zähler, keine Chatzeile). Fingerabdrücke/Set-Sync unverändert.
- **Knopf** "Per Addon anfragen" nur bei: Handwerker online, Peer-Protokoll 1 mit REQ, nicht gesperrt, Sender-Limit frei.
  Sonst bleibt der bisherige Weg (Flüstertext/Brief); der Tooltip nennt den Grund.
- **Empfang** nur auf der Seite + Zähler/Punkt am Menüeintrag; keine Chatzeile, kein Popup, kein Sound, keine neuen Events
  oder Timer (Ablauf und Aufräumen im stündlichen `Sync.Cleanup`).
- **Limits**: Empfänger 10/h je Absender, 30/h gesamt; ein Duplikat (selbes Rezept, offen/angenommen) wird zusammengeführt,
  zählt aber ins Stundenlimit mit (v0.16.1). Bei "angenommen" bleibt der Auftrag unverändert, nur die neue Anfrage-ID wird
  übernommen und "angenommen" einmal zurückgesendet (v0.16.2). Sender 10/h; 50 Einträge (älteste erledigte zuerst, sonst wird
  Neues verworfen); Ablauf nach 7 Tagen, auch für erledigte/abgelehnte (Vormerkung wird dabei gelöscht).
- **Sperre**: global (`settings.acceptRequests`, Standard an; aus = kein `:REQ`, Eingehendes verworfen) und pro Absender
  (`db.requests.blocked`, <= 100, volle Charnamen; still verworfen, bestehende Einträge entfernt). Verwaltung in den Einstellungen.
- **Zustellung** (v0.16.1): Vor jedem Sendeversuch wird geprüft: Sync an, Ziel Gildenmitglied und laut Roster online. Sonst wird nicht gesendet
  (Anfrage: Status "nicht zugestellt"; Antwort: vorgemerkt bis Ablauf, einmaliger Nachversand beim nächsten Hello des Peers). Höchstens 1 Wiederholung nach 60 s.
  **Ehrlich:** Mit ChatThrottleLib gibt es keine Zustellbestätigung. "Nicht zugestellt" heißt nur: Gegenstelle laut Roster offline bzw. Sync aus;
  ein "gesendet" ist keine Garantie, dass die Nachricht angekommen ist.
- **Debug**: Abschnitt "Anfragen (Addon)" mit Zahlen (nie Namen/Texte).
- **Grenzen / später**: Platzhalter "Gesuchte Rezepte" (Quest-/Wiki-Links, Datenquelle offen) — nicht in dieser Version.

## Einkaufslisten teilen (v0.16.0)

Datei `PlanShare.lua` (Logik, kein Frame, keine Events), Knöpfe „Teilen“ / „Importieren“ in `UI/ModernPlan.lua` (nur Modern).
Reiner Text, kein Sync, kein Netzwerk, nie automatisch gesendet, nie ausgeführt (nur geparst).

- **Format**: `TSL1:<Nutzdaten>:<Prüfsumme>`, Alphabet `A-Z a-z 0-9 - _` und `:` (kein `|`, nichts, was Chat/Discord verstümmelt).
  Nutzdaten und Prüfsumme sind base64url ohne `=`. Nutzdaten-Bytes: `[Namenslänge][Listenname UTF-8][Anzahl]`, je Rezept
  `[ID 3 Byte][Feld 2 Byte]` mit Feld = Menge + 32768 wenn ein Name folgt, dann `[Länge][Name]`. Prüfsumme = Adler-32 (4 Byte) über die Nutzdaten.
- **Größe**: Ziel höchstens ~700 Zeichen für 40 Rezepte. Rezeptnamen (<= 24 Zeichen) kommen nur hinein, solange das Ziel hält
  (gemessen: 5 Rezepte 208, 20 Rezepte 695, 40 Rezepte 688 Zeichen mit langen Namen; 40 Rezepte ohne Namen 283).
  Ersatznamen („Rezept 123“) werden nicht übertragen.
- **Prüfen** (Reihenfolge): <= 4000 Zeichen, Leerraum/Zeilenumbrüche/Backticks werden entfernt, nur erlaubte Zeichen, Präfix `TSL`,
  Version `TSL1`, Prüfsumme, Längenfelder, ID 1..9999999, Menge 1..999, höchstens 40 Rezepte, Namen von `|c |r |H |T` und Steuerzeichen
  bereinigt, ungültiges UTF-8 verworfen, doppelte IDs zusammengefasst (Menge auf 999 begrenzt). Fehlercodes: EMPTY, LEN, CHARS, PREFIX,
  VERSION, FORMAT, DATA, CRC, NORECIPES, TOOMANY, VALUES. `Share.Check` wirft nie.
- **Übernahme**: nur „Als neue Liste speichern“ (`Plan.Import`), nie überschreiben, Namensgleichheit -> „ (2)“, höchstens 20 Listen
  (sonst klare Meldung), neue Liste wird aktiv. Unbekannte Rezept-IDs bleiben mit gekürztem Namen, Zutaten „nicht lesbar“.
- **Debug-Log**: Zeile „Teilen: Exporte … | Prüfungen … | Importe … | Fehler … | letzter Importfehler: <Code>“, nie Namen/Inhalte.
- **Nicht gebaut**: Teilen per Sync/Whisper, Chat-Links, Cloud, QR, Aufteilung in Teile (nur Hinweis im Kopierfenster).

## Einkaufslisten (benannt, v0.14.0)

- **Daten:** `db.plans = { order = {id,...}, lists = { [id] = { name, items = { {id=recipeID, name, prof, qty 1-999}, ... }, updated } }, active = id, migrated = true }`. Höchstens 20 Listen, je 40 Rezepte (`Plan.MAX_RECIPES`), Name 1-30 Zeichen. `Plans()` in Plan.lua prüft/repariert bei jedem Zugriff, wenn die Struktur nicht stimmt (fehlende Felder, Strings als Zahlen, doppelte Namen, ungültige `active`); wirft nie.
- **Namen:** `|c..|r`, `|H..|h`, `|T..|t` und jedes übrige `|` werden entfernt, Leerzeichen getrimmt, UTF-8-sicher auf 30 Zeichen gekürzt; Duplikate (ohne Groß-/Kleinschreibung) bekommen " (2)", " (3)" ...
- **Migration:** Gibt es keine gültige Liste, wird die alte `db.plan` einmal als "Meine Liste" kopiert (`db.plans.migrated = true`). `db.plan` wird danach nie wieder geschrieben, aber bis zur nächsten Version nicht gelöscht. `ResetSettings` lässt `db.plans` wie bisher `db.plan` stehen.
- **Grenze 40:** Ältere Listen mit mehr als 40 Einträgen bleiben erhalten (Notgrenze 100 beim Reparieren). Neue Rezepte werden abgelehnt ("Liste ist voll (40)"), vorhandene lassen sich weiter erhöhen.
- **API:** `Plan.Lists/ActiveId/ActiveName/ListCount/SetActive/NewList/Rename/Duplicate/DeleteActive`; `List/Count/Find/Qty/Add/SetQty/Remove/Clear/Compute/Export` wirken auf die aktive Liste. Löschen der aktiven Liste: die folgende (sonst vorige) wird aktiv; die letzte Liste bleibt.
- **UI:** Listenleiste oben auf der Seite (Auswahl über `W.Menu`, Knöpfe Neu/Umbenennen/Duplizieren/Löschen). Namenseingabe: eigenes Fenster (Scrim + EditBox) im Modern-Fenster, Löschen über `W.Confirm`. Keine StaticPopups, keine Hooks, keine neuen Ereignisse. "+ Liste" im Berufsfenster fügt zur aktiven Liste hinzu, der Tooltip nennt den Listennamen.
- **Minus-Knopf:** `Media/UI/minus.tga` (aus dem waagerechten Strich von `plus.tga`, gleiche Technik); `g_minus` in `tools/make_glyphs.py`.
- **Debug-Log:** Anzahl Listen, aktive Liste (Nr.), Rezepte je Liste (nur Zahlen), Übernahme der alten Liste ja/nein; nie Namen.
- **Nicht gebaut:** Teilen/Senden, "In Liste kopieren" (weggelassen, kein Muss), Preise, Post, Gildenbank.

## Einkaufsliste (v0.13.0)

Seite "Einkaufsliste" nur im Stil Modern (`Plan.lua` Daten/Logik, `UI/ModernPlan.lua` Oberfläche, Knopf "+ Liste" in `UI.ModernDetail`).

- **Liste:** `db.plan = { {id=recipeID, name, prof, qty 1-999}, ... }`, höchstens 100 Rezepte, pro Account, additives Feld (keine DB-Migration). Beim ersten Zugriff wird die Liste repariert (Doppelte, Unsinn, Länge).
- **Zutaten:** `C_TradeSkillUI.GetRecipeSchematic(recipeID, false).reagentSlotSchematics[i]` mit `quantityRequired` und `reagents[1].itemID` (Feldnamen aus Reagents.lua). Je Slot zählt das erste Reagens. Fehler, leer oder geheimer Wert: Rezept wird als "Zutaten nicht lesbar" markiert und nicht summiert. Ergebnis je Rezept wird gemerkt, nicht lesbare Rezepte werden beim Öffnen der Seite neu versucht.
- **Besitz:** Taschen live per `C_Item.GetItemCount(id, false)`. Die Bank wird nie live gezählt: Beim Öffnen der Bank (`BANKFRAME_OPENED`) werden die Bankfächer einmal gelesen und als `db.bank[Char] = { at, items = {[itemID]=Anzahl} }` gespeichert (gleiche Fächer wie Measure091). Anzeige "Bank-Stand: vor X", Hinweis, dass die Zahlen veraltet sein können. Schalter "Bank zählt mit" (`db.planBank`).
- **Fehlt** = max(0, benötigt - Taschen - Bank, wenn bekannt).
- **Namen:** `C_Item.GetItemInfo`; fehlende per `C_Item.RequestLoadItemDataByID` (höchstens 20 je Lauf, je Item 3 Versuche im Abstand von 20 s), bis dahin "Item <ID>".
- **Störungsfreiheit:** keine Hooks, keine Chatzeilen. `GET_ITEM_INFO_RECEIVED` (nur für Zutaten der Liste, höchstens 1x je Sekunde) ist nur angemeldet, solange die Einkaufsliste sichtbar ist. `BAG_UPDATE_DELAYED` (höchstens alle 2 s) ist angemeldet, solange die Einkaufsliste sichtbar ODER die Bank offen ist (0.13.1: bei offener Bank zählt der Handler nur den Bankstand nach, damit Entnahmen nicht doppelt zählen). Der kleine OnUpdate-Takt (Nachholen gestauter Ereignisse) läuft nur in diesen Zeiten. Abmeldung beim Seitenwechsel, beim Schließen des Fensters und bei `BANKFRAME_CLOSED`. Verwaltung: `SyncEvents()` in Plan.lua.
- **0.13.1 (Review-Auflagen):** Mengenfeld merkt beim Fokusgewinn die Rezept-ID (`row.editId`); geschrieben wird nur bei gleicher ID, ESC/+/-/Entfernen/Scrollen/Zeilenwechsel verwerfen. Linke Spalte 260 px, Bank-Stand eigene Zeile, Tooltip nur auf eigener Zeile (kein Hook). `db.bank` wird beim Lesen auf Zahlen >= 0 gefiltert. `ResetSettings` lässt `db.plan`/`db.bank` bewusst stehen (setzt nur Einstellungen zurück, wie der Text sagt). Hinweis "Taschen nicht lesbar" im Fenster und im Export.
- **Bekannte Grenze (K7):** Von einem Slot mit mehreren möglichen Reagenzien zählt nur das erste (`reagents[1]`); alternative Qualitätsstufen/Ersatzstoffe werden nicht zusammengerechnet.
- **Export:** "Als Text" öffnet das Kopierfenster. Fehlende Zutaten nach Name sortiert, ohne Zeilen mit Fehlt = 0, auf rund 4000 Zeichen begrenzt.
- **Grenzen:** keine Preise, keine Post, kein Händler-Scan, keine Gildenbank. Bank nur vom letzten Öffnen. Klassik/Blizzard-Stil haben die Seite nicht.
- **Debug-Log:** Abschnitt "Einkaufsliste" (Rezepte, Zutaten, Namen unbekannt, Bankstand, letzter Fehler).
