-- The Spike / UI/BlizzWindow.lua
-- Fenster im Blizzard-Look: ButtonFrameTemplate, PanelTabButtonTemplate, SearchBoxTemplate,
-- WowScrollBoxList + MinimalScrollBar. Eigenbau; das Vorgehen (Template-Vorabprüfung per
-- C_XMLUtil.GetTemplateInfo, Tabs unter dem Rahmen, ScrollBox-Liste) folgt dem MIT-Addon
-- "Guildon" von DonCoohd (github.com/WoW-Forever-Addons/guildon). Kein Code wörtlich übernommen.
-- Fehlt etwas oder schlägt der Bau fehl, nutzt UI/Window.lua den einfachen Stil (MainWindow.lua).
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local UI = ns.UI
local Guard, SetColor, NewFont = UI.Guard, UI.SetColor, UI.NewFont

local WIN_NAME = "TheSpikeBlizzFrame"
local DEF_W, DEF_H = 860, 580
local MIN_W, MIN_H, MAX_W, MAX_H = 600, 380, 1300, 900
local ROW_H = 20
local FOOT_H = 50
local TONE_INSET = { 0.14, 0.13, 0.12, 0.70 }

local Blizz = {}
ns.Blizz = Blizz
local win

-- ---------------------------------------------------------------- Verfügbarkeit
local NEED_TEMPLATES = {
  "ButtonFrameTemplate", "PanelTabButtonTemplate", "UIPanelButtonTemplate", "UICheckButtonTemplate",
  "SearchBoxTemplate", "PanelResizeButtonTemplate", "WowScrollBoxList", "MinimalScrollBar",
}
local NEED_FUNCS = {
  "ButtonFrameTemplate_HideButtonBar", "CreateScrollBoxListLinearView", "CreateDataProvider",
  "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab", "PanelTemplates_TabResize",
}

-- nil, wenn alles da ist; sonst Text, was fehlt.
function ns.BlizzMissing()
  local X = rawget(_G, "C_XMLUtil")
  if not (type(X) == "table" and type(X.GetTemplateInfo) == "function") then return "C_XMLUtil.GetTemplateInfo" end
  for _, t in ipairs(NEED_TEMPLATES) do
    local ok, info = pcall(X.GetTemplateInfo, t)
    if not (ok and info) then return "Template " .. t end
  end
  for _, fn in ipairs(NEED_FUNCS) do
    if type(rawget(_G, fn)) ~= "function" then return fn end
  end
  local SU = rawget(_G, "ScrollUtil")
  if not (type(SU) == "table" and type(SU.InitScrollBoxListWithScrollBar) == "function") then return "ScrollUtil" end
  return nil
end

function ns.BlizzAvailable() return ns.BlizzMissing() == nil end

