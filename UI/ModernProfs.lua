-- The Spike / UI/ModernProfs.lua
-- Seite "Berufe" im Stil Modern (0.12.0) plus gemeinsame Bausteine für die Rezepte-Seite:
-- UI.ModernIcon (Berufs-Icon in Kreisplatte), UI.ModernSide (Berufsliste, 40-px-Zeilen),
-- UI.ModernDetail (Karte "Wer kann es" mit Anfrage-Knöpfen). Farben nur über ns.Theme, Bausteine über ns.W.
-- Daten und Logik kommen aus Data.lua / Common.lua (BuildProfessionIndex, CrafterList, RecipeHits, RequestCrafter).
local _, ns = ...
ns = ns or {}
local UI, T, W, L = ns.UI, ns.Theme, ns.W, ns.L
local Guard = UI.Guard

local SIDE_W, SIDE_ROW_H = 208, 40
local ROW_H, DETAIL_H, CRAFT_LIST_H = 28, 92, 108
local MAX_WHO = 3

-- Text in Tokenfarbe (für eingebettete Farbcodes; beim Neuzeichnen der Zeilen aktuell)
local function Col(token, s) return "|cff" .. T.Hex(token) .. s .. "|r" end
local BULLET = "\226\128\162"
function UI.ModernDot(online)
  return Col(online == true and "success" or "textMuted", BULLET) .. " "
end

