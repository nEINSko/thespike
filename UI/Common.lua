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

-- Lücken-Zeilen: "kann: n Chars" (0 rot, 1 gelb) plus Namen der Könner
function UI.GapRows(list)
  local rows, icons = {}, UI.ProfIcons()
  for _, g in ipairs(list) do
    local n = #g.chars
    local names = {}
    for _, ch in ipairs(g.chars) do names[#names + 1] = UI.CharName(ch.entry, (ns.SplitKey(ch.entry.key))) end
    local col = n == 0 and "|cffff4444" or "|cffffd100"
    local txt = col .. string.format(L.GAPS_CAN, n) .. "|r" .. (#names > 0 and ("  " .. table.concat(names, ", ")) or "")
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

-- ---------------------------------------------------------------- Kopierfeld (Fallback fürs Flüstern)
local copyBox
function ns.ShowCopyBox(text, hint)
  if not copyBox then
    local ok, f = pcall(function()
      local fr
      for _, tpl in ipairs({ "BasicFrameTemplateWithInset", "DialogBoxFrame" }) do
        local ok1, x = pcall(CreateFrame, "Frame", "TheSpikeCopyFrame", UIParent, tpl)
        if ok1 and x then fr = x break end
      end
      fr = fr or CreateFrame("Frame", "TheSpikeCopyFrame", UIParent)
      fr:SetSize(460, 90)
      fr:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
      if fr.SetFrameStrata then fr:SetFrameStrata("DIALOG") end
      if fr.EnableMouse then fr:EnableMouse(true) end
      fr.title = fr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      fr.title:SetPoint("TOPLEFT", fr, "TOPLEFT", 14, -8)
      fr.title:SetText(L.COPY_TITLE)
      fr.hint = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fr.hint:SetPoint("TOPLEFT", fr, "TOPLEFT", 14, -26)
      local e = CreateFrame("EditBox", nil, fr)
      e:SetSize(430, 20)
      e:SetPoint("TOPLEFT", fr, "TOPLEFT", 14, -46)
      if e.SetAutoFocus then e:SetAutoFocus(false) end
      if e.SetFontObject and rawget(_G, "ChatFontNormal") then e:SetFontObject(ChatFontNormal) end
      if e.SetMaxLetters then e:SetMaxLetters(0) end
      e:SetScript("OnEscapePressed", UI.Guard(function() fr:Hide() end))
      fr.edit = e
      fr:Hide()
      return fr
    end)
    if not ok then ns.ErrorNotice("Kopierfeld: " .. tostring(f)) return false end
    copyBox = f
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "TheSpikeCopyFrame") end
  end
  copyBox.hint:SetText(hint or "")
  copyBox.edit:SetText(text or "")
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
        GameTooltip:ClearLines()
        GameTooltip:AddLine(L.ASK_TIP, 1, 1, 1)
        GameTooltip:Show()
      end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    tab.askButtons[i] = b
  end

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
  cb:SetScript("OnClick", UI.Guard(function(self)
    tab.gaps = self:GetChecked() and true or false
    tab.Refresh()
  end))
end

-- Knöpfe für den aktuellen Treffer belegen
function UI.SetAskButtons(tab, g, crafters)
  tab.current = g
  for i, b in ipairs(tab.askButtons or {}) do
    local c = crafters and crafters[i]
    b.crafter = c
    if c then
      local label
      if c.isSelf then label = L.ASK_SELF .. ": " .. c.name
      elseif c.online == false then label = c.name .. " (" .. L.ASK_OFFLINE .. ")"
      else label = L.ASK .. ": " .. c.name end
      b:SetText(label)
      if b.SetEnabled then b:SetEnabled(not c.isSelf) end
      b:Show()
    else
      b:Hide()
    end
  end
end

-- Zeilen + Zähler + Leertext des Rezepte-Tabs je nach Modus (normal / nur Lücken)
function UI.RecipeTabData(tab, text)
  tab.index = ns.BuildRecipeIndex()
  local hits
  if tab.gaps then
    hits = ns.SearchRecipes(ns.BuildGapList(1, tab.index), text)
    return UI.GapRows(hits), string.format(L.GAPS_COUNT, #hits), L.GAPS_NONE
  end
  hits = ns.SearchRecipes(tab.index, text)
  return UI.RecipeRows(hits), string.format(L.HITS, #hits), (#tab.index == 0 and L.NO_RECIPES or L.NO_HITS)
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