-- ---------------------------------------------------------------- Liste (ScrollBox)
-- spec: columns = { {weight=, title=, justify=}, ... }, onClick(data), onEnter(row, data)
local function NewList(parent, spec)
  local list = { data = {}, cols = spec.columns }
  local totalWeight = 0
  for _, c in ipairs(list.cols) do totalWeight = totalWeight + c.weight end

  list.head = CreateFrame("Frame", nil, parent)
  list.head:SetHeight(ROW_H)
  list.headFs = {}
  for i, c in ipairs(list.cols) do
    local fs = NewFont(list.head, "GameFontNormalSmall", c.justify)
    fs:SetText(c.title or "")
    list.headFs[i] = fs
  end

  list.box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
  list.bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
  list.box:SetPoint("TOPLEFT", list.head, "BOTTOMLEFT", 0, -2)
  list.box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -20, spec.bottom or 0)
  list.bar:SetPoint("TOPLEFT", list.box, "TOPRIGHT", 4, 0)
  list.bar:SetPoint("BOTTOMLEFT", list.box, "BOTTOMRIGHT", 4, 0)
  list.head:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, spec.top or 0)
  -- Rechte Kante am Elternframe (gleiche Kante wie list.box), NICHT an list.box:
  -- die Liste hängt mit TOPLEFT am Kopf, ein Anker zurück wäre ein Zirkelbezug.
  list.head:SetPoint("RIGHT", parent, "RIGHT", -20, 0)

  -- Spaltenbreiten aus Listenbreite (proportional)
  local function ColumnWidths()
    local w = (list.box.GetWidth and list.box:GetWidth()) or 600
    if type(w) ~= "number" or w < 100 then w = 600 end
    local xs, ws, x = {}, {}, 28 -- 28 px links für das Icon
    local avail = w - 28
    for i, c in ipairs(list.cols) do
      ws[i] = math.floor(avail * c.weight / totalWeight)
      xs[i] = x
      x = x + ws[i]
    end
    return xs, ws
  end

  local function PlaceRow(row)
    local xs, ws = ColumnWidths()
    for i, fs in ipairs(row.fs) do
      fs:ClearAllPoints()
      fs:SetPoint("LEFT", row, "LEFT", xs[i] + 2, 0)
      fs:SetWidth(math.max(10, ws[i] - 6))
    end
  end

  local function Fill(row, d)
    if not row.fs then
      row.fs = {}
      row.bg = row:CreateTexture(nil, "BACKGROUND")
      row.bg:SetAllPoints(row)
      SetColor(row.bg, 0.3, 0.25, 0.05, 0.45)
      row.sel = row:CreateTexture(nil, "BORDER")
      row.sel:SetAllPoints(row)
      SetColor(row.sel, 0.2, 0.4, 0.8, 0.4)
      row.hl = row:CreateTexture(nil, "HIGHLIGHT")
      row.hl:SetAllPoints(row)
      SetColor(row.hl, 1, 1, 1, 0.12)
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(16, 16)
      row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
      for i, c in ipairs(list.cols) do row.fs[i] = NewFont(row, "GameFontHighlightSmall", c.justify) end
      PlaceRow(row)
      row:SetScript("OnClick", Guard(function(self)
        if self.data and not self.data.header and spec.onClick then
          list.selected = self.data.payload
          list.RefreshVisible()
          spec.onClick(self.data)
        end
      end))
      row:SetScript("OnEnter", Guard(function(self)
        if self.data and not self.data.header and spec.onEnter then spec.onEnter(self, self.data) end
      end))
      row:SetScript("OnLeave", Guard(function() if GameTooltip then GameTooltip:Hide() end end))
    end
    row.data = d
    for i = 1, #list.cols do row.fs[i]:SetText(d.cols[i] or "") end
    row.bg:SetShown(d.header and true or false)
    row.sel:SetShown(list.selected ~= nil and d.payload == list.selected)
    local ic = d.icon
    if ic and ic.atlas and row.icon.SetAtlas then
      row.icon:SetAtlas(ic.atlas)
      row.icon:Show()
    elseif ic and ic.file then
      row.icon:SetTexture(ic.file)
      row.icon:Show()
    else
      row.icon:Hide()
    end
  end

  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_H)
  view:SetElementFactory(function(factory)
    factory("Button", Guard(Fill))
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(list.box, list.bar, view)
  list.view = view

  function list.RefreshVisible()
    if list.box.ForEachFrame then
      list.box:ForEachFrame(function(row) if row.data then Fill(row, row.data) end end)
    end
  end

  function list.Layout()
    local xs, ws = ColumnWidths()
    for i, fs in ipairs(list.headFs) do
      fs:ClearAllPoints()
      fs:SetPoint("LEFT", list.head, "LEFT", xs[i] + 2, 0)
      fs:SetWidth(math.max(10, ws[i] - 6))
    end
    if list.box.ForEachFrame then
      list.box:ForEachFrame(function(row) if row.fs then PlaceRow(row) end end)
    end
  end

  function list:SetData(rows)
    self.data = rows or {}
    local keep = type(ScrollBoxConstants) == "table" and ScrollBoxConstants.RetainScrollPosition or nil
    self.box:SetDataProvider(CreateDataProvider(self.data), keep)
    self.Layout()
  end

  return list
end

-- ---------------------------------------------------------------- Tabs (Inhalt)
local function BuildCharsTab(panel)
  local tab = {}
  tab.list = NewList(panel, { columns = {
    { weight = 12, title = L.COL_NAME }, { weight = 11, title = L.COL_REALM }, { weight = 10, title = L.COL_CLASS },
    { weight = 5, title = L.COL_LEVEL, justify = "CENTER" }, { weight = 12, title = L.COL_GUILD },
    { weight = 28, title = L.COL_PROFS }, { weight = 11, title = L.COL_UPDATED }, { weight = 9, title = L.COL_SOURCE },
  }, onEnter = function(row, d) UI.ShowCharTooltip(row, d) end })
  tab.empty = NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
  tab.empty:SetText(L.NO_CHARS)
  function tab.Refresh()
    local rows = UI.CharRows()
    tab.list:SetData(rows)
    tab.empty:SetShown(#rows == 0)
    if win then win.footerText:SetText(string.format(L.CHARS_COUNT, #rows)) end
  end
  return tab
end

local function BuildProfsTab(panel)
  local tab = {}
  tab.list = NewList(panel, { columns = {
    { weight = 36, title = L.COL_PROFESSION .. " / " .. L.COL_CHAR }, { weight = 24, title = L.COL_REALM },
    { weight = 20, title = L.COL_SKILL }, { weight = 20, title = L.COL_RECIPES },
  } })
  tab.empty = NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
  tab.empty:SetText(L.NO_PROFS)
  function tab.Refresh()
    local rows = UI.ProfRows()
    tab.list:SetData(rows)
    tab.empty:SetShown(#rows == 0)
    if win then win.footerText:SetText("") end
  end
  return tab
end

local function BuildRecipesTab(panel)
  local tab = {}
  local DETAIL_H = 100

  local edit = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
  edit:SetSize(280, 20)
  edit:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -2)
  if edit.SetAutoFocus then edit:SetAutoFocus(false) end
  if edit.SetMaxLetters then edit:SetMaxLetters(60) end
  if type(edit.Instructions) == "table" and edit.Instructions.SetText then edit.Instructions:SetText(L.SEARCH_HINT) end
  tab.edit = edit
  tab.count = NewFont(panel, "GameFontDisableSmall", "RIGHT")
  tab.count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -24, -6)
  tab.count:SetWidth(150)

  local detail = CreateFrame("Frame", nil, panel)
  detail:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
  detail:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -20, 0)
  detail:SetHeight(DETAIL_H)
  local dbg = detail:CreateTexture(nil, "BACKGROUND")
  dbg:SetAllPoints(detail)
  SetColor(dbg, 0, 0, 0, 0.35)
  tab.detailTitle = NewFont(detail, "GameFontNormal")
  tab.detailTitle:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -8)
  tab.detailTitle:SetPoint("RIGHT", detail, "RIGHT", -10, 0)
  tab.detailText = NewFont(detail, "GameFontHighlightSmall")
  tab.detailText:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -28)
  tab.detailText:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -10, 6)
  if tab.detailText.SetWordWrap then pcall(tab.detailText.SetWordWrap, tab.detailText, true) end
  if tab.detailText.SetJustifyV then tab.detailText:SetJustifyV("TOP") end

  tab.list = NewList(panel, {
    top = -28, bottom = DETAIL_H + 4,
    columns = { { weight = 38, title = L.COL_RECIPE }, { weight = 20, title = L.COL_PROFESSION }, { weight = 42, title = L.COL_CRAFTERS } },
    onClick = function(d) tab.ShowDetail(d.recipe) end,
    onEnter = function(row, d) UI.ShowRecipeTooltip(row, d.recipe) end,
  })
  tab.empty = NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 40)

  function tab.ShowDetail(g)
    local title, text, crafters = UI.RecipeDetail(g)
    tab.detailTitle:SetText(title)
    tab.detailText:SetText(text)
    UI.SetAskButtons(tab, g, crafters)
  end

  function tab.Refresh()
    local rows, count, emptyText = UI.RecipeTabData(tab, edit:GetText() or "")
    tab.list.selected = nil
    tab.list:SetData(rows)
    tab.ShowDetail(nil)
    tab.count:SetText(count)
    tab.empty:SetShown(#rows == 0)
    tab.empty:SetText(emptyText)
    tab.note:SetShown(tab.gaps)
    if win then win.footerText:SetText("") end
  end

  UI.AttachRecipeExtras(tab, panel, detail, function(cb, note)
    cb:SetPoint("TOPLEFT", edit, "TOPRIGHT", 12, 1)
    note:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 6)
  end)

  local function OnText() if win and win.shown then tab.Refresh() end end
  if edit.HookScript then edit:HookScript("OnTextChanged", Guard(OnText))
  else edit:SetScript("OnTextChanged", Guard(OnText)) end
  edit:SetScript("OnEscapePressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end end))
  return tab
end

local TAB_DEFS = {
  { key = "chars",   label = "TAB_CHARS",   build = BuildCharsTab },
  { key = "profs",   label = "TAB_PROFS",   build = BuildProfsTab },
  { key = "recipes", label = "TAB_RECIPES", build = BuildRecipesTab },
  { key = "patchnotes", label = "TAB_PATCHNOTES", build = function(panel) return UI.BuildPatchnotes(panel) end },
}

-- ---------------------------------------------------------------- Fenster
local function Store()
  local s = ns.Settings()
  s.blizz = type(s.blizz) == "table" and s.blizz or {}
  return s.blizz
end

local function Save(f, sizeOnly)
  local st = Store()
  if not sizeOnly then
    local ok, p, _, rp, x, y = pcall(f.GetPoint, f, 1)
    if ok and p then st.point, st.relPoint, st.x, st.y = p, rp, x, y end
  end
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) == "number" and type(h) == "number" then st.w, st.h = w, h end
end

