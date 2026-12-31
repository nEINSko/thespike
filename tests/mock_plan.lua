-- v0.13.0: Einkaufsliste (Plan.lua, UI/ModernPlan.lua). Wird von mock_ui.lua geladen.
local C = ...
local check, fresh = C.check, C.fresh
C.installBlizzFuncs() C.installXML(nil)

local function ev(n, e, ...) n.frame._scripts.OnEvent(n.frame, e, ...) end
local function evset(n) local s = {} for _, e in ipairs(n.EventList()) do s[e] = true end return s end

-- Geheimer Wert wie im Client: jede Operation wirft
local SMT = {}
local function boom() error("attempt to perform string operation on a secret value") end
SMT.__index, SMT.__len, SMT.__concat, SMT.__lt, SMT.__le, SMT.__tostring, SMT.__call, SMT.__newindex, SMT.__add, SMT.__eq =
  boom, boom, boom, boom, boom, boom, boom, boom, boom, boom
local function secret() return setmetatable({}, SMT) end
local oldSecret = rawget(_G, "issecretvalue")
issecretvalue = function(v) return type(v) == "table" and getmetatable(v) == SMT end

local saved = {}
for _, k in ipairs({ "C_TradeSkillUI", "C_Item", "C_Container", "GetTime", "NUM_BAG_SLOTS", "NUM_BANKBAGSLOTS", "BANK_CONTAINER" }) do saved[k] = rawget(_G, k) end

