-- The Spike / UI/ModernWindow.lua
-- Fenster im Stil "Modern": Seitenleiste, Kopfband, Fußzeile, Seiten Gilde / Berufe / Rezepte /
-- Patchnotes / Einstellungen. Eigener Code; Farben nur über ns.Theme, Bausteine aus ns.W.
-- API wie die anderen Stile: Modern.Get / Show / Peek / Refresh / ResetPlace.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local UI = ns.UI
local T, W = ns.Theme, ns.W
local Guard = UI.Guard

local WIN_NAME = "TheSpikeModernFrame"
local WIN_W, WIN_H = 920, 600
local SIDE_W, HEAD_H, FOOT_H, PAD = 200, 72, 40, 16
local NAV_H = 40
local LOGO_BIG = "Interface\\AddOns\\TheSpike\\Media\\logo-256"
local LOGO_SIZE = 88
-- Höhe des Seitenleisten-Kopfs, aus den echten Maßen abgeleitet (0.11.2): Logo-Oberkante 16, Logo, 8 Abstand,
-- Name (18 px Schrift = 22 Zeilenhöhe), 2 Abstand, Untertitel (11 px = 13 Zeilenhöhe), 12 Luft. Navigation beginnt darunter.
local HEAD_TOP, BRAND_GAP, BRAND_LINE, SUB_GAP, SUB_LINE, HEAD_AIR = 16, 8, 22, 2, 13, 12
local SIDE_HEAD = HEAD_TOP + LOGO_SIZE + BRAND_GAP + BRAND_LINE + SUB_GAP + SUB_LINE + HEAD_AIR -- 161

local Modern = {}
ns.Modern = Modern
local win

local NAV = {
  { key = "chars", label = "TAB_CHARS", glyph = "users" },
  { key = "profs", label = "TAB_PROFS", glyph = "hammer" },
  { key = "recipes", label = "TAB_RECIPES", glyph = "book" },
  { key = "plan", label = "TAB_PLAN", glyph = "plus" },
  { key = "char", label = "TAB_CHAR", glyph = "users" },
  { key = "patchnotes", label = "TAB_PATCHNOTES", glyph = "note" },
}
local SUBS = { profs = "MD_SUB_PROFS", recipes = "MD_SUB_RECIPES", plan = "MD_SUB_PLAN", char = "MD_SUB_CHAR", settings = "MD_SUB_SET" }

-- ---------------------------------------------------------------- Umgebung für übernommene Seiten
local function LegacyEnv()
  return {
    NewList = function(parent, spec) return UI.ModernList(parent, spec) end,
    NewEdit = function(parent)
      local box = W.Search(parent, 220)
      box:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -2)
      box.SetHint(L.MD_SEARCH)
      local edit = box.edit
      edit.box = box
      -- die Seiten setzen Größe/Anker des Feldes selbst; der Rahmen folgt dem Eingabefeld
      local function Follow() box:ClearAllPoints() box:SetPoint("TOPLEFT", edit, "TOPLEFT", -30, 2) end
      edit.SetSizeOrig = edit.SetSize
      return setmetatable({}, { __index = function(_, k)
        -- echter Frame für Anker (SetPoint(relativeTo) verträgt keinen Lua-Proxy: "Wrong object type")
        if k == "anchor" then return box end
        local v = box[k]
        if v ~= nil and (k == "SetPoint" or k == "ClearAllPoints" or k == "SetSize" or k == "SetWidth" or k == "Show"
          or k == "Hide" or k == "SetShown") then
          return function(_, ...) return v(box, ...) end
        end
        v = edit[k]
        if type(v) == "function" then return function(_, ...) return v(edit, ...) end end
        return v
      end })
    end,
    HookText = function(edit, fn) edit:SetScript("OnTextChanged", Guard(fn)) end,
    IsOpen = function() return win and win:IsShown() end,
  }
end

-- ---------------------------------------------------------------- Position
local function SavePosition(f)
  local ok, point, _, relPoint, x, y = pcall(f.GetPoint, f, 1)
  if ok and point then ns.Settings().window = { point = point, relPoint = relPoint, x = x, y = y } end
end

