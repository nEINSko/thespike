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
      ns.lastError = tostring(err)
      ns.Print("|cffff4444" .. string.format(L.UI_ERROR, tostring(err)) .. "|r")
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
    rows[#rows + 1] = { payload = e.key, icon = atlas and { atlas = atlas } or nil, cols = {
      UI.ClassColored(c.class, name), realm, UI.ClassColored(c.class, UI.ClassName(c.class)),
      tostring(c.level or "?"), c.guild or L.NO_GUILD,
      #profs > 0 and table.concat(profs, ", ") or L.NO_PROF, UI.FormatTime(c.updated),
    } }
  end
  return rows
end

function UI.ProfRows()
  local rows, icons = {}, UI.ProfIcons()
  for _, prof in ipairs(ns.BuildProfessionIndex()) do
    rows[#rows + 1] = { header = true, icon = icons[prof.name] and { file = icons[prof.name] } or nil,
      cols = { "|cffffd100" .. prof.name .. "|r  (" .. #prof.list .. ")", "", "", "" } }
    for _, item in ipairs(prof.list) do
      local name, realm = ns.SplitKey(item.entry.key)
      rows[#rows + 1] = { cols = {
        "   " .. UI.ClassColored(item.entry.c.class, name), realm,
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
    for _, ch in ipairs(g.chars) do names[#names + 1] = UI.ClassColored(ch.entry.c.class, (ns.SplitKey(ch.entry.key))) end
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
    lines[#lines + 1] = "  " .. UI.ClassColored(ch.entry.c.class, name) .. "  |cff999999" .. realm .. ", " .. g.prof .. " " .. ch.skill .. "/" .. ch.max .. "|r"
  end
  return g.name .. "  |cff999999(" .. g.prof .. ")|r", table.concat(lines, "\n")
end
