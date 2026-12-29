-- The Spike / Roster.lua
-- Gilden-Roster für den Tab "Gilde" (v0.9.0). Nur Lesen und Anfordern; alles per pcall und nil-sicher,
-- geheime Werte (Lockdown) werden nie verarbeitet. GuildRoster() höchstens alle 10 s.
local _, ns = ...
ns = ns or {}

local R = {}
ns.Roster = R

local MAX_MEMBERS = 2000
local state = { req = -1000, updated = nil, cache = nil, cacheAt = -1000 }

local function secret(v)
  return ns.Comm and ns.Comm.Secret and ns.Comm.Secret(v) or false
end

local function fn(...)
  for i = 1, select("#", ...) do
    local f = ns.Resolve((select(i, ...)))
    if type(f) == "function" then return f end
  end
end

local function apis()
  return fn("GetNumGuildMembers", "C_GuildInfo.GetNumGuildMembers"),
    fn("GetGuildRosterInfo", "C_GuildInfo.GetGuildRosterInfo"),
    fn("GetGuildRosterLastOnline", "C_GuildInfo.GetGuildRosterLastOnline")
end

local function str(v)
  if type(v) == "string" and v ~= "" and not secret(v) then return v end
  return nil
end

local function num(v)
  if type(v) == "number" and not secret(v) then return v end
  return nil
end

function R.Available()
  local n, i = apis()
  return n ~= nil and i ~= nil
end

-- Fordert die Liste an, höchstens alle 10 s. true, wenn tatsächlich angefragt wurde.
function R.Request()
  local clock = ns.Clock()
  if clock - state.req < 10 then return false end
  state.req = clock
  local rq = fn("C_GuildInfo.GuildRoster", "GuildRoster")
  if rq then pcall(rq) return true end
  return false
end

function R.Invalidate() state.cache = nil end

-- Das Spiel hat neue Roster-Daten gemeldet.
function R.Touch()
  state.updated = time and time() or nil
  state.cache = nil
end

function R.Updated() return state.updated end

-- Ergebnis: { api, lastApi, list = { {name, rank, level, class, classLoc, zone, online, lastSecs} }, count, online, classes, tokens }
function R.Read()
  local clock = ns.Clock()
  if state.cache and clock - state.cacheAt < 3 then return state.cache end
  local numFn, infoFn, lastFn = apis()
  local res = { api = false, lastApi = lastFn ~= nil, list = {}, count = 0, online = 0, classes = 0, tokens = 0 }
  state.cache, state.cacheAt = res, clock
  if not (numFn and infoFn) then return res end
  local ok, n = pcall(numFn)
  if not ok or type(n) ~= "number" or secret(n) then return res end
  res.api = true
  if not state.updated then state.updated = time and time() or nil end
  local seen = {}
  for i = 1, math.min(n, MAX_MEMBERS) do
    local ok2, full, rank, _, level, classLoc, zone, _, _, online, _, token = pcall(infoFn, i)
    full = ok2 and str(full) or nil
    if full then
      local name = full:match("^([^%-]+)") or full -- Realm-Suffix tolerant abschneiden
      name = name:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
      local isOn = (online == true or online == 1)
      local m = { name = name, rank = str(rank), level = num(level), class = str(token), classLoc = str(classLoc),
        zone = str(zone), online = isOn }
      if not isOn and lastFn then
        local ok3, y, mo, d, h = pcall(lastFn, i)
        if ok3 and num(y) and num(mo) and num(d) and num(h) then
          m.lastSecs = ((y * 365) + (mo * 30) + d) * 86400 + h * 3600 -- Sekunden seit dem letzten Online (grob)
        end
      end
      res.list[#res.list + 1] = m
      res.count = res.count + 1
      if isOn then res.online = res.online + 1 end
      if m.class then
        res.tokens = res.tokens + 1
        if not seen[m.class] then seen[m.class] = true res.classes = res.classes + 1 end
      end
    end
  end
  return res
end

-- Text für Offline-Mitglieder; secs = Sekunden seit dem letzten Online (Roster liefert nur Stunden-Genauigkeit).
function R.LastText(secs)
  local L = ns.L
  if type(secs) ~= "number" then return L.G_OFFLINE end
  if secs < 3600 then return string.format(L.G_LAST, L.G_LAST_H0) end
  local now = time and time() or 0
  return string.format(L.G_LAST, ns.RelTime(now - secs, now))
end

function R.DebugLines()
  local lines = {}
  local numFn, infoFn, lastFn = apis()
  local res = R.Read()
  lines[#lines + 1] = "APIs: Anzahl " .. (numFn and "ja" or "NEIN") .. " | Info " .. (infoFn and "ja" or "NEIN")
    .. " | LastOnline " .. (lastFn and "ja" or "nein") .. " | GuildRoster " .. ((fn("C_GuildInfo.GuildRoster", "GuildRoster")) and "ja" or "nein")
  lines[#lines + 1] = "Roster: " .. res.count .. " Mitglieder, " .. res.online .. " online, " .. res.classes .. " Klassen"
    .. " | Stand " .. (state.updated and ns.RelTime(state.updated) or "nie")
  local sample = res.list[1]
  lines[#lines + 1] = "class-Token vorhanden: " .. (res.tokens > 0 and "ja" or "nein") .. " (" .. res.tokens .. "/" .. res.count .. ")"
    .. (sample and (" | Beispiel: Token " .. tostring(sample.class or "-") .. ", Level " .. tostring(sample.level or "-")) or "")
  local atlas = ns.UI and ns.UI.ClassIcon and ns.UI.ClassIcon(sample and sample.class or "MAGE")
  lines[#lines + 1] = "classicon-Atlas: " .. (atlas and "ja" or "nein") .. " | LastOnline-Werte: " .. (res.lastApi and "ja" or "nein")
  return lines
end

-- Offenes Fenster auf dem Gilde-Tab nachziehen (höchstens alle 2 s, ohne neue Anfrage -> keine Schleife).
local pending = false
local function RefreshOpen()
  pending = false
  local ok = pcall(function()
    local w = ns.GetWindow and (ns.Blizz and ns.Blizz.Peek() or false) or false
    local win = w or (ns.Modern and ns.Modern.Peek()) or (ns.Flat and ns.Flat.Peek())
    if win and win:IsShown() and win.activeKey == "chars" and not win.settingsOn then
      R.fromEvent = true
      ns.RefreshWindow()
    end
  end)
  R.fromEvent = false
  return ok
end
ns.On("GUILD_ROSTER_UPDATE", function()
  R.Touch()
  if pending then return end
  pending = true
  if C_Timer and C_Timer.After then
    if not pcall(C_Timer.After, 2, RefreshOpen) then RefreshOpen() end
  else
    RefreshOpen()
  end
end)
