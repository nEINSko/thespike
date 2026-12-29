-- The Spike / UI/Slash.lua
-- Slash-Befehle /spike und /ts. Spätere Fenster-UI kann ns.Commands erweitern.
local _, ns = ...
ns = ns or {}

ns.Commands = {}
local P = function(m) ns.Print(m) end

local function SortedChars() return ns.GetAllChars() end
local function CountRecipes(c) return ns.CountRecipes(c) end

ns.Commands.status = function()
  local list = SortedChars()
  local c, key = ns.GetChar(false)
  P("v" .. ns.GetVersion() .. " | Chars gespeichert: " .. #list)
  if c then
    P(key .. ": Lvl " .. tostring(c.level) .. " " .. tostring(c.class) .. ", Gilde: " .. tostring(c.guild or "-") .. ", Rezepte: " .. CountRecipes(c))
  else
    P("Aktueller Char noch nicht erfasst.")
  end
  if ns.lastScan then
    P("Letzter Scan: " .. tostring(ns.lastScan.prof) .. " = " .. ns.lastScan.count .. " (" .. tostring(ns.lastScan.source) .. ")" .. (ns.lastScan.note and (" " .. ns.lastScan.note) or ""))
  end
  if ns.lastError then P("Letzter Fehler: " .. ns.lastError) end
end

ns.Commands.chars = function()
  local list = SortedChars()
  if #list == 0 then P("Keine Chars gespeichert.") return end
  for _, e in ipairs(list) do
    local c = e.c
    local profs = {}
    for _, p in ipairs(c.professions or {}) do
      profs[#profs + 1] = p.name .. " " .. (p.skill or 0) .. "/" .. (p.max or 0)
    end
    P(e.key .. " (Lvl " .. tostring(c.level) .. " " .. tostring(c.class) .. "): " .. (#profs > 0 and table.concat(profs, ", ") or "keine Berufe") .. " | Rezepte: " .. CountRecipes(c))
  end
end

ns.Commands.window = function() if ns.ToggleWindow then ns.ToggleWindow() end end

-- /spike patchnotes (oder /spike neu): Fenster auf dem Tab Patchnotes.
ns.Commands.patchnotes = function() if ns.ShowWindow then ns.ShowWindow("patchnotes") end end
ns.Commands.neu = ns.Commands.patchnotes

-- /spike sync [an|aus|jetzt]: ohne Argument Status im Chat.
ns.Commands.sync = function(arg)
  arg = (arg or ""):lower()
  local S = ns.Sync
  if not S then P("Sync-Modul nicht geladen.") return end
  if arg == "an" or arg == "ein" then S.SetEnabled(true)
  elseif arg == "aus" then S.SetEnabled(false)
  elseif arg == "jetzt" or arg == "abgleichen" then S.SyncNow()
  elseif arg == "" or arg == "status" then
    P(S.StatusLine())
    local n = 0
    for _, e in ipairs(ns.GetAllChars()) do if e.source == "guild" then n = n + 1 end end
    P("Gilde: " .. tostring(S.DisplayGuild() or "-") .. " | fremde Chars: " .. n .. " | Queue: " .. ns.Comm.QueueLength()
      .. " | Prefix registriert: " .. (ns.Comm.registered and "ja" or "nein"))
  else
    P(ns.L.SYNC_USAGE)
  end
end

ns.Commands.stil = function(arg)
  arg = (arg or ""):lower()
  if arg == "blizzard" then ns.SetStyle("blizzard")
  elseif arg == "modern" then ns.SetStyle("modern")
  elseif arg == "einfach" or arg == "flat" then ns.SetStyle("flat")
  else
    P(ns.L.STYLE_USAGE .. " (aktiv: " .. tostring(ns.ActiveStyle()) .. ", gewählt: " .. tostring(ns.GetStyle()) .. ")")
  end
end
ns.Commands.style = ns.Commands.stil

ns.Commands.reset = function() ns.ResetWindowPlace() end

ns.Commands.minimap = function()
  if ns.ToggleMinimapButton then ns.ToggleMinimapButton() end
end

-- /spike find <x>: Fenster auf Rezepte-Tab mit Suchbegriff. Chat-Ausgabe nur, wenn das Fenster nicht geht.
ns.Commands.find = function(arg)
  arg = (arg or ""):match("^%s*(.-)%s*$")
  if arg == "" then P("Nutzung: /spike find <Rezeptname>") return end
  if ns.ShowWindow and ns.ShowWindow("recipes", arg) then return end
  local needle = arg:lower()
  local hits, total = {}, 0
  for _, e in ipairs(SortedChars()) do
    for profName, recipes in pairs(e.c.recipes or {}) do
      for id, name in pairs(recipes) do
        if type(name) == "string" and name:lower():find(needle, 1, true) then
          hits[name] = hits[name] or {}
          table.insert(hits[name], e.key .. " (" .. profName .. ")")
          total = total + 1
        end
      end
    end
  end
  if total == 0 then P("Nichts gefunden für '" .. arg .. "' (nur lokal gescannte Chars).") return end
  local names = {}
  for name in pairs(hits) do names[#names + 1] = name end
  table.sort(names)
  for i, name in ipairs(names) do
    if i > 15 then P("... " .. (#names - 15) .. " weitere Treffer, Suchbegriff verfeinern.") break end
    P(name .. ": " .. table.concat(hits[name], ", "))
  end
end

ns.Commands.debug = function()
  local checks = ns.DEBUG_APIS
  local okList, missing = {}, {}
  for _, path in ipairs(checks) do
    local v = ns.Resolve(path)
    if v ~= nil then okList[#okList + 1] = path else missing[#missing + 1] = path end
  end
  local build = "?"
  if GetBuildInfo then
    local ok, v, b, _, toc = pcall(GetBuildInfo)
    if ok then build = tostring(v) .. " (" .. tostring(b) .. ", TOC " .. tostring(toc) .. ")" end
  end
  P("Client: " .. build .. " | WOW_PROJECT_ID=" .. tostring(WOW_PROJECT_ID))
  P("|cff00ff00Vorhanden:|r " .. table.concat(okList, ", "))
  P("|cffff4444Fehlt:|r " .. (#missing > 0 and table.concat(missing, ", ") or "-"))
  if ns.unsupportedEvents then P("Nicht registrierbare Events: " .. table.concat(ns.unsupportedEvents, ", ")) end
  if ns.lastSkipped then P("Rezepte ohne Link/ID übersprungen: " .. ns.lastSkipped) end

  -- Aktiver Pfad
  local modern = ns.Resolve("C_TradeSkillUI.GetAllRecipeIDs") ~= nil and ns.Resolve("C_TradeSkillUI.GetRecipeInfo") ~= nil
  local classic = ns.Resolve("GetNumTradeSkills") ~= nil and ns.Resolve("GetTradeSkillInfo") ~= nil
  P("Rezept-Pfad aktiv: " .. (modern and "modern (C_TradeSkillUI)" or (classic and "classic (GetTradeSkillInfo)" or "|cffff4444keiner|r")))

  -- Event-Gruppen (ok = registrierbar, NEIN = Client kennt Event nicht, ? = nie versucht)
  local groups = {
    { "Berufsfenster", { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_CLOSE" } },
    { "Rezepte", { "NEW_RECIPE_LEARNED" } },
    { "Char", { "SKILL_LINES_CHANGED", "PLAYER_GUILD_UPDATE" } },
    { "Classic (tot?)", { "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE" } },
  }
  for _, g in ipairs(groups) do
    local parts = {}
    for _, ev in ipairs(g[2]) do
      local st = ns.EventStatus(ev)
      parts[#parts + 1] = ev .. "=" .. (st == true and "ok" or (st == false and "|cffff4444NEIN|r" or "?"))
    end
    P("Events " .. g[1] .. ": " .. table.concat(parts, " "))
  end

  -- Letzter Scan
  local ls = ns.lastScan
  if ls then
    local age = ls.time and (time() - ls.time) or 0
    P("Letzter Scan: " .. tostring(ls.prof) .. " | " .. tostring(ls.count) .. " Rezepte | Quelle " .. tostring(ls.source)
      .. " | Auslöser " .. tostring(ls.trigger or ns.scanTrigger or "?") .. " | vor " .. age .. "s" .. (ls.note and (" | " .. ls.note) or ""))
  else
    P("Letzter Scan: noch keiner (Berufsfenster öffnen).")
  end

  -- Speicher + Char-Key + Realm
  local chars = ns.GetAllChars()
  local nRecipes = 0
  for _, e in ipairs(chars) do nRecipes = nRecipes + ns.CountRecipes(e.c) end
  local _, realmKnown = ns.Realm()
  local rawRealm = "?"
  if GetRealmName then
    local ok, r = pcall(GetRealmName)
    rawRealm = ok and ("'" .. tostring(r) .. "'") or "Fehler"
  end
  P("Gespeichert: " .. #chars .. " Chars, " .. nRecipes .. " Rezepte | CharKey: " .. tostring(ns.CharKey())
    .. " | GetRealmName=" .. rawRealm .. (realmKnown and "" or " |cffffaa00(leer: Fallback-Realm '" .. ns.REALM_FALLBACK .. "' im Einsatz)|r"))

  -- Rezepte je Beruf, Berufsliste, letztes Löschen
  do
    local me = ns.GetChar(false)
    local parts = {}
    for prof, r in pairs(me and me.recipes or {}) do
      local n = 0
      if type(r) == "table" then for _ in pairs(r) do n = n + 1 end end
      parts[#parts + 1] = tostring(prof) .. "=" .. n
    end
    table.sort(parts)
    P("Rezepte je Beruf: " .. (#parts > 0 and table.concat(parts, ", ") or "-"))
    local names = ns.lastProfList
    if not names then
      names = {}
      for _, p in ipairs(me and me.professions or {}) do names[#names + 1] = p.name end
    end
    P("Berufsliste: " .. (#names > 0 and table.concat(names, ", ") or "-"))
    local ld = ns.lastDelete
    if ld then
      P("Letztes Löschen: " .. ld.prof .. " (" .. ld.count .. ", " .. ld.reason .. ", vor " .. math.floor(ns.Clock() - ld.t) .. " s)")
    else
      P("Letztes Löschen: keines")
    end
  end

  -- Fensterstil
  P("Fensterstil: aktiv " .. tostring(ns.ActiveStyle()) .. ", gewählt " .. tostring(ns.GetStyle())
    .. " | Blizzard-Bau: " .. (ns.blizzFailed and ("|cffff4444gescheitert:|r " .. tostring(ns.blizzError)) or "ok/nicht versucht"))

  -- Zutaten-Messung (v0.7.1)
  if ns.ReagentLines then
    P("|cffffd100" .. ns.L.REAG_SECTION .. "|r")
    for _, line in ipairs(ns.ReagentLines()) do P(line) end
  end

  -- Messung 0.8.2
  if ns.MeasureLines then
    P("|cffffd100" .. ns.L.MEAS_SECTION .. "|r")
    for _, line in ipairs(ns.MeasureLines()) do P(line) end
  end

  -- Messung 0.9.1
  if ns.Measure091Lines then
    P("|cffffd100" .. ns.L.MEAS091_SECTION .. "|r")
    for _, line in ipairs(ns.Measure091Lines()) do P(line) end
  end

  -- Gildensync
  if ns.Sync then
    for _, line in ipairs(ns.Sync.DebugLines()) do P(line) end
  end

  -- Gilde-Dashboard (v0.9.0)
  if ns.Roster then
    P("|cffffd100Gilde-Dashboard|r")
    local okR, lines = pcall(ns.Roster.DebugLines)
    for _, line in ipairs(okR and lines or { "Fehler: " .. tostring(lines) }) do P(line) end
  end
end

-- /spike quellen: Verteilung der Rezept-Herkunft (nur Messung, Zahlen roh)
ns.Commands.quellen = function()
  P("|cffffd100" .. ns.L.SRC_SECTION .. "|r")
  for _, line in ipairs(ns.SourceLines()) do P(line) end
end

ns.Commands.log = function()
  if ns.ShowLogWindow then ns.ShowLogWindow() else P("Log-Fenster nicht geladen.") end
end

ns.Commands.ruhig = function(arg)
  arg = (arg or ""):lower()
  local on
  if arg == "an" or arg == "ein" then on = true
  elseif arg == "aus" then on = false
  elseif arg == "" then on = not ns.Quiet()
  else P(ns.L.QUIET_USAGE) return end
  ns.SetQuiet(on)
  P(on and ns.L.QUIET_ON or ns.L.QUIET_OFF)
end

ns.Commands.messen = function(arg)
  arg = (arg or ""):lower()
  local on = ns.Measure and ns.Measure.IsOn and ns.Measure.IsOn() or false
  if arg == "an" or arg == "ein" then on = true
  elseif arg == "aus" then on = false
  elseif arg ~= "" then P(ns.L.MEASURE_USAGE) return end
  if arg ~= "" and ns.Measure and ns.Measure.SetMode then ns.Measure.SetMode(on) end
  P(on and ns.L.MEASURE_ON or ns.L.MEASURE_OFF)
end

ns.Commands.help = function()
  P(ns.L and ns.L.HELP or "Befehle: /spike | status | chars | find <Rezeptname> | minimap | debug")
end

local function Handler(msg)
  msg = msg or ""
  local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "" then cmd = "window" end
  local fn = ns.Commands[cmd] or ns.Commands.help
  local ok, err = pcall(fn, rest)
  if not ok then P("|cffff4444Fehler:|r " .. tostring(err)) end
end

SLASH_THESPIKE1 = "/spike"
SLASH_THESPIKE2 = "/ts"
SlashCmdList = SlashCmdList or {}
SlashCmdList["THESPIKE"] = Handler
