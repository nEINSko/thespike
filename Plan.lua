-- The Spike / Plan.lua
-- v0.13.0: Einkaufsliste (Rezept-Planer). Reine Daten und Logik, die Oberfläche steht in UI/ModernPlan.lua.
-- Listen (0.14.0): db.plans = { order, lists = { [id] = { name, items = { { id = recipeID, name, prof, qty (1-999) }, ... }, updated } },
--   active }, höchstens 20 Listen mit je 40 Rezepten, pro Account. Die alte Liste db.plan wird einmal als "Meine Liste" übernommen.
-- Zutaten: C_TradeSkillUI.GetRecipeSchematic(recipeID, false).reagentSlotSchematics[i] mit quantityRequired und
--   reagents[1].itemID (Feldnamen aus Reagents.lua / Messung 0.8.1). Je Slot zählt das erste Reagens.
-- Besitz: C_Item.GetItemCount(itemID) (Taschen). Bank: Zahlen vom letzten Öffnen der Bank (db.bank[Char] = { at, items }),
--   nie live. Keine Preise, keine Post, kein Händler-Scan, keine Gildenbank.
-- Störungsfreiheit: keine Hooks, keine Chatzeilen. GET_ITEM_INFO_RECEIVED ist nur angemeldet, solange die Einkaufsliste
--   im Fenster offen ist (Plan.Open/Plan.Close). BAG_UPDATE_DELAYED zusätzlich, solange die BANK offen ist (0.13.1: der
--   Bankstand wird bei Entnahme nachgezählt, höchstens alle 2 s, Handler nur ScanBank). OnUpdate nur in diesen Zeiten.
local _, ns = ...
ns = ns or {}
local L = ns.L

local Plan = {}
ns.Plan = Plan

local MAX_RECIPES, MAX_QTY = 40, 999              -- 0.14.0: 40 Rezepte je Liste (vorher 100)
local MAX_LISTS, MAX_NAME, HARD_MAX = 20, 30, 100  -- HARD_MAX: Notgrenze beim Reparieren alter, längere Listen bleiben bis 100 erhalten
local MAX_REQ, NAME_TRIES, REQ_GAP = 20, 3, 20   -- Namen nachladen: je Lauf höchstens 20, je Item 3 Versuche, 20 s Abstand
local BAG_GAP, NAME_GAP = 2, 1                    -- Neuzeichnen: Taschen höchstens alle 2 s, Namen alle 1 s
local BANK_MAX_IDS, BANK_MAX_SLOTS = 800, 150
local EXPORT_MAX, EXPORT_RECIPES = 4000, 10
local EV_BAG, EV_INFO = "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED"

local st = {
  open = false, cb = nil, sch = {}, names = {}, icons = {}, req = {}, wanted = {},
  bankOpen = false, lastErr = nil, lastBag = -1000, lastNames = -1000, pendBag = false, pendNames = false, acc = 0,
  cleanFor = nil, migrated = false, nameReqs = 0, last = nil, bagOn = false, infoOn = false,
}
local SyncEvents -- unten definiert: meldet BAG_UPDATE_DELAYED/GET_ITEM_INFO_RECEIVED nach Bedarf an/ab

-- ---------------------------------------------------------------- Hilfen
local function IsSecret(v)
  local f = rawget(_G, "issecretvalue")
  if type(f) ~= "function" then return false end
  local ok, res = pcall(f, v)
  return ok and res and true or false
end
local function Num(v) if type(v) == "number" and not IsSecret(v) and v == v then return v end end
local function Str(v) if type(v) == "string" and v ~= "" and not IsSecret(v) then return v end end
local function Clamp(q) q = math.floor(q) if q < 1 then q = 1 elseif q > MAX_QTY then q = MAX_QTY end return q end
local function Clock() return ns.Clock and ns.Clock() or 0 end
local function ShortErr(e)
  local ok, s = pcall(tostring, e)
  s = ok and s or "?"
  s = s:gsub("^.-:%d+:%s*", ""):gsub("%s+", " ")
  return s:sub(1, 80)
end

local function Fail(text)
  st.lastErr = text
  if ns.Log then pcall(ns.Log, "WARN", "Einkaufsliste: " .. text) end
end

-- ---------------------------------------------------------------- Listen (db.plans, 0.14.0)
-- db.plans = { order = { id, ... }, lists = { [id] = { name, items = { {id, name, prof, qty}, ... }, updated } },
--   active = id, migrated = true/nil }. Die alte Liste db.plan wird einmal als "Meine Liste" kopiert und danach nie
--   wieder geschrieben (bleibt bis zur nächsten Version unverändert liegen).
local function CountChars(s) return select(2, s:gsub("[^\128-\191]", "")) end

