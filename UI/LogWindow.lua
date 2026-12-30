-- The Spike / UI/LogWindow.lua
-- Kleines Fenster mit dem fertigen Debug-Log: mehrzeilige EditBox in ScrollFrame, beim Öffnen
-- komplett markiert + Fokus -> Nutzer drückt nur Strg+C. Text ist gegen Tippen geschützt
-- (OnTextChanged setzt den Originaltext zurück), aber markier- und kopierbar.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local WIN_NAME = "TheSpikeLogFrame"
local W, H = 560, 380
local win

local function Guard(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then ns.ErrorNotice("Log-Fenster: " .. tostring(err)) end
  end
end

local function Frame(kind, name, parent, ...)
  for i = 1, select("#", ...) do
    local tpl = select(i, ...)
    if tpl then
      local ok, f = pcall(CreateFrame, kind, name, parent, tpl)
      if ok and f then return f end
    end
  end
  return CreateFrame(kind, name, parent)
end

local function Fill(f)
  local ok, text = pcall(ns.BuildReport)
  if not ok then
    text = string.format(L.LOG_ERROR, tostring(text))
    ns.Log("ERROR", text)
  end
  f.reportText = text
  f.edit:SetText(text)
  if f.edit.SetCursorPosition then f.edit:SetCursorPosition(0) end
  if f.scroll.SetVerticalScroll then f.scroll:SetVerticalScroll(0) end
  -- Höhe der EditBox an den Text anpassen (sonst scrollt der ScrollFrame nicht)
  local _, lines = text:gsub("\n", "")
  f.edit:SetHeight(math.max(260, (lines + 2) * 13))
end

-- Hauptfenster (je Stil) suchen, das gerade offen ist; alles per pcall.
local function MainWindow()
  for _, key in ipairs({ "Modern", "Blizz", "Flat" }) do
    local m = ns[key]
    if m and m.Peek then
      local ok, w = pcall(m.Peek)
      if ok and type(w) == "table" and w.IsShown and w:IsShown() then return w end
    end
  end
end

-- Neben das Hauptfenster setzen (rechts, sonst links, sonst darüber versetzt); ohne Hauptfenster: Mitte.
local function Place(f)
  local main = MainWindow()
  f:ClearAllPoints()
  local ok = main and pcall(function()
    local pw = UIParent:GetWidth() or 0
    local ms = (main.GetScale and main:GetScale()) or 1
    local l, r = main:GetLeft(), main:GetRight()
    if not l or not r then error("keine Geometrie") end
    local fs = (f.GetScale and f:GetScale()) or 1
    if fs <= 0 then fs = 1 end
    -- Koordinaten in UIParent-Einheiten (Hauptfenster kann skaliert sein)
    l, r = l * ms, r * ms
    local lw = W * fs
    if pw - r >= lw + 12 then
      f:SetPoint("TOPLEFT", main, "TOPRIGHT", 8, 0)
    elseif l >= lw + 12 then
      f:SetPoint("TOPRIGHT", main, "TOPLEFT", -8, 0)
    else
      -- kein Platz: darüber, nach unten rechts versetzt, höher geschichtet
      f:SetPoint("CENTER", main, "CENTER", 40, -40)
      if f.SetFrameStrata then f:SetFrameStrata("FULLSCREEN_DIALOG") end
      if f.SetFrameLevel and main.GetFrameLevel then f:SetFrameLevel((main:GetFrameLevel() or 1) + 30) end
      return
    end
    if f.SetFrameStrata then f:SetFrameStrata("DIALOG") end
  end)
  if not ok then
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
end

local function SelectAll(f)
  if f.edit.SetFocus then f.edit:SetFocus() end
  if f.edit.HighlightText then f.edit:HighlightText() end
end

local function Build()
  local f = Frame("Frame", WIN_NAME, UIParent, "BasicFrameTemplateWithInset", "DialogBoxFrame")
  f:SetSize(W, H)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  if f.SetFrameStrata then f:SetFrameStrata("DIALOG") end
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  if f.SetMovable then f:SetMovable(true) end
  if f.EnableMouse then f:EnableMouse(true) end
  if f.RegisterForDrag then f:RegisterForDrag("LeftButton") end
  f:SetScript("OnDragStart", Guard(function(self) self:StartMoving() end))
  f:SetScript("OnDragStop", Guard(function(self) self:StopMovingOrSizing() end))

  -- Fallback-Hintergrund, falls das Template fehlte
  if type(f.TitleText) ~= "table" and type(f.Bg) ~= "table" and f.CreateTexture then
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    if bg.SetColorTexture then bg:SetColorTexture(0.05, 0.05, 0.08, 0.95) end
  end

  local title = type(f.TitleText) == "table" and f.TitleText or nil
  if not title then
    title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", f, "TOP", 0, -10)
  end
  title:SetText(L.LOG_TITLE)

  local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -30)
  hint:SetText(L.LOG_HINT)

  local scroll = Frame("ScrollFrame", WIN_NAME .. "Scroll", f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -50)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -34, 44)
  f.scroll = scroll

  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  if edit.SetAutoFocus then edit:SetAutoFocus(false) end
  if edit.SetFontObject and rawget(_G, "ChatFontNormal") then edit:SetFontObject(ChatFontNormal) end
  edit:SetWidth(W - 60)
  edit:SetHeight(300)
  if edit.SetMaxLetters then edit:SetMaxLetters(0) end
  scroll:SetScrollChild(edit)
  f.edit = edit

  -- schreibgeschützt: jede Änderung wird auf den Originaltext zurückgesetzt
  edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput and f.reportText and self:GetText() ~= f.reportText then
      self:SetText(f.reportText)
      if self.HighlightText then self:HighlightText() end
    end
  end)
  edit:SetScript("OnEscapePressed", Guard(function() f:Hide() end))
  edit:SetScript("OnMouseUp", Guard(function() end)) -- Klick darf die Markierung setzen/ändern, Text bleibt fest

  local regen = Frame("Button", nil, f, "UIPanelButtonTemplate")
  regen:SetSize(120, 22)
  regen:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 12)
  if regen.SetText then regen:SetText(L.LOG_REGEN) end
  regen:SetScript("OnClick", Guard(function() Fill(f) SelectAll(f) end))
  f.regenButton = regen

  local close = Frame("Button", nil, f, "UIPanelButtonTemplate")
  close:SetSize(100, 22)
  close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
  if close.SetText then close:SetText(L.CLOSE) end
  close:SetScript("OnClick", Guard(function() f:Hide() end))
  f.closeButton = close

  -- 0.12.1: eigenes X, ausdrücklich verdrahtet und über dem Inhalt (das X der Spielvorlage schloss in Forever nicht)
  if type(f.CloseButton) == "table" and f.CloseButton.Hide then pcall(f.CloseButton.Hide, f.CloseButton) end
  local x = Frame("Button", nil, f, "UIPanelButtonTemplate")
  x:SetSize(22, 22)
  x:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
  if x.SetText then x:SetText("X") end
  if x.EnableMouse then x:EnableMouse(true) end
  if x.SetFrameLevel and f.GetFrameLevel then x:SetFrameLevel((f:GetFrameLevel() or 1) + 20) end
  x:SetScript("OnClick", Guard(function() f:Hide() end))
  f.xButton = x

  f:SetScript("OnShow", Guard(function(self) Place(self) Fill(self) SelectAll(self) end))
  f:SetScript("OnHide", Guard(function(self)
    if self.StopMovingOrSizing then self:StopMovingOrSizing() end
    if self.edit.ClearFocus then self.edit:ClearFocus() end
  end))

  if type(UISpecialFrames) == "table" then
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == WIN_NAME then found = true end end
    if not found then table.insert(UISpecialFrames, WIN_NAME) end
  end
  f:Hide()
  return f
end

function ns.ShowLogWindow()
  if not win then
    local ok, res = pcall(Build)
    if not ok then
      ns.ErrorNotice("Log-Fenster konnte nicht erstellt werden: " .. tostring(res))
      -- Notlösung: Bericht in den Chat
      local ok2, text = pcall(ns.BuildReport)
      if ok2 then for line in tostring(text):gmatch("[^\n]+") do ns.Print(line) end end
      return false
    end
    win = res
  end
  if win:IsShown() then Fill(win) SelectAll(win) else win:Show() end
  return true
end

function ns.PeekLogWindow() return win end
