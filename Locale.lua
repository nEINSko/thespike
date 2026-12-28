-- The Spike / Locale.lua
-- Alle sichtbaren Texte (Deutsch) an einer Stelle. Fehlende Schlüssel liefern den Schlüssel selbst.
local _, ns = ...
ns = ns or {}

local L = setmetatable({}, { __index = function(_, k) return tostring(k) end })
ns.L = L

L.TITLE            = "TheSpike"
L.CLOSE            = "Schließen"

L.TAB_CHARS        = "Chars"
L.TAB_PROFS        = "Berufe"
L.TAB_RECIPES      = "Rezepte"

L.COL_NAME         = "Name"
L.COL_REALM        = "Realm"
L.COL_CLASS        = "Klasse"
L.COL_LEVEL        = "Lvl"
L.COL_GUILD        = "Gilde"
L.COL_PROFS        = "Berufe"
L.COL_UPDATED      = "Stand"
L.COL_CHAR         = "Char"
L.COL_SKILL        = "Skill"
L.COL_RECIPES      = "Rezepte"
L.COL_RECIPE       = "Rezept"
L.COL_PROFESSION   = "Beruf"
L.COL_CRAFTERS     = "Wer kann es"

L.NO_CHARS         = "Noch keine Chars gespeichert. Einloggen und Berufsfenster öffnen."
L.NO_PROFS         = "Keine Berufe gespeichert."
L.NO_RECIPES       = "Noch keine Rezepte gespeichert. Berufsfenster öffnen."
L.NO_HITS          = "Keine Treffer."
L.SEARCH           = "Suche:"
L.SEARCH_HINT      = "Rezeptname (Teilstring)"
L.HITS             = "%d Treffer"
L.CHARS_COUNT      = "%d Chars"
L.DETAIL_HINT      = "Rezept anklicken für Details."
L.DETAIL_CRAFTERS  = "Können es herstellen:"
L.DETAIL_MORE      = "... und %d weitere"
L.NEVER            = "-"
L.NO_GUILD         = "-"
L.NO_PROF          = "keine"
L.RECIPES_N        = "%d Rezepte"

L.TIP_MINIMAP_1    = "Linksklick: Fenster öffnen/schließen"
L.TIP_MINIMAP_2    = "Ziehen: Button verschieben"
L.TIP_MINIMAP_3    = "Ausblenden: /spike minimap"

L.WIN_ERROR        = "Fenster konnte nicht erstellt werden: %s"
L.UI_ERROR         = "UI-Fehler: %s"
L.MINIMAP_HIDDEN   = "Minimap-Button ausgeblendet. Mit /spike minimap wieder anzeigen."
L.MINIMAP_SHOWN    = "Minimap-Button angezeigt."

L.STYLE_TO_BLIZZ   = "Blizzard-Stil"
L.STYLE_TO_FLAT    = "Einfacher Stil"
L.STYLE_USE_FLAT   = "Einfacher Stil"
L.STYLE_SET        = "Fensterstil: %s"
L.STYLE_NAME_BLIZZ = "Blizzard"
L.STYLE_NAME_FLAT  = "Einfach"
L.STYLE_UNAVAIL    = "Blizzard-Stil nicht verfügbar (%s), einfacher Stil wird genutzt."
L.STYLE_FALLBACK   = "Blizzard-Fenster fehlgeschlagen, einfacher Stil wird genutzt: %s"
L.STYLE_USAGE      = "Nutzung: /spike stil blizzard|einfach"
L.RESET_WIN        = "Fensterposition und -größe zurückgesetzt."

L.HELP             = "Befehle: /spike (Fenster) | status | chars | find <Rezept> | stil | minimap | debug"