-- Schneidet nach n Zeichen (UTF-8: nie mitten in einem Zeichen)
local function CutChars(s, n)
  local count, i, len = 0, 1, #s
  while i <= len do
    if count >= n then return s:sub(1, i - 1) end
    local b = s:byte(i)
    count = count + 1
    i = i + (b >= 240 and 4 or b >= 224 and 3 or b >= 192 and 2 or 1)
  end
  return s
end

-- Name säubern: Farb-/Link-/Textur-Codes und alle übrigen "|" weg, Steuerzeichen zu Leerzeichen, trimmen,
-- auf 30 Zeichen kürzen. nil, wenn nichts übrig bleibt.
local function CleanName(s)
  if type(s) ~= "string" or IsSecret(s) then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""):gsub("|K.-|k", "")
  s = s:gsub("|", ""):gsub("%c", " "):gsub("%s+", " ")
  -- v0.16.2: unsichtbare Zeichen und Richtungszeichen (U+200B-200F, U+202A-202E, U+2066-2069) entfernen
  s = s:gsub("\226\128[\139-\143\170-\174]", ""):gsub("\226\129[\166-\169]", "")
  s = CutChars(s:match("^%s*(.-)%s*$"), MAX_NAME):match("^%s*(.-)%s*$")
  if s == "" then return nil end
  return s
end

-- taken(name) -> true, wenn der Name (ohne Beachtung der Groß-/Kleinschreibung) schon vergeben ist
local function UniqueName(taken, name)
  if not taken(name) then return name end
  local cand = name
  for i = 2, 200 do
    local suf = " (" .. i .. ")"
    cand = CutChars(name, MAX_NAME - CountChars(suf)):match("^(.-)%s*$") .. suf
    if not taken(cand) then return cand end
  end
  return cand
end

local function Now() return time and time() or 0 end

