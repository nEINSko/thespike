-- The Spike / Sync.lua
-- Gildensync: Chars, Berufe und Rezepte mit anderen Gildenmitgliedern tauschen, die The Spike haben.
-- Kein Server. Transport siehe Comm.lua. Empfangene Daten sind reine Daten (nie Code), jedes Feld
-- wird geprüft. Eigenbau; die Idee (Hello, Fingerabdruck-Liste im Gildenkanal, Nachfrage per Whisper,
-- Antwort in Stücken) folgt dem Vorgehen des MIT-Addons Guildon, ohne Code zu übernehmen.
--
-- Nachrichten (Protokoll 1), Trenner im Text ":"; Datenteil nutzt "^" (Felder) und "~" (Records):
--   H:<proto>:<addonversion>[:r]   Hello (GUILD beim Login). ":r" = Antwort per Whisper (keine Gegenantwort).
--   S:<besitzer>:<stamp>:<summe>[,...]   "ich habe diese Sets" (GUILD: nur eigene; WHISPER: alle gehaltenen).
--   G:<besitzer>                   Anfrage nach einem Set (WHISPER an den Absender der Liste).
--   D:<besitzer>:<stamp>:<summe>:<i>/<n>:<daten>   Antwort in Stücken (WHISPER), Reihenfolge egal.
-- Besitzer = Char-Schlüssel "Realm-Name". Stempel = Unix-Zeit der letzten inhaltlichen Änderung.
-- Summe = 8-stellige Prüfsumme (hex) des Datenteils.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local Comm = ns.Comm

local Sync = {}
ns.Sync = Sync

local PROTO = 1
Sync.PROTO = PROTO
local FS, RS = "^", "~"
local DAY = 86400
local LIM = {
  chunkMsg = 240,          -- max. Länge einer D-Nachricht (Prefix + Tab zählen mit, Comm.MAX_LEN = 246)
  maxChunks = 90, maxPayload = 16000, maxTransfer = 600,
  maxProfs = 8, maxRecipesProf = 800, maxRecipesTotal = 1500,
  maxOwnSets = 60,         -- eigene Chars, die geteilt werden
  maxSets = 1500,          -- gespeicherte fremde Sets je Gilde
  maxAcceptHour = 300,     -- angenommene Sets je Absender und Stunde
  maxWant = 1000, maxSEntries = 12, maxHeldList = 300, maxActive = 3,
  maxId = 10000000, staleDays = 30,
}
local TIMEOUT, RESPONDERS = 90, 3
local HELLO_COOLDOWN, SYNC_COOLDOWN, SERVE_COOLDOWN = 60, 30, 15
local BCAP, BRATE = 40, 3     -- Rate-Limit je Absender: Burst 40, danach 3 Nachrichten/s

local st = {
  peers = {}, buckets = {}, partial = {}, pending = {}, want = {}, wantBy = {},
  lastReply = {}, served = {}, accepted = {}, own = {}, changed = {},
  replaced = {}, deferred = {}, requeued = {},
}
Sync.state = st
local stats = { recv = 0, accepted = 0, echo = 0, rejected = 0, sets = 0, stale = 0, badsum = 0, requests = 0, served = 0, chunks = 0 }
Sync.stats = stats
local rejects = {}
Sync.rejects = rejects
local function reject(reason)
  stats.rejected = stats.rejected + 1
  rejects[reason] = (rejects[reason] or 0) + 1
  Sync.lastReject = reason
  if ns.Log then ns.Log("WARN", "Sync verworfen: " .. tostring(reason)) end
end

