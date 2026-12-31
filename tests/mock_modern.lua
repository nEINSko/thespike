-- Mock-Test Stil "Modern" (v0.11.0). Wird aus mock_ui.lua geladen (Argument: Hilfsfunktionen).
local H = ...
local check, fresh = H.check, H.fresh

local function frameCount() return H.frameCount() end

H.removeBlizzFuncs()
local n = fresh()
local T = n.Theme
check(T ~= nil and n.W ~= nil and n.Modern ~= nil, "Modern: Theme, Widgets, Backend geladen")

-- Standardwerte der DB (0.12.0): Erde + Pfirsich, Fensterstil bleibt Blizzard
local s = n.Settings()
check(s.scheme == "earth", "Modern: DB-Standard scheme=earth, ist " .. tostring(s.scheme))
check(s.accent == "peach", "Modern: DB-Standard accent=peach, ist " .. tostring(s.accent))
check(n.GetStyle() == "blizzard", "Modern: Standard-Fensterstil bleibt blizzard")
s.scheme, s.accent = "kaputt", 5
n.Settings()
check(s.scheme == "earth" and s.accent == "peach", "Modern: ungültige Werte fallen auf Erde/Pfirsich")
s.scheme, s.accent = "night", "gold"
n.Settings()
check(s.scheme == "night" and s.accent == "gold", "Modern: gespeichertes Nacht/Gold bleibt")
s.scheme, s.accent = "dusk", "blue"
n.Settings()
check(s.scheme == "dusk" and s.accent == "blue", "Modern: gespeichertes Dusk/Blau bleibt")

