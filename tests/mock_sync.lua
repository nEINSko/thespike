-- Mock-Lauf Gildensync: mehrere simulierte Clients (A, B, ...) im selben Lua-Zustand.
-- Jeder Client hat eigenen Namespace (ns), eigene SavedVariables und eigene Fake-API; vor jedem Aufruf
-- werden die globalen Werte (TheSpikeDB, UnitName, ChatThrottleLib, ...) auf den Client umgeschaltet.
-- Ein Fake-Netz verbindet die Clients (GUILD = an alle, WHISPER = an das Ziel).
local ROOT = ROOT_DIR
local fails, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1 print("FAIL: " .. msg) end
end

-- ---------------------------------------------------------------- Fake-Welt
local function newFrame()
  local f = { _scripts = {} }
  function f:SetScript(n, fn) self._scripts[n] = fn end
  function f:GetScript(n) return self._scripts[n] end
  function f:GetWidth() return 100 end
  function f:GetHeight() return 100 end
  function f:GetCenter() return 500, 400 end
  function f:IsShown() return self._shown and true or false end
  function f:GetText() return self._text or "" end
  function f:SetText(t) self._text = t end
  return setmetatable(f, { __index = function(_, k)
    if type(k) == "string" and k:match("^%u") then return function(self) return self end end
  end })
end
function CreateFrame() return newFrame() end
UIParent, Minimap, GameTooltip = newFrame(), newFrame(), newFrame()
SlashCmdList, UISpecialFrames, CHAT = {}, {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT + 1] = m end }
RAID_CLASS_COLORS = {}
function GetRealmName() return "" end -- Realm leer: Fallback "Forever"
function UnitClass() return "Mage", "MAGE" end
function UnitRace() return "Human", "Human" end
function UnitLevel() return 60 end
function GetAddOnMetadata() return "0.4.0" end
function GetBuildInfo() return "1.60.1", "71619", "x", 16001 end
function GetCursorPosition() return 600, 500 end
function GetSpellInfo(id) return "Zauber" .. id end
date, time = os.date, os.time
issecretvalue = function(v) return v == "GEHEIM" end