-- "Wer kann es" als Kurztext: bis 3 Namen (online zuerst), danach "+N"
function UI.ModernWho(crafters)
  local p, n = {}, #crafters
  for i, ch in ipairs(crafters) do
    if i > MAX_WHO then p[#p + 1] = Col("textMuted", string.format(L.PROFS_MORE, n - MAX_WHO)) break end
    p[#p + 1] = UI.ModernDot(ch.online) .. UI.ClassColored(ch.entry.c.class, ch.name)
  end
  return table.concat(p, "  ")
end

-- ---------------------------------------------------------------- Berufs-Icon in Kreisplatte
-- Set(iconName, label, active): Datei Media/UI/<iconName>; ohne Icon der Anfangsbuchstabe des Namens.
function UI.ModernIcon(parent, size)
  local h = { size = size }
  h.plate = T.Disc(parent, size + 8, "control", "BACKGROUND")
  h.tex = parent:CreateTexture(nil, "ARTWORK")
  h.tex:SetSize(size, size)
  h.tex:SetPoint("CENTER", h.plate, "CENTER", 0, 0)
  h.letter = T.NewText(parent, size >= 30 and 18 or 13, "textDim", "CENTER")
  h.letter:SetPoint("CENTER", h.plate, "CENTER", 0, 0)
  function h.Set(iconName, label, active)
    local tok = active and "accent" or "textDim"
    local ok = false
    if iconName and iconName ~= "" then ok = pcall(h.tex.SetTexture, h.tex, T.MEDIA .. iconName) end
    if ok then
      T.Tint(h.tex, tok)
      h.tex:Show()
      h.letter:Hide()
      h.isLetter = false
    else
      h.tex:Hide()
      local ch = tostring(label or "?"):match("^[%z\1-\127\194-\244][\128-\191]*") or "?"
      h.letter:SetText(ch:upper())
      T.Ink(h.letter, tok)
      h.letter:Show()
      h.isLetter = true
    end
  end
  return h
end

-- ---------------------------------------------------------------- Berufsliste (Karte, 40-px-Zeilen)
-- items: { key, label, total, online, glyph }  (glyph: Name aus Media/UI statt Berufs-Icon, z. B. "book")
function UI.ModernSide(parent, onSelect)
  local side = { items = {}, rows = {}, offset = 0, selected = nil }
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(SIDE_W)
  side.frame = f
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints(f)
  T.Fill(f.bg, "panel")
  f.border = T.Border(f, "border")
  if f.EnableMouseWheel then f:EnableMouseWheel(true) end

  local function Cap()
    local h = f.GetHeight and f:GetHeight() or 456
    if type(h) ~= "number" or h < SIDE_ROW_H then h = 456 end
    return math.max(1, math.floor((h - 8) / SIDE_ROW_H))
  end

  local function MakeRow()
    local r = CreateFrame("Button", nil, f)
    r:SetHeight(SIDE_ROW_H)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints(r)
    T.Fill(r.hl, "hover")
    r.sel = r:CreateTexture(nil, "BACKGROUND")
    r.sel:SetAllPoints(r)
    T.Fill(r.sel, "selected")
    r.sel:Hide()
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetWidth(2)
    r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    T.Fill(r.bar, "accent")
    r.bar:Hide()
    r.ic = UI.ModernIcon(r, 24)
    r.ic.plate:SetPoint("LEFT", r, "LEFT", 10, 0)
    r.total = T.NewText(r, 12, "textMuted", "RIGHT")
    r.total:SetWidth(34)
    r.total:SetPoint("RIGHT", r, "RIGHT", -10, 0)
    r.online = T.NewText(r, 12, "accent", "RIGHT")
    r.online:SetWidth(26)
    r.online:SetPoint("RIGHT", r.total, "LEFT", -4, 0)
    r.name = T.NewText(r, 13, "text", "LEFT")
    r.name:SetPoint("LEFT", r.ic.plate, "RIGHT", 8, 0)
    r.name:SetPoint("RIGHT", r.online, "LEFT", -4, 0)
    if r.EnableMouseWheel then r:EnableMouseWheel(true) end
    r:SetScript("OnMouseWheel", Guard(function(_, d) side.Scroll(-d) end))
    r:SetScript("OnClick", Guard(function(self)
      if not self.key then return end
      side.Select(self.key)
      if onSelect then onSelect(self.key) end
    end))
    r:Hide()
    return r
  end

  local function Fill(r, it, on)
    r.key = it.key
    r.sel:SetShown(on)
    r.bar:SetShown(on)
    r.name:SetText(it.label or "")
    T.Ink(r.name, on and "text" or "textDim")
    r.total:SetText(it.total and tostring(it.total) or "")
    r.online:SetText((it.online or 0) > 0 and tostring(it.online) or "")
    if it.glyph then
      r.ic.Set(it.glyph, it.label, on)
    else
      r.ic.Set(ns.ProfIconName(it.label), it.label, on)
    end
  end

  function side.Render()
    local cap = Cap()
    for i = 1, cap do
      local r = side.rows[i]
      if not r then r = MakeRow() side.rows[i] = r end
      local it = side.items[side.offset + i]
      if it then
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(4 + (i - 1) * SIDE_ROW_H))
        r:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -(4 + (i - 1) * SIDE_ROW_H))
        Fill(r, it, it.key == side.selected)
        r:Show()
      else
        r.key = nil
        r:Hide()
      end
    end
    for i = cap + 1, #side.rows do side.rows[i].key = nil side.rows[i]:Hide() end
    side.shown = cap
  end

  function side.Scroll(delta)
    local max = math.max(0, #side.items - (side.shown or Cap()))
    local o = side.offset + delta
    if o < 0 then o = 0 elseif o > max then o = max end
    if o ~= side.offset then side.offset = o side.Render() end
  end
  f:SetScript("OnMouseWheel", Guard(function(_, d) side.Scroll(-d) end))

  function side.SetItems(items)
    side.items = items or {}
    local max = math.max(0, #side.items - 1)
    if side.offset > max then side.offset = max end
    side.Render()
  end
  function side.Select(key)
    side.selected = key
    -- gewählten Eintrag sichtbar halten
    local cap = side.shown or Cap()
    for i, it in ipairs(side.items) do
      if it.key == key then
        if i <= side.offset then side.offset = i - 1 elseif i > side.offset + cap then side.offset = i - cap end
      end
    end
    side.Render()
  end
  return side
end

-- ---------------------------------------------------------------- Detailkarte: Wer kann es + Knöpfe
function UI.ModernDetail(parent)
  local d = { current = nil, ask = {} }
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(DETAIL_H)
  d.frame = f
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints(f)
  T.Fill(f.bg, "panel")
  f.border = T.Border(f, "border")
  d.title = T.NewText(f, 14, "text", "LEFT")
  d.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -10)
  d.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -112, -10)
  d.info = T.NewText(f, 12, "textDim", "LEFT")
  d.info:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -32)
  d.info:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -32)
  d.hint = T.NewText(f, 13, "textMuted", "LEFT")
  d.hint:SetPoint("LEFT", f, "LEFT", 16, 0)
  d.hint:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  d.hint:SetText(L.MD_RECIPES_HINT)

  -- v0.13.0: Rezept auf die Einkaufsliste (Menge +1)
  d.addList = W.Button(f, L.PLAN_ADD_BTN, 88, "default", function(self)
    if not (d.current and ns.Plan) then return end
    local ok, res = ns.Plan.Add(d.current, 1)
    d.RefreshAdd()
    if not ok then -- 0.13.1: Hinweis nach dem Neuzeichnen, im Fenster sichtbar; Chat nur im nicht-ruhigen Modus (ns.Notice)
      local msg = res == "full" and L.PLAN_FULL or L.PLAN_ADD_FAIL
      ns.Notice(msg)
      d.info:SetText(Col("warning", msg))
    end
  end)
  d.addList:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -8)
  d.addList:Hide()
  W.Tip(d.addList, L.PLAN_ADD_BTN, function()
    local n = d.current and ns.Plan and ns.Plan.Qty(d.current.id) or 0
    local nm = ns.Plan and ns.Plan.ActiveName() or ""
    return n > 0 and string.format(L.PLAN_ADD_TO_N, nm, n) or string.format(L.PLAN_ADD_TO, nm)
  end)
  function d.RefreshAdd()
    local g = d.current
    d.addList:SetShown(g ~= nil and ns.Plan ~= nil and type(g.id) == "number")
    local n = g and ns.Plan and ns.Plan.Qty(g.id) or 0
    d.addList.SetLabel(n > 0 and string.format(L.PLAN_ADD_BTN_N, n) or L.PLAN_ADD_BTN)
    local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
    if w and w.RefreshNav then w.RefreshNav() end
  end

  for i = 1, 2 do
    local b = W.Button(f, "", 150, "primary", function(self)
      if not (self.crafter and d.current) then return end
      if self.addon and ns.Requests then
        -- v0.15.0: bewusster Knopfdruck; Menge aus der Einkaufsliste (sonst 1). Keine Chatzeile, Rückmeldung nur im Fenster.
        local g = d.current
        local qty = ns.Plan and ns.Plan.Qty(g.id) or 0
        if qty < 1 then qty = 1 elseif qty > 99 then qty = 99 end
        local ok, why = ns.Requests.Send(self.crafter, g, qty, "")
        if ok then d.info:SetText(Col("success", string.format(L.REQ_SENT, self.crafter.name)))
        else d.info:SetText(Col("warning", string.format(L["REQ_WHY_" .. string.upper(tostring(why))] or L.REQ_WHY_LIMIT, self.crafter.name))) end
        d.Set(g, true)
        return
      end
      ns.RequestCrafter(self.crafter, d.current)
    end)
    W.Tip(b, nil, function()
      local c = b.crafter
      if not c or c.isSelf then return nil end
      if b.addon then
        local okR, why = ns.Requests.Reach(c)
        if why == "limit" then return L.REQ_WHY_LIMIT end
        return string.format(L.REQ_TIP, c.name)
      end
      -- v0.15.1 (W2): Sync aus -> Grund nennen (der Knopf wird dann gar nicht als Addon-Knopf angeboten)
      if ns.Sync and ns.Sync.Enabled and not ns.Sync.Enabled() and c.online ~= false then return L.REQ_WHY_SYNCOFF end
      local _, why = ns.Requests and ns.Requests.Reach(c)
      if why == "offline" then return string.format(L.REQ_WHY_OFFLINE, c.name) end
      if why then return string.format(L["REQ_WHY_" .. string.upper(why)] or "", c.name) end
      return nil
    end)
    b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + (i - 1) * 158, 8)
    b:Hide()
    d.ask[i] = b
  end
  d.mail = W.Button(f, "", 128, "default", function(self)
    if ns.PendingMail and ns.PendingMail() then ns.FillPendingMail()
    elseif self.crafter and d.current then ns.ShowMailText(self.crafter, d.current) end
  end)
  d.mail:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + 2 * 158, 8)
  d.mail:Hide()
  -- v0.12.2: "Text kopieren" für Online-Handwerker (Weg für Nutzer mit Chat-Addons), rechts unten
  d.whisper = W.Button(f, L.COPY_TEXT_BTN, 128, "default", function(self)
    if self.crafter and d.current then ns.ShowWhisperText(self.crafter, d.current) end
  end)
  d.whisper:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 8)
  d.whisper:Hide()
  W.Tip(d.whisper, nil, L.COPY_WHISPER_TIP)

  function d.RefreshMail()
    local pending = ns.PendingMail and ns.PendingMail()
    local c = d.mail.copyFor
    if pending then
      d.mail.crafter = nil
      d.mail.SetLabel(L.MAIL_FILL_BTN)
      d.mail:Show()
      d.mail.SetEnabled(ns.MailIsOpen and ns.MailIsOpen() and true or false)
    elseif c then
      d.mail.crafter = c
      d.mail.SetLabel(L.COPY_TEXT_BTN)
      d.mail:Show()
      d.mail.SetEnabled(true)
    else
      d.mail:Hide()
    end
  end

  -- g = Rezeptgruppe aus dem Index; nil = Ruhezustand mit Hinweis
  function d.Set(g, keepInfo)
    d.current = g
    if not g then
      d.title:SetText("")
      d.info:SetText("")
      d.hint:Show()
      for _, b in ipairs(d.ask) do b.crafter = nil b:Hide() end
      d.mail.copyFor = nil
      d.mail:Hide()
      d.whisper.crafter = nil
      d.whisper:Hide()
      d.addList:Hide()
      return
    end
    d.hint:Hide()
    local crafters = ns.CrafterList(g)
    d.title:SetText(g.name .. "  " .. Col("textMuted", ns.ProfDisplay(g.prof)))
    local keptInfo = keepInfo and d.info:GetText() or nil
    if #crafters == 0 then
      d.info:SetText(L.DETAIL_NOBODY)
    else
      local p = {}
      for i, ch in ipairs(crafters) do
        if i > 4 then p[#p + 1] = Col("textMuted", string.format(L.PROFS_MORE, #crafters - 4)) break end
        p[#p + 1] = UI.ModernDot(ch.online) .. UI.ClassColored(ch.entry.c.class, ch.name)
          .. Col("textMuted", " " .. ch.skill .. "/" .. ch.max)
      end
      d.info:SetText(table.concat(p, "   "))
    end
    if keptInfo and keptInfo ~= "" then d.info:SetText(keptInfo) end
    d.mail.copyFor = nil
    d.whisper.crafter = nil
    local nAddon = 0 -- v0.15.1 (K1): wie viele der gezeigten Handwerker per Addon erreichbar sind
    if ns.Requests then
      for i = 1, #d.ask do
        local c = crafters[i]
        if c and not c.isSelf and c.online ~= false then
          local okA, why = ns.Requests.Reach(c)
          if okA == true or why == "limit" then nAddon = nAddon + 1 end
        end
      end
    end
    for i, b in ipairs(d.ask) do
      local c = crafters[i]
      b.crafter = c
      if c then
        local post = c.online == false and not c.isSelf
        local okA, why = false, nil
        if ns.Requests and not c.isSelf and not post then okA, why = ns.Requests.Reach(c) end
        b.addon = (okA == true) or why == "limit"
        if not post and not c.isSelf and not d.whisper.crafter then d.whisper.crafter = c end
        if c.isSelf then b.SetLabel(L.ASK_SELF .. ": " .. c.name)
        elseif b.addon then b.SetLabel(nAddon > 1 and string.format(L.REQ_BTN_NAME, c.name) or L.REQ_BTN) -- v0.15.1 (K1)
        elseif post then b.SetLabel(L.ASK_POST)
        else b.SetLabel(L.ASK .. ": " .. c.name) end
        b.SetEnabled(not c.isSelf and why ~= "limit")
        -- v0.15.1 (K2): gesperrter Knopf (Limit) bleibt für die Maus da, damit der Tooltip den Grund zeigt; Klick tut nichts
        if why == "limit" and b.EnableMouse then b:EnableMouse(true) end
        b:Show()
        if post and not d.mail.copyFor then d.mail.copyFor = c end
      else
        b:Hide()
      end
    end
    d.RefreshMail()
    d.whisper:SetShown(d.whisper.crafter ~= nil)
    d.RefreshAdd()
  end
  d.Set(nil)
  return d
end

-- ---------------------------------------------------------------- Seite Berufe
local function SortedProfItems()
  local items = UI.ProfSideItems()
  table.sort(items, function(a, b)
    if (a.total or 0) ~= (b.total or 0) then return (a.total or 0) > (b.total or 0) end
    return (a.label or "") < (b.label or "")
  end)
  return items
end
UI.ModernSortedProfItems = SortedProfItems

-- Standard: Beruf mit den meisten Online-Handwerkern, bei Gleichstand der erste der Liste
local function BestProf(items)
  local best
  for _, it in ipairs(items) do
    if not best or (it.online or 0) > (best.online or 0) then best = it end
  end
  return best and best.key or nil
end

local function SetChip(chip, on)
  chip.SetKind(on and "accent" or "neutral", on and "accent" or "text")
end

function UI.BuildModernProfs(p)
  local tab = { onlyOnline = false, gaps = false }
  local side = UI.ModernSide(p, function(key) tab.filter = key tab.ShowProf(key) end)
  side.frame:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  side.frame:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
  tab.side = side

  local main = CreateFrame("Frame", nil, p)
  main:SetPoint("TOPLEFT", side.frame, "TOPRIGHT", 12, 0)
  main:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  tab.main = main

  -- Kopfkarte
  local head = CreateFrame("Frame", nil, main)
  head:SetHeight(56)
  head:SetPoint("TOPLEFT", main, "TOPLEFT", 0, 0)
  head:SetPoint("TOPRIGHT", main, "TOPRIGHT", 0, 0)
  head.bg = head:CreateTexture(nil, "BACKGROUND")
  head.bg:SetAllPoints(head)
  T.Fill(head.bg, "panel")
  head.border = T.Border(head, "border")
  tab.icon = UI.ModernIcon(head, 32)
  tab.icon.plate:SetPoint("LEFT", head, "LEFT", 12, 0)
  tab.name = T.NewText(head, 18, "text", "LEFT")
  tab.name:SetPoint("TOPLEFT", tab.icon.plate, "TOPRIGHT", 12, -2)
  tab.name:SetPoint("RIGHT", head, "RIGHT", -12, 0)
  tab.sub = T.NewText(head, 12, "textDim", "LEFT")
  tab.sub:SetPoint("TOPLEFT", tab.name, "BOTTOMLEFT", 0, -2)
  tab.sub:SetPoint("RIGHT", head, "RIGHT", -12, 0)

  -- Filterzeile: Chips + Suche
  local bar = CreateFrame("Frame", nil, main)
  bar:SetHeight(30)
  bar:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8)
  bar:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, -8)
  tab.onlineChip = W.Chip(bar, 96, "neutral", function()
    tab.onlyOnline = not tab.onlyOnline
    SetChip(tab.onlineChip, tab.onlyOnline)
    tab.Refresh()
  end)
  tab.onlineChip.text:SetText(L.PV_ONLINE_ONLY)
  tab.onlineChip:SetPoint("LEFT", bar, "LEFT", 0, 0)
  tab.gapChip = W.Chip(bar, 96, "neutral", function()
    tab.gaps = not tab.gaps
    SetChip(tab.gapChip, tab.gaps)
    tab.Refresh()
  end)
  tab.gapChip.text:SetText(L.GAPS_CHECK)
  tab.gapChip:SetPoint("LEFT", tab.onlineChip, "RIGHT", 8, 0)
  tab.gapCheck = tab.gapChip
  SetChip(tab.onlineChip, false)
  SetChip(tab.gapChip, false)
  tab.search = W.Search(bar, 200, function() if not tab.busy then tab.Refresh() end end)
  tab.search.SetHint(L.MD_SEARCH)
  tab.search:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  tab.edit = tab.search.edit

  -- Detailkarte unten
  tab.detail = UI.ModernDetail(main)
  tab.detail.frame:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 0, 0)
  tab.detail.frame:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 0)

  -- Handwerker
  local cwrap = CreateFrame("Frame", nil, main)
  cwrap:SetHeight(CRAFT_LIST_H + 24)
  cwrap:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
  cwrap:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -8)
  cwrap.bg = cwrap:CreateTexture(nil, "BACKGROUND")
  cwrap.bg:SetAllPoints(cwrap)
  T.Fill(cwrap.bg, "panel")
  cwrap.border = T.Border(cwrap, "border")
  tab.crafterList = UI.ModernList(cwrap, { rowH = ROW_H, top = 0, bottom = 0, columns = {
    { weight = 3, min = 100, title = L.COL_CHAR },
    { weight = 1.2, min = 60, title = L.COL_SKILL },
    { weight = 2, min = 70, title = L.COL_UPDATED },
  } })
  tab.crafterEmpty = T.NewText(cwrap, 13, "textMuted", "CENTER")
  tab.crafterEmpty:SetPoint("CENTER", cwrap, "CENTER", 0, -10)
  tab.crafterEmpty:SetText(L.PV_NO_CRAFTERS)
  tab.crafterEmpty:Hide()

  -- Rezepte
  local rwrap = CreateFrame("Frame", nil, main)
  rwrap:SetPoint("TOPLEFT", cwrap, "BOTTOMLEFT", 0, -8)
  rwrap:SetPoint("TOPRIGHT", cwrap, "BOTTOMRIGHT", 0, -8)
  rwrap:SetPoint("BOTTOMLEFT", tab.detail.frame, "TOPLEFT", 0, 8)
  rwrap.bg = rwrap:CreateTexture(nil, "BACKGROUND")
  rwrap.bg:SetAllPoints(rwrap)
  T.Fill(rwrap.bg, "panel")
  rwrap.border = T.Border(rwrap, "border")
  tab.recipeList = UI.ModernList(rwrap, { rowH = ROW_H, top = 0, bottom = 0, columns = {
    { weight = 3, min = 120, title = L.COL_RECIPES },
    { weight = 3, min = 120, title = L.COL_CRAFTERS },
  }, onClick = function(d) tab.detail.Set(d.recipe) end })
  tab.recipeEmpty = T.NewText(rwrap, 13, "textMuted", "CENTER")
  tab.recipeEmpty:SetPoint("CENTER", rwrap, "CENTER", 0, -10)
  tab.recipeEmpty:Hide()

  -- Leerzustand der ganzen Seite
  tab.empty = T.NewText(main, 13, "textMuted", "CENTER")
  tab.empty:SetPoint("CENTER", main, "CENTER", 0, 0)
  tab.empty:SetText(L.PROFS_EMPTY)
  tab.empty:Hide()
  tab.body = { head, bar, cwrap, rwrap, tab.detail.frame }

  local function CrafterRows(entry)
    local ordered, rows = {}, {}
    if entry then
      for _, it in ipairs(entry.list) do if UI.IsOnlineEntry(it.entry) == true then ordered[#ordered + 1] = it end end
      if not tab.onlyOnline then
        for _, it in ipairs(entry.list) do if UI.IsOnlineEntry(it.entry) ~= true then ordered[#ordered + 1] = it end end
      end
    end
    for _, it in ipairs(ordered) do
      local e = it.entry
      local name = ns.SplitKey(e.key)
      local atlas = UI.ClassIcon and UI.ClassIcon(e.c.class)
      local age = (e.source == "guild" and ns.Sync and ns.Sync.FormatAge) and ns.Sync.FormatAge(e.stamp) or UI.FormatTime(e.c.updated)
      rows[#rows + 1] = { payload = e.key, entry = e, icon = atlas and { atlas = atlas } or nil, cols = {
        UI.ModernDot(UI.IsOnlineEntry(e)) .. UI.ClassColored(e.c.class, name),
        it.skill .. " / " .. it.max, age,
      } }
    end
    return rows
  end

  local function RecipeRows(name)
    local full = ns.BuildRecipeIndex()
    local base = tab.gaps and ns.BuildGapList(1, full) or full
    local list = ns.SearchRecipes(UI.FilterByProf(base, name), tab.search.GetText())
    local known = #UI.FilterByProf(base, name)
    local rows = {}
    for _, g in ipairs(list) do
      local crafters = ns.CrafterList(g)
      local ok = true
      if tab.onlyOnline then
        ok = false
        for _, ch in ipairs(crafters) do if ch.online == true then ok = true break end end
      end
      if ok then
        local iname = ns.ProfIconName(g.prof)
        rows[#rows + 1] = { payload = g, recipe = g, icon = iname and { file = T.MEDIA .. iname } or nil,
          cols = { g.name, #crafters == 0 and Col("danger", L.GAPS_CAN_0) or UI.ModernWho(crafters) } }
      end
    end
    return rows, known
  end

  function tab.ShowProf(name)
    local entry
    for _, pr in ipairs(ns.BuildProfessionIndex()) do if pr.name == name then entry = pr end end
    tab.icon.Set(ns.ProfIconName(name), name, true)
    tab.name:SetText(name or "")
    local online = 0
    if entry then for _, it in ipairs(entry.list) do if UI.IsOnlineEntry(it.entry) == true then online = online + 1 end end end
    tab.sub:SetText(string.format(L.MD_CRAFTERS_SUB, entry and #entry.list or 0, online))

    local crow = CrafterRows(entry)
    tab.crafterList.selected = nil
    tab.crafterList:SetData(crow)
    tab.crafterEmpty:SetShown(#crow == 0)

    local rows, known = RecipeRows(name)
    tab.recipeList.selected = nil
    tab.recipeList:SetData(rows)
    tab.recipeList.headFs[1]:SetText(string.format(tab.gaps and L.GAPS_COUNT or L.HITS, #rows))
    tab.recipeEmpty:SetShown(#rows == 0)
    tab.recipeEmpty:SetText(tab.gaps and L.GAPS_NONE or (known == 0 and L.PV_NO_RECIPES or L.NO_HITS_PROF))
    tab.detail.Set(nil)
  end

  function tab.Refresh()
    local items = SortedProfItems()
    side.SetItems(items)
    local has = #items > 0
    for _, fr in ipairs(tab.body) do fr:SetShown(has) end
    tab.empty:SetShown(not has)
    if not has then tab.filter = nil return end
    local found = false
    for _, it in ipairs(items) do if it.key == tab.filter then found = true end end
    tab.filter = found and tab.filter or BestProf(items)
    side.Select(tab.filter)
    tab.ShowProf(tab.filter)
  end

  function tab.Layout()
    side.Render()
    tab.crafterList.Layout()
    tab.recipeList.Layout()
  end
  return tab
end
