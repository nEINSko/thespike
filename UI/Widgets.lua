-- The Spike / UI/Widgets.lua
-- Bausteine für den Stil "Modern": Knopf, Schalter, Regler, Segment, Chip, Suchfeld, Karte,
-- Menü, Bestätigungsdialog, Fortschrittslinie. Eigener Code. Farben nur über ns.Theme.
-- Alles ohne Animation und ohne Spielvorlagen lauffähig (Rückfälle, kein leeres Quadrat).
local _, ns = ...
ns = ns or {}
local UI = ns.UI
local T = ns.Theme
local Guard = UI.Guard

local W = {}
ns.W = W

local function Clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end

-- Mehrere OnEnter/OnLeave-Funktionen an einem Frame
function W.Hover(f, onEnter, onLeave)
  f.tsEnter = f.tsEnter or {}
  f.tsLeave = f.tsLeave or {}
  if onEnter then f.tsEnter[#f.tsEnter + 1] = onEnter end
  if onLeave then f.tsLeave[#f.tsLeave + 1] = onLeave end
  if not f.tsHooked then
    f.tsHooked = true
    f:SetScript("OnEnter", Guard(function(self) for _, fn in ipairs(self.tsEnter) do fn(self) end end))
    f:SetScript("OnLeave", Guard(function(self) for _, fn in ipairs(self.tsLeave) do fn(self) end end))
  end
end

-- Tooltip: Titel + Text (Hilfe steht im Tooltip, nicht unter dem Label). text darf eine Funktion sein.
function W.Tip(f, title, text)
  W.Hover(f, function(self)
    if not GameTooltip then return end
    pcall(function()
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:ClearLines()
      local t = type(title) == "function" and title() or title
      local x = type(text) == "function" and text() or text
      if t then GameTooltip:AddLine(t, 1, 1, 1) end
      if x and x ~= "" then GameTooltip:AddLine(x, 0.74, 0.77, 0.85, true) end
      GameTooltip:Show()
    end)
  end, function() if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end end)
end

-- Hover-Wash über der Fläche
function W.HoverWash(f, token)
  local h = f:CreateTexture(nil, "HIGHLIGHT")
  h:SetAllPoints(f)
  T.Fill(h, token or "hover")
  return h
end

-- ---------------------------------------------------------------- Knopf
-- kind: "default" (control) | "primary" (Akzent) | "ghost" (nur Hover)
function W.Button(parent, label, w, kind, onClick)
  kind = kind or "default"
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 96, 28)
  b.kind = kind
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints(b)
  if kind == "primary" then T.Fill(b.bg, "accent")
  elseif kind == "ghost" then T.Fill(b.bg, "hover", 0)
  else T.Fill(b.bg, "control") end
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints(b)
  T.Fill(b.hl, kind == "primary" and "accentHover" or "hover")
  b.text = T.NewText(b, 13, kind == "primary" and "onAccent" or "text", "CENTER")
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.text:SetWidth((w or 96) - 16)
  b.text:SetText(label or "")
  function b.SetLabel(s) b.text:SetText(s or "") end
  function b.SetEnabled(on)
    b.disabled = not on
    if b.EnableMouse then b:EnableMouse(on and true or false) end
    b:SetAlpha(on and 1 or 0.4)
  end
  b:SetScript("OnMouseDown", function(self)
    if not self.disabled then self.text:SetPoint("CENTER", self, "CENTER", 0, -1) end
  end)
  b:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", self, "CENTER", 0, 0) end)
  b:SetScript("OnClick", Guard(function(self, ...)
    if self.disabled then return end
    if onClick then onClick(self, ...) end
  end))
  return b
end

-- Knopf nur mit Glyph (Schließen, Zahnrad …)
function W.IconButton(parent, glyph, size, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size or 28, size or 28)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints(b)
  T.Fill(b.bg, "hover", 0)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints(b)
  T.Fill(b.hl, "hover")
  b.glyph = T.Glyph(b, glyph, 16, "textDim")
  b.glyph:SetPoint("CENTER", b, "CENTER", 0, 0)
  b:SetScript("OnClick", Guard(function(self, ...) if onClick then onClick(self, ...) end end))
  return b
end

-- ---------------------------------------------------------------- Schalter 36x18
function W.Switch(parent, onToggle)
  local s = CreateFrame("Button", nil, parent)
  s:SetSize(36, 18)
  s.on = false
  s.cap = T.Capsule(s, 18, "track")
  s.cap.frame:SetAllPoints(s)
  s.knob = T.Disc(s, 14, "text", "OVERLAY")
  local function Paint()
    s.cap.SetToken(s.on and "accent" or "track")
    s.knob:ClearAllPoints()
    s.knob:SetPoint("LEFT", s, "LEFT", s.on and 20 or 2, 0)
  end
  function s.SetOn(v) s.on = v and true or false Paint() end
  s:SetScript("OnClick", Guard(function(self)
    if self.disabled then return end
    self.SetOn(not self.on)
    if onToggle then onToggle(self.on) end
  end))
  W.HoverWash(s, "hover")
  Paint()
  return s
end

-- ---------------------------------------------------------------- Regler
-- Spur 4 px, Füllung Akzent, Daumen 12 px (Kreis), Wertfeld rechts, Mausrad, Rechtsklick = Standard
function W.Slider(parent, w, min, max, step, onChange, default, fmt)
  local s = CreateFrame("Frame", nil, parent)
  s:SetSize(w, 28)
  s.min, s.max, s.step, s.default = min, max, step or 1, default
  s.value = min
  if s.EnableMouse then s:EnableMouse(true) end
  if s.EnableMouseWheel then s:EnableMouseWheel(true) end
  local VAL_W = 44
  s.track = s:CreateTexture(nil, "ARTWORK")
  T.Fill(s.track, "track")
  s.track:SetPoint("LEFT", s, "LEFT", 6, 0)
  s.track:SetPoint("RIGHT", s, "RIGHT", -(VAL_W + 6), 0)
  s.track:SetHeight(4)
  s.fill = s:CreateTexture(nil, "ARTWORK", nil, 1)
  T.Fill(s.fill, "accent")
  s.fill:SetPoint("LEFT", s.track, "LEFT", 0, 0)
  s.fill:SetHeight(4)
  s.fill:SetWidth(1)
  s.thumb = T.Disc(s, 12, "text", "OVERLAY")
  s.valueText = T.NewText(s, 13, "text", "RIGHT")
  s.valueText:SetPoint("RIGHT", s, "RIGHT", 0, 0)
  s.valueText:SetWidth(VAL_W)
  local function Span() return math.max(1, w - VAL_W - 12) end
  local function Layout()
    local frac = (s.value - s.min) / math.max(1, s.max - s.min)
    s.fill:SetWidth(math.max(1, Span() * frac))
    s.thumb:ClearAllPoints()
    s.thumb:SetPoint("CENTER", s.track, "LEFT", Span() * frac, 0)
    s.valueText:SetText(fmt and fmt(s.value) or tostring(s.value))
  end
  function s.SetValue(v, silent)
    v = Clamp(math.floor((v - s.min) / s.step + 0.5) * s.step + s.min, s.min, s.max)
    local changed = v ~= s.value
    s.value = v
    Layout()
    if changed and not silent and onChange then onChange(v) end
  end
  local function FromCursor()
    local x = GetCursorPosition and GetCursorPosition() or 0
    local es = s.GetEffectiveScale and s:GetEffectiveScale() or 1
    local left = s.track.GetLeft and s.track:GetLeft() or 0
    if type(es) ~= "number" or es == 0 then es = 1 end
    if type(left) ~= "number" then left = 0 end
    local frac = Clamp((x / es - left) / Span(), 0, 1)
    s.SetValue(s.min + frac * (s.max - s.min))
  end
  s:SetScript("OnMouseDown", Guard(function(self, button)
    if self.disabled then return end
    if button == "RightButton" then
      if self.default then self.SetValue(self.default) end
      return
    end
    self.drag = true
    FromCursor()
    self:SetScript("OnUpdate", Guard(function(me)
      if me.drag and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then me.drag = false me:SetScript("OnUpdate", nil)
      elseif me.drag then FromCursor() end
    end))
  end))
  s:SetScript("OnMouseUp", function(self) self.drag = false self:SetScript("OnUpdate", nil) end)
  s:SetScript("OnMouseWheel", Guard(function(self, d) if not self.disabled then self.SetValue(self.value + d * self.step) end end))
  s.SetValue(min, true)
  return s
end

-- ---------------------------------------------------------------- Segment
-- items = { {key=, label=}, ... }; aktiv = Akzent 16 % + Akzenttext
function W.Segment(parent, items, itemW, onSelect)
  local seg = CreateFrame("Frame", nil, parent)
  seg:SetSize(#items * itemW + 4, 28)
  seg.bg = seg:CreateTexture(nil, "BACKGROUND")
  seg.bg:SetAllPoints(seg)
  T.Fill(seg.bg, "control")
  seg.buttons, seg.selected = {}, nil
  for i, it in ipairs(items) do
    local b = CreateFrame("Button", nil, seg)
    b:SetSize(itemW, 24)
    b:SetPoint("LEFT", seg, "LEFT", 2 + (i - 1) * itemW, 0)
    b.key = it.key
    b.sel = b:CreateTexture(nil, "ARTWORK")
    b.sel:SetAllPoints(b)
    T.Fill(b.sel, "accentWash")
    b.sel:Hide()
    W.HoverWash(b, "hover")
    b.text = T.NewText(b, 12, "textDim", "CENTER")
    b.text:SetAllPoints(b)
    b.text:SetText(it.label or "")
    b:SetScript("OnClick", Guard(function(self)
      if seg.disabled then return end
      seg.Select(self.key)
      if onSelect then onSelect(self.key) end
    end))
    seg.buttons[i] = b
  end
  function seg.SetLabel(key, label)
    for _, b in ipairs(seg.buttons) do if b.key == key then b.text:SetText(label) end end
  end
  function seg.Select(key)
    seg.selected = key
    for _, b in ipairs(seg.buttons) do
      local on = (b.key == key)
      b.sel:SetShown(on)
      T.Ink(b.text, on and "accent" or "textDim")
    end
  end
  return seg
end

-- ---------------------------------------------------------------- Chip (20 px Kapsel)
local CHIP_TOKEN = { neutral = "chip", accent = "accentWash", success = "successWash", warning = "warningWash" }
function W.Chip(parent, w, kind, onClick)
  local c = CreateFrame("Button", nil, parent)
  c:SetSize(w, 20)
  c.cap = T.Capsule(c, 20, CHIP_TOKEN[kind or "neutral"] or "chip")
  c.cap.frame:SetAllPoints(c)
  c.text = T.NewText(c, 12, "text", "CENTER")
  c.text:SetAllPoints(c)
  function c.SetKind(k, textToken)
    c.kind = k
    c.cap.SetToken(CHIP_TOKEN[k] or "chip")
    if textToken then T.Ink(c.text, textToken) end
  end
  c:SetScript("OnClick", Guard(function(self, ...) if onClick then onClick(self, ...) end end))
  c.kind = kind or "neutral"
  return c
end

-- ---------------------------------------------------------------- Suchfeld (30 px)
function W.Search(parent, w, onChange)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, 30)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints(f)
  T.Fill(f.bg, "bg")
  f.border = T.Border(f, "accentLine")
  f.border.SetShown(false)
  f.icon = T.Glyph(f, "search", 16, "textMuted")
  f.icon:SetPoint("LEFT", f, "LEFT", 8, 0)
  local ok, edit = pcall(CreateFrame, "EditBox", nil, f)
  if not ok or not edit then edit = CreateFrame("Frame", nil, f) end
  edit:SetPoint("TOPLEFT", f, "TOPLEFT", 30, -2)
  edit:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 2)
  if edit.SetAutoFocus then edit:SetAutoFocus(false) end
  if edit.SetMaxLetters then edit:SetMaxLetters(60) end
  if edit.SetFont then pcall(edit.SetFont, edit, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 13, "") end
  if edit.SetTextColor then T.Ink(edit, "text") end
  f.edit = edit
  f.hint = T.NewText(f, 13, "textMuted", "LEFT")
  f.hint:SetPoint("LEFT", edit, "LEFT", 0, 0)
  local function Hint() f.hint:SetShown((edit:GetText() or "") == "" and not f.focused) end
  edit:SetScript("OnEditFocusGained", function() f.focused = true f.border.SetShown(true) Hint() end)
  edit:SetScript("OnEditFocusLost", function() f.focused = false f.border.SetShown(false) Hint() end)
  edit:SetScript("OnEscapePressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end end))
  edit:SetScript("OnEnterPressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end end))
  edit:SetScript("OnTextChanged", Guard(function() Hint() if onChange then onChange(edit:GetText() or "") end end))
  function f.SetHint(s) f.hint:SetText(s or "") end
  function f.GetText() return edit:GetText() or "" end
  function f.SetText(s) edit:SetText(s or "") Hint() end
  Hint()
  return f
end

-- ---------------------------------------------------------------- Fortschrittslinie
function W.Progress(parent, w)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(w, 2)
  p.track = p:CreateTexture(nil, "BACKGROUND")
  p.track:SetAllPoints(p)
  T.Fill(p.track, "track")
  p.fill = p:CreateTexture(nil, "ARTWORK")
  T.Fill(p.fill, "accent")
  p.fill:SetPoint("LEFT", p, "LEFT", 0, 0)
  p.fill:SetHeight(2)
  function p.SetValue(frac)
    frac = Clamp(tonumber(frac) or 0, 0, 1)
    p.fill:SetWidth(math.max(0.01, w * frac))
    p.fill:SetShown(frac > 0)
  end
  p.SetValue(0)
  return p
end

-- ---------------------------------------------------------------- Karte
-- Karte aus Fläche "panel" + Haarlinie; Kopf 40 px mit Titel; Zeilen 40 px. Keine verschachtelten Karten.
function W.Card(parent, title)
  local c = CreateFrame("Frame", nil, parent)
  c.rows, c.h = {}, 40
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints(c)
  T.Fill(c.bg, "panel")
  c.border = T.Border(c, "border")
  c.title = T.NewText(c, 14, "text", "LEFT")
  c.title:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -12)
  c.title:SetText(title or "")
  function c.Row(label, tip, onDefault)
    local r = CreateFrame("Frame", nil, c)
    r:SetHeight(40)
    r:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -c.h)
    r:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, -c.h)
    c.h = c.h + 40
    c:SetHeight(c.h + 8)
    r.line = T.Line(r, false, "border")
    r.line:SetPoint("TOPLEFT", r, "TOPLEFT", 16, 0)
    r.line:SetPoint("TOPRIGHT", r, "TOPRIGHT", -16, 0)
    r.bar = r:CreateTexture(nil, "ARTWORK")
    T.Fill(r.bar, "accent")
    r.bar:SetWidth(2)
    r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -8)
    r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 8)
    r.bar:Hide()
    r.label = T.NewText(r, 13, "textDim", "LEFT")
    r.label:SetPoint("LEFT", r, "LEFT", 16, 0)
    r.label:SetText(label or "")
    function r.SetModified(v)
      r.modified = v and true or false
      r.bar:SetShown(r.modified)
      T.Ink(r.label, r.modified and "text" or "textDim")
    end
    if r.EnableMouse then r:EnableMouse(true) end
    if onDefault then
      r:SetScript("OnMouseUp", Guard(function(self, button) if button == "RightButton" then onDefault() end end))
    end
    if tip then W.Tip(r, label, tip) end
    c.rows[#c.rows + 1] = r
    return r
  end
  c:SetHeight(48)
  return c
end

-- ---------------------------------------------------------------- Popup-Menü (26-px-Zeilen)
function W.Menu(owner, items, current, onPick)
  W.CloseMenu()
  local catcher = CreateFrame("Button", nil, UIParent)
  catcher:SetAllPoints(UIParent)
  if catcher.SetFrameStrata then catcher:SetFrameStrata("FULLSCREEN_DIALOG") end
  catcher:SetScript("OnClick", function() W.CloseMenu() end)
  local m = CreateFrame("Frame", nil, catcher)
  if m.SetFrameStrata then m:SetFrameStrata("FULLSCREEN_DIALOG") end
  if m.SetFrameLevel then m:SetFrameLevel(10) end
  m:SetSize(180, #items * 26 + 8)
  m:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  m.bg = m:CreateTexture(nil, "BACKGROUND")
  m.bg:SetAllPoints(m)
  T.Fill(m.bg, "sidebar")
  m.border = T.Border(m, "border")
  m.rows = {}
  for i, it in ipairs(items) do
    local b = CreateFrame("Button", nil, m)
    b:SetSize(172, 26)
    b:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -4 - (i - 1) * 26)
    W.HoverWash(b, "hover")
    b.text = T.NewText(b, 13, "text", "LEFT")
    b.text:SetPoint("LEFT", b, "LEFT", 28, 0)
    b.text:SetText(it.label)
    if it.key == current then
      b.check = T.Glyph(b, "check", 12, "accent")
      b.check:SetPoint("LEFT", b, "LEFT", 8, 0)
    end
    b:SetScript("OnClick", Guard(function() W.CloseMenu() if onPick then onPick(it.key) end end))
    m.rows[i] = b
  end
  W.menu = catcher
  catcher.menu = m
  return m
end

function W.CloseMenu()
  if W.menu then
    W.menu:Hide()
    W.menu = nil
  end
end

-- ---------------------------------------------------------------- Bestätigungsdialog (Scrim + Box)
function W.Confirm(host, title, text, okLabel, cancelLabel, onOk)
  local d = host.tsConfirm
  if not d then
    d = CreateFrame("Button", nil, host)
    d:SetAllPoints(host)
    if d.SetFrameStrata then d:SetFrameStrata("FULLSCREEN_DIALOG") end
    d.scrim = d:CreateTexture(nil, "BACKGROUND")
    d.scrim:SetAllPoints(d)
    T.Fill(d.scrim, "scrim")
    d:SetScript("OnClick", function() end) -- Klicks dahinter abfangen
    d.box = CreateFrame("Frame", nil, d)
    d.box:SetSize(360, 156)
    d.box:SetPoint("CENTER", d, "CENTER", 0, 0)
    d.box.bg = d.box:CreateTexture(nil, "BACKGROUND")
    d.box.bg:SetAllPoints(d.box)
    T.Fill(d.box.bg, "header")
    d.box.border = T.Border(d.box, "border")
    d.title = T.NewText(d.box, 15, "text", "LEFT")
    d.title:SetPoint("TOPLEFT", d.box, "TOPLEFT", 16, -16)
    d.title:SetWidth(328)
    d.text = T.NewText(d.box, 13, "textDim", "LEFT")
    d.text:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -8)
    d.text:SetWidth(328)
    d.text:SetHeight(40)
    if d.text.SetWordWrap then d.text:SetWordWrap(true) end
    if d.text.SetJustifyV then d.text:SetJustifyV("TOP") end
    d.ok = W.Button(d.box, "", 120, "primary", function() d:Hide() if d.onOk then d.onOk() end end)
    d.ok:SetPoint("BOTTOMRIGHT", d.box, "BOTTOMRIGHT", -16, 16)
    d.cancel = W.Button(d.box, "", 100, "ghost", function() d:Hide() end)
    d.cancel:SetPoint("RIGHT", d.ok, "LEFT", -8, 0)
    host.tsConfirm = d
  end
  d.title:SetText(title or "")
  d.text:SetText(text or "")
  d.ok.SetLabel(okLabel or "OK")
  d.cancel.SetLabel(cancelLabel or "")
  d.onOk = onOk
  d:Show()
  T.FadeIn(d, 0.12)
  return d
end
