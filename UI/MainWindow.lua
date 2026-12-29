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
  local rowH = spec.rowH or ROW_H
  local totalW = 0
  for _, c in ipairs(cols) do totalW = totalW + c.w end

  local frame = CreateFrame("Frame", nil, parent)
  frame:SetSize(totalW + SCROLL_W, nrows * rowH)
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
    row:SetSize(totalW, rowH)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(i - 1) * rowH)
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
      local fs = NewFont(row, spec.font or "GameFontHighlightSmall", c.justify)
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
      elseif self.data and self.data.header and spec.onHeader then
        spec.onHeader(self.data)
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
    self.anchor = anchorFrame
    head:ClearAllPoints()
    frame:ClearAllPoints()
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


local function PanelEnv()
  return {
    NewList = NewList,
    rows = { chars = 19, guild = 13, profs = 21, recipes = 12, pcrafters = 3, precipes = 7 },
    NewEdit = function(parent)
      local edit = SafeFrame("EditBox", nil, parent, "InputBoxTemplate")
      edit:SetSize(260, 20)
      edit:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -2)
      if edit.SetAutoFocus then edit:SetAutoFocus(false) end
      if edit.SetFontObject and ChatFontNormal then edit:SetFontObject(ChatFontNormal) end
      if edit.SetMaxLetters then edit:SetMaxLetters(60) end
      edit:SetScript("OnEscapePressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end end))
      edit:SetScript("OnEnterPressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end end))
      return edit
    end,
    HookText = function(edit, fn) edit:SetScript("OnTextChanged", Guard(fn)) end,
    IsOpen = function() return win and win.shown end,
  }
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
  { key = "chars",   label = "TAB_CHARS",   build = function(p) return ns.UI.BuildGuildTab(p, PanelEnv()) end },
  { key = "profs",   label = "TAB_PROFS",   build = function(p) return ns.UI.BuildProfsTab(p, PanelEnv()) end },
  { key = "recipes", label = "TAB_RECIPES", build = function(p) return ns.UI.BuildRecipesTab(p, PanelEnv()) end },
  { key = "patchnotes", label = "TAB_PATCHNOTES", build = function(panel) return ns.UI.BuildPatchnotes(panel) end },
}

local function SelectTab(key)
  if not win then return end
  win.activeKey = key
  if win.CloseSettings then win.CloseSettings() end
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

  -- Stilwechsel liegt jetzt in den Einstellungen (Zahnrad).

  -- Tabs + Panels
  f.tabs = {}
  f.activeKey = f.activeKey or "chars"
  local host = CreateFrame("Frame", nil, f)
  host:SetSize(736, 400)
  host:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -68)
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
    panel:SetSize(736, 400)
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

  -- Fußzeile, EINE Reihe: links Status, rechts "Jetzt abgleichen" und Zahnrad
  f.syncText = NewFont(f, "GameFontHighlightSmall")
  f.syncText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 18)
  local sb = SafeFrame("Button", nil, f, "UIPanelButtonTemplate")
  sb:SetSize(130, 22)
  sb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -56, 14)
  if sb.SetText then sb:SetText(L.SYNC_BUTTON) end
  sb:SetScript("OnClick", Guard(function() if ns.Sync then ns.Sync.SyncNow() end end))
  f.syncButton = sb
  f.syncText:SetPoint("RIGHT", sb, "LEFT", -10, 0)
  function f.RefreshSync()
    f.syncText:SetText(ns.UI.SyncStatusText())
  end
  ns.UI.AttachSettings(f, host, { Select = function(key) SelectTab(key) end })
  f.gear:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 12)
  -- Update-Banner: freier Streifen zwischen Inhalt und Fußzeile
  ns.UI.AttachUpdateBanner(f, { setPoints = function(b)
    b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 40)
    b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 40)
  end })

  -- ESC schließt
  if UISpecialFrames then
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == WIN_NAME then found = true end end
    if not found then table.insert(UISpecialFrames, WIN_NAME) end
  end
  f:Hide()
  if f.SetScale then pcall(f.SetScale, f, ns.GetScale()) end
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
  if not (win and win:IsShown()) then return end
  if win.settingsOn then
    win.settings.Refresh()
    win.RefreshSync()
  else
    SelectTab(win.activeKey or "chars")
  end
end

function Flat.Peek() return win end
