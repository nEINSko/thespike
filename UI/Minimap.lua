-- The Spike / UI/Minimap.lua
-- Minimap-Button ohne externe Libs. Linksklick = Fenster, Ziehen = verschieben (Winkel in der DB).
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local button

local function UpdatePosition()
  if not button then return end
  local s = ns.Settings().minimap
  local angle = math.rad(s.angle or 215)
  local radius = ((Minimap and Minimap.GetWidth and Minimap:GetWidth()) or 140) / 2 + 5
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate()
  local mx, my = Minimap:GetCenter()
  local cx, cy = GetCursorPosition()
  local scale = (Minimap.GetEffectiveScale and Minimap:GetEffectiveScale()) or 1
  if not (mx and my and cx and cy) then return end
  cx, cy = cx / scale, cy / scale
  local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
  local deg = math.deg(atan2(cy - my, cx - mx))
  ns.Settings().minimap.angle = deg
  UpdatePosition()
end

function ns.UpdateMinimapDot()
  if button and button.updateDot then
    button.updateDot:SetShown(ns.Update and ns.Update.Pending() or false)
  end
end

local ICON_PATH = "Interface\\AddOns\\TheSpike\\Media\\minimap-icon-64"

local function Create()
  if button or not Minimap then return end
  local b = CreateFrame("Button", "TheSpikeMinimapButton", Minimap)
  b:SetSize(31, 31)
  if b.SetFrameStrata then b:SetFrameStrata("MEDIUM") end
  if b.SetFrameLevel then b:SetFrameLevel(8) end
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp") end
  if b.RegisterForDrag then b:RegisterForDrag("LeftButton") end
  if b.SetMovable then b:SetMovable(true) end

  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(22, 22)
  icon:SetPoint("CENTER", b, "CENTER", 0, 0)
  -- Eigenes Logo; lädt es nicht (Fehler oder Datei fehlt), bleibt das alte Buch-Icon.
  local FALLBACK = "Interface\\Icons\\INV_Misc_Book_09"
  local okTex = pcall(icon.SetTexture, icon, ICON_PATH)
  if okTex and icon.GetTexture then
    local okGet, got = pcall(icon.GetTexture, icon)
    if okGet and got == nil then okTex = false end
  end
  if not okTex then icon:SetTexture(FALLBACK) end
  b.icon = icon
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(b)
  hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  if hl.SetBlendMode then hl:SetBlendMode("ADD") end

  b:SetScript("OnClick", function()
    local ok, err = pcall(ns.ToggleWindow)
    if not ok then ns.ErrorNotice(string.format(L.UI_ERROR, tostring(err))) end
  end)
  b:SetScript("OnDragStart", function(self)
    self.dragging = true
    if GameTooltip then GameTooltip:Hide() end
    self:SetScript("OnUpdate", function()
      local ok, err = pcall(OnDragUpdate)
      if not ok then self:SetScript("OnUpdate", nil) self.dragging = false ns.lastError = tostring(err) end
    end)
  end)
  b:SetScript("OnDragStop", function(self)
    self.dragging = false
    self:SetScript("OnUpdate", nil)
  end)
  b:SetScript("OnEnter", function(self)
    if self.dragging or not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine(L.TITLE, 1, 0.82, 0)
    GameTooltip:AddLine(L.TIP_MINIMAP_1, 1, 1, 1)
    GameTooltip:AddLine(L.TIP_MINIMAP_2, 0.7, 0.7, 0.7)
    GameTooltip:AddLine(L.TIP_MINIMAP_3, 0.7, 0.7, 0.7)
    if ns.Update and ns.Update.Pending() then
      GameTooltip:AddLine(string.format(L.UPD_TIP, ns.Update.Highest()), 1, 0.82, 0)
      GameTooltip:AddLine(L.UPD_TIP_2, 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  -- Update-Punkt (klein, rot) oben rechts am Button
  local dot = b:CreateTexture(nil, "OVERLAY", nil, 7)
  dot:SetSize(9, 9)
  dot:SetPoint("TOPRIGHT", b, "TOPRIGHT", -2, -2)
  dot:SetTexture("Interface\\Buttons\\WHITE8X8")
  if dot.SetVertexColor then dot:SetVertexColor(1, 0.19, 0.19, 1) end
  dot:Hide()
  b.updateDot = dot

  button = b
  UpdatePosition()
  ns.UpdateMinimapDot()
  if ns.Settings().minimap.hide then b:Hide() else b:Show() end
end

function ns.SetMinimapButtonShown(show)
  ns.Settings().minimap.hide = not show or nil
  if not button then Create() end
  if button then if show then button:Show() else button:Hide() end end
end

function ns.ToggleMinimapButton()
  local hidden = ns.Settings().minimap.hide
  ns.SetMinimapButtonShown(hidden and true or false)
  ns.Print(hidden and L.MINIMAP_SHOWN or L.MINIMAP_HIDDEN)
end

-- Addon-Compartment (Minimap-Menü "Addons"): globale Funktionen, im TOC eingetragen
-- (## AddonCompartmentFunc / ...OnEnter / ...OnLeave). Fehlt das Feature im Client, werden sie
-- nie aufgerufen. Alles in pcall, nie eine Chatzeile.
function TheSpike_OnAddonCompartmentClick()
  pcall(function() if ns.ToggleWindow then ns.ToggleWindow() end end)
end

function TheSpike_OnAddonCompartmentEnter(_, anchor)
  pcall(function()
    if not GameTooltip or not anchor then return end
    GameTooltip:SetOwner(anchor, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine(L.TITLE .. " " .. tostring(ns.GetVersion()), 1, 0.82, 0)
    GameTooltip:AddLine(L.TIP_COMPARTMENT, 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
end

function TheSpike_OnAddonCompartmentLeave()
  pcall(function() if GameTooltip then GameTooltip:Hide() end end)
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if not ns.loaded or button then return end
  local ok, err = pcall(Create)
  if not ok then
    ns.ErrorNotice(string.format(L.UI_ERROR, tostring(err)))
  end
end)
