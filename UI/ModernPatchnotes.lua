-- The Spike / UI/ModernPatchnotes.lua
-- Seite "Patchnotes" im Stil Modern: jede Version eine Karte (Fläche + Haarlinie), Kopf 36 px mit
-- Version, Datum, ggf. "NEU"-Chip und Chevron; einklappbar, neueste offen. Punkte als Liste mit
-- kleiner Akzentscheibe. Inhalt/Logik bleiben in Patchnotes.lua (Entries, IsOpen, Toggle, SetAll).
-- Farben nur über ns.Theme, Bausteine aus ns.W; kein Template, keine Animation nötig.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local UI = ns.UI
local T = ns.Theme
local W = ns.W

local HEAD_H, GAP, BAR_H, BAR_W = 36, 8, 36, 4

function UI.BuildModernPatchnotes(panel)
  local tab = { cards = {}, entries = {}, isNew = false }

  -- Knopfleiste oben: Alle aufklappen / Alle zuklappen (Ghost, rechts)
  tab.collapseAll = W.Button(panel, L.PN_COLLAPSE_ALL, 130, "ghost", function()
    ns.Patchnotes.SetAll(tab.entries, false) tab.Render(true)
  end)
  tab.expandAll = W.Button(panel, L.PN_EXPAND_ALL, 130, "ghost", function()
    ns.Patchnotes.SetAll(tab.entries, true) tab.Render(true)
  end)
  tab.collapseAll:SetHeight(24)
  tab.expandAll:SetHeight(24)
  tab.collapseAll:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
  tab.expandAll:SetPoint("RIGHT", tab.collapseAll, "LEFT", -4, 0)

  -- Debug-Log-Knopf (nur hier, klein, unten)
  tab.logButton = W.Button(panel, L.LOG_BUTTON, 100, "ghost", function()
    if ns.ShowLogWindow then ns.ShowLogWindow() end
  end)
  tab.logButton:SetHeight(24)
  tab.logButton:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)

  -- Scrollfläche
  local scroll = CreateFrame("ScrollFrame", nil, panel)
  scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -32)
  scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 32)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(600, 100)
  scroll:SetScrollChild(child)
  tab.scroll, tab.child = scroll, child

  tab.bar = scroll:CreateTexture(nil, "OVERLAY")
  T.Fill(tab.bar, "track")
  tab.bar:SetWidth(BAR_W)
  tab.bar:Hide()

  tab.empty = T.NewText(panel, 13, "textMuted", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
  tab.empty:SetText(L.NO_PATCHNOTES)

  local function ViewH()
    local h = scroll.GetHeight and scroll:GetHeight()
    if type(h) ~= "number" or h < 28 then h = 300 end -- Mindesthöhe
    return h
  end

  local function UpdateBar(cur, total)
    local vh = ViewH()
    if total > vh + 0.5 then
      local frac = vh / total
      tab.bar:ClearAllPoints()
      tab.bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -1, -math.floor(vh * (cur / total)))
      tab.bar:SetHeight(math.max(16, vh * frac))
      tab.bar:Show()
    else
      tab.bar:Hide()
    end
  end

  local function SetScroll(v)
    local max = math.max(0, (tab.contentH or 0) - ViewH())
    v = math.max(0, math.min(max, v))
    if scroll.SetVerticalScroll then scroll:SetVerticalScroll(v) end
    UpdateBar(v, tab.contentH or 0)
  end

  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", UI.Guard(function(self, delta)
    local cur = self.GetVerticalScroll and self:GetVerticalScroll() or 0
    if type(cur) ~= "number" then cur = 0 end
    SetScroll(cur - delta * 48)
  end))

  -- Karte
  local function Card(i)
    local c = tab.cards[i]
    if c then return c end
    c = { items = {} }
    c.frame = CreateFrame("Frame", nil, child)
    c.bg = c.frame:CreateTexture(nil, "BACKGROUND")
    c.bg:SetAllPoints(c.frame)
    T.Fill(c.bg, "panel")
    c.border = T.Border(c.frame, "border")

    c.head = CreateFrame("Button", nil, c.frame)
    c.head:SetHeight(HEAD_H)
    c.head:SetPoint("TOPLEFT", c.frame, "TOPLEFT", 0, 0)
    c.head:SetPoint("TOPRIGHT", c.frame, "TOPRIGHT", 0, 0)
    W.HoverWash(c.head, "hover")
    c.version = T.NewText(c.head, 13, "text", "LEFT")
    c.version:SetPoint("LEFT", c.head, "LEFT", 16, 0)
    c.version:SetWidth(110)
    c.date = T.NewText(c.head, 11, "textMuted", "LEFT")
    c.date:SetPoint("LEFT", c.head, "LEFT", 134, 0)
    c.chev = T.Glyph(c.head, "chevron-down", 16, "textDim")
    c.chev:SetPoint("RIGHT", c.head, "RIGHT", -12, 0)
    c.chip = W.Chip(c.head, 44, "accent")
    c.chip.text:SetText(L.PN_NEW or "NEU")
    c.chip.SetKind("accent", "accent")
    c.chip:SetPoint("RIGHT", c.chev, "LEFT", -10, 0)
    c.chip:Hide()
    c.line = T.Line(c.frame, false, "border")
    c.line:SetPoint("TOPLEFT", c.frame, "TOPLEFT", 0, -HEAD_H)
    c.line:SetPoint("TOPRIGHT", c.frame, "TOPRIGHT", 0, -HEAD_H)
    c.head:SetScript("OnClick", UI.Guard(function()
      if not c.entry then return end
      ns.Patchnotes.Toggle(c.entry.version, c.index)
      tab.Render(true)
    end))
    tab.cards[i] = c
    return c
  end

  local function Item(c, k)
    local it = c.items[k]
    if it then return it end
    it = {}
    it.dot = T.Disc(c.frame, 6, "accent")
    it.fs = T.NewText(c.frame, 13, "textDim", "LEFT")
    if it.fs.SetWordWrap then pcall(it.fs.SetWordWrap, it.fs, true) end
    if it.fs.SetJustifyV then pcall(it.fs.SetJustifyV, it.fs, "TOP") end
    c.items[k] = it
    return it
  end

  local function SetChevron(c, open)
    local chev = c.chev
    if chev.tsFont then
      chev:SetText(open and "v" or ">")
    elseif chev.SetTexture and chev.tsGlyph then
      pcall(chev.SetTexture, chev, T.MEDIA .. (open and "chevron-down" or "chevron-right"))
    end
  end

  function tab.Render(keepScroll)
    local P = ns.Patchnotes
    local entries = P and P.Entries() or {}
    tab.entries = entries
    local w = scroll.GetWidth and scroll:GetWidth()
    if type(w) ~= "number" or w < 100 then w = 600 end
    local cw = w - BAR_W - 6 -- Platz für die Laufleiste
    child:SetWidth(w)
    local y = 0
    for i, e in ipairs(entries) do
      local c = Card(i)
      local open = P.IsOpen(e.version, i)
      c.entry, c.index = e, i
      c.frame:ClearAllPoints()
      c.frame:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
      c.frame:SetWidth(cw)
      c.version:SetText(string.format(L.PN_VERSION, tostring(e.version)))
      c.date:SetText(e.date or "")
      c.chip:SetShown(i == 1 and tab.isNew and true or false)
      SetChevron(c, open)
      local h = HEAD_H
      local shownItems = 0
      if open and #e.items > 0 then
        local textW = math.max(60, cw - 32 - 16)
        local acc = 10
        for k, text in ipairs(e.items) do
          local it = Item(c, k)
          it.fs:ClearAllPoints()
          it.fs:SetPoint("TOPLEFT", c.frame, "TOPLEFT", 32, -(HEAD_H + acc))
          it.fs:SetWidth(textW)
          it.fs:SetText(text)
          local th = it.fs.GetStringHeight and it.fs:GetStringHeight()
          if type(th) ~= "number" or th <= 0 then
            th = 16 * math.max(1, math.ceil(#text * 6.5 / textW))
          end
          it.fs:SetHeight(th)
          it.dot:ClearAllPoints()
          it.dot:SetPoint("TOPLEFT", c.frame, "TOPLEFT", 16, -(HEAD_H + acc + 5))
          it.fs:Show() it.dot:Show()
          acc = acc + th + 6
          shownItems = k
        end
        h = HEAD_H + acc + 6
      end
      for k = shownItems + 1, #c.items do c.items[k].fs:Hide() c.items[k].dot:Hide() end
      c.line:SetShown(shownItems > 0)
      c.frame:SetHeight(h)
      c.frame:Show()
      y = y + h + GAP
    end
    for i = #entries + 1, #tab.cards do tab.cards[i].entry = nil tab.cards[i].frame:Hide() end
    tab.contentH = math.max(0, y - GAP)
    child:SetHeight(math.max(1, tab.contentH))
    local has = #entries > 0
    scroll:SetShown(has)
    tab.expandAll:SetShown(has)
    tab.collapseAll:SetShown(has)
    tab.empty:SetShown(not has)
    local cur = keepScroll and scroll.GetVerticalScroll and scroll:GetVerticalScroll() or 0
    if type(cur) ~= "number" then cur = 0 end
    SetScroll(cur)
  end

  -- "NEU"-Chip: nur solange die Version beim Öffnen ungelesen war (Seite verlassen = weg)
  function tab.SetNew(v)
    tab.isNew = v and true or false
    if tab.cards[1] and tab.cards[1].entry then tab.cards[1].chip:SetShown(tab.isNew) end
  end

  function tab.Layout() tab.Render(true) end
  function tab.Refresh() tab.Render(false) end
  return tab
end
