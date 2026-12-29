-- The Spike / Reagents.lua
-- v0.7.1: NUR MESSUNG (Vorarbeit Einkaufsliste). Prüft, ob und wie der Client die Zutaten (Reagenzien)
-- eines Rezepts liefert. Erscheint im Debug-Log (Abschnitt "Zutaten (Messung)") und in /spike debug.
-- Keine UI, keine Chatzeilen. Abfragen nur beim Scan bei offenem Berufsfenster, je Beruf einmal pro Sitzung.
-- Gespeichert wird nur eine kleine Zusammenfassung in db.measure.reagents (max. 20 Zeilen).
local _, ns = ...
ns = ns or {}

local PER_KIND, MAX_TOTAL, MAX_LINES, MAX_PROFS, LINE_MAX = 3, 12, 20, 12, 800
local done = {} -- Beruf -> true (einmal je Sitzung)
local MEASURE_VERSION = 2

local P = {
  sch   = "C_TradeSkillUI.GetRecipeSchematic",
  info  = "C_TradeSkillUI.GetRecipeReagentInfo",
  num   = "C_TradeSkillUI.GetRecipeNumReagents",
  rlink = "C_TradeSkillUI.GetRecipeReagentItemLink",
  ilink = "C_TradeSkillUI.GetRecipeItemLink",
  res   = "C_TradeSkillUI.GetRecipeResultItem",
}

-- ---------------------------------------------------------------- Helfer
local function IsSecret(v)
  local f = rawget(_G, "issecretvalue")
  if type(f) ~= "function" then return false end
  local ok, res = pcall(f, v)
  return ok and res and true or false
end

local function Have(path)
  local ok, v = pcall(ns.Resolve, path)
  return ok and type(v) == "function"
end

-- UTF-8-sicher kürzen
local function Clip(s, n)
  if #s <= n then return s end
  local c = n
  while c > 0 do
    local b = s:byte(c + 1)
    if b and b >= 128 and b < 192 then c = c - 1 else break end
  end
  return s:sub(1, c)
end

-- Sicherer Kurztext (nie geheime Werte, keine Farb-/Link-Codes)
local function Txt(v, n)
  if IsSecret(v) then return "(geheim)" end
  local ok, s = pcall(tostring, v)
  if not ok or type(s) ~= "string" or IsSecret(s) then return "(geheim)" end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("[%c|]", " ")
  return Clip(s, n)
end

local ERR_FULL = 200
-- Lua-Dateiposition vor der Meldung ("Datei:12: ") entfernen
local function NoPos(e)
  if type(e) == "string" and not IsSecret(e) then return (e:gsub("^[^\n]-:%d+: ", "", 1)) end
  return e
end
local function Err(e) return Txt(NoPos(e), 80) end

local function Num(v) if type(v) == "number" and not IsSecret(v) then return v end end
local function Str(v) if type(v) == "string" and v ~= "" and not IsSecret(v) then return v end end

