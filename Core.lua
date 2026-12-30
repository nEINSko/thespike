-- The Spike / Core.lua
-- Namespace, DB, Event-Dispatch, Hilfsfunktionen. Wird als ERSTES geladen.
-- Namen: ns.DISPLAY_NAME (Anzeige), ns.ADDON_NAME (Ordner/TOC), ns.DB_GLOBAL (SavedVariables).
local ADDON_NAME, ns = ...
ns = ns or {}

ns.ADDON_NAME   = ADDON_NAME or "TheSpike"
ns.DISPLAY_NAME = "The Spike"   -- Anzeigename (Chatpräfix)
ns.DB_GLOBAL    = "TheSpikeDB"    -- muss zu ## SavedVariables passen
ns.DB_VERSION   = 1
ns.REALM_FALLBACK = "Forever"     -- Realm-Platzhalter, wenn GetRealmName leer liefert

-- ---------------------------------------------------------------- Helfer
function ns.Print(msg)
  local line = "|cff33ccff" .. ns.DISPLAY_NAME .. "|r: " .. tostring(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage(line)
  else
    print(line)
  end
end

-- ---------------------------------------------------------------- Ruhiger Modus
-- ns.Print = Antwort auf einen Befehl des Nutzers (immer Chat).
-- ns.Notice = Routinemeldung: im Ruhigen Modus (Standard) nur ins Debug-Log, sonst auch in den Chat.
-- ns.ReportError = Fehler: immer ins Log; im Ruhigen Modus höchstens EINE Chatzeile pro Sitzung.
function ns.Quiet()
  local db = ns.DB and ns.DB()
  if type(db) ~= "table" or db.quiet == nil then return true end
  return db.quiet ~= false
end

function ns.SetQuiet(on)
  local db = ns.DB()
  if db then db.quiet = on and true or false end
  if ns.Log then ns.Log("INFO", "Ruhiger Modus " .. (on and "an" or "aus")) end
  if ns.RefreshWindow then pcall(ns.RefreshWindow) end
end

function ns.Notice(text, level)
  if ns.Log then ns.Log(level or "INFO", text) end
  if not ns.Quiet() then ns.Print(text) end
end

-- Fehlerstelle (erste 2 Zeilen debugstack, höchstens 160 Zeichen) nur fürs Log, nie in den Chat.
function ns.TraceHandler(e)
  local where
  local ds = rawget(_G, "debugstack")
  if type(ds) == "function" then
    local ok, s = pcall(ds, 3, 2, 0)
    if ok and type(s) == "string" then
      s = s:gsub("Interface\\AddOns\\TheSpike\\", ""):gsub("%s*\n%s*", " | "):gsub("[%s|]+$", "")
      where = s:sub(1, 160)
    end
  end
  return { msg = e, where = where }
end

-- pcall mit Fehlerstelle: ok, Fehlertext, Stelle. Bis zu 4 Argumente (Skript-Handler brauchen nicht mehr).
function ns.Try(fn, a1, a2, a3, a4)
  local ok, r = xpcall(function() return fn(a1, a2, a3, a4) end, ns.TraceHandler)
  if ok then return true end
  if type(r) ~= "table" then r = { msg = r } end
  return false, r.msg, r.where
end

local errorLineShown = false
function ns.ReportError(text, printFull, where)
  text = tostring(text)
  ns.lastError = text
  if ns.Log then ns.Log("ERROR", (where and where ~= "") and (text .. " @ " .. where) or text) end
  if ns.Quiet() then
    if not errorLineShown then
      errorLineShown = true
      ns.Print((ns.L and ns.L.ERROR_ONCE) or "Es gab einen Fehler. /spike log öffnet das Protokoll.")
    end
  elseif printFull then
    ns.Print("|cffff4444" .. text .. "|r")
  end
end
function ns.ErrorNotice(text, where) ns.ReportError(text, true, where) end

-- Löst "A.B.C" sicher in _G auf; gibt Wert oder nil zurück.
function ns.Resolve(path)
  local cur = _G
  for key in string.gmatch(path, "[^%.]+") do
    if type(cur) ~= "table" then return nil end
    cur = cur[key]
    if cur == nil then return nil end
  end
  return cur
end

-- Funktion per Pfad sicher aufrufen: ok, ... = ns.Call("C_X.Y", args...)
function ns.Call(path, ...)
  local fn = ns.Resolve(path)
  if type(fn) ~= "function" then return false, "API fehlt: " .. path end
  return pcall(fn, ...)
end

function ns.GetVersion()
  local getter = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  if getter then
    local ok, v = pcall(getter, ns.ADDON_NAME, "Version")
    if ok and v then return v end
  end
  return "?"
end

-- Realm: echter Name, sonst zuletzt bekannter (Session oder DB), sonst Platzhalter.
-- Zweiter Rückgabewert: true, wenn der Name aktuell vom Client kam.
function ns.Realm()
  local realm
  if GetRealmName then
    local ok, r = pcall(GetRealmName)
    if ok and type(r) == "string" then realm = r:gsub("%s+", "") end
  end
  if realm and realm ~= "" then
    ns.lastRealm = realm
    local db = ns.DB()
    if db then db.lastRealm = realm end
    return realm, true
  end
  local db = ns.DB()
  return ns.lastRealm or (db and db.lastRealm) or ns.REALM_FALLBACK, false
end

-- ---------------------------------------------------------------- Voller Charname (v0.5.3)
-- Forever liefert UnitName("player") nur als Vorname ("Klausi"); im Addon-Kanal heißen Chars aber
-- "Klausi Combat". Der Schlüssel nutzt deshalb den vollen Namen (ein Leerzeichen bleibt erhalten).
local UNI_SP = { "\194\160", "\226\128[\128-\138]", "\226\128[\168\169\175]", "\226\129\159", "\227\128\128" }

local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end

-- Normalisiert einen Charnamen: ohne "-Realm", Steuerzeichen/"|" weg, Leerzeichen zu EINEM verdichtet.
function ns.NormFull(n)
  if type(n) ~= "string" or IsSecret(n) then return nil end
  local s = n
  for _, p in ipairs(UNI_SP) do s = s:gsub(p, " ") end
  s = s:gsub("[%c|]", "")
  s = s:match("^([^%-]*)") or s
  s = s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if s == "" or #s > 40 then return nil end
  return s
end

local function FirstToken(s) return (s:match("^(%S+)")) end
ns.FirstToken = FirstToken

local own = { first = nil, full = nil, known = false, verified = false, src = nil, tried = nil }
ns.ownName = own
local rosterAsked = -1000

-- Sucht im Gildenroster den eigenen Eintrag: erster Namensteil = UnitName UND Level/Klasse/Online passen.
-- Rückgabe: voller Name | nil, Grund ("leer", "keiner", "mehrdeutig")
local function RosterLookup(first, level, classToken)
  local num = ns.Resolve("GetNumGuildMembers") or ns.Resolve("C_GuildInfo.GetNumGuildMembers")
  local info = ns.Resolve("GetGuildRosterInfo") or ns.Resolve("C_GuildInfo.GetGuildRosterInfo")
  if type(num) ~= "function" or type(info) ~= "function" then return nil, "keine Roster-API" end
  local clock = ns.Clock()
  if clock - rosterAsked >= 60 then
    rosterAsked = clock
    local rq = ns.Resolve("C_GuildInfo.GuildRoster") or ns.Resolve("GuildRoster")
    if type(rq) == "function" then pcall(rq) end
  end
  local ok, n = pcall(num)
  if not ok or type(n) ~= "number" or n <= 0 then return nil, "Roster leer" end
  local found, count, lowFirst = {}, 0, first:lower()
  for i = 1, math.min(n, 2000) do
    local ok2, full, _, _, lvl, _, _, _, _, online, _, cls = pcall(info, i)
    if ok2 then
      local nm = ns.NormFull(full)
      if nm and FirstToken(nm):lower() == lowFirst then
        local good = true
        if online ~= nil and not online then good = false end
        if type(lvl) == "number" and level and lvl ~= level then good = false end
        if type(cls) == "string" and classToken and cls ~= classToken then good = false end
        if good and not found[nm] then found[nm] = true count = count + 1 end
      end
    end
  end
  if count == 1 then return next(found) end
  return nil, count == 0 and "keiner passt" or "mehrdeutig"
end

local function CacheKey(first, classToken) return first:lower() .. "|" .. tostring(classToken) end

local function LogOnce(level, key, text)
  own.logged = own.logged or {}
  if own.logged[key] then return end
  own.logged[key] = true
  if ns.Log then ns.Log(level, text) end
end

-- Voller Name des eigenen Chars. Rückgabe: name, known (false = nur Vorname als Fallback).
-- force = Drosselung (5 s) umgehen (z. B. bei GUILD_ROSTER_UPDATE).
function ns.OwnName(force)
  local first = ns.NormFull(UnitName and UnitName("player"))
  if not first then return nil, false end
  if own.first ~= first then
    own.first, own.full, own.known, own.verified, own.src, own.tried = first, nil, false, false, nil, nil
  end
  if own.verified then return own.full, true end
  local clock = ns.Clock()
  if own.tried and not force and clock - own.tried < 5 then return own.full or first, own.known end
  own.tried = clock

  local _, classToken = nil, nil
  if UnitClass then local ok, _, t = pcall(UnitClass, "player") if ok then classToken = t end end
  local level = UnitLevel and UnitLevel("player") or nil

  local function accept(full, src, verified)
    local changed = own.full ~= full
    own.full, own.known, own.verified, own.src = full, true, verified, src
    if changed and ns.Log then ns.Log("INFO", "Voller Charname: '" .. full .. "' (Quelle: " .. src .. (verified and "" or ", vorläufig") .. ")") end
    return full, true
  end

  -- 1) UnitName selbst mit Leerzeichen, 2) UnitFullName/GetUnitName mit passendem Vornamen
  if first:find(" ", 1, true) then return accept(first, "UnitName", true) end
  local cands = {}
  if type(UnitFullName) == "function" then
    local ok, n = pcall(UnitFullName, "player")
    if ok then cands[#cands + 1] = { n, "UnitFullName" } end
  end
  if type(GetUnitName) == "function" then
    local ok, n = pcall(GetUnitName, "player", true)
    if ok then cands[#cands + 1] = { n, "GetUnitName" } end
  end
  for _, cnd in ipairs(cands) do
    local nm = ns.NormFull(cnd[1])
    if nm and nm:find(" ", 1, true) and FirstToken(nm):lower() == first:lower() then return accept(nm, cnd[2], true) end
  end
  -- 3) Gildenroster
  local nm, why = RosterLookup(first, level, classToken)
  if nm then
    local db = ns.DB()
    if db then
      db.ownNames = type(db.ownNames) == "table" and db.ownNames or {}
      db.ownNames[CacheKey(first, classToken)] = nm
    end
    return accept(nm, "Gildenroster", true)
  end
  -- 4) zuletzt bekannter Name (vorläufig, bis der Roster ihn bestätigt)
  local db = ns.DB()
  local cached = db and type(db.ownNames) == "table" and db.ownNames[CacheKey(first, classToken)]
  if type(cached) == "string" and cached ~= "" then return accept(cached, "gemerkt", false) end
  -- 5) Fallback Vorname
  own.full, own.known, own.src = first, false, "Vorname (Fallback)"
  LogOnce("WARN", "unknown", "voller Charname unbekannt (" .. tostring(why) .. "), nutze Vorname '" .. first
    .. "'. Gleiche Vornamen mit verschiedenem Nachnamen würden sich überschreiben.")
  return first, false
