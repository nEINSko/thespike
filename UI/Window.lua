-- The Spike / UI/Window.lua
-- Wählt den Fensterstil (Blizzard oder Einfach) und stellt die öffentliche Fenster-API bereit.
-- Blizzard ist Standard, wenn alle Templates da sind. Fehler beim Bau -> einfacher Stil,
-- eine Chatzeile pro Session.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local STYLES = { blizzard = true, modern = true, flat = true }
local warned = {}
local function WarnOnce(key, msg)
  if warned[key] then return end
  warned[key] = true
  ns.Notice("|cffffaa33" .. msg .. "|r", "WARN")
end
local function FailOnce(key, msg)
  if warned[key] then return end
  warned[key] = true
  ns.ErrorNotice(msg)
end

-- Gewählter Stil laut Einstellung (Standard seit 0.11.2: modern; ausdrücklich gespeicherte Werte bleiben).
function ns.GetStyle()
  local s = ns.Settings().style
  return STYLES[s] and s or "modern"
end

-- Tatsächlich genutzter Stil. Fällt Modern aus: Spiel-Stil, dann Einfach.
function ns.ActiveStyle()
  local st = ns.GetStyle()
  if st == "modern" then
    if not ns.modernFailed and ns.Modern then return "modern" end
    st = "blizzard"
  end
  if st == "blizzard" and not ns.blizzFailed and ns.BlizzAvailable and ns.BlizzAvailable() then
    return "blizzard"
  end
  return "flat"
end

local function Backend(style)
  if style == "blizzard" then return ns.Blizz end
  if style == "modern" then return ns.Modern end
  return ns.Flat
end

local function Active()
  local style = ns.ActiveStyle()
  if style == "flat" and ns.GetStyle() == "blizzard" and not ns.blizzFailed then
    local miss = ns.BlizzMissing and ns.BlizzMissing() or "UI/BlizzWindow.lua"
    if miss then WarnOnce("unavail", string.format(L.STYLE_UNAVAIL, tostring(miss))) end
  end
  return style
end

-- Fenster des aktiven Stils (oder nil). Bei Fehler im Blizzard-Bau: einfacher Stil.
function ns.GetWindow()
  local style = Active()
  if style == "blizzard" then
    local f, err = ns.Blizz.Get()
    if f then return f end
    ns.blizzFailed = true
    ns.blizzError = tostring(err)
    ns.lastError = tostring(err)
    FailOnce("fail", string.format(L.STYLE_FALLBACK, tostring(err)))
  end
  if style == "modern" then
    local f = ns.Modern.Get()
    if f then return f end
    ns.modernFailed = true
  end
  return ns.Flat.Get()
end

-- ShowWindow([tabKey], [suchtext]); true, wenn ein Fenster offen ist.
function ns.ShowWindow(tabKey, search)
  -- Patchnotes nur dann zuerst zeigen, wenn der Nutzer "Patchnotes nach Update zeigen" ausdrücklich eingeschaltet hat.
  -- Sonst öffnet das Fenster im Tab Gilde; ungelesene Patchnotes zeigt der Punkt am Eintrag/Tab.
  if tabKey == nil and ns.ShowPatchnotesOnUpdate() and ns.Patchnotes and ns.Patchnotes.Pending() then tabKey = "patchnotes" end
  local style = Active()
  if style == "blizzard" then
    local ok, res, err = pcall(ns.Blizz.Show, tabKey, search)
    if ok and res then
      if ns.Flat.Peek() and ns.Flat.Peek():IsShown() then ns.Flat.Peek():Hide() end
      return true
    end
    ns.blizzFailed = true
    ns.blizzError = tostring(ok and err or res)
    ns.lastError = tostring(ok and err or res)
    FailOnce("fail", string.format(L.STYLE_FALLBACK, tostring(ok and err or res)))
    local bw = ns.Blizz.Peek()
    if bw and bw:IsShown() then bw:Hide() end
  end
  if style == "modern" then
    local ok, res = pcall(ns.Modern.Show, tabKey, search)
    if ok and res then
      if ns.Flat.Peek() and ns.Flat.Peek():IsShown() then ns.Flat.Peek():Hide() end
      return true
    end
    ns.modernFailed = true
    ns.lastError = tostring(res)
    FailOnce("failm", string.format(L.STYLE_FALLBACK, tostring(res)))
    local mw = ns.Modern.Peek()
    if mw and mw:IsShown() then mw:Hide() end
  end
  return ns.Flat.Show(tabKey, search)
end

function ns.ToggleWindow()
  local style = Active()
  local w = Backend(style).Peek()
  if w and w:IsShown() then w:Hide() return end
  ns.ShowWindow()
end

function ns.RefreshWindow()
  if ns.Blizz and ns.Blizz.Refresh then ns.Blizz.Refresh() end
  if ns.Modern and ns.Modern.Refresh then ns.Modern.Refresh() end
  ns.Flat.Refresh()
end

-- Stil setzen und speichern; offenes Fenster wird im neuen Stil auf demselben Tab geöffnet.
function ns.SetStyle(style)
  if not STYLES[style] then return false end
  local tab
  for _, w in ipairs({ ns.Blizz.Peek() or false, ns.Modern.Peek() or false, ns.Flat.Peek() or false }) do
    if w and w:IsShown() then tab = w.activeKey end
  end
  if tab ~= "chars" and tab ~= "profs" and tab ~= "recipes" and tab ~= "patchnotes" and not ((tab == "plan" or tab == "char" or tab == "settings") and style == "modern") then
    tab = "chars" -- 0.13.1: Seite gibt es im neuen Stil nicht (Einkaufsliste/Mein Charakter nur Modern, Einstellungen sind keine Seite)
  end
  ns.Settings().style = style
  if style == "blizzard" then ns.blizzFailed = nil end
  if style == "modern" then ns.modernFailed = nil end
  if ns.Requests and ns.Requests.Announce then pcall(ns.Requests.Announce) end -- v0.16.1 (W3): REQ-Flag hängt am Stil; gedrosselt (W6)
  ns.Print(string.format(L.STYLE_SET, style == "blizzard" and L.STYLE_NAME_BLIZZ or (style == "modern" and L.STYLE_NAME_MODERN or L.STYLE_NAME_FLAT)))
  local wasOpen = false
  for _, w in ipairs({ ns.Blizz.Peek() or false, ns.Modern.Peek() or false, ns.Flat.Peek() or false }) do
    if w and w:IsShown() then wasOpen = true w:Hide() end
  end
  if wasOpen then ns.ShowWindow(tab) end
  return true
end

-- Fenster-Skalierung (80-130 %) auf offene und künftige Fenster anwenden.
function ns.ApplyScale()
  local sc = ns.GetScale()
  for _, w in ipairs({ ns.Blizz and ns.Blizz.Peek() or false, ns.Modern and ns.Modern.Peek() or false, ns.Flat and ns.Flat.Peek() or false }) do
    if w and w.SetScale then pcall(w.SetScale, w, sc) end
  end
end

function ns.ResetWindowPlace()
  local s = ns.Settings()
  s.window = nil
  if ns.Blizz and ns.Blizz.ResetPlace then ns.Blizz.ResetPlace() end
  if ns.Modern then ns.Modern.ResetPlace() end
  local fw = ns.Flat.Peek()
  if fw then fw:ClearAllPoints() fw:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
  ns.Print(L.RESET_WIN)
end
