-- The Spike / Comm.lua
-- Transport für den Gildensync: Prefix-Registrierung, Sendewarteschlange, Timer, Statistik.
-- Kein Server: Addon-Nachrichten im Kanal GUILD und per WHISPER. Eigenbau nach dem Muster
-- "Warteschlange mit Tokenbucket" (Vorbild: Guildon, MIT, nur das Vorgehen, kein Code übernommen).
--   * Prefix "TheSpike" (max. 16 Zeichen), vor Senden/Empfang registriert.
--   * Nachrichten max. 255 Zeichen; längere werden abgelehnt (Chunking macht Sync.lua).
--   * Versand über ChatThrottleLib (falls vorhanden), sonst C_ChatInfo.SendAddonMessage.
--     Davor sitzt immer die eigene Queue: Burst 10, danach 1 Nachricht/s (Limit des Clients je Prefix).
--   * Eigene Uhr (Summe der OnUpdate-Zeiten), damit Tests die Zeit steuern können.
local _, ns = ...
ns = ns or {}

local Comm = {}
ns.Comm = Comm

Comm.PREFIX = "TheSpike"
-- Der Client begrenzt Prefix + Tab + Text auf 255 Zeichen.
local MAX_LEN, BURST, REFILL = 255 - #"TheSpike" - 1, 10, 1
local MAX_TRIES, RETRY_WAIT, MAX_QUEUE = 5, 5, 600
local PRIOS = { "ALERT", "NORMAL", "BULK" }

local queues = { ALERT = {}, NORMAL = {}, BULK = {} }
local timers = {}
local clock = 0
local tokens, lastRefill = BURST, 0
-- G-/D-Nachrichten, die nach einer Chat-Sperre länger als so viele Sekunden in der Queue lagen, werden verworfen.
Comm.STALE_AFTER = 90
local stats = { sent = 0, viaCTL = 0, viaDirect = 0, dropped = 0, retried = 0, tooLong = 0, failed = 0, paused = 0 }
local errors = {}
Comm.stats, Comm.errors = stats, errors
Comm.BURST, Comm.REFILL, Comm.MAX_LEN = BURST, REFILL, MAX_LEN

function Comm.Now() return clock end

