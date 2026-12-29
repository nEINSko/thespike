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

-- ---------------------------------------------------------------- v0.5.0: Wer kann das / Lücken
-- Könner eines Rezept-Treffers: online zuerst, dann Skill absteigend, dann Name.
-- online = true/false, wenn der Gilden-Roster bekannt ist; nil = unbekannt. Der aktuelle Char zählt als online (self).
function ns.CrafterList(g)
  local out = {}
  if not (g and g.chars) then return out end
  local _, me = ns.GetChar(false)
  local rosterOk = ns.Sync and ns.Sync.RosterReliable and ns.Sync.RosterReliable() or false
  for _, ch in ipairs(g.chars) do
    local e = ch.entry
    local name = ns.SplitKey(e.key)
    local isSelf = (me ~= nil and e.key == me)
    local online
    if isSelf then online = true
    elseif ns.Sync and ns.Sync.OnlineState then online = ns.Sync.OnlineState(name)
    elseif ns.Sync and ns.Sync.IsOnline(name) then online = true
    elseif rosterOk then online = false end
    out[#out + 1] = { entry = e, key = e.key, name = name, skill = ch.skill or 0, max = ch.max or 0,
      online = online, isSelf = isSelf, stamp = e.source == "guild" and e.stamp or e.c.updated, source = e.source }
  end
  table.sort(out, function(a, b)
    local ao, bo = a.online == true, b.online == true
    if ao ~= bo then return ao end
    if a.skill ~= b.skill then return a.skill > b.skill end
    return a.key:lower() < b.key:lower()
  end)
  return out
end

-- Flüstertext. Rezeptlink, wenn die API einen liefert (kein Secret), sonst der Name.
function ns.WhisperText(name, g)
  local L = ns.L
  local label = g.name
  if g.id then
    local ok, link = ns.Call("C_TradeSkillUI.GetRecipeLink", g.id)
    if ok and type(link) == "string" and link ~= "" and not (issecretvalue and issecretvalue(link)) then label = link end
  end
  return string.format(L.WHISPER_TEXT, name, label)
end

-- Anfrage vorbereiten, NIE senden. Rückgabe: "chat" (Eingabefeld vorbefüllt), "copy" (Text in Kopierfeld),
-- "offline" (Char ist offline: Hinweis + Name im Kopierfeld), "self" (eigener Char).
function ns.RequestCrafter(c, g)
  local L = ns.L
  if c.isSelf then return "self" end
  if c.online == false then
    ns.Print(string.format(L.WHISPER_OFFLINE, c.name))
    if ns.ShowCopyBox then ns.ShowCopyBox(c.name, L.COPY_NAME_HINT) end
    return "offline"
  end
  local text = ns.WhisperText(c.name, g)
  local open = ns.Resolve("ChatFrame_OpenChat")
  if type(open) == "function" then
    local ok = pcall(open, "/w " .. c.name .. " " .. text)
    if ok then return "chat" end
  end
  if ns.ShowCopyBox then ns.ShowCopyBox("/w " .. c.name .. " " .. text, L.COPY_TEXT_HINT) end
  return "copy"
end

-- Lücken: Rezepte (Katalog + Gildenwissen), die von höchstens maxCrafters Chars gekonnt werden. 0 zuerst.
-- Rückgabe: Liste wie BuildRecipeIndex (g.gap = true). Katalog-Rezepte ohne Könner haben chars = {}.
function ns.BuildGapList(maxCrafters, index)
  maxCrafters = maxCrafters or 1
  index = index or ns.BuildRecipeIndex()
  local seen, out = {}, {}
  for _, g in ipairs(index) do seen[g.prof .. "\1" .. g.name] = true end
  local db = ns.DB()
  local extra = {}
  if db and type(db.catalog) == "table" then
    for prof, t in pairs(db.catalog) do
      if type(t) == "table" and type(prof) == "string" then
        for id, e in pairs(t) do
          if type(e) == "table" and type(e.name) == "string" then
            local k = prof .. "\1" .. e.name
            if not seen[k] then
              seen[k] = true
              extra[#extra + 1] = { name = e.name, prof = prof, id = id, chars = {}, lname = e.name:lower(), src = e.src }
            end
          end
        end
      end
    end
  end
  for _, g in ipairs(index) do if #g.chars <= maxCrafters then out[#out + 1] = g end end
  for _, g in ipairs(extra) do if maxCrafters >= 0 then out[#out + 1] = g end end
  table.sort(out, function(a, b)
    if #a.chars ~= #b.chars then return #a.chars < #b.chars end
    if a.lname ~= b.lname then return a.lname < b.lname end
    return a.prof < b.prof
  end)
  return out
end
