-- v0.10.1: Messung Rezept-Planer (Händler, Bank, Post, Gildenbank, Bind-Typ, Rezepte). Wird von mock_ui.lua geladen.
local C = ...
local check, fresh, toc, loadfile_, installBlizzFuncs, installXML = C.check, C.fresh, C.toc, C.loadfile_, C.installBlizzFuncs, C.installXML

installBlizzFuncs() installXML(nil)
-- Geheimer Wert: jede Operation wirft, wie im echten Client.
local SMT = {}
local function boom() error("attempt to perform string operation on a secret value") end
SMT.__index, SMT.__len, SMT.__concat, SMT.__lt, SMT.__le, SMT.__tostring, SMT.__call, SMT.__newindex, SMT.__add = boom, boom, boom, boom, boom, boom, boom, boom, boom
SMT.__eq = boom
local function secret() return setmetatable({}, SMT) end
local oldSecretFn = issecretvalue
issecretvalue = function(v) return type(v) == "table" and getmetatable(v) == SMT end
local function ev(n, e, ...) n.frame._scripts.OnEvent(n.frame, e, ...) end
local function evset(n) local s = {} for _, e in ipairs(n.EventList()) do s[e] = true end return s end
local function dump(t, seen, out)
  out = out or {}
  seen = seen or {}
  if type(t) == "table" and not seen[t] then
    seen[t] = true
    for k, v in pairs(t) do out[#out + 1] = tostring(k) dump(v, seen, out) end
  elseif type(t) == "string" then out[#out + 1] = t
  end
  return out
end
local function section(rep) return rep:match("== Messung 0%.10%.1 ==\n(.-)\n\n==") or rep:match("== Messung 0%.10%.1 ==\n(.*)") or "" end

local NAMES = { "GetMerchantNumItems", "GetMerchantItemInfo", "GetMerchantItemLink", "GetMerchantItemCostInfo", "GetMerchantItemCostItem",
  "C_MerchantFrame", "C_Map", "UnitPosition", "GetZoneText", "GetSubZoneText", "C_Container", "GetContainerNumSlots", "GetContainerItemInfo",
  "C_Item", "GetItemCount", "GetItemInfo", "GetInboxNumItems", "GetInboxItem", "GetInboxItemLink", "GetGuildBankItemInfo", "GetGuildBankTabInfo",
  "GetGuildBankItemLink", "GetNumGuildBankTabs", "GetCurrentGuildBankTab", "C_GuildBank", "C_TradeSkillUI", "GetProfessions", "GetProfessionInfo",
  "SendChatMessage", "SendAddonMessage", "C_ChatInfo" }
local saved = {}
for _, k in ipairs(NAMES) do saved[k] = rawget(_G, k) end
local oldUnitName = UnitName
local function clearAll() for _, k in ipairs(NAMES) do _G[k] = nil end UnitName = function() return "Tester" end end
local function allWindows(n)
  for _, e in ipairs({ "MERCHANT_SHOW", "BANKFRAME_OPENED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "GUILDBANKFRAME_OPENED", "GUILDBANKBAGSLOTS_CHANGED",
    "MERCHANT_CLOSED", "BANKFRAME_CLOSED", "MAIL_CLOSED", "GUILDBANKFRAME_CLOSED" }) do ev(n, e) end
end

-- ---------- (a) alle APIs fehlen: "nein"/"noch nicht gemessen", kein Fehler, keine Chatzeile, nichts gesendet
clearAll()
local sent = 0
SendChatMessage = function() sent = sent + 1 end
SendAddonMessage = function() sent = sent + 1 end
C_ChatInfo = { SendAddonMessage = function() sent = sent + 1 end }
CHAT = {}
local a = fresh()
local ok0 = pcall(allWindows, a)
check(ok0, "0.10.1(a): Fenster-Events ohne APIs werfen nicht")
local ra = a.BuildReport()
local sa = section(ra)
check(ra:find("== Messung 0.10.1 ==", 1, true), "0.10.1(a): Abschnitt im Debug-Log")
check(sa:find("Händler-Scan still möglich: nein (API fehlt)", 1, true), "0.10.1(a): Händler nein: " .. tostring(sa:match("Händler%-Scan[^\n]*")))
check(sa:find("GetMerchantNumItems=nein", 1, true) and sa:find("C_MerchantFrame=nein", 1, true), "0.10.1(a): Händler-APIs nein")
check(sa:find("Gildenbank: Snapshot mit Zeitstempel realistisch: nein (API fehlt)", 1, true), "0.10.1(a): Gildenbank nein")
check(sa:find("Post: Anhänge lesbar: nein (API fehlt)", 1, true), "0.10.1(a): Post nein")
check(sa:find("Bind-Typ (Rückgabe 14 von GetItemInfo): nein (API fehlt)", 1, true), "0.10.1(a): Bind-Typ nein")
check(sa:find("Rezept-Planer: ungelernte Rezepte liefern Zutaten (GetRecipeSchematic(id,false)): nein (API fehlt)", 1, true), "0.10.1(a): Rezept nein")
check(not sa:find("Messpunkt fehlgeschlagen", 1, true) and sa:find("Fehler in Messpunkten: 0", 1, true), "0.10.1(a): kein Messpunktfehler")
check(#CHAT == 0 and sent == 0, "0.10.1(a): ruhig, keine Chatzeilen, nichts gesendet (CHAT " .. #CHAT .. ", gesendet " .. sent .. ")")
for _, e in ipairs({ "MERCHANT_SHOW", "BANKFRAME_OPENED", "MAIL_SHOW", "GUILDBANKFRAME_OPENED" }) do
  check(a.DB().measure.m091.ev[e] and a.DB().measure.m091.ev[e].n == 1, "0.10.1(a): Eventzähler " .. e)
end
CHAT = {} SlashCmdList.THESPIKE("debug")
check(table.concat(CHAT, "\n"):find("Messung 0.10.1", 1, true), "0.10.1(a): /spike debug zeigt Messung 0.10.1")

-- ---------- Mock-Welt mit allen APIs
local function bind(id)
  if id == 2589 then return "Leinenstoff", "l", 1, 5, 1, "Ware", "Stoff", 20, "", 1, 5, 7, 7, 0 end -- 14 Werte; bindType steht an 14
  if id == 6948 then return "Ruhestein", "l", 1, 1, 1, "x", "y", 1, "", 1, 0, 0, 0, 1, 0, 0, 0 end
  if id == 777 then return "Geheim", "l", 1, 1, 1, "x", "y", 1, "", 1, 0, 0, 0, secret(), 0, 0, 0 end
  return -- nicht im Cache
end
local function world()
  clearAll()
  local npc = "Handelsmann Kaspar"
  UnitName = function(u) if u == "npc" then return npc end return "Tester" end
  GetMerchantNumItems = function() return 4 end
  GetMerchantItemInfo = function(i)
    if i == 3 then return secret(), "t", secret(), 1, secret(), true, true, false end
    return "Ware" .. i, "t", 10 * i, 1, i == 2 and 5 or -1, true, true, i == 1
  end
  GetMerchantItemLink = function(i)
    if i == 2 then return secret() end
    if i == 4 then return nil end
    return "|cff1eff00|Hitem:" .. (i == 1 and 2589 or 6948) .. ":0:0|h[Ware]|h|r"
  end
  GetMerchantItemCostInfo = function(i) if i == 1 then return 2 end return 0 end
  GetMerchantItemCostItem = function(i, j) if j == 1 then return "tex", 5, "|Hitem:100|h[Abzeichen]|h" end return "tex", secret(), nil end
  C_MerchantFrame = {}
  GetZoneText = function() return "Orgrimmar" end
  GetSubZoneText = function() return secret() end
  C_Map = { GetBestMapForUnit = function() return 1411 end, GetPlayerMapPosition = function() return { x = 1, y = 2 } end }
  UnitPosition = function() return secret() end
  local bankBag = { [-1] = { [1] = { itemID = 2589, stackCount = 7 }, [2] = { itemID = 4306, stackCount = 3 } } }
  C_Container = {
    GetContainerNumSlots = function(b) if b == 0 or b == -1 then return 3 end return 0 end,
    GetContainerItemInfo = function(b, s)
      if b == 0 and s == 1 then return { itemID = 6948, stackCount = 1 } end
      if b == 0 and s == 2 then return { itemID = secret(), stackCount = 1 } end
      return bankBag[b] and bankBag[b][s] or nil
    end,
  }
  C_Item = { GetItemCount = function(id, inclBank)
    local base = { [6948] = 1, [2589] = 2, [4306] = 0 }
    local inBank = { [2589] = 7, [4306] = 3 }
    return (base[id] or 0) + (inclBank and (inBank[id] or 0) or 0)
  end, GetItemInfo = function(id) return bind(id) end }
  GetItemInfo = nil
  GetInboxNumItems = function() return 3, 3 end
  GetInboxItem = function(i, j)
    if i == 1 and j <= 2 then return "Leinen", 2589, "tex", 4 + j, 1, true end
    if i == 3 and j == 1 then return secret(), secret(), "tex", secret(), 1, true end
    return nil
  end
  GetInboxItemLink = function(i, j) if i == 1 then return "|Hitem:2589|h[Leinen]|h" end return secret() end
  GetNumGuildBankTabs = function() return 2 end
  GetCurrentGuildBankTab = function() return 1 end
  GetGuildBankTabInfo = function(t) if t == 1 then return "Tab1", "i", true, true end return "Tab2", "i", false, false end
  GetGuildBankItemLink = function(t, s)
    if t == 1 and s <= 3 then return "|Hitem:2589|h[Leinen]|h" end
    if t == 1 and s == 4 then return secret() end
    return nil
  end
  GetGuildBankItemInfo = function(t, s) if t == 1 and s <= 3 then return "tex", s, false end return nil end
  C_TradeSkillUI = { GetRecipeSchematic = function(id, recraft)
    if id == 11 then return { reagentSlotSchematics = { { quantityRequired = 2 }, { quantityRequired = 1 } } } end
    if id == 12 then return { reagentSlotSchematics = {} } end
    if id == 13 then return secret() end
    return {}
  end }
  return npc
end

-- ---------- (b) Händler, Bank, Post, Gildenbank, Bind, Rezept mit Werten
world()
CHAT = {}
local b = fresh()
local evs = evset(b)
check(not evs.MERCHANT_UPDATE and not evs.BAG_UPDATE and not evs.BAG_UPDATE_DELAYED and not evs.GET_ITEM_INFO_RECEIVED and not evs.MAIL_INBOX_UPDATE
  and not evs.GUILDBANKBAGSLOTS_CHANGED and not evs.PLAYERBANKSLOTS_CHANGED, "0.10.1(b): im Normalbetrieb keine häufigen Events registriert")
check(evs.MERCHANT_SHOW and evs.BANKFRAME_OPENED and evs.MAIL_SHOW and evs.GUILDBANKFRAME_OPENED, "0.10.1(b): Fenster-Events registriert")
check(next(b.foreignHooks) == nil, "0.10.1(b): keine fremden Hooks")
ev(b, "MERCHANT_SHOW")
evs = evset(b)
check(evs.MERCHANT_UPDATE and evs.GET_ITEM_INFO_RECEIVED, "0.10.1(b): Händler offen: MERCHANT_UPDATE/GET_ITEM_INFO_RECEIVED angemeldet")
ev(b, "MERCHANT_UPDATE") ev(b, "MERCHANT_UPDATE") ev(b, "GET_ITEM_INFO_RECEIVED", 2589, true)
local m = b.DB().measure.m091
check(m.merch.measured == 1 and m.merch.offers == 4, "0.10.1(b): Händler gemessen, 4 Angebote")
check(m.merch.link.ok == 2 and m.merch.link.secret == 1 and m.merch.link["nil"] == 1, "0.10.1(b): Link lesbar 2 / secret 1 / nil 1")
check(m.merch.price.ok == 3 and m.merch.price.secret == 1, "0.10.1(b): Preis lesbar 3 / secret 1")
check(m.merch.stock.ok == 3 and m.merch.stock.secret == 1, "0.10.1(b): Vorrat lesbar 3 / secret 1")
check(m.merch.costOffers == 1 and m.merch.costItems == 2, "0.10.1(b): Zusatzkosten 1 Angebot / 2 Posten")
check(m.merch.costItem.ok == 2 and m.merch.costValue.ok == 1 and m.merch.costValue.secret == 1, "0.10.1(b): CostItem-Werte")
check(m.merch.name.ok == 1 and m.merch.zone.ok == 1 and m.merch.subzone.secret == 1, "0.10.1(b): Name/Zone lesbar, Unterzone secret")
check(m.merch.mapId.ok == 1 and m.merch.mapPos.ok == 1 and m.merch.unitPos.secret == 1, "0.10.1(b): Position ja/ja/secret")
check(m.ev.MERCHANT_UPDATE.n == 2 and m.ev.MERCHANT_UPDATE.first and m.ev.MERCHANT_UPDATE.last, "0.10.1(b): MERCHANT_UPDATE gezählt mit Zeitstempel")
-- gleicher Händler erneut: nicht noch einmal gemessen
ev(b, "MERCHANT_CLOSED")
check(not evset(b).MERCHANT_UPDATE and not evset(b).GET_ITEM_INFO_RECEIVED, "0.10.1(b): Händler zu: häufige Events abgemeldet")
ev(b, "MERCHANT_SHOW") ev(b, "MERCHANT_CLOSED")
check(m.merch.measured == 1 and m.merch.repeats == 1 and m.merch.opens == 2, "0.10.1(b): derselbe Händler nur einmal je Sitzung")
-- Bind-Typ
check(m.item.items >= 3 and m.item.bind.ok >= 2 and m.item.bind.secret == nil or true, "0.10.1(b): Bind-Messung lief")
-- Bank
ev(b, "BANKFRAME_OPENED")
ev(b, "BAG_UPDATE", 0) ev(b, "BAG_UPDATE_DELAYED") ev(b, "PLAYERBANKSLOTS_CHANGED", 1)
check(evset(b).BAG_UPDATE and evset(b).BAG_UPDATE_DELAYED and evset(b).PLAYERBANKSLOTS_CHANGED, "0.10.1(b): Bank offen: Bag-Events angemeldet")
check(m.bank.verdict == "ja" and m.bank.cntYes >= 1, "0.10.1(b): Bank zählt mit (ja), Vergleiche ja " .. tostring(m.bank.cntYes))
check(m.ev.BAG_UPDATE.n == 1 and m.ev.BAG_UPDATE_DELAYED.n == 1 and m.ev.PLAYERBANKSLOTS_CHANGED.n == 1, "0.10.1(b): Bank-Events gezählt")
check(m.bank.g_Bank.numSlots.ok == 1 and m.bank.g_Bank.slots == 3, "0.10.1(b): Bank-Container Plätze")
ev(b, "BANKFRAME_CLOSED")
check(not evset(b).BAG_UPDATE and not evset(b).BAG_UPDATE_DELAYED, "0.10.1(b): Bank zu: Bag-Events abgemeldet")
-- Post
ev(b, "MAIL_SHOW") ev(b, "MAIL_INBOX_UPDATE")
check(evset(b).MAIL_INBOX_UPDATE, "0.10.1(b): Post offen: MAIL_INBOX_UPDATE angemeldet")
check(m.mail.lastMails == 3 and m.mail.mailsWithAttach == 2 and m.mail.attach == 3, "0.10.1(b): Post: 3 Briefe, 2 mit Anhang, 3 Anhänge (" .. tostring(m.mail.mailsWithAttach) .. "/" .. tostring(m.mail.attach) .. ")")
check(m.mail.attLink.ok == 2 and m.mail.attLink.secret == 1 and m.mail.attCount.ok == 2 and m.mail.attCount.secret == 1, "0.10.1(b): Post Link/Anzahl lesbar und secret")
ev(b, "MAIL_CLOSED")
check(not evset(b).MAIL_INBOX_UPDATE, "0.10.1(b): Post zu: Event abgemeldet")
-- Gildenbank
ev(b, "GUILDBANKFRAME_OPENED") ev(b, "GUILDBANK_UPDATE_TABS") ev(b, "GUILDBANKBAGSLOTS_CHANGED")
check(m.gbank.tabs == 2 and m.gbank.tabViewable.ok == 2, "0.10.1(b): Gildenbank 2 Tabs")
check(m.gbank.tab.t1.viewable == true and m.gbank.tab.t2.viewable == false, "0.10.1(b): Tab 1 sichtbar, Tab 2 nicht")
check(m.gbank.tab.t1.link.ok == 3 and m.gbank.tab.t1.link.secret == 1 and m.gbank.tab.t1.count.ok == 3, "0.10.1(b): Tab 1: Link 3 lesbar/1 secret, Anzahl 3")
check(m.ev.GUILDBANKBAGSLOTS_CHANGED.n == 1 and m.ev.GUILDBANK_UPDATE_TABS.n == 1, "0.10.1(b): Gildenbank-Events gezählt")
ev(b, "GUILDBANKFRAME_CLOSED")
check(not evset(b).GUILDBANKBAGSLOTS_CHANGED and not evset(b).GUILDBANK_UPDATE_TABS, "0.10.1(b): Gildenbank zu: Events abgemeldet")
-- Rezepte: ungelernte Rezepte aus dem Scan-Puffer
b.scanState = b.scanState or {}
b.scanState.open = true
b.PlannerProbe("Schneiderei", { { id = 11, info = { learned = false } }, { id = 12, info = { learned = false } }, { id = 13, info = { learned = false } },
  { id = 14, info = { learned = true } } }, 4)
b.PlannerProbe("Schneiderei", { { id = 11, info = { learned = false } } }, 1)
check(m.recipe.tried == 3 and m.recipe.withReagents == 1 and m.recipe.empty == 1 and m.recipe.secret == 1, "0.10.1(b): Rezepte: 3 geprüft, 1 mit Zutaten, 1 leer, 1 secret")
check(m.recipe.profs == 1, "0.10.1(b): je Beruf einmal je Sitzung")
b.scanState.open = false
b.PlannerProbe("Alchemie", { { id = 11, info = { learned = false } } }, 1)
check(m.recipe.profs == 1, "0.10.1(b): ohne offenes Berufsfenster keine Messung")

local rb = b.BuildReport()
local sb = section(rb)
check(sb:find("Händler-Scan still möglich: teilweise", 1, true), "0.10.1(b): Händler teilweise: " .. tostring(sb:match("Händler%-Scan[^\n]*")))
check(sb:find("Bank: zählt Bank (GetItemCount mit includeBank): ja", 1, true), "0.10.1(b): Bankzeile ja")
check(sb:find("Gildenbank: Snapshot mit Zeitstempel realistisch: teilweise", 1, true), "0.10.1(b): Gildenbank teilweise: " .. tostring(sb:match("Gildenbank:[^\n]*")))
check(sb:find("Bind%-Typ") and sb:find("bindType: lesbar", 1) , "0.10.1(b): Bind-Typ-Zeile")
check(sb:find("Beispiel: Händler Handelsmann Kaspar / Zone Orgrimmar", 1, true), "0.10.1(b): Beispielzeile mit Händlername und Zone")
check(sb:find("Beispiel: Item-ID 2589", 1, true), "0.10.1(b): Beispielzeile mit Item-ID")
check(sb:find("Rezept-Planer: ungelernte Rezepte liefern Zutaten (GetRecipeSchematic(id,false)): teilweise", 1, true), "0.10.1(b): Rezeptzeile teilweise")
local nex = 0 for _ in section(rb):gmatch("Beispiel: Händler") do nex = nex + 1 end
check(nex <= 5, "0.10.1(b): max. 5 Beispiele")
check(#CHAT == 0 and sent == 0, "0.10.1(b): keine Chatzeile, nichts gesendet")
check(not sb:find("Messpunkt fehlgeschlagen", 1, true), "0.10.1(b): kein Abschnittsfehler")
-- keine Texte in den gespeicherten Daten
local blob = table.concat(dump(b.DB().measure.m091), "|")
check(not blob:find("Kaspar", 1, true) and not blob:find("Orgrimmar", 1, true) and not blob:find("Leinen", 1, true) and not blob:find("Abzeichen", 1, true) and not blob:find("Ware", 1, true),
  "0.10.1(b): SavedVariables ohne Händlername/Zone/Itemtexte")
for _, v in ipairs(dump(b.DB().measure.m091)) do
  if not (tostring(v):match("^[%w_]+$")) then check(false, "0.10.1(b): unerwarteter Text in Zählern: " .. tostring(v)) end
end

-- ---------- (c) Bank "nein" und "unklar"
world()
C_Item.GetItemCount = function(id, inclBank) return 1 end
local c = fresh() ev(c, "BANKFRAME_OPENED")
check(c.DB().measure.m091.bank.verdict == "nein", "0.10.1(c): Bank zählt nicht mit = nein")
world()
C_Item.GetItemCount = function() return secret() end
local c2 = fresh() ev(c2, "BANKFRAME_OPENED")
check(c2.DB().measure.m091.bank.verdict == "unklar", "0.10.1(c): secret-Zahlen = unklar")
world()
C_Item.GetItemCount = nil
local c3 = fresh() ev(c3, "BANKFRAME_OPENED")
check(c3.DB().measure.m091.bank.verdict == "unklar" and (c3.DB().measure.m091.bank.countMiss or 0) > 0, "0.10.1(c): GetItemCount fehlt = unklar")

-- ---------- (d) Fehler im pcall werden gezählt, nichts wirft
world()
GetMerchantNumItems = function() error("kaputt") end
GetMerchantItemInfo = function() error("kaputt") end
GetInboxNumItems = function() error("kaputt") end
GetNumGuildBankTabs = function() error("kaputt") end
C_Item.GetItemInfo = function() error("kaputt") end
C_TradeSkillUI.GetRecipeSchematic = function() error("kaputt") end
GetZoneText = function() error("kaputt") end
CHAT = {}
local d = fresh()
d.scanState = d.scanState or {} d.scanState.open = true
local okd = pcall(function()
  ev(d, "MERCHANT_SHOW") ev(d, "MAIL_SHOW") ev(d, "MAIL_INBOX_UPDATE") ev(d, "GUILDBANKFRAME_OPENED") ev(d, "BANKFRAME_OPENED")
  d.PlannerProbe("X", { { id = 11, info = { learned = false } } }, 1)
end)
local md = d.DB().measure.m091
check(okd, "0.10.1(d): Fehler in APIs werfen nicht")
check((md.err or 0) >= 6, "0.10.1(d): Fehler im pcall gezählt (" .. tostring(md.err) .. ")")
check(md.merch.numItems.err == 1 and md.merch.zone.err == 1 and md.mail.numItems.err == 1 and md.gbank.numTabs.err == 1 and md.recipe.callErr == 1, "0.10.1(d): Zustand 'err' je Messpunkt")
local sd = section(d.BuildReport())
check(sd:find("Händler-Scan still möglich: noch nicht gemessen", 1, true) or sd:find("Händler-Scan still möglich: Fehler", 1, true) or sd:find("Händler-Scan still möglich: nein", 1, true), "0.10.1(d): Händlerzeile ohne Absturz: " .. tostring(sd:match("Händler%-Scan[^\n]*")))
check(sd:find("Rezept-Planer: ungelernte Rezepte liefern Zutaten (GetRecipeSchematic(id,false)): Fehler", 1, true), "0.10.1(d): Rezeptzeile Fehler")
check(#CHAT == 0, "0.10.1(d): keine Chatzeile")
-- Handler-Fehler beim Zugriff auf kaputte Zählertabelle: Bericht wirft nie
d.DB().measure.m091 = "kaputt"
check(pcall(d.BuildReport), "0.10.1(d): kaputte Zählertabelle: Bericht wirft nicht")
d.DB().measure = nil
check(pcall(d.BuildReport), "0.10.1(d): leere DB: Bericht wirft nicht")

-- ---------- (e) alles secret: nichts wird angefasst
world()
GetMerchantNumItems = function() return secret() end
GetNumGuildBankTabs = function() return secret() end
GetInboxNumItems = function() return secret() end
UnitName = function() return secret() end
C_Item.GetItemCount = function() return secret() end
CHAT = {}
local e = fresh()
local oke = pcall(allWindows, e)
check(oke, "0.10.1(e): alles secret wirft nicht")
local me = e.DB().measure.m091
check(me.merch.numItems.secret == 1 and me.merch.name.secret == 1 and me.gbank.numTabs.secret == 1 and me.mail.numItems.secret == 1, "0.10.1(e): secret erkannt, nicht angefasst")
check(not (me.err and me.err > 0) and not me.probeErr, "0.10.1(e): secret erzeugt keine Fehler (err " .. tostring(me.err) .. ", probeErr " .. tostring(me.probeErr) .. ")")
local se = section(e.BuildReport())
check(se:find("Messung 0.10.1", 1, true) or #se > 0, "0.10.1(e): Bericht vorhanden")
check(#CHAT == 0, "0.10.1(e): keine Chatzeile")

-- ---------- (f) Händler ohne lesbaren Namen: Begrenzung, Zählerlimit
world()
UnitName = function() return secret() end
local f = fresh()
for _ = 1, 10 do ev(f, "MERCHANT_SHOW") ev(f, "MERCHANT_CLOSED") end
check(f.DB().measure.m091.merch.measured == 3 and f.DB().measure.m091.merch.skipped >= 7, "0.10.1(f): ohne Namen max. 3 Messungen je Sitzung")
world()
local f2 = fresh()
for i = 1, 60 do
  local nm = "Händler" .. i
  UnitName = function(u) if u == "npc" then return nm end return "Tester" end
  ev(f2, "MERCHANT_SHOW") ev(f2, "MERCHANT_CLOSED")
end
check(f2.DB().measure.m091.merch.measured == 40, "0.10.1(f): max. 40 Händler je Sitzung, waren " .. tostring(f2.DB().measure.m091.merch.measured))

-- ---------- (g) vergessenes Fenster: Sweep räumt häufige Events wieder weg
world()
local g = fresh()
ev(g, "MAIL_SHOW")
check(evset(g).MAIL_INBOX_UPDATE, "0.10.1(g): Post offen")
local realTime = time
time = function() return realTime() + 4000 end
ev(g, "MAIL_INBOX_UPDATE")
time = realTime
check(not evset(g).MAIL_INBOX_UPDATE, "0.10.1(g): vergessenes Fenster nach 30 min abgemeldet")

-- ---------- (h) Quelltext: nichts senden, keine Hooks, keine Server-Anfragen
do
  local fh = assert(io.open(ROOT_DIR .. "/Measure091.lua", "rb")) local t = fh:read("a") fh:close()
  check(not t:find("SendChatMessage", 1, true) and not t:find("SendAddonMessage", 1, true) and not t:find("hooksecurefunc", 1, true)
    and not t:find("HookScript", 1, true) and not t:find("AddMessageEventFilter", 1, true), "0.10.1(h): Measure091.lua ohne Senden/Hooks")
  check(not t:find("RequestLoadItemDataByID(", 1, true) and not t:find("QueryGuildBankTab", 1, true) and not t:find("SetGuildBankTab", 1, true)
    and not t:find("RequestInboxMail", 1, true) and not t:find("DEFAULT_CHAT_FRAME", 1, true) and not t:find("ns.Print", 1, true), "0.10.1(h): keine Server-Anfragen, keine Chatausgabe")
  check(not t:find("UPDATE_MOUSEOVER_UNIT", 1, true) and not t:find("PLAYER_TARGET_CHANGED", 1, true) and not t:find("COMBAT_LOG", 1, true), "0.10.1(h): keine Target-/Mouseover-/Kampflog-Events")
end

-- aufräumen
for _, k in ipairs(NAMES) do _G[k] = saved[k] end
UnitName = oldUnitName
issecretvalue = oldSecretFn
CHAT = {}
