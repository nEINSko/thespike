# Changelog

## 0.4.0
- Neu: Gildensync (Chars, Berufe, Rezepte) per Addon-Nachrichten GUILD/WHISPER, ohne Server.
- Neu: `Comm.lua` (Versand über ChatThrottleLib, Fallback eigene Queue) und `Sync.lua` (Protokoll, Validierung).
- Neu: Spalte „Quelle“, Online-Anzeige, Statuszeile, Schalter „Sync aktiv“, Button „Jetzt abgleichen“, `/spike sync`.
- `/spike debug` zeigt Sync-Zustand. Neue Mock-Tests `tests/mock_sync.lua` (mehrere simulierte Clients).

## 0.3.2
- Rezept-Scan für Forever (Nachlade-Events, Debug-Ausgabe).
