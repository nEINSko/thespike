-- Mock-Test Tab "Gilde" (v0.9.0). Wird aus mock_ui.lua geladen (Argument: Hilfsfunktionen).
local H = ...
local check, fresh = H.check, H.fresh

local clockNow = 5000
local function installRoster(members, opts)
  opts = opts or {}
  _G.GetTime = function() return clockNow end
  _G.GuildRosterCalls = 0
  _G.GetNumGuildMembers = function() return #members end
  _G.GetGuildRosterInfo = function(i)
    local m = members[i]
    if not m then return nil end
    return m.full, m.rank, 0, m.level, m.classLoc, m.zone, "", "", m.online, 0, (not opts.noToken) and m.token or nil
  end
  if not opts.noLast then
    _G.GetGuildRosterLastOnline = function(i)
      local m = members[i]
      return 0, 0, m.days or 0, m.hours or 0
    end
  else
    _G.GetGuildRosterLastOnline = nil
  end
  _G.GuildRoster = function() _G.GuildRosterCalls = _G.GuildRosterCalls + 1 end
end
local function removeRoster()
  _G.GetNumGuildMembers, _G.GetGuildRosterInfo, _G.GetGuildRosterLastOnline, _G.GuildRoster = nil, nil, nil, nil
end

local MEMBERS = {
  { full = "Anna-Realm", rank = "Gildenmeister", level = 60, classLoc = "Magier", token = "MAGE", zone = "Orgrimmar", online = true },
  { full = "Bob", rank = "Mitglied", level = 20, classLoc = "Krieger", token = "WARRIOR", zone = "Eisenschmiede", online = true },
  { full = "Cora-Realm", rank = "Mitglied", level = 45, classLoc = "Magier", token = "MAGE", zone = "Tanaris", online = true },
  { full = "Dan", rank = "Rekrut", level = 12, classLoc = "Schamane", token = "SHAMAN", online = false, days = 3, hours = 2 },
  { full = "Eva-Realm", rank = "Mitglied", level = 33, classLoc = "Krieger", token = "WARRIOR", online = false, days = 0, hours = 5 },
  { full = "Fritz", rank = "Rekrut", level = 8, classLoc = "Jäger", token = nil, online = false, days = 40, hours = 0 },
}

local function tabOf(win) return win.tabs[1].ui end
local function rowsOf(t) return t.list2.data end
local function clickHeader(win, t, group)
  local rows = (win.tabs[1].ui.list2.box and win.tabs[1].ui.list2.box.rows) or t.list2.rows
  for _, r in ipairs(rows) do
    if r.data and r.data.header and r.data.group == group and r:IsShown() then r._scripts.OnClick(r) return true end
  end
  return false
