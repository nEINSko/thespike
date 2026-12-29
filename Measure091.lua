-- The Spike / Measure091.lua
-- v0.10.1: NUR MESSUNG für den geplanten Rezept-Planer (Händler, Bank, Post, Gildenbank, Bind-Typ, Rezepte).
-- Keine UI, keine Chatzeilen, nichts wird gesendet. Erscheint im Debug-Log (Abschnitt "Messung 0.10.1") und in /spike debug.
-- Gemessen wird nur beim jeweiligen Fenster-Event (Händler, Bank, Briefkasten, Gildenbank, Berufsfenster), nie im Dauerbetrieb:
--   * dauerhaft angemeldet sind nur die seltenen Öffnen/Schließen-Events der Fenster;
--   * häufige Events (BAG_UPDATE, MERCHANT_UPDATE, GET_ITEM_INFO_RECEIVED ...) hängen nur, solange das Fenster offen ist.
-- Gespeichert werden NUR Zähler und Zeitstempel in db.measure.m091. Händlernamen/Item-IDs erscheinen höchstens als
-- Beispielzeilen (max. 5 je Messpunkt, nur im Speicher dieser Sitzung, nie in SavedVariables).
-- Jede API läuft in pcall; geheime Werte (issecretvalue) werden nie angefasst (kein Vergleich, kein find, kein tostring).
-- Es wird nie etwas abgefragt, das den Server anfragt (keine Tab-Abfrage der Gildenbank, kein Nachladen von Items).
local _, ns = ...
ns = ns or {}

local MEASURE_VERSION = 1
local BIG = 1000000000
local MAX_EXAMPLES = 5
local MAX_MERCH_SESSION, MAX_OFFERS, MAX_BAGIDS = 40, 200, 20
local MAX_ITEM_RUNS, MAX_BANK_TRIES, MAX_MAIL_TRIES = 8, 3, 3
local MAX_GB_TABS, DEF_GB_SLOTS, MAX_MAIL, MAX_ATT_CALLS = 8, 98, 50, 200
local STALE_OPEN = 1800 -- Sekunden; vergessene Fenster-Anmeldungen werden danach aufgegeben

local session = { seen = {}, nSeen = 0, unk = 0, ex = { merch = {}, bank = {}, item = {} }, hotRef = {}, open = {},
  evKnown = {}, itemRuns = 0, bankTries = 0, bankDone = false, mailTries = 0, mailDone = false, gbDone = {}, gbN = 0,
  rec = {}, recTried = 0 }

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
local function N(v) return type(v) == "number" and v or 0 end

local function Bump(t, k)
  local v = tonumber(t[k]) or 0
  if v < BIG then t[k] = v + 1 else t[k] = v end
end

local function Stamp(t)
  if type(t) ~= "number" or not date then return "nie" end
  local ok, s = pcall(date, "%d.%m. %H:%M:%S", t)
  return ok and type(s) == "string" and s or "?"
end

-- Zustand eines Werts, ohne ihn anzufassen: secret | nil | ok
local function Cls(v)
  if IsSecret(v) then return "secret" end
  if v == nil then return "nil" end
  return "ok"
end

-- Zahl nur, wenn lesbar
local function Numv(v)
  if IsSecret(v) then return nil end
  if type(v) == "number" then return v end
  return nil
end

local function Strv(v)
  if IsSecret(v) then return nil end
  if type(v) == "string" and v ~= "" then return v end
  return nil
end

-- Zählertabellen in der DB (klein, nur Zahlen)
local GROUPS_DB = { "merch", "bank", "mail", "gbank", "item", "recipe", "ev" }
local function M()
  local db = ns.DB and ns.DB()
  if type(db) ~= "table" then return nil end
  if type(db.measure) ~= "table" then db.measure = {} end
  local m = db.measure.m091
  if type(m) ~= "table" or m.v ~= MEASURE_VERSION then
    m = { v = MEASURE_VERSION }
    db.measure.m091 = m
  end
  for _, k in ipairs(GROUPS_DB) do
    if type(m[k]) ~= "table" then m[k] = {} end
  end
  return m
end

-- Zählt einen Zustand in t[field] = { ok, nil, secret, err, miss }
local function Tally(t, field, st)
  local c = t[field]
  if type(c) ~= "table" then c = {} t[field] = c end
  Bump(c, st)
end

local function BumpErr()
  pcall(function()
    local m = M()
    if m then Bump(m, "err") end
  end)
end

local function Grab(ok, ...)
  if not ok then return false end
  return true, { n = select("#", ...), ... }
end

-- Ruft eine API per Pfad auf. Rückgabe: "miss" | "err" | "ok", Pack der Rückgaben.
-- Fehlertexte werden nie gelesen (nur gezählt).
local function CallPath(path, ...)
  local okR, fn = pcall(ns.Resolve, path)
  if not okR or type(fn) ~= "function" then return "miss" end
  local ok, pack = Grab(pcall(fn, ...))
  if not ok then BumpErr() return "err" end
  return "ok", pack
end

-- Wie CallPath, aber nimmt die erste vorhandene von zwei Schreibweisen.
local function CallAny(pathA, pathB, ...)
  local st, pack = CallPath(pathA, ...)
  if st ~= "miss" then return st, pack end
  return CallPath(pathB, ...)
end

-- Zustand des ersten Rückgabewerts (miss/err bleiben erhalten)
local function First(st, pack)
  if st ~= "ok" then return st end
  return Cls(pack[1])
