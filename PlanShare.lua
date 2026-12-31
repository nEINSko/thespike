-- The Spike / PlanShare.lua
-- v0.16.0: Einkaufslisten teilen per Code (reiner Text). Kein Sync, kein Netzwerk, nichts wird gesendet oder in den Chat
-- geschrieben. Der Code wird NIE als Programm ausgeführt, nur geparst und streng geprüft.
-- Format "TSL1:<Nutzdaten>:<Prüfsumme>" (Beschreibung in DEVELOPMENT.md, Abschnitt "Einkaufslisten teilen"):
--   Nutzdaten  = base64url (ohne "=") dieser Bytes: [Namenslänge][Listenname UTF-8][Anzahl Rezepte]
--                dann je Rezept [id: 3 Byte][Feld: 2 Byte] mit Feld = Menge + 32768 * (Name folgt), danach bei Name [Länge][Name].
--   Prüfsumme  = Adler-32 über die Nutzdaten-Bytes, 4 Byte, base64url (6 Zeichen).
-- Alphabet des Codes: A-Z a-z 0-9 - _ : (druckbares ASCII, kein "|", nichts, was Chat/Discord verstümmelt).
local _, ns = ...
ns = ns or {}
local L = ns.L
local Plan = ns.Plan

local Share = {}
ns.PlanShare = Share