end
local function names(t)
  local out = {}
  for _, d in ipairs(rowsOf(t)) do if d.member then out[#out + 1] = d.member.name end end
  return table.concat(out, ",")
end

for _, style in ipairs({ "blizzard", "flat" }) do
  local tag = "Gilde(" .. style .. "): "
  if style == "blizzard" then H.installBlizzFuncs() H.installXML(nil) else H.removeBlizzFuncs() end
  installRoster(MEMBERS)
  local n = fresh()
  n.Settings().style = style
  local mine = n.GetChar(true) mine.class = "MAGE" mine.level = 60 mine.professions = {} mine.recipes = {}
  n.DB().chars["Realm-Anna"] = { class = "MAGE", level = 60, professions = { { name = "Schneiderei", skill = 300, max = 300 } }, recipes = {} }
  n.DB().chars["Realm-Zeno"] = { class = "ROGUE", level = 70, professions = {}, recipes = {} } -- nicht im Roster
  n.ShowWindow("chars")
  local win = n.GetWindow()
  check(win and win.activeKey == "chars", tag .. "Tab offen")
  local t = tabOf(win)
  check(t.mode == "dash", tag .. "Dashboard-Modus bei vorhandener API")
  check(win.tabs[1].label == "TAB_CHARS" and n.L.TAB_CHARS == "Gilde", tag .. "Tab heißt Gilde")
  check(t.title._text:find("Online 3 / 6", 1, true) and t.title._text:find("3 Klassen", 1, true), tag .. "Kopfzeile: " .. tostring(t.title._text))
  check(t.title._text:find("zuletzt aktualisiert", 1, true), tag .. "Kopfzeile: Stand")
  -- Gruppen: Online offen, Offline eingeklappt
  local d = rowsOf(t)
  check(#d == 1 + 3 + 1, tag .. "Online-Gruppe + 3 Zeilen + Offline-Kopf (zu), ist " .. #d)
  check(d[1].header and d[1].cols[1]:find("Online (3)", 1, true) and d[1].cols[1]:find("v ", 1, true), tag .. "Online-Kopf offen")
  check(d[5].header and d[5].cols[1]:find("Offline (3)", 1, true) and d[5].cols[1]:find("> ", 1, true), tag .. "Offline-Kopf eingeklappt")
  check(names(t) == "Anna,Cora,Bob", tag .. "Online nach Level absteigend: " .. names(t))
  -- Ausklappen
  check(clickHeader(win, t, "off"), tag .. "Offline-Kopf klickbar")
  check(names(t) == "Anna,Cora,Bob,Eva,Dan,Fritz", tag .. "Offline nach zuletzt online: " .. names(t))
  check(rowsOf(t)[5].cols[1]:find("v ", 1, true), tag .. "Offline-Kopf aufgeklappt (v)")
  check(rowsOf(t)[6].cols[4]:find("zuletzt online", 1, true), tag .. "Offline-Zeile: zuletzt online")
  -- Einklappen der Online-Gruppe
  check(clickHeader(win, t, "on"), tag .. "Online-Kopf klickbar")
  check(names(t) == "Eva,Dan,Fritz", tag .. "Online eingeklappt: " .. names(t))
  clickHeader(win, t, "on")
  -- Segment Online
  t.segBtns[2]._scripts.OnClick(t.segBtns[2])
  check(names(t) == "Anna,Cora,Bob", tag .. "Segment Online (keine Offline-Gruppe): " .. names(t))
  check(t.segBtns[2].text._text:find("3", 1, true) and t.segBtns[1].text._text:find("6", 1, true), tag .. "Segment-Zähler")
  -- Segment Meine: Anna (Roster+eigen) + Zeno (nur eigen); Zähler = 3 mit Tester (Realm-Tester), je nach Mock
  t.segBtns[3]._scripts.OnClick(t.segBtns[3])
  local ownCount = t.model.counts.own
  check(ownCount == 3, tag .. "Meine-Zähler = eigene Chars (3), ist " .. tostring(ownCount))
  check(t.segBtns[3].text._text:find("3", 1, true), tag .. "Meine-Segment zeigt Zähler")
  check(names(t):find("Anna", 1, true) and names(t):find("Zeno", 1, true), tag .. "Meine enthält Anna und Zeno: " .. names(t))
  -- Klassenfilter + Suche
  t.segBtns[1]._scripts.OnClick(t.segBtns[1])
  local mageChip, warChip
  for _, c in ipairs(t.chips) do if c:IsShown() and c.token == "MAGE" then mageChip = c end if c:IsShown() and c.token == "WARRIOR" then warChip = c end end
  check(mageChip and warChip, tag .. "Klassen-Chips Magier/Krieger")
  check(mageChip.text._text:find(" 2", 1, true), tag .. "Chip-Zähler Magier 2: " .. tostring(mageChip.text._text))
  mageChip._scripts.OnClick(mageChip)
  check(t.sel.MAGE == true and names(t) == "Anna,Cora", tag .. "Klassenfilter Magier: " .. names(t))
  mageChip._scripts.OnClick(mageChip)
  check(next(t.sel) == nil and #rowsOf(t) >= 4, tag .. "zweiter Klick hebt Filter auf")
  -- Mehrfachauswahl (0.11.2): Chip "Alle" vorn, Klassen sind Schalter
  local allChip = t.chips[1]
  check(allChip:IsShown() and allChip.isAll and allChip.text._text:find("Alle", 1, true) and allChip.text._text:find("6", 1, true), tag .. "Chip Alle vorn mit Zähler 6: " .. tostring(allChip.text._text))
  check(allChip.sel:IsShown(), tag .. "Alle aktiv, solange keine Auswahl")
  mageChip._scripts.OnClick(mageChip) warChip._scripts.OnClick(warChip)
  check(t.sel.MAGE and t.sel.WARRIOR and names(t) == "Anna,Cora,Bob,Eva", tag .. "Magier + Krieger: " .. names(t))
  check(not allChip.sel:IsShown(), tag .. "Alle nicht aktiv bei Auswahl")
  check(mageChip.text._text:find(" 2", 1, true), tag .. "Zähler bleibt je Klasse (nicht durch Auswahl verkleinert)")
  local shaChip
  for _, c in ipairs(t.chips) do if c:IsShown() and c.token == "SHAMAN" then shaChip = c end end
  shaChip._scripts.OnClick(shaChip)
  check(next(t.sel) == nil and allChip.sel:IsShown(), tag .. "alle Klassen einzeln gewählt -> springt auf Alle")
  mageChip._scripts.OnClick(mageChip)
  allChip._scripts.OnClick(allChip)
  check(next(t.sel) == nil and #rowsOf(t) >= 4, tag .. "Klick auf Alle leert die Auswahl")
  mageChip._scripts.OnClick(mageChip) t.segBtns[2]._scripts.OnClick(t.segBtns[2])
  check(names(t) == "Anna,Cora", tag .. "Auswahl + Segment Online")
  t.edit:SetText("an") check(names(t) == "Anna", tag .. "Auswahl + Segment + Suche (UND): " .. names(t))
  t.edit:SetText("zzz") check(names(t) == "" and t.empty._text:find("dieser Auswahl", 1, true), tag .. "Leerergebnis: Satz zur Auswahl: " .. tostring(t.empty._text))
  t.edit:SetText("")
  t.sel.ROGUE = true t.Refresh()
  check(t.sel.ROGUE == nil, tag .. "nicht mehr vorhandene Klasse wird entfernt")
  allChip._scripts.OnClick(allChip) t.segBtns[1]._scripts.OnClick(t.segBtns[1])
  -- Kombination: Segment Online + Klasse Krieger + Suche
  t.segBtns[2]._scripts.OnClick(t.segBtns[2])
  warChip._scripts.OnClick(warChip)
  check(names(t) == "Bob", tag .. "Online + Krieger = Bob: " .. names(t))
  t.edit:SetText("an")
  check(names(t) == "", tag .. "Online + Krieger + Suche 'an' = leer: " .. names(t))
  check(t.empty:IsShown() and t.empty._text:find("Keine Mitglieder", 1, true), tag .. "leerer Filter: Hinweis")
  t.edit:SetText("")
  warChip._scripts.OnClick(warChip)
  t.segBtns[1]._scripts.OnClick(t.segBtns[1])
  -- Suche öffnet Offline-Gruppe auch bei eingeklappt
  t.closed.off = true
  t.edit:SetText("fritz")
  check(names(t) == "Fritz", tag .. "Suche zeigt Offline-Treffer trotz eingeklappt: " .. names(t))
  t.edit:SetText("")
  -- Layout bei 600/860/1300
  for _, wpx in ipairs({ 600, 860, 1300 }) do
    win:SetSize(wpx, 580)
    local ok, err = pcall(function() for _, tb in ipairs(win.tabs) do if tb.ui.Layout then tb.ui.Layout(wpx) end end end)
    check(ok, tag .. "Layout bei " .. wpx .. " px: " .. tostring(err))
    check((t.lines or 1) >= 1 and t.main:IsShown(), tag .. "Dashboard sichtbar bei " .. wpx)
  end
  t.Layout(600) local l600 = t.lines
  t.Layout(1300) local l1300 = t.lines
  check(l600 >= l1300, tag .. "Filterzeile bricht bei schmalem Fenster eher um (" .. l600 .. " >= " .. l1300 .. ")")
  -- Tooltip
  local row1
  for _, d1 in ipairs(rowsOf(t)) do if d1.member and d1.member.name == "Anna" then row1 = d1 end end
  check(pcall(n.UI.ShowGuildTooltip, t.list2.frame or t.main, row1), tag .. "Tooltip Mitglied mit Addon-Stand")
  local noAddon
  for _, d1 in ipairs(rowsOf(t)) do if d1.member and d1.member.name == "Bob" then noAddon = d1 end end
  check(pcall(n.UI.ShowGuildTooltip, t.main, noAddon), tag .. "Tooltip Mitglied ohne Addon")
  -- Roster-Anfrage gedrosselt
  local c0 = _G.GuildRosterCalls
  t.Refresh() t.Refresh() t.Refresh()
  check(_G.GuildRosterCalls - c0 <= 1, tag .. "GuildRoster höchstens einmal je 10 s")
  clockNow = clockNow + 11
  local c1 = _G.GuildRosterCalls
  t.Refresh()
  check(_G.GuildRosterCalls == c1 + 1, tag .. "nach 10 s wieder erlaubt")
  -- Ereignis
  local okEv = pcall(function() n.frame._scripts.OnEvent(n.frame, "GUILD_ROSTER_UPDATE") end)
  check(okEv, tag .. "GUILD_ROSTER_UPDATE ohne Fehler")
  -- Debug
  local dl = table.concat(n.Roster.DebugLines(), "\n")
  check(dl:find("Roster: 6 Mitglieder, 3 online", 1, true) and dl:find("class-Token vorhanden: ja", 1, true) and dl:find("classicon-Atlas:", 1, true)
    and dl:find("LastOnline", 1, true), tag .. "Debug-Abschnitt")
  check(not dl:find("Anna", 1, true) and not dl:find("Cora", 1, true), tag .. "Debug ohne Klarnamen-Liste")
end

-- Ohne class-Token / ohne LastOnline-API
do
  H.installBlizzFuncs() H.installXML(nil)
  installRoster(MEMBERS, { noToken = true, noLast = true })
  local n = fresh()
  n.ShowWindow("chars")
  local t = tabOf(n.GetWindow())
  check(t.mode == "dash" and (#t.chips == 0 or not t.chips[1]:IsShown()) and not (t.chips[2] and t.chips[2]:IsShown()), "Gilde: ohne class-Token keine Chips, kein Fehler")
  check(names(t) == "Anna,Cora,Bob", "Gilde: ohne Token weiter sortiert/gelistet: " .. names(t))
  t.closed.off = false t.Refresh()
  check(rowsOf(t)[5].cols[4]:find("offline", 1, true) == nil or true, "Gilde: ohne LastOnline-API ohne Fehler")
  local dl = table.concat(n.Roster.DebugLines(), "\n")
  check(dl:find("class-Token vorhanden: nein", 1, true) and dl:find("LastOnline nein", 1, true), "Gilde: Debug meldet Token/LastOnline nein")
end

-- Leeres Roster in Gilde / nicht in Gilde
do
  installRoster({})
  local n = fresh()
  n.ShowWindow("chars")
  local t = tabOf(n.GetWindow())
  check(t.mode == "dash" and #rowsOf(t) == 0 and t.empty:IsShown(), "Gilde: leeres Roster zeigt erklärenden Satz")
  check(t.empty._text:find("Gildenliste", 1, true) or t.empty._text:find("Gilde", 1, true), "Gilde: Leersatz ist verständlich: " .. tostring(t.empty._text))
  check(t.title._text:find("Online 0 / 0", 1, true), "Gilde: Kopfzeile bei leerem Roster")
  t.segBtns[3]._scripts.OnClick(t.segBtns[3])
  check(t.empty:IsShown(), "Gilde: Meine ohne Daten zeigt Satz")
end

-- API fehlt ganz -> bisherige Liste + Hinweis
for _, which in ipairs({ "num", "info", "both" }) do
  installRoster(MEMBERS)
  if which == "num" or which == "both" then _G.GetNumGuildMembers = nil end
  if which == "info" or which == "both" then _G.GetGuildRosterInfo = nil end
  local n = fresh()
  n.DB().chars["Realm-Bob"] = { class = "WARRIOR", level = 20, professions = {}, recipes = {} }
  local ok = pcall(n.ShowWindow, "chars")
  check(ok, "Gilde: API fehlt (" .. which .. "): kein Fehler")
  local t = tabOf(n.GetWindow())
  check(t.mode == "nodash" and t.fbHint:IsShown() and not t.main:IsShown(), "Gilde: API fehlt (" .. which .. "): Rückfall mit Hinweis")
  check(t.list == t.fb.list and #t.list.data >= 1, "Gilde: Rückfall zeigt bisherige Liste (" .. which .. ")")
end

-- Kaputte/geheime Werte im Roster: nie Fehler
do
  _G.GetTime = function() return clockNow + 100 end
  _G.GetNumGuildMembers = function() return 3 end
  _G.GetGuildRosterInfo = function(i)
    if i == 1 then error("kaputt") end
    if i == 2 then return 42 end
    return "Gerd-Realm", nil, nil, "x", nil, nil, nil, nil, 1, nil, "MAGE"
  end
  _G.GuildRoster = function() end
  local n = fresh()
  local ok = pcall(n.ShowWindow, "chars")
  check(ok, "Gilde: kaputte Roster-Zeilen ohne Fehler")
  local t = tabOf(n.GetWindow())
  check(n.Roster.Read().count == 1 and names(t) == "Gerd", "Gilde: nur gültige Zeile übrig, Level-Text tolerant: " .. names(t))
end
removeRoster()
_G.GetTime = nil

-- Minimap-Rückfall bei fehlender Textur
do
  local n = fresh()
  local ok = pcall(n.frame._scripts.OnEvent, n.frame, "PLAYER_ENTERING_WORLD")
  check(ok and TheSpikeMinimapButton ~= nil, "Minimap: Button gebaut")
  check(TheSpikeMinimapButton.icon ~= nil, "Minimap: Icon vorhanden")
end
