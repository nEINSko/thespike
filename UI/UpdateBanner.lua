-- The Spike / UI/UpdateBanner.lua
-- Dezentes Banner "Neue Version X.Y.Z verfügbar" (beide Fensterstile) mit Knopf "Verstanden".
-- Kein Popup, kein Ton. Zustand kommt aus ns.Update (db.update); hier nur Anzeige.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })
local UI = ns.UI

local banners = {}
local BANNER_H = 20
UI.BANNER_H = BANNER_H

-- opts.setPoints(banner): verankert das Banner; opts.onToggle(shown, height): Platz im Fenster anpassen.
function UI.AttachUpdateBanner(f, opts)
  if opts.modern and ns.W then return UI.AttachModernBanner(f, opts) end
  local b = CreateFrame("Frame", nil, f)
  b:SetHeight(BANNER_H)
  opts.setPoints(b)
  if b.SetFrameLevel and f.GetFrameLevel then b:SetFrameLevel((f:GetFrameLevel() or 1) + 5) end
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(b)
  UI.SetColor(bg, 0.25, 0.2, 0.05, 0.85)
  b.text = UI.NewFont(b, "GameFontHighlightSmall", "LEFT")
  b.text:SetPoint("LEFT", b, "LEFT", 8, 0)
  b.btn = UI.MakeButton(b, L.UPD_OK, 90, 18, function()
    if ns.Update then ns.Update.Dismiss() end
  end)
  b.btn:SetPoint("RIGHT", b, "RIGHT", -4, 0)
  b.text:SetPoint("RIGHT", b.btn, "LEFT", -8, 0)
  b:Hide()
  b.shownFlag = false
  function b.Refresh()
    local pending = ns.Update and ns.Update.Pending() or false
    if pending then b.text:SetText(string.format(L.UPD_BANNER, ns.Update.Highest())) end
    if pending ~= b.shownFlag then
      b.shownFlag = pending
      b:SetShown(pending)
      if opts.onToggle then opts.onToggle(pending, BANNER_H) end
    elseif pending then
      b:Show()
    end
  end
  banners[#banners + 1] = b
  f.updateBanner = b
  b.Refresh()
  return b
end

-- Variante für den Stil Modern: Fläche "control", Haarlinie, Akzent-Knopf (nur Tokens)
function UI.AttachModernBanner(f, opts)
  local T, W = ns.Theme, ns.W
  local h = opts.height or 32
  local b = CreateFrame("Frame", nil, f)
  b:SetHeight(h)
  opts.setPoints(b)
  if b.SetFrameLevel and f.GetFrameLevel then b:SetFrameLevel((f:GetFrameLevel() or 1) + 5) end
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints(b)
  T.Fill(b.bg, "control")
  b.border = T.Border(b, "border")
  b.text = T.NewText(b, 12, "text", "LEFT")
  b.text:SetPoint("LEFT", b, "LEFT", 12, 0)
  b.btn = W.Button(b, L.UPD_OK, 90, "primary", function() if ns.Update then ns.Update.Dismiss() end end)
  b.btn:SetHeight(24)
  b.btn:SetPoint("RIGHT", b, "RIGHT", -4, 0)
  b.text:SetPoint("RIGHT", b.btn, "LEFT", -8, 0)
  b:Hide()
  b.shownFlag = false
  function b.Refresh()
    local pending = ns.Update and ns.Update.Pending() or false
    if pending then b.text:SetText(string.format(L.UPD_BANNER, ns.Update.Highest())) end
    if pending ~= b.shownFlag then
      b.shownFlag = pending
      b:SetShown(pending)
      if opts.onToggle then opts.onToggle(pending, h) end
    elseif pending then
      b:Show()
    end
  end
  banners[#banners + 1] = b
  f.updateBanner = b
  b.Refresh()
  return b
end

-- Minimap-Punkt und alle Banner aktualisieren
function ns.RefreshUpdateUI()
  for _, b in ipairs(banners) do pcall(b.Refresh) end
  if ns.UpdateMinimapDot then pcall(ns.UpdateMinimapDot) end
end
