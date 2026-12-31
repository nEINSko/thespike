-- The Spike / UI/ModernChar.lua
-- Seite "Mein Charakter" im Stil Modern (0.15.0): Anfragen über das Addon verfolgen. Oben Eingehend/Ausgehend und
-- Status-Filter mit Zählern, darunter die Liste (Name, Rezept, Menge, Zeit, Status), unten die Knöpfe zur markierten Zeile.
-- Daten: Requests.lua. Keine Chatzeile, kein Popup, keine eigenen Events: Zeichnen nur beim Öffnen der Seite und bei
-- Änderungen, solange die Seite sichtbar ist. Klassik-/Blizzard-Stil haben diese Seite nicht.
local _, ns = ...
ns = ns or {}
local UI, T, W, L = ns.UI, ns.Theme, ns.W, ns.L
local Guard = UI.Guard

local ROW_H = 28
local FILTERS = { "all", "open", "accepted", "done", "declined", "expired" }
local FILTER_LABEL = { all = "REQ_F_ALL", open = "REQ_F_OPEN", accepted = "REQ_F_ACCEPTED", done = "REQ_F_DONE",
  declined = "REQ_F_DECLINED", expired = "REQ_F_EXPIRED" }

local function Col(token, s) return "|cff" .. T.Hex(token) .. s .. "|r" end

-- Statustext und Farbe je Eintrag
local function StatusOf(e)
  local s = e.status
  if s == "open" then return e.dir == "in" and L.REQ_ST_OPEN_IN or L.REQ_ST_OPEN, "textDim" end
  if s == "undelivered" then return L.REQ_ST_UNDELIVERED, "warning" end
  if s == "accepted" then return L.REQ_ST_ACCEPTED, "success" end
  if s == "done" then return L.REQ_ST_DONE, "success" end
  if s == "declined" then
    local r = e.reason and L["REQ_REASON_" .. e.reason]
    return L.REQ_ST_DECLINED .. (r and (": " .. r) or ""), "danger"
  end
  return L.REQ_ST_EXPIRED, "textMuted"
end
UI.RequestStatusText = StatusOf

