-- The Spike / UI/Profs.lua
-- v0.8.9: Berufe-Tab = Seitenleiste mit den Berufen + Berufsansicht (Handwerker + Rezepte), keine "Alle Berufe"-Übersicht.
-- Optik: Spielvorlagen, GameFont*, Spielgold. Vorlagen/Atlas nur mit Rückfall (pcall), nie FauxScroll/BackdropTemplate.
-- Listen kommen aus env.NewList (beide Fensterstile).
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local UI = ns.UI
local Guard, SetColor, NewFont = UI.Guard, UI.SetColor, UI.NewFont

local HEAD_H, BAR_H, CRAFT_H, DETAIL_H = 26, 24, 86, 104
local DOT = "\226\128\162"
local MAX_NAMES = 4                     -- Namen in der Spalte "Wer kann es"

local function MK(name) return ns.ProfKey and ns.ProfKey(name) or (ns.MatchKey and ns.MatchKey(name) or tostring(name)) end

-- ---------------------------------------------------------------- Helfer (rein, testbar)
-- Online-Punkt: grün = online, grau = offline, dunkelgrau = unbekannt
function UI.OnlineDot(state)
  if state == true then return "|cff33ff33" .. DOT .. "|r " end
  if state == false then return "|cff808080" .. DOT .. "|r " end
  return "|cff4d4d4d" .. DOT .. "|r "
end

-- Rezept-Icon nur, wenn die API es liefert (pcall); sonst nil
local iconCache = {}
function UI.RecipeIcon(g)
  if not g or g.id == nil then return nil end
  local c = iconCache[g.id]
  if c then return c end
  local ok, info = ns.Call("C_TradeSkillUI.GetRecipeInfo", g.id)
  local ic = ok and type(info) == "table" and info.icon or nil
  if ic and not (issecretvalue and issecretvalue(ic)) and (type(ic) == "number" or type(ic) == "string") then
    iconCache[g.id] = ic
    return ic
  end
  return nil
end

-- Katalog eines Berufs (Name tolerant über MatchKey)
local function CatalogOf(profName)
  local db = ns.DB()
  if not (db and type(db.catalog) == "table") then return nil end
  local mk = MK(profName)
  for name, t in pairs(db.catalog) do
    if type(t) == "table" and MK(name) == mk then return t end
  end
  return nil
end

-- Oberste Kategorie (Eltern werden bis zur Wurzel verfolgt): id, Name oder nil
local function CatRoot(cid)
  local db = ns.DB()
  local names = db and db.catNames
  if cid == nil or type(names) ~= "table" or type(names[cid]) ~= "table" then return nil end
  local cur = cid
  for _ = 1, 6 do
    local p = names[cur].parent
    if p ~= nil and p ~= cur and type(names[p]) == "table" then cur = p else break end
  end
  return cur, tostring(names[cur].name or cur)
end