local function RestorePosition(f)
  local w = ns.Settings().window
  f:ClearAllPoints()
  if w and w.point then f:SetPoint(w.point, UIParent, w.relPoint or w.point, w.x or 0, w.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
end

-- ---------------------------------------------------------------- Fensterschatten (9-Slice, nur am Fenster)
local function BuildShadow(f)
  local E = 24 -- Überstand in px
  local tex = T.MEDIA .. "shadow-64"
  local parts = {
    { "TOPLEFT", "TOPLEFT", -E, E, E, E, 0, 0.375, 0, 0.375 },
    { "TOPRIGHT", "TOPRIGHT", E, E, E, E, 0.625, 1, 0, 0.375 },
    { "BOTTOMLEFT", "BOTTOMLEFT", -E, -E, E, E, 0, 0.375, 0.625, 1 },
    { "BOTTOMRIGHT", "BOTTOMRIGHT", E, -E, E, E, 0.625, 1, 0.625, 1 },
  }
  local ok = true
  local made = {}
  for _, p in ipairs(parts) do
    local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    if not pcall(t.SetTexture, t, tex) then ok = false break end
    t:SetTexCoord(p[7], p[8], p[9], p[10])
    t:SetSize(p[5], p[6])
    t:SetPoint(p[1], f, p[2], p[3], p[4])
    T.Tint(t, "shadow")
    made[#made + 1] = t
  end
  local function Edge(a1, a2, b1, b2, w, h, c1, c2, c3, c4)
    local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    if not pcall(t.SetTexture, t, tex) then return nil end
    t:SetTexCoord(c1, c2, c3, c4)
    t:SetPoint(a1, f, a2, 0, 0)
    t:SetPoint(b1, f, b2, 0, 0)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    T.Tint(t, "shadow")
    return t
  end
  if ok then
    -- Kanten: links/rechts/oben/unten, gestreckt zwischen den Ecken
    local l = Edge("TOPLEFT", "TOPLEFT", "BOTTOMLEFT", "BOTTOMLEFT", E, nil, 0, 0.375, 0.375, 0.625)
    local r = Edge("TOPRIGHT", "TOPRIGHT", "BOTTOMRIGHT", "BOTTOMRIGHT", E, nil, 0.625, 1, 0.375, 0.625)
    local tp = Edge("TOPLEFT", "TOPLEFT", "TOPRIGHT", "TOPRIGHT", nil, E, 0.375, 0.625, 0, 0.375)
    local bt = Edge("BOTTOMLEFT", "BOTTOMLEFT", "BOTTOMRIGHT", "BOTTOMRIGHT", nil, E, 0.375, 0.625, 0.625, 1)
    if l then l:ClearAllPoints() l:SetPoint("TOPRIGHT", f, "TOPLEFT", 0, 0) l:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", 0, 0) l:SetTexCoord(0, 0.375, 0.375, 0.625) end
    if r then r:ClearAllPoints() r:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, 0) r:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 0, 0) r:SetTexCoord(0.625, 1, 0.375, 0.625) end
    if tp then tp:ClearAllPoints() tp:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 0) tp:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, 0) tp:SetTexCoord(0.375, 0.625, 0, 0.375) end
    if bt then bt:ClearAllPoints() bt:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, 0) bt:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, 0) bt:SetTexCoord(0.375, 0.625, 0.625, 1) end
    -- Ecken passend: Ecke sitzt außen an der Fenster-Ecke
    parts = nil
    return true
  end
  -- Ersatz: 1-px-Linie Weiß 10 % um das Fenster
  for _, t in ipairs(made) do t:Hide() end
  f.shadowFallback = T.Border(f, "border")
  return false
end

-- ---------------------------------------------------------------- Seite wählen
local function SetNavState()
  for _, b in ipairs(win.nav) do
    local on = (b.key == win.activeKey)
    b.sel:SetShown(on)
    b.bar:SetShown(on)
    T.Ink(b.text, on and "text" or "textDim")
    T.Tint(b.glyph, on and "text" or "textDim")
  end
end

local function PageTitle(key)
  if key == "settings" then return L.SET_TITLE end
  for _, n in ipairs(NAV) do if n.key == key then return L[n.label] end end
  return ""
end

-- Gildenname für die Überschrift der Seite Gilde (0.11.2). Quelle: GetGuildInfo("player") (1. Wert, pcall,
-- nur Text), sonst gespeicherter Name des eigenen Chars, sonst "Gilde". Geheime/fremde Werte -> Rückfall.
local TITLE_MAX = 28
function Modern.GuildName()
  local name
  if IsInGuild and IsInGuild() == false then return nil end
  if type(GetGuildInfo) == "function" then
    local ok, g = pcall(GetGuildInfo, "player")
    if ok and type(g) == "string" and g ~= "" then name = g end
  end
  if not name then
    local okC, c = pcall(ns.GetChar, false)
    if okC and type(c) == "table" and type(c.guild) == "string" and c.guild ~= "" then name = c.guild end
  end
  return name
end

