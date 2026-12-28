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
function Region:GetWidth() return self._w end
function Region:GetCenter() return 500, 400 end
function Region:SetMinMaxValues(a, b) self._min, self._max = a, b if self._val > b then self._val = b end end
function Region:SetValue(v) self._val = v if self._scripts.OnValueChanged then self._scripts.OnValueChanged(self, v) end end
function Region:GetValue() return self._val end
function Region:GetPoint() return "CENTER", nil, "CENTER", 12, -34 end
function Region:CreateTexture() return newRegion("Texture", self) end
function Region:CreateFontString() return newRegion("FontString", self) end
function Region:GetNormalTexture() return {} end
function Region:GetThumbTexture() return newRegion("Texture", self) end
function Region:NumLines() return 0 end
Region.SetBackdrop = nil -- wie ohne Mixin; ApplyBackdrop muss auf Textur ausweichen
function Region:SetFrameStrata() end

local templatesMissing = {}
function CreateFrame(kind, name, parent, template)
  if template and templatesMissing[template] then error("Unbekanntes Template: " .. template) end
  local f = newRegion(kind, parent)
  if name then _G[name] = f end
  return f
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
function GetAddOnMetadata() return "0.2.0" end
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
check(#toc == 7, "TOC hat 7 Lua-Dateien, hat " .. #toc)

local ns = {}
for _, rel in ipairs(toc) do local ok, err = pcall(loadfile_, rel, ns) check(ok, "laden " .. rel .. ": " .. tostring(err)) end

local function fire(ev, ...) ns.frame._scripts.OnEvent(ns.frame, ev, ...) end

-- Fall 0: leere DB (nil SavedVariables), Realm leer -> Fallback-Key
fire("ADDON_LOADED", "TheSpike")
check(ns.loaded, "ADDON_LOADED")
check(ns.CharKey() == "Forever-Tester", "CharKey Fallback: " .. tostring(ns.CharKey()))
check(#ns.GetAllChars() == 0, "leere DB")
check(ns.ShowWindow(), "ShowWindow bei leerer DB")
local w = ns.GetWindow()
check(w:IsShown(), "Fenster offen")
check(#w.tabs == 3, "3 Tabs")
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
check(cl.slider._max == 64 - 21, "Slider-Max")
cl.rows[1]._scripts.OnMouseWheel(cl.rows[1], -1)
check(cl.offset == 3, "Mausrad scrollt: " .. cl.offset)
cl.slider:SetValue(100) check(cl.offset == 43, "Slider klemmt: " .. cl.offset)
check(cl.rows[1].data == cl.data[44], "Zeilen zeigen Offset")

-- Berufe-Tab
ns.ShowWindow("profs")
local pd = w.tabs[2].ui.list.data
check(pd[1].header and pd[1].cols[1]:find("Schneiderei"), "Berufe: Header")
check(pd[2].cols[3] == "300 / 300", "Berufe: bester zuerst")

-- Slash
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
check(ns2.ShowWindow("recipes", "x"), "Fenster ohne Templates")

print(string.format("%d Checks, %d Fehler", checks, fails))
return fails
