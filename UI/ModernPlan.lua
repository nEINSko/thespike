-- The Spike / UI/ModernPlan.lua
-- Seite "Einkaufsliste" im Stil Modern (0.13.0). Links: Rezept suchen und hinzufügen, darunter die Rezepte der Liste
-- (Menge -/+/tippen, entfernen). Rechts: zusammengerechnete Zutaten mit Taschen, Bank und "Fehlt", oben Bank-Schalter,
-- "Als Text" und "Liste leeren". Daten und Ereignisse: Plan.lua (Ereignisse nur, solange diese Seite sichtbar ist).
-- Farben nur über ns.Theme, Bausteine über ns.W. Klassik-/Blizzard-Stil haben diese Seite nicht.
local _, ns = ...
ns = ns or {}
local UI, T, W, L = ns.UI, ns.Theme, ns.W, ns.L
local Guard = UI.Guard

-- 0.13.1: Fenster 920 px, Inhalt 688 px. Links 260, Abstand 12, rechts 416; die Zutatenspalten (Mindestbreiten) passen
-- zusammen mit Icon-Rand (24 + 16) in die rechte Spalte: 328 + 40 <= 416.
local LEFT_W, ROW_H, PLAN_ROW_H, MAX_HITS, BAR_H = 260, 28, 40, 60, 40
local ITEM_COLS = { 110, 56, 56, 50, 56 } -- Mindestbreiten: Zutat, Benötigt, Taschen, Bank, Fehlt
UI.ModernPlanMetrics = { leftW = LEFT_W, gap = 12, itemMins = ITEM_COLS }
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t"
local function Col(token, s) return "|cff" .. T.Hex(token) .. s .. "|r" end

-- Alle bekannten Rezepte (Chars + Gilde + Katalog, auch ungelernte). Die Trefferliste wird nach Name sortiert,
-- BEVOR sie auf MAX_HITS gekürzt wird (BuildGapList sortiert selbst nach Zahl der Könner).
local function AllRecipes()
  local ok, list = pcall(ns.BuildGapList, 1e9)
  if ok and type(list) == "table" then return list end
  local ok2, idx = pcall(ns.BuildRecipeIndex)
  return ok2 and idx or {}
end