-- Kürzt nur bei mehr als TITLE_MAX Zeichen (auf Zeichen, nicht Bytes) mit "..."
local function ShortTitle(name)
  local okL, len = pcall(function() return utf8 and utf8.len(name) or #name end)
  if not okL or not len then len = #name end
  if len <= TITLE_MAX then return name, false end
  local okO, cut = pcall(function() return utf8 and utf8.offset(name, TITLE_MAX - 2) end)
  if not okO or not cut then cut = TITLE_MAX - 1 end
  return name:sub(1, cut - 1) .. "...", true
end

local function SetGuildTitle()
  local name = Modern.GuildName()
  local text, cut = PageTitle("chars")
  win.titleFull = nil
  if name then
    text, cut = ShortTitle(name)
    if cut then win.titleFull = name end
  end
  win.title:SetText(text)
  if win.titleHit then win.titleHit:SetShown(win.titleFull ~= nil) end
end
Modern.SetGuildTitle = SetGuildTitle

function Modern.UpdateHead()
  if not win then return end
  local key = win.activeKey
  if key == "chars" then SetGuildTitle() else
    win.titleFull = nil
    win.title:SetText(PageTitle(key))
    if win.titleHit then win.titleHit:Hide() end
  end
  local sub = ""
  if key == "chars" then
    local m = win.chars and win.chars.model
    if m then sub = string.format(L.G_HEAD, m.counts.online, m.counts.all, #m.classes) end
  elseif key == "patchnotes" then
    sub = string.format(L.PN_VERSION, tostring(ns.GetVersion()))
  elseif SUBS[key] then sub = L[SUBS[key]] end
  win.subtitle:SetText(sub)
  win.search:SetShown(key == "chars" and win.chars and win.chars.mode == "dash")
end

local function SelectPage(key)
  if not win then return end
  win.activeKey = key
  if key == "patchnotes" and ns.Patchnotes then
    -- "NEU"-Chip: ungelesen beim Öffnen, danach als gelesen markiert
    local okP, pend = pcall(ns.Patchnotes.Pending)
    for _, t in ipairs(win.tabs) do
      if t.key == "patchnotes" and t.ui.SetNew then t.ui.SetNew(okP and pend and true or false) end
    end
    ns.Patchnotes.MarkSeen()
  end
  if key ~= "plan" and ns.Plan then pcall(ns.Plan.Close) end -- Ereignisse nur bei offener Einkaufsliste
  for _, t in ipairs(win.tabs) do
    -- v0.16.2 (K3): die Seite "Mein Charakter" beim Verlassen als gesehen markieren (in WoW feuert OnHide ohnehin)
    if t.key == "char" and key ~= "char" and t.panel:IsShown() and t.ui.Leave then pcall(t.ui.Leave) end
    t.panel:SetShown(key == t.key)
  end
  win.settingsPage:SetShown(key == "settings")
  SetNavState()
  for _, t in ipairs(win.tabs) do
    if t.key == key then
      if t.ui.Refresh then t.ui.Refresh() end
      T.FadeIn(t.panel, 0.12)
    end
  end
  if key == "settings" then
    if win.settingsPage.Refresh then win.settingsPage.Refresh() end
    T.FadeIn(win.settingsPage, 0.12)
  end
  Modern.UpdateHead()
  if win.RefreshSync then win.RefreshSync() end
  if win.RefreshNav then win.RefreshNav() end
end
Modern.SelectPage = SelectPage

-- ---------------------------------------------------------------- Gilde (Darstellung; Daten über UI.GuildModel)
local function BuildGuild(panel, env, f)
  local g = { seg = "all", sel = {}, closed = { on = false, off = true }, mode = "fallback", chips = {} }
  g.panel = panel

  -- Rückfall ohne Roster: die bisherige Liste
  local fb = CreateFrame("Frame", nil, panel)
  fb:SetAllPoints(panel)
  g.fb = UI.BuildCharsTab(fb, env)
  g.fbHint = T.NewText(fb, 12, "textMuted", "RIGHT")
  g.fbHint:SetPoint("BOTTOMRIGHT", fb, "BOTTOMRIGHT", -8, 4)
  g.fbHint:SetWidth(520)
  g.fbHint:SetText(L.G_NO_API)

  local main = CreateFrame("Frame", nil, panel)
  main:SetAllPoints(panel)
  g.main = main

  -- drei Statuskarten
  g.cards = {}
  local labels = { L.MD_STAT_ONLINE, L.MD_STAT_CLASSES, L.MD_STAT_UPDATED }
  for i = 1, 3 do
    local c = CreateFrame("Frame", nil, main)
    c:SetHeight(48)
    c.bg = c:CreateTexture(nil, "BACKGROUND")
    c.bg:SetAllPoints(c)
    T.Fill(c.bg, "panel")
    c.border = T.Border(c, "border")
    c.value = T.NewText(c, 15, "text", "LEFT")
    c.value:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -8)
    c.value:SetWidth(190)
    c.label = T.NewText(c, 11, "textMuted", "LEFT")
    c.label:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 12, 7)
    c.label:SetText(labels[i])
    g.cards[i] = c
  end
  local function PlaceCards()
    local w = (panel.GetWidth and panel:GetWidth()) or 688
    if type(w) ~= "number" or w < 300 then w = 688 end
    local cw = math.floor((w - 16) / 3)
    for i, c in ipairs(g.cards) do
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", main, "TOPLEFT", (i - 1) * (cw + 8), 0)
      c:SetWidth(cw)
    end
  end

  -- Filterzeile: Segment, darunter Klassen-Chips
  g.seg = "all"
  g.segment = W.Segment(main, {
    { key = "all", label = L.G_SEG_ALL }, { key = "online", label = L.G_SEG_ONLINE }, { key = "own", label = L.G_SEG_OWN },
  }, 96, function(key) g.seg = key g.Refresh() end)
  g.segment:SetPoint("TOPLEFT", main, "TOPLEFT", 0, -60)
  g.segment.Select("all")
  g.chipBox = CreateFrame("Frame", nil, main)
  g.chipBox:SetPoint("TOPLEFT", main, "TOPLEFT", 0, -96)
  g.chipBox:SetPoint("RIGHT", main, "RIGHT", 0, 0)
  g.chipBox:SetHeight(20)

  -- kleiner Link, nur sichtbar bei aktiver Klassenauswahl (wirkt wie der Chip "Alle")
  g.reset = W.Button(main, L.MD_CLASS_RESET, 90, "ghost", function()
    for tok in pairs(g.sel) do g.sel[tok] = nil end
    g.Refresh()
  end)
  g.reset:SetHeight(24)
  g.reset:SetPoint("TOPRIGHT", main, "TOPRIGHT", 0, -58)
  g.reset:Hide()
  g.list = UI.ModernList(main, {
    rowH = 28, top = -128, bottom = 0,
    columns = {
      { title = L.COL_NAME, weight = 34, min = 150 },
      { title = L.COL_LEVEL, weight = 8, min = 44, justify = "CENTER" },
      { title = L.G_COL_RANK, weight = 22, min = 100 },
      { title = L.G_COL_ZONE, weight = 36, min = 140 },
    },
    onEnter = function(row, d) UI.ShowGuildTooltip(row, d) end,
    onHeader = function(d)
      if d.group then g.closed[d.group] = not g.closed[d.group] g.Refresh() end
    end,
    fill = function(r, d, selected)
      if d.header then return end
      T.Ink(r.fs[2], "textDim")
      T.Ink(r.fs[4], selected and "textDim" or "textMuted")
    end,
  })

  -- Leerzustand: ein Satz, gedimmt, mittig; Logo als Wasserzeichen
  g.logo = main:CreateTexture(nil, "BACKGROUND")
  g.logo:SetSize(220, 220)
  g.logo:SetPoint("CENTER", main, "CENTER", 0, -10)
  pcall(g.logo.SetTexture, g.logo, LOGO_BIG)
  g.logo:SetAlpha(0.06)
  g.empty = T.NewText(main, 13, "textDim", "CENTER")
  g.empty:SetPoint("CENTER", main, "CENTER", 0, -10)
  g.empty:SetWidth(420)
  if g.empty.SetWordWrap then g.empty:SetWordWrap(true) end

  local function ChipWidth(c)
    local w = c.text.GetStringWidth and c.text:GetStringWidth() or 0
    if type(w) ~= "number" or w < 8 then w = 60 end
    return math.floor(w + 20)
  end

  function g.DoLayout()
    PlaceCards()
    local avail = (panel.GetWidth and panel:GetWidth()) or 688
    if type(avail) ~= "number" or avail < 300 then avail = 688 end
    local x, y = 0, 0
    for _, c in ipairs(g.chips) do
      if c:IsShown() then
        local w = ChipWidth(c)
        c:SetWidth(w)
        if x > 0 and x + w > avail then x = 0 y = y + 24 end
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", g.chipBox, "TOPLEFT", x, -y)
        x = x + w + 8
      end
    end
    g.chipBox:SetHeight(y + 20)
    g.lines = y / 24 + 1
    g.list.SetTop(-(96 + y + 20 + 12))
  end

  local function Chip(i)
    local c = g.chips[i]
    if c then return c end
    c = W.Chip(g.chipBox, 70, "neutral", function(self)
      if self.isAll then
        for tok in pairs(g.sel) do g.sel[tok] = nil end
      elseif self.token then
        UI.GuildClassToggle(g.sel, self.token, g.model or UI.GuildModel())
      else
        return
      end
      g.Refresh()
    end)
    g.chips[i] = c
    return c
  end

  function g.RefreshDash()
    local model = UI.GuildModel()
    g.model = model
    local R = ns.Roster
    local upd = R and R.Updated()
    g.cards[1].value:SetText(string.format("%d / %d", model.counts.online, model.counts.all))
    g.cards[2].value:SetText(tostring(#model.classes))
    g.cards[3].value:SetText(upd and ns.RelTime(upd) or L.NEVER)
    local counts = { all = model.counts.all, online = model.counts.online, own = model.counts.own }
    g.segment.SetLabel("all", string.format("%s %d", L.G_SEG_ALL, counts.all))
    g.segment.SetLabel("online", string.format("%s %d", L.G_SEG_ONLINE, counts.online))
    g.segment.SetLabel("own", string.format("%s %d", L.G_SEG_OWN, counts.own))
    g.segment.Select(g.seg)
    UI.GuildClassPrune(g.sel, model)
    local per, total = UI.GuildClassCounts(model, g.seg)
    local noSel = next(g.sel) == nil
    local allChip = Chip(1)
    allChip.isAll, allChip.token = true, nil
    allChip.text:SetText(string.format("%s %d", L.G_SEG_ALL, total))
    allChip.SetKind(noSel and "accent" or "neutral", noSel and "accent" or "text")
    allChip:SetShown(#model.classes > 0)
    for i, c in ipairs(model.classes) do
      local chip = Chip(i + 1)
      chip.isAll = nil
      chip.token = c.token
      chip.text:SetText(c.label .. " " .. (per[c.token] or 0))
      local on = g.sel[c.token] == true
      chip.SetKind(on and "accent" or "neutral", on and "accent" or "text")
      chip:Show()
    end
    for i = #model.classes + 2, #g.chips do g.chips[i].token = nil g.chips[i].isAll = nil g.chips[i]:Hide() end
    g.reset:SetShown(not noSel)
    g.DoLayout()
    local text = f.search and f.search.GetText() or ""
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    local data, nOn, nOff = UI.GuildRows(model, { seg = g.seg, classes = g.sel, text = text, closed = g.closed })
    for _, d in ipairs(data) do
      if d.header then
        local n = d.group == "on" and nOn or nOff
        local title = string.format(d.group == "on" and L.G_ONLINE or L.G_OFFLINE_GROUP, n)
        d.title = (title:gsub("%s*%(%d+%)", ""))
        d.n = n
        d.open = not g.closed[d.group] or (d.group == "off" and text ~= "")
      elseif d.member then
        local m = d.member
        local zone = m.online and (m.zone or "") or (m.dbOnly and L.G_OFFLINE or ns.Roster.LastText(m.lastSecs))
        d.cols = { UI.ClassColored(m.class, m.name), tostring(m.level or "?"), m.rank or "", zone }
      end
    end
    g.list.selected = nil
    g.list:SetData(data)
    local msg
    if #data == 0 then
      if g.seg == "own" and model.counts.own == 0 then msg = L.G_EMPTY_OWN
      elseif model.counts.all == 0 then
        msg = (ns.Sync and ns.Sync.InGuild and not ns.Sync.InGuild()) and L.G_NO_GUILD or L.G_EMPTY
      elseif next(g.sel) ~= nil then msg = L.G_NONE_SEL
      else msg = L.G_NONE end
    end
    g.empty:SetText(msg or "")
    g.empty:SetShown(msg ~= nil)
    g.logo:SetShown(msg ~= nil)
    g.counts = { rows = #data }
  end

  local function SetMode(mode)
    g.mode = mode
    main:SetShown(mode == "dash")
    fb:SetShown(mode ~= "dash")
    g.fbHint:SetShown(mode == "nodash")
  end

  function g.Refresh()
    local R = ns.Roster
    if R then pcall(R.Request) end
    if not (R and R.Available()) then
      SetMode("nodash")
      g.fb.Refresh()
    else
      SetMode("dash")
      g.RefreshDash()
    end
    Modern.UpdateHead()
    if win and win.RefreshNav then win.RefreshNav() end
  end
  g.Layout = function() if g.mode == "dash" then g.DoLayout() end end
  SetMode("nodash")
  return g
end

-- ---------------------------------------------------------------- Einstellungen
local function BuildSettings(page, f)
  local v = { rows = {} }
  local loading = false
  local DEF_SCHEME, DEF_ACCENT = T.DEFAULT_SCHEME, T.DEFAULT_ACCENT

  local left = CreateFrame("Frame", nil, page)
  left:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
  left:SetWidth(336)
  left:SetHeight(300)
  local right = CreateFrame("Frame", nil, page)
  right:SetPoint("TOPLEFT", page, "TOPLEFT", 352, 0)
  right:SetWidth(336)
  right:SetHeight(300)

  local function AddRow(card, label, tip, defaultFn)
    local row = card.Row(label, tip and (tip .. (defaultFn and ("\n" .. L.MD_DEFAULT_TIP) or "")) or nil, defaultFn)
    row.label:SetWidth(150)
    if defaultFn then
      row.reset = W.IconButton(row, "reset", 24, function() defaultFn() end)
      row.reset:SetPoint("RIGHT", row, "RIGHT", -8, 0)
      row.reset:Hide()
      W.Tip(row.reset, L.MD_DEFAULT, nil)
      local orig = row.SetModified
      row.SetModified = function(m) orig(m) row.reset:SetShown(m and true or false) end
    end
    v.rows[#v.rows + 1] = row
    return row
  end

  local function SwitchRow(card, label, tip, onToggle)
    local row = AddRow(card, label, tip)
    row.sw = W.Switch(row, function(on) if not loading then onToggle(on) end end)
    row.sw:SetPoint("RIGHT", row, "RIGHT", -16, 0)
    return row
  end

  -- Karte Darstellung
  local c1 = W.Card(left, L.MD_CARD_LOOK)
  c1:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  c1:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)

  v.styleRow = AddRow(c1, L.SET_STYLE, L.MD_STYLE_TIP)
  v.style = W.Segment(v.styleRow, {
    { key = "blizzard", label = L.MD_STYLE_GAME }, { key = "modern", label = L.STYLE_NAME_MODERN }, { key = "flat", label = L.STYLE_NAME_FLAT },
  }, 68, function(key) if not loading then ns.SetStyle(key) end end)
  v.style:SetPoint("RIGHT", v.styleRow, "RIGHT", -16, 0)

  v.schemeRow = AddRow(c1, L.MD_SCHEME, L.MD_SCHEME_TIP, function() T.SetScheme(DEF_SCHEME) v.Refresh() end)
  v.scheme = W.Segment(v.schemeRow, { { key = "earth", label = L.MD_SCHEME_EARTH }, { key = "night", label = L.MD_SCHEME_NIGHT }, { key = "dusk", label = L.MD_SCHEME_DUSK } }, 62,
    function(key) if not loading then T.SetScheme(key) v.Refresh() end end)
  v.scheme:SetPoint("RIGHT", v.schemeRow, "RIGHT", -40, 0)

  v.accentRow = AddRow(c1, L.MD_ACCENT, L.MD_ACCENT_TIP, function() T.SetAccent(DEF_ACCENT) v.Refresh() end)
  v.accent = W.Segment(v.accentRow, { { key = "peach", label = L.MD_ACCENT_PEACH }, { key = "gold", label = L.MD_ACCENT_GOLD }, { key = "blue", label = L.MD_ACCENT_BLUE } }, 62,
    function(key) if not loading then T.SetAccent(key) v.Refresh() end end)
  v.accent:SetPoint("RIGHT", v.accentRow, "RIGHT", -40, 0)

  v.scaleRow = AddRow(c1, L.SET_SCALE, L.SET_SCALE_HINT, function() ns.SetScale(1) ns.ApplyScale() v.Refresh() end)
  v.scale = W.Slider(v.scaleRow, 168, 80, 130, 5, function(val)
    if loading then return end
    ns.SetScale(val / 100)
    ns.ApplyScale()
    v.Refresh()
  end, 100, function(x) return x .. " %" end)
  v.scale:SetPoint("RIGHT", v.scaleRow, "RIGHT", -40, 0)

  -- Karte Verhalten
  local c2 = W.Card(right, L.MD_CARD_BEHAVIOR)
  c2:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
  c2:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, 0)
  v.quiet = SwitchRow(c2, L.SET_QUIET, L.SET_QUIET_HINT, function(on) ns.SetQuiet(on) end)
  v.sync = SwitchRow(c2, L.SET_SYNC, L.SET_SYNC_HINT, function(on) if ns.Sync then ns.Sync.SetEnabled(on) end if win and win.RefreshSync then win.RefreshSync() end end)
  v.minimap = SwitchRow(c2, L.SET_MINIMAP, L.SET_MINIMAP_HINT, function(on) ns.SetMinimapButtonShown(on) end)
  v.patchnotes = SwitchRow(c2, L.SET_PATCHNOTES, L.SET_PATCHNOTES_HINT, function(on) ns.Settings().patchnotesOnUpdate = on and true or false end)
  v.updateChat = SwitchRow(c2, L.SET_UPDCHAT, L.SET_UPDCHAT_HINT, function(on) if ns.Update then ns.Update.SetChat(on) end end)
  v.requests = SwitchRow(c2, L.SET_REQUESTS, L.SET_REQUESTS_HINT, function(on) if ns.Requests then ns.Requests.SetEnabled(on) end end)
  -- Gesperrte Spieler: Zeile mit Knopf "Entsperren..." (Menü mit den Namen)
  v.blockedRow = AddRow(c2, L.SET_BLOCKED, L.SET_BLOCKED_HINT)
  v.blockedBtn = W.Button(v.blockedRow, L.SET_BLOCKED_PICK, 140, "default", function(self)
    local items = {}
    for i, n in ipairs(ns.Requests and ns.Requests.Blocked() or {}) do
      if i > 12 then break end -- v0.16.1 (K5): Menü zeigt 12; nach dem Entsperren rücken die nächsten nach (Hinweis am Knopf)
      items[#items + 1] = { key = n, label = string.format(L.SET_UNBLOCK, n) }
    end
    if #items == 0 then return end
    W.Menu(self, items, nil, function(k) ns.Requests.Unblock(k) v.Refresh() end)
  end)
  v.blockedBtn:SetPoint("RIGHT", v.blockedRow, "RIGHT", -16, 0)

  -- Karte Daten
  local c3 = W.Card(left, L.MD_CARD_DATA)
  c3:SetPoint("TOPLEFT", c1, "BOTTOMLEFT", 0, -16)
  c3:SetPoint("TOPRIGHT", c1, "BOTTOMRIGHT", 0, -16)
  v.resetRow = AddRow(c3, L.SET_RESET, L.SET_RESET_HINT)
  v.resetButton = W.Button(v.resetRow, L.SET_RESET_BTN, 120, "default", function()
    W.Confirm(f, L.MD_RESET_TITLE, L.MD_RESET_TEXT, L.SET_RESET_BTN, L.MD_CANCEL, function()
      ns.ResetSettings()
      if ns.Print then ns.Print(L.SET_RESET_DONE) end
    end)
  end)
  v.resetButton:SetPoint("RIGHT", v.resetRow, "RIGHT", -16, 0)
  v.cards = { c1, c2, c3 }

  function v.Refresh()
    loading = true
    local st = ns.Settings()
    v.style.Select(ns.GetStyle())
    v.scheme.Select(T.Scheme())
    v.accent.Select(T.Accent())
    v.schemeRow.SetModified(T.Scheme() ~= DEF_SCHEME)
    v.accentRow.SetModified(T.Accent() ~= DEF_ACCENT)
    local pct = math.floor(ns.GetScale() * 100 + 0.5)
    v.scale.SetValue(pct, true)
    v.scaleRow.SetModified(pct ~= 100)
    v.quiet.sw.SetOn(ns.Quiet())
    v.sync.sw.SetOn(ns.Sync and ns.Sync.Enabled() or false)
    v.minimap.sw.SetOn(not (st.minimap and st.minimap.hide))
    v.patchnotes.sw.SetOn(ns.ShowPatchnotesOnUpdate())
    v.updateChat.sw.SetOn(ns.Update and ns.Update.ChatEnabled() or false)
    v.requests.sw.SetOn(ns.Requests and ns.Requests.Enabled() or false)
    local nb = ns.Requests and #ns.Requests.Blocked() or 0
    v.blockedBtn.SetLabel(nb > 12 and string.format(L.SET_BLOCKED_PICK_MORE, nb) or (nb > 0 and (L.SET_BLOCKED_PICK .. " " .. nb) or L.SET_BLOCKED_NONE))
    v.blockedBtn.SetEnabled(nb > 0)
    loading = false
  end
  page.Refresh = v.Refresh
  page.v = v
  return v
end

-- ---------------------------------------------------------------- Fenster bauen
local function Build()
  local f = CreateFrame("Frame", WIN_NAME, UIParent)
  f:SetSize(WIN_W, WIN_H)
  if f.SetFrameStrata then f:SetFrameStrata("DIALOG") end
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  if f.SetMovable then f:SetMovable(true) end
  if f.EnableMouse then f:EnableMouse(true) end
  if f.RegisterForDrag then f:RegisterForDrag("LeftButton") end
  f.shown = false
  win = f
  RestorePosition(f)

  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints(f)
  T.Fill(f.bg, "bg")
  BuildShadow(f)

  f:SetScript("OnDragStart", Guard(function(self) self:StartMoving() end))
  f:SetScript("OnDragStop", Guard(function(self) self:StopMovingOrSizing() SavePosition(self) end))
  f:SetScript("OnShow", Guard(function(self)
    self.shown = true
    SelectPage(self.activeKey or "chars")
  end))
  f:SetScript("OnHide", Guard(function(self)
    self.shown = false
    if self.StopMovingOrSizing then self:StopMovingOrSizing() end
    W.CloseMenu()
    if self.tsConfirm then self.tsConfirm:Hide() end
    if self.tsPlanPrompt then self.tsPlanPrompt:Hide() end
    if self.tsPlanImport then self.tsPlanImport:Hide() end
    -- v0.16.2 (K3): Fenster zu = Neues auf "Mein Charakter" gilt als gesehen
    if self.activeKey == "char" and ns.Requests and ns.Requests.MarkSeen then pcall(ns.Requests.MarkSeen) end
    if ns.Plan then pcall(ns.Plan.Close) end
  end))

  -- Seitenleiste
  local side = CreateFrame("Frame", nil, f)
  side:SetWidth(SIDE_W)
  side:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  side:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  side.bg = side:CreateTexture(nil, "BACKGROUND")
  side.bg:SetAllPoints(side)
  T.Fill(side.bg, "sidebar")
  f.side = side

  -- Kopf der Seitenleiste (0.11.1): großes Logo mittig, Platte dahinter, darunter Name + Untertitel.
  -- Entscheidung: runde Platte (disc-64, Token "control", Alpha 0.9, 100 px) hinter dem Logo, damit der
  -- dunkle Innenteil nicht mit der Seitenleiste (#0A0D14) verschmilzt; Kopffläche bleibt unverändert.
  local plate = T.Disc(side, 100, "control", "BACKGROUND")
  plate:SetPoint("TOP", side, "TOP", 0, -10)
  plate:SetAlpha(0.9)
  f.logoPlate = plate
  local logo = side:CreateTexture(nil, "ARTWORK")
  logo:SetSize(LOGO_SIZE, LOGO_SIZE)
  logo:SetPoint("TOP", side, "TOP", 0, -16)
  pcall(logo.SetTexture, logo, LOGO_BIG)
  f.logo = logo
  local brand = T.NewText(side, 18, "text", "CENTER")
  brand:SetPoint("TOP", side, "TOP", 0, -(HEAD_TOP + LOGO_SIZE + BRAND_GAP))
  brand:SetWidth(SIDE_W - 16)
  brand:SetText("The Spike")
  local sub = T.NewText(side, 11, "textDim", "CENTER")
  sub:SetPoint("TOP", brand, "BOTTOM", 0, -SUB_GAP)
  sub:SetWidth(SIDE_W - 16)
  sub:SetText(L.MD_SUB)
  f.brand, f.brandSub = brand, sub
  f.nav = {}
  local function NavButton(key, labelKey, glyph, y, fromBottom)
    local b = CreateFrame("Button", nil, side)
    b:SetHeight(NAV_H)
    if fromBottom then b:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 0, y) b:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", 0, y)
    else b:SetPoint("TOPLEFT", side, "TOPLEFT", 0, y) b:SetPoint("TOPRIGHT", side, "TOPRIGHT", 0, y) end
    b.key = key
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints(b)
    T.Fill(b.sel, "selected")
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetWidth(2)
    b.bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    T.Fill(b.bar, "accent")
    W.HoverWash(b, "hover")
    b.glyph = T.Glyph(b, glyph, 16, "textDim")
    b.glyph:SetPoint("LEFT", b, "LEFT", 16, 0)
    b.text = T.NewText(b, 14, "textDim", "LEFT")
    b.text:SetPoint("LEFT", b, "LEFT", 44, 0)
    b.text:SetText(L[labelKey])
    b.count = T.NewText(b, 12, "textMuted", "RIGHT")
    b.count:SetPoint("RIGHT", b, "RIGHT", -16, 0)
    b.dot = T.Disc(b, 8, "accent")
    b.dot:SetPoint("RIGHT", b, "RIGHT", -16, 0)
    b.dot:Hide()
    b:SetScript("OnClick", Guard(function() SelectPage(key) end))
    f.nav[#f.nav + 1] = b
    return b
  end
  for i, n in ipairs(NAV) do NavButton(n.key, n.label, n.glyph, -(SIDE_HEAD + (i - 1) * NAV_H)) end
  f.navSettings = NavButton("settings", "SET_TITLE", "gear", 36, true)
  local ver = T.NewText(side, 11, "textMuted", "LEFT")
  ver:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 16, 12)
  ver:SetText(string.format(L.MD_VERSION, tostring(ns.GetVersion())))

  function f.RefreshNav()
    for _, b in ipairs(f.nav) do
      b.count:SetText("")
      b.dot:Hide()
      if b.key == "chars" and f.chars and f.chars.model and f.chars.mode == "dash" then
        b.count:SetText(tostring(f.chars.model.counts.online))
      elseif b.key == "plan" and ns.Plan and ns.Plan.Count() > 0 then
        b.count:SetText(tostring(ns.Plan.Count()))
      elseif b.key == "char" and ns.Requests then
        -- Zähler: offene eingehende Anfragen; Punkt: Neues, solange die Seite nicht offen ist (kein Chat, kein Popup)
        local okC, c = pcall(ns.Requests.Counts, "in")
        if okC and c.open > 0 then b.count:SetText(tostring(c.open)) end
        if f.activeKey ~= "char" and ns.Requests.Unseen() > 0 then b.dot:Show() b.count:SetText("") end
      elseif b.key == "patchnotes" and ns.Patchnotes and ns.Patchnotes.Pending() and f.activeKey ~= "patchnotes" then
        b.dot:Show()
      end
    end
  end

  -- Kopfband
  local head = CreateFrame("Frame", nil, f)
  head:SetHeight(HEAD_H)
  head:SetPoint("TOPLEFT", f, "TOPLEFT", SIDE_W, 0)
  head:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  head.bg = head:CreateTexture(nil, "BACKGROUND")
  head.bg:SetAllPoints(head)
  T.Fill(head.bg, "header")
  head.line = T.Line(head, false, "border")
  head.line:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 0, 0)
  head.line:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", 0, 0)
  f.head = head
  f.title = T.NewText(head, 18, "text", "LEFT")
  f.title:SetPoint("TOPLEFT", head, "TOPLEFT", 16, -16)
  f.title:SetWidth(380)
  -- Tooltip mit Volltext, nur wenn der Gildenname gekürzt wurde
  f.titleHit = CreateFrame("Frame", nil, head)
  f.titleHit:SetPoint("TOPLEFT", f.title, "TOPLEFT", 0, 0)
  f.titleHit:SetPoint("BOTTOMRIGHT", f.title, "BOTTOMRIGHT", 0, 0)
  f.titleHit:EnableMouse(true)
  f.titleHit:SetScript("OnEnter", Guard(function(self)
    if f.titleFull and GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(f.titleFull)
      GameTooltip:Show()
    end
  end))
  f.titleHit:SetScript("OnLeave", Guard(function() if GameTooltip then GameTooltip:Hide() end end))
  f.titleHit:Hide()
  f.subtitle = T.NewText(head, 12, "textDim", "LEFT")
  f.subtitle:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.subtitle:SetWidth(380)
  f.close = W.IconButton(head, "close", 28, function() f:Hide() end)
  f.close:SetPoint("TOPRIGHT", head, "TOPRIGHT", -12, -12)
  f.search = W.Search(head, 220, function()
    if f.activeKey == "chars" and f.chars and f.chars.mode == "dash" then f.chars.RefreshDash() end
  end)
  f.search:SetPoint("RIGHT", f.close, "LEFT", -12, 0)
  f.search.SetHint(L.MD_SEARCH)

  -- Fußzeile
  local foot = CreateFrame("Frame", nil, f)
  foot:SetHeight(FOOT_H)
  foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", SIDE_W, 0)
  foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  foot.bg = foot:CreateTexture(nil, "BACKGROUND")
  foot.bg:SetAllPoints(foot)
  T.Fill(foot.bg, "footer")
  f.foot = foot
  f.dot = T.Disc(foot, 8, "textMuted")
  f.dot:SetPoint("LEFT", foot, "LEFT", 16, 0)
  f.syncText = T.NewText(foot, 12, "textDim", "LEFT")
  f.syncText:SetPoint("LEFT", f.dot, "RIGHT", 8, 0)
  f.syncButton = W.Button(foot, L.SYNC_BUTTON, 140, "primary", function() if ns.Sync then ns.Sync.SyncNow() end end)
  f.syncButton:SetPoint("RIGHT", foot, "RIGHT", -16, 0)
  f.syncText:SetPoint("RIGHT", f.syncButton, "LEFT", -12, 0)
  function f.RefreshSync()
    f.syncText:SetText(UI.SyncStatusText())
    local active = ns.Sync and ns.Sync.Active and ns.Sync.Active()
    T.Tint(f.dot, active and "success" or "textMuted")
  end

  -- Inhalt
  local host = CreateFrame("Frame", nil, f)
  host:SetPoint("TOPLEFT", f, "TOPLEFT", SIDE_W, -HEAD_H)
  host:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, FOOT_H)
  f.host = host

  f.tabs = {}
  local env = LegacyEnv()
  local builders = {
    chars = function(p) f.chars = BuildGuild(p, env, f) return f.chars end,
    profs = function(p) return UI.BuildModernProfs(p) end,
    recipes = function(p) return UI.BuildModernRecipes(p) end,
    plan = function(p) return UI.BuildModernPlan(p) end,
    char = function(p) return UI.BuildModernChar(p) end,
    patchnotes = function(p) return UI.BuildModernPatchnotes(p) end,
  }
  for _, n in ipairs(NAV) do
    local panel = CreateFrame("Frame", nil, host)
    panel:SetPoint("TOPLEFT", host, "TOPLEFT", PAD, -PAD)
    panel:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -PAD, PAD)
    panel:Hide()
    local ok, ui = pcall(builders[n.key], panel)
    if not ok then
      ns.ErrorNotice(string.format(L.UI_ERROR, tostring(ui)))
      ui = {}
    end
    if ui.Layout then pcall(ui.Layout, 900) end
    f.tabs[#f.tabs + 1] = { key = n.key, label = n.label, panel = panel, ui = ui }
  end

  -- Anfragen: Änderungen von Requests.lua zeichnen die Seite nur neu, wenn sie sichtbar ist
  function f.RefreshRequests()
    for _, t in ipairs(f.tabs) do if t.key == "char" and t.ui.OnChange then t.ui.OnChange() end end
  end

  f.settingsPage = CreateFrame("Frame", nil, host)
  f.settingsPage:SetPoint("TOPLEFT", host, "TOPLEFT", PAD, -PAD)
  f.settingsPage:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -PAD, PAD)
  f.settingsPage:Hide()
  local okS, errS = pcall(BuildSettings, f.settingsPage, f)
  if not okS then ns.ErrorNotice(string.format(L.UI_ERROR, tostring(errS))) end

  -- Update-Banner über der Fußzeile
  UI.AttachUpdateBanner(f, { modern = true, height = 32, setPoints = function(b)
    b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", SIDE_W + PAD, FOOT_H + 8)
    b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, FOOT_H + 8)
  end, onToggle = function(shown, h)
    host:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, FOOT_H + (shown and (h + 8) or 0))
  end })

  f.activeKey = "chars"
  if UISpecialFrames then
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == WIN_NAME then found = true end end
    if not found then table.insert(UISpecialFrames, WIN_NAME) end
  end
  f:Hide()
  if f.SetScale then pcall(f.SetScale, f, ns.GetScale()) end
  return f
