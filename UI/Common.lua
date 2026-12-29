-- The Spike / UI/Common.lua
-- Gemeinsame UI-Helfer und Zeilen-Builder (reine Daten, kein Frame) für beide Fensterstile.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local UI = {}
ns.UI = UI

function UI.Guard(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then
      ns.ErrorNotice(string.format(L.UI_ERROR, tostring(err)))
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

function UI.ClassColored(token, text)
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

function UI.ClassName(token)
  if not token then return "?" end
  local tbl = LOCALIZED_CLASS_NAMES_MALE or LOCALIZED_CLASS_NAMES_FEMALE
  if tbl and tbl[token] then return tbl[token] end
  return token:sub(1, 1) .. token:sub(2):lower()
end

function UI.FormatTime(t)
  if not t then return L.NEVER end
  local ok, s = pcall(date, "%d.%m.%y %H:%M", t)
  return ok and s or L.NEVER
end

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

function UI.CharName(e, name)
  local txt = UI.ClassColored(e.c.class, name)
  if e.source == "guild" then
    if ns.Sync and ns.Sync.IsOnline(name) then txt = txt .. " |cff33ff33*|r" end
  end
  return txt
end

function UI.CharRows()
  local rows = {}
  for _, e in ipairs(ns.GetAllChars()) do
    local c = e.c
    local name, realm = ns.SplitKey(e.key)
    local profs = {}
    for _, p in ipairs(c.professions or {}) do
      profs[#profs + 1] = tostring(p.name) .. " " .. tostring(p.skill or 0)
    end
    local atlas = UI.ClassIcon(c.class)
    rows[#rows + 1] = { payload = e.source == "guild" and (e.key .. "\1guild") or e.key, entry = e, icon = atlas and { atlas = atlas } or nil, cols = {
      UI.CharName(e, name), realm, UI.ClassColored(c.class, UI.ClassName(c.class)),
      tostring(c.level or "?"), c.guild or L.NO_GUILD,
      #profs > 0 and table.concat(profs, ", ") or L.NO_PROF,
      e.source == "guild" and ns.Sync.FormatAge(e.stamp) or UI.FormatTime(c.updated), UI.SourceText(e),
    } }
  end
  return rows
end

-- Tooltip für Zeilen mit fremden Daten: "von <Name>, vor 2 h"
function UI.ShowCharTooltip(owner, d)
  local e = d and d.entry
  if not (e and GameTooltip) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:ClearLines()
  local name = ns.SplitKey(e.key)
  GameTooltip:AddLine(name, 1, 1, 1)
  if e.source == "guild" then
    GameTooltip:AddLine(string.format(L.TIP_SYNC_FROM, tostring(e.from or "?"), ns.Sync.FormatAge(e.got or e.stamp)), 0.7, 0.7, 0.7)
    if ns.Sync.IsOnline(name) then GameTooltip:AddLine(string.format(L.TIP_ONLINE, name), 0.2, 1, 0.2) end
  else
    GameTooltip:AddLine(L.SRC_OWN, 0.7, 0.7, 0.7)
  end
  GameTooltip:Show()
end

-- Statuszeile (Text) für beide Fenster
function UI.SyncStatusText()
  if ns.Sync then return ns.Sync.StatusLine() end
  return ""
end

function UI.ProfRows()
  local rows, icons = {}, UI.ProfIcons()
  for _, prof in ipairs(ns.BuildProfessionIndex()) do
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

function UI.RecipeDetail(g)
  if not g then return L.DETAIL_HINT, "" end
  local lines = { L.DETAIL_CRAFTERS }
  for i, ch in ipairs(g.chars) do
    if i > 6 then lines[#lines + 1] = string.format(L.DETAIL_MORE, #g.chars - 6) break end
    local name, realm = ns.SplitKey(ch.entry.key)
    lines[#lines + 1] = "  " .. UI.CharName(ch.entry, name) .. "  |cff999999" .. realm .. ", " .. g.prof .. " " .. ch.skill .. "/" .. ch.max
      .. (ch.entry.source == "guild" and (", " .. string.format(L.SRC_GUILD, tostring(ch.entry.from or "?")) .. ", " .. ns.Sync.FormatAge(ch.entry.stamp)) or "") .. "|r"
  end
  return g.name .. "  |cff999999(" .. g.prof .. ")|r", table.concat(lines, "\n")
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
  local text = UI.NewFont(child, "GameFontHighlight")
  text:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -4)
  if text.SetWordWrap then pcall(text.SetWordWrap, text, true) end
  if text.SetJustifyV then pcall(text.SetJustifyV, text, "TOP") end
  if text.SetSpacing then pcall(text.SetSpacing, text, 2) end
  tab.empty = UI.NewFont(panel, "GameFontDisable", "CENTER")
  tab.empty:SetPoint("CENTER", panel, "CENTER", 0, 0)
  tab.empty:SetText(L.NO_PATCHNOTES)
  tab.scroll, tab.text, tab.child = scroll, text, child

  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", UI.Guard(function(self, delta)
    local cur = self:GetVerticalScroll()
    local max = self.GetVerticalScrollRange and self:GetVerticalScrollRange() or 0
    if type(cur) ~= "number" then cur = 0 end
    if type(max) ~= "number" then max = 0 end
    self:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40)))
  end))

  -- Breite an das Fenster anpassen (Umbruch), Höhe an den Text (damit gescrollt werden kann)
  function tab.Layout()
    local w = scroll.GetWidth and scroll:GetWidth()
    if type(w) ~= "number" or w < 100 then w = 500 end
    child:SetWidth(w)
    text:SetWidth(w - 12)
    local h = text.GetStringHeight and text:GetStringHeight()
    if type(h) ~= "number" or h <= 0 then
      local _, n = (text:GetText() or ""):gsub("\n", "\n")
      h = (n + 1) * 15
    end
    child:SetHeight(h + 12)
  end

  function tab.Refresh()
    local str = ns.Patchnotes and ns.Patchnotes.Text() or nil
    text:SetText(str or "")
    text:SetShown(str ~= nil)
    scroll:SetShown(str ~= nil)
    tab.empty:SetShown(str == nil)
    tab.Layout()
    if scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
  end
  return tab
end
