-- The Spike / Measure.lua
-- v0.8.8: Tooltip-Post-Call und Chat-Messung laufen NUR im Messmodus (/spike messen an, pro Sitzung).
-- v0.8.2: NUR MESSUNG (Vorarbeit Wer-ist-wo, Port-Anfrage, Börse, Tooltip). Keine UI, keine Chatzeilen,
-- nichts wird gesendet. Erscheint im Debug-Log (Abschnitt "Messung 0.8.2") und in /spike debug.
-- Gespeichert werden NUR Zähler und Zeitstempel in db.measure.m082 (kein Chattext, keine Spielernamen).
-- Jede API läuft in pcall; geheime Werte (issecretvalue) werden nie angefasst (kein Vergleich, kein find, kein tostring).
local _, ns = ...
ns = ns or {}

local MEASURE_VERSION = 1
local MAX_ROSTER, MAX_BOOK, MAX_HITS, ROSTER_GAP, BIG = 600, 1500, 30, 20, 1000000000
local session = { tipTried = false, tipState = nil, roster = 0, lastRoster = nil, announced = {} }

local ROSTER_FIELDS = {
  { "zone", 6 }, { "status", 10 }, { "publicNote", 7 }, { "rankName", 2 }, { "class", 11 }, { "guid", 17 },
}
local CHAT_EVENTS = { "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD" }
local PATTERNS = { "portal", "teleport", "beschwörung", "summon", "ritual", "seelenstein", "soulstone",
  "schloss", "pick lock", "conjure", "herbeizaubern", "essen", "wasser" }

-- ---------------------------------------------------------------- Helfer
local function IsSecret(v)
  local f = rawget(_G, "issecretvalue")
  if type(f) ~= "function" then return false end
  local ok, res = pcall(f, v)
  return ok and res and true or false
end

local function Have(path)
  local ok, v = pcall(ns.Resolve, path)
  return ok and v ~= nil
end

local function YN(b) return b and "ja" or "nein" end

local function Now() return time and time() or 0 end

local function Bump(t, k)
  local v = tonumber(t[k]) or 0
  if v < BIG then t[k] = v + 1 else t[k] = v end
end

local function Stamp(t)
  if type(t) ~= "number" or not date then return "nie" end
  local ok, s = pcall(date, "%d.%m. %H:%M:%S", t)
  return ok and type(s) == "string" and s or "?"
end

-- Art eines Werts, ohne ihn anzufassen: secret | nil | empty | str | num | bool | other
local function Kind(v)
  if IsSecret(v) then return "secret" end
  if v == nil then return "nil" end
  local t = type(v)
  if t == "string" then return v == "" and "empty" or "str" end
  if t == "number" then return "num" end
  if t == "boolean" then return "bool" end
  return "other"
end

-- Zählertabellen in der DB (klein, nur Zahlen)
local function M()
  local db = ns.DB and ns.DB()
  if type(db) ~= "table" then return nil end
  if type(db.measure) ~= "table" then db.measure = {} end
  local m = db.measure.m082
  if type(m) ~= "table" or m.v ~= MEASURE_VERSION then
    m = { v = MEASURE_VERSION }
    db.measure.m082 = m
  end
  for _, k in ipairs({ "chat", "tip", "roster", "lock" }) do
    if type(m[k]) ~= "table" then m[k] = {} end
  end
  return m
end

local function Announce(key, text)
  if session.announced[key] then return end
  session.announced[key] = true
  if ns.Log then ns.Log("INFO", text) end
end

-- ---------------------------------------------------------------- 1) Gildenliste
local function Grab(...) return { n = select("#", ...), ... } end

