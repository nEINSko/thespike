-- The Spike / UI/ModernRecipes.lua
-- Seite "Rezepte" im Stil Modern (0.12.0): links Berufsliste mit "Alle", rechts Suche + Chip "Nur Lücken" + Trefferzahl,
-- Rezeptzeilen 28 px mit kleinem Berufs-Icon und "Wer kann es", Detailkarte unten.
-- Daten: UI.RecipeHits (Beruf-Filter UND Suchtext, auch im Modus Lücken), gemeinsam mit den anderen Stilen.
local _, ns = ...
ns = ns or {}
local UI, T, W, L = ns.UI, ns.Theme, ns.W, ns.L

local ROW_H, DETAIL_H = 28, 92

function UI.BuildModernRecipes(p)
  local tab = { gaps = false, profFilter = "all" }
  local side = UI.ModernSide(p, function(key) tab.profFilter = key tab.Refresh() end)
  side.frame:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  side.frame:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
  tab.side = side

  local main = CreateFrame("Frame", nil, p)
  main:SetPoint("TOPLEFT", side.frame, "TOPRIGHT", 12, 0)
  main:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)

  -- Kopfzeile: Suche, Chip, Trefferzahl
  local bar = CreateFrame("Frame", nil, main)
  bar:SetHeight(30)
  bar:SetPoint("TOPLEFT", main, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", main, "TOPRIGHT", 0, 0)
  tab.search = W.Search(bar, 260, function() if not tab.busy then tab.Refresh(true) end end)
  tab.search.SetHint(L.SEARCH_HINT)
  tab.search:SetPoint("LEFT", bar, "LEFT", 0, 0)
  tab.edit = tab.search.edit
  tab.gapChip = W.Chip(bar, 96, "neutral", function()
    tab.gaps = not tab.gaps
    tab.gapChip.SetKind(tab.gaps and "accent" or "neutral", tab.gaps and "accent" or "text")
    tab.Refresh()
  end)
  tab.gapChip.text:SetText(L.GAPS_CHECK)
  tab.gapChip:SetPoint("LEFT", tab.search, "RIGHT", 12, 0)
  tab.gapChip.SetKind("neutral", "text")
  tab.gapCheck = tab.gapChip
  tab.count = T.NewText(bar, 12, "textDim", "RIGHT")
  tab.count:SetPoint("RIGHT", bar, "RIGHT", 0, 0)

  tab.detail = UI.ModernDetail(main)
  tab.detail.frame:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 0, 0)
  tab.detail.frame:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 0)

  local wrap = CreateFrame("Frame", nil, main)
  wrap:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
  wrap:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -8)
  wrap:SetPoint("BOTTOMLEFT", tab.detail.frame, "TOPLEFT", 0, 8)
  wrap.bg = wrap:CreateTexture(nil, "BACKGROUND")
  wrap.bg:SetAllPoints(wrap)
  T.Fill(wrap.bg, "panel")
  wrap.border = T.Border(wrap, "border")
  tab.list = UI.ModernList(wrap, { rowH = ROW_H, top = 0, bottom = 0, columns = {
    { weight = 3, min = 130, title = L.COL_RECIPE },
    { weight = 3, min = 130, title = L.COL_CRAFTERS },
  }, onClick = function(d) tab.current = d.recipe tab.detail.Set(d.recipe) end })
  tab.recipeList = tab.list
  tab.empty = T.NewText(wrap, 13, "textMuted", "CENTER")
  tab.empty:SetPoint("CENTER", wrap, "CENTER", 0, -10)
  tab.empty:Hide()
  tab.note = T.NewText(wrap, 12, "textMuted", "LEFT")
  tab.note:SetPoint("BOTTOMLEFT", wrap, "BOTTOMLEFT", 12, 6)
  tab.note:SetText(L.GAPS_NOTE)
  tab.note:Hide()

  local function Items()
    local items = UI.ModernSortedProfItems()
    local total = #ns.BuildRecipeIndex()
    table.insert(items, 1, { key = "all", label = L.MD_ALL, total = total, glyph = "book" })
    return items
  end

  function tab.Refresh(keepSelection)
    local items = Items()
    side.SetItems(items)
    local found = false
    for _, it in ipairs(items) do if it.key == tab.profFilter then found = true end end
    if not found then tab.profFilter = "all" end
    side.Select(tab.profFilter)

    local hits, count, emptyText = UI.RecipeHits(tab, tab.search.GetText())
    -- Leerzustand ohne Suche und ohne Beruf: freundlicher Hinweis statt "Keine Treffer"
    if #hits == 0 and not tab.gaps and tab.profFilter == "all" and tab.search.GetText() == "" and #tab.index > 0 then
      emptyText = L.MD_RECIPES_HINT
    end
    local rows = {}
    for _, g in ipairs(hits) do
      local crafters = ns.CrafterList(g)
      local iname = ns.ProfIconName(g.prof)
      rows[#rows + 1] = { payload = g, recipe = g, icon = iname and { file = T.MEDIA .. iname } or nil,
        cols = { g.name, #crafters == 0 and ("|cff" .. T.Hex("danger") .. L.GAPS_CAN_0 .. "|r") or UI.ModernWho(crafters) } }
    end
    local keep = keepSelection and tab.current
    tab.list.selected = nil
    tab.list:SetData(rows, keepSelection)
    if keep then
      for _, g in ipairs(hits) do if g == keep then tab.list.selected = g end end
    end
    if not (keep and tab.list.selected) then tab.current = nil tab.detail.Set(nil) end
    tab.count:SetText(count)
    tab.empty:SetShown(#rows == 0)
    tab.empty:SetText(emptyText)
    tab.note:SetShown(tab.gaps)
  end

  function tab.Layout()
    side.Render()
    tab.list.Layout()
  end
  return tab
end