-- Kategorien eines Berufs aus db.catNames + Katalog: { {id=, name=}, ... } nach Name; leer = keine Daten
function UI.ProfCategories(profName)
  local cat, seen, out = CatalogOf(profName), {}, {}
  if cat then
    for _, e in pairs(cat) do
      if type(e) == "table" then
        local id, nm = CatRoot(e.cat)
        if id ~= nil and not seen[id] then seen[id] = true out[#out + 1] = { id = id, name = nm } end
      end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local function Tip(owner, title, text)
  if not GameTooltip then return end
  pcall(function()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine(title, 1, 1, 1)
    if text then GameTooltip:AddLine(text, 0.7, 0.7, 0.7, true) end
    GameTooltip:Show()
  end)
end

-- Schalter mit Spielvorlage; ohne Vorlage ein einfacher Kasten mit "X"
local function MakeCheck(parent, label, onToggle)
  local cb, tpl
  for _, t in ipairs({ "UICheckButtonTemplate", false }) do
    local ok, x = pcall(CreateFrame, "CheckButton", nil, parent, t or nil)
    if ok and x then cb, tpl = x, t break end
  end
  cb:SetSize(22, 22)
  if not tpl then
    local bg = cb:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(cb)
    SetColor(bg, 0.15, 0.15, 0.15, 0.9)
    cb.mark = NewFont(cb, "GameFontNormal", "CENTER")
    cb.mark:SetAllPoints(cb)
    cb.mark:SetText("X")
    cb.mark:Hide()
  end
  local fs = NewFont(parent, "GameFontNormalSmall")
  fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  fs:SetText(label)
  cb.label = fs
  cb:SetScript("OnClick", Guard(function(self)
    local v = self:GetChecked() and true or false
    if self.mark then self.mark:SetShown(v) end
    onToggle(v)
  end))
  return cb
end

-- ---------------------------------------------------------------- Tab Berufe
-- env: NewList, NewEdit(parent), HookText(edit, fn), IsOpen(), rows = { pcrafters, precipes } (nur einfacher Stil)
function UI.BuildProfsTab(panel, env)
  local tab = { filter = nil, onlyOnline = false, gaps = false, cat = nil, cats = {} }
  local split = UI.NewSplit(panel, { itemH = 36, onSelect = function(key) tab.filter = key tab.Refresh() end })
  tab.split, tab.side = split, split.side
  local main = split.main

  -- Leerzustand: keine Berufe bekannt
  tab.empty = NewFont(main, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", main, "CENTER", 0, 0)
  tab.empty:SetWidth(360)
  if tab.empty.SetWordWrap then pcall(tab.empty.SetWordWrap, tab.empty, true) end
  tab.empty:SetText(L.PROFS_EMPTY)
  tab.empty:Hide()

  -- ---- Berufsansicht
  local pv = CreateFrame("Frame", nil, main)
  pv:SetPoint("TOPLEFT", main, "TOPLEFT", 0, 0)
  pv:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 0)
  tab.pv = pv

  local header = CreateFrame("Frame", nil, pv)
  header:SetHeight(HEAD_H)
  header:SetPoint("TOPLEFT", pv, "TOPLEFT", 0, 0)
  header:SetPoint("TOPRIGHT", pv, "TOPRIGHT", -20, 0)
  tab.crumb = NewFont(header, "GameFontNormal")
  tab.crumb:SetPoint("LEFT", header, "LEFT", 0, 0)
  tab.crumb:SetWidth(200)
  tab.edit = env.NewEdit(header)
  tab.edit:ClearAllPoints()
  tab.edit:SetPoint("RIGHT", header, "RIGHT", -4, 0)
  tab.edit:SetSize(190, 20)

  local bar = CreateFrame("Frame", nil, pv)
  bar:SetHeight(BAR_H)
  bar:SetPoint("TOPLEFT", pv, "TOPLEFT", 0, -HEAD_H - 2)
  bar:SetPoint("TOPRIGHT", pv, "TOPRIGHT", -20, -HEAD_H - 2)
  tab.bar = bar
  tab.onlineCheck = MakeCheck(bar, L.PV_ONLINE_ONLY, function(v) tab.onlyOnline = v tab.Refresh() end)
  tab.onlineCheck:SetPoint("LEFT", bar, "LEFT", 0, 0)
  tab.onlineCheck:SetScript("OnEnter", function(self) Tip(self, L.PV_ONLINE_ONLY, L.PV_ONLINE_TIP) end)
  tab.onlineCheck:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  tab.catBtn = UI.MakeButton(bar, "", 170, 20, function()
    local idx = 0
    for i, c in ipairs(tab.cats) do if c.id == tab.cat then idx = i end end
    idx = idx + 1
    tab.cat = tab.cats[idx] and tab.cats[idx].id or nil
    tab.Refresh()
  end)
  tab.catBtn:SetPoint("LEFT", bar, "LEFT", 214, 0)
  tab.count = NewFont(bar, "GameFontDisableSmall", "RIGHT")
  tab.count:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
  tab.count:SetWidth(110)

  local craftBox = CreateFrame("Frame", nil, pv)
  craftBox:SetHeight(CRAFT_H)
  craftBox:SetPoint("TOPLEFT", pv, "TOPLEFT", 0, -HEAD_H - BAR_H - 6)
  craftBox:SetPoint("TOPRIGHT", pv, "TOPRIGHT", 0, -HEAD_H - BAR_H - 6)
  tab.crafterList = env.NewList(craftBox, {
    rows = env.rows and env.rows.pcrafters, top = 0, bottom = 0,
    columns = {
      { title = L.COL_CHAR, weight = 34, min = 140, w = 170 },
      { title = L.COL_SKILL, weight = 20, min = 80, w = 90 },
      { title = L.COL_REALM, weight = 26, min = 90, w = 130 },
      { title = L.COL_UPDATED, weight = 20, min = 80, w = 100 },
    },
    onEnter = function(row, d) UI.ShowCharTooltip(row, d) end,
  })
  if tab.crafterList.Place then tab.crafterList:Place(craftBox, 0, 0) end
  tab.crafterEmpty = NewFont(craftBox, "GameFontDisable", "CENTER")
  tab.crafterEmpty:SetPoint("CENTER", craftBox, "CENTER", 0, -8)

  local detail = CreateFrame("Frame", nil, pv)
  detail:SetPoint("BOTTOMLEFT", pv, "BOTTOMLEFT", 0, 0)
  detail:SetPoint("BOTTOMRIGHT", pv, "BOTTOMRIGHT", -20, 0)
  detail:SetHeight(DETAIL_H)
  local dbg = detail:CreateTexture(nil, "BACKGROUND")
  dbg:SetAllPoints(detail)
  SetColor(dbg, 0, 0, 0, 0.35)
  tab.detailTitle = NewFont(detail, "GameFontNormal")
  tab.detailTitle:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -8)
  tab.detailTitle:SetWidth(280)
  tab.detailText = NewFont(detail, "GameFontHighlightSmall")
  tab.detailText:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -28)
  tab.detailText:SetSize(280, DETAIL_H - 40)
  if tab.detailText.SetWordWrap then pcall(tab.detailText.SetWordWrap, tab.detailText, true) end
  if tab.detailText.SetJustifyV then tab.detailText:SetJustifyV("TOP") end

  local recBox = CreateFrame("Frame", nil, pv)
  recBox:SetPoint("TOPLEFT", craftBox, "BOTTOMLEFT", 0, -4)
  recBox:SetPoint("BOTTOMRIGHT", detail, "TOPRIGHT", 20, 6)
  tab.recipeList = env.NewList(recBox, {
    rows = env.rows and env.rows.precipes, top = 0, bottom = 0,
    columns = {
      { title = L.COL_RECIPE, weight = 42, min = 160, w = 200 },
      { title = L.COL_CRAFTERS, weight = 58, min = 200, w = 270 },
    },
    onClick = function(d) tab.ShowDetail(d.recipe) end,
    onEnter = function(row, d) UI.ShowRecipeTooltip(row, d.recipe) end,
  })
  if tab.recipeList.Place then tab.recipeList:Place(recBox, 0, 0) end
  tab.recipeEmpty = NewFont(recBox, "GameFontDisable", "CENTER")
  tab.recipeEmpty:SetPoint("CENTER", recBox, "CENTER", 0, -8)
  tab.recipeEmpty:SetWidth(380)

  function tab.ShowDetail(g)
    local title, text, crafters = UI.RecipeDetail(g)
    if not g then title, text = "", "|cff999999" .. L.DETAIL_HINT .. "|r" end
    tab.detailTitle:SetText(title)
    tab.detailText:SetText(text)
    UI.SetAskButtons(tab, g, crafters)
  end

  -- "Nur Lücken" + Anfrage-/Post-Knöpfe wie im Rezepte-Tab (gleiche Bausteine)
  UI.AttachRecipeExtras(tab, bar, detail, function(cb, note)
    cb:SetPoint("LEFT", bar, "LEFT", 100, 0)
    note:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 6)
  end)

  env.HookText(tab.edit, function() if not tab.busy and env.IsOpen() then tab.Refresh() end end)

  -- ---- Daten der Berufsansicht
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
      local name, realm = ns.SplitKey(e.key)
      local atlas = UI.ClassIcon(e.c.class)
      rows[#rows + 1] = { payload = e.key, entry = e, icon = atlas and { atlas = atlas } or nil, cols = {
        UI.OnlineDot(UI.IsOnlineEntry(e)) .. UI.ClassColored(e.c.class, name),
        it.skill .. " / " .. it.max, realm,
        e.source == "guild" and ns.Sync.FormatAge(e.stamp) or UI.FormatTime(e.c.updated),
      } }
    end
    return rows
  end

  local function CrafterText(g, crafters)
    local n = #crafters
    if tab.gaps then
      local col = n == 0 and "|cffff4444" or "|cffffd100"
      local txt = col .. (n == 0 and L.GAPS_CAN_0 or n == 1 and L.GAPS_CAN_1 or string.format(L.GAPS_CAN, n)) .. "|r"
      if n == 0 then return txt end
      return txt .. "  " .. (function()
        local p = {}
        for i, ch in ipairs(crafters) do
          if i > MAX_NAMES then p[#p + 1] = "|cff999999" .. string.format(L.PROFS_MORE, n - MAX_NAMES) .. "|r" break end
          p[#p + 1] = UI.OnlineDot(ch.online) .. UI.ClassColored(ch.entry.c.class, ch.name)
        end
        return table.concat(p, "  ")
      end)()
    end
    local p = {}
    for i, ch in ipairs(crafters) do
      if i > MAX_NAMES then p[#p + 1] = "|cff999999" .. string.format(L.PROFS_MORE, n - MAX_NAMES) .. "|r" break end
      p[#p + 1] = UI.OnlineDot(ch.online) .. UI.ClassColored(ch.entry.c.class, ch.name)
    end
    return table.concat(p, "  ")
  end

  -- Rezeptzeilen des Berufs: Rückgabe rows, Treffer, Gesamtzahl vor den Filtern
  local function RecipeRows(name)
    local full = ns.BuildRecipeIndex()
    local base = tab.gaps and ns.BuildGapList(1, full) or full
    local mk = MK(name)
    local list = {}
    for _, g in ipairs(base) do if MK(g.prof) == mk then list[#list + 1] = g end end
    local known = #list
    list = ns.SearchRecipes(list, tab.edit:GetText() or "")
    local catalog = CatalogOf(name)
    local rows = {}
    for _, g in ipairs(list) do
      local ok = true
      if tab.cat ~= nil then
        local e = catalog and catalog[g.id]
        ok = type(e) == "table" and (CatRoot(e.cat)) == tab.cat
      end
      if ok then
        local crafters = ns.CrafterList(g)
        if tab.onlyOnline then
          ok = false
          for _, ch in ipairs(crafters) do if ch.online == true then ok = true break end end
        end
        if ok then
          local ic = UI.RecipeIcon(g)
          rows[#rows + 1] = { payload = g, recipe = g, icon = ic and { file = ic } or nil,
            cols = { g.name, CrafterText(g, crafters) } }
        end
      end
    end
    return rows, known
  end

  function tab.ShowProf(name)
    if tab.curProf ~= name then tab.curProf, tab.cat = name, nil end
    tab.empty:Hide()
    pv:Show()
    tab.crumb:SetText("|cff999999" .. L.TAB_PROFS .. "  >|r  |cffffd100" .. name .. "|r")
    local entry
    for _, p in ipairs(ns.BuildProfessionIndex()) do if p.name == name then entry = p end end

    local crow = CrafterRows(entry)
    tab.crafterList.selected = nil
    tab.crafterList:SetData(crow)
    tab.crafterEmpty:SetText(L.PV_NO_CRAFTERS)
    tab.crafterEmpty:SetShown(#crow == 0)

    tab.cats = UI.ProfCategories(name)
    local found = false
    for _, c in ipairs(tab.cats) do if c.id == tab.cat then found = true tab.catName = c.name end end
    if not found then tab.cat, tab.catName = nil, nil end
    tab.catBtn:SetShown(#tab.cats > 0)
    tab.catBtn:SetText(string.format(L.PV_CAT, tab.catName or L.PV_CAT_ALL))

    local rows, known = RecipeRows(name)
    tab.recipeList.selected = nil
    tab.recipeList:SetData(rows)
    tab.ShowDetail(nil)
    tab.count:SetText(string.format(tab.gaps and L.GAPS_COUNT or L.HITS, #rows))
    tab.recipeEmpty:SetShown(#rows == 0)
    tab.recipeEmpty:SetText(tab.gaps and L.GAPS_NONE or (known == 0 and L.PV_NO_RECIPES or L.NO_HITS))
    tab.note:SetShown(tab.gaps)
  end

  -- Standard: Beruf mit den meisten Online-Handwerkern, bei Gleichstand der erste der Liste
  local function BestProf(items)
    local best
    for _, it in ipairs(items) do
      if not best or (it.online or 0) > (best.online or 0) then best = it end
    end
    return best and best.key or nil
  end

  function tab.Refresh()
    local items = UI.ProfSideItems()
    split.side.SetItems(items)
    if #items == 0 then
      tab.filter, tab.curProf = nil, nil
      pv:Hide()
      tab.empty:Show()
      return
    end
    -- zuletzt gewählter Beruf bleibt (Sitzung); sonst Standard
    local keep = tab.filter
    local found = false
    for _, it in ipairs(items) do if it.key == keep then found = true end end
    tab.filter = found and keep or BestProf(items)
    split.side.Select(tab.filter, true)
    tab.ShowProf(tab.filter)
  end

  function tab.Layout(w)
    split.Layout(w)
    if tab.crafterList.Layout then tab.crafterList.Layout() end
    if tab.recipeList.Layout then tab.recipeList.Layout() end
  end

  return tab
end
