-- Mock-Test Stil "Modern" (v0.11.0). Wird aus mock_ui.lua geladen (Argument: Hilfsfunktionen).
local H = ...
local check, fresh = H.check, H.fresh

local function frameCount() return H.frameCount() end

H.removeBlizzFuncs()
local n = fresh()
local T = n.Theme
check(T ~= nil and n.W ~= nil and n.Modern ~= nil, "Modern: Theme, Widgets, Backend geladen")

-- Standardwerte der DB (Entscheidung 29.12.): Nacht + Gold, Fensterstil bleibt Blizzard
local s = n.Settings()
check(s.scheme == "night", "Modern: DB-Standard scheme=night, ist " .. tostring(s.scheme))
check(s.accent == "gold", "Modern: DB-Standard accent=gold, ist " .. tostring(s.accent))
check(n.GetStyle() == "blizzard", "Modern: Standard-Fensterstil bleibt blizzard")
s.scheme, s.accent = "kaputt", 5
n.Settings()
check(s.scheme == "night" and s.accent == "gold", "Modern: ungültige Werte fallen auf Nacht/Gold")

-- Token-Auflösung
local function hex(tok) return T.Hex(tok) end
check(hex("panel") == "111520" and hex("bg") == "0e121b" and hex("sidebar") == "0a0d14", "Token Nacht: panel/bg/sidebar")
check(hex("footer") == "0b0f17" and hex("control") == "151b27" and hex("header") == "171f33", "Token Nacht: footer/control/header")
check(hex("accent") == "e6b85a" and hex("onAccent") == "07131c", "Token Gold + Schrift darauf")
check(hex("text") == "f2f5fb" and hex("textDim") == "bcc5d8" and hex("textMuted") == "8d97ad", "Token Text")
check(hex("success") == "6bd999" and hex("warning") == "f2b84b" and hex("danger") == "f06f6f", "Token Status")
local r, g, b, a = T.Color("hover")
check(r == 1 and g == 1 and b == 1 and a == 0.06, "Wash hover = Weiß 6 %")
check(select(4, T.Color("selected")) == 0.11 and select(4, T.Color("border")) == 0.10, "Washes selected/border")
check(select(4, T.Color("accentWash")) == 0.16, "Akzent-Wash 16 %")
T.Color("gibtsnicht")
check(T.missing.gibtsnicht, "unbekannter Token wird gemeldet")

