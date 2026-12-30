-- The Spike / Log.lua
-- Ringpuffer (ns.Log) und Debug-Bericht (ns.BuildReport) für das Debug-Log-Fenster.
-- Puffer nur im Speicher; in die SavedVariables gehen nur die letzten 20 ERROR-Einträge
-- (db.errorLog), damit Fehler nach /reload noch sichtbar sind.
-- Datenschutz: keine Chatinhalte anderer Spieler, keine Account-/Mail-/Tokenwerte, geheime Werte nie.
local _, ns = ...
ns = ns or {}

local MAX_RING, MAX_PERSIST, MAX_TEXT, DEDUPE_WINDOW, REPORT_LINES = 200, 20, 300, 5, 40
local LEVELS = { INFO = true, WARN = true, ERROR = true }
local ring = {}
ns.logRing = ring
ns.LOG_MAX = MAX_RING

local function Now() return (GetTime and GetTime()) or 0 end
local startTime = Now()
local pendingErrors = {}   -- ERROR vor ADDON_LOADED (DB noch nicht da)

-- ---------------------------------------------------------------- Bereinigung
local function IsSecret(v)
  local f = rawget(_G, "issecretvalue")
  if type(f) ~= "function" then return false end
  local ok, res = pcall(f, v)
  return ok and res and true or false
end

-- Text -> sicherer Klartext (ohne Farb-/Link-Codes, Steuerzeichen, Mail, Battle.net-Tag). nil bei geheimem Wert.
local function Clean(v, keepNewlines)
  if IsSecret(v) then return nil end
  local ok, s = pcall(tostring, v)
  if not ok or type(s) ~= "string" or IsSecret(s) then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
  if not keepNewlines then s = s:gsub("%c", " ") else s = s:gsub("[%z\1-\9\11-\31]", " ") end
  s = s:gsub("[%w%.%-_%+]+@[%w%-]+%.[%w%.%-]+", "<mail>"):gsub("([^%s#]+)#%d%d%d%d+", "<bnet>")
  s = s:gsub("|", "/")
  return s
end
ns.CleanText = Clean