local function RosterPass()
  local m = M()
  if not m then return end
  local r = m.roster
  Bump(r, "events")
  r.lastEvent = Now()
  local nowc = ns.Clock and ns.Clock() or 0
  if session.lastRoster and nowc - session.lastRoster < ROSTER_GAP then return end
  session.lastRoster = nowc
  session.roster = session.roster + 1

  local numFn = ns.Resolve("GetNumGuildMembers") or ns.Resolve("C_GuildInfo.GetNumGuildMembers")
  local infoFn = ns.Resolve("GetGuildRosterInfo") or ns.Resolve("C_GuildInfo.GetGuildRosterInfo")
  if type(numFn) ~= "function" or type(infoFn) ~= "function" then r.api = "fehlt" return end
  local okN, total, onlineN = pcall(numFn)
  if not okN then r.api = "fehler" Bump(r, "err") return end
  total = (not IsSecret(total) and type(total) == "number") and total or 0
  onlineN = (not IsSecret(onlineN) and type(onlineN) == "number") and onlineN or nil

  local snap = { entries = 0, online = 0, err = 0, total = total, apiOnline = onlineN, f = {}, at = Now() }
  for _, f in ipairs(ROSTER_FIELDS) do snap.f[f[1]] = { str = 0, num = 0, empty = 0, ["nil"] = 0, secret = 0, other = 0 } end
  local samples, seenZone = {}, {}
  for i = 1, math.min(total, MAX_ROSTER) do
    local ok, v = pcall(function() return Grab(infoFn(i)) end)
    if not ok or type(v) ~= "table" then
      snap.err = snap.err + 1
    else
      snap.entries = snap.entries + 1
      if not IsSecret(v[9]) and v[9] == true then snap.online = snap.online + 1 end
      for _, f in ipairs(ROSTER_FIELDS) do
        local k = Kind(v[f[2]])
        if k == "bool" then k = "other" end
        snap.f[f[1]][k] = (snap.f[f[1]][k] or 0) + 1
      end
      -- Beispielzeilen: Zone und Klasse, nie der Name
      if #samples < 2 and Kind(v[6]) == "str" and Kind(v[9]) == "bool" and v[9] == true and not seenZone[v[6]] then
        seenZone[v[6]] = true
        local cls = Kind(v[11]) == "str" and v[11]:sub(1, 20) or "?"
        local sk = Kind(v[10])
        local st = sk == "num" and tostring(v[10]) or (sk == "str" and v[10]:sub(1, 12) or sk)
        samples[#samples + 1] = "<Name> | Zone " .. v[6]:sub(1, 40) .. " | Klasse " .. cls .. " | Status " .. st
      end
    end
  end
  snap.samples = samples
  r.snap = snap
  r.api = "ok"
  Announce("roster", "Messung 0.8.2: Gildenliste gelesen (" .. snap.entries .. " Einträge)")
end

local function RosterLines()
  local out = {}
  local m = M()
  local r = m and m.roster or {}
  local reqApi = Have("C_GuildInfo.GuildRoster") or Have("GuildRoster")
  local evs = ns.EventStatus and ns.EventStatus("GUILD_ROSTER_UPDATE")
  local snap = r.snap
  local state
  if r.api == "fehler" or (snap and snap.err > 0 and snap.entries == 0) then state = "Fehler"
  elseif r.api == "fehlt" then state = "nein"
  elseif snap and snap.entries > 0 then state = "ja"
  elseif evs == false then state = "nein"
  else state = "noch keine Daten" end
  out[#out + 1] = "Gildenliste: " .. state .. " | GuildRoster-Anfrage vorhanden: " .. YN(reqApi) .. " | Event GUILD_ROSTER_UPDATE: "
    .. (evs == true and "ok" or (evs == false and "NEIN" or "?")) .. ", gekommen " .. (tonumber(r.events) or 0)
    .. (r.lastEvent and (", zuletzt " .. Stamp(r.lastEvent)) or "")
  if snap then
    out[#out + 1] = "  Einträge gelesen " .. snap.entries .. " von " .. tostring(snap.total) .. ", online " .. snap.online
      .. (snap.apiOnline and (" (GetNumGuildMembers meldet " .. snap.apiOnline .. ")") or "") .. ", Lesefehler " .. snap.err
    for _, f in ipairs(ROSTER_FIELDS) do
      local c = snap.f[f[1]] or {}
      out[#out + 1] = string.format("  %s: Text %d, Zahl %d, leer %d, nil %d, secret %d, anderer Typ %d", f[1],
        tonumber(c.str) or 0, tonumber(c.num) or 0, tonumber(c.empty) or 0, tonumber(c["nil"]) or 0, tonumber(c.secret) or 0, tonumber(c.other) or 0)
    end
    for _, s in ipairs(type(snap.samples) == "table" and snap.samples or {}) do out[#out + 1] = "  Beispiel: " .. tostring(s) end
    if #(snap.samples or {}) == 0 then out[#out + 1] = "  Beispiel: keine Online-Einträge mit lesbarer Zone" end
  end
  return out
end

-- ---------------------------------------------------------------- 2) Zauberbuch
local function Matches(name)
  if Kind(name) ~= "str" then return false end
  local ok, l = pcall(string.lower, name)
  if not ok or type(l) ~= "string" then return false end
  for _, p in ipairs(PATTERNS) do
    if l:find(p, 1, true) then return true end
  end
  return false
end

local function Known(id)
  local f = ns.Resolve("C_SpellBook.IsSpellKnown") or ns.Resolve("IsSpellKnown")
  if type(f) ~= "function" then return "?" end
  local ok, v = pcall(f, id)
  if not ok then return "Fehler" end
  if IsSecret(v) then return "secret" end
  return v == true and "ja" or "nein"
end

-- ok, entries { {name, id}, ... }, scanned, how
local function BookEntries()
  local out, seen, scanned = {}, {}, 0
  local function add(name, id)
    scanned = scanned + 1
    if Kind(id) ~= "num" then return end
    if Kind(name) ~= "str" then
      local gi = ns.Resolve("C_Spell.GetSpellInfo")
      if type(gi) == "function" then
        local ok, info = pcall(gi, id)
        if ok and type(info) == "table" and not IsSecret(info) then name = info.name end
      end
      if Kind(name) ~= "str" then
        local gi2 = ns.Resolve("GetSpellInfo")
        if type(gi2) == "function" then local ok, n = pcall(gi2, id) if ok then name = n end end
      end
    end
    if Matches(name) and not seen[id] and #out < MAX_HITS then
      seen[id] = true
      out[#out + 1] = { name = name, id = id }
    end
  end

  local nLines = ns.Resolve("C_SpellBook.GetNumSpellBookSkillLines")
  local lineInfo = ns.Resolve("C_SpellBook.GetSpellBookSkillLineInfo")
  local itemInfo = ns.Resolve("C_SpellBook.GetSpellBookItemInfo")
  if type(nLines) == "function" and type(lineInfo) == "function" and type(itemInfo) == "function" then
    local ok, n = pcall(nLines)
    if not ok then return false, "Fehler: GetNumSpellBookSkillLines" end
    if Kind(n) ~= "num" then return false, "Fehler: Zahl der Skill-Linien nicht lesbar" end
    local bank = 0
    pcall(function() bank = Enum.SpellBookSpellBank.Player end)
    for i = 1, math.min(n, 30) do
      local okL, li = pcall(lineInfo, i)
      if okL and type(li) == "table" and not IsSecret(li) then
        local off, cnt = tonumber(li.itemIndexOffset) or 0, tonumber(li.numSpellBookItems) or 0
        for j = 1, cnt do
          if scanned >= MAX_BOOK then break end
          local okI, it = pcall(itemInfo, off + j, bank)
          if okI and type(it) == "table" and not IsSecret(it) then add(it.name, it.spellID or it.actionID) else scanned = scanned + 1 end
        end
      end
    end
    return true, out, scanned, "C_SpellBook"
  end

  -- Classic-Weg
  local nTabs, tabInfo, bookName, bookInfo = ns.Resolve("GetNumSpellTabs"), ns.Resolve("GetSpellTabInfo"),
    ns.Resolve("GetSpellBookItemName"), ns.Resolve("GetSpellBookItemInfo")
  if type(nTabs) == "function" and type(tabInfo) == "function" and type(bookInfo) == "function" then
    local ok, n = pcall(nTabs)
    if not ok then return false, "Fehler: GetNumSpellTabs" end
    if Kind(n) ~= "num" then return false, "Fehler: Zahl der Tabs nicht lesbar" end
    for t = 1, math.min(n, 20) do
      local okT, _, _, off, cnt = pcall(tabInfo, t)
      if okT and Kind(off) == "num" and Kind(cnt) == "num" then
        for j = 1, cnt do
          if scanned >= MAX_BOOK then break end
          local idx = off + j
          local okI, typ, id = pcall(bookInfo, idx, "spell")
          local nm
          if type(bookName) == "function" then local okN, a = pcall(bookName, idx, "spell") if okN then nm = a end end
          if okI and Kind(typ) == "str" and typ == "SPELL" then add(nm, id) else scanned = scanned + 1 end
        end
      end
    end
    return true, out, scanned, "Classic (GetSpellTabInfo)"
  end
  return false, "nein (keine Zauberbuch-API)"
end

local function ClassName()
  local ok, a, b = pcall(UnitClass or function() return "?" end, "player")
  if not ok then return "?" end
  local s = Kind(b) == "str" and b or (Kind(a) == "str" and a or "?")
  return s
end

local function BookLines()
  local out = {}
  local names = { "IsSpellKnown", "IsPlayerSpell", "C_SpellBook.IsSpellKnown", "C_SpellBook.GetNumSpellBookSkillLines",
    "C_SpellBook.GetSpellBookItemInfo", "GetSpellInfo", "C_Spell.GetSpellInfo" }
  local parts = {}
  for _, p in ipairs(names) do parts[#parts + 1] = p .. "=" .. YN(Have(p)) end
  out[#out + 1] = "Zauberbuch-APIs: " .. table.concat(parts, ", ")
  local ok, good, res, scanned, how = pcall(BookEntries)
  if not ok then out[#out + 1] = "Zauberbuch: Fehler (Auslesen)" return out end
  if good == false then out[#out + 1] = "Zauberbuch: " .. tostring(res) return out end
  out[#out + 1] = "Zauberbuch: ja | Weg " .. tostring(how) .. " | " .. tostring(scanned) .. " Einträge geprüft | Treffer " .. #res
  if #res == 0 then
    out[#out + 1] = "  keine Treffer (Klasse " .. ClassName() .. ")"
  else
    for _, e in ipairs(res) do
      out[#out + 1] = "  " .. e.name .. " | ID " .. e.id .. " | IsSpellKnown " .. Known(e.id)
    end
  end
  return out
end

-- ---------------------------------------------------------------- 3) Tooltip
local function TipCallback(tooltip, data)
  if not session.on then return end   -- Messmodus aus: nichts anfassen
  local ok = pcall(function()
    local m = M()
    if not m then return end
    local t = m.tip
    Bump(t, "calls")
    t.last = Now()
    if IsSecret(data) then Bump(t, "secret") return end
    if type(data) ~= "table" then Bump(t, "other") return end
    local id = data.id
    if IsSecret(id) then Bump(t, "secret")
    elseif type(id) == "number" then Bump(t, "idOk")
    else Bump(t, "other") end
    if type(data.lines) == "table" then Bump(t, "lines") end
    if tooltip and type(tooltip.GetItem) == "function" then
      local okG, nm, link = pcall(tooltip.GetItem, tooltip)
      if okG and not IsSecret(nm) and not IsSecret(link) and (type(link) == "string" or type(nm) == "string") then Bump(t, "getItem") end
    end
  end)
  if not ok then
    pcall(function()
      local m = M()
      if m then Bump(m.tip, "err") end
    end)
  end
end

local function RegisterTooltip()
  if not session.on then return end   -- nur im Messmodus
  if session.tipTried then return end
  session.tipTried = true
  local add = ns.Resolve("TooltipDataProcessor.AddTooltipPostCall")
  local item = ns.Resolve("Enum.TooltipDataType.Item")
  if type(add) ~= "function" or item == nil then session.tipState = "nein" return end
  local ok = pcall(add, item, TipCallback)
  session.tipState = ok and "ja" or "Fehler"
end

local function TipLines()
  local out = {}
  local m = M()
  local t = m and m.tip or {}
  local script = "unbekannt"
  pcall(function()
    local gt = rawget(_G, "GameTooltip")
    if gt and type(gt.HasScript) == "function" then
      local r = gt:HasScript("OnTooltipSetItem")
      if r == true then script = "ja" elseif r == false then script = "nein" end
    end
  end)
  out[#out + 1] = "Tooltip-APIs: TooltipDataProcessor=" .. YN(Have("TooltipDataProcessor")) .. ", AddTooltipPostCall="
    .. YN(Have("TooltipDataProcessor.AddTooltipPostCall")) .. ", Enum.TooltipDataType.Item=" .. YN(Have("Enum.TooltipDataType.Item"))
    .. ", GameTooltip-Script OnTooltipSetItem=" .. script .. " | Post-Call registriert: " .. tostring(session.tipState or "nicht versucht")
  out[#out + 1] = "Tooltip: " .. (tonumber(t.calls) or 0) .. " Aufrufe, Item-ID lesbar " .. (tonumber(t.idOk) or 0) .. ", secret "
    .. (tonumber(t.secret) or 0) .. ", Fehler " .. (tonumber(t.err) or 0)
    .. " | data.lines vorhanden " .. (tonumber(t.lines) or 0) .. ", GetItem brauchbar " .. (tonumber(t.getItem) or 0)
    .. ", andere " .. (tonumber(t.other) or 0) .. (t.last and (" | zuletzt " .. Stamp(t.last)) or "")
  return out
end

-- ---------------------------------------------------------------- 4) Chat-Sperre
local function ChatEvent(event, ...)
  local m = M()
  if not m then return end
  local c = m.chat[event]
  if type(c) ~= "table" then c = {} m.chat[event] = c end
  Bump(c, "n")
  local t = Now()
  c.first = c.first or t
  c.last = t
  local ok = pcall(function(...)
    -- Text wird nur klassifiziert, nie gelesen oder gespeichert.
    local text = (...)
    local k = Kind(text)
    if k == "secret" then Bump(c, "sec")
    elseif k == "str" or k == "empty" then Bump(c, "txt")
    else Bump(c, "other") end
    local ch = select(9, ...)
    local ck = Kind(ch)
    if ck == "secret" then Bump(c, "chSec")
    elseif ck == "str" then
      Bump(c, "chOk")
      local low = ch:lower()
      if low:find("trade", 1, true) or low:find("handel", 1, true) then Bump(c, "trade") c.tradeLast = t end
    elseif ck == "empty" then Bump(c, "chEmpty")
    else Bump(c, "chNil") end
  end, ...)
  if not ok then Bump(c, "err") end
  Announce(event, "Messung 0.8.2: erste Meldung " .. event)
end

local function Restriction(_, ...)
  local m = M()
  if not m then return end
  local l = m.lock
  Bump(l, "events")
  l.last = Now()
  l.first = l.first or l.last
  local ok = pcall(function(...)
    local a, b = ...
    l.lastType = (Kind(a) == "num") and a or (Kind(a) == "secret" and "secret" or nil)
    l.lastState = (Kind(b) == "num") and b or (Kind(b) == "secret" and "secret" or nil)
    local f = ns.Resolve("C_ChatInfo.InChatMessagingLockdown")
    if type(f) == "function" then
      local okF, v = pcall(f)
      l.lastLock = okF and (IsSecret(v) and "secret" or tostring(v == true)) or "Fehler"
    end
  end, ...)
  if not ok then Bump(l, "err") end
  Announce("restr", "Messung 0.8.2: Beschränkungs-Ereignis gekommen")
end

local function ChatLines()
  local out = {}
  local m = M()
  local chat = m and m.chat or {}
  local lock = m and m.lock or {}
  local nAll, nTxt, nSec, nErr = 0, 0, 0, 0
  for _, ev in ipairs(CHAT_EVENTS) do
    local c = type(chat[ev]) == "table" and chat[ev] or {}
    nAll, nTxt, nSec, nErr = nAll + (tonumber(c.n) or 0), nTxt + (tonumber(c.txt) or 0), nSec + (tonumber(c.sec) or 0), nErr + (tonumber(c.err) or 0)
  end
  -- Lockdown jetzt
  local lockNow, lockApi = "?", Have("C_ChatInfo.InChatMessagingLockdown")
  if lockApi then
    local ok, v = pcall(ns.Resolve("C_ChatInfo.InChatMessagingLockdown"))
    if not ok then lockNow = "Fehler" elseif IsSecret(v) then lockNow = "secret" elseif v == true then lockNow = "ja" elseif v == false then lockNow = "nein" else lockNow = "anderer Typ" end
  end
  local state
  if lockNow == "ja" or (nAll > 0 and nTxt == 0 and nSec > 0) then state = "gesperrt"
  elseif nAll == 0 then state = (lockNow == "Fehler") and "Fehler" or "noch keine Chat-Meldung gemessen"
  elseif nTxt > 0 then state = (nSec > 0) and "teilweise (Text teils geheim)" or "nein (Text lesbar)"
  else state = (nErr > 0) and "Fehler" or "unklar" end
  out[#out + 1] = "Chat-Sperre: " .. state .. " | InChatMessagingLockdown vorhanden: " .. YN(lockApi) .. ", jetzt: " .. lockNow
  local es = ns.EventStatus and ns.EventStatus("ADDON_RESTRICTION_STATE_CHANGED")
  out[#out + 1] = "  Event ADDON_RESTRICTION_STATE_CHANGED: " .. (es == true and "registriert" or (es == false and "NEIN (Client kennt es nicht)" or "?"))
    .. ", gekommen " .. (tonumber(lock.events) or 0) .. ", letzter Zustand: Typ " .. tostring(lock.lastType or "-") .. " / Zustand "
    .. tostring(lock.lastState or "-") .. ", Lockdown dabei " .. tostring(lock.lastLock or "-") .. ", Fehler " .. (tonumber(lock.err) or 0)
    .. (lock.first and (" | erste " .. Stamp(lock.first) .. ", letzte " .. Stamp(lock.last)) or "")
  local trade = 0
  for _, ev in ipairs(CHAT_EVENTS) do
    local c = type(chat[ev]) == "table" and chat[ev] or {}
    local st = ns.EventStatus and ns.EventStatus(ev)
    trade = trade + (tonumber(c.trade) or 0)
    out[#out + 1] = "  " .. ev .. ": " .. (st == false and "Event NEIN, " or "") .. (tonumber(c.n) or 0) .. " gesamt, Text lesbar " .. (tonumber(c.txt) or 0)
      .. ", Text secret " .. (tonumber(c.sec) or 0) .. ", andere " .. (tonumber(c.other) or 0) .. ", Fehler " .. (tonumber(c.err) or 0)
      .. " | Kanalname lesbar " .. (tonumber(c.chOk) or 0) .. ", secret " .. (tonumber(c.chSec) or 0) .. ", leer " .. (tonumber(c.chEmpty) or 0)
      .. ", nil " .. (tonumber(c.chNil) or 0)
      .. (c.first and (" | erste " .. Stamp(c.first) .. ", letzte " .. Stamp(c.last)) or "")
  end
  out[#out + 1] = "  Handelskanal-Meldungen (Kanalname enthält Trade/Handel): " .. trade
  return out
end

-- ---------------------------------------------------------------- 5) Build
local function BuildLine()
  local ok, v, b, d, toc = pcall(GetBuildInfo or function() return "?" end)
  local addonToc = "?"
  pcall(function()
    local f = ns.Resolve("C_AddOns.GetAddOnMetadata") or ns.Resolve("GetAddOnMetadata")
    if type(f) == "function" then
      local r = f(ns.ADDON_NAME or "TheSpike", "Interface")
      if Kind(r) == "str" then addonToc = r end
    end
  end)
  local function S(x) return Kind(x) == "str" and x or (Kind(x) == "num" and tostring(x) or "?") end
  if not ok then return "Build: GetBuildInfo Fehler" end
  return "Build: Client-Version " .. S(v) .. ", Client-Build " .. S(b) .. ", Client-Interface " .. S(toc)
    .. " | Addon-TOC-Interface " .. addonToc .. " | Wiki-Stand Forever: 1.60.2"
end

-- ---------------------------------------------------------------- 6) Logo / Compartment (0.8.3)
local LOGO_PATH = "Interface\\AddOns\\TheSpike\\Media\\logo-64"
local function LogoLine()
  local tex = "nein"
  local okTex = pcall(function()
    local f = CreateFrame("Frame")
    local t = f:CreateTexture()
    t:SetTexture(LOGO_PATH)
    local got = true
    if t.GetTexture then got = t:GetTexture() end
    tex = got ~= nil and "ok" or "fail (GetTexture leer)"
  end)
  if not okTex then tex = "fail" end
  local meta = "nein"
  pcall(function()
    local f = ns.Resolve("C_AddOns.GetAddOnMetadata") or ns.Resolve("GetAddOnMetadata")
    if type(f) == "function" then
      local r = f(ns.ADDON_NAME or "TheSpike", "IconTexture")
      if Kind(r) == "str" then meta = "ja (" .. r .. ")" else meta = "leer" end
    else
      meta = "keine Abfrage-API"
    end
  end)
  local comp = false
  pcall(function() comp = rawget(_G, "AddonCompartmentFrame") ~= nil end)
  return "Logo: SetTexture " .. tex .. " | AddonCompartmentFrame " .. YN(comp) .. " | IconTexture im TOC erkannt: " .. meta
end

-- ---------------------------------------------------------------- Ausgabe
function ns.MeasureLines()
  local out = {}
  local function addAll(fn)
    local ok, lines = pcall(fn)
    if ok and type(lines) == "table" then
      for _, l in ipairs(lines) do out[#out + 1] = l end
    elseif ok and type(lines) == "string" then
      out[#out + 1] = lines
    else
      out[#out + 1] = "(Messpunkt fehlgeschlagen)"
    end
  end
  out[#out + 1] = "Messmodus: " .. (session.on and "AN (Tooltip/Chat werden mitgelesen, nur diese Sitzung)" or "aus (Standard, Tooltip und Chat werden nicht angefasst)")
  addAll(BuildLine)
  addAll(LogoLine)
  addAll(RosterLines)
  addAll(BookLines)
  addAll(TipLines)
  addAll(ChatLines)
  local clean = {}
  for _, l in ipairs(out) do
    local c = ns.CleanText and ns.CleanText(l) or l
    clean[#clean + 1] = c or "<geheim>"
  end
  return clean
end

-- ---------------------------------------------------------------- Anbindung
-- v0.8.8: Messmodus. Standard AUS, nur pro Sitzung per "/spike messen an", nie gespeichert.
-- AUS = kein Tooltip-Post-Call, keine Chat-Events, kein Beschränkungs-Event. Ein einmal eingehängter
-- Post-Call lässt sich im Client nicht entfernen; er tut bei "aus" sofort nichts mehr (session.on).
local MODE_EVENTS = {}
for _, ev in ipairs(CHAT_EVENTS) do MODE_EVENTS[#MODE_EVENTS + 1] = { ev, ChatEvent } end
MODE_EVENTS[#MODE_EVENTS + 1] = { "ADDON_RESTRICTION_STATE_CHANGED", Restriction }

local function SetMode(on)
  on = on and true or false
  if on == session.on then return on end
  session.on = on
  if on then
    for _, e in ipairs(MODE_EVENTS) do ns.On(e[1], e[2]) end
    RegisterTooltip()
    if session.tipState == "ja" then ns.NoteHook("Tooltip-Post-Call (Item)", true) end
  else
    for _, e in ipairs(MODE_EVENTS) do ns.Off(e[1], e[2]) end
  end
  if ns.Log then ns.Log("INFO", "Messmodus " .. (on and "an" or "aus")) end
  return on
end

ns.Measure = { RegisterTooltip = RegisterTooltip, TipCallback = TipCallback, RosterPass = RosterPass,
  Passes = function() return session.roster end, SetMode = SetMode, IsOn = function() return session.on == true end }

ns.On("ADDON_LOADED", function(_, name)
  if name ~= ns.ADDON_NAME then return end
  M()
end)
ns.On("GUILD_ROSTER_UPDATE", function() pcall(RosterPass) end)   -- nur lesend, kein Hook