local function Clamp(v, lo, hi, def)
  v = tonumber(v) or def
  return math.max(lo, math.min(hi, v))
end

local function SelectTab(key)
  if not win then return end
  win.activeKey = key
  if key == "patchnotes" and ns.Patchnotes then ns.Patchnotes.MarkSeen() end
  for i, t in ipairs(win.tabs) do
    local active = (t.key == key)
    t.panel:SetShown(active)
    if t.key == "patchnotes" and ns.Patchnotes then -- roter Punkt, solange es Neues gibt
      t.button:SetText(ns.Patchnotes.TabLabel())
      pcall(PanelTemplates_TabResize, t.button, 0)
    end
    if active then
      pcall(PanelTemplates_SetTab, win, i)
      if t.ui.Refresh then t.ui.Refresh() end
      if win.RefreshSync then win.RefreshSync() end
    end
  end
end

local function Build()
  local missing = ns.BlizzMissing()
  if missing then error("fehlt: " .. missing) end

  local f = CreateFrame("Frame", WIN_NAME, UIParent, "ButtonFrameTemplate")
  win = f
  f.shown = false
  ButtonFrameTemplate_HideButtonBar(f)
  if type(ButtonFrameTemplate_HidePortrait) == "function" then pcall(ButtonFrameTemplate_HidePortrait, f) end
  if f.SetTitle then f:SetTitle(L.TITLE .. " v" .. tostring(ns.GetVersion())) end
  f:SetFrameStrata("MEDIUM")
  if f.SetToplevel then f:SetToplevel(true) end
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)

  local st = Store()
  f:SetSize(Clamp(st.w, MIN_W, MAX_W, DEF_W), Clamp(st.h, MIN_H, MAX_H, DEF_H))
  f:ClearAllPoints()
  if st.point then f:SetPoint(st.point, UIParent, st.relPoint or st.point, st.x or 0, st.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end

  -- Ziehen am Rahmen und an der Titelleiste
  local function Drag(h)
    if not h or not h.RegisterForDrag then return end
    h:EnableMouse(true)
    h:RegisterForDrag("LeftButton")
    h:SetScript("OnDragStart", Guard(function() f:StartMoving() end))
    h:SetScript("OnDragStop", Guard(function() f:StopMovingOrSizing() Save(f) end))
  end
  Drag(f)
  Drag(type(f.TitleContainer) == "table" and f.TitleContainer or nil)

  -- Schließen-X über die Titelleiste legen, sonst ist die Klickfläche versetzt
  local close = type(f.CloseButton) == "table" and f.CloseButton or nil
  if close then
    close:SetScript("OnClick", Guard(function() f:Hide() end))
    local tc = type(f.TitleContainer) == "table" and f.TitleContainer or nil
    if tc and tc.GetFrameLevel and close.SetFrameLevel then close:SetFrameLevel((tc:GetFrameLevel() or 1) + 1) end
  end

  local inset = type(f.Inset) == "table" and f.Inset or f
  f.inset = inset
  -- Tönung per Wash-Textur
  local wash = inset:CreateTexture(nil, "BACKGROUND", nil, 1)
  wash:SetAllPoints(inset)
  SetColor(wash, TONE_INSET[1], TONE_INSET[2], TONE_INSET[3], TONE_INSET[4])

  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -6)
  content:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -6, 6 + FOOT_H)
  f.content = content

  -- Fußzeile mit kleinem Optionsbereich: Fensterstil
  f.footerText = NewFont(f, "GameFontDisableSmall")
  f.footerText:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 10, 8)
  local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  cb:SetSize(22, 22)
  cb:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -150, 4)
  cb:SetChecked(false)
  cb:SetScript("OnClick", Guard(function() ns.SetStyle("flat") end))
  local cbText = NewFont(f, "GameFontNormalSmall")
  cbText:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  cbText:SetText(L.STYLE_USE_FLAT)
  f.styleCheck = cb

  -- Sync-Zeile: Statustext, Schalter "Sync aktiv", Button "Jetzt abgleichen"
  f.syncText = NewFont(f, "GameFontHighlightSmall")
  f.syncText:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 10, 32)
  local sc = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  sc:SetSize(22, 22)
  sc:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -250, 28)
  sc:SetScript("OnClick", Guard(function(self) if ns.Sync then ns.Sync.SetEnabled(self:GetChecked() and true or false) end end))
  local scText = NewFont(f, "GameFontNormalSmall")
  scText:SetPoint("LEFT", sc, "RIGHT", 2, 0)
  scText:SetText(L.SYNC_CHECK)
  f.syncCheck = sc
  local sb = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  sb:SetSize(130, 22)
  sb:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 28)
  sb:SetText(L.SYNC_BUTTON)
  sb:SetScript("OnClick", Guard(function() if ns.Sync then ns.Sync.SyncNow() end end))
  f.syncButton = sb
  local qc = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  qc:SetSize(22, 22)
  qc:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -380, 28)
  qc:SetScript("OnClick", Guard(function(self) ns.SetQuiet(self:GetChecked() and true or false) end))
  local qcText = NewFont(f, "GameFontNormalSmall")
  qcText:SetPoint("LEFT", qc, "RIGHT", 2, 0)
  qcText:SetText(L.QUIET_CHECK)
  f.quietCheck = qc
  local lb = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  lb:SetSize(80, 18)
  lb:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 6)
  lb:SetText(L.LOG_BUTTON)
  lb:SetScript("OnClick", Guard(function() ns.ShowLogWindow() end))
  f.logButton = lb
  function f.RefreshSync()
    f.quietCheck:SetChecked(ns.Quiet())
    f.syncText:SetText(UI.SyncStatusText())
    f.syncCheck:SetChecked(ns.Sync and ns.Sync.Enabled() or false)
  end

  f.tabs = {}
  for i, def in ipairs(TAB_DEFS) do
    local panel = CreateFrame("Frame", nil, content)
    panel:SetAllPoints(content)
    panel:Hide()
    local ok, ui = pcall(def.build, panel)
    if not ok then error("Tab " .. def.key .. ": " .. tostring(ui)) end

    local b = CreateFrame("Button", WIN_NAME .. "Tab" .. i, f, "PanelTabButtonTemplate")
    b:SetID(i)
    b:SetText((def.key == "patchnotes" and ns.Patchnotes) and ns.Patchnotes.TabLabel() or L[def.label])
    if i == 1 then b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 11, 2)
    else b:SetPoint("TOPLEFT", f.tabs[i - 1].button, "TOPRIGHT", 3, 0) end
    b:SetScript("OnClick", Guard(function() SelectTab(def.key) end))
    pcall(PanelTemplates_TabResize, b, 0)
    f.tabs[i] = { key = def.key, label = def.label, button = b, panel = panel, ui = ui }
  end
  pcall(PanelTemplates_SetNumTabs, f, #TAB_DEFS)

  -- Größe veränderbar
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H) end
  local grip = CreateFrame("Button", nil, f, "PanelResizeButtonTemplate")
  grip:SetPoint("BOTTOMRIGHT", -5, 5)
  grip:SetFrameLevel((f:GetFrameLevel() or 1) + 20)
  if grip.Init then pcall(grip.Init, grip, f, MIN_W, MIN_H, MAX_W, MAX_H) end
  if grip.HookScript then grip:HookScript("OnMouseUp", Guard(function() Save(f, true) end)) end
  f.grip = grip

  local function Relayout()
    for _, t in ipairs(f.tabs) do
      if t.ui.list and t.ui.list.Layout then t.ui.list.Layout() end
      if t.ui.Layout then t.ui.Layout() end
    end
  end
  f:SetScript("OnSizeChanged", Guard(Relayout))
  f:SetScript("OnShow", Guard(function(self)
    self.shown = true
    self.styleCheck:SetChecked(false)
    SelectTab(self.activeKey or "chars")
  end))
  f:SetScript("OnHide", Guard(function(self)
    self.shown = false
    if self.StopMovingOrSizing then self:StopMovingOrSizing() end
    Save(self)
  end))

  -- ESC schließt
  if type(UISpecialFrames) == "table" then
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == WIN_NAME then found = true end end
    if not found then table.insert(UISpecialFrames, WIN_NAME) end
  end
  f:Hide()
  return f
end

-- ---------------------------------------------------------------- API (von UI/Window.lua genutzt)
-- Get: Fenster oder nil, error-Text. Fehler im Bau werden gefangen.
function Blizz.Get()
  if win then return win end
  local ok, err = pcall(Build)
  if not ok then
    if win and win.Hide then pcall(win.Hide, win) end
    win = nil
    return nil, tostring(err)
  end
  return win
end

function Blizz.Show(tabKey, search)
  local f, err = Blizz.Get()
  if not f then return false, err end
  if tabKey then f.activeKey = tabKey end
  if search ~= nil then
    for _, t in ipairs(f.tabs) do
      if t.key == "recipes" and t.ui.edit then t.ui.edit:SetText(search) end
    end
  end
  if f:IsShown() then SelectTab(f.activeKey or "chars") else f:Show() end
  return true
end

function Blizz.Refresh()
  if win and win:IsShown() then SelectTab(win.activeKey or "chars") end
end

function Blizz.Peek() return win end

-- Position und Größe zurücksetzen (/spike reset)
function Blizz.ResetPlace()
  local s = ns.Settings()
  s.blizz = nil
  if win then
    win:ClearAllPoints()
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    win:SetSize(DEF_W, DEF_H)
  end
end