end

local function Example(list, text)
  if #list < MAX_EXAMPLES and type(text) == "string" then list[#list + 1] = text end
end

local function Short(s, n)
  if type(s) ~= "string" then return "?" end
  return s:sub(1, n or 40)
end

-- Item-ID aus einem lesbaren Link
local function LinkId(link)
  local s = Strv(link)
  if not s then return nil end
  local ok, id = pcall(string.match, s, "item:(%d+)")
  if ok and id then return tonumber(id) end
  return nil
end

-- ---------------------------------------------------------------- Event-Zähler
local function Count(event)
  local m = M()
  if not m then return end
  local e = m.ev[event]
  if type(e) ~= "table" then e = {} m.ev[event] = e end
  Bump(e, "n")
  local t = Now()
  e.first = e.first or t
  e.last = t
end

-- ---------------------------------------------------------------- Bind-Typ / Item-Infos (Punkt 5)
local function ItemProbe(ids)
  local m = M()
  if not m or type(ids) ~= "table" or #ids == 0 then return end
  if session.itemRuns >= MAX_ITEM_RUNS then return end
  session.itemRuns = session.itemRuns + 1
  local r = m.item
  Bump(r, "runs")
  for i = 1, math.min(#ids, MAX_BAGIDS) do
    local st, p = CallAny("C_Item.GetItemInfo", "GetItemInfo", ids[i])
    if st == "miss" then Bump(r, "apiMiss") break end
    if st == "err" then Tally(r, "bind", "err") else
      Bump(r, "items")
      local n = tonumber(p.n) or 0
      if n > N(r.retMax) then r.retMax = n end
      Bump(r, "ret" .. math.min(n, 40))
      if p[1] == nil then Bump(r, "cacheMiss") end
      local b = p[14]
      local c = Cls(b)
      Tally(r, "bind", c)
      local bv = Numv(b)
      if bv and bv >= 0 and bv <= 9 then
        if type(r.bindVal) ~= "table" then r.bindVal = {} end
        Bump(r.bindVal, "t" .. math.floor(bv))
      end
    end
  end
  local id1 = ids[1]
  Example(session.ex.item, "Item-ID " .. tostring(id1) .. " u. a. (" .. math.min(#ids, MAX_BAGIDS) .. " IDs geprüft)")
  if ns.Log then ns.Log("INFO", "Messung 0.10.1: Item-Infos geprüft (" .. math.min(#ids, MAX_BAGIDS) .. " Items)") end
end

local function AddId(ids, set, id)
  if id and not set[id] and #ids < MAX_BAGIDS then
    set[id] = true
    ids[#ids + 1] = id
  end
end

-- itemID aus einem Container-Platz lesen (neue Tabelle oder alte Mehrfach-Rückgabe)
local function SlotItem(bag, slot)
  local st, p = CallAny("C_Container.GetContainerItemInfo", "GetContainerItemInfo", bag, slot)
  if st ~= "ok" then return st end
  local f = p[1]
  if IsSecret(f) then return "secret" end
  if f == nil then return "nil" end
  if type(f) == "table" then
    local id, cnt
    pcall(function() id, cnt = f.itemID, f.stackCount end)
    if IsSecret(id) then return "secret" end
    return "ok", Numv(id), Numv(cnt)
  end
  return "ok", Numv(p[10]), Numv(p[2])
end

local function BagIds(ids, set)
  local nb = Numv(rawget(_G, "NUM_BAG_SLOTS")) or 4
  for bag = 0, nb do
    if #ids >= MAX_BAGIDS then break end
    local st, p = CallAny("C_Container.GetContainerNumSlots", "GetContainerNumSlots", bag)
    local slots = st == "ok" and Numv(p[1]) or nil
    if slots then
      for s = 1, math.min(slots, 60) do
        if #ids >= MAX_BAGIDS then break end
        local sst, id = SlotItem(bag, s)
        if sst == "ok" then AddId(ids, set, id) end
      end
    end
  end
end

-- ---------------------------------------------------------------- 1) Händler
local function MerchantProbe()
  local m = M()
  if not m then return end
  local r = m.merch
  Bump(r, "opens")
  local nst, np = CallPath("UnitName", "npc")
  local name = nst == "ok" and Strv(np[1]) or nil
  local key
  if name then key = Short(name, 60)
  else
    if session.unk >= 3 then Bump(r, "skipped") return end
    session.unk = session.unk + 1
    key = "?" .. session.unk
  end
  if session.seen[key] then Bump(r, "repeats") return end
  if session.nSeen >= MAX_MERCH_SESSION then Bump(r, "skipped") return end
  session.seen[key] = true
  session.nSeen = session.nSeen + 1
  Bump(r, "measured")
  Tally(r, "name", First(nst, np))

  local zst, zp = CallPath("GetZoneText")
  Tally(r, "zone", First(zst, zp))
  local sst, sp = CallPath("GetSubZoneText")
  Tally(r, "subzone", First(sst, sp))
  local mst, mp = CallPath("C_Map.GetBestMapForUnit", "player")
  Tally(r, "mapId", First(mst, mp))
  local mapId = mst == "ok" and Numv(mp[1]) or nil
  if mapId then
    local pst, pp = CallPath("C_Map.GetPlayerMapPosition", mapId, "player")
    Tally(r, "mapPos", First(pst, pp))
  else
    Bump(r, "mapPosSkipped")
  end
  local ust, up = CallPath("UnitPosition", "player")
  Tally(r, "unitPos", First(ust, up))

  local cst, cp = CallPath("GetMerchantNumItems")
  Tally(r, "numItems", First(cst, cp))
  local n = cst == "ok" and Numv(cp[1]) or 0
  n = math.min(math.max(n, 0), MAX_OFFERS)
  r.offers = N(r.offers) + n
  local ids, set = {}, {}
  local linkOk, priceOk, costOffers = 0, 0, 0
  for i = 1, n do
    local ist, ip = CallPath("GetMerchantItemInfo", i)
    Tally(r, "info", ist == "ok" and "ok" or ist)
    if ist == "ok" then
      Tally(r, "itemName", Cls(ip[1]))
      local pr = Cls(ip[3])
      Tally(r, "price", pr)
      if pr == "ok" then priceOk = priceOk + 1 end
      Tally(r, "stock", Cls(ip[5]))
    end
    local lst, lp = CallPath("GetMerchantItemLink", i)
    Tally(r, "link", First(lst, lp))
    if lst == "ok" and Cls(lp[1]) == "ok" then
      linkOk = linkOk + 1
      AddId(ids, set, LinkId(lp[1]))
    end
    local kst, kp = CallPath("GetMerchantItemCostInfo", i)
    Tally(r, "costInfo", First(kst, kp))
    local cnt = kst == "ok" and Numv(kp[1]) or nil
    if cnt and cnt > 0 then
      costOffers = costOffers + 1
      r.costOffers = N(r.costOffers) + 1
      r.costItems = N(r.costItems) + math.min(cnt, 10)
      for j = 1, math.min(cnt, 3) do
        local xst, xp = CallPath("GetMerchantItemCostItem", i, j)
        Tally(r, "costItem", First(xst, xp))
        if xst == "ok" then
          Tally(r, "costValue", Cls(xp[2]))
          Tally(r, "costLink", Cls(xp[3]))
        end
      end
    end
  end
  local zone = zst == "ok" and Strv(zp[1]) or nil
  Example(session.ex.merch, "Händler " .. (name and Short(name, 40) or "<nicht lesbar>") .. " | Zone " .. (zone and Short(zone, 40) or "<nicht lesbar>")
    .. " | " .. n .. " Angebote, Link lesbar " .. linkOk .. ", Preis lesbar " .. priceOk .. ", mit Zusatzkosten " .. costOffers)

  BagIds(ids, set)
  ItemProbe(ids)
  if ns.Log then ns.Log("INFO", "Messung 0.10.1: Händler gemessen (" .. n .. " Angebote)") end
end

-- ---------------------------------------------------------------- 2) Bank
local function BankGroups()
  local nb = Numv(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local nbank = Numv(rawget(_G, "NUM_BANKBAGSLOTS")) or 7
  local main = Numv(rawget(_G, "BANK_CONTAINER")) or -1
  local bags = {}
  for id = nb + 1, nb + nbank do bags[#bags + 1] = id end
  return { { "Bank", { main } }, { "Bankbeutel", bags }, { "Reagenzbank", { -3 } } }
end

local function CountItem(id, includeBank)
  local st, p = CallAny("C_Item.GetItemCount", "GetItemCount", id, includeBank)
  if st ~= "ok" then return st end
  local v = Numv(p[1])
  if v then return "ok", v end
  return Cls(p[1]) == "secret" and "secret" or "nil"
end

local function BankProbe()
  local m = M()
  if not m then return end
  local r = m.bank
  Bump(r, "opens")
  if session.bankDone or session.bankTries >= MAX_BANK_TRIES then Bump(r, "repeats") return end
  session.bankTries = session.bankTries + 1
  local ids, set, qty = {}, {}, {}
  for _, g in ipairs(BankGroups()) do
    local gname, list = g[1], g[2]
    local gs = r["g_" .. gname]
    if type(gs) ~= "table" then gs = {} r["g_" .. gname] = gs end
    for _, cid in ipairs(list) do
      local nst, np = CallAny("C_Container.GetContainerNumSlots", "GetContainerNumSlots", cid)
      Tally(gs, "numSlots", First(nst, np))
      local slots = nst == "ok" and Numv(np[1]) or nil
      if slots and slots > 0 then
        gs.slots = N(gs.slots) + slots
        for s = 1, math.min(slots, DEF_GB_SLOTS) do
          local ist, id, cnt = SlotItem(cid, s)
          Tally(gs, "itemInfo", ist)
          if ist == "ok" and id then
            qty[id] = (qty[id] or 0) + (cnt or 1)
            if #ids < MAX_BAGIDS then AddId(ids, set, id) end
          end
        end
      end
    end
  end
  -- Vergleich ohne/mit includeBank für bis zu 5 Items aus Bankfächern
  local yes, no, unclear = 0, 0, 0
  for i = 1, math.min(#ids, MAX_EXAMPLES) do
    local id = ids[i]
    local s0, w0 = CountItem(id, false)
    local s1, w1 = CountItem(id, true)
    if s0 == "ok" and s1 == "ok" then
      if w1 > w0 then yes = yes + 1 elseif w1 == w0 then no = no + 1 else unclear = unclear + 1 end
      Example(session.ex.bank, "Item-ID " .. id .. ": ohne Bank " .. w0 .. ", mit Bank " .. w1 .. ", im Bankfach gesehen " .. tostring(qty[id] or 0))
    else
      unclear = unclear + 1
      if s0 == "miss" or s1 == "miss" then Bump(r, "countMiss") end
    end
  end
  r.cntYes, r.cntNo, r.cntUnclear = N(r.cntYes) + yes, N(r.cntNo) + no, N(r.cntUnclear) + unclear
  if yes > 0 then r.verdict = "ja"
  elseif no > 0 and unclear == 0 then r.verdict = "nein"
  else r.verdict = "unklar" end
  r.verdictAt = Now()
  if #ids > 0 and (yes > 0 or no > 0) then session.bankDone = true end
  ItemProbe(ids)
  if ns.Log then ns.Log("INFO", "Messung 0.10.1: Bank gemessen (" .. #ids .. " Items verglichen)") end
end

-- ---------------------------------------------------------------- 3) Post
local function MailProbe()
  local m = M()
  if not m then return end
  local r = m.mail
  if session.mailDone then return end
  session.mailTries = session.mailTries + 1
  Bump(r, "opens")
  local st, p = CallPath("GetInboxNumItems")
  Tally(r, "numItems", First(st, p))
  local n = st == "ok" and Numv(p[1]) or 0
  if n > 0 or session.mailTries >= MAX_MAIL_TRIES then session.mailDone = true end
  n = math.min(math.max(n, 0), MAX_MAIL)
  local calls = 0
  local maxAtt = Numv(rawget(_G, "ATTACHMENTS_MAX_RECEIVE")) or 16
  for i = 1, n do
    local ist, ip = CallPath("GetInboxItem", i, 1)
    calls = calls + 1
    if ist == "ok" and ip[1] ~= nil then
      r.mailsWithAttach = N(r.mailsWithAttach) + 1
      for j = 1, math.min(maxAtt, 16) do
        if calls >= MAX_ATT_CALLS then Bump(r, "capped") break end
        local ast, ap
        if j == 1 then ast, ap = ist, ip else ast, ap = CallPath("GetInboxItem", i, j) calls = calls + 1 end
        if ast == "ok" and ap[1] ~= nil then
          r.attach = N(r.attach) + 1
          Tally(r, "attName", Cls(ap[1]))
          Tally(r, "attCount", Cls(ap[4]))
          Tally(r, "attItemId", Cls(ap[2]))
          local lst, lp = CallPath("GetInboxItemLink", i, j)
          calls = calls + 1
          Tally(r, "attLink", First(lst, lp))
        elseif ast ~= "ok" then
          Tally(r, "attName", ast)
        end
      end
    elseif ist ~= "ok" then
      Tally(r, "attName", ist)
    end
    if calls >= MAX_ATT_CALLS then Bump(r, "capped") break end
  end
  r.lastMails = n
  if ns.Log then ns.Log("INFO", "Messung 0.10.1: Briefkasten gemessen (" .. n .. " Briefe)") end
end

-- ---------------------------------------------------------------- 4) Gildenbank
local function GbankSlots(tab, t)
  local slots = Numv(rawget(_G, "MAX_GUILDBANK_SLOTS_PER_TAB")) or DEF_GB_SLOTS
  slots = math.min(math.max(slots, 1), DEF_GB_SLOTS)
  local c = { link = {}, count = {} }
  for s = 1, slots do
    local lst, lp = CallPath("GetGuildBankItemLink", tab, s)
    local ls = First(lst, lp)
    Bump(c.link, ls)
    local ist, ip = CallPath("GetGuildBankItemInfo", tab, s)
    local cs = ist == "ok" and Cls(ip[2]) or ist
    Bump(c.count, cs)
  end
  t.link, t.count, t.at = c.link, c.count, Now()
end

local function Score(t)
  if type(t) ~= "table" or type(t.link) ~= "table" then return -1 end
  return N(t.link.ok) + N(t.link.secret)
end

local function GbankProbe()
  local m = M()
  if not m then return end
  local r = m.gbank
  Bump(r, "opens")
  session.gbDone, session.gbN = {}, 0
  local nst, np = CallPath("GetNumGuildBankTabs")
  Tally(r, "numTabs", First(nst, np))
  local tabs = nst == "ok" and Numv(np[1]) or 0
  r.tabs = math.min(math.max(tabs, 0), MAX_GB_TABS)
  local cst, cp = CallPath("GetCurrentGuildBankTab")
  Tally(r, "currentTab", First(cst, cp))
  if type(r.tab) ~= "table" then r.tab = {} end
  for tab = 1, r.tabs do
    local ist, ip = CallPath("GetGuildBankTabInfo", tab)
    Tally(r, "tabInfo", First(ist, ip))
    local view = false
    if ist == "ok" then
      Tally(r, "tabName", Cls(ip[1]))
      local v = ip[3]
      local vc = Cls(v)
      Tally(r, "tabViewable", vc)
      if vc == "ok" and v == true then view = true end
    end
    local key = "t" .. tab
    if type(r.tab[key]) ~= "table" then r.tab[key] = {} end
    r.tab[key].viewable = view
    if view then
      local tmp = {}
      GbankSlots(tab, tmp)
      if Score(tmp) >= Score(r.tab[key]) then r.tab[key].link, r.tab[key].count, r.tab[key].at = tmp.link, tmp.count, tmp.at end
    end
  end
  if ns.Log then ns.Log("INFO", "Messung 0.10.1: Gildenbank gemessen (" .. r.tabs .. " Tabs)") end
end

local function GbankData()
  local m = M()
  if not m or not session.open.gbank then return end
  local r = m.gbank
  if session.gbN >= MAX_GB_TABS then return end
  local cst, cp = CallPath("GetCurrentGuildBankTab")
  local tab = cst == "ok" and Numv(cp[1]) or nil
  if not tab or tab < 1 or tab > MAX_GB_TABS or session.gbDone[tab] then return end
  session.gbDone[tab] = true
  session.gbN = session.gbN + 1
  if type(r.tab) ~= "table" then r.tab = {} end
  local key = "t" .. tab
  if type(r.tab[key]) ~= "table" then r.tab[key] = {} end
  local tmp = {}
  GbankSlots(tab, tmp)
  Bump(r, "dataPhases")
  if Score(tmp) >= Score(r.tab[key]) then r.tab[key].link, r.tab[key].count, r.tab[key].at = tmp.link, tmp.count, tmp.at end
end

-- ---------------------------------------------------------------- 6) Rezept-Planer-Basis
-- Wird aus dem Berufs-Scan aufgerufen (nur bei offenem Berufsfenster, je Beruf einmal pro Sitzung).
function ns.PlannerProbe(prof, all, n)
  local m = M()
  if not m or type(prof) ~= "string" or session.rec[prof] then return end
  if not (ns.scanState and ns.scanState.open) or type(all) ~= "table" then return end
  session.rec[prof] = true
  local r = m.recipe
  Bump(r, "profs")
  local picked = {}
  for i = 1, n or 0 do
    if #picked >= 3 then break end
    local e = all[i]
    local id = e and Numv(e.id)
    local info = e and e.info
    if id and type(info) == "table" and not IsSecret(info) then
      local ok, lr = pcall(function() return info.learned end)
      if ok and not IsSecret(lr) and lr == false then picked[#picked + 1] = id end
    end
  end
  if #picked == 0 then Bump(r, "profNoUnlearned") return end
  for _, id in ipairs(picked) do
    if session.recTried >= 36 then break end
    session.recTried = session.recTried + 1
    Bump(r, "tried")
    local st, p = CallPath("C_TradeSkillUI.GetRecipeSchematic", id, false)
    if st == "miss" then Bump(r, "apiMiss")
    elseif st == "err" then Bump(r, "callErr")
    else
      local v = p[1]
      if IsSecret(v) then Bump(r, "secret")
      elseif type(v) ~= "table" then Bump(r, "noTable")
      else
        local ok, list = pcall(function() return v.reagentSlotSchematics end)
        if not ok or IsSecret(list) then Bump(r, "secret")
        elseif type(list) ~= "table" then Bump(r, "noList")
        else
          local okn, cnt = pcall(function() return #list end)
          if okn and cnt > 0 then Bump(r, "withReagents") else Bump(r, "empty") end
        end
      end
    end
  end
end

-- ---------------------------------------------------------------- Fenster-Verwaltung / Events
local GROUPS = {
  merchant = { hot = { "MERCHANT_UPDATE", "GET_ITEM_INFO_RECEIVED" } },
  bank = { hot = { "BAG_UPDATE", "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "GET_ITEM_INFO_RECEIVED" } },
  mail = { hot = { "MAIL_INBOX_UPDATE" } },
  gbank = { hot = { "GUILDBANK_UPDATE_TABS", "GUILDBANKBAGSLOTS_CHANGED" } },
}

local Close
local HOT = {}
local function Sweep()
  local t = Now()
  for g, at in pairs(session.open) do
    if type(at) == "number" and t - at > STALE_OPEN then Close(g) end
  end
end

local function MakeHot(ev)
  HOT[ev] = function(event)
    pcall(function()
      Count(event)
      if event == "MAIL_INBOX_UPDATE" and session.open.mail and not session.mailDone then MailProbe() end
      if event == "GUILDBANKBAGSLOTS_CHANGED" then GbankData() end
      Sweep()
    end)
  end
end
for _, g in pairs(GROUPS) do
  for _, ev in ipairs(g.hot) do if not HOT[ev] then MakeHot(ev) end end
end

local function Ref(ev)
  session.hotRef[ev] = (session.hotRef[ev] or 0) + 1
  if session.hotRef[ev] == 1 then
    ns.On(ev, HOT[ev])
    session.evKnown[ev] = ns.EventStatus and ns.EventStatus(ev)
  end
end
local function Unref(ev)
  local c = session.hotRef[ev] or 0
  if c <= 0 then return end
  session.hotRef[ev] = c - 1
  if c - 1 == 0 then ns.Off(ev, HOT[ev]) end
end

local function Open(group)
  if session.open[group] then session.open[group] = Now() return end
  session.open[group] = Now()
  for _, ev in ipairs(GROUPS[group].hot) do Ref(ev) end
end
Close = function(group)
  if not session.open[group] then return end
  session.open[group] = nil
  for _, ev in ipairs(GROUPS[group].hot) do Unref(ev) end
  if group == "mail" then session.mailDone, session.mailTries = false, 0 end
  if group == "gbank" then session.gbDone, session.gbN = {}, 0 end
end

local function Safe(fn)
  local ok = pcall(fn)
  if not ok then
    pcall(function()
      local m = M()
      if m then Bump(m, "probeErr") end
    end)
  end
end

-- Dauerhaft angemeldet: nur seltene Fenster-Events. Jeder Handler läuft in pcall, schreibt nie in den Chat.
local WINDOW_EVENTS = {
  MERCHANT_SHOW = function() Open("merchant") MerchantProbe() end,
  MERCHANT_CLOSED = function() Close("merchant") end,
  BANKFRAME_OPENED = function() Open("bank") BankProbe() end,
  BANKFRAME_CLOSED = function() Close("bank") end,
  MAIL_SHOW = function() Open("mail") session.mailDone, session.mailTries = false, 0 end,
  MAIL_CLOSED = function() Close("mail") end,
  GUILDBANKFRAME_OPENED = function() Open("gbank") GbankProbe() end,
  GUILDBANKFRAME_CLOSED = function() Close("gbank") end,
}
local WINDOW_ORDER = { "MERCHANT_SHOW", "MERCHANT_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
  "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" }
for _, ev in ipairs(WINDOW_ORDER) do
  ns.On(ev, function(event)
    pcall(Count, event)
    Safe(WINDOW_EVENTS[event])
  end)
end

-- ---------------------------------------------------------------- Ausgabe
local function Tl(t, f)
  local c = type(t) == "table" and type(t[f]) == "table" and t[f] or {}
  return string.format("lesbar %d, secret %d, nil %d, Fehler %d%s", N(c.ok), N(c.secret), N(c["nil"]), N(c.err),
    N(c.miss) > 0 and (", API fehlt " .. N(c.miss)) or "")
end

local function Sum(...)
  local out = { ok = 0, secret = 0, ["nil"] = 0, err = 0, miss = 0 }
  for i = 1, select("#", ...) do
    local c = select(i, ...)
    if type(c) == "table" then
      for k in pairs(out) do out[k] = out[k] + N(c[k]) end
    end
  end
  return out
end

-- ja | teilweise | gesperrt | nein | Fehler | noch nicht gemessen
local function Verdict(c)
  local ok, sec, nl, er, ms = N(c.ok), N(c.secret), N(c["nil"]), N(c.err), N(c.miss)
  if ok + sec + nl + er + ms == 0 then return "noch nicht gemessen" end
  if ok == 0 then
    if sec > 0 then return "gesperrt" end
    if er > 0 then return "Fehler" end
    return "nein"
  end
  if sec > 0 or er > 0 or nl > 0 or ms > 0 then return "teilweise" end
  return "ja"
end

local function Apis(list)
  local parts = {}
  for _, p in ipairs(list) do parts[#parts + 1] = p .. "=" .. YN(Have(p)) end
  return table.concat(parts, ", ")
end

local function EvText(ev, m)
  local st = ns.EventStatus and ns.EventStatus(ev)
  if st == nil then st = session.evKnown[ev] end
  local e = m and m.ev and type(m.ev[ev]) == "table" and m.ev[ev] or {}
  return ev .. " " .. (st == true and "ok" or (st == false and "NEIN" or "?")) .. " " .. N(e.n) .. "x"
    .. (e.first and (" (erste " .. Stamp(e.first) .. ", letzte " .. Stamp(e.last) .. ")") or "")
end

local function Evs(list, m)
  local parts = {}
  for _, ev in ipairs(list) do parts[#parts + 1] = EvText(ev, m) end
  return table.concat(parts, "; ")
end

local function Examples(out, list)
  if #list == 0 then out[#out + 1] = "  Beispiel: noch keines (nur in dieser Sitzung, nicht gespeichert)" return end
  for _, l in ipairs(list) do out[#out + 1] = "  Beispiel: " .. l end
end

local function MerchantLines(m, out)
  local r = m.merch
  local v = Verdict(Sum(r.link, r.price))
  if not Have("GetMerchantNumItems") or not Have("GetMerchantItemInfo") then v = "nein (API fehlt)" end
  out[#out + 1] = "Händler-Scan still möglich: " .. v .. " | " .. N(r.measured) .. " Händler gemessen (" .. N(r.opens) .. " Öffnungen, "
    .. N(r.repeats) .. " wiederholt, " .. N(r.skipped) .. " übersprungen), Angebote " .. N(r.offers)
  out[#out + 1] = "  APIs: " .. Apis({ "GetMerchantNumItems", "GetMerchantItemInfo", "GetMerchantItemLink", "GetMerchantItemCostInfo",
    "GetMerchantItemCostItem", "C_MerchantFrame" })
  out[#out + 1] = "  Events: " .. Evs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED" }, m)
  out[#out + 1] = "  Item-Link: " .. Tl(r, "link") .. " | Preis: " .. Tl(r, "price") .. " | Vorrat/Limit: " .. Tl(r, "stock")
    .. " | Name des Angebots: " .. Tl(r, "itemName")
  out[#out + 1] = "  Zusatzkosten: Angebote mit Zusatzwährung/Item " .. N(r.costOffers) .. ", Posten gesamt " .. N(r.costItems)
    .. " | CostInfo: " .. Tl(r, "costInfo") .. " | CostItem: " .. Tl(r, "costItem") .. " | Kosten-Link: " .. Tl(r, "costLink")
    .. " | Kosten-Menge: " .. Tl(r, "costValue")
  out[#out + 1] = "  Händlername: " .. Tl(r, "name") .. " | Zone: " .. Tl(r, "zone") .. " | Unterzone: " .. Tl(r, "subzone")
  out[#out + 1] = "  Position: Karte (GetBestMapForUnit) " .. Tl(r, "mapId") .. " | GetPlayerMapPosition " .. Tl(r, "mapPos")
    .. " | UnitPosition " .. Tl(r, "unitPos")
  Examples(out, session.ex.merch)
end

local function BankLines(m, out)
  local r = m.bank
  local v = r.verdict
  if v ~= "ja" and v ~= "nein" and v ~= "unklar" then v = N(r.opens) == 0 and "noch nicht gemessen (Bank öffnen)" or "unklar" end
  out[#out + 1] = "Bank: zählt Bank (GetItemCount mit includeBank): " .. v .. " | Vergleiche ja " .. N(r.cntYes) .. ", nein " .. N(r.cntNo)
    .. ", unklar " .. N(r.cntUnclear) .. ", Öffnungen " .. N(r.opens) .. (r.verdictAt and (" | zuletzt " .. Stamp(r.verdictAt)) or "")
  out[#out + 1] = "  APIs: " .. Apis({ "C_Item.GetItemCount", "GetItemCount", "C_Container.GetContainerNumSlots", "C_Container.GetContainerItemInfo",
    "GetContainerNumSlots", "GetContainerItemInfo" })
  for _, g in ipairs({ "Bank", "Bankbeutel", "Reagenzbank" }) do
    local gs = type(r["g_" .. g]) == "table" and r["g_" .. g] or {}
    out[#out + 1] = "  " .. g .. ": Plätze " .. N(gs.slots) .. " | Platzzahl: " .. Tl(gs, "numSlots") .. " | Platzinfo: " .. Tl(gs, "itemInfo")
  end
  out[#out + 1] = "  Events: " .. Evs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "BAG_UPDATE_DELAYED", "BAG_UPDATE" }, m)
  Examples(out, session.ex.bank)
end

local function MailLines(m, out)
  local r = m.mail
  local v = Verdict(Sum(r.attLink, r.attCount))
  if not Have("GetInboxNumItems") or not Have("GetInboxItem") then v = "nein (API fehlt)" end
  if N(r.opens) > 0 and N(r.attach) == 0 and v == "noch nicht gemessen" then v = "unklar (keine Anhänge im Briefkasten)" end
  out[#out + 1] = "Post: Anhänge lesbar: " .. v .. " | Messungen " .. N(r.opens) .. ", Briefe zuletzt " .. N(r.lastMails) .. ", mit Anhang "
    .. N(r.mailsWithAttach) .. ", Anhänge " .. N(r.attach)
  out[#out + 1] = "  APIs: " .. Apis({ "GetInboxNumItems", "GetInboxItem", "GetInboxItemLink" })
  out[#out + 1] = "  Item-Link: " .. Tl(r, "attLink") .. " | Anzahl: " .. Tl(r, "attCount") .. " | Item-ID: " .. Tl(r, "attItemId")
    .. " | Name: " .. Tl(r, "attName") .. " | Briefzahl: " .. Tl(r, "numItems")
  out[#out + 1] = "  Events: " .. Evs({ "MAIL_SHOW", "MAIL_INBOX_UPDATE" }, m)
end

local function GbankLines(m, out)
  local r = m.gbank
  local tl, tc = { ok = 0, secret = 0, ["nil"] = 0, err = 0, miss = 0 }, { ok = 0, secret = 0, ["nil"] = 0, err = 0, miss = 0 }
  local tabsData = 0
  for _, t in pairs(type(r.tab) == "table" and r.tab or {}) do
    if type(t) == "table" and type(t.link) == "table" then
      for k in pairs(tl) do tl[k] = tl[k] + N(t.link[k]) tc[k] = tc[k] + N((t.count or {})[k]) end
      if N(t.link.ok) + N(t.link.secret) > 0 then tabsData = tabsData + 1 end
    end
  end
  local v
  if not Have("GetGuildBankItemInfo") or not Have("GetNumGuildBankTabs") then v = "nein (API fehlt)"
  elseif N(r.opens) == 0 then v = "noch nicht gemessen (Gildenbank öffnen)"
  elseif N(tl.secret) > 0 and N(tl.ok) == 0 then v = "gesperrt"
  elseif N(tl.ok) > 0 and N(tl.secret) == 0 then v = "ja"
  elseif N(tl.ok) > 0 then v = "teilweise"
  else v = "unklar (keine Slot-Daten; Tab im Fenster anklicken, dann erneut öffnen)" end
  out[#out + 1] = "Gildenbank: Snapshot mit Zeitstempel realistisch: " .. v .. " | Öffnungen " .. N(r.opens) .. ", Tabs " .. N(r.tabs)
    .. ", Tabs mit Slot-Daten " .. tabsData .. ", Datenphasen " .. N(r.dataPhases)
  out[#out + 1] = "  APIs: " .. Apis({ "GetGuildBankItemInfo", "GetGuildBankTabInfo", "GetGuildBankItemLink", "GetNumGuildBankTabs",
    "GetCurrentGuildBankTab", "C_GuildBank" })
  out[#out + 1] = "  Tabzahl: " .. Tl(r, "numTabs") .. " | aktueller Tab: " .. Tl(r, "currentTab") .. " | Tab-Info: " .. Tl(r, "tabInfo")
    .. " | Tabname: " .. Tl(r, "tabName") .. " | Tab sichtbar: " .. Tl(r, "tabViewable")
  out[#out + 1] = "  Slots (alle Tabs): Item-Link lesbar " .. N(tl.ok) .. ", secret " .. N(tl.secret) .. ", nil " .. N(tl["nil"]) .. ", Fehler "
    .. N(tl.err) .. " | Anzahl lesbar " .. N(tc.ok) .. ", secret " .. N(tc.secret) .. ", nil " .. N(tc["nil"]) .. ", Fehler " .. N(tc.err)
  for i = 1, MAX_GB_TABS do
    local t = type(r.tab) == "table" and r.tab["t" .. i] or nil
    if type(t) == "table" then
      local l, c = type(t.link) == "table" and t.link or {}, type(t.count) == "table" and t.count or {}
      out[#out + 1] = "  Tab " .. i .. ": sichtbar " .. YN(t.viewable == true) .. " | Link lesbar " .. N(l.ok) .. ", secret " .. N(l.secret)
        .. ", nil " .. N(l["nil"]) .. " | Anzahl lesbar " .. N(c.ok) .. ", secret " .. N(c.secret) .. ", nil " .. N(c["nil"])
        .. (t.at and (" | Stand " .. Stamp(t.at)) or "")
    end
  end
  out[#out + 1] = "  Events: " .. Evs({ "GUILDBANKFRAME_OPENED", "GUILDBANK_UPDATE_TABS", "GUILDBANKBAGSLOTS_CHANGED" }, m)
end

local function ItemLines(m, out)
  local r = m.item
  local v = Verdict(type(r.bind) == "table" and r.bind or {})
  if not Have("C_Item.GetItemInfo") and not Have("GetItemInfo") then v = "nein (API fehlt)" end
  out[#out + 1] = "Bind-Typ (Rückgabe 14 von GetItemInfo): " .. v .. " | Messläufe " .. N(r.runs) .. ", Items " .. N(r.items) .. ", nicht im Cache "
    .. N(r.cacheMiss) .. " | bindType: " .. Tl(r, "bind")
  local vals, rets = {}, {}
  for k, c in pairs(type(r.bindVal) == "table" and r.bindVal or {}) do vals[#vals + 1] = tostring(k):gsub("^t", "") .. "=" .. N(c) end
  for k, c in pairs(r) do
    local n = type(k) == "string" and k:match("^ret(%d+)$")
    if n then rets[#rets + 1] = n .. "=" .. N(c) end
  end
  table.sort(vals) table.sort(rets)
  out[#out + 1] = "  Werte (bindType=Anzahl): " .. (#vals > 0 and table.concat(vals, ", ") or "-") .. " | Anzahl Rückgabewerte (n=Aufrufe): "
    .. (#rets > 0 and table.concat(rets, ", ") or "-") .. ", Maximum " .. N(r.retMax)
  out[#out + 1] = "  APIs: " .. Apis({ "C_Item.GetItemInfo", "GetItemInfo", "C_Item.RequestLoadItemDataByID" }) .. " (Nachladen wird nie angefordert)"
  out[#out + 1] = "  Events: " .. EvText("GET_ITEM_INFO_RECEIVED", m)
  Examples(out, session.ex.item)
end

local function RecipeLines(m, out)
  local r = m.recipe
  local tried = N(r.tried)
  local v
  if not Have("C_TradeSkillUI.GetRecipeSchematic") then v = "nein (API fehlt)"
  elseif tried == 0 then v = N(r.profNoUnlearned) > 0 and "unklar (keine ungelernten Rezepte in der Liste)" or "noch nicht gemessen (Berufsfenster öffnen)"
  elseif N(r.withReagents) == tried then v = "ja"
  elseif N(r.withReagents) > 0 then v = "teilweise"
  elseif N(r.secret) > 0 then v = "gesperrt"
  elseif N(r.callErr) > 0 then v = "Fehler"
  else v = "nein" end
  out[#out + 1] = "Rezept-Planer: ungelernte Rezepte liefern Zutaten (GetRecipeSchematic(id,false)): " .. v .. " | Berufe geprüft " .. N(r.profs)
    .. ", ohne ungelernte Rezepte " .. N(r.profNoUnlearned) .. ", Rezepte geprüft " .. tried .. ", mit Zutaten " .. N(r.withReagents)
    .. ", leer " .. N(r.empty) .. ", ohne Zutatenfeld " .. N(r.noList) .. ", secret " .. N(r.secret) .. ", Aufruf-Fehler " .. N(r.callErr)
end

function ns.Measure091Lines()
  local out = {}
  local m = M()
  if not m then return { "Messung 0.10.1: Datenbank nicht verfügbar." } end
  out[#out + 1] = "Messung 0.10.1 (Rezept-Planer): nur Zähler, nur beim Öffnen der Fenster, nichts gesendet. Fehler in Messpunkten: "
    .. (N(m.err) + N(m.probeErr)) .. " (pcall-gefangen)"
  for _, fn in ipairs({ MerchantLines, BankLines, MailLines, GbankLines, ItemLines, RecipeLines }) do
    local ok = pcall(fn, m, out)
    if not ok then out[#out + 1] = "(Messpunkt fehlgeschlagen)" end
  end
  local clean = {}
  for _, l in ipairs(out) do
    local c = ns.CleanText and ns.CleanText(l) or l
    clean[#clean + 1] = c or "<geheim>"
  end
  return clean
end

ns.Measure091 = { Lines = ns.Measure091Lines, ProbeRecipes = ns.PlannerProbe }

ns.On("ADDON_LOADED", function(_, name)
  if name ~= ns.ADDON_NAME then return end
  M()
end)