function UI.BuildModernChar(p)
  local R = ns.Requests
  local tab = { dir = "in", filter = "all", sel = nil }

  -- ------------------------------------------------------------ Kopf: Richtung + Filter
  tab.dirSeg = W.Segment(p, {
    { key = "in", label = L.REQ_IN }, { key = "out", label = L.REQ_OUT },
  }, 100, function(key) tab.dir, tab.sel = key, nil tab.Redraw() end)
  tab.dirSeg:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  tab.dirSeg.Select("in")

  tab.clear = W.Button(p, L.REQ_REMOVE_DONE, 150, "default", function()
    if R then R.RemoveDone() end
    tab.sel = nil
    tab.Redraw()
  end)
  tab.clear:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)

  tab.fseg = W.Segment(p, (function()
    local t = {}
    for _, k in ipairs(FILTERS) do t[#t + 1] = { key = k, label = L[FILTER_LABEL[k]] } end
    return t
  end)(), 104, function(key) tab.filter, tab.sel = key, nil tab.Redraw() end)
  tab.fseg:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -36)
  tab.fseg.Select("all")

  tab.counts = T.NewText(p, 12, "textMuted", "LEFT")
  tab.counts:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -72)
  tab.counts:SetPoint("RIGHT", p, "RIGHT", 0, 0)

  -- ------------------------------------------------------------ Liste
  local function Tip(row, d)
    local e = d.payload
    if not e or not GameTooltip then return end
    pcall(function()
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      GameTooltip:ClearLines()
      GameTooltip:AddLine(e.name ~= "" and e.name or "?", 1, 1, 1)
      if #e.items > 0 then
        GameTooltip:AddLine(L.REQ_TIP_ITEMS, 0.74, 0.77, 0.85)
        local ids = {}
        for _, it in ipairs(e.items) do
          local nm = ns.Plan and ns.Plan.Name(it.id)
          GameTooltip:AddLine(it.qty .. "x " .. (nm or ("#" .. it.id)), 0.74, 0.77, 0.85)
          if not nm then ids[#ids + 1] = it.id end
        end
        if #ids > 0 and ns.Plan then pcall(ns.Plan.RequestNames, ids) end -- Namen gedrosselt nachladen
      else
        GameTooltip:AddLine(L.REQ_TIP_NONE, 0.74, 0.77, 0.85)
      end
      if e.note ~= "" then GameTooltip:AddLine(string.format(L.REQ_TIP_NOTE, e.note), 0.74, 0.77, 0.85, true) end
      if e.status == "undelivered" then GameTooltip:AddLine(L.REQ_TIP_UNDELIVERED, 0.95, 0.72, 0.29, true) end
      if e.replyFailed then GameTooltip:AddLine(L.REQ_TIP_REPLYFAIL, 0.95, 0.72, 0.29, true) end
      if e.replyPending then GameTooltip:AddLine(L.REQ_TIP_REPLYPENDING, 0.95, 0.72, 0.29, true) end
      if e.status == "open" or e.status == "accepted" then
        GameTooltip:AddLine(string.format(L.REQ_TIP_DAYS, R.DaysLeft(e)), 0.5, 0.55, 0.65, true)
      end
      GameTooltip:Show()
    end)
  end

  tab.list = UI.ModernList(p, {
    columns = {
      { weight = 3, min = 100, title = L.REQ_COL_NAME },
      { weight = 4, min = 120, title = L.REQ_COL_RECIPE },
      { weight = 1, min = 50, title = L.REQ_COL_QTY, justify = "RIGHT" },
      { weight = 2, min = 80, title = L.REQ_COL_TIME },
      { weight = 3, min = 100, title = L.REQ_COL_STATUS },
    },
    rowH = ROW_H, top = -92, bottom = 48,
    onClick = function(d) tab.sel = d.payload tab.RefreshButtons() end,
    onEnter = Tip,
    fill = function(r, d)
      local e = d.payload
      if not e then return end
      local _, token = StatusOf(e)
      if r.fs[5] then T.Ink(r.fs[5], token) end
      if e.new and r.fs[1] then T.Ink(r.fs[1], "accent") end
    end,
  })

  tab.empty = T.NewText(p, 13, "textMuted", "CENTER")
  tab.empty:SetPoint("CENTER", p, "CENTER", 0, 0)
  tab.empty:SetWidth(520)

  -- ------------------------------------------------------------ Knöpfe zur markierten Zeile
  local bar = CreateFrame("Frame", nil, p)
  bar:SetHeight(32)
  bar:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
  bar:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  tab.bar = bar

  local function Host() return (ns.Modern and ns.Modern.Peek and ns.Modern.Peek()) or p end
  local function Btn(label, w, kind, fn)
    local b = W.Button(bar, label, w, kind, function(self) if tab.sel and R then fn(self, tab.sel) end end)
    return b
  end

  tab.bAccept = Btn(L.REQ_ACCEPT, 96, "primary", function(_, e) R.Respond(e, "accept") tab.Redraw() end)
  tab.bDecline = Btn(L.REQ_DECLINE, 96, "default", function(self, e)
    local items = {}
    for i = 1, 3 do items[i] = { key = i, label = L["REQ_REASON_" .. i] } end
    W.Menu(self, items, nil, function(k) R.Respond(e, "decline", k) tab.Redraw() end)
  end)
  tab.bDone = Btn(L.REQ_DONE, 90, "default", function(_, e)
    if e.dir == "in" then R.Respond(e, "done") else R.SetDone(e) end
    tab.Redraw()
  end)
  tab.bWhisper = Btn(L.REQ_WHISPER, 150, "default", function(_, e)
    -- Bereitet den Flüstertext nur vor (Eingabefeld oder Kopierfenster); sendet nie selbst.
    local c = { name = e.peer, isSelf = false, online = true }
    local g = { id = e.rid, name = e.name ~= "" and e.name or "?", whisperFmt = L.REQ_WHISPER_FMT }
    pcall(ns.RequestCrafter, c, g)
  end)
  tab.bBlock = Btn(L.REQ_BLOCK, 80, "default", function(_, e)
    local peer = e.peer
    W.Confirm(Host(), L.REQ_BLOCK_TITLE, string.format(L.REQ_BLOCK_TEXT, peer), L.REQ_BLOCK, L.MD_CANCEL, function()
      local ok, why = R.Block(peer)
      if not ok then
        -- v0.16.1 (K5): Sperrliste voll: sichtbar melden, nichts verwerfen
        if why == "full" then tab.counts:SetText(L.REQ_BLOCK_FULL) end
        return
      end
      tab.sel = nil
      tab.Redraw()
    end)
  end)
  tab.bRemove = Btn(L.REQ_REMOVE, 90, "default", function(_, e) R.Remove(e) tab.sel = nil tab.Redraw() end)

  function tab.RefreshButtons()
    local e = tab.sel
    if e and not (R and R.Has(e)) then e = nil tab.sel = nil end
    local x = 0
    local function Place(b, show)
      b:SetShown(show and true or false)
      if show then b:ClearAllPoints() b:SetPoint("LEFT", bar, "LEFT", x, 0) x = x + b:GetWidth() + 8 end
    end
    local live = e and (e.status == "open" or e.status == "accepted" or e.status == "undelivered")
    local incoming = e and e.dir == "in"
    Place(tab.bAccept, incoming and e.status == "open")
    Place(tab.bDecline, incoming and (e.status == "open" or e.status == "accepted"))
    Place(tab.bDone, live and (incoming or e.status ~= "expired"))
    Place(tab.bWhisper, incoming)
    Place(tab.bBlock, incoming)
    Place(tab.bRemove, e ~= nil)
  end

  -- ------------------------------------------------------------ Zeichnen
  function tab.Redraw()
    if not R then return end
    local c = R.Counts(tab.dir)
    tab.counts:SetText(string.format(L.REQ_COUNT_LINE, c.open, c.accepted, c.done, c.declined, c.expired))
    for _, k in ipairs(FILTERS) do
      local n = k == "all" and c.all or c[k]
      tab.fseg.SetLabel(k, L[FILTER_LABEL[k]] .. " " .. (n or 0))
    end
    local entries = R.List(tab.dir, tab.filter ~= "all" and tab.filter or nil)
    local rows = {}
    for _, e in ipairs(entries) do
      local status = StatusOf(e)
      rows[#rows + 1] = { payload = e, cols = {
        e.peer, e.name ~= "" and e.name or "?", tostring(e.qty), ns.RelTime(e.at, time and time() or 0), status } }
    end
    tab.list.selected = tab.sel
    tab.list:SetData(rows, true)
    tab.empty:SetShown(#rows == 0)
    if #rows == 0 then tab.empty:SetText(L.REQ_EMPTY .. "\n" .. L.REQ_EMPTY_HINT) end
    tab.clear.SetEnabled(c.done > 0 or (R.Counts("in").done + R.Counts("out").done) > 0) -- v0.16.1 (K4): Punkt, kein Doppelpunkt
    tab.RefreshButtons()
    local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
    if w and w.RefreshNav then w.RefreshNav() end
  end

  function tab.Refresh()
    -- v0.16.2 (K3): Beim Öffnen bleibt die Hervorhebung neuer Einträge stehen; als gesehen gilt erst, wenn die Seite
    -- verlassen oder das Fenster geschlossen wird (Leave / OnHide).
    tab.Redraw()
  end
  function tab.Leave() pcall(W.CloseMenu) if R then pcall(R.MarkSeen) end end
  p:SetScript("OnHide", function() pcall(W.CloseMenu) if R then pcall(R.MarkSeen) end end)

  -- Änderungen von außen (Antwort, neue Anfrage): nur neu zeichnen, solange die Seite sichtbar ist
  local w = ns.Modern and ns.Modern.Peek and ns.Modern.Peek()
  tab.owner = w
  function tab.OnChange() if p:IsVisible() then tab.Redraw() end end

  function tab.Layout()
    tab.list.Layout()
  end
  return tab
end
