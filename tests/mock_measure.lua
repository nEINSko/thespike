-- v0.8.2: Messung Gildenliste / Zauberbuch / Tooltip / Chat-Sperre. Wird von mock_ui.lua geladen (Kontext in ...).
local C = ...
local check, fresh, toc, loadfile_, installBlizzFuncs, installXML = C.check, C.fresh, C.toc, C.loadfile_, C.installBlizzFuncs, C.installXML

installBlizzFuncs() installXML(nil)
-- Geheimer Wert: jede Operation (Index, Länge, Konkat., Vergleich, tostring) wirft, wie im echten Client.
local SMT = {}
local function boom() error("attempt to perform string operation on a secret value") end
SMT.__index, SMT.__len, SMT.__concat, SMT.__lt, SMT.__le, SMT.__tostring, SMT.__call, SMT.__newindex = boom, boom, boom, boom, boom, boom, boom, boom
local function secret() return setmetatable({}, SMT) end
local oldSecretFn = issecretvalue
local function secretOn() issecretvalue = function(v) return type(v) == "table" and getmetatable(v) == SMT end end
local function secretOff() issecretvalue = oldSecretFn end
local function ev(n, e, ...) n.frame._scripts.OnEvent(n.frame, e, ...) end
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
local function section(rep) return rep:match("== Messung 0%.8%.2 ==\n(.-)\n\n==") or rep:match("== Messung 0%.8%.2 ==\n(.*)") or "" end