end

function ns.CharKey()
  local name = ns.OwnName()
  if not name then return nil end
  -- Forever liefert evtl. leeren Realm-Namen: Merker/Platzhalter nutzen (nie ".-Name").
  return (ns.Realm()) .. "-" .. name
end

-- Anzeigename ohne Realm-Präfix ("Forever-Klausi Combat" -> "Klausi Combat")
function ns.DisplayName(key)
  local name = ns.SplitKey and ns.SplitKey(key) or tostring(key)
  return name
end

local DAY7 = 7 * 86400
-- Alte Vornamen-Schlüssel ("Forever-Klausi") auf den vollen Namen umstellen, nur wenn eindeutig.
-- Sonst markieren (legacy) und nach 7 Tagen ohne Update verwerfen (CleanLegacyChars).
function ns.MigrateOwnKey(db, key)
  ns.migratedKey = key
  local name = ns.SplitKey(key)
  local first = FirstToken(name)
  if not first or first == name then return end
  local classToken
  if UnitClass then local ok, _, t = pcall(UnitClass, "player") if ok then classToken = t end end
  local legacy, others = {}, false
  for k, c in pairs(db.chars) do
    if k ~= key and type(c) == "table" then
      local n = ns.SplitKey(k)
      if n == first then legacy[#legacy + 1] = k
      elseif FirstToken(n) == first then others = true end
    end
  end
  table.sort(legacy)
  for _, k in ipairs(legacy) do
    local c = db.chars[k]
    if not c.legacy then
      if db.chars[key] == nil and not others and #legacy == 1 and (c.class == nil or c.class == classToken) then
        db.chars[key] = c
        db.chars[k] = nil
        if type(db.syncMeta) == "table" and db.syncMeta[k] ~= nil and db.syncMeta[key] == nil then
          db.syncMeta[key] = db.syncMeta[k]
        end
        if type(db.syncMeta) == "table" then db.syncMeta[k] = nil end
        if type(db.bank) == "table" then -- 0.13.1: Bankstand des alten Vornamen-Schlüssels mitnehmen
          if db.bank[k] ~= nil and db.bank[key] == nil then db.bank[key] = db.bank[k] end
          db.bank[k] = nil
        end
        if ns.Log then ns.Log("INFO", "Migration: '" .. k .. "' -> '" .. key .. "'") end
      else
        c.legacy, c.legacySince = true, c.legacySince or time()
        if ns.Log then ns.Log("WARN", "Alter Schlüssel '" .. k .. "' nicht eindeutig zuordenbar (neben '" .. key
          .. "'): markiert, wird nach 7 Tagen ohne Update verworfen") end
      end
    end
  end
end

function ns.CleanLegacyChars()
  local db = ns.DB()
  if not (db and type(db.chars) == "table") then return 0 end
  local now, gone = time(), {}
  for k, c in pairs(db.chars) do
    if type(c) == "table" and c.legacy and now - math.max(tonumber(c.updated) or 0, tonumber(c.legacySince) or 0) > DAY7 then
      gone[#gone + 1] = k
    end
  end
  for _, k in ipairs(gone) do
    db.chars[k] = nil
    if type(db.syncMeta) == "table" then db.syncMeta[k] = nil end
    if ns.Log then ns.Log("WARN", "Alter Schlüssel '" .. k .. "' seit 7 Tagen ohne Update verworfen") end
  end
  return #gone
end

-- Wird der echte Realm erst später bekannt, den Platzhalter-Eintrag in den echten überführen
-- (kein Duplikat; bei Doppelung gewinnt der neuere Stand).
local function MergeFallback(db, key)
  local name = ns.SplitKey and ns.SplitKey(key) or key:match("([^%-]+)$")
  local old = ns.REALM_FALLBACK .. "-" .. tostring(name)
  if old == key or not db.chars[old] then return end
  local a, b = db.chars[key], db.chars[old]
  if not a or (type(b) == "table" and (b.updated or 0) > (a.updated or 0)) then db.chars[key] = b end
  db.chars[old] = nil
end

function ns.DB()
  return _G[ns.DB_GLOBAL]
end

-- Aktueller Char-Eintrag (legt ihn bei Bedarf an).
function ns.GetChar(create)
  local db, key = ns.DB(), ns.CharKey()
  if not db or not key then return nil end
  local _, known = ns.Realm()
  if known then MergeFallback(db, key) end
  if ns.migratedKey ~= key then ns.MigrateOwnKey(db, key) end
  local c = db.chars[key]
  if not c and create then
    c = { professions = {}, recipes = {} }
    db.chars[key] = c
  end
  return c, key
end

-- ---------------------------------------------------------------- Events
ns.modules = {}
local handlers = {}
local frame = CreateFrame("Frame")
ns.frame = frame

-- Registriert Handler; unbekannte Events (anderer Client) werden abgefangen.
function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    local ok = pcall(frame.RegisterEvent, frame, event)
    if not ok then
      handlers[event].unsupported = true
      ns.unsupportedEvents = ns.unsupportedEvents or {}
      ns.unsupportedEvents[#ns.unsupportedEvents + 1] = event
    end
  end
  table.insert(handlers[event], fn)
end

-- Entfernt einen Handler wieder (v0.8.8, Messmodus). Ist er der letzte, wird das Event abgemeldet.
function ns.Off(event, fn)
  local list = handlers[event]
  if not list then return false end
  for i = #list, 1, -1 do
    if list[i] == fn then table.remove(list, i) end
  end
  if #list == 0 then
    if not list.unsupported then pcall(frame.UnregisterEvent, frame, event) end
    handlers[event] = nil
  end
  return true
end

-- true = registriert, false = Client kennt das Event nicht, nil = nie versucht.
function ns.EventStatus(event)
  local h = handlers[event]
  if not h then return nil end
  return not h.unsupported
end

-- Sortierte Liste der tatsächlich beim Client registrierten Events (Debug-Abschnitt "Einmischung").
function ns.EventList()
  local out = {}
  for ev, h in pairs(handlers) do
    if not h.unsupported then out[#out + 1] = ev end
  end
  table.sort(out)
  return out
end

-- Eingriffe in fremde Abläufe (Hooks/Post-Calls). Standard: keine. Nur der Messmodus trägt hier etwas ein.
ns.foreignHooks = {}
function ns.NoteHook(desc, active)
  ns.foreignHooks[desc] = active and true or nil
end

-- v0.8.8: kein Fehler verlässt den Event-Handler. Fehler gehen nur ins eigene Log, je Event höchstens
-- alle 30 s eine Zeile (dazwischen nur gezählt); nie in den Chat, nie in fremde Fehleranzeigen.
local ERR_GAP = 30
local errState = {}
local function HandlerFailed(event, err)
  pcall(function()
    local st = errState[event]
    if not st then st = { at = -1000, skipped = 0 } errState[event] = st end
    ns.lastError = "Fehler in " .. event .. ": " .. tostring(err)
    local now = ns.Clock()
    if now - st.at < ERR_GAP then st.skipped = st.skipped + 1 return end
    local extra = st.skipped > 0 and (" (+" .. st.skipped .. " weitere unterdrückt)") or ""
    st.at, st.skipped = now, 0
    if ns.Log then ns.Log("ERROR", ns.lastError .. extra) end
  end)
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do
    local fn = list[i]
    if fn then
      local ok, err = pcall(fn, event, ...)
      if not ok then HandlerFailed(event, err) end
    end
  end
end)

-- ---------------------------------------------------------------- DB-Init
local function InitDB()
  local db = _G[ns.DB_GLOBAL]
  local fresh = type(db) ~= "table" -- frische Installation (keine gespeicherten Daten)
  if fresh then
    db = {}
    _G[ns.DB_GLOBAL] = db
  end
  db.version = db.version or ns.DB_VERSION
  db.chars = db.chars or {}
  if db.quiet == nil then db.quiet = true end -- Ruhiger Modus: Standard an
  if type(db.guild) ~= "table" then db.guild = {} end -- Gildensync (v0.4): fremde Daten getrennt von db.chars
  -- v0.15.0: Anfragen über das Addon (Liste, Sperrliste); fehlende oder kaputte Felder werden neu angelegt
  if type(db.requests) ~= "table" then db.requests = {} end
  if type(db.requests.list) ~= "table" then db.requests.list = {} end
  if type(db.requests.blocked) ~= "table" then db.requests.blocked = {} end
  -- Migration: Keys mit leerem Realm ("-Name") auf Platzhalter-Realm umstellen.
  local fix = {}
  for key in pairs(db.chars) do
    if type(key) == "string" and key:sub(1, 1) == "-" then fix[#fix + 1] = key end
  end
  for _, key in ipairs(fix) do
    local newKey = ns.REALM_FALLBACK .. key
    if db.chars[newKey] == nil then db.chars[newKey] = db.chars[key] end
    db.chars[key] = nil
  end
  return fresh
end

ns.On("ADDON_LOADED", function(_, name)
  if name ~= ns.ADDON_NAME then return end
  local fresh = InitDB()
  ns.loaded = true
  if ns.Patchnotes then ns.Patchnotes.Check(fresh) end
  ns.Notice("v" .. ns.GetVersion() .. " geladen. /spike für Hilfe.")
end)

-- ---------------------------------------------------------------- Char-Basisdaten + Berufe
local function Trim(v) if v == "" then return nil end return v end

-- Laufzeit-Uhr (Sekunden), Fallback auf Systemzeit
function ns.Clock()
  if type(GetTime) == "function" then
    local ok, t = pcall(GetTime)
    if ok and type(t) == "number" then return t end
  end
  return time and time() or 0
end

function ns.RefreshChar()
  local c = ns.GetChar(true)
  if not c then return end
  local _, classToken = UnitClass("player")
  local _, raceToken = UnitRace("player")
  c.class = classToken
  c.race = raceToken
  c.level = UnitLevel("player")
  if IsInGuild and IsInGuild() then
    local g = GetGuildInfo and GetGuildInfo("player")
    if Trim(g or "") then c.guild = g end -- beim Login oft noch nil: alten Wert behalten
  elseif IsInGuild then
    c.guild = nil
  end
  c.updated = time()
  ns.CleanLegacyChars()
  if ns.ScanProfessions then ns.ScanProfessions() end
end

-- Roster geladen: voller Name jetzt ermittelbar? Dann Schlüssel umstellen (Migration läuft in GetChar).
ns.On("GUILD_ROSTER_UPDATE", function()
  if not ns.loaded or own.verified then return end
  local before = own.full
  ns.OwnName(true)
  if own.full ~= before and own.known then ns.RefreshChar() end
end)

ns.On("PLAYER_ENTERING_WORLD", function() if ns.loaded then ns.enterAt = ns.Clock() ns.RefreshChar() end end)
ns.On("PLAYER_GUILD_UPDATE", function() if ns.loaded then ns.RefreshChar() end end)
ns.On("PLAYER_LEVEL_UP", function() if ns.loaded then ns.RefreshChar() end end)
ns.On("SKILL_LINES_CHANGED", function() if ns.loaded and ns.ScanProfessions then ns.ScanProfessions() end end)

-- Globale Namespace-Referenz für /run-Debugging im Spiel (nur lesend gedacht).
_G["TheSpikeNS"] = ns
