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
      local ok2, name, icon, skill, max, _, _, skillLine = pcall(GetProfessionInfo, idx)
      if ok2 and name then
        out[#out + 1] = { name = name, skill = skill or 0, max = max or 0, icon = icon,
          skillLine = type(skillLine) == "number" and skillLine or nil }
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

-- Namensabgleich: Kleinschreibung, ohne Leerzeichen/Sonderzeichen, bekannte Synonyme.
local SYN = {
  kochen = "kochkunst", schneidern = "schneiderei", angelkunst = "angeln",
  schmieden = "schmiedekunst", ingenieurwesen = "ingenieurskunst",
  verzaubern = "verzauberkunst", juwelierskunst = "juwelenschleifen",
}
local function MatchKey(name)
  local k = (tostring(name):lower():gsub("[^%w]", ""))
  return SYN[k] or k
end
ns.MatchKey = MatchKey

local function CountOf(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end

local MISS_NEEDED, MISS_GAP, LOGIN_GRACE = 3, 5, 10

-- Rezepte werden nie auf einen einzelnen Scan hin gelöscht: Ein Beruf muss in 3 Scans
-- nacheinander fehlen (mind. 5 s Abstand, keiner in den ersten 10 s nach dem Login).
-- Gelöschtes wandert vorher in c.recipesBackup (1 Kopie je Beruf).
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
  c.recipes = c.recipes or {}
  if #list == 0 then
    -- leere Liste (z. B. direkt nach dem Login): nichts ändern, nichts zählen
    ns.Log("INFO", "Berufsliste leer, ignoriert")
    return true
  end
  local now = ns.Clock()
  local names, haveKey = {}, {}
  for _, p in ipairs(list) do
    names[#names + 1] = p.name
    haveKey[MatchKey(p.name)] = p.name
  end
  ns.lastProfList = names

  -- bisher bekannte Berufe merken, damit nur echte Berufsnamen je gelöscht werden
  c.profHistory = c.profHistory or {}
  local oldProfs = type(c.professions) == "table" and c.professions or {}
  for _, p in ipairs(oldProfs) do
    if type(p.name) == "string" then c.profHistory[MatchKey(p.name)] = true end
  end
  for k in pairs(haveKey) do c.profHistory[k] = true end

  -- Rezepte unter abweichendem Namen (z. B. "Kochen" statt "Kochkunst") dem Listennamen zuordnen
  local rks = {}
  for rk in pairs(c.recipes) do rks[#rks + 1] = rk end
  for _, rk in ipairs(rks) do
    local target = type(rk) == "string" and haveKey[MatchKey(rk)]
    if target and target ~= rk then
      local mine, other = c.recipes[rk], c.recipes[target]
      if other == nil or CountOf(mine) > CountOf(other) then c.recipes[target] = mine end
      c.recipes[rk] = nil
      ns.Log("INFO", "Rezepte von '" .. rk .. "' dem Beruf '" .. target .. "' zugeordnet")
    end
  end

  -- Sicherung zurückspielen, wenn der Beruf wieder da ist und noch nichts Neues gescannt wurde
  if type(c.recipesBackup) == "table" then
    local bks = {}
    for bk in pairs(c.recipesBackup) do bks[#bks + 1] = bk end
    for _, bk in ipairs(bks) do
      local target = type(bk) == "string" and haveKey[MatchKey(bk)]
      if target then
        if c.recipes[target] == nil then
          c.recipes[target] = c.recipesBackup[bk]
          ns.Log("WARN", "Rezepte von " .. target .. " aus der Sicherung wiederhergestellt (" .. CountOf(c.recipes[target]) .. ")")
        end
        c.recipesBackup[bk] = nil
      end
    end
  end

  -- fehlende Berufe: zählen, erst nach mehreren Scans wirklich entfernen
  ns.missTrack = ns.missTrack or {}
  for k in pairs(ns.missTrack) do if haveKey[k] then ns.missTrack[k] = nil end end
  local missing, order = {}, {}
  local scanKeep, carriedScan = {}, {}
  local function Miss(k)
    if not missing[k] then missing[k] = { recipeKeys = {} } order[#order + 1] = k end
    return missing[k]
  end
  for _, p in ipairs(oldProfs) do
    if type(p.name) == "string" then
      local k = MatchKey(p.name)
      if p.fromScan and not haveKey[k] then
        scanKeep[k] = true
        carriedScan[#carriedScan + 1] = p -- aus dem Rezeptscan ergänzt: bleibt, bis die API ihn selbst liefert
      elseif not haveKey[k] then local m = Miss(k) m.prof = m.prof or p m.name = m.name or p.name end
    end
  end
  for rk in pairs(c.recipes) do
    local k = type(rk) == "string" and MatchKey(rk)
    if k and not haveKey[k] and not scanKeep[k] and c.profHistory[k] then
      local m = Miss(k) m.name = m.name or rk
      m.recipeKeys[#m.recipeKeys + 1] = rk
    end
  end
  local inGrace = ns.enterAt and (now - ns.enterAt) < LOGIN_GRACE
  local carried = {}
  for _, k in ipairs(order) do
    local m = missing[k]
    local t = ns.missTrack[k] or { n = 0 }
    ns.missTrack[k] = t
    if not inGrace and (t.t == nil or now - t.t >= MISS_GAP) then t.n = t.n + 1 t.t = now end
    if t.n >= MISS_NEEDED then
      c.recipesBackup = c.recipesBackup or {}
      local reason = "Beruf in " .. t.n .. " Scans nacheinander nicht in der Berufsliste (Liste: " .. table.concat(names, ", ") .. ")"
      for _, rk in ipairs(m.recipeKeys) do
        local cnt = CountOf(c.recipes[rk])
        ns.Log("WARN", "Lösche Rezepte von " .. rk .. ": " .. cnt .. " Stück. Grund: " .. reason)
        c.recipesBackup[rk] = c.recipes[rk]
        c.recipes[rk] = nil
        ns.lastDelete = { prof = rk, count = cnt, reason = reason, t = now }
      end
      if #m.recipeKeys == 0 then ns.Log("INFO", "Beruf " .. tostring(m.name) .. " entfernt (nicht mehr in der Berufsliste)") end
      c.profHistory[k] = nil
      ns.missTrack[k] = nil
    elseif m.prof then
      carried[#carried + 1] = m.prof -- vorerst behalten
    end
  end
  for _, p in ipairs(carried) do list[#list + 1] = p end
  for _, p in ipairs(carriedScan) do list[#list + 1] = p end
  c.professions = list
  c.updated = time()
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
      return info.professionName, info
    end
  end
  if IsFunc("GetTradeSkillLine") then
    local ok, name = ns.Call("GetTradeSkillLine")
    if ok and type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then return name end
  end
  return nil
end

local function After(delay, fn)
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(delay, fn)
  else
    fn() -- kein Timer-API: sofort (Events müssen reichen)
  end
end

local function Store(profName, recipes, count, source)
  local c = ns.GetChar(true)
  if not c then return end
  if count == 0 then
    -- Fenster evtl. noch nicht fertig geladen: vorhandene Daten nicht überschreiben.
    ns.lastScan = { prof = profName, count = 0, source = source, time = time(), note = "leer, ignoriert" }
    ns.scanByProf[profName] = ns.lastScan
    ns.Log("INFO", "Scan " .. profName .. ": 0 Rezepte (" .. source .. "), ignoriert")
    return false
  end
  -- Deutlich weniger als gespeichert (< 50 % bei >= 4)? Fenster evtl. halb gefüllt:
  -- erst übernehmen, wenn dasselbe Ergebnis mind. 3 s später nochmal kommt.
  local have = CountOf(c.recipes[profName])
  ns.smallPending = ns.smallPending or {}
  if have >= 4 and count < have * 0.5 then
    local pend, now = ns.smallPending[profName], ns.Clock()
    if not (pend and pend.count == count and now - pend.t >= 3) then
      if not (pend and pend.count == count) then ns.smallPending[profName] = { count = count, t = now } end
      ns.lastScan = { prof = profName, count = count, source = source, time = time(), note = "deutlich kleiner als gespeichert (" .. have .. "), wartet auf Bestätigung" }
      ns.scanByProf[profName] = ns.lastScan
      ns.Log("WARN", "Scan " .. profName .. ": nur " .. count .. " statt " .. have .. " Rezepte, behalte alte Daten bis zur Bestätigung")
      -- Nachprüfung per Timer (ohne Timer-API ohne Rekursion: Events müssen reichen)
      if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(3.1, function() if ns.scanState and ns.scanState.open then pcall(ns.ScanTradeSkill, "Prüfung") end end)
      end
      return false
    end
    ns.Log("WARN", "Scan " .. profName .. ": " .. count .. " statt " .. have .. " Rezepte bestätigt, übernommen")
  end
  ns.smallPending[profName] = nil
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
  return true
end

-- Neue API: C_TradeSkillUI
local function ScanModern()
  if not (C_TradeSkillUI and IsFunc("C_TradeSkillUI.GetAllRecipeIDs") and IsFunc("C_TradeSkillUI.GetRecipeInfo")) then
    return nil, "C_TradeSkillUI.GetAllRecipeIDs/GetRecipeInfo fehlt"
  end
  local ok, ids = ns.Call("C_TradeSkillUI.GetAllRecipeIDs")
  if not ok then return nil, tostring(ids) end
  if type(ids) ~= "table" then return nil, "GetAllRecipeIDs lieferte kein Table" end
  local recipes, count, all = {}, 0, {}
  for _, id in ipairs(ids) do
    local ok2, info = ns.Call("C_TradeSkillUI.GetRecipeInfo", id)
    if ok2 and type(info) == "table" then
      all[#all + 1] = { id = id, info = info }
      if info.learned == true and info.name then
        recipes[id] = info.name
        count = count + 1
      end
    end
  end
  return recipes, count, all
end

-- ---------------------------------------------------------------- Katalog + Herkunft (v0.5.0)
-- db.catalog[Beruf][id] = { name, src = sourceType, cat = categoryID, t = Zähler }: ALLE Rezepte des
-- geöffneten Berufs (auch ungelernte). Nur lokal, wird nie per Sync gesendet. Max. CATALOG_MAX Einträge.
local CATALOG_MAX, CHUNK, CHUNK_MIN = 3000, 100, 300
local catRun, catSig = {}, {}
ns.CATALOG_MAX = CATALOG_MAX
ns.srcStats, ns.srcText = {}, {}

local function SafeNum(v)
  if type(v) ~= "number" then return nil end
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

local function SafeName(v)
  if type(v) ~= "string" or v == "" then return nil end
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

function ns.CatalogCount()
  local db, n = ns.DB(), 0
  if db and type(db.catalog) == "table" then
    for _, t in pairs(db.catalog) do if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end end
  end
  return n
end

-- Älteste Einträge entfernen, bis höchstens `max` übrig sind.
function ns.CatalogTrim(max)
  max = max or CATALOG_MAX
  local db = ns.DB()
  if not (db and type(db.catalog) == "table") then return 0 end
  local list = {}
  for prof, t in pairs(db.catalog) do
    if type(t) == "table" then
      for id, e in pairs(t) do list[#list + 1] = { prof = prof, id = id, t = type(e) == "table" and e.t or 0 } end
    end
  end
  local over = #list - max
  if over <= 0 then return 0 end
  table.sort(list, function(a, b) if a.t ~= b.t then return a.t < b.t end return tostring(a.id) < tostring(b.id) end)
  for i = 1, over do db.catalog[list[i].prof][list[i].id] = nil end
  ns.Log("INFO", "Katalog: " .. over .. " älteste Einträge entfernt (Limit " .. max .. ")")
  return over
end

local function CleanSample(s)
  if s == nil then return ns.L.SRC_EMPTY end
  s = SafeName(s)
  if not s then return ns.L.SRC_SECRET end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("[%c|]", " ")
  if #s > 120 then s = s:sub(1, 120) end
  return s
end

local function SampleSourceText(stat)
  local have = ns.Resolve("C_TradeSkillUI.GetRecipeSourceText") ~= nil
  local out = { fn = have, learned = {}, unlearned = {} }
  if have then
    for _, kind in ipairs({ "learned", "unlearned" }) do
      for _, s in ipairs(stat.samples[kind]) do
        local ok, txt = ns.Call("C_TradeSkillUI.GetRecipeSourceText", s.id)
        local shown
        if not ok then shown = ns.L.SRC_ERR
        elseif txt == nil or txt == "" then shown = ns.L.SRC_EMPTY
        else shown = CleanSample(txt) end
        out[kind][#out[kind] + 1] = { name = s.name, text = shown }
      end
    end
  end
  return out
end

-- all = { {id=, info=}, ... }. Bei > CHUNK_MIN Rezepten über mehrere Frames verteilt (CHUNK pro Frame).
function ns.CatalogScan(prof, all, learnedCount)
  local db = ns.DB()
  if not (db and type(prof) == "string" and type(all) == "table" and #all > 0) then return end
  local gen = ns.scanState and ns.scanState.gen or 0
  local sig = #all .. ":" .. tostring(learnedCount)
  local prev = catSig[prof]
  if prev and prev.sig == sig and prev.gen == gen then return end
  catSig[prof] = { sig = sig, gen = gen }
  local token = (catRun[prof] or 0) + 1
  catRun[prof] = token
  local stat = { prof = prof, total = #all, learned = 0, bySrc = {}, samples = { learned = {}, unlearned = {} } }
  local pos, total = 1, #all

  local function finish()
    ns.srcStats[prof] = stat
    ns.srcText[prof] = SampleSourceText(stat)
    local d = ns.CatalogCount()
    if d > CATALOG_MAX then ns.CatalogTrim(CATALOG_MAX) end
    for _, line in ipairs(ns.SourceLines(prof)) do ns.Log("INFO", line) end
  end

  local function step()
    if catRun[prof] ~= token then return end
    local db2 = ns.DB()
    if not db2 then return end
    db2.catalog = type(db2.catalog) == "table" and db2.catalog or {}
    db2.catalog[prof] = type(db2.catalog[prof]) == "table" and db2.catalog[prof] or {}
    local cat = db2.catalog[prof]
    local last = total <= CHUNK_MIN and total or math.min(total, pos + CHUNK - 1)
    for i = pos, last do
      local id, info = all[i].id, all[i].info
      local name = SafeName(info.name)
      if name and type(id) == "number" then
        local src, cid = SafeNum(info.sourceType), SafeNum(info.categoryID)
        local learned = info.learned == true
        db2.catalogSeq = (db2.catalogSeq or 0) + 1
        local e = cat[id]
        if type(e) ~= "table" then e = {} cat[id] = e end
        e.name, e.src, e.cat, e.t = name, src, cid, db2.catalogSeq
        -- Messung (C)
        local key = src == nil and "nil" or src
        local b = stat.bySrc[key]
        if not b then b = { learned = 0, unlearned = 0, ex = {} } stat.bySrc[key] = b end
        if learned then b.learned = b.learned + 1 stat.learned = stat.learned + 1 else b.unlearned = b.unlearned + 1 end
        if #b.ex < 3 then b.ex[#b.ex + 1] = name end
        local sl = stat.samples[learned and "learned" or "unlearned"]
        if #sl < 2 then sl[#sl + 1] = { id = id, name = name } end
      end
    end
    if last < total then
      pos = last + 1
      After(0, step)
    else
      finish()
    end
  end
  step()
end

-- Zeilen für /spike quellen und den Debug-Log (nur Zahlen roh, keine Deutung). prof = nur dieser Beruf.
function ns.SourceLines(onlyProf)
  local L = ns.L
  local out = {}
  local have = ns.Resolve("C_TradeSkillUI.GetRecipeSourceText") ~= nil
  if not onlyProf then
    out[#out + 1] = L.SRC_FUNC .. ": " .. (have and L.YES or L.NO)
  end
  local profs = {}
  for p in pairs(ns.srcStats) do if not onlyProf or p == onlyProf then profs[#profs + 1] = p end end
  table.sort(profs)
  if #profs == 0 and not onlyProf then out[#out + 1] = L.SRC_NONE end
  for _, p in ipairs(profs) do
    local st = ns.srcStats[p]
    out[#out + 1] = string.format(L.SRC_PROF, p, st.total, st.learned, st.total - st.learned)
    local keys = {}
    for k in pairs(st.bySrc) do if k ~= "nil" then keys[#keys + 1] = k end end
    table.sort(keys)
    if st.bySrc["nil"] then keys[#keys + 1] = "nil" end
    for _, k in ipairs(keys) do
      local b = st.bySrc[k]
      if k == "nil" then
        out[#out + 1] = string.format(L.SRC_NIL, b.learned + b.unlearned, b.learned, b.unlearned, table.concat(b.ex, ", "))
      else
        out[#out + 1] = string.format(L.SRC_ROW, k, b.learned, b.unlearned, table.concat(b.ex, ", "))
      end
    end
    local tx = ns.srcText[p]
    if tx and tx.fn then
      for _, kind in ipairs({ "learned", "unlearned" }) do
        for _, s in ipairs(tx[kind]) do
          out[#out + 1] = string.format(kind == "learned" and L.SRC_TEXT_L or L.SRC_TEXT_U, s.name, s.text)
        end
      end
    end
  end
  return out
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

local warnedProf = {}
-- Beruf aus dem Rezeptscan in die Berufsliste aufnehmen, wenn GetProfessions ihn nicht liefert.
local function AddScannedProf(name, info)
  local c = ns.GetChar(true)
  if not c then return end
  if type(c.professions) ~= "table" then c.professions = {} end
  local key = MatchKey(name)
  for _, p in ipairs(c.professions) do
    if type(p.name) == "string" and MatchKey(p.name) == key then return end
  end
  local skill, max, line = 0, 0, nil
  if type(info) == "table" then
    skill = tonumber(info.skillLevel) or 0
    max = tonumber(info.maxSkillLevel) or 0
    line = tonumber(info.professionID or info.skillLineID)
  end
  c.professions[#c.professions + 1] = { name = name, skill = skill, max = max, skillLine = line, fromScan = true }
  c.updated = time()
end

-- Berufsname auf den Namen aus der Berufsliste abbilden (Unterkategorien, Schreibweise, Synonyme,
-- sonst per Skill-Line-ID). Unbekanntes wird (einmal je Beruf und Sitzung gewarnt) selbst als Beruf ergänzt, nie gelöscht.
local function CanonicalProf(name, info)
  local c = ns.GetChar(false)
  if not c or type(c.professions) ~= "table" or #c.professions == 0 then
    if not warnedProf[name] then
      warnedProf[name] = true
      ns.Log("WARN", "Berufsname '" .. name .. "' nicht in der Berufsliste gefunden, ergänze aus dem Scan")
    end
    pcall(AddScannedProf, name, info)
    return name
  end
  local low = name:lower()
  for _, p in ipairs(c.professions) do
    if p.name == name then return name end
  end
  if type(info) == "table" then
    for _, id in ipairs({ info.professionID or false, info.parentProfessionID or false, info.skillLineID or false }) do
      if id then
        for _, p in ipairs(c.professions) do
          if p.skillLine and p.skillLine == id then return p.name end
        end
      end
    end
  end
  for _, p in ipairs(c.professions) do
    if type(p.name) == "string" and p.name:lower() == low then return p.name end
  end
  local key = MatchKey(name)
  for _, p in ipairs(c.professions) do
    if type(p.name) == "string" and MatchKey(p.name) == key then return p.name end
  end
  -- Unterkategorie, die den Basisnamen enthält (z. B. "Khaz Algar Schneiderei")
  for _, p in ipairs(c.professions) do
    if type(p.name) == "string" and #p.name >= 4 and low:find(p.name:lower(), 1, true) then return p.name end
  end
  if not warnedProf[name] then
    warnedProf[name] = true
    ns.Log("WARN", "Berufsname '" .. name .. "' nicht in der Berufsliste gefunden, ergänze aus dem Scan")
  end
  pcall(AddScannedProf, name, info)
  return name
end
ns.CanonicalProf = CanonicalProf

-- Rückgabe: Anzahl gespeicherter/gefundener Rezepte (0 = leer/ignoriert), nil bei Fehler/fremdem Fenster.
function ns.ScanTradeSkill(trigger)
  if IsForeignWindow() then return nil end
  local profName, profInfo = CurrentTradeSkillName()
  if not profName then
    WarnOnce("profname", "Berufsname des offenen Fensters nicht ermittelbar (GetTradeSkillLine/GetBaseProfessionInfo fehlen?).")
    return nil
  end
  profName = CanonicalProf(profName, profInfo)
  ns.scanTrigger = trigger
  local recipes, count, all = ScanModern()
  local source = "C_TradeSkillUI"
  if recipes and all and #all > 0 then
    local okc, errc = pcall(ns.CatalogScan, profName, all, count)
    if not okc then ns.Log("ERROR", "Katalog-Scan: " .. tostring(errc)) end
  end
  if not recipes then
    local modernErr = count
    recipes, count = ScanClassicTrade()
    source = "GetTradeSkillInfo"
    if not recipes then
      WarnOnce("trade", "Keine Rezept-API für Berufsfenster nutzbar. Modern: " .. tostring(modernErr) .. " | Classic: " .. tostring(count))
      return nil
    end
  end
  local stored = Store(profName, recipes, count, source)
  if ns.lastScan then ns.lastScan.trigger = trigger end
  if stored == false then return 0 end -- zurückgehalten: Timer/Events dürfen weiter versuchen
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
  profName = CanonicalProf(profName)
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
