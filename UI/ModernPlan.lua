-- The Spike / UI/ModernPlan.lua
-- Seite "Einkaufsliste" im Stil Modern (0.13.0). Links: Rezept suchen und hinzufügen, darunter die Rezepte der Liste
-- (Menge -/+/tippen, entfernen). Rechts: zusammengerechnete Zutaten mit Taschen, Bank und "Fehlt", oben Bank-Schalter,
-- "Als Text" und "Liste leeren". Daten und Ereignisse: Plan.lua (Ereignisse nur, solange diese Seite sichtbar ist).
-- Farben nur über ns.Theme, Bausteine über ns.W. Klassik-/Blizzard-Stil haben diese Seite nicht.
local _, ns = ...
ns = ns or {}
local UI, T, W, L = ns.UI, ns.Theme, ns.W, ns.L
local Guard = UI.Guard

local LEFT_W, ROW_H, PLAN_ROW_H, MAX_HITS = 330, 28, 40, 60
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t"
local function Col(token, s) return "|cff" .. T.Hex(token) .. s .. "|r" end

-- Alle bekannten Rezepte (Chars + Gilde + Katalog, auch ungelernte), nach Name sortiert
local function AllRecipes()
  local ok, list = pcall(ns.BuildGapList, 1e9)
  if ok and type(list) == "table" then return list end
  local ok2, idx = pcall(ns.BuildRecipeIndex)
  return ok2 and idx or {}
end

function UI.BuildModernPlan(p)
  local tab = { search = nil, offset = 0, prows = {} }
  local Plan = ns.Plan

  -- ------------------------------------------------------------ linke Spalte
  local left = CreateFrame("Frame", nil, p)
  left:SetWidth(LEFT_W)
  left:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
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
    local ok, why = Plan.Add(d.recipe, 1)
    if not ok then tab.note:SetText(why == "full" and L.PLAN_FULL or L.PLAN_ADD_FAIL) end
    tab.Redraw()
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
    r.minus = W.IconButton(r, "chevron-left", 22, function()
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
    local function Commit(self)
      local id = r.id
      if not id then return end
      local q = tonumber(self:GetText() or "")
      if q then Plan.SetQty(id, q) end
      tab.Redraw()
    end
    edit:SetScript("OnEnterPressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end Commit(self) end))
    edit:SetScript("OnEditFocusLost", Guard(Commit))
    edit:SetScript("OnEscapePressed", Guard(function(self) if self.ClearFocus then self:ClearFocus() end tab.Redraw() end))
    r.edit = edit
    r.plus = W.IconButton(r, "plus", 22, function()
      if r.id then Plan.SetQty(r.id, Plan.Qty(r.id) + 1) tab.Redraw() end
    end)
    r.plus:SetPoint("RIGHT", r, "RIGHT", -34, 0)
    r.del = W.IconButton(r, "close", 22, function()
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

  wrap:SetScript("OnMouseWheel", Guard(function(_, d)
    if tab.searching then return end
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
  tab.stand = T.NewText(bar, 12, "textDim", "LEFT")
  tab.stand:SetPoint("LEFT", tab.bankChip, "RIGHT", 10, 0)
  tab.stand:SetPoint("RIGHT", tab.export, "LEFT", -10, 0)

  tab.note = T.NewText(main, 12, "textMuted", "LEFT")
  tab.note:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 2, 0)
  tab.note:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 0)

  local iw = CreateFrame("Frame", nil, main)
  iw:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
  iw:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -8)
  iw:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 0, 22)
  iw:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 22)
  iw.bg = iw:CreateTexture(nil, "BACKGROUND")
  iw.bg:SetAllPoints(iw)
  T.Fill(iw.bg, "panel")
  iw.border = T.Border(iw, "border")
  tab.items = UI.ModernList(iw, { rowH = ROW_H, top = 0, bottom = 0, columns = {
    { weight = 4, min = 150, title = L.PLAN_COL_ITEM },
    { weight = 1, min = 70, title = L.PLAN_COL_NEED, justify = "RIGHT" },
    { weight = 1, min = 70, title = L.PLAN_COL_BAGS, justify = "RIGHT" },
    { weight = 1, min = 60, title = L.PLAN_COL_BANK, justify = "RIGHT" },
    { weight = 1, min = 70, title = L.PLAN_COL_MISSING, justify = "RIGHT" },
  }, fill = function(r, d)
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
  tab.emptyR:SetWidth(420)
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
      local rows, n = {}, 0
      for _, g in ipairs(AllRecipes()) do
        if type(g.lname) == "string" and g.lname:find(q, 1, true) then
          n = n + 1
          if #rows < MAX_HITS then
            local iname = ns.ProfIconName and ns.ProfIconName(g.prof)
            local inL = Plan.Qty(g.id)
            rows[#rows + 1] = { payload = g, recipe = g, icon = iname and { file = T.MEDIA .. iname } or nil,
              cols = { inL > 0 and (g.name .. " " .. Col("success", "x" .. inL)) or g.name, ns.ProfDisplay and ns.ProfDisplay(g.prof) or g.prof } }
          end
        end
      end
      tab.hits:SetData(rows)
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
    tab.head:SetText(string.format(L.PLAN_LIST_HEAD, n, 100))
    tab.emptyL:SetShown(n == 0)
    tab.emptyL:SetText(L.PLAN_EMPTY)
    local bad = {}
    if tab.last then for _, rr in ipairs(tab.last.recipes) do if not rr.ok then bad[rr.entry.id] = rr.err or "?" end end end
    local shown = 0
    for k = 1, vis do
      local e = plan[tab.offset + k]
      local r = PlanRow(k)
      if not e then r.id = nil r:Hide()
      else
        shown = shown + 1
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
    for k = vis + 1, #tab.prows do tab.prows[k].id = nil tab.prows[k]:Hide() end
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
      rows[#rows + 1] = { payload = it.id, done = done, icon = it.icon and { file = it.icon } or nil,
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
    elseif r.namesUnknown > 0 then msg = string.format(L.PLAN_NOTE_NAMES, r.namesUnknown) end
    if useBank and at and msg == "" then msg = L.PLAN_NOTE_BANK end
    tab.note:SetText(msg)
  end

  function tab.Redraw()
    local r = Plan.Compute()
    r.hasBank = Plan.BankData() ~= nil
    tab.last = r
    tab.RenderLeft()
    tab.RenderRight()
  end

  -- Ereignis aus Plan.lua (Taschen geändert, Namen geladen, Bank gezählt): nur neu zeichnen
  local function OnPlanEvent() if p:IsShown() then tab.Redraw() end end

  function tab.Refresh()
    Plan.Open(OnPlanEvent)
    tab.Redraw()
  end
  function tab.Leave() Plan.Close() end

  p:SetScript("OnHide", function() pcall(Plan.Close) end)

  function tab.Layout()
    tab.items.Layout()
    tab.hits.Layout()
  end
  return tab
end
