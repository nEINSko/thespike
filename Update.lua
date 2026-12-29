-- The Spike / Update.lua
-- Update-Hinweis über den Gildensync. Ein Addon hat keinen Netzzugriff: bekannt wird eine neuere Version nur,
-- wenn ein Gildenmitglied mit dieser Version online war und sein Hello (H:<proto>:<version>) bei uns ankam.
-- Gemerkt wird nur die höchste plausible Version als "X.Y.Z" (nie Code, nie Links aus Nachrichten).
-- db.update = { ver = "X.Y.Z", from = <Name>, at = <unix>, dismissed = "X.Y.Z" }
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local U = {}
ns.Update = U

local MAX_MAJOR, MAX_PART = 99, 999
local announced = {} -- nur Sitzung: je Version höchstens eine Chatzeile

-- "v0.10.0", "0.8.0-beta" -> { 0, 10, 0 }; alles andere (auch zu große Zahlen) -> nil
function U.Parse(v)
  if type(v) ~= "string" or #v > 16 then return nil end
  v = v:gsub("^[vV]", "")
  local a, b, c, rest = v:match("^(%d+)%.(%d+)%.(%d+)(.*)$")
  if not a or #a > 3 or #b > 4 or #c > 4 then return nil end
  if rest ~= "" and not rest:match("^[%-_%+][%w%.%-_%+]*$") then return nil end
  a, b, c = tonumber(a), tonumber(b), tonumber(c)
  if a > MAX_MAJOR or b > MAX_PART or c > MAX_PART then return nil end
  return { a, b, c }
end

-- >0: a neuer als b, 0 gleich, <0 älter; nil bei ungültiger Eingabe
function U.Compare(a, b)
  local pa, pb = U.Parse(a), U.Parse(b)
  if not (pa and pb) then return nil end
  for i = 1, 3 do
    if pa[i] ~= pb[i] then return pa[i] > pb[i] and 1 or -1 end
  end
  return 0
end

local function Norm(v)
  local p = U.Parse(v)
  return p and (p[1] .. "." .. p[2] .. "." .. p[3]) or nil
end

local function Own()
  return Norm(ns.GetVersion and ns.GetVersion() or nil)
end

local function Rec()
  local db = ns.DB and ns.DB()
  if type(db) ~= "table" then return nil, nil end
  return db.update, db
end

-- Gespeicherten Stand prüfen: kaputt oder eigene Version inzwischen gleich/höher -> verwerfen.
function U.Validate()
  local r, db = Rec()
  if not db or r == nil then return end
  local own = Own()
  local ver = type(r) == "table" and Norm(r.ver) or nil
  if not ver or (own and U.Compare(ver, own) <= 0) then db.update = nil return end
  r.ver = ver
  if type(r.from) ~= "string" then r.from = nil end
  if type(r.at) ~= "number" then r.at = nil end
  if r.dismissed ~= nil then r.dismissed = Norm(r.dismissed) end
end

-- Höchste gesehene (noch neuere) Version oder nil
function U.Highest()
  U.Validate()
  local r = Rec()
  return r and r.ver or nil
end

function U.Info()
  U.Validate()
  local r = Rec()
  if not r then return nil end
  return r.ver, r.from, r.at
end

-- Banner/Punkt sichtbar: neuere Version da und noch nicht "Verstanden" für genau diese (oder eine höhere)
function U.Pending()
  local ver = U.Highest()
  if not ver then return false end
  local r = Rec()
  return not (r.dismissed and U.Compare(r.dismissed, ver) >= 0)
end

function U.ChatEnabled()
  return ns.Settings().updateChat ~= false
end

function U.SetChat(on)
  ns.Settings().updateChat = on and true or false
end

local function Changed()
  if ns.RefreshUpdateUI then pcall(ns.RefreshUpdateUI) end
end

-- Genau eine Chatzeile pro Version und Sitzung (bewusste Ausnahme vom Ruhigen Modus, abschaltbar).
function U.Announce()
  local ver = U.Highest()
  if not ver or announced[ver] or not U.Pending() then return false end
  announced[ver] = true
  if not U.ChatEnabled() then return false end
  ns.Print(string.format(L.UPD_CHAT, ver))
  return true
end

function U.Dismiss()
  local ver = U.Highest()
  local r = Rec()
  if ver and r then r.dismissed = ver end
  Changed()
end

local function CleanName(s)
  s = tostring(s or ""):gsub("|", ""):gsub("%c", ""):gsub("%-.*$", "")
  return s:sub(1, 32)
end

-- Aufruf aus dem Gildensync für ein geprüftes Hello eines Mitglieds. Gibt true zurück, wenn neu gemerkt.
function U.Seen(sender, version)
  local _, db = Rec()
  if not db or type(sender) ~= "string" or sender == "" then return false end
  if ns.IsSelfName and ns.IsSelfName(sender) then return false end
  local ver, own = Norm(version), Own()
  if not ver or not own or U.Compare(ver, own) <= 0 then return false end
  U.Validate()
  local r = db.update
  if r and U.Compare(ver, r.ver) <= 0 then return false end
  local keep = r and r.dismissed
  db.update = { ver = ver, from = CleanName(sender), at = time and time() or 0, dismissed = keep }
  if ns.Log then ns.Log("INFO", "Update: neuere Version " .. ver .. " gesehen bei " .. db.update.from) end
  Changed()
  if ns.loaded then U.Announce() end
  return true
end

-- Zeile für /spike debug und Debug-Log
function U.Line()
  local own = tostring(ns.GetVersion and ns.GetVersion() or "?")
  local ver, from, at = U.Info()
  local when = "-"
  if at and date then
    local ok, s = pcall(date, "%d.%m.%y %H:%M", at)
    if ok then when = s end
  end
  return "Update: eigene " .. own .. " | höchste gesehene " .. (ver or "keine")
    .. " | von " .. (from or "-") .. " | am " .. when
    .. " | Banner: " .. (U.Pending() and "an" or "aus") .. " | Chat: " .. (U.ChatEnabled() and "an" or "aus")
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if not ns.loaded then return end
  U.Validate()
  Changed()
  U.Announce()
end)
