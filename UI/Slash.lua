-- The Spike / UI/Slash.lua
-- Slash-Befehle /spike und /ts. Spätere Fenster-UI kann ns.Commands erweitern.
local _, ns = ...
ns = ns or {}

ns.Commands = {}
local P = function(m) ns.Print(m) end

local function SortedChars() return ns.GetAllChars() end
local function CountRecipes(c) return ns.CountRecipes(c) end

ns.Commands.status = function()
  local list = SortedChars()
  local c, key = ns.GetChar(false)
  P("v" .. ns.GetVersion() .. " | Chars gespeichert: " .. #list)
  if c then
    P(key .. ": Lvl " .. tostring(c.level) .. " " .. tostring(c.class) .. ", Gilde: " .. tostring(c.guild or "-") .. ", Rezepte: " .. CountRecipes(c))
  else
    P("Aktueller Char noch nicht erfasst.")
  end
  if ns.lastScan then
    P("Letzter Scan: " .. tostring(ns.lastScan.prof) .. " = " .. ns.lastScan.count .. " (" .. tostring(ns.lastScan.source) .. ")" .. (ns.lastScan.note and (" " .. ns.lastScan.note) or ""))
  end
  if ns.lastError then P("Letzter Fehler: " .. ns.lastError) end
end

ns.Commands.chars = function()
  local list = SortedChars()
  if #list == 0 then P("Keine Chars gespeichert.") return end
  for _, e in ipairs(list) do
    local c = e.c
    local profs = {}
    for _, p in ipairs(c.professions or {}) do
      profs[#profs + 1] = p.name .. " " .. (p.skill or 0) .. "/" .. (p.max or 0)
    end
    P(e.key .. " (Lvl " .. tostring(c.level) .. " " .. tostring(c.class) .. "): " .. (#profs > 0 and table.concat(profs, ", ") or "keine Berufe") .. " | Rezepte: " .. CountRecipes(c))
  end
end

ns.Commands.window = function() if ns.ToggleWindow then ns.ToggleWindow() end end

ns.Commands.stil = function(arg)
  arg = (arg or ""):lower()
  if arg == "blizzard" then ns.SetStyle("blizzard")
  elseif arg == "einfach" or arg == "flat" then ns.SetStyle("flat")
  else
    P(ns.L.STYLE_USAGE .. " (aktiv: " .. tostring(ns.ActiveStyle()) .. ", gewählt: " .. tostring(ns.GetStyle()) .. ")")
  end
end
ns.Commands.style = ns.Commands.stil

ns.Commands.reset = function() ns.ResetWindowPlace() end

ns.Commands.minimap = function()
  if ns.ToggleMinimapButton then ns.ToggleMinimapButton() end
end

-- /spike find <x>: Fenster auf Rezepte-Tab mit Suchbegriff. Chat-Ausgabe nur, wenn das Fenster nicht geht.
ns.Commands.find = function(arg)
  arg = (arg or ""):match("^%s*(.-)%s*$")
  if arg == "" then P("Nutzung: /spike find <Rezeptname>") return end
  if ns.ShowWindow and ns.ShowWindow("recipes", arg) then return end
  local needle = arg:lower()
  local hits, total = {}, 0
  for _, e in ipairs(SortedChars()) do
    for profName, recipes in pairs(e.c.recipes or {}) do
      for id, name in pairs(recipes) do
        if type(name) == "string" and name:lower():find(needle, 1, true) then
          hits[name] = hits[name] or {}
          table.insert(hits[name], e.key .. " (" .. profName .. ")")
          total = total + 1
        end
      end
    end
  end
  if total == 0 then P("Nichts gefunden für '" .. arg .. "' (nur lokal gescannte Chars).") return end
  local names = {}
  for name in pairs(hits) do names[#names + 1] = name end
  table.sort(names)
  for i, name in ipairs(names) do
    if i > 15 then P("... " .. (#names - 15) .. " weitere Treffer, Suchbegriff verfeinern.") break end
    P(name .. ": " .. table.concat(hits[name], ", "))
  end
end

ns.Commands.debug = function()
  local checks = {
    "GetProfessions", "GetProfessionInfo", "GetNumSkillLines", "GetSkillLineInfo",
    "C_TradeSkillUI.GetAllRecipeIDs", "C_TradeSkillUI.GetRecipeInfo", "C_TradeSkillUI.GetBaseProfessionInfo",
    "C_TradeSkillUI.IsTradeSkillLinked", "C_TradeSkillUI.IsTradeSkillGuild",
    "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillLine", "GetTradeSkillRecipeLink",
    "IsTradeSkillLinked", "IsTradeSkillGuild",
    "GetNumCrafts", "GetCraftInfo", "GetCraftName", "GetCraftDisplaySkillLine", "GetCraftRecipeLink",
    "C_ChatInfo.SendAddonMessage", "SendAddonMessage", "ChatThrottleLib",
  }
  local okList, missing = {}, {}
  for _, path in ipairs(checks) do
    local v = ns.Resolve(path)
    if v ~= nil then okList[#okList + 1] = path else missing[#missing + 1] = path end
  end
  local build = "?"
  if GetBuildInfo then
    local ok, v, b, _, toc = pcall(GetBuildInfo)
    if ok then build = tostring(v) .. " (" .. tostring(b) .. ", TOC " .. tostring(toc) .. ")" end
  end
  P("Client: " .. build .. " | WOW_PROJECT_ID=" .. tostring(WOW_PROJECT_ID))
  P("|cff00ff00Vorhanden:|r " .. table.concat(okList, ", "))
  P("|cffff4444Fehlt:|r " .. (#missing > 0 and table.concat(missing, ", ") or "-"))
  if ns.unsupportedEvents then P("Nicht registrierbare Events: " .. table.concat(ns.unsupportedEvents, ", ")) end
  if ns.lastSkipped then P("Rezepte ohne Link/ID übersprungen: " .. ns.lastSkipped) end
end

ns.Commands.help = function()
  P(ns.L and ns.L.HELP or "Befehle: /spike | status | chars | find <Rezeptname> | minimap | debug")
end

local function Handler(msg)
  msg = msg or ""
  local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "" then cmd = "window" end
  local fn = ns.Commands[cmd] or ns.Commands.help
  local ok, err = pcall(fn, rest)
  if not ok then P("|cffff4444Fehler:|r " .. tostring(err)) end
end

SLASH_THESPIKE1 = "/spike"
SLASH_THESPIKE2 = "/ts"
SlashCmdList = SlashCmdList or {}
SlashCmdList["THESPIKE"] = Handler
