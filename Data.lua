-- The Spike / Data.lua
-- Datenquelle für die UI. Die UI liest NUR über diese Funktionen, nie direkt aus db.chars.
-- Ein späteres Sync-Modul kann fremde Chars (z. B. db.guild[...]) in ns.GetAllChars() mit einblenden.
local _, ns = ...
ns = ns or {}

-- Einstellungen (additiv zur DB, DB_VERSION bleibt 1): Fensterposition, Minimap-Button.
function ns.Settings()
  local db = ns.DB()
  if not db then return { minimap = { angle = 215 } } end -- noch nicht geladen: Wegwerf-Tabelle
  db.settings = db.settings or {}
  local s = db.settings
  s.minimap = s.minimap or {}
  if s.minimap.angle == nil then s.minimap.angle = 215 end
  return s
end

-- Liefert Liste { {key=, c=, source=}, ... } sortiert nach Schlüssel ("Realm-Name").
-- source = "own" (eigene Chars, db.chars) oder "guild" (gesyncte Chars von Gildenmitgliedern,
-- db.guild[<Gilde>]; zusätzlich from=<Absender>, stamp=, got=).
function ns.GetAllChars()
  local list = {}
  local db = ns.DB()
  local mine = {}
  if db and type(db.chars) == "table" then
    for key, c in pairs(db.chars) do
      if type(c) == "table" then
        list[#list + 1] = { key = key, c = c, source = "own" }
        mine[key] = true
      end
    end
  end
  if ns.Sync and ns.Sync.GuildEntries then
    local ok, extra = pcall(ns.Sync.GuildEntries)
    if ok and type(extra) == "table" then
      for _, e in ipairs(extra) do
        if not mine[e.key] then list[#list + 1] = e end
      end
    end
  end
  table.sort(list, function(a, b)
    local x, y = a.key:lower(), b.key:lower()
    if x ~= y then return x < y end
    return a.source < b.source
  end)
  return list
end

-- "Realm-Name" -> name, realm (Charname enthält nie einen Bindestrich).
function ns.SplitKey(key)
  local realm, name = tostring(key):match("^(.*)%-([^%-]+)$")
  if not name then return tostring(key), "" end
  return name, realm
end

function ns.CountRecipes(c, profName)
  local n = 0
  if profName then
    for _ in pairs((c.recipes or {})[profName] or {}) do n = n + 1 end
  else
    for _, r in pairs(c.recipes or {}) do for _ in pairs(r) do n = n + 1 end end
  end
  return n
end

local function ProfSkill(c, profName)
  for _, p in ipairs(c.professions or {}) do
    if p.name == profName then return p.skill or 0, p.max or 0 end
  end
  return 0, 0
end

-- Beruf -> Liste der Chars: { {name=, list={ {entry=, skill=, max=}, ... }}, ... } (Berufe alphabetisch, Skill absteigend)
function ns.BuildProfessionIndex()
  local byProf = {}
  for _, e in ipairs(ns.GetAllChars()) do
    for _, p in ipairs(e.c.professions or {}) do
      if p.name then
        byProf[p.name] = byProf[p.name] or {}
        table.insert(byProf[p.name], { entry = e, skill = p.skill or 0, max = p.max or 0 })
      end
    end
  end
  local out = {}
  for name, list in pairs(byProf) do
    table.sort(list, function(a, b)
      if a.skill ~= b.skill then return a.skill > b.skill end
      return a.entry.key:lower() < b.entry.key:lower()
    end)
    out[#out + 1] = { name = name, list = list }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Rezept-Index: { {name=, prof=, id=, chars={ {entry=, skill=, max=} } }, ... } sortiert nach Name.
function ns.BuildRecipeIndex()
  local groups, out = {}, {}
  for _, e in ipairs(ns.GetAllChars()) do
    for profName, recipes in pairs(e.c.recipes or {}) do
      if type(recipes) == "table" then
        local skill, max = ProfSkill(e.c, profName)
        for id, name in pairs(recipes) do
          if type(name) == "string" then
            local gk = profName .. "\1" .. name
            local g = groups[gk]
            if not g then
              g = { name = name, prof = profName, id = id, chars = {}, lname = name:lower() }
              groups[gk] = g
              out[#out + 1] = g
            end
            g.chars[#g.chars + 1] = { entry = e, skill = skill, max = max }
          end
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.lname ~= b.lname then return a.lname < b.lname end
    return a.prof < b.prof
  end)
  return out
end

-- Filtert den Index nach Teilstring (Groß-/Kleinschreibung egal, kein Pattern). Leer = alles.
function ns.SearchRecipes(index, text)
  text = (text or ""):match("^%s*(.-)%s*$"):lower()
  if text == "" then return index end
  local out = {}
  for _, g in ipairs(index) do
    if g.lname:find(text, 1, true) then out[#out + 1] = g end
  end
  return out
end
