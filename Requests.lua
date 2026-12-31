-- The Spike / Requests.lua
-- v0.15.0: Anfragen über das Addon. Es geht nur um Kontaktaufnahme (kein Handel, kein automatisches Senden von
-- Chat oder Post). Transport: Comm.Send per WHISPER an ein Gildenmitglied mit dem Addon (Sync-Hello mit ":REQ").
--
-- Nachrichten (Protokoll 1, Trenner ":"; Textfelder ohne ":", "," ";", "|" und Steuerzeichen):
--   Q:<id>:<rezept>:<menge>:<name>:<zutaten>:<text>   Anfrage. id = 4-8 Zeichen [0-9a-z], rezept 1..9999999,
--                                                    menge 1..99, name <= 40, zutaten = "<item>^<anzahl>~..." (<= 8),
--                                                    text <= 60 (darf leer sein). Gesamtlänge <= 246.
--   R:<id>:<code>                                    Antwort des Handwerkers. code: A angenommen, X erledigt,
--                                                    D1 beschäftigt, D2 kann nicht, D3 später.
-- Ältere Versionen kennen Q/R nicht und ignorieren den Typ still (Sync.OnMessage).
-- Empfangene Daten sind reine Daten; jedes Feld wird geprüft (nie repariert). Keine Chatzeile, kein Popup, kein Sound,
-- keine eigenen Events und Timer: Aufräumen läuft im stündlichen Sync.Cleanup.
local _, ns = ...
ns = ns or {}
local L = ns.L
local Comm = ns.Comm

local Requests = {}
ns.Requests = Requests

local MAX_LEN = 246
local MAX_ENTRIES = 50
local EXPIRE = 7 * 86400
local MAX_BLOCKED = 100
local MAX_ITEMS = 8
local RATE_PER_SENDER, RATE_TOTAL, RATE_OUT, HOUR = 10, 30, 10, 3600
local RETRY_AFTER = 60
local PROTO_OK = 1
local MAX_PER_SENDER = 10 -- v0.16.1 (K6): höchstens so viele gespeicherte eingehende Einträge je Absender
local ANNOUNCE_GAP = 30   -- v0.16.1 (W6): Mindestabstand zwischen zwei Hello-Sendungen wegen Schalter/Stilwechsel
Requests.MAX_BLOCKED = MAX_BLOCKED

local STATUS = { open = true, accepted = true, declined = true, done = true, expired = true, undelivered = true }
local DECLINE = { D1 = 1, D2 = 2, D3 = 3 }
Requests.DECLINE_REASONS = { "busy", "cant", "later" }

local st = {
  rin = {}, rinAll = {},
  stats = { sent = 0, recv = 0, resp = 0, respSent = 0, respIgnored = 0, retried = 0, announced = 0, notsent = 0, flushed = 0 },
  drops = { rate = 0, block = 0, bad = 0, dup = 0, off = 0, full = 0, channel = 0, sendlimit = 0, sender = 0 },
  checked = false,
}
Requests.state = st

local function U() return ns.Sync and ns.Sync.util or {} end
local function short(n) local u = U() return u.short and u.short(n) or tostring(n or "") end
local function stamp() return time and time() or 0 end
local function clock() return Comm.Now() end

-- v0.16.1 (W4): Die Liste liegt im Account (db), eine Antwort kommt aber nur vom gemeinten Char an (die Gegenstelle
-- nimmt R nur vom ursprünglichen Ziel an). Jeder Eintrag merkt sich deshalb den eigenen Char (e.me); Liste, Zähler und
-- Antworten gelten nur auf diesem Char. Einträge ohne e.me (aus 0.15.0) gelten für jeden Char. Ist nur der Vorname
-- bekannt ("Klausi" statt "Klausi Combat"), zählt der Vorname als Treffer.
local function curMe()
  local n = ns.OwnName and ns.OwnName()
  return type(n) == "string" and n ~= "" and short(n) or nil