function Comm.NoteError(msg)
  msg = tostring(msg)
  Comm.lastError = msg
  if ns.ReportError then ns.ReportError("Comm: " .. msg, false) end
  errors[#errors + 1] = { t = time and time() or 0, msg = msg }
  while #errors > 5 do table.remove(errors, 1) end
end

-- true, wenn der Client den Wert als "geheim" markiert (dann nie verarbeiten).
function Comm.Secret(v)
  local f = rawget(_G, "issecretvalue")
  if type(f) ~= "function" then return false end
  local ok, res = pcall(f, v)
  return ok and res and true or false
end

-- ---------------------------------------------------------------- Prefix
function Comm.Register()
  if Comm.registered then return true end
  local fn = ns.Resolve("C_ChatInfo.RegisterAddonMessagePrefix") or ns.Resolve("RegisterAddonMessagePrefix")
  if type(fn) ~= "function" then
    Comm.NoteError("RegisterAddonMessagePrefix fehlt")
    return false
  end
  local ok, res = pcall(fn, Comm.PREFIX)
  -- Ergebnis: true/nil/0 (ok), 1 (schon registriert = ok); false/2/3 = Fehler
  if ok and res ~= false and res ~= 2 and res ~= 3 then
    Comm.registered = true
    return true
  end
  Comm.NoteError("Prefix-Registrierung fehlgeschlagen: " .. tostring(ok and res or res))
  return false
end

function Comm.SendMode()
  local ctl = rawget(_G, "ChatThrottleLib")
  if type(ctl) == "table" and type(ctl.SendAddonMessage) == "function" then return "ChatThrottleLib" end
  if type(ns.Resolve("C_ChatInfo.SendAddonMessage")) == "function" then return "C_ChatInfo" end
  if type(ns.Resolve("SendAddonMessage")) == "function" then return "SendAddonMessage" end
  return nil
end

-- ---------------------------------------------------------------- Senden
function Comm.QueueLength()
  local n = 0
  for _, p in ipairs(PRIOS) do n = n + #queues[p] end
  return n
end

-- ---------------------------------------------------------------- Selbst-Erkennung
-- Vereinheitlicht einen Charnamen: ohne "-Realm", ohne Leerzeichen/Satzzeichen (auch Unicode-Leerzeichen),
-- ASCII-Kleinschreibung. Beide Seiten eines Vergleichs gehen durch dieselbe Funktion.
local UNI_SPACES = {
  "\194\160", "\225\154\128", "\226\128[\128-\138]", "\226\128[\168\169\175]", "\226\129\159",
  "\227\128\128", "\239\187\191", "\226\128[\139-\141]",
}
function ns.NormName(n)
  if n == nil then return "" end
  local s = tostring(n)
  s = s:match("^([^%-]*)") or s
  for _, pat in ipairs(UNI_SPACES) do s = s:gsub(pat, "") end
  s = s:gsub("[%s%p%c]", "")
  return (s:lower())
end

local selfLogged = 0
local function ownNames()
  local out, raw = {}, {}
  local function add(v)
    if type(v) == "string" and v ~= "" then
      raw[#raw + 1] = v
      local k = ns.NormName(v)
      if k ~= "" then out[k] = true end
    end
  end
  local fullKnown = false
  if ns.OwnName then
    local nm, known = ns.OwnName()
    if known and nm then add(nm) fullKnown = true end
  end
  -- Nur Vorname bekannt: Vorname als Selbst werten; sonst NICHT (sonst wäre jeder "Klausi ..." Selbst).
  if not fullKnown and type(UnitName) == "function" then add((UnitName("player"))) end
  if type(UnitFullName) == "function" then
    local ok, n, r = pcall(UnitFullName, "player")
    if ok then add(n) if n and r and r ~= "" then add(n .. "-" .. r) end end
  end
  if type(GetUnitName) == "function" then
    local ok, n = pcall(GetUnitName, "player", true)
    if ok then add(n) end
  end
  local db = ns.DB and ns.DB()
  if type(db) == "table" and type(db.chars) == "table" then
    for key, c in pairs(db.chars) do
      if not (type(c) == "table" and c.legacy) then
        local nm = ns.SplitKey and ns.SplitKey(key) or tostring(key)
        add(nm)
      end
    end
  end
  return out, raw
end

-- true, wenn der Name (mit/ohne Realm, Leerzeichen etc.) einer der eigenen Chars ist.
function ns.IsSelfName(name)
  if type(name) ~= "string" or name == "" then return false end
  local mine, raw = ownNames()
  local k = ns.NormName(name)
  local hit = k ~= "" and mine[k] == true
  if selfLogged < 3 and type(UnitName) == "function" then
    local me = UnitName("player")
    if type(me) == "string" and me ~= name and ns.Log and hit then
      selfLogged = selfLogged + 1
      ns.Log("WARN", "Selbst-Erkennung: sender='" .. name .. "' me='" .. me .. "' (norm: '" .. k .. "' / '"
        .. ns.NormName(me) .. "', Treffer: " .. tostring(hit) .. ")")
    end
  end
  return hit
end

-- Reiht eine Nachricht ein. chan = "GUILD" | "WHISPER" (target nur bei WHISPER), prio = ALERT|NORMAL|BULK.
-- onSent/onDrop (optional): Rückrufe, wenn die Nachricht tatsächlich abgeschickt bzw. verworfen wurde.
function Comm.Send(chan, target, text, prio, onSent, onDrop)
  if chan ~= "GUILD" and chan ~= "WHISPER" then return false, "Kanal" end
  if type(text) ~= "string" or #text == 0 or #text > MAX_LEN then
    stats.tooLong = stats.tooLong + 1
    Comm.NoteError("Nachricht zu lang/leer (" .. tostring(type(text) == "string" and #text or "?") .. ")")
    return false, "Länge"
  end
  if chan == "WHISPER" and (type(target) ~= "string" or target == "") then return false, "Ziel" end
  if chan == "WHISPER" and ns.IsSelfName(target) then
    stats.selfWhisper = (stats.selfWhisper or 0) + 1
    return false, "Selbst"
  end
  if chan == "GUILD" and IsInGuild and not IsInGuild() then return false, "keine Gilde" end
  if not Comm.registered and not Comm.Register() then
    stats.dropped = stats.dropped + 1
    return false, "Prefix"
  end
  if not Comm.SendMode() then
    stats.dropped = stats.dropped + 1
    Comm.NoteError("keine Sende-API")
    return false, "API"
  end
  if Comm.QueueLength() >= MAX_QUEUE then
    stats.dropped = stats.dropped + 1
    return false, "Queue voll"
  end
  if not queues[prio or ""] then prio = "NORMAL" end
  local q = queues[prio]
  q[#q + 1] = { chan = chan, target = target, text = text, prio = prio, tries = 0, wait = 0, at = clock, onSent = onSent, onDrop = onDrop }
  return true
end

local function Throttled(res)
  local E = rawget(_G, "Enum")
  local R = type(E) == "table" and E.SendAddonMessageResult
  if type(R) == "table" then
    return res == R.AddonMessageThrottle or res == R.ChannelThrottle
  end
  return res == 3 or res == 8
end

-- "ok" | "retry" | "fail"
local function Dispatch(m)
  local mode = Comm.SendMode()
  if mode == "ChatThrottleLib" then
    local ctl = rawget(_G, "ChatThrottleLib")
    local ok, err = pcall(ctl.SendAddonMessage, ctl, m.prio, Comm.PREFIX, m.text, m.chan, m.target)
    if not ok then Comm.NoteError("ChatThrottleLib: " .. tostring(err)) return "fail" end
    stats.viaCTL = stats.viaCTL + 1
    return "ok"
  elseif mode then
    local fn = ns.Resolve("C_ChatInfo.SendAddonMessage") or ns.Resolve("SendAddonMessage")
    local ok, res = pcall(fn, Comm.PREFIX, m.text, m.chan, m.target)
    if not ok then Comm.NoteError("SendAddonMessage: " .. tostring(res)) return "fail" end
    if Throttled(res) then return "retry" end
    if res == false or (type(res) == "number" and res ~= 0) then
      Comm.NoteError("SendAddonMessage Ergebnis " .. tostring(res))
      return "fail"
    end
    stats.viaDirect = stats.viaDirect + 1
    return "ok"
  end
  return "fail"
end

-- true, wenn der Client Addon-Chat gerade sperrt (Instanz/Raid/Lockdown).
-- API fehlt oder wirft: nicht gesperrt. Geheimer Rückgabewert: gesperrt. Sonst nur `== true`.
function Comm.Locked()
  local fn = ns.Resolve("C_ChatInfo.InChatMessagingLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok then return false end
  if Comm.Secret(res) then return true end
  return res == true
end

-- Entfernt veraltete Nachrichten aus der Queue und meldet sie über onDrop: G nach Alter (länger als maxAge
-- Sekunden eingereiht), D nur nach der Dauer der Sperre (lockLen), die sie abgewartet haben; Wartezeit
-- wegen voller Queue allein macht ein D nicht ungültig.
local function dropStale(maxAge, lockLen)
  for _, p in ipairs(PRIOS) do
    local q, i = queues[p], 1
    while i <= #q do
      local m = q[i]
      local k = m.text:sub(1, 2)
      local age = clock - (m.at or clock)
      local stale = (k == "G:" and age > maxAge) or (k == "D:" and math.min(age, lockLen or 0) > maxAge)
      if stale then
        table.remove(q, i)
        stats.dropped = stats.dropped + 1
        if m.onDrop then pcall(m.onDrop) end
      else
        i = i + 1
      end
    end
  end
end

-- Leert alle Warteschlangen (Sync ausgeschaltet). Zähler bleiben.
function Comm.Clear()
  for _, p in ipairs(PRIOS) do
    local old = queues[p]
    queues[p] = {}
    -- v0.16.2: Wartende melden den Abwurf (z. B. Anfrage -> "nicht zugestellt"); Fehler dabei ignorieren
    for _, m in ipairs(old) do
      stats.dropped = stats.dropped + 1
      if m.onDrop then pcall(m.onDrop) end
    end
  end
end

local wasLocked, lockStart = false, 0
function Comm.Pump()
  local locked = Comm.Locked()
  if locked ~= wasLocked then
    wasLocked = locked
    if locked then lockStart = clock end
    if ns.Log then ns.Log("INFO", locked and "Chat gesperrt: Senden pausiert" or "Chat frei: Senden läuft weiter") end
    if not locked then dropStale(Comm.STALE_AFTER, clock - lockStart) end
  end
  if locked then
    if Comm.QueueLength() > 0 then stats.paused = stats.paused + 1 end -- Ticks mit wartender Queue, keine Nachrichten
    return
  end
  tokens = math.min(BURST, tokens + (clock - lastRefill) * REFILL)
  lastRefill = clock
  while tokens >= 1 do
    local q, idx
    for _, p in ipairs(PRIOS) do
      for i, m in ipairs(queues[p]) do
        if m.wait <= clock then q, idx = queues[p], i break end
      end
      if q then break end
    end
    if not q then break end
    local m = q[idx]
    local res = Dispatch(m)
    if res == "retry" then
      m.tries = m.tries + 1
      stats.retried = stats.retried + 1
      tokens = 0
      if m.tries >= MAX_TRIES then
        table.remove(q, idx)
        stats.dropped = stats.dropped + 1
        if m.onDrop then pcall(m.onDrop) end
      else
        m.wait = clock + RETRY_WAIT
      end
      break
    end
    table.remove(q, idx)
    tokens = tokens - 1
    if res == "ok" then
      stats.sent = stats.sent + 1
      if m.onSent then pcall(m.onSent) end
    else
      stats.failed = stats.failed + 1
      if m.onDrop then pcall(m.onDrop) end
    end
  end
end

-- ---------------------------------------------------------------- Timer
-- Führt fn nach delay Sekunden (Comm-Uhr) aus.
function Comm.Later(delay, fn)
  timers[#timers + 1] = { at = clock + (tonumber(delay) or 0), fn = fn }
end

function Comm.Random(lo, hi)
  if Comm.rand then return Comm.rand(lo, hi) end
  return lo + math.random() * (hi - lo)
end

function Comm.Tick(dt)
  clock = clock + (dt or 0)
  local i = 1
  while i <= #timers do
    local t = timers[i]
    if t.at <= clock then
      table.remove(timers, i)
      local ok, err = pcall(t.fn)
      if not ok then Comm.NoteError("Timer: " .. tostring(err)) end
    else
      i = i + 1
    end
  end
  Comm.Pump()
  if Comm.onTick then
    local ok, err = pcall(Comm.onTick, clock)
    if not ok then Comm.NoteError("Tick: " .. tostring(err)) end
  end
end

local acc = 0
local frame = CreateFrame("Frame")
Comm.frame = frame
frame:SetScript("OnUpdate", function(_, elapsed)
  acc = acc + (elapsed or 0)
  if acc >= 0.1 then
    local d = acc
    acc = 0
    local ok, err = pcall(Comm.Tick, d)
    if not ok then pcall(Comm.NoteError, "OnUpdate: " .. tostring(err)) end
  end
end)
