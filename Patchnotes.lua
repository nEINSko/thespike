-- The Spike / Patchnotes.lua
-- Patchnotes-Text (aus ns.Changelog, erzeugt aus CHANGELOG.md) und "Neu"-Hinweis nach einem Update.
-- Gespeichert wird nur db.seenVersion (zuletzt gesehene Version) und db.announcedVersion (Chatzeile schon gezeigt).
-- Kaputte oder fehlende Daten führen nie zu einem Fehler: dann gibt es einfach keine Patchnotes.
local _, ns = ...
ns = ns or {}
local L = ns.L or setmetatable({}, { __index = function(_, k) return tostring(k) end })

local P = {}
ns.Patchnotes = P

-- Bereinigte Liste { {version=, date=, items={...}}, ... }; src = ns.Changelog, wenn nicht angegeben.
function P.Entries(src)
  if src == nil then src = ns.Changelog end
  local out = {}
  if type(src) ~= "table" then return out end
  for _, e in ipairs(src) do
    if type(e) == "table" and (type(e.version) == "string" or type(e.version) == "number") then
      local items = {}
      if type(e.items) == "table" then
        for _, it in ipairs(e.items) do
          if type(it) == "string" and it ~= "" then items[#items + 1] = it end
        end
      end
      out[#out + 1] = { version = tostring(e.version), date = type(e.date) == "string" and e.date or nil, items = items }
    end
  end
  return out
end

-- Anzeigetext (mit Farbcodes) oder nil, wenn es keine Patchnotes gibt. Neueste Version zuerst (wie in der Liste).
function P.Text(src)
  local entries = P.Entries(src)
  if #entries == 0 then return nil end
  local parts = {}
  for _, e in ipairs(entries) do
    local head = "|cffffd100" .. string.format(L.PN_VERSION, e.version) .. "|r"
    if e.date then head = head .. "  |cff999999(" .. e.date .. ")|r" end
    local lines = { head }
    for _, it in ipairs(e.items) do lines[#lines + 1] = "   \226\128\162 " .. it end -- U+2022 Aufzählungspunkt
    parts[#parts + 1] = table.concat(lines, "\n")
  end
  return table.concat(parts, "\n\n")
end

-- ---------------------------------------------------------------- Auf-/Zuklappen (nur Sitzung, nie gespeichert)
-- P.open[version] = true/false; nicht gesetzt = Standard (nur die neueste Version, Index 1, ist offen).
-- Die Tabelle lebt nur im Arbeitsspeicher: nach Login/Reload (und damit nach einem Update) gilt wieder der Standard.
P.open = {}

function P.IsOpen(version, index)
  local v = P.open[version]
  if v == nil then return index == 1 end
  return v
end

function P.Toggle(version, index)
  P.open[version] = not P.IsOpen(version, index)
  return P.open[version]
end

function P.SetAll(entries, state)
  P.open = {}
  for _, e in ipairs(entries or P.Entries()) do P.open[e.version] = state and true or false end
end

function P.ResetOpen() P.open = {} end

-- ---------------------------------------------------------------- Neu-Hinweis
local function State()
  local db = ns.DB and ns.DB()
  local v = ns.GetVersion and ns.GetVersion() or "?"
  if type(db) ~= "table" or type(v) ~= "string" or v == "?" or v == "" then return nil end
  return db, v
end

-- Beim Laden: frische Installation (keine DB vorher) merkt sich die Version still, ohne Hinweis.
function P.Check(fresh)
  local db, v = State()
  if not db then return end
  if fresh and db.seenVersion == nil then db.seenVersion = v end
end

-- true, solange die installierte Version noch nicht als gesehen gilt (Update).
function P.Pending()
  local db, v = State()
  return db ~= nil and db.seenVersion ~= v
end

-- Patchnotes wurden angeschaut.
function P.MarkSeen()
  local db, v = State()
  if db then db.seenVersion = v end
end

-- Einmalige Chatzeile nach einem Update (auch im Ruhigen Modus, weil ausdrücklich gewünscht).
function P.Announce()
  local db, v = State()
  if not db or db.seenVersion == v or db.announcedVersion == v then return false end
  db.announcedVersion = v
  ns.Print(string.format(L.PN_UPDATED, v))
  return true
end

-- Beschriftung des Tabs; roter Punkt, solange es Neues gibt.
function P.TabLabel()
  return L.TAB_PATCHNOTES .. (P.Pending() and " |cffff3030\226\128\162|r" or "")
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if ns.loaded then P.Announce() end
end)
