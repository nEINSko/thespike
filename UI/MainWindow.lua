-- The Spike / UI/MainWindow.lua
-- Hauptfenster mit Tabs (Chars, Berufe, Rezepte). Eigene Listen (Zeilen-Pool + Slider),
-- keine ScrollBox/DataProvider/FauxScroll-Templates. Optik per Existenzprüfung mit Fallback.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local WIN_NAME = "TheSpikeMainFrame"
local WIN_W, WIN_H = 760, 530
local ROW_H = 18
local SCROLL_W = 16

local win -- Fenster-Singleton

-- ---------------------------------------------------------------- Helfer
local function Guard(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then
      ns.ErrorNotice(string.format(L.UI_ERROR, tostring(err)))
    end
  end
end

-- CreateFrame mit Template-Fallbackkette; zuletzt ohne Template.
local function SafeFrame(ftype, name, parent, ...)
  for i = 1, select("#", ...) do
    local tpl = select(i, ...)
    if tpl then
      local ok, f = pcall(CreateFrame, ftype, name, parent, tpl)
      if ok and f then return f, tpl end
    end
  end
  return CreateFrame(ftype, name, parent)
end

-- Kein Template-Name (BackdropTemplate ist deprecated): Mixin wird in ApplyBackdrop nachgerüstet.
local function BackdropTpl() return nil end

local function SetColor(tex, r, g, b, a)
  if tex.SetColorTexture then tex:SetColorTexture(r, g, b, a)
  elseif tex.SetTexture then tex:SetTexture(r, g, b, a) end
end

-- Hintergrund + Rand. Ohne SetBackdrop: einfarbige Textur.
local function ApplyBackdrop(f, bgAlpha, dialog)
  if not f.SetBackdrop and BackdropTemplateMixin and Mixin then
    pcall(Mixin, f, BackdropTemplateMixin)
    if f.OnBackdropLoaded then pcall(f.OnBackdropLoaded, f) end
  end
  if f.SetBackdrop then
    local ok = pcall(f.SetBackdrop, f, {
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = dialog and "Interface\\DialogFrame\\UI-DialogBox-Border" or "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 32, edgeSize = dialog and 32 or 14,
      insets = { left = 8, right = 8, top = 8, bottom = 8 },
    })
    if ok then
      if f.SetBackdropColor then pcall(f.SetBackdropColor, f, 0.05, 0.05, 0.08, bgAlpha or 0.95) end
      return
    end
  end
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  SetColor(bg, 0.05, 0.05, 0.08, bgAlpha or 0.95)
end

local function NewFont(parent, template, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  if fs.SetJustifyH then fs:SetJustifyH(justify or "LEFT") end
  if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, false) end
  return fs
end

local function ClassColored(token, text)
  local col = RAID_CLASS_COLORS and token and RAID_CLASS_COLORS[token]
  if col then
    local hex = col.colorStr
    if not hex and col.r then
      hex = string.format("ff%02x%02x%02x", math.floor(col.r * 255 + 0.5), math.floor(col.g * 255 + 0.5), math.floor(col.b * 255 + 0.5))
    end
    if hex then return "|c" .. hex .. text .. "|r" end
  end
  return text
end

local function ClassName(token)
  if not token then return "?" end
  local tbl = LOCALIZED_CLASS_NAMES_MALE or LOCALIZED_CLASS_NAMES_FEMALE
  if tbl and tbl[token] then return tbl[token] end
  return token:sub(1, 1) .. token:sub(2):lower()
end

local function FormatTime(t)
  if not t then return L.NEVER end
  local ok, s = pcall(date, "%d.%m.%y %H:%M", t)
  return ok and s or L.NEVER
end

local function CharLabel(entry)
  local name = ns.SplitKey(entry.key)
  return ClassColored(entry.c.class, name)
end

-- ---------------------------------------------------------------- Liste (Zeilen-Pool + Slider)
local function NewList(parent, spec)
  local list = { offset = 0, data = {}, rows = {} }
  local nrows, cols = spec.rows, spec.columns
  local totalW = 0
  for _, c in ipairs(cols) do totalW = totalW + c.w end

  local frame = CreateFrame("Frame", nil, parent)
  frame:SetSize(totalW + SCROLL_W, nrows * ROW_H)
  list.frame = frame

  -- Kopfzeile
  local head = CreateFrame("Frame", nil, parent)
  head:SetSize(totalW, ROW_H)
  list.head = head
  local x = 0
  for i, c in ipairs(cols) do
    local fs = NewFont(head, "GameFontNormalSmall", c.justify)
    fs:SetPoint("LEFT", head, "LEFT", x + 2, 0)
    fs:SetWidth(c.w - 4)
    fs:SetText(c.title or "")
    x = x + c.w
  end

  local function Render()
    local data = list.data
    for i = 1, nrows do
      local row, d = list.rows[i], data[list.offset + i]
      if d then
        for ci = 1, #cols do row.fs[ci]:SetText(d.cols[ci] or "") end
        row.data = d
        row.bg:SetShown(d.header and true or false)
        row.sel:SetShown(list.selected ~= nil and d.payload == list.selected)
        row:Show()
      else
        row.data = nil
        row:Hide()
      end
    end
  end
  list.Render = Render

  local slider
  local function SetOffset(n)
    local max = math.max(0, #list.data - nrows)
    n = math.floor(n + 0.5)
    if n < 0 then n = 0 elseif n > max then n = max end
    list.offset = n
    if slider and slider:GetValue() ~= n then
      list.settingSlider = true
      slider:SetValue(n)
      list.settingSlider = false
    end
    Render()
  end
  list.SetOffset = SetOffset

  local function OnWheel(_, delta) SetOffset(list.offset - delta * 3) end

  for i = 1, nrows do
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(totalW, ROW_H)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(i - 1) * ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    SetColor(row.bg, 0.3, 0.25, 0.05, 0.5)
    row.sel = row:CreateTexture(nil, "BORDER")
    row.sel:SetAllPoints(row)
    SetColor(row.sel, 0.2, 0.4, 0.8, 0.4)
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints(row)
    SetColor(row.hl, 1, 1, 1, 0.12)
    row.fs = {}
    local cx = 0
    for ci, c in ipairs(cols) do
      local fs = NewFont(row, "GameFontHighlightSmall", c.justify)
      fs:SetPoint("LEFT", row, "LEFT", cx + 2, 0)
      fs:SetWidth(c.w - 4)
      row.fs[ci] = fs
      cx = cx + c.w
    end
    if row.EnableMouseWheel then row:EnableMouseWheel(true) end
    row:SetScript("OnMouseWheel", Guard(OnWheel))
    row:SetScript("OnClick", Guard(function(self)
      if self.data and not self.data.header and spec.onClick then
        list.selected = self.data.payload
        Render()
        spec.onClick(self.data)
      end
    end))
    row:SetScript("OnEnter", Guard(function(self)
      if self.data and not self.data.header and spec.onEnter then spec.onEnter(self, self.data) end
    end))
    row:SetScript("OnLeave", Guard(function()
      if GameTooltip then GameTooltip:Hide() end
    end))
    row:Hide()
    list.rows[i] = row
  end

  if frame.EnableMouseWheel then frame:EnableMouseWheel(true) end
  frame:SetScript("OnMouseWheel", Guard(OnWheel))

  -- Scrollbar
  slider = SafeFrame("Slider", nil, frame)
  slider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  slider:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  slider:SetWidth(SCROLL_W - 4)
  if slider.SetOrientation then slider:SetOrientation("VERTICAL") end
  local track = slider:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints(slider)
  SetColor(track, 0, 0, 0, 0.4)
  if slider.SetThumbTexture then
    slider:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    local th = slider.GetThumbTexture and slider:GetThumbTexture()
    if th and th.SetSize then th:SetSize(SCROLL_W - 4, 24) end
  end
  slider:SetMinMaxValues(0, 0)
  if slider.SetValueStep then slider:SetValueStep(1) end
  if slider.SetObeyStepOnDrag then pcall(slider.SetObeyStepOnDrag, slider, true) end
  slider:SetValue(0)
  slider:SetScript("OnValueChanged", Guard(function(_, v)
    if list.settingSlider then return end
    SetOffset(v)
  end))
  slider:Hide()
  list.slider = slider

  function list:SetData(data, keepOffset)
    self.data = data or {}
    local max = math.max(0, #self.data - nrows)
    slider:SetMinMaxValues(0, max)
    slider:SetShown(max > 0)
    SetOffset(keepOffset and self.offset or 0)
  end

  function list:Place(anchorFrame, x0, y0)
    head:SetPoint("TOPLEFT", anchorFrame, "TOPLEFT", x0, y0)
    frame:SetPoint("TOPLEFT", anchorFrame, "TOPLEFT", x0, y0 - ROW_H)
  end

  return list
end

-- ---------------------------------------------------------------- Tooltip
local function ShowRecipeTooltip(owner, g)
  if not GameTooltip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  local shown = false
  if g.id and GameTooltip.SetHyperlink then
    for _, kind in ipairs({ "spell", "enchant" }) do
      local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, kind .. ":" .. tostring(g.id))
      if ok and GameTooltip.NumLines and GameTooltip:NumLines() > 0 then shown = true break end
    end
  end
  if not shown then
    GameTooltip:ClearLines()
    GameTooltip:AddLine(g.name, 1, 1, 1)
    GameTooltip:AddLine(g.prof, 0.7, 0.7, 0.7)
  end
  GameTooltip:Show()
end

-- ---------------------------------------------------------------- Tab: Chars
local function BuildCharsTab(panel)
  local tab = {}
  tab.list = NewList(panel, {
    rows = 21,
    columns = {
      { w = 95, title = L.COL_NAME }, { w = 80, title = L.COL_REALM }, { w = 70, title = L.COL_CLASS },
      { w = 33, title = L.COL_LEVEL, justify = "CENTER" }, { w = 85, title = L.COL_GUILD },
      { w = 190, title = L.COL_PROFS }, { w = 95, title = L.COL_UPDATED }, { w = 88, title = L.COL_SOURCE },
    },
    onEnter = function(row, d) UI.ShowCharTooltip(row, d) end,
  })
  tab.list:Place(panel, 0, 0)
  tab.footer = NewFont(panel, "GameFontDisableSmall")
  tab.footer:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 2, 0)
  tab.empty = NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
  tab.empty:SetText(L.NO_CHARS)

  function tab.Refresh()
    local rows = ns.UI.CharRows()
    tab.list:SetData(rows)
    tab.empty:SetShown(#rows == 0)
    tab.footer:SetText(string.format(L.CHARS_COUNT, #rows))
  end
  return tab
end

-- ---------------------------------------------------------------- Tab: Berufe
local function BuildProfsTab(panel)
  local tab = {}
  tab.list = NewList(panel, {
    rows = 21,
    columns = {
      { w = 260, title = L.COL_PROFESSION .. " / " .. L.COL_CHAR }, { w = 170, title = L.COL_REALM },
      { w = 140, title = L.COL_SKILL }, { w = 146, title = L.COL_RECIPES },
    },
  })
  tab.list:Place(panel, 0, 0)
  tab.empty = NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
  tab.empty:SetText(L.NO_PROFS)

  function tab.Refresh()
    local rows, index = {}, ns.BuildProfessionIndex()
    for _, prof in ipairs(index) do
      rows[#rows + 1] = { header = true, cols = { "|cffffd100" .. prof.name .. "|r  (" .. #prof.list .. ")", "", "", "" } }
      for _, item in ipairs(prof.list) do
        local name, realm = ns.SplitKey(item.entry.key)
        rows[#rows + 1] = { cols = {
          "   " .. ns.UI.CharName(item.entry, name), realm,
          item.skill .. " / " .. item.max, tostring(ns.CountRecipes(item.entry.c, prof.name)),
        } }
      end
    end
    tab.list:SetData(rows)
    tab.empty:SetShown(#rows == 0)
  end
  return tab
end

-- ---------------------------------------------------------------- Tab: Rezepte
local function BuildRecipesTab(panel)
  local tab = {}
  local label = NewFont(panel, "GameFontNormal")
  label:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -4)
  label:SetText(L.SEARCH)

  local edit = SafeFrame("EditBox", nil, panel, "InputBoxTemplate")
  edit:SetSize(260, 20)
  edit:SetPoint("TOPLEFT", panel, "TOPLEFT", 60, -2)
  if edit.SetAutoFocus then edit:SetAutoFocus(false) end
  if edit.SetFontObject and ChatFontNormal then edit:SetFontObject(ChatFontNormal) end
  if edit.SetMaxLetters then edit:SetMaxLetters(60) end
  edit:SetScript("OnEscapePressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end end))
  edit:SetScript("OnEnterPressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end end))
  tab.edit = edit
  local hint = NewFont(panel, "GameFontDisableSmall")
  hint:SetPoint("LEFT", edit, "RIGHT", 10, 0)
  hint:SetText(L.SEARCH_HINT)
  tab.count = NewFont(panel, "GameFontDisableSmall", "RIGHT")
  tab.count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -6)
  tab.count:SetWidth(150)

  -- Detailbereich unten
  local detail = CreateFrame("Frame", nil, panel, BackdropTpl())
  detail:SetSize(736, 130)
  detail:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
  ApplyBackdrop(detail, 0.6)
  tab.detailTitle = NewFont(detail, "GameFontNormal")
  tab.detailTitle:SetPoint("TOPLEFT", detail, "TOPLEFT", 12, -10)
  tab.detailTitle:SetWidth(700)
  tab.detailText = NewFont(detail, "GameFontHighlightSmall")
  tab.detailText:SetPoint("TOPLEFT", detail, "TOPLEFT", 12, -30)
  tab.detailText:SetSize(700, 90)
  if tab.detailText.SetWordWrap then pcall(tab.detailText.SetWordWrap, tab.detailText, true) end
  if tab.detailText.SetJustifyV then tab.detailText:SetJustifyV("TOP") end
  tab.detailTitle:SetText(L.DETAIL_HINT)

  tab.list = NewList(panel, {
    rows = 12,
    columns = {
      { w = 280, title = L.COL_RECIPE }, { w = 140, title = L.COL_PROFESSION }, { w = 296, title = L.COL_CRAFTERS },
    },
    onClick = function(d) tab.ShowDetail(d.recipe) end,
    onEnter = function(row, d) ShowRecipeTooltip(row, d.recipe) end,
  })
  tab.list:Place(panel, 0, -28)
  tab.empty = NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 40)

  function tab.ShowDetail(g)
    local title, text = ns.UI.RecipeDetail(g)
    tab.detailTitle:SetText(title)
    tab.detailText:SetText(text)
  end

  function tab.Refresh()
    tab.index = ns.BuildRecipeIndex()
    local text = edit:GetText() or ""
    local hits = ns.SearchRecipes(tab.index, text)
    local rows = {}
    for _, g in ipairs(hits) do
      local names = {}
      for _, ch in ipairs(g.chars) do names[#names + 1] = ns.UI.CharName(ch.entry, (ns.SplitKey(ch.entry.key))) end
      rows[#rows + 1] = { payload = g, recipe = g, cols = { g.name, g.prof, table.concat(names, ", ") } }
    end
    tab.list.selected = nil
    tab.list:SetData(rows)
    tab.ShowDetail(nil)
    tab.count:SetText(string.format(L.HITS, #rows))
    tab.empty:SetShown(#rows == 0)
    tab.empty:SetText(#tab.index == 0 and L.NO_RECIPES or L.NO_HITS)
  end

  edit:SetScript("OnTextChanged", Guard(function() if win and win.shown then tab.Refresh() end end))
  return tab
end

-- ---------------------------------------------------------------- Fenster
local function SavePosition(f)
  local ok, point, _, relPoint, x, y = pcall(f.GetPoint, f, 1)
  if ok and point then
    ns.Settings().window = { point = point, relPoint = relPoint, x = x, y = y }
  end
end

local function RestorePosition(f)
  local w = ns.Settings().window
  f:ClearAllPoints()
  if w and w.point then
    f:SetPoint(w.point, UIParent, w.relPoint or w.point, w.x or 0, w.y or 0)
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
end

local TAB_DEFS = {
  { key = "chars",   label = "TAB_CHARS",   build = BuildCharsTab },
  { key = "profs",   label = "TAB_PROFS",   build = BuildProfsTab },
  { key = "recipes", label = "TAB_RECIPES", build = BuildRecipesTab },
  { key = "patchnotes", label = "TAB_PATCHNOTES", build = function(panel) return ns.UI.BuildPatchnotes(panel) end },
}

local function SelectTab(key)
  if not win then return end
  win.activeKey = key
  if key == "patchnotes" and ns.Patchnotes then ns.Patchnotes.MarkSeen() end
  for _, t in ipairs(win.tabs) do
    local active = (t.key == key)
    t.panel:SetShown(active)
    if t.button.text then
      local label = (t.key == "patchnotes" and ns.Patchnotes) and ns.Patchnotes.TabLabel() or L[t.label]
      t.button.text:SetText((active and "|cffffd100" or "|cffaaaaaa") .. label .. "|r")
    end
    SetColor(t.button.bg, active and 0.25 or 0.1, active and 0.22 or 0.1, active and 0.1 or 0.12, 0.95)
    if active and t.ui.Refresh then t.ui.Refresh() end
    if active and win.RefreshSync then win.RefreshSync() end
  end
end

local function Build()
  local f = CreateFrame("Frame", WIN_NAME, UIParent, BackdropTpl())
  f:SetSize(WIN_W, WIN_H)
  if f.SetFrameStrata then f:SetFrameStrata("DIALOG") end
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  if f.SetMovable then f:SetMovable(true) end
  if f.EnableMouse then f:EnableMouse(true) end
  if f.RegisterForDrag then f:RegisterForDrag("LeftButton") end
  ApplyBackdrop(f, 0.95, true)
  f.shown = false
  win = f
  RestorePosition(f)

  f:SetScript("OnDragStart", Guard(function(self) self:StartMoving() end))
  f:SetScript("OnDragStop", Guard(function(self)
    self:StopMovingOrSizing()
    SavePosition(self)
  end))
  f:SetScript("OnShow", Guard(function(self)
    self.shown = true
    SelectTab(self.activeKey or "chars")
  end))
  f:SetScript("OnHide", Guard(function(self)
    self.shown = false
    if self.StopMovingOrSizing then self:StopMovingOrSizing() end
  end))

  local title = NewFont(f, "GameFontNormalLarge", "CENTER")
  title:SetPoint("TOP", f, "TOP", 0, -14)
  title:SetText(L.TITLE .. " v" .. tostring(ns.GetVersion()))

  local close = SafeFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
  if close.GetNormalTexture and not close:GetNormalTexture() then
    -- Fallback-Button ohne Template: Text "X"
    close:SetSize(24, 24)
    local fs = NewFont(close, "GameFontNormal", "CENTER")
    fs:SetAllPoints(close)
    fs:SetText("X")
  end
  close:SetScript("OnClick", Guard(function() f:Hide() end))

  -- Stilwechsel (nur wenn der Blizzard-Stil verfügbar ist)
  if ns.BlizzAvailable and ns.BlizzAvailable() then
    local sb = SafeFrame("Button", nil, f, "UIPanelButtonTemplate")
    sb:SetSize(110, 20)
    sb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -40, -10)
    if sb.SetText then sb:SetText(L.STYLE_TO_BLIZZ) end
    sb:SetScript("OnClick", Guard(function() ns.SetStyle("blizzard") end))
  end

  -- Tabs + Panels
  f.tabs = {}
  local x = 18
  for _, def in ipairs(TAB_DEFS) do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(100, 24)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -38)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    SetColor(b.bg, 0.1, 0.1, 0.12, 0.95)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    SetColor(hl, 1, 1, 1, 0.1)
    b.text = NewFont(b, "GameFontNormal", "CENTER")
    b.text:SetAllPoints(b)
    x = x + 104

    local panel = CreateFrame("Frame", nil, f)
    panel:SetSize(736, 410)
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -68)
    panel:Hide()

    local ok, ui = pcall(def.build, panel)
    if not ok then
      ns.ErrorNotice(string.format(L.UI_ERROR, tostring(ui)))
      ui = {}
    end
    local entry = { key = def.key, label = def.label, button = b, panel = panel, ui = ui }
    f.tabs[#f.tabs + 1] = entry
    b:SetScript("OnClick", Guard(function() SelectTab(def.key) end))
  end

  -- Sync-Zeile unten: Status, Schalter, Button
  f.syncText = NewFont(f, "GameFontHighlightSmall")
  f.syncText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 16)
  local sb = SafeFrame("Button", nil, f, "UIPanelButtonTemplate")
  sb:SetSize(130, 22)
  sb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 12)
  if sb.SetText then sb:SetText(L.SYNC_BUTTON) end
  sb:SetScript("OnClick", Guard(function() if ns.Sync then ns.Sync.SyncNow() end end))
  f.syncButton = sb
  local sc = SafeFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  sc:SetSize(22, 22)
  sc:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -250, 12)
  sc:SetScript("OnClick", Guard(function(self) if ns.Sync then ns.Sync.SetEnabled(self:GetChecked() and true or false) end end))
  local scText = NewFont(f, "GameFontNormalSmall")
  scText:SetPoint("LEFT", sc, "RIGHT", 2, 0)
  scText:SetText(L.SYNC_CHECK)
  f.syncCheck = sc
  local qc = SafeFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  qc:SetSize(22, 22)
  qc:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -380, 12)
  qc:SetScript("OnClick", Guard(function(self) ns.SetQuiet(self:GetChecked() and true or false) end))
  local qcText = NewFont(f, "GameFontNormalSmall")
  qcText:SetPoint("LEFT", qc, "RIGHT", 2, 0)
  qcText:SetText(L.QUIET_CHECK)
  f.quietCheck = qc
  local lb = SafeFrame("Button", nil, f, "UIPanelButtonTemplate")
  lb:SetSize(80, 18)
  lb:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 34)
  if lb.SetText then lb:SetText(L.LOG_BUTTON) end
  lb:SetScript("OnClick", Guard(function() ns.ShowLogWindow() end))
  f.logButton = lb
  function f.RefreshSync()
    f.quietCheck:SetChecked(ns.Quiet())
    f.syncText:SetText(ns.UI.SyncStatusText())
    f.syncCheck:SetChecked(ns.Sync and ns.Sync.Enabled() or false)
  end

  -- ESC schließt
  if UISpecialFrames then
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == WIN_NAME then found = true end end
    if not found then table.insert(UISpecialFrames, WIN_NAME) end
  end
  f:Hide()
  return f
end

-- ---------------------------------------------------------------- API (einfacher Stil)
-- Öffentlich ist ns.ShowWindow usw. (UI/Window.lua wählt den Stil); hier nur ns.Flat.
local Flat = {}
ns.Flat = Flat

function Flat.Get()
  if win then return win end
  local ok, err = pcall(Build)
  if not ok then
    win = nil
    ns.ErrorNotice(string.format(L.WIN_ERROR, tostring(err)))
    return nil
  end
  return win
end

function Flat.Show(tabKey, search)
  local f = Flat.Get()
  if not f then return false end
  if tabKey then f.activeKey = tabKey end
  if search ~= nil then
    for _, t in ipairs(f.tabs) do
      if t.key == "recipes" and t.ui.edit then t.ui.edit:SetText(search) end
    end
  end
  if f:IsShown() then SelectTab(f.activeKey or "chars") else f:Show() end
  return true
end

function Flat.Refresh()
  if win and win:IsShown() then SelectTab(win.activeKey or "chars") end
end

function Flat.Peek() return win end