-- Feldnamen einer Tabelle (nur Namen und Anzahl, nie Inhalte)
local function Desc(v, maxNames)
  maxNames = maxNames or 8
  if IsSecret(v) then return "geheim" end
  local t = type(v)
  if t == "number" then return "number(" .. Txt(v, 20) .. ")" end
  if t == "string" then return v == "" and "string(leer)" or "string" end
  if t ~= "table" then return t end
  local ok, nf, names, arr = pcall(function()
    local all, n = {}, 0
    for k in pairs(v) do
      if type(k) == "string" and #k <= 30 then
        n = n + 1
        all[#all + 1] = k
      end
    end
    table.sort(all)
    local list = {}
    for i = 1, math.min(#all, maxNames) do list[i] = all[i] end
    return n, list, #v
  end)
  if not ok then return "table(Fehler: " .. Err(nf) .. ")" end
  local s = "table(" .. nf .. " Felder"
  if #names > 0 then s = s .. ": " .. table.concat(names, ",") .. (nf > #names and ",..." or "") end
  if arr and arr > 0 then s = s .. "; Liste " .. arr end
  return s .. ")"
end

local function ItemIdFromLink(l)
  local id = l:match("|Hitem:(%d+)")
  return id and tonumber(id) or nil
end

-- Name nur, wenn ohne Laden verfügbar (kein RequestLoadItemDataByID)
local function ItemName(id)
  for _, path in ipairs({ "C_Item.GetItemInfo", "GetItemInfo" }) do
    if Have(path) then
      local ok, a = ns.Call(path, id)
      if ok then
        if Str(a) then return a end
        if type(a) == "table" and not IsSecret(a) then
          local nm = Str(a.itemName) or Str(a.name)
          if nm then return nm end
        end
      end
    end
  end
  return nil
end

-- Eintrag einer Schematic-Zutatenzeile: itemID / Menge / Name
local function SlotEntry(e)
  if type(e) ~= "table" or IsSecret(e) then return nil end
  local id = Num(e.itemID)
  if not id and type(e.reagents) == "table" and not IsSecret(e.reagents) then
    local r = e.reagents[1]
    if type(r) == "table" and not IsSecret(r) then id = Num(r.itemID) end
  end
  local qty = Num(e.quantityRequired) or Num(e.quantity) or Num(e.count) or Num(e.required)
  return { id = id, qty = qty, name = Str(e.name) }
end

local function EntText(e)
  local nm = e.name or (e.id and ItemName(e.id)) or nil
  return string.format("id=%s x%s %s", tostring(e.id or "?"), tostring(e.qty or "?"), nm and Clip(Txt(nm, 40), 40) or "(Name nicht ohne Laden)")
end

-- v0.8.1: GetRecipeSchematic(recipeID, isRecraft [, recipeLevel]) braucht Argument 2.
-- Rückgabe: ok, Wert|Fehler, Variantenname, Fehler des ersten Versuchs (nur wenn später ein Versuch klappte)
local function CallSchematic(id)
  local variants = {
    { "(id,false)", function(fn) return pcall(fn, id, false) end },
    { "(id,false,nil)", function(fn) return pcall(fn, id, false, nil) end },
    { "(id,false,1)", function(fn) return pcall(fn, id, false, 1) end },
  }
  local fn = ns.Resolve(P.sch)
  if type(fn) ~= "function" then return false, "API fehlt: " .. P.sch end
  local firstErr
  for _, var in ipairs(variants) do
    local ok, v = var[2](fn)
    if ok then return true, v, var[1], firstErr end
    firstErr = firstErr or v
  end
  return false, firstErr
end

-- Beschreibung eines Zutaten-Slots (nur Zahlen/IDs, Name nur ohne Laden)
local function SlotDesc(e, i)
  if type(e) ~= "table" or IsSecret(e) then return "Slot" .. i .. ": " .. Desc(e) end
  local qty = Num(e.quantityRequired)
  local rs = e.reagents
  local nr, rid = "?", nil
  if type(rs) == "table" and not IsSecret(rs) then
    nr = #rs
    local r = rs[1]
    if type(r) == "table" and not IsSecret(r) then rid = Num(r.itemID) end
  end
  rid = rid or Num(e.itemID)
  local nm = rid and ItemName(rid)
  return string.format("Slot%d: qty=%s, reagents=%s, itemID=%s, Name=%s", i, tostring(qty or "?"), tostring(nr), tostring(rid or "?"),
    nm and Clip(Txt(nm, 30), 30) or "nicht geladen")
end

-- Namen/Typen der ersten zwei Ebenen (nie Inhalte)
local function Names2(v)
  if type(v) ~= "table" or IsSecret(v) then return Desc(v) end
  local top = {}
  for k, x in pairs(v) do
    if type(k) == "string" and #k <= 30 then top[#top + 1] = { k, x } end
  end
  table.sort(top, function(a, b) return a[1] < b[1] end)
  local out = {}
  for i = 1, math.min(#top, 16) do
    local k, x = top[i][1], top[i][2]
    local s = k .. ":" .. (IsSecret(x) and "geheim" or type(x))
    if type(x) == "table" and not IsSecret(x) then
      local sub = {}
      for k2, y in pairs(x) do
        if type(k2) == "string" and #k2 <= 30 then sub[#sub + 1] = k2 .. ":" .. (IsSecret(y) and "geheim" or type(y)) end
      end
      table.sort(sub)
      local first = x[1]
      if type(first) == "table" and not IsSecret(first) then
        for k2, y in pairs(first) do
          if type(k2) == "string" and #k2 <= 30 then sub[#sub + 1] = "1." .. k2 .. ":" .. (IsSecret(y) and "geheim" or type(y)) end
        end
      end
      local cut = {}
      for j = 1, math.min(#sub, 8) do cut[j] = sub[j] end
      s = s .. "{" .. table.concat(cut, ",") .. (#sub > #cut and ",..." or "") .. "}"
    end
    out[#out + 1] = s
  end
  return Clip(table.concat(out, " "), 300)
end

-- ---------------------------------------------------------------- Messung eines Rezepts
-- st = Zähler des Berufs. Rückgabe: Zeile.
local function ProbeRecipe(id, name, learned, info, st)
  local parts, ents, total, src = {}, {}, 0, nil
  local function add(s) parts[#parts + 1] = s end

  -- GetRecipeInfo-Felder (bereits vom Scan geholt, keine neue Abfrage)
  add("RecipeInfo: " .. Desc(info))
  local infoItem = false
  if type(info) == "table" and not IsSecret(info) then
    pcall(function()
      for k, v in pairs(info) do
        if type(k) == "string" and v ~= nil then
          local lk = k:lower()
          if lk:find("item", 1, true) or lk:find("result", 1, true) or lk:find("produc", 1, true) or lk:find("output", 1, true) then
            infoItem = true
            st.resFields = st.resFields or {}
            if #st.resFields < 6 then
              local dup = false
              for _, f in ipairs(st.resFields) do if f == k then dup = true end end
              if not dup then st.resFields[#st.resFields + 1] = Clip(k, 30) end
            end
          end
        end
      end
    end)
  end

  -- 1) Schematic
  if Have(P.sch) then
    local ok, v, variant, firstErr = CallSchematic(id)
    if not ok then
      st.callErr = st.callErr + 1
      st.errShort = st.errShort or Clip(Txt(NoPos(v), 120), 60)
      if not st.errLogged then
        st.errLogged = true -- volle Meldung nur beim ersten Fehler je Beruf
        add("Schematic: Fehler " .. Txt(NoPos(v), ERR_FULL))
      else
        add("Schematic: Fehler " .. Err(v))
      end
    else
      st.callOk = st.callOk + 1
      st.variant = st.variant or variant
      local pre = "Aufruf " .. variant .. (firstErr and (" (erster Versuch scheiterte: " .. Clip(Txt(firstErr, 60), 60) .. ")") or "") .. " ok; "
      local d = Desc(v, 12)
      local expected = false
      if type(v) == "table" and not IsSecret(v) then
        local okl, list = pcall(function() return v.reagentSlotSchematics end)
        if okl and type(list) == "table" and not IsSecret(list) then
          expected = true
          local cnt = #list
          d = d .. ", reagentSlotSchematics " .. cnt
          if cnt > 0 then
            total, src = cnt, P.sch
            local sl = {}
            for i = 1, math.min(PER_KIND, cnt) do
              local oke, ent = pcall(SlotEntry, list[i])
              if oke and ent then ents[#ents + 1] = ent end
              local oks, txt = pcall(SlotDesc, list[i], i)
              sl[#sl + 1] = oks and txt or ("Slot" .. i .. ": Fehler " .. Err(txt))
            end
            d = d .. " [" .. table.concat(sl, "; ") .. "]"
          end
        end
        if not expected then
          -- erwartete Felder fehlen: Namen/Typen der ersten zwei Ebenen
          local okn, nm = pcall(Names2, v)
          d = d .. " | Feld reagentSlotSchematics fehlt; Ebenen: " .. (okn and nm or ("Fehler " .. Err(nm)))
          local okl2, alt = pcall(function() return v.reagents or v.ingredients end)
          if okl2 and type(alt) == "table" and not IsSecret(alt) and #alt > 0 then
            total, src = #alt, P.sch
            for i = 1, math.min(PER_KIND, #alt) do
              local oke, ent = pcall(SlotEntry, alt[i])
              if oke and ent then ents[#ents + 1] = ent end
            end
          end
        end
      end
      add("Schematic: " .. pre .. d)
    end
  end

  -- 2) Anzahl
  local nNum
  if Have(P.num) then
    local ok, a = ns.Call(P.num, id)
    if not ok then add("NumReagents: Fehler " .. Err(a))
    else
      nNum = Num(a)
      add("NumReagents: " .. Desc(a))
    end
  end

  local k = math.min(PER_KIND, nNum or (total > 0 and total or PER_KIND))
  -- 3) ReagentInfo je Index
  if Have(P.info) and k > 0 then
    local got, kinds = 0, nil
    for i = 1, k do
      local ok, a, b, c = ns.Call(P.info, id, i)
      if not ok then add("ReagentInfo: Fehler " .. Err(a)) break end
      if a ~= nil then
        got = got + 1
        kinds = kinds or (Desc(a) .. "," .. Desc(b) .. "," .. Desc(c))
        local nm, qty, iid
        if type(a) == "table" and not IsSecret(a) then
          nm, qty, iid = Str(a.name), Num(a.count) or Num(a.quantity), Num(a.itemID)
        else
          nm, qty = Str(a), Num(c)
        end
        local e = ents[i]
        if not e then e = {} ents[i] = e end
        e.name, e.qty, e.id = e.name or nm, e.qty or qty, e.id or iid
      end
    end
    if kinds then add("ReagentInfo: " .. kinds) end
    if got > 0 and not src then total, src = nNum or got, P.info end
  end

  -- 4) Zutaten-Links
  if Have(P.rlink) and k > 0 then
    local nl, sample = 0, nil
    for i = 1, k do
      local ok, l = ns.Call(P.rlink, id, i)
      if not ok then add("ReagentItemLink: Fehler " .. Err(l)) break end
      if Str(l) then
        nl = nl + 1
        sample = sample or Txt(l, 60)
        local e = ents[i]
        if not e then e = {} ents[i] = e end
        e.id = e.id or ItemIdFromLink(l)
        e.name = e.name or Str(l:match("|h%[(.-)%]|h"))
      end
    end
    add("ReagentItemLink: " .. (nl > 0 and ("ja (" .. nl .. "/" .. k .. ") " .. sample) or "nein"))
  end

  -- Zutaten festhalten
  local idCount = 0
  for i = 1, PER_KIND do if ents[i] and ents[i].id then idCount = idCount + 1 end end
  local entTexts = {}
  for i = 1, PER_KIND do if ents[i] then entTexts[#entTexts + 1] = EntText(ents[i]) end end
  if src and total > 0 then
    add("Zutaten " .. total .. " via " .. src:gsub("^C_TradeSkillUI%.", "") .. ": " .. table.concat(entTexts, "; "))
  else
    add("Zutaten: keine geliefert")
  end

  st.tried = st.tried + 1
  if src and total > 0 then
    st.withReag = st.withReag + 1
    if idCount > 0 then st.idCount = st.idCount + 1 end
    if not st.src then
      st.src = src
      local ex = {}
      for i = 1, PER_KIND do
        local e = ents[i]
        if e then
          local nm = e.name or (e.id and ItemName(e.id)) or (e.id and ("Item " .. e.id)) or "?"
          ex[#ex + 1] = Txt(nm, 40) .. " x" .. tostring(e.qty or "?")
        end
      end
      st.ex = Clip(Txt(name, 40) .. " -> " .. total .. " Zutaten (" .. table.concat(ex, ", ") .. (total > #ex and ", ..." or "") .. ")", 200)
    end
  end

  -- 5) Besitz (einmal je Beruf, erstes Beispiel-Item)
  if not st.own then
    local first
    for i = 1, PER_KIND do if ents[i] and ents[i].id then first = ents[i].id break end end
    if first then
      local path = Have("C_Item.GetItemCount") and "C_Item.GetItemCount" or (Have("GetItemCount") and "GetItemCount" or nil)
      if path then
        local ok, n = ns.Call(path, first)
        if not ok then st.own = path .. "(" .. first .. "): Fehler " .. Err(n)
        elseif Num(n) then st.own = path .. "(" .. first .. ") liefert Zahl: ja (" .. Txt(n, 12) .. ")"
        else st.own = path .. "(" .. first .. ") liefert Zahl: nein (" .. Desc(n) .. ")" end
      else
        st.own = "weder C_Item.GetItemCount noch GetItemCount vorhanden"
      end
    end
  end

  -- 6) Rezeptergebnis (Item, das hergestellt wird)
  local hasResult = infoItem
  if Have(P.ilink) then
    local ok, l = ns.Call(P.ilink, id)
    if not ok then add("RecipeItemLink: Fehler " .. Err(l))
    elseif Str(l) then
      add("RecipeItemLink: ja " .. Txt(l, 60)) hasResult = true
      if learned and not st.resItem then
        local iid = ItemIdFromLink(l)
        st.resItem = "Rezept " .. tostring(id) .. " -> Ergebnis-itemID " .. tostring(iid or "nicht lesbar")
          .. "; Name ohne Laden: " .. ((iid and ItemName(iid)) and "ja" or "nein")
      end
    else add("RecipeItemLink: nein") end
  end
  if Have(P.res) then
    local ok, a = ns.Call(P.res, id)
    if not ok then add("ResultItem: Fehler " .. Err(a))
    elseif a == nil or a == "" then add("ResultItem: nein")
    else add("ResultItem: ja " .. Desc(a)) hasResult = true end
  end
  st.resTried = st.resTried + 1
  if hasResult then st.resYes = st.resYes + 1 end
  add("Ergebnis-Item: " .. (hasResult and "ja" or "nein"))

  return Clip(string.format("%s %s %s: %s", learned and "gelernt" or "ungelernt", tostring(id), Txt(name, 40), table.concat(parts, " | ")), LINE_MAX)
end

-- ---------------------------------------------------------------- Messung eines Berufs
local function Keep(list, id, nm)
  local pos = #list + 1
  for i = 1, #list do if id < list[i].id then pos = i break end end
  if pos > PER_KIND then return end
  table.insert(list, pos, { id = id, name = nm })
  list[PER_KIND + 1] = nil
end

local function Migrate(db)
  db.measure = type(db.measure) == "table" and db.measure or {}
  -- v0.8.1: Messversion 2. Alte Zusammenfassung aus 0.7.1 ("nein" durch fehlerhaften Aufruf) verwerfen.
  if db.measure.version ~= MEASURE_VERSION then
    db.measure.reagents = nil
    db.measure.version = MEASURE_VERSION
  end
end

local function MeasureTable(db)
  Migrate(db)
  local m = db.measure.reagents
  if type(m) ~= "table" then m = {} db.measure.reagents = m end
  if type(m.profs) ~= "table" then m.profs = {} end
  if type(m.lines) ~= "table" then m.lines = {} end
  return m
end

-- all = Scan-Puffer { {id=, info=}, ... }, n = Anzahl. Nur beim ersten Scan je Beruf und Sitzung,
-- nur bei offenem Berufsfenster, max. 12 Beispielrezepte.
function ns.ReagentProbe(prof, all, n)
  if type(prof) ~= "string" or done[prof] then return end
  if not (ns.scanState and ns.scanState.open) then return end
  local db = ns.DB and ns.DB()
  if type(db) ~= "table" or type(all) ~= "table" then return end

  local pl, pu = {}, {}
  for i = 1, n or 0 do
    local e = all[i]
    local info = e and e.info
    local id = e and Num(e.id)
    if id and type(info) == "table" and not IsSecret(info) then
      local nm = Str(info.name)
      local lr = info.learned
      if nm and not IsSecret(lr) then
        Keep(lr == true and pl or pu, id, nm)
      end
    end
  end
  if #pl + #pu == 0 then return end
  done[prof] = true

  local st = { tried = 0, withReag = 0, idCount = 0, resTried = 0, resYes = 0, callOk = 0, callErr = 0 }
  local lines, count = {}, 0
  for _, kind in ipairs({ "l", "u" }) do
    for _, r in ipairs(kind == "l" and pl or pu) do
      if count >= MAX_TOTAL then break end
      count = count + 1
      local info
      for i = 1, n do if all[i] and all[i].id == r.id then info = all[i].info break end end
      local ok, line = pcall(ProbeRecipe, r.id, r.name, kind == "l", info, st)
      if not ok then
        st.tried = st.tried + 1
        line = Clip(string.format("%s %s %s: Fehler %s", kind == "l" and "gelernt" or "ungelernt", tostring(r.id), Txt(r.name, 40), Err(line)), LINE_MAX)
      end
      lines[#lines + 1] = line
    end
  end

  -- speichern: kleine Zusammenfassung, max. 20 Zeilen / 12 Berufe
  local m = MeasureTable(db)
  m.seq = (m.seq or 0) + 1
  st.t = m.seq
  st.api = Have(P.sch) or Have(P.info) or Have(P.num)
  m.profs[prof] = st
  local prefix = Clip(Txt(prof, 30), 30) .. ": "
  local kept = {}
  for _, l in ipairs(m.lines) do
    if type(l) == "string" and l:sub(1, #prefix) ~= prefix then kept[#kept + 1] = l end
  end
  for _, l in ipairs(lines) do kept[#kept + 1] = prefix .. l end
  while #kept > MAX_LINES do table.remove(kept, 1) end
  m.lines = kept
  local np = 0
  for _ in pairs(m.profs) do np = np + 1 end
  while np > MAX_PROFS do
    local oldK, oldT
    for k, v in pairs(m.profs) do if not oldT or (v.t or 0) < oldT then oldK, oldT = k, v.t or 0 end end
    m.profs[oldK] = nil
    np = np - 1
  end
  ns.Log("INFO", "Zutaten-Messung " .. prof .. ": " .. count .. " Beispielrezepte")
end

-- ---------------------------------------------------------------- Anzeige
local EXIST = {
  { "Existenz C_TradeSkillUI", { "C_TradeSkillUI.GetRecipeSchematic", "C_TradeSkillUI.GetRecipeReagentInfo", "C_TradeSkillUI.GetRecipeNumReagents",
      "C_TradeSkillUI.GetRecipeReagentItemLink", "C_TradeSkillUI.GetRecipeItemLink", "C_TradeSkillUI.GetRecipeResultItem", "C_TradeSkillUI.GetRecipeInfo" } },
  { "Existenz Classic-Namen", { "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "GetTradeSkillReagentItemLink" } },
  { "Existenz Item/Besitz", { "C_Item.GetItemInfo", "GetItemInfo", "GetItemCount", "C_Item.GetItemCount", "C_Item.RequestLoadItemDataByID", "Item" } },
}

local function SortedProfs(m)
  local names = {}
  for p in pairs(m.profs or {}) do names[#names + 1] = p end
  table.sort(names)
  return names
end

function ns.ReagentSummary()
  local db = ns.DB and ns.DB()
  if type(db) == "table" then Migrate(db) end
  local m = db and type(db.measure) == "table" and type(db.measure.reagents) == "table" and db.measure.reagents or nil
  local tried, with, ids, src, ex = 0, 0, 0, nil, nil
  local cOk, cErr, errShort = 0, 0, nil
  for _, p in ipairs(m and type(m.profs) == "table" and SortedProfs(m) or {}) do
    local st = m.profs[p]
    if type(st) == "table" then
      tried = tried + (tonumber(st.tried) or 0)
      with = with + (tonumber(st.withReag) or 0)
      ids = ids + (tonumber(st.idCount) or 0)
      cOk = cOk + (tonumber(st.callOk) or 0)
      cErr = cErr + (tonumber(st.callErr) or 0)
      if not errShort and st.errShort then errShort = Txt(st.errShort, 60) end
      if not src and st.src then src, ex = tostring(st.src), tostring(st.ex or "?") end
    end
  end
  local apiAny = Have(P.sch) or Have(P.info) or Have(P.num)
  local NEIN = "Zutaten-API: nein (Forever liefert keine Zutaten über C_TradeSkillUI)"
  if not apiAny then return NEIN end
  if tried == 0 then return "Zutaten-API: noch nicht gemessen (Beruf im Spiel öffnen, dann Debug-Log ansehen)" end
  if with == 0 then
    -- "nein" nur, wenn kein Aufruf fehlgeschlagen ist
    if cErr > 0 then return "Zutaten-API: Aufruf fehlgeschlagen (" .. (errShort or "?") .. ")" end
    return NEIN
  end
  local state = (with == tried and ids > 0) and "ja" or "teilweise"
  local s = "Zutaten-API: " .. state .. "; Quelle: " .. (src and src:gsub("^C_TradeSkillUI%.", "") or "?") .. "; Beispiel: " .. (ex or "?")
  if state == "teilweise" then s = s .. " [" .. with .. " von " .. tried .. " Beispielrezepten mit Zutaten" .. (ids == 0 and ", ohne itemID" or "") .. (cErr > 0 and (", " .. cErr .. " Aufrufe fehlgeschlagen") or "") .. "]" end
  return s
end

function ns.ReagentLines()
  local out = {}
  out[#out + 1] = ns.ReagentSummary()
  local db = ns.DB and ns.DB()
  local m = db and type(db.measure) == "table" and type(db.measure.reagents) == "table" and db.measure.reagents or nil
  local profs = (m and type(m.profs) == "table") and SortedProfs(m) or {}

  -- Aufrufart (erste erfolgreiche Variante je Beruf)
  local vars = {}
  for _, p in ipairs(profs) do
    local st = m.profs[p]
    if type(st) == "table" and st.variant then vars[#vars + 1] = Txt(p, 30) .. "=" .. Txt(st.variant, 20) end
  end
  if #vars > 0 then out[#out + 1] = "GetRecipeSchematic erfolgreicher Aufruf: " .. table.concat(vars, ", ") end
  -- B) Rezeptergebnis
  local rt, ry, fields = 0, 0, {}
  for _, p in ipairs(profs) do
    local st = m.profs[p]
    if type(st) == "table" then
      rt, ry = rt + (tonumber(st.resTried) or 0), ry + (tonumber(st.resYes) or 0)
      for _, f in ipairs(type(st.resFields) == "table" and st.resFields or {}) do
        if #fields < 6 then fields[#fields + 1] = Txt(f, 30) end
      end
    end
  end
  local apis = "GetRecipeResultItem=" .. (Have(P.res) and "ja" or "nein") .. ", GetRecipeItemLink=" .. (Have(P.ilink) and "ja" or "nein")
  out[#out + 1] = "Rezeptergebnis: " .. (rt > 0 and (ry .. " von " .. rt .. " Beispielrezepten mit Ergebnis-Item") or "noch nicht gemessen")
    .. " | " .. apis .. " | Info-Felder zum Ergebnis: " .. (#fields > 0 and table.concat(fields, ",") or "keine")

  -- C) Besitz
  local own
  for _, p in ipairs(profs) do
    local st = m.profs[p]
    if not own and type(st) == "table" and st.own then own = Txt(st.own, 120) end
  end
  out[#out + 1] = "Besitz: " .. (own or "noch nicht gemessen (kein Beispiel-Item)")

  -- D) Ergebnis-Item-ID je Beruf (aus GetRecipeItemLink)
  for _, p in ipairs(profs) do
    local st = m.profs[p]
    if type(st) == "table" and st.resItem then out[#out + 1] = "Ergebnis-Item " .. Txt(p, 30) .. ": " .. Txt(st.resItem, 120) end
  end

  -- A1) Existenz
  for _, g in ipairs(EXIST) do
    local parts = {}
    for _, path in ipairs(g[2]) do
      local ok, v = pcall(ns.Resolve, path)
      parts[#parts + 1] = path:gsub("^C_TradeSkillUI%.", "") .. "=" .. ((ok and v ~= nil) and "ja" or "nein")
    end
    out[#out + 1] = g[1] .. ": " .. table.concat(parts, ", ")
  end

  -- A2) gespeicherte Beispielzeilen
  if m and type(m.lines) == "table" then
    for _, l in ipairs(m.lines) do if type(l) == "string" then out[#out + 1] = l end end
  end
  return out
end
