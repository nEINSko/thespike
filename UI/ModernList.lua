-- The Spike / UI/ModernList.lua
-- Liste für den Stil "Modern": Zeilenpool mit Mausrad und dünner Laufleiste, Spaltenkopf,
-- einklappbare Gruppenköpfe. Gleiche Schnittstelle wie env.NewList der anderen Stile:
-- spec = { columns = { {weight,min,title,justify}, ... }, rowH, top, bottom, onClick, onEnter,
--          onHeader, fill(row, d) }; list:SetData(rows), list.selected, list.Layout(), list.SetTop(y).
-- Zeile d = { cols = {...}, payload, header, icon = { atlas | file } }.
local _, ns = ...
ns = ns or {}
local UI = ns.UI
local T = ns.Theme
local W = ns.W
local Guard = UI.Guard

local HEAD_H, GROUP_H, ICON_W = 24, 32, 24

function UI.ModernList(parent, spec)
  local list = { data = {}, offset = 0, rows = {}, cols = spec.columns, selected = nil }
  local rowH = spec.rowH or 28

  list.head = CreateFrame("Frame", nil, parent)
  list.head:SetHeight(HEAD_H)
  list.headFs = {}
  for i, c in ipairs(list.cols) do
    local fs = T.NewText(list.head, 11, "textMuted", c.justify)
    fs:SetText(c.title or "")
    list.headFs[i] = fs
  end
  list.headLine = T.Line(list.head, false, "border")
  list.headLine:SetPoint("BOTTOMLEFT", list.head, "BOTTOMLEFT", 0, 0)
  list.headLine:SetPoint("BOTTOMRIGHT", list.head, "BOTTOMRIGHT", 0, 0)

  list.frame = CreateFrame("Frame", nil, parent)
  list.box = list.frame
  if list.frame.EnableMouseWheel then list.frame:EnableMouseWheel(true) end
  list.bar = list.frame:CreateTexture(nil, "ARTWORK")
  T.Fill(list.bar, "track")
  list.bar:SetWidth(4)
  list.bar:Hide()

  local function Top(y)
    list.head:ClearAllPoints()
    list.head:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    list.head:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    list.frame:ClearAllPoints()
    list.frame:SetPoint("TOPLEFT", list.head, "BOTTOMLEFT", 0, 0)
    list.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, spec.bottom or 0)
  end
  Top(spec.top or 0)
  function list.SetTop(y) Top(y) list.Layout() end

  local function Width()
    local w = list.frame.GetWidth and list.frame:GetWidth() or 600
    if type(w) ~= "number" or w < 100 then w = 600 end
    return w
  end
  local function Height()
    local h = list.frame.GetHeight and list.frame:GetHeight() or 300
    if type(h) ~= "number" or h < 28 then h = 300 end
    return h
  end

  -- Spaltenbreiten: nach Gewicht, mindestens min; links 24 px für das Icon
  local function Columns()
    local avail = Width() - ICON_W - 16
    local sum = 0
    for _, c in ipairs(list.cols) do sum = sum + (c.weight or 1) end
    local xs, ws, x, total = {}, {}, ICON_W + 8, 0
    for i, c in ipairs(list.cols) do
      ws[i] = math.max(c.min or 0, math.floor(avail * (c.weight or 1) / sum))
      total = total + ws[i]
    end
    if total > avail and total > 0 then
      for i in ipairs(list.cols) do ws[i] = math.floor(ws[i] * avail / total) end
    end
    for i in ipairs(list.cols) do xs[i] = x x = x + ws[i] end
    return xs, ws
  end

  list.Columns = Columns -- 0.13.1: berechnete Spalten (x, Breite) für Tests

  local function Row(i)
    local r = list.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, list.frame)
    r:SetHeight(rowH)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints(r)
    T.Fill(r.hl, "hover")
    r.sel = r:CreateTexture(nil, "BACKGROUND")
    r.sel:SetAllPoints(r)
    T.Fill(r.sel, "selected")
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetWidth(2)
    r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    T.Fill(r.bar, "accent")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", r, "LEFT", 8, 0)
    r.chev = T.Glyph(r, "chevron-down", 16, "textDim")
    r.chev:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.chev:Hide()
    r.fs = {}
    for ci, c in ipairs(list.cols) do
      r.fs[ci] = T.NewText(r, 13, "text", c.justify)
    end
    r.groupFs = T.NewText(r, 13, "text", "LEFT")
    r.groupFs:SetPoint("LEFT", r, "LEFT", 26, 0)
    r.count = T.NewText(r, 12, "textMuted", "LEFT")
    r.count:SetPoint("LEFT", r.groupFs, "RIGHT", 8, 0)
    if r.EnableMouseWheel then r:EnableMouseWheel(true) end
    r:SetScript("OnMouseWheel", Guard(function(_, d) list.Scroll(-d * 3) end))
    r:SetScript("OnClick", Guard(function(self)
      local d = self.data
      if not d then return end
      if d.header then
        if spec.onHeader then spec.onHeader(d) end
      else
        list.selected = d.payload
        list.Render()
        if spec.onClick then spec.onClick(d) end
      end
    end))
    r:SetScript("OnEnter", Guard(function(self)
      if self.data and not self.data.header and spec.onEnter then spec.onEnter(self, self.data) end
    end))
    r:SetScript("OnLeave", Guard(function() if GameTooltip then GameTooltip:Hide() end end))
    r:Hide()
    list.rows[i] = r
    return r
  end

  local function Fill(r, d, xs, ws)
    r.data = d
    local isHead = d.header and true or false
    r:SetHeight(isHead and GROUP_H or rowH)
    r.groupFs:SetShown(isHead)
    r.count:SetShown(isHead)
    r.chev:SetShown(isHead)
    r.icon:Hide()
    for ci, fs in ipairs(r.fs) do
      fs:SetShown(not isHead)
      if not isHead then
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", r, "LEFT", xs[ci], 0)
        fs:SetWidth(math.max(10, ws[ci] - 8))
        fs:SetText(d.cols and d.cols[ci] or "")
        T.Ink(fs, ci == 1 and "text" or "textDim")
      end
    end
    if isHead then
      r.groupFs:SetText(d.title or (d.cols and d.cols[1]) or "")
      r.count:SetText(d.n and tostring(d.n) or "")
      if r.chev.SetTexture and r.chev.tsGlyph then
        pcall(r.chev.SetTexture, r.chev, T.MEDIA .. (d.open == false and "chevron-right" or "chevron-down"))
      end
    else
      local ic = d.icon
      if ic and ic.atlas and r.icon.SetAtlas and UI.HasAtlas(ic.atlas) then
        r.icon:SetAtlas(ic.atlas)
        r.icon:Show()
      elseif ic and ic.file then
        r.icon:SetTexture(ic.file)
        r.icon:Show()
      end
    end
    local on = (not isHead) and d.payload ~= nil and d.payload == list.selected
    r.sel:SetShown(on)
    r.bar:SetShown(on)
    if on then for ci, fs in ipairs(r.fs) do if ci > 1 then T.Ink(fs, "textDim") end end end
    if spec.fill then spec.fill(r, d, on) end
    r:Show()
  end

  function list.Render()
    local xs, ws = Columns()
    local avail = Height()
    local y, shown = 0, 0
    local n = #list.data
    local i = list.offset + 1
    while i <= n do
      local d = list.data[i]
      local h = d.header and GROUP_H or rowH
      if y + h > avail + 0.5 and shown > 0 then break end
      shown = shown + 1
      local r = Row(shown)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", list.frame, "TOPLEFT", 0, -y)
      r:SetPoint("RIGHT", list.frame, "RIGHT", -8, 0)
      Fill(r, d, xs, ws)
      y = y + h
      i = i + 1
    end
    for k = shown + 1, #list.rows do list.rows[k].data = nil list.rows[k]:Hide() end
    list.shownCount = shown
    -- Laufleiste: nur wenn nicht alles passt
    if n > shown then
      local frac = shown / n
      local H = avail
      list.bar:ClearAllPoints()
      list.bar:SetPoint("TOPRIGHT", list.frame, "TOPRIGHT", -2, -math.floor(H * (list.offset / n)))
      list.bar:SetHeight(math.max(16, H * frac))
      list.bar:Show()
    else
      list.bar:Hide()
    end
  end

  function list.Scroll(delta)
    local max = math.max(0, #list.data - math.max(1, list.shownCount or 1))
    local o = list.offset + delta
    if o < 0 then o = 0 elseif o > max then o = max end
    if o ~= list.offset then list.offset = o list.Render() end
  end
  list.frame:SetScript("OnMouseWheel", Guard(function(_, d) list.Scroll(-d * 3) end))

  function list.Layout()
    local xs, ws = Columns()
    for i, fs in ipairs(list.headFs) do
      fs:ClearAllPoints()
      fs:SetPoint("LEFT", list.head, "LEFT", xs[i], 0)
      fs:SetWidth(math.max(10, ws[i] - 8))
    end
    list.Render()
  end

  function list:SetData(rows, keepOffset)
    self.data = rows or {}
    if not keepOffset then self.offset = 0 end
    local max = math.max(0, #self.data - 1)
    if self.offset > max then self.offset = max end
    self.Layout()
  end

  function list:Place(anchor, x, y)
    list.head:ClearAllPoints()
    list.head:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
    list.head:SetPoint("RIGHT", anchor, "RIGHT", 0, 0)
    list.frame:ClearAllPoints()
    list.frame:SetPoint("TOPLEFT", list.head, "BOTTOMLEFT", 0, 0)
    list.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, spec.bottom or 0)
  end

  list.Layout()
  return list
end