local PREFIX = "TSL1"
local MAX_INPUT, MAX_RECIPES, MAX_QTY, MAX_ID = 4000, 40, 999, 9999999
local NAME_LIST, NAME_RECIPE = 30, 24
local BUDGET_CHARS = 700                              -- Ziel: höchstens ~700 Zeichen; Rezeptnamen kommen nur hinein, solange es passt
local BUDGET_BYTES = math.floor((BUDGET_CHARS - #PREFIX - 1 - 1 - 6) * 3 / 4)
local ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

local stats = { exports = 0, checks = 0, imports = 0, errors = 0, lastErr = nil }

local function IsSecret(v)
  local f = rawget(_G, "issecretvalue")
  if type(f) ~= "function" then return false end
  local ok, res = pcall(f, v)
  return ok and res and true or false
end

-- ---------------------------------------------------------------- base64url
local DEC = {}
for i = 1, #ALPHA do DEC[ALPHA:sub(i, i)] = i - 1 end

local function B64Encode(s)
  local out, n = {}, #s
  for i = 1, n, 3 do
    local a, b, c = s:byte(i, i + 2)
    local v = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1, c2 = math.floor(v / 262144) % 64, math.floor(v / 4096) % 64
    local c3, c4 = math.floor(v / 64) % 64, v % 64
    out[#out + 1] = ALPHA:sub(c1 + 1, c1 + 1) .. ALPHA:sub(c2 + 1, c2 + 1)
    if b then out[#out + 1] = ALPHA:sub(c3 + 1, c3 + 1) end
    if c then out[#out + 1] = ALPHA:sub(c4 + 1, c4 + 1) end
  end
  return table.concat(out)
end

-- Rückgabe: Bytes | nil (ungültige Zeichen, unmögliche Länge, nicht kanonisch)
local function B64Decode(s)
  local n = #s
  if n % 4 == 1 then return nil end
  local out = {}
  local i = 1
  while i <= n do
    local v1, v2, v3, v4 = DEC[s:sub(i, i)], DEC[s:sub(i + 1, i + 1)], DEC[s:sub(i + 2, i + 2)], DEC[s:sub(i + 3, i + 3)]
    if not v1 or not v2 then return nil end
    local rest = n - i + 1
    if rest >= 4 then
      if not v3 or not v4 then return nil end
      local v = v1 * 262144 + v2 * 4096 + v3 * 64 + v4
      out[#out + 1] = string.char(math.floor(v / 65536), math.floor(v / 256) % 256, v % 256)
    elseif rest == 3 then
      if not v3 or v3 % 4 ~= 0 then return nil end
      local v = v1 * 262144 + v2 * 4096 + v3 * 64
      out[#out + 1] = string.char(math.floor(v / 65536), math.floor(v / 256) % 256)
    else -- rest == 2
      if v2 % 16 ~= 0 then return nil end
      out[#out + 1] = string.char(v1 * 4 + math.floor(v2 / 16))
    end
    i = i + 4
  end
  return table.concat(out)
end

-- ---------------------------------------------------------------- Prüfsumme (Adler-32, reines Lua)
local function Adler(s)
  local a, b = 1, 0
  for i = 1, #s do
    a = (a + s:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return string.char(math.floor(b / 256), b % 256, math.floor(a / 256), a % 256)
end

-- ---------------------------------------------------------------- Hilfen
-- Gültiges UTF-8 (keine Überlängen, keine Ersatzzeichen)?
local function ValidUtf8(s)
  local i, n = 1, #s
  while i <= n do
    local c = s:byte(i)
    local len, min
    if c < 128 then len, min = 1, 0
    elseif c >= 194 and c <= 223 then len, min = 2, 128
    elseif c >= 224 and c <= 239 then len, min = 3, 2048
    elseif c >= 240 and c <= 244 then len, min = 4, 65536
    else return false end
    if i + len - 1 > n then return false end
    local cp = len == 1 and c or (len == 2 and c - 192 or len == 3 and c - 224 or c - 240)
    for k = 1, len - 1 do
      local cc = s:byte(i + k)
      if cc < 128 or cc > 191 then return false end
      cp = cp * 64 + (cc - 128)
    end
    if len > 1 and (cp < min or cp > 1114111 or (cp >= 55296 and cp <= 57343)) then return false end
    i = i + len
  end
  return true
end

-- Name bereinigen (|c |r |H ... , Steuerzeichen, Länge); nil bei leer, ungültigem UTF-8 oder geheimem Wert
local function Clean(s, maxChars)
  if type(s) ~= "string" or IsSecret(s) or not ValidUtf8(s) then return nil end
  local c = Plan.CleanName(s)
  if not c then return nil end
  c = Plan.CutChars(c, maxChars):match("^%s*(.-)%s*$")
  if c == "" then return nil end
  return c
end

local function Num(v) if type(v) == "number" and v == v and not IsSecret(v) then return v end end

-- ---------------------------------------------------------------- Bekannte Rezepte (nur lesen, lokal)
-- Rückgabe: { [id] = { name, prof } } aus allen bekannten Charakteren und dem Katalog
local function KnownRecipes()
  local known = {}
  pcall(function()
    for _, e in ipairs(ns.GetAllChars and ns.GetAllChars() or {}) do
      for profRaw, recipes in pairs(type(e.c) == "table" and e.c.recipes or {}) do
        if type(recipes) == "table" and type(profRaw) == "string" then
          for id, name in pairs(recipes) do
            local n = Num(tonumber(id))
            if n and type(name) == "string" and not known[n] then
              known[n] = { name = name, prof = ns.ProfDisplay and ns.ProfDisplay(profRaw) or profRaw }
            end
          end
        end
      end
    end
  end)
  pcall(function()
    local db = ns.DB and ns.DB()
    for prof, t in pairs(db and type(db.catalog) == "table" and db.catalog or {}) do
      if type(t) == "table" and type(prof) == "string" then
        for id, e in pairs(t) do
          local n = Num(tonumber(id))
          if n and type(e) == "table" and type(e.name) == "string" and not known[n] then
            known[n] = { name = e.name, prof = ns.ProfDisplay and ns.ProfDisplay(prof) or prof }
          end
        end
      end
    end
  end)
  return known
end

-- ---------------------------------------------------------------- Export
-- Seal: Nutzdaten (Bytes) -> kompletter Code. Auch für Tests (gültige Prüfsumme um beliebige Bytes).
function Share.Seal(payload)
  return PREFIX .. ":" .. B64Encode(payload) .. ":" .. B64Encode(Adler(payload))
end

local function Id3(id) return string.char(math.floor(id / 65536), math.floor(id / 256) % 256, id % 256) end

-- name: Listenname; items: { { id, qty, name }, ... } (höchstens 40). Rückgabe: Code, { len, count, named } | nil, "empty"
function Share.Encode(name, items)
  if type(items) ~= "table" or #items == 0 then return nil, "empty" end
  local nm = Clean(name, NAME_LIST) or ""
  local list = {}
  for i = 1, math.min(#items, MAX_RECIPES) do
    local e = items[i]
    local id, qty = Num(tonumber(e.id)), Num(tonumber(e.qty))
    if id and qty then
      id, qty = math.floor(id), math.floor(qty)
      if id >= 1 and id <= MAX_ID and qty >= 1 then
        if qty > MAX_QTY then qty = MAX_QTY end
        local rn = Clean(e.name, NAME_RECIPE)
        if rn == "Rezept " .. id then rn = nil end -- Ersatzname: spart Platz, der Empfänger erzeugt ihn selbst
        list[#list + 1] = { id = id, qty = qty, name = rn }
      end
    end
  end
  if #list == 0 then return nil, "empty" end
  local size = 1 + #nm + 1 + 5 * #list
  for _, e in ipairs(list) do -- Namen nur, solange das Ziel (~700 Zeichen) hält, in Listenreihenfolge
    if e.name and size + 1 + #e.name <= BUDGET_BYTES then size = size + 1 + #e.name else e.name = nil end
  end
  local parts, named = { string.char(#nm), nm, string.char(#list) }, 0
  for _, e in ipairs(list) do
    local f = e.qty + (e.name and 32768 or 0)
    parts[#parts + 1] = Id3(e.id) .. string.char(math.floor(f / 256), f % 256)
    if e.name then parts[#parts + 1] = string.char(#e.name) .. e.name named = named + 1 end
  end
  local code = Share.Seal(table.concat(parts))
  return code, { len = #code, count = #list, named = named, total = #items }
end

-- Aktive Liste als Code. Rückgabe: Code, Info | nil, "empty"/"error"
function Share.Export()
  local ok, code, info = pcall(function()
    local items = Plan.List()
    return Share.Encode(Plan.ActiveName(), items)
  end)
  if not ok then return nil, "error" end
  if not code then return nil, info end
  stats.exports = stats.exports + 1
  return code, info
end

-- ---------------------------------------------------------------- Import: Prüfen (nur Parsen)
local function Parse(text)
  if type(text) ~= "string" or IsSecret(text) then return nil, "EMPTY" end
  if #text > MAX_INPUT then return nil, "LEN" end
  local s = text:gsub("\194\160", ""):gsub("%s+", ""):gsub("`", "") -- Leerzeichen, Zeilenumbrüche, Discord-Code-Zeichen
  if s == "" then return nil, "EMPTY" end
  if s:find("[^A-Za-z0-9_:%-]") then return nil, "CHARS" end
  if s:sub(1, 3) ~= "TSL" then return nil, "PREFIX" end
  if s:sub(1, #PREFIX + 1) ~= PREFIX .. ":" then return nil, "VERSION" end
  local body, crc = s:match("^" .. PREFIX .. ":([^:]+):([^:]*)$")
  if not body then return nil, "FORMAT" end
  local payload = B64Decode(body)
  if not payload then return nil, "DATA" end
  local want = B64Decode(crc)
  if not want or want ~= Adler(payload) then return nil, "CRC" end

  -- Nutzdaten lesen; jede Grenze wird geprüft
  local pos, n = 1, #payload
  local function take(k)
    if pos + k - 1 > n then return nil end
    local v = payload:sub(pos, pos + k - 1)
    pos = pos + k
    return v
  end
  local lb = take(1)
  if not lb then return nil, "DATA" end
  local nameRaw = take(lb:byte())
  if not nameRaw then return nil, "DATA" end
  local cb = take(1)
  if not cb then return nil, "DATA" end
  local count = cb:byte()
  if count == 0 then return nil, "NORECIPES" end
  if count > MAX_RECIPES then return nil, "TOOMANY" end
  local items, byId = {}, {}
  for _ = 1, count do
    local rec = take(5)
    if not rec then return nil, "DATA" end
    local b1, b2, b3, b4, b5 = rec:byte(1, 5)
    local id = b1 * 65536 + b2 * 256 + b3
    local f = b4 * 256 + b5
    local named = f >= 32768
    local qty = named and f - 32768 or f
    if id < 1 or id > MAX_ID or qty < 1 or qty > MAX_QTY then return nil, "VALUES" end
    local nm
    if named then
      local nl = take(1)
      local raw = nl and take(nl:byte())
      if not raw then return nil, "DATA" end
      nm = Clean(raw, NAME_RECIPE)
    end
    local e = byId[id]
    if e then -- doppelte Rezept-Nr.: Mengen zusammenfassen
      e.qty = math.min(MAX_QTY, e.qty + qty)
      e.name = e.name or nm
    else
      e = { id = id, qty = qty, name = nm }
      byId[id] = e
      items[#items + 1] = e
    end
  end
  if pos <= n then return nil, "DATA" end -- Reste hinter den Rezepten
  return { name = Clean(nameRaw, NAME_LIST), items = items }
end

-- Prüfen. Rückgabe: true, Vorschau | false, Fehlercode. Wirft nie.
-- Vorschau: { name, count, unknown, first = { { name, known }, ... }, items = { { id, name, prof, qty, known } } }
function Share.Check(text)
  stats.checks = stats.checks + 1
  local ok, data, err = pcall(Parse, text)
  if not ok then data, err = nil, "INTERNAL" end
  if not data then
    stats.errors = stats.errors + 1
    stats.lastErr = err or "INTERNAL"
    return false, stats.lastErr
  end
  local known = KnownRecipes()
  local pv = { name = data.name or L.SHARE_DEFAULT_NAME, count = #data.items, unknown = 0, first = {}, items = {} }
  for i, e in ipairs(data.items) do
    local k = known[e.id]
    local nm = (k and not IsSecret(k.name) and Plan.CutChars((k.name:gsub("|", "")), 80)) or e.name or ("Rezept " .. e.id)
    local item = { id = e.id, name = nm, prof = k and k.prof or "", qty = e.qty, known = k ~= nil }
    if not k then pv.unknown = pv.unknown + 1 end
    pv.items[i] = item
    if i <= 5 then pv.first[i] = { name = nm, known = k ~= nil } end
  end
  return true, pv
end

-- Als NEUE Liste speichern (wird aktiv). Rückgabe: true, id, Name | false, "limit"/"db"/"internal"
function Share.Save(pv)
  local ok, a, b, c = pcall(function()
    if type(pv) ~= "table" or type(pv.items) ~= "table" or #pv.items == 0 then return false, "internal" end
    local items = {}
    for i, e in ipairs(pv.items) do
      items[i] = { id = e.id, name = e.name, prof = e.prof or "", qty = e.qty }
    end
    return Plan.Import(pv.name, items)
  end)
  if not ok then return false, "internal" end
  if a then stats.imports = stats.imports + 1
  else stats.errors = stats.errors + 1 stats.lastErr = (b == "limit" and "LIMIT") or "SAVE" end
  return a, b, c
end

-- Fehlertext in Klartext
function Share.ErrorText(code)
  return L["SHARE_ERR_" .. tostring(code)] or L.SHARE_ERR_INTERNAL
end

-- ---------------------------------------------------------------- Debug-Log (nur Zahlen und Fehlercode, nie Inhalte/Namen)
function Share.Lines()
  return { "Teilen: Exporte " .. stats.exports .. " | Prüfungen " .. stats.checks .. " | Importe gespeichert " .. stats.imports
    .. " | Fehler " .. stats.errors .. " | letzter Importfehler: " .. (stats.lastErr or "-") }
end

Share.MAX_INPUT, Share.MAX_RECIPES, Share.MAX_QTY, Share.BUDGET_CHARS = MAX_INPUT, MAX_RECIPES, MAX_QTY, BUDGET_CHARS
Share.Stats = function() return stats end