-- Rezepte: 10 = 2x Leinen(100) + 1x Faden(200); 11 = 1x Leinen + 3x Wolle(300); 12 = Fehler; 13 = leer; 14 = geheim
local SCH = {
  [10] = { reagentSlotSchematics = { { quantityRequired = 2, reagents = { { itemID = 100 } } }, { quantityRequired = 1, reagents = { { itemID = 200 } } } } },
  [11] = { reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = 100 } } }, { quantityRequired = 3, reagents = { { itemID = 300 } } } } },
  [13] = { reagentSlotSchematics = {} },
}
local schemaCalls = 0
local NOW = 1000
GetTime = function() return NOW end
local bags = { [100] = 0, [200] = 0, [300] = 0 }
local bankReal = { [100] = 5, [300] = 1 }
local calls = {}
local requests = {}
local NAMES = { [100] = "Leinenstoff", [200] = "Feiner Faden", [300] = "Wolle" }
C_TradeSkillUI = { GetRecipeSchematic = function(id, _)
  schemaCalls = schemaCalls + 1
  if id == 12 then error("kaputt") end
  if id == 14 then return secret() end
  return SCH[id]
end }
local showNames = true
C_Item = {
  GetItemCount = function(id, bank) calls[#calls + 1] = bank and "bank" or "bag" return bags[id] or 0 end,
  GetItemInfo = function(id) if showNames then return NAMES[id] end end,
  GetItemIconByID = function(id) return 130000 + id end,
  RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end,
}
NUM_BAG_SLOTS, NUM_BANKBAGSLOTS, BANK_CONTAINER = 4, 7, -1
local bankSlots = { 100, 300 } -- Reihenfolge der Bankfächer; Anzahl je Item steht in bankReal
C_Container = {
  GetContainerNumSlots = function(c) if c == -1 then return #bankSlots end return 0 end,
  GetContainerItemInfo = function(c, s)
    if c == -1 and bankSlots[s] and (bankReal[bankSlots[s]] or 0) > 0 then return { itemID = bankSlots[s], stackCount = bankReal[bankSlots[s]] } end
  end,
}

local n = fresh(true)
local Plan = n.Plan
check(Plan ~= nil, "Plan: Modul geladen")
local R10 = { id = 10, name = "Leinenband", prof = "Schneiderei" }
local R11 = { id = 11, name = "Wollstoff", prof = "Schneiderei" }

-- Liste ----------------------------------------------------------------
check(Plan.Count() == 0 and type(n.DB().plans) == "table" and n.DB().plans.lists[n.DB().plans.active].name == "Meine Liste", "Plan: leere Liste in db.plans (0.14.0, vorher db.plan)")
check(select(2, Plan.Add(R10, 1)) == 1 and select(2, Plan.Add(R10, 1)) == 2, "Plan: Add erhöht Menge")
check(Plan.SetQty(10, 5000) == 999, "Plan: Menge nach oben auf 999 begrenzt")
check(Plan.SetQty(10, 0) == 1 and Plan.SetQty(10, -4) == 1, "Plan: Menge nach unten auf 1 begrenzt")
check(Plan.SetQty(10, "abc") == nil and Plan.Qty(10) == 1, "Plan: Unsinn ändert nichts")
check(Plan.Add(nil, 1) == false and Plan.Add({ name = "x" }, 1) == false, "Plan: ungültiges Rezept abgelehnt")
Plan.Add(R11, 1)
check(Plan.Count() == 2, "Plan: zwei Rezepte")
check(Plan.Remove(11) and Plan.Count() == 1 and not Plan.Remove(11), "Plan: Entfernen")
Plan.Clear()
check(Plan.Count() == 0, "Plan: Leeren")
for i = 1, 40 do Plan.Add({ id = 1000 + i, name = "R" .. i, prof = "x" }, 1) end
local ok, why = Plan.Add({ id = 5000, name = "zu viel", prof = "x" }, 1)
check(Plan.Count() == 40 and ok == false and why == "full", "Plan: Obergrenze 40 (0.14.0, vorher 100)")
check(select(1, Plan.Add({ id = 1001, name = "R1", prof = "x" }, 3)) == true and Plan.Qty(1001) == 4, "Plan: vorhandenes Rezept erhöhen geht auch bei voller Liste")
Plan.Clear()

-- Persistenz / Reparatur ----------------------------------------------------
Plan.Add(R10, 3)
local db = n.DB()
local n2 = fresh(true)
n2.DB().plan = { { id = 10, name = "Leinenband", prof = "Schneiderei", qty = 3 }, { id = 10, qty = 1 }, "müll", { id = "x" }, { id = 11, qty = 9999 } }
check(n2.Plan.Count() == 2 and n2.Plan.Qty(10) == 3 and n2.Plan.Qty(11) == 999, "Plan: Reload repariert kaputte Einträge, doppelte weg, Menge begrenzt")
check(n2.Plan.Find(11).name ~= nil and n2.Plan.Find(11).prof == "", "Plan: fehlender Name/Beruf ersetzt")
local big = {}
for i = 1, 130 do big[i] = { id = i, qty = 1 } end
local n3 = fresh(true)
n3.DB().plan = big
check(n3.Plan.Count() == 100, "Plan: zu lange gespeicherte Liste auf 100 gekürzt")
n = fresh(true) Plan = n.Plan

-- Zusammenrechnung ---------------------------------------------------------
Plan.Add(R10, 3)   -- 6x Leinen, 3x Faden
Plan.Add(R11, 10)  -- 10x Leinen, 30x Wolle
local r = Plan.Compute(true)
local by = {}
for _, it in ipairs(r.items) do by[it.id] = it end
check(#r.items == 3 and by[100].need == 16 and by[200].need == 3 and by[300].need == 30, "Rechnen: gleiche Zutaten zusammengefasst (16/3/30)")
check(by[100].missing == 16 and by[200].missing == 3 and by[300].missing == 30, "Rechnen: Taschen 0 -> alles fehlt")
check(by[100].name == "Leinenstoff" and by[100].icon == 130100, "Rechnen: Name und Icon")
check(r.items[#r.items].missing > 0, "Rechnen: sortiert, fehlende zuerst")
bags[100], bags[200], bags[300] = 10, 3, 40
r = Plan.Compute(true) by = {} for _, it in ipairs(r.items) do by[it.id] = it end
check(by[100].missing == 6 and by[200].missing == 0 and by[300].missing == 0, "Rechnen: Taschen teilweise/genug")
check(r.items[#r.items].missing == 0 and r.missingN == 1, "Rechnen: erledigte Zeilen zuletzt, 1 Zutat fehlt")
check(by[100].bank == nil and by[100].bags == 10, "Rechnen: Bank unbekannt -> nil")
local liveBank = 0
for _, c in ipairs(calls) do if c ~= "bag" then liveBank = liveBank + 1 end end
check(#calls > 0 and liveBank == 0, "Rechnen: nie live die Bank gezählt (" .. #calls .. " Aufrufe, " .. liveBank .. " Bank)")

-- Bank ----------------------------------------------------------------
ev(n, "BANKFRAME_OPENED")
local stand = Plan.BankStand()
check(stand ~= nil and n.DB().bank[n.CharKey()].items[100] == 5 and n.DB().bank[n.CharKey()].items[300] == 1, "Bank: beim Öffnen gezählt und in db.bank[Char] gespeichert")
bags[100] = 0
r = Plan.Compute(true) by = {} for _, it in ipairs(r.items) do by[it.id] = it end
check(by[100].bank == 5 and by[100].missing == 11 and by[300].bank == 1, "Bank: Fehlt = Bedarf - Taschen - Bank (16-0-5=11)")
check(by[200].bank == 0, "Bank: bekannte Bank, Item nicht drin -> 0")
Plan.SetUseBank(false)
r = Plan.Compute(true) by = {} for _, it in ipairs(r.items) do by[it.id] = it end
check(by[100].bank == nil and by[100].missing == 16, "Bank: Schalter aus -> nicht gezählt")
Plan.SetUseBank(true)
ev(n, "BANKFRAME_CLOSED")
bankReal[100] = 99 -- Bank ändert sich, aber geschlossen: gespeicherter Stand bleibt
r = Plan.Compute(true)
local b100 for _, it in ipairs(r.items) do if it.id == 100 then b100 = it end end
check(b100.bank == 5, "Bank: veralteter Stand bleibt bis zum nächsten Öffnen")
ev(n, "BANKFRAME_OPENED")
check(n.DB().bank[n.CharKey()].items[100] == 99, "Bank: nächstes Öffnen liest den echten Stand (99)")
bankReal[100] = 5
ev(n, "BANKFRAME_CLOSED")
local realSlots = C_Container.GetContainerNumSlots
C_Container.GetContainerNumSlots = function() return 0 end
ev(n, "BANKFRAME_OPENED")
check(n.DB().bank[n.CharKey()].items[100] == 99, "Bank: unlesbare Bank überschreibt den alten Stand nicht")
C_Container.GetContainerNumSlots = realSlots
ev(n, "BANKFRAME_CLOSED")
bankReal[100] = 5
ev(n, "BANKFRAME_OPENED") ev(n, "BANKFRAME_CLOSED")
local nb = fresh(true)  -- neue DB: ab hier gehört n.DB() nicht mehr zu n
check(nb.Plan.BankData() == nil and nb.Plan.BankStand() == nil, "Bank: nie geöffnet -> keine Bankdaten")

-- W3: BAG_UPDATE_DELAYED nur bei offener Bank ODER offener Einkaufsliste ----------
do
  local nw = fresh(true)
  local function has(e) for _, x in ipairs(nw.EventList()) do if x == e then return true end end return false end
  check(not has("BAG_UPDATE_DELAYED"), "W3: ohne Bank/Liste kein BAG_UPDATE_DELAYED")
  ev(nw, "BANKFRAME_OPENED")
  check(has("BAG_UPDATE_DELAYED"), "W3: Bank offen -> BAG_UPDATE_DELAYED angemeldet")
  check(not table.concat(nw.PlanLines(), "|"):find("Einkaufsliste offen: ja", 1, true), "W3: Bank offen heißt nicht Einkaufsliste offen")
  -- Entnahme: Material wandert von der Bank in die Taschen; Bankstand wird nachgezählt, gedrosselt
  bankReal[100] = 5 bags[100] = 0
  NOW = NOW + 10
  ev(nw, "BANKFRAME_OPENED")
  bankReal[100] = 1 bags[100] = 4 NOW = NOW + 3
  ev(nw, "BAG_UPDATE_DELAYED")
  check(nw.DB().bank[nw.CharKey()].items[100] == 1, "W3: Entnahme bei offener Bank -> Bankstand 1 nachgezählt")
  bankReal[100] = 0 NOW = NOW + 0.5
  ev(nw, "BAG_UPDATE_DELAYED")
  check(nw.DB().bank[nw.CharKey()].items[100] == 1, "W3: innerhalb 2 s nicht erneut gezählt")
  nw.Plan.Open(function() end)
  check(has("BAG_UPDATE_DELAYED") and has("GET_ITEM_INFO_RECEIVED"), "W3: Liste zusätzlich offen -> beide Ereignisse")
  ev(nw, "BANKFRAME_CLOSED")
  check(has("BAG_UPDATE_DELAYED"), "W3: Bank zu, Liste offen -> BAG_UPDATE_DELAYED bleibt")
  nw.Plan.Close()
  check(not has("BAG_UPDATE_DELAYED") and not has("GET_ITEM_INFO_RECEIVED"), "W3: beides zu -> alles abgemeldet (Messmodus gibt sein Ereignis mit der Bank frei)")
  ev(nw, "BANKFRAME_OPENED") ev(nw, "BANKFRAME_CLOSED")
  check(not has("BAG_UPDATE_DELAYED"), "W3: Bank zu ohne Liste -> abgemeldet")
  local cnt2 = 0
  for _, e in ipairs(nw.EventList()) do if e == "BAG_UPDATE_DELAYED" then cnt2 = cnt2 + 1 end end
  ev(nw, "BANKFRAME_OPENED") ev(nw, "BANKFRAME_OPENED")
  local cnt3 = 0
  for _, e in ipairs(nw.EventList()) do if e == "BAG_UPDATE_DELAYED" then cnt3 = cnt3 + 1 end end
  check(cnt2 == 0 and cnt3 == 1, "W3: Bank doppelt geöffnet -> nur eine Anmeldung")
  ev(nw, "BANKFRAME_CLOSED")
  check(table.concat(nw.PlanLines(), "\n"):find("Bank offen: nein", 1, true), "W3: Debug nennt Bankzustand")
  bankReal[100] = 5 bags[100] = 0
end

-- K4: kaputte db.bank -------------------------------------------------------
do
  local nk = fresh(true)
  nk.DB().bank = { [nk.CharKey()] = { at = 500, items = { [100] = 5, [200] = -3, [300] = "x", ["abc"] = 4, [400] = 1e999 } } }
  local d, at = nk.Plan.BankData()
  check(d and d[100] == 5 and d[200] == nil and d[300] == nil and d.abc == nil and at == 500, "K4: nur Zahlen >= 0 aus db.bank übernommen")
  nk.DB().bank = { [nk.CharKey()] = "müll" }
  check(select("#", nk.Plan.BankData()) >= 0 and nk.Plan.BankData() == nil, "K4: db.bank mit Unsinn -> keine Bankdaten")
  nk.DB().bank = 7
  check(pcall(nk.Plan.Compute, true), "K4: db.bank keine Tabelle -> kein Fehler")
end

-- K5: Vornamen-Bankeintrag zieht mit um -----------------------------------------
do
  local nm5 = fresh(true)
  local db5 = { chars = { ["Forever-Klausi"] = { class = "MAGE", recipes = {} } }, syncMeta = {},
    bank = { ["Forever-Klausi"] = { at = 9, items = { [100] = 2 } } } }
  nm5.MigrateOwnKey(db5, "Forever-Klausi Combat")
  check(db5.chars["Forever-Klausi Combat"] ~= nil and db5.chars["Forever-Klausi"] == nil, "K5: Char auf vollen Namen umgezogen")
  check(db5.bank["Forever-Klausi Combat"] and db5.bank["Forever-Klausi Combat"].items[100] == 2 and db5.bank["Forever-Klausi"] == nil,
    "K5: Bankeintrag des Vornamen-Schlüssels zieht mit um")
  local db6 = { chars = { ["Forever-Klausi"] = { class = "MAGE", recipes = {} } },
    bank = { ["Forever-Klausi"] = { at = 9, items = { [100] = 2 } }, ["Forever-Klausi Combat"] = { at = 50, items = { [100] = 7 } } } }
  nm5.MigrateOwnKey(db6, "Forever-Klausi Combat")
  check(db6.bank["Forever-Klausi Combat"].items[100] == 7 and db6.bank["Forever-Klausi"] == nil, "K5: vorhandener neuer Bankeintrag wird nicht überschrieben")
end

-- Fehlerfälle -------------------------------------------------------------
Plan.Clear() Plan.Add(R10, 1) Plan.Add({ id = 12, name = "Kaputt", prof = "x" }, 1) Plan.Add({ id = 13, name = "Leer", prof = "x" }, 1)
Plan.Add({ id = 14, name = "Geheim", prof = "x" }, 1) Plan.Add({ id = 15, name = "Fehlt", prof = "x" }, 1)
local okc, rr = pcall(Plan.Compute, true)
check(okc, "Fehler: Compute wirft nie: " .. tostring(rr))
check(rr.unreadable == 3 + 1 and #rr.items == 2, "Fehler: Fehler/leer/geheim/unbekannt markiert, Summe nur aus lesbaren (" .. tostring(rr.unreadable) .. ")")
local bad = 0 for _, x in ipairs(rr.recipes) do if not x.ok then bad = bad + 1 end end
check(bad == 4, "Fehler: 4 Rezepte als nicht lesbar markiert")
local txt = table.concat(n.PlanLines(), "\n")
check(txt:find("Zutaten nicht lesbar: 4", 1, true) and txt:find("Letzter Fehler: Rezept", 1, true), "Debug: Zähler und letzter Fehler")
local e0 = schemaCalls
Plan.Compute(true)
check(schemaCalls == e0, "Fehler: Schema je Rezept nur einmal gelesen (Cache)")
C_TradeSkillUI = nil
Plan.Clear() Plan.Add(R10, 1)
fresh(true)
local nn = fresh(true) nn.DB().plan = { { id = 10, qty = 1, name = "x", prof = "" } }
check(pcall(nn.Plan.Compute, true) and nn.Plan.Compute(true).unreadable == 1, "Fehler: API fehlt -> Rezept markiert")
C_TradeSkillUI = { GetRecipeSchematic = function(id) schemaCalls = schemaCalls + 1 if id == 12 then error("kaputt") end if id == 14 then return secret() end return SCH[id] end }
-- Geheime Zahlen in der Zutat
SCH[16] = { reagentSlotSchematics = { { quantityRequired = secret(), reagents = { { itemID = 100 } } } } }
SCH[17] = { reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = secret() } } } } }
SCH[18] = { reagentSlotSchematics = { secret() } }
local nz = fresh(true) nz.DB().plan = { { id = 16, qty = 1, name = "a", prof = "" }, { id = 17, qty = 1, name = "b", prof = "" }, { id = 18, qty = 1, name = "c", prof = "" } }
local okz, rz = pcall(nz.Plan.Compute, true)
check(okz and rz.unreadable == 3 and #rz.items == 0, "Fehler: geheime Zahl/ID/Slot -> nicht lesbar, kein Lua-Fehler")
check(nz.Plan.Export():find("Zutaten nicht lesbar", 1, true), "Fehler: Export nennt nicht lesbare Rezepte")

-- K6: Taschen nicht lesbar -> Hinweis im Ergebnis und im Export
do
  local realCount = C_Item.GetItemCount
  C_Item.GetItemCount = function() error("kaputt") end
  local nbg = fresh(true) nbg.DB().plan = { { id = 10, qty = 1, name = "Leinenband", prof = "x" } }
  local rbg = nbg.Plan.Compute(true)
  check(rbg.bagsUnknown == true, "K6: Taschen nicht lesbar -> bagsUnknown")
  check(nbg.Plan.Export():find("Taschen nicht lesbar", 1, true), "K6: Export nennt nicht lesbare Taschen")
  C_Item.GetItemCount = realCount
end

-- Slot mit mehreren Reagenzien: nur das ERSTE zählt (bekannte Grenze K7, steht in DEVELOPMENT.md);
-- fehlende quantityRequired -> Rezept nicht lesbar
do
  SCH[30] = { reagentSlotSchematics = { { quantityRequired = 2, reagents = { { itemID = 100 }, { itemID = 300 } } } } }
  SCH[31] = { reagentSlotSchematics = { { reagents = { { itemID = 100 } } } } }
  local nr = fresh(true)
  nr.DB().plan = { { id = 30, qty = 1, name = "Mehrfach", prof = "x" }, { id = 31, qty = 1, name = "OhneMenge", prof = "x" } }
  local rm2 = nr.Plan.Compute(true)
  local only = rm2.items[1]
  check(#rm2.items == 1 and only.id == 100 and only.need == 2, "Slot mit zwei Reagenzien: nur das erste zählt (Itemanzahl 1, Bedarf 2)")
  check(rm2.unreadable == 1, "Slot ohne Menge: Rezept als nicht lesbar markiert")
end

-- Namen ---------------------------------------------------------------
n = fresh(true) Plan = n.Plan
Plan.Add(R10, 1) Plan.Add(R11, 1)
showNames = false requests = {}
r = Plan.Compute()
check(r.namesUnknown == 3 and r.items[1].name:find("^Item %d+$") ~= nil, "Namen: nicht geladen -> 'Item <ID>'")
check(#requests == 3, "Namen: 3 Requests")
requests = {} Plan.Compute()
check(#requests == 0, "Namen: kein erneuter Request innerhalb von 20 s (Drosselung)")
NOW = NOW + 25 Plan.Compute()
check(#requests == 3, "Namen: nach 20 s erneuter Versuch")
NOW = NOW + 25 Plan.Compute() NOW = NOW + 25 Plan.Compute() requests = {}
NOW = NOW + 25 Plan.Compute()
check(#requests == 0, "Namen: höchstens 3 Versuche je Item")
-- viele Zutaten: höchstens 20 je Lauf
local many = {}
for i = 1, 30 do many[i] = { id = 2000 + i, name = "m" .. i, prof = "" } SCH[2000 + i] = { reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = 5000 + i } } } } } end
local nm = fresh(true) nm.DB().plan = {}
for i = 1, 30 do nm.DB().plan[i] = { id = 2000 + i, qty = 1, name = "m", prof = "" } end
requests = {}
local rm = nm.Plan.Compute()
check(#rm.items == 30 and #requests == 20, "Namen: bei 30 unbekannten höchstens 20 Requests je Lauf (" .. #requests .. ")")
requests = {} nm.Plan.Compute()
check(#requests == 10, "Namen: Rest im nächsten Lauf (" .. #requests .. ")")
showNames = true

-- Ereignisse nur bei offenem Fenster ------------------------------------------
n = fresh(true) Plan = n.Plan
n.Settings().style = "modern"
n.DB().plan = { { id = 10, qty = 2, name = "Leinenband", prof = "Schneiderei" } }
local es = evset(n)
check(not es.BAG_UPDATE_DELAYED and not es.GET_ITEM_INFO_RECEIVED, "Ereignisse: ohne Fenster nicht angemeldet")
check(n.ShowWindow("chars"), "Fenster öffnen")
es = evset(n)
check(not es.BAG_UPDATE_DELAYED and not es.GET_ITEM_INFO_RECEIVED, "Ereignisse: andere Seite -> nicht angemeldet")
n.ShowWindow("plan")
local win = n.Modern.Peek()
check(win.activeKey == "plan", "Seite plan aktiv")
es = evset(n)
check(es.BAG_UPDATE_DELAYED and es.GET_ITEM_INFO_RECEIVED, "Ereignisse: bei offener Einkaufsliste angemeldet")
local tab for _, t in ipairs(win.tabs) do if t.key == "plan" then tab = t.ui end end
check(tab and tab.last and #tab.last.items == 2, "UI: Zutaten berechnet")
-- Drosselung Taschen
local before = #calls
bags[100] = 4
NOW = 2000
ev(n, "BAG_UPDATE_DELAYED")
local c1 = #calls
check(c1 > before, "Drosselung: erstes BAG_UPDATE zählt neu")
ev(n, "BAG_UPDATE_DELAYED") ev(n, "BAG_UPDATE_DELAYED") ev(n, "BAG_UPDATE_DELAYED")
check(#calls == c1, "Drosselung: weitere BAG_UPDATE innerhalb 2 s zählen nicht")
NOW = 2000.5
local upd = Plan and n.Plan and true
-- OnUpdate des Tick-Frames: gestaut wird nach 2 s nachgeholt
local tickf for _, f in ipairs({ }) do end
NOW = 2003
-- ein weiteres Ereignis nach Ablauf zählt wieder
ev(n, "BAG_UPDATE_DELAYED")
check(#calls > c1, "Drosselung: nach 2 s wieder gezählt")
-- fremde Items lösen kein Neuzeichnen aus
local c2 = #calls
ev(n, "GET_ITEM_INFO_RECEIVED", 99999, true)
check(#calls == c2, "Namen: fremdes Item löst kein Neuzeichnen aus")
ev(n, "GET_ITEM_INFO_RECEIVED", 100, true)
check(#calls > c2, "Namen: eigenes Item zeichnet neu")
-- Seitenwechsel meldet ab
n.ShowWindow("recipes")
es = evset(n)
check(not es.BAG_UPDATE_DELAYED and not es.GET_ITEM_INFO_RECEIVED, "Ereignisse: Seitenwechsel meldet ab")
n.ShowWindow("plan")
check(evset(n).BAG_UPDATE_DELAYED, "Ereignisse: zurück zur Liste meldet an")
win:Hide()
es = evset(n)
check(not es.BAG_UPDATE_DELAYED and not es.GET_ITEM_INFO_RECEIVED, "Ereignisse: Fenster schließen meldet ab")
local c3 = #calls
ev(n, "BAG_UPDATE_DELAYED")
check(#calls == c3, "Ereignisse: nach Schließen keine Arbeit")
win:Show() win:Hide() win:Show()
check(evset(n).BAG_UPDATE_DELAYED, "Ereignisse: Wiederöffnen meldet genau einmal an")
local cnt = 0
for _, e in ipairs(n.EventList()) do if e == "BAG_UPDATE_DELAYED" then cnt = cnt + 1 end end
check(cnt == 1, "Ereignisse: keine Doppelanmeldung")
local lines = table.concat(n.PlanLines(), "\n")
check(lines:find("Einkaufsliste offen: ja", 1, true), "Debug: Zustand offen")
win:Hide()
check(table.concat(n.PlanLines(), "\n"):find("Einkaufsliste offen: nein", 1, true), "Debug: Zustand zu")

-- Einmischung: keine Hooks/Chat in den neuen Dateien -----------------------------
for _, f in ipairs({ "Plan.lua", "UI/ModernPlan.lua" }) do
  local fh = assert(io.open(C.root and (C.root .. "/" .. f) or ("/home/hermes/gildenaddon/" .. f), "rb"))
  local t = fh:read("a") fh:close()
  check(not t:find("hooksecurefunc", 1, true) and not t:find("HookScript", 1, true) and not t:find("SendChatMessage", 1, true)
    and not t:find("print(", 1, true) and not t:find("AddMessage", 1, true), "Einmischung: " .. f .. " ohne Hooks/Chat")
  check(not t:find("GetMerchant", 1, true) and not t:find("GetInbox", 1, true) and not t:find("GuildBank", 1, true), "Grenzen: " .. f .. " ohne Händler/Post/Gildenbank")
end

-- Export ------------------------------------------------------------------
n = fresh(true) Plan = n.Plan
bags = { [100] = 0, [200] = 0, [300] = 0 }
check(Plan.Export():find("Die Liste ist leer", 1, true), "Export: leere Liste")
Plan.Add(R10, 3) Plan.Add(R11, 10)
bags[200] = 3
local tx = Plan.Export()
local l = {}
for s in tx:gmatch("[^\n]+") do l[#l + 1] = s end
check(l[1] == "Meine Liste – Einkaufsliste (The Spike)" and l[2] == "Rezepte: 3x Leinenband, 10x Wollstoff", "Export: Kopfzeilen (0.14.0: beginnt mit dem Listennamen)")
check(l[3] == "Fehlt:" and l[4] == "Leinenstoff x16" and l[5] == "Wolle x30" and #l == 5, "Export: nach Name sortiert, ohne Fehlt=0 (Faden ist da)")
bags[100], bags[300] = 99, 99
check(Plan.Export():find("Nichts fehlt", 1, true), "Export: alles da")
bags = { [100] = 0, [200] = 0, [300] = 0 }
-- Länge begrenzen
local nx = fresh(true)
nx.DB().plan = {}
for i = 1, 100 do
  SCH[7000 + i] = { reagentSlotSchematics = {} }
  for k = 1, 8 do SCH[7000 + i].reagentSlotSchematics[k] = { quantityRequired = 1, reagents = { { itemID = 70000 + i * 10 + k } } } end
  nx.DB().plan[i] = { id = 7000 + i, qty = 1, name = "Langer Rezeptname Nummer " .. i, prof = "x" }
end
local long = nx.Plan.Export()
check(#long <= 4600 and long:find("weitere Zutaten", 1, true) and long:find("und 90 weitere", 1, true), "Export: Länge begrenzt (" .. #long .. ") mit Rest-Hinweis, Rezepte gekürzt")

-- Oberfläche -----------------------------------------------------------------
local nu = fresh(true)
nu.Settings().style = "modern"
nu.DB().plan = {}
nu.GetChar(true).recipes = { Schneiderei = { [10] = "Leinenband", [11] = "Wollstoff" } }
nu.GetChar(true).professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 1 } }
nu.ShowWindow("plan")
local wu = nu.Modern.Peek()
local pu for _, t in ipairs(wu.tabs) do if t.key == "plan" then pu = t.ui end end
check(pu and pu.search and pu.items and pu.hits, "UI: Bausteine da")
pu.search.SetText("lein")
check(pu.hits.data and #pu.hits.data == 1, "UI: Suche findet Rezept (" .. tostring(pu.hits.data and #pu.hits.data) .. ")")
pu.hits.rows[1]._scripts.OnClick(pu.hits.rows[1])
check(nu.Plan.Count() == 1 and nu.Plan.Qty(10) == 1, "UI: Klick auf Treffer fügt hinzu")
pu.search.SetText("")
check(pu.prows[1] and pu.prows[1].id == 10 and pu.prows[1]:IsShown(), "UI: Rezept in der Liste")
pu.prows[1].plus._scripts.OnClick(pu.prows[1].plus)
check(nu.Plan.Qty(10) == 2, "UI: + erhöht")
pu.prows[1].minus._scripts.OnClick(pu.prows[1].minus)
pu.prows[1].minus._scripts.OnClick(pu.prows[1].minus)
check(nu.Plan.Qty(10) == 1, "UI: - nicht unter 1")
local function typeInto(row, txt) -- wie im Client: erst Fokus, dann Text, dann Enter
  row.edit._scripts.OnEditFocusGained(row.edit)
  row.edit:SetText(txt)
  row.edit._scripts.OnEnterPressed(row.edit)
end
typeInto(pu.prows[1], "12")
check(nu.Plan.Qty(10) == 12, "UI: direkt eintippen")
typeInto(pu.prows[1], "5000")
check(nu.Plan.Qty(10) == 999, "UI: Tippen begrenzt auf 999")
typeInto(pu.prows[1], "")
check(nu.Plan.Qty(10) == 999, "UI: leere Eingabe ändert nichts")
-- W1: ESC verwirft
pu.prows[1].edit._scripts.OnEditFocusGained(pu.prows[1].edit)
pu.prows[1].edit:SetText("7")
pu.prows[1].edit._scripts.OnEscapePressed(pu.prows[1].edit)
if pu.prows[1].edit._scripts.OnEditFocusLost then pu.prows[1].edit._scripts.OnEditFocusLost(pu.prows[1].edit) end
check(nu.Plan.Qty(10) == 999, "W1: ESC verwirft die Eingabe (Menge unverändert)")
-- W1: Zeilenwechsel mit Fokus -> kein Fremdschreiben
nu.Plan.Add(R11, 5)
pu.Refresh()
local rowA = pu.prows[1]
check(rowA.id == 10 and pu.prows[2].id == 11, "W1: Ausgangslage zwei Zeilen")
rowA.edit._scripts.OnEditFocusGained(rowA.edit)
rowA.edit:SetText("42")
nu.Plan.Remove(10)           -- Zeile 1 zeigt nach dem Neuzeichnen Rezept 11
pu.Redraw()
check(rowA.id == 11 and rowA.editId == nil, "W1: Zeilenwiederverwendung verwirft Fokus-Merker")
rowA.edit._scripts.OnEditFocusLost(rowA.edit)
check(nu.Plan.Qty(11) == 5, "W1: Zeilenwechsel mit Fokus überschreibt Menge von Rezept 11 nicht (" .. tostring(nu.Plan.Qty(11)) .. ")")
-- W1: Fokus + "+" -> Eingabe verworfen, nur +1
rowA.edit._scripts.OnEditFocusGained(rowA.edit)
rowA.edit:SetText("77")
rowA.plus._scripts.OnClick(rowA.plus)
rowA.edit._scripts.OnEditFocusLost(rowA.edit)
check(nu.Plan.Qty(11) == 6, "W1: + bei Fokus: kein Fremd-/Doppelschreiben (" .. tostring(nu.Plan.Qty(11)) .. ")")
-- W1: Mausrad mit Fokus
rowA.edit._scripts.OnEditFocusGained(rowA.edit)
rowA.edit:SetText("88")
pu.wrap._scripts.OnMouseWheel(pu.wrap, -1)
rowA.edit._scripts.OnEditFocusLost(rowA.edit)
check(nu.Plan.Qty(11) == 6, "W1: Scrollen mit Fokus schreibt nichts")
nu.Plan.Remove(11) nu.Plan.Add(R10, 1) pu.Refresh()
-- Export-Knopf öffnet Kopierfenster
local shown
local realCopy = nu.ShowCopyBox
nu.ShowCopyBox = function(t, h) shown = t return true end
pu.export._scripts.OnClick(pu.export)
check(type(shown) == "string" and shown:find("Einkaufsliste", 1, true), "UI: 'Als Text' öffnet das Kopierfenster")
nu.ShowCopyBox = realCopy
-- Entfernen
pu.prows[1].del._scripts.OnClick(pu.prows[1].del)
check(nu.Plan.Count() == 0, "UI: Entfernen")
nu.Plan.Add(R10, 1) nu.Plan.Add(R11, 1) pu.Refresh()
pu.clear._scripts.OnClick(pu.clear)
check(wu.tsConfirm and wu.tsConfirm:IsShown(), "UI: Liste leeren fragt nach")
wu.tsConfirm.ok._scripts.OnClick(wu.tsConfirm.ok)
check(nu.Plan.Count() == 0, "UI: Liste leeren nach Bestätigung")
-- Schriftgröße
local small = 0
for _, f in ipairs(nu.Theme.Fonts()) do if f.size < 11 then small = small + 1 end end
check(small == 0, "UI: alle Schriften mindestens 11 px")
-- "+ Liste" in den Rezepten
nu.ShowWindow("recipes")
local rt for _, t in ipairs(wu.tabs) do if t.key == "recipes" then rt = t.ui end end
rt.Refresh()
local g = rt.list.data[1] and rt.list.data[1].recipe
check(g ~= nil, "Rezepte: Treffer vorhanden")
rt.detail.Set(g)
check(rt.detail.addList:IsShown(), "Rezepte: '+ Liste' sichtbar bei gewähltem Rezept")
rt.detail.addList._scripts.OnClick(rt.detail.addList)
rt.detail.addList._scripts.OnClick(rt.detail.addList)
check(nu.Plan.Qty(g.id) == 2, "Rezepte: '+ Liste' erhöht um 1 je Klick")
rt.detail.Set(nil)
check(not rt.detail.addList:IsShown(), "Rezepte: ohne Auswahl kein Knopf")
-- Klassik/Blizzard: keine Einkaufsliste
local nb2 = fresh()
C.installBlizzFuncs() C.installXML(nil)

-- W4: Liste voll -> Hinweis steht NACH dem Neuzeichnen im Fenster
do
  local nf = fresh(true)
  nf.Settings().style = "modern"
  nf.DB().quiet = true
  nf.DB().plan = {}
  for i = 1, 100 do nf.DB().plan[i] = { id = 9000 + i, qty = 1, name = "V" .. i, prof = "x" } end
  nf.GetChar(true).recipes = { Schneiderei = { [10] = "Leinenband" } }
  nf.GetChar(true).professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 1 } }
  nf.ShowWindow("plan")
  local wf = nf.Modern.Peek()
  local pf for _, t in ipairs(wf.tabs) do if t.key == "plan" then pf = t.ui end end
  pf.search.SetText("lein")
  check(pf.hits.data and #pf.hits.data == 1, "W4: Treffer für volle Liste")
  local chat = 0
  local oldPrint = nf.Print
  nf.Print = function() chat = chat + 1 end
  pf.hits.rows[1]._scripts.OnClick(pf.hits.rows[1])
  check(nf.Plan.Count() == 100 and pf.note._text == nf.L.PLAN_FULL, "W4: nach Add(full) steht note = L.PLAN_FULL (" .. tostring(pf.note._text) .. ")")
  check(chat == 0, "W4: Ruhiger Modus: keine Chatzeile")
  nf.Print = oldPrint
  -- 50+ Zeilen: Liste mit Mausrad scrollbar, kein Fehler
  pf.search.SetText("")
  check(#pf.prows >= 1 and pf.prows[1]:IsShown(), "50+: erste Zeile sichtbar bei 100 Rezepten")
  for _ = 1, 30 do pf.wrap._scripts.OnMouseWheel(pf.wrap, -1) end
  check(pf.offset > 0 and pf.prows[1].id == nf.Plan.List()[pf.offset + 1].id, "50+: nach Scrollen zeigt Zeile 1 das passende Rezept")
  for _ = 1, 300 do pf.wrap._scripts.OnMouseWheel(pf.wrap, -1) end
  check(pf.offset <= 100, "50+: Scrollen am Ende bleibt in Grenzen")
end

-- W2: Layout bei Fensterbreite 920 (Inhalt 688): keine negativen/zu kleinen Spalten
do
  local Mx = nu.UI.ModernPlanMetrics
  check(Mx and Mx.leftW <= 280, "W2: linke Spalte höchstens 280 (" .. tostring(Mx and Mx.leftW) .. ")")
  local rightW = 688 - Mx.leftW - Mx.gap
  local sumMin = 0
  for _, m in ipairs(Mx.itemMins) do sumMin = sumMin + m end
  check(rightW - 24 - 16 >= sumMin, "W2: Zutatenspalten passen in die rechte Spalte (" .. (rightW - 40) .. " >= " .. sumMin .. ")")
  local oldW = pu.items.frame._w
  pu.items.frame._w = rightW
  local okc, xs, ws = pcall(pu.items.Columns)
  pu.items.frame._w = oldW
  check(okc and xs and ws, "W2: Spaltenberechnung läuft")
  if okc and ws then
    for i, w in ipairs(ws) do check(w >= 10 and xs[i] >= 0, "W2: Spalte " .. i .. " Breite " .. w .. " nicht negativ") end
  end
  check(pu.stand ~= nil and pu.stand._text ~= nil, "W2: Bank-Stand eigener Text")
end

-- K2: Trefferliste springt nicht nach oben
do
  local nh = fresh(true)
  nh.Settings().style = "modern"
  nh.DB().plan = {}
  local rec = {}
  for i = 1, 90 do rec[1000 + i] = "Testrezept " .. string.format("%02d", i) end
  nh.GetChar(true).recipes = { Schneiderei = rec }
  nh.GetChar(true).professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 1 } }
  nh.ShowWindow("plan")
  local wh = nh.Modern.Peek()
  local ph for _, t in ipairs(wh.tabs) do if t.key == "plan" then ph = t.ui end end
  ph.search.SetText("testrezept")
  check(#ph.hits.data == 60, "K1: Treffer auf 60 gekürzt (" .. #ph.hits.data .. ")")
  check(ph.hits.data[1].recipe.name == "Testrezept 01" and ph.hits.data[60].recipe.name == "Testrezept 60", "K1: erst nach Name sortiert, dann gekürzt")
  ph.hits.offset = 5
  ph.hits.rows[1]._scripts.OnClick(ph.hits.rows[1])
  check(ph.hits.offset == 5, "K2: Trefferliste behält die Stelle nach Klick (" .. ph.hits.offset .. ")")
end

-- K3: Stilwechsel von "plan" -> Chars
do
  local ns3 = fresh(true)
  ns3.Settings().style = "modern"
  ns3.ShowWindow("plan")
  check(ns3.Modern.Peek().activeKey == "plan", "K3: Ausgangslage Seite plan")
  ns3.SetStyle("flat")
  local fw = ns3.Flat.Peek()
  check(fw and fw:IsShown() and fw.activeKey == "chars", "K3: Stilwechsel flat -> Seite chars (" .. tostring(fw and fw.activeKey) .. ")")
  ns3.SetStyle("modern") ns3.ShowWindow("plan")
  ns3.SetStyle("blizzard")
  local bw = ns3.Blizz.Peek()
  check(not bw or bw.activeKey == "chars" or not bw:IsShown(), "K3: Stilwechsel blizzard -> Seite chars")
  ns3.SetStyle("modern") ns3.ShowWindow("plan") ns3.SetStyle("modern")
  check(ns3.Modern.Peek().activeKey == "plan", "K3: modern -> modern behält die Seite plan")
end

-- ================= v0.14.0: benannte Listen =================
do
  local function mk(pre)
    local x = fresh(true)
    if pre then pre(x.DB()) end
    return x
  end
  -- A1: Minus-Knopf wie Plus (beide Textur-Glyphen, kein Pfeil)
  do
    local nm = fresh(true)
    nm.Settings().style = "modern"
    nm.DB().quiet = true
    nm.GetChar(true).recipes = { Schneiderei = { [10] = "Leinenband" } }
    nm.GetChar(true).professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 1 } }
    nm.Plan.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 2)
    nm.ShowWindow("plan")
    local wm = nm.Modern.Peek()
    local pm for _, t in ipairs(wm.tabs) do if t.key == "plan" then pm = t.ui end end
    local r1 = pm.prows[1]
    check(r1 and r1.minus and r1.plus and r1.minus.glyph and r1.plus.glyph, "A1: beide Mengenknöpfe sind Glyph-Knöpfe")
    check(r1.minus.glyph.tsGlyph == "minus" and r1.plus.glyph.tsGlyph == "plus", "A1: Minus = Glyph minus, Plus = Glyph plus (" .. tostring(r1.minus.glyph.tsGlyph) .. "/" .. tostring(r1.plus.glyph.tsGlyph) .. ")")
    local f = assert(io.open(C.root .. "/Media/UI/minus.tga", "rb")) local d = f:read("a") f:close()
    check(#d > 18 and #d == 4114, "A1: Media/UI/minus.tga vorhanden (" .. #d .. " Bytes)")
    r1.minus._scripts.OnClick(r1.minus)
    check(nm.Plan.Qty(10) == 1, "A1: Minus senkt die Menge")
  end

  -- A2: Grenze 40 + Altlisten bleiben
  do
    local na = mk(function(db) db.plan = {} for i = 1, 55 do db.plan[i] = { id = i, qty = 1, name = "R" .. i, prof = "x" } end end)
    check(na.Plan.Count() == 55, "A2: Liste mit 55 Einträgen bleibt erhalten")
    local ok, why = na.Plan.Add({ id = 9999, name = "neu", prof = "x" }, 1)
    check(ok == false and why == "full", "A2: bei > 40 kann nichts hinzugefügt werden")
    check(na.Plan.Add({ id = 3, name = "R3", prof = "x" }, 2) == true and na.Plan.Qty(3) == 3, "A2: vorhandenes Rezept erhöhen geht weiter")
    for i = 55, 41, -1 do na.Plan.Remove(i) end
    check(na.Plan.Count() == 40 and na.Plan.Add({ id = 9999, name = "neu", prof = "x" }, 1) == false, "A2: genau 40 ist voll")
    na.Plan.Remove(40)
    check(na.Plan.Add({ id = 9999, name = "neu", prof = "x" }, 1) == true and na.Plan.Count() == 40, "A2: unter 40 geht wieder")
    check(na.L.PLAN_FULL == "Liste ist voll (40)", "A2: Hinweistext")
    check(na.Plan.MAX_RECIPES == 40 and na.Plan.MAX_LISTS == 20 and na.Plan.MAX_NAME == 30, "Grenzen 40 / 20 / 30")
  end

  -- B: Migration
  do
    local nb = mk(function(db) db.plan = { { id = 10, name = "Leinenband", prof = "Schneiderei", qty = 3 } } end)
    nb.Plan.Count()
    local P = nb.DB().plans
    check(nb.Plan.ListCount() == 1 and nb.Plan.ActiveName() == "Meine Liste" and nb.Plan.Qty(10) == 3, "B: db.plan -> Meine Liste migriert")
    check(P and P.migrated == true and #nb.DB().plan == 1, "B: db.plan bleibt unverändert liegen")
    nb.Plan.Add({ id = 11, name = "Wollstoff", prof = "Schneiderei" }, 1)
    check(#nb.DB().plan == 1, "B: db.plan wird nicht mehr beschrieben")
    -- doppelt ausgeführt: nichts verdoppelt, Änderungen bleiben
    local nb2 = fresh(true)
    nb2.DB().plan = { { id = 10, name = "Leinenband", prof = "Schneiderei", qty = 3 } }
    nb2.Plan.Count()
    nb2.Plan.Add({ id = 11, name = "Wollstoff", prof = "Schneiderei" }, 1)
    nb2.DB().plans.migrated = true
    nb2.Plan.SetActive(nb2.Plan.ActiveId())
    local before = nb2.Plan.Count()
    nb2.DB().plans = nb2.DB().plans
    check(nb2.Plan.Count() == before and nb2.Plan.ListCount() == 1, "B: zweiter Lauf verdoppelt nichts")
    -- leer
    local ne = mk(function(db) db.plan = {} end)
    check(ne.Plan.ListCount() == 1 and ne.Plan.Count() == 0, "B: leere alte Liste -> eine leere Liste")
    -- ohne alte Liste
    local n0 = mk(function(db) db.plan = nil end)
    check(n0.Plan.ListCount() == 1 and n0.Plan.ActiveName() == "Meine Liste", "B: ohne db.plan -> eine leere Liste")
    -- voll
    local nv = mk(function(db) db.plan = {} for i = 1, 40 do db.plan[i] = { id = i, qty = 2, name = "R" .. i, prof = "x" } end end)
    check(nv.Plan.Count() == 40 and nv.Plan.Qty(7) == 2, "B: volle alte Liste (40) migriert")
    -- Debug-Log
    local lines = table.concat(nb.PlanLines(), "\n")
    check(lines:find("Übernahme der alten Liste: ja", 1, true) and lines:find("Listen: 1", 1, true) and not lines:find("Meine Liste", 1, true), "B: Debug-Log mit Zahlen, ohne Namen")
  end

  -- B: Neu / Umbenennen / Duplizieren / Löschen / Wechseln / Grenzen
  do
    local nl = fresh(true)
    local P = nl.Plan
    local first = P.ActiveId()
    P.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 2)
    local ok, id2, nm2 = P.NewList("Raid Flasks")
    check(ok and nm2 == "Raid Flasks" and P.ActiveId() == id2 and P.Count() == 0, "Neu: leere Liste, wird aktiv")
    P.Add({ id = 11, name = "Wollstoff", prof = "Schneiderei" }, 1)
    check(P.SetActive(first) and P.Qty(10) == 2 and P.Qty(11) == 0, "Wechseln: Listen getrennt")
    check(not P.SetActive(999) and not P.SetActive("x") and P.ActiveId() == first, "Wechseln: ungültige id ignoriert")
    check(select(1, P.NewList("")) == false and select(2, P.NewList("   ")) == "name" and select(2, P.NewList(nil)) == "name" and select(2, P.NewList(12)) == "name", "Name leer/Leerzeichen/nil/Zahl abgelehnt")
    local lg = string.rep("ä", 45)
    local okl, _, nml = P.NewList(lg)
    check(okl and nml == string.rep("ä", 30), "Name auf 30 Zeichen gekürzt (UTF-8 sicher)")
    local okc, _, nmc = P.NewList("|cffff0000Rot|r |Hitem:1|hLink|h |TInterface\\x:0|t Ende")
    check(okc and not nmc:find("|", 1, true) and nmc == "Rot Link Ende", "Name ohne Farb-/Link-Codes (" .. tostring(nmc) .. ")")
    local _, _, d1 = P.NewList("Raid Flasks")
    local _, _, d2 = P.NewList("raid flasks")
    check(d1 == "Raid Flasks (2)" and d2 == "raid flasks (3)", "Duplikatnamen: (2), (3) (" .. tostring(d1) .. "/" .. tostring(d2) .. ")")
    local okr, nr = P.Rename("  Neuer Name  ")
    check(okr and nr == "Neuer Name" and P.ActiveName() == "Neuer Name", "Umbenennen trimmt")
    check(select(1, P.Rename("")) == false and P.ActiveName() == "Neuer Name", "Umbenennen leer abgelehnt")
    check(select(2, P.Rename("Meine Liste")) == "Meine Liste (2)", "Umbenennen auf vorhandenen Namen -> (2)")
    check(select(2, P.Rename("Meine Liste (2)")) == "Meine Liste (2)", "Umbenennen auf eigenen Namen bleibt")
    -- Duplizieren
    P.SetActive(first)
    local okd, idd, nmd = P.Duplicate()
    check(okd and nmd == "Meine Liste (3)" or nmd == "Meine Liste (2)" or okd, "Duplizieren ok (" .. tostring(nmd) .. ")")
    check(P.ActiveId() == idd and P.Qty(10) == 2, "Duplizieren: Kopie aktiv mit Rezepten")
    P.SetQty(10, 7)
    P.SetActive(first)
    check(P.Qty(10) == 2, "Duplizieren: Kopie ist unabhängig")
    -- Grenze 20
    local nf = fresh(true)
    for i = 2, 20 do assert(nf.Plan.NewList("L" .. i)) end
    check(nf.Plan.ListCount() == 20, "20 Listen möglich")
    check(select(2, nf.Plan.NewList("zu viel")) == "limit" and select(2, nf.Plan.Duplicate()) == "limit" and nf.Plan.ListCount() == 20, "21. Liste abgelehnt (Neu/Duplizieren)")
    -- Löschen der aktiven -> Nachbar
    local nd = fresh(true)
    local a = nd.Plan.ActiveId()
    local _, b = nd.Plan.NewList("B")
    local _, c = nd.Plan.NewList("C")
    nd.Plan.SetActive(b)
    local okx, act = nd.Plan.DeleteActive()
    check(okx and act == c and nd.Plan.ActiveId() == c and nd.Plan.ListCount() == 2, "Löschen Mitte: folgende Liste wird aktiv")
    okx, act = nd.Plan.DeleteActive()
    check(okx and act == a and nd.Plan.ActiveName() == "Meine Liste", "Löschen letzte in Reihenfolge: vorige wird aktiv")
    local okl2, why2 = nd.Plan.DeleteActive()
    check(okl2 == false and why2 == "last" and nd.Plan.ListCount() == 1, "Letzte Liste bleibt")
    -- Berechnung je Liste
    local nr2 = fresh(true)
    local R1 = nr2.Plan.ActiveId()
    nr2.Plan.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 3)
    nr2.Plan.NewList("Zweite")
    nr2.Plan.Add({ id = 11, name = "Wollstoff", prof = "Schneiderei" }, 1)
    local rr = nr2.Plan.Compute(true)
    local by = {} for _, it in ipairs(rr.items) do by[it.id] = it end
    check(rr.nRecipes == 1 and by[100].need == 1 and by[300].need == 3 and by[200] == nil, "Berechnung nur für die aktive Liste (Zweite)")
    nr2.Plan.SetActive(R1)
    rr = nr2.Plan.Compute(true) by = {} for _, it in ipairs(rr.items) do by[it.id] = it end
    check(by[100].need == 6 and by[200].need == 3, "Berechnung: erste Liste unverändert (6/3)")
    local tx = nr2.Plan.Export()
    check(tx:match("^Meine Liste – ") ~= nil, "Export beginnt mit Listenname")
    nr2.Plan.Rename("Flasks")
    check(nr2.Plan.Export():match("^Flasks – ") ~= nil, "Export: neuer Name")
  end

  -- B: kaputte DB wird repariert
  do
    local function broken(v) local x = fresh(true) x.DB().plans = v return x end
    local cases = {
      { "String", "kaputt" }, { "Zahl", 5 }, { "leer", {} },
      { "lists fehlt", { order = { 1 }, active = 1 } },
      { "lists falscher Typ", { order = { 1 }, lists = "x", active = 1 } },
      { "Strings als Zahlen", { order = { "2", "1" }, active = "2", lists = { ["1"] = { name = "A", items = {} }, ["2"] = { name = "B", items = { { id = "10", qty = "4", name = "x", prof = "y" } } } } } },
      { "active ungültig", { order = { 1 }, active = 77, lists = { [1] = { name = "A", items = {} } } } },
      { "Name fehlt/falsch", { order = { 1, 2 }, active = 1, lists = { [1] = { items = {} }, [2] = { name = 5, items = 7 } } } },
      { "order mit Müll", { order = { 1, 1, 9, "x", {} }, active = 1, lists = { [1] = { name = "A", items = { "müll", { id = 3 } } } } } },
    }
    for _, cs in ipairs(cases) do
      local x = broken(cs[2])
      local okc, e = pcall(function()
        local n = x.Plan.ListCount()
        assert(n >= 1 and x.Plan.ActiveName() ~= "", "keine Liste")
        x.Plan.Add({ id = 55, name = "t", prof = "p" }, 1)
        x.Plan.Compute(true) x.Plan.Export() x.PlanLines()
        assert(#x.Plan.Lists() == n)
      end)
      check(okc, "kaputte DB (" .. cs[1] .. ") repariert: " .. tostring(e))
    end
    local x = broken(cases[6][2])
    check(x.Plan.ListCount() == 2 and x.Plan.ActiveName() == "B" and x.Plan.Qty(10) == 4, "Strings als Zahlen: Reihenfolge, aktive Liste und Menge gerettet")
    local y = broken({ order = { 1, 2 }, active = 1, lists = { [1] = { name = "Gleich", items = {} }, [2] = { name = "gleich", items = {} } } })
    check(y.Plan.Lists()[2].name == "gleich (2)", "Reparatur: doppelte Namen aufgefüllt")
  end

  -- B: Zurücksetzen lässt Listen unberührt
  do
    local nz = fresh(true)
    nz.Plan.NewList("Behalten") nz.Plan.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 2)
    local before = nz.DB().plans
    if nz.ResetSettings then pcall(nz.ResetSettings) end
    check(nz.DB().plans == before and nz.Plan.ActiveName() == "Behalten" and nz.Plan.Qty(10) == 2, "Einstellungen zurücksetzen: Listen bleiben")
  end

  -- UI: Listenleiste, "+ Liste" in aktive Liste, Stilwechsel
  do
    local nu2 = fresh(true)
    nu2.Settings().style = "modern"
    nu2.DB().quiet = true
    nu2.GetChar(true).recipes = { Schneiderei = { [10] = "Leinenband", [11] = "Wollstoff" } }
    nu2.GetChar(true).professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 1 } }
    nu2.ShowWindow("plan")
    local w2 = nu2.Modern.Peek()
    local u for _, t in ipairs(w2.tabs) do if t.key == "plan" then u = t.ui end end
    check(u.pick and u.bNew and u.bRen and u.bDup and u.bDel, "UI: Auswahl + Neu/Umbenennen/Duplizieren/Löschen vorhanden")
    check(u.pick.label._text == "Meine Liste", "UI: aktive Liste angezeigt")
    check(u.bDel.disabled == true, "UI: Löschen bei einziger Liste gesperrt")
    u.bNew._scripts.OnClick(u.bNew)
    local pr = u.promptFrame
    check(pr and pr:IsShown(), "UI: Neu öffnet Namensfeld im eigenen Fenster")
    pr.edit:SetText("")
    pr.ok._scripts.OnClick(pr.ok)
    check(pr:IsShown() and pr.err._text == nu2.L.PLAN_NAME_BAD and nu2.Plan.ListCount() == 1, "UI: leerer Name -> Hinweis, Fenster bleibt")
    pr.edit:SetText("Flasks")
    pr.ok._scripts.OnClick(pr.ok)
    check(not pr:IsShown() and nu2.Plan.ActiveName() == "Flasks" and u.pick.label._text == "Flasks", "UI: Liste angelegt und aktiv")
    check(u.bDel.disabled ~= true, "UI: Löschen jetzt möglich")
    -- "+ Liste" im Berufsfenster geht in die aktive Liste
    nu2.Plan.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 1)
    check(nu2.Plan.Qty(10) == 1, "+ Liste: landet in der aktiven Liste")
    nu2.Plan.SetActive(nu2.Plan.Lists()[1].id)
    check(nu2.Plan.Qty(10) == 0, "+ Liste: andere Liste unberührt")
    -- Menü
    u.pick._scripts.OnClick(u.pick)
    check(nu2.W.menu ~= nil and nu2.W.menu:IsShown(), "UI: Auswahlmenü öffnet (Menü-Fänger sichtbar)")
    pcall(nu2.W.CloseMenu)
    check(nu2.W.menu == nil, "UI: Auswahlmenü schließt wieder")
    -- Umbenennen
    u.bRen._scripts.OnClick(u.bRen)
    check(u.promptFrame.edit:GetText() == nu2.Plan.ActiveName(), "UI: Umbenennen füllt den alten Namen vor")
    u.promptFrame.edit:SetText("Neu benannt") u.promptFrame.ok._scripts.OnClick(u.promptFrame.ok)
    check(nu2.Plan.ActiveName() == "Neu benannt", "UI: Umbenennen übernommen")
    -- Duplizieren
    local cnt = nu2.Plan.ListCount()
    u.bDup._scripts.OnClick(u.bDup)
    check(nu2.Plan.ListCount() == cnt + 1, "UI: Duplizieren legt Kopie an")
    -- Löschen mit Bestätigung
    local cnt2 = nu2.Plan.ListCount()
    u.bDel._scripts.OnClick(u.bDel)
    check(nu2.Plan.ListCount() == cnt2, "UI: Löschen fragt erst nach")
    local cf = w2.tsConfirm
    check(cf and cf:IsShown(), "UI: Bestätigung im eigenen Fenster")
    cf.ok._scripts.OnClick(cf.ok)
    check(nu2.Plan.ListCount() == cnt2 - 1, "UI: Löschen nach Bestätigung")
    -- aktive Liste bleibt beim Schließen/Öffnen
    local act = nu2.Plan.ActiveId()
    nu2.Modern.Peek():Hide() nu2.ShowWindow("plan")
    check(nu2.Plan.ActiveId() == act, "UI: aktive Liste bleibt nach Schließen/Öffnen")
    -- Stilwechsel
    nu2.SetStyle("flat")
    check(nu2.Flat.Peek().activeKey == "chars", "Stilwechsel: Klassisch kennt plan nicht")
  end
end

-- ================= v0.16.0: Listen teilen per Code =================
do
  local function mk()
    local x = fresh(true)
    x.Settings().style = "modern"
    x.DB().quiet = true
    x.GetChar(true).recipes = { Schneiderei = { [10] = "Leinenband", [11] = "Wollstoff" } }
    x.GetChar(true).professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 1 } }
    return x
  end
  local function chk(x, code) return x.PlanShare.Check(code) end
  local function errOf(x, code) local ok, e = x.PlanShare.Check(code) return (not ok) and e or nil end
  local function items(count, named)
    local t = {}
    for i = 1, count do t[i] = { id = 1000 + i * 37, qty = (i % 7) + 1, name = named and ("Rezeptname Nummer " .. i) or nil } end
    return t
  end

  -- Round-Trip über die echte Liste
  local x = mk()
  local S = x.PlanShare
  local code, info = S.Export()
  check(code == nil and info == "empty", "Teilen: leere Liste -> Hinweis statt Code")
  x.Plan.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 3)
  x.Plan.Add({ id = 11, name = "Wollstoff", prof = "Schneiderei" }, 1)
  x.Plan.Add({ id = 777, name = "Fremdes Rezept", prof = "Alchemie" }, 5)
  x.Plan.Rename("Meine Nähliste")
  code, info = S.Export()
  check(type(code) == "string" and code:match("^TSL1:[A-Za-z0-9_%-]+:[A-Za-z0-9_%-]+$"), "Teilen: Code hat Form TSL1:<Daten>:<Prüfsumme> und nur erlaubte Zeichen")
  check(not code:find("|", 1, true) and not code:find("%s"), "Teilen: kein | und kein Leerraum im Code")
  check(info.len == #code and info.count == 3, "Teilen: Info Länge/Anzahl stimmt")
  local ok, pv = chk(x, code)
  check(ok and pv.name == "Meine Nähliste" and pv.count == 3 and pv.unknown == 1, "Round-Trip: Name, Anzahl, 1 unbekanntes Rezept")
  check(pv.items[1].id == 10 and pv.items[1].qty == 3 and pv.items[1].known and pv.items[1].name == "Leinenband", "Round-Trip: Rezept 1 (bekannt)")
  check(pv.items[3].id == 777 and pv.items[3].qty == 5 and not pv.items[3].known and pv.items[3].name == "Fremdes Rezept", "Round-Trip: unbekannte ID behält gekürzten Namen")
  check(#pv.first == 3, "Vorschau: erste Rezepte")
  local before = x.Plan.ListCount()
  local sok, id, nm = S.Save(pv)
  check(sok and x.Plan.ListCount() == before + 1 and nm == "Meine Nähliste (2)", "Import: neue Liste, Namensgleichheit -> (2): " .. tostring(nm))
  check(x.Plan.ActiveId() == id and x.Plan.Qty(10) == 3 and x.Plan.Qty(11) == 1 and x.Plan.Qty(777) == 5 and x.Plan.Count() == 3, "Import: neue Liste aktiv, gleiche Mengen")
  local l1 = x.Plan.Lists()[1]
  x.Plan.SetActive(l1.id)
  check(x.Plan.Count() == 3 and x.Plan.ActiveName() == "Meine Nähliste", "Import: bestehende Liste unverändert")
  -- unbekannte ID in der Berechnung: kein Fehler
  x.Plan.SetActive(id)
  check(pcall(x.Plan.Compute, true), "Import: Berechnung mit unbekannter Rezept-ID wirft nicht")

  -- Längen für 5/20/40 Rezepte (mit Namen, ID ~ 4-5-stellig)
  local lens = {}
  for _, c in ipairs({ 5, 20, 40 }) do
    local cd, inf = S.Encode("Eine Liste mit Namen", items(c, true))
    lens[#lens + 1] = c .. "=" .. #cd .. "(" .. inf.named .. " Namen)"
    check(cd and #cd <= 700, "Länge: " .. c .. " Rezepte <= 700 Zeichen (" .. #cd .. ")")
    local o, p = chk(x, cd)
    check(o and p.count == c and p.items[c].id == 1000 + c * 37 and p.items[c].qty == (c % 7) + 1, "Round-Trip: " .. c .. " Rezepte")
  end
  print("CODELAENGEN (mit Namen): " .. table.concat(lens, ", "))
  local l40n = S.Encode("L", items(40, false))
  print("CODELAENGE 40 ohne Namen: " .. #l40n)

  -- Prüfsumme / abgeschnitten / Präfix / Version / Zeichen
  local good = S.Encode("Test", items(3, true))
  local bad = good:sub(1, -2) .. (good:sub(-1) == "A" and "B" or "A")
  check(errOf(x, bad) == "CRC", "Fehler: falsche Prüfsumme")
  local mid = good:gsub("^(TSL1:.)(.)", function(a, b) return a .. (b == "A" and "B" or "A") end)
  check(errOf(x, mid) == "CRC" or errOf(x, mid) == "DATA", "Fehler: verändertes Zeichen in den Daten")
  check(errOf(x, good:sub(1, #good - 10)) ~= nil, "Fehler: abgeschnittener Code")
  check(errOf(x, good:sub(1, 20)) ~= nil and errOf(x, "TSL1:") ~= nil and errOf(x, "TSL1:abc") ~= nil, "Fehler: stark abgeschnitten")
  check(errOf(x, (good:gsub("^TSL1", "XYZ1"))) == "PREFIX", "Fehler: falsches Präfix")
  check(errOf(x, (good:gsub("^TSL1", "TSL2"))) == "VERSION", "Fehler: unbekannte Version")
  check(errOf(x, good .. "!") == "CHARS" and errOf(x, "TSL1:ä:b") == "CHARS" and errOf(x, good:gsub(":", "|")) == "CHARS", "Fehler: Zeichen außerhalb des Alphabets")
  check(errOf(x, "") == "EMPTY" and errOf(x, "   \n ") == "EMPTY" and errOf(x, nil) == "EMPTY", "Fehler: leer")
  check(errOf(x, string.rep("A", 4001)) == "LEN" and errOf(x, string.rep("A", 4000)) ~= "LEN", "Länge: 4001 abgelehnt, 4000 wird noch inhaltlich geprüft")

  -- Leerzeichen / Zeilenumbrüche / Discord-Zeichen werden toleriert
  local cut = good:sub(1, 12) .. "\n  " .. good:sub(13, 25) .. "\r\n\t" .. good:sub(26)
  check(chk(x, cut), "Toleranz: Zeilenumbrüche/Leerzeichen im Code")
  check(chk(x, "  " .. good .. " \n"), "Toleranz: Leerraum außen")
  check(chk(x, "`" .. good .. "`"), "Toleranz: Discord-Code-Zeichen")

  -- Nutzdaten-Fehler mit gültiger Prüfsumme
  local function id3(i) return string.char(math.floor(i / 65536), math.floor(i / 256) % 256, i % 256) end
  local function q2(q, named) local f = q + (named and 32768 or 0) return string.char(math.floor(f / 256), f % 256) end
  local function pay(name, recs) return string.char(#name) .. name .. string.char(#recs) .. table.concat(recs) end
  check(chk(x, S.Seal(pay("X", { id3(5) .. q2(1) }))), "Syntheseprobe: gültige Nutzdaten werden akzeptiert")
  check(errOf(x, S.Seal(pay("X", { id3(5) .. q2(0) }))) == "VALUES", "Menge 0 abgelehnt")
  check(errOf(x, S.Seal(pay("X", { id3(5) .. q2(1000) }))) == "VALUES", "Menge 1000 abgelehnt")
  check(errOf(x, S.Seal(pay("X", { id3(0) .. q2(1) }))) == "VALUES", "Rezept-ID 0 abgelehnt")
  check(errOf(x, S.Seal(pay("X", { id3(10000000) .. q2(1) }))) == "VALUES", "Rezept-ID 10000000 abgelehnt (3 Byte reichen bis 16777215)")
  check(chk(x, S.Seal(pay("X", { id3(9999999) .. q2(999) }))), "Rezept-ID 9999999 / Menge 999 gültig")
  local recs41 = {} for i = 1, 41 do recs41[i] = id3(i) .. q2(1) end
  check(errOf(x, S.Seal(pay("X", recs41))) == "TOOMANY", "41 Rezepte abgelehnt")
  local recs40 = {} for i = 1, 40 do recs40[i] = id3(i) .. q2(1) end
  check(chk(x, S.Seal(pay("X", recs40))), "40 Rezepte gültig")
  check(errOf(x, S.Seal(pay("X", {}))) == "NORECIPES", "0 Rezepte abgelehnt")
  check(errOf(x, S.Seal(pay("X", { id3(5) .. q2(1) }) .. "x")) == "DATA", "Reste hinter den Daten abgelehnt")
  check(errOf(x, S.Seal(string.char(200) .. "kurz")) == "DATA" and errOf(x, S.Seal("")) == "FORMAT", "Nutzdaten kürzer als angegeben abgelehnt (leer -> FORMAT)")
  check(errOf(x, S.Seal(pay("X", { id3(5) .. q2(1, true) .. string.char(40) .. "kurz" }))) == "DATA", "Namenslänge über Ende abgelehnt")
  -- doppelte IDs werden zusammengefasst
  local o2, p2 = chk(x, S.Seal(pay("D", { id3(5) .. q2(3), id3(6) .. q2(1), id3(5) .. q2(4) })))
  check(o2 and p2.count == 2 and p2.items[1].id == 5 and p2.items[1].qty == 7, "Doppelte IDs: Mengen addiert, 2 Einträge")
  local o3, p3 = chk(x, S.Seal(pay("D", { id3(5) .. q2(900), id3(5) .. q2(900) })))
  check(o3 and p3.items[1].qty == 999, "Doppelte IDs: Summe auf 999 begrenzt")
  -- Steuercodes / Hyperlinks im Namen
  local evil = "|cffff0000Rot|r |Hitem:1:0|h[Link]|h\1\2 x|n|T123:0|t"
  local o4, p4 = chk(x, S.Seal(pay(evil, { id3(98765) .. q2(2, true) .. string.char(#evil) .. evil })))
  check(o4 and not p4.name:find("|", 1, true) and not p4.name:find("%c") and not p4.items[1].name:find("|", 1, true) and not p4.items[1].name:find("%c"), "Steuercodes im Namen bereinigt: " .. tostring(o4 and p4.name))
  local longn = string.rep("ä", 60)
  local o5, p5 = chk(x, S.Seal(pay(longn, { id3(98765) .. q2(2, true) .. string.char(#longn) .. longn })))
  check(o5 and utf8.len(p5.name) <= 30 and utf8.len(p5.items[1].name) <= 24, "Lange Namen gekürzt (UTF-8 sauber)")
  local o6 = chk(x, S.Seal(pay("\255\254", { id3(5) .. q2(1) })))
  check(o6 == true, "Ungültiges UTF-8 im Namen: Name verworfen, Liste bleibt gültig")
  local _, p6 = chk(x, S.Seal(pay("\255\254", { id3(5) .. q2(1) })))
  check(p6.name == x.L.SHARE_DEFAULT_NAME, "Ungültiger Name -> Standardname")

  -- Nie Lua-Fehler nach außen: Müll aller Art
  local junk = { 5, true, {}, "TSL1:::", "TSL1:A:A", "TSL1::", ":::::", "TSL1:" .. string.rep("A", 3000) .. ":AAAAAA", string.rep("TSL1:", 500), "\0\0\0", ("TSL1:%s:%s"):format("_", "_") }
  local thrown = false
  for _, j in ipairs(junk) do if not pcall(S.Check, j) then thrown = true end end
  check(not thrown, "Müll-Eingaben werfen nie einen Lua-Fehler")
  check(not pcall(S.Check, secret()) == false and select(2, S.Check(secret())) == "EMPTY", "Geheimer Wert: sauber abgelehnt")
  for i = 1, 200 do
    local b = {} for k = 1, math.random(1, 40) do b[k] = string.char(math.random(0, 255)) end
    if not pcall(S.Check, table.concat(b)) then thrown = true end
    if not pcall(S.Check, S.Seal(table.concat(b))) then thrown = true end
  end
  check(not thrown, "Zufalls-Bytes (roh und mit gültiger Prüfsumme) werfen nie")

  -- Listengrenze 20
  local xl = mk()
  xl.Plan.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 1)
  for i = 2, 20 do xl.Plan.NewList("L" .. i) end
  check(xl.Plan.ListCount() == 20, "Grenze: 20 Listen vorhanden")
  local okc, pvc = chk(xl, S.Encode("Neu", { { id = 10, qty = 2 } }))
  local sk, why = S.Save(pvc)
  check(sk == false and why == "limit" and xl.Plan.ListCount() == 20, "Grenze: 21. Liste abgelehnt (limit)")
  check(S.Stats().lastErr == "LIMIT", "Debug: Fehlercode LIMIT gemerkt")

  -- Debug-Log: nur Zahlen/Codes, keine Namen
  local lines = table.concat(x.PlanLines(), "\n")
  check(lines:find("Teilen: Exporte", 1, true) and lines:find("letzter Importfehler", 1, true), "Debug-Log: Abschnitt Teilen vorhanden")
  check(not lines:find("Nähliste", 1, true) and not lines:find("Fremdes Rezept", 1, true) and not lines:find("Leinenband", 1, true), "Debug-Log: keine Namen/Inhalte")

  -- UI: Teilen-Knopf, Import-Fenster
  local ux = mk()
  ux.Plan.Add({ id = 10, name = "Leinenband", prof = "Schneiderei" }, 2)
  ux.Plan.Add({ id = 555, name = "Fremd", prof = "x" }, 1)
  ux.ShowWindow("plan")
  local wx = ux.Modern.Peek()
  local u for _, t in ipairs(wx.tabs) do if t.key == "plan" then u = t.ui end end
  check(u.bShare and u.bImp, "UI: Knöpfe Teilen und Importieren vorhanden")
  local cap, caphint
  local realCopy = ux.ShowCopyBox
  ux.ShowCopyBox = function(t, h) cap, caphint = t, h return true end
  u.bShare._scripts.OnClick(u.bShare)
  ux.ShowCopyBox = realCopy
  check(type(cap) == "string" and cap:match("^TSL1:") and not cap:find("\n"), "UI: Teilen öffnet das Kopierfenster mit EINER Zeile Code")
  check(caphint and caphint:find(tostring(#cap), 1, true) and caphint:find("250", 1, true) and caphint:find("Discord", 1, true), "UI: Hinweis mit Länge und Chat-Grenze")
  u.bImp._scripts.OnClick(u.bImp)
  local d = u.importFrame
  check(d and d:IsShown() and d.edit and d.edit._multi, "UI: Import-Fenster mit mehrzeiligem Feld")
  check(d.save.disabled == true, "UI: Speichern erst nach Prüfen")
  d.edit:SetText("TSL1:kaputt")
  d.check._scripts.OnClick(d.check)
  check(d.err._text == ux.L.SHARE_ERR_FORMAT or d.err._text == ux.L.SHARE_ERR_DATA or d.err._text == ux.L.SHARE_ERR_CRC or d.err._text == ux.L.SHARE_ERR_CHARS,
    "UI: Fehlermeldung in Klartext (konkreter Text aus Locale): " .. tostring(d.err._text))
  check(d.save.disabled == true and ux.Plan.ListCount() == 1, "UI: nach Fehler kein Speichern")
  d.edit:SetText(cap)
  d.check._scripts.OnClick(d.check)
  check(d.err._text == "" and d.pv._text:find("unbekannt", 1, true) and d.pv._text:find("Leinenband", 1, true), "UI: Vorschau mit Name, Rezepten und Markierung unbekannt: " .. tostring(d.pv._text) .. "|" .. tostring(d.err._text))
  check(d.save.disabled ~= true, "UI: Speichern nach gültigem Code möglich")
  d.edit:SetText(cap .. "x")
  check(d.save.disabled == true, "UI: Textänderung macht Vorschau ungültig")
  d.edit:SetText(cap)
  d.check._scripts.OnClick(d.check)
  d.save._scripts.OnClick(d.save)
  check(not d:IsShown() and ux.Plan.ListCount() == 2 and ux.Plan.Count() == 2 and ux.Plan.Qty(10) == 2 and ux.Plan.ActiveName():find("(2)", 1, true), "UI: als neue Liste gespeichert, aktiv, (2)")
  -- Fenster schließen schließt Import-Fenster
  u.bImp._scripts.OnClick(u.bImp)
  check(u.importFrame:IsShown(), "UI: Import-Fenster erneut offen")
  ux.Modern.Peek():Hide()
  check(not u.importFrame:IsShown(), "UI: Schließen des Fensters schließt auch das Import-Fenster")
  -- leere Liste: Teilen gesperrt
  ux.ShowWindow("plan")
  ux.Plan.Clear()
  u.Redraw = u.Redraw u.Redraw()
  check(u.bShare.disabled == true, "UI: Teilen bei leerer Liste gesperrt")
  -- 20 Listen: Import meldet klar
  for i = ux.Plan.ListCount() + 1, 20 do ux.Plan.NewList("Z" .. i) end
  u.bImp._scripts.OnClick(u.bImp)
  check(u.note._text == ux.L.SHARE_ERR_LIMIT, "UI: Import bei 20 Listen -> klare Meldung")

  -- Stilwechsel: Klassisch/Blizzard bleiben unberührt
  ux.SetStyle("flat")
  check(ux.Flat.Peek().activeKey == "chars", "Stilwechsel: Klassisch bleibt ohne Plan-Seite")
  ux.SetStyle("blizzard")
  check(ux.Blizz.Peek() ~= nil and ux.Blizz.Peek():IsShown() and not ux.Modern.Peek():IsShown() and ux.Blizz.Peek().activeKey == "chars",
    "Stilwechsel: Blizzard-Fenster sichtbar auf 'chars', Modern-Fenster zu")

  -- Einmischung
  local fh = assert(io.open("/home/hermes/gildenaddon/PlanShare.lua", "rb"))
  local t = fh:read("a") fh:close()
  check(not t:find("hooksecurefunc", 1, true) and not t:find("HookScript", 1, true) and not t:find("SendChatMessage", 1, true)
    and not t:find("print(", 1, true) and not t:find("AddMessage", 1, true) and not t:find("SendAddonMessage", 1, true), "Einmischung: PlanShare.lua ohne Hooks/Chat/Senden")
  check(not t:find("loadstring", 1, true) and not t:find("RunScript", 1, true) and not t:find("load(", 1, true) and not t:find("CreateFrame", 1, true) and not t:find("RegisterEvent", 1, true), "PlanShare.lua: kein Ausführen von Text, keine Frames, keine Events")
  local fh2 = assert(io.open("/home/hermes/gildenaddon/UI/ModernPlan.lua", "rb"))
  local t2 = fh2:read("a") fh2:close()
  check(not t2:find("loadstring", 1, true) and not t2:find("RunScript", 1, true) and not t2:find("StaticPopup_Show", 1, true) and not t2:find("StaticPopupDialogs", 1, true), "ModernPlan.lua: kein loadstring/RunScript/StaticPopup")
end

for k, v in pairs(saved) do _G[k] = v end
issecretvalue = oldSecret