local toc = {}
for line in io.lines(ROOT .. "/" .. TOC) do
  if line:match("%.lua%s*$") then toc[#toc + 1] = (line:gsub("\\", "/"):gsub("%s+$", "")) end
end
local function loadfile_(rel, ns)
  local f = assert(io.open(ROOT .. "/" .. rel, "rb"))
  local src = f:read("a") f:close()
  local chunk, err = _G.load(src, "@" .. rel)
  assert(chunk, err)
  return chunk("TheSpike", ns)
end

local net, clients, byName = {}, {}, {}
local ROSTER = { "Anna", "Berta", "Spammer", "Carl", "Zed" }
local cur

local function enter(c)
  cur = c
  _G.TheSpikeDB = c.db
  _G.UnitName = function() return c.name end
  _G.GetGuildInfo = function() return c.guild end
  _G.IsInGuild = function() return c.guild ~= nil end
  _G.ChatThrottleLib = c.ctl
  _G.C_ChatInfo = c.api
  _G.GetNumGuildMembers = function() return #ROSTER end
  _G.GetGuildRosterInfo = function(i)
    local n = ROSTER[i]
    return n and (n .. "-Forever"), "Mitglied", 1, 60, "Mage", "Zone", "", "", n == "Anna" or n == "Berta" or n == "Klausi Combat" or n == "Dingo Tx"
  end
end
local function on(c, fn, ...)
  enter(c)
  local r = table.pack(pcall(fn, ...))
  c.db = _G.TheSpikeDB
  if not r[1] then check(false, c.name .. ": Fehler " .. tostring(r[2])) return nil end
  return table.unpack(r, 2, r.n)
end

local function newClient(name, opts)
  opts = opts or {}
  local c = { name = name, guild = "VALORANT", regs = {}, direct = {} }
  c.api = {
    RegisterAddonMessagePrefix = function(p) c.regs[p] = true return true end,
    SendAddonMessage = function(prefix, text, chan, target)
      c.direct[#c.direct + 1] = { t = c.ns.Comm.Now(), text = text }
      return 0
    end,
  }
  if not opts.noCtl then
    c.ctl = { SendAddonMessage = function(_, prio, prefix, text, chan, target)
      check(#prefix + 1 + #text <= 255, "Nachricht <= 255 Zeichen (" .. #text .. ")")
      check(#prefix <= 16, "Prefix <= 16 Zeichen")
      check(chan == "GUILD" or chan == "WHISPER", "Kanal GUILD/WHISPER")
      c.sent = (c.sent or 0) + 1
      net[#net + 1] = { from = c, prefix = prefix, text = text, chan = chan, target = target }
    end }
  end
  c.ns = {}
  enter(c)
  for _, rel in ipairs(toc) do
    local ok, err = pcall(loadfile_, rel, c.ns)
    check(ok, name .. ": laden " .. rel .. ": " .. tostring(err))
  end
  c.ns.frame._scripts.OnEvent(c.ns.frame, "ADDON_LOADED", "TheSpike")
  c.db = _G.TheSpikeDB
  c.slash = SlashCmdList.THESPIKE
  c.ns.Comm.rand = function(lo) return lo end -- deterministisch: kürzeste Verzögerung, immer Responder
  if not opts.isolated then clients[#clients + 1] = c byName[name] = c end
  return c
end
local function fireEv(c, ev, ...)
  local args = table.pack(...)
  on(c, function() c.ns.frame._scripts.OnEvent(c.ns.frame, ev, table.unpack(args, 1, args.n)) end)
end
local function inject(c, chan, sender, text)
  fireEv(c, "CHAT_MSG_ADDON", "TheSpike", text, chan, sender)
end

local function deliver()
  while #net > 0 do
    local batch = net
    net = {}
    for _, m in ipairs(batch) do
      local sender = m.from.name .. "-Forever"
      if m.chan == "GUILD" then
        for _, c in ipairs(clients) do if c.guild then inject(c, "GUILD", sender, m.text) end end
      else
        local t = byName[(m.target or ""):match("^([^%-]+)") or ""]
        if t then inject(t, "WHISPER", sender, m.text) end
      end
    end
  end
end
local function run(seconds, dt)
  dt = dt or 0.5
  for _ = 1, math.floor(seconds / dt) do
    for _, c in ipairs(clients) do on(c, c.ns.Comm.Tick, dt) end
    deliver()
  end
end
local function guildOf(c)
  local gt = c.db and c.db.guild and c.db.guild.VALORANT
  return gt or {}
end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

-- ---------------------------------------------------------------- Aufbau
local A, B = newClient("Anna"), newClient("Berta")
check(A.ns.Sync and A.ns.Comm, "Sync und Comm geladen")
check(count(A.db.guild) == 0, "db.guild existiert (leer)")
fireEv(A, "PLAYER_ENTERING_WORLD") fireEv(B, "PLAYER_ENTERING_WORLD")
check(A.regs.TheSpike and B.regs.TheSpike, "Prefix registriert")

-- A hat Daten (Berufe + viele Rezepte), B nur seinen leeren Char
on(A, function()
  local ch = A.ns.GetChar(true)
  ch.professions = { { name = "Schneiderei", skill = 300, max = 300 }, { name = "Verzauberkunst", skill = 150, max = 225 } }
  local r1, r2, id = {}, {}, 1000
  for i = 1, 300 do id = id + (i * 37) % 500 + 1 r1[id] = "Rezept " .. id end
  for i = 1, 40 do r2[20000 + i * 7] = "Verz " .. i end
  ch.recipes = { Schneiderei = r1, Verzauberkunst = r2 }
  ch.updated = os.time()
  A.r1count = 300
end)
on(B, function() local ch = B.ns.GetChar(true) ch.professions = {} ch.recipes = {} end)

run(60)
local ba = guildOf(B)["Forever-Anna"]
check(ba ~= nil, "B hat Anna nach dem Austausch")
check(ba and ba.from == "Anna" and ba.level == 60 and ba.class == "MAGE", "B: Felder von Anna (from/level/class)")
check(ba and #ba.professions == 2, "B: 2 Berufe von Anna")
check(ba and #ba.rids.Schneiderei == 300 and #ba.rids.Verzauberkunst == 40, "B: alle Rezept-IDs angekommen")
check(guildOf(A)["Forever-Berta"] ~= nil, "A hat Berta (beide Richtungen)")
check(guildOf(A)["Forever-Anna"] == nil and guildOf(B)["Forever-Berta"] == nil, "kein Selbst-Echo in db.guild")
check(A.ns.Sync.stats.echo > 0, "Selbst-Echo wird erkannt und ignoriert")
check(B.ns.Sync.stats.requests >= 1 and A.ns.Sync.stats.served >= 1, "G-Anfrage und Auslieferung gezählt")
check(A.db.chars["Forever-Anna"] and not A.db.chars["Forever-Berta"], "db.chars bleibt eigen")

-- GetAllChars, UI, Suche auf B
local all = on(B, B.ns.GetAllChars)
local own, guild = 0, 0
for _, e in ipairs(all) do if e.source == "own" then own = own + 1 elseif e.source == "guild" then guild = guild + 1 end end
check(own == 1 and guild == 1, "GetAllChars: 1 own + 1 guild, ist " .. own .. "/" .. guild)
local rows = on(B, B.ns.UI.CharRows)
local found
for _, r in ipairs(rows) do if r.entry.source == "guild" then found = r end end
check(found and #found.cols == 5 and found.cols[5] == "Gilde", "Zeile fremder Char: Quelle Gilde")
check(found and found.cols[4]:find("gerade") or found.cols[4]:find("vor"), "Alter in Zeile")
local idx = on(B, B.ns.BuildRecipeIndex)
local hits = on(B, B.ns.SearchRecipes, idx, "Zauber10")
local viaGuild = false
for _, g in ipairs(hits or {}) do for _, ch in ipairs(g.chars) do if ch.entry.source == "guild" then viaGuild = true end end end
check(viaGuild, "Rezeptsuche findet Rezepte fremder Chars")
on(B, B.slash, "sync") on(B, B.slash, "debug")
local txt = table.concat(CHAT, "\n")
check(txt:find("Abgleich an.-%d+ Mitglied", 1) and txt:find("mit The Spike", 1, true), "/spike sync zeigt Statuszeile")
check(txt:find("registriert: ja"), "/spike debug: Prefix registriert")
check(on(B, B.ns.Sync.StatusLine):find("Abgleich"), "StatusLine")
check(on(B, B.ns.Sync.FormatAge, os.time() - 7200):find("2 Std"), "Alter vor 2 Std.")

-- ---------------------------------------------------------------- Änderung bei A, ohne Änderung kein Verkehr
local sentBefore = A.sent
run(120)
check(A.sent == sentBefore, "ohne Änderung sendet A nichts (Prüfsumme gleich): " .. tostring(A.sent - sentBefore))
on(A, function()
  local ch = A.ns.GetChar(true)
  ch.recipes.Schneiderei[99999] = "Neues Rezept"
  ch.level = 61
  ch.updated = os.time() + 10
end)
run(90)
local ba2 = guildOf(B)["Forever-Anna"]
check(ba2 and #ba2.rids.Schneiderei == 301 and ba2.level == 61, "Änderung bei A kommt bei B an")
check(ba2 and ba2.stamp > ba.stamp, "Stempel wurde größer")

-- ---------------------------------------------------------------- Ungültiges, Fremdes, Spam
local before = count(guildOf(B))
local errs = #B.ns.Comm.errors
local function rej() local n = 0 for _, v in pairs(B.ns.Sync.rejects) do n = n + v end return n end
local r0 = rej()
inject(B, "GUILD", "Anna-Forever", string.rep("x", 300))
check(rej() == r0 + 1, "übergroße Nachricht verworfen")
inject(B, "GUILD", "Anna-Forever", "Z:neuer Typ aus der Zukunft")
check(rej() == r0 + 1, "unbekannter Typ still ignoriert")
inject(B, "GUILD", "Anna-Forever", "S:foo:bar:baz")
check(B.ns.Sync.rejects["S-Eintrag ungültig"], "S mit Müll verworfen")
inject(B, "GUILD", "Anna-Forever", "S:" .. string.rep("Forever-X:1700000000:deadbeef,", 40))
check(B.ns.Sync.rejects["Länge"], "übergroße S-Liste verworfen")
inject(B, "WHISPER", "Fremder-Forever", "H:1:0.4.0")
check(B.ns.Sync.rejects["Whisper von Nichtmitglied"], "Whisper von Nichtmitglied verworfen")
inject(B, "WHISPER", "Anna-Forever", "D:Forever-Mallory:1700000000:deadbeef:1/1:v1~C^MAGE^Human^1^")
check(B.ns.Sync.rejects["D unaufgefordert"], "unaufgeforderte Daten verworfen")
inject(B, "GUILD", "Anna-Forever", "GEHEIM")
check(B.ns.Sync.rejects["geheim"], "geheimer Wert wird nicht verarbeitet")
inject(B, "SAY", "Anna-Forever", "H:1:0.4.0")
check(B.ns.Sync.rejects["Kanal"], "falscher Kanal verworfen")
inject(B, "GUILD", "Berta-Forever", "H:1:0.4.0")
check(B.ns.Sync.stats.echo >= 1, "Echo von B an B ignoriert")
inject(B, "GUILD", "Anna-Forever", "H:abc:" .. string.rep("v", 40))
check(B.ns.Sync.rejects["H ungültig"], "ungültiges Hello verworfen")
-- Parser direkt: Code/Escapes/Zahlen
for _, bad in ipairs({
  "v1~C^MAGE^Human^60^G~R^Kochen^zzzzzzzzz", "v1~C^MAGE^Human^999^G", "v1~C^MAGE^Human^60^|cffff0000x",
  "v1~P^Kochen^1^1", "v2~C^MAGE^Human^60^G", "v1~C^MAGE^Human^60^G~P^Kochen^a^b",
  "v1~C^MAGE^Human^60^G~P^Kochen^1^1~R^Kochen^0", "v1~C^MAGE^Human^60^G~R^Nix^1",
  "os.execute('x')", "v1~C^MAGE^Human^60^G~P^" .. string.rep("n", 41) .. "^1^1",
}) do
  local ok = on(B, B.ns.Sync.Parse, bad)
  check(ok == nil, "Parse verwirft: " .. bad:sub(1, 40))
end
local okSet = on(B, B.ns.Sync.Parse, "v1~C^MAGE^Human^60^G~X^neuer^Typ~P^Kochen^1^1")
check(okSet and okSet.level == 60, "Parse ignoriert unbekannten Record-Typ")
do -- zu viele Rezepte je Beruf
  local ids = {} for i = 1, 900 do ids[i] = "1" end
  local bigp = "v1~C^MAGE^Human^60^G~P^Kochen^1^1~R^Kochen^" .. table.concat(ids, ",")
  check(on(B, B.ns.Sync.Parse, bigp) == nil, "Parse: mehr als 800 Rezepte je Beruf verworfen")
end
check(count(guildOf(B)) == before and #B.ns.Comm.errors == errs, "ungültige Nachrichten ändern nichts, keine Fehler")

-- Spam: Rate-Limit je Absender (Comm-Uhr steht still)
local rl0 = B.ns.Sync.rejects["Rate-Limit"] or 0
for _ = 1, 100 do inject(B, "GUILD", "Spammer-Forever", "H:1:0.4.0") end
check((B.ns.Sync.rejects["Rate-Limit"] or 0) - rl0 >= 50, "Rate-Limit greift bei Spam: " .. ((B.ns.Sync.rejects["Rate-Limit"] or 0) - rl0))

-- Teilnachrichten: falsche Reihenfolge, Lücke, Doppelte, falsche Summe
local function mkset(n)
  local ids = {} for i = 1, n do ids[i] = 500 + i * 3 end
  return { class = "PRIEST", race = "Human", level = 30, guild = "VALORANT",
    professions = { { name = "Kochen", skill = 10, max = 75 } }, rids = { Kochen = ids } }
end
local function chunks(owner, stamp, sum, payload, size)
  local n = math.ceil(#payload / size)
  local out = {}
  for i = 1, n do out[i] = string.format("D:%s:%d:%s:%d/%d:%s", owner, stamp, sum, i, n, payload:sub((i - 1) * size + 1, i * size)) end
  return out
end
local function expect(c, owner, from, stamp)
  c.ns.Sync.state.pending[owner] = { from = from, stamp = stamp, t = c.ns.Comm.Now() }
end
local S = B.ns.Sync
local pl = S.Serialize(mkset(120))
local sm = S.Checksum(pl)
local stamp = os.time()
local cs = chunks("Forever-Carl", stamp, sm, pl, 60)
check(#cs >= 4, "Testdaten ergeben mehrere Stücke: " .. #cs)
expect(B, "Forever-Carl", "Anna", stamp)
for i = #cs, 1, -1 do inject(B, "WHISPER", "Anna-Forever", cs[i]) if i == 2 then inject(B, "WHISPER", "Anna-Forever", cs[2]) end end
check(guildOf(B)["Forever-Carl"] and #guildOf(B)["Forever-Carl"].rids.Kochen == 120, "Stücke in umgekehrter Reihenfolge (mit Doppeltem) ergeben Set")
-- Lücke
local cs2 = chunks("Forever-Dora", stamp, sm, pl, 60)
expect(B, "Forever-Dora", "Anna", stamp)
for i = 1, #cs2 do if i ~= 3 then inject(B, "WHISPER", "Anna-Forever", cs2[i]) end end
check(guildOf(B)["Forever-Dora"] == nil, "Lücke -> nichts gespeichert")
run(100)
check(count(S.state.partial) == 0 and count(S.state.pending) == 0, "Teiltransfer verfällt nach Timeout")
-- falsche Summe
local cs3 = chunks("Forever-Emil", stamp, "deadbeef", pl, 60)
expect(B, "Forever-Emil", "Anna", stamp)
for i = 1, #cs3 do inject(B, "WHISPER", "Anna-Forever", cs3[i]) end
check(guildOf(B)["Forever-Emil"] == nil and S.rejects["Prüfsumme"], "falsche Prüfsumme verworfen")
-- falscher Absender für Stück
local cs4 = chunks("Forever-Fritz", stamp, sm, pl, 60)
expect(B, "Forever-Fritz", "Anna", stamp)
for i = 1, #cs4 do inject(B, "WHISPER", "Carl-Forever", cs4[i]) end
check(guildOf(B)["Forever-Fritz"] == nil, "Stücke von anderem Absender als dem Angefragten verworfen")
-- Ungültige Stücknummern
inject(B, "WHISPER", "Anna-Forever", "D:Forever-Carl:" .. stamp .. ":" .. sm .. ":5/2:abc")
inject(B, "WHISPER", "Anna-Forever", "D:Forever-Carl:" .. stamp .. ":" .. sm .. ":0/2:abc")
inject(B, "WHISPER", "Anna-Forever", "D:Forever-Carl:99999999999999:" .. sm .. ":1/2:abc")
check(#B.ns.Comm.errors == errs, "defekte D-Nachrichten verursachen keine Fehler")
-- eigener Char darf nicht überschrieben werden
expect(B, "Forever-Berta", "Anna", stamp)
for _, m in ipairs(chunks("Forever-Berta", stamp, sm, pl, 60)) do inject(B, "WHISPER", "Anna-Forever", m) end
check(guildOf(B)["Forever-Berta"] == nil, "fremde Daten überschreiben eigenen Char nie")

-- Protokollversion 2: kein Antwortverkehr, Hello wird gemerkt
local sent0 = B.sent or 0
inject(B, "GUILD", "Carl-Forever", "H:2:9.9.9")
run(15)
check((B.sent or 0) == sent0, "Hello neuerer Protokollversion bleibt unbeantwortet")
check(B.ns.Sync.state.peers.Carl and B.ns.Sync.state.peers.Carl.proto == 2, "Peer mit Protokoll 2 vermerkt")

-- Schalter aus: nichts angenommen
on(B, B.ns.Sync.SetEnabled, false)
local peersBefore = count(S.state.peers)
inject(B, "GUILD", "Neu-Forever", "H:1:0.4.0")
check(count(S.state.peers) == peersBefore, "Sync aus: Nachricht ignoriert")
on(B, B.ns.Sync.SetEnabled, true)
check(B.ns.Sync.Enabled() and B.db.settings.syncEnabled == true, "Sync wieder an")

-- Aufräumen: 30 Tage ohne Update, nicht im Roster
local gtB = guildOf(B)
local old = os.time() - 40 * 86400
local function oldEntry(from) return { class = "MAGE", race = "Human", level = 5, guild = "", professions = {}, rids = {}, stamp = old, got = old, sum = "00000000", from = from } end
gtB["Forever-Verlassen"] = oldEntry("Niemand")
gtB["Forever-Spammer"] = oldEntry("Niemand") -- Besitzer steht im Roster -> bleibt
gtB["Forever-Neu"] = oldEntry("Niemand") gtB["Forever-Neu"].got = os.time() gtB["Forever-Neu"].stamp = os.time()
on(B, B.ns.Sync.UpdateRoster, true)
local removed = on(B, B.ns.Sync.Cleanup)
check(gtB["Forever-Verlassen"] == nil and removed >= 1, "Ausgetretenes Mitglied nach 30 Tagen gelöscht")
check(gtB["Forever-Spammer"] ~= nil and gtB["Forever-Neu"] ~= nil, "Mitglied im Roster / frischer Eintrag bleibt")
-- Roster leer -> nie löschen
local savedRoster = B.ns.Sync.roster.count
B.ns.Sync.roster.count = 0
gtB["Forever-Verlassen2"] = oldEntry("Niemand")
on(B, B.ns.Sync.Cleanup)
check(gtB["Forever-Verlassen2"] ~= nil, "ohne verlässliches Roster wird nichts gelöscht")
B.ns.Sync.roster.count = savedRoster

-- Online-Status aus dem Roster
check(on(B, B.ns.Sync.IsOnline, "Anna") == true and on(B, B.ns.Sync.IsOnline, "Zed") == false, "Online-Status aus Roster")

-- ---------------------------------------------------------------- Selbst-Erkennung (v0.5.1)
local K = newClient("Klausi Combat", { isolated = true })
fireEv(K, "PLAYER_ENTERING_WORLD")
local function selfOf(sender) return on(K, K.ns.IsSelfName, sender) end
check(selfOf("Klausi Combat") == true, "Selbst: Name mit Leerzeichen")
check(selfOf("Klausi Combat-Forever") == true, "Selbst: mit Realm-Anhang")
check(selfOf("Klausi  Combat") == true, "Selbst: Doppelleerzeichen")
check(selfOf("klausi combat-Forever") == true, "Selbst: Kleinschreibung")
check(selfOf("Anna Test") == false and selfOf("Anna") == false, "Fremder Spieler: kein Selbst")
check(selfOf("") == false and selfOf(nil) == false, "leerer Name: kein Selbst")
_G.UnitFullName = function() return "Zweitname", "Forever" end
check(selfOf("Zweitname-Forever") == true, "Selbst: UnitFullName")
_G.UnitFullName = nil
local ech0 = K.ns.Sync.stats.echo
inject(K, "GUILD", "Klausi Combat", "H:1:0.5.0")
inject(K, "GUILD", "Klausi Combat-Forever", "H:1:0.5.0")
inject(K, "WHISPER", "Klausi  Combat", "S:Forever-Anna:1700000000:deadbeef")
check(on(K, K.ns.Sync.PeerCount) == 0, "Eigenes Echo: Peers 0")
check(K.ns.Sync.stats.echo == ech0 + 3, "Eigenes Echo wird gezählt (3)")
inject(K, "GUILD", "Anna-Forever", "H:1:0.5.0")
K.ns.Sync.state.peers["Klausi Combat"] = { ver = "0.4.3", proto = 1 }
check(on(K, K.ns.Sync.PeerCount) == 1, "PeerCount zählt nur Fremde (Anna)")
check(on(K, K.ns.Sync.PurgeSelfPeers) == 1 and K.ns.Sync.state.peers["Klausi Combat"] == nil, "Selbst-Peer entfernt")
local dbg = table.concat(on(K, K.ns.Sync.DebugLines), "\n")
check(dbg:find("Peers: 1", 1, true) ~= nil, "Debug: Peers 1")
local r1, why = on(K, K.ns.Comm.Send, "WHISPER", "Klausi Combat-Forever", "H:1:0.5.0:r", "NORMAL")
local r2 = on(K, K.ns.Comm.Send, "WHISPER", "Klausi Combat", "H:1:0.5.0:r", "NORMAL")
check(r1 == false and why == "Selbst" and r2 == false, "Selbstflüstern abgelehnt")
check(on(K, K.ns.Comm.QueueLength) == 0, "Selbstflüstern: nichts in der Queue")
check(on(K, K.ns.Comm.Send, "WHISPER", "Anna-Forever", "H:1:0.5.0:r", "NORMAL") == true, "Flüstern an Fremde geht")
local nlog = 0 for _, e in ipairs(K.ns.logRing) do if e.text:find("Selbst%-Erkennung") then nlog = nlog + 1 end end
check(nlog >= 1 and nlog <= 3, "Selbst-Erkennung im Log, max. 3 Zeilen (" .. nlog .. ")")

-- ---------------------------------------------------------------- Throttling ohne ChatThrottleLib
local T = newClient("Tom", { noCtl = true, isolated = true })
fireEv(T, "PLAYER_ENTERING_WORLD")
check(on(T, T.ns.Comm.SendMode) == "C_ChatInfo", "Fallback ohne ChatThrottleLib: C_ChatInfo")
on(T, function() for i = 1, 60 do T.ns.Comm.Send("GUILD", nil, "H:1:t" .. i, "BULK") end end)
check(on(T, T.ns.Comm.QueueLength) >= 60, "Queue nimmt 60 Nachrichten")
on(T, T.ns.Comm.Tick, 0.1)
check(#T.direct <= 10 and #T.direct >= 10, "Burst: genau 10 in der ersten Sekunde, ist " .. #T.direct)
for _ = 1, 49 do on(T, T.ns.Comm.Tick, 0.1) end -- bis t = 5 s
check(#T.direct <= 10 + 5, "danach 1/s: nach 5 s höchstens 15, ist " .. #T.direct)
check(#T.direct >= 14, "danach 1/s: nach 5 s mindestens 14, ist " .. #T.direct)
-- zu lange Nachricht wird abgelehnt statt gesendet
check(on(T, T.ns.Comm.Send, "GUILD", nil, string.rep("a", 300), "NORMAL") == false, "zu lange Nachricht abgelehnt")
-- Drosselung des Clients (Antwort 'throttled') -> Wiederholung
T.api.SendAddonMessage = function() T.thr = (T.thr or 0) + 1 return 3 end
for _ = 1, 100 do on(T, T.ns.Comm.Tick, 0.1) end
check(T.thr and T.thr >= 1 and T.thr < 20, "Drosselantwort: wenige Wiederholungen statt Dauerfeuer: " .. tostring(T.thr))

-- ---------------------------------------------------------------- v0.8.5: Senden pausiert bei Chat-Sperre
do
  local SECRET = {}
  local function lockClient(nm, api)
    local L = newClient(nm, { noCtl = true, isolated = true })
    fireEv(L, "PLAYER_ENTERING_WORLD")
    L.api.InChatMessagingLockdown = api
    on(L, function() for i = 1, 5 do L.ns.Comm.Send("GUILD", nil, "H:1:p" .. i, "NORMAL") end end)
    return L
  end
  local function ticks(L, n) for _ = 1, n do on(L, L.ns.Comm.Tick, 0.1) end end

  local A = lockClient("LockA", nil)
  local qa = on(A, A.ns.Comm.QueueLength)
  ticks(A, 3)
  check(qa >= 5 and #A.direct >= 5 and on(A, A.ns.Comm.QueueLength) == 0, "0.8.5(a): API fehlt -> sendet wie bisher (" .. #A.direct .. ")")

  local state = true
  local B = lockClient("LockB", function() return state end)
  local qb = on(B, B.ns.Comm.QueueLength)
  local b0 = #B.direct
  ticks(B, 30)
  local qb2 = on(B, B.ns.Comm.QueueLength)
  check(#B.direct == b0 and qb2 >= qb, "0.8.5(b): Sperre true -> nichts gesendet, Queue bleibt erhalten (" .. qb .. " -> " .. qb2 .. ", Sync-Timer dürfen nachlegen)")
  check(B.ns.Comm.stats.retried == 0 and B.ns.Comm.stats.dropped == 0 and B.ns.Comm.stats.failed == 0 and (B.ns.Comm.stats.paused or 0) >= 30, "0.8.5(b): keine Retries/Verluste, paused gezählt: " .. tostring(B.ns.Comm.stats.paused))
  local nl = 0 for _, e in ipairs(B.ns.logRing) do if e.text:find("Senden pausiert", 1, true) then nl = nl + 1 end end
  check(nl == 1, "0.8.5(b): nur eine Logzeile beim Wechsel (" .. nl .. ")")
  state = false
  ticks(B, 3)
  check(#B.direct >= b0 + qb2 and on(B, B.ns.Comm.QueueLength) == 0, "0.8.5(c): Sperre false -> Queue abgearbeitet (" .. (#B.direct - b0) .. " von " .. qb2 .. ")")

  local D = lockClient("LockD", function() error("kaputt") end)
  ticks(D, 3)
  check(#D.direct >= 5 and on(D, D.ns.Comm.QueueLength) == 0 and #D.ns.Comm.errors == 0, "0.8.5(d): API wirft Fehler -> sendet, kein Fehler")

  local oldSecret = _G.issecretvalue
  _G.issecretvalue = function(v) return v == SECRET end
  local E = lockClient("LockE", function() return SECRET end)
  local qe = on(E, E.ns.Comm.QueueLength)
  ticks(E, 10)
  _G.issecretvalue = oldSecret
  check(#E.direct == 0 and on(E, E.ns.Comm.QueueLength) == qe and #E.ns.Comm.errors == 0, "0.8.5(e): Secret -> gesperrt, kein Fehler")
  check(oldSecret ~= nil and _G.issecretvalue == oldSecret, "0.8.6(F4): issecretvalue-Mock nach dem Test wiederhergestellt")
end

-- ---------------------------------------------------------------- v0.8.6: Fristen, Sperre, Ausschalten, Roster
do
  local function mkc(nm, noCtl)
    local c = newClient(nm, { noCtl = noCtl, isolated = true })
    fireEv(c, "PLAYER_ENTERING_WORLD")
    c.lock = false
    c.api.InChatMessagingLockdown = function() return c.lock end
    return c
  end
  local function tk(c, n, dt) for _ = 1, n do on(c, c.ns.Comm.Tick, dt or 0.1) end end
  local function out(c) return c.noctl and #c.direct or (c.sent or 0) end
  local function gSent(c) local n = 0 for _, m in ipairs(net) do if m.from == c and m.text:sub(1, 2) == "G:" then n = n + 1 end end return n end
  local pl6 = S.Serialize(mkset(120))
  local sum6 = S.Checksum(pl6)
  local stamp6 = os.time()

  -- A: Transfer über 90 s, jedes Stück innerhalb der Frist
  do
    local c = mkc("TransA", true)
    local cs6 = chunks("Forever-Dora", stamp6, sum6, pl6, 60)
    on(c, function() c.ns.Sync.state.pending["Forever-Dora"] = { from = "Anna", stamp = stamp6, t = c.ns.Comm.Now() } end)
    for i = 1, #cs6 do
      inject(c, "WHISPER", "Anna-Forever", cs6[i])
      if i < #cs6 then tk(c, 1, 40) end
    end
    local g = c.db.guild and c.db.guild.VALORANT or {}
    check(#cs6 >= 3 and g["Forever-Dora"] ~= nil, "0.8.6(A): Transfer über 90 s kommt an (Stücke " .. #cs6 .. ")")
    check(not c.ns.Sync.rejects["D unaufgefordert"], "0.8.6(A): kein 'D unaufgefordert' bei langem Transfer")
    -- ohne weitere Stücke verfällt die Anfrage weiterhin nach 90 s
    on(c, function() c.ns.Sync.state.pending["Forever-Emma"] = { from = "Anna", stamp = stamp6, t = c.ns.Comm.Now() } end)
    tk(c, 1, 95)
    check(c.ns.Sync.state.pending["Forever-Emma"] == nil, "0.8.6(A): ohne Stücke verfällt die Anfrage nach 90 s")
  end

  -- B: lange Sperre, Anfrage erst nach dem Entsperren; Set kommt an
  for _, noCtl in ipairs({ true, false }) do
    local tag = noCtl and "ohne CTL" or "mit CTL"
    local c = mkc(noCtl and "TransB1" or "TransB2", noCtl)
    c.noctl = noCtl
    tk(c, 1, 12) -- Hello-Timer, Roster
    net = {}
    local base = out(c)
    c.lock = true
    inject(c, "GUILD", "Anna-Forever", "S:Forever-Dora:" .. stamp6 .. ":" .. sum6)
    tk(c, 4, 60) -- 240 s gesperrt
    check(out(c) == base and gSent(c) == 0 and count(c.ns.Sync.state.pending) == 0, "0.8.6(B " .. tag .. "): bei Sperre keine Anfrage, nichts gesendet")
    check(#c.ns.Sync.state.want == 1, "0.8.6(B " .. tag .. "): Wunsch bleibt vorgemerkt")
    c.lock = false
    tk(c, 12, 0.5)
    local pend = c.ns.Sync.state.pending["Forever-Dora"]
    check(pend ~= nil and (noCtl or gSent(c) == 1), "0.8.6(B " .. tag .. "): nach dem Entsperren geht G raus")
    for i, m in ipairs(chunks("Forever-Dora", stamp6, sum6, pl6, 60)) do inject(c, "WHISPER", "Anna-Forever", m) end
    check(c.db.guild and c.db.guild.VALORANT and c.db.guild.VALORANT["Forever-Dora"] ~= nil, "0.8.6(B " .. tag .. "): Set kommt nach langer Sperre an")
    check(not c.ns.Sync.rejects["D unaufgefordert"], "0.8.6(B " .. tag .. "): kein 'D unaufgefordert'")
  end

  -- B: Frist zählt erst ab Versand; während der Sperre angehaltene Frist; veraltete G verworfen
  do
    local c = mkc("TransB3", true)
    tk(c, 1, 12)
    local D0 = #c.direct
    c.lock = true
    on(c, function() c.ns.Comm.Send("WHISPER", "Anna-Forever", "G:Forever-Alt", "NORMAL") end)
    tk(c, 3, 60)
    c.lock = false
    local dr0 = c.ns.Comm.stats.dropped
    tk(c, 3)
    local gs = 0 for i = D0 + 1, #c.direct do if c.direct[i].text:sub(1, 2) == "G:" then gs = gs + 1 end end
    check(gs == 0 and c.ns.Comm.stats.dropped == dr0 + 1, "0.8.6(B): veraltetes G (>90 s in der Queue) wird verworfen statt gesendet")
    c.lock = true
    tk(c, 2, 5)
    on(c, function() c.ns.Comm.Send("WHISPER", "Anna-Forever", "G:Forever-Neu", "NORMAL") end)
    tk(c, 2, 5)
    c.lock = false
    local d1 = #c.direct
    tk(c, 3)
    local fresh = 0 for i = d1 + 1, #c.direct do if c.direct[i].text == "G:Forever-Neu" then fresh = fresh + 1 end end
    check(fresh == 1, "0.8.6(B): frisches G nach kurzer Sperre wird gesendet")
    -- laufender Transfer: Sperre zählt nicht zur Frist
    local cs6 = chunks("Forever-Dora", stamp6, sum6, pl6, 60)
    on(c, function() c.ns.Sync.state.pending["Forever-Dora"] = { from = "Anna", stamp = stamp6, t = c.ns.Comm.Now() } end)
    inject(c, "WHISPER", "Anna-Forever", cs6[1])
    c.lock = true
    tk(c, 3, 60)
    c.lock = false
    tk(c, 1, 1)
    check(c.ns.Sync.state.pending["Forever-Dora"] ~= nil, "0.8.6(B): Sperre zählt nicht zur Frist eines laufenden Transfers")
  end

  -- F1/F3: viele wartende Nachrichten nach langer Sperre: höchstens 10 sofort, dann 1/s
  for _, noCtl in ipairs({ true, false }) do
    local tag = noCtl and "ohne CTL" or "mit CTL"
    local c = mkc(noCtl and "TransF1" or "TransF3", noCtl)
    c.noctl = noCtl
    tk(c, 1, 12)
    c.lock = true
    on(c, function() for i = 1, 40 do c.ns.Comm.Send("GUILD", nil, "H:1:w" .. i, "BULK") end end)
    tk(c, 4, 60)
    local b = out(c)
    c.lock = false
    tk(c, 1, 0.1)
    local n1 = out(c) - b
    check(n1 >= 1 and n1 <= 10, "0.8.6(F " .. tag .. "): nach Sperre höchstens 10 sofort, ist " .. n1)
    tk(c, 50, 0.1) -- 5 s
    local n2 = out(c) - b
    check(n2 <= 10 + 6 and n2 >= 10 + 3, "0.8.6(F " .. tag .. "): danach 1/s (nach 5 s: " .. n2 .. ")")
    check(c.ns.Comm.stats.retried == 0, "0.8.6(F " .. tag .. "): keine Wiederholungen")
  end

  -- D: Ausschalten leert die Queue, nichts wird mehr gesendet
  for _, noCtl in ipairs({ true, false }) do
    local tag = noCtl and "ohne CTL" or "mit CTL"
    local c = mkc(noCtl and "TransD1" or "TransD2", noCtl)
    c.noctl = noCtl
    tk(c, 1, 12)
    c.lock = true
    on(c, function() for i = 1, 30 do c.ns.Comm.Send("GUILD", nil, "H:1:q" .. i, "NORMAL") end end)
    check(on(c, c.ns.Comm.QueueLength) >= 30, "0.8.6(D " .. tag .. "): Queue gefüllt")
    on(c, c.ns.Sync.SetEnabled, false)
    check(on(c, c.ns.Comm.QueueLength) == 0, "0.8.6(D " .. tag .. "): nach dem Ausschalten Queue 0")
    c.lock = false
    local b = out(c)
    tk(c, 80, 0.1)
    check(out(c) == b, "0.8.6(D " .. tag .. "): nach dem Ausschalten wird nichts gesendet (" .. (out(c) - b) .. ")")
    on(c, c.ns.Sync.SetEnabled, true)
  end

  -- E: paused zählt nur Ticks mit wartender Queue
  do
    local c = mkc("TransE", true)
    c.lock = true
    tk(c, 20)
    local p0 = c.ns.Comm.stats.paused
    on(c, function() c.ns.Comm.Clear() end)
    tk(c, 30)
    check(c.ns.Comm.stats.paused == p0, "0.8.6(E): leere Queue bei Sperre zählt nicht als pausiert")
    on(c, function() c.ns.Comm.Send("GUILD", nil, "H:1:e", "NORMAL") end)
    tk(c, 10)
    check(c.ns.Comm.stats.paused - p0 >= 10, "0.8.6(E): wartende Queue zählt")
    check(table.concat(on(c, c.ns.Sync.DebugLines), "\n"):find("pausiert %d+"), "0.8.6(E): Debug zeigt 'pausiert N'")
  end

  -- H: Roster leer = unbekannt: Whisper zurückstellen, nach Roster-Update annehmen
  do
    local saved = {}
    for i, v in ipairs(ROSTER) do saved[i] = v end
    for i = #ROSTER, 1, -1 do ROSTER[i] = nil end
    local c = mkc("TransH", true)
    check(c.ns.Sync.roster.count == 0, "0.8.6(H): Roster beim Start leer")
    inject(c, "WHISPER", "Muqq-Forever", "H:1:0.4.0")
    check(not c.ns.Sync.rejects["Whisper von Nichtmitglied"] and c.ns.Sync.state.peers.Muqq == nil, "0.8.6(H): Whisper bei leerem Roster nicht verworfen, zurückgestellt")
    for i, v in ipairs(saved) do ROSTER[i] = v end
    ROSTER[#ROSTER + 1] = "Muqq"
    tk(c, 1, 11)
    on(c, c.ns.Sync.UpdateRoster, false)
    check(c.ns.Sync.state.peers.Muqq ~= nil and not c.ns.Sync.rejects["Whisper von Nichtmitglied"], "0.8.6(H): nach Roster-Update angenommen")
    check(#c.ns.Sync.state.deferred == 0, "0.8.6(H): Rückstellung geleert")
    -- Roster geladen, Name fehlt: weiterhin verworfen
    inject(c, "WHISPER", "Fremder-Forever", "H:1:0.4.0")
    check(c.ns.Sync.rejects["Whisper von Nichtmitglied"] == 1, "0.8.6(H): bei geladenem Roster wird ein Nichtmitglied verworfen")
    -- Roster bleibt leer: nach 30 s verworfen
    for i = #ROSTER, 1, -1 do ROSTER[i] = nil end
    local c2 = mkc("TransH2", true)
    inject(c2, "WHISPER", "Muqq-Forever", "H:1:0.4.0")
    tk(c2, 1, 40)
    check(c2.ns.Sync.rejects["Whisper von Nichtmitglied"] == 1 and #c2.ns.Sync.state.deferred == 0, "0.8.6(H): bleibt das Roster leer, wird nach 30 s verworfen")
    for i = #ROSTER, 1, -1 do ROSTER[i] = nil end
    for i, v in ipairs(saved) do ROSTER[i] = v end
  end

  -- ------------------------------------------------------------ v0.8.7
  local function directs(c, pfx, from) local n = 0 for i = (from or 0) + 1, #c.direct do if c.direct[i].text:sub(1, #pfx) == pfx then n = n + 1 end end return n end
  local function withRoster(list, fn)
    local saved = {}
    for i, v in ipairs(ROSTER) do saved[i] = v end
    for i = #ROSTER, 1, -1 do ROSTER[i] = nil end
    for i, v in ipairs(list) do ROSTER[i] = v end
    fn(saved)
    for i = #ROSTER, 1, -1 do ROSTER[i] = nil end
    for i, v in ipairs(saved) do ROSTER[i] = v end
  end

  -- 1) leerer Roster-Aufbau drosselt den nächsten nicht
  for _, how in ipairs({ "Ereignis", "Aufräumtick" }) do
    withRoster({}, function(saved)
      local c = mkc("TransR" .. how, true)
      check(c.ns.Sync.roster.count == 0, "0.8.7(1 " .. how .. "): Roster leer")
      inject(c, "WHISPER", "Muqq-Forever", "H:1:0.4.0")
      check(#c.ns.Sync.state.deferred == 1, "0.8.7(1 " .. how .. "): Whisper zurückgestellt")
      for i, v in ipairs(saved) do ROSTER[i] = v end
      ROSTER[#ROSTER + 1] = "Muqq"
      if how == "Ereignis" then
        tk(c, 1, 3)
        on(c, c.ns.Sync.UpdateRoster, false)
      else
        tk(c, 3, 1)
      end
      check(c.ns.Sync.roster.count > 0 and c.ns.Sync.state.peers.Muqq ~= nil and #c.ns.Sync.state.deferred == 0,
        "0.8.7(1 " .. how .. "): nach 3 s mit Namen angenommen, ohne 11-s-Wartezeit")
      check(not c.ns.Sync.rejects["Whisper von Nichtmitglied"], "0.8.7(1 " .. how .. "): nicht verworfen")
      -- gefülltes Roster drosselt weiterhin
      local b = c.ns.Sync.roster.built
      tk(c, 1, 2)
      on(c, c.ns.Sync.UpdateRoster, false)
      check(c.ns.Sync.roster.built == b, "0.8.7(1 " .. how .. "): gefülltes Roster wird weiter höchstens alle 10 s gebaut")
    end)
  end

  -- 6c) volle Rückstellliste (20): der 21. wird verworfen, die 20 davor bleiben und werden angenommen
  withRoster({}, function(saved)
    local c = mkc("TransR20", true)
    local names = {}
    for i = 1, 21 do names[i] = string.format("Mem%02d", i) end
    for i = 1, 21 do inject(c, "WHISPER", names[i] .. "-Forever", "H:1:0.4.0") end
    local d = c.ns.Sync.state.deferred
    check(#d == 20 and d[1].sender == "Mem01-Forever" and d[20].sender == "Mem20-Forever", "0.8.7(6c): Liste hält die ersten 20")
    check(c.ns.Sync.rejects["Whisper von Nichtmitglied"] == 1, "0.8.7(6c): der 21. wird verworfen (1 Zähler)")
    for i = 1, 20 do ROSTER[i] = names[i] end
    tk(c, 2, 1)
    local n = 0 for i = 1, 20 do if c.ns.Sync.state.peers[names[i]] then n = n + 1 end end
    check(n == 20 and c.ns.Sync.state.peers[names[21]] == nil and #c.ns.Sync.state.deferred == 0, "0.8.7(6c): 20 angenommen, Nr. 21 nicht (" .. n .. ")")
  end)

  -- 2/6a) D wartet wegen voller Queue >90 s, Sperre nur kurz: D bleibt
  do
    local c = mkc("TransD1", true)
    c.noctl = true
    tk(c, 1, 12)
    local D0 = #c.direct
    on(c, function()
      for i = 1, 200 do c.ns.Comm.Send("WHISPER", "Anna-Forever", "D:Forever-Dora:1:00000000:" .. i .. "/200:x", "BULK") end
    end)
    tk(c, 1, 100)
    local waiting = on(c, c.ns.Comm.QueueLength)
    check(waiting > 50, "0.8.7(2): Queue wartet länger als 90 s (" .. waiting .. ")")
    local dr0 = c.ns.Comm.stats.dropped
    c.lock = true
    tk(c, 1, 1)
    c.lock = false
    tk(c, 1, 1)
    check(c.ns.Comm.stats.dropped == dr0 and on(c, c.ns.Comm.QueueLength) >= waiting - 10, "0.8.7(2): kurze Sperre verwirft wartende D nicht (verworfen " .. (c.ns.Comm.stats.dropped - dr0) .. ")")
    -- lange Sperre (>90 s) verwirft D weiterhin
    c.lock = true
    tk(c, 3, 50)
    c.lock = false
    tk(c, 1, 1)
    check(on(c, c.ns.Comm.QueueLength) == 0 and c.ns.Comm.stats.dropped > dr0, "0.8.7(2): nach Sperre über 90 s werden D verworfen")
  end

  -- 2/6d) G über PumpRequests: onSent setzt die Frist, onDrop merkt den Wunsch einmalig neu vor
  do
    local c = mkc("TransG1", true)
    c.noctl = true
    tk(c, 1, 12)
    local D0 = #c.direct
    inject(c, "GUILD", "Anna-Forever", "S:Forever-Dora:" .. stamp6 .. ":" .. sum6)
    local S7 = c.ns.Sync
    check(#S7.state.want == 1, "0.8.7(6d): Wunsch vorgemerkt")
    on(c, S7.PumpRequests)
    local pend = S7.state.pending["Forever-Dora"]
    check(pend and pend.unsent == true, "0.8.7(6d): vor dem Versand unsent")
    tk(c, 3, 1)
    check(S7.state.pending["Forever-Dora"] == pend and pend.unsent == nil and directs(c, "G:Forever-Dora", D0) == 1, "0.8.7(6d): onSent gelaufen, G gesendet")
    -- zweiter Besitzer: G wartet in der Queue, Sperre >90 s -> verworfen -> einmal neu vorgemerkt
    inject(c, "GUILD", "Anna-Forever", "S:Forever-Emma:" .. stamp6 .. ":" .. sum6)
    c.lock = false
    on(c, S7.PumpRequests)
    local pe = S7.state.pending["Forever-Emma"]
    check(pe ~= nil, "0.8.7(2): zweite Anfrage eingereiht")
    c.lock = true
    tk(c, 1, 100)
    local g0 = directs(c, "G:Forever-Emma")
    c.lock = false
    tk(c, 1, 0.1)
    check(S7.state.pending["Forever-Emma"] ~= pe, "0.8.7(2): verworfenes G räumt die Anfrage")
    check((S7.state.requeued or {})["Forever-Emma\1" .. stamp6] ~= nil, "0.8.7(2): Wiederholungsversuch vermerkt")
    on(c, S7.PumpRequests)
    local pe2 = S7.state.pending["Forever-Emma"]
    check(pe2 ~= nil and pe2 ~= pe, "0.8.7(2): Wunsch einmal neu gestellt")
    c.lock = true
    tk(c, 1, 100)
    c.lock = false
    tk(c, 1, 0.1)
    check(S7.state.pending["Forever-Emma"] == nil and S7.state.wantBy["Forever-Emma"] == nil and #S7.state.want == 0, "0.8.7(2): zweites Verwerfen: kein weiterer Versuch")
  end

  -- 6b) neuerer Stempel trotz st.replaced kommt durch, gleicher/älterer nicht
  do
    local c = mkc("TransRp", true)
    tk(c, 1, 12)
    local S7 = c.ns.Sync
    S7.state.replaced["Forever-Dora"] = stamp6 - 100
    inject(c, "GUILD", "Anna-Forever", "S:Forever-Dora:" .. (stamp6 - 100) .. ":" .. sum6)
    check(S7.state.wantBy["Forever-Dora"] == nil, "0.8.7(6b): gleicher Stempel wie ersetzt wird nicht angefordert")
    inject(c, "GUILD", "Anna-Forever", "S:Forever-Dora:" .. stamp6 .. ":" .. sum6)
    check(S7.state.wantBy["Forever-Dora"] ~= nil and S7.state.wantBy["Forever-Dora"].stamp == stamp6, "0.8.7(6b): neuerer Stempel kommt trotz replaced durch")
  end

  -- 5) doppelte Stücke verlängern die Frist nicht; Gesamtdauer je Transfer begrenzt
  do
    local c = mkc("TransDup", true)
    local cs7 = chunks("Forever-Dora", stamp6, sum6, pl6, 60)
    on(c, function() c.ns.Sync.state.pending["Forever-Dora"] = { from = "Anna", stamp = stamp6, t = c.ns.Comm.Now() } end)
    inject(c, "WHISPER", "Anna-Forever", cs7[1])
    tk(c, 1, 50)
    inject(c, "WHISPER", "Anna-Forever", cs7[1])
    tk(c, 1, 50)
    check(c.ns.Sync.state.pending["Forever-Dora"] == nil, "0.8.7(5): doppeltes Stück verlängert die Frist nicht (Anfrage nach 100 s frei)")
    local small = chunks("Forever-Emma", stamp6, sum6, pl6, 10)
    check(#small > 9 and #small <= 90, "0.8.7(5): genug kleine Stücke (" .. #small .. ")")
    on(c, function() c.ns.Sync.state.pending["Forever-Emma"] = { from = "Anna", stamp = stamp6, t = c.ns.Comm.Now() } end)
    for i = 1, 9 do
      inject(c, "WHISPER", "Anna-Forever", small[i])
      tk(c, 1, 80)
    end
    inject(c, "WHISPER", "Anna-Forever", small[10])
    check(c.ns.Sync.state.pending["Forever-Emma"] == nil and c.ns.Sync.rejects["Transfer zu lang"] == 1, "0.8.7(5): Transfer über 10 Minuten wird abgebrochen")
  end
end

-- ---------------------------------------------------------------- v0.5.3: voller Charname, Online-Status
do
  local saved = {}
  for i, v in ipairs(ROSTER) do saved[i] = v end
  local function setRoster(list) for i = #ROSTER, 1, -1 do ROSTER[i] = nil end for i, v in ipairs(list) do ROSTER[i] = v end end
  setRoster({ "Klausi Combat", "Klausi Heal", "Dingo Tx", "Anna" })
  local K = newClient("Klausi", { isolated = true })
  fireEv(K, "PLAYER_ENTERING_WORLD")
  check(on(K, K.ns.CharKey) == "Forever-Klausi Combat", "voller Name: Schlüssel " .. tostring(on(K, K.ns.CharKey)))
  -- Migration: alter Vorname-Schlüssel -> voller Name (eindeutig)
  on(K, function()
    local db = _G.TheSpikeDB
    db.chars["Forever-Klausi Combat"] = nil
    db.chars["Forever-Klausi"] = { class = "MAGE", professions = {}, recipes = { Schneiderei = { [5] = "X" } }, updated = os.time() }
    K.ns.migratedKey = nil
    K.ns.RefreshChar()
    check(db.chars["Forever-Klausi"] == nil and db.chars["Forever-Klausi Combat"] and db.chars["Forever-Klausi Combat"].recipes.Schneiderei[5] == "X",
      "Migration Forever-Klausi -> Forever-Klausi Combat")
    -- fremder Eintrag mit gleichem Vornamen: nicht verschmelzen, markieren, nach 7 Tagen verwerfen
    db.chars["Forever-Klausi"] = { class = "PRIEST", professions = {}, recipes = {}, updated = os.time() - 8 * 86400 }
    K.ns.migratedKey = nil
    K.ns.GetChar(false)
    check(db.chars["Forever-Klausi"] and db.chars["Forever-Klausi"].legacy == true, "unklarer alter Schlüssel markiert (legacy)")
    check(K.ns.IsSelfName("Klausi Combat") == true, "Sender 'Klausi Combat' = Selbst")
    check(K.ns.IsSelfName("Klausi Heal-Forever") == false, "Sender 'Klausi Heal' = fremd")
    K.ns.CleanLegacyChars()
    check(db.chars["Forever-Klausi"] and db.chars["Forever-Klausi"].legacySince, "legacy: Ablauf zählt ab Markierung")
    db.chars["Forever-Klausi"].legacySince = os.time() - 8 * 86400
    K.ns.CleanLegacyChars()
    check(db.chars["Forever-Klausi"] == nil, "legacy nach 7 Tagen verworfen")
  end)
  -- Leerzeichen im Owner-Feld: Sync tauscht beide Klausi-Chars ohne Überschreiben
  local D = newClient("Dingo", { isolated = true })
  local owners = {}
  on(K, function()
    local db = _G.TheSpikeDB
    db.chars["Forever-Klausi Heal"] = { class = "PRIEST", level = 60, professions = { { name = "Schneiderei", skill = 10, max = 300 } }, recipes = { Schneiderei = { [7] = "Heal-Rezept" } }, updated = os.time() }
    K.ns.Sync.RefreshOwn()
  end)
  local ents = on(K, function() return K.ns.Sync.GuildEntries and K.ns.Sync.GuildEntries() end)
  check(on(K, function() return K.ns.Sync.OnlineState("Dingo Tx") end) == true, "Roster: 'Dingo Tx' online (voller Name)")
  check(on(K, function() return K.ns.Sync.OnlineState("Dingo") end) == true, "Vorname-Fallback bei genau einem Treffer")
  check(on(K, function() return K.ns.Sync.OnlineState("Klausi") end) == nil, "Vorname mehrdeutig (Combat/Heal): unbekannt, nicht offline")
  check(on(K, function() return K.ns.Sync.OnlineState("Klausi Combat") end) == true, "Klausi Combat eindeutig online")
  check(on(K, function() return K.ns.Sync.OnlineState("Klausi Heal") end) == false, "Klausi Heal laut Roster offline")
  check(on(K, function() return K.ns.Sync.OnlineState("Niemand Fremd") end) == false, "nicht im verlässlichen Roster: offline")
  on(K, function() K.ns.Sync.roster.at = nil end)
  check(on(K, function() return K.ns.Sync.OnlineState("Niemand Fremd") end) == nil, "Roster unzuverlässig: unbekannt (nil)")
  check(on(K, function() return K.ns.Sync.OnlineState("Klausi Combat") end) == true, "bekannter Name bleibt online")
  -- Protokoll: Owner mit Leerzeichen wird akzeptiert, Trenner nicht
  local ser = on(K, function()
    local ok1 = K.ns.Sync.Serialize and true
    return ok1
  end)
  check(ser, "Serialize vorhanden")
  setRoster(saved)
end

-- ---------------------------------------------------------------- v0.5.5: Echo alter Schlüssel verwerfen
do
  local saved = {}
  for i, v in ipairs(ROSTER) do saved[i] = v end
  local function setRoster(list) for i = #ROSTER, 1, -1 do ROSTER[i] = nil end for i, v in ipairs(list) do ROSTER[i] = v end end
  setRoster({ "Klausi Combat", "Klausi Heal", "Dingo Tx", "Anna" })
  local K = newClient("Klausi", { isolated = true })
  fireEv(K, "PLAYER_ENTERING_WORLD")
  local S = K.ns.Sync
  local db
  on(K, function()
    db = _G.TheSpikeDB
    for k in pairs(db.chars) do db.chars[k] = nil end
    db.chars["Forever-Klausi Combat"] = { class = "WARRIOR", level = 42, professions = { { name = "Schneiderei", skill = 10, max = 300 } }, recipes = {}, updated = os.time() }
  end)
  local gt = on(K, function() return K.db.guild and K.db.guild[S.GuildName()] or nil end)
  local function mk(class, level, profs)
    local ps = {}
    for i, p in ipairs(profs) do ps[i] = { name = p, skill = 10, max = 300 } end
    return { class = class, race = "Human", level = level, guild = "", professions = ps, rids = { [profs[1]] = { 11, 12 } } }
  end
  local function ingest(owner, set, sender)
    local pl = S.Serialize(set)
    return on(K, S.Ingest, owner, os.time(), S.Checksum(pl), pl, sender or "Dingo Tx-Forever")
  end
  local function held() return on(K, function() return K.db.guild and K.db.guild[S.GuildName()] or {} end) end
  check(ingest("Forever-Klausi", mk("WARRIOR", 42, { "Schneiderei" })) == false and held()["Forever-Klausi"] == nil, "Echo (alter Vorname, gleiche Klasse/Level) verworfen")
  local logged = false
  for _, e in ipairs(K.ns.logRing) do if e.text:find("Echo eines eigenen Chars (alter Schlüssel) von Dingo Tx verworfen: Forever-Klausi", 1, true) then logged = true end end
  check(logged, "Echo wird mit INFO geloggt")
  check(ingest("Forever-Klausi Heal", mk("PRIEST", 42, { "Kochen" })) == true and held()["Forever-Klausi Heal"], "Klausi Heal (Key mit Leerzeichen) normal gespeichert")
  check(ingest("Forever-Klausi", mk("MAGE", 30, { "Kochen" }), "Zed-Forever") == true and held()["Forever-Klausi"], "fremder Forever-Klausi (MAGE) gespeichert")
  -- S:-Angebot für Echo wird nicht angefordert (nur wenn Klasse nicht prüfbar -> Vornamen-Schlüssel eines eigenen Chars)
  S.state.want, S.state.wantBy = {}, {}
  inject(K, "GUILD", "Dingo Tx-Forever", "S:Forever-Dingo:" .. os.time() .. ":deadbeef")
  inject(K, "GUILD", "Dingo Tx-Forever", "S:Forever-Klausi:" .. os.time() .. ":deadbeef")
  check(S.state.wantBy["Forever-Klausi"] == nil, "S: Angebot Forever-Klausi wird nicht per G: angefordert")
  check(S.state.wantBy["Forever-Dingo"] ~= nil, "S: anderes Angebot wird angefordert")
  -- Anzeige und Zählung: MAGE-Klausi bleibt (nicht eigen), Echo-Fall getrennt prüfen
  on(K, function()
    local g = K.db.guild[S.GuildName()]
    g["Forever-Klausi"] = { class = "WARRIOR", race = "Human", level = 42, guild = "", professions = { { name = "Schneiderei", skill = 10, max = 300 } },
      rids = { Schneiderei = { 1 } }, stamp = os.time(), sum = "abcdef12", from = "Dingo Tx", got = os.time() }
  end)
  local function keys() local t = {} for _, e in ipairs(on(K, K.ns.GetAllChars)) do t[e.key] = e.source end return t end
  local ks = keys()
  check(ks["Forever-Klausi"] == nil and ks["Forever-Klausi Combat"] == "own" and ks["Forever-Klausi Heal"] == "guild", "GetAllChars blendet Echo aus")
  check(S.GuildCount() == 1, "GuildCount ohne Echo: " .. S.GuildCount())
  -- Start/Roster-Update entfernt gespeicherten Echo-Eintrag
  check(held()["Forever-Klausi"] ~= nil, "Echo-Eintrag liegt vor dem Aufräumen in der DB")
  check(on(K, S.PurgeEchoes) == 1 and held()["Forever-Klausi"] == nil, "PurgeEchoes entfernt gespeicherten Echo-Eintrag")
  check(held()["Forever-Klausi Heal"] ~= nil, "Klausi Heal bleibt")
  -- Statuszeile: eigene + Gilde, Singular/Plural
  S.state.peers = { ["Dingo Tx"] = { heard = os.time() } }
  S.state.lastExchange = os.time() - 90
  local line = on(K, S.StatusLine)
  check(line == "Abgleich an · 1 Mitglied mit The Spike · zuletzt vor 1 Min.", "Statuszeile 1 Mitglied/2 Chars: " .. tostring(line))
  on(K, function() K.db.chars["Forever-Klausi Zweit"] = { class = "MAGE", level = 5, professions = {}, recipes = {}, updated = os.time() } end)
  S.state.peers["Anna"] = { heard = os.time() }
  line = on(K, S.StatusLine)
  check(line:find("2 Mitglieder mit The Spike", 1, true), "Statuszeile Plural: " .. tostring(line))
  on(K, function() K.db.chars["Forever-Klausi Zweit"] = nil K.db.guild[S.GuildName()]["Forever-Klausi Heal"] = nil end)
  S.state.peers["Anna"] = nil
  check(on(K, S.StatusLine):find("1 Mitglied", 1, true), "Statuszeile 1 Mitglied")
  S.state.lastExchange = nil
  check(on(K, S.StatusLine):find("zuletzt", 1, true) == nil, "ohne Austausch kein 'zuletzt'")

  -- Dingo-DB: altes Vornamen-Set eines ANDEREN Spielers neben dem neuen Set mit Zusatz
  local function setOf(class, level, prof, from, owner)
    return { class = class, race = "Human", level = level, guild = "", professions = { { name = prof, skill = 10, max = 300 } },
      rids = { [prof] = { 1, 2, 3 } }, stamp = os.time(), sum = "abcdef12", from = from, got = os.time(), _o = owner }
  end
  on(K, function()
    for k in pairs(K.db.chars) do K.db.chars[k] = nil end
    local g = K.db.guild[S.GuildName()]
    for k in pairs(g) do g[k] = nil end
    g["Forever-Zed"] = setOf("MAGE", 20, "Kochen", "Zed")
    g["Forever-Zed Combat"] = setOf("MAGE", 20, "Kochen", "Zed")
  end)
  check(S.GuildCount() == 1, "Dingo-DB: Fremde Sets zählt nur eines: " .. S.GuildCount())
  local n = 0 for _, e in ipairs(on(K, S.GuildEntries)) do if e.key:find("Zed", 1, true) then n = n + 1 end end
  check(n == 1, "Dingo-DB: Anzeige zeigt Zed nur einmal: " .. n)
  check(on(K, S.MergeOldSets) == 1 and held()["Forever-Zed"] == nil and held()["Forever-Zed Combat"] ~= nil, "Dingo-DB: Aufräumen behält nur das neue Set")
  local mlog = false
  for _, e in ipairs(K.ns.logRing) do if e.text:find("Altes Fremd-Set zusammengeführt: Forever-Zed -> Forever-Zed Combat", 1, true) then mlog = true end end
  check(mlog, "Dingo-DB: Log-Zeile zum Zusammenführen")
  -- gleicher Absender, andere Klasse/Level: ebenfalls zusammengeführt
  on(K, function() K.db.guild[S.GuildName()]["Forever-Zed"] = setOf("PRIEST", 5, "Alchemie", "Zed") end)
  check(on(K, S.MergeOldSets) == 0 and held()["Forever-Zed"] ~= nil and held()["Forever-Zed Combat"] ~= nil, "0.8.6(C): gleicher Überbringer, andere Klasse/Level/Berufe: beide bleiben")
  -- gleicher Überbringer, gleiche Klasse und Level: weiterhin zusammengeführt
  on(K, function() K.db.guild[S.GuildName()]["Forever-Zed"] = setOf("MAGE", 20, "Alchemie", "Zed") end)
  check(on(K, S.MergeOldSets) == 1 and held()["Forever-Zed"] == nil, "gleiche Klasse und Level: altes Set zusammengeführt")
  -- das ersetzte Set wird bei erneuter Ankündigung nicht noch einmal angefordert
  S.state.want, S.state.wantBy = {}, {}
  inject(K, "GUILD", "Zed-Forever", "S:Forever-Zed:" .. (os.time() - 5) .. ":deadbeef")
  check(S.state.wantBy["Forever-Zed"] == nil, "0.8.6(C): ersetzter Schlüssel wird in S nicht erneut angefordert")
  on(K, function() K.db.guild[S.GuildName()]["Forever-Zed"] = setOf("PRIEST", 5, "Alchemie", "Anna") end)
  -- echte Zwillingsnamen (andere Klasse, anderer Absender): beide bleiben
  on(K, function() K.db.guild[S.GuildName()]["Forever-Zed"] = setOf("PRIEST", 5, "Alchemie", "Anna") end)
  check(on(K, S.MergeOldSets) == 0 and held()["Forever-Zed"] ~= nil and held()["Forever-Zed Combat"] ~= nil, "Zwillingsnamen bleiben beide")
  check(S.GuildCount() == 2, "Zwillingsnamen: beide gezählt")
  -- zwei Kandidaten: nicht anfassen
  on(K, function() local g = K.db.guild[S.GuildName()] g["Forever-Zed Heal"] = setOf("PRIEST", 5, "Alchemie", "Anna") g["Forever-Zed Alt"] = setOf("PRIEST", 5, "Alchemie", "Anna") end)
  check(on(K, S.MergeOldSets) == 0 and held()["Forever-Zed"] ~= nil, "mehrdeutig: nichts angefasst")
  -- beim Speichern eines neuen Sets
  on(K, function() local g = K.db.guild[S.GuildName()] for k in pairs(g) do g[k] = nil end g["Forever-Uma"] = setOf("ROGUE", 33, "Kochen", "Uma") end)
  check(ingest("Forever-Uma Alt", mk("ROGUE", 33, { "Kochen" }), "Uma-Forever") == true and held()["Forever-Uma"] == nil, "Speichern räumt altes Vornamen-Set auf")
  local dl = table.concat(on(K, S.DebugLines), "\n")
  check(dl:find("Fremdes Set: Forever-Uma Alt | Klasse ROGUE | Level 33 | Rezepte 2 | from Uma", 1, true), "Debug-Log: Abschnitt Fremde Sets")
  setRoster(saved)
end

-- ---------------------------------------------------------------- Update-Hinweis (v0.8.0)
-- Eigene Version im Mock: 0.4.0. Hello kommt über GUILD von Gildenmitgliedern.
do
  local U = newClient("Uwe", { isolated = true })
  fireEv(U, "PLAYER_ENTERING_WORLD")
  local function updChat() local n = 0 for _, m in ipairs(CHAT) do if m:find("Neue Version", 1, true) then n = n + 1 end end return n end
  local function hello(sender, ver) inject(U, "GUILD", sender .. "-Forever", "H:1:" .. ver) end
  local function rec() return U.db.update end
  local UP = U.ns.Update
  check(UP ~= nil, "Update-Modul geladen")

  -- Versionsvergleich
  check(on(U, UP.Compare, "0.10.0", "0.9.0") == 1, "0.10.0 ist neuer als 0.9.0")
  check(on(U, UP.Compare, "0.9.0", "0.10.0") == -1, "0.9.0 ist älter als 0.10.0")
  check(on(U, UP.Compare, "v1.0.0", "1.0.0") == 0, "v-Präfix wird ignoriert")
  check(on(U, UP.Compare, "0.8.0-beta", "0.8.0") == 0, "Zusatz wird ignoriert")
  check(on(U, UP.Compare, "1.2.3", "1.2.4") == -1 and on(U, UP.Compare, "2.0.0", "1.99.99") == 1, "Teile numerisch")
  for _, bad in ipairs({ "", "abc", "1.2", "1..2", "1.2.x", "100.0.0", "0.8.0;os", "0.8.0 evil", "99999.0.0", "0.8.0|cffff0000" }) do
    check(on(U, UP.Compare, bad, "0.4.0") == nil, "ungültige Version verworfen: " .. bad)
  end

  -- gleiche / niedrigere / ungültige Version: nichts passiert, kein Chat
  CHAT = {}
  hello("Anna", "0.4.0") hello("Berta", "0.3.9") hello("Carl", "v0.4.0")
  hello("Dora", "abc") hello("Emil", "100.0.0") hello("Fritz", "0.5") hello("Gerd", "0.9.0;x")
  check(rec() == nil, "gleiche/niedrigere/ungültige Version wird nicht gemerkt")
  check(updChat() == 0 and not on(U, UP.Pending), "kein Hinweis ohne neuere Version")

  -- höhere Version: gemerkt, Banner an, genau eine Chatzeile
  CHAT = {}
  hello("Hans", "0.4.1")
  check(rec() and rec().ver == "0.4.1" and rec().from == "Hans", "höhere Version gemerkt (von Hans)")
  check(on(U, UP.Pending) == true, "Banner an bei neuerer Version")
  check(updChat() == 1, "genau eine Chatzeile, ist " .. updChat())
  local line for _, m in ipairs(CHAT) do if m:find("Neue Version", 1, true) then line = m end end
  check(line and line:find("0.4.1", 1, true) and line:find("WowUp", 1, true), "Chatzeile nennt Version und WowUp")
  hello("Hans", "0.4.1") hello("Ida", "0.4.1") fireEv(U, "PLAYER_ENTERING_WORLD")
  check(updChat() == 1, "gleiche Version erneut / Login-Event: weiterhin nur eine Chatzeile, ist " .. updChat())

  -- niedrigere Version überschreibt nicht; 0.10.0 schlägt 0.9.0
  hello("Jan", "0.4.0") hello("Karl", "0.3.0")
  check(rec().ver == "0.4.1", "niedrigere Meldung überschreibt nicht")
  hello("Lena", "0.9.0")
  check(rec().ver == "0.9.0" and rec().from == "Lena", "0.9.0 gemerkt")
  hello("Max", "0.10.0")
  check(rec().ver == "0.10.0", "0.10.0 schlägt 0.9.0")
  hello("Nina", "0.9.5")
  check(rec().ver == "0.10.0", "0.9.5 schlägt 0.10.0 nicht")
  check(updChat() == 3, "je neuer Version eine Chatzeile (0.4.1, 0.9.0, 0.10.0), ist " .. updChat())

  -- Nur echte Sync-Absender: Nichtmitglied per Whisper, falscher Kanal, eigener Name, Sync aus
  inject(U, "WHISPER", "Fremder-Forever", "H:1:5.0.0")
  inject(U, "SAY", "Anna-Forever", "H:1:5.0.0")
  inject(U, "GUILD", "Uwe-Forever", "H:1:5.0.0")
  check(rec().ver == "0.10.0", "Nichtmitglied/falscher Kanal/Selbst werden nicht übernommen")
  on(U, U.ns.Sync.SetEnabled, false)
  hello("Oskar", "7.0.0")
  check(rec().ver == "0.10.0", "Sync aus: keine Übernahme")
  on(U, U.ns.Sync.SetEnabled, true)
  hello("Paul", "99.0.0")
  check(rec().ver == "99.0.0", "Major 99 noch plausibel")
  hello("Rolf", "100.0.0")
  check(rec().ver == "99.0.0", "Major 100 unplausibel verworfen")

  -- Verstanden: Banner aus bis zur nächsten noch neueren Version
  on(U, UP.Dismiss)
  check(on(U, UP.Pending) == false, "Verstanden blendet Banner aus")
  hello("Sven", "98.0.0")
  check(on(U, UP.Pending) == false and rec().ver == "99.0.0", "niedrigere Version: Banner bleibt aus")
  hello("Tom", "99.1.0")
  check(on(U, UP.Pending) == true and rec().ver == "99.1.0", "noch neuere Version: Banner wieder an")

  -- Persistenz: neue Sitzung mit gespeicherter DB (Relog)
  local saved = U.db
  local U2 = newClient("Uwe", { isolated = true })
  U2.db = saved
  fireEv(U2, "ADDON_LOADED", "TheSpike")
  CHAT = {}
  fireEv(U2, "PLAYER_ENTERING_WORLD")
  check(on(U2, U2.ns.Update.Highest) == "99.1.0", "Version überlebt Relog")
  check(updChat() == 1, "nach Relog (neue Sitzung): eine Chatzeile, ist " .. updChat())
  fireEv(U2, "PLAYER_ENTERING_WORLD")
  check(updChat() == 1, "in derselben Sitzung nicht noch einmal")

  -- Einstellung "Update-Hinweis im Chat" aus: keine Chatzeile, Banner bleibt
  local U3 = newClient("Uwe", { isolated = true })
  on(U3, function() U3.ns.Update.SetChat(false) end)
  CHAT = {}
  inject(U3, "GUILD", "Hans-Forever", "H:1:0.4.5")
  fireEv(U3, "PLAYER_ENTERING_WORLD")
  check(updChat() == 0, "Einstellung aus: keine Chatzeile")
  check(on(U3, U3.ns.Update.Pending) == true, "Einstellung aus: Banner bleibt")

  -- Eigene Version inzwischen gleich oder höher: gespeicherte Version wird verworfen
  local U4 = newClient("Uwe", { isolated = true })
  U4.db.update = { ver = "0.4.0", from = "Alt", at = 1700000000 }
  on(U4, U4.ns.Update.Validate)
  check(U4.db.update == nil, "gespeicherte Version == eigene: verworfen")
  U4.db.update = { ver = "0.3.0", from = "Alt", at = 1700000000 }
  fireEv(U4, "PLAYER_ENTERING_WORLD")
  check(U4.db.update == nil, "gespeicherte Version < eigene: beim Start verworfen")
  U4.db.update = { ver = "evil;code", from = "Alt" }
  on(U4, U4.ns.Update.Validate)
  check(U4.db.update == nil, "kaputter gespeicherter Wert verworfen")
  U4.db.update = "kaputt"
  check(on(U4, U4.ns.Update.Highest) == nil and U4.db.update == nil, "falscher Typ verworfen")

  -- Debug-Zeile (DebugLines, Debug-Log, /spike debug)
  check(table.concat(on(U, U.ns.Sync.DebugLines), "\n"):find("Update: eigene 0.4.0 | höchste gesehene 99.1.0 | von Tom", 1, true), "DebugLines: Update-Zeile")
  check(on(U, U.ns.BuildReport):find("Update: eigene 0.4.0 / höchste gesehene 99.1.0 / von Tom", 1, true), "Debug-Log: Update-Zeile")
  CHAT = {} on(U, U.slash, "debug")
  check(table.concat(CHAT, "\n"):find("Update: eigene", 1, true), "/spike debug zeigt Update-Zeile")
  local U5 = newClient("Uwe", { isolated = true })
  check(table.concat(on(U5, U5.ns.Sync.DebugLines), "\n"):find("höchste gesehene keine", 1, true), "Debug: keine gesehene Version")

  -- Sicherheitsgrenze: Absendername wird bereinigt, kein Code aus Nachrichten
  inject(U, "GUILD", "Evil|cffff0000X-Forever", "H:1:99.2.0")
  check(rec().ver == "99.2.0" and not rec().from:find("|", 1, true), "Absendername ohne Farbcodes gespeichert")
  for _, rel in ipairs({ "Update.lua", "UI/UpdateBanner.lua" }) do
    local f = assert(io.open(ROOT .. "/" .. rel, "rb")) local src = f:read("a") f:close()
    check(not src:find("loadstring") and not src:find("[^%w_.]load%s*%(") and not src:find("RunScript") and not src:find("dofile"), rel .. ": kein loadstring/load/RunScript")
  end
end

-- ---------------------------------------------------------------- v0.15.0: Anfragen über das Addon
do
  local function newK(name)
    local c = newClient(name, { isolated = true })
    fireEv(c, "PLAYER_ENTERING_WORLD")
    return c
  end
  local K = newK("Kai")
  local R = K.ns.Requests
  local function rq(fn, ...) return on(K, fn, ...) end
  local function drops() local t = 0 for _, v in pairs(R.state.drops) do t = t + v end return t end
  local function list(dir, f) return rq(R.List, dir, f) end
  local function Q(id, rid, qty, name, items, note) return table.concat({ "Q", id, rid, qty, name, items, note }, ":") end
  local function sendQ(sender, text) inject(K, "WHISPER", sender .. "-Forever", text) end
  net = {}
  CHAT = {}

  -- Migration / kaputte DB
  K.db.requests = nil
  check(rq(function() return #R.List("in") end) == 0 and type(K.db.requests) == "table" and type(K.db.requests.list) == "table" and type(K.db.requests.blocked) == "table", "Migration: db.requests fehlt -> wird angelegt")
  K.db.requests = { list = { "kaputt", { dir = "in", id = "abcd", peer = "X", rid = 5, qty = 1, at = 1, status = "bogus" } }, blocked = { 5, "Ok" } }
  R.state.checked = false
  check(rq(function() return #R.List("in") end) == 0 and #rq(R.Blocked) == 1, "kaputte DB: ungültige Einträge entfernt")
  K.db.requests = "kaputt"
  check(rq(function() return #R.List("in") end) == 0 and type(K.db.requests) == "table", "kaputte DB (falscher Typ): neu angelegt")

  -- Hello mit/ohne REQ
  check(on(K, K.ns.Sync.HelloText, false):find(":REQ$") ~= nil, "Hello meldet REQ (Standard an)")
  rq(R.SetEnabled, false)
  check(on(K, K.ns.Sync.HelloText, false):find("REQ", 1, true) == nil, "Hello ohne REQ bei globaler Sperre")
  rq(R.SetEnabled, true)
  local crafter = { name = "Anna", online = true }
  local reach, why = rq(R.Reach, crafter)
  check(not reach and why == "noaddon", "ohne Hello: Rückfall Flüstern (noaddon)")
  inject(K, "GUILD", "Anna-Forever", "H:1:0.14.0")
  reach, why = rq(R.Reach, crafter)
  check(not reach and why == "noaddon", "Hello ohne REQ: Rückfall Flüstern")
  inject(K, "GUILD", "Anna-Forever", "H:1:0.15.0:REQ")
  check(rq(R.Reach, crafter) == true, "Hello mit REQ: Knopf Addon")
  inject(K, "GUILD", "Anna-Forever", "H:1:0.15.0:r:REQ")
  check(rq(R.Reach, crafter) == true, "Hello mit :r:REQ: REQ erkannt")
  check(not rq(R.Reach, { name = "Anna", online = false }), "offline: kein Addon-Knopf")
  rq(R.Block, "Anna")
  reach, why = rq(R.Reach, crafter)
  check(not reach and why == "blocked", "gesperrt: kein Addon-Knopf")
  rq(R.Unblock, "Anna")
  check(rq(R.Reach, crafter) == true, "entsperrt: Knopf wieder da")

  -- Senden: nur Whisper an Mitglied, Länge, Zutaten
  K.ns.Plan.RecipeItems = function(rid, qty, maxn)
    local out = {}
    for i = 1, 12 do if #out < maxn then out[#out + 1] = { id = 1000 + i, qty = 9999 } end end
    return out
  end
  net = {}
  local g = { id = 4242, name = "Verbessertes Schimmerkraut|cffff0000Rot|r:böse,Name;mit~Zeichen^" }
  local ok, e = rq(R.Send, crafter, g, 3, "Hallo|cffff0000 du|r: ich |Hitem:1|h[X]|h bringe;Zutaten, ok")
  check(ok == true and e.status == "open" and e.dir == "out" and #e.id >= 4, "Senden: Eintrag offen")
  for _ = 1, 6 do on(K, K.ns.Comm.Tick, 0.5) end
  local m
  for _, x in ipairs(net) do if x.text:sub(1, 2) == "Q:" then m = x end end
  check(m and m.chan == "WHISPER" and (m.target or ""):match("^Anna") and #m.text <= 246 and m.text:sub(3, 2 + #e.id) == e.id,
    "Senden: Q als Whisper an den Handwerker, <= 246 Zeichen (" .. tostring(m and m.chan) .. "/" .. tostring(m and m.target) .. ")")
  net = {}  -- Sendeinhalt prüfen über Build
  local text = R.Build("abcd", 4242, 3, g.name, rq(K.ns.Plan.RecipeItems, 1, 1, 8), string.rep("x", 100))
  check(text and #text <= 246 and text:sub(1, 2) == "Q:" and not text:find("[|%c;,]"), "Nachricht <= 246, keine Steuer-/Trennzeichen (" .. tostring(text and #text) .. ")")
  local f = {} for p in (text .. ":"):gmatch("([^:]*):") do f[#f + 1] = p end
  check(#f == 7 and #f[7] <= 60, "7 Felder, Freitext <= 60")
  local _, cnt = f[6]:gsub("~", "~")
  check(cnt + 1 <= 8, "höchstens 8 Zutaten")
  check(R.Build("abcd", 1, 1, string.rep("N", 200), {}, string.rep("T", 200)):len() <= 246, "lange Texte werden gekürzt")
  check(not rq(R.Send, crafter, { id = 0, name = "x" }, 1), "Rezept-ID 0 abgelehnt")
  check(select(2, rq(R.Send, crafter, { id = 5, name = "x" }, 0)) == "qty", "Menge 0 abgelehnt")
  check(select(2, rq(R.Send, crafter, { id = 5, name = "x" }, 100)) == "qty", "Menge 100 abgelehnt")
  check(select(2, rq(R.Send, crafter, g, 1)) == "dup", "Duplikat ausgehend (selbes Rezept) abgelehnt")
  check(select(2, rq(R.Send, { name = "Fremder", online = true }, { id = 6, name = "y" }, 1)) == "noaddon", "Nicht-Mitglied/ohne Hello: kein Senden")

  -- Sender-Limit 10/h (v0.16.1 K7: Echtzeit, bleibt über Reload)
  local base = K.ns.Comm.Now()
  local realTime = time
  local t0 = realTime()
  for i = 1, 9 do local a, b = rq(R.Send, crafter, { id = 100 + i, name = "r" .. i }, 1) check(a == true, "Senden " .. (i + 1) .. " " .. tostring(b)) end
  local ok11, why11 = rq(R.Send, crafter, { id = 200, name = "elf" }, 1)
  check(ok11 == false and why11 == "limit", "11. ausgehende Anfrage pro Stunde abgelehnt")
  check(#K.db.requests.outAt == 10, "Sender-Limit liegt in der DB (10 Zeitstempel)")
  R.state.checked = false -- Reload nachbilden
  check(select(2, rq(R.Send, crafter, { id = 201, name = "reload" }, 1)) == "limit", "Sender-Limit hält über Reload")
  time = function() return t0 - 7200 end -- Uhr ging zurück: Zeitstempel aus der Zukunft zählen als 'jetzt', nicht als alt
  check(select(2, rq(R.Send, crafter, { id = 201, name = "rueck" }, 1)) == "limit", "Uhr rückwärts: Limit bleibt")
  time = function() return t0 + 3700 end
  check(rq(R.Send, crafter, { id = 201, name = "spaeter" }, 1) == true, "nach einer Stunde wieder möglich")
  time = realTime

  -- Statusfluss ausgehend: gesendet -> angenommen -> erledigt, abgelehnt mit Grund
  local out = list("out")
  local mine
  for _, x in ipairs(out) do if x.rid == 4242 then mine = x end end
  check(mine and mine.status == "open", "Status gesendet")
  inject(K, "WHISPER", "Anna-Forever", "R:" .. mine.id .. ":A")
  check(mine.status == "accepted", "angenommen")
  inject(K, "WHISPER", "Anna-Forever", "R:" .. mine.id .. ":X")
  check(mine.status == "done", "erledigt")
  inject(K, "WHISPER", "Anna-Forever", "R:" .. mine.id .. ":D2")
  check(mine.status == "done", "erledigt bleibt erledigt (spätere Antwort ignoriert)")
  local o2
  for _, x in ipairs(out) do if x.rid == 101 then o2 = x end end
  inject(K, "WHISPER", "Anna-Forever", "R:" .. o2.id .. ":D3")
  check(o2.status == "declined" and o2.reason == 3, "abgelehnt mit Grund 'später'")
  local tgt -- Ziel der falschen Antworten: ein noch OFFENER ausgehender Eintrag (sonst wäre "ändert nichts" wertlos)
  for _, x in ipairs(out) do if x.status == "open" then tgt = x break end end
  check(tgt ~= nil, "Spoofing-Test hat einen offenen Eintrag als Ziel")
  local snap = {}
  for _, x in ipairs(out) do snap[x] = x.status end
  inject(K, "WHISPER", "Berta-Forever", "R:" .. tgt.id .. ":A") -- falscher Absender
  inject(K, "WHISPER", "Anna-Forever", "R:zzzz:A")                 -- unbekannte ID
  inject(K, "WHISPER", "Anna-Forever", "R:" .. tgt.id .. ":Q")  -- ungültiger Code
  inject(K, "GUILD", "Anna-Forever", "R:" .. tgt.id .. ":A")    -- falscher Kanal
  -- v0.16.1 (W8): geprüft wird der Eintrag, dem die falschen Antworten galten (out[1]), und alle anderen dazu
  local o1same = tgt.status == snap[tgt]
  local allSame = true
  for _, x in ipairs(out) do if x.status ~= snap[x] then allSame = false end end
  check(o1same and allSame and tgt.status ~= "accepted", "falscher Absender/ID/Code/Kanal ändern nichts (Ziel bleibt " .. tostring(tgt.status) .. ")")
  local o3
  for _, x in ipairs(out) do if x.rid == 102 then o3 = x end end
  check(rq(R.SetDone, o3) == true and o3.status == "done", "Anfrager markiert lokal erledigt (ohne Antwort)")

  -- Empfang: Validierung
  local before = drops()
  local okQ = Q("a1b2", 77, 2, "Kraut", "1001^3~1002^2", "bitte")
  sendQ("Berta", okQ)
  check(#list("in") == 1 and list("in")[1].items[2].qty == 2 and list("in")[1].new == true, "gültige Anfrage gespeichert")
  local bad = {
    Q("a1b2", 78, 0, "K", "", ""), Q("a1b2", 78, 100, "K", "", ""), Q("a1b2", 0, 1, "K", "", ""),
    Q("A!", 78, 1, "K", "", ""), Q("a1b2", 78, 1, "K", "1001^0", ""), Q("a1b2", 78, 1, "K", "abc^1", ""),
    Q("a1b2", 78, 1, "K", "1^1~2^1~3^1~4^1~5^1~6^1~7^1~8^1~9^1", ""), Q("a1b2", 78, 1, string.rep("n", 41), "", ""),
    Q("a1b2", 78, 1, "K", "", string.rep("t", 61)), Q("a1b2", 78, 1, "K|cffff0000", "", ""),
    "Q:a1b2:78:1:K:", "Q:a1b2:78:1:K::t:extra", "Q:a1b2:78:1:K:1^1^1:", "Q:a1b2:78:x:K::",
    Q("a1b2", 78, 1, "K\1", "", ""),
  }
  local n0 = #list("in")
  for _, t in ipairs(bad) do sendQ("Carl", t) end
  check(#list("in") == n0 and drops() - before == #bad, "ungültige Anfragen verworfen und gezählt (" .. (drops() - before) .. "/" .. #bad .. ")")
  local ch0 = R.state.drops.channel
  inject(K, "GUILD", "Berta-Forever", Q("zz99", 90, 1, "K", "", "")) -- falscher Kanal
  check(#list("in") == n0 and R.state.drops.channel == ch0 + 1, "Anfrage über GUILD verworfen (channel=" .. R.state.drops.channel .. ")")
  inject(K, "WHISPER", "Fremder-Forever", Q("zz98", 91, 1, "K", "", ""))
  check(#list("in") == n0, "Anfrage von Nicht-Mitglied verworfen (isMember)")

  -- Duplikat zusammenführen, nicht neu zählen
  local rin = R.state.stats.recv
  sendQ("Berta", Q("c3d4", 77, 5, "Kraut", "1001^9", "neu"))
  check(#list("in") == 1 and list("in")[1].qty == 5 and R.state.stats.recv == rin and R.state.drops.dup == 1, "Duplikat zusammengeführt, nicht neu gezählt")

  -- Rate-Limit Empfänger: 10/h je Absender, 30/h gesamt
  for i = 1, 12 do sendQ("Berta", Q("r" .. string.format("%03d", i), 1000 + i, 1, "K", "", "")) end
  local nB = 0 for _, x in ipairs(list("in")) do if x.peer == "Berta" then nB = nB + 1 end end
  -- v0.16.1 (W5): das Duplikat oben zählt mit: 10 Anfragen in der Stunde = 1 + 1 Duplikat + 8 neue Einträge
  check(nB == 9 and #R.state.rin["Berta"] == 10 and R.state.drops.rate >= 3, "Absender-Limit: höchstens 10 pro Stunde inkl. Duplikat (" .. nB .. ")")
  K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {}
  local senders = { "Anna", "Berta", "Carl", "Zed", "Spammer" }
  local tot = 0
  for i = 1, 40 do sendQ(senders[(i % 5) + 1], Q("t" .. string.format("%03d", i), 2000 + i, 1, "K", "", "")) end
  tot = #list("in")
  check(tot == 30 and R.state.drops.rate > 0, "Gesamt-Limit: höchstens 30 pro Stunde (" .. tot .. ")")
  K.ns.Comm.Now = function() return base + 3700 end
  sendQ("Berta", Q("n001", 3000, 1, "K", "", ""))
  check(#list("in") == 31, "nach einer Stunde wieder Annahme (31 = 30 + 1 neue)")
  K.ns.Comm.Now = function() return base end

  -- Obergrenze 50, älteste erledigte zuerst
  K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {}
  for i = 1, 50 do
    K.db.requests.list[i] = { dir = "in", id = "x" .. string.format("%03d", i), peer = "P" .. i, rid = i, qty = 1, name = "", items = {}, note = "", at = 1000 + i, status = (i == 7 or i == 9) and "done" or "open" }
  end
  sendQ("Anna", Q("fff1", 5000, 1, "K", "", ""))
  local has7, has9 = false, false
  for _, x in ipairs(K.db.requests.list) do if x.rid == 7 then has7 = true end if x.rid == 9 then has9 = true end end
  check(#K.db.requests.list == 50 and not has7 and has9, "Obergrenze 50: älteste erledigte zuerst entfernt")
  K.db.requests.list[#K.db.requests.list].status = "open"
  for _, x in ipairs(K.db.requests.list) do if x.status == "done" then x.status = "open" end end
  local dBefore = R.state.drops.full
  sendQ("Zed", Q("fff2", 5001, 1, "K", "", ""))
  check(#K.db.requests.list == 50 and R.state.drops.full == dBefore + 1, "voll ohne erledigte: neue Anfrage verworfen (" .. #K.db.requests.list .. "/" .. R.state.drops.full .. "/" .. dBefore .. ")")

  -- Ablauf nach 7 Tagen
  K.db.requests.list = {}
  R.state.rin = {} R.state.rinAll = {}
  sendQ("Carl", Q("e001", 6000, 1, "K", "", ""))
  local ent = list("in")[1]
  ent.at = os.time() - 7 * 86400 - 5
  rq(R.Cleanup)
  check(ent.status == "expired", "nach 7 Tagen abgelaufen")
  ent.at = os.time() - 3 * 86400
  ent.status = "open"
  rq(R.Cleanup)
  check(ent.status == "open", "nach 3 Tagen noch offen")

  -- Handwerker: Annehmen / Ablehnen / Erledigt, Antworten per Whisper
  K.db.requests.list = {}
  sendQ("Anna", Q("p001", 7001, 1, "K", "", ""))
  sendQ("Anna", Q("p002", 7002, 1, "K", "", ""))
  local e1, e2 = list("in")[2], list("in")[1]
  if e1.rid ~= 7001 then e1, e2 = e2, e1 end
  net = {}
  for _ = 1, 120 do on(K, K.ns.Comm.Tick, 1) end net = {} -- Warteschlange der Limit-Tests leeren
  check(rq(R.Respond, e1, "accept") == true and e1.status == "accepted", "Annehmen")
  for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end
  local gotA = false
  for _, m in ipairs(net) do if m.text == "R:p001:A" and m.chan == "WHISPER" and #m.text <= 246 then gotA = true end end
  check(gotA, "Antwort A per Whisper (" .. #net .. "/" .. tostring(net[#net] and net[#net].text) .. ")")
  check(rq(R.Respond, e1, "done") == true and e1.status == "done", "Erledigt (Handwerker)")
  check(select(2, rq(R.Respond, e2, "decline", 9)) == "reason", "Grund 9 ungültig")
  check(rq(R.Respond, e2, "decline", 1) == true and e2.status == "declined" and e2.reason == 1, "Ablehnen mit Grund")
  check(select(2, rq(R.Respond, e2, "accept")) == "state", "abgelehnte nicht mehr annehmbar")

  -- Sperre pro Absender
  sendQ("Zed", Q("b001", 8001, 1, "K", "", ""))
  check(#list("in", "open") == 1, "vor Sperre: Zed-Anfrage da")
  rq(R.Block, "Zed")
  local noZed = true for _, x in ipairs(list("in")) do if x.peer == "Zed" then noZed = false end end
  check(noZed, "Sperre entfernt bestehende Einträge")
  for _ = 1, 60 do on(K, K.ns.Comm.Tick, 1) end net = {}
  local dB = R.state.drops.block
  sendQ("Zed", Q("b002", 8002, 1, "K", "", ""))
  for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end
  check(R.state.drops.block == dB + 1 and #net == 0, "gesperrt: still verworfen (" .. R.state.drops.block .. "/" .. dB .. "/" .. #net .. ")")
  for i = 1, 105 do rq(R.Block, "Spieler" .. i) end
  check(#rq(R.Blocked) <= 100, "Sperrliste höchstens 100")
  K.db.requests.blocked = {}

  -- Globale Sperre
  rq(R.SetEnabled, false)
  local dOff = R.state.drops.off
  local nIn = #list("in")
  sendQ("Carl", Q("g001", 9001, 1, "K", "", ""))
  check(#list("in") == nIn and R.state.drops.off == dOff + 1, "globale Sperre: eingehend verworfen und gezählt")
  rq(R.SetEnabled, true)

  -- Antwort an Nicht-Gegenstelle / alte Version: Typ wird still ignoriert
  local OLD = newClient("Alt", { isolated = true })
  OLD.ns.Requests = nil
  local rej0 = 0 for _, v in pairs(OLD.ns.Sync.rejects) do rej0 = rej0 + v end
  CHAT = {}
  inject(OLD, "WHISPER", "Anna-Forever", Q("o001", 1, 1, "K", "", ""))
  inject(OLD, "WHISPER", "Anna-Forever", "R:o001:A")
  local rej1 = 0 for _, v in pairs(OLD.ns.Sync.rejects) do rej1 = rej1 + v end
  inject(OLD, "WHISPER", "Anna-Forever", "Z:unbekannter:Typ")
  check(rej1 == rej0 and #OLD.ns.Comm.errors == 0 and #CHAT == 0, "alter Empfänger ignoriert unbekannte Typen (Q/R/Z) ohne Fehler und ohne Chatzeile")

  -- Kein Chat, kein Popup bei neuen Anfragen
  CHAT = {}
  K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {}
  local popups = 0
  local oldStatic = StaticPopup_Show
  StaticPopup_Show = function() popups = popups + 1 end
  sendQ("Berta", Q("q001", 9100, 1, "K", "1001^1", "hi"))
  sendQ("Berta", "Q:kaputt")
  inject(K, "WHISPER", "Anna-Forever", "R:zzzz:A")
  StaticPopup_Show = oldStatic
  check(#CHAT == 0 and popups == 0, "keine Chatzeile, kein Popup bei Anfrage/Antwort/Fehler (" .. #CHAT .. ")")
  check(#K.ns.Comm.errors == 0, "Handler ohne Fehler (Comm.errors leer)")

  -- Debug: Zahlen, nie Namen oder Texte
  local dbg = table.concat(rq(K.ns.Sync.DebugLines), "\n")
  check(dbg:find("Anfragen (Addon)", 1, true) and dbg:find("Peers mit REQ", 1, true), "Debug: Abschnitt Anfragen (Addon)")
  check(not dbg:find("Berta") and not dbg:find("Kraut"), "Debug nennt keine Namen/Texte der Anfragen")
  CHAT = {}

  -- Unbekannter Tab bei Stilwechsel
  -- (v0.16.1: der Platzhalter check(true, "Stilwechsel ...") ist gestrichen; der Stilwechsel wird in mock_modern geprüft)
  -- v0.16.1: Alter Empfänger = Nachbau des 0.14.0-Codes (onHello liest nur f[4]=="r", unbekannte Typen enden still)
  local function oldRecv(text)
    local f = {} for p in (text .. ":"):gmatch("([^:]*):") do f[#f + 1] = p end
    if text:sub(2, 2) ~= ":" then return "format" end
    local t = text:sub(1, 1)
    if t == "H" then
      local proto = tonumber(f[2])
      if not proto or type(f[3]) ~= "string" or #f[3] > 16 or not f[3]:match("^[%w%.%-_]*$") then return "reject" end
      if f[4] == "r" or proto ~= 1 then return "noreply" end
      return "reply"
    elseif t == "S" or t == "G" or t == "D" then return "handled" end
    return "ignored" -- unbekannter Typ (Q/R/Z): still ignorieren
  end
  check(oldRecv("Q:a1b2:5:1:K::") == "ignored" and oldRecv("R:a1b2:A") == "ignored" and oldRecv("Z:x:y") == "ignored", "0.14.0-Code: Q/R/Z werden still ignoriert")
  check(oldRecv(K.ns.Sync.HelloText(true)) == "noreply", "0.14.0-Code: unser Antwort-Hello (:r) löst keine Antwortflut aus")
  check(oldRecv("H:1:0.16.1:r:REQ") == "noreply" and oldRecv("H:1:0.16.1:REQ") == "reply" and oldRecv("H:1:0.16.1") == "reply", "0.14.0-Code: Hello mit :REQ wie ohne behandelt")

  -- v0.16.1 (W1): Antwort an offline Anfrager vormerken und beim nächsten Hello genau einmal nachsenden
  K.db.requests.list = {} K.db.requests.outAt = {} R.state.rin = {} R.state.rinAll = {}
  sendQ("Carl", Q("w101", 7101, 1, "K", "", "")) -- Carl ist im Roster offline
  local w1 = list("in")[1]
  for _ = 1, 40 do on(K, K.ns.Comm.Tick, 1) end net = {}
  check(rq(R.Respond, w1, "accept") == true and w1.status == "accepted", "W1: Annehmen funktioniert lokal auch bei offline Anfrager")
  for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end
  local toCarl = 0 for _, m in ipairs(net) do if m.chan == "WHISPER" and (m.target or ""):match("^Carl") and m.text:sub(1, 2) == "R:" then toCarl = toCarl + 1 end end
  check(toCarl == 0 and w1.replyPending == "A" and not w1.replyFailed, "W1: offline Anfrager: keine Antwort gesendet, vorgemerkt (" .. toCarl .. ")")
  net = {}
  inject(K, "GUILD", "Carl-Forever", "H:1:0.16.1:REQ")
  for _ = 1, 30 do on(K, K.ns.Comm.Tick, 1) end
  local nR = 0 for _, m in ipairs(net) do if m.chan == "WHISPER" and (m.target or ""):match("^Carl") and m.text == "R:w101:A" then nR = nR + 1 end end
  check(nR == 1 and w1.replyPending == nil, "W1: beim Hello des Anfragers genau einmal nachgesendet (" .. nR .. ")")
  net = {}
  inject(K, "GUILD", "Carl-Forever", "H:1:0.16.1:REQ")
  for _ = 1, 30 do on(K, K.ns.Comm.Tick, 1) end
  nR = 0 for _, m in ipairs(net) do if m.text == "R:w101:A" then nR = nR + 1 end end
  check(nR == 0, "W1: zweites Hello sendet nicht noch einmal")

  -- W1: Wiederholung nach 60 s prüft erneut (Ziel inzwischen offline: nicht senden, 'nicht zugestellt')
  K.db.requests.outAt = {}
  local realSend, realOnline = K.ns.Comm.Send, K.ns.Sync.OnlineState
  local sendCalls = 0
  K.ns.Comm.Send = function(...) sendCalls = sendCalls + 1 return false end
  local okS, eS = rq(R.Send, crafter, { id = 7201, name = "retry" }, 1)
  check(okS == true and eS.status == "open" and sendCalls == 1 and R.state.stats.retried >= 1, "W1: erster Versuch scheitert, Wiederholung vorgemerkt")
  K.ns.Sync.OnlineState = function() return false end
  for _ = 1, 70 do on(K, K.ns.Comm.Tick, 1) end
  check(sendCalls == 1 and eS.status == "undelivered", "W1: Wiederholung: Ziel offline -> nicht gesendet, Status 'nicht zugestellt' (" .. sendCalls .. "/" .. tostring(eS.status) .. ")")
  -- Ziel bleibt online, Senden scheitert immer: höchstens 1 Wiederholung
  K.ns.Sync.OnlineState = realOnline
  K.db.requests.outAt = {}
  sendCalls = 0
  local okT, eT = rq(R.Send, crafter, { id = 7202, name = "retry2" }, 1)
  for _ = 1, 200 do on(K, K.ns.Comm.Tick, 1) end
  check(okT == true and sendCalls == 2 and eT.status == "undelivered", "W1: höchstens eine Wiederholung, dann Markierung (" .. sendCalls .. "/" .. tostring(eT.status) .. ")")
  K.ns.Comm.Send = realSend

  -- W2: Sync aus -> kein Knopf, keine Antworten
  K.db.requests.outAt = {}
  rq(function() K.ns.Settings().syncEnabled = false end)
  local rch, rwhy = rq(R.Reach, crafter)
  check(not rch and rwhy == "syncoff", "W2: Sync aus: Knopf nicht angeboten (Grund syncoff)")
  check(select(2, rq(R.Send, crafter, { id = 7301, name = "x" }, 1)) == "syncoff", "W2: Sync aus: Senden abgelehnt")
  K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {}
  sendQ("Anna", Q("w201", 7302, 1, "K", "", ""))
  local w2 = list("in")[1]
  net = {}
  if w2 then rq(R.Respond, w2, "accept") end
  for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end
  local sentR = 0 for _, m in ipairs(net) do if m.text:sub(1, 2) == "R:" or m.text:sub(1, 2) == "Q:" then sentR = sentR + 1 end end
  check(sentR == 0 and (not w2 or w2.replyPending == "A"), "W2: Sync aus: Antwort wird nicht gesendet, nur vorgemerkt (" .. sentR .. ")")
  rq(function() K.ns.Settings().syncEnabled = true end)

  -- W3: REQ nur im Modern-Stil und bei Annahme an
  local realStyle = K.ns.ActiveStyle
  K.ns.ActiveStyle = function() return "modern" end
  check(on(K, K.ns.Sync.HelloText, false):find(":REQ$") ~= nil, "W3: Modern + Annahme an: REQ")
  K.ns.ActiveStyle = function() return "blizzard" end
  check(on(K, K.ns.Sync.HelloText, false):find("REQ", 1, true) == nil, "W3: Blizzard-Stil: keine REQ-Meldung")
  K.ns.ActiveStyle = function() return "flat" end
  check(on(K, K.ns.Sync.HelloText, true):find("REQ", 1, true) == nil, "W3: Klassisch-Stil: keine REQ-Meldung (auch im Antwort-Hello)")
  K.ns.ActiveStyle = realStyle

  -- W4: Twink. Anfrage galt "Kai"; auf dem Twink "Zwei Twink" erscheint sie nicht und läßt sich nicht beantworten.
  K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {} K.db.requests.outAt = {}
  sendQ("Anna", Q("t001", 7401, 1, "K", "", ""))
  local t1 = list("in")[1]
  check(t1 and t1.me == "Kai", "W4: eingehende Anfrage merkt den gemeinten Char (" .. tostring(t1 and t1.me) .. ")")
  local oldName = K.name
  K.name = "Zwei Twink"
  check(#list("in") == 0 and rq(R.Unseen) == 0 and rq(R.Counts, "in").all == 0, "W4: auf dem Twink ist die Anfrage nicht sichtbar/gezählt")
  check(select(2, rq(R.Respond, t1, "accept")) == "char" and t1.status == "open", "W4: Twink kann nicht antworten (Antwort käme vom falschen Namen)")
  -- Anfragen des Twinks selbst: Antwort von Anna kommt beim Twink an und wird zugeordnet
  local okTw, eTw = rq(R.Send, crafter, { id = 7402, name = "twinkrezept" }, 1)
  check(okTw == true and eTw.me == "Zwei Twink", "W4: ausgehende Anfrage merkt den sendenden Char")
  inject(K, "WHISPER", "Anna-Forever", "R:" .. eTw.id .. ":A")
  check(eTw.status == "accepted", "W4: Antwort an den Twink wird angenommen (nicht verworfen)")
  K.name = oldName
  check(#list("out") == 0, "W4: zurück auf dem Hauptchar ist die Twink-Anfrage nicht sichtbar")
  check(#list("in") == 1 and rq(R.Respond, t1, "accept") == true and t1.status == "accepted", "W4: Hauptchar sieht und beantwortet seine Anfrage")
  K.name = "Zwei Twink"
  local dropsR = R.state.stats.respIgnored
  inject(K, "WHISPER", "Anna-Forever", "R:" .. eTw.id .. ":X")
  check(eTw.status == "done", "W4: Twink: weitere Antwort greift")
  K.name = oldName
  inject(K, "WHISPER", "Anna-Forever", "R:" .. eTw.id .. ":D1")
  check(eTw.status == "done" and R.state.stats.respIgnored == dropsR + 1, "W4: Hauptchar: Antwort auf Twink-Eintrag wird nicht zugeordnet")

  -- W5: Duplikat darf angenommenen Auftrag nicht überschreiben, zählt ins Limit; nach Löschen wieder 'open'
  K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {}
  sendQ("Carl", Q("d001", 7501, 2, "K", "1001^3", "alt"))
  local d1 = list("in")[1]
  rq(R.Respond, d1, "accept")
  local dup0, rate0 = R.state.drops.dup, #(R.state.rin["Carl"] or {})
  sendQ("Carl", Q("d002", 7501, 9, "Neu", "1002^9", "neu"))
  check(#list("in") == 1 and d1.status == "accepted" and d1.qty == 2 and d1.rem == "d002" and d1.note == "alt" and d1.items[1].id == 1001, "W5/N1: Duplikat überschreibt angenommenen Auftrag nicht (nur die neue ID wird übernommen)")
  check(R.state.drops.dup == dup0 + 1 and #R.state.rin["Carl"] == rate0 + 1, "W5: Duplikat wird gezählt und zählt ins Stundenlimit")
  rq(R.Remove, d1)
  sendQ("Carl", Q("d003", 7501, 4, "K", "", ""))
  local d3 = list("in")[1]
  check(#list("in") == 1 and d3 and d3.status == "open" and d3.rem == "d003" and d3.new == true, "W5: nach Löschen beim Handwerker (Anfrage kommt neu) gibt es wieder einen offenen Eintrag (Annehmen sichtbar); Löschen beim Anfrager: siehe N1")
  sendQ("Carl", Q("d004", 7501, 5, "K", "", "neu"))
  check(d3.qty == 5 and d3.rem == "d004" and d3.status == "open", "W5: offenes Duplikat wird aktualisiert")
  -- W5: Flut aus Duplikaten läuft ins Limit
  for i = 1, 15 do sendQ("Carl", Q("f" .. string.format("%03d", i), 7501, 1, "K", "", "")) end
  check(#R.state.rin["Carl"] == 10, "W5: Duplikat-Flut wird durch das Stundenlimit gestoppt (" .. #R.state.rin["Carl"] .. ")")

  -- v0.16.2 (N1): der ANFRAGER löscht seinen Eintrag und fragt neu. Zwei echte Clients (Berta fragt, Kai ist Handwerker),
  -- Nachrichten werden von Hand weitergereicht. Der Handwerker hat schon angenommen: die neue ID wird übernommen,
  -- Menge/Zutaten/Text bleiben, "angenommen" geht einmal zurück, der Statusfluss kommt beim Anfrager an.
    K.ns.Sync.state.buckets = {}
  do
    K.db.requests.list = {} K.db.requests.outAt = {} R.state.rin = {} R.state.rinAll = {}
    local Qc = newK("Berta")
    local QR = Qc.ns.Requests
    local function qq(fn, ...) return on(Qc, fn, ...) end
    Qc.ns.Sync.OnlineState = function() return true end
    inject(Qc, "GUILD", "Kai-Forever", "H:1:0.16.2:REQ")
    inject(K, "GUILD", "Berta-Forever", "H:1:0.16.2:REQ")
    qq(function() Qc.ns.Plan.RecipeItems = function() return { { id = 1001, qty = 3 } } end end)
    local function pump(n)
      for _ = 1, n or 12 do
        on(K, K.ns.Comm.Tick, 1) on(Qc, Qc.ns.Comm.Tick, 1)
        local batch = net net = {}
        for _, m in ipairs(batch) do
          if m.chan == "WHISPER" then
            if m.from == K and (m.target or ""):match("^Berta") then inject(Qc, "WHISPER", "Kai-Forever", m.text)
            elseif m.from == Qc and (m.target or ""):match("^Kai") then inject(K, "WHISPER", "Berta-Forever", m.text) end
          end
        end
      end
    end
    net = {}
    local okA, eA = qq(QR.Send, { name = "Kai", online = true }, { id = 7601, name = "Trank" }, 2, "alt")
    check(okA == true, "N1: Anfrager sendet die erste Anfrage")
    local dr0 = {} for k, v in pairs(R.state.drops) do dr0[k] = v end
    pump()
    local hk = list("in")[1]
    check(hk and hk.status == "open" and hk.qty == 2 and hk.rem == eA.id, "N1: Handwerker hat die Anfrage (offen, ID des Anfragers)")
    rq(R.Respond, hk, "accept") pump()
    check(eA.status == "accepted", "N1: Anfrager sieht 'angenommen'")
    qq(QR.Remove, eA)                                   -- ANFRAGER löscht seinen Eintrag
    check(#qq(QR.List, "out") == 0, "N1: Eintrag beim Anfrager gelöscht")
    local okB, eB = qq(QR.Send, { name = "Kai", online = true }, { id = 7601, name = "Trank" }, 9, "neu")
    check(okB == true and eB.id ~= eA.id, "N1: Anfrager fragt neu (neue ID)")
    local d0 = R.state.drops.dup
    pump()
    check(#list("in") == 1 and hk.status == "accepted" and hk.qty == 2 and hk.note == "alt" and hk.items[1] ~= nil and hk.items[1].id == 1001 and hk.items[1].qty == 3,
      "N1: angenommener Auftrag bleibt unverändert (Menge/Text/Zutaten)")
    check(hk.qty == 2 and hk.note == "alt" and hk.rem == eB.id, "N1: nur die neue Anfrage-ID wurde übernommen (" .. tostring(hk.rem) .. "/" .. tostring(eB.id) .. ")")
    check(R.state.drops.dup == d0 + 1, "N1: Duplikat gezählt")
    check(eB.status == "accepted", "N1: 'angenommen' ging einmal zurück, der neue Eintrag steht beim Anfrager auf 'angenommen' (" .. tostring(eB.status) .. ")")
    rq(R.Respond, hk, "done") pump()
    check(eB.status == "done", "N1: spätere Antworten tragen die neue ID und kommen an (erledigt: " .. tostring(eB.status) .. ")")
    -- Handwerker offline (Roster/Sync): 'angenommen' wird vorgemerkt statt gesendet
    K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {} net = {}
    local okC, eC = qq(QR.Send, { name = "Kai", online = true }, { id = 7602, name = "Elixier" }, 1, "")
    pump()
    local hk2 = list("in")[1]
    rq(R.Respond, hk2, "accept") pump()
    check(eC.status == "accepted", "N1: Ausgangslage zweiter Fall angenommen")
    qq(QR.Remove, eC)
    local okD, eD = qq(QR.Send, { name = "Kai", online = true }, { id = 7602, name = "Elixier" }, 1, "")
    local realOn = K.ns.Sync.OnlineState
    K.ns.Sync.OnlineState = function() return false end
    pump()
    check(hk2.rem == eD.id and hk2.replyPending == "A" and eD.status == "open", "N1: Anfrager offline: Antwort vorgemerkt, nichts gesendet")
    K.ns.Sync.OnlineState = realOn
    -- N2: Hello per WHISPER (ohne REQ-Flag) schickt die vorgemerkte Antwort einmal nach, normale Online-Prüfung
    inject(K, "WHISPER", "Berta-Forever", "H:1:0.16.2")
    pump()
    check(hk2.replyPending == nil and eD.status == "accepted", "N2: WHISPER-Hello ohne REQ: Antwort nachgesendet, Anfrager auf 'angenommen' (" .. tostring(eD.status) .. ")")
    qq(QR.Remove, eD)
  end

  -- v0.16.2 (N2): Antwort vorgemerkt, Anfrager loggt SPÄTER ein: Hello im Gildenkanal OHNE REQ-Flag löst das Nachsenden aus
  do
    K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {} K.db.requests.outAt = {} net = {}
    sendQ("Carl", Q("n201", 7701, 1, "K", "", ""))
    local n1 = list("in")[1]
    rq(R.Respond, n1, "accept")
    check(n1.replyPending == "A", "N2: Carl (offline im Roster): Antwort vorgemerkt")
    for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end net = {}
    local sentBefore = R.state.stats.flushed
    inject(K, "GUILD", "Carl-Forever", "H:1:0.16.2") -- kein :REQ
    for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end
    local cnt = 0 for _, m in ipairs(net) do if m.chan == "WHISPER" and (m.target or ""):match("^Carl") and m.text == "R:n201:A" then cnt = cnt + 1 end end
    check(cnt == 1 and n1.replyPending == nil and R.state.stats.flushed == sentBefore + 1, "N2: Hello ohne REQ-Flag (Gilde): genau einmal nachgesendet (" .. cnt .. ")")
    -- Hello eines Fremden (ohne Vormerkung) und zweites Hello lösen nichts aus
    net = {}
    inject(K, "GUILD", "Carl-Forever", "H:1:0.16.2")
    inject(K, "WHISPER", "Carl-Forever", "H:1:0.16.2:REQ")
    for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end
    cnt = 0 for _, m in ipairs(net) do if m.text:sub(1, 2) == "R:" then cnt = cnt + 1 end end
    check(cnt == 0, "N2: weitere Hellos senden nichts mehr (keine Schleife)")
    -- Hello mit falschem Protokoll löst nichts aus
    sendQ("Zed", Q("n202", 7702, 1, "K", "", ""))
    local n2 = list("in")[1]
    for _, x in ipairs(list("in")) do if x.peer == "Zed" then n2 = x end end
    rq(R.Respond, n2, "accept")
    net = {}
    inject(K, "GUILD", "Zed-Forever", "H:2:0.99.0")
    for _ = 1, 20 do on(K, K.ns.Comm.Tick, 1) end
    check(n2.replyPending == "A" and #net == 0, "N2: Hello mit fremdem Protokoll löst kein Nachsenden aus")
  end

  -- v0.16.2: Ablauf auch für erledigte/abgelehnte Einträge, Vormerkung wird dabei gelöscht
  do
    local old = os.time() - 8 * 86400
    K.db.requests.list = {
      { dir = "in", id = "x001", rem = "r001", peer = "Carl", rid = 1, qty = 1, name = "", items = {}, note = "", at = old, status = "done", replyPending = "X", me = "Kai" },
      { dir = "in", id = "x002", rem = "r002", peer = "Carl", rid = 2, qty = 1, name = "", items = {}, note = "", at = old, status = "declined", reason = 1, replyPending = "D1", me = "Kai" },
      { dir = "out", id = "x003", peer = "Carl", rid = 3, qty = 1, name = "", items = {}, note = "", at = os.time(), status = "done", me = "Kai" },
    }
    rq(R.Cleanup)
    local l = K.db.requests.list
    check(l[1].status == "expired" and l[1].replyPending == nil and l[2].status == "expired" and l[2].replyPending == nil and l[3].status == "done",
      "Ablauf: alte erledigte/abgelehnte Einträge laufen ab, Vormerkung gelöscht, frische bleiben")
  end

  -- v0.16.2: Duplikatprüfung ausgehend berücksichtigt den Char (Twink)
  do
    K.db.requests.list = {} K.db.requests.outAt = {} net = {}
    local oldName = K.name
    local okM, eM = rq(R.Send, crafter, { id = 7801, name = "Dup" }, 1)
    check(okM == true, "Dup-Char: Hauptchar fragt")
    K.name = "Zwei Twink"
    local okT2, eT2 = rq(R.Send, crafter, { id = 7801, name = "Dup" }, 1)
    check(okT2 == true and eT2 ~= eM, "Dup-Char: der Twink bekommt kein unsichtbares 'schon offen' (eigener Eintrag)")
    local okT3, why3 = rq(R.Send, crafter, { id = 7801, name = "Dup" }, 1)
    check(okT3 == false and why3 == "dup", "Dup-Char: zweite Anfrage desselben Chars bleibt 'dup'")
    K.name = oldName
    K.db.requests.list = {} K.db.requests.outAt = {} net = {}
  end

  -- v0.16.2: Sync aus leert die Queue: wartende Anfrage wird 'nicht zugestellt'
  do
    K.db.requests.list = {} K.db.requests.outAt = {} net = {}
    local okW, eW = rq(R.Send, crafter, { id = 7901, name = "Queue" }, 1)
    check(okW == true and eW.status == "open", "Queue: Anfrage wartet in der Comm-Queue")
    on(K, K.ns.Sync.SetEnabled, false)
    check(eW.status == "undelivered", "Queue: Sync aus leert die Comm-Queue, Status 'nicht zugestellt' (" .. tostring(eW.status) .. ")")
    on(K, K.ns.Sync.SetEnabled, true)
    K.db.requests.list = {} K.db.requests.outAt = {} net = {}
  end

  -- K6: höchstens 10 gespeicherte Einträge je Absender
  K.db.requests.list = {} R.state.rin = {} R.state.rinAll = {}
  for i = 1, 10 do K.db.requests.list[i] = { dir = "in", id = "k" .. string.format("%03d", i), peer = "Zed", rid = 8000 + i, qty = 1, name = "", items = {}, note = "", at = 1000 + i, status = "open", me = "Kai" } end
  local sd = R.state.drops.sender
  sendQ("Zed", Q("k100", 8100, 1, "K", "", ""))
  check(#list("in") == 10 and R.state.drops.sender == sd + 1, "K6: 11. Eintrag desselben Absenders verworfen (Absender-Platz)")
  K.db.requests.list[3].status = "done"
  sendQ("Zed", Q("k101", 8101, 1, "K", "", ""))
  check(#list("in") == 10 and not (function() for _, x in ipairs(K.db.requests.list) do if x.rid == 8003 then return true end end end)(), "K6: erledigter Eintrag des Absenders macht Platz")

  -- W6: Schalter-Wechsel: Hello entprellt (30 s) und als Antwort-Hello (:r)
  R.state.annAt, R.state.annPending = nil, false
  -- Comm.Now war oben eingefroren: für diesen Test mitlaufen lassen (Uhr = Tick-Zeit)
  local tnow = 100000
  K.ns.Comm.Now = function() return tnow end
  local function tick(n) for _ = 1, n do tnow = tnow + 1 on(K, K.ns.Comm.Tick, 1) end end
  tick(30) net = {}
  rq(R.SetEnabled, false) rq(R.SetEnabled, true) rq(R.SetEnabled, false) rq(R.SetEnabled, true)
  tick(10)
  local hs = {} for _, m in ipairs(net) do if m.chan == "GUILD" and m.text:sub(1, 2) == "H:" then hs[#hs + 1] = m.text end end
  check(#hs == 1 and hs[1]:find(":r", 1, true) ~= nil, "W6: vier Schalterwechsel -> 1 Hello sofort, mit :r (" .. #hs .. ")")
  tick(40)
  hs = {} for _, m in ipairs(net) do if m.chan == "GUILD" and m.text:sub(1, 2) == "H:" then hs[#hs + 1] = m.text end end
  check(#hs == 2 and hs[2]:find(":r", 1, true) ~= nil, "W6: danach genau 1 nachgeholtes Hello nach >= 30 s (" .. #hs .. ")")
  tick(100)
  hs = {} for _, m in ipairs(net) do if m.chan == "GUILD" and m.text:sub(1, 2) == "H:" then hs[#hs + 1] = m.text end end
  check(#hs == 2, "W6: danach nichts mehr (keine Dauerschleife)")
  K.ns.Comm.Now = function() return base end
  CHAT = {}

  -- Quelltext-Regeln
  local f = assert(io.open(ROOT .. "/Requests.lua", "rb")) local src = f:read("a") f:close()
  check(not src:find("loadstring") and not src:find("[^%w_.]load%s*%(") and not src:find("RunScript") and not src:find("dofile") and not src:find("SendChatMessage") and not src:find("hooksecurefunc") and not src:find("HookScript"), "Requests.lua: kein loadstring/load/RunScript/SendChatMessage/Hooks")
  check(not src:find("RegisterEvent"), "Requests.lua: keine eigenen Events")
end

-- ---------------------------------------------------------------- Quelltext-Regeln
for _, rel in ipairs({ "Sync.lua", "Comm.lua" }) do
  local f = assert(io.open(ROOT .. "/" .. rel, "rb")) local src = f:read("a") f:close()
  check(not src:find("loadstring") and not src:find("[^%w_.]load%s*%(") and not src:find("RunScript") and not src:find("dofile"),
    rel .. ": kein loadstring/load/RunScript")
end

local routine = 0 for _, m in ipairs(CHAT) do if m:find("Hello") or m:find("Set empfangen") or m:find("Sync Rate") or m:find("Prüfsumme falsch") then routine = routine + 1 end end
check(routine == 0, "ruhig: Sync-Austausch erzeugt keine Routine-Chatzeilen (" .. routine .. ")")
print(string.format("Sync: %d Checks, %d Fehler", checks, fails))
return fails