-- (a) alle APIs fehlen: "nein"/"noch keine", kein Fehler, keine Chatzeile
C_TradeSkillUI, GetProfessions, GetProfessionInfo = nil, nil, nil
TooltipDataProcessor, Enum, C_SpellBook, C_Spell, C_ChatInfo, C_GuildInfo = nil, nil, nil, nil, nil, nil
IsSpellKnown, IsPlayerSpell, GetSpellInfo = nil, nil, nil
GetNumGuildMembers, GetGuildRosterInfo = nil, nil
CHAT = {}
local a = fresh()
local ra = a.BuildReport()
local sa = section(ra)
check(ra:find("== Messung 0.8.2 ==", 1, true), "0.8.2(a): Abschnitt im Debug-Log")
check(sa:find("Build: Client-Version 1.15.0", 1, true) and sa:find("Addon-TOC-Interface", 1, true), "0.8.2(a): Build-Zeile")
check(sa:find("Gildenliste: noch keine Daten", 1, true) or sa:find("Gildenliste: nein", 1, true), "0.8.2(a): Gildenliste nein/keine Daten: " .. tostring(sa:match("Gildenliste:[^\n]*")))
check(sa:find("Zauberbuch: nein (keine Zauberbuch-API)", 1, true), "0.8.2(a): Zauberbuch nein")
check(sa:find("TooltipDataProcessor=nein", 1, true) and sa:find("Post-Call registriert: nicht versucht", 1, true), "0.8.2(a): Tooltip nein")
check(sa:find("Tooltip: 0 Aufrufe, Item-ID lesbar 0, secret 0, Fehler 0", 1, true), "0.8.2(a): Tooltip-Zählerzeile")
check(sa:find("Chat-Sperre: noch keine Chat-Meldung gemessen", 1, true) and sa:find("InChatMessagingLockdown vorhanden: nein", 1, true), "0.8.2(a): Chat-Sperre nein")
check(not sa:find("Abschnitt fehlgeschlagen", 1, true) and not sa:find("Messpunkt fehlgeschlagen", 1, true), "0.8.2(a): kein Abschnittsfehler")
check(#CHAT == 0, "0.8.2(a): ruhig, keine Chatzeilen, waren " .. #CHAT)
CHAT = {} SlashCmdList.THESPIKE("debug")
check(table.concat(CHAT, "\n"):find("Messung 0.8.2", 1, true), "0.8.2(a): /spike debug zeigt Messung")

-- (b) Chat: Zähler, secret-Text, Kanalname, Handel; keine Texte
secretOn()
local b = fresh()
b.Measure.SetMode(true)
ev(b, "CHAT_MSG_CHANNEL", "Geheimer Handelstext GEHEIMNIS123", "Spielername", "", "5. Handel - Orgrimmar", "", "", 0, 5, "Handel - Orgrimmar")
ev(b, "CHAT_MSG_CHANNEL", "WTS Leinen", "Anderer", "", "2. Trade - City", "", "", 0, 2, "Trade - City")
ev(b, "CHAT_MSG_CHANNEL", "Allgemein", "X", "", "1. Allgemein", "", "", 0, 1, "Allgemein - Orgrimmar")
ev(b, "CHAT_MSG_CHANNEL", secret(), secret(), "", secret(), "", "", 0, 2, secret())
ev(b, "CHAT_MSG_SAY", "hallo")
ev(b, "CHAT_MSG_YELL", secret(), secret())
ev(b, "CHAT_MSG_GUILD", "gildentext GEHEIMNIS456", "Gildi")
ev(b, "CHAT_MSG_GUILD", nil)
local rb = section(b.BuildReport())
check(rb:find("CHAT_MSG_CHANNEL: 4 gesamt, Text lesbar 3, Text secret 1, andere 0, Fehler 0", 1, true), "0.8.2(b): Zähler Kanal: " .. tostring(rb:match("CHAT_MSG_CHANNEL:[^\n]*")))
check(rb:find("Kanalname lesbar 3, secret 1", 1, true), "0.8.2(b): Kanalname lesbar/secret")
check(rb:find("Handelskanal-Meldungen (Kanalname enthält Trade/Handel): 2", 1, true), "0.8.2(b): Handelszähler 2: " .. tostring(rb:match("Handelskanal[^\n]*")))
check(rb:find("CHAT_MSG_YELL: 1 gesamt, Text lesbar 0, Text secret 1", 1, true), "0.8.2(b): YELL secret")
check(rb:find("CHAT_MSG_GUILD: 2 gesamt, Text lesbar 1, Text secret 0, andere 1", 1, true), "0.8.2(b): GUILD nil = andere")
check(rb:find("CHAT_MSG_SAY: 1 gesamt, Text lesbar 1", 1, true), "0.8.2(b): SAY")
check(rb:find("erste %d%d%.%d%d%. ") and rb:find("letzte ", 1, true), "0.8.2(b): Zeitstempel erste/letzte")
check(rb:find("Chat-Sperre: teilweise", 1, true), "0.8.2(b): Zustandszeile: " .. tostring(rb:match("Chat%-Sperre:[^\n]*")))
local blob = table.concat(dump(b.DB()), "\n") .. "\n" .. b.BuildReport() .. "\n" .. table.concat(CHAT, "\n")
for _, w in ipairs({ "GEHEIMNIS123", "GEHEIMNIS456", "Spielername", "Gildi", "WTS Leinen", "Handelstext" }) do
  check(not blob:find(w, 1, true), "0.8.2(b): kein Text/Name in Log und DB: " .. w)
end
-- Zähler überleben /reload (gleiche DB, neues Laden)
local savedDB = b.DB()
TheSpikeDB = savedDB
local n = {}
for _, rel in ipairs(toc) do pcall(loadfile_, rel, n) end
n.frame._scripts.OnEvent(n.frame, "ADDON_LOADED", "TheSpike")
n.Measure.SetMode(true)
check(section(n.BuildReport()):find("CHAT_MSG_CHANNEL: 4 gesamt", 1, true), "0.8.2(b): Zähler nach /reload erhalten")
local keys = #dump(savedDB.measure.m082)
check(keys < 200, "0.8.2(b): Messdaten klein, Einträge " .. keys)
secretOff()

-- (c) Fehler im Handler-Pfad werden gezählt, werfen nie
secretOn()
local c = fresh()
c.Measure.SetMode(true)
local sec = secret()
check(pcall(ev, c, "CHAT_MSG_SAY", sec, sec, sec, sec, sec, sec, sec, sec, sec), "0.8.2(c): secret in allen Argumenten wirft nicht")
C_ChatInfo = { InChatMessagingLockdown = function() error("kaputt") end }
check(pcall(ev, c, "ADDON_RESTRICTION_STATE_CHANGED", 1, 2), "0.8.2(c): Restriction-Event wirft nicht")
local rc = section(c.BuildReport())
check(rc:find("Event ADDON_RESTRICTION_STATE_CHANGED: registriert, gekommen 1", 1, true), "0.8.2(c): Restriction gezählt: " .. tostring(rc:match("Event ADDON[^\n]*")))
check(rc:find("Lockdown dabei Fehler", 1, true) and rc:find("InChatMessagingLockdown vorhanden: ja, jetzt: Fehler", 1, true), "0.8.2(c): kaputte Lockdown-API -> Fehler statt Absturz: " .. tostring(rc:match("Chat%-Sperre:[^\n]*")))
check(rc:find("Chat-Sperre: gesperrt", 1, true), "0.8.2(c): nur secret -> gesperrt")
C_ChatInfo = { InChatMessagingLockdown = function() return true end }
ev(c, "ADDON_RESTRICTION_STATE_CHANGED", 3, 1)
local rc2 = section(c.BuildReport())
check(rc2:find("gekommen 2, letzter Zustand: Typ 3 / Zustand 1, Lockdown dabei true", 1, true), "0.8.2(c): letzter Zustand: " .. tostring(rc2:match("Event ADDON[^\n]*")))
check(rc2:find("jetzt: ja", 1, true), "0.8.2(c): Lockdown jetzt ja")
C_ChatInfo = nil
secretOff()

-- (d) Gildenliste
secretOn()
C_GuildInfo = { GuildRoster = function() end }
local rows = {
  { "Anna-Realm", "Offizier", 1, 60, "Magier", "Orgrimmar", "Notiz", "Off", true, 0, "MAGE", 0, 0, false, false, 0, "Player-1-AAA" },
  { "Bob-Realm", "Mitglied", 2, 55, "Krieger", "", "", "", true, 1, "WARRIOR", 0, 0, false, false, 0, "Player-1-BBB" },
  { "Cem-Realm", "Mitglied", 2, 50, "Hexer", "Sturmwind", nil, "", false, 0, "WARLOCK", 0, 0, false, false, 0, secret() },
  { "Dan-Realm", "Mitglied", 2, 40, "Priester", secret(), secret(), "", true, 0, secret(), 0, 0, false, false, 0, nil },
}
GetNumGuildMembers = function() return #rows, 3 end
GetGuildRosterInfo = function(i) local r = rows[i] if r then return table.unpack(r, 1, 17) end end
local d = fresh()
ev(d, "GUILD_ROSTER_UPDATE")
local rd = section(d.BuildReport())
check(rd:find("Gildenliste: ja", 1, true) and rd:find("GuildRoster-Anfrage vorhanden: ja", 1, true) and rd:find("gekommen 1", 1, true), "0.8.2(d): Gildenliste ja: " .. tostring(rd:match("Gildenliste:[^\n]*")))
check(rd:find("Einträge gelesen 4 von 4, online 3", 1, true), "0.8.2(d): online-Zähler: " .. tostring(rd:match("Einträge[^\n]*")))
check(rd:find("zone: Text 2, Zahl 0, leer 1, nil 0, secret 1", 1, true), "0.8.2(d): zone-Zähler: " .. tostring(rd:match("  zone:[^\n]*")))
check(rd:find("publicNote: Text 1, Zahl 0, leer 1, nil 1, secret 1", 1, true), "0.8.2(d): publicNote-Zähler: " .. tostring(rd:match("  publicNote:[^\n]*")))
check(rd:find("guid: Text 2, Zahl 0, leer 0, nil 1, secret 1", 1, true), "0.8.2(d): guid nur Typ: " .. tostring(rd:match("  guid:[^\n]*")))
check(rd:find("class: Text 3, Zahl 0, leer 0, nil 0, secret 1", 1, true), "0.8.2(d): class-Zähler: " .. tostring(rd:match("  class:[^\n]*")))
check(rd:find("Beispiel: <Name> / Zone Orgrimmar", 1, true), "0.8.2(d): Beispielzeile mit Zone, Name maskiert")
local bd = table.concat(dump(d.DB()), "\n") .. rd
check(not bd:find("Anna", 1, true) and not bd:find("Bob", 1, true) and not bd:find("Player-1", 1, true) and not bd:find("Notiz", 1, true), "0.8.2(d): keine Namen/GUIDs/Notizen")
GetGuildRosterInfo = function(i) if i == 2 then error("Lesefehler") end return table.unpack(rows[i], 1, 17) end
local d2 = fresh()
check(pcall(ev, d2, "GUILD_ROSTER_UPDATE"), "0.8.2(d): Lesefehler wirft nicht")
check(section(d2.BuildReport()):find("Lesefehler 1", 1, true), "0.8.2(d): Lesefehler gezählt")
GetNumGuildMembers = function() error("kaputt") end
local d3 = fresh()
check(pcall(ev, d3, "GUILD_ROSTER_UPDATE"), "0.8.2(d): GetNum kaputt wirft nicht")
check(section(d3.BuildReport()):find("Gildenliste: Fehler", 1, true), "0.8.2(d): GetNum kaputt -> Fehler")
local reads = 0
GetNumGuildMembers = function() reads = reads + 1 return 0, 0 end
local d4 = fresh()
ev(d4, "GUILD_ROSTER_UPDATE") ev(d4, "GUILD_ROSTER_UPDATE") ev(d4, "GUILD_ROSTER_UPDATE")
check(d4.Measure.Passes() == 1, "0.8.2(d): Roster-Auswertung gedrosselt, Auswertungen " .. d4.Measure.Passes())
check(section(d4.BuildReport()):find("gekommen 3", 1, true), "0.8.2(d): alle Events gezählt")
GetNumGuildMembers, GetGuildRosterInfo, C_GuildInfo = nil, nil, nil
secretOff()

-- (e) Zauberbuch (Retail-Weg) und Klassen ohne Treffer
secretOn()
local SPELLS = {
  { name = "Portal: Orgrimmar", id = 11417 }, { name = "Teleport: Orgrimmar", id = 3567 }, { name = "Frostblitz", id = 116 },
  { name = "Ritual der Beschwörung", id = 698 }, { name = "Seelenstein herstellen", id = 20707 }, { name = "Schloss knacken", id = 1804 },
  { name = "Conjure Water", id = 5506 }, { name = "Wasser herbeizaubern", id = 5504 }, { name = "Feuerball", id = 133 },
}
Enum = { SpellBookSpellBank = { Player = 0 } }
C_SpellBook = {
  GetNumSpellBookSkillLines = function() return 1 end,
  GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #SPELLS } end,
  GetSpellBookItemInfo = function(i) local sp = SPELLS[i] if sp then return { name = sp.name, spellID = sp.id } end end,
  IsSpellKnown = function(id) return id ~= 5506 end,
}
IsSpellKnown = function() return true end
local e = fresh()
local re = section(e.BuildReport())
check(re:find("Zauberbuch: ja / Weg C_SpellBook / 9 Einträge geprüft / Treffer 7", 1, true), "0.8.2(e): Treffer 7: " .. tostring(re:match("Zauberbuch:[^\n]*")))
check(re:find("Portal: Orgrimmar / ID 11417 / IsSpellKnown ja", 1, true) and re:find("Conjure Water / ID 5506 / IsSpellKnown nein", 1, true), "0.8.2(e): Zeile Name/ID/Known")
check(not re:find("Frostblitz", 1, true) and not re:find("Feuerball", 1, true), "0.8.2(e): Nicht-Treffer fehlen")
check(re:find("C_SpellBook.IsSpellKnown=ja", 1, true) and re:find("IsPlayerSpell=nein", 1, true), "0.8.2(e): Existenzzeile")
C_SpellBook.GetSpellBookItemInfo = function(i) return { name = secret(), spellID = i } end
C_Spell = { GetSpellInfo = function() return { name = secret() } end }
local e2 = fresh()
local re2 = section(e2.BuildReport())
check(re2:find("Treffer 0", 1, true) and re2:find("keine Treffer (Klasse MAGE)", 1, true), "0.8.2(e): secret-Namen -> keine Treffer (Klasse MAGE): " .. tostring(re2:match("Zauberbuch:[^\n]*")))
C_SpellBook.GetNumSpellBookSkillLines = function() error("kaputt") end
local e3 = fresh()
check(section(e3.BuildReport()):find("Zauberbuch: Fehler: GetNumSpellBookSkillLines", 1, true), "0.8.2(e): Zauberbuch-API wirft -> Fehlerzeile")
C_SpellBook, C_Spell, Enum, IsSpellKnown = nil, nil, nil, nil
secretOff()

-- (f) Tooltip
secretOn()
local posted
TooltipDataProcessor = { AddTooltipPostCall = function(t, fn) posted = { t = t, fn = fn } end }
Enum = { TooltipDataType = { Item = 0 } }
local f = fresh()
check(posted == nil, "0.8.8(f0): Standardstart: kein Post-Call")
f.Measure.SetMode(true)
check(posted and posted.t == 0, "0.8.2(f): Post-Call registriert")
local tipOk = { GetItem = function() return "Leinenstoff", "|Hitem:2589|h[Leinenstoff]|h" end }
posted.fn(tipOk, { id = 2589, lines = {} })
posted.fn(tipOk, { id = secret() })
posted.fn({ GetItem = function() error("x") end }, { id = 5 })
posted.fn(tipOk, secret())
posted.fn(nil, nil)
local rf = section(f.BuildReport())
check(rf:find("Tooltip: 5 Aufrufe, Item-ID lesbar 2, secret 2, Fehler 0", 1, true), "0.8.2(f): Zählerzeile: " .. tostring(rf:match("Tooltip: [^\n]*")))
check(rf:find("data.lines vorhanden 1, GetItem brauchbar 2", 1, true), "0.8.2(f): lines/GetItem: " .. tostring(rf:match("Tooltip: [^\n]*")))
check(rf:find("Post-Call registriert: ja", 1, true) and rf:find("AddTooltipPostCall=ja", 1, true) and rf:find("Enum.TooltipDataType.Item=ja", 1, true), "0.8.2(f): Existenz")
check(not rf:find("Leinenstoff", 1, true) and not table.concat(dump(f.DB()), "\n"):find("Leinenstoff", 1, true), "0.8.2(f): kein Itemname gespeichert")
TooltipDataProcessor = { AddTooltipPostCall = function() error("kaputt") end }
local f2 = fresh()
f2.Measure.SetMode(true)
check(section(f2.BuildReport()):find("Post-Call registriert: Fehler", 1, true), "0.8.2(f): Registrierung wirft -> Fehler")
TooltipDataProcessor = { AddTooltipPostCall = function(t, fn) posted = { t = t, fn = fn } end }
local f3 = fresh()
f3.Measure.SetMode(true)
f3.DB().measure.m082.tip = setmetatable({}, { __index = function() error("kaputt") end, __newindex = function() error("kaputt") end })
check(pcall(posted.fn, tipOk, { id = 1 }), "0.8.2(f): Callback wirft nie")
TooltipDataProcessor, Enum = nil, nil
secretOff()

-- (g) Gegenprobe: ungeschützte Auswertung (alter Fehler) wirft am geheimen Wert
secretOn()
local sv = secret()
check(not pcall(function() return string.find(sv, "Trade") end), "0.8.2(g): unguarded string.find auf secret wirft")
check(not pcall(function() return sv .. "x" end), "0.8.2(g): Konkatenation wirft")
secretOff()
C_TradeSkillUI, GetProfessions, GetProfessionInfo = nil, nil, nil

-- ================= v0.8.3: Logo, Debug-Zeile, Addon-Compartment =================
do
  local function logoLine(rep) return rep:match("Logo: SetTexture[^\n]*") or "" end
  -- (a) Compartment-Frame fehlt (Forever/ältere Clients): Zeile sagt nein, kein Fehler, keine Chatzeile
  AddonCompartmentFrame = nil
  GameTooltip._lines = {}
  CHAT = {}
  local h = fresh()
  local lh = logoLine(h.BuildReport())
  check(lh:find("SetTexture ok", 1, true), "0.8.3(a): Texturtest ok: " .. lh)
  check(lh:find("AddonCompartmentFrame nein", 1, true), "0.8.3(a): Compartment-Frame nein: " .. lh)
  check(lh:find("IconTexture im TOC erkannt: ja", 1, true), "0.8.3(a): IconTexture erkannt (Mock liefert Text): " .. lh)
  check(#CHAT == 0, "0.8.3(a): ruhig, Chatzeilen " .. #CHAT)
  -- (b) Compartment-Frame da
  AddonCompartmentFrame = {}
  check(logoLine(fresh().BuildReport()):find("AddonCompartmentFrame ja", 1, true), "0.8.3(b): Compartment-Frame ja")
  AddonCompartmentFrame = nil
  -- (c) Metadaten leer / API fehlt / Textur wirft -> Zeile bleibt, nie Absturz
  local realMeta = GetAddOnMetadata
  GetAddOnMetadata = function() return nil end
  check(logoLine(fresh().BuildReport()):find("IconTexture im TOC erkannt: leer", 1, true), "0.8.3(c): Metadaten leer")
  GetAddOnMetadata = nil
  local lc = logoLine(fresh().BuildReport())
  check(lc:find("keine Abfrage-API", 1, true), "0.8.3(c): keine Abfrage-API: " .. lc)
  GetAddOnMetadata = realMeta
  local kk = fresh()
  local realCF = CreateFrame
  CreateFrame = function() error("kein Frame") end
  local ld = logoLine(kk.BuildReport())
  CreateFrame = realCF
  check(ld:find("SetTexture fail", 1, true), "0.8.3(c): Textur wirft -> fail: " .. ld)
  -- (d) Compartment-Funktionen: global, werfen nie, keine Chatzeile
  local e = fresh()
  check(type(TheSpike_OnAddonCompartmentClick) == "function" and type(TheSpike_OnAddonCompartmentEnter) == "function"
    and type(TheSpike_OnAddonCompartmentLeave) == "function", "0.8.3(d): drei globale Funktionen")
  local anchor = CreateFrame("Frame")
  CHAT = {}
  check(pcall(TheSpike_OnAddonCompartmentClick, "TheSpike", {}), "0.8.3(d): Klick wirft nicht")
  local w = e.Blizz.Peek() or e.Flat.Peek()
  check(w and w:IsShown(), "0.8.3(d): Klick öffnet das Fenster")
  TheSpike_OnAddonCompartmentClick("TheSpike", {})
  check(not w:IsShown(), "0.8.3(d): zweiter Klick schließt (wie /spike)")
  local lines = {}
  local oldAdd, oldShow = GameTooltip.AddLine, GameTooltip.Show
  GameTooltip.AddLine = function(_, t) lines[#lines + 1] = t end
  check(pcall(TheSpike_OnAddonCompartmentEnter, "TheSpike", anchor), "0.8.3(d): Enter wirft nicht")
  GameTooltip.AddLine = oldAdd
  local tip = table.concat(lines, "|")
  check(tip:find("TheSpike", 1, true) and tip:find("0.3.0", 1, true) and tip:find("Klick: öffnen", 1, true), "0.8.3(d): Tooltip Name+Version+Hinweis: " .. tip)
  check(pcall(TheSpike_OnAddonCompartmentLeave, "TheSpike", anchor), "0.8.3(d): Leave wirft nicht")
  check(not GameTooltip:IsShown(), "0.8.3(d): Leave versteckt Tooltip")
  -- ohne GameTooltip / ohne Anker / ohne Fenster-Funktion: nichts bricht
  local realTip = GameTooltip
  GameTooltip = nil
  check(pcall(TheSpike_OnAddonCompartmentEnter, "TheSpike", anchor) and pcall(TheSpike_OnAddonCompartmentLeave), "0.8.3(d): ohne GameTooltip kein Fehler")
  GameTooltip = realTip
  check(pcall(TheSpike_OnAddonCompartmentEnter, "TheSpike", nil), "0.8.3(d): ohne Anker kein Fehler")
  e.ToggleWindow = function() error("kaputt") end
  check(pcall(TheSpike_OnAddonCompartmentClick), "0.8.3(d): kaputtes ToggleWindow wirft nicht")
  check(#CHAT == 0, "0.8.3(d): ruhig, Chatzeilen " .. #CHAT)
  -- (e) TOCs: Pfad ohne Endung, Addon-Ordner TheSpike, Funktionsnamen, Mediendateien
  local rootDir = ROOT_DIR
  for _, tocName in ipairs({ "TheSpike.toc", "TheSpike_Forever.toc" }) do
    local fh = assert(io.open(rootDir .. "/" .. tocName, "rb")) local t = fh:read("a") fh:close()
    check(t:find("## IconTexture: Interface\\AddOns\\TheSpike\\Media\\logo-64\n", 1, true), "0.8.3(e): " .. tocName .. " IconTexture")
    for _, fn in ipairs({ "AddonCompartmentFunc: TheSpike_OnAddonCompartmentClick", "AddonCompartmentFuncOnEnter: TheSpike_OnAddonCompartmentEnter", "AddonCompartmentFuncOnLeave: TheSpike_OnAddonCompartmentLeave" }) do
      check(t:find("## " .. fn, 1, true), "0.8.3(e): " .. tocName .. " " .. fn)
    end
  end
  for _, sz in ipairs({ 64, 256 }) do
    local fh = io.open(rootDir .. "/Media/logo-" .. sz .. ".tga", "rb")
    local hd = fh and fh:read(18) or ""
    if fh then fh:close() end
    check(#hd == 18 and hd:byte(3) == 2 and hd:byte(17) == 32 and (hd:byte(18) & 15) == 8
      and hd:byte(13) + hd:byte(14) * 256 == sz and hd:byte(15) + hd:byte(16) * 256 == sz, "0.8.3(e): logo-" .. sz .. ".tga: Typ 2, 32 bpp, Alpha 8, Größe " .. sz)
  end
end

-- ================= v0.8.8: Störungsfreiheit =================
do
  secretOff()
  CHAT = {}
  local posts = {}
  TooltipDataProcessor = { AddTooltipPostCall = function(t, fn) posts[#posts + 1] = { t = t, fn = fn } end }
  Enum = { TooltipDataType = { Item = 0 } }
  C_ChatInfo = nil
  local function evset(n) local s = {} for _, e in ipairs(n.EventList()) do s[e] = true end return s end
  local g = fresh()
  local evs = evset(g)
  -- (a) Standardstart
  check(#posts == 0, "0.8.8(a): Standardstart: kein Tooltip-Post-Call, waren " .. #posts)
  check(not evs.CHAT_MSG_CHANNEL and not evs.CHAT_MSG_SAY and not evs.CHAT_MSG_YELL and not evs.CHAT_MSG_GUILD, "0.8.8(a): Standardstart: keine Chat-Events")
  check(not evs.ADDON_RESTRICTION_STATE_CHANGED, "0.8.8(a): Standardstart: kein Beschränkungs-Event")
  check(evs.GUILD_ROSTER_UPDATE and evs.CHAT_MSG_ADDON, "0.8.8(a): eigene Events (Roster, Sync) vorhanden")
  check(next(g.foreignHooks) == nil, "0.8.8(a): keine fremden Hooks gemeldet")
  check(not g.Measure.IsOn(), "0.8.8(a): Messmodus aus")
  -- (b) an -> registriert; aus -> entfernt/ignoriert
  g.Measure.SetMode(true)
  evs = evset(g)
  check(evs.CHAT_MSG_CHANNEL and evs.CHAT_MSG_SAY and evs.CHAT_MSG_YELL and evs.CHAT_MSG_GUILD and evs.ADDON_RESTRICTION_STATE_CHANGED, "0.8.8(b): Messmodus an: Chat-Events registriert")
  check(#posts == 1, "0.8.8(b): Messmodus an: ein Post-Call, waren " .. #posts)
  check(g.foreignHooks["Tooltip-Post-Call (Item)"], "0.8.8(b): Hook im Bericht gemeldet")
  g.Measure.SetMode(true)
  check(#posts == 1, "0.8.8(b): zweites 'an' hängt nichts doppelt ein")
  local rep = g.BuildReport()
  check(rep:find("== Einmischung ==", 1, true) and rep:find("Messmodus: AN", 1, true) and rep:find("Tooltip-Post-Call (Item)", 1, true), "0.8.8(b): Einmischung zeigt Messmodus AN und Hook")
  g.Measure.SetMode(false)
  evs = evset(g)
  check(not evs.CHAT_MSG_CHANNEL and not evs.CHAT_MSG_SAY and not evs.CHAT_MSG_YELL and not evs.CHAT_MSG_GUILD and not evs.ADDON_RESTRICTION_STATE_CHANGED, "0.8.8(b): Messmodus aus: Events entfernt")
  local before = g.DB().measure.m082.tip.calls
  posts[1].fn({}, { id = 1 })
  check(g.DB().measure.m082.tip.calls == before, "0.8.8(b): Post-Call nach 'aus' zählt nicht mehr")
  g.frame._scripts.OnEvent(g.frame, "CHAT_MSG_SAY", "x")
  check((g.DB().measure.m082.chat.CHAT_MSG_SAY or {}).n == nil, "0.8.8(b): Chat-Event nach 'aus' ignoriert")
  g.Measure.SetMode(true)
  check(#posts == 1, "0.8.8(b): erneutes 'an' hängt keinen zweiten Post-Call ein")
  g.Measure.SetMode(false)
  CHAT = {} SlashCmdList.THESPIKE("messen an")
  check(g.Measure.IsOn() and #CHAT == 1, "0.8.8(b): /spike messen an")
  check(not table.concat(dump(g.DB()), "|"):find("Messmodus", 1, true) and g.DB().measureMode == nil, "0.8.8(b): Schalter nicht gespeichert")
  SlashCmdList.THESPIKE("messen aus")
  check(not g.Measure.IsOn(), "0.8.8(b): /spike messen aus")
  local g2 = fresh()
  check(not g2.Measure.IsOn() and #posts == 1, "0.8.8(b): neue Sitzung startet wieder aus")
  CHAT = {} SlashCmdList.THESPIKE("messen quatsch")
  check(#CHAT == 1 and CHAT[1]:find("Nutzung", 1, true) and not g2.Measure.IsOn(), "0.8.8(b): falsches Argument -> Nutzung")
  -- (c) Fehler im Event-Handler: nichts nach außen, kein Chat, nur Log, gedrosselt
  local h = fresh()
  CHAT = {}
  h.On("BOOM88", function() error("kaputt88") end)
  local okAll = true
  for i = 1, 5 do okAll = okAll and pcall(h.frame._scripts.OnEvent, h.frame, "BOOM88") end
  check(okAll, "0.8.8(c): Handler-Fehler wirft nicht nach außen")
  check(#CHAT == 0, "0.8.8(c): kein Chat bei Handler-Fehler, waren " .. #CHAT)
  local n88 = 0 for _, e in ipairs(h.logRing) do if e.level == "ERROR" and e.text:find("kaputt88", 1, true) then n88 = n88 + 1 end end
  check(n88 == 1, "0.8.8(c): Fehler im Log, gedrosselt auf 1 Eintrag (hier " .. n88 .. ")")
  check(h.BuildReport():find("Fehler in BOOM88", 1, true), "0.8.8(c): letzter Fehler im Bericht")
  local ran = false
  h.On("BOOM89", function() error("a") end) h.On("BOOM89", function() ran = true end)
  h.frame._scripts.OnEvent(h.frame, "BOOM89")
  check(ran, "0.8.8(c): zweiter Handler läuft trotz Fehler im ersten")
  h.On("BOOM90", function() error(setmetatable({}, { __tostring = function() error("x") end })) end)
  check(pcall(h.frame._scripts.OnEvent, h.frame, "BOOM90"), "0.8.8(c): unlesbares Fehlerobjekt wirft nicht")
  local cm = fresh()
  cm.Comm.Tick = function() error("tick kaputt") end
  check(pcall(cm.Comm.frame._scripts.OnUpdate, cm.Comm.frame, 1), "0.8.8(c): OnUpdate-Fehler wirft nicht")
  -- (d) Einmischung im Standardbericht
  local r0 = fresh().BuildReport()
  local es = r0:match("== Einmischung ==\n(.-)\n\n==") or ""
  check(es:find("Registrierte Events (", 1, true) and es:find("GUILD_ROSTER_UPDATE", 1, true), "0.8.8(d): Event-Liste im Bericht")
  check(es:find("Hooks auf fremde Frames/Tooltips/Chat: keine", 1, true), "0.8.8(d): Hooks: keine")
  check(es:find("Messmodus: aus", 1, true), "0.8.8(d): Messmodus aus")
  check(not es:find("CHAT_MSG_CHANNEL", 1, true) and not es:find("CHAT_MSG_SAY", 1, true), "0.8.8(d): keine Chat-Events in der Liste")
  -- Quelltext der Kerndateien: keine Hooks/Filter/Target-/Mouseover-Events
  for _, f in ipairs({ "Core", "Comm", "Sync", "Scan", "Data", "Log", "Update", "Reagents", "Patchnotes" }) do
    local fh = assert(io.open(ROOT_DIR .. "/" .. f .. ".lua", "rb")) local t = fh:read("a") fh:close()
    check(not t:find("hooksecurefunc", 1, true) and not t:find("HookScript", 1, true) and not t:find("ChatFrame_AddMessageEventFilter", 1, true), "0.8.8(d): " .. f .. ".lua ohne Hooks/Filter")
    check(not t:find("UPDATE_MOUSEOVER_UNIT", 1, true) and not t:find("PLAYER_TARGET_CHANGED", 1, true) and not t:find("COMBAT_LOG", 1, true), "0.8.8(d): " .. f .. ".lua ohne Target-/Mouseover-/Kampflog-Events")
  end
  TooltipDataProcessor, Enum = nil, nil
end
