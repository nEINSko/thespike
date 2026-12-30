-- The Spike / Plan.lua
-- v0.13.0: Einkaufsliste (Rezept-Planer). Reine Daten und Logik, die Oberfläche steht in UI/ModernPlan.lua.
-- Liste: db.plan = { { id = recipeID, name, prof, qty (1-999) }, ... }, höchstens 100 Rezepte, pro Account.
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

local MAX_RECIPES, MAX_QTY = 100, 999
local MAX_REQ, NAME_TRIES, REQ_GAP = 20, 3, 20   -- Namen nachladen: je Lauf höchstens 20, je Item 3 Versuche, 20 s Abstand
local BAG_GAP, NAME_GAP = 2, 1                    -- Neuzeichnen: Taschen höchstens alle 2 s, Namen alle 1 s
local BANK_MAX_IDS, BANK_MAX_SLOTS = 800, 150
local EXPORT_MAX, EXPORT_RECIPES = 4000, 10
local EV_BAG, EV_INFO = "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED"

local st = {
  open = false, cb = nil, sch = {}, names = {}, icons = {}, req = {}, wanted = {},
  bankOpen = false, lastErr = nil, lastBag = -1000, lastNames = -1000, pendBag = false, pendNames = false, acc = 0,
  cleanFor = nil, nameReqs = 0, last = nil, bagOn = false, infoOn = false,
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

-- ---------------------------------------------------------------- Liste (db.plan)
local function Store()
  local db = ns.DB and ns.DB()
  if not db then return nil end
  if type(db.plan) ~= "table" then db.plan = {} end
  if st.cleanFor ~= db then
    st.cleanFor = db
    local plan, seen, keep = db.plan, {}, {}
    for i = 1, #plan do -- von vorn: der erste von doppelten Einträgen bleibt
      local e = plan[i]
      local id = type(e) == "table" and Num(tonumber(e.id)) or nil
      if id and id >= 1 and not seen[math.floor(id)] and #keep < MAX_RECIPES then
        id = math.floor(id)
        seen[id] = true
        e.id = id
        e.qty = Clamp(Num(tonumber(e.qty)) or 1)
        if type(e.name) ~= "string" or e.name == "" then e.name = "Rezept " .. e.id end
        if type(e.prof) ~= "string" then e.prof = "" end
        keep[#keep + 1] = e
      end
    end
    for i = #plan, 1, -1 do plan[i] = nil end
    for i, e in ipairs(keep) do plan[i] = e end
  end
  return db.plan, db
end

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
function Plan.Add(g, n)
  local plan = Store()
  if not plan then return false, "db" end
  if type(g) ~= "table" then return false, "arg" end
  local id = Num(tonumber(g.id))
  if not id or id < 1 then return false, "arg" end
  id = math.floor(id)
  n = Clamp(Num(tonumber(n)) or 1)
  local e = Plan.Find(id)
  if e then
    e.qty = Clamp(e.qty + n)
    return true, e.qty
  end
  if #plan >= MAX_RECIPES then return false, "full" end
  plan[#plan + 1] = { id = id, name = Str(g.name) or ("Rezept " .. id), prof = Str(g.prof) or "", qty = n }
  return true, n
end

function Plan.SetQty(id, q)
  local e = Plan.Find(id)
  q = Num(tonumber(q))
  if not e or not q then return nil end
  e.qty = Clamp(q)
  return e.qty
end

function Plan.Remove(id)
  local plan = Store()
  if not plan then return false end
  for i, e in ipairs(plan) do
    if e.id == id then table.remove(plan, i) return true end
  end
  return false
end

function Plan.Clear()
  local plan = Store()
  if not plan then return 0 end
  local n = #plan
  for i = n, 1, -1 do plan[i] = nil end
  return n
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
  local lines = { L.PLAN_X_TITLE }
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
  return out
end
