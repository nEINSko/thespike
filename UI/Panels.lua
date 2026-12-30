-- The Spike / UI/Panels.lua
-- v0.6.0: gemeinsame Bausteine für beide Fensterstile: Seitenleiste, Tab-Inhalte (Chars, Berufe,
-- Rezepte), Zahnrad und Einstellungen-Ansicht. Optik: Spielvorlagen, GameFont*, Spielgold.
-- Vorlagen/Atlas werden vorher geprüft (pcall), sonst Rückfall; nie FauxScroll/BackdropTemplate.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local UI = ns.UI
local Guard, SetColor, NewFont = UI.Guard, UI.SetColor, UI.NewFont

UI.SIDE_W = 150       -- Breite der Seitenleiste
UI.SIDE_MIN_W = 700   -- darunter (Fensterbreite) wird die Seitenleiste ausgeblendet
UI.GAP = 8

-- ---------------------------------------------------------------- Helfer
function UI.HasAtlas(a)
  if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
  local ok, info = pcall(C_Texture.GetAtlasInfo, a)
  return ok and info ~= nil and info ~= false
end

-- Frame mit Template-Kette (pcall); zuletzt ohne Template. Rückgabe: Frame, benutztes Template oder nil.
function UI.SafeFrame(ftype, parent, ...)
  for i = 1, select("#", ...) do
    local tpl = select(i, ...)
    if tpl then
      local ok, f = pcall(CreateFrame, ftype, nil, parent, tpl)
      if ok and f then return f, tpl end
    end
  end
  return CreateFrame(ftype, nil, parent), nil
end

function UI.MakeButton(parent, label, w, h, onClick)
  local b, tpl = UI.SafeFrame("Button", parent, "UIPanelButtonTemplate")
  b:SetSize(w, h)
  if tpl then
    b:SetText(label)
  else
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    SetColor(bg, 0.2, 0.2, 0.2, 0.9)
    local fs = NewFont(b, "GameFontNormal", "CENTER")
    fs:SetAllPoints(b)
    fs:SetText(label)
    b.SetText = function(_, t) fs:SetText(t) end
  end
  b:SetScript("OnClick", Guard(onClick))
  return b
end

local function Tip(owner, title, text)
  if not GameTooltip then return end
  pcall(function()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine(title, 1, 1, 1)
    if text then GameTooltip:AddLine(text, 0.7, 0.7, 0.7, true) end
    GameTooltip:Show()
  end)
end

-- ---------------------------------------------------------------- Daten: Online, Filter, Berufe
-- true / false / nil (unbekannt). Eigener Char: online; andere eigene Chars: offline.
function UI.IsOnlineEntry(e)
  if e.source == "guild" then
    if ns.Sync and ns.Sync.OnlineState then return ns.Sync.OnlineState((ns.SplitKey(e.key))) end
    return nil
  end
  return e.key == (ns.CharKey and ns.CharKey()) and true or false
end

function UI.CharCounts()
  local c = { all = 0, online = 0, own = 0, guild = 0 }
  for _, e in ipairs(ns.GetAllChars()) do
    c.all = c.all + 1
    if e.source == "guild" then c.guild = c.guild + 1 else c.own = c.own + 1 end
    if UI.IsOnlineEntry(e) == true then c.online = c.online + 1 end
  end
  return c
end

