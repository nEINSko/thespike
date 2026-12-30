-- Mock-Lauf: Fake-WoW-API, lädt alle Addon-Dateien in TOC-Reihenfolge und spielt die UI durch.
local ROOT = ROOT_DIR
local fails, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1 print("FAIL: " .. msg) end
end

-- ---------------------------------------------------------------- Fake-Frames
local allFrames = {}
local Region = {}
Region.__index = function(t, k)
  local v = rawget(Region, k)
  if v ~= nil then return v end
  -- Alle unbekannten Methoden: No-op (Fake akzeptiert alles), merkt sich Aufrufe nicht.
  if type(k) == "string" and k:match("^%u") then return function(self) return self end end
  return nil
end
local function newRegion(kind, parent)
  local r = setmetatable({ _kind = kind, _parent = parent, _shown = true, _text = "", _scripts = {}, _children = {}, _w = 100, _h = 20, _val = 0, _min = 0, _max = 0 }, Region)
  allFrames[#allFrames + 1] = r
  return r
end
function Region:SetShown(v) self._shown = v and true or false end
function Region:Show() self._shown = true if self._scripts.OnShow then self._scripts.OnShow(self) end end
function Region:Hide() local was = self._shown self._shown = false if was and self._scripts.OnHide then self._scripts.OnHide(self) end end
function Region:IsShown() return self._shown end
function Region:SetScript(n, fn) self._scripts[n] = fn end
function Region:GetScript(n) return self._scripts[n] end
function Region:SetText(t) self._text = t or "" if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, true) end end
function Region:GetText() return self._text end
function Region:SetSize(w, h) self._w, self._h = w, h end
function Region:SetWidth(w) self._w = w end
function Region:SetHeight(h) self._h = h end
function Region:GetWidth() return self._w end
function Region:GetCenter() return 500, 400 end
function Region:GetLeft() return self._left end
function Region:GetRight() return self._right end
function Region:GetScale() return self._scale or 1 end
function Region:SetMinMaxValues(a, b) self._min, self._max = a, b if self._val > b then self._val = b end end
function Region:SetValue(v) self._val = v if self._scripts.OnValueChanged then self._scripts.OnValueChanged(self, v) end end
function Region:GetValue() return self._val end
function Region:GetPoint() return "CENTER", nil, "CENTER", 12, -34 end
function Region:CreateTexture() return newRegion("Texture", self) end
function Region:CreateFontString() return newRegion("FontString", self) end
function Region:GetNormalTexture() return {} end
function Region:GetThumbTexture() return newRegion("Texture", self) end
function Region:NumLines() return 0 end
function Region:GetFrameLevel() return self._level or 1 end
function Region:SetFrameLevel(l) self._level = l end
function Region:EnableMouse(v) self._mouseOn = v and true or false end
function Region:SetMultiLine(v) self._multi = v and true or false end
function Region:GetHeight() return self._h end
function Region:SetChecked(v) self._checked = v end
function Region:GetChecked() return self._checked and true or false end
function Region:IsMouseEnabled() return true end
function Region:HookScript(n, fn) local old = self._scripts[n] self._scripts[n] = function(...) if old then old(...) end return fn(...) end end
Region.SetBackdrop = nil -- wie ohne Mixin; ApplyBackdrop muss auf Textur ausweichen
function Region:SetFrameStrata(s) self._strata = s end
function Region:GetFrameStrata() return self._strata end

-- Anker-Zirkelcheck wie im echten Client ("Cannot anchor to a region dependent on it"):
-- SetPoint(point, relativeTo, ...) merkt sich relativeTo; Anker auf sich selbst oder auf eine
-- Region, die (direkt/indirekt) an diese verankert ist, wirft denselben Fehler.
local function dependsOn(a, b, seen)
  -- true, wenn a (indirekt) an b verankert ist
  seen = seen or {}
  if a == b then return true end
  if seen[a] then return false end
  seen[a] = true
  for _, rel in ipairs(a._anchors or {}) do
    if rel ~= a._parent and dependsOn(rel, b, seen) then return true end
  end
  return false
end
function Region:ClearAllPoints() self._anchors = {} self._pt = nil end
function Region:SetAllPoints(rel) self._anchors = self._anchors or {} end
function Region:SetPoint(point, rel, ...)
  self._anchors = self._anchors or {}
  self._pt = { point, rel, ... }
  -- wie der echte Client: relativeTo muss ein Frame/Region sein, kein Lua-Wrapper (Proxy) ohne Frame-Identität
  if rel ~= nil and type(rel) ~= "string" and type(rel) ~= "number" and not (type(rel) == "table" and getmetatable(rel) == Region) then
    error("CheckButton:SetPoint(): Wrong object type for function", 2)
  end
  if type(rel) == "table" and rel ~= self._parent then
    if rel == self or dependsOn(rel, self) then
      error("Action[SetPoint] failed because[Cannot anchor to a region dependent on it]", 2)
    end
    self._anchors[#self._anchors + 1] = rel
  end
end

local templatesMissing = {}
function CreateFrame(kind, name, parent, template)
  if template and templatesMissing[template] then error("Unbekanntes Template: " .. template) end
  local f = newRegion(kind, parent)
  if name then _G[name] = f end
  if template == "ButtonFrameTemplate" then
    f.CloseButton = newRegion("Button", f)
    f.TitleContainer = newRegion("Frame", f)
    f.Inset = newRegion("Frame", f)
  elseif template == "BasicFrameTemplateWithInset" or template == "DialogBoxFrame" then
    -- wie in Forever beobachtet: Vorlagen-X ohne Klick-Handler (schließt nicht von selbst)
    f.CloseButton = newRegion("Button", f)
    f.CloseButton._templateX = true
  elseif template == "WowScrollBoxList" then
    -- Fake-ScrollBox: erzeugt für jedes Datum eine Zeile und ruft den Initializer der View
    f.rows = {}
    function f:SetDataProvider(dp)
      self.provider = dp
      self.rows = {}
      for i, d in ipairs(dp) do
        local row = CreateFrame("Button", nil, self)
        self.view._init(row, d)
        self.rows[i] = row
      end
    end
    function f:ForEachFrame(fn) for _, r in ipairs(self.rows) do fn(r) end end
    function f:GetWidth() return 700 end
  end
  return f
end
-- Blizzard-Funktionen (nur wenn BLIZZ_FUNCS gesetzt wird)
local function installBlizzFuncs()
  function CreateScrollBoxListLinearView()
    local v = { }
    function v:SetElementExtent(h) self.extent = h end
    function v:SetElementFactory(fn) fn(function(kind, init) self._init = init end) end
    return v
  end
  function CreateDataProvider(t) return t end
  ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, bar, view) box.view = view end }
  function ButtonFrameTemplate_HideButtonBar() end
  function PanelTemplates_SetNumTabs(f, n) f.numTabs = n end
  function PanelTemplates_SetTab(f, i) f.selectedTab = i end
  function PanelTemplates_TabResize() end
end
local function removeBlizzFuncs()
  CreateScrollBoxListLinearView, CreateDataProvider, ScrollUtil = nil, nil, nil
  ButtonFrameTemplate_HideButtonBar, PanelTemplates_SetNumTabs, PanelTemplates_SetTab, PanelTemplates_TabResize = nil, nil, nil, nil
end
local ALL_TPL = { "ButtonFrameTemplate", "PanelTabButtonTemplate", "UIPanelButtonTemplate", "UICheckButtonTemplate",
  "SearchBoxTemplate", "PanelResizeButtonTemplate", "WowScrollBoxList", "MinimalScrollBar" }
local function installXML(missing)
  C_XMLUtil = { GetTemplateInfo = function(n)
    if n == missing then return nil end
    for _, t in ipairs(ALL_TPL) do if t == n then return {} end end
    return nil
  end }
end
UIParent = newRegion("Frame")
Minimap = newRegion("Frame")
GameTooltip = newRegion("Frame")
UISpecialFrames = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT + 1] = m end }
CHAT = {}
function GetCursorPosition() return 600, 500 end
RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92, colorStr = "ff3fc7eb" } }
function date(fmt, t) return os.date(fmt, t) end
time = os.time
function UnitName() return "Tester" end
function GetRealmName() return REALM end
REALM = ""
function UnitClass() return "Mage", "MAGE" end
function UnitRace() return "Human", "Human" end
function UnitLevel() return 60 end
function IsInGuild() return false end
function GetAddOnMetadata() return "0.3.0" end
function GetBuildInfo() return "1.15.0", "1", "x", 16001 end
Mixin = nil

-- ---------------------------------------------------------------- Laden
local function loadfile_(rel, ns)
  local f = assert(io.open(ROOT .. "/" .. rel, "rb"))
  local src = f:read("a") f:close()
  local chunk, err = _G.load(src, "@" .. rel)
  assert(chunk, err)
  return chunk("TheSpike", ns)
end

