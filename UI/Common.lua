-- The Spike / UI/Common.lua
-- Gemeinsame UI-Helfer und Zeilen-Builder (reine Daten, kein Frame) für beide Fensterstile.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local UI = {}
ns.UI = UI

function UI.Guard(fn)
  return function(...)
    local ok, err, where = ns.Try(fn, ...)
    if not ok then
      ns.ErrorNotice(string.format(L.UI_ERROR, tostring(err)), where)
    end
  end
end

function UI.SetColor(tex, r, g, b, a)
  if tex.SetColorTexture then tex:SetColorTexture(r, g, b, a)
  elseif tex.SetTexture then tex:SetTexture(r, g, b, a) end
end

function UI.NewFont(parent, template, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  if fs.SetJustifyH then fs:SetJustifyH(justify or "LEFT") end
  if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, false) end
  return fs
end

-- Klassenfarbe zentral über ns.ClassColor (Schamane aufgehellt); sonst Original-colorStr des Spiels.
function UI.ClassColored(token, text)
  local col = RAID_CLASS_COLORS and token and RAID_CLASS_COLORS[token]
  if col and col.colorStr and token ~= "SHAMAN" then return "|c" .. col.colorStr .. text .. "|r" end
  local r, g, b = ns.ClassColor(token)
  if r then
    return string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), text)
  end
  return text
end

function UI.ClassName(token)
  if not token then return "?" end
  local tbl = LOCALIZED_CLASS_NAMES_MALE or LOCALIZED_CLASS_NAMES_FEMALE
  if tbl and tbl[token] then return tbl[token] end
  return token:sub(1, 1) .. token:sub(2):lower()
end

function UI.FormatTime(t) return ns.RelTime(t) end

-- Klassen-Icon nur, wenn der Atlas "classicon-<klasse>" existiert, sonst nil (dann Klassenfarbe im Text).
local atlasCache = {}
function UI.ClassIcon(token)
  if type(token) ~= "string" or not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
  local atlas = "classicon-" .. token:lower()
  if atlasCache[atlas] == nil then
    local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
    atlasCache[atlas] = (ok and info) and atlas or false
  end
  return atlasCache[atlas] or nil
end

-- Berufsname -> Icon-fileID (aus GetProfessionInfo beim Scan gespeichert), nur wo vorhanden.
function UI.ProfIcons()
  local map = {}
  for _, e in ipairs(ns.GetAllChars()) do
    for _, p in ipairs(e.c.professions or {}) do
      if p.name and p.icon and not map[p.name] then map[p.name] = p.icon end
    end
  end
  return map
end

function UI.ShowRecipeTooltip(owner, g)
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

-- ---------------------------------------------------------------- Zeilen-Builder
-- Zeile: { cols = {...}, payload =, header =, icon = {atlas=} | {file=} }
-- Herkunft einer Zeile: "eigen" oder "von <Name>" (grau), Alter in UI/Tooltip.
function UI.SourceText(e)
  if e.source == "guild" then
    return "|cff999999" .. string.format(L.SRC_GUILD, tostring(e.from or "?")) .. "|r"
  end
  return L.SRC_OWN
end

-- Online-Zustand: true / false / nil (siehe UI.IsOnlineEntry in Panels.lua)

function UI.CharName(e, name)
  local txt = UI.ClassColored(e.c.class, name)
  if e.source == "guild" then
    local on = ns.Sync and ns.Sync.IsOnline(name)
    txt = (on and "|cff33ff33\226\128\162|r " or "|cff808080\226\128\162|r ") .. txt
  end
  return txt
end