-- ---------------------------------------------------------------- Helfer
-- Cut am "-" (Realm); Leerzeichen im Charnamen ("Klausi Combat") bleiben, mehrfache werden zu einem.
local function short(n)
  local s = (tostring(n or ""):match("^([^%-]+)")) or ""
  return (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function split(s, sep)
  local out, pos = {}, 1
  while true do
    local i = s:find(sep, pos, true)
    if not i then out[#out + 1] = s:sub(pos) break end
    out[#out + 1] = s:sub(pos, i - 1)
    pos = i + #sep
  end
  return out
end

local function toInt(s, lo, hi)
  if type(s) ~= "string" or #s == 0 or #s > 11 or not s:match("^%d+$") then return nil end
  local n = tonumber(s)
  if not n or n < lo or n > hi then return nil end
  return n
end

local function clampInt(v, lo, hi)
  v = tonumber(v) or 0
  v = math.floor(v)
  if v < lo then v = lo elseif v > hi then v = hi end
  return v
end

-- UTF-8-sicher kürzen (kein halbes Zeichen am Ende)
local function cut(s, n)
  if #s <= n then return s end
  s = s:sub(1, n)
  local i = #s
  while i > 0 and s:byte(i) >= 128 and s:byte(i) < 192 do i = i - 1 end
  if i > 0 and s:byte(i) >= 192 then s = s:sub(1, i - 1) end
  return s
end

-- Ausgehende Texte: Trennzeichen, Steuerzeichen und "|" (Escape-Folgen) entfernen.
local function clean(s, maxlen)
  s = tostring(s or ""):gsub("[%c|%^~:,;]", " ")
  return cut(s, maxlen)
end

-- Eingehende Texte: nur prüfen, nie "reparieren".
local function okText(s, maxlen, allowEmpty)
  if type(s) ~= "string" or #s > maxlen then return false end
  if #s == 0 then return allowEmpty and true or false end
  return not s:find("[%c|:,;]")
end

-- Owner = "Realm-Charname"; der Charname darf EIN Leerzeichen zwischen Teilen enthalten ("Klausi Combat"),
-- nie führend/folgend/doppelt, max. 40 Zeichen. Protokoll-Trenner (: , | Steuerzeichen) bleiben verboten.
local function validOwner(k)
  if not (type(k) == "string" and #k >= 3 and #k <= 64) or k:find("[%c|%^~:,;\t]") then return false end
  local name = k:match("^.+%-([^%-]+)$")
  if not name or #name > 40 then return false end
  return not (name:find("  ", 1, true) or name:find("^ ") or name:find(" $"))
end

local DIG = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  if n == 0 then return "0" end
  local t = {}
  while n > 0 do
    local d = n % 36
    t[#t + 1] = DIG:sub(d + 1, d + 1)
    n = math.floor(n / 36)
  end
  return string.reverse(table.concat(t))
end

function Sync.Checksum(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end

local function now() return time and time() or 0 end

function Sync.Enabled() return ns.Settings().syncEnabled ~= false end

function Sync.FormatAge(t) return ns.RelTime(t, now()) end

-- ---------------------------------------------------------------- Gilde und Roster
function Sync.InGuild() return IsInGuild and IsInGuild() and true or false end

function Sync.GuildName()
  if not Sync.InGuild() or not GetGuildInfo then return nil end
  local ok, name = pcall(GetGuildInfo, "player")
  if ok and type(name) == "string" and name ~= "" and not Comm.Secret(name) then
    local db = ns.DB()
    if db then db.lastGuild = name end
    return name
  end
  return nil
end

-- Gilde für die Anzeige: aktuelle, sonst zuletzt bekannte (nur wenn man in einer Gilde ist).
function Sync.DisplayGuild()
  local g = Sync.GuildName()
  if g then return g end
  local db = ns.DB()
  if Sync.InGuild() and db and type(db.lastGuild) == "string" then return db.lastGuild end
  return nil
end

local roster = { names = {}, count = 0, at = nil, req = -1000, built = -1000 }
Sync.roster = roster

local function rosterFn(...)
  for i = 1, select("#", ...) do
    local f = ns.Resolve((select(i, ...)))
    if type(f) == "function" then return f end
  end
end

function Sync.UpdateRoster(request)
  local clock = Comm.Now()
  if request and clock - roster.req >= 60 then
    roster.req = clock
    local rq = rosterFn("C_GuildInfo.GuildRoster", "GuildRoster")
    if rq then pcall(rq) end
  end
  if roster.count > 0 and clock - roster.built < 10 and roster.at then return end -- leerer Aufbau zählt nicht als gebaut
  local num = rosterFn("GetNumGuildMembers", "C_GuildInfo.GetNumGuildMembers")
  local info = rosterFn("GetGuildRosterInfo", "C_GuildInfo.GetGuildRosterInfo")
  if not (num and info) then return end
  local ok, n = pcall(num)
  if not ok or type(n) ~= "number" or Comm.Secret(n) then return end
  roster.built = clock
  local names, firsts, count = {}, {}, 0
  for i = 1, math.min(n, 2000) do
    local ok2, full, _, _, _, _, _, _, _, online = pcall(info, i)
    if ok2 and type(full) == "string" and not Comm.Secret(full) then
      local sn = short(full)
      names[sn] = online and true or false
      local ft = sn:match("^(%S+)")
      if ft then
        local f = firsts[ft]
        if not f then f = { n = 0 } firsts[ft] = f end
        f.n = f.n + 1
        f.online = online and true or false
      end
      count = count + 1
    end
  end
  roster.names, roster.firsts, roster.count, roster.at = names, firsts, count, clock
  if count > 0 and st.deferred and #st.deferred > 0 then
    local list = st.deferred
    st.deferred = {}
    for _, m in ipairs(list) do Sync.OnMessage(m.prefix, m.text, m.channel, m.sender) end
  end
end

local rosterReliable
function Sync.IsOnline(name)
  return Sync.OnlineState(name) == true
end

local function rosterReliableImpl()
  return roster.count > 0 and roster.at ~= nil and Comm.Now() - roster.at < 900
end
rosterReliable = rosterReliableImpl
function Sync.RosterReliable() return rosterReliable() end

-- Online-Zustand: true / false / nil (nil = unbekannt, nie "offline" behaupten ohne sichere Zuordnung).
-- Erst voller Name; ohne Leerzeichen zusätzlich Vorname-Treffer, aber nur bei genau EINEM Roster-Eintrag.
function Sync.OnlineState(name)
  local s = short(name)
  if s == "" then return nil end
  local v = roster.names[s]
  if v ~= nil then return v end
  if not rosterReliable() then return nil end
  if not s:find(" ", 1, true) then
    local f = roster.firsts and roster.firsts[s]
    if f then
      if f.n == 1 then return f.online end
      return nil
    end
  end
  return false
end

local function isMember(sender)
  local s = short(sender)
  return st.peers[s] ~= nil and st.peers[s].viaGuild == true or roster.names[s] ~= nil
end

-- ---------------------------------------------------------------- Datenmodell (Serialisierung)
-- Normalisiertes Set: { class, race, level, guild, professions = { {name, skill, max} }, rids = { [prof] = { ids } } }
local function normalizeOwn(c)
  local set = {
    class = tostring(c.class or ""), race = tostring(c.race or ""), level = tonumber(c.level) or 0,
    guild = c.guild and tostring(c.guild) or "", professions = {}, rids = {},
  }
  local have = {}
  for _, p in ipairs(c.professions or {}) do
    if type(p) == "table" and type(p.name) == "string" and #set.professions < LIM.maxProfs then
      local nm = clean(p.name, 40)
      if nm ~= "" and not have[nm] then
        have[nm] = true
        set.professions[#set.professions + 1] = { name = nm, skill = tonumber(p.skill) or 0, max = tonumber(p.max) or 0 }
      end
    end
  end
  table.sort(set.professions, function(a, b) return a.name < b.name end)
  local total = 0
  for _, p in ipairs(set.professions) do
    -- Rezepte unter dem Originalnamen suchen
    local recs
    for prof, r in pairs(c.recipes or {}) do
      if type(prof) == "string" and clean(prof, 40) == p.name and type(r) == "table" then recs = r break end
    end
    if recs then
      local ids = {}
      for id in pairs(recs) do
        if type(id) == "number" and id >= 1 and id <= LIM.maxId and id == math.floor(id) then ids[#ids + 1] = id end
      end
      table.sort(ids)
      while #ids > LIM.maxRecipesProf do ids[#ids] = nil end
      while total + #ids > LIM.maxRecipesTotal and #ids > 0 do ids[#ids] = nil end
      total = total + #ids
      if #ids > 0 then set.rids[p.name] = ids end
    end
  end
  return set
end

function Sync.Serialize(set)
  local recs = { "v1" }
  recs[#recs + 1] = table.concat({ "C", clean(set.class, 24), clean(set.race, 24),
    clampInt(set.level, 0, 200), clean(set.guild, 60) }, FS)
  local profs = {}
  for _, p in ipairs(set.professions or {}) do profs[#profs + 1] = p end
  table.sort(profs, function(a, b) return a.name < b.name end)
  for _, p in ipairs(profs) do
    recs[#recs + 1] = table.concat({ "P", clean(p.name, 40), clampInt(p.skill, 0, 9999), clampInt(p.max, 0, 9999) }, FS)
  end
  for _, p in ipairs(profs) do
    local ids = set.rids and set.rids[p.name]
    if ids and #ids > 0 then
      local parts, prev = {}, 0
      for _, id in ipairs(ids) do parts[#parts + 1] = b36(id - prev) prev = id end
      recs[#recs + 1] = table.concat({ "R", clean(p.name, 40), table.concat(parts, ",") }, FS)
    end
  end
  return table.concat(recs, RS)
end

-- Prüft und zerlegt einen Datenteil. Liefert Set oder nil, Grund.
function Sync.Parse(payload)
  if type(payload) ~= "string" or #payload == 0 or #payload > LIM.maxPayload then return nil, "Länge" end
  local recs = split(payload, RS)
  if recs[1] ~= "v1" then return nil, "Version" end
  if #recs > 2 + 2 * LIM.maxProfs then return nil, "zu viele Records" end
  local set = { professions = {}, rids = {} }
  local haveC, total, profSet = false, 0, {}
  for i = 2, #recs do
    local f = split(recs[i], FS)
    local t = f[1]
    if t == "C" then
      if haveC or #f ~= 5 then return nil, "C-Record" end
      haveC = true
      if not (okText(f[2], 24, true) and (f[2] == "" or f[2]:match("^[%u_]+$"))) then return nil, "Klasse" end
      if not (okText(f[3], 24, true) and (f[3] == "" or f[3]:match("^[%a_]+$"))) then return nil, "Rasse" end
      local lvl = toInt(f[4], 0, 200)
      if not lvl then return nil, "Level" end
      if not okText(f[5], 60, true) then return nil, "Gilde" end
      set.class, set.race, set.level, set.guild = f[2], f[3], lvl, f[5]
    elseif t == "P" then
      if #f ~= 4 or #set.professions >= LIM.maxProfs then return nil, "P-Record" end
      local skill, max = toInt(f[3], 0, 9999), toInt(f[4], 0, 9999)
      if not (okText(f[2], 40, false) and skill and max) or profSet[f[2]] then return nil, "Beruf" end
      profSet[f[2]] = true
      set.professions[#set.professions + 1] = { name = f[2], skill = skill, max = max }
    elseif t == "R" then
      if #f ~= 3 or not okText(f[2], 40, false) or not profSet[f[2]] or set.rids[f[2]] then return nil, "R-Record" end
      local ids, prev = {}, 0
      for _, d in ipairs(split(f[3], ",")) do
        if #d == 0 or #d > 7 or not d:match("^[0-9a-z]+$") then return nil, "Rezept-ID" end
        local delta = tonumber(d, 36)
        if not delta or delta < 1 then return nil, "Rezept-Delta" end
        prev = prev + delta
        if prev > LIM.maxId then return nil, "Rezept-ID zu groß" end
        ids[#ids + 1] = prev
        total = total + 1
        if #ids > LIM.maxRecipesProf or total > LIM.maxRecipesTotal then return nil, "zu viele Rezepte" end
      end
      set.rids[f[2]] = ids
    else
      -- unbekannter Record-Typ (neuere Version): ignorieren, nicht abbrechen
      if not okText(t, 4, false) then return nil, "Recordtyp" end
    end
  end
  if not haveC then return nil, "ohne C-Record" end
  return set
end

-- ---------------------------------------------------------------- Eigene Sets
local function ownKeys()
  local db = ns.DB()
  local keys = {}
  if db and type(db.chars) == "table" then
    for key, c in pairs(db.chars) do
      if type(c) == "table" and c.class and validOwner(key) then keys[#keys + 1] = key end
    end
  end
  table.sort(keys)
  while #keys > LIM.maxOwnSets do keys[#keys] = nil end
  return keys
end

-- Berechnet Sets neu, wenn sich c.updated geändert hat. Gibt Liste geänderter Schlüssel zurück.
function Sync.RefreshOwn()
  local db = ns.DB()
  local changed = {}
  if not db then return changed end
  db.syncMeta = type(db.syncMeta) == "table" and db.syncMeta or {}
  for _, key in ipairs(ownKeys()) do
    local c = db.chars[key]
    local cache = st.own[key]
    if not cache or cache.updated ~= c.updated or cache.source ~= c then
      local set = normalizeOwn(c)
      local payload = Sync.Serialize(set)
      local sum = Sync.Checksum(payload)
      local m = db.syncMeta[key]
      if type(m) ~= "table" or m.sum ~= sum then
        m = { sum = sum, stamp = math.max(now(), (type(m) == "table" and tonumber(m.stamp) or 0) + 1) }
        db.syncMeta[key] = m
        changed[#changed + 1] = key
      end
      st.own[key] = { updated = c.updated, source = c, set = set, payload = payload, sum = sum, stamp = m.stamp }
    end
  end
  return changed
end

local function ownEntries()
  Sync.RefreshOwn()
  local list = {}
  for _, key in ipairs(ownKeys()) do
    local o = st.own[key]
    if o then list[#list + 1] = { owner = key, stamp = o.stamp, sum = o.sum } end
  end
  return list
end

local function nameParts(key)
  local realm, name = tostring(key):match("^(.*)%-([^%-]+)$")
  return name, realm
end

-- true, wenn der Besitzer einer meiner eigenen Chars ist (auch bei Platzhalter-Realm).
local function isOwn(owner)
  local db = ns.DB()
  if not (db and type(db.chars) == "table") then return false end
  if db.chars[owner] ~= nil then return true end
  local n, r = nameParts(owner)
  for key in pairs(db.chars) do
    local n2, r2 = nameParts(key)
    if n2 and n2 == n and (r2 == r or r2 == ns.REALM_FALLBACK or r == ns.REALM_FALLBACK) then return true end
  end
  return false
end

local function profNames(list)
  local t, n = {}, 0
  for _, p in ipairs(type(list) == "table" and list or {}) do
    if type(p) == "table" and type(p.name) == "string" then t[p.name] = true n = n + 1 end
  end
  return t, n
end

local function sameProfs(a, b)
  local ta, na = profNames(a)
  local tb, nb = profNames(b)
  if na == 0 or na ~= nb then return false end
  for k in pairs(ta) do if not tb[k] then return false end end
  return true
end

-- true, wenn der Schlüssel ein alter Vornamen-Schlüssel (ohne Leerzeichen) ist, der zu genau EINEM eigenen
-- Char passt (gleicher erster Namensteil; mit set zusätzlich Klasse und Level oder Berufe gleich).
-- Das ist das Echo eines eigenen Chars, den ein altes Addon unter dem Vornamen zurückschickt.
local function isEcho(owner, set)
  local db = ns.DB()
  if not (db and type(db.chars) == "table") then return false end
  local n, r = nameParts(owner)
  if not n or n:find("%s") or n == "" then return false end
  local hits = 0
  for key, c in pairs(db.chars) do
    local n2, r2 = nameParts(key)
    local first = n2 and n2:match("^(%S+)")
    if first == n and type(c) == "table" and (r2 == r or r2 == ns.REALM_FALLBACK or r == ns.REALM_FALLBACK) then
      local ok = true
      if set then
        local cls, cls2 = tostring(set.class or ""):upper(), tostring(c.class or ""):upper()
        ok = cls ~= "" and cls == cls2
          and ((tonumber(set.level) ~= nil and tonumber(set.level) == tonumber(c.level)) or sameProfs(set.professions, c.professions))
      end
      if ok then hits = hits + 1 end
    end
  end
  return hits == 1
end

local function guildTable(create)
  local db, g = ns.DB(), Sync.GuildName()
  if not (db and g) then return nil end
  if type(db.guild) ~= "table" then
    if not create then return nil end
    db.guild = {}
  end
  if type(db.guild[g]) ~= "table" then
    if not create then return nil end
    db.guild[g] = {}
  end
  return db.guild[g]
end

-- Alter Vornamen-Schlüssel eines ANDEREN Spielers (z. B. "Forever-Klausi" neben "Forever-Klausi Combat"):
-- liefert den Schlüssel des einzigen Sets, das ihn ersetzt (gleicher erster Namensteil und
-- (Klasse gleich und (Level oder Berufe gleich))). Der Überbringer (from) zählt nicht: er ist nicht der Besitzer.
-- Bei 0 oder mehreren Kandidaten nil.
local function supersededBy(gt, owner, e)
  if type(gt) ~= "table" or type(e) ~= "table" then return nil end
  local n, r = nameParts(owner)
  if not n or n == "" or n:find("%s") then return nil end
  local found
  for key, o in pairs(gt) do
    if key ~= owner and type(o) == "table" then
      local n2, r2 = nameParts(key)
      local first = n2 and n2:match("^(%S+)")
      if first == n and n2 ~= n and (r2 == r or r2 == ns.REALM_FALLBACK or r == ns.REALM_FALLBACK) then
        local cls, cls2 = tostring(e.class or ""):upper(), tostring(o.class or ""):upper()
        local same = cls ~= "" and cls == cls2
          and ((tonumber(e.level) ~= nil and tonumber(e.level) == tonumber(o.level)) or sameProfs(e.professions, o.professions))
        if same then
          if found then return nil end
          found = key
        end
      end
    end
  end
  return found
end

-- Führt alte Vornamen-Sets fremder Spieler mit dem neuen Set zusammen (verwirft das alte).
function Sync.MergeOldSets()
  local gt = guildTable(false)
  if not gt then return 0 end
  local drop = {}
  for owner, e in pairs(gt) do
    local new = supersededBy(gt, owner, e)
    if new then drop[#drop + 1] = { owner, new } end
  end
  table.sort(drop, function(a, b) return a[1] < b[1] end)
  local n = 0
  for _, d in ipairs(drop) do
    -- Erneut prüfen: ein früher Treffer kann das Ziel schon entfernt haben.
    if gt[d[1]] and supersededBy(gt, d[1], gt[d[1]]) then
      st.replaced[d[1]] = tonumber(gt[d[1]].stamp) or 0
      gt[d[1]] = nil
      n = n + 1
      ns.Log("INFO", "Altes Fremd-Set zusammengeführt: " .. tostring(d[1]) .. " -> " .. tostring(d[2]))
    end
  end
  return n
end

local function heldSet(owner)
  if st.own[owner] then
    local o = st.own[owner]
    return { stamp = o.stamp, sum = o.sum, payload = o.payload, own = true }
  end
  local gt = guildTable(false)
  local e = gt and gt[owner]
  if type(e) == "table" and type(e.professions) == "table" and type(e.rids) == "table" then
    local payload = Sync.Serialize(e)
    return { stamp = tonumber(e.stamp) or 0, sum = e.sum, payload = payload }
  end
end

-- Alle gehaltenen Sets (eigene zuerst), neueste zuerst, begrenzt.
local function heldEntries()
  local list = ownEntries()
  local gt = guildTable(false)
  local extra = {}
  if gt then
    for owner, e in pairs(gt) do
      if type(e) == "table" and validOwner(owner) and type(e.sum) == "string" and not isEcho(owner, e) then
        extra[#extra + 1] = { owner = owner, stamp = tonumber(e.stamp) or 0, sum = e.sum }
      end
    end
  end
  table.sort(extra, function(a, b) if a.stamp ~= b.stamp then return a.stamp > b.stamp end return a.owner < b.owner end)
  for _, e in ipairs(extra) do
    if #list >= LIM.maxHeldList then break end
    list[#list + 1] = e
  end
  return list
end

-- ---------------------------------------------------------------- Rezeptnamen
local nameCache, nameFail = {}, {}
local function ownName(id)
  local db = ns.DB()
  if not (db and type(db.chars) == "table") then return nil end
  for _, c in pairs(db.chars) do
    if type(c) == "table" and type(c.recipes) == "table" then
      for _, recs in pairs(c.recipes) do
        local n = type(recs) == "table" and recs[id]
        if type(n) == "string" and n ~= "" then return n end
      end
    end
  end
end

local function apiName(id)
  local ok, r = ns.Call("C_Spell.GetSpellInfo", id)
  if ok and type(r) == "table" and type(r.name) == "string" and r.name ~= "" then return r.name end
  local ok2, n2 = ns.Call("GetSpellInfo", id)
  if ok2 and type(n2) == "string" and n2 ~= "" then return n2 end
  local ok3, info = ns.Call("C_TradeSkillUI.GetRecipeInfo", id)
  if ok3 and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then return info.name end
end

-- Name für eine Rezept-ID; nil, wenn (noch) nicht auflösbar. Fehlschläge werden 120 s gemerkt.
function Sync.RecipeName(id)
  local n = nameCache[id]
  if n then return n end
  if nameFail[id] and Comm.Now() < nameFail[id] then return nil end
  n = ownName(id) or apiName(id)
  if n and not Comm.Secret(n) and not n:find("|") then
    nameCache[id] = n
    return n
  end
  nameFail[id] = Comm.Now() + 120
  return nil
end

-- ---------------------------------------------------------------- Fremde Daten für die UI
local viewCache = setmetatable({}, { __mode = "k" })

local function buildView(e)
  local recipes, unres = {}, false
  for prof, ids in pairs(e.rids) do
    if type(prof) == "string" and type(ids) == "table" then
      local r = {}
      for _, id in ipairs(ids) do
        local n = Sync.RecipeName(id)
        if not n then n = string.format(L.RECIPE_UNKNOWN, id) unres = true end
        r[id] = n
      end
      recipes[prof] = r
    end
  end
  return {
    sum = e.sum, retryAt = unres and (Comm.Now() + 120) or nil,
    c = { class = e.class ~= "" and e.class or nil, race = e.race, level = e.level, guild = e.guild ~= "" and e.guild or nil,
      professions = e.professions, recipes = recipes, updated = e.stamp },
  }
end

function Sync.GuildEntries()
  local out = {}
  local db, g = ns.DB(), Sync.DisplayGuild()
  local gt = db and g and type(db.guild) == "table" and db.guild[g]
  if type(gt) ~= "table" then return out end
  for owner, e in pairs(gt) do
    if validOwner(owner) and type(e) == "table" and type(e.professions) == "table" and type(e.rids) == "table"
      and not isEcho(owner, e) and not supersededBy(gt, owner, e) then
      local v = viewCache[e]
      if not v or v.sum ~= e.sum or (v.retryAt and Comm.Now() >= v.retryAt) then
        v = buildView(e)
        viewCache[e] = v
      end
      out[#out + 1] = { key = owner, c = v.c, source = "guild", from = e.from, stamp = e.stamp, got = e.got }
    end
  end
  return out
end

function Sync.GuildCount()
  local db, g = ns.DB(), Sync.DisplayGuild()
  local gt = db and g and type(db.guild) == "table" and db.guild[g]
  local n = 0
  if type(gt) == "table" then
    for owner, e in pairs(gt) do
      if not (type(e) == "table" and (isEcho(owner, e) or supersededBy(gt, owner, e))) then n = n + 1 end
    end
  end
  return n
end

-- Entfernt gespeicherte Echo-Einträge (alter Vornamen-Schlüssel eines eigenen Chars) aus der Gilden-Tabelle.
function Sync.PurgeEchoes()
  local gt = guildTable(false)
  if not gt then return 0 end
  local n = 0
  for owner, e in pairs(gt) do
    if type(e) == "table" and isEcho(owner, e) then
      gt[owner] = nil
      n = n + 1
      ns.Log("INFO", "Echo eines eigenen Chars (alter Schlüssel) entfernt: " .. tostring(owner))
    end
  end
  return n + Sync.MergeOldSets()
end

-- ---------------------------------------------------------------- Peers
local function peer(sender)
  if ns.IsSelfName(sender) then return nil end
  local s = short(sender)
  local p = st.peers[s]
  if not p then
    if Sync.PeerCount() >= 500 then return nil end
    p = { first = Comm.Now() }
    st.peers[s] = p
  end
  p.target, p.heard = sender, Comm.Now()
  return p
end

-- Eigene Chars sind nie Peers (auch alte Einträge aus früheren Versionen nicht).
function Sync.PurgeSelfPeers()
  local n = 0
  for name in pairs(st.peers) do
    if ns.IsSelfName(name) then st.peers[name] = nil n = n + 1 end
  end
  if n > 0 and ns.Log then ns.Log("INFO", "Selbst-Peers entfernt: " .. n) end
  return n
end

function Sync.PeerCount()
  local n = 0
  for name in pairs(st.peers) do
    if not ns.IsSelfName(name) then n = n + 1 end
  end
  return n
end

local function allow(sender)
  local s, clock = short(sender), Comm.Now()
  local b = st.buckets[s]
  if not b then
    b = { t = BCAP, at = clock }
    st.buckets[s] = b
  end
  b.t = math.min(BCAP, b.t + (clock - b.at) * BRATE)
  b.at = clock
  if b.t < 1 then return false end
  b.t = b.t - 1
  return true
end

local function isSelf(sender)
  return ns.IsSelfName(sender)
end

-- ---------------------------------------------------------------- Senden
local function ver()
  local v = tostring(ns.GetVersion and ns.GetVersion() or "?"):gsub("[^%w%.%-_]", "")
  return cut(v, 16)
end

-- v0.15.0: Fähigkeits-Flag ":REQ" am Ende = "nimmt Anfragen über das Addon an". Ältere Versionen lesen nur ":r" an
-- Stelle 4 und ignorieren alles andere; ein Hello ohne ":r" beantworten sie wie bisher.
local function helloText(reply)
  -- v0.16.1 (W3): REQ nur melden, wenn Anfragen auch ankommen können: Annahme an UND Modern-Stil aktiv (nur dort gibt es
  -- die Seite "Mein Charakter"); sonst würden Anfragen unbemerkt in der Datenbank landen.
  local req = ns.Requests and ns.Requests.Accepting and ns.Requests.Accepting()
  return "H:" .. PROTO .. ":" .. ver() .. (reply and ":r" or "") .. (req and ":REQ" or "")
end
Sync.HelloText = helloText

-- Gegenstelle für das Anfrage-Modul: Protokoll, Version, REQ-Flag, Whisper-Ziel (nie Roh-Tabelle)
function Sync.PeerInfo(name)
  local p = st.peers[short(name)]
  if not p then return nil end
  return { proto = p.proto, ver = p.ver, req = p.req == true, target = p.target }
end

function Sync.ReqPeerCount()
  local n = 0
  for _, p in pairs(st.peers) do if p.req == true and p.proto == PROTO then n = n + 1 end end
  return n
end

-- Fingerabdruck-Liste in Nachrichten packen und senden.
local function sendSets(chan, target, entries, prio)
  local msg, n = "S:", 0
  local function flush()
    if n > 0 then Comm.Send(chan, target, msg, prio) end
    msg, n = "S:", 0
  end
  for _, e in ipairs(entries) do
    local item = e.owner .. ":" .. e.stamp .. ":" .. e.sum
    local add = (n > 0 and "," or "") .. item
    if n >= LIM.maxSEntries or #msg + #add > Comm.MAX_LEN - 6 then flush() add = item end
    msg = msg .. add
    n = n + 1
  end
  flush()
end

local function sendData(target, owner)
  local h = heldSet(owner)
  if not h or Sync.Checksum(h.payload) ~= h.sum then return false end
  local head = "D:" .. owner .. ":" .. h.stamp .. ":" .. h.sum .. ":"
  local size = LIM.chunkMsg - #head - 6 -- 6 = "99/99:"
  if size < 40 then return false end
  local n = math.ceil(#h.payload / size)
  if n > LIM.maxChunks then return false end
  for i = 1, n do
    local part = h.payload:sub((i - 1) * size + 1, i * size)
    Comm.Send("WHISPER", target, head .. i .. "/" .. n .. ":" .. part, "BULK")
    stats.chunks = stats.chunks + 1
  end
  return true
end

function Sync.Hello(manual)
  if not Sync.Enabled() or not Sync.GuildName() then return false end
  st.helloSent = true
  st.changed = {}
  Comm.Send("GUILD", nil, helloText(false), "NORMAL")
  sendSets("GUILD", nil, ownEntries(), "BULK")
  st.lastHello = Comm.Now()
  return true
end

-- Geänderte eigene Sets nach kurzer Wartezeit melden (Debounce).
local function scheduleAnnounce()
  if st.announcePending then return end
  st.announcePending = true
  Comm.Later(20, function()
    st.announcePending = false
    if not (Sync.Enabled() and st.helloSent and Sync.GuildName()) then return end
    local entries, ch = {}, st.changed
    st.changed = {}
    for key in pairs(ch) do
      local o = st.own[key]
      if o then entries[#entries + 1] = { owner = key, stamp = o.stamp, sum = o.sum } end
    end
    table.sort(entries, function(a, b) return a.owner < b.owner end)
    if #entries > 0 then sendSets("GUILD", nil, entries, "NORMAL") end
  end)
end

function Sync.CheckOwn()
  if not (st.helloSent and Sync.Enabled()) then return end
  local ch = Sync.RefreshOwn()
  if #ch > 0 then
    for _, k in ipairs(ch) do st.changed[k] = true end
    scheduleAnnounce()
  end
end

-- ---------------------------------------------------------------- Empfang
local function needed(owner, stamp, sum)
  local gt = guildTable(false)
  local e = gt and gt[owner]
  if type(e) ~= "table" then return true end
  return (tonumber(e.stamp) or 0) < stamp and e.sum ~= sum
end

local function consider(owner, stamp, sum, sender)
  if not needed(owner, stamp, sum) then return end
  local w = st.wantBy[owner]
  if w then
    if w.stamp >= stamp then return end
    w.stamp, w.sum, w.target = stamp, sum, sender
    return
  end
  if #st.want >= LIM.maxWant then return end
  w = { owner = owner, stamp = stamp, sum = sum, target = sender }
  st.want[#st.want + 1] = w
  st.wantBy[owner] = w
end

local function onHello(sender, channel, text)
  local f = split(text, ":")
  local proto = toInt(f[2], 1, 9999)
  local v = f[3]
  if not proto or type(v) ~= "string" or #v > 16 or not v:match("^[%w%.%-_]*$") then return reject("H ungültig") end
  local p = peer(sender)
  if not p then return reject("zu viele Peers") end
  local reply, req = false, false
  for i = 4, 5 do
    if f[i] == "r" then reply = true elseif f[i] == "REQ" then req = true end -- Unbekanntes wird ignoriert
  end
  p.proto, p.ver, p.req = proto, v, req
  if channel == "GUILD" then p.viaGuild = true end
  -- v0.16.1 (W1) / v0.16.2 (N2): ein gültiges Hello (Gilde oder Whisper) beweist "online + Mitglied" und löst das
  -- einmalige Nachsenden vorgemerkter Antworten aus, auch ohne REQ-Flag (die Prüfung in Requests bleibt die gleiche).
  if proto == PROTO and ns.Requests and ns.Requests.OnPeerHello then pcall(ns.Requests.OnPeerHello, sender, channel) end
  if ns.Update and ns.Update.Seen then pcall(ns.Update.Seen, sender, v) end -- Update-Hinweis (nur Version, geprüft)
  if reply or channel ~= "GUILD" or proto ~= PROTO then return end
  local s, clock = short(sender), Comm.Now()
  if st.lastReply[s] and clock - st.lastReply[s] < HELLO_COOLDOWN then return end
  st.lastReply[s] = clock
  Comm.Later(Comm.Random(2, 10), function()
    if not Sync.Enabled() then return end
    Comm.Send("WHISPER", sender, helloText(true), "NORMAL")
    -- nur wenige "Responder" schicken ihre ganze Liste (Rest antwortet nur mit Hello)
    local chance = math.min(1, RESPONDERS / math.max(1, Sync.PeerCount()))
    if Comm.Random(0, 1) < chance then sendSets("WHISPER", sender, heldEntries(), "BULK") end
  end)
end

local function onSets(sender, channel, text)
  local p = st.peers[short(sender)]
  if p and p.proto and p.proto ~= PROTO then return end
  local entries = split(text:sub(3), ",")
  if #entries > LIM.maxSEntries then return reject("S zu lang") end
  local t = now()
  for _, e in ipairs(entries) do
    local owner, stamp, sum = e:match("^([^:]+):(%d+):(%x+)$")
    stamp = owner and toInt(stamp, 1000000000, 99999999999)
    if not (owner and stamp and #sum == 8 and validOwner(owner)) or stamp > t + DAY then
      reject("S-Eintrag ungültig")
    elseif not isOwn(owner) and not isEcho(owner) and not (st.replaced[owner] and stamp <= st.replaced[owner]) then
      consider(owner, stamp, sum, sender)
    end
  end
  if not peer(sender) then return reject("zu viele Peers") end
end

local function onRequest(sender, channel, text)
  if channel ~= "WHISPER" then return reject("G nicht per Whisper") end
  local owner = text:sub(3)
  if not validOwner(owner) then return reject("G ungültig") end
  local key, clock = short(sender) .. "\1" .. owner, Comm.Now()
  if st.served[key] and clock - st.served[key] < SERVE_COOLDOWN then return reject("G zu oft") end
  if Comm.QueueLength() > 250 then return reject("G ausgelastet") end
  st.served[key] = clock
  if sendData(sender, owner) then stats.served = stats.served + 1 end
end

function Sync.Ingest(owner, stamp, sum, payload, sender)
  if Sync.Checksum(payload) ~= sum then stats.badsum = stats.badsum + 1 reject("Prüfsumme") ns.Log("ERROR", "Sync Prüfsumme falsch: Set " .. tostring(owner) .. " von " .. short(sender)) return false end
  local set, why = Sync.Parse(payload)
  if not set then reject("Parse: " .. tostring(why)) return false end
  if isOwn(owner) then reject("eigener Char") return false end
  if isEcho(owner, set) then
    ns.Log("INFO", "Echo eines eigenen Chars (alter Schlüssel) von " .. short(sender) .. " verworfen: " .. tostring(owner))
    return false
  end
  if stamp > now() + DAY then reject("Stempel in der Zukunft") return false end
  local gt = guildTable(true)
  if not gt then return false end
  local old = gt[owner]
  if type(old) == "table" and (tonumber(old.stamp) or 0) >= stamp then stats.stale = stats.stale + 1 return false end
  if type(old) ~= "table" then
    local n = 0
    for _ in pairs(gt) do n = n + 1 end
    if n >= LIM.maxSets then reject("zu viele Sets") return false end
  end
  local s, clock = short(sender), Comm.Now()
  local a = st.accepted[s]
  if not a or clock - a.at > 3600 then a = { at = clock, n = 0 } st.accepted[s] = a end
  if a.n >= LIM.maxAcceptHour then reject("Stundenlimit") return false end
  a.n = a.n + 1
  gt[owner] = {
    class = set.class, race = set.race, level = set.level, guild = set.guild,
    professions = set.professions, rids = set.rids, stamp = stamp, sum = sum, from = s, got = now(),
  }
  stats.sets = stats.sets + 1
  ns.Log("INFO", "Sync Set gespeichert: " .. tostring(owner) .. " von " .. short(sender))
  Sync.MergeOldSets()
  st.lastExchange = now()
  st.uiAt = clock + 3
  return true
end

local function onData(sender, channel, text)
  if channel ~= "WHISPER" then return reject("D nicht per Whisper") end
  local owner, stamp, sum, i, n, data = text:match("^D:([^:]+):(%d+):(%x+):(%d+)/(%d+):(.*)$")
  stamp, i, n = owner and toInt(stamp, 1000000000, 99999999999), owner and toInt(i, 1, 99), owner and toInt(n, 1, 99)
  if not (owner and stamp and i and n and #sum == 8 and validOwner(owner)) or i > n or n > LIM.maxChunks then
    return reject("D ungültig")
  end
  local s = short(sender)
  local pend = st.pending[owner]
  if not pend or pend.from ~= s then return reject("D unaufgefordert") end
  local nowT = Comm.Now()
  pend.first = pend.first or nowT
  if nowT - pend.first > LIM.maxTransfer then
    st.partial[s .. "\1" .. owner], st.pending[owner] = nil, nil
    return reject("Transfer zu lang")
  end
  local key = s .. "\1" .. owner
  local part = st.partial[key]
  if not part or part.stamp ~= stamp or part.sum ~= sum or part.n ~= n then
    local cnt = 0
    for _ in pairs(st.partial) do cnt = cnt + 1 end
    if cnt >= 60 then return reject("zu viele Teiltransfers") end
    part = { stamp = stamp, sum = sum, n = n, parts = {}, got = 0, bytes = 0, t = nowT }
    st.partial[key] = part
  end
  if not part.parts[i] then
    pend.t, part.t = nowT, nowT -- Frist ab dem letzten NEUEN Stück; Wiederholungen verlängern nichts
    part.parts[i] = data
    part.got = part.got + 1
    part.bytes = part.bytes + #data
    if part.bytes > LIM.maxPayload then st.partial[key] = nil st.pending[owner] = nil return reject("D zu groß") end
  end
  if part.got == n then
    st.partial[key], st.pending[owner] = nil, nil
    local ok = Sync.Ingest(owner, stamp, sum, table.concat(part.parts, "", 1, n), sender)
    if ok then stats.accepted = stats.accepted + 1 end
  end
end

-- v0.15.0: Anfragen über das Addon (Q = Anfrage, R = Antwort). Prüfung und Speicherung: Requests.lua.
Sync.util = { short = short, split = split, toInt = toInt, clean = clean, cut = cut, okText = okText, reject = reject }
local function onReqMsg(sender, channel, text)
  if ns.Requests and ns.Requests.OnMessage then ns.Requests.OnMessage(sender, channel, text) end
end

local HANDLERS = { H = onHello, S = onSets, G = onRequest, D = onData, Q = onReqMsg, R = onReqMsg }

function Sync.OnMessage(prefix, text, channel, sender)
  if prefix ~= Comm.PREFIX then return end
  stats.recv = stats.recv + 1
  if Comm.Secret(text) or Comm.Secret(sender) or Comm.Secret(channel) then return reject("geheim") end
  if type(text) ~= "string" or type(sender) ~= "string" or type(channel) ~= "string" then return reject("Typ") end
  if #text < 3 or #text > 255 or sender == "" or #sender > 64 then return reject("Länge") end
  if not Sync.Enabled() then return end
  if channel ~= "GUILD" and channel ~= "WHISPER" then return reject("Kanal") end
  if isSelf(sender) then stats.echo = stats.echo + 1 return end
  if not Sync.GuildName() then return reject("keine Gilde") end
  if channel == "WHISPER" and not isMember(sender) then
    -- Roster noch leer = unbekannt, nicht "Nichtmitglied": kurz zurückstellen, nach dem Roster-Update erneut prüfen.
    if roster.count == 0 and #st.deferred < 20 then
      st.deferred[#st.deferred + 1] = { prefix = prefix, text = text, channel = channel, sender = sender, at = Comm.Now() }
      stats.recv = stats.recv - 1 -- beim erneuten Prüfen wird er wieder gezählt
      Sync.UpdateRoster(true)
      return
    end
    return reject("Whisper von Nichtmitglied")
  end
  if not allow(sender) then
    -- v0.16.1: nie Namen ins Log bei Flut (nur Zähler in rejects/Debug)
    return reject("Rate-Limit")
  end
  if text:sub(2, 2) ~= ":" then return reject("Format") end
  local h = HANDLERS[text:sub(1, 1)]
  if not h then return end -- unbekannter Typ (neuere Version): still ignorieren
  if channel == "GUILD" then
    local p = peer(sender)
    if p then p.viaGuild = true end
  end
  local kind = text:sub(1, 1)
  if kind ~= "Q" and kind ~= "R" then -- Anfragen: nie Namen ins Log
    ns.Log("INFO", "Sync " .. kind .. " von " .. short(sender) .. " (" .. channel .. ", " .. #text .. " Zeichen)")
  end
  local ok, err = pcall(h, sender, channel, text)
  if not ok then Comm.NoteError("Sync: " .. tostring(err)) end
end

-- ---------------------------------------------------------------- Anfragen-Pumpe, Aufräumen
function Sync.PumpRequests()
  if Comm.Locked() then st.lockSeen = Comm.Now() return end -- Chat gesperrt: keine neuen Anfragen
  local active = 0
  for _ in pairs(st.pending) do active = active + 1 end
  while active < LIM.maxActive and #st.want > 0 do
    local w = table.remove(st.want, 1)
    st.wantBy[w.owner] = nil
    if needed(w.owner, w.stamp, w.sum) and not st.pending[w.owner] then
      -- Die Frist zählt erst ab dem tatsächlichen Versand (onSent); bis dahin gilt die Anfrage als unversendet.
      local pend = { from = short(w.target), stamp = w.stamp, t = Comm.Now(), unsent = true }
      local function sent() if st.pending[w.owner] == pend then pend.unsent, pend.t = nil, Comm.Now() end end
      local function dropped()
        if st.pending[w.owner] ~= pend then return end
        st.pending[w.owner] = nil
        -- Ein verworfenes G wird je Besitzer/Stempel höchstens einmal neu vorgemerkt.
        local key = w.owner .. "\1" .. w.stamp
        if Sync.Enabled() and not st.requeued[key] and not st.wantBy[w.owner] and #st.want < LIM.maxWant
          and needed(w.owner, w.stamp, w.sum) then
          st.requeued[key] = Comm.Now()
          local nw = { owner = w.owner, stamp = w.stamp, sum = w.sum, target = w.target }
          st.want[#st.want + 1] = nw
          st.wantBy[w.owner] = nw
        end
      end
      if Comm.Send("WHISPER", w.target, "G:" .. w.owner, "NORMAL", sent, dropped) then
        st.pending[w.owner] = pend
        stats.requests = stats.requests + 1
        active = active + 1
      end
    end
  end
end

local function purge()
  local clock = Comm.Now()
  if Comm.Locked() then st.lockSeen = clock end
  local floor = st.lockSeen or -1e9 -- Zeit einer Chat-Sperre zählt nicht zur Frist
  for owner, p in pairs(st.pending) do
    if not p.unsent and clock - math.max(p.t, floor) > TIMEOUT then st.pending[owner] = nil end
  end
  for key, p in pairs(st.partial) do
    if clock - math.max(p.t or 0, floor) > TIMEOUT then st.partial[key] = nil end
  end
  for i = #st.deferred, 1, -1 do
    if clock - st.deferred[i].at > 30 then
      table.remove(st.deferred, i)
      reject("Whisper von Nichtmitglied")
    end
  end
  if #st.deferred > 0 then Sync.UpdateRoster(false) end -- Roster nachsehen, ohne auf ein Ereignis zu warten
  for k, t in pairs(st.requeued) do
    if clock - t > 600 then st.requeued[k] = nil end
  end
  for s, b in pairs(st.buckets) do
    if clock - b.at > 600 then st.buckets[s] = nil end
  end
  for k, t in pairs(st.served) do
    if clock - t > 600 then st.served[k] = nil end
  end
end

-- Fremde Sets löschen: 30 Tage ohne Update und weder Besitzer noch Absender im (frischen) Roster.
function Sync.Cleanup()
  if not rosterReliable() then return 0 end
  local gt = guildTable(false)
  if not gt then return 0 end
  local removed, limit = 0, now() - LIM.staleDays * DAY
  for owner, e in pairs(gt) do
    local last = type(e) == "table" and math.max(tonumber(e.got) or 0, tonumber(e.stamp) or 0) or 0
    if type(e) ~= "table" or (last < limit and roster.names[short(owner:match("^.*%-([^%-]+)$") or owner)] == nil
      and roster.names[short(e.from)] == nil) then
      gt[owner] = nil
      removed = removed + 1
    end
  end
  return removed
end

local nextAt = { pump = 0, check = 15, roster = 300, clean = 60 }
Comm.onTick = function(clock)
  if clock >= nextAt.pump then
    nextAt.pump = clock + 1
    if Sync.Enabled() then Sync.PumpRequests() end
    purge()
    if st.uiAt and clock >= st.uiAt then
      st.uiAt = nil
      if ns.RefreshWindow then pcall(ns.RefreshWindow) end
    end
  end
  if clock >= nextAt.check then
    nextAt.check = clock + 15
    if not st.started then Sync.Start() end -- Gilde war beim Login evtl. noch nicht bekannt
    Sync.CheckOwn()
  end
  if clock >= nextAt.roster then
    nextAt.roster = clock + 300
    if st.started then Sync.UpdateRoster(true) Sync.PurgeEchoes() end
  end
  if clock >= nextAt.clean then
    nextAt.clean = clock + 3600
    pcall(Sync.Cleanup)
    if ns.Requests then pcall(ns.Requests.Cleanup) end
  end
end

-- ---------------------------------------------------------------- Start, Schalter, Status
function Sync.Start()
  if st.started or not Sync.Enabled() or not ns.loaded then return false end
  if not Sync.GuildName() then return false end
  st.started = true
  Sync.PurgeSelfPeers()
  Sync.PurgeEchoes()
  ns.Log("INFO", "Sync gestartet, Gilde " .. tostring(Sync.GuildName()))
  Comm.Register()
  Sync.UpdateRoster(true)
  Comm.Later(Comm.Random(2, 10), function() Sync.Hello(false) end)
  return true
end

function Sync.SetEnabled(on)
  ns.Settings().syncEnabled = on and true or false
  if on then
    Sync.Start()
  else
    st.want, st.wantBy, st.pending, st.partial, st.deferred, st.requeued = {}, {}, {}, {}, {}, {}
    Comm.Clear() -- nichts mehr senden: auch die wartende Queue leeren
  end
  ns.Log("INFO", "Sync " .. (on and "eingeschaltet" or "ausgeschaltet"))
  ns.Print(on and L.SYNC_ENABLED or L.SYNC_DISABLED)
  if ns.RefreshWindow then pcall(ns.RefreshWindow) end
end

function Sync.SyncNow()
  if not Sync.Enabled() then ns.Print(L.SYNC_IS_OFF) return false end
  if not Sync.GuildName() then ns.Print(L.SYNC_NO_GUILD) return false end
  local clock = Comm.Now()
  if st.lastNow and clock - st.lastNow < SYNC_COOLDOWN then
    ns.Print(string.format(L.SYNC_WAIT, math.ceil(SYNC_COOLDOWN - (clock - st.lastNow))))
    return false
  end
  st.lastNow = clock
  Sync.UpdateRoster(true)
  if not st.started then Sync.Start() else Sync.Hello(true) end
  ns.Print(L.SYNC_NOW)
  return true
end

function Sync.StatusLine()
  if not Sync.Enabled() then return L.SYNC_LINE_OFF end
  if not Sync.InGuild() then return L.SYNC_LINE_NOGUILD end
  local members = Sync.PeerCount()
  local m = string.format(members == 1 and L.SYNC_MEMBER_1 or L.SYNC_MEMBER_N, members)
  if not st.lastExchange then return string.format(L.SYNC_LINE_NEVER, m) end
  return string.format(L.SYNC_LINE, m, Sync.FormatAge(st.lastExchange))
end

-- true = Abgleich läuft (an und in einer Gilde): grüner Punkt in der Fußzeile
function Sync.Active() return Sync.Enabled() and Sync.InGuild() end

function Sync.DebugLines()
  local mode = Comm.SendMode()
  local lines = {}
  lines[#lines + 1] = "Sync: " .. (Sync.Enabled() and "an" or "aus") .. " | Protokoll " .. PROTO
    .. " | gestartet: " .. tostring(st.started == true) .. " | Gilde: " .. tostring(Sync.GuildName() or "-")
  lines[#lines + 1] = "Prefix '" .. Comm.PREFIX .. "' registriert: " .. (Comm.registered and "ja" or "|cffff4444NEIN|r")
    .. " | Senden über: " .. tostring(mode or "|cffff4444nichts|r")
  local pending = 0
  for _ in pairs(st.pending) do pending = pending + 1 end
  lines[#lines + 1] = "Peers: " .. Sync.PeerCount() .. " | Fremde Sets: " .. Sync.GuildCount() .. " | Queue: " .. Comm.QueueLength()
    .. " | offene Anfragen: " .. pending .. "/" .. #st.want .. " wartend | Roster: " .. roster.count
  lines[#lines + 1] = "Gesendet: " .. Comm.stats.sent .. " (CTL " .. Comm.stats.viaCTL .. ", direkt " .. Comm.stats.viaDirect
    .. ", verworfen " .. Comm.stats.dropped .. ", Wiederholungen " .. Comm.stats.retried .. ", pausiert " .. Comm.stats.paused .. ") | Empfangen: " .. stats.recv
    .. " | Sets gespeichert: " .. stats.sets .. " | Eigenes Echo: " .. stats.echo .. " | verworfen: " .. stats.rejected
  if ns.Update then lines[#lines + 1] = ns.Update.Line() end
  if ns.Requests then
    local okR, rl = pcall(ns.Requests.DebugLines)
    if okR and type(rl) == "table" then for _, l in ipairs(rl) do lines[#lines + 1] = l end end
  end
  local gt = guildTable(false)
  local owners = {}
  for owner, e in pairs(gt or {}) do if type(e) == "table" then owners[#owners + 1] = owner end end
  table.sort(owners)
  for _, owner in ipairs(owners) do
    local e = gt[owner]
    local nr = 0
    for _, ids in pairs(type(e.rids) == "table" and e.rids or {}) do
      if type(ids) == "table" then nr = nr + #ids end
    end
    lines[#lines + 1] = "Fremdes Set: " .. tostring(owner) .. " | Klasse " .. tostring(e.class or "?")
      .. " | Level " .. tostring(e.level or "?") .. " | Rezepte " .. nr .. " | from " .. tostring(e.from or "?")
  end
  local why = {}
  for k, v in pairs(rejects) do why[#why + 1] = k .. "=" .. v end
  table.sort(why)
  if #why > 0 then lines[#lines + 1] = "Verworfen wegen: " .. table.concat(why, ", ") end
  if #Comm.errors == 0 then
    lines[#lines + 1] = "Letzte Störungen: keine"
  else
    for _, e in ipairs(Comm.errors) do lines[#lines + 1] = "Störung: " .. e.msg end
  end
  return lines
end

-- ---------------------------------------------------------------- Events
ns.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
  Sync.OnMessage(prefix, text, channel, sender)
end)
ns.On("GUILD_ROSTER_UPDATE", function() Sync.UpdateRoster(false) end)
ns.On("PLAYER_ENTERING_WORLD", function() Sync.Start() end)
ns.On("PLAYER_GUILD_UPDATE", function() Sync.Start() end)