function UI.BuildModernPlan(p)
  local tab = { search = nil, offset = 0, prows = {} }
  local Plan = ns.Plan

  -- ------------------------------------------------------------ Listenleiste (0.14.0): aktive Liste wählen, Neu/Umbenennen/Duplizieren/Löschen
  local lbar = CreateFrame("Frame", nil, p)
  lbar:SetHeight(BAR_H - 10)
  lbar:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  lbar:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
  tab.lbar = lbar

  local function Host() return (ns.Modern and ns.Modern.Peek and ns.Modern.Peek()) or p end
  local function NavRefresh()
    local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
    if w and w.RefreshNav then w.RefreshNav() end
  end

  -- Eingabefeld im eigenen Fenster (Scrim + Box wie W.Confirm). Kein StaticPopup, keine fremden Frames.
  function tab.Prompt(title, text, default, okLabel, onOk)
    local host = Host()
    local d = host.tsPlanPrompt
    if not d then
      d = CreateFrame("Button", nil, host)
      d:SetAllPoints(host)
      if d.SetFrameStrata then d:SetFrameStrata("FULLSCREEN_DIALOG") end
      d.scrim = d:CreateTexture(nil, "BACKGROUND")
      d.scrim:SetAllPoints(d)
      T.Fill(d.scrim, "scrim")
      d:SetScript("OnClick", function() end)
      d.box = CreateFrame("Frame", nil, d)
      d.box:SetSize(360, 176)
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
      d.field = CreateFrame("Frame", nil, d.box)
      d.field:SetSize(328, 30)
      d.field:SetPoint("TOPLEFT", d.text, "BOTTOMLEFT", 0, -8)
      d.field.bg = d.field:CreateTexture(nil, "BACKGROUND")
      d.field.bg:SetAllPoints(d.field)
      T.Fill(d.field.bg, "bg")
      d.field.border = T.Border(d.field, "accentLine")
      local ok, edit = pcall(CreateFrame, "EditBox", nil, d.field)
      if not ok or not edit then edit = CreateFrame("Frame", nil, d.field) end
      edit:SetPoint("TOPLEFT", d.field, "TOPLEFT", 8, -2)
      edit:SetPoint("BOTTOMRIGHT", d.field, "BOTTOMRIGHT", -8, 2)
      if edit.SetAutoFocus then edit:SetAutoFocus(false) end
      if edit.SetMaxLetters then edit:SetMaxLetters(Plan.MAX_NAME) end
      if edit.SetFont then pcall(edit.SetFont, edit, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 13, "") end
      if edit.SetTextColor then T.Ink(edit, "text") end
      d.edit = edit
      d.err = T.NewText(d.box, 12, "danger", "LEFT")
      d.err:SetPoint("BOTTOMLEFT", d.box, "BOTTOMLEFT", 16, 20)
      d.err:SetWidth(120)
      local function Submit()
        if not d.onOk then return end
        local good = d.onOk(edit:GetText() or "")
        if good == false then d.err:SetText(L.PLAN_NAME_BAD) return end
        d:Hide()
      end
      d.ok = W.Button(d.box, "", 100, "primary", Submit)
      d.ok:SetPoint("BOTTOMRIGHT", d.box, "BOTTOMRIGHT", -16, 16)
      d.cancel = W.Button(d.box, "", 100, "ghost", function() d:Hide() end)
      d.cancel:SetPoint("RIGHT", d.ok, "LEFT", -8, 0)
      edit:SetScript("OnEnterPressed", Guard(Submit))
      edit:SetScript("OnEscapePressed", Guard(function() d:Hide() end))
      d:SetScript("OnHide", function() if edit.ClearFocus then pcall(edit.ClearFocus, edit) end end)
      host.tsPlanPrompt = d
    end
    d.title:SetText(title or "")
    d.text:SetText(text or "")
    d.err:SetText("")
    d.ok.SetLabel(okLabel or "OK")
    d.cancel.SetLabel(L.MD_CANCEL)
    d.onOk = onOk
    d.edit:SetText(default or "")
    d:Show()
    if d.edit.SetFocus then pcall(d.edit.SetFocus, d.edit) end
    if d.edit.HighlightText then pcall(d.edit.HighlightText, d.edit) end
    tab.promptFrame = d
    return d
  end

  -- Auswahl der aktiven Liste (Popup-Menü aus Widgets.lua)
  tab.pick = W.Button(lbar, "", 210, "default", function(self)
    tab.DropFocus()
    local items = {}
    for _, e in ipairs(Plan.Lists()) do items[#items + 1] = { key = e.id, label = e.name .. "  (" .. e.count .. ")" } end
    W.Menu(self, items, Plan.ActiveId(), function(id)
      if Plan.SetActive(id) then tab.offset = 0 tab.Redraw() NavRefresh() end
    end)
  end)
  tab.pick:SetPoint("TOPLEFT", lbar, "TOPLEFT", 0, 0)
  tab.pick.text:Hide()
  tab.pick.label = T.NewText(tab.pick, 13, "text", "LEFT")
  tab.pick.label:SetPoint("LEFT", tab.pick, "LEFT", 10, 0)
  tab.pick.label:SetWidth(166)
  tab.pick.chev = T.Glyph(tab.pick, "chevron-down", 14, "textDim")
  tab.pick.chev:SetPoint("RIGHT", tab.pick, "RIGHT", -8, 0)
  W.Tip(tab.pick, nil, L.PLAN_PICK_TIP)

  tab.bNew = W.Button(lbar, L.PLAN_NEW, 64, "default", function()
    tab.DropFocus()
    if Plan.ListCount() >= Plan.MAX_LISTS then tab.note:SetText(L.PLAN_LISTS_FULL) return end
    tab.Prompt(L.PLAN_NEW_TITLE, L.PLAN_NAME_ASK, "", L.PLAN_CREATE, function(name)
      local ok = Plan.NewList(name)
      if not ok then return false end
      tab.offset = 0 tab.Redraw() NavRefresh()
    end)
  end)
  tab.bNew:SetPoint("LEFT", tab.pick, "RIGHT", 8, 0)
  tab.bRen = W.Button(lbar, L.PLAN_RENAME, 100, "default", function()
    tab.DropFocus()
    tab.Prompt(L.PLAN_REN_TITLE, L.PLAN_NAME_ASK, Plan.ActiveName(), L.PLAN_SAVE, function(name)
      local ok = Plan.Rename(name)
      if not ok then return false end
      tab.Redraw()
    end)
  end)
  tab.bRen:SetPoint("LEFT", tab.bNew, "RIGHT", 6, 0)
  tab.bDup = W.Button(lbar, L.PLAN_DUP, 104, "default", function()
    tab.DropFocus()
    local ok, why = Plan.Duplicate()
    tab.offset = 0 tab.Redraw() NavRefresh()
    if not ok then tab.note:SetText(why == "limit" and L.PLAN_LISTS_FULL or L.PLAN_ADD_FAIL) end
  end)
  tab.bDup:SetPoint("LEFT", tab.bRen, "RIGHT", 6, 0)
  W.Tip(tab.bDup, nil, L.PLAN_DUP_TIP)
  tab.bDel = W.Button(lbar, L.PLAN_DEL, 80, "default", function()
    tab.DropFocus()
    if Plan.ListCount() <= 1 then tab.note:SetText(L.PLAN_DEL_LAST) return end
    W.Confirm(Host(), L.PLAN_DEL_TITLE, string.format(L.PLAN_DEL_ASK, Plan.ActiveName(), Plan.Count()), L.PLAN_DEL, L.MD_CANCEL, function()
      tab.DropFocus()
      Plan.DeleteActive() tab.offset = 0 tab.Redraw() NavRefresh()
    end)
  end)
  tab.bDel:SetPoint("LEFT", tab.bDup, "RIGHT", 6, 0)

  function tab.RenderLists()
    tab.pick.label:SetText(Plan.ActiveName())
    tab.bDel.SetEnabled(Plan.ListCount() > 1)
    tab.bNew.SetEnabled(Plan.ListCount() < Plan.MAX_LISTS)
    tab.bDup.SetEnabled(Plan.ListCount() < Plan.MAX_LISTS)
  end

  -- ------------------------------------------------------------ linke Spalte
  local left = CreateFrame("Frame", nil, p)
  left:SetWidth(LEFT_W)
  left:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -BAR_H)
  left:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
  tab.left = left

  tab.search = W.Search(left, LEFT_W, function(_) if not tab.busy then tab.RenderLeft() end end)
  tab.search.SetHint(L.PLAN_SEARCH)
  tab.search:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  tab.edit = tab.search.edit

  tab.head = T.NewText(left, 12, "textDim", "LEFT")
  tab.head:SetPoint("TOPLEFT", tab.search, "BOTTOMLEFT", 2, -10)
  tab.head:SetPoint("RIGHT", left, "RIGHT", 0, 0)

  local wrap = CreateFrame("Frame", nil, left)
  wrap:SetPoint("TOPLEFT", tab.search, "BOTTOMLEFT", 0, -30)
  wrap:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
  wrap.bg = wrap:CreateTexture(nil, "BACKGROUND")
  wrap.bg:SetAllPoints(wrap)
  T.Fill(wrap.bg, "panel")
  wrap.border = T.Border(wrap, "border")
  tab.wrap = wrap
  if wrap.EnableMouseWheel then wrap:EnableMouseWheel(true) end

  -- Trefferliste (Suche): Klick fügt ein Rezept hinzu
  tab.hits = UI.ModernList(wrap, { rowH = ROW_H, top = 0, bottom = 0, columns = {
    { weight = 3, min = 120, title = L.COL_RECIPE },
    { weight = 2, min = 80, title = L.COL_PROFESSION },
  }, onClick = function(d)
    tab.DropFocus()
    local ok, why = Plan.Add(d.recipe, 1)
    tab.Redraw()
    -- Hinweis NACH dem Neuzeichnen setzen (Redraw überschreibt die Fußzeile); nur im Fenster, keine Chatzeile
    if not ok then tab.note:SetText(why == "full" and L.PLAN_FULL or L.PLAN_ADD_FAIL) end
    local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
    if w and w.RefreshNav then w.RefreshNav() end
  end })

  -- Zeilen der Liste (Pool, Mausrad scrollt)
  local function PlanRow(i)
    local r = tab.prows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, wrap)
    r:SetHeight(PLAN_ROW_H)
    r.name = T.NewText(r, 13, "text", "LEFT")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -5)
    r.name:SetPoint("RIGHT", r, "RIGHT", -130, 0)
    r.sub = T.NewText(r, 11, "textMuted", "LEFT")
    r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
    r.sub:SetPoint("RIGHT", r, "RIGHT", -130, 0)
    r.minus = W.IconButton(r, "minus", 22, function()
      tab.DropFocus()
      if r.id then Plan.SetQty(r.id, Plan.Qty(r.id) - 1) tab.Redraw() end
    end)
    r.minus:SetPoint("RIGHT", r, "RIGHT", -100, 0)
    local ok, edit = pcall(CreateFrame, "EditBox", nil, r)
    if not ok or not edit then edit = CreateFrame("Frame", nil, r) end
    edit:SetSize(34, 22)
    edit:SetPoint("RIGHT", r, "RIGHT", -64, 0)
    if edit.SetAutoFocus then edit:SetAutoFocus(false) end
    if edit.SetMaxLetters then edit:SetMaxLetters(3) end
    if edit.SetNumeric then edit:SetNumeric(true) end
    if edit.SetJustifyH then edit:SetJustifyH("CENTER") end
    if edit.SetFont then pcall(edit.SetFont, edit, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 13, "") end
    if edit.SetTextColor then T.Ink(edit, "text") end
    r.editBg = r:CreateTexture(nil, "BACKGROUND")
    r.editBg:SetPoint("TOPLEFT", edit, "TOPLEFT", -2, 1)
    r.editBg:SetPoint("BOTTOMRIGHT", edit, "BOTTOMRIGHT", 2, -1)
    T.Fill(r.editBg, "bg")
    -- 0.13.1: Beim Fokusgewinn wird die Rezept-ID gemerkt (r.editId). Geschrieben wird nur, wenn die Zeile noch
    -- dasselbe Rezept zeigt; ESC und alles andere (+/-, Entfernen, Scrollen, Zeilenwechsel) verwirft (editId = nil).
    local function Commit(self)
      local id, cur = r.editId, r.id
      r.editId = nil
      if not id then return end -- verworfen (ESC, Zeilenwechsel, +/-) oder Fokus wurde von uns gelöst: nichts schreiben
      if id == cur then
        local q = tonumber(self:GetText() or "")
        if q then Plan.SetQty(id, q) end
      end
      tab.Redraw()
    end
    edit:SetScript("OnEditFocusGained", Guard(function() r.editId = r.id end))
    edit:SetScript("OnEnterPressed", Guard(function(self) Commit(self) if self.ClearFocus then self:ClearFocus() end end))
    edit:SetScript("OnEditFocusLost", Guard(Commit))
    edit:SetScript("OnEscapePressed", Guard(function(self)
      r.editId = nil -- Abbruch: kein Commit
      if self.ClearFocus then self:ClearFocus() end
      tab.Redraw()
    end))
    r.edit = edit
    r.plus = W.IconButton(r, "plus", 22, function()
      tab.DropFocus()
      if r.id then Plan.SetQty(r.id, Plan.Qty(r.id) + 1) tab.Redraw() end
    end)
    r.plus:SetPoint("RIGHT", r, "RIGHT", -34, 0)
    r.del = W.IconButton(r, "close", 22, function()
      tab.DropFocus()
      if r.id then Plan.Remove(r.id) tab.Redraw() end
      local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
      if w and w.RefreshNav then w.RefreshNav() end
    end)
    r.del:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    W.Tip(r.del, nil, L.PLAN_REMOVE_TIP)
    r.line = T.Line(r, false, "border")
    r.line:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 8, 0)
    r.line:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -8, 0)
    r:Hide()
    tab.prows[i] = r
    return r
  end

  local function Visible()
    local h = wrap.GetHeight and wrap:GetHeight() or 300
    if type(h) ~= "number" or h < PLAN_ROW_H then h = 300 end
    return math.max(1, math.floor(h / PLAN_ROW_H))
  end

  -- Fokus aus allen Mengenfeldern lösen, OHNE zu schreiben (editId = nil vor ClearFocus)
  function tab.DropFocus()
    for _, r in ipairs(tab.prows) do
      r.editId = nil
      local e = r.edit
      if e and e.HasFocus and e.ClearFocus and e:HasFocus() then pcall(e.ClearFocus, e) end
    end
  end

  wrap:SetScript("OnMouseWheel", Guard(function(_, d)
    if tab.searching then return end
    tab.DropFocus()
    local n = Plan.Count()
    local maxO = math.max(0, n - Visible())
    tab.offset = math.max(0, math.min(maxO, tab.offset - d))
    tab.RenderLeft()
  end))

  tab.emptyL = T.NewText(wrap, 13, "textMuted", "CENTER")
  tab.emptyL:SetPoint("CENTER", wrap, "CENTER", 0, 0)
  tab.emptyL:SetWidth(LEFT_W - 40)
  if tab.emptyL.SetWordWrap then tab.emptyL:SetWordWrap(true) end

  -- ------------------------------------------------------------ rechte Spalte
  local main = CreateFrame("Frame", nil, p)
  main:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
  main:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)

  local bar = CreateFrame("Frame", nil, main)
  bar:SetHeight(30)
  bar:SetPoint("TOPLEFT", main, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", main, "TOPRIGHT", 0, 0)

  tab.clear = W.Button(bar, L.PLAN_CLEAR, 110, "default", function()
    if Plan.Count() == 0 then return end
    W.Confirm((ns.Modern.Peek and ns.Modern.Peek()) or p, L.PLAN_CLEAR_TITLE, L.PLAN_CLEAR_ASK, L.PLAN_CLEAR, L.MD_CANCEL, function()
      tab.DropFocus()
      Plan.Clear() tab.offset = 0 tab.Redraw()
      local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
      if w and w.RefreshNav then w.RefreshNav() end
    end)
  end)
  tab.clear:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  tab.export = W.Button(bar, L.PLAN_EXPORT, 100, "primary", function()
    local ok, text = pcall(Plan.Export)
    if ok and type(text) == "string" then ns.ShowCopyBox(text, L.PLAN_COPY_HINT)
    else ns.ReportError("Einkaufsliste: Export fehlgeschlagen: " .. tostring(text)) end
  end)
  tab.export:SetPoint("RIGHT", tab.clear, "LEFT", -8, 0)
  W.Tip(tab.export, nil, L.PLAN_EXPORT_TIP)
  tab.bankChip = W.Chip(bar, 120, "neutral", function()
    Plan.SetUseBank(not Plan.UseBank())
    tab.Redraw()
  end)
  tab.bankChip:SetPoint("LEFT", bar, "LEFT", 0, 0)
  W.Tip(tab.bankChip, nil, L.PLAN_BANK_TIP)
  -- Bank-Stand in eigener Zeile unter der Leiste (0.13.1: vorher neben dem Schalter ohne Platz)
  tab.stand = T.NewText(main, 12, "textDim", "LEFT")
  tab.stand:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 2, -4)
  tab.stand:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -4)

  tab.note = T.NewText(main, 12, "textMuted", "LEFT")
  tab.note:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 2, 0)
  tab.note:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 0)

  local iw = CreateFrame("Frame", nil, main)
  iw:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -24)
  iw:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -24)
  iw:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 0, 22)
  iw:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 22)
  iw.bg = iw:CreateTexture(nil, "BACKGROUND")
  iw.bg:SetAllPoints(iw)
  T.Fill(iw.bg, "panel")
  iw.border = T.Border(iw, "border")
  tab.items = UI.ModernList(iw, { rowH = ROW_H, top = 0, bottom = 0, columns = {
    { weight = 4, min = ITEM_COLS[1], title = L.PLAN_COL_ITEM },
    { weight = 1, min = ITEM_COLS[2], title = L.PLAN_COL_NEED, justify = "RIGHT" },
    { weight = 1, min = ITEM_COLS[3], title = L.PLAN_COL_BAGS, justify = "RIGHT" },
    { weight = 1, min = ITEM_COLS[4], title = L.PLAN_COL_BANK, justify = "RIGHT" },
    { weight = 1, min = ITEM_COLS[5], title = L.PLAN_COL_MISSING, justify = "RIGHT" },
  }, onEnter = function(row, d)
    -- Tooltip nur auf der eigenen Zeile (kein Hook): voller Name und Zahlen
    if d.header or not d.tip or not GameTooltip then return end
    pcall(function()
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      GameTooltip:ClearLines()
      GameTooltip:AddLine(d.tip.name, 1, 1, 1)
      GameTooltip:AddLine(string.format(L.PLAN_TIP_NUMS, d.tip.need, d.tip.bags or "?", d.tip.bank or "-", d.tip.missing), 0.74, 0.77, 0.85, true)
      GameTooltip:Show()
    end)
  end, fill = function(r, d)
    if d.header then return end
    if d.done then
      for _, fs in ipairs(r.fs) do T.Ink(fs, "textMuted") end
    else
      T.Ink(r.fs[1], "text")
      T.Ink(r.fs[5], "warning")
    end
  end })
  tab.emptyR = T.NewText(iw, 13, "textMuted", "CENTER")
  tab.emptyR:SetPoint("CENTER", iw, "CENTER", 0, 0)
  tab.emptyR:SetWidth(320)
  if tab.emptyR.SetWordWrap then tab.emptyR:SetWordWrap(true) end

  -- ------------------------------------------------------------ Zeichnen
  function tab.RenderLeft()
    local text = tab.search.GetText()
    local q = text:match("^%s*(.-)%s*$"):lower()
    tab.searching = q ~= ""
    tab.hits.head:SetShown(tab.searching)
    tab.hits.frame:SetShown(tab.searching)
    if tab.searching then
      for _, r in ipairs(tab.prows) do r:Hide() end
      tab.DropFocus()
      local found = {}
      for _, g in ipairs(AllRecipes()) do
        if type(g.lname) == "string" and g.lname:find(q, 1, true) then found[#found + 1] = g end
      end
      table.sort(found, function(a, b) -- nach Name, dann Beruf, dann ID; erst danach auf MAX_HITS kürzen
        if a.lname ~= b.lname then return a.lname < b.lname end
        if tostring(a.prof) ~= tostring(b.prof) then return tostring(a.prof) < tostring(b.prof) end
        return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
      end)
      local rows, n = {}, #found
      for i = 1, math.min(n, MAX_HITS) do
        local g = found[i]
        local iname = ns.ProfIconName and ns.ProfIconName(g.prof)
        local inL = Plan.Qty(g.id)
        rows[i] = { payload = g, recipe = g, icon = iname and { file = T.MEDIA .. iname } or nil,
          cols = { inL > 0 and (g.name .. " " .. Col("success", "x" .. inL)) or g.name, ns.ProfDisplay and ns.ProfDisplay(g.prof) or g.prof } }
      end
      tab.hits:SetData(rows, q == tab.lastQ) -- Trefferliste bleibt beim Neuzeichnen an ihrer Stelle (gleiche Suche)
      tab.lastQ = q
      tab.head:SetText(n > MAX_HITS and string.format(L.PLAN_HITS_MORE, MAX_HITS, n) or string.format(L.PLAN_HITS, n))
      tab.emptyL:SetShown(n == 0)
      tab.emptyL:SetText(L.NO_HITS)
      return
    end
    -- Liste der Rezepte
    local plan = Plan.List()
    local n = #plan
    local vis = Visible()
    local maxO = math.max(0, n - vis)
    if tab.offset > maxO then tab.offset = maxO end
    tab.lastQ = nil
    tab.head:SetText(n >= Plan.MAX_RECIPES and Col("warning", L.PLAN_FULL) or string.format(L.PLAN_LIST_HEAD, n, Plan.MAX_RECIPES))
    tab.emptyL:SetShown(n == 0)
    tab.emptyL:SetText(L.PLAN_EMPTY)
    local bad = {}
    if tab.last then for _, rr in ipairs(tab.last.recipes) do if not rr.ok then bad[rr.entry.id] = rr.err or "?" end end end
    local shown = 0
    for k = 1, vis do
      local e = plan[tab.offset + k]
      local r = PlanRow(k)
      if not e then
        if r.editId then tab.DropFocus() end
        r.id = nil r:Hide()
      else
        shown = shown + 1
        if r.editId and r.editId ~= e.id then -- Zeile zeigt jetzt ein anderes Rezept: Eingabe verwerfen
          r.editId = nil
          if r.edit.HasFocus and r.edit.ClearFocus and r.edit:HasFocus() then pcall(r.edit.ClearFocus, r.edit) end
        end
        r.id = e.id
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -(k - 1) * PLAN_ROW_H)
        r:SetPoint("RIGHT", wrap, "RIGHT", 0, 0)
        r.name:SetText(e.name)
        if bad[e.id] then r.sub:SetText(Col("danger", L.PLAN_UNREADABLE)) else
          r.sub:SetText(ns.ProfDisplay and e.prof ~= "" and ns.ProfDisplay(e.prof) or e.prof) end
        if r.edit.GetText and r.edit:GetText() ~= tostring(e.qty) and not (r.edit.HasFocus and r.edit:HasFocus()) then
          tab.busy = true r.edit:SetText(tostring(e.qty)) tab.busy = false
        end
        r:Show()
      end
    end
    for k = vis + 1, #tab.prows do
      local pr = tab.prows[k]
      if pr.editId then pr.editId = nil if pr.edit.HasFocus and pr.edit:HasFocus() and pr.edit.ClearFocus then pcall(pr.edit.ClearFocus, pr.edit) end end
      pr.id = nil pr:Hide()
    end
    tab.hits.head:Hide()
    tab.hits.frame:Hide()
  end

  function tab.RenderRight()
    local r = tab.last
    local useBank = Plan.UseBank()
    tab.bankChip.text:SetText(useBank and L.PLAN_BANK_ON or L.PLAN_BANK_OFF)
    tab.bankChip.SetKind(useBank and "accent" or "neutral", useBank and "accent" or "text")
    local at = Plan.BankStand()
    if not useBank then tab.stand:SetText("")
    elseif at then tab.stand:SetText(string.format(L.PLAN_BANK_STAND, ns.RelTime(at)))
    else tab.stand:SetText(L.PLAN_BANK_NEVER) end
    local rows = {}
    for _, it in ipairs(r.items) do
      local done = it.missing == 0
      rows[#rows + 1] = { payload = it.id, done = done, tip = it, icon = it.icon and { file = it.icon } or nil,
        cols = { it.name, tostring(it.need), it.bags and tostring(it.bags) or "?",
          (r.hasBank and (it.bank ~= nil and tostring(it.bank) or "?")) or "-",
          done and Col("success", CHECK) or tostring(it.missing) } }
    end
    tab.items.selected = nil
    tab.items:SetData(rows, true)
    if #rows == 0 then
      tab.emptyR:SetText(r.nRecipes == 0 and L.PLAN_EMPTY_R or L.PLAN_ALL_UNREADABLE)
    end
    tab.emptyR:SetShown(#rows == 0)
    local msg = ""
    if r.unreadable > 0 then msg = string.format(L.PLAN_NOTE_UNREAD, r.unreadable)
    elseif r.bagsUnknown then msg = L.PLAN_NOTE_BAGS
    elseif r.namesUnknown > 0 then msg = string.format(L.PLAN_NOTE_NAMES, r.namesUnknown) end
    if useBank and at and msg == "" then msg = L.PLAN_NOTE_BANK end
    tab.note:SetText(msg)
  end

  function tab.Redraw()
    local r = Plan.Compute()
    r.hasBank = Plan.BankData() ~= nil
    tab.last = r
    tab.RenderLists()
    tab.RenderLeft()
    tab.RenderRight()
  end

  -- Ereignis aus Plan.lua (Taschen geändert, Namen geladen, Bank gezählt): nur neu zeichnen
  local function OnPlanEvent() if p:IsShown() then tab.Redraw() end end

  function tab.Refresh()
    Plan.Open(OnPlanEvent)
    tab.Redraw()
  end
  function tab.Leave()
    pcall(tab.DropFocus) pcall(Plan.Close) pcall(W.CloseMenu)
    if tab.promptFrame then pcall(tab.promptFrame.Hide, tab.promptFrame) end
  end

  p:SetScript("OnHide", function() pcall(tab.DropFocus) pcall(Plan.Close) pcall(W.CloseMenu) if tab.promptFrame then pcall(tab.promptFrame.Hide, tab.promptFrame) end end)

  function tab.Layout()
    tab.items.Layout()
    tab.hits.Layout()
  end
  return tab
end