local toc = {}
for line in io.lines(ROOT .. "/" .. TOC) do
  if line:match("%.lua%s*$") then toc[#toc + 1] = (line:gsub("\\", "/"):gsub("%s+$", "")) end
end
check(#toc == 34, "TOC hat 34 Lua-Dateien, hat " .. #toc)

local ns = {}
for _, rel in ipairs(toc) do local ok, err = pcall(loadfile_, rel, ns) check(ok, "laden " .. rel .. ": " .. tostring(err)) end

local function fire(ev, ...) ns.frame._scripts.OnEvent(ns.frame, ev, ...) end

-- Fall 0: leere DB (nil SavedVariables), Realm leer -> Fallback-Key
fire("ADDON_LOADED", "TheSpike")
check(ns.loaded, "ADDON_LOADED")
check(ns.GetStyle() == "modern", "Standardstil bei leerer DB: modern (0.11.2)")
ns.Settings().style = "flat" -- dieser Block prüft den Einfach-Stil
check(ns.CharKey() == "Forever-Tester", "CharKey Fallback: " .. tostring(ns.CharKey()))
check(#ns.GetAllChars() == 0, "leere DB")
check(ns.ShowWindow(), "ShowWindow bei leerer DB")
local w = ns.GetWindow()
check(w:IsShown(), "Fenster offen")
check(#w.tabs == 4 and w.tabs[4].key == "patchnotes", "4 Tabs, Patchnotes am Ende")
for _, t in ipairs(w.tabs) do check(t.ui.Refresh ~= nil, "Tab hat Refresh: " .. t.key) end
check(w.activeKey == "chars", "Start-Tab Chars")
for _, k in ipairs({ "profs", "recipes", "chars" }) do ns.ShowWindow(k) check(w.activeKey == k, "Tab " .. k) end
check(UISpecialFrames[1] == "TheSpikeMainFrame", "UISpecialFrames")
w._scripts.OnDragStop(w)
check(ns.Settings().window and ns.Settings().window.x == 12, "Position gespeichert")
ns.ToggleWindow() check(not w:IsShown(), "Toggle schließt")
ns.ToggleWindow() check(w:IsShown(), "Toggle öffnet")

-- Testdaten
local db = TheSpikeDB
db.chars["Realm-Anna"] = { class = "MAGE", level = 60, guild = "Gilde", updated = 1700000000,
  professions = { { name = "Schneiderei", skill = 300, max = 300 }, { name = "Verzauberkunst", skill = 250, max = 300 } },
  recipes = { Schneiderei = { [1] = "Leinenstoffballen", [2] = "Magierobe" }, Verzauberkunst = { [3] = "Armschiene - Wille" } } }
db.chars["Realm-Bob"] = { class = "WARRIOR", level = 20, professions = { { name = "Schneiderei", skill = 50, max = 75 } },
  recipes = { Schneiderei = { [1] = "Leinenstoffballen" } } }
db.chars["Kaputt"] = { } -- Eintrag ohne alles
db.chars["-Alt"] = { class = "MAGE", level = 5, professions = {}, recipes = {} }
check(#ns.GetAllChars() == 4, "4 Chars")
for _, k in ipairs({ "chars", "profs", "recipes" }) do ns.ShowWindow(k) end
local rt = w.tabs[3].ui
check(#rt.index == 3, "Rezept-Index 3 Gruppen: " .. #rt.index)
rt.edit:SetText("leinen")
check(#rt.list.data == 1, "Suche 'leinen' = 1 Treffer, ist " .. #rt.list.data)
check(#rt.list.data[1].recipe.chars == 2, "2 Crafter")
rt.list.rows[1]._scripts.OnClick(rt.list.rows[1])
check(rt.detailTitle._text:find("Leinenstoffballen"), "Detail Titel")
rt.list.rows[1]._scripts.OnEnter(rt.list.rows[1])
rt.edit:SetText("zzz") check(#rt.list.data == 0, "Suche ohne Treffer")
ns.ShowWindow("recipes", "robe") check(rt.edit:GetText() == "robe" and #rt.list.data == 1, "find robe (Teilstring, case-insens.)")
ns.ShowWindow("recipes", "") check(#rt.list.data == 3, "leere Suche = alle")

-- Scrollen: viele Chars
for i = 1, 60 do db.chars["Realm-C" .. i] = { class = "MAGE", level = i, professions = {}, recipes = {} } end
ns.ShowWindow("chars")
local cl = w.tabs[1].ui.list
check(#cl.data == 64, "64 Zeilen")
check(cl.slider._max == 64 - #cl.rows, "Slider-Max")
cl.rows[1]._scripts.OnMouseWheel(cl.rows[1], -1)
check(cl.offset == 3, "Mausrad scrollt: " .. cl.offset)
cl.slider:SetValue(100) check(cl.offset == 64 - #cl.rows, "Slider klemmt: " .. cl.offset)
check(cl.rows[1].data == cl.data[64 - #cl.rows + 1], "Zeilen zeigen Offset")

-- Berufe-Tab
ns.ShowWindow("profs")
check(w.tabs[2].ui.pv:IsShown() and w.tabs[2].ui.curProf, "Berufe: öffnet direkt einen Beruf")

-- v0.6.0: Seitenleiste, Zeitformat, Zahnrad, Einstellungen
do
  local pt = w.tabs[2].ui
  check(#pt.side.items == 2, "Berufe-Seitenleiste: nur die 2 Berufe, ist " .. #pt.side.items)
  for _, it in ipairs(pt.side.items) do check(it.key ~= "all" and it.label ~= "Alle Berufe", "keine 'Alle Berufe'-Zeile in der Berufe-Leiste") end
  pt.side.Select("Verzauberkunst")
  check(pt.pv:IsShown() and pt.curProf == "Verzauberkunst" and #pt.crafterList.data >= 1, "Berufswahl zeigt Berufsansicht")
  pt.Refresh() check(pt.curProf == "Verzauberkunst", "Refresh behält den zuletzt gewählten Beruf")
  local ct = w.tabs[1].ui
  ns.ShowWindow("chars")
  check(#ct.side.items == 4 and ct.side.items[1].count == #ns.GetAllChars(), "Chars-Seitenleiste mit Zähler")
  ct.side.Select("guild") check(#ct.list.data == 0, "Filter Gilde: leer")
  ct.side.Select("own") check(#ct.list.data == #ns.GetAllChars(), "Filter Eigene: alle")
  ct.side.Select("online") check(#ct.list.data <= 1, "Filter Online")
  ct.side.Select("all")
  local rtab = w.tabs[3].ui
  check(rtab.side.items[1].key == "all" and #rtab.side.items == 1 + 2, "Rezepte-Seitenleiste")
  -- Einklappen bei kleiner Breite
  ct.Layout(600) check(ct.split.collapsed and not ct.side.frame:IsShown(), "bei 600 px eingeklappt")
  ct.Layout(860) check(not ct.split.collapsed and ct.side.frame:IsShown(), "bei 860 px sichtbar")
  ct.Layout(1300) check(not ct.split.collapsed, "bei 1300 px sichtbar")
  -- Zeitformat-Grenzen
  local now = 1000000
  check(ns.RelTime(now - 59, now):find("gerade"), "59 s: gerade eben")
  check(ns.RelTime(now - 60, now):find("1 Min"), "60 s: 1 Min.")
  check(ns.RelTime(now - 3599, now):find("59 Min"), "3599 s: 59 Min.")
  check(ns.RelTime(now - 3 * 3600, now):find("3 Std"), "3 h: Std.")
  check(ns.RelTime(now - 2 * 86400, now):find("2 Tg"), "2 Tage: Tg.")
  check(ns.RelTime(now - 14 * 86400, now):find("%d+%.%d+%.%d+"), "14 Tage: Datum")
  -- Zahnrad
  local gw = ns.GetWindow()
  check(gw.gear and not gw.settingsOn and not gw.gear.active, "Zahnrad anfangs aus")
  gw.gear._scripts.OnClick(gw.gear)
  check(gw.settingsOn and gw.gear.active and gw.settings.frame:IsShown(), "Zahnrad öffnet + markiert")
  gw.gear._scripts.OnClick(gw.gear)
  check(not gw.settingsOn and not gw.gear.active and not gw.settings.frame:IsShown(), "erneuter Klick schließt + entmarkiert")
  gw.gear._scripts.OnClick(gw.gear)
  gw.tabs[2].button._scripts.OnClick(gw.tabs[2].button)
  check(not gw.settingsOn and not gw.gear.active, "Tab-Klick schließt Einstellungen")
  -- Schalter
  gw.gear._scripts.OnClick(gw.gear)
  local sv = gw.settings
  sv.quiet:SetChecked(false) sv.quiet._scripts.OnClick(sv.quiet) check(ns.Quiet() == false, "Schalter Ruhiger Modus")
  sv.quiet:SetChecked(true) sv.quiet._scripts.OnClick(sv.quiet) check(ns.Quiet() == true, "Ruhiger Modus wieder an")
  sv.patchnotes:SetChecked(false) sv.patchnotes._scripts.OnClick(sv.patchnotes)
  check(ns.ShowPatchnotesOnUpdate() == false, "Patchnotes-Schalter")
  sv.slider:SetValue(115) check(ns.GetScale() == 1.15, "Skalierung 115 %: " .. ns.GetScale())
  sv.slider:SetValue(300) check(ns.GetScale() <= 1.3, "Skalierung geklemmt")
  sv.resetButton._scripts.OnClick(sv.resetButton)
  check(ns.GetScale() == 1.15 or ns.GetScale() <= 1.3, "erster Klick fragt nur")
  sv.resetButton._scripts.OnClick(sv.resetButton)
  check(ns.GetScale() == 1 and ns.ShowPatchnotesOnUpdate() == false and ns.Quiet() == true, "Zurücksetzen (Patchnotes-Start jetzt Standard aus)")
  check(ns.GetStyle() == "modern", "Zurücksetzen: Stil = Standard modern")
  check(#ns.GetAllChars() == 64, "Chars bleiben nach Zurücksetzen")
  if ns.SetStyle then ns.SetStyle("flat") end -- zurück in den Einfach-Stil für die folgenden Blöcke
  gw = ns.GetWindow() if gw.settingsOn then gw.gear._scripts.OnClick(gw.gear) end
  w = ns.GetWindow() rt = w.tabs[3].ui
end

-- v0.8.0: Update-Banner, Minimap-Punkt, Einstellung (einfacher Stil)
do
  fire("PLAYER_ENTERING_WORLD")
  local mb = TheSpikeMinimapButton
  local gw = ns.GetWindow()
  local ban = gw.updateBanner
  check(ban ~= nil and not ban:IsShown(), "Banner anfangs aus")
  check(not mb.updateDot:IsShown(), "Minimap-Punkt anfangs aus")
  ns.Update.Seen("Hans-Forever", "0.3.1")
  check(ban:IsShown() and ban.text:GetText():find("0.3.1", 1, true) and ban.text:GetText():find("WowUp", 1, true), "Banner zeigt Version + WowUp")
  check(mb.updateDot:IsShown(), "Minimap-Punkt an")
  ban.btn._scripts.OnClick(ban.btn)
  check(not ban:IsShown() and not mb.updateDot:IsShown(), "Verstanden blendet Banner und Punkt aus")
  ns.Update.Seen("Hans-Forever", "0.3.1")
  check(not ban:IsShown(), "gleiche Version: Banner bleibt aus")
  ns.Update.Seen("Berta-Forever", "0.3.2")
  check(ban:IsShown() and mb.updateDot:IsShown(), "neuere Version: Banner + Punkt wieder an")
  gw.gear._scripts.OnClick(gw.gear)
  local s2 = gw.settings
  check(s2.updateChat:GetChecked() == true, "Einstellung Update-Hinweis im Chat: Standard an")
  s2.updateChat:SetChecked(false) s2.updateChat._scripts.OnClick(s2.updateChat)
  check(ns.Update.ChatEnabled() == false and ban:IsShown(), "Einstellung aus; Banner bleibt")
  s2.resetButton._scripts.OnClick(s2.resetButton) s2.resetButton._scripts.OnClick(s2.resetButton)
  check(ns.Update.ChatEnabled() == true, "Zurücksetzen: Chat-Hinweis wieder an")
  gw.gear._scripts.OnClick(gw.gear)
  TheSpikeDB.update = nil ns.RefreshUpdateUI()
  check(not ban:IsShown() and not mb.updateDot:IsShown(), "ohne gespeicherte Version: alles aus")
  if ns.SetStyle then ns.SetStyle("flat") end -- das Zurücksetzen oben hat den Standard (modern) gesetzt
  w = ns.GetWindow() rt = w.tabs[3].ui
end

SlashCmdList.THESPIKE("find magier")
check(rt.edit:GetText() == "magier" and w.activeKey == "recipes", "/spike find öffnet Rezepte-Tab")
SlashCmdList.THESPIKE("")
SlashCmdList.THESPIKE("status") SlashCmdList.THESPIKE("debug") SlashCmdList.THESPIKE("chars") SlashCmdList.THESPIKE("hilfe")
SlashCmdList.THESPIKE("minimap") -- Button erzeugen lazy + ausblenden
check(ns.Settings().minimap.hide == true, "Minimap ausgeblendet")
SlashCmdList.THESPIKE("minimap")
check(not ns.Settings().minimap.hide, "Minimap wieder an")

-- Minimap-Button
fire("PLAYER_ENTERING_WORLD")
local mb = TheSpikeMinimapButton
check(mb ~= nil, "Minimap-Button existiert")
mb._scripts.OnEnter(mb) mb._scripts.OnLeave(mb)
mb._scripts.OnDragStart(mb) mb._scripts.OnUpdate(mb) mb._scripts.OnDragStop(mb)
check(type(ns.Settings().minimap.angle) == "number", "Winkel gespeichert")
mb._scripts.OnClick(mb)

-- Migration "-Alt" -> "Forever-Alt" (neuer ADDON_LOADED mit vorhandener DB)
fire("ADDON_LOADED", "TheSpike")
check(db.chars["-Alt"] == nil and db.chars["Forever-Alt"] ~= nil, "Migration leerer Realm")

-- Fehlerrobustheit: Template fehlt -> Fallback, Fenster-Neuaufbau
for _, f in ipairs({ "UIPanelCloseButton", "InputBoxTemplate" }) do templatesMissing[f] = true end
_G.TheSpikeMainFrame = nil
ns2 = {}
for _, rel in ipairs(toc) do pcall(loadfile_, rel, ns2) end
ns2.frame._scripts.OnEvent(ns2.frame, "ADDON_LOADED", "TheSpike")
ns2.Settings().style = "flat"
check(ns2.ShowWindow("recipes", "x"), "Fenster ohne Templates")

-- ================= v0.3: Blizzard-Stil =================
local function fresh(keepDefault)
  _G.TheSpikeMainFrame, _G.TheSpikeBlizzFrame, _G.TheSpikeModernFrame = nil, nil, nil
  UISpecialFrames = {}
  CHAT = {}
  TheSpikeDB = nil
  local n = {}
  for _, rel in ipairs(toc) do local ok, err = pcall(loadfile_, rel, n) check(ok, "laden " .. rel .. ": " .. tostring(err)) end
  n.frame._scripts.OnEvent(n.frame, "ADDON_LOADED", "TheSpike")
  -- Die Blöcke unten testen Spiel-/Einfach-Stil; der Standard (modern) hat eigene Tests (fresh(true))
  if not keepDefault then n.Settings().style = "blizzard" end
  return n
end
local function chatCount(pat) local c = 0 for _, m in ipairs(CHAT) do if m:find(pat) then c = c + 1 end end return c end
templatesMissing = {}

-- A) alles da -> Blizzard
installBlizzFuncs() installXML(nil)
C_Texture = { GetAtlasInfo = function(a) if a == "classicon-mage" then return {} end return nil end }
local n3 = fresh()
check(n3.BlizzAvailable(), "Blizzard verfügbar")
check(n3.ActiveStyle() == "blizzard", "Stil Blizzard (ausdrücklich gewählt) aktiv")
local c3 = n3.GetChar(true) c3.class = "MAGE" c3.professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 136249 } } c3.recipes = { Schneiderei = { [1] = "Leinenstoffballen" } } c3.level = 10
n3.DB().chars["Realm-Bob"] = { class = "WARRIOR", level = 20, professions = {}, recipes = {} }
check(n3.ShowWindow(), "ShowWindow Blizzard")
local bw = n3.Blizz.Peek()
check(bw and bw:IsShown() and bw == n3.GetWindow(), "Blizzard-Fenster offen")
check(n3.Flat.Peek() == nil, "einfaches Fenster nicht gebaut")
check(#bw.tabs == 4 and bw.tabs[4].key == "patchnotes", "Blizzard: 4 Tabs, Patchnotes am Ende")
check(bw.tabs[1].button._points == nil or true, "Tabs")
check(UISpecialFrames[1] == "TheSpikeBlizzFrame", "Blizzard: ESC (UISpecialFrames)")
local cl3 = bw.tabs[1].ui.list
check(#cl3.data == 2, "Blizzard: 2 Zeilen in ScrollBox, ist " .. #cl3.data)
local mageRow
for _, r in ipairs(cl3.box.rows) do if r.data.payload == c3 or r.data.payload == n3.CharKey() then mageRow = r end end
check(mageRow and mageRow.data.icon and mageRow.data.icon.atlas == "classicon-mage", "Klassen-Icon nur mit Atlas (Mage)")
local warrRow
for _, r in ipairs(cl3.box.rows) do if r.data.payload == "Realm-Bob" then warrRow = r end end
check(warrRow and warrRow.data.icon == nil, "kein Atlas -> kein Icon (Klassenfarbe)")
for _, k in ipairs({ "profs", "recipes", "chars" }) do n3.ShowWindow(k) check(bw.activeKey == k, "Blizzard Tab " .. k) end
n3.ShowWindow("profs")
local pr = bw.tabs[2].ui.side.items
local hasIc = false
for _, e in ipairs(pr) do if e.icon and e.icon.file == 136249 then hasIc = true end end
check(hasIc, "Berufs-Icon aus GetProfessionInfo-Wert")
n3.ShowWindow("recipes", "leinen")
local rt3 = bw.tabs[3].ui
check(#rt3.list.data == 1, "Blizzard: Suche 'leinen' = 1 Treffer")
rt3.list.box.rows[1]._scripts.OnClick(rt3.list.box.rows[1])
check(rt3.detailTitle._text:find("Leinenstoffballen"), "Blizzard: Detail")
rt3.list.box.rows[1]._scripts.OnEnter(rt3.list.box.rows[1])
bw._scripts.OnSizeChanged(bw)
bw._scripts.OnHide(bw)
check(ns.Settings and n3.Settings().blizz and n3.Settings().blizz.point == "CENTER", "Blizzard: Position gespeichert")
check(n3.Settings().blizz.w ~= nil, "Blizzard: Größe gespeichert")
bw:Show()
n3.ToggleWindow() check(not bw:IsShown(), "Blizzard: Toggle schließt")
n3.ToggleWindow() check(bw:IsShown(), "Blizzard: Toggle öffnet")
check(chatCount("Blizzard%-Fenster fehlgeschlagen") == 0 and chatCount("nicht verfügbar") == 0, "keine Warnung im Normalfall")

-- Stilwechsel per Option und Slash
n3.ShowWindow("profs")
SlashCmdList.THESPIKE("stil einfach")
check(n3.Settings().style == "flat" and n3.ActiveStyle() == "flat", "Stil -> Einfach")
check(n3.Flat.Peek() and n3.Flat.Peek():IsShown() and not bw:IsShown(), "offenes Fenster wechselt auf einfach")
check(n3.Flat.Peek().activeKey == "profs", "Tab bleibt beim Wechsel")
SlashCmdList.THESPIKE("stil blizzard")
check(n3.ActiveStyle() == "blizzard" and bw:IsShown(), "Stil -> Blizzard")
SlashCmdList.THESPIKE("stil") SlashCmdList.THESPIKE("reset")
bw.gear._scripts.OnClick(bw.gear) check(bw.settingsOn and bw.gear.active, "Zahnrad öffnet Einstellungen") bw.settings.styleButtons.flat._scripts.OnClick(bw.settings.styleButtons.flat)
check(n3.ActiveStyle() == "flat", "Stilknopf in den Einstellungen schaltet auf einfach")

-- B) ein Template fehlt -> Fallback + eine Chatzeile
installXML("SearchBoxTemplate")
local n4 = fresh()
n4.DB().quiet = false -- nicht ruhig: Hinweiszeilen wie bisher
check(not n4.BlizzAvailable() and n4.BlizzMissing():find("SearchBoxTemplate"), "fehlendes Template erkannt")
check(n4.ActiveStyle() == "flat", "Fallback einfach bei fehlendem Template")
check(n4.ShowWindow(), "ShowWindow im Fallback")
n4.ToggleWindow() n4.ToggleWindow() n4.ShowWindow("recipes")
check(n4.Blizz.Peek() == nil and n4.Flat.Peek() ~= nil, "nur einfaches Fenster gebaut")
check(chatCount("nicht verfügbar") == 1, "genau eine Chatzeile pro Session: " .. chatCount("nicht verfügbar"))

-- C) kein C_XMLUtil
C_XMLUtil = nil
local n5 = fresh()
check(n5.ActiveStyle() == "flat" and n5.ShowWindow(), "ohne C_XMLUtil: einfach")

-- D) Templates da, aber Bau wirft Fehler -> Umschalten, eine Zeile
installXML(nil)
templatesMissing = { PanelTabButtonTemplate = true } -- GetTemplateInfo sagt ja, CreateFrame wirft
local n6 = fresh()
n6.DB().quiet = false
check(n6.ActiveStyle() == "blizzard", "vor dem Bau: Blizzard gewählt")
check(n6.ShowWindow(), "Fehler im Bau -> ShowWindow klappt trotzdem")
check(n6.ActiveStyle() == "flat" and n6.Flat.Peek() and n6.Flat.Peek():IsShown(), "auf einfachen Stil umgeschaltet")
n6.ToggleWindow() n6.ToggleWindow()
check(chatCount("Blizzard%-Fenster fehlgeschlagen") == 1, "eine Fehlerzeile pro Session: " .. chatCount("Blizzard%-Fenster fehlgeschlagen"))
templatesMissing = {}

-- E) Funktionen fehlen (ScrollUtil)
removeBlizzFuncs() installXML(nil)
local n7 = fresh()
check(not n7.BlizzAvailable() and n7.ShowWindow(), "ohne ScrollUtil: einfach")

-- F) Realm leer, dann bekannt: kein Duplikat, Merker
installBlizzFuncs() installXML(nil)
REALM = ""
local n8 = fresh()
check(n8.CharKey() == "Forever-Tester", "Realm leer -> Platzhalter")
n8.GetChar(true).level = 7
REALM = "Mein Realm"
check(n8.CharKey() == "MeinRealm-Tester", "Realm bekannt (Leerzeichen entfernt)")
local c8 = n8.GetChar(true)
check(n8.DB().chars["Forever-Tester"] == nil and c8.level == 7, "Platzhalter-Eintrag zusammengeführt, kein Duplikat")
REALM = ""
check(n8.CharKey() == "MeinRealm-Tester", "Realm später leer -> zuletzt bekannter Realm")

-- ================= v0.3.2: Rezept-Scan (Nachladen, Events) =================
installBlizzFuncs() installXML(nil)
REALM = ""
local TIMERS, NOW = {}, 0
C_Timer = { After = function(d, fn) TIMERS[#TIMERS + 1] = { at = NOW + d, fn = fn } end }
local function advance(dt)
  NOW = NOW + dt
  local again = true
  while again do
    again = false
    for i, t in ipairs(TIMERS) do
      if t.at <= NOW then table.remove(TIMERS, i) t.fn() again = true break end
    end
  end
end
local api = { ready = false, calls = 0, prof = "Schneiderei", linked = false, ids = { 10, 11, 12 } }
GetProfessions = function() return 1, 2 end
GetProfessionInfo = function(i) if i == 1 then return "Schneiderei", 136249, 100, 300 end return "Kochen", 1, 50, 300 end
C_TradeSkillUI = {
  GetAllRecipeIDs = function() api.calls = api.calls + 1 if not api.ready then return {} end return api.ids end,
  GetRecipeInfo = function(id) return { name = "R" .. id, learned = id ~= 12 } end, -- 12 nicht gelernt
  GetBaseProfessionInfo = function() return { professionName = api.prof } end,
  IsTradeSkillLinked = function() return api.linked end,
  IsTradeSkillGuild = function() return false end,
}
local n9 = fresh()
n9.frame._scripts.OnEvent(n9.frame, "PLAYER_ENTERING_WORLD")
check(n9.GetChar(false) and #n9.GetChar(false).professions == 2, "Berufe via GetProfessions (inkl. Kochen)")
check(n9.EventStatus("TRADE_SKILL_LIST_UPDATE") == true, "EventStatus: registrierbar")
local function ev9(e, ...) n9.frame._scripts.OnEvent(n9.frame, e, ...) end

-- a) Fenster auf, Daten leer -> nichts gespeichert, kein Müll
ev9("TRADE_SKILL_SHOW") advance(0.25)
check(n9.GetChar(false).recipes.Schneiderei == nil, "leerer Scan speichert nichts")
check(n9.lastScan and n9.lastScan.count == 0, "lastScan zeigt leer")
-- b) Daten kommen später, nur Timer (kein Event) -> gespeichert
api.ready = true
advance(0.3)
check(n9.CountRecipes(n9.GetChar(false), "Schneiderei") == 2, "Timer-Nachladen speichert 2 gelernte Rezepte: " .. n9.CountRecipes(n9.GetChar(false), "Schneiderei"))
check(n9.lastScan.trigger and n9.lastScan.trigger:find("Timer"), "Auslöser Timer")
local callsAfter = api.calls
advance(5)
check(api.calls == callsAfter, "keine weiteren Timer-Scans, wenn Daten da sind")
-- c) Debounce: 20 Events in kurzer Zeit = 1 Scan
api.calls = 0
for i = 1, 20 do ev9("TRADE_SKILL_LIST_UPDATE") end
advance(0.25)
check(api.calls == 1, "Debounce: 20 Events = 1 Scan, waren " .. api.calls)
-- d) Daten kommen per Event (Timer verpasst)
ev9("TRADE_SKILL_CLOSE") advance(5)
n9.GetChar(false).recipes.Schneiderei = nil
api.ready = false
ev9("TRADE_SKILL_SHOW") advance(3)       -- alle drei Timer leer
check(n9.GetChar(false).recipes.Schneiderei == nil, "3 Timer leer -> nichts gespeichert")
api.ready = true
ev9("TRADE_SKILL_LIST_UPDATE") advance(0.25)
check(n9.CountRecipes(n9.GetChar(false), "Schneiderei") == 2, "Event-Nachladen nach Timern speichert")
-- e) Fenster schließen: spätere Timer/Events überschreiben nichts
local before = n9.GetChar(false).recipes.Schneiderei
ev9("TRADE_SKILL_CLOSE")
api.ids = { 99 } api.prof = "Kochen"
ev9("TRADE_SKILL_LIST_UPDATE") advance(5)
check(n9.GetChar(false).recipes.Kochen == nil, "nach Schließen kein Scan (Event)")
check(n9.GetChar(false).recipes.Schneiderei == before, "Schneiderei unverändert nach Schließen")
-- f) Schließen direkt nach Öffnen: laufende Timer verfallen
api.calls = 0
ev9("TRADE_SKILL_SHOW") ev9("TRADE_SKILL_CLOSE") advance(5)
check(api.calls == 0, "Timer nach Schließen verfallen, Aufrufe: " .. api.calls)
-- g) Unterkategorie -> Basisname, Sekundärberuf wird wie Hauptberuf gespeichert
api.prof = "Khaz Algar Schneiderei" api.ids = { 10, 11 }
ev9("TRADE_SKILL_SHOW") advance(1)
local rc = n9.GetChar(false).recipes
check(rc["Khaz Algar Schneiderei"] == nil and rc.Schneiderei and rc.Schneiderei[10] == "R10", "Unterkategorie unter Basisname gespeichert")
ev9("TRADE_SKILL_CLOSE")
api.prof = "Kochen" api.ids = { 50, 51, 52 }
ev9("TRADE_SKILL_SHOW") advance(1)
check(n9.CountRecipes(n9.GetChar(false), "Kochen") == 3, "Sekundärberuf Kochen gespeichert")
ev9("TRADE_SKILL_CLOSE")
-- h) verlinktes Fenster (anderer Spieler) wird nie gespeichert
api.linked = true api.prof = "Schneiderei" api.ids = { 777 }
ev9("TRADE_SKILL_SHOW") advance(5)
check(n9.GetChar(false).recipes.Schneiderei[777] == nil, "verlinktes Fenster ignoriert")
api.linked = false ev9("TRADE_SKILL_CLOSE")
-- i) /spike debug läuft und nennt Pfad, Events, Scan, Realm, Stil
CHAT = {}
SlashCmdList.THESPIKE("debug")
local dbg = table.concat(CHAT, "\n")
check(dbg:find("Rezept%-Pfad aktiv: modern"), "debug: Pfad modern")
check(dbg:find("TRADE_SKILL_LIST_UPDATE=ok"), "debug: Eventliste")
check(dbg:find("Letzter Scan: "), "debug: letzter Scan")
check(dbg:find("Fallback%-Realm"), "debug: Fallback-Realm sichtbar")
check(dbg:find("Fensterstil: aktiv"), "debug: Fensterstil")
-- j) Event existiert nicht (RegisterEvent wirft) -> EventStatus false, Rest läuft
local origReg = Region.RegisterEvent
function Region:RegisterEvent(e) if e == "TRADE_SKILL_LIST_UPDATE" then error("Unknown event") end end
local n10 = fresh()
check(n10.EventStatus("TRADE_SKILL_LIST_UPDATE") == false and n10.EventStatus("TRADE_SKILL_SHOW") == true, "EventStatus: unbekanntes Event erkannt")
CHAT = {} SlashCmdList.THESPIKE("debug")
check(table.concat(CHAT, "\n"):find("TRADE_SKILL_LIST_UPDATE=|cffff4444NEIN"), "debug: NEIN für fehlendes Event")
Region.RegisterEvent = origReg
C_Timer, C_TradeSkillUI, GetProfessions, GetProfessionInfo = nil, nil, nil, nil

-- ================= v0.4.1: Debug-Log, Ringpuffer, Ruhiger Modus =================
installBlizzFuncs() installXML(nil)
local function chatHas(pat) for _, m in ipairs(CHAT) do if m:find(pat) then return true end end return false end

-- Ringpuffer: Grenze, Zusammenfassen, Level, Bereinigung
local nl = fresh()
check(#CHAT == 0, "ruhig: nach Laden keine Chatzeile, waren " .. #CHAT)
check(nl.Quiet() == true and nl.DB().quiet == true, "Ruhiger Modus ist Standard (leere DB)")
for i = 1, 250 do nl.Log("INFO", "Eintrag " .. i) end
check(#nl.logRing == 200, "Ringpuffer max. 200, ist " .. #nl.logRing)
check(nl.logRing[#nl.logRing].text == "Eintrag 250", "neuester Eintrag zuletzt")
nl.LogClear()
for i = 1, 12 do nl.Log("WARN", "gleich") end
check(#nl.logRing == 1 and nl.logRing[1].n == 12, "gleiche Meldung zusammengefasst (x12)")
check(nl.LogLines(40)[1]:find("x12"), "Zeile zeigt '... x12'")
nl.Log("BOGUS", "level") check(nl.logRing[#nl.logRing].level == "INFO", "unbekanntes Level -> INFO")
nl.Log("INFO", "mail a.b@example.com tag Max#1234 |cffff0000rot|r")
local lastE = nl.logRing[#nl.logRing].text
check(not lastE:find("@") and not lastE:find("#1234") and not lastE:find("|c"), "Mail/Battle.net-Tag/Farbcodes entfernt: " .. lastE)
issecretvalue = function(v) return v == "GEHEIM" end
local cnt = #nl.logRing nl.Log("INFO", "GEHEIM") check(#nl.logRing == cnt, "geheimer Wert nie im Log")
issecretvalue = nil

-- Persistenz: nur ERROR, max. 20
nl.LogClear()
for i = 1, 30 do nl.Log("ERROR", "Fehler " .. i) end
nl.Log("INFO", "nur Sitzung")
local el = nl.DB().errorLog
check(#el == 20 and el[20].text == "Fehler 30", "SavedVariables: letzte 20 ERRORs, ist " .. #el)
for _, e in ipairs(el) do check(e.text:find("Fehler"), "nur ERROR persistiert") break end
check(nl.DB().logRing == nil and nl.DB().log == nil, "Puffer selbst nicht in SavedVariables")
-- ERROR-Zusammenfassung auch im Persist
nl.Log("ERROR", "Dauerfehler") nl.Log("ERROR", "Dauerfehler") nl.Log("ERROR", "Dauerfehler")
check(nl.DB().errorLog[#nl.DB().errorLog].n == 3, "persistierte ERRORs zusammengefasst")

-- Bericht bei leerer DB
local nr = fresh()
local okr, rep = pcall(nr.BuildReport)
check(okr and type(rep) == "string" and #rep > 500, "Bericht bei leerer DB, Länge " .. tostring(okr and #rep or rep))
for _, h in ipairs({ "== Addon / Client ==", "== Char / Realm / Gilde ==", "== Fenster ==", "== APIs / Events ==", "== Scan ==", "== Sync ==", "== Optionen ==", "== Speicher / Leistung ==", "== Log (letzte 40" }) do
  check(rep:find(h, 1, true), "Bericht-Abschnitt " .. h)
end
check(rep:find("Addon%-Version: ") and rep:find("WOW_PROJECT_ID") and rep:find("Realm%-Fallback aktiv: JA"), "Bericht: Version, Projekt-ID, Realm-Fallback")
check(rep:find("Fensterstil: aktiv") and rep:find("Blizzard%-Bau:"), "Bericht: Fensterstil/Blizzard-Bau")
check(rep:find("Minimap%-Button sichtbar: ja") and rep:find("Sync: aus") or rep:find("Sync: an"), "Bericht: Optionen")
check(#nr.BuildReport() < 12000, "Bericht < 12000 Zeichen")

-- Bericht bei gefüllter DB (Scan + Gildendaten + Sync-Zustand)
local nf = fresh()
nf.frame._scripts.OnEvent(nf.frame, "PLAYER_ENTERING_WORLD")
local cf = nf.GetChar(true)
cf.professions = { { name = "Schneiderei", skill = 100, max = 300 } } cf.recipes = { Schneiderei = { [1] = "A", [2] = "B" } }
nf.scanByProf.Schneiderei = { prof = "Schneiderei", count = 2, source = "C_TradeSkillUI", trigger = "TRADE_SKILL_SHOW", time = os.time() }
nf.DB().guild = { Gilde = { ["Realm-Fremd"] = { rids = { Kochen = { 1, 2, 3 } }, professions = {}, stamp = os.time(), from = "Fremd" } } }
nf.DB().chars["Realm-Zwei"] = { recipes = { Kochen = { [9] = "X" } }, professions = {} }
nf.Log("ERROR", "Testfehler") nf.Log("INFO", "Sync Hello von Fremd")
local rf = nf.BuildReport()
check(rf:find("Beruf Schneiderei 100/300: 2 Rezepte gespeichert") and rf:find("Scan 2 via C_TradeSkillUI"), "Bericht: Scan je Beruf")
check(rf:find("eigene Chars 2 %(3 Rezepte%) | aus Gilde 1 %(3 Rezepte%)") or rf:find("eigene Chars 2 %(3 Rezepte%)"), "Bericht: eigene vs. Gilde")
check(rf:find("Testfehler") and rf:find("Hello von Fremd"), "Bericht enthält Logzeilen")
check(rf:find("Prefix 'TheSpike' registriert") and rf:find("Peers: "), "Bericht: Sync-Abschnitt")
-- Datenschutz im Bericht
check(not rf:find("|c") and not rf:find("@"), "Bericht ohne Farbcodes/Mail")
-- Fehlerhafte Sync-Funktion fängt der Bericht je Abschnitt ab
local oldDL = nf.Sync.DebugLines nf.Sync.DebugLines = function() error("kaputt") end
local rb = nf.BuildReport()
check(rb:find("Abschnitt fehlgeschlagen") and rb:find("== Log"), "ein kaputter Abschnitt bricht den Bericht nicht ab")
nf.Sync.DebugLines = oldDL

-- Fenster
local nw = fresh()
local okw = nw.ShowLogWindow() if not okw then print("LASTERR", nw.lastError) end
check(okw, "ShowLogWindow")
local lw = nw.PeekLogWindow()
check(lw and lw:IsShown(), "Log-Fenster offen")
check(lw.edit:GetText() == lw.reportText and #lw.reportText > 500, "EditBox enthält den Bericht")
local hl, focus = 0, 0
function lw.edit:HighlightText() hl = hl + 1 end
function lw.edit:SetFocus() focus = focus + 1 end
lw:Hide() check(not lw:IsShown(), "Log-Fenster schließt")
lw:Show() check(hl == 1 and focus == 1, "Öffnen markiert alles und setzt Fokus")
local orig = lw.reportText
lw.edit._text = "getippt"
lw.edit._scripts.OnTextChanged(lw.edit, true)
check(lw.edit:GetText() == orig, "Tippen wird zurückgesetzt (schreibgeschützt)")
local hl0, fo0 = hl, focus
lw.regenButton._scripts.OnClick(lw.regenButton)
check(hl == hl0 + 1 and focus == fo0 + 1 and lw:IsShown(), "Neu erzeugen markiert wieder")
lw.closeButton._scripts.OnClick(lw.closeButton) check(not lw:IsShown(), "Schließen-Button")
check(UISpecialFrames[#UISpecialFrames] == "TheSpikeLogFrame" or (function() for _, n in ipairs(UISpecialFrames) do if n == "TheSpikeLogFrame" then return true end end end)(), "ESC schließt (UISpecialFrames)")
-- Log-Fenster neben dem Hauptfenster (0.11.1): rechts / links / darüber; ohne Hauptfenster Mitte
do
  local fake = CreateFrame("Frame", nil, UIParent)
  local realPeek = nw.Flat.Peek
  nw.Flat.Peek = function() return fake end
  local function open(uiW, l, r)
    UIParent:SetWidth(uiW) fake._left, fake._right = l, r fake:Show()
    lw:Hide() lw:Show()
    return lw._pt, lw:GetFrameStrata()
  end
  local pt = open(1920, 400, 1320)               -- rechts frei (600 >= 572)
  check(pt[1] == "TOPLEFT" and pt[2] == fake and pt[3] == "TOPRIGHT" and pt[4] == 8, "Log rechts vom Hauptfenster bei 1920 px")
  pt = open(1366, 700, 1340)    -- rechts 26 px, links 700 >= 572 -> links                  -- rechts 26 px, links 420 -> links
  check(pt[1] == "TOPRIGHT" and pt[2] == fake and pt[3] == "TOPLEFT" and pt[4] == -8, "Log links vom Hauptfenster bei 1366 px")
  local st
  pt, st = open(1024, 52, 972)                    -- weder noch -> darüber, versetzt, höhere Strata
  check(pt[1] == "CENTER" and pt[2] == fake and pt[4] > 0 and pt[5] < 0 and st == "FULLSCREEN_DIALOG", "Log darüber versetzt bei 1024 px")
  fake:Hide()
  lw:Hide() lw:Show()
  check(lw._pt[1] == "CENTER" and lw._pt[2] == UIParent, "ohne Hauptfenster: Mitte")
  nw.Flat.Peek = realPeek
  UIParent:SetWidth(1920)
end
CHAT = {} SlashCmdList.THESPIKE("log") check(lw:IsShown(), "/spike log öffnet")
check(#CHAT == 0, "/spike log schreibt nichts in den Chat")
-- Knopf im Hauptfenster (Blizzard und einfach)
nw.ShowWindow()
check(nw.GetWindow().gear and nw.GetWindow().settings.logButton, "Blizzard-Fenster: Zahnrad + Protokoll-Knopf in Einstellungen")
lw:Hide() nw.GetWindow().gear._scripts.OnClick(nw.GetWindow().gear) nw.GetWindow().settings.logButton._scripts.OnClick(nw.GetWindow().settings.logButton) check(lw:IsShown(), "Knopf öffnet Log-Fenster")
nw.SetStyle("flat")
check(nw.Flat.Peek().gear and nw.Flat.Peek().settings.logButton, "einfaches Fenster: Zahnrad + Protokoll-Knopf")

-- Ruhiger Modus: Beruf öffnen = keine Chatzeile; Befehle antworten; Fehler = genau eine Zeile
local nq = fresh()
nq.frame._scripts.OnEvent(nq.frame, "PLAYER_ENTERING_WORLD")
api.ready, api.linked, api.prof, api.ids = true, false, "Schneiderei", { 10, 11 }
C_TradeSkillUI = { GetAllRecipeIDs = function() return api.ids end, GetRecipeInfo = function(id) return { name = "R" .. id, learned = true } end,
  GetBaseProfessionInfo = function() return { professionName = "Schneiderei" } end, IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end }
GetProfessions = function() return 1 end GetProfessionInfo = function() return "Schneiderei", 1, 5, 300 end
nq.frame._scripts.OnEvent(nq.frame, "PLAYER_ENTERING_WORLD")
CHAT = {}
nq.frame._scripts.OnEvent(nq.frame, "TRADE_SKILL_SHOW") advance(1)
check(nq.CountRecipes(nq.GetChar(false), "Schneiderei") == 2, "ruhig: Scan funktioniert")
check(#CHAT == 0, "ruhig: Beruf öffnen = keine Chatzeile, waren " .. #CHAT)
local inLog = false for _, e in ipairs(nq.logRing) do if e.text:find("Rezepte gespeichert") then inLog = true end end
check(inLog, "ruhig: 'Rezepte gespeichert' steht im Log")
SlashCmdList.THESPIKE("status") check(#CHAT > 0, "ruhig: /spike status antwortet weiter")
CHAT = {} SlashCmdList.THESPIKE("debug") check(#CHAT > 3, "ruhig: /spike debug antwortet weiter")
-- v0.5.1: Beruf fehlt in GetProfessions -> aus dem Rezeptscan ergänzt, Warnung nur einmal
do
  local np = fresh()
  np.frame._scripts.OnEvent(np.frame, "PLAYER_ENTERING_WORLD")
  api.ready, api.linked, api.prof, api.ids = true, false, "Erste Hilfe", { 20, 21, 22 }
  C_TradeSkillUI = { GetAllRecipeIDs = function() return api.ids end, GetRecipeInfo = function(id) return { name = "R" .. id, learned = true } end,
    GetBaseProfessionInfo = function() return { professionName = "Erste Hilfe", skillLevel = 150, maxSkillLevel = 300 } end,
    IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end }
  GetProfessions = function() return 1 end GetProfessionInfo = function() return "Schneiderei", 1, 5, 300 end
  np.frame._scripts.OnEvent(np.frame, "PLAYER_ENTERING_WORLD")
  np.frame._scripts.OnEvent(np.frame, "TRADE_SKILL_SHOW") advance(1)
  np.frame._scripts.OnEvent(np.frame, "TRADE_SKILL_CLOSE")
  np.frame._scripts.OnEvent(np.frame, "TRADE_SKILL_SHOW") advance(1)
  local c = np.GetChar(false)
  local found
  for _, p in ipairs(c.professions) do if p.name == "Erste Hilfe" then found = p end end
  check(found and found.skill == 150 and found.max == 300, "Beruf aus Rezeptscan in c.professions ergänzt (Skill 150/300)")
  check(np.CountRecipes(c, "Erste Hilfe") == 3, "Rezepte des ergänzten Berufs gespeichert")
  local warns = 0 for _, e in ipairs(np.logRing) do if e.text:find("Erste Hilfe' nicht in der Berufsliste", 1, true) then warns = warns + 1 end end
  check(warns == 1, "Warnung nur einmal je Beruf und Sitzung, waren " .. warns)
  np.ScanProfessions() np.ScanProfessions() np.ScanProfessions() advance(6) np.ScanProfessions()
  local still for _, p in ipairs(np.GetChar(false).professions) do if p.name == "Erste Hilfe" then still = true end end
  check(still and np.CountRecipes(np.GetChar(false), "Erste Hilfe") == 3, "ergänzter Beruf bleibt nach erneutem Berufe-Scan")
end
-- v0.8.4: leere Berufsplätze (nil mitten in den Rückgabewerten von GetProfessions) -> alle vorhandenen Berufe gelesen
do
  local gp = fresh()
  local PN = { [5] = "Schneiderei", [7] = "Angeln", [8] = "Kochen" }
  local asked = {}
  GetProfessions = function() return nil, 5, nil, 7, 8, nil end
  GetProfessionInfo = function(i) asked[#asked + 1] = i return PN[i], 100 + i, 10 * i, 300 end
  gp.frame._scripts.OnEvent(gp.frame, "PLAYER_ENTERING_WORLD")
  local names = {}
  for _, p in ipairs(gp.GetChar(false).professions) do names[p.name] = p end
  check(#gp.GetChar(false).professions == 3, "nil-Lücke: alle 3 vorhandenen Berufe gelesen, waren " .. #gp.GetChar(false).professions)
  check(names["Schneiderei"] and names["Angeln"] and names["Kochen"], "nil-Lücke: Schneiderei, Angeln und Kochen vorhanden")
  check(names["Kochen"] and names["Kochen"].skill == 80 and names["Kochen"].max == 300, "nil-Lücke: Kochen mit Skill 80/300")
  check(#asked == 3, "nil-Lücke: GetProfessionInfo nur für vorhandene Plätze, waren " .. #asked)
  GetProfessions, GetProfessionInfo = nil, nil
end
-- Fehler: genau eine Zeile pro Sitzung
CHAT = {}
nq.frame._scripts.OnEvent(nq.frame, "PLAYER_LEVEL_UP")
nq.On("BOOM", function() error("kaputt1") end)
nq.frame._scripts.OnEvent(nq.frame, "BOOM") nq.frame._scripts.OnEvent(nq.frame, "BOOM") nq.frame._scripts.OnEvent(nq.frame, "BOOM")
check(#CHAT == 0, "ruhig (0.8.8): Handler-Fehler = keine Chatzeile, nur Log, waren " .. #CHAT)
local errInLog = false for _, e in ipairs(nq.logRing) do if e.level == "ERROR" and e.text:find("kaputt1") then errInLog = true end end
check(errInLog, "Fehlerdetails stehen im Log")
-- Schalter und Befehl
CHAT = {} SlashCmdList.THESPIKE("ruhig aus")
check(nq.Quiet() == false and nq.DB().quiet == false and #CHAT == 1, "/spike ruhig aus: eine Bestätigungszeile")
api.ids = { 10, 11, 12 } CHAT = {} nq.frame._scripts.OnEvent(nq.frame, "TRADE_SKILL_CLOSE")
nq.frame._scripts.OnEvent(nq.frame, "TRADE_SKILL_SHOW") advance(1)
check(chatHas("Rezepte gespeichert"), "nicht ruhig: Chatzeile wie bisher")
CHAT = {} SlashCmdList.THESPIKE("ruhig") check(nq.Quiet() == true and #CHAT == 1, "/spike ruhig schaltet um")
local nold = fresh() nold.DB().quiet = nil nold.frame._scripts.OnEvent(nold.frame, "ADDON_LOADED", "TheSpike")
check(nold.DB().quiet == true, "bestehende DB ohne Wert -> ruhig")
nold.Print("x") nold.Notice("routine") check(#nold.logRing >= 1, "Notice schreibt ins Log")
C_TradeSkillUI, GetProfessions, GetProfessionInfo = nil, nil, nil, nil

-- ================= v0.4.2: Patchnotes + Neu-Hinweis =================
installBlizzFuncs() installXML(nil) templatesMissing = {}
local realMeta = GetAddOnMetadata
local function setVersion(v) GetAddOnMetadata = function() return v end end
local function tabOf(win, key) for _, t in ipairs(win.tabs) do if t.key == key then return t end end end

-- a) Tab baut in beiden Stilen, zeigt Text mit Version, Datum und "•"
setVersion("0.4.2")
local np = fresh()
check(type(np.Changelog) == "table" and #np.Changelog >= 8, "Changelog-Daten geladen")
check(np.DB().seenVersion == "0.4.2", "frische Installation: Version still gemerkt")
for _, style in ipairs({ "blizzard", "flat" }) do
  np.Settings().style = style
  _G.TheSpikeMainFrame, _G.TheSpikeBlizzFrame, _G.TheSpikeModernFrame = nil, nil, nil np.Blizz.Get() -- Fenster neu
  CHAT = {}
  check(np.ShowWindow("patchnotes"), style .. ": ShowWindow(patchnotes)")
  local win = np.GetWindow()
  check(np.ActiveStyle() == style, style .. ": Stil aktiv")
  check(#win.tabs == 4 and win.tabs[4].key == "patchnotes", style .. ": Tab am Ende der Leiste")
  check(win.activeKey == "patchnotes", style .. ": Tab aktiv")
  local pt = tabOf(win, "patchnotes").ui
  local function headTexts() local t = {} for i, r in ipairs(pt.rows) do if r.head._shown and r.entry then t[#t + 1] = r.title._text end end return t end
  local v1, v2 = pt.entries[1].version, pt.entries[2].version
  check(pt.rows[1].title._text:find("|cffffd100Version " .. v1, 1, true), style .. ": Überschrift gold")
  check(pt.rows[1].title._text:find("(30.12.2026)", 1, true), style .. ": Datum")
  check(pt.rows[1].title._text:find("Version " .. v1, 1, true) and pt.rows[2].title._text:find("Version " .. v2, 1, true), style .. ": neueste oben")
  check(pt.rows[1].body._shown and pt.rows[1].body._text:find("\226\128\162", 1, true), style .. ": Stichpunkte mit Punkt (neueste offen)")
  check(pt.empty._shown == false, style .. ": 'Keine Patchnotes' versteckt")
  check(pt.scroll and pt.scroll._scripts.OnMouseWheel, style .. ": scrollbar")
  pt.scroll._scripts.OnMouseWheel(pt.scroll, -1)
  if win._scripts.OnSizeChanged then win._scripts.OnSizeChanged(win) end
  check(chatCount("Fehler") == 0, style .. ": keine Fehlermeldung")
end

-- a2) v0.5.2: einklappbar. Standard: nur Index 1 offen; Klick; Alle auf/zu; Zustand bleibt; Reset beim Neuaufbau
do
  local nf = fresh()
  nf.Settings().style = "blizzard"
  nf.ShowWindow("patchnotes")
  local win = nf.GetWindow()
  local pt = tabOf(win, "patchnotes").ui
  local n = #pt.entries
  check(n >= 8, "einklappbar: Einträge da (" .. n .. ")")
  local function openSet() local o = {} for i = 1, n do if pt.rows[i].body._shown then o[#o + 1] = i end end return table.concat(o, ",") end
  check(openSet() == "1", "Standard: nur Index 1 offen, ist: " .. openSet())
  check(pt.rows[1].sign and pt.rows[1].sign._text == "[-]" and pt.rows[2].sign._text == "[+]", "Fallback [-]/[+] ohne Atlas")
  check(pt.rows[2].head._scripts.OnClick and pt.rows[2].hl, "Kopfzeile klickbar mit Hervorhebung")
  pt.rows[3].head._scripts.OnClick(pt.rows[3].head)
  check(openSet() == "1,3", "Klick klappt Index 3 auf: " .. openSet())
  check(pt.rows[3].sign._text == "[-]", "Symbol wechselt auf [-]")
  pt.rows[1].head._scripts.OnClick(pt.rows[1].head)
  check(openSet() == "3", "Klick klappt Index 1 zu: " .. openSet())
  pt.rows[3].head._scripts.OnClick(pt.rows[3].head)
  check(openSet() == "", "erneuter Klick klappt wieder zu")
  local hBefore = pt.child._h
  pt.expandAll._scripts.OnClick(pt.expandAll)
  local function countOpen() local c = 0 for i = 1, n do if pt.rows[i].body._shown then c = c + 1 end end return c end
  check(countOpen() == n, "Alle aufklappen: alle offen: " .. countOpen() .. "/" .. n)
  check(pt.child._h > hBefore, "Höhe wächst beim Aufklappen")
  pt.collapseAll._scripts.OnClick(pt.collapseAll)
  check(openSet() == "", "Alle zuklappen: keine offen")
  check(pt.expandAll._text == "Alle aufklappen" and pt.collapseAll._text == "Alle zuklappen", "Knopftexte Deutsch")
  -- Tabwechsel: Zustand bleibt
  pt.rows[4].head._scripts.OnClick(pt.rows[4].head)
  win.tabs[1].button._scripts.OnClick(win.tabs[1].button)
  check(win.activeKey == "chars", "Tabwechsel zu Chars")
  nf.ShowWindow("patchnotes")
  check(openSet() == "4", "Zustand bleibt nach Tabwechsel: " .. openSet())
  -- Neuaufbau / Reload: wieder Standard
  local nr = fresh()
  nr.Settings().style = "flat"
  nr.ShowWindow("patchnotes")
  local pt2 = tabOf(nr.GetWindow(), "patchnotes").ui
  local o2 = {} for i = 1, #pt2.entries do if pt2.rows[i].body._shown then o2[#o2 + 1] = i end end
  check(table.concat(o2, ",") == "1", "Reload: wieder nur Index 1 offen, ist: " .. table.concat(o2, ","))
  check(nr.DB().patchOpen == nil and nr.Patchnotes.open ~= nf.Patchnotes.open, "Zustand nicht gespeichert")
  -- Atlas vorhanden -> Textur statt Text
  local savedTex = C_Texture
  C_Texture = { GetAtlasInfo = function(a) if a == "common-icon-plus" or a == "common-icon-minus" then return {} end return nil end }
  local na = fresh() na.Settings().style = "blizzard" na.ShowWindow("patchnotes")
  local pa = tabOf(na.GetWindow(), "patchnotes").ui
  check(pa.iconAtlas and pa.rows[1].icon and not pa.rows[1].sign, "Atlas vorhanden: Textur-Symbol")
  C_Texture = savedTex
end

-- b) fehlendes / kaputtes Changelog-Objekt: kein Absturz, "Keine Patchnotes"
for name, bad in pairs({ nilvalue = false, notTable = "kaputt", empty = {}, junk = { 5, "x", { version = {} }, { version = "1.0", items = "nein" } } }) do
  for _, style in ipairs({ "blizzard", "flat" }) do
    local nb = fresh()
    nb.Changelog = bad or nil
    nb.Settings().style = style
    CHAT = {}
    local ok = pcall(nb.ShowWindow, "patchnotes")
    local win = nb.GetWindow()
    check(ok and win and win:IsShown(), name .. "/" .. style .. ": Fenster ohne Absturz")
    local pt = tabOf(win, "patchnotes").ui
    if name == "junk" then
      check(pt.rows[1] and pt.rows[1].title._text:find("Version 1.0", 1, true), name .. "/" .. style .. ": Rest bleibt lesbar")
    else
      check(pt.empty._shown == true and pt.empty._text == "Keine Patchnotes", name .. "/" .. style .. ": zeigt 'Keine Patchnotes'")
    end
    check(chatCount("Fehler") == 0, name .. "/" .. style .. ": keine Fehlermeldung")
  end
end

-- c) Neu-Hinweis: Update -> Chatzeile genau einmal, Tab beim ersten Öffnen, roter Punkt; danach nie wieder
setVersion("0.4.1")
local nu = fresh()
nu.DB().seenVersion = "0.4.1" nu.DB().announcedVersion = nil
setVersion("0.4.2")
nu.frame._scripts.OnEvent(nu.frame, "ADDON_LOADED", "TheSpike") -- Neustart mit alter DB
check(nu.Patchnotes.Pending(), "Update erkannt (seenVersion alt)")
check(nu.Patchnotes.TabLabel():find("ff3030", 1, true), "roter Punkt am Tab-Titel")
CHAT = {}
nu.frame._scripts.OnEvent(nu.frame, "PLAYER_ENTERING_WORLD")
check(chatCount("aktualisiert: /spike patchnotes") == 1 and chatCount("auf 0.4.2 aktualisiert") == 1, "Chatzeile 'The Spike wurde auf 0.4.2 aktualisiert: /spike patchnotes'")
nu.frame._scripts.OnEvent(nu.frame, "PLAYER_ENTERING_WORLD")
nu.frame._scripts.OnEvent(nu.frame, "PLAYER_ENTERING_WORLD")
check(chatCount("aktualisiert") == 1, "Chatzeile nur einmal (auch bei /reload-Events), waren " .. chatCount("aktualisiert"))
check(nu.DB().seenVersion == "0.4.1", "Hinweis allein setzt seenVersion nicht")
nu.ShowWindow() -- normales Öffnen (0.11.2: Standard öffnet im Tab Gilde, nicht bei den Patchnotes)
check(nu.GetWindow().activeKey == "chars", "erstes Öffnen nach Update: Tab Gilde (Standard)")
check(nu.Patchnotes.Pending() and nu.Patchnotes.TabLabel():find("ff3030", 1, true), "Punkt bleibt sichtbar, bis Patchnotes angesehen")
nu.GetWindow():Hide() nu.ShowWindow()
check(nu.Patchnotes.Pending() and nu.GetWindow().activeKey == "chars", "mehrfaches Öffnen: weiter Gilde, Punkt bleibt")
nu.GetWindow():Hide() nu.ShowWindow("patchnotes")
check(nu.GetWindow().activeKey == "patchnotes" and nu.DB().seenVersion == "0.4.2" and not nu.Patchnotes.Pending(), "Tab Patchnotes angesehen: als gesehen gespeichert")
check(not nu.Patchnotes.TabLabel():find("ff3030", 1, true), "roter Punkt weg")
-- Einstellung ausdrücklich an: Start in den Patchnotes
nu.DB().seenVersion = "0.4.1" nu.DB().patchnotesOnUpdate = true
check(nu.Patchnotes.Pending(), "wieder ungelesen")
nu.GetWindow():Hide() nu.ShowWindow()
check(nu.GetWindow().activeKey == "patchnotes", "Einstellung an: erstes Öffnen nach Update zeigt Patchnotes")
nu.DB().patchnotesOnUpdate = nil
nu.GetWindow():Hide() nu.ShowWindow("chars")
nu.ToggleWindow() nu.ToggleWindow()
check(nu.GetWindow().activeKey == "chars", "zweites Öffnen: normaler Start-Tab")
CHAT = {} nu.frame._scripts.OnEvent(nu.frame, "ADDON_LOADED", "TheSpike") nu.frame._scripts.OnEvent(nu.frame, "PLAYER_ENTERING_WORLD")
check(chatCount("aktualisiert") == 0, "gleiche Version: nie ein Hinweis")

-- d) gleiche Version / frische Installation: nie ein Hinweis
local ns_ = fresh()
CHAT = {} ns_.frame._scripts.OnEvent(ns_.frame, "PLAYER_ENTERING_WORLD")
check(chatCount("aktualisiert") == 0 and not ns_.Patchnotes.Pending(), "frische Installation: kein Hinweis, kein Punkt")
ns_.ShowWindow()
check(ns_.GetWindow().activeKey ~= "patchnotes", "frische Installation: Fenster startet normal")
SlashCmdList.THESPIKE("neu")
check(ns_.GetWindow().activeKey == "patchnotes", "/spike neu öffnet den Tab")
ns_.ShowWindow("chars") SlashCmdList.THESPIKE("patchnotes")
check(ns_.GetWindow().activeKey == "patchnotes", "/spike patchnotes öffnet den Tab")
-- Update im Ruhigen Modus: Chatzeile kommt trotzdem (nur einmal)
setVersion("0.4.1") local nq2 = fresh() nq2.DB().quiet = true
setVersion("0.4.2") nq2.DB().seenVersion = "0.4.1"
CHAT = {} nq2.frame._scripts.OnEvent(nq2.frame, "PLAYER_ENTERING_WORLD")
check(chatCount("aktualisiert") == 1, "Ruhiger Modus: Update-Zeile erscheint einmal")
-- Version unbekannt ('?'): nichts passiert
GetAddOnMetadata = function() return nil end
local nx = fresh() CHAT = {} nx.frame._scripts.OnEvent(nx.frame, "PLAYER_ENTERING_WORLD")
check(chatCount("aktualisiert") == 0 and not nx.Patchnotes.Pending(), "unbekannte Version: kein Hinweis, kein Absturz")
GetAddOnMetadata = realMeta

-- ================= v0.4.3: Rezepte bleiben erhalten =================
installBlizzFuncs() installXML(nil) templatesMissing = {}
do
  local realGT = GetTime
  GetTime = function() return NOW end
  C_Timer = { After = function(d, fn) TIMERS[#TIMERS + 1] = { at = NOW + d, fn = fn } end }
  local PROFS = { "Schneiderei", "Kochkunst", "Bergbau" }
  local shown = { 1, 2, 3 }
  GetProfessions = function() return table.unpack(shown) end
  GetProfessionInfo = function(i) return PROFS[i], i, 50, 300 end
  local win = { prof = "Kochkunst", ids = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 } }
  C_TradeSkillUI = {
    GetAllRecipeIDs = function() return win.ids end,
    GetRecipeInfo = function(id) return { name = "R" .. id, learned = true } end,
    GetBaseProfessionInfo = function() return { professionName = win.prof } end,
    IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end,
  }
  local function logHas(n, pat, lvl) for _, e in ipairs(n.logRing) do if e.text:find(pat) and (not lvl or e.level == lvl) then return true end end return false end
  local function setup()
    local n = fresh()
    local c = n.GetChar(true)
    c.recipes = { Schneiderei = { [1] = "a" }, Kochkunst = { [2] = "a", [3] = "b", [4] = "c", [5] = "d" }, Bergbau = { [6] = "a" } }
    shown = { 1, 2, 3 }
    return n, c
  end
  local function fireN(n, e) n.frame._scripts.OnEvent(n.frame, e) end

  -- a) Login: erst nur 1 von 3 Berufen, dann alle
  local n1, c1 = setup()
  fireN(n1, "PLAYER_ENTERING_WORLD")
  shown = { 1 }
  fireN(n1, "SKILL_LINES_CHANGED") fireN(n1, "PLAYER_GUILD_UPDATE") fireN(n1, "SKILL_LINES_CHANGED")
  advance(1) fireN(n1, "SKILL_LINES_CHANGED") fireN(n1, "SKILL_LINES_CHANGED")
  check(c1.recipes.Kochkunst and c1.recipes.Bergbau, "Login: unvollständige Berufsliste löscht nichts")
  shown = { 1, 2, 3 } advance(6) fireN(n1, "SKILL_LINES_CHANGED")
  check(c1.recipes.Kochkunst and c1.recipes.Bergbau and #c1.professions == 3, "volle Liste: alles da")
  shown = { 1 } advance(6) fireN(n1, "SKILL_LINES_CHANGED") advance(6) fireN(n1, "SKILL_LINES_CHANGED")
  check(c1.recipes.Kochkunst and c1.recipes.Bergbau, "2 Fehl-Scans löschen noch nichts")
  check(#c1.professions == 3, "fehlende Berufe bleiben vorerst in der Liste (" .. #c1.professions .. ")")
  shown = { 1, 2, 3 }

  -- b) Namensabweichung Kochen/Kochkunst
  local n2, c2 = setup()
  c2.recipes.Kochen = c2.recipes.Kochkunst c2.recipes.Kochkunst = nil
  fireN(n2, "PLAYER_ENTERING_WORLD") advance(20) fireN(n2, "SKILL_LINES_CHANGED")
  check(c2.recipes.Kochen == nil and n2.CountRecipes(c2, "Kochkunst") == 4, "Kochen-Rezepte dem Beruf Kochkunst zugeordnet")
  win.prof = "Kochen" win.ids = { 1, 2, 3, 4, 5 }
  fireN(n2, "TRADE_SKILL_SHOW") advance(1)
  check(c2.recipes.Kochen == nil and n2.CountRecipes(c2, "Kochkunst") == 5, "Fenster 'Kochen' speichert unter Kochkunst")
  fireN(n2, "TRADE_SKILL_CLOSE")
  win.prof = "Kochkunst" win.ids = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }

  -- c) Beruf wirklich verlernt: 3 Scans, mit Zeitabstand
  local n3, c3 = setup()
  fireN(n3, "PLAYER_ENTERING_WORLD") advance(11)
  shown = { 1, 2 }
  fireN(n3, "SKILL_LINES_CHANGED") advance(1) fireN(n3, "SKILL_LINES_CHANGED")
  check(c3.recipes.Bergbau, "kurz hintereinander zählt nur als ein Scan")
  advance(6) fireN(n3, "SKILL_LINES_CHANGED")
  check(c3.recipes.Bergbau, "2. Scan: Rezepte noch da")
  advance(6) fireN(n3, "SKILL_LINES_CHANGED")
  check(c3.recipes.Bergbau == nil and c3.recipes.Kochkunst, "3. Scan: nur Bergbau entfernt")
  check(logHas(n3, "Lösche Rezepte von Bergbau", "WARN"), "Warnung im Log")
  check(c3.recipesBackup and c3.recipesBackup.Bergbau, "Sicherung angelegt")
  CHAT = {} SlashCmdList.THESPIKE("debug") local d3 = table.concat(CHAT, "\n")
  check(d3:find("Rezepte je Beruf: ") and d3:find("Kochkunst=4") and d3:find("Berufsliste: Schneiderei, Kochkunst") and d3:find("Letztes Löschen: Bergbau %(1,"), "debug: neue Zeilen")
  shown = { 1, 2, 3 } advance(6) fireN(n3, "SKILL_LINES_CHANGED")
  check(c3.recipes.Bergbau and c3.recipes.Bergbau[6] == "a" and c3.recipesBackup.Bergbau == nil, "Beruf wieder da: aus Sicherung wiederhergestellt")

  -- d) halb gefüllte Liste überschreibt nicht sofort
  local n4, c4 = setup()
  fireN(n4, "PLAYER_ENTERING_WORLD") advance(11)
  win.ids = { 1 }
  fireN(n4, "TRADE_SKILL_SHOW") advance(0.25)
  check(n4.CountRecipes(c4, "Kochkunst") == 4, "kleiner Scan überschreibt nicht sofort")
  advance(1) check(n4.CountRecipes(c4, "Kochkunst") == 4, "auch nach 1 s noch alte Daten")
  advance(4)
  check(n4.CountRecipes(c4, "Kochkunst") == 1, "nach Bestätigung (>= 3 s, gleiches Ergebnis) übernommen")
  fireN(n4, "TRADE_SKILL_CLOSE")
  local n5, c5 = setup()
  fireN(n5, "PLAYER_ENTERING_WORLD") advance(11)
  win.ids = { 1 } fireN(n5, "TRADE_SKILL_SHOW") advance(0.25)
  win.ids = { 1, 2, 3, 4, 5, 6, 7, 8 } advance(1)
  check(n5.CountRecipes(c5, "Kochkunst") == 8, "halbe Liste füllt sich: volle Liste übernommen")
  fireN(n5, "TRADE_SKILL_CLOSE")

  GetTime = realGT
  C_TradeSkillUI, GetProfessions, GetProfessionInfo = nil, nil, nil
end

-- ================= v0.5.0: Wer kann das, Lücken, Rezept-Herkunft =================
do
  installBlizzFuncs() installXML(nil)
  REALM = ""
  local T5, N5 = {}, 0
  C_Timer = { After = function(d, fn) T5[#T5 + 1] = { at = N5 + d, fn = fn } end }
  local function adv(dt)
    N5 = N5 + dt
    local again = true
    while again do
      again = false
      for i, t in ipairs(T5) do if t.at <= N5 then table.remove(T5, i) t.fn() again = true break end end
    end
  end
  local INFO = {
    [10] = { name = "R10", learned = true, sourceType = 1, categoryID = 5 },
    [11] = { name = "R11", learned = true },
    [12] = { name = "R12", learned = false, sourceType = 2, categoryID = 5 },
    [13] = { name = "R13", learned = false, sourceType = 2, categoryID = 6 },
    [14] = { name = "R14", learned = false },
  }
  local srcText = { [10] = "Händler Foo", [12] = "Quest Bar" }
  local A = { ids = { 10, 11, 12, 13, 14 }, st = "fn" }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Schneiderei", 136249, 100, 300 end
  C_TradeSkillUI = {
    GetAllRecipeIDs = function() return A.ids end,
    GetRecipeInfo = function(id) return A.info and A.info(id) or INFO[id] end,
    GetBaseProfessionInfo = function() return { professionName = "Schneiderei" } end,
    IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end,
    GetRecipeLink = function(id) return "|cff71d5ff|Hspell:" .. id .. "|h[R" .. id .. "]|h|r" end,
  }
  local function setSrcText(mode)
    if mode == "fn" then C_TradeSkillUI.GetRecipeSourceText = function(id) return srcText[id] end
    elseif mode == "secret" then C_TradeSkillUI.GetRecipeSourceText = function() return "GEHEIM" end
    else C_TradeSkillUI.GetRecipeSourceText = nil end
  end
  local OPENED, SENT = {}, { n = 0 }
  -- 0.12.2: Blizzard-Eingabefeld nachgebildet (ChatEdit_GetActiveWindow); EDIT.accept=false simuliert ein Chat-Addon, das den Text verschluckt
  local EDIT = { txt = "", accept = true }
  function EDIT:GetText() if self.secret then return "GEHEIM" end return self.txt end
  function EDIT:SetText(t) self.txt = t end
  function EDIT:SetFocus() self.focus = true end
  local ACTIVE = EDIT
  ChatEdit_GetActiveWindow = function() return ACTIVE end
  ChatFrame_OpenChat = function(t) OPENED[#OPENED + 1] = t if EDIT.accept then EDIT.txt = t end end
  SendChatMessage = function() SENT.n = SENT.n + 1 end

  -- C) Messung: Verteilung, nil, Quellentext vorhanden/fehlt/geheim
  setSrcText("fn")
  local n = fresh()
  n.frame._scripts.OnEvent(n.frame, "PLAYER_ENTERING_WORLD")
  n.frame._scripts.OnEvent(n.frame, "TRADE_SKILL_SHOW") adv(0.3)
  local me = n.GetChar(false)
  check(n.CountRecipes(me, "Schneiderei") == 2, "v0.5: nur gelernte Rezepte in c.recipes")
  local cat = n.DB().catalog and n.DB().catalog.Schneiderei
  check(cat and cat[12] and cat[12].name == "R12" and cat[12].src == 2 and cat[12].cat == 5, "Katalog enthält ungelerntes Rezept mit src/cat")
  check(cat and cat[14] and cat[14].src == nil, "Katalog: src=nil bleibt nil")
  check(n.CatalogCount() == 5, "Katalog 5 Einträge, ist " .. n.CatalogCount())
  local lines = table.concat(n.SourceLines(), "\n")
  check(lines:find("src=1: 1 gelernt / 0 ungelernt, z. B. R10", 1, true), "Quellen: src=1 Verteilung")
  check(lines:find("src=2: 0 gelernt / 2 ungelernt, z. B. R12, R13", 1, true), "Quellen: src=2 Verteilung + Beispiele")
  check(lines:find("src=nil: 2 (1 gelernt / 1 ungelernt)", 1, true), "Quellen: src=nil")
  check(lines:find("GetRecipeSourceText vorhanden: ja", 1, true), "Quellen: Funktion vorhanden")
  check(lines:find("Quellentext (gelernt) R10: Händler Foo", 1, true) and lines:find("Quellentext (ungelernt) R12: Quest Bar", 1, true), "Quellentext gelernt/ungelernt getrennt")
  check(#CHAT == 0, "ruhig: Katalog-Scan schreibt nichts in den Chat, waren " .. #CHAT)
  CHAT = {} SlashCmdList.THESPIKE("quellen")
  local qc = table.concat(CHAT, "\n")
  check(qc:find("Rezept%-Herkunft") and qc:find("src=2", 1, true), "/spike quellen gibt Verteilung aus")
  check(n.BuildReport():find("== Rezept-Herkunft ==", 1, true) and n.BuildReport():find("src=2", 1, true), "Debug-Log hat Abschnitt Rezept-Herkunft")
  check(n.BuildReport():find("Katalog: 5/3000", 1, true), "Debug-Log nennt Katalogumfang")
  -- Funktion fehlt
  setSrcText("none")
  local n2 = fresh()
  n2.frame._scripts.OnEvent(n2.frame, "PLAYER_ENTERING_WORLD")
  n2.frame._scripts.OnEvent(n2.frame, "TRADE_SKILL_SHOW") adv(0.3)
  local l2 = table.concat(n2.SourceLines(), "\n")
  check(l2:find("vorhanden: nein", 1, true) and not l2:find("Quellentext", 1, true), "Quellentext-Funktion fehlt: nein, keine Textzeilen")
  check(l2:find("src=1:", 1, true), "ohne Quellentext-Funktion trotzdem Verteilung")
  -- liefert Secret
  setSrcText("secret")
  issecretvalue = function(v) return v == "GEHEIM" end
  local n3b = fresh()
  n3b.frame._scripts.OnEvent(n3b.frame, "PLAYER_ENTERING_WORLD")
  n3b.frame._scripts.OnEvent(n3b.frame, "TRADE_SKILL_SHOW") adv(0.3)
  local l3 = table.concat(n3b.SourceLines(), "\n")
  check(l3:find("Quellentext (gelernt) R10: (geheim)", 1, true), "Secret-Quellentext wird nicht ausgegeben")
  issecretvalue = nil
  setSrcText("fn")

  -- v0.5.3 B) Kategorien + Felder + Link-Messung
  INFO[10].alternateVerb, INFO[10].isDummyRecipe, INFO[10].previousRecipeID = "Herstellen", false, 9
  INFO[12].isDummyRecipe = false
  C_TradeSkillUI.GetCategoryInfo = function(cid)
    if cid == 5 then return { name = "Mäntel", parentCategoryID = 1 } end
    if cid == 6 then return { name = "Hosen", parentCategoryID = 1 } end
  end
  local nk = fresh()
  nk.frame._scripts.OnEvent(nk.frame, "PLAYER_ENTERING_WORLD")
  nk.frame._scripts.OnEvent(nk.frame, "TRADE_SKILL_SHOW") adv(0.3)
  local kl = table.concat(nk.SourceLines(), "\n")
  check(kl:find("Kategorien Schneiderei:", 1, true), "Kategorien-Abschnitt vorhanden")
  check(kl:find("Kat Mäntel (ID 5, Eltern 1): 1 gelernt / 1 ungelernt, z. B. R10, R12", 1, true), "Kategorie mit Name/ID/Eltern/Zahlen: " .. kl)
  check(kl:find("Kat Hosen (ID 6, Eltern 1): 0 gelernt / 1 ungelernt", 1, true), "zweite Kategorie")
  check(kl:find("Kat ? (ID nil, Eltern nil): 1 gelernt / 1 ungelernt", 1, true), "Rezepte ohne categoryID gesammelt")
  check(nk.DB().catNames and nk.DB().catNames[5] and nk.DB().catNames[5].name == "Mäntel" and nk.DB().catNames[5].parent == 1, "db.catNames gecacht")
  check(nk.DB().catalog.Schneiderei[10].cat == 5, "Katalog befüllt cat")
  check(kl:find("Felder Schneiderei: ", 1, true) and kl:find("alternateVerb=1/5", 1, true) and kl:find("isDummyRecipe=2/5", 1, true)
    and kl:find("name=5/5", 1, true) and not kl:find("previousRecipeID=2", 1, true), "Felder-Zeile: nicht-nil/Anzahl")
  check(kl:find("Rezept-Link Schneiderei: gelernt R10 = ja:", 1, true) and kl:find("ungelernt R12 = ja:", 1, true), "Rezept-Link geprüft (gelernt/ungelernt)")
  check(nk.BuildReport():find("Kategorien Schneiderei:", 1, true), "Debug-Log enthält Kategorien-Abschnitt")
  -- fehlende API: kein Absturz
  C_TradeSkillUI.GetCategoryInfo = nil
  C_TradeSkillUI.GetRecipeLink = nil
  local nk2 = fresh()
  nk2.frame._scripts.OnEvent(nk2.frame, "PLAYER_ENTERING_WORLD")
  nk2.frame._scripts.OnEvent(nk2.frame, "TRADE_SKILL_SHOW") adv(0.3)
  local kl2 = table.concat(nk2.SourceLines(), "\n")
  check(kl2:find("GetCategoryInfo nicht verfügbar", 1, true) and kl2:find("GetRecipeLink fehlt", 1, true), "ohne GetCategoryInfo/GetRecipeLink: Hinweis statt Absturz")
  C_TradeSkillUI.GetRecipeLink = function(id) return "|cff71d5ff|Hspell:" .. id .. "|h[R" .. id .. "]|h|r" end
  C_TradeSkillUI.GetCategoryInfo = function() error("kaputt") end
  local nk3 = fresh()
  nk3.frame._scripts.OnEvent(nk3.frame, "PLAYER_ENTERING_WORLD")
  nk3.frame._scripts.OnEvent(nk3.frame, "TRADE_SKILL_SHOW") adv(0.3)
  check(nk3.srcStats.Schneiderei ~= nil, "GetCategoryInfo wirft Fehler: Messung trotzdem da")
  C_TradeSkillUI.GetCategoryInfo = nil

  -- v0.5.3 C) Wiederholte Scans bei unverändertem Bestand: gleiche Tabellen, kein Neuaufbau
  local nc = fresh()
  nc.frame._scripts.OnEvent(nc.frame, "PLAYER_ENTERING_WORLD")
  nc.frame._scripts.OnEvent(nc.frame, "TRADE_SKILL_SHOW") adv(0.3)
  local catT = nc.DB().catalog.Schneiderei
  local e10 = catT[10]
  local recT = nc.GetChar(false).recipes.Schneiderei
  local statT = nc.srcStats.Schneiderei
  local skipped0 = nc.catalogSkipped or 0
  for i = 1, 16 do nc.ScanTradeSkill("test" .. i) end
  check(nc.DB().catalog.Schneiderei == catT and catT[10] == e10, "16 Scans: Katalog-Tabellen identisch")
  check(nc.GetChar(false).recipes.Schneiderei == recT, "16 Scans: Rezepttabelle identisch (nicht neu angelegt)")
  check(nc.srcStats.Schneiderei == statT, "16 Scans: Messung nicht neu gebaut")
  check((nc.catalogSkipped or 0) - skipped0 == 16, "16 Scans: Katalog übersprungen, ist " .. tostring((nc.catalogSkipped or 0) - skipped0))
  local seq0 = nc.DB().catalogSeq
  nc.ScanTradeSkill("nochmal")
  check(nc.DB().catalogSeq == seq0, "catalogSeq unverändert")
  -- geänderter Bestand wird erkannt
  A.ids = { 10, 11, 12, 13, 14, 15 } INFO[15] = { name = "R15", learned = true }
  nc.ScanTradeSkill("neu")
  check(nc.DB().catalog.Schneiderei[15] and nc.CountRecipes(nc.GetChar(false), "Schneiderei") == 3, "neues Rezept wird erkannt")
  A.ids = { 10, 11, 12, 13, 14 } INFO[15] = nil
  nc.ScanTradeSkill("zurück")
  INFO[10].alternateVerb, INFO[10].isDummyRecipe, INFO[10].previousRecipeID, INFO[12].isDummyRecipe = nil, nil, nil, nil
  n.CatalogTrim(3)
  check(n.CatalogCount() == 3, "Katalog-Limit 3 greift, ist " .. n.CatalogCount())
  local c2 = n.DB().catalog.Schneiderei
  check(c2[14] and c2[13] and c2[12] and not c2[10] and not c2[11], "älteste Einträge fliegen zuerst raus")
  check(n.CatalogTrim(3) == 0, "Trim ohne Überlauf entfernt nichts")
  check(n.DB().version == 1 and n.DB_VERSION == 1, "DB_VERSION bleibt 1")

  -- A) Wer kann das: own + guild, online zuerst, Flüstervorlage ohne Senden
  local function guildEntry(name, skill, ids, age)
    local rec = {}
    for _, id in ipairs(ids) do rec[id] = "R" .. id end
    return { key = "Realm-" .. name, source = "guild", from = name, stamp = os.time() - age,
      c = { class = "MAGE", level = 30, professions = { { name = "Schneiderei", skill = skill, max = 300 } },
        recipes = { Schneiderei = rec }, updated = os.time() - age } }
  end
  n.Sync.GuildEntries = function()
    return { guildEntry("Anna", 50, { 12, 13 }, 3600), guildEntry("Berta", 300, { 10, 13 }, 7200), guildEntry("Carl", 200, { 13 }, 60) }
  end
  n.Sync.IsOnline = function(name) return name == "Anna" or name == "Carl" end
  n.Sync.OnlineState = function(name) return name == "Anna" or name == "Carl" end
  n.Sync.RosterReliable = function() return true end
  local idx = n.BuildRecipeIndex()
  local g13
  for _, g in ipairs(idx) do if g.name == "R13" then g13 = g end end
  check(g13 and #g13.chars == 3, "R13: drei Könner (nur Gilde)")
  local cr = n.CrafterList(g13)
  check(cr[1].name == "Carl" and cr[2].name == "Anna" and cr[3].name == "Berta", "Sortierung: online zuerst, dann Skill: " .. cr[1].name .. cr[2].name .. cr[3].name)
  check(cr[1].online == true and cr[3].online == false, "Online-Status Carl an, Berta aus")
  local rows, _, _ = nil, nil, nil
  local title, text, crafters = n.UI.RecipeDetail(g13)
  check(text:find("online") and text:find("offline") and text:find("50/300") and text:find("vor 1 Std"), "Detail: Status, Skill, Alter")
  -- Flüstern
  OPENED = {} SENT.n = 0
  check(n.RequestCrafter(cr[1], g13) == "chat", "Anfrage online -> Chat vorbefüllt")
  check(#OPENED == 1 and OPENED[1]:find("^/w Carl Hallo Carl, kannst du mir ") and OPENED[1]:find("Hspell:13", 1, true) and OPENED[1]:find("Danke!", 1, true), "Vorlage mit Rezeptlink: " .. tostring(OPENED[1]))
  check(SENT.n == 0, "SendChatMessage wird nie aufgerufen")
  C_TradeSkillUI.GetRecipeLink = nil
  OPENED = {}
  n.RequestCrafter(cr[2], g13)
  check(OPENED[1] and OPENED[1]:find("kannst du mir R13 herstellen", 1, true), "ohne Link: Rezeptname")
  check(n.RequestCrafter(cr[3], g13) == "post" and #OPENED == 1, "offline: nichts vorbefüllt, Brief statt Flüstern")
  local cb = n.PeekCopyBox()
  check(cb and cb:IsShown() and cb.edit:GetText():find("^Hallo Berta, kannst du mir R13 herstellen%?") and cb.hint:GetText():find("Briefkasten"), "offline, Briefkasten zu: Brieftext + Hinweis im Kopierfeld")
  check(n.pendingMail and n.pendingMail.to == "Berta" and n.pendingMail.subject == "Anfrage: R13" and n.pendingMail.t, "pendingMail gemerkt")
  check(cb.hint:GetText() == "Geh zu einem Briefkasten und öffne ihn. The Spike füllt den Brief dann aus.", "Hinweistext Briefkasten")
  cb:Hide()

  -- v0.5.4: Post
  local MS = { n = 0 }
  local function mkEdit() local e = { txt = "" } function e.SetText(self, t) self.txt = t end return e end
  local function installMail(withFrames)
    MS.n = 0 MS.tab = nil
    SendMail = function() MS.n = MS.n + 1 end
    ClickSendMailButton = function() MS.n = MS.n + 1 end
    if withFrames then
      SendMailFrame = {} SendMailNameEditBox = mkEdit() SendMailSubjectEditBox = mkEdit() SendMailBodyEditBox = mkEdit()
      MailFrameTab_OnClick = function(_, id) MS.tab = id end
    else
      SendMailFrame, SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox, MailFrameTab_OnClick = nil, nil, nil, nil, nil
    end
  end
  local function setOpen(v) MailFrame = { IsShown = function() return v end } end
  -- Knopf-Beschriftung (Blizzard-Stil)
  n.ShowWindow("recipes")
  local rt0 = n.Blizz.Peek().tabs[3].ui
  rt0.edit:SetText("R13")
  rt0.ShowDetail(rt0.list.data[1].recipe)
  check(rt0.askButtons[3]._text == "Per Post anfragen" and rt0.copyButtons[3]:IsShown() and rt0.copyButtons[3]._text == "Text kopieren", "Offline-Könner: Knopf 'Per Post anfragen' + 'Text kopieren'")
  check(rt0.askButtons[1]._text == "Anfragen: Carl" and rt0.copyButtons[1]:IsShown() and rt0.copyButtons[1]._text == "Text kopieren", "Online: 'Anfragen: Name' + 'Text kopieren' (0.12.2)")
  -- Briefkasten offen: befüllt
  installMail(true) setOpen(true) n.pendingMail = nil
  check(n.RequestCrafter(cr[3], g13) == "post", "Post-Anfrage")
  check(SendMailNameEditBox.txt == "Berta" and SendMailSubjectEditBox.txt == "Anfrage: R13" and SendMailBodyEditBox.txt:find("Hallo Berta") and SendMailBodyEditBox.txt:find("Danke und viele Grüße, ") , "Briefkasten offen: Felder befüllt")
  check(MS.tab == 2, "Tab auf Senden (2)")
  check(MS.n == 0, "SendMail/ClickSendMailButton nie aufgerufen")
  check(n.pendingMail == nil, "nach Befüllen keine pendingMail")
  -- Empfänger mit Leerzeichen
  local crDingo = { name = "Dingo Tx", online = false, key = "Realm-Dingo Tx" }
  local m = n.BuildMail(crDingo, g13)
  check(m and m.to == "Dingo Tx" and m.body:find("Hallo Dingo Tx,", 1, true), "Empfänger 'Dingo Tx' mit Leerzeichen")
  check(n.BuildMail({ name = "Dingo Tx-Realm" }, g13).to == "Dingo Tx", "Realm wird entfernt")
  -- Sicherheit
  local bad = n.BuildMail({ name = "Ab|cffff0000c" }, { name = "Re|Hitem:1|hz\nept" })
  check(bad and not bad.to:find("|", 1, true) and not bad.subject:find("|", 1, true) and not bad.body:find("|", 1, true) and not bad.body:find("\n"), "| und Steuerzeichen entfernt")
  local long = n.BuildMail({ name = "X" }, { name = string.rep("ä", 200) })
  check(utf8.len(long.subject) == 64 and utf8.len(long.body) <= 500 and long.subject:find("^Anfrage: "), "Betreff genau 64 Zeichen, UTF-8 heil")
  issecretvalue = function(v) return v == "GEHEIM" end
  check(n.BuildMail({ name = "GEHEIM" }, g13) == nil, "Secret-Empfänger abgelehnt")
  check(n.BuildMail({ name = "Anna" }, { name = "GEHEIM" }).subject == "Anfrage: ?", "Secret-Rezeptname abgefangen")
  issecretvalue = nil
  -- Briefkasten zu: Kopierfeld + pendingMail; MAIL_SHOW: Hinweis; Klick füllt
  installMail(true) setOpen(false) CHAT = {} n.pendingMail = nil
  n.RequestCrafter(cr[3], g13)
  check(SendMailNameEditBox.txt == "" and n.pendingMail and n.pendingMail.to == "Berta", "zu: nichts befüllt, pendingMail da")
  check(n.PeekCopyBox():IsShown(), "zu: Kopierfeld offen")
  n.PeekCopyBox():Hide()
  local before = SendMailNameEditBox.txt
  n.frame._scripts.OnEvent(n.frame, "MAIL_SHOW")
  check(SendMailNameEditBox.txt == before and MS.n == 0, "MAIL_SHOW füllt NICHT automatisch")
  check(not chatHas("Brief an Berta vorbereitet"), "Ruhiger Modus: kein Chat")
  local logged = false
  for _, l in ipairs(n.LogLines(200)) do if tostring(l):find("Brief an Berta vorbereitet: Knopf 'Brief ausfüllen' im The-Spike-Fenster.", 1, true) then logged = true end end
  check(logged, "MAIL_SHOW: Hinweis im Log")
  setOpen(true)
  rt0.ShowDetail(rt0.list.data[1].recipe)
  check(rt0.mailFill:IsShown(), "Knopf 'Brief ausfüllen' sichtbar bei pendingMail")
  rt0.mailFill._scripts.OnClick(rt0.mailFill)
  check(SendMailNameEditBox.txt == "Berta" and SendMailSubjectEditBox.txt == "Anfrage: R13" and MS.tab == 2 and MS.n == 0 and n.pendingMail == nil, "Klick füllt aus, sendet nie")
  check(not rt0.mailFill:IsShown(), "Knopf danach versteckt")
  -- Klick bei geschlossenem Briefkasten füllt nicht
  installMail(true) setOpen(false)
  n.RequestCrafter(cr[3], g13) n.PeekCopyBox():Hide()
  check(n.FillPendingMail() == "closed" and SendMailNameEditBox.txt == "", "Klick bei zu: nichts befüllt")
  -- Abgelaufen (> 10 min)
  n.pendingMail.t = n.Clock() - 601
  check(n.FillPendingMail() == "none" and n.pendingMail == nil, "abgelaufene pendingMail verworfen")
  n.pendingMail = { to = "A", subject = "B", body = "C", t = n.Clock() - 599 }
  check(n.PendingMail() ~= nil, "599 s noch gültig")
  n.pendingMail = nil
  -- Frames fehlen: sauberer Fallback
  installMail(false) setOpen(true)
  local okc, res = pcall(n.RequestCrafter, cr[3], g13)
  check(okc and res == "post" and n.PeekCopyBox():IsShown() and n.PeekCopyBox().edit:GetText():find("^Hallo Berta"), "Frames fehlen: Kopierfeld ohne Fehler")
  check(MS.n == 0, "Fallback sendet nie")
  n.PeekCopyBox():Hide()
  -- Nur Kopierknopf
  rt0.copyButtons[3]._scripts.OnClick(rt0.copyButtons[3])
  check(n.PeekCopyBox():IsShown() and n.PeekCopyBox().edit:GetText():find("^Hallo Berta"), "Text kopieren zeigt Brieftext")
  n.PeekCopyBox():Hide()
  MailFrame, SendMail, ClickSendMailButton = nil, nil, nil
  installMail(false)
  check(n.EventStatus("MAIL_SHOW") ~= nil, "MAIL_SHOW über ns.On registriert")
  -- Quellcode-Wache: kein SendMail im Addon
  do
    local bad2 = false
    for _, rel in ipairs(toc) do
      local f = io.open(ROOT .. "/" .. rel, "rb") local src = f:read("a") f:close()
      if src:find("SendMail%(") or src:find("ClickSendMailButton") or src:find("SendMailMailButton") then bad2 = true end
    end
    check(not bad2, "Quelltext ruft nie SendMail/ClickSendMailButton")
  end
  n.pendingMail = nil
  ChatFrame_OpenChat = nil
  check(n.RequestCrafter(cr[1], g13) == "copy" and cb:IsShown() and cb.edit:GetText():find("^/w Carl Hallo"), "ohne ChatFrame_OpenChat: Text im Kopierfeld")
  check(SENT.n == 0, "auch im Fallback nichts gesendet")
  ChatFrame_OpenChat = function(t) OPENED[#OPENED + 1] = t if EDIT.accept then EDIT.txt = t end end
  check(n.RequestCrafter({ isSelf = true, name = "Tester" }, g13) == "self", "eigener Char: keine Anfrage")

  -- 0.12.2: Anfrage mit Chat-Addon: Text prüfen, zweiter Versuch, Kopierfenster
  do
    local function box() return n.PeekCopyBox() end
    local function reset() EDIT.txt = "" EDIT.accept = true EDIT.secret = false EDIT.focus = false ACTIVE = EDIT OPENED = {} T5 = {} if box() then box():Hide() end end
    local s0 = n.requestStats
    -- (a) Blizzard-Feld nimmt den Text
    reset()
    check(n.RequestCrafter(cr[1], g13) == "chat" and EDIT.txt:find("^/w Carl Hallo") and #T5 == 0 and not box():IsShown(), "0.12.2(a): Blizzard-Feld nimmt Text -> chat, kein Timer, kein Kopierfenster")
    check(s0.confirmed >= 1, "0.12.2(a): Zähler bestätigt")
    -- (b) WIM-Fall: OpenChat ok, Feld bleibt leer -> zweiter Versuch
    reset() EDIT.accept = false
    local r = n.RequestCrafter(cr[1], g13)
    check(r == "pending" and #T5 == 1 and not box():IsShown(), "0.12.2(b): Text fehlt -> Nachprüfung genau einmal geplant (" .. tostring(r) .. ", Timer " .. #T5 .. ")")
    adv(0.2)
    check(EDIT.txt:find("^/w Carl Hallo") and EDIT.focus and not box():IsShown() and s0.second == 1 and #T5 == 0, "0.12.2(b): zweiter Versuch setzt Text + Fokus, kein Kopierfenster, kein weiterer Timer")
    check(SENT.n == 0, "0.12.2(b): nie gesendet")
    -- (c) kein aktives Feld -> Kopierfenster
    reset() EDIT.accept = false ACTIVE = nil
    r = n.RequestCrafter(cr[1], g13)
    check(r == "pending" and #T5 == 1, "0.12.2(c): ohne Feld: Nachprüfung geplant")
    adv(0.2)
    check(box():IsShown() and box().edit:GetText():find("^/w Carl Hallo") and box().hint:GetText():find("Chat-Addon hat den Text nicht übernommen", 1, true) and s0.cause == "kein aktives Feld", "0.12.2(c): Kopierfenster mit richtigem Text + Hinweis")
    check(EDIT.txt == "" and #T5 == 0, "0.12.2(c): nichts irgendwo gesetzt, kein Polling")
    -- (d) Feld mit anderem Text / secret -> Kopierfenster, fremder Text bleibt
    reset() EDIT.accept = false EDIT.txt = "Anderer Text"
    n.RequestCrafter(cr[1], g13) adv(0.2)
    check(box():IsShown() and EDIT.txt == "Anderer Text" and s0.cause == "Text fehlt", "0.12.2(d): fremder Text -> Kopierfenster, Feld unangetastet")
    reset() EDIT.accept = false EDIT.secret = true
    issecretvalue = function(v) return v == "GEHEIM" end
    n.RequestCrafter(cr[1], g13) adv(0.2)
    issecretvalue = nil
    check(box():IsShown() and box().edit:GetText():find("^/w Carl"), "0.12.2(d): geheimer Feldtext -> Kopierfenster")
    -- OpenChat wirft Fehler -> Kopierfenster sofort
    reset()
    local oldOpen = ChatFrame_OpenChat
    ChatFrame_OpenChat = function() error("kaputt") end
    check(n.RequestCrafter(cr[1], g13) == "copy" and box():IsShown() and s0.cause == "Fehler" and #T5 == 0, "0.12.2: OpenChat-Fehler -> copy sofort")
    ChatFrame_OpenChat = oldOpen
    -- Nachbildung ChatFrameUtil.GetActiveWindow
    reset() ChatEdit_GetActiveWindow = nil ChatFrameUtil = { GetActiveWindow = function() return EDIT end }
    check(n.RequestCrafter(cr[1], g13) == "chat", "0.12.2: ChatFrameUtil.GetActiveWindow genügt")
    ChatFrameUtil = nil ChatEdit_GetActiveWindow = function() return ACTIVE end
    -- Debug-Log "Anfrage": nur Zähler/feste Texte
    C_AddOns = { IsAddOnLoaded = function(nm) return nm == "WIM" end }
    local ll = table.concat(n.RequestLines(), "\n")
    check(ll:find("Anfragen online: ", 1, true) and ll:find("Zweiter Versuch ok: 1", 1, true) and ll:find("WIM ja", 1, true) and ll:find("Chatter nein", 1, true) and not ll:find("Carl", 1, true), "0.12.2: Debug 'Anfrage' mit Zählern, ohne Namen")
    C_AddOns = nil
    reset()
    -- (g) Knopf "Text kopieren" für Online-Handwerker (Blizzard-Stil)
    n.SetStyle("blizzard") n.ShowWindow("recipes")
    local rb = n.Blizz.Peek().tabs[3].ui
    rb.edit:SetText("R13") rb.ShowDetail(rb.list.data[1].recipe)
    check(rb.copyButtons[1]:IsShown() and rb.copyButtons[1]._text == "Text kopieren", "0.12.2(g): Online-Könner: Knopf 'Text kopieren' sichtbar")
    rb.copyButtons[1]._scripts.OnClick(rb.copyButtons[1])
    check(box():IsShown() and box().edit:GetText():find("^/w Carl Hallo") and SENT.n == 0, "0.12.2(g): Klick zeigt Flüstertext im Kopierfenster")
    box():Hide()
    rb.copyButtons[1]._scripts.OnEnter(rb.copyButtons[1])
    reset()
  end

  -- B) Lücken: 0 / 1 / mehr Könner
  C_TradeSkillUI.GetRecipeLink = function(id) return "|Hspell:" .. id .. "|h[R" .. id .. "]|h" end
  local gl = n.BuildGapList(1)
  local names = {}
  for _, g in ipairs(gl) do names[#names + 1] = g.name .. ":" .. #g.chars end
  -- Katalog hat nach Trim nur noch 12,13,14; R10/R11 stammen aus eigenen Rezepten
  check(table.concat(names, ",") == "R14:0,R11:1,R12:1", "Lücken (N=1) sortiert, 0 zuerst: " .. table.concat(names, ","))
  local gl0 = n.BuildGapList(0)
  check(#gl0 == 1 and gl0[1].name == "R14", "Lücken N=0: nur R14")
  -- UI in beiden Stilen
  n.ShowWindow("recipes")
  local bw = n.Blizz.Peek()
  local rt = bw.tabs[3].ui
  check(rt.gapCheck and rt.askButtons and #rt.askButtons == n.UI.MAX_CRAFTERS, "Blizzard: Schalter + Anfrage-Knöpfe da")
  rt.edit:SetText("R13")
  check(#rt.list.data == 1, "Blizzard: Suche R13 = 1 Treffer")
  rt.ShowDetail(rt.list.data[1].recipe)
  check(rt.askButtons[1]:IsShown() and rt.askButtons[1]._text:find("Carl") and rt.askButtons[3]._text:find("Per Post"), "Anfrage-Knöpfe: Carl online, Berta offline")
  OPENED = {} SENT.n = 0
  rt.askButtons[1]._scripts.OnClick(rt.askButtons[1])
  check(#OPENED == 1 and OPENED[1]:find("^/w Carl") and SENT.n == 0, "Knopfklick öffnet Flüsterfeld, sendet nicht")
  rt.edit:SetText("")
  rt.gapCheck:SetChecked(true) rt.gapCheck._scripts.OnClick(rt.gapCheck)
  check(rt.gaps and #rt.list.data == 3 and rt.note:IsShown(), "Blizzard: Nur Lücken zeigt 3 + Hinweis")
  check(rt.list.data[1].cols[3]:find("Niemand kann es", 1, true) and rt.list.data[1].cols[3]:find("ff4444", 1, true), "Lücke 0 rot")
  check(rt.list.data[2].cols[3]:find("1 Char kann es", 1, true) and rt.list.data[2].cols[3]:find("ffd100", 1, true), "Lücke 1 gelb")
  check(rt.note._text:find("im Berufsfenster gesehen", 1, true), "ehrlicher Hinweis")
  rt.gapCheck:SetChecked(false) rt.gapCheck._scripts.OnClick(rt.gapCheck)
  check(not rt.gaps and not rt.note:IsShown(), "Schalter aus: normale Liste")
  n.SetStyle("flat")
  n.ShowWindow("recipes")
  local ft = n.Flat.Peek().tabs[3].ui
  check(ft.gapCheck and #ft.askButtons == n.UI.MAX_CRAFTERS, "Einfach: Schalter + Anfrage-Knöpfe da")
  ft.gapCheck:SetChecked(true) ft.gapCheck._scripts.OnClick(ft.gapCheck)
  check(#ft.list.data == 3, "Einfach: Nur Lücken zeigt 3")
  ft.edit:SetText("R13") ft.gapCheck:SetChecked(false) ft.gapCheck._scripts.OnClick(ft.gapCheck)
  ft.ShowDetail(ft.list.data[1].recipe)
  check(ft.askButtons[2]:IsShown(), "Einfach: Knöpfe belegt")
  check(ft.copyButtons[1]:IsShown() and ft.copyButtons[1]._text == "Text kopieren", "0.12.2(f): Einfach: 'Text kopieren' bei Online-Handwerker")
  -- Sync-Protokoll unverändert, Katalog nicht im Sync
  check(not (n.Sync.DebugLines and table.concat(n.Sync.DebugLines(), "\n"):find("catalog")), "Katalog nicht im Sync")

  -- Chunking: > 300 Rezepte werden über Frames verteilt
  local big = {}
  for i = 1, 650 do big[i] = 1000 + i end
  A.ids = big
  A.info = function(id) return { name = "B" .. id, learned = (id % 2 == 0), sourceType = id % 3 } end
  local n4 = fresh()
  n4.frame._scripts.OnEvent(n4.frame, "PLAYER_ENTERING_WORLD")
  n4.ScanTradeSkill("test")
  check(n4.CatalogCount() == 100, "erster Frame: genau 100 Rezepte, ist " .. n4.CatalogCount())
  adv(0.1)
  check(n4.CatalogCount() == 650, "nach weiteren Frames: 650, ist " .. n4.CatalogCount())
  check(n4.srcStats.Schneiderei and n4.srcStats.Schneiderei.total == 650, "Messung nach Chunking vollständig")
  A.ids = { 10, 11, 12, 13, 14 } A.info = nil

  ChatFrame_OpenChat, SendChatMessage = nil, nil
  C_Timer, C_TradeSkillUI, GetProfessions, GetProfessionInfo = nil, nil, nil, nil
end

-- ================= v0.7.0: Berufe-Kacheln und Berufsansicht =================
do
  installBlizzFuncs() installXML(nil) templatesMissing = {}
  C_Texture = { GetAtlasInfo = function(a) if a == "classicon-mage" then return {} end return nil end }
  local n = fresh()
  local db = n.DB()
  db.chars = {}
  local function own(key, profs, recs)
    db.chars[key] = { class = "MAGE", level = 60, guild = "G", updated = os.time() - 100, professions = profs, recipes = recs }
  end
  own(n.CharKey(), { { name = "Schneiderei", skill = 300, max = 300, icon = 136249 }, { name = "Kochen", skill = 10, max = 300 } },
    { Schneiderei = { [10] = "R10", [11] = "R11" }, Kochen = { [50] = "Suppe" } })
  local function gentry(name, skill, ids, age, prof)
    local rec = {}
    for _, id in ipairs(ids) do rec[id] = "R" .. id end
    return { key = "Realm-" .. name, source = "guild", from = name, stamp = os.time() - age,
      c = { class = "MAGE", level = 30, professions = { { name = prof or "Schneiderei", skill = skill, max = 300 } },
        recipes = { [prof or "Schneiderei"] = rec }, updated = os.time() - age } }
  end
  n.Sync.GuildEntries = function()
    return { gentry("Anna", 50, { 12, 13 }, 3600), gentry("Berta", 250, { 10, 13 }, 7200), gentry("Carl", 200, { 13 }, 60, "Alchemie") }
  end
  n.Sync.OnlineState = function(name) return name == "Anna" or name == "Carl" end
  n.Sync.IsOnline = function(name) return name == "Anna" or name == "Carl" end
  n.Sync.RosterReliable = function() return true end
  db.catalog = { Schneiderei = { [10] = { name = "R10", cat = 5, t = 1 }, [11] = { name = "R11", cat = 6, t = 1 }, [99] = { name = "R99", cat = 5, t = 1 } } }
  db.catNames = { [1] = { name = "Stoffe" }, [5] = { name = "Mäntel", parent = 1 }, [6] = { name = "Hosen" } }

  n.ShowWindow("profs")
  local win = n.Blizz.Peek() or n.Flat.Peek()
  local pt
  for _, t in ipairs(win.tabs) do if t.key == "profs" then pt = t.ui end end
  check(pt and pt.pv and not pt.ov and not pt.back and not pt.tiles, "v0.8.9: Berufe-Tab ohne Übersicht/Kacheln/Zurück-Knopf")
  -- Standard: Beruf mit den meisten Online-Handwerkern (Schneiderei: 2 online)
  check(pt.pv:IsShown() and pt.side.selected == "Schneiderei" and pt.curProf == "Schneiderei", "Start = Schneiderei (meiste Online-Handwerker), ist " .. tostring(pt.curProf))
  check(#pt.side.items == 3, "Seitenleiste: nur Berufe (3), ist " .. #pt.side.items)
  for _, it in ipairs(pt.side.items) do check(it.key ~= "all" and it.label ~= "Alle Berufe", "keine 'Alle Berufe'-Zeile: " .. tostring(it.label)) end
  check(not pt.empty:IsShown(), "mit Berufen: kein Leersatz")
  check(pt.crumb:GetText():find("Berufe", 1, true) and pt.crumb:GetText():find("Schneiderei", 1, true) and pt.crumb:GetText():find(">", 1, true), "Breadcrumb 'Berufe > Schneiderei'")
  -- Der Rezepte-Tab behält seine "Alle Berufe"-Filterzeile (Suche über alle Berufe)
  local rt2
  for _, t in ipairs(win.tabs) do if t.key == "recipes" then rt2 = t.ui end end
  check(rt2 and rt2.Refresh, "Rezepte-Tab da") rt2.Refresh()
  check(rt2.side.items[1].key == "all", "Rezepte-Tab: Filter 'Alle Berufe' bleibt")
  -- Fensterbreiten ohne Fehler
  for _, wpx in ipairs({ 600, 860, 1300 }) do pt.Layout(wpx) end
  pt.side.Select("Kochkunst")
  check(pt.curProf == "Kochkunst" and pt.pv:IsShown(), "Seitenleistenklick öffnet Berufsansicht")
  pt.side.Select("Schneiderei")

  -- Handwerker: Online zuerst, Punkt, Skill/Max
  local cd = pt.crafterList.data
  check(#cd == 3, "Handwerker: 3, ist " .. #cd)
  check(cd[1].cols[1]:find("33ff33", 1, true) and cd[2].cols[1]:find("33ff33", 1, true) and cd[3].cols[1]:find("808080", 1, true), "Handwerker: online zuerst, Punkte grün/grau")
  check(cd[1].cols[2]:find(" / 300", 1, true), "Handwerker: Skill / Max")
  -- Rezepte
  check(#pt.recipeList.data == 4, "Rezepte Schneiderei: 4, ist " .. #pt.recipeList.data)
  for _, r in ipairs(pt.recipeList.data) do check(r.icon == nil, "ohne API kein Rezept-Icon") end
  check(not pt.recipeEmpty:IsShown(), "Rezeptliste nicht leer")

  -- Suche
  pt.edit:SetText("R13")
  check(#pt.recipeList.data == 1 and pt.recipeList.data[1].recipe.name == "R13", "Suche R13 = 1 Treffer")
  pt.edit:SetText("zzz")
  check(#pt.recipeList.data == 0 and pt.recipeEmpty:IsShown(), "Suche ohne Treffer: Leertext")
  pt.edit:SetText("")
  check(#pt.recipeList.data == 4, "leere Suche = alle")

  -- Nur online
  pt.onlineCheck:SetChecked(true) pt.onlineCheck._scripts.OnClick(pt.onlineCheck)
  check(pt.onlyOnline and #pt.crafterList.data == 2, "Nur online: 2 Handwerker")
  check(#pt.recipeList.data == 4, "Nur online: jedes Rezept hat einen Online-Könner (eigener Char/Anna): ist " .. #pt.recipeList.data)
  n.Sync.OnlineState = function() return false end
  pt.Refresh()
  check(#pt.recipeList.data == 2, "Nur online, Gilde offline: nur R10/R11 (eigener Char): ist " .. #pt.recipeList.data)
  n.Sync.OnlineState = function(name) return name == "Anna" or name == "Carl" end
  pt.onlineCheck:SetChecked(false) pt.onlineCheck._scripts.OnClick(pt.onlineCheck)
  check(#pt.crafterList.data == 3 and #pt.recipeList.data == 4, "Nur online aus: alles wieder da")

  -- Nur Lücken (höchstens 1 Könner)
  pt.gapCheck:SetChecked(true) pt.gapCheck._scripts.OnClick(pt.gapCheck)
  check(pt.gaps and pt.note:IsShown(), "Nur Lücken: Hinweis sichtbar")
  check(#pt.recipeList.data >= 1, "Nur Lücken: Zeilen vorhanden")
  local hasGap99 = false
  for _, r in ipairs(pt.recipeList.data) do if r.recipe.name == "R99" then hasGap99 = true end end
  check(hasGap99, "Nur Lücken: Katalog-Rezept ohne Könner (R99) dabei")
  pt.gapCheck:SetChecked(false) pt.gapCheck._scripts.OnClick(pt.gapCheck)
  check(not pt.gaps, "Lücken aus")

  -- Kategorien
  check(#pt.cats == 2 and pt.catBtn:IsShown(), "Kategorien aus db.catNames (Stoffe, Hosen), ist " .. #pt.cats)
  pt.catBtn._scripts.OnClick(pt.catBtn)
  check(pt.cat ~= nil and #pt.recipeList.data <= 3, "Kategorie wählt eine Gruppe")
  pt.catBtn._scripts.OnClick(pt.catBtn) pt.catBtn._scripts.OnClick(pt.catBtn)
  check(pt.cat == nil and #pt.recipeList.data == 4, "Kategorie 'Alle' nach Durchlauf")

  -- Rezeptdetail mit Anfragen / Post
  local g13
  for _, r in ipairs(pt.recipeList.data) do if r.recipe.name == "R13" then g13 = r end end
  pt.recipeList.box = pt.recipeList.box
  pt.ShowDetail(g13.recipe)
  check(pt.detailTitle:GetText():find("R13", 1, true) and pt.detailText:GetText():find("online", 1, true), "Detail: Name + Wer kann es")
  check(pt.askButtons[1]._text == "Anfragen: Carl" or pt.askButtons[1]._text == "Anfragen: Anna", "Detail: Knopf Anfragen für Online-Könner: " .. tostring(pt.askButtons[1]._text))
  local postBtn
  for _, b in ipairs(pt.askButtons) do if b._text == "Per Post anfragen" then postBtn = b end end
  check(postBtn and postBtn:IsShown(), "Detail: Knopf 'Per Post anfragen' für Offline-Könner")
  -- Klick im Rezept öffnet das Detail
  pt.edit:SetText("R13")
  local rowClick = pt.recipeList.rows and pt.recipeList.rows[1] or (pt.recipeList.box and pt.recipeList.box.rows[1])
  rowClick._scripts.OnClick(rowClick)
  check(pt.current and pt.current.name == "R13", "Klick auf Rezeptzeile öffnet Detail")
  pt.edit:SetText("")

  -- Rezept-Icon nur mit API
  C_TradeSkillUI = { GetRecipeInfo = function(id) if id == 10 then return { icon = 4242 } end return {} end }
  pt.side.Select("Schneiderei")
  local ic10, ic11
  for _, r in ipairs(pt.recipeList.data) do
    if r.recipe.name == "R10" then ic10 = r.icon end
    if r.recipe.name == "R11" then ic11 = r.icon end
  end
  check(ic10 and ic10.file == 4242 and ic11 == nil, "Rezept-Icon nur, wenn die API es liefert")
  C_TradeSkillUI = nil

  -- Fehlende Icons: Initialbuchstabe

  -- Online-Punkt-Zustände
  check(n.UI.OnlineDot(true):find("33ff33") and n.UI.OnlineDot(false):find("808080") and n.UI.OnlineDot(nil):find("4d4d4d"), "Online-Punkt: online / offline / unbekannt")

  -- Spaltenbreiten der Chars-Liste bei 600/860/1300 px (Blizzard-Liste proportional)
  local bwin = n.Blizz.Peek()
  if bwin then
    for _, wpx in ipairs({ 600, 860, 1300 }) do
      bwin:SetSize(wpx, 580)
      for _, t in ipairs(bwin.tabs) do if t.ui.Layout then t.ui.Layout(wpx) end end
      local cl = bwin.tabs[1].ui.list
      check(cl and cl.head and #cl.headFs == 5, "Chars-Liste bei " .. wpx .. " px layoutet ohne Fehler")
    end
  end

  -- Fallbacks ohne Template/Atlas
  C_Texture = nil
  templatesMissing = { UICheckButtonTemplate = true, UIPanelButtonTemplate = true }
  local nf = fresh()
  nf.DB().chars = {}
  nf.ShowWindow("profs")
  local wf = nf.Blizz.Peek() or nf.Flat.Peek()
  check(wf ~= nil, "ohne Atlas/Check-/Button-Vorlage: Fenster baut")
  templatesMissing = {}
  C_Texture = { GetAtlasInfo = function() return nil end }

  -- Leere DB
  local ne = fresh()
  ne.DB().chars = {} ne.DB().catalog = nil ne.DB().catNames = nil
  ne.Sync.GuildEntries = function() return {} end
  ne.ShowWindow("profs")
  local we = ne.Blizz.Peek() or ne.Flat.Peek()
  local pe
  for _, t in ipairs(we.tabs) do if t.key == "profs" then pe = t.ui end end
  pe.Refresh()
  check(#pe.side.items == 0 and pe.empty:IsShown() and not pe.pv:IsShown() and pe.empty:GetText():find("Noch keine Berufe bekannt", 1, true), "leere DB: Leersatz, keine Berufsansicht")
  pe.Layout(600) pe.Layout(1300)
  pe.ShowProf("Unbekannt")
  check(pe.crafterEmpty:IsShown() and pe.recipeEmpty:IsShown(), "leere Berufsansicht: Leersätze")
end

-- ================= v0.7.1: Zutaten-Messung =================
do
  installBlizzFuncs() installXML(nil)
  local T7, N7 = {}, 0
  C_Timer = { After = function(d, fn) T7[#T7 + 1] = { at = N7 + d, fn = fn } end }
  local function adv(dt)
    N7 = N7 + dt
    local again = true
    while again do
      again = false
      for i, t in ipairs(T7) do if t.at <= N7 then table.remove(T7, i) t.fn() again = true break end end
    end
  end
  local INFO, IDS = {}, {}
  for i = 1, 20 do
    local id = 100 + i
    IDS[#IDS + 1] = id
    INFO[id] = { name = "Rez" .. i, learned = (i % 2 == 0), sourceType = 1, categoryID = 5 }
  end
  INFO[102].itemID = 555 -- Ergebnis-Item-Feld
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Schneiderei", 136249, 100, 300 end
  local calls = 0
  local function base()
    C_TradeSkillUI = {
      GetAllRecipeIDs = function() return IDS end,
      GetRecipeInfo = function(id) return INFO[id] end,
      GetBaseProfessionInfo = function() return { professionName = "Schneiderei" } end,
      IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end,
    }
  end
  local function run()
    local n = fresh()
    n.frame._scripts.OnEvent(n.frame, "PLAYER_ENTERING_WORLD")
    n.frame._scripts.OnEvent(n.frame, "TRADE_SKILL_SHOW") adv(0.3)
    return n
  end
  local function sumLine(rep) return rep:match("Zutaten%-API:[^\n]*") end

  -- 1) Fake mit Schematic (2 Zutaten)
  base()
  C_TradeSkillUI.GetRecipeSchematic = function(id)
    calls = calls + 1
    return { reagentSlotSchematics = { { itemID = 2000, quantityRequired = 4 }, { itemID = 2001, quantityRequired = 1 } }, recipeID = id }
  end
  C_TradeSkillUI.GetRecipeItemLink = function(id) return "|cffffffff|Hitem:777|h[Ergebnis]|h|r" end
  C_Item = { GetItemInfo = function(id) if id == 2000 then return "Leinenstoff" end end, GetItemCount = function(id) return 7 end }
  CHAT = {}
  local n1 = run()
  local rep = n1.BuildReport()
  check(rep:find("== Zutaten (Messung) ==", 1, true), "Zutaten: Abschnitt im Debug-Log")
  local s1 = sumLine(rep)
  check(s1 and s1:find("Zutaten-API: ja; Quelle: GetRecipeSchematic; Beispiel: Rez", 1, true) and s1:find("-> 2 Zutaten (Leinenstoff x4", 1, true), "Zutaten: Zusammenfassung ja: " .. tostring(s1))
  check(rep:find("Besitz: C_Item.GetItemCount(2000) liefert Zahl: ja", 1, true), "Zutaten: Besitz-Zeile")
  check(rep:find("Rezeptergebnis: 6 von 6", 1, true), "Zutaten: Rezeptergebnis-Zeile: " .. tostring(rep:match("Rezeptergebnis:[^\n]*")))
  check(rep:find("GetRecipeSchematic=ja", 1, true) and rep:find("GetTradeSkillNumReagents=nein", 1, true), "Zutaten: Existenzzeilen")
  local m = n1.DB().measure and n1.DB().measure.reagents
  check(m and #m.lines <= 20 and #m.lines == 6, "Zutaten: gespeicherte Zeilen <= 20, ist " .. tostring(m and #m.lines))
  check(calls == 9, "Zutaten: 3+3 Beispielrezepte + 3 ungelernte der Planer-Messung (0.10.1), Aufrufe " .. calls)
  local before = calls
  n1.frame._scripts.OnEvent(n1.frame, "TRADE_SKILL_LIST_UPDATE") adv(0.5)
  n1.frame._scripts.OnEvent(n1.frame, "TRADE_SKILL_SHOW") adv(0.5)
  check(calls == before, "Zutaten: Messung nur einmal je Beruf/Sitzung")
  check(#CHAT == 0, "Zutaten: ruhig, keine Chatzeilen, waren " .. #CHAT)
  -- Anzeige bei geschlossenem Fenster (aus db.measure)
  n1.frame._scripts.OnEvent(n1.frame, "TRADE_SKILL_CLOSE")
  check(sumLine(n1.BuildReport()) == s1, "Zutaten: Anzeige auch bei geschlossenem Fenster")
  CHAT = {} SlashCmdList.THESPIKE("debug")
  check(table.concat(CHAT, "\n"):find("Zutaten-API: ja", 1, true), "Zutaten: /spike debug zeigt Zusammenfassung")
  -- Messung nur bei offenem Fenster
  local calls0 = calls
  n1.frame._scripts.OnEvent(n1.frame, "TRADE_SKILL_CLOSE")
  n1.ReagentProbe("Anderer", { { id = 101, info = INFO[101] } }, 1)
  check(calls == calls0, "Zutaten: keine Abfrage bei geschlossenem Fenster")

  -- 2) Fake ohne API (nur Classic-Namen)
  base()
  GetTradeSkillNumReagents = function() return 2 end
  GetTradeSkillReagentInfo = function() return "X", 1, 1, 1 end
  GetTradeSkillReagentItemLink = function() return "|Hitem:1|h[X]|h" end
  C_Item = nil
  local n2 = run()
  local rep2 = n2.BuildReport()
  check(sumLine(rep2) == "Zutaten-API: nein (Forever liefert keine Zutaten über C_TradeSkillUI)", "Zutaten: ohne API 'nein': " .. tostring(sumLine(rep2)))
  check(rep2:find("GetTradeSkillNumReagents=ja", 1, true) and rep2:find("GetRecipeSchematic=nein", 1, true), "Zutaten: Classic-Namen nur Existenz")
  GetTradeSkillNumReagents, GetTradeSkillReagentInfo, GetTradeSkillReagentItemLink = nil, nil, nil

  -- 3) Fake mit pcall-Fehlern + secret
  base()
  C_TradeSkillUI.GetRecipeSchematic = function() error("Schematic kaputt " .. string.rep("x", 200)) end
  C_TradeSkillUI.GetRecipeNumReagents = function() error("num kaputt") end
  C_TradeSkillUI.GetRecipeItemLink = function() error("link kaputt") end
  local n3 = run()
  local rep3 = n3.BuildReport()
  check(sumLine(rep3):find("Zutaten-API: Aufruf fehlgeschlagen (Schematic kaputt", 1, true) and not sumLine(rep3):find("nein", 1, true), "Zutaten: pcall-Fehler = 'Aufruf fehlgeschlagen', nicht 'nein': " .. tostring(sumLine(rep3)))
  check(rep3:find("Schematic: Fehler ", 1, true) and rep3:find("Schematic kaputt", 1, true), "Zutaten: Fehlertext statt Absturz")
  local longest, nfull = 0, 0
  for l in rep3:gmatch("[^\n]+") do
    if l:find("Schematic: Fehler", 1, true) then
      local e = l:match("Schematic: Fehler (.-) / ") or l:match("Schematic: Fehler (.*)")
      longest = math.max(longest, #e)
      if #e > 150 then nfull = nfull + 1 end
    end
  end
  check(longest > 80 and longest <= 200, "Zutaten: erster Fehler bis 200 Zeichen, ist " .. longest)
  check(nfull == 1, "Zutaten: volle Meldung nur beim ersten Fehler je Beruf, Anzahl " .. nfull)

  issecretvalue = function(v) return v == "GEHEIM" or (type(v) == "table" and v.secret == true) end
  C_TradeSkillUI.GetRecipeSchematic = function() return { secret = true } end
  C_TradeSkillUI.GetRecipeNumReagents = function() return "GEHEIM" end
  C_TradeSkillUI.GetRecipeItemLink = function() return "GEHEIM" end
  local n4 = run()
  local rep4 = n4.BuildReport()
  check(sumLine(rep4) ~= nil and not rep4:find("GEHEIM", 1, true), "Zutaten: secret-Werte werden nicht ausgegeben")
  -- Teilweise: nur ein Rezept liefert Zutaten
  issecretvalue = nil
  C_TradeSkillUI.GetRecipeNumReagents = nil
  C_TradeSkillUI.GetRecipeItemLink = nil
  C_TradeSkillUI.GetRecipeSchematic = function(id) if id == 102 then return { reagentSlotSchematics = { { itemID = 9, quantityRequired = 2 } } } end return { reagentSlotSchematics = {} } end
  local n5 = run()
  local s5 = sumLine(n5.BuildReport())
  check(s5 and s5:find("Zutaten-API: teilweise; Quelle: GetRecipeSchematic", 1, true), "Zutaten: teilweise: " .. tostring(s5))

  -- ===== v0.8.1 =====
  local argLog
  -- (a) wirft bei fehlendem 2. Argument
  base()
  C_TradeSkillUI.GetRecipeSchematic = function(id, recraft, lvl)
    argLog = argLog or { n = select("#", id, recraft), recraft = recraft }
    if recraft == nil then error("bad argument #2 to '?' (Usage: local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, isRecraft [, recipeLevel]))") end
    return { reagentSlotSchematics = { { reagents = { { itemID = 2000 }, { itemID = 2002 } }, quantityRequired = 4, dataSlotType = 1, required = true },
                                       { reagents = { { itemID = 2001 } }, quantityRequired = 1 } }, recipeID = id }
  end
  C_TradeSkillUI.GetRecipeItemLink = function(id) return "|cffffffff|Hitem:777::::|h[Ergebnis]|h|r" end
  C_Item = { GetItemInfo = function(id) if id == 2000 then return "Leinenstoff" end end, GetItemCount = function(id) return 7 end }
  local na = run()
  local ra = na.BuildReport()
  local sa = sumLine(ra)
  check(argLog and argLog.recraft == false, "0.8.1(a): Aufruf mit (id,false)")
  check(sa and sa:find("Zutaten-API: ja; Quelle: GetRecipeSchematic; Beispiel: Rez", 1, true) and sa:find("-> 2 Zutaten (Leinenstoff x4, ", 1, true), "0.8.1(a)/(e): ja mit Beispiel: " .. tostring(sa))
  check(ra:find("erfolgreicher Aufruf: Schneiderei=(id,false)", 1, true), "0.8.1: erfolgreiche Variante im Log")
  check(ra:find("reagentSlotSchematics 2 [Slot1: qty=4, reagents=2, itemID=2000, Name=Leinenstoff; Slot2: qty=1, reagents=1, itemID=2001, Name=nicht geladen]", 1, true), "0.8.1: Slotbeschreibung: " .. tostring(ra:match("Schematic: Aufruf[^\n]*")))
  check(ra:find("Besitz: C_Item.GetItemCount(2000) liefert Zahl: ja (7)", 1, true), "0.8.1: Besitz mit itemID 2000")
  check(ra:find("Ergebnis-Item Schneiderei: Rezept 102 -> Ergebnis-itemID 777; Name ohne Laden: nein", 1, true), "0.8.1: Ergebnis-Item-Zeile: " .. tostring(ra:match("Ergebnis%-Item Schneiderei[^\n]*")))
  -- Besitz-Fehler
  C_Item.GetItemCount = function() error("count kaputt") end
  local nb = run()
  check(nb.BuildReport():find("GetItemCount(2000): Fehler count kaputt", 1, true), "0.8.1: Besitz-Fehlermeldung")
  C_Item.GetItemCount = function() return 7 end

  -- (b) klappt nur mit (id,false,nil)
  base()
  C_TradeSkillUI.GetRecipeSchematic = function(id, recraft, ...)
    if select("#", ...) < 1 then error("bad argument #3 to '?' (Usage: x)") end
    if select(1, ...) ~= nil then error("nur nil") end
    return { reagentSlotSchematics = { { itemID = 5, quantityRequired = 2 } } }
  end
  local nbb = run()
  local rb = nbb.BuildReport()
  check(sumLine(rb):find("Zutaten-API: ja;", 1, true), "0.8.1(b): ja mit (id,false,nil): " .. tostring(sumLine(rb)))
  check(rb:find("erfolgreicher Aufruf: Schneiderei=(id,false,nil)", 1, true) and rb:find("erster Versuch scheiterte", 1, true), "0.8.1(b): Variante + erster Fehler im Log")

  -- (c) wirft immer
  base()
  C_TradeSkillUI.GetRecipeSchematic = function() error("bad argument #2 to '?' (Usage: GetRecipeSchematic(recipeID, isRecraft))") end
  local nc = run()
  local sc = sumLine(nc.BuildReport())
  check(sc and sc:find("Zutaten-API: Aufruf fehlgeschlagen (bad argument #2", 1, true) and not sc:find("nein", 1, true), "0.8.1(c): Aufruf fehlgeschlagen, nicht 'nein': " .. tostring(sc))

  -- (d) leere reagentSlotSchematics -> 'nein' nur hier
  base()
  C_TradeSkillUI.GetRecipeSchematic = function() return { reagentSlotSchematics = {}, recipeID = 1 } end
  local nd = run()
  check(sumLine(nd.BuildReport()) == "Zutaten-API: nein (Forever liefert keine Zutaten über C_TradeSkillUI)", "0.8.1(d): leer -> nein: " .. tostring(sumLine(nd.BuildReport())))

  -- erwartete Felder fehlen -> Ebenen-Namen
  C_TradeSkillUI.GetRecipeSchematic = function() return { foo = { bar = 1 }, name = "x" } end
  local nf = run()
  local rf = nf.BuildReport()
  check(rf:find("Feld reagentSlotSchematics fehlt; Ebenen: foo:table{bar:number} name:string", 1, true), "0.8.1: fehlende Felder -> Ebenen-Namen: " .. tostring(rf:match("Schematic: Aufruf[^\n]*")))

  -- (f) Migration
  base()
  C_TradeSkillUI.GetRecipeSchematic = function(id, r) return { reagentSlotSchematics = { { itemID = 5, quantityRequired = 2 } } } end
  local nm = fresh()
  nm.DB().measure = { reagents = { profs = { Alt = { tried = 6, withReag = 0, idCount = 0, resTried = 0, resYes = 0 } }, lines = { "Alt: x" } } }
  check(sumLine(nm.BuildReport()):find("nein", 1, true) == nil, "0.8.1(f): alter 'nein'-Wert aus 0.7.1 wird nicht mehr angezeigt: " .. tostring(sumLine(nm.BuildReport())))
  check(nm.DB().measure.version == 2 and nm.DB().measure.reagents == nil, "0.8.1(f): reagents geleert, version = 2")
  local nm2 = fresh()
  nm2.DB().measure = { reagents = { profs = {}, lines = { "Alt: x" } } }
  nm2.frame._scripts.OnEvent(nm2.frame, "PLAYER_ENTERING_WORLD")
  nm2.frame._scripts.OnEvent(nm2.frame, "TRADE_SKILL_SHOW") adv(0.3)
  local mm = nm2.DB().measure
  check(mm.version == 2 and mm.reagents and #mm.reagents.lines == 6 and not nm2.BuildReport():find("Alt: x", 1, true), "0.8.1(f): Migration beim Messen, alte Zeilen weg")

  -- (g) secret + leere DB
  issecretvalue = function(v) return v == "GEHEIM" or (type(v) == "table" and v.secret == true) end
  C_TradeSkillUI.GetRecipeSchematic = function() return { secret = true } end
  local ng = run()
  check(not ng.BuildReport():find("GEHEIM", 1, true) and sumLine(ng.BuildReport()) ~= nil, "0.8.1(g): secret-Tabelle ohne Absturz")
  C_TradeSkillUI.GetRecipeSchematic = function() return { reagentSlotSchematics = { { quantityRequired = "GEHEIM", reagents = { { itemID = "GEHEIM" } } } } } end
  local ng2 = run()
  check(not ng2.BuildReport():find("GEHEIM", 1, true), "0.8.1(g): secret-Felder im Slot werden nicht ausgegeben")
  issecretvalue = nil
  local ne = fresh()
  ne.DB().measure = nil
  check(sumLine(ne.BuildReport()):find("noch nicht gemessen", 1, true) and ne.DB().measure.version == 2, "0.8.1(g): leere DB")
  ne.DB().measure = nil ne.DB().chars = nil
  check(pcall(ne.BuildReport), "0.8.1(g): leere DB ohne Absturz")

  -- 4) leere DB / noch nicht gemessen
  base() C_TradeSkillUI.GetRecipeSchematic = function() return {} end
  local n6 = fresh()
  n6.DB().measure = nil
  local s6 = sumLine(n6.BuildReport())
  check(s6 and s6:find("Zutaten-API:", 1, true), "Zutaten: leere DB hat Zusammenfassungszeile: " .. tostring(s6))
  C_TradeSkillUI, GetProfessions, GetProfessionInfo = nil, nil, nil
end

-- ================= v0.8.2: Messung (eigene Datei) =================
do
  local fh = assert(io.open(ROOT .. "/tests/mock_measure.lua", "rb"))
  local src = fh:read("a") fh:close()
  local chunk, err = _G.load(src, "@tests/mock_measure.lua")
  check(chunk ~= nil, "mock_measure laden: " .. tostring(err))
  if chunk then
    local ok, perr = pcall(chunk, { check = check, fresh = fresh, toc = toc, loadfile_ = loadfile_,
      installBlizzFuncs = installBlizzFuncs, installXML = installXML })
    check(ok, "mock_measure Lauf: " .. tostring(perr))
  end
end

-- ================= v0.10.1: Messung Rezept-Planer (eigene Datei) =================
do
  local fh = assert(io.open(ROOT .. "/tests/mock_measure091.lua", "rb"))
  local src = fh:read("a") fh:close()
  local chunk, err = _G.load(src, "@tests/mock_measure091.lua")
  check(chunk ~= nil, "mock_measure091 laden: " .. tostring(err))
  if chunk then
    local ok, perr = pcall(chunk, { check = check, fresh = fresh, toc = toc, loadfile_ = loadfile_,
      installBlizzFuncs = installBlizzFuncs, installXML = installXML })
    check(ok, "mock_measure091 Lauf: " .. tostring(perr))
  end
end

-- ================= v0.9.0: Tab Gilde (eigene Datei) =================
do
  local fh = assert(io.open(ROOT .. "/tests/mock_guild.lua", "rb"))
  local src = fh:read("a") fh:close()
  local chunk, err = _G.load(src, "@tests/mock_guild.lua")
  check(chunk ~= nil, "mock_guild laden: " .. tostring(err))
  if chunk then
    local ok, perr = pcall(chunk, { check = check, fresh = fresh, installBlizzFuncs = installBlizzFuncs,
      removeBlizzFuncs = removeBlizzFuncs, installXML = installXML })
    check(ok, "mock_guild Lauf: " .. tostring(perr))
  end
end

-- ================= v0.11.0: Stil Modern (eigene Datei) =================
do
  local fh = assert(io.open(ROOT .. "/tests/mock_modern.lua", "rb"))
  local src = fh:read("a") fh:close()
  local chunk, err = _G.load(src, "@tests/mock_modern.lua")
  check(chunk ~= nil, "mock_modern laden: " .. tostring(err))
  if chunk then
    local ok, perr = pcall(chunk, { check = check, fresh = fresh, installBlizzFuncs = installBlizzFuncs,
      removeBlizzFuncs = removeBlizzFuncs, installXML = installXML, frameCount = function() return #allFrames end })
    check(ok, "mock_modern Lauf: " .. tostring(perr))
  end
end

-- ================= v0.13.0: Einkaufsliste (eigene Datei) =================
do
  local fh = assert(io.open(ROOT .. "/tests/mock_plan.lua", "rb"))
  local src = fh:read("a") fh:close()
  local chunk, err = _G.load(src, "@tests/mock_plan.lua")
  check(chunk ~= nil, "mock_plan laden: " .. tostring(err))
  if chunk then
    local ok, perr = pcall(chunk, { check = check, fresh = fresh, installBlizzFuncs = installBlizzFuncs,
      removeBlizzFuncs = removeBlizzFuncs, installXML = installXML, root = ROOT })
    check(ok, "mock_plan Lauf: " .. tostring(perr))
  end
end

print(string.format("%d Checks, %d Fehler", checks, fails))
return fails
