<img src="docs/logo.png" alt="The Spike" width="128">

# The Spike

Nicht mit Riot Games verbunden.

Gilden-Addon für WoW Forever: Sieh, welche Chars, Berufe und Rezepte deine Gilde hat, und finde schnell, wer dir etwas herstellen kann.

## Was kann The Spike?

- Zeigt die Chars und Berufe aller Gildenmitglieder, die The Spike auch haben.
- Rezeptsuche „Wer kann das herstellen?“: Du siehst sofort, wer das Rezept kennt und wer gerade online ist.
- Anfragen per Flüstern vorbereiten, bei Offline-Spielern auch per Post (ab Version 0.5.4).
- Lücken: Rezepte, die in deiner Gilde niemand (oder nur eine Person) kann.
- Patchnotes direkt im Spiel.
- Update-Hinweis (ab Version 0.8.0): Hat ein Gildenmitglied eine neuere Version, zeigt The Spike ein Banner im Fenster, einen roten Punkt am Minimap-Button und einmal pro Sitzung eine Zeile im Chat (abschaltbar im Zahnrad).
- Ruhiger Modus: The Spike meldet sich nicht von allein im Chat. Es antwortet nur, wenn du einen Befehl eingibst.

## Installation

**Mit WowUp (empfohlen):**
1. WowUp ab Version 2.24 starten und oben den Forever-Client wählen.
2. Auf „Addons“ gehen und „Install from URL“ wählen.
3. `https://github.com/nEINSko/thespike` einfügen und bestätigen.
4. Fertig. Updates kommen danach automatisch.

**Von Hand:** Lade unter „Releases“ das neueste ZIP herunter. Kopiere den Ordner `TheSpike` aus dem ZIP nach `Interface/AddOns` in deinem WoW-Ordner.

The Spike ist nur für das offizielle WoW Forever getestet.

## Die ersten Schritte

1. Tippe `/spike` oder klicke auf den Minimap-Button. Das Fenster öffnet sich.
2. Öffne einmal jeden deiner Berufe, damit The Spike deine Rezepte kennt.
3. Die Gildenmitglieder siehst du, sobald sie The Spike auch haben und online waren. Der Abgleich dauert ein bis zwei Minuten.

## Bedienung

- **Gilde:** alle Mitglieder mit Online-Stand, Klasse, Level und Zone; Filter Alle/Online/Meine, Klassen und Suche.
- **Berufe:** Übersicht als Kacheln (Beruf, Anzahl Handwerker, davon online). Ein Klick auf eine Kachel oder links in der Seitenleiste öffnet den Beruf: oben die Handwerker, darunter die Rezepte mit Suche, „Nur online“ und „Nur Lücken“. Ein Klick auf ein Rezept zeigt, wer es kann. „Zurück“ führt zur Übersicht.
- **Rezepte:** Suchfeld oben, darunter die Treffer. Ein Klick zeigt, wer das Rezept herstellen kann. „Anfragen“ bereitet eine Nachricht vor, die du selbst abschickst. The Spike sendet nie von allein.
- **Patchnotes:** was in welcher Version neu ist.

**Nur Lücken:** Zeigt Rezepte, die in deiner Gilde niemand oder nur eine Person kann. Es zählen nur Rezepte, die du selbst im Berufsfenster gesehen hast.

**Anfragen:** Ist der Handwerker online, flüsterst du ihn mit einer fertigen Vorlage an. Ist er offline, bereitet „Per Post anfragen“ einen höflichen Brief vor. Du schickst ihn selbst ab, es werden nie Gold oder Gegenstände angehängt.

**Seitenleiste:** In den Tabs Berufe und Rezepte wählst du links aus (Filter oder Beruf). Bei schmalem Fenster verschwindet sie.

**Einstellungen:** Das Zahnrad unten rechts öffnet sie, ein zweiter Klick oder ein Tab schließt sie. Dort stehen Abgleich, Ruhiger Modus, Minimap-Button, Fensterstil, Fenstergröße, Patchnotes nach Update und Zurücksetzen.

**Fehler melden:** Zahnrad, dann „Protokoll anzeigen“ (oder unten auf der Patchnotes-Seite).

| Befehl | Wirkung |
|---|---|
| `/spike` oder `/ts` | Fenster öffnen oder schließen |
| `/spike sync` | Abgleich mit der Gilde anstoßen und Status zeigen |
| `/spike log` | Debug-Log zum Kopieren öffnen |
| `/spike ruhig` | Ruhigen Modus an- oder ausschalten |
| `/spike patchnotes` | Patchnotes öffnen |

## Datenschutz

- **Geteilt wird:** Charname, Klasse, Level, Berufe und Rezepte.
- **Mit wem:** nur mit Mitgliedern deiner Gilde, die The Spike auch haben. Das läuft über unsichtbare Addon-Nachrichten. Es gibt keinen Server und im Chat ist nichts zu sehen.
- **Nicht geteilt wird:** keine Accountdaten, kein Gold, keine Chatinhalte.
- **Abschalten:** Schalter „Abgleich mit der Gilde“ in den Einstellungen (Zahnrad).

## Häufige Fragen

**Ich sehe niemanden aus meiner Gilde.**
Ihr braucht beide The Spike, mindestens Version 0.5.1, und müsst beide einmal online gewesen sein. Tippe dann `/spike sync`.

**Meine Rezepte sind leer.**
Öffne einmal jeden deiner Berufe im Spiel.

**Woher weiß The Spike, dass es eine neue Version gibt?**
Ein Addon kann im Internet nichts nachschauen, auch nicht auf GitHub. The Spike merkt es nur, wenn ein Gildenmitglied mit der neueren Version online war. Dann erscheint das Banner „Neue Version … verfügbar. Update über WowUp.“ Ist niemand mit der neuen Version online, kommt kein Hinweis. Das Banner verschwindet mit „Verstanden“. Die Chatzeile (eine pro Version und Sitzung) schaltest du im Zahnrad unter „Update-Hinweis im Chat“ aus.

**Wie melde ich einen Fehler?**
Klicke im Fenster auf „Debug-Log“ und drücke Strg+C. Füge den Text mit Strg+V im Gildenchat oder hier auf GitHub unter „Issues“ ein.

**Ein Mitglied steht als offline da, obwohl es online ist.**
Das passiert nur bei Version 0.5.2 oder älter. Ab 0.5.3 ist es behoben, bitte aktualisieren.

## Mitmachen und Lizenz

Fehler und Ideen gern unter „Issues“ auf GitHub melden.

**Lizenz:** Alle Rechte vorbehalten. Du darfst The Spike gern mit deiner Gilde nutzen. Für Weitergabe oder Änderungen frag bitte vorher.

**Danke** an DonCoohd für das MIT-lizenzierte Addon [Guildon](https://github.com/WoW-Forever-Addons/guildon), das die Anregung für den Fensteraufbau gegeben hat.

Technische Hinweise für Entwickler stehen in [DEVELOPMENT.md](DEVELOPMENT.md).