end
local function firstTok(n) return (n:lower():match("^(%S+)")) or "" end
local function sameChar(a, b)
  if a == nil or b == nil or a == b then return true end
  if firstTok(a) ~= firstTok(b) then return false end
  return not (a:find(" ", 1, true) and b:find(" ", 1, true))
end
local function visible(e, me)
  if me == nil then me = curMe() end
  return sameChar(e.me, me)
end
function Requests.IsMine(e) return type(e) == "table" and visible(e) end

-- ---------------------------------------------------------------- Daten
local function sane(e)
  if type(e) ~= "table" then return false end
  if e.dir ~= "in" and e.dir ~= "out" then return false end
  if type(e.id) ~= "string" or type(e.peer) ~= "string" or e.peer == "" then return false end
  if type(e.rid) ~= "number" or type(e.qty) ~= "number" or type(e.at) ~= "number" then return false end
  if not STATUS[e.status] then return false end
  if type(e.name) ~= "string" then e.name = "" end
  if type(e.note) ~= "string" then e.note = "" end
  if type(e.items) ~= "table" then e.items = {} end
  local items = {}
  for _, it in ipairs(e.items) do
    if type(it) == "table" and type(it.id) == "number" and type(it.qty) == "number" and #items < MAX_ITEMS then
      items[#items + 1] = { id = it.id, qty = it.qty }
    end
  end
  e.items = items
  return true
end

-- Liefert db.requests; legt fehlende oder kaputte Felder an und entfernt unbrauchbare Einträge (einmal je Sitzung).
local function DB()
  local db = ns.DB and ns.DB() or nil
  if type(db) ~= "table" then return { list = {}, blocked = {}, outAt = {} } end
  if type(db.requests) ~= "table" then db.requests = {} end
  local r = db.requests
  if type(r.list) ~= "table" then r.list = {} end
  if type(r.blocked) ~= "table" then r.blocked = {} end
  if type(r.outAt) ~= "table" then r.outAt = {} end
  if not st.checked then
    st.checked = true
    local oa = {}
    for _, at in ipairs(r.outAt) do if type(at) == "number" and #oa < RATE_OUT then oa[#oa + 1] = at end end
    r.outAt = oa
    local out = {}
    for _, e in ipairs(r.list) do if sane(e) and #out < MAX_ENTRIES then out[#out + 1] = e end end
    r.list = out
    local bl = {}
    for _, n in ipairs(r.blocked) do if type(n) == "string" and n ~= "" and #bl < MAX_BLOCKED then bl[#bl + 1] = n end end
    r.blocked = bl
  end
  return r
end

local function notify()
  local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
  if w then
    if w.RefreshNav then pcall(w.RefreshNav) end
    if w.RefreshRequests then pcall(w.RefreshRequests) end
  end
end

function Requests.Enabled()
  local s = ns.Settings and ns.Settings() or {}
  return s.acceptRequests ~= false
end

function Requests.SetEnabled(v)
  local s = ns.Settings()
  s.acceptRequests = v and true or false
  Requests.Announce()
end

-- Hello ohne Sets neu senden, damit andere das geänderte REQ-Flag sehen (Schalter- oder Stilwechsel).
-- v0.16.1 (W6): HelloText(true) = Antwort-Hello (":r"), darauf antwortet niemand mit der ganzen Liste. Entprellt:
-- zwischen zwei Sendungen mindestens ANNOUNCE_GAP s; ein zu früher Aufruf wird einmal nachgeholt (Comm.Later, kein eigener Timer).
function Requests.Announce()
  if not (ns.Sync and ns.Sync.HelloText and ns.Sync.Enabled and ns.Sync.Enabled() and ns.Sync.GuildName and ns.Sync.GuildName()) then return end
  local t = clock()
  local wait = st.annAt and (st.annAt + ANNOUNCE_GAP - t) or 0
  if wait > 0 then
    if not st.annPending then
      st.annPending = true
      Comm.Later(wait, function() st.annPending = false pcall(Requests.Announce) end)
    end
    return
  end
  st.annAt = t
  st.stats.announced = (st.stats.announced or 0) + 1
  Comm.Send("GUILD", nil, ns.Sync.HelloText(true), "NORMAL")
end

-- ---------------------------------------------------------------- Sperrliste
function Requests.Blocked() return DB().blocked end

function Requests.IsBlocked(name)
  local s = short(name)
  for _, n in ipairs(DB().blocked) do if n == s then return true end end
  return false
end

function Requests.Block(name)
  local s = short(name)
  if s == "" or #s > 40 then return false, "name" end
  local r = DB()
  if Requests.IsBlocked(s) then return true end
  if #r.blocked >= MAX_BLOCKED then return false, "full" end
  r.blocked[#r.blocked + 1] = s
  local keep = {}
  for _, e in ipairs(r.list) do if not (e.dir == "in" and e.peer == s) then keep[#keep + 1] = e end end
  r.list = keep
  notify()
  return true
end

function Requests.Unblock(name)
  local s = short(name)
  local r = DB()
  for i, n in ipairs(r.blocked) do
    if n == s then table.remove(r.blocked, i) notify() return true end
  end
  return false
end

-- ---------------------------------------------------------------- Liste
local function finished(e) return e.status == "done" or e.status == "declined" or e.status == "expired" end

local function makeRoom()
  local r = DB()
  if #r.list < MAX_ENTRIES then return true end
  local best
  for i, e in ipairs(r.list) do
    if finished(e) and (not best or e.at < r.list[best].at) then best = i end
  end
  if not best then return false end
  table.remove(r.list, best)
  return true
end

local function newId()
  local r = DB()
  for _ = 1, 20 do
    local n = (math.floor(Comm.Random(0, 36 ^ 6 - 1)) + (st.seq or 0) + _) % (36 ^ 6)
    st.seq = (st.seq or 0) + 1
    local s = ""
    repeat
      local d = n % 36
      s = (d < 10 and string.char(48 + d) or string.char(87 + d)) .. s
      n = math.floor(n / 36)
    until n == 0
    s = string.rep("0", 4 - math.min(4, #s)) .. s
    local used = false
    for _, e in ipairs(r.list) do if e.id == s then used = true break end end
    if not used then return s end
  end
  return nil
end

local function groupOf(e)
  if e.status == "open" or e.status == "undelivered" then return "open" end
  return e.status
end

-- dir = "in" / "out", filter = nil / "open" / "accepted" / "done" / "declined" / "expired"; neueste zuerst
function Requests.List(dir, filter)
  local out, me = {}, curMe()
  for _, e in ipairs(DB().list) do
    if e.dir == dir and (not filter or groupOf(e) == filter) and visible(e, me) then out[#out + 1] = e end
  end
  table.sort(out, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.id < b.id end)
  return out
end

function Requests.Counts(dir)
  local c = { open = 0, accepted = 0, done = 0, declined = 0, expired = 0, all = 0 }
  local me = curMe()
  for _, e in ipairs(DB().list) do
    if e.dir == dir and visible(e, me) then
      local g = groupOf(e)
      c[g] = (c[g] or 0) + 1
      c.all = c.all + 1
    end
  end
  return c
end

-- Ungelesene: neue eingehende Anfragen und Antworten auf eigene. Wird beim Öffnen der Seite gelöscht.
function Requests.Unseen()
  local n, me = 0, curMe()
  for _, e in ipairs(DB().list) do if e.new and visible(e, me) then n = n + 1 end end
  return n
end

function Requests.MarkSeen()
  local any, me = false, curMe()
  for _, e in ipairs(DB().list) do if e.new and visible(e, me) then e.new = nil any = true end end
  if any then notify() end
end

function Requests.Remove(e)
  local r = DB()
  for i, x in ipairs(r.list) do
    if x == e then table.remove(r.list, i) notify() return true end
  end
  return false
end

function Requests.RemoveDone()
  local r, keep, n, me = DB(), {}, 0, curMe()
  for _, e in ipairs(r.list) do
    if e.status == "done" and visible(e, me) then n = n + 1 else keep[#keep + 1] = e end
  end
  r.list = keep
  if n > 0 then notify() end
  return n
end

-- ---------------------------------------------------------------- Senden
local function target(name)
  local info = ns.Sync and ns.Sync.PeerInfo and ns.Sync.PeerInfo(name)
  return info and info.target or name
end

-- v0.16.1 (W1/W2): Vor JEDEM Sendeversuch (Anfrage, Antwort, Wiederholung): Sync an UND Ziel ist laut Roster online
-- (Roster nur Mitglieder). proven = die Gegenstelle hat soeben selbst im Gildenkanal gemeldet (Hello) und ist damit
-- Mitglied und online, auch wenn das Roster noch nachhinkt.
local function syncOn() return ns.Sync and ns.Sync.Enabled and ns.Sync.Enabled() and true or false end
local function canSend(name, proven)
  if not syncOn() then return false, "off" end
  if proven then return true end
  if not (ns.Sync and ns.Sync.OnlineState and ns.Sync.OnlineState(name) == true) then return false, "offline" end
  return true
end

-- Zustellung mit höchstens einer Wiederholung nach 60 s; danach Markierung (keine Dauerschleife).
-- onFail(why): why = "offline" (nicht gesendet, Ziel nicht erreichbar/Sync aus) oder "send" (Comm hat verworfen).
-- Hinweis: ChatThrottleLib/SendAddonMessage melden keine Zustellung; "send" heißt nur, dass Comm/CTL den Versand ablehnte.
local function deliver(e, text, onFail, opts)
  opts = opts or {}
  local tries = opts.noRetry and 1 or 0
  local function attempt()
    local first = true
    local fail = function(why)
      if not first then return end -- onDrop und Rückgabewert nicht doppelt auswerten
      first = false
      if why ~= "offline" and tries == 0 and canSend(e.peer) then
        tries = 1
        st.stats.retried = st.stats.retried + 1
        Comm.Later(RETRY_AFTER, function() if Requests.Has(e) then attempt() end end)
      else
        onFail(why or "send")
        notify()
      end
    end
    local can, why0 = canSend(e.peer, opts.proven)
    if not can then st.stats.notsent = st.stats.notsent + 1 return fail("offline") end
    local ok = Comm.Send("WHISPER", target(e.peer), text, "NORMAL", nil, function() fail("send") end)
    if not ok then fail("send") end
  end
  attempt()
end

function Requests.Has(e)
  for _, x in ipairs(DB().list) do if x == e then return true end end
  return false
end

function Requests.Reachable(name)
  if ns.Sync and ns.Sync.OnlineState and ns.Sync.OnlineState(name) ~= true then return false end
  local info = ns.Sync and ns.Sync.PeerInfo and ns.Sync.PeerInfo(name)
  return info ~= nil and info.proto == PROTO_OK and info.req == true
end

-- v0.16.1 (K7): Sender-Limit über Reload hinaus: letzte Sendezeiten (Echtzeit, höchstens RATE_OUT Stück) in db.requests.outAt.
-- Zeit rückwärts: Zeitstempel in der Zukunft zählen als "jetzt" (laufen also spätestens nach einer Stunde ab).
local function outCount()
  local r, t = DB(), stamp()
  local keep = {}
  for _, at in ipairs(r.outAt) do
    if type(at) == "number" then
      if at > t then at = t end -- Uhr ging zurück: Zeitstempel aus der Zukunft zählt als "jetzt"
      if t - at < HOUR and #keep < RATE_OUT then keep[#keep + 1] = at end
    end
  end
  r.outAt = keep
  return #keep
end

function Requests.OutLeft() return math.max(0, RATE_OUT - outCount()) end

-- Wir nehmen Anfragen an UND melden es: Annahme an, Modern-Stil aktiv (nur dort gibt es die Seite "Mein Charakter").
function Requests.Accepting()
  if not Requests.Enabled() then return false end
  return ns.ActiveStyle ~= nil and ns.ActiveStyle() == "modern"
end

-- Grund, warum der Knopf "Per Addon anfragen" nicht geht (nil = geht). c = Eintrag aus ns.CrafterList.
-- syncoff | offline | noaddon | blocked | self | limit
function Requests.Reach(c)
  if not c or c.isSelf then return nil, "self" end
  if not syncOn() then return nil, "syncoff" end
  if c.online ~= true then return nil, "offline" end
  if Requests.IsBlocked(c.name) then return nil, "blocked" end
  if not Requests.Reachable(c.name) then return nil, "noaddon" end
  if outCount() >= RATE_OUT then return nil, "limit" end
  return true
end

local function stripCodes(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
  return s
end

-- Text je Feld bereinigen: nur druckbare Zeichen, keine Trenner; Mehrfach-Leerzeichen zusammenziehen.
local function tidy(s, maxlen)
  s = stripCodes(s)
  s = s:gsub("[%c|:,;^~]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  local u = U()
  return u.cut and u.cut(s, maxlen) or s:sub(1, maxlen)
end
Requests.Tidy = tidy

local function build(id, rid, qty, name, items, note)
  local parts = {}
  for _, it in ipairs(items) do parts[#parts + 1] = it.id .. "^" .. it.qty end
  local list = table.concat(parts, "~")
  local nm, nt = tidy(name, 40), tidy(note, 60)
  local function text() return table.concat({ "Q", id, rid, qty, nm, list, nt }, ":") end
  local t = text()
  while #t > MAX_LEN and #nt > 0 do nt = tidy(nt, math.max(0, #nt - 10)) t = text() end
  while #t > MAX_LEN and #nm > 10 do nm = tidy(nm, #nm - 5) t = text() end
  if #t > MAX_LEN then return nil end
  return t
end
Requests.Build = build

-- Anfrage an den Handwerker c für Rezept g (g.id, g.name). Sendet nur auf bewussten Knopfdruck.
-- Rückgabe: true, Eintrag | false, Grund
function Requests.Send(c, g, qty, note)
  local ok, why = Requests.Reach(c)
  if not ok then
    if why == "limit" then st.drops.sendlimit = st.drops.sendlimit + 1 end
    return false, why
  end
  if type(g) ~= "table" or type(g.id) ~= "number" or g.id < 1 or g.id > 9999999 or g.id ~= math.floor(g.id) then return false, "recipe" end
  qty = math.floor(tonumber(qty) or 1)
  if qty < 1 or qty > 99 then return false, "qty" end
  local peer = short(c.name)
  local r = DB()
  for _, e in ipairs(r.list) do
    if e.dir == "out" and e.peer == peer and e.rid == g.id and visible(e) and (e.status == "open" or e.status == "accepted") then return false, "dup" end
  end
  if not makeRoom() then return false, "full" end
  local items = ns.Plan and ns.Plan.RecipeItems and ns.Plan.RecipeItems(g.id, qty, MAX_ITEMS) or {}
  local id = newId()
  if not id then return false, "id" end
  local text = build(id, g.id, qty, g.name or "", items, note or "")
  if not text then return false, "length" end
  local e = { id = id, dir = "out", peer = peer, rid = g.id, qty = qty, name = tidy(g.name or "", 40), items = items,
    note = tidy(note or "", 60), status = "open", at = stamp(), upd = stamp(), me = curMe() }
  r.list[#r.list + 1] = e
  r.outAt[#r.outAt + 1] = stamp()
  while #r.outAt > RATE_OUT do table.remove(r.outAt, 1) end
  st.stats.sent = st.stats.sent + 1
  deliver(e, text, function() if e.status == "open" then e.status = "undelivered" end end)
  notify()
  return true, e
end

-- Antwort an den Anfrager. Nicht erreichbar (offline/Sync aus): vormerken (e.replyPending), beim nächsten Hello des
-- Anfragers einmal nachsenden (Requests.OnPeerHello); sonst nie. Der Eintrag läuft nach 7 Tagen ab, dann entfällt die Antwort.
local function respond(e, code)
  e.replyPending = nil
  local text = "R:" .. e.rem .. ":" .. code
  deliver(e, text, function(why)
    if why == "offline" then e.replyPending = code else e.replyFailed = true end
  end)
end

-- Sync meldet: dieser Spieler hat soeben selbst ein gültiges Hello gesendet (v0.16.2: Gilde oder Whisper, mit oder ohne
-- REQ-Flag). Vorgemerkte Antworten genau einmal nachsenden; die Vormerkung wird vor dem Senden gelöscht. Im Gildenkanal
-- gilt der Absender als online + Mitglied (proven); per Whisper zählt nur die normale Roster-Prüfung (online + Mitglied).
-- Kein Timer, keine Schleife; die Prüfung kostet höchstens 50 Einträge.
function Requests.OnPeerHello(name, channel)
  local s = short(name)
  local r = DB()
  local proven = channel == "GUILD"
  for _, e in ipairs(r.list) do
    if e.dir == "in" and e.replyPending and e.peer == s and e.status ~= "expired" and visible(e) then
      local code = e.replyPending
      e.replyPending = nil
      st.stats.flushed = st.stats.flushed + 1
      deliver(e, "R:" .. e.rem .. ":" .. code, function() e.replyFailed = true end, { proven = proven, noRetry = true })
    end
  end
end

-- Handwerker: "accept" | "decline" (reason 1..3) | "done". Nur für eingehende Anfragen. Rückgabe true / false, Grund.
function Requests.Respond(e, kind, reason)
  if type(e) ~= "table" or e.dir ~= "in" or not Requests.Has(e) then return false, "entry" end
  if e.status == "expired" then return false, "expired" end
  if not visible(e) then return false, "char" end -- v0.16.1 (W4): Anfrage galt einem anderen Char (Antwort käme vom falschen Namen)
  e.replyFailed = nil
  if kind == "accept" then
    if e.status ~= "open" then return false, "state" end
    e.status = "accepted"
    if e.rem then respond(e, "A") end
  elseif kind == "decline" then
    if e.status ~= "open" and e.status ~= "accepted" then return false, "state" end
    reason = math.floor(tonumber(reason) or 0)
    if reason < 1 or reason > 3 then return false, "reason" end
    e.status, e.reason = "declined", reason
    if e.rem then respond(e, "D" .. reason) end
  elseif kind == "done" then
    if e.status ~= "open" and e.status ~= "accepted" then return false, "state" end
    e.status = "done"
    if e.rem then respond(e, "X") end
  else
    return false, "kind"
  end
  e.new = nil
  e.upd = stamp()
  notify()
  return true
end

-- Anfrager: eigene ausgehende Anfrage lokal als erledigt markieren (auch ohne Antwort). Sendet nichts.
function Requests.SetDone(e)
  if type(e) ~= "table" or e.dir ~= "out" or not Requests.Has(e) then return false end
  if e.status == "done" or e.status == "declined" then return false end
  e.status, e.upd, e.new = "done", stamp(), nil
  notify()
  return true
end

-- ---------------------------------------------------------------- Empfang
local function drop(kind) st.drops[kind] = (st.drops[kind] or 0) + 1 end

local function rateOk(peer)
  local t = clock()
  local function trim(list)
    local keep = {}
    for _, at in ipairs(list) do if t - at < HOUR then keep[#keep + 1] = at end end
    return keep
  end
  local mine = trim(st.rin[peer] or {})
  st.rinAll = trim(st.rinAll)
  if #mine >= RATE_PER_SENDER or #st.rinAll >= RATE_TOTAL then st.rin[peer] = mine return false end
  mine[#mine + 1] = t
  st.rin[peer] = mine
  st.rinAll[#st.rinAll + 1] = t
  return true
end

local function parseQ(text)
  local u = U()
  local f = u.split(text, ":")
  if #f ~= 7 or f[1] ~= "Q" then return nil end
  local id = f[2]
  if #id < 4 or #id > 8 or not id:match("^[0-9a-z]+$") then return nil end
  local rid, qty = u.toInt(f[3], 1, 9999999), u.toInt(f[4], 1, 99)
  if not rid or not qty then return nil end
  if #f[5] > 40 or not u.okText(f[5], 40, true) then return nil end
  if #f[7] > 60 or not u.okText(f[7], 60, true) then return nil end
  local items = {}
  if f[6] ~= "" then
    local recs = u.split(f[6], "~")
    if #recs > MAX_ITEMS then return nil end
    for _, rec in ipairs(recs) do
      local p = u.split(rec, "^")
      if #p ~= 2 then return nil end
      local iid, n = u.toInt(p[1], 1, 9999999), u.toInt(p[2], 1, 9999)
      if not iid or not n then return nil end
      items[#items + 1] = { id = iid, qty = n }
    end
  end
  return { rem = id, rid = rid, qty = qty, name = f[5], items = items, note = f[7] }
end

local function onQ(sender, channel, text)
  local peer = short(sender)
  if channel ~= "WHISPER" then return drop("channel") end
  if not Requests.Enabled() then return drop("off") end
  if Requests.IsBlocked(peer) then return drop("block") end
  local q = parseQ(text)
  if not q then return drop("bad") end
  local r = DB()
  local me = curMe()
  -- v0.16.1 (W5): jede Anfrage zählt ins Stundenlimit, auch ein Duplikat (sonst ließe sich damit unbegrenzt fluten).
  if not rateOk(peer) then return drop("rate") end
  -- Duplikat (selbes Rezept, für diesen Char noch offen oder angenommen): nicht neu anlegen.
  -- Offen: Angaben aktualisieren. Angenommen: Menge/Zutaten/Text des angenommenen Auftrags bleiben unverändert; nur die
  -- neue Anfrage-ID wird übernommen (v0.16.2, N1) und "angenommen" einmal zurückgesendet, damit der Anfrager, der seinen
  -- Eintrag gelöscht hat und neu fragt, den Stand wieder sieht (Online-Prüfung wie überall; sonst vorgemerkt).
  -- Gibt es keinen offenen/angenommenen Eintrag, entsteht unten ein neuer Eintrag "open".
  for _, e in ipairs(r.list) do
    if e.dir == "in" and e.peer == peer and e.rid == q.rid and visible(e, me) and (e.status == "open" or e.status == "accepted") then
      if e.status == "open" then
        e.rem, e.qty, e.items, e.note, e.name, e.upd = q.rem, q.qty, q.items, q.note, q.name, stamp()
        e.new = true
        notify()
      else
        e.rem = q.rem
        respond(e, "A")
      end
      return drop("dup")
    end
  end
  -- v0.16.1 (K6): höchstens MAX_PER_SENDER gespeicherte Einträge je Absender (der Rest der 50 Plätze bleibt frei)
  local n, oldest = 0, nil
  for i, e in ipairs(r.list) do
    if e.dir == "in" and e.peer == peer then
      n = n + 1
      if finished(e) and (not oldest or e.at < r.list[oldest].at) then oldest = i end
    end
  end
  if n >= MAX_PER_SENDER then
    if not oldest then return drop("sender") end
    table.remove(r.list, oldest)
  end
  if not makeRoom() then return drop("full") end
  local id = newId()
  if not id then return drop("full") end
  r.list[#r.list + 1] = { id = id, rem = q.rem, dir = "in", peer = peer, rid = q.rid, qty = q.qty, name = q.name,
    items = q.items, note = q.note, status = "open", at = stamp(), upd = stamp(), new = true, me = me }
  st.stats.recv = st.stats.recv + 1
  if ns.Plan and ns.Plan.RequestNames and #q.items > 0 then
    local ids = {}
    for _, it in ipairs(q.items) do ids[#ids + 1] = it.id end
    pcall(ns.Plan.RequestNames, ids)
  end
  notify()
end

local function onR(sender, channel, text)
  local peer = short(sender)
  if channel ~= "WHISPER" then return drop("channel") end
  if Requests.IsBlocked(peer) then return drop("block") end
  local u = U()
  local f = u.split(text, ":")
  local id, code = f[2], f[3]
  if #f ~= 3 or type(id) ~= "string" or #id < 4 or #id > 8 or not id:match("^[0-9a-z]+$")
    or not (code == "A" or code == "X" or DECLINE[code]) then
    return drop("bad")
  end
  local me = curMe()
  for _, e in ipairs(DB().list) do
    -- v0.16.1 (W4): nur eigene Einträge dieses Chars; R nur vom echten Empfänger (Name genau gleich, kein Aufweichen)
    if e.dir == "out" and e.id == id and e.peer == peer and visible(e, me) then
      local ok = false
      if code == "A" and (e.status == "open" or e.status == "undelivered") then e.status, ok = "accepted", true
      elseif code == "X" and (e.status == "open" or e.status == "undelivered" or e.status == "accepted") then e.status, ok = "done", true
      elseif DECLINE[code] and (e.status == "open" or e.status == "undelivered" or e.status == "accepted") then
        e.status, e.reason, ok = "declined", DECLINE[code], true
      end
      if not ok then st.stats.respIgnored = st.stats.respIgnored + 1 return end
      e.upd, e.new = stamp(), true
      st.stats.resp = st.stats.resp + 1
      notify()
      return
    end
  end
  st.stats.respIgnored = st.stats.respIgnored + 1
end

function Requests.OnMessage(sender, channel, text)
  if type(text) ~= "string" then return end
  if text:sub(1, 1) == "Q" then onQ(sender, channel, text) else onR(sender, channel, text) end
end

-- ---------------------------------------------------------------- Aufräumen (stündlich aus Sync.Cleanup)
function Requests.Cleanup()
  local r, t = DB(), stamp()
  for _, e in ipairs(r.list) do
    if t - e.at > EXPIRE and (e.status == "open" or e.status == "accepted" or e.status == "undelivered"
      or e.status == "done" or e.status == "declined") then
      -- v0.16.2: auch erledigte/abgelehnte laufen ab; eine vorgemerkte Antwort geht dann nicht mehr raus
      e.status, e.upd = "expired", t
      e.replyPending = nil
    end
  end
  local c = clock()
  for k, list in pairs(st.rin) do
    local keep = {}
    for _, at in ipairs(list) do if c - at < HOUR then keep[#keep + 1] = at end end
    if #keep == 0 then st.rin[k] = nil else st.rin[k] = keep end
  end
  notify()
end

-- Restzeit bis zum Ablauf in Tagen (aufgerundet), nur für offene Einträge
function Requests.DaysLeft(e)
  local left = EXPIRE - (stamp() - (e.at or 0))
  return math.max(0, math.ceil(left / 86400))
end

-- ---------------------------------------------------------------- Debug (nie Namen oder Texte)
function Requests.DebugLines()
  local o, i = Requests.Counts("out"), Requests.Counts("in")
  local d = st.drops
  local peers = ns.Sync and ns.Sync.ReqPeerCount and ns.Sync.ReqPeerCount() or 0
  return {
    string.format("Anfragen (Addon): %s | ausgehend %d (offen %d, angenommen %d, erledigt %d, abgelehnt %d, abgelaufen %d) | eingehend %d (offen %d, angenommen %d, erledigt %d, abgelehnt %d, abgelaufen %d)",
      Requests.Enabled() and "an" or "aus", o.all, o.open, o.accepted, o.done, o.declined, o.expired,
      i.all, i.open, i.accepted, i.done, i.declined, i.expired),
    string.format("Anfragen verworfen: Rate %d, Sperre %d, ungültig %d, Duplikat %d, aus %d, voll %d, Kanal %d, Sender-Limit %d, Absender-Platz %d | Antworten %d (ignoriert %d) | Wiederholungen %d | nicht gesendet %d, nachgesendet %d, Hello %d | Peers mit REQ %d | gesperrt %d",
      d.rate, d.block, d.bad, d.dup, d.off, d.full, d.channel, d.sendlimit, d.sender, st.stats.resp, st.stats.respIgnored,
      st.stats.retried, st.stats.notsent, st.stats.flushed, st.stats.announced, peers, #DB().blocked),
  }
end
