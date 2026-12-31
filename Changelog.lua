-- The Spike / Changelog.lua
-- AUTOMATISCH ERZEUGT aus CHANGELOG.md (python3 tools/gen_changelog.py). NICHT von Hand ändern.
local _, ns = ...
ns = ns or {}

ns.Changelog = {
  { version = "0.16.2", date = "31.12.2026", items = {
    "Anfragen: Neu stellen nach dem Löschen klappt wieder.",
  } },
  { version = "0.16.1", date = "31.12.2026", items = {
    "Anfragen gehen nur an Handwerker, die online sind. Twinks klappen jetzt.",
  } },
  { version = "0.16.0", date = "31.12.2026", items = {
    "Neu: Einkaufslisten teilen. „Teilen“ zeigt einen Code, „Importieren“ liest ihn.",
  } },
  { version = "0.15.0", date = "30.12.2026", items = {
    "Neu: Handwerker per Addon anfragen. Antworten auf „Mein Charakter“.",
    "Anfragen lassen sich sperren oder in den Einstellungen abschalten.",
  } },
  { version = "0.14.0", date = "30.12.2026", items = {
    "Neu: Einkaufslisten mit Namen, z. B. eine pro Raid. Wechseln und kopieren.",
    "Echtes Minus in der Einkaufsliste. Eine Liste fasst nun 40 Rezepte.",
  } },
  { version = "0.13.1", date = "30.12.2026", items = {
    "Einkaufsliste: Menge tippen, Bank-Stand und Hinweise sind jetzt zuverlässiger.",
  } },
  { version = "0.13.0", date = "30.12.2026", items = {
    "Neue Einkaufsliste: Rezepte mit Menge wählen, die fehlenden Zutaten sehen.",
    "Taschen und Bank werden abgezogen, die Liste lässt sich als Text kopieren.",
  } },
  { version = "0.12.2", date = "30.12.2026", items = {
    "Anfragen: Übernimmt dein Chat-Addon den Text nicht, gibt es das Kopierfenster.",
    "Der Text wird jetzt auf Ankunft im Chatfeld geprüft.",
    "Neuer Knopf „Text kopieren“ auch bei Handwerkern, die online sind.",
  } },
  { version = "0.12.1", date = "30.12.2026", items = {
    "Das Fenster „Zum Kopieren“ schließt jetzt zuverlässig und zeigt den ganzen Text.",
    "Das Kopierfenster passt zum Modern-Stil.",
    "Neue, lesbarere Berufs-Icons (Schneider, Kürschner, Verzauberung, Ingenieur).",
  } },
  { version = "0.12.0", date = "30.12.2026", items = {
    "Neue Farbwelt \"Erde\": warmes Braun mit Pfirsich, jetzt Standard.",
    "Berufe- und Rezepte-Seite neu im Modern-Stil, mit Berufs-Icons.",
    "Rezepte: Die Berufsauswahl links filtert jetzt wirklich.",
    "Englische und deutsche Berufsnamen werden zusammengeführt.",
  } },
  { version = "0.11.2", date = "30.12.2026", items = {
    "Seitenleiste im Modern-Stil: nichts überlappt mehr.",
    "Gilden-Seite: Name deiner Gilde als Titel, Klassen mehrfach wählbar.",
    "Einstellungen im Spiel- und Einfach-Stil passen jetzt ins Fenster.",
    "Neuer Standard: Modern, Start im Tab Gilde.",
  } },
  { version = "0.11.1", date = "30.12.2026", items = {
    "Patchnotes im neuen Modern-Stil, einklappbar.",
    "Größeres Logo in der Seitenleiste.",
    "Das Debug-Log-Fenster öffnet jetzt neben dem Hauptfenster.",
    "Fehler auf der Rezepte-Seite im Modern-Stil behoben.",
  } },
  { version = "0.11.0", date = "29.12.2026", items = {
    "Neuer Stil 'Modern' (unter Einstellungen wählbar).",
    "Dunkles Design mit Gold-Akzent; Farbschema und Akzent sind einstellbar.",
    "Neue Einstellungen-Seite mit Rückfrage beim Zurücksetzen.",
  } },
  { version = "0.10.1", date = "29.12.2026", items = {
    "Debug-Log zeigt weitere Messwerte für kommende Funktionen.",
  } },
  { version = "0.10.0", date = "29.12.2026", items = {
    "Neuer Tab \"Gilde\": Online-Stand, Klassenfilter, Suche.",
    "Neues Logo, auch am Minimap-Button.",
  } },
  { version = "0.8.9", date = "29.12.2026", items = {
    "Berufe: Die Übersicht 'Alle Berufe' ist weg, die Liste links reicht.",
  } },
  { version = "0.8.8", date = "29.12.2026", items = {
    "Das Addon greift nicht mehr in Tooltips und Chat anderer Addons ein.",
  } },
  { version = "0.8.7", date = "29.12.2026", items = {
    "Behoben: Antworten von Mitgliedern kurz nach dem Login gingen manchmal verloren.",
  } },
  { version = "0.8.6", date = "29.12.2026", items = {
    "Behoben: Lange Abgleiche zwischen Mitgliedern brachen nach 90 Sekunden ab.",
    "Behoben: Zwei Chars mit ähnlichem Namen wurden manchmal vertauscht.",
    "Das Addon sendet nach dem Ausschalten nichts mehr.",
  } },
  { version = "0.8.5", date = "29.12.2026", items = {
    "Das Addon sendet nichts, solange der Chat gesperrt ist (z. B. in Instanzen).",
  } },
  { version = "0.8.4", date = "29.12.2026", items = {
    "Behoben: Berufe wurden nicht erkannt, wenn ein Berufsplatz leer war.",
  } },
  { version = "0.8.3", date = "29.12.2026", items = {
    "Neues Logo in der Addon-Liste.",
    "Eintrag im Minimap-Menü (falls das Spiel ihn anzeigt).",
  } },
  { version = "0.8.2", date = "29.12.2026", items = {
    "Debug-Log zeigt mehr Messwerte für kommende Funktionen.",
  } },
  { version = "0.8.1", date = "29.12.2026", items = {
    "Debug-Log: Zutaten-Messung korrigiert.",
  } },
  { version = "0.8.0", date = "29.12.2026", items = {
    "Neu: Das Addon sagt dir jetzt im Spiel, wenn es eine neue Version gibt.",
    "Der Hinweis kommt nur, wenn ein Gildenmitglied die neuere Version hat.",
    "Chat-Hinweis lässt sich in den Einstellungen abschalten.",
  } },
  { version = "0.7.1", date = "29.12.2026", items = {
    "Debug-Log zeigt jetzt mehr Messwerte für kommende Funktionen.",
  } },
  { version = "0.7.0", date = "29.12.2026", items = {
    "Neu: Berufe als Kacheln, ein Klick zeigt Handwerker und Rezepte.",
    "Neu: In der Berufsansicht Suche, „Nur online“ und „Nur Lücken“.",
  } },
  { version = "0.6.0", date = "29.12.2026", items = {
    "Neu: Seitenleiste in den Tabs (Berufe, Rezepte, Filter bei den Chars).",
    "Neu: Einstellungen über das Zahnrad unten rechts, auch Fenstergröße.",
    "Chars-Tabelle übersichtlicher, Fußzeile nur noch eine Reihe.",
  } },
  { version = "0.5.6", date = "29.12.2026", items = {
    "Behoben: Mitglieder erschienen doppelt in der Liste.",
  } },
  { version = "0.5.5", date = "29.12.2026", items = {
    "Behoben: Eigener Char erschien doppelt, wenn jemand eine alte Version hat.",
    "Die Statuszeile zählt jetzt passend zur Tabelle.",
  } },
  { version = "0.5.4", date = "29.12.2026", items = {
    "Neu: Ist ein Handwerker offline, bereitet The Spike einen Brief an ihn vor.",
    "Am Briefkasten füllst du ihn per Knopf aus; abschicken musst du selbst.",
  } },
  { version = "0.5.3", date = "29.12.2026", items = {
    "Behoben: Chars mit gleichem Vornamen werden nicht mehr vermischt.",
    "Behoben: Mitglieder wurden fälschlich als offline angezeigt.",
    "Rezepte-Tab: verständlichere Texte und Hilfe.",
    "Weniger Speicherverbrauch beim Öffnen von Berufen.",
  } },
  { version = "0.5.2", date = "29.12.2026", items = {
    "Patchnotes: Nur die neueste Version ist offen, ältere kannst du aufklappen.",
  } },
  { version = "0.5.1", date = "29.12.2026", items = {
    "Behoben: Dein eigener Char wurde als anderer Spieler gezählt.",
    "Berufe wie Erste Hilfe und Kochkunst erscheinen jetzt immer in der Liste.",
  } },
  { version = "0.5.0", date = "29.12.2026", items = {
    "Neu: Im Rezepte-Tab siehst du, wer ein Rezept kann, und kannst anfragen.",
    "Neu: Schalter \"Nur Lücken\" zeigt Rezepte, die kaum jemand in der Gilde kann.",
    "Neu: /spike quellen zeigt zum Testen, woher Rezepte stammen.",
  } },
  { version = "0.4.3", date = "29.12.2026", items = {
    "Behoben: Gespeicherte Rezepte verschwanden manchmal nach dem Neuladen.",
    "The Spike löscht Rezepte jetzt nur noch, wenn ein Beruf wirklich weg ist.",
  } },
  { version = "0.4.2", date = "29.12.2026", items = {
    "Neuer Tab Patchnotes: Hier siehst du, was in jeder Version neu ist.",
    "Nach einem Update zeigt dir The Spike die Neuerungen einmal an.",
  } },
  { version = "0.4.1", date = "29.12.2026", items = {
    "Neuer Knopf Debug-Log: So meldest du Fehler ganz einfach.",
    "The Spike schreibt jetzt kaum noch in den Chat (Ruhiger Modus).",
  } },
  { version = "0.4.0", date = "29.12.2026", items = {
    "Neu: Gildensync. Du siehst Chars, Berufe und Rezepte deiner Gildenmitglieder.",
    "Das klappt bei allen Mitgliedern, die The Spike auch haben.",
  } },
  { version = "0.3.2", date = "29.12.2026", items = {
    "Rezepte werden jetzt zuverlässig erfasst, wenn du einen Beruf öffnest.",
  } },
  { version = "0.3.1", date = "29.12.2026", items = {
    "Behoben: Das Spielfenster ließ sich nicht öffnen.",
  } },
  { version = "0.3.0", date = "28.12.2026", items = {
    "Neues Fenster im Look des Spiels.",
  } },
  { version = "0.2.0", date = "28.12.2026", items = {
    "Fenster mit Chars, Berufen und Rezeptsuche.",
    "Neuer Minimap-Button zum Öffnen.",
  } },
  { version = "0.1.0", date = "28.12.2026", items = {
    "Erste Version: speichert deine Chars, Berufe und Rezepte.",
  } },
}
