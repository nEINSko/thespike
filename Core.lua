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

local errorLineShown = false
function ns.ReportError(text, printFull)
  text = tostring(text)
  ns.lastError = text
  if ns.Log then ns.Log("ERROR", text) end
  if ns.Quiet() then
    if not errorLineShown then
      errorLineShown = true
      ns.Print((ns.L and ns.L.ERROR_ONCE) or "Es gab einen Fehler. /spike log öffnet das Protokoll.")
    end
  elseif printFull then
    ns.Print("|cffff4444" .. text .. "|r")
  end
end
function ns.ErrorNotice(text) ns.ReportError(text, true) end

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

function ns.CharKey()
  local name = UnitName and UnitName("player")
  if not name or name == "" then return nil end
  -- Forever liefert evtl. leeren Realm-Namen: Merker/Platzhalter nutzen (nie ".-Name").
  return (ns.Realm()) .. "-" .. name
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

-- true = registriert, false = Client kennt das Event nicht, nil = nie versucht.
function ns.EventStatus(event)
  local h = handlers[event]
  if not h then return nil end
  return not h.unsupported
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], event, ...)
    if not ok then
      ns.ErrorNotice("Fehler in " .. event .. ": " .. tostring(err))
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
  if ns.ScanProfessions then ns.ScanProfessions() end
end

ns.On("PLAYER_ENTERING_WORLD", function() if ns.loaded then ns.enterAt = ns.Clock() ns.RefreshChar() end end)
ns.On("PLAYER_GUILD_UPDATE", function() if ns.loaded then ns.RefreshChar() end end)
ns.On("PLAYER_LEVEL_UP", function() if ns.loaded then ns.RefreshChar() end end)
ns.On("SKILL_LINES_CHANGED", function() if ns.loaded and ns.ScanProfessions then ns.ScanProfessions() end end)

-- Globale Namespace-Referenz für /run-Debugging im Spiel (nur lesend gedacht).
_G["TheSpikeNS"] = ns