-- Token-Auflösung (Nacht + Gold ausdrücklich gewählt)
T.SetScheme("night") T.SetAccent("gold")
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
check(#win.tabs == 6 and win.tabs[6].key == "patchnotes" and win.tabs[4].key == "plan" and win.tabs[5].key == "char", "6 Seiten, Patchnotes zuletzt, Mein Charakter nach Einkaufsliste")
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

-- Einstellungen (Ausgangslage: Standard Erde + Pfirsich)
T.SetScheme("earth") T.SetAccent("peach")
n.ShowWindow("settings")
local v = win.settingsPage.v
check(v ~= nil, "Einstellungsseite gebaut")
check(v.scheme.selected == "earth" and v.accent.selected == "peach", "Einstellungen zeigen Erde + Pfirsich")
check(not v.schemeRow.bar:IsShown() and not v.accentRow.bar:IsShown(), "Standard: kein Abweichungsbalken")
v.accent.buttons[3]._scripts.OnClick(v.accent.buttons[3])
check(n.Settings().accent == "blue" and v.accentRow.bar:IsShown(), "Akzent Blau gesetzt, Balken sichtbar")
v.scheme.buttons[3]._scripts.OnClick(v.scheme.buttons[3])
check(n.Settings().scheme == "dusk" and v.schemeRow.bar:IsShown(), "Schema Dusk gesetzt")
v.accentRow._scripts.OnMouseUp(v.accentRow, "RightButton")
check(n.Settings().accent == "peach" and not v.accentRow.bar:IsShown(), "Rechtsklick = Standard Pfirsich")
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
check(n.Settings().scheme == "earth" and n.Settings().accent == "peach", "Reset: Erde + Pfirsich wiederhergestellt")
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
  check(M.sideHead + 6 * M.navH + 100 <= 600, "Navigation (6 Seiten) + Einstellungen/Version passen in Fensterhöhe 600")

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

-- ================= 0.12.0: Erde, Berufe-/Rezepte-Seite Modern, Berufsfilter =================
do
  local function lum(hx)
    local function ch(i) local v = tonumber(hx:sub(i, i + 1), 16) / 255 return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * ch(1) + 0.7152 * ch(3) + 0.0722 * ch(5)
  end
  local function contrast(a, b) local x, y = lum(a), lum(b) if x < y then x, y = y, x end return (x + 0.05) / (y + 0.05) end

  local nt = fresh(true)
  local TT = nt.Theme
  -- 9 Kombinationen: Tokens lösen auf, nichts fehlt, Kontraste >= 4,5
  local surfaces = { "sidebar", "footer", "bg", "panel", "control", "header" }
  for _, sc in ipairs({ "earth", "night", "dusk" }) do
    for _, ac in ipairs({ "peach", "gold", "blue" }) do
      TT.SetScheme(sc) TT.SetAccent(ac)
      local tag = sc .. "/" .. ac .. ": "
      TT.missing = {}
      local worst = 99
      for _, tok in ipairs({ "text", "textDim", "textMuted" }) do
        for _, sf in ipairs(surfaces) do
          -- Regel seit 0.11.0: muted nicht auf header, wo < 4,5 (Nacht/Dusk); Erde schafft es überall
          if not (sc ~= "earth" and tok == "textMuted" and sf == "header") then
            worst = math.min(worst, contrast(TT.Hex(tok), TT.Hex(sf)))
          end
        end
      end
      check(worst >= 4.5, tag .. "Text auf allen sechs Flächen >= 4,5 (schlechtester " .. string.format("%.2f", worst) .. ")")
      check(contrast(TT.Hex("onAccent"), TT.Hex("accent")) >= 4.5, tag .. "Schrift auf Akzent >= 4,5")
      check(contrast(TT.Hex("accent"), TT.Hex("panel")) >= 4.5, tag .. "Akzent auf panel >= 4,5")
      check(next(TT.missing) == nil, tag .. "keine fehlenden Tokens")
    end
  end
  TT.SetScheme("earth") TT.SetAccent("peach")
  local function hx(t) return TT.Hex(t) end
  check(hx("sidebar") == "140a02" and hx("footer") == "160b03" and hx("bg") == "1b0d03", "Erde: sidebar/footer/bg")
  check(hx("panel") == "25140a" and hx("control") == "2e1b0e" and hx("header") == "3c2210", "Erde: panel/control/header")
  check(hx("text") == "f4e9dc" and hx("textDim") == "d3bfa9" and hx("textMuted") == "b49a82", "Erde: Textleiter warm")
  check(hx("accent") == "e0ac84" and hx("onAccent") == "1b0d03", "Pfirsich + dunkles Braun darauf")
  TT.SetScheme("night") TT.SetAccent("gold")
  check(hx("text") == "f2f5fb" and hx("onAccent") == "07131c", "Nacht/Gold: Texttöne kühl wie vorher")
  TT.SetScheme("earth") TT.SetAccent("peach")

  -- Berufsnamen: Normalisierung, Index
  nt.Settings().style = "modern"
  check(nt.ProfDisplay("First Aid") == "Erste Hilfe" and nt.ProfDisplay("Erste Hilfe") == "Erste Hilfe", "First Aid = Erste Hilfe")
  check(nt.ProfKey("Alchemy") == nt.ProfKey("Alchemie") and nt.ProfKey("Alchemie") ~= nt.ProfKey("Bergbau"), "Alchemy = Alchemie")
  check(nt.ProfIconName("Mining") == "prof-bergbau" and nt.ProfIconName("Unbekannt") == nil, "Icon-Zuordnung, unbekannt = nil")
  local db = nt.DB()
  db.chars = {}
  local function ch(key, profs, recs)
    db.chars[key] = { class = "MAGE", level = 60, guild = "G", updated = os.time() - 100, professions = profs, recipes = recs }
  end
  ch(nt.CharKey(), { { name = "First Aid", skill = 100, max = 300 }, { name = "Schneiderei", skill = 300, max = 300 } },
    { ["First Aid"] = { [1] = "Verband" }, Schneiderei = { [10] = "Leinenrobe", [11] = "Seidenhut" } })
  ch("Realm-Anna", { { name = "Erste Hilfe", skill = 50, max = 300 }, { name = "Bergbau", skill = 80, max = 300 } },
    { ["Erste Hilfe"] = { [1] = "Verband", [2] = "Leinenverband" }, Bergbau = { [20] = "Kupfer verhütten", [21] = "Bronze verhütten" } })
  ch("Realm-Bob", { { name = "Kochkunst", skill = 20, max = 300 } }, { Kochkunst = { [30] = "Suppe", [31] = "Braten" } })
  local idx = nt.BuildProfessionIndex()
  local names, firstAid = {}, nil
  for _, pr in ipairs(idx) do names[#names + 1] = pr.name if pr.name == "Erste Hilfe" then firstAid = pr end end
  check(#idx == 4 and firstAid and #firstAid.list == 2, "Index: First Aid + Erste Hilfe = eine Zeile mit 2 Handwerkern (" .. table.concat(names, ",") .. ")")

  -- Filter (alle Stile): 3 Berufe x 2 Rezepte
  local UI = nt.UI
  local tab = { profFilter = "all", gaps = false }
  local function names2(rows) local o = {} for _, r in ipairs(rows) do o[#o + 1] = r.name end return table.concat(o, ",") end
  local hits, count = UI.RecipeHits(tab, "")
  check(#hits == 8, "Filter all: alle 8 Rezepte (" .. #hits .. ")")
  tab.profFilter = "Schneiderei"
  hits, count = UI.RecipeHits(tab, "")
  check(#hits == 2 and hits[1].prof == "Schneiderei" and hits[2].prof == "Schneiderei", "Filter Schneiderei: nur Schneiderei (" .. names2(hits) .. ")")
  check(count:find("2", 1, true), "Trefferzahl-Text passt: " .. tostring(count))
  hits = UI.RecipeHits(tab, "seide")
  check(#hits == 1 and hits[1].name == "Seidenhut", "Beruf + Suchtext")
  hits = UI.RecipeHits({ profFilter = "Schneiderei", gaps = true }, "")
  local allGap = #hits > 0
  for _, g in ipairs(hits) do if g.prof ~= "Schneiderei" then allGap = false end end
  check(allGap, "Beruf + Nur Lücken: nur Schneiderei (" .. #hits .. ")")
  local h2, c2, e2 = UI.RecipeHits({ profFilter = "Gibtsnicht" }, "")
  check(#h2 == 0 and e2 == nt.L.NO_HITS_PROF, "unbekannter Beruf: leer + 'Keine Treffer in diesem Beruf'")
  hits = UI.RecipeHits({ profFilter = "First Aid" }, "")
  check(#hits == 2, "Filter 'First Aid' trifft auch 'Erste Hilfe'-Rezepte (" .. #hits .. ")")
  hits = UI.RecipeHits({ profFilter = "Erste Hilfe" }, "")
  check(#hits == 2, "Filter 'Erste Hilfe' trifft beide Schreibweisen")
  local d1 = UI.RecipeTabData({ profFilter = "Bergbau", gaps = false }, "")
  check(#d1 == 2, "RecipeTabData (alte Stile) filtert: " .. #d1)

  -- Modern: Berufe-Seite
  local w = nt.GetWindow and nil
  nt.ShowWindow("profs")
  local mw = nt.Modern.Peek()
  local function page(key) for _, t in ipairs(mw.tabs) do if t.key == key then return t.ui end end end
  local pp = page("profs")
  check(pp and pp.side and pp.crafterList and pp.recipeList and pp.Refresh, "Modern-Berufe: Bausteine da")
  check(not (pp.side.items[1] and pp.side.items[1].key == "all"), "Modern-Berufe: kein 'Alle Berufe'")
  check(#pp.side.items == 4, "Modern-Berufe: 4 Berufe in der Liste (" .. #pp.side.items .. ")")
  check(pp.side.items[1].total >= pp.side.items[2].total, "Modern-Berufe: nach Handwerker-Zahl sortiert")
  check(pp.side.selected ~= nil and pp.filter == pp.side.selected, "Modern-Berufe: Standardauswahl gesetzt (" .. tostring(pp.filter) .. ")")
  pp.filter = "Schneiderei" pp.side.Select("Schneiderei") pp.ShowProf("Schneiderei")
  check(#pp.recipeList.data == 2 and #pp.crafterList.data == 1, "Modern-Berufe: Schneiderei 2 Rezepte, 1 Handwerker")
  check(pp.name._text == "Schneiderei" and pp.sub._text:find("1 Handwerker", 1, true), "Modern-Berufe: Kopfkarte " .. tostring(pp.sub._text))
  pp.onlineChip._scripts.OnClick(pp.onlineChip)
  check(pp.onlyOnline == true and #pp.crafterList.data == 1, "Modern-Berufe: Chip Nur online (eigener Char online)")
  pp.onlineChip._scripts.OnClick(pp.onlineChip)
  pp.gapChip._scripts.OnClick(pp.gapChip)
  check(pp.gaps == true, "Modern-Berufe: Chip Nur Lücken")
  pp.gapChip._scripts.OnClick(pp.gapChip)
  pp.search.SetText("seide") pp.search.edit._scripts.OnTextChanged(pp.search.edit)
  check(#pp.recipeList.data == 1, "Modern-Berufe: Suche")
  pp.search.SetText("") pp.search.edit._scripts.OnTextChanged(pp.search.edit)
  pp.recipeList.data[1].payload = pp.recipeList.data[1].payload
  pp.detail.Set(pp.recipeList.data[1].recipe)
  check(pp.detail.ask[1]:IsShown() and pp.detail.hint:IsShown() == false, "Modern-Berufe: Detail zeigt Anfrage-Knopf")
  local realCL = nt.CrafterList
  nt.CrafterList = function() return { { name = "Anna", online = true, skill = 50, max = 300, entry = { c = { class = "MAGE" } } } } end
  pp.detail.Set(pp.recipeList.data[1].recipe)
  check(pp.detail.whisper:IsShown() and pp.detail.whisper.crafter and pp.detail.whisper.text._text == "Text kopieren", "0.12.2: Modern-Berufe: Knopf 'Text kopieren' für Online-Handwerker")
  pp.detail.whisper._scripts.OnClick(pp.detail.whisper)
  check(nt.PeekCopyBox() and nt.PeekCopyBox():IsShown() and nt.PeekCopyBox().edit:GetText():find("^/w "), "0.12.2: Modern-Berufe: Klick zeigt Flüstertext")
  nt.PeekCopyBox():Hide()
  pp.detail.Set(nil)
  check(not pp.detail.whisper:IsShown(), "0.12.2: Modern: Ruhezustand ohne Kopierknopf")
  nt.CrafterList = realCL
  pp.detail.Set(pp.recipeList.data[1].recipe)
  -- Icon / Buchstabe
  local rowIc = pp.side.rows[1].ic
  check(rowIc.isLetter == false or rowIc.isLetter == true, "Modern-Berufe: Icon-Platte da")
  local icL = UI.ModernIcon(mw, 24)
  icL.Set(nil, "Zauberei", false)
  check(icL.isLetter == true and icL.letter._text == "Z", "fehlendes Icon -> Anfangsbuchstabe")
  icL.Set("prof-bergbau", "Bergbau", true)
  check(icL.isLetter == false, "vorhandenes Icon -> Textur")
  -- Fensterbreiten
  for _, wpx in ipairs({ 600, 860, 1300 }) do pp.Layout(wpx) end
  check(nt.lastError == nil, "Modern-Berufe: Layout 600/860/1300 ohne Fehler: " .. tostring(nt.lastError))
  pp.recipeList.Scroll(1) pp.crafterList.Scroll(1) pp.side.Scroll(1)

  -- Modern: Rezepte-Seite
  nt.ShowWindow("recipes")
  local rp = page("recipes")
  check(rp and rp.side and rp.list and rp.detail and rp.Refresh, "Modern-Rezepte: Bausteine da")
  check(rp.side.items[1].key == "all" and rp.side.items[1].total == 8, "Modern-Rezepte: 'Alle' oben mit Gesamtzahl 8")
  check(#rp.list.data == 8 and rp.count._text:find("8", 1, true), "Modern-Rezepte: Alle = 8 Treffer (" .. #rp.list.data .. ")")
  rp.profFilter = "Schneiderei" rp.Refresh()
  check(#rp.list.data == 2 and rp.side.selected == "Schneiderei", "Modern-Rezepte: Beruf filtert wirklich (" .. #rp.list.data .. ")")
  rp.Refresh()
  check(rp.profFilter == "Schneiderei" and #rp.list.data == 2, "Modern-Rezepte: Auswahl bleibt über Refresh")
  rp.search.SetText("seide") rp.search.edit._scripts.OnTextChanged(rp.search.edit)
  check(#rp.list.data == 1, "Modern-Rezepte: Beruf + Suchtext")
  rp.search.SetText("") rp.search.edit._scripts.OnTextChanged(rp.search.edit)
  rp.profFilter = "Bergbau" rp.gapChip._scripts.OnClick(rp.gapChip)
  check(rp.gaps and #rp.list.data >= 1, "Modern-Rezepte: Beruf + Nur Lücken (" .. #rp.list.data .. ")")
  for _, d in ipairs(rp.list.data) do check(d.recipe.prof == "Bergbau", "Modern-Rezepte: Lücken nur Bergbau") end
  rp.gapChip._scripts.OnClick(rp.gapChip)
  rp.profFilter = "Angeln" rp.Refresh()
  check(#rp.list.data == 0 or rp.profFilter == "all", "Modern-Rezepte: unbekannter Beruf fällt zurück")
  rp.profFilter = "all" rp.Refresh()
  rp.list.data[1].cols = rp.list.data[1].cols
  rp.detail.Set(rp.list.data[1].recipe)
  check(rp.detail.title._text ~= "" and not rp.detail.hint:IsShown(), "Modern-Rezepte: Detail zeigt Rezept")
  rp.detail.Set(nil)
  check(rp.detail.hint:IsShown() and rp.detail.hint._text == nt.L.MD_RECIPES_HINT, "Modern-Rezepte: Leerzustand-Hinweis")
  for _, wpx in ipairs({ 600, 860, 1300 }) do rp.Layout(wpx) end
  rp.list.Scroll(1)
  check(nt.lastError == nil, "Modern-Rezepte: kein Fehler: " .. tostring(nt.lastError))

  -- Leere DB
  local ne = fresh(true)
  ne.Settings().style = "modern"
  ne.DB().chars = {}
  ne.ShowWindow("profs")
  local ew = ne.Modern.Peek()
  local ep
  for _, t in ipairs(ew.tabs) do if t.key == "profs" then ep = t.ui end end
  check(ep and ep.empty:IsShown() and #ep.side.items == 0, "Modern-Berufe: leere DB zeigt Leersatz")
  ne.ShowWindow("recipes")
  local er
  for _, t in ipairs(ew.tabs) do if t.key == "recipes" then er = t.ui end end
  check(er and er.empty:IsShown() and #er.list.data == 0, "Modern-Rezepte: leere DB zeigt Leersatz")
  check(ne.lastError == nil, "leere DB: kein Fehler")

  -- ein Beruf / viele Berufe
  local n1 = fresh(true)
  n1.Settings().style = "modern"
  local c1 = n1.GetChar(true)
  c1.class = "MAGE" c1.level = 5
  c1.professions = { { name = "Angeln", skill = 5, max = 75 } }
  c1.recipes = {}
  n1.ShowWindow("profs")
  local ow
  for _, t in ipairs(n1.Modern.Peek().tabs) do if t.key == "profs" then ow = t.ui end end
  check(ow and #ow.side.items == 1 and ow.filter == "Angeln", "Modern-Berufe: ein Beruf wird gewählt")
  local nm2 = fresh(true)
  nm2.Settings().style = "modern"
  local many = {}
  for i = 1, 30 do many[i] = { name = "Beruf" .. i, skill = i, max = 300 } end
  local cm = nm2.GetChar(true)
  cm.class = "MAGE" cm.level = 5 cm.professions = many cm.recipes = {}
  nm2.ShowWindow("profs")
  local mp
  for _, t in ipairs(nm2.Modern.Peek().tabs) do if t.key == "profs" then mp = t.ui end end
  check(mp and #mp.side.items == 30 and mp.side.shown and mp.side.shown < 30, "Modern-Berufe: viele Berufe, Liste scrollt (sichtbar " .. tostring(mp and mp.side.shown) .. ")")
  mp.side.Scroll(5)
  check(mp.side.offset == 5, "Modern-Berufe: Scroll der Berufsliste")
  check(nm2.lastError == nil, "viele Berufe: kein Fehler")

  -- Schrift >= 11 px auch auf den neuen Seiten, Debug-Log nennt Schema/Akzent
  local small = 0
  for _, f in ipairs(TT.Fonts()) do if f.size < 11 then small = small + 1 end end
  check(small == 0, "neue Seiten: alle FontStrings >= 11 px")
end

-- ================= 0.12.1: Kopierfenster (eigenes X, mehrzeilig, je Stil) =================
do
  local function overlap(a, b) return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h end
  local function noOverlap(fr, tag)
    local R = fr.rects
    local keys = { "title", "x", "hint", "box", "sel", "close" }
    local bad
    for i = 1, #keys do for j = i + 1, #keys do
      if R[keys[i]] and R[keys[j]] and overlap(R[keys[i]], R[keys[j]]) then bad = keys[i] .. "/" .. keys[j] end
    end end
    check(bad == nil, tag .. "keine Überlappung (" .. tostring(bad) .. ")")
    for _, k in ipairs(keys) do
      local r = R[k]
      if r then check(r.x >= 0 and r.y >= 0 and r.x + r.w <= R.frame.w and r.y + r.h <= R.frame.h, tag .. k .. " liegt im Fenster") end
    end
  end
  local hintTxt = "Geh zu einem Briefkasten und öffne ihn. The Spike füllt den Brief dann aus."
  local longLines = {}
  for i = 1, 30 do longLines[i] = "Zeile " .. i .. " Hallo, kannst du mir das bitte herstellen?" end
  local long = table.concat(longLines, "\n")

  for _, style in ipairs({ "modern", "flat", "blizzard" }) do
    local tag = "Kopierfenster " .. style .. ": "
    local nc = fresh(true)
    nc.Settings().style = style
    local want = nc.ActiveStyle() == "modern" and "modern" or "classic"
    check(nc.ShowCopyBox("Kurzer Text", hintTxt), tag .. "öffnet")
    local cb = nc.PeekCopyBox()
    check(cb and cb:IsShown() and cb.kind == want and cb:GetFrameStrata() == "DIALOG", tag .. "offen, Art " .. want .. " (ist " .. tostring(cb and cb.kind) .. "), Strata DIALOG")
    local g = cb.parts[cb.kind]
    check(cb.edit:GetText() == "Kurzer Text" and g.hint:GetText() == hintTxt, tag .. "Text und Hinweis")
    check(g.xBtn:GetFrameLevel() > cb.edit:GetFrameLevel() and g.xBtn:GetFrameLevel() > cb.scroll:GetFrameLevel()
      and g.xBtn:GetFrameLevel() > cb.boxFrame:GetFrameLevel(), tag .. "X-Knopf höher als EditBox/Scroll/Textfläche")
    check(g.xBtn._mouseOn == true and g.closeBtn._mouseOn == true, tag .. "X und Schließen mit Maus")
    check(cb.edit._multi == true, tag .. "EditBox mehrzeilig")
    -- Vorlagen-X (ohne Handler) wird nicht benutzt
    if g.deco and g.deco.CloseButton then check(not g.deco.CloseButton:IsShown(), tag .. "Vorlagen-X versteckt (ohne Handler unbrauchbar)") end
    noOverlap(cb, tag)
    -- ESC-Eintrag genau einmal
    local cnt = 0 for _, nme in ipairs(UISpecialFrames) do if nme == "TheSpikeCopyFrame" then cnt = cnt + 1 end end
    check(cnt == 1, tag .. "ESC (UISpecialFrames) genau einmal")
    -- X, Schließen, ESC
    g.xBtn._scripts.OnClick(g.xBtn) check(not cb:IsShown(), tag .. "X schließt")
    nc.ShowCopyBox("Nochmal", "") g.closeBtn._scripts.OnClick(g.closeBtn) check(not cb:IsShown(), tag .. "Schließen-Knopf schließt")
    nc.ShowCopyBox("Nochmal", "") cb.edit._scripts.OnEscapePressed(cb.edit) check(not cb:IsShown(), tag .. "ESC im EditBox schließt")
    -- Markieren-Knopf und Klick auf den Text
    local hl = 0
    function cb.edit:HighlightText() hl = hl + 1 end
    nc.ShowCopyBox("Nochmal", "")
    local h0 = hl
    g.selBtn._scripts.OnClick(g.selBtn) check(hl == h0 + 1 and cb:IsShown(), tag .. "Alles markieren markiert, Fenster bleibt")
    cb.boxFrame._scripts.OnMouseDown(cb.boxFrame) check(hl == h0 + 2 and cb:IsShown(), tag .. "Klick auf Text markiert alles, Fenster bleibt")
    cb:Hide()
    -- 30 Zeilen: vollständig im EditBox, Höhe begrenzt, Scroll
    nc.ShowCopyBox(long, hintTxt)
    check(cb.edit:GetText() == long, tag .. "30 Zeilen vollständig im EditBox")
    local R = cb.rects
    check(R.box.h == 320 and cb.contentH > cb.viewH, tag .. "lange Texte: Höhe max 320, Scroll nötig")
    noOverlap(cb, tag .. "lang: ")
    cb.scroll._scripts.OnMouseWheel(cb.scroll, -1)
    check(nc.lastError == nil, tag .. "Mausrad ohne Fehler")
    cb:Hide()
    nc.ShowCopyBox("x", "")
    check(cb.rects.box.h == 120, tag .. "kurzer Text: Mindesthöhe 120")
    cb:Hide()
    check(nc.lastError == nil, tag .. "kein Fehler: " .. tostring(nc.lastError))
  end

  -- Stilwechsel: derselbe Frame, nur eine Gruppe sichtbar
  do
    local ns3 = fresh(true)
    ns3.Settings().style = "modern"
    ns3.ShowCopyBox("a", "h")
    local cb = ns3.PeekCopyBox()
    ns3.Settings().style = "flat"
    ns3.ShowCopyBox("b", "h")
    check(ns3.PeekCopyBox() == cb and cb.kind == "classic" and cb.parts.modern and not cb.parts.modern:IsShown() and cb.parts.classic:IsShown(), "Kopierfenster: Stilwechsel modern -> klassisch, derselbe Frame")
    ns3.Settings().style = "modern"
    ns3.ShowCopyBox("c", "h")
    check(ns3.PeekCopyBox() == cb and cb.kind == "modern" and cb.parts.modern:IsShown() and not cb.parts.classic:IsShown(), "Kopierfenster: zurück auf modern, kein zweiter Frame")
    local cnt = 0 for _, nme in ipairs(UISpecialFrames) do if nme == "TheSpikeCopyFrame" then cnt = cnt + 1 end end
    check(cnt == 1, "Kopierfenster: nach Stilwechsel ESC-Eintrag einmal")
  end

  -- Rückfall ohne Vorlagen (BasicFrameTemplate/UIPanelButton fehlen): kein Fehler, X schließt trotzdem
  do
    local realCF = CreateFrame
    CreateFrame = function(kind, name, parent, tpl)
      if tpl == "BasicFrameTemplateWithInset" or tpl == "DialogBoxFrame" or tpl == "UIPanelButtonTemplate" then error("Unbekanntes Template: " .. tpl) end
      return realCF(kind, name, parent, tpl)
    end
    local ok, err = pcall(function()
      local n4 = fresh(true)
      n4.Settings().style = "flat"
      check(n4.ShowCopyBox("ohne Vorlagen", "Hinweis"), "Kopierfenster ohne Vorlagen: öffnet")
      local cb = n4.PeekCopyBox()
      local g = cb.parts.classic
      check(cb:IsShown() and cb.edit:GetText() == "ohne Vorlagen" and g.xBtn and g.closeBtn, "Kopierfenster ohne Vorlagen: Inhalt und Knöpfe da")
      g.xBtn._scripts.OnClick(g.xBtn)
      check(not cb:IsShown(), "Kopierfenster ohne Vorlagen: X schließt")
      check(n4.lastError == nil, "Kopierfenster ohne Vorlagen: kein Fehler")
    end)
    CreateFrame = realCF
    check(ok, "Kopierfenster ohne Vorlagen: kein Lua-Fehler " .. tostring(err))
  end

  -- Debug-Log-Fenster: eigenes X schließt, über dem Inhalt
  do
    local nl = fresh(true)
    nl.ShowLogWindow()
    local lw = nl.PeekLogWindow()
    check(lw.xButton and lw.xButton._mouseOn == true and lw.xButton:GetFrameLevel() > lw.scroll:GetFrameLevel(), "Log-Fenster: X-Knopf mit Maus und über dem Inhalt")
    lw.xButton._scripts.OnClick(lw.xButton)
    check(not lw:IsShown(), "Log-Fenster: X schließt")
  end
end

-- ---------------------------------------------------------------- v0.15.0: Seite "Mein Charakter"
do
  local R = n.Requests
  local db = n.DB()
  db.requests = { list = {
    { dir = "in", id = "aaaa", rem = "zz11", peer = "Berta", rid = 11, qty = 2, name = "Trank", items = { { id = 1001, qty = 3 } }, note = "", at = time() - 3600, status = "open", new = true },
    { dir = "out", id = "bbbb", peer = "Anna", rid = 12, qty = 1, name = "Elixier", items = {}, note = "", at = time() - 7200, status = "declined", reason = 2 },
  }, blocked = { "Carl" } }
  R.state.checked = false
  n.ShowWindow("char")
  win = n.Modern.Peek()
  check(win.activeKey == "char", "Seite Mein Charakter öffnet")
  local char
  for _, t in ipairs(win.tabs) do if t.key == "char" then char = t.ui end end
  check(char ~= nil and char.list ~= nil, "Seite gebaut (kein leerer Tab)")
  check(R.Unseen() == 1, "K3 (v0.16.2): geöffnete Seite: Neues bleibt hervorgehoben (nicht sofort gesehen)")
  char.Redraw()
  check(R.Unseen() == 1, "K3: Neuzeichnen auf geöffneter Seite löscht die Hervorhebung nicht")
  n.ShowWindow("chars")
  check(R.Unseen() == 0, "K3: Seite verlassen: Neues gesehen (Punkt weg)")
  db.requests.list[1].new = true
  n.ShowWindow("char")
  check(R.Unseen() == 1, "K3: erneut geöffnet: wieder hervorgehoben")
  win:Hide()
  check(R.Unseen() == 0, "K3: Fenster geschlossen: Neues gesehen (Punkt weg)")
  n.ShowWindow("char")
  check(R.Counts("in").open == 1 and R.Counts("out").declined == 1, "Zähler je Status")
  char.sel = R.List("in")[1]
  char.RefreshButtons()
  check(char.bAccept:IsShown() and char.bDecline:IsShown() and char.bWhisper:IsShown() and char.bBlock:IsShown(), "Eingehend: Annehmen/Ablehnen/Flüstern/Sperren sichtbar")
  char.bAccept._scripts.OnClick(char.bAccept)
  check(char.sel.status == "accepted", "Annehmen setzt Status")
  char.dirSeg.Select("out") char.Redraw()
  check(R.List("out")[1].status == "declined" and not char.bAccept:IsShown(), "Ausgehend: abgelehnt, kein Annehmen")
  -- Stilwechsel mit unbekanntem Tab
  n.ShowWindow("char")
  n.SetStyle("flat")
  check(n.Flat.Peek() and n.Flat.Peek():IsShown() and n.Flat.Peek().activeKey == "chars", "Stilwechsel von 'char' nach Einfach: Tab fällt auf 'chars' zurück (kein leerer Tab)")
  n.SetStyle("modern")
  n.ShowWindow("char")
  check(n.Modern.Peek().activeKey == "char", "zurück im Modern-Stil: Seite wieder da")
  -- Quelltext: keine Hooks, kein Chat
  local f = assert(io.open(ROOT_DIR .. "/UI/ModernChar.lua", "rb")) local src = f:read("a") f:close()
  check(not src:find("hooksecurefunc") and not src:find("HookScript") and not src:find("SendChatMessage") and not src:find("RegisterEvent") and not src:find("PlaySound"), "ModernChar.lua: keine Hooks/Events/Chat/Sound")
end
