# Changelog
## 0.4.1
- Neu: Ruhiger Modus (Standard): The Spike schreibt nichts mehr in den Chat. Routinemeldungen stehen im Debug-Log; bei einem Fehler erscheint höchstens eine Zeile pro Sitzung. Schalter im Fenster oder `/spike ruhig`.
- Neu: Knopf „Debug-Log“ (und `/spike log`) zum einfachen Fehler melden: Fenster mit fertig markiertem Text, nur Strg+C und einfügen.
- Neu: Protokoll-Ringpuffer (200 Einträge, nur Sitzung; die letzten 20 Fehler bleiben nach /reload erhalten).


## 0.4.0
- Neu: Gildensync (Chars, Berufe, Rezepte) per Addon-Nachrichten GUILD/WHISPER, ohne Server.
- Neu: `Comm.lua` (Versand über ChatThrottleLib, Fallback eigene Queue) und `Sync.lua` (Protokoll, Validierung).
- Neu: Spalte „Quelle“, Online-Anzeige, Statuszeile, Schalter „Sync aktiv“, Button „Jetzt abgleichen“, `/spike sync`.
- `/spike debug` zeigt Sync-Zustand. Neue Mock-Tests `tests/mock_sync.lua` (mehrere simulierte Clients).

## 0.3.2
- Rezept-Scan für Forever (Nachlade-Events, Debug-Ausgabe).