end

-- ---------------------------------------------------------------- API
function Modern.Get()
  if win then return win end
  local ok, err = pcall(Build)
  if not ok then
    win = nil
    ns.lastError = tostring(err)
    ns.ErrorNotice(string.format(L.WIN_ERROR, tostring(err)))
    return nil
  end
  return win
end

function Modern.Show(tabKey, search)
  local f = Modern.Get()
  if not f then return false end
  if tabKey then f.activeKey = tabKey end
  if search ~= nil then
    for _, t in ipairs(f.tabs) do
      if t.key == "recipes" and t.ui.edit then t.ui.edit:SetText(search) end
    end
  end
  if f:IsShown() then SelectPage(f.activeKey or "chars") else f:Show() end
  return true
end

function Modern.Refresh()
  if not (win and win:IsShown()) then return end
  SelectPage(win.activeKey or "chars")
end

function Modern.Peek() return win end

-- Maße für Tests und Diagnose (0.11.2)
Modern.Metrics = {
  sideHead = SIDE_HEAD, navH = NAV_H, headTop = HEAD_TOP, logo = LOGO_SIZE,
  subBottom = HEAD_TOP + LOGO_SIZE + BRAND_GAP + BRAND_LINE + SUB_GAP + SUB_LINE,
  titleMax = TITLE_MAX,
}

-- Gildenname kann beim Login kurz fehlen: nur bei diesen Ereignissen neu setzen (kein Dauer-Abfragen).
local function OnGuildEvent()
  if win and win:IsShown() and win.activeKey == "chars" then SetGuildTitle() end
end
ns.On("PLAYER_GUILD_UPDATE", OnGuildEvent)
ns.On("GUILD_ROSTER_UPDATE", OnGuildEvent)

function Modern.ResetPlace()
  if win then win:ClearAllPoints() win:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
end
