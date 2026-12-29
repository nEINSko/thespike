-- The Spike / Scan.lua
-- Berufe (Login) und Rezepte (Berufsfenster). Alles defensiv: Existenzprüfung + pcall.
local _, ns = ...
ns = ns or {}

ns.scanByProf = {}
local warned = {}
local function WarnOnce(key, msg)
  if warned[key] then return end
  warned[key] = true
  ns.Notice("|cffffaa00Hinweis:|r " .. msg, "WARN")
end

local function IsFunc(path) return type(ns.Resolve(path)) == "function" end

-- ---------------------------------------------------------------- Berufe
-- Variante A: GetProfessions/GetProfessionInfo. Variante B: Skill-Liste (Classic).
local function ScanProfessionsA()
  local ok, a, b, c, d, e, f = pcall(GetProfessions)
  if not ok then return nil, tostring(a) end
  local out = {}
  for _, idx in ipairs({ a, b, c, d, e, f }) do
    if idx then
      local ok2, name, icon, skill, max = pcall(GetProfessionInfo, idx)
      if ok2 and name then
        out[#out + 1] = { name = name, skill = skill or 0, max = max or 0, icon = icon }
      end
    end
  end
  return out
end

local function ScanProfessionsB()
  local ok, n = pcall(GetNumSkillLines)
  if not ok or type(n) ~= "number" then return nil, "GetNumSkillLines fehlt/fehlerhaft" end
  local wanted = {}
  if TRADE_SKILLS then wanted[TRADE_SKILLS] = true end
  if SECONDARY_SKILLS then wanted[SECONDARY_SKILLS] = true end
  local out, inSection = {}, false
  for i = 1, n do
    local ok2, name, isHeader, _, rank, _, _, maxRank = pcall(GetSkillLineInfo, i)
    if ok2 and name then
      if isHeader then
        inSection = wanted[name] and true or false
      elseif inSection then
        out[#out + 1] = { name = name, skill = rank or 0, max = maxRank or 0 }
      end
    end
  end
  return out
end

function ns.ScanProfessions()
  local list, err
  if IsFunc("GetProfessions") and IsFunc("GetProfessionInfo") then
    list, err = ScanProfessionsA()
  end
  if (not list or #list == 0) and IsFunc("GetNumSkillLines") and IsFunc("GetSkillLineInfo") then
    list, err = ScanProfessionsB()
  end
  if not list then
    WarnOnce("prof", "Berufe nicht lesbar (" .. tostring(err or "keine Beruf-API") .. "). /spike debug zeigt verfügbare APIs.")
    return false
  end
  local c = ns.GetChar(true)
  if not c then return false end
  c.professions = list
  c.updated = time()
  -- Rezepte von verlernten Berufen entfernen
  local have = {}
  for _, p in ipairs(list) do have[p.name] = true end
  for profName in pairs(c.recipes) do
    if not have[profName] then c.recipes[profName] = nil end
  end
  return true
end

-- ---------------------------------------------------------------- Rezepte
local function RecipeIDFromLink(link)
  if type(link) ~= "string" then return nil end
  local id = link:match("|H%a+:(%d+)")
  return id and tonumber(id) or nil
end

local function IsForeignWindow()
  -- Fremde/verlinkte Berufsfenster oder Gildenberufe nie als eigene Rezepte speichern.
  if C_TradeSkillUI then
    if IsFunc("C_TradeSkillUI.IsTradeSkillLinked") and select(2, ns.Call("C_TradeSkillUI.IsTradeSkillLinked")) then return true end
    if IsFunc("C_TradeSkillUI.IsTradeSkillGuild") and select(2, ns.Call("C_TradeSkillUI.IsTradeSkillGuild")) then return true end
  end
  if IsFunc("IsTradeSkillLinked") and select(2, ns.Call("IsTradeSkillLinked")) then return true end
  if IsFunc("IsTradeSkillGuild") and select(2, ns.Call("IsTradeSkillGuild")) then return true end
  return false
end

-- Name des geöffneten Berufs
local function CurrentTradeSkillName()
  if IsFunc("C_TradeSkillUI.GetBaseProfessionInfo") then
    local ok, info = ns.Call("C_TradeSkillUI.GetBaseProfessionInfo")
    if ok and type(info) == "table" and info.professionName and info.professionName ~= "" then
      return info.professionName
    end
  end
  if IsFunc("GetTradeSkillLine") then
    local ok, name = ns.Call("GetTradeSkillLine")
    if ok and type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then return name end
  end
  return nil
end

local function Store(profName, recipes, count, source)
  local c = ns.GetChar(true)
  if not c then return end
  if count == 0 then
    -- Fenster evtl. noch nicht fertig geladen: vorhandene Daten nicht überschreiben.
    ns.lastScan = { prof = profName, count = 0, source = source, time = time(), note = "leer, ignoriert" }
    ns.scanByProf[profName] = ns.lastScan
    ns.Log("INFO", "Scan " .. profName .. ": 0 Rezepte (" .. source .. "), ignoriert")
    return
  end
  c.recipes[profName] = recipes
  c.updated = time()
  local changed = not ns.lastScan or ns.lastScan.prof ~= profName or ns.lastScan.count ~= count
  ns.lastScan = { prof = profName, count = count, source = source, time = time() }
  ns.scanByProf[profName] = ns.lastScan
  if changed then
    ns.Notice(profName .. ": " .. count .. " Rezepte gespeichert (" .. source .. ").")
  else
    ns.Log("INFO", "Scan " .. profName .. ": " .. count .. " Rezepte (" .. source .. "), unverändert")
  end
end

-- Neue API: C_TradeSkillUI
local function ScanModern()
  if not (C_TradeSkillUI and IsFunc("C_TradeSkillUI.GetAllRecipeIDs") and IsFunc("C_TradeSkillUI.GetRecipeInfo")) then
    return nil, "C_TradeSkillUI.GetAllRecipeIDs/GetRecipeInfo fehlt"
  end
  local ok, ids = ns.Call("C_TradeSkillUI.GetAllRecipeIDs")
  if not ok then return nil, tostring(ids) end
  if type(ids) ~= "table" then return nil, "GetAllRecipeIDs lieferte kein Table" end
  local recipes, count = {}, 0
  for _, id in ipairs(ids) do
    local ok2, info = ns.Call("C_TradeSkillUI.GetRecipeInfo", id)
    if ok2 and type(info) == "table" and info.learned == true and info.name then
      recipes[id] = info.name
      count = count + 1
    end
  end
  return recipes, count
end

-- Alte Classic-API: GetNumTradeSkills/GetTradeSkillInfo
local function ScanClassicTrade()
  if not (IsFunc("GetNumTradeSkills") and IsFunc("GetTradeSkillInfo")) then
    return nil, "GetNumTradeSkills/GetTradeSkillInfo fehlt"
  end
  local ok, n = ns.Call("GetNumTradeSkills")
  if not ok or type(n) ~= "number" then return nil, "GetNumTradeSkills fehlerhaft" end
  local recipes, count, skipped = {}, 0, 0
  for i = 1, n do
    local ok2, name, kind = ns.Call("GetTradeSkillInfo", i)
    if ok2 and name and kind ~= "header" and kind ~= "subheader" then
      local id
      if IsFunc("GetTradeSkillRecipeLink") then
        local _, link = ns.Call("GetTradeSkillRecipeLink", i)
        id = RecipeIDFromLink(link)
      end
      if id then
        recipes[id] = name
        count = count + 1
      else
        skipped = skipped + 1
      end
    end
  end
  if skipped > 0 then ns.lastSkipped = skipped end
  return recipes, count
end

-- Verzauberer: Craft-API
local function ScanCraft()
  if not (IsFunc("GetNumCrafts") and IsFunc("GetCraftInfo")) then
    return nil, "GetNumCrafts/GetCraftInfo fehlt"
  end
  local ok, n = ns.Call("GetNumCrafts")
  if not ok or type(n) ~= "number" then return nil, "GetNumCrafts fehlerhaft" end
  local recipes, count, skipped = {}, 0, 0
  for i = 1, n do
    local ok2, name, _, kind = ns.Call("GetCraftInfo", i)
    if ok2 and name and kind ~= "header" then
      local id
      if IsFunc("GetCraftRecipeLink") then
        local _, link = ns.Call("GetCraftRecipeLink", i)
        id = RecipeIDFromLink(link)
      end
      if id then
        recipes[id] = name
        count = count + 1
      else
        skipped = skipped + 1
      end
    end
  end
  if skipped > 0 then ns.lastSkipped = skipped end
  return recipes, count
end

-- Berufsname auf den bekannten Basis-Berufsnamen abbilden (Unterkategorien/Schreibweise),
-- damit nie pro Kategorie ein eigener Eintrag entsteht.
local function CanonicalProf(name)
  local c = ns.GetChar(false)
  if not c or type(c.professions) ~= "table" then return name end
  local low = name:lower()
  for _, p in ipairs(c.professions) do
    if p.name == name then return name end
  end
  for _, p in ipairs(c.professions) do
    if type(p.name) == "string" and p.name:lower() == low then return p.name end
  end
  -- Unterkategorie, die den Basisnamen enthält (z. B. "Khaz Algar Schneiderei")
  for _, p in ipairs(c.professions) do
    if type(p.name) == "string" and #p.name >= 4 and low:find(p.name:lower(), 1, true) then return p.name end
  end
  return name
end
ns.CanonicalProf = CanonicalProf

-- Rückgabe: Anzahl gespeicherter/gefundener Rezepte (0 = leer/ignoriert), nil bei Fehler/fremdem Fenster.
function ns.ScanTradeSkill(trigger)
  if IsForeignWindow() then return nil end
  local profName = CurrentTradeSkillName()
  if not profName then
    WarnOnce("profname", "Berufsname des offenen Fensters nicht ermittelbar (GetTradeSkillLine/GetBaseProfessionInfo fehlen?).")
    return nil
  end
  profName = CanonicalProf(profName)
  ns.scanTrigger = trigger
  local recipes, count = ScanModern()
  local source = "C_TradeSkillUI"
  if not recipes then
    local modernErr = count
    recipes, count = ScanClassicTrade()
    source = "GetTradeSkillInfo"
    if not recipes then
      WarnOnce("trade", "Keine Rezept-API für Berufsfenster nutzbar. Modern: " .. tostring(modernErr) .. " | Classic: " .. tostring(count))
      return nil
    end
  end
  Store(profName, recipes, count, source)
  if ns.lastScan then ns.lastScan.trigger = trigger end
  return count
end

function ns.ScanCraftWindow()
  if IsForeignWindow() then return end
  local profName
  if IsFunc("GetCraftDisplaySkillLine") then
    local _, n = ns.Call("GetCraftDisplaySkillLine")
    if type(n) == "string" and n ~= "" then profName = n end
  end
  if not profName and IsFunc("GetCraftName") then
    local _, n = ns.Call("GetCraftName")
    if type(n) == "string" and n ~= "" then profName = n end
  end
  if not profName then
    WarnOnce("craftname", "Craft-Fenster: Berufsname nicht ermittelbar.")
    return
  end
  local recipes, count = ScanCraft()
  if not recipes then
    WarnOnce("craft", "Craft-API nicht nutzbar: " .. tostring(count))
    return
  end
  Store(profName, recipes, count, "GetCraftInfo")
end

-- ---------------------------------------------------------------- Scan-Steuerung (Berufsfenster)
-- Moderner Client: Daten sind bei TRADE_SKILL_SHOW oft noch leer, TRADE_SKILL_UPDATE gibt es nicht.
-- Daher: Events bündeln (Debounce) + zeitgesteuerte Wiederholung, solange nichts gefunden wurde.
local DEBOUNCE = 0.2
local RETRY_DELAYS = { 0.3, 1.0, 2.5 }

local win = { open = false, gen = 0, pending = false, gotData = false }
ns.scanState = win

local function After(delay, fn)
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(delay, fn)
  else
    fn() -- kein Timer-API: sofort (Events müssen reichen)
  end
end

local function RunScan(trigger)
  local ok, res = pcall(ns.ScanTradeSkill, trigger)
  if not ok then
    ns.ErrorNotice("Scan: " .. tostring(res))
    return
  end
  if res and res > 0 then win.gotData = true end
end

-- Gebündelt scannen: viele Events in kurzer Zeit = ein Scan.
function ns.RequestScan(trigger)
  if not win.open or win.pending then return end
  win.pending = true
  local gen = win.gen
  After(DEBOUNCE, function()
    win.pending = false
    if win.open and win.gen == gen then RunScan(trigger) end
  end)
end

local function OnWindowShow()
  win.open, win.gotData, win.pending = true, false, false
  win.gen = win.gen + 1
  local gen = win.gen
  ns.RequestScan("TRADE_SKILL_SHOW")
  for i, delay in ipairs(RETRY_DELAYS) do
    After(delay, function()
      -- nur wiederholen, wenn dieses Fenster noch offen ist und noch nichts gefunden wurde
      if win.open and win.gen == gen and not win.gotData then
        win.pending = false
        RunScan("Timer " .. delay .. "s")
      end
    end)
  end
end

local function OnWindowClose()
  win.open, win.pending = false, false
  win.gen = win.gen + 1 -- offene Timer verfallen
end

-- Events (unbekannte Events werden in ns.On abgefangen)
ns.On("TRADE_SKILL_SHOW",  function() if ns.loaded then OnWindowShow() end end)
ns.On("TRADE_SKILL_CLOSE", function() OnWindowClose() end)
ns.On("TRADE_SKILL_LIST_UPDATE",         function() if ns.loaded then ns.RequestScan("TRADE_SKILL_LIST_UPDATE") end end)
ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", function() if ns.loaded then ns.RequestScan("TRADE_SKILL_DATA_SOURCE_CHANGED") end end)
ns.On("NEW_RECIPE_LEARNED",              function() if ns.loaded then ns.RequestScan("NEW_RECIPE_LEARNED") end end)
-- Classic-Client (existiert in Forever nicht, bleibt für andere Clients):
ns.On("TRADE_SKILL_UPDATE", function() if ns.loaded then
  if not win.open then win.open, win.gen = true, win.gen + 1 end
  ns.RequestScan("TRADE_SKILL_UPDATE") end end)
ns.On("CRAFT_SHOW",         function() if ns.loaded then ns.ScanCraftWindow() end end)
ns.On("CRAFT_UPDATE",       function() if ns.loaded then ns.ScanCraftWindow() end end)
