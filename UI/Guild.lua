-- The Spike / UI/Guild.lua
-- v0.9.0: Tab "Gilde" (Dashboard v1) für beide Fensterstile. Kopfzeile mit Logo, Filterzeile
-- (Segment, Klassen-Chips, Suche), Gruppen Online/Offline. Daten: Gilden-Roster (Roster.lua) plus
-- die bekannten Addon-Daten (Berufe, Quelle, Stand). Fehlt die Roster-API, bleibt die bisherige Liste.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local UI = ns.UI
local Guard, SetColor, NewFont = UI.Guard, UI.SetColor, UI.NewFont

local LOGO = "Interface\\AddOns\\TheSpike\\Media\\logo-64"
local BTN_H, GAP, SEG_W, CHIP_W, EDIT_W = 20, 4, 78, 74, 150
local FILTER_TOP = 40
UI.GUILD_ROW_H = 26

-- ---------------------------------------------------------------- Datenmodell (ohne Frames)
-- { api, rows = Roster-Mitglieder, ownRows = eigene Chars, counts = {all, online, own}, classes = { {token, n} } }
function UI.GuildModel()
  local R = ns.Roster
  local ok, res = pcall(function() return R and R.Read() end)
  if not ok or type(res) ~= "table" then res = { api = false, list = {}, count = 0, online = 0 } end
  local okc, all = pcall(ns.GetAllChars)
  if not okc or type(all) ~= "table" then all = {} end
  local byName, ownList = {}, {}
  for _, e in ipairs(all) do
    local n = ns.SplitKey(e.key):lower()
    if e.source == "own" then
      ownList[#ownList + 1] = e
      byName[n] = e
    elseif byName[n] == nil then
      byName[n] = e
    end
  end
  local ownNames = {}
  for _, e in ipairs(ownList) do ownNames[ns.SplitKey(e.key):lower()] = e end
  local m = { api = res.api, rows = {}, ownRows = {}, counts = { all = 0, online = 0, own = #ownList }, classes = {}, lastApi = res.lastApi }
  local inRoster, cls = {}, {}
  for _, r in ipairs(res.list or {}) do
    local k = r.name:lower()
    local e = byName[k]
    local c = e and e.c or {}
    local row = {
      name = r.name, class = r.class or c.class, classLoc = r.classLoc, level = r.level or c.level, rank = r.rank,
      zone = r.zone, online = r.online and true or false, lastSecs = r.lastSecs, entry = e, isOwn = ownNames[k] ~= nil,
    }
    inRoster[k] = true
    m.rows[#m.rows + 1] = row
    m.counts.all = m.counts.all + 1
    if row.online then m.counts.online = m.counts.online + 1 end
    if row.class then cls[row.class] = (cls[row.class] or 0) + 1 end
    if row.isOwn then m.ownRows[#m.ownRows + 1] = row end
  end
  local selfKey = ns.CharKey and ns.CharKey()
  for _, e in ipairs(ownList) do
    local k = ns.SplitKey(e.key):lower()
    if not inRoster[k] then
      m.ownRows[#m.ownRows + 1] = {
        name = ns.SplitKey(e.key), class = e.c.class, level = e.c.level, online = (selfKey ~= nil and e.key == selfKey),
        entry = e, isOwn = true, dbOnly = true,
      }
    end
  end
  for tok, n in pairs(cls) do m.classes[#m.classes + 1] = { token = tok, n = n, label = UI.ClassName(tok) } end
  table.sort(m.classes, function(a, b) if a.label ~= b.label then return a.label < b.label end return a.token < b.token end)
  return m
end

-- ---------------------------------------------------------------- Klassenauswahl (0.11.2)
-- Auswahl = Menge { [Token] = true }; leer = keine Einschränkung (alle Klassen). Nur Sitzung, nie gespeichert.
-- Zähler je Klasse und Gesamtzahl im gewählten Segment (unabhängig von der Klassenauswahl selbst).
function UI.GuildClassCounts(model, seg)
  local pool = seg == "own" and model.ownRows or model.rows
  local per, total = {}, 0
  for _, r in ipairs(pool or {}) do
    if seg ~= "online" or r.online then
      total = total + 1
      if r.class then per[r.class] = (per[r.class] or 0) + 1 end
    end
  end
  return per, total
end

function UI.GuildClassCount(sel)
  local n = 0
  for _ in pairs(sel) do n = n + 1 end
  return n
end

-- Entfernt Klassen, die es nicht mehr gibt. true, wenn etwas entfernt wurde.
function UI.GuildClassPrune(sel, model)
  local present, changed = {}, false
  for _, c in ipairs(model.classes) do present[c.token] = true end
  for tok in pairs(sel) do
    if not present[tok] then sel[tok] = nil changed = true end
  end
  return changed
end

-- Schaltet eine Klasse an/aus. Sind danach alle vorhandenen Klassen gewählt, wird die Auswahl geleert
-- (Anführungszeichen: "alle gewählt" und "keine Einschränkung" sind derselbe Zustand: Chip "Alle").
function UI.GuildClassToggle(sel, token, model)
  if not token then return end
  if sel[token] then sel[token] = nil else sel[token] = true end
  local all = #model.classes > 0
  for _, c in ipairs(model.classes) do if not sel[c.token] then all = false break end end
  if all then for tok in pairs(sel) do sel[tok] = nil end end
end

local function ZoneText(r)
  if r.online then return r.zone and r.zone or "" end
  if r.dbOnly then return "|cff999999" .. L.G_OFFLINE .. "|r" end
  return "|cff999999" .. ns.Roster.LastText(r.lastSecs) .. "|r"
end

local function Header(group, open, n)
  local title = group == "on" and L.G_ONLINE or L.G_OFFLINE_GROUP
  return { header = true, group = group, payload = "hdr:" .. group,
    cols = { (open and "v " or "> ") .. "|cffffd100" .. string.format(title, n) .. "|r", "", "", "" } }
end

-- Zeilen für die Liste. opts = { seg = "all"|"online"|"own", class = Token|nil, text = "", closed = { on =, off = } }
function UI.GuildRows(model, opts)
  local pool = opts.seg == "own" and model.ownRows or model.rows
  local text = (opts.text or ""):lower()
  local on, off = {}, {}
  for _, r in ipairs(pool) do
    local keep = true
    if opts.class and r.class ~= opts.class then keep = false end
    if opts.classes and next(opts.classes) ~= nil and not (r.class and opts.classes[r.class]) then keep = false end
    if keep and text ~= "" and not r.name:lower():find(text, 1, true) then keep = false end
    if keep then
      if r.online then on[#on + 1] = r else off[#off + 1] = r end
    end
  end
  table.sort(on, function(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return a.name:lower() < b.name:lower()
  end)
  table.sort(off, function(a, b)
    local x, y = a.lastSecs or math.huge, b.lastSecs or math.huge
    if x ~= y then return x < y end
    return a.name:lower() < b.name:lower()
  end)
  local closed = opts.closed or {}
  local data = {}
  local function add(list)
    for _, r in ipairs(list) do
      local atlas = UI.ClassIcon(r.class)
      data[#data + 1] = {
        payload = "m:" .. r.name:lower(), member = r, entry = r.entry, icon = atlas and { atlas = atlas } or nil,
        cols = { UI.ClassColored(r.class, r.name), tostring(r.level or "?"), r.rank or "", ZoneText(r) },
      }
    end
  end
  if #on > 0 then
    data[#data + 1] = Header("on", not closed.on, #on)
    if not closed.on then add(on) end
  end
  if opts.seg ~= "online" and #off > 0 then
    -- Bei einer Suche klappt die Offline-Gruppe auf, damit Treffer nicht verborgen bleiben.
    local isClosed = closed.off and text == ""
    data[#data + 1] = Header("off", not isClosed, #off)
    if not isClosed then add(off) end
  end
  return data, #on, #off
end

-- Zeilen-Tooltip: Roster-Angaben, dazu (falls bekannt) Berufe voll, Quelle, Stand.
function UI.ShowGuildTooltip(owner, d)
  local m = d and d.member
  if not (m and GameTooltip) then return end
  pcall(function()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine(UI.ClassColored(m.class, m.name), 1, 1, 1)
    local parts = {}
    local cn = m.class and UI.ClassName(m.class) or m.classLoc
    if cn then parts[#parts + 1] = cn end
    if m.level then parts[#parts + 1] = string.format(L.G_TIP_LEVEL, m.level) end
    if #parts > 0 then GameTooltip:AddLine(table.concat(parts, " · "), 0.7, 0.7, 0.7) end
    if m.rank then GameTooltip:AddLine(string.format(L.G_TIP_RANK, m.rank), 0.7, 0.7, 0.7) end
    if m.online then
      GameTooltip:AddLine(m.zone and (L.ONLINE .. " · " .. m.zone) or L.ONLINE, 0.2, 1, 0.2)
    else
      GameTooltip:AddLine(m.dbOnly and L.G_OFFLINE or ns.Roster.LastText(m.lastSecs), 0.6, 0.6, 0.6)
    end
    local e = m.entry
    if e and type(e.c) == "table" then
      for _, p in ipairs(e.c.professions or {}) do
        GameTooltip:AddLine(tostring(p.name) .. " " .. tostring(p.skill or 0) .. "/" .. tostring(p.max or 0), 1, 1, 1)
      end
      GameTooltip:AddLine(string.format(L.G_TIP_SOURCE, e.source == "guild" and string.format(L.SRC_GUILD, tostring(e.from or "?")) or L.SRC_OWN), 0.7, 0.7, 0.7)
      local stand = e.source == "guild" and ns.Sync and ns.Sync.FormatAge(e.stamp) or UI.FormatTime(e.c.updated)
      GameTooltip:AddLine(string.format(L.TIP_UPDATED, stand), 0.7, 0.7, 0.7)
    else
      GameTooltip:AddLine(L.G_NO_ADDON, 0.5, 0.5, 0.5)
    end
    GameTooltip:Show()
  end)
end

-- ---------------------------------------------------------------- Tab
-- env: NewList, NewEdit, HookText, rows
function UI.BuildGuildTab(panel, env)
  local tab = { seg = "all", sel = {}, closed = { on = false, off = true }, mode = "fallback", segBtns = {}, chips = {} }
  tab.panel = panel

  -- Rückfall: die bisherige Liste (eigener Unterrahmen)
  local fbFrame = CreateFrame("Frame", nil, panel)
  fbFrame:SetAllPoints(panel)
  tab.fb = UI.BuildCharsTab(fbFrame, env)
  tab.list, tab.side, tab.split = tab.fb.list, tab.fb.side, tab.fb.split
  tab.fbHint = NewFont(fbFrame, "GameFontDisableSmall", "RIGHT")
  tab.fbHint:SetPoint("BOTTOMRIGHT", fbFrame, "BOTTOMRIGHT", -24, 4)
  tab.fbHint:SetWidth(420)
  tab.fbHint:SetText(L.G_NO_API)

  -- Dashboard
  local main = CreateFrame("Frame", nil, panel)
  main:SetAllPoints(panel)
  tab.main = main
  tab.logo = main:CreateTexture(nil, "ARTWORK")
  tab.logo:SetSize(28, 28)
  tab.logo:SetPoint("TOPLEFT", main, "TOPLEFT", 4, -4)
  pcall(tab.logo.SetTexture, tab.logo, LOGO)
  tab.title = NewFont(main, "GameFontNormal")
  tab.title:SetPoint("LEFT", tab.logo, "RIGHT", 8, 0)
  tab.title:SetWidth(520)

  tab.filters = CreateFrame("Frame", nil, main)
  tab.filters:SetPoint("TOPLEFT", main, "TOPLEFT", 4, -FILTER_TOP)
  tab.filters:SetPoint("RIGHT", main, "RIGHT", -4, 0)
  tab.filters:SetHeight(BTN_H)

  local function Button(w, onClick)
    local b = CreateFrame("Button", nil, tab.filters)
    b:SetSize(w, BTN_H)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    SetColor(b.bg, 1, 1, 1, 0.06)
    b.sel = b:CreateTexture(nil, "BORDER")
    b.sel:SetAllPoints(b)
    SetColor(b.sel, 1, 0.82, 0, 0.25)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b)
    SetColor(b.hl, 1, 1, 1, 0.1)
    b.text = NewFont(b, "GameFontHighlightSmall", "CENTER")
    b.text:SetAllPoints(b)
    b:SetScript("OnClick", Guard(onClick))
    return b
  end

  for _, key in ipairs({ "all", "online", "own" }) do
    local b = Button(SEG_W, function() tab.seg = key tab.Refresh() end)
    b.key = key
    tab.segBtns[#tab.segBtns + 1] = b
  end

  tab.edit = env.NewEdit(main)
  tab.edit:SetSize(EDIT_W, 20)
  env.HookText(tab.edit, function() if tab.mode == "dash" then tab.Refresh() end end)

  tab.list2 = env.NewList(main, {
    rows = env.rows and env.rows.guild, rowH = UI.GUILD_ROW_H, font = "GameFontHighlight", top = -80, bottom = 4,
    columns = {
      { title = L.COL_NAME, weight = 34, min = 150, w = 190 },
      { title = L.COL_LEVEL, weight = 8, min = 40, w = 44, justify = "CENTER" },
      { title = L.G_COL_RANK, weight = 22, min = 100, w = 130 },
      { title = L.G_COL_ZONE, weight = 36, min = 140, w = 170 },
    },
    onEnter = function(row, d) UI.ShowGuildTooltip(row, d) end,
    onHeader = function(d)
      local g = d.group
      if g then tab.closed[g] = not tab.closed[g] tab.Refresh() end
    end,
  })
  tab.empty = NewFont(main, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", main, "CENTER", 0, -20)
  tab.empty:SetWidth(420)

  local function SetTop(y)
    if tab.list2.SetTop then tab.list2.SetTop(y)
    elseif tab.list2.Place then tab.list2:Place(main, 0, y) end
  end

  -- Filterzeile umbrechen; Rückgabe: Höhe
  function tab.DoLayout()
    local avail = tab.winW and (tab.winW - 60) or 700
    if avail < 300 then avail = 300 end
    local x, y, lines = 0, 0, 1
    local function place(f, w)
      if x > 0 and x + w > avail then x = 0 y = y + BTN_H + GAP lines = lines + 1 end
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", tab.filters, "TOPLEFT", x, -y)
      x = x + w + GAP
    end
    for _, b in ipairs(tab.segBtns) do place(b, SEG_W) end
    x = x + 8
    for _, c in ipairs(tab.chips) do if c:IsShown() then place(c, CHIP_W) end end
    place(tab.edit, EDIT_W)
    tab.lines = lines
    local h = y + BTN_H
    tab.filters:SetHeight(h)
    SetTop(-(FILTER_TOP + h + 6))
    tab.filterH = h
    return h
  end

  local function Chip(i)
    local c = tab.chips[i]
    if c then return c end
    c = Button(CHIP_W, function(self)
      if self.isAll then
        for tok in pairs(tab.sel) do tab.sel[tok] = nil end
      elseif self.token then
        UI.GuildClassToggle(tab.sel, self.token, tab.model or UI.GuildModel())
      else
        return
      end
      tab.Refresh()
    end)
    c.text:SetWordWrap(false)
    tab.chips[i] = c
    return c
  end

  local function Text() local t = tab.edit:GetText() or "" return (t:gsub("^%s+", ""):gsub("%s+$", "")) end

  function tab.RefreshDash()
    local R = ns.Roster
    local model = UI.GuildModel()
    tab.model = model
    tab.list = tab.list2
    -- Kopfzeile
    local upd = R and R.Updated()
    tab.title:SetText(string.format(L.G_HEAD, model.counts.online, model.counts.all, #model.classes)
      .. "  |cff999999·  " .. string.format(L.G_UPDATED, upd and ns.RelTime(upd) or L.NEVER) .. "|r")
    -- Segment
    local counts = { all = model.counts.all, online = model.counts.online, own = model.counts.own }
    local names = { all = L.G_SEG_ALL, online = L.G_SEG_ONLINE, own = L.G_SEG_OWN }
    for _, b in ipairs(tab.segBtns) do
      b.text:SetText(string.format("%s %d", names[b.key], counts[b.key]))
      b.sel:SetShown(tab.seg == b.key)
    end
    -- Klassen-Chips; gewählte Klasse, die es nicht mehr gibt, wird zurückgesetzt
    UI.GuildClassPrune(tab.sel, model)
    local per, total = UI.GuildClassCounts(model, tab.seg)
    local noSel = next(tab.sel) == nil
    local allChip = Chip(1)
    allChip.isAll, allChip.token = true, nil
    allChip.text:SetText(string.format("%s %d", L.G_SEG_ALL, total))
    allChip.sel:SetShown(noSel)
    allChip:SetShown(#model.classes > 0)
    for i, c in ipairs(model.classes) do
      local chip = Chip(i + 1)
      chip.isAll = nil
      chip.token = c.token
      chip.text:SetText(UI.ClassColored(c.token, c.label) .. " " .. (per[c.token] or 0))
      chip.sel:SetShown(tab.sel[c.token] == true)
      chip:Show()
    end
    for i = #model.classes + 2, #tab.chips do tab.chips[i].token = nil tab.chips[i].isAll = nil tab.chips[i]:Hide() end
    tab.DoLayout()
    -- Liste
    local text = Text()
    local data, nOn, nOff = UI.GuildRows(model, { seg = tab.seg, classes = tab.sel, text = text, closed = tab.closed })
    tab.list2.selected = nil
    tab.list2:SetData(data)
    local msg
    if #data == 0 then
      if tab.seg == "own" and model.counts.own == 0 then msg = L.G_EMPTY_OWN
      elseif model.counts.all == 0 then
        msg = (ns.Sync and ns.Sync.InGuild and not ns.Sync.InGuild()) and L.G_NO_GUILD or L.G_EMPTY
      elseif next(tab.sel) ~= nil then msg = L.G_NONE_SEL
      else msg = L.G_NONE end
    end
    tab.empty:SetText(msg or "")
    tab.empty:SetShown(msg ~= nil)
    tab.counts = { on = nOn, off = nOff, rows = #data }
  end

  local function SetMode(mode)
    tab.mode = mode
    main:SetShown(mode == "dash")
    fbFrame:SetShown(mode ~= "dash")
    tab.fbHint:SetShown(mode == "nodash")
  end

  function tab.Refresh()
    local R = ns.Roster
    if R then pcall(R.Request) end
    local avail = R and R.Available()
    if not avail then
      SetMode("nodash")
      tab.list, tab.side, tab.split = tab.fb.list, tab.fb.side, tab.fb.split
      tab.fb.Refresh()
      return
    end
    SetMode("dash")
    tab.RefreshDash()
  end

  function tab.Layout(w)
    tab.winW = type(w) == "number" and w or nil
    tab.fb.Layout(w)
    if tab.list2.Layout then tab.list2.Layout() end
    if tab.mode == "dash" then tab.DoLayout() end
  end

  SetMode("nodash")
  return tab
end