-- Rezepte einer Liste prüfen: Kopien, doppelte IDs weg (der erste bleibt), Menge 1-999, Name/Beruf ersetzen.
-- Die Obergrenze 40 wird hier NICHT erzwungen (bestehende längere Listen bleiben erhalten); nur eine
-- Notgrenze von 100 (die alte Grenze) schützt vor absurd großen gespeicherten Listen.
local function CleanItems(src)
  local keep, seen = {}, {}
  if type(src) ~= "table" then return keep end
  for i = 1, #src do
    local e = src[i]
    local id = type(e) == "table" and Num(tonumber(e.id)) or nil
    if id and id >= 1 and not seen[math.floor(id)] and #keep < HARD_MAX then
      id = math.floor(id)
      seen[id] = true
      local nm = e.name
      if type(nm) ~= "string" or nm == "" or IsSecret(nm) then nm = "Rezept " .. id end
      local pf = e.prof
      if type(pf) ~= "string" or IsSecret(pf) then pf = "" end
      keep[#keep + 1] = { id = id, name = nm, prof = pf, qty = Clamp(Num(tonumber(e.qty)) or 1) }
    end
  end
  return keep
end

-- Komplette Prüfung/Reparatur von db.plans (und einmalige Übernahme von db.plan).
local function Ensure(db)
  local P = type(db.plans) == "table" and db.plans or {}
  local src = type(P.lists) == "table" and P.lists or {}
  local lists, ids = {}, {}
  for k, v in pairs(src) do
    local id = Num(tonumber(k))
    if id and id >= 1 and type(v) == "table" then
      id = math.floor(id)
      if not lists[id] or type(k) == "number" then
        if not lists[id] then ids[#ids + 1] = id end
        lists[id] = v
      end
    end
  end
  table.sort(ids)
  local order, used = {}, {}
  if type(P.order) == "table" then
    for i = 1, #P.order do
      local id = Num(tonumber(P.order[i]))
      id = id and math.floor(id)
      if id and lists[id] and not used[id] then used[id] = true order[#order + 1] = id end
    end
  end
  for _, id in ipairs(ids) do if not used[id] then used[id] = true order[#order + 1] = id end end

  local out, names, migrated = {}, {}, false
  local function taken(n) return names[n:lower()] end
  for _, id in ipairs(order) do
    local l = lists[id]
    local nm = UniqueName(taken, CleanName(l.name) or ("Liste " .. id))
    names[nm:lower()] = true
    out[id] = { name = nm, items = CleanItems(l.items), updated = Num(tonumber(l.updated)) or 0 }
  end
  if #order == 0 then -- keine gültige Liste: die alte Liste db.plan als "Meine Liste" übernehmen (oder leer anlegen)
    migrated = type(db.plan) == "table"
    out[1] = { name = L.PLAN_DEFAULT_NAME, items = CleanItems(db.plan), updated = Now() }
    order[1] = 1
  end
  local act = Num(tonumber(P.active))
  act = act and math.floor(act)
  if not (act and out[act]) then act = order[1] end
  db.plans = { order = order, lists = out, active = act, migrated = (P.migrated == true) or migrated or nil }
  st.migrated = st.migrated or migrated
  return db.plans
end

local function Healthy(P)
  if type(P) ~= "table" or type(P.lists) ~= "table" or type(P.order) ~= "table" or #P.order == 0 then return false end
  local seen = 0
  for i = 1, #P.order do
    local id = P.order[i]
    local l = type(id) == "number" and P.lists[id]
    if type(l) ~= "table" or type(l.name) ~= "string" or type(l.items) ~= "table" then return false end
    seen = seen + 1
  end
  local n = 0
  for _ in pairs(P.lists) do n = n + 1 end
  return n == seen and type(P.active) == "number" and P.lists[P.active] ~= nil
end

-- Rückgabe: db.plans, db (nil bei fehlender DB)
local function Plans()
  local db = ns.DB and ns.DB()
  if not db then return nil end
  if st.cleanFor ~= db or not Healthy(db.plans) then
    st.cleanFor = db
    Ensure(db)
  end
  return db.plans, db
end

-- Aktive Liste: Rezepte, Liste, db.plans
local function Store()
  local P = Plans()
  if not P then return nil end
  local l = P.lists[P.active]
  return l.items, l, P
end

local function Touch(l) if l then l.updated = Now() end end

Plan.MAX_RECIPES, Plan.MAX_LISTS, Plan.MAX_NAME = MAX_RECIPES, MAX_LISTS, MAX_NAME

function Plan.List() return (Store()) or {} end
function Plan.Count() local p = Store() return p and #p or 0 end

function Plan.Find(id)
  local plan = Store()
  if not plan then return nil end
  for _, e in ipairs(plan) do if e.id == id then return e end end
  return nil
end

function Plan.Qty(id) local e = Plan.Find(id) return e and e.qty or 0 end

-- g = Rezeptgruppe { id, name, prof }; n = Menge (Standard 1). Rückgabe: true, neue Menge | false, "full"/"arg"/"db"
-- Voll (>= 40 Rezepte, auch bei älteren, längeren Listen): kein neues Rezept; vorhandene dürfen weiter erhöht werden.
function Plan.Add(g, n)
  local plan, l = Store()
  if not plan then return false, "db" end
  if type(g) ~= "table" then return false, "arg" end
  local id = Num(tonumber(g.id))
  if not id or id < 1 then return false, "arg" end
  id = math.floor(id)
  n = Clamp(Num(tonumber(n)) or 1)
  local e = Plan.Find(id)
  if e then
    e.qty = Clamp(e.qty + n)
    Touch(l)
    return true, e.qty
  end
  if #plan >= MAX_RECIPES then return false, "full" end
  plan[#plan + 1] = { id = id, name = Str(g.name) or ("Rezept " .. id), prof = Str(g.prof) or "", qty = n }
  Touch(l)
  return true, n
end

function Plan.SetQty(id, q)
  local e = Plan.Find(id)
  q = Num(tonumber(q))
  if not e or not q then return nil end
  e.qty = Clamp(q)
  Touch(select(2, Store()))
  return e.qty
end

function Plan.Remove(id)
  local plan, l = Store()
  if not plan then return false end
  for i, e in ipairs(plan) do
    if e.id == id then table.remove(plan, i) Touch(l) return true end
  end
  return false
end

function Plan.Clear()
  local plan, l = Store()
  if not plan then return 0 end
  local n = #plan
  for i = n, 1, -1 do plan[i] = nil end
  Touch(l)
  return n
end

-- ---- benannte Listen
-- Liste der Listen in Anzeigereihenfolge: { { id, name, count, active }, ... }
function Plan.Lists()
  local P = Plans()
  local out = {}
  if not P then return out end
  for _, id in ipairs(P.order) do
    local l = P.lists[id]
    out[#out + 1] = { id = id, name = l.name, count = #l.items, active = id == P.active }
  end
  return out
end

function Plan.ActiveId() local P = Plans() return P and P.active or nil end
function Plan.ActiveName() local _, l = Store() return l and l.name or "" end
function Plan.ListCount() local P = Plans() return P and #P.order or 0 end

function Plan.SetActive(id)
  local P = Plans()
  id = Num(tonumber(id))
  if not P or not id or not P.lists[math.floor(id)] then return false end
  P.active = math.floor(id)
  return true
end

local function NameTaken(P, selfId)
  return function(n)
    local ln = n:lower()
    for id, l in pairs(P.lists) do if id ~= selfId and l.name:lower() == ln then return true end end
    return false
  end
end

local function NextId(P)
  local m = 0
  for id in pairs(P.lists) do if id > m then m = id end end
  return m + 1
end

local function AddList(P, name, items)
  local id = NextId(P)
  P.lists[id] = { name = name, items = items, updated = Now() }
  P.order[#P.order + 1] = id
  P.active = id
  return id
end

-- Neue leere Liste (wird aktiv). Rückgabe: true, id, Name | false, "limit"/"name"/"db"
function Plan.NewList(name)
  local P = Plans()
  if not P then return false, "db" end
  if #P.order >= MAX_LISTS then return false, "limit" end
  local clean = CleanName(name)
  if not clean then return false, "name" end
  local nm = UniqueName(NameTaken(P), clean)
  return true, AddList(P, nm, {}), nm
end

-- 0.16.0: Hilfen für PlanShare.lua (Teilen per Code). CleanName/CutChars bereinigen fremde Namen.
Plan.CleanName, Plan.CutChars = CleanName, CutChars

-- Importierte Liste als NEUE Liste speichern (nie bestehende überschreiben); wird aktiv. items sind schon geprüft
-- (id, name, prof, qty). Namensgleichheit: " (2)" wie sonst. Rückgabe: true, id, Name | false, "limit"/"db"
function Plan.Import(name, items)
  local P = Plans()
  if not P then return false, "db" end
  if #P.order >= MAX_LISTS then return false, "limit" end
  local nm = UniqueName(NameTaken(P), CleanName(name) or L.SHARE_DEFAULT_NAME)
  local keep = CleanItems(items)
  while #keep > MAX_RECIPES do keep[#keep] = nil end
  return true, AddList(P, nm, keep), nm
end

-- Aktive Liste umbenennen. Rückgabe: true, Name | false, "name"/"db"
function Plan.Rename(name)
  local P = Plans()
  if not P then return false, "db" end
  local clean = CleanName(name)
  if not clean then return false, "name" end
  local l = P.lists[P.active]
  l.name = UniqueName(NameTaken(P, P.active), clean)
  Touch(l)
  return true, l.name
end

-- Aktive Liste kopieren ("<Name> (2)"); die Kopie wird aktiv. Rückgabe: true, id, Name | false, "limit"/"db"
function Plan.Duplicate()
  local P = Plans()
  if not P then return false, "db" end
  if #P.order >= MAX_LISTS then return false, "limit" end
  local src = P.lists[P.active]
  local nm = UniqueName(NameTaken(P), src.name)
  return true, AddList(P, nm, CleanItems(src.items)), nm
end

-- Aktive Liste löschen; die Nachbarliste (die folgende, sonst die vorige) wird aktiv. Die letzte Liste bleibt.
-- Rückgabe: true, neue aktive id | false, "last"/"db"
function Plan.DeleteActive()
  local P = Plans()
  if not P then return false, "db" end
  if #P.order <= 1 then return false, "last" end
  local pos
  for i, id in ipairs(P.order) do if id == P.active then pos = i end end
  pos = pos or 1
  P.lists[P.active] = nil
  table.remove(P.order, pos)
  P.active = P.order[math.min(pos, #P.order)]
  return true, P.active
end

-- Bank mitzählen (Standard ja)
function Plan.UseBank()
  local db = ns.DB and ns.DB()
  return not (db and db.planBank == false)
end
function Plan.SetUseBank(on)
  local db = ns.DB and ns.DB()
  if db then db.planBank = on and true or false end
end

-- ---------------------------------------------------------------- Zutaten (GetRecipeSchematic)
local function ReadSchematic(id)
  local fn = ns.Resolve("C_TradeSkillUI.GetRecipeSchematic")
  if type(fn) ~= "function" then return nil, "API fehlt" end
  local ok, v = pcall(fn, id, false)
  local firstErr
  if not ok then
    firstErr = v
    ok, v = pcall(fn, id, false, 1)
  end
  if not ok then return nil, "Fehler: " .. ShortErr(firstErr or v) end
  if IsSecret(v) then return nil, "geheimer Wert" end
  if type(v) ~= "table" then return nil, "keine Tabelle" end
  local okp, items, err = pcall(function()
    local list = v.reagentSlotSchematics
    if IsSecret(list) then return nil, "geheimer Wert" end
    if type(list) ~= "table" then return nil, "keine Zutatenliste" end
    local out, byId = {}, {}
    for i = 1, #list do
      local slot = list[i]
      if IsSecret(slot) or type(slot) ~= "table" then return nil, "Slot nicht lesbar" end
      local q = Num(slot.quantityRequired)
      local rs = slot.reagents
      if IsSecret(rs) or type(rs) ~= "table" then return nil, "Slot ohne Zutat" end
      local r = rs[1]
      if IsSecret(r) or type(r) ~= "table" then return nil, "Slot ohne Zutat" end
      local iid = Num(r.itemID)
      if not (q and iid and q >= 1 and iid >= 1) then return nil, "Slot nicht lesbar" end
      q, iid = math.floor(q), math.floor(iid)
      local e = byId[iid]
      if e then e.qty = e.qty + q else e = { id = iid, qty = q } byId[iid] = e out[#out + 1] = e end
    end
    if #out == 0 then return nil, "leer" end
    return out
  end)
  if not okp then return nil, "Fehler: " .. ShortErr(items) end
  if not items then return nil, err or "unlesbar" end
  return items
end

local function Sch(id)
  local s = st.sch[id]
  if s then return s end
  local items, err = ReadSchematic(id)
  if items then
    s = { items = items }
  else
    s = { err = err or "unlesbar" }
    Fail("Rezept " .. tostring(id) .. ": Zutaten nicht lesbar (" .. s.err .. ")")
  end
  st.sch[id] = s
  return s
end

-- ---------------------------------------------------------------- Namen, Icons, Besitz
function Plan.Name(id)
  local c = st.names[id]
  if c then return c end
  for _, path in ipairs({ "C_Item.GetItemInfo", "GetItemInfo" }) do
    local fn = ns.Resolve(path)
    if type(fn) == "function" then
      local ok, a = pcall(fn, id)
      if ok then
        local nm = Str(a)
        if not nm and type(a) == "table" and not IsSecret(a) then nm = Str(a.itemName) or Str(a.name) end
        if nm then
          nm = nm:sub(1, 80)
          st.names[id] = nm
          return nm
        end
      end
    end
  end
  return nil
end

function Plan.Icon(id)
  local c = st.icons[id]
  if c ~= nil then return c or nil end
  for _, path in ipairs({ "C_Item.GetItemIconByID", "GetItemIcon" }) do
    local fn = ns.Resolve(path)
    if type(fn) == "function" then
      local ok, v = pcall(fn, id)
      if ok and not IsSecret(v) and (Num(v) or Str(v)) then st.icons[id] = v return v end
    end
  end
  return nil -- nicht merken: das Icon kann später verfügbar sein
end

-- Fehlende Namen anfordern: je Aufruf höchstens 20, je Item höchstens 3 Versuche im Abstand von 20 s.
function Plan.RequestNames(ids)
  local fn = ns.Resolve("C_Item.RequestLoadItemDataByID")
  if type(fn) ~= "function" then return 0 end
  local t, n = Clock(), 0
  for _, id in ipairs(ids) do
    if n >= MAX_REQ then break end
    local r = st.req[id]
    if not r or (r.n < NAME_TRIES and t - r.at >= REQ_GAP) then
      st.req[id] = { n = (r and r.n or 0) + 1, at = t }
      pcall(fn, id)
      n = n + 1
    end
  end
  st.nameReqs = st.nameReqs + n
  return n
end

local function CountOwned(id, includeBank)
  local fn = ns.Resolve("C_Item.GetItemCount")
  if type(fn) ~= "function" then fn = ns.Resolve("GetItemCount") end
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, id, includeBank and true or false)
  if not ok then return nil end
  return Num(v)
end

-- v0.15.0: Zutaten, die der Anfrager für ein Rezept MITBRINGT: je Zutat min(benötigt * Menge, Taschenbestand laut
-- GetItemCount), nur Mengen > 0, höchstens maxLines Zeilen. Rückgabe: Liste { {id, qty} } oder nil, Grund.
function Plan.RecipeItems(rid, qty, maxLines)
  if type(rid) ~= "number" then return nil, "keine ID" end
  local q = math.max(1, math.min(99, math.floor(tonumber(qty) or 1)))
  local s = Sch(rid)
  if not s.items then return nil, s.err end
  local out = {}
  for _, it in ipairs(s.items) do
    if #out >= (maxLines or 8) then break end
    local own = CountOwned(it.id, false)
    local have = own and math.min(math.floor(own), it.qty * q) or 0
    if have > 0 then out[#out + 1] = { id = it.id, qty = math.min(have, 9999) } end
  end
  return out
end

-- ---------------------------------------------------------------- Bank (Zahlen vom letzten Öffnen)
local function CallAny(a, b, ...)
  local fn = ns.Resolve(a)
  if type(fn) ~= "function" then fn = ns.Resolve(b) end
  if type(fn) ~= "function" then return false end
  return pcall(fn, ...)
end

local function SlotItem(bag, slot)
  local ok, f, c2, _, _, _, _, _, _, _, id10 = CallAny("C_Container.GetContainerItemInfo", "GetContainerItemInfo", bag, slot)
  if not ok or f == nil or IsSecret(f) then return nil end
  if type(f) == "table" then
    local id, cnt
    pcall(function() id, cnt = f.itemID, f.stackCount end)
    return Num(id), Num(cnt) or 1
  end
  return Num(id10), Num(c2) or 1
end

local function BankContainers()
  local nb = Num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local nbank = Num(rawget(_G, "NUM_BANKBAGSLOTS")) or 7
  local main = Num(rawget(_G, "BANK_CONTAINER")) or -1
  local out = { main }
  for id = nb + 1, nb + nbank do out[#out + 1] = id end
  out[#out + 1] = -3 -- Reagenzbank (falls der Client sie hat; sonst 0 Plätze)
  return out
end

-- Zählt alle Bankfächer einmal und speichert { at, items }. false, wenn die Bank nicht lesbar ist.
function Plan.ScanBank()
  local db = ns.DB and ns.DB()
  local key = ns.CharKey and ns.CharKey()
  if not db or not key then return false end
  local items, nd, slots = {}, 0, 0
  for _, cid in ipairs(BankContainers()) do
    local ok, n = CallAny("C_Container.GetContainerNumSlots", "GetContainerNumSlots", cid)
    n = ok and Num(n) or nil
    if n and n > 0 then
      slots = slots + n
      for s = 1, math.min(n, BANK_MAX_SLOTS) do
        local id, cnt = SlotItem(cid, s)
        if id and id >= 1 and (items[id] or nd < BANK_MAX_IDS) then
          if not items[id] then nd = nd + 1 items[id] = 0 end
          items[id] = items[id] + (cnt or 1)
        end
      end
    end
  end
  if slots == 0 then Fail("Bank nicht lesbar (keine Fächer)") return false end
  if type(db.bank) ~= "table" then db.bank = {} end
  db.bank[key] = { at = time and time() or 0, items = items }
  return true
end

-- Rückgabe: items-Tabelle, Zeitstempel | nil, wenn die Bank nie gezählt wurde oder abgeschaltet ist
function Plan.BankData()
  if not Plan.UseBank() then return nil end
  local db = ns.DB and ns.DB()
  local key = ns.CharKey and ns.CharKey()
  local b = db and key and type(db.bank) == "table" and db.bank[key]
  if type(b) ~= "table" or type(b.items) ~= "table" or type(b.at) ~= "number" then return nil end
  local clean = {} -- 0.13.1: nur Zahlen >= 0 mit Zahl als Schlüssel übernehmen (beschädigte DB)
  for id, cnt in pairs(b.items) do
    local k, v = Num(id), Num(cnt)
    if k and v and v >= 0 then clean[k] = v end
  end
  return clean, b.at
end

-- Zeitstempel der gespeicherten Bankzahlen dieses Chars (unabhängig vom Schalter)
function Plan.BankStand()
  local db = ns.DB and ns.DB()
  local key = ns.CharKey and ns.CharKey()
  local b = db and key and type(db.bank) == "table" and db.bank[key]
  return type(b) == "table" and type(b.at) == "number" and b.at or nil
end

ns.On("BANKFRAME_OPENED", function()
  st.bankOpen = true
  if SyncEvents then SyncEvents() end
  if Plan.ScanBank() and st.open and st.cb then pcall(st.cb, "bank") end
end)
ns.On("BANKFRAME_CLOSED", function()
  st.bankOpen = false
  if SyncEvents then SyncEvents() end
end)

-- ---------------------------------------------------------------- Zusammenrechnung
-- noRequest = true: keine Namen nachladen (Debug-Bericht, Export).
function Plan.Compute(noRequest)
  local plan = Store() or {}
  local res = { recipes = {}, items = {}, nRecipes = #plan, unreadable = 0, missingN = 0, namesUnknown = 0, bagsUnknown = false }
  local need, order = {}, {}
  for _, e in ipairs(plan) do
    local s = Sch(e.id)
    res.recipes[#res.recipes + 1] = { entry = e, ok = s.items ~= nil, err = s.err }
    if s.items then
      for _, it in ipairs(s.items) do
        if not need[it.id] then need[it.id] = 0 order[#order + 1] = it.id end
        need[it.id] = need[it.id] + it.qty * e.qty
      end
    else
      res.unreadable = res.unreadable + 1
    end
  end
  local bank = Plan.BankData()
  local wanted, unknown = {}, {}
  for _, id in ipairs(order) do
    wanted[id] = true
    local bags = CountOwned(id, false)
    if bags == nil then res.bagsUnknown = true end
    local b = bank and (bank[id] or 0) or nil
    local missing = math.max(0, need[id] - (bags or 0) - (b or 0))
    local name = Plan.Name(id)
    if not name then res.namesUnknown = res.namesUnknown + 1 unknown[#unknown + 1] = id end
    if missing > 0 then res.missingN = res.missingN + 1 end
    res.items[#res.items + 1] = { id = id, need = need[id], bags = bags, bank = b, missing = missing,
      name = name or string.format(L.PLAN_ITEM, id), known = name ~= nil, icon = Plan.Icon(id) }
  end
  st.wanted = wanted
  table.sort(res.items, function(a, b)
    if (a.missing > 0) ~= (b.missing > 0) then return a.missing > 0 end
    local an, bn = a.name:lower(), b.name:lower()
    if an ~= bn then return an < bn end
    return a.id < b.id
  end)
  if not noRequest and #unknown > 0 then Plan.RequestNames(unknown) end
  st.last = { recipes = res.nRecipes, items = #res.items, unknown = res.namesUnknown, unreadable = res.unreadable }
  return res
end

-- ---------------------------------------------------------------- Export als Text
function Plan.Export()
  local r = Plan.Compute(true)
  local lines = { Plan.ActiveName() .. " – " .. L.PLAN_X_TITLE }
  local parts = {}
  for i, rr in ipairs(r.recipes) do
    if i > EXPORT_RECIPES then parts[#parts + 1] = string.format(L.PLAN_X_MORE_R, #r.recipes - EXPORT_RECIPES) break end
    parts[#parts + 1] = rr.entry.qty .. "x " .. rr.entry.name
  end
  if #parts == 0 then
    lines[#lines + 1] = L.PLAN_X_EMPTY
    return table.concat(lines, "\n")
  end
  lines[#lines + 1] = string.format(L.PLAN_X_RECIPES, table.concat(parts, ", "))
  local bad = {}
  for _, rr in ipairs(r.recipes) do
    if not rr.ok and #bad < 5 then bad[#bad + 1] = rr.entry.name end
  end
  if r.unreadable > 0 then lines[#lines + 1] = string.format(L.PLAN_X_UNREAD, table.concat(bad, ", ")) end
  if r.bagsUnknown then lines[#lines + 1] = L.PLAN_X_BAGS end
  local miss = {}
  for _, it in ipairs(r.items) do if it.missing > 0 then miss[#miss + 1] = it end end
  table.sort(miss, function(a, b)
    local an, bn = a.name:lower(), b.name:lower()
    if an ~= bn then return an < bn end
    return a.id < b.id
  end)
  if #miss == 0 then
    lines[#lines + 1] = L.PLAN_X_NONE
    return table.concat(lines, "\n")
  end
  lines[#lines + 1] = L.PLAN_X_MISSING
  local len = 0
  for _, s in ipairs(lines) do len = len + #s + 1 end
  for i, it in ipairs(miss) do
    local line = it.name .. " x" .. it.missing
    if len + #line + 1 > EXPORT_MAX then
      lines[#lines + 1] = string.format(L.PLAN_X_MORE, #miss - i + 1)
      break
    end
    lines[#lines + 1] = line
    len = len + #line + 1
  end
  return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------- Ereignisse nur bei offener Einkaufsliste
local tick = CreateFrame("Frame")

local function Fire(kind)
  local t = Clock()
  if kind == "bag" then
    st.lastBag, st.pendBag = t, false
    if st.bankOpen then pcall(Plan.ScanBank) end
  else
    st.lastNames, st.pendNames = t, false
  end
  if st.open and st.cb then pcall(st.cb, kind) end
end

local function OnBag()
  if not (st.open or st.bankOpen) then return end
  if Clock() - st.lastBag >= BAG_GAP then Fire("bag") else st.pendBag = true end
end

local function OnInfo(_, itemID)
  if not st.open then return end
  if itemID ~= nil and not st.wanted[itemID] then return end -- fremde Items: kein Neuzeichnen
  if Clock() - st.lastNames >= NAME_GAP then Fire("names") else st.pendNames = true end
end

local function OnUpdate(_, elapsed)
  st.acc = st.acc + (tonumber(elapsed) or 0)
  if st.acc < 0.25 then return end
  st.acc = 0
  local t = Clock()
  if st.pendBag and t - st.lastBag >= BAG_GAP then Fire("bag") end
  if st.pendNames and t - st.lastNames >= NAME_GAP then Fire("names") end
end

-- BAG_UPDATE_DELAYED (und der kleine OnUpdate-Takt fürs Nachholen): nur bei offener Einkaufsliste ODER offener Bank.
-- GET_ITEM_INFO_RECEIVED: nur bei offener Einkaufsliste.
SyncEvents = function()
  local wantBag = st.open or st.bankOpen
  if wantBag and not st.bagOn then
    st.bagOn = true
    st.pendBag, st.acc = false, 0
    ns.On(EV_BAG, OnBag)
    tick:SetScript("OnUpdate", function(self, el) pcall(OnUpdate, self, el) end)
  elseif not wantBag and st.bagOn then
    st.bagOn = false
    st.pendBag = false
    ns.Off(EV_BAG, OnBag)
    tick:SetScript("OnUpdate", nil)
  end
  if st.open and not st.infoOn then
    st.infoOn = true
    st.pendNames = false
    ns.On(EV_INFO, OnInfo)
  elseif not st.open and st.infoOn then
    st.infoOn = false
    st.pendNames = false
    ns.Off(EV_INFO, OnInfo)
  end
end

function Plan.Open(cb)
  st.cb = cb
  if st.open then return end
  st.open = true
  for id, s in pairs(st.sch) do if s.err then st.sch[id] = nil end end -- Fehlgeschlagene Rezepte neu versuchen
  SyncEvents()
end

function Plan.Close()
  if not st.open then return end
  st.open = false
  st.cb = nil
  SyncEvents()
end

function Plan.IsOpen() return st.open end

-- ---------------------------------------------------------------- Debug-Log
function ns.PlanLines()
  local out = {}
  local okL, P = pcall(Plans)
  if okL and P then
    local counts = {}
    for _, id in ipairs(P.order) do counts[#counts + 1] = tostring(#P.lists[id].items) end
    out[#out + 1] = "Listen: " .. #P.order .. " (höchstens " .. MAX_LISTS .. ") | aktive Liste: Nr. " .. tostring(P.active)
      .. " | Rezepte je Liste: " .. table.concat(counts, ", ") .. " (höchstens " .. MAX_RECIPES .. ")"
    out[#out + 1] = "Übernahme der alten Liste: " .. ((st.migrated or P.migrated) and "ja" or "nein")
  else
    out[#out + 1] = "Listen nicht lesbar: " .. ShortErr(P)
  end
  local ok, r = pcall(Plan.Compute, true)
  if ok and r then
    out[#out + 1] = "Rezepte in der Liste: " .. r.nRecipes .. " (Zutaten nicht lesbar: " .. r.unreadable .. ")"
    out[#out + 1] = "Zutaten: " .. #r.items .. ", davon Namen unbekannt: " .. r.namesUnknown .. ", es fehlen noch: " .. r.missingN
  else
    out[#out + 1] = "Berechnung fehlgeschlagen: " .. ShortErr(r)
  end
  local at = Plan.BankStand()
  out[#out + 1] = "Bankstand: " .. (at and ("vor " .. math.max(0, math.floor(((time and time() or at) - at) / 60)) .. " min") or "nie gezählt (Bank noch nicht geöffnet)")
    .. " | Bank mitzählen: " .. (Plan.UseBank() and "ja" or "nein")
  out[#out + 1] = "Einkaufsliste offen: " .. (st.open and "ja (Ereignisse angemeldet)" or "nein (keine Ereignisse)")
    .. " | Bank offen: " .. (st.bankOpen and "ja (Taschen-Ereignis für Bankstand angemeldet)" or "nein")
    .. " | Namen angefordert: " .. st.nameReqs
  out[#out + 1] = "Letzter Fehler: " .. (st.lastErr or "-")
  if ns.PlanShare and ns.PlanShare.Lines then
    local okS, ls = pcall(ns.PlanShare.Lines)
    if okS and type(ls) == "table" then for _, s in ipairs(ls) do out[#out + 1] = s end end
  end
  return out
end