-- Einträge der Berufs-Seitenleiste: je Beruf (Icon, Name, "N Handwerker", Online-Zahl).
-- withAll = true (nur Rezepte-Tab): vorn "Alle Berufe" (= Rezepte aller Berufe als Filter).
function UI.ProfSideItems(withAll)
  local items, icons = {}, UI.ProfIcons()
  if withAll then items[1] = { key = "all", label = L.SIDE_ALL_PROFS } end
  for _, prof in ipairs(ns.BuildProfessionIndex()) do
    local on = 0
    for _, it in ipairs(prof.list) do if UI.IsOnlineEntry(it.entry) == true then on = on + 1 end end
    local ic = icons[prof.name]
    if not ic then for _, it in ipairs(prof.list) do if it.raw and icons[it.raw] then ic = icons[it.raw] break end end end
    items[#items + 1] = {
      key = prof.name, label = prof.name, online = on, total = #prof.list, icon = ic and { file = ic } or nil,
      sub = string.format(L.SIDE_CRAFTERS, #prof.list) .. (on > 0 and ("  |cff33ff33" .. on .. " " .. L.ONLINE .. "|r") or ""),
    }
  end
  return items
end

-- ---------------------------------------------------------------- Seitenleiste
-- spec: itemH, onSelect(key). Einträge: { key, label, sub, count, icon = {atlas=}|{file=} }
function UI.NewSidebar(parent, spec)
  local ITEM_H = spec.itemH or 34
  local sb = { items = {}, buttons = {}, offset = 0 }
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(UI.SIDE_W)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  f:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  SetColor(bg, 0, 0, 0, 0.25)
  local line = f:CreateTexture(nil, "BORDER")
  line:SetWidth(1)
  line:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  line:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  SetColor(line, 1, 1, 1, 0.1)
  sb.frame = f

  local function VisibleCount()
    local h = f:GetHeight()
    if type(h) ~= "number" or h < 100 then return 12 end
    return math.max(1, math.floor(h / ITEM_H))
  end

  local function Btn(i)
    local b = sb.buttons[i]
    if b then return b end
    b = CreateFrame("Button", nil, f)
    b:SetHeight(ITEM_H)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(i - 1) * ITEM_H)
    b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -(i - 1) * ITEM_H)
    b.selTex = b:CreateTexture(nil, "BACKGROUND")
    b.selTex:SetAllPoints(b)
    SetColor(b.selTex, 1, 1, 1, 0.08)
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetWidth(3)
    b.bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    SetColor(b.bar, 1, 0.82, 0, 1)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b)
    SetColor(b.hl, 1, 1, 1, 0.05)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.icon:SetPoint("LEFT", b, "LEFT", 10, 0)
    b.text = NewFont(b, "GameFontHighlight")
    b.subText = NewFont(b, "GameFontDisableSmall")
    b.count = NewFont(b, "GameFontDisableSmall", "RIGHT")
    b.count:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    if b.EnableMouseWheel then b:EnableMouseWheel(true) end
    b:SetScript("OnMouseWheel", Guard(function(_, delta) sb.Scroll(-delta) end))
    b:SetScript("OnClick", Guard(function(self) if self.key ~= nil then sb.Select(self.key) end end))
    sb.buttons[i] = b
    return b
  end

  local function Fill(b, it)
    b.key = it.key
    local selected = (it.key == sb.selected)
    b.selected = selected
    b.selTex:SetShown(selected)
    b.bar:SetShown(selected)
    local x = 12
    local ic = it.icon
    if ic and ic.atlas and b.icon.SetAtlas and UI.HasAtlas(ic.atlas) then
      b.icon:SetAtlas(ic.atlas)
      b.icon:Show()
      x = 34
    elseif ic and ic.file then
      b.icon:SetTexture(ic.file)
      b.icon:Show()
      x = 34
    else
      b.icon:Hide()
    end
    b.text:ClearAllPoints()
    b.subText:ClearAllPoints()
    b.text:SetWidth(UI.SIDE_W - x - (it.count and 34 or 8))
    b.text:SetText((selected and "|cffffd100" or "") .. it.label .. (selected and "|r" or ""))
    if it.sub then
      b.text:SetPoint("TOPLEFT", b, "TOPLEFT", x, -5)
      b.subText:SetPoint("TOPLEFT", b, "TOPLEFT", x, -19)
      b.subText:SetWidth(UI.SIDE_W - x - 6)
      b.subText:SetText(it.sub)
      b.subText:Show()
    else
      b.text:SetPoint("LEFT", b, "LEFT", x, 0)
      b.subText:SetText("")
      b.subText:Hide()
    end
    b.count:SetText(it.count ~= nil and tostring(it.count) or "")
    b:Show()
  end

  function sb.Render()
    local n = VisibleCount()
    local maxOff = math.max(0, #sb.items - n)
    if sb.offset > maxOff then sb.offset = maxOff end
    if sb.offset < 0 then sb.offset = 0 end
    for i = 1, math.max(n, #sb.buttons) do
      local it = i <= n and sb.items[sb.offset + i] or nil
      if it then Fill(Btn(i), it)
      elseif sb.buttons[i] then sb.buttons[i].key = nil sb.buttons[i]:Hide() end
    end
  end

  function sb.Scroll(d) sb.offset = sb.offset + d sb.Render() end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", Guard(function(_, delta) sb.Scroll(-delta) end))

  function sb.SetItems(items)
    sb.items = items or {}
    local found = false
    for _, it in ipairs(sb.items) do if it.key == sb.selected then found = true end end
    if not found then sb.selected = sb.items[1] and sb.items[1].key or nil end
    sb.Render()
  end

  -- silent = true: nur markieren, onSelect nicht rufen
  function sb.Select(key, silent)
    sb.selected = key
    sb.Render()
    if not silent and spec.onSelect then spec.onSelect(key) end
  end

  return sb
end

-- Inhaltsbereich eines Tabs: links Seitenleiste, rechts der Hauptteil.
-- Layout(fensterBreite): unter UI.SIDE_MIN_W ist die Seitenleiste ausgeblendet.
function UI.NewSplit(panel, sideSpec)
  local sp = {}
  sp.main = CreateFrame("Frame", nil, panel)
  sp.side = UI.NewSidebar(panel, sideSpec)
  function sp.Layout(winW)
    sp.collapsed = type(winW) == "number" and winW < UI.SIDE_MIN_W
    sp.side.frame:SetShown(not sp.collapsed)
    sp.main:ClearAllPoints()
    sp.main:SetPoint("TOPLEFT", panel, "TOPLEFT", sp.collapsed and 0 or (UI.SIDE_W + UI.GAP), 0)
    sp.main:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
  end
  sp.Layout(nil)
  return sp
end

-- ---------------------------------------------------------------- Tab Chars
-- env: NewList(parent, spec), rows (nur einfacher Stil)
function UI.BuildCharsTab(panel, env)
  local tab = { filter = "all" }
  local split = UI.NewSplit(panel, { itemH = 28, onSelect = function(key) tab.filter = key tab.Refresh() end })
  tab.split, tab.side = split, split.side
  local main = split.main
  tab.list = env.NewList(main, {
    rows = env.rows and env.rows.chars, top = 0, bottom = 22,
    columns = {
      { title = L.COL_NAME, weight = 30, min = 120, w = 150 },
      { title = L.COL_LEVEL, weight = 8, min = 40, w = 40, justify = "CENTER" },
      { title = L.COL_PROFS, weight = 32, min = 150, w = 170 },
      { title = L.COL_UPDATED, weight = 18, min = 90, w = 100 },
      { title = L.COL_SOURCE, weight = 12, min = 70, w = 80 },
    },
    onEnter = function(row, d) UI.ShowCharTooltip(row, d) end,
  })
  if tab.list.Place then tab.list:Place(main, 0, 0) end
  tab.legend = NewFont(main, "GameFontDisableSmall")
  tab.legend:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 4, 4)
  tab.legend:SetText(string.format(L.LEGEND, "|cff33ff33\226\128\162|r", "|cff999999\226\128\162|r"))
  tab.empty = NewFont(main, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", main, "CENTER", 0, 0)

  function tab.Refresh()
    local c = UI.CharCounts()
    split.side.SetItems({
      { key = "all", label = L.F_ALL, count = c.all }, { key = "online", label = L.F_ONLINE, count = c.online },
      { key = "own", label = L.F_OWN, count = c.own }, { key = "guild", label = L.F_GUILD, count = c.guild },
    })
    tab.filter = split.side.selected or "all"
    local rows = UI.CharRows(tab.filter)
    tab.list.selected = nil
    tab.list:SetData(rows)
    tab.empty:SetText(c.all == 0 and L.NO_CHARS or L.NO_CHARS_FILTER)
    tab.empty:SetShown(#rows == 0)
  end
  function tab.Layout(w)
    split.Layout(w)
    if tab.list.Layout then tab.list.Layout() end
  end
  return tab
end

-- ---------------------------------------------------------------- Tab Rezepte
-- env: NewList, NewEdit(parent) -> edit, HookText(edit, fn), IsOpen()
function UI.BuildRecipesTab(panel, env)
  local tab = { profFilter = "all" }
  local DETAIL_H = 104
  local split = UI.NewSplit(panel, { itemH = 36, onSelect = function(key) tab.profFilter = key tab.Refresh() end })
  tab.split, tab.side = split, split.side
  local main = split.main

  local edit = env.NewEdit(main)
  tab.edit = edit
  tab.count = NewFont(main, "GameFontDisableSmall", "RIGHT")
  tab.count:SetPoint("TOPRIGHT", main, "TOPRIGHT", -24, -6)
  tab.count:SetWidth(110)

  local detail = CreateFrame("Frame", nil, main)
  detail:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 0, 0)
  detail:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -20, 0)
  detail:SetHeight(DETAIL_H)
  local dbg = detail:CreateTexture(nil, "BACKGROUND")
  dbg:SetAllPoints(detail)
  SetColor(dbg, 0, 0, 0, 0.35)
  tab.detailTitle = NewFont(detail, "GameFontNormal")
  tab.detailTitle:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -8)
  tab.detailTitle:SetWidth(280)
  tab.detailText = NewFont(detail, "GameFontHighlightSmall")
  tab.detailText:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -28)
  tab.detailText:SetSize(280, DETAIL_H - 40)
  if tab.detailText.SetWordWrap then pcall(tab.detailText.SetWordWrap, tab.detailText, true) end
  if tab.detailText.SetJustifyV then tab.detailText:SetJustifyV("TOP") end

  tab.list = env.NewList(main, {
    rows = env.rows and env.rows.recipes, top = -28, bottom = DETAIL_H + 8,
    columns = {
      { title = L.COL_RECIPE, weight = 38, min = 160, w = 190 },
      { title = L.COL_PROFESSION, weight = 20, min = 100, w = 110 },
      { title = L.COL_CRAFTERS, weight = 42, min = 160, w = 240 },
    },
    onClick = function(d) tab.ShowDetail(d.recipe) end,
    onEnter = function(row, d) UI.ShowRecipeTooltip(row, d.recipe) end,
  })
  if tab.list.Place then tab.list:Place(main, 0, -28) end
  tab.empty = NewFont(main, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", main, "CENTER", 0, 40)

  function tab.ShowDetail(g)
    local title, text, crafters = UI.RecipeDetail(g)
    if not g then -- Leerzustand: nur ein kleiner, gedämpfter Hinweis
      title, text = "", "|cff999999" .. L.DETAIL_HINT .. "|r"
    end
    tab.detailTitle:SetText(title)
    tab.detailText:SetText(text)
    UI.SetAskButtons(tab, g, crafters)
  end

  function tab.Refresh()
    split.side.SetItems(UI.ProfSideItems(true))
    tab.profFilter = split.side.selected or "all"
    local rows, count, emptyText = UI.RecipeTabData(tab, edit:GetText() or "")
    tab.list.selected = nil
    tab.list:SetData(rows)
    tab.ShowDetail(nil)
    tab.count:SetText(count)
    tab.empty:SetShown(#rows == 0)
    tab.empty:SetText(emptyText)
    tab.note:SetShown(tab.gaps)
  end

  UI.AttachRecipeExtras(tab, main, detail, function(cb, note)
    cb:SetPoint("LEFT", edit.anchor or edit, "RIGHT", 16, 0)
    note:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 6)
  end)
  env.HookText(edit, function() if env.IsOpen() then tab.Refresh() end end)

  function tab.Layout(w)
    split.Layout(w)
    if tab.list.Layout then tab.list.Layout() end
  end
  return tab
end

-- ---------------------------------------------------------------- Zahnrad
-- Knopf mit Zahnrad-Symbol; SetActive(true) setzt einen Goldrand (Einstellungen offen).
function UI.NewGear(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(26, 26)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints(b)
  SetColor(b.bg, 0, 0, 0, 0.35)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
  b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
  if b.icon.SetAtlas and UI.HasAtlas("GM-icon-settings") then b.icon:SetAtlas("GM-icon-settings")
  else b.icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01") end
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints(b)
  SetColor(b.hl, 1, 1, 1, 0.15)
  b.edges = {}
  local function Edge(p1, p2, w, h)
    local t = b:CreateTexture(nil, "OVERLAY")
    t:SetPoint(p1, b, p1, 0, 0)
    t:SetPoint(p2, b, p2, 0, 0)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    SetColor(t, 1, 0.82, 0, 1)
    t:Hide()
    b.edges[#b.edges + 1] = t
  end
  Edge("TOPLEFT", "TOPRIGHT", nil, 2)
  Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
  Edge("TOPLEFT", "BOTTOMLEFT", 2, nil)
  Edge("TOPRIGHT", "BOTTOMRIGHT", 2, nil)
  b.active = false
  function b.SetActive(on)
    b.active = on and true or false
    for _, t in ipairs(b.edges) do t:SetShown(b.active) end
    SetColor(b.bg, b.active and 0.3 or 0, b.active and 0.25 or 0, 0, b.active and 0.6 or 0.35)
  end
  b:SetScript("OnClick", Guard(onClick))
  b:SetScript("OnEnter", function(self) Tip(self, L.GEAR_TIP, L.GEAR_TIP_2) end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return b
end

-- ---------------------------------------------------------------- Einstellungen-Ansicht
function UI.BuildSettings(parent)
  local v = {}
  local loading = false
  local PAD, ROW = 16, 40 -- Innenrand 16 px (0.11.2)
  local BOTTOM = 16 -- Rand unter der letzten Karte
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetAllPoints(parent)
  frame:Hide()
  v.frame = frame

  -- Scrollfläche (0.11.2): die Karten sind höher als der Inhaltsbereich (Hilfe-Karte wurde unten abgeschnitten).
  local scroll
  for _, tpl in ipairs({ "UIPanelScrollFrameTemplate", false }) do
    local ok, sf = pcall(CreateFrame, "ScrollFrame", nil, frame, tpl or nil)
    if ok and sf then scroll = sf break end
  end
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -26, 0)
  -- Unterrand für schwebende Knöpfe im Inhaltsbereich (Spiel-Stil: Zahnrad); Zahnrad ragt so nie in die Knopfspalte
  function v.SetBottomInset(px)
    v.bottomInset = px or 0
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -26, v.bottomInset)
  end
  local body = CreateFrame("Frame", nil, scroll)
  local function HostW()
    local w = parent.GetWidth and parent:GetWidth() or 0
    if type(w) ~= "number" or w < 200 then w = 736 end
    return w - 26 - 8
  end
  body:SetSize(HostW(), 400)
  scroll:SetScrollChild(body)
  v.scroll, v.body = scroll, body
  local function SetScrollTo(val)
    local h = (frame.GetHeight and frame:GetHeight()) or 400
    if type(h) ~= "number" or h < 50 then h = 400 end
    local max = math.max(0, (v.contentH or 0) - h)
    val = math.max(0, math.min(max, val))
    if scroll.SetVerticalScroll then scroll:SetVerticalScroll(val) end
  end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", Guard(function(self, delta)
    local cur = self.GetVerticalScroll and self:GetVerticalScroll() or 0
    if type(cur) ~= "number" then cur = 0 end
    SetScrollTo(cur - delta * 40)
  end))
  scroll:SetScript("OnSizeChanged", Guard(function() body:SetWidth(HostW()) end))

  local cards = {}
  local function Resize()
    local h = 4
    for i, c in ipairs(cards) do h = h + (c.y + 6) + (i > 1 and UI.GAP or 0) end
    v.contentH = h + BOTTOM
    body:SetHeight(v.contentH)
  end

  local function Card(title, above)
    local c = CreateFrame("Frame", nil, body)
    if above then
      c:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -UI.GAP)
      c:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -UI.GAP)
    else
      c:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -4)
      c:SetPoint("TOPRIGHT", body, "TOPRIGHT", -4, -4)
    end
    cards[#cards + 1] = c
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(c)
    SetColor(bg, 0, 0, 0, 0.28)
    local t = NewFont(c, "GameFontNormal")
    t:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -8)
    t:SetText(title)
    c.y = 28
    c:SetHeight(c.y + 6)
    -- Zeile: Name + gedämpfte Erklärung; Rückgabe y für das Bedienelement rechts
    function c.Row(label, hint)
      local y = c.y
      local fs = NewFont(c, "GameFontHighlight")
      fs:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -y)
      fs:SetText(label)
      local h = NewFont(c, "GameFontDisableSmall")
      h:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -(y + 16))
      h:SetWidth(330)
      h:SetHeight(22)
      if h.SetWordWrap then pcall(h.SetWordWrap, h, true) end
      if h.SetJustifyV then h:SetJustifyV("TOP") end
      h:SetText(hint)
      c.y = y + ROW
      c:SetHeight(c.y + 6)
      Resize()
      return y
    end
    return c
  end

  local function Check(c, label, hint, onClick)
    local y = c.Row(label, hint)
    local cb = UI.SafeFrame("CheckButton", c, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPRIGHT", c, "TOPRIGHT", -PAD, -(y + 4))
    cb:SetScript("OnClick", Guard(function(self)
      if not loading then onClick(self:GetChecked() and true or false) end
    end))
    return cb
  end

  -- Allgemein
  local c1 = Card(L.SET_GENERAL)
  v.sync = Check(c1, L.SET_SYNC, L.SET_SYNC_HINT, function(on) if ns.Sync then ns.Sync.SetEnabled(on) end end)
  v.quiet = Check(c1, L.SET_QUIET, L.SET_QUIET_HINT, function(on) ns.SetQuiet(on) end)
  v.minimap = Check(c1, L.SET_MINIMAP, L.SET_MINIMAP_HINT, function(on) ns.SetMinimapButtonShown(on) end)

  -- Anzeige
  local c2 = Card(L.SET_DISPLAY, c1)
  local y = c2.Row(L.SET_STYLE, L.SET_STYLE_HINT)
  v.styleButtons = {}
  local function StyleButton(key, label, xoff)
    local b = UI.MakeButton(c2, label, 76, 22, function()
      if not loading and ns.GetStyle() ~= key then ns.SetStyle(key) end
    end)
    b:SetPoint("TOPRIGHT", c2, "TOPRIGHT", -PAD - xoff, -(y + 3))
    v.styleButtons[key] = b
  end
  StyleButton("flat", L.STYLE_NAME_FLAT, 0)
  StyleButton("modern", L.STYLE_NAME_MODERN, 82)
  StyleButton("blizzard", L.STYLE_NAME_BLIZZ, 164)

  local ys = c2.Row(L.SET_SCALE, L.SET_SCALE_HINT)
  local sl, tpl = UI.SafeFrame("Slider", c2, "OptionsSliderTemplate")
  sl:SetSize(130, 16)
  sl:SetPoint("TOPRIGHT", c2, "TOPRIGHT", -PAD - 50, -(ys + 8))
  if sl.SetOrientation then sl:SetOrientation("HORIZONTAL") end
  sl:SetMinMaxValues(80, 130)
  if sl.SetValueStep then sl:SetValueStep(5) end
  if sl.SetObeyStepOnDrag then pcall(sl.SetObeyStepOnDrag, sl, true) end
  if tpl then
    for _, k in ipairs({ "Low", "High", "Text" }) do
      local fs = sl[k]
      if type(fs) == "table" and fs.SetText then fs:SetText("") end
    end
  else
    local track = sl:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints(sl)
    SetColor(track, 0, 0, 0, 0.5)
    if sl.SetThumbTexture then sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal") end
  end
  v.slider = sl
  v.scaleText = NewFont(c2, "GameFontHighlight", "RIGHT")
  v.scaleText:SetPoint("TOPRIGHT", c2, "TOPRIGHT", -PAD, -(ys + 9))
  v.scaleText:SetWidth(44)
  local function ApplyNow() if ns.ApplyScale then ns.ApplyScale() end end
  sl:SetScript("OnValueChanged", Guard(function(_, val)
    if loading then return end
    local pct = math.floor((tonumber(val) or 100) / 5 + 0.5) * 5
    ns.SetScale(pct / 100)
    v.scaleText:SetText(pct .. " %")
    if not sl.dragging then ApplyNow() end -- beim Ziehen erst nach dem Loslassen (sonst springt der Regler)
  end))
  sl:SetScript("OnMouseDown", function() sl.dragging = true end)
  sl:SetScript("OnMouseUp", Guard(function() sl.dragging = false ApplyNow() end))

  v.patchnotes = Check(c2, L.SET_PATCHNOTES, L.SET_PATCHNOTES_HINT, function(on)
    ns.Settings().patchnotesOnUpdate = on and true or false
  end)
  v.updateChat = Check(c2, L.SET_UPDCHAT, L.SET_UPDCHAT_HINT, function(on)
    if ns.Update then ns.Update.SetChat(on) end
  end)

  -- Hilfe
  local c3 = Card(L.SET_HELP, c2)
  local yl = c3.Row(L.SET_LOG, L.SET_LOG_HINT)
  v.logButton = UI.MakeButton(c3, L.SET_LOG_BTN, 150, 22, function() if ns.ShowLogWindow then ns.ShowLogWindow() end end)
  v.logButton:SetPoint("TOPRIGHT", c3, "TOPRIGHT", -PAD, -(yl + 3))
  local yr = c3.Row(L.SET_RESET, L.SET_RESET_HINT)
  v.resetButton = UI.MakeButton(c3, L.SET_RESET_BTN, 150, 22, function() v.ResetClick() end)
  v.resetButton:SetPoint("TOPRIGHT", c3, "TOPRIGHT", -PAD, -(yr + 3))

  -- Zurücksetzen mit Rückfrage: erster Klick fragt, zweiter setzt zurück (fragt nach 5 s wieder zurück)
  function v.ResetClick()
    if not v.resetArmed then
      v.resetArmed = true
      v.resetButton:SetText(L.SET_RESET_ASK)
      if C_Timer and C_Timer.After then
        C_Timer.After(5, function() v.resetArmed = false v.resetButton:SetText(L.SET_RESET_BTN) end)
      end
      return
    end
    v.resetArmed = false
    v.resetButton:SetText(L.SET_RESET_BTN)
    ns.ResetSettings()
    ns.Print(L.SET_RESET_DONE)
    v.Refresh()
  end

  function v.Refresh()
    loading = true
    if scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
    Resize()
    v.sync:SetChecked(ns.Sync and ns.Sync.Enabled() or false)
    v.quiet:SetChecked(ns.Quiet())
    v.minimap:SetChecked(not ns.Settings().minimap.hide)
    v.patchnotes:SetChecked(ns.ShowPatchnotesOnUpdate())
    v.updateChat:SetChecked(ns.Update and ns.Update.ChatEnabled() or false)
    local pct = math.floor(ns.GetScale() * 100 + 0.5)
    sl:SetValue(pct)
    v.scaleText:SetText(pct .. " %")
    local cur = ns.GetStyle()
    for key, b in pairs(v.styleButtons) do
      b.isActive = (key == cur)
      local usable = key ~= "blizzard" or cur == "blizzard" or (ns.BlizzAvailable and ns.BlizzAvailable())
      if b.SetEnabled then b:SetEnabled(key ~= cur and usable and true or false) end
    end
    v.resetArmed = false
    v.resetButton:SetText(L.SET_RESET_BTN)
    loading = false
  end
  return v
end

-- Zahnrad + Einstellungen-Ansicht an ein Fenster hängen.
-- hooks.Select(tabKey): zeigt einen Tab (schließt dabei die Einstellungen). host: Bereich der Ansicht.
function UI.AttachSettings(f, host, hooks)
  f.settings = UI.BuildSettings(host)
  f.settingsOn = false
  f.gear = UI.NewGear(f, function()
    if f.settingsOn then hooks.Select(f.activeKey or "chars") else f.SetSettings(true) end
  end)
  function f.CloseSettings()
    f.settingsOn = false
    f.settings.frame:Hide()
    f.gear.SetActive(false)
  end
  function f.SetSettings(on)
    if not on then hooks.Select(f.activeKey or "chars") return end
    f.settingsOn = true
    for _, t in ipairs(f.tabs or {}) do t.panel:Hide() end
    f.settings.Refresh()
    f.settings.frame:Show()
    f.gear.SetActive(true)
    if hooks.onOpen then hooks.onOpen() end
  end
end

-- ---------------------------------------------------------------- Eintrag in den Blizzard-Optionen
-- Nur wenn die Settings-API da ist; jeder Schritt per pcall.
function ns.RegisterBlizzardOptions()
  if ns.optionsCategory then return true end
  if type(Settings) ~= "table" or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
    or type(Settings.RegisterAddOnCategory) ~= "function" then
    return false
  end
  local ok, err = pcall(function()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:Hide()
    local title = NewFont(frame, "GameFontNormalLarge", "LEFT")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16)
    title:SetText(L.TITLE .. " v" .. tostring(ns.GetVersion()))
    local text = NewFont(frame, "GameFontHighlight", "LEFT")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -UI.GAP)
    text:SetText(L.OPT_INFO)
    local b = UI.MakeButton(frame, L.OPT_OPEN, 160, 24, function() ns.ShowWindow() end)
    b:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -UI.GAP)
    local cat = Settings.RegisterCanvasLayoutCategory(frame, L.TITLE)
    Settings.RegisterAddOnCategory(cat)
    ns.optionsCategory = cat
  end)
  if not ok then
    ns.lastError = tostring(err)
    if ns.Log then ns.Log("WARN", "Optionen-Eintrag fehlgeschlagen: " .. tostring(err)) end
    return false
  end
  return true
end

if ns.On then
  ns.On("PLAYER_ENTERING_WORLD", function()
    if ns.loaded then ns.RegisterBlizzardOptions() end
  end)
end