-- ---------------------------------------------------------------- Persistenz (nur ERROR)
local function Persist(text, stamp)
  local db = ns.DB and ns.DB()
  if type(db) ~= "table" then
    if #pendingErrors < MAX_PERSIST then pendingErrors[#pendingErrors + 1] = { text = text, t = stamp } end
    return
  end
  if type(db.errorLog) ~= "table" then db.errorLog = {} end
  local list = db.errorLog
  for i = #list, math.max(1, #list - DEDUPE_WINDOW + 1), -1 do
    if type(list[i]) == "table" and list[i].text == text then
      list[i].n = (list[i].n or 1) + 1
      list[i].t = stamp
      return
    end
  end
  list[#list + 1] = { text = text, t = stamp, n = 1 }
  while #list > MAX_PERSIST do table.remove(list, 1) end
end

-- ---------------------------------------------------------------- Ringpuffer
local function ClockString()
  if date then
    local ok, s = pcall(date, "%H:%M:%S")
    if ok and s then return s end
  end
  return "--:--:--"
end

-- level: INFO | WARN | ERROR. Gleiche Meldung kurz hintereinander wird zusammengefasst (n erhöht).
function ns.Log(level, text)
  local ok, res = pcall(function()
    if not LEVELS[level] then level = "INFO" end
    local s = Clean(text)
    if not s then return false end
    if #s > MAX_TEXT then s = s:sub(1, MAX_TEXT) .. "..." end
    for i = #ring, math.max(1, #ring - DEDUPE_WINDOW + 1), -1 do
      local e = ring[i]
      if e.level == level and e.text == s then
        table.remove(ring, i)
        e.n, e.t, e.clock = e.n + 1, Now(), ClockString()
        ring[#ring + 1] = e
        if level == "ERROR" then Persist(s, time and time() or 0) end
        return true
      end
    end
    ring[#ring + 1] = { level = level, text = s, n = 1, t = Now(), clock = ClockString() }
    while #ring > MAX_RING do table.remove(ring, 1) end
    if level == "ERROR" then Persist(s, time and time() or 0) end
    return true
  end)
  return ok and res or false
end

function ns.LogClear() for i = #ring, 1, -1 do ring[i] = nil end end

local function FormatEntry(e)
  local rel = e.t - startTime
  return string.format("[+%ds %s] %-5s %s%s", math.floor(rel + 0.5), e.clock or "", e.level, e.text,
    e.n > 1 and (" ... x" .. e.n) or "")
end

-- Letzte `count` Einträge als Textzeilen (älteste zuerst).
function ns.LogLines(count)
  local out = {}
  for i = math.max(1, #ring - (count or REPORT_LINES) + 1), #ring do out[#out + 1] = FormatEntry(ring[i]) end
  return out
end

-- DB geladen: Fehler aus der letzten Sitzung merken (nur lesen), vorab gepufferte ERRORs nachtragen.
ns.On("ADDON_LOADED", function(_, name)
  if name ~= ns.ADDON_NAME then return end
  local db = ns.DB and ns.DB()
  if type(db) ~= "table" then return end
  if type(db.errorLog) ~= "table" then db.errorLog = {} end
  if not ns.prevErrors then
    ns.prevErrors = {}
    for _, e in ipairs(db.errorLog) do
      if type(e) == "table" and type(e.text) == "string" then
        ns.prevErrors[#ns.prevErrors + 1] = { text = e.text, t = tonumber(e.t) or 0, n = tonumber(e.n) or 1 }
      end
    end
  end
  for _, e in ipairs(pendingErrors) do Persist(e.text, e.t) end
  pendingErrors = {}
end)

-- ---------------------------------------------------------------- gemeinsame Prüflisten (auch /spike debug)
ns.DEBUG_APIS = {
  "GetProfessions", "GetProfessionInfo", "GetNumSkillLines", "GetSkillLineInfo",
  "C_TradeSkillUI.GetAllRecipeIDs", "C_TradeSkillUI.GetRecipeInfo", "C_TradeSkillUI.GetBaseProfessionInfo",
  "C_TradeSkillUI.IsTradeSkillLinked", "C_TradeSkillUI.IsTradeSkillGuild",
  "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillLine", "GetTradeSkillRecipeLink",
  "IsTradeSkillLinked", "IsTradeSkillGuild",
  "GetNumCrafts", "GetCraftInfo", "GetCraftName", "GetCraftDisplaySkillLine", "GetCraftRecipeLink",
  "C_TradeSkillUI.GetRecipeSourceText", "C_TradeSkillUI.GetRecipeLink", "ChatFrame_OpenChat",
  "C_ChatInfo.SendAddonMessage", "SendAddonMessage", "ChatThrottleLib",
}
ns.DEBUG_EVENT_GROUPS = {
  { "Berufsfenster", { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_CLOSE" } },
  { "Rezepte", { "NEW_RECIPE_LEARNED" } },
  { "Char", { "SKILL_LINES_CHANGED", "PLAYER_GUILD_UPDATE" } },
  { "Sync", { "CHAT_MSG_ADDON", "GUILD_ROSTER_UPDATE" } },
  { "Classic (tot?)", { "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE" } },
}

-- ---------------------------------------------------------------- Bericht
local function S(v)
  if v == nil then return "-" end
  local s = Clean(v)
  return s or "<geheim>"
end

local function Age(t)
  if not t then return "nie" end
  local d = (time and time() or 0) - t
  if d < 0 then d = 0 end
  if d < 120 then return d .. " s" end
  if d < 7200 then return math.floor(d / 60) .. " min" end
  return math.floor(d / 3600) .. " h"
end

local function CountRaw(t) local n = 0 if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end return n end

function ns.BuildReport()
  local out = {}
  local function add(s) out[#out + 1] = s end
  local function section(title, fn)
    add("")
    add("== " .. title .. " ==")
    local ok, err = pcall(fn)
    if not ok then add("(Abschnitt fehlgeschlagen: " .. S(err) .. ")") end
  end
  local Sync = ns.Sync

  add("The Spike Debug-Log (bitte komplett kopieren und einfügen)")

  section("Addon / Client", function()
    add("Addon-Version: " .. S(ns.GetVersion and ns.GetVersion() or "?") .. " (DB-Version " .. S(ns.DB_VERSION) .. ")")
    local ok, v, b, d, toc = pcall(GetBuildInfo or function() return "?" end)
    add("Client: " .. (ok and (S(v) .. " Build " .. S(b) .. " (" .. S(d) .. "), TOC " .. S(toc)) or "GetBuildInfo Fehler")
      .. " | WOW_PROJECT_ID=" .. S(rawget(_G, "WOW_PROJECT_ID")))
    local okd, now = pcall(date or function() return "?" end, "%Y-%m-%d %H:%M:%S")
    add("Datum/Uhrzeit: " .. S(okd and now or "?") .. " | Sprache: " .. S(GetLocale and GetLocale() or "?")
      .. " | Sitzung: " .. math.floor(Now() - startTime) .. " s")
  end)

  section("Char / Realm / Gilde", function()
    local raw = "?"
    if GetRealmName then
      local ok, r = pcall(GetRealmName)
      raw = ok and ("'" .. S(r) .. "'") or "Fehler"
    end
    local _, known = ns.Realm()
    add("CharKey: " .. S(ns.CharKey()) .. " | GetRealmName=" .. raw)
    add("Realm-Fallback aktiv: " .. (known and "nein" or ("JA (Platzhalter '" .. ns.REALM_FALLBACK .. "')")))
    local c = ns.GetChar(false)
    local g = Sync and Sync.GuildName and Sync.GuildName()
    add("Gilde: " .. S(g or (c and c.guild) or "-") .. " | in Gilde: " .. tostring(IsInGuild and IsInGuild() or false)
      .. (c and (" | Level " .. S(c.level) .. " " .. S(c.class)) or " | Char noch nicht erfasst"))
  end)

  section("Fenster", function()
    add("Fensterstil: aktiv " .. S(ns.ActiveStyle and ns.ActiveStyle()) .. ", gewählt " .. S(ns.GetStyle and ns.GetStyle()))
    if ns.Theme then add("Schema/Akzent: " .. S(ns.Theme.Scheme()) .. " / " .. S(ns.Theme.Accent())) end
    add("Blizzard-Bau: " .. (ns.blizzFailed and ("GESCHEITERT: " .. S(ns.blizzError)) or "ok/nicht versucht")
      .. " | fehlendes Template/Funktion: " .. S(ns.BlizzMissing and ns.BlizzMissing() or "-"))
    add("Letzter Fehler (Sitzung): " .. S(ns.lastError or "-"))
  end)

  section("APIs / Events", function()
    local have, miss = {}, {}
    for _, path in ipairs(ns.DEBUG_APIS) do
      if ns.Resolve(path) ~= nil then have[#have + 1] = path else miss[#miss + 1] = path end
    end
    add("Vorhanden: " .. table.concat(have, ", "))
    add("Fehlt: " .. (#miss > 0 and table.concat(miss, ", ") or "-"))
    local modern = ns.Resolve("C_TradeSkillUI.GetAllRecipeIDs") ~= nil and ns.Resolve("C_TradeSkillUI.GetRecipeInfo") ~= nil
    local classic = ns.Resolve("GetNumTradeSkills") ~= nil and ns.Resolve("GetTradeSkillInfo") ~= nil
    add("Rezept-Pfad aktiv: " .. (modern and "modern (C_TradeSkillUI)" or (classic and "classic (GetTradeSkillInfo)" or "KEINER")))
    for _, g in ipairs(ns.DEBUG_EVENT_GROUPS) do
      local parts = {}
      for _, ev in ipairs(g[2]) do
        local st = ns.EventStatus(ev)
        parts[#parts + 1] = ev .. "=" .. (st == true and "ok" or (st == false and "NEIN" or "?"))
      end
      add("Events " .. g[1] .. ": " .. table.concat(parts, " "))
    end
    if ns.unsupportedEvents then add("Nicht registrierbar: " .. table.concat(ns.unsupportedEvents, ", ")) end
  end)

  section("Scan", function()
    local c = ns.GetChar(false)
    if c and type(c.professions) == "table" then
      for _, p in ipairs(c.professions) do
        local sc = ns.scanByProf and ns.scanByProf[p.name]
        add("Beruf " .. S(p.name) .. " " .. S(p.skill) .. "/" .. S(p.max) .. ": " .. ns.CountRecipes(c, p.name) .. " Rezepte gespeichert | "
          .. (sc and ("Scan " .. sc.count .. " via " .. S(sc.source) .. ", Auslöser " .. S(sc.trigger) .. ", vor " .. Age(sc.time)
            .. (sc.note and (", " .. S(sc.note)) or "")) or "kein Scan in dieser Sitzung"))
      end
      if #c.professions == 0 then add("Keine Berufe gespeichert.") end
    else
      add("Kein eigener Char erfasst.")
    end
    local ls = ns.lastScan
    add("Letzter Scan: " .. (ls and (S(ls.prof) .. " = " .. S(ls.count) .. " via " .. S(ls.source) .. " vor " .. Age(ls.time)) or "noch keiner")
      .. (ns.lastSkipped and (" | ohne Link/ID übersprungen: " .. ns.lastSkipped) or ""))
    local own, ownR = 0, 0
    local db = ns.DB()
    if db and type(db.chars) == "table" then
      for _, ch in pairs(db.chars) do
        if type(ch) == "table" then own = own + 1 ownR = ownR + ns.CountRecipes(ch) end
      end
    end
    local gs, gr = 0, 0
    if db and type(db.guild) == "table" then
      for _, set in pairs(db.guild) do
        for _, e in pairs(type(set) == "table" and set or {}) do
          if type(e) == "table" then
            gs = gs + 1
            for _, ids in pairs(type(e.rids) == "table" and e.rids or {}) do gr = gr + CountRaw(ids) end
          end
        end
      end
    end
    add("Gespeichert: eigene Chars " .. own .. " (" .. ownR .. " Rezepte) | aus Gilde " .. gs .. " (" .. gr .. " Rezepte)")
  end)

  section(ns.L.SRC_SECTION, function()
    for _, line in ipairs(ns.SourceLines()) do add(S(line)) end
    add("Katalog: " .. ns.CatalogCount() .. "/" .. tostring(ns.CATALOG_MAX) .. " Rezepte (nur lokal)")
  end)

  section("Anfrage", function()
    if not ns.RequestLines then add("Modul nicht geladen.") return end
    for _, line in ipairs(ns.RequestLines()) do add(S(line)) end
  end)

  section("Einmischung", function()
    local evs = ns.EventList and ns.EventList() or {}
    add("Registrierte Events (" .. #evs .. "): " .. (#evs > 0 and table.concat(evs, ", ") or "-"))
    local hooks = {}
    for d in pairs(ns.foreignHooks or {}) do hooks[#hooks + 1] = d end
    table.sort(hooks)
    add("Hooks auf fremde Frames/Tooltips/Chat: " .. (#hooks > 0 and table.concat(hooks, ", ") or "keine"))
    add("Nur bei offener Bank oder offener Einkaufsliste angemeldet: BAG_UPDATE_DELAYED (Plan.lua; bei Bank nur Bankstand nachzählen, höchstens alle 2 s); nur bei offener Einkaufsliste: GET_ITEM_INFO_RECEIVED; BANKFRAME_OPENED/CLOSED dauerhaft")
    add("Messmodus: " .. ((ns.Measure and ns.Measure.IsOn and ns.Measure.IsOn()) and "AN (nur diese Sitzung)" or "aus"))
    add("Fehler in Event-Handlern (nur im Log, nie im Chat): " .. S(ns.lastError and ns.lastError:find("^Fehler in ") and ns.lastError or "-"))
  end)

  section(ns.L.PLAN_SECTION, function()
    if not ns.PlanLines then add("Modul nicht geladen.") return end
    for _, line in ipairs(ns.PlanLines()) do add(S(line)) end
  end)

  section(ns.L.REAG_SECTION, function()
    if not ns.ReagentLines then add("Messmodul nicht geladen.") return end
    for _, line in ipairs(ns.ReagentLines()) do add(S(line)) end
  end)

  section(ns.L.MEAS_SECTION, function()
    if not ns.MeasureLines then add("Messmodul nicht geladen.") return end
    for _, line in ipairs(ns.MeasureLines()) do add(S(line)) end
  end)

  section(ns.L.MEAS091_SECTION, function()
    if not ns.Measure091Lines then add("Messmodul nicht geladen.") return end
    for _, line in ipairs(ns.Measure091Lines()) do add(S(line)) end
  end)

  section("Gilde-Dashboard", function()
    if not ns.Roster then add("Roster-Modul nicht geladen.") return end
    for _, line in ipairs(ns.Roster.DebugLines()) do add(S(line)) end
  end)

  section("Sync", function()
    if not Sync then add("Sync-Modul nicht geladen.") return end
    for _, line in ipairs(Sync.DebugLines()) do add(S(line)) end
    local st = Sync.state
    add("Letzter Austausch: " .. (st.lastExchange and Sync.FormatAge(st.lastExchange) or "nie")
      .. " | Hello gesendet: " .. tostring(st.helloSent == true))
    local names = {}
    for name, p in pairs(st.peers) do
      if not ns.IsSelfName(name) then names[#names + 1] = name .. "(v" .. S(p.ver) .. ",P" .. S(p.proto) .. ")" end
    end
    table.sort(names)
    local shown = {}
    for i = 1, math.min(#names, 15) do shown[i] = names[i] end
    add("Peers gehört: " .. #names .. (#names > 0 and (" -> " .. table.concat(shown, ", ") .. (#names > 15 and ", ..." or "")) or ""))
  end)

  section("Optionen", function()
    local s = ns.Settings()
    add("Sync: " .. ((Sync and Sync.Enabled()) and "an" or "aus") .. " | Minimap-Button sichtbar: " .. (s.minimap and s.minimap.hide and "nein" or "ja"))
  end)

  section("Speicher / Leistung", function()
    local upd = ns.Resolve("UpdateAddOnMemoryUsage") or ns.Resolve("C_AddOns.UpdateAddOnMemoryUsage")
    if type(upd) == "function" then pcall(upd) end
    local get = ns.Resolve("C_AddOns.GetAddOnMemoryUsage") or ns.Resolve("GetAddOnMemoryUsage")
    if type(get) == "function" then
      local ok, kb = pcall(get, ns.ADDON_NAME)
      add("Addon-Speicher: " .. ((ok and type(kb) == "number") and string.format("%.0f KB", kb) or "nicht lesbar"))
    else
      add("Addon-Speicher: GetAddOnMemoryUsage nicht vorhanden")
    end
    if GetFramerate then
      local ok, fps = pcall(GetFramerate)
      if ok and type(fps) == "number" then add(string.format("FPS: %.0f", fps)) end
    end
    add("Log-Puffer: " .. #ring .. "/" .. MAX_RING .. " Einträge")
  end)

  if ns.prevErrors and #ns.prevErrors > 0 then
    section("Fehler aus früherer Sitzung (gespeichert, max. " .. MAX_PERSIST .. ")", function()
      for _, e in ipairs(ns.prevErrors) do
        local ok, d = pcall(date or tostring, "%d.%m. %H:%M", e.t)
        add("[" .. S(ok and d or "?") .. "] " .. S(e.text) .. (e.n > 1 and (" ... x" .. e.n) or ""))
      end
    end)
  end

  section("Log (letzte " .. REPORT_LINES .. " Einträge)", function()
    local lines = ns.LogLines(REPORT_LINES)
    if #lines == 0 then add("(leer)") end
    for _, l in ipairs(lines) do add(l) end
  end)

  return Clean(table.concat(out, "\n"), true) or ""
end
