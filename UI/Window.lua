-- The Spike / UI/Window.lua
-- Wählt den Fensterstil (Blizzard oder Einfach) und stellt die öffentliche Fenster-API bereit.
-- Blizzard ist Standard, wenn alle Templates da sind. Fehler beim Bau -> einfacher Stil,
-- eine Chatzeile pro Session.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local STYLES = { blizzard = true, flat = true }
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

-- Gewählter Stil laut Einstellung (Standard: blizzard).
function ns.GetStyle()
  local s = ns.Settings().style
  return STYLES[s] and s or "blizzard"
end

-- Tatsächlich genutzter Stil.
function ns.ActiveStyle()
  if ns.GetStyle() == "blizzard" and not ns.blizzFailed and ns.BlizzAvailable and ns.BlizzAvailable() then
    return "blizzard"
  end
  return "flat"
end

local function Backend(style) return style == "blizzard" and ns.Blizz or ns.Flat end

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
  return ns.Flat.Get()
end

-- ShowWindow([tabKey], [suchtext]); true, wenn ein Fenster offen ist.
function ns.ShowWindow(tabKey, search)
  -- Nach einem Update zuerst die Patchnotes zeigen (nur wenn kein Tab ausdrücklich gewünscht ist).
  if tabKey == nil and ns.Patchnotes and ns.Patchnotes.Pending() then tabKey = "patchnotes" end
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
  ns.Flat.Refresh()
end

-- Stil setzen und speichern; offenes Fenster wird im neuen Stil auf demselben Tab geöffnet.
function ns.SetStyle(style)
  if not STYLES[style] then return false end
  local tab
  for _, w in ipairs({ ns.Blizz.Peek() or false, ns.Flat.Peek() or false }) do
    if w and w:IsShown() then tab = w.activeKey end
  end
  ns.Settings().style = style
  if style == "blizzard" then ns.blizzFailed = nil end
  ns.Print(string.format(L.STYLE_SET, style == "blizzard" and L.STYLE_NAME_BLIZZ or L.STYLE_NAME_FLAT))
  local wasOpen = false
  for _, w in ipairs({ ns.Blizz.Peek() or false, ns.Flat.Peek() or false }) do
    if w and w:IsShown() then wasOpen = true w:Hide() end
  end
  if wasOpen then ns.ShowWindow(tab) end
  return true
end

-- Fenster-Skalierung (80-130 %) auf offene und künftige Fenster anwenden.
function ns.ApplyScale()
  local sc = ns.GetScale()
  for _, w in ipairs({ ns.Blizz and ns.Blizz.Peek() or false, ns.Flat and ns.Flat.Peek() or false }) do
    if w and w.SetScale then pcall(w.SetScale, w, sc) end
  end
end

function ns.ResetWindowPlace()
  local s = ns.Settings()
  s.window = nil
  if ns.Blizz and ns.Blizz.ResetPlace then ns.Blizz.ResetPlace() end
  local fw = ns.Flat.Peek()
  if fw then fw:ClearAllPoints() fw:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
  ns.Print(L.RESET_WIN)
end