local MAX_PROF_CELL = 3
-- Berufszelle: "Icon 300" je Beruf (ohne Icon: Name), ab dem 4. "+N"
function UI.ProfCell(c)
  local parts, list = {}, c.professions or {}
  if #list == 0 then return "|cff808080" .. L.NO_PROF .. "|r" end
  local icons = UI.ProfIcons()
  for i, p in ipairs(list) do
    if i > MAX_PROF_CELL then parts[#parts + 1] = "|cff999999" .. string.format(L.PROFS_MORE, #list - MAX_PROF_CELL) .. "|r" break end
    local ic = icons[p.name]
    parts[#parts + 1] = (ic and ("|T" .. tostring(ic) .. ":14|t") or tostring(p.name)) .. " " .. tostring(p.skill or 0)
  end
  return table.concat(parts, "  ")
end

-- filter: "all" | "online" | "own" | "guild"
function UI.CharRows(filter)
  local rows = {}
  for _, e in ipairs(ns.GetAllChars()) do
    local keep = true
    if filter == "own" then keep = e.source ~= "guild"
    elseif filter == "guild" then keep = e.source == "guild"
    elseif filter == "online" then keep = UI.IsOnlineEntry(e) == true end
    if keep then
      local c = e.c
      local name = ns.SplitKey(e.key)
      local atlas = UI.ClassIcon(c.class)
      rows[#rows + 1] = { payload = e.source == "guild" and (e.key .. "\1guild") or e.key, entry = e, icon = atlas and { atlas = atlas } or nil, cols = {
        UI.CharName(e, name), tostring(c.level or "?"), UI.ProfCell(c),
        e.source == "guild" and ns.Sync.FormatAge(e.stamp) or UI.FormatTime(c.updated),
        e.source == "guild" and L.SRC_GUILD or L.SRC_OWN,
      } }
    end
  end
  return rows
end

-- Zeilen-Tooltip: Name, Klasse, Realm, Gilde, alle Berufe, Stand und Herkunft
function UI.ShowCharTooltip(owner, d)
  local e = d and d.entry
  if not (e and GameTooltip) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:ClearLines()
  local name, realm = ns.SplitKey(e.key)
  GameTooltip:AddLine(UI.ClassColored(e.c.class, name), 1, 1, 1)
  GameTooltip:AddLine(UI.ClassName(e.c.class), 0.7, 0.7, 0.7)
  GameTooltip:AddLine(string.format(L.TIP_REALM_GUILD, tostring(realm), e.c.guild or L.NO_GUILD), 0.7, 0.7, 0.7)
  for _, p in ipairs(e.c.professions or {}) do
    GameTooltip:AddLine(tostring(p.name) .. " " .. tostring(p.skill or 0), 1, 1, 1)
  end
  if e.source == "guild" then
    GameTooltip:AddLine(string.format(L.TIP_SYNC_FROM, tostring(e.from or "?"), ns.Sync.FormatAge(e.got or e.stamp)), 0.7, 0.7, 0.7)
    if ns.Sync.IsOnline(name) then GameTooltip:AddLine(string.format(L.TIP_ONLINE, name), 0.2, 1, 0.2) end
  else
    GameTooltip:AddLine(string.format(L.TIP_UPDATED, UI.FormatTime(e.c.updated)), 0.7, 0.7, 0.7)
  end
  GameTooltip:Show()
end

-- Statuszeile (Text) für beide Fenster
function UI.SyncStatusText()
  if ns.Sync then return ns.Sync.StatusLine() end
  return ""
end

function UI.ProfRows(filter)
  local rows, icons = {}, UI.ProfIcons()
  for _, prof in ipairs(ns.BuildProfessionIndex()) do
    if not filter or filter == "all" or prof.name == filter then
    rows[#rows + 1] = { header = true, icon = icons[prof.name] and { file = icons[prof.name] } or nil,
      cols = { "|cffffd100" .. prof.name .. "|r  (" .. #prof.list .. ")", "", "", "" } }
    for _, item in ipairs(prof.list) do
      local name, realm = ns.SplitKey(item.entry.key)
      rows[#rows + 1] = { cols = {
        "   " .. UI.CharName(item.entry, name), realm,
        item.skill .. " / " .. item.max, tostring(ns.CountRecipes(item.entry.c, prof.name)),
      } }
    end
    end
  end
  return rows
end

function UI.RecipeRows(hits)
  local rows, icons = {}, UI.ProfIcons()
  for _, g in ipairs(hits) do
    local names = {}
    for _, ch in ipairs(g.chars) do names[#names + 1] = UI.CharName(ch.entry, (ns.SplitKey(ch.entry.key))) end
    rows[#rows + 1] = { payload = g, recipe = g, icon = icons[g.prof] and { file = icons[g.prof] } or nil,
      cols = { g.name, g.prof, table.concat(names, ", ") } }
  end
  return rows
end

-- Lücken-Zeilen: "kann: n Chars" (0 rot, 1 gelb) plus Namen der Könner
function UI.GapRows(list)
  local rows, icons = {}, UI.ProfIcons()
  for _, g in ipairs(list) do
    local n = #g.chars
    local names = {}
    for _, ch in ipairs(g.chars) do names[#names + 1] = UI.CharName(ch.entry, (ns.SplitKey(ch.entry.key))) end
    local col = n == 0 and "|cffff4444" or "|cffffd100"
    local txt = col .. (n == 0 and L.GAPS_CAN_0 or n == 1 and L.GAPS_CAN_1 or string.format(L.GAPS_CAN, n)) .. "|r" .. (#names > 0 and ("  " .. table.concat(names, ", ")) or "")
    rows[#rows + 1] = { payload = g, recipe = g, icon = icons[g.prof] and { file = icons[g.prof] } or nil,
      cols = { g.name, g.prof, txt } }
  end
  return rows
end

UI.MAX_CRAFTERS = 4

-- Detailtext: Könner mit Online-Status, Skill, Alter. Rückgabe: Titel, Text, Könnerliste (für die Knöpfe)
function UI.RecipeDetail(g)
  if not g then return L.DETAIL_HINT, "", {} end
  local crafters = ns.CrafterList(g)
  local lines = { #crafters == 0 and L.DETAIL_NOBODY or L.DETAIL_CRAFTERS }
  for i, ch in ipairs(crafters) do
    if i > UI.MAX_CRAFTERS then lines[#lines + 1] = string.format(L.DETAIL_MORE, #crafters - UI.MAX_CRAFTERS) break end
    local _, realm = ns.SplitKey(ch.key)
    local status = ch.online == true and ("|cff33ff33" .. L.DETAIL_ONLINE .. "|r")
      or (ch.online == false and ("|cff999999" .. L.DETAIL_OFFLINE .. "|r") or "")
    local age = ch.source == "guild" and (", " .. ns.Sync.FormatAge(ch.stamp) .. ", " .. string.format(L.SRC_GUILD, tostring(ch.entry.from or "?"))) or ""
    lines[#lines + 1] = "  " .. UI.CharName(ch.entry, ch.name) .. "  " .. status .. "  |cff999999" .. realm .. ", " .. g.prof
      .. " " .. ch.skill .. "/" .. ch.max .. age .. "|r"
  end
  return g.name .. "  |cff999999(" .. g.prof .. ")|r", table.concat(lines, "\n"), crafters
end

-- ---------------------------------------------------------------- Kopierfeld (Fallback fürs Flüstern, Brieftext)
-- 0.12.1: eigenständig gebaut. Das X, der Knopf "Schließen" und ESC sind ausdrücklich verdrahtet (kein
-- Verlass auf das eingebaute X der Spielvorlage). Ein Frame "TheSpikeCopyFrame"; je Stil eine Gruppe
-- (modern: Theme + Widgets, klassisch: Spielvorlage nur als Hintergrund), gezeigt wird die des aktiven Stils.
local copyBox
local COPY_W, COPY_BASE = 480, 100

local function CopyKind()
  local ok, s = pcall(function() return ns.ActiveStyle and ns.ActiveStyle() end)
  if ok and s == "modern" and ns.W and ns.Theme and ns.W.Button and ns.W.IconButton then return "modern" end
  return "classic"
end

local function CopyClose()
  if copyBox then copyBox:Hide() end
end

-- Knopf im klassischen Look: Spielvorlage, sonst schlichte Fläche mit Text. Immer mit eigener Klick-Funktion.
local function ClassicButton(parent, label, w, h, onClick)
  local b, tplUsed
  for _, tpl in ipairs({ "UIPanelButtonTemplate", false }) do
    local ok, x = pcall(CreateFrame, "Button", nil, parent, tpl or nil)
    if ok and x then b = x tplUsed = tpl break end
  end
  b:SetSize(w, h)
  if tplUsed and b.SetText then
    b:SetText(label)
  else
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    UI.SetColor(bg, 0.25, 0.2, 0.05, 0.95)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    fs:SetText(label)
    b.fs = fs
  end
  b:SetScript("OnClick", UI.Guard(function() onClick() end))
  return b
end

local function BuildCopyGroup(fr, kind)
  local g = CreateFrame("Frame", nil, fr)
  g:SetAllPoints(fr)
  if kind == "modern" then
    local T, W = ns.Theme, ns.W
    g.bg = g:CreateTexture(nil, "BACKGROUND")
    g.bg:SetAllPoints(g)
    T.Fill(g.bg, "panel")
    g.head = g:CreateTexture(nil, "BORDER")
    T.Fill(g.head, "header")
    g.border = T.Border(g, "border")
    g.rule = T.Line(g, false, "border")
    g.boxBg = g:CreateTexture(nil, "ARTWORK")
    T.Fill(g.boxBg, "control")
    g.boxBorder = { T.Line(g, false, "border"), T.Line(g, false, "border"), T.Line(g, true, "border"), T.Line(g, true, "border") }
    g.title = T.NewText(g, 15, "text", "LEFT")
    g.hint = T.NewText(g, 12, "textDim", "LEFT")
    if g.hint.SetWordWrap then g.hint:SetWordWrap(true) end
    if g.hint.SetJustifyV then g.hint:SetJustifyV("TOP") end
    g.xBtn = W.IconButton(g, "close", 28, CopyClose)
    g.selBtn = W.Button(g, L.COPY_SELECT_ALL, 130, "default", function() if copyBox then copyBox.SelectAll() end end)
    g.closeBtn = W.Button(g, L.CLOSE, 100, "primary", CopyClose)
  else
    -- Spielvorlage nur als Hintergrund; deren eigenes X wird nicht benutzt
    local deco
    for _, tpl in ipairs({ "BasicFrameTemplateWithInset", "DialogBoxFrame" }) do
      local ok, x = pcall(CreateFrame, "Frame", nil, g, tpl)
      if ok and x then deco = x break end
    end
    if deco then
      deco:SetAllPoints(g)
      if deco.CloseButton and deco.CloseButton.Hide then deco.CloseButton:Hide() end
      g.deco = deco
    else
      g.bg = g:CreateTexture(nil, "BACKGROUND")
      g.bg:SetAllPoints(g)
      UI.SetColor(g.bg, 0.05, 0.05, 0.08, 0.96)
    end
    g.boxBg = g:CreateTexture(nil, "ARTWORK")
    UI.SetColor(g.boxBg, 0, 0, 0, 0.55)
    g.title = g:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    g.title:SetJustifyH("LEFT")
    g.hint = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    g.hint:SetJustifyH("LEFT")
    if g.hint.SetWordWrap then g.hint:SetWordWrap(true) end
    if g.hint.SetJustifyV then g.hint:SetJustifyV("TOP") end
    g.xBtn = ClassicButton(g, "X", 22, 22, CopyClose)
    g.selBtn = ClassicButton(g, L.COPY_SELECT_ALL, 130, 28, function() if copyBox then copyBox.SelectAll() end end)
    g.closeBtn = ClassicButton(g, L.CLOSE, 100, 28, CopyClose)
  end
  g.title:SetText(L.COPY_TITLE)
  return g
end

-- Geometrie je Stil (Pixel von links oben). fr.rects hält sie für die Überlappungsprüfung.
local function LayoutCopy(fr, kind, text, hint)
  local g = fr.parts[kind]
  local modern = kind == "modern"
  local hdr, pad, m, xs, ty = 40, 16, 6, 28, 11
  if not modern then hdr, pad, m, xs, ty = 30, 14, 4, 22, 7 end
  local inW = COPY_W - 2 * pad
  local hintH = 0
  if hint and hint ~= "" then hintH = math.min(3, math.ceil(#hint / 80)) * 15 end
  local lines = 0
  for ln in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do lines = lines + math.max(1, math.ceil(#ln / 62)) end
  local textH = lines * 14 + 12
  local ea = math.max(120, math.min(320, textH))
  local y = hdr + 10
  local R = {}
  R.title = { x = pad, y = ty, w = COPY_W - pad - xs - m - 8, h = 18 }
  R.x = { x = COPY_W - m - xs, y = m, w = xs, h = xs }
  if hintH > 0 then R.hint = { x = pad, y = y, w = inW, h = hintH } y = y + hintH + 8 end
  R.box = { x = pad, y = y, w = inW, h = ea }
  y = y + ea + 10
  R.sel = { x = pad, y = y, w = 130, h = 28 }
  R.close = { x = COPY_W - pad - 100, y = y, w = 100, h = 28 }
  local H = y + 28 + 14
  R.frame = { x = 0, y = 0, w = COPY_W, h = H }
  fr.rects, fr.kind = R, kind
  fr:SetSize(COPY_W, H)

  local function put(obj, r)
    obj:ClearAllPoints()
    obj:SetPoint("TOPLEFT", fr, "TOPLEFT", r.x, -r.y)
    obj:SetSize(r.w, r.h)
  end
  put(g.title, R.title) put(g.xBtn, R.x) put(g.selBtn, R.sel) put(g.closeBtn, R.close)
  if R.hint then put(g.hint, R.hint) g.hint:Show() else g.hint:Hide() end
  put(fr.boxFrame, R.box)
  put(g.boxBg, R.box)
  if modern then
    g.head:ClearAllPoints()
    g.head:SetPoint("TOPLEFT", g, "TOPLEFT", 0, 0)
    g.head:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, 0)
    g.head:SetHeight(hdr)
    g.rule:ClearAllPoints()
    g.rule:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -hdr)
    g.rule:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -hdr)
    local b, bg = g.boxBorder, g.boxBg
    b[1]:ClearAllPoints() b[1]:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0) b[1]:SetPoint("TOPRIGHT", bg, "TOPRIGHT", 0, 0)
    b[2]:ClearAllPoints() b[2]:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0) b[2]:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)
    b[3]:ClearAllPoints() b[3]:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0) b[3]:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)
    b[4]:ClearAllPoints() b[4]:SetPoint("TOPRIGHT", bg, "TOPRIGHT", 0, 0) b[4]:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)
  end

  -- Textfeld: ScrollFrame im Kasten, EditBox mehrzeilig darin
  local sc, e = fr.scroll, fr.edit
  sc:ClearAllPoints()
  sc:SetPoint("TOPLEFT", fr, "TOPLEFT", R.box.x + 6, -(R.box.y + 6))
  sc:SetSize(inW - 12, ea - 12)
  e:SetWidth(inW - 12)
  e:SetHeight(math.max(ea - 12, textH))
  fr.viewH, fr.contentH = ea - 12, math.max(ea - 12, textH)
  if sc.SetVerticalScroll then sc:SetVerticalScroll(0) end
  if e.SetCursorPosition then e:SetCursorPosition(0) end
  return R
end

local function BuildCopyFrame()
  local fr = CreateFrame("Frame", "TheSpikeCopyFrame", UIParent)
  fr:SetSize(COPY_W, 200)
  fr:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
  if fr.SetFrameStrata then fr:SetFrameStrata("DIALOG") end
  if fr.SetFrameLevel then fr:SetFrameLevel(COPY_BASE) end
  if fr.SetClampedToScreen then fr:SetClampedToScreen(true) end
  if fr.EnableMouse then fr:EnableMouse(true) end
  fr.parts = {}

  -- Klickfläche hinter dem Textfeld: Klick setzt Fokus und markiert alles
  fr.boxFrame = CreateFrame("Frame", nil, fr)
  if fr.boxFrame.SetFrameLevel then fr.boxFrame:SetFrameLevel(COPY_BASE + 4) end
  if fr.boxFrame.EnableMouse then fr.boxFrame:EnableMouse(true) end
  fr.boxFrame:SetScript("OnMouseDown", UI.Guard(function() if copyBox then copyBox.SelectAll() end end))

  local sc = CreateFrame("ScrollFrame", nil, fr)
  if sc.SetFrameLevel then sc:SetFrameLevel(COPY_BASE + 5) end
  if sc.EnableMouseWheel then sc:EnableMouseWheel(true) end
  sc:SetScript("OnMouseWheel", UI.Guard(function(self, delta)
    local cur = tonumber(self:GetVerticalScroll()) or 0
    local range = math.max(0, (fr.contentH or 0) - (fr.viewH or 0))
    local v = math.max(0, math.min(range, cur - (delta or 0) * 28))
    if self.SetVerticalScroll then self:SetVerticalScroll(v) end
  end))
  fr.scroll = sc

  local e = CreateFrame("EditBox", nil, sc)
  if e.SetMultiLine then e:SetMultiLine(true) end
  if e.SetAutoFocus then e:SetAutoFocus(false) end
  if e.SetFontObject and rawget(_G, "ChatFontNormal") then e:SetFontObject(ChatFontNormal) end
  if e.SetMaxLetters then e:SetMaxLetters(0) end
  if e.SetTextInsets then e:SetTextInsets(2, 2, 2, 2) end
  sc:SetScrollChild(e)
  e:SetScript("OnEscapePressed", UI.Guard(CopyClose))
  e:SetScript("OnEditFocusGained", UI.Guard(function(self) if self.HighlightText then self:HighlightText() end end))
  e:SetScript("OnCursorChanged", function(_, _, cy, _, ch)
    pcall(function()
      cy, ch = -(tonumber(cy) or 0), tonumber(ch) or 14
      local top = tonumber(sc:GetVerticalScroll()) or 0
      local view = fr.viewH or 100
      if cy < top then sc:SetVerticalScroll(cy)
      elseif cy + ch > top + view then sc:SetVerticalScroll(cy + ch - view) end
    end)
  end)
  fr.edit = e

  function fr.SelectAll()
    if e.SetFocus then e:SetFocus() end
    if e.HighlightText then e:HighlightText() end
  end
  fr:SetScript("OnHide", function() if e.ClearFocus then pcall(e.ClearFocus, e) end end)
  fr:Hide()
  return fr
end

-- Gruppe des aktiven Stils bauen/zeigen, die andere verstecken (beim Stilwechsel kein zweites Fenster)
local function ShowCopyGroup(fr, kind)
  if not fr.parts[kind] then
    local ok, g = pcall(BuildCopyGroup, fr, kind)
    if not ok then
      if kind == "modern" then return ShowCopyGroup(fr, "classic") end
      error(g, 0)
    end
    fr.parts[kind] = g
    -- X und Knöpfe über dem Textfeld, mit Maus
    if g.xBtn.SetFrameLevel then g.xBtn:SetFrameLevel(COPY_BASE + 20) end
    if g.xBtn.EnableMouse then g.xBtn:EnableMouse(true) end
    for _, b in ipairs({ g.selBtn, g.closeBtn }) do
      if b.SetFrameLevel then b:SetFrameLevel(COPY_BASE + 10) end
      if b.EnableMouse then b:EnableMouse(true) end
    end
  end
  for k, g in pairs(fr.parts) do g:SetShown(k == kind) end
  return kind
end

function ns.ShowCopyBox(text, hint)
  if not copyBox then
    local ok, f = pcall(BuildCopyFrame)
    if not ok then ns.ErrorNotice("Kopierfeld: " .. tostring(f)) return false end
    copyBox = f
    if type(UISpecialFrames) == "table" then
      local found = false
      for _, n in ipairs(UISpecialFrames) do if n == "TheSpikeCopyFrame" then found = true end end
      if not found then table.insert(UISpecialFrames, "TheSpikeCopyFrame") end
    end
  end
  local ok, err = pcall(function()
    local kind = ShowCopyGroup(copyBox, CopyKind())
    text = text or ""
    copyBox.edit:SetText(text)
    LayoutCopy(copyBox, kind, text, hint)
    copyBox.parts[kind].hint:SetText(hint or "")
    copyBox.hint = copyBox.parts[kind].hint
    copyBox.title = copyBox.parts[kind].title
  end)
  if not ok then ns.ErrorNotice("Kopierfeld: " .. tostring(err)) return false end
  copyBox:Show()
  if copyBox.edit.SetFocus then copyBox.edit:SetFocus() end
  if copyBox.edit.HighlightText then copyBox.edit:HighlightText() end
  return true
end
function ns.PeekCopyBox() return copyBox end

-- ---------------------------------------------------------------- Rezepte-Tab: Anfrage-Knöpfe + Lücken-Schalter (beide Stile)
-- place(cb, noteFS) setzt Schalter und Hinweistext im Panel. tab.Refresh muss existieren (wird beim Klick gerufen).
function UI.AttachRecipeExtras(tab, panel, detail, place)
  tab.gaps = false
  tab.askButtons = {}
  for i = 1, UI.MAX_CRAFTERS do
    local b
    for _, tpl in ipairs({ "UIPanelButtonTemplate", false }) do
      local ok, x = pcall(CreateFrame, "Button", nil, detail, tpl or nil)
      if ok and x then b = x break end
    end
    b:SetSize(150, 18)
    b:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -8, -8 - (i - 1) * 21)
    b:SetScript("OnClick", UI.Guard(function(self)
      if self.crafter and tab.current then ns.RequestCrafter(self.crafter, tab.current) end
    end))
    b:SetScript("OnEnter", function(self)
      if GameTooltip and self.crafter then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.offlineName and string.format(L.ASK_POST_TIP, self.offlineName) or L.ASK_TIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
      end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    tab.askButtons[i] = b

    -- v0.5.4: kleiner Zweitknopf "Text kopieren" (nur bei offline)
    local cbtn
    for _, tpl in ipairs({ "UIPanelButtonTemplate", false }) do
      local ok, x = pcall(CreateFrame, "Button", nil, detail, tpl or nil)
      if ok and x then cbtn = x break end
    end
    cbtn:SetSize(84, 18)
    cbtn:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -162, -8 - (i - 1) * 21)
    cbtn:SetText(L.COPY_TEXT_BTN)
    cbtn:SetScript("OnClick", UI.Guard(function(self)
      if not (self.crafter and tab.current) then return end
      if self.crafter.online == false then ns.ShowMailText(self.crafter, tab.current)
      else ns.ShowWhisperText(self.crafter, tab.current) end
    end))
    cbtn:SetScript("OnEnter", function(self)
      if GameTooltip then
        pcall(function()
          GameTooltip:SetOwner(self, "ANCHOR_LEFT")
          GameTooltip:SetText((self.crafter and self.crafter.online == false) and L.COPY_TEXT_TIP or L.COPY_WHISPER_TIP, 1, 1, 1, 1, true)
          GameTooltip:Show()
        end)
      end
    end)
    cbtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    cbtn:Hide()
    tab.copyButtons = tab.copyButtons or {}
    tab.copyButtons[i] = cbtn
  end

  -- v0.5.4: "Brief ausfüllen" (nur sichtbar, wenn ein Brief vorgemerkt ist; klickbar nur bei offenem Briefkasten)
  local fb
  for _, tpl in ipairs({ "UIPanelButtonTemplate", false }) do
    local ok, x = pcall(CreateFrame, "Button", nil, detail, tpl or nil)
    if ok and x then fb = x break end
  end
  fb:SetSize(120, 20)
  fb:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -8, 6)
  fb:SetText(L.MAIL_FILL_BTN)
  fb:SetScript("OnClick", UI.Guard(function() ns.FillPendingMail() end))
  fb:SetScript("OnEnter", function(self)
    local p = ns.PendingMail and ns.PendingMail()
    if GameTooltip and p then
      pcall(function()
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(string.format(L.MAIL_FILL_TIP, p.to), 1, 1, 1, 1, true)
        GameTooltip:Show()
      end)
    end
  end)
  fb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  fb:Hide()
  tab.mailFill = fb
  UI.mailTabs = UI.mailTabs or {}
  UI.mailTabs[#UI.mailTabs + 1] = tab
  UI.RefreshMailButtons()
  tab.note = UI.NewFont(panel, "GameFontDisableSmall")
  tab.note:SetText(L.GAPS_NOTE)
  tab.note:Hide()

  local cb
  for _, tpl in ipairs({ "UICheckButtonTemplate", false }) do
    local ok, x = pcall(CreateFrame, "CheckButton", nil, panel, tpl or nil)
    if ok and x then cb = x break end
  end
  cb:SetSize(22, 22)
  local cbText = UI.NewFont(panel, "GameFontNormalSmall")
  cbText:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  cbText:SetText(L.GAPS_CHECK)
  place(cb, tab.note)
  tab.gapCheck = cb
  cb:SetScript("OnEnter", function(self)
    if GameTooltip then
      pcall(function()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.GAPS_TIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
      end)
    end
  end)
  cb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  cb:SetScript("OnClick", UI.Guard(function(self)
    tab.gaps = self:GetChecked() and true or false
    tab.Refresh()
  end))
end

-- Knöpfe für den aktuellen Treffer belegen
function UI.RefreshMailButtons()
  for _, t in ipairs(UI.mailTabs or {}) do
    if t.mailFill then
      local p = ns.PendingMail and ns.PendingMail()
      t.mailFill:SetShown(p ~= nil)
      if t.mailFill.SetEnabled then t.mailFill:SetEnabled(p ~= nil and ns.MailIsOpen()) end
    end
  end
end

function UI.SetAskButtons(tab, g, crafters)
  tab.current = g
  for i, b in ipairs(tab.askButtons or {}) do
    local c = crafters and crafters[i]
    b.crafter = c
    local cbtn = tab.copyButtons and tab.copyButtons[i]
    if cbtn then cbtn.crafter = c end
    if c then
      local label
      local post = c.online == false and not c.isSelf
      if c.isSelf then label = L.ASK_SELF .. ": " .. c.name
      elseif post then label = L.ASK_POST
      else label = L.ASK .. ": " .. c.name end
      b:SetText(label)
      b.offlineName = post and c.name or nil
      if b.SetEnabled then b:SetEnabled(not c.isSelf) end
      b:Show()
      if cbtn then if post or not c.isSelf then cbtn:Show() else cbtn:Hide() end end
    else
      b:Hide()
      if cbtn then cbtn:Hide() end
    end
  end
  UI.RefreshMailButtons()
end

-- Beruf-Filter (tab.profFilter): "all"/nil = alles, sonst nur Gruppen dieses Berufs (deutsch/englisch gleich)
function UI.FilterByProf(list, key)
  if key == nil or key == "all" then return list end
  local want, out = ns.ProfKey(key), {}
  for _, g in ipairs(list) do if ns.ProfKey(g.prof) == want then out[#out + 1] = g end end
  return out
end

-- Treffer + Zähler + Leertext (Beruf-Filter UND Suchtext; Modus normal / nur Lücken)
function UI.RecipeHits(tab, text)
  tab.index = ns.BuildRecipeIndex()
  local byProf = tab.profFilter ~= nil and tab.profFilter ~= "all"
  local hits
  if tab.gaps then
    hits = ns.SearchRecipes(UI.FilterByProf(ns.BuildGapList(1, tab.index), tab.profFilter), text)
    return hits, string.format(L.GAPS_COUNT, #hits), L.GAPS_NONE
  end
  hits = ns.SearchRecipes(UI.FilterByProf(tab.index, tab.profFilter), text)
  local empty = (#tab.index == 0 and L.NO_RECIPES) or (byProf and L.NO_HITS_PROF) or L.NO_HITS
  return hits, string.format(L.HITS, #hits), empty
end

-- Zeilen + Zähler + Leertext des Rezepte-Tabs (Spiel-/Einfach-Stil)
function UI.RecipeTabData(tab, text)
  local hits, count, empty = UI.RecipeHits(tab, text)
  return (tab.gaps and UI.GapRows or UI.RecipeRows)(hits), count, empty
end

-- ---------------------------------------------------------------- Tab Patchnotes (beide Stile)
-- Scrollbarer Text aus ns.Patchnotes.Text(); ohne Daten steht "Keine Patchnotes" da.
function UI.BuildPatchnotes(panel)
  local tab = {}
  local scroll
  for _, tpl in ipairs({ "UIPanelScrollFrameTemplate", false }) do
    local ok, f = pcall(CreateFrame, "ScrollFrame", nil, panel, tpl or nil)
    if ok and f then scroll = f break end
  end
  scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -4)
  scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -28, 4)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(500, 100)
  scroll:SetScrollChild(child)
  tab.empty = UI.NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
  tab.empty:SetText(L.NO_PATCHNOTES)
  tab.scroll, tab.child = scroll, child
  tab.rows, tab.entries = {}, {}

  -- Knöpfe oben: Alle aufklappen / Alle zuklappen
  local function MakeButton(label, onClick)
    local b
    for _, tpl in ipairs({ "UIPanelButtonTemplate", false }) do
      local ok, x = pcall(CreateFrame, "Button", nil, panel, tpl or nil)
      if ok and x then b = x break end
    end
    b:SetSize(120, 20)
    b:SetText(label)
    b:SetScript("OnClick", UI.Guard(onClick))
    return b
  end
  tab.expandAll = MakeButton(L.PN_EXPAND_ALL, function() ns.Patchnotes.SetAll(tab.entries, true) tab.Render(true) end)
  tab.collapseAll = MakeButton(L.PN_COLLAPSE_ALL, function() ns.Patchnotes.SetAll(tab.entries, false) tab.Render(true) end)
  tab.expandAll:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -4)
  tab.collapseAll:SetPoint("TOPLEFT", panel, "TOPLEFT", 130, -4)
  scroll:ClearAllPoints()
  scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -30)
  scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -28, 30)
  -- Kleiner Debug-Log-Knopf unten (Protokoll steht zusätzlich in den Einstellungen)
  tab.logButton = UI.MakeButton(panel, L.LOG_BUTTON, 90, 20, function() if ns.ShowLogWindow then ns.ShowLogWindow() end end)
  tab.logButton:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 6, 4)

  -- Plus/Minus: Blizzard-Atlas, nur wenn beide vorhanden; sonst Text [+] / [-]
  local ICONS = { { "Campaign_HeaderIcon_Closed", "Campaign_HeaderIcon_Open" }, { "common-icon-plus", "common-icon-minus" } }
  local function HasAtlas(a)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
    local ok, info = pcall(C_Texture.GetAtlasInfo, a)
    return ok and info ~= nil and info ~= false
  end
  local plusAtlas, minusAtlas
  for _, pair in ipairs(ICONS) do
    if HasAtlas(pair[1]) and HasAtlas(pair[2]) then plusAtlas, minusAtlas = pair[1], pair[2] break end
  end
  tab.iconAtlas = plusAtlas and { plus = plusAtlas, minus = minusAtlas } or nil

  local HEAD_H = 22
  local function GetRow(i)
    local r = tab.rows[i]
    if r then return r end
    r = {}
    r.head = CreateFrame("Button", nil, child)
    r.head:SetHeight(HEAD_H)
    r.bg = r.head:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints(r.head)
    UI.SetColor(r.bg, 0.2, 0.17, 0.05, 0.6)
    r.hl = r.head:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints(r.head)
    UI.SetColor(r.hl, 1, 1, 1, 0.12)
    if tab.iconAtlas then
      r.icon = r.head:CreateTexture(nil, "ARTWORK")
      r.icon:SetSize(14, 14)
      r.icon:SetPoint("LEFT", r.head, "LEFT", 6, 0)
    else
      r.sign = UI.NewFont(r.head, "GameFontNormalSmall")
      r.sign:SetPoint("LEFT", r.head, "LEFT", 6, 0)
    end
    r.title = UI.NewFont(r.head, "GameFontNormal")
    r.title:SetPoint("LEFT", r.head, "LEFT", 28, 0)
    r.body = UI.NewFont(child, "GameFontHighlight")
    if r.body.SetWordWrap then pcall(r.body.SetWordWrap, r.body, true) end
    if r.body.SetJustifyV then pcall(r.body.SetJustifyV, r.body, "TOP") end
    if r.body.SetSpacing then pcall(r.body.SetSpacing, r.body, 2) end
    r.head:SetScript("OnClick", UI.Guard(function()
      if not r.entry then return end
      ns.Patchnotes.Toggle(r.entry.version, r.index)
      tab.Render(true)
    end))
    tab.rows[i] = r
    return r
  end

  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", UI.Guard(function(self, delta)
    local cur = self:GetVerticalScroll()
    local max = self.GetVerticalScrollRange and self:GetVerticalScrollRange() or 0
    if type(cur) ~= "number" then cur = 0 end
    if type(max) ~= "number" then max = 0 end
    self:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40)))
  end))

  -- Zeilen setzen (Kopfzeile + ggf. Stichpunkte) und Höhe neu berechnen.
  -- keepScroll: Position behalten (nur auf den neuen Maximalwert begrenzen).
  function tab.Render(keepScroll)
    local P = ns.Patchnotes
    local entries = P and P.Entries() or {}
    tab.entries = entries
    local w = scroll.GetWidth and scroll:GetWidth()
    if type(w) ~= "number" or w < 100 then w = 500 end
    child:SetWidth(w)
    local y = 4
    for i, e in ipairs(entries) do
      local r = GetRow(i)
      local open = P.IsOpen(e.version, i)
      r.entry, r.index = e, i
      r.head:ClearAllPoints()
      r.head:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -y)
      r.head:SetWidth(w - 6)
      if r.icon then
        if r.icon.SetAtlas then r.icon:SetAtlas(open and tab.iconAtlas.minus or tab.iconAtlas.plus) end
      else
        r.sign:SetText(open and "[-]" or "[+]")
      end
      r.title:SetText("|cffffd100" .. string.format(L.PN_VERSION, e.version) .. "|r" .. (e.date and ("  |cff999999(" .. e.date .. ")|r") or ""))
      r.head:Show()
      y = y + HEAD_H + 2
      if open and #e.items > 0 then
        local lines = {}
        for _, it in ipairs(e.items) do lines[#lines + 1] = "\226\128\162 " .. it end -- U+2022
        r.body:SetText(table.concat(lines, "\n"))
        r.body:ClearAllPoints()
        r.body:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -y)
        r.body:SetWidth(w - 36)
        local h = r.body.GetStringHeight and r.body:GetStringHeight()
        if type(h) ~= "number" or h <= 0 then h = #lines * 15 end
        r.body:SetHeight(h)
        r.body:Show()
        y = y + h + 8
      else
        r.body:SetText("")
        r.body:Hide()
      end
    end
    for i = #entries + 1, #tab.rows do
      tab.rows[i].entry = nil
      tab.rows[i].head:Hide()
      tab.rows[i].body:Hide()
    end
    child:SetHeight(y + 8)
    local has = #entries > 0
    scroll:SetShown(has)
    tab.expandAll:SetShown(has)
    tab.collapseAll:SetShown(has)
    tab.empty:SetShown(not has)
    if scroll.SetVerticalScroll then
      local cur = keepScroll and scroll.GetVerticalScroll and scroll:GetVerticalScroll() or 0
      if type(cur) ~= "number" then cur = 0 end
      local sh = scroll.GetHeight and scroll:GetHeight()
      local max = type(sh) == "number" and math.max(0, y + 8 - sh) or cur
      scroll:SetVerticalScroll(math.max(0, math.min(max, cur)))
    end
  end

  -- Fenstergröße geändert: Breite/Umbruch neu, Scrollposition behalten
  function tab.Layout() tab.Render(true) end

  -- Tab (wieder) geöffnet: Zustand der Versionen bleibt, Scroll oben
  function tab.Refresh() tab.Render(false) end
  return tab
end