-- Fenster bauen (Stil modern)
n.Settings().style = "modern"
check(n.ActiveStyle() == "modern", "Stil modern aktiv")
local before = H.frameCount()
check(n.ShowWindow("chars"), "ShowWindow Modern")
local win = n.Modern.Peek()
check(win and win:IsShown() and win == n.GetWindow(), "Modern-Fenster offen")
check(n.Blizz.Peek() == nil and n.Flat.Peek() == nil, "andere Stile nicht gebaut")
check(UISpecialFrames[1] == "TheSpikeModernFrame", "ESC schließt (UISpecialFrames)")
check(#win.tabs == 4 and win.tabs[4].key == "patchnotes", "4 Seiten, Patchnotes zuletzt")
check(win.title._text == "Gilde", "Seitentitel Gilde: " .. tostring(win.title._text))
check(win.syncButton ~= nil and win.settingsPage ~= nil, "Fußzeilenknopf + Einstellungsseite")

-- Seitenwechsel
for _, key in ipairs({ "profs", "recipes", "patchnotes", "settings", "chars" }) do
  n.ShowWindow(key)
  check(win.activeKey == key, "Seite " .. key)
  check(win.settingsPage:IsShown() == (key == "settings"), "Einstellungsseite nur bei settings (" .. key .. ")")
end

-- Schrift >= 11 px
local small = 0
for _, f in ipairs(T.Fonts()) do if f.size < 11 then small = small + 1 end end
check(small == 0 and #T.Fonts() > 20, "alle FontStrings >= 11 px (" .. #T.Fonts() .. " geprüft)")

-- Live-Umfärben: Painter malt alle Regionen neu
local function lastColor(tex) return tex._r, tex._g, tex._b end
local probe = win.bg
local seen = {}
probe.SetColorTexture = function(self, r, g, b, a) seen = { r, g, b, a } end
T.SetScheme("dusk")
check(seen[1] and math.abs(seen[1] - 0x16 / 255) < 0.002 and math.abs(seen[3] - 0x2a / 255) < 0.002, "Dusk: Fensterfläche live umgefärbt")
check(n.Settings().scheme == "dusk", "Schema gespeichert")
local acc
win.syncButton.bg.SetColorTexture = function(self, r, g, b, a) acc = { r, g, b } end
T.SetAccent("blue")
check(acc and math.abs(acc[1] - 0x5c / 255) < 0.002, "Blau: primärer Knopf live umgefärbt")
T.SetAccent("gold") T.SetScheme("night")
check(acc and math.abs(acc[1] - 0xe6 / 255) < 0.002, "Gold zurück")
check(not T.SetScheme("xyz") and not T.SetAccent("xyz"), "ungültiges Schema/Akzent abgelehnt")

-- Kapsel: Teile ohne Nahtlücke bei 20/36/120 px
for _, w in ipairs({ 20, 36, 120 }) do
  local a1, m, c = T.CapsuleParts(w, 20)
  check(a1 + m + c == math.max(w, 20) and a1 == 10 and c == 10 and m >= 0, "Kapsel " .. w .. " px ohne Lücke (" .. a1 .. "+" .. m .. "+" .. c .. ")")
end
local cap = T.Capsule(win, 18, "track")
check(#cap.parts == 3 and cap.disc, "Kapsel besteht aus drei Teilen derselben Scheibe")

-- Widgets
local f = win
local sw = n.W.Switch(f, function(on) f.swOn = on end)
sw._scripts.OnClick(sw)
check(sw.on and f.swOn == true, "Schalter an")
sw._scripts.OnClick(sw)
check(not sw.on and f.swOn == false, "Schalter aus")
local got
local sl = n.W.Slider(f, 220, 80, 130, 5, function(v) got = v end, 100, function(x) return x .. " %" end)
sl.SetValue(112)
check(sl.value == 110 and got == 110, "Regler rastet auf Schritt 5: " .. tostring(sl.value))
sl._scripts.OnMouseWheel(sl, 1)
check(sl.value == 115, "Regler Mausrad")
sl._scripts.OnMouseDown(sl, "RightButton")
check(sl.value == 100, "Regler Rechtsklick = Standard")
sl.SetValue(500)
check(sl.value == 130, "Regler Obergrenze")
local pick
local seg = n.W.Segment(f, { { key = "a", label = "A" }, { key = "b", label = "B" } }, 60, function(k) pick = k end)
seg.buttons[2]._scripts.OnClick(seg.buttons[2])
check(pick == "b" and seg.selected == "b", "Segment wählt")
local chip = n.W.Chip(f, 70, "neutral")
chip.SetKind("accent", "accent")
check(chip.kind == "accent", "Chip Art")
local btn = n.W.Button(f, "X", 80, "primary", function() f.clicked = true end)
btn._scripts.OnClick(btn)
check(f.clicked, "Knopf klickt")
btn.SetEnabled(false)
f.clicked = false
btn._scripts.OnClick(btn)
check(not f.clicked, "deaktivierter Knopf klickt nicht")
local card = n.W.Card(f, "Titel")
local row = card.Row("Label", "Hilfe")
row.SetModified(true)
check(row.bar:IsShown() and #card.rows == 1 and card.h == 80, "Karte/Zeile/Balken bei Abweichung")
local menu = n.W.Menu(f, { { key = "a", label = "A" }, { key = "b", label = "B" } }, "a", function(k) f.menuPick = k end)
menu.rows[2]._scripts.OnClick(menu.rows[2])
check(f.menuPick == "b" and n.W.menu == nil, "Menü wählt und schließt")
local pg = n.W.Progress(f, 100)
pg.SetValue(2)
check(pg.fill:IsShown(), "Fortschritt")

-- Einstellungen
n.ShowWindow("settings")
local v = win.settingsPage.v
check(v ~= nil, "Einstellungsseite gebaut")
check(v.scheme.selected == "night" and v.accent.selected == "gold", "Einstellungen zeigen Nacht + Gold")
check(not v.schemeRow.bar:IsShown() and not v.accentRow.bar:IsShown(), "Standard: kein Abweichungsbalken")
v.accent.buttons[1]._scripts.OnClick(v.accent.buttons[1])
check(n.Settings().accent == "blue" and v.accentRow.bar:IsShown(), "Akzent Blau gesetzt, Balken sichtbar")
v.scheme.buttons[1]._scripts.OnClick(v.scheme.buttons[1])
check(n.Settings().scheme == "dusk" and v.schemeRow.bar:IsShown(), "Schema Dusk gesetzt")
v.accentRow._scripts.OnMouseUp(v.accentRow, "RightButton")
check(n.Settings().accent == "gold" and not v.accentRow.bar:IsShown(), "Rechtsklick = Standard Gold")
v.quiet.sw._scripts.OnClick(v.quiet.sw)
check(n.Quiet() == false, "Ruhiger Modus aus über Schalter")
v.quiet.sw._scripts.OnClick(v.quiet.sw)
v.scale.SetValue(110)
check(math.abs(n.GetScale() - 1.1) < 0.001, "Skalierung 110 %")

-- Zurücksetzen mit Bestätigungsdialog
n.DB().chars["Realm-Bob"] = { class = "WARRIOR", level = 20, professions = {}, recipes = {} }
v.resetButton._scripts.OnClick(v.resetButton)
local dlg = win.tsConfirm
check(dlg and dlg:IsShown(), "Bestätigungsdialog offen")
dlg.ok._scripts.OnClick(dlg.ok)
check(not dlg:IsShown(), "Dialog geschlossen")
check(n.Settings().scheme == "night" and n.Settings().accent == "gold", "Reset: Nacht + Gold wiederhergestellt")
check(n.DB().chars["Realm-Bob"] ~= nil, "Reset löscht keine Chars")
check(n.GetStyle() == "modern", "Reset: Fensterstil zurück auf Standard (modern)")

-- Stilwechsel baut ohne doppelte Frames um
n.SetStyle("modern")
n.ShowWindow("chars")
local mw = n.Modern.Peek()
local c1 = H.frameCount()
n.SetStyle("flat")
check(n.Flat.Peek() and n.Flat.Peek():IsShown() and not mw:IsShown(), "Modern -> Einfach")
n.SetStyle("modern")
local c2 = H.frameCount()
check(n.Modern.Peek() == mw and mw:IsShown(), "Einfach -> Modern: dasselbe Fenster, keine Neubauten")
n.SetStyle("flat") n.SetStyle("modern")
check(H.frameCount() == c2, "wiederholter Wechsel erzeugt keine neuen Frames")

-- Rückfälle: keine Texturen, keine Animation, keine Templates, leere DB
local n2 = fresh()
n2.Settings().style = "modern"
local oldCreate = CreateFrame
n2.DB().chars = {}
check(n2.ShowWindow(), "leere DB: Fenster öffnet")
local w2 = n2.Modern.Peek()
check(w2 and w2:IsShown(), "leere DB: Fenster sichtbar")
local pnPending = n2.Patchnotes and n2.Patchnotes.Pending()
check(pnPending == nil or pnPending == true or pnPending == false, "Patchnotes-Zustand abfragbar")

-- Fehlende Textur: Glyph fällt auf Text zurück, nie ein leeres Quadrat
local failTex = {}
local tex = w2:CreateTexture()
tex.SetTexture = function() error("Textur fehlt") end
w2.CreateTexture = function() return tex end
local gl = n2.Theme.Glyph(w2, "check", 16, "text")
check(gl._text == "v" and gl.tsGlyph == "check", "fehlende Textur: Text-Ersatz statt leerem Quadrat")
w2.CreateTexture = nil

-- Animation ohne Unterstützung
w2.CreateAnimationGroup = function() error("keine Animation") end
check(n2.Theme.FadeIn(w2) == false, "Animation scheitert still")

-- Leerzustand Gilde: Logo-Wasserzeichen nur ohne Zeilen
local g = w2.chars
check(g and g.logo ~= nil, "Gilde: Wasserzeichen vorhanden")

-- Zirkelanker: Aufbau mit dem Anker-Check des Mocks hat nicht geworfen
check(n2.lastError == nil or not tostring(n2.lastError):find("dependent"), "kein Zirkelanker")

-- Banner im Modern-Stil
check(win.updateBanner ~= nil, "Update-Banner im Modern-Fenster")

-- ================= 0.11.1 =================
do
  local nm = fresh()
  nm.Settings().style = "modern"
  local c = nm.GetChar(true)
  c.class = "MAGE" c.level = 10
  c.professions = { { name = "Schneiderei", skill = 5, max = 75, icon = 136249 } }
  c.recipes = { Schneiderei = { [1] = "Leinenstoffballen", [2] = "Leinenrobe" } }
  nm.ShowWindow("recipes")
  local mw2 = nm.Modern.Peek()
  local function page(key) for _, t in ipairs(mw2.tabs) do if t.key == key then return t.ui end end end
  -- Punkt 4/5: Rezepte- und Berufe-Seite bauen vollständig (kein "Wrong object type"), Liste gefüllt
  local rt = page("recipes")
  check(rt and rt.Refresh and rt.gapCheck ~= false and rt.list, "Modern: Rezepte-Seite vollständig gebaut")
  check(rt and rt.list and #rt.list.data >= 2, "Modern: Rezeptliste ohne Suche gefüllt (" .. tostring(rt and rt.list and #rt.list.data) .. ")")
  check(page("profs") and page("profs").Refresh, "Modern: Berufe-Seite vollständig gebaut")
  check(not tostring(nm.lastError or ""):find("Wrong object"), "Modern: kein 'Wrong object type'")
  -- Fehlerstelle im Log
  local oldDS = debugstack
  debugstack = function() return "Interface\\AddOns\\TheSpike\\UI\\Foo.lua:12: in function <x>\nInterface\\AddOns\\TheSpike\\UI\\Bar.lua:34: in function <y>\n" end
  local okT, e, where = nm.Try(function() error("boom") end)
  debugstack = oldDS
  check(okT == false and where and where:find("UI\\Foo.lua:12", 1, true) and #where <= 160, "Fehlerstelle (debugstack) wird mitgegeben")
  CHAT = {}
  nm.ReportError("x", false, "A.lua:1 | B.lua:2")
  
  check(#CHAT == 0 or not table.concat(CHAT):find("A.lua", 1, true), "Fehlerstelle nicht im Chat")

  -- Punkt 2: Logo 88 px aus logo-256, Platte dahinter
  check(mw2.logo and mw2.logo._w == 88 and mw2.logo._h == 88, "Logo 88 px")
  check(mw2.logoPlate ~= nil, "Logo-Platte vorhanden")

  -- Punkt 1: Patchnotes im Modern-Stil
  nm.ShowWindow("patchnotes")
  local pn = page("patchnotes")
  check(pn and pn.cards and #pn.cards >= 8, "Patchnotes Modern: Karten je Version (" .. tostring(pn and #pn.cards) .. ")")
  local function openCards() local o = {} for i, cd in ipairs(pn.cards) do if cd.entry and cd.items[1] and cd.items[1].fs._shown then o[#o + 1] = i end end return table.concat(o, ",") end
  check(openCards() == "1", "Patchnotes Modern: nur neueste offen, ist: " .. openCards())
  pn.cards[3].head._scripts.OnClick(pn.cards[3].head)
  check(openCards() == "1,3", "Patchnotes Modern: Klick klappt auf")
  pn.expandAll._scripts.OnClick(pn.expandAll)
  check(openCards():find("8", 1, true), "Alle aufklappen")
  pn.collapseAll._scripts.OnClick(pn.collapseAll)
  check(openCards() == "", "Alle zuklappen")
  check(pn.logButton and pn.logButton._scripts.OnClick, "Debug-Log-Knopf auf der Patchnotes-Seite")
  check(mw2.foot.logButton == nil and mw2.logButton == nil, "kein Debug-Log-Knopf in der Fußzeile")
  check(pn.scroll._scripts.OnMouseWheel, "Patchnotes Modern: Mausrad")
  pn.scroll._scripts.OnMouseWheel(pn.scroll, -1)
  check(nm.lastError == nil or not tostring(nm.lastError):find("Patchnotes"), "Patchnotes Modern: kein Fehler")
end

-- 0.11.2: Seitenleiste, Gildenname als Titel, Standardstil, Start im Tab Gilde
do
  local nm = fresh(true)
  check(nm.GetStyle() == "modern" and nm.ActiveStyle() == "modern", "leere DB: Stil modern, aktiv modern")
  local M = nm.Modern.Metrics
  check(M and M.sideHead >= M.subBottom + 12, "Seitenleiste: Kopf endet mind. 12 px unter dem Untertitel (" .. tostring(M and M.sideHead) .. " >= " .. tostring(M and M.subBottom) .. "+12)")
  check(M.sideHead - M.subBottom >= 8, "Untertitel-Unterkante < erste Navigationszeile - 8 px")
  check(M.logo == 88, "Logo bleibt 88 px")
  check(M.sideHead + 4 * M.navH + 100 <= 600, "Navigation + Einstellungen/Version passen in Fensterhöhe 600")

  -- Gildenname als Titel
  local oldG, oldI = GetGuildInfo, IsInGuild
  IsInGuild = function() return true end
  GetGuildInfo = function() return "VALORANT", "Rang", 1 end
  nm.ShowWindow("chars")
  local w = nm.GetWindow()
  check(w.title._text == "VALORANT", "Seite Gilde: Titel = Gildenname, ist " .. tostring(w.title._text))
  nm.ShowWindow("recipes")
  check(w.title._text ~= "VALORANT", "andere Seite: normaler Titel (" .. tostring(w.title._text) .. ")")
  GetGuildInfo = function() return nil end
  nm.ShowWindow("chars")
  check(w.title._text ~= "VALORANT" and w.title._text ~= "", "kein Name: Rückfall auf Seitentitel (" .. tostring(w.title._text) .. ")")
  GetGuildInfo = function() return "Spätgilde" end
  nm.frame._scripts.OnEvent(nm.frame, "PLAYER_GUILD_UPDATE")
  check(w.title._text == "Spätgilde", "Name kommt später (PLAYER_GUILD_UPDATE): " .. tostring(w.title._text))
  GetGuildInfo = function() return 42 end
  nm.frame._scripts.OnEvent(nm.frame, "GUILD_ROSTER_UPDATE")
  check(type(w.title._text) == "string" and w.title._text ~= "42", "Nicht-String: Rückfall, kein Fehler")
  local long = "Die Allerlängste Gilde Von Ganz Azeroth Und Umgebung"
  GetGuildInfo = function() return long end
  nm.frame._scripts.OnEvent(nm.frame, "PLAYER_GUILD_UPDATE")
  check(#w.title._text < #long and w.title._text:sub(-3) == "..." and w.titleFull == long, "langer Name gekürzt mit ..., Volltext für Tooltip: " .. tostring(w.title._text))
  GetGuildInfo = function() return "Ümlaut-Gilde Ärger Öl Ü" end
  nm.frame._scripts.OnEvent(nm.frame, "PLAYER_GUILD_UPDATE")
  check(w.title._text == "Ümlaut-Gilde Ärger Öl Ü" and w.titleFull == nil, "Name unter 28 Zeichen bleibt unverändert")
  GetGuildInfo, IsInGuild = oldG, oldI

  -- Standardstil
  nm.Settings().style = nil
  check(nm.GetStyle() == "modern" and nm.ActiveStyle() == "modern", "leere DB: Stil modern")
  nm.Settings().style = "blizzard" check(nm.GetStyle() == "blizzard", "gespeichert blizzard bleibt")
  nm.Settings().style = "flat" check(nm.GetStyle() == "flat" and nm.ActiveStyle() == "flat", "gespeichert flat bleibt")
  nm.Settings().style = "unsinn" check(nm.GetStyle() == "modern", "ungültiger Wert: modern")
  nm.Settings().style = nil
  nm.modernFailed = true
  check(nm.GetStyle() == "modern" and nm.ActiveStyle() ~= "modern", "Modern-Fehler: Rückfall (" .. tostring(nm.ActiveStyle()) .. ")")
  nm.modernFailed = nil

  -- Start im Tab Gilde, auch nach Update
  local n2 = fresh(true)
  n2.DB().seenVersion = "0.0.1"
  n2.ShowWindow()
  check(n2.GetWindow().activeKey == "chars", "Start im Tab Gilde, activeKey=" .. tostring(n2.GetWindow().activeKey))
  check(n2.Patchnotes.Pending(), "Patchnotes ungelesen (Punkt bleibt)")
  n2.GetWindow():Hide() n2.ToggleWindow()
  check(n2.GetWindow().activeKey == "chars", "Toggle öffnet Gilde")
  n2.ShowWindow("patchnotes")
  check(n2.GetWindow().activeKey == "patchnotes" and not n2.Patchnotes.Pending(), "ausdrücklicher Tab: Patchnotes, danach gelesen")
end

-- 0.11.2: Einstellungen im Spiel-/Einfach-Stil: scrollbare Fläche, Innenrand, Unterrand fürs Zahnrad
do
  for _, style in ipairs({ "blizzard", "flat" }) do
    if style == "blizzard" then H.installBlizzFuncs() H.installXML(nil) else H.removeBlizzFuncs() end
    for _, pct in ipairs({ 80, 100, 130 }) do
      local ns2 = fresh()
      ns2.Settings().style = style
      ns2.Settings().scale = pct / 100
      ns2.ShowWindow("chars")
      local w = ns2.GetWindow()
      w.SetSettings(true)
      local s = w.settings
      local tag = "Einstellungen(" .. style .. ", " .. pct .. "%): "
      check(w.settingsOn and s.frame:IsShown(), tag .. "geöffnet")
      check(s.scroll ~= nil and s.body ~= nil and s.scroll._scripts.OnMouseWheel, tag .. "Scrollfläche mit Mausrad")
      check(type(s.contentH) == "number" and s.contentH > 200, tag .. "Inhaltshöhe berechnet: " .. tostring(s.contentH))
      check(s.body._h == s.contentH, tag .. "Körperhöhe = Inhaltshöhe (Unterrand 16 px enthalten)")
      local ok, err = pcall(s.scroll._scripts.OnMouseWheel, s.scroll, -1)
      check(ok, tag .. "Mausrad ohne Fehler " .. tostring(err))
      check(s.logButton and s.resetButton and s.logButton._w == s.resetButton._w, tag .. "Knöpfe der Karte Hilfe gleich breit")
      if style == "blizzard" then check(s.bottomInset and s.bottomInset >= 26 + 8, tag .. "Unterrand für Zahnrad: " .. tostring(s.bottomInset)) end
      w.SetSettings(false)
      check(not s.frame:IsShown() or not w.settingsOn, tag .. "schließt wieder")
      check(ns2.lastError == nil, tag .. "kein Fehler: " .. tostring(ns2.lastError))
    end
  end
end
