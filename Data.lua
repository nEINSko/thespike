-- The Spike / Data.lua
-- Datenquelle für die UI. Die UI liest NUR über diese Funktionen, nie direkt aus db.chars.
-- Ein späteres Sync-Modul kann fremde Chars (z. B. db.guild[...]) in ns.GetAllChars() mit einblenden.
local _, ns = ...
ns = ns or {}

-- Einstellungen (additiv zur DB, DB_VERSION bleibt 1): Fensterposition, Minimap-Button.
function ns.Settings()
  local db = ns.DB()
  if not db then return { minimap = { angle = 215 }, scheme = "earth", accent = "peach" } end -- noch nicht geladen: Wegwerf-Tabelle
  db.settings = db.settings or {}
  local s = db.settings
  s.minimap = s.minimap or {}
  if s.minimap.angle == nil then s.minimap.angle = 215 end
  -- Stil "Modern": Standard Erde + Pfirsich (gilt nur ohne gespeicherte Wahl; gespeichertes Nacht/Dusk/Gold/Blau bleibt)
  if s.scheme ~= "earth" and s.scheme ~= "dusk" and s.scheme ~= "night" then s.scheme = "earth" end
  if s.accent ~= "peach" and s.accent ~= "blue" and s.accent ~= "gold" then s.accent = "peach" end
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

-- ---------------------------------------------------------------- Berufsnamen (0.12.0)
-- Nur Anzeige und Index: deutsche und englische Namen eines Berufs werden zu einem Anzeigenamen
-- (und einem Icon) zusammengeführt. Sync-Format und gespeicherte Daten bleiben unverändert.
-- { Anzeigename, Icon-Datei, englischer Name }
local PROF_TABLE = {
  { "Alchemie", "prof-alchemie", "Alchemy" },
  { "Schmiedekunst", "prof-schmieden", "Blacksmithing" },
  { "Verzauberkunst", "prof-verzauberung", "Enchanting" },
  { "Ingenieurskunst", "prof-ingenieur", "Engineering" },
  { "Kräuterkunde", "prof-kraeuter", "Herbalism" },
  { "Lederverarbeitung", "prof-lederer", "Leatherworking" },
  { "Bergbau", "prof-bergbau", "Mining" },
  { "Kürschnerei", "prof-kuerschner", "Skinning" },
  { "Schneiderei", "prof-schneider", "Tailoring" },
  { "Kochkunst", "prof-kochen", "Cooking" },
  { "Erste Hilfe", "prof-erste-hilfe", "First Aid" },
  { "Angeln", "prof-angeln", "Fishing" },
}
local PROF_BY_KEY = {}
do
  -- Ladereihenfolge: Data.lua kommt vor Scan.lua (ns.MatchKey); die Tabellennamen sind schon Grundformen
  local function mk(n) return (ns.MatchKey and ns.MatchKey(n) or tostring(n):lower():gsub("[^%w]", "")) end
  for _, p in ipairs(PROF_TABLE) do
    local rec = { display = p[1], icon = p[2], key = mk(p[1]) }
    PROF_BY_KEY[rec.key] = rec
    PROF_BY_KEY[mk(p[3])] = rec
  end
  -- weitere Schreibweisen der deutschen Klassik-Clients
  for alias, disp in pairs({ Alchimie = "Alchemie", Kochen = "Kochkunst", Schmieden = "Schmiedekunst" }) do
    PROF_BY_KEY[mk(alias)] = PROF_BY_KEY[mk(disp)]
  end
end

-- Berufsname -> Vergleichsschlüssel (deutsch/englisch gleich), Anzeigename, Icon-Name (nil = unbekannt)
function ns.ProfKey(name)
  local k = ns.MatchKey and ns.MatchKey(name) or tostring(name):lower()
  local rec = PROF_BY_KEY[k]
  return rec and rec.key or k
end
function ns.ProfDisplay(name)
  local rec = PROF_BY_KEY[ns.MatchKey and ns.MatchKey(name) or tostring(name):lower()]
  return rec and rec.display or tostring(name)
end
function ns.ProfIconName(name)
  local rec = PROF_BY_KEY[ns.MatchKey and ns.MatchKey(name) or tostring(name):lower()]
  return rec and rec.icon or nil
end

-- Beruf -> Liste der Chars: { {name=, list={ {entry=, skill=, max=, raw=}, ... }}, ... } (Berufe alphabetisch, Skill absteigend)
-- name ist der normalisierte Anzeigename; raw der gespeicherte Name des Chars.
function ns.BuildProfessionIndex()
  local byProf, seen = {}, {}
  for _, e in ipairs(ns.GetAllChars()) do
    for _, p in ipairs(e.c.professions or {}) do
      if p.name then
        local name = ns.ProfDisplay(p.name)
        byProf[name] = byProf[name] or {}
        -- derselbe Char mit beiden Namen (englisch + deutsch) zählt nur einmal
        local sk = name .. "\1" .. e.key
        if not seen[sk] then
          seen[sk] = true
          table.insert(byProf[name], { entry = e, skill = p.skill or 0, max = p.max or 0, raw = p.name })
        end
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
    for profRaw, recipes in pairs(e.c.recipes or {}) do
      if type(recipes) == "table" then
        local skill, max = ProfSkill(e.c, profRaw)
        local profName = ns.ProfDisplay(profRaw) -- deutsch/englisch zusammengeführt (nur Anzeige)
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

-- Anfrage vorbereiten, NIE senden. Rückgabe: "chat" (Eingabefeld vorbefüllt, bestätigt), "copy" (Text in Kopierfeld),
-- "pending" (v0.12.2: Nachprüfung im Folgeframe läuft; bei Fehlschlag erscheint das Kopierfenster),
-- "offline" (Char ist offline: Hinweis + Name im Kopierfeld), "self" (eigener Char).
function ns.RequestCrafter(c, g)
  local L = ns.L
  if c.isSelf then return "self" end
  if c.online == false then
    -- v0.5.4: offline -> Brief statt Flüstern. Rückgabe: "post", Status (filled/copy/pending/error)
    return "post", ns.RequestMail(c, g)
  end
  -- v0.15.0: g.whisperFmt (Antwort an einen Anfrager) ersetzt den Standardtext; Name und Rezeptname stehen darin
  local text = g.whisperFmt and string.format(g.whisperFmt, c.name, g.name) or ns.WhisperText(c.name, g)
  local full = "/w " .. c.name .. " " .. text
  local st = ns.requestStats
  st.online = st.online + 1
  local function toCopy(cause)
    st.copy = st.copy + 1
    st.cause = cause
    if ns.ShowCopyBox then ns.ShowCopyBox(full, L.COPY_CHATADDON_HINT) end
    return "copy"
  end
  local open = ns.Resolve("ChatFrame_OpenChat") or ns.Resolve("ChatFrameUtil.OpenChat")
  if type(open) ~= "function" then return toCopy("Fehler") end
  if not pcall(open, full) then return toCopy("Fehler") end
  -- Ein Chat-Addon kann das Öffnen abfangen: pcall sagt dann "ok", der Text fehlt aber. Darum im Folgeframe prüfen.
  -- Prüfung: "chat" (bestätigt), "copy" (Kopierfenster gezeigt)
  local function check(second)
    local edit, hasFn = ns.ActiveChatEdit()
    st.apiPresent = hasFn
    if not edit then return toCopy("kein aktives Feld") end
    local state = ns.ChatEditHas(edit, c.name, g.name)
    if state == "yes" then
      if second then st.second = st.second + 1 else st.confirmed = st.confirmed + 1 end
      return "chat"
    end
    -- Zweiter Versuch (offizieller Weg): nur in ein leeres Blizzard-Feld, nie fremden Text überschreiben.
    if state == "empty" and not second and pcall(edit.SetText, edit, full) then
      if edit.SetFocus then pcall(edit.SetFocus, edit) end
      return check(true)
    end
    return toCopy("Text fehlt")
  end
  -- Gleich bestätigt (kein Chat-Addon im Weg): fertig, kein Timer.
  local edit0 = ns.ActiveChatEdit()
  if edit0 and ns.ChatEditHas(edit0, c.name, g.name) == "yes" then
    st.confirmed = st.confirmed + 1
    return "chat"
  end
  local after = type(C_Timer) == "table" and C_Timer.After
  if type(after) ~= "function" then return check(false) end
  -- Genau eine Nachprüfung im Folgeframe, kein Dauer-Polling. Rückgabe "pending": Ergebnis folgt (Kopierfenster bei Fehlschlag).
  after(0.1, function() local ok, err = pcall(check, false) if not ok then pcall(toCopy, "Fehler") end end)
  return "pending"
end

-- Zähler für den Debug-Abschnitt "Anfrage" (nur Zahlen, keine Namen)
ns.requestStats = { online = 0, confirmed = 0, second = 0, copy = 0, cause = nil, apiPresent = nil }

-- Aktives Blizzard-Eingabefeld (nur offizielle Blizzard-Funktionen). Rückgabe: editBox|nil, apiVorhanden
function ns.ActiveChatEdit()
  local fn = ns.Resolve("ChatEdit_GetActiveWindow") or ns.Resolve("ChatFrameUtil.GetActiveWindow")
  if type(fn) ~= "function" then return nil, false end
  local ok, e = pcall(fn)
  if ok and type(e) == "table" and type(e.GetText) == "function" then return e, true end
  return nil, true
end

-- "yes" (Name + Rezept im Text), "empty" (leerer Text), "other" (anderer/geheimer/ungültiger Text)
function ns.ChatEditHas(edit, name, recipe)
  local ok, s = pcall(edit.GetText, edit)
  if not ok or type(s) ~= "string" or (issecretvalue and issecretvalue(s)) then return "other" end
  if s == "" then return "empty" end
  if type(name) == "string" and s:find(name, 1, true) and type(recipe) == "string" and s:find(recipe, 1, true) then return "yes", s end
  return "other"
end

-- Nur den Flüstertext im Kopierfenster zeigen (Knopf "Text kopieren" bei Online-Handwerkern)
function ns.ShowWhisperText(c, g)
  if c.isSelf then return false end
  local full = "/w " .. c.name .. " " .. ns.WhisperText(c.name, g)
  if ns.ShowCopyBox then return ns.ShowCopyBox(full, ns.L.COPY_TEXT_HINT) end
  return false
end

function ns.RequestLines()
  local st = ns.requestStats
  local function YN(v) return v == nil and "unbekannt" or (v and "ja" or "nein") end
  local out = {
    "Anfragen online: " .. st.online .. " | Text bestätigt (Blizzard-Feld): " .. st.confirmed
      .. " | Zweiter Versuch ok: " .. st.second .. " | Kopierfenster (Fallback): " .. st.copy,
    "Letzte Ursache: " .. (st.cause or "-")
      .. " | ChatEdit_GetActiveWindow/ChatFrameUtil.GetActiveWindow vorhanden: "
      .. YN(ns.Resolve("ChatEdit_GetActiveWindow") ~= nil or ns.Resolve("ChatFrameUtil.GetActiveWindow") ~= nil),
  }
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  local parts = {}
  for _, nm in ipairs({ "WIM", "Prat-3.0", "Chatter", "ElvUI", "Glass" }) do
    local v
    if isLoaded then local ok, r = pcall(isLoaded, nm) if ok then v = (r and true or false) end end
    parts[#parts + 1] = nm .. " " .. YN(v)
  end
  out[#out + 1] = "Bekannte Chat-Addons geladen: " .. table.concat(parts, ", ")
  return out
end

-- ---------------------------------------------------------------- Post (v0.5.4)
-- Bestätigt im Blizzard-UI-Code (Zweig "forever", Blizzard_MailFrame): SendMailFrame, SendMailNameEditBox,
-- SendMailSubjectEditBox (64 Zeichen), SendMailBodyEditBox (500), MailFrame, MailFrameTab_OnClick(self, tabID) (2 = Senden).
-- Es wird NIE gesendet: kein SendMail, kein Klick auf den Senden-Knopf, keine Anhänge/Gold.
ns.MAIL_TTL = 600
ns.MAIL_SUBJECT_MAX, ns.MAIL_BODY_MAX, ns.MAIL_NAME_MAX = 64, 500, 60

local function IsSecretV(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end

-- Text säubern: nur Strings, keine Secrets, keine | (Farb-/Linkcodes), keine Steuerzeichen, gekürzt (UTF-8-sicher).
function ns.MailClean(s, max)
  if type(s) ~= "string" or IsSecretV(s) then return nil end
  s = s:gsub("|", ""):gsub("%c", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if max then
    local out, n = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
      n = n + 1
      if n > max then break end
      out[n] = ch
    end
    s = table.concat(out):gsub(" $", "")
  end
  if s == "" then return nil end
  return s
end

-- Brief für einen Könner: { to, subject, body } oder nil (kein gültiger Empfänger). Empfänger = Name ohne Realm.
function ns.BuildMail(c, g)
  local L = ns.L
  if type(c) ~= "table" or type(g) ~= "table" then return nil end
  local to = ns.MailClean(type(c.name) == "string" and not IsSecretV(c.name) and (c.name:gsub("%-.*$", "")) or nil, ns.MAIL_NAME_MAX)
  if not to then return nil end
  local recipe = ns.MailClean(g.name, 100) or "?"
  local me = ns.MailClean(ns.OwnName and (ns.OwnName()) or nil, ns.MAIL_NAME_MAX) or ""
  local subject = ns.MailClean(string.format(L.MAIL_SUBJECT, recipe), ns.MAIL_SUBJECT_MAX)
  local body = ns.MailClean(string.format(L.MAIL_BODY, to, recipe, me), ns.MAIL_BODY_MAX)
  if not subject or not body then return nil end
  return { to = to, subject = subject, body = body }
end

-- Briefkasten offen? MailFrame sichtbar, sonst Merker aus MAIL_SHOW/MAIL_CLOSED.
function ns.MailIsOpen()
  local mf = rawget(_G, "MailFrame")
  if type(mf) == "table" and type(mf.IsShown) == "function" then
    local ok, v = pcall(mf.IsShown, mf)
    if ok then return v and true or false end
  end
  return ns.mailOpen == true
end

local function FieldOk(name)
  local f = rawget(_G, name)
  return type(f) == "table" and type(f.SetText) == "function" and f or nil
end

-- true, wenn das Senden-Fenster samt Feldern existiert.
function ns.MailFramesReady()
  local sf = rawget(_G, "SendMailFrame")
  return type(sf) == "table" and FieldOk("SendMailNameEditBox") and FieldOk("SendMailSubjectEditBox")
    and FieldOk("SendMailBodyEditBox") and true or false
end

-- Brief nur BEFÜLLEN (Tab "Senden", dann Felder). Rückgabe true/false. Sendet nie.
function ns.FillMail(m)
  if type(m) ~= "table" or not ns.MailFramesReady() then return false end
  local tab = rawget(_G, "MailFrameTab_OnClick")
  if type(tab) == "function" then
    if not pcall(tab, nil, 2) and ns.Log then ns.Log("WARN", "Tabwechsel auf Senden fehlgeschlagen") end
  elseif ns.Log then ns.Log("WARN", "MailFrameTab_OnClick fehlt: Tab nicht umgeschaltet") end
  local ok1 = pcall(SendMailNameEditBox.SetText, SendMailNameEditBox, m.to)
  local ok2 = pcall(SendMailSubjectEditBox.SetText, SendMailSubjectEditBox, m.subject)
  local ok3 = pcall(SendMailBodyEditBox.SetText, SendMailBodyEditBox, m.body)
  return ok1 and ok2 and ok3
end

function ns.PendingMail()
  local p = ns.pendingMail
  if type(p) ~= "table" then return nil end
  local age = type(p.t) == "number" and ns.Clock() - p.t or nil
  if not age or age < 0 or age > ns.MAIL_TTL then
    ns.pendingMail = nil
    if ns.Log then ns.Log("INFO", "Vorbereiteter Brief verworfen (abgelaufen)") end
    return nil
  end
  return p
end

function ns.NotifyMailUI() if ns.UI and ns.UI.RefreshMailButtons then pcall(ns.UI.RefreshMailButtons) end end

-- Brief anfragen. Rückgabe: "filled" | "copy" (Fenster fehlt, Kopierfeld) | "pending" (Briefkasten zu) | "error".
function ns.RequestMail(c, g)
  local L = ns.L
  local m = ns.BuildMail(c, g)
  if not m then
    if ns.Log then ns.Log("WARN", "Brief: kein gültiger Empfänger") end
    return "error"
  end
  if ns.MailIsOpen() then
    if ns.FillMail(m) then
      ns.pendingMail = nil
      ns.Notice(string.format(L.MAIL_FILLED, m.to))
      ns.NotifyMailUI()
      return "filled"
    end
    ns.Notice(L.MAIL_NOFRAMES, "WARN")
    if ns.ShowCopyBox then ns.ShowCopyBox(m.body, string.format(L.MAIL_COPY_HINT, m.to, m.subject)) end
    return "copy"
  end
  ns.pendingMail = { to = m.to, subject = m.subject, body = m.body, t = ns.Clock() }
  if ns.Log then ns.Log("INFO", "Brief an " .. m.to .. " vorgemerkt (Briefkasten zu)") end
  if ns.ShowCopyBox then ns.ShowCopyBox(m.body, L.MAIL_CLOSED_HINT) end
  ns.NotifyMailUI()
  return "pending"
end

-- Nur Text zeigen (Knopf "Text kopieren").
function ns.ShowMailText(c, g)
  local m = ns.BuildMail(c, g)
  if not m then return false end
  if ns.ShowCopyBox then ns.ShowCopyBox(m.body, string.format(ns.L.MAIL_COPY_HINT, m.to, m.subject)) end
  return true
end

-- Klick auf "Brief ausfüllen": nur mit gültigem pendingMail und offenem Briefkasten.
function ns.FillPendingMail()
  local L = ns.L
  local p = ns.PendingMail()
  if not p then ns.NotifyMailUI() return "none" end
  if not ns.MailIsOpen() then return "closed" end
  if ns.FillMail(p) then
    ns.pendingMail = nil
    ns.Notice(string.format(L.MAIL_FILLED, p.to))
    ns.NotifyMailUI()
    return "filled"
  end
  ns.Notice(L.MAIL_NOFRAMES, "WARN")
  if ns.ShowCopyBox then ns.ShowCopyBox(p.body, string.format(L.MAIL_COPY_HINT, p.to, p.subject)) end
  return "copy"
end

-- Briefkasten geöffnet: nur Hinweis, KEIN automatisches Befüllen.
ns.On("MAIL_SHOW", function()
  ns.mailOpen = true
  local p = ns.PendingMail()
  if p then ns.Notice(string.format(ns.L.MAIL_READY, p.to)) end
  ns.NotifyMailUI()
end)
ns.On("MAIL_CLOSED", function() ns.mailOpen = false ns.NotifyMailUI() end)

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

-- ---------------------------------------------------------------- v0.6.0: Zeit und Klassenfarbe (zentral)
-- Relative Zeit: gerade eben / vor 8 Min. / vor 3 Std. / vor 2 Tg.; ab 14 Tagen Datum TT.MM.JJ.
function ns.RelTime(t, nowv)
  local L = ns.L
  if type(t) ~= "number" then return L.NEVER end
  local d = (nowv or (time and time()) or 0) - t
  if d < 60 then return L.AGE_NOW end
  if d < 3600 then return string.format(L.AGE_MIN, math.floor(d / 60)) end
  if d < 86400 then return string.format(L.AGE_H, math.floor(d / 3600)) end
  if d < 14 * 86400 then return string.format(L.AGE_D, math.floor(d / 86400)) end
  local ok, s = pcall(date, "%d.%m.%y", t)
  return ok and s or L.NEVER
end

-- Genaues Datum (für Tooltips)
function ns.ExactTime(t)
  local L = ns.L
  if type(t) ~= "number" then return L.NEVER end
  local ok, s = pcall(date, "%d.%m.%y %H:%M", t)
  return ok and s or L.NEVER
end

-- Klassenfarbe: alle original, nur Schamane (#0070DE, auf Dunkel nur 3,9:1) aufgehellt auf #4DA3FF.
-- Rückgabe r, g, b oder nil bei unbekannter Klasse.
function ns.ClassColor(token)
  if token == "SHAMAN" then return 0x4D / 255, 0xA3 / 255, 1 end
  local col = RAID_CLASS_COLORS and token and RAID_CLASS_COLORS[token]
  if col and col.r then return col.r, col.g, col.b end
  return nil
end

-- ---------------------------------------------------------------- v0.6.0: Einstellungen
-- Fenster-Skalierung 0.8 bis 1.3 (Standard 1.0), in 5-%-Schritten.
function ns.GetScale()
  local s = tonumber(ns.Settings().scale) or 1
  return math.max(0.8, math.min(1.3, s))
end

function ns.SetScale(v)
  v = math.max(0.8, math.min(1.3, tonumber(v) or 1))
  v = math.floor(v * 20 + 0.5) / 20
  ns.Settings().scale = v
  return v
end

-- Patchnotes nach einem Update automatisch zeigen (Standard seit 0.11.2: aus; nur bei ausdrücklichem "an")
function ns.ShowPatchnotesOnUpdate() return ns.Settings().patchnotesOnUpdate == true end

-- Alle Einstellungen auf Standard. Chars, Rezepte und Gilden-Daten bleiben unangetastet.
function ns.ResetSettings()
  local db = ns.DB()
  if not db then return false end
  local oldStyle = ns.GetStyle and ns.GetStyle() or nil
  local syncWasOff = ns.Sync and not ns.Sync.Enabled()
  db.settings = {}
  db.quiet = true
  ns.Settings() -- Standardwerte (minimap.angle) wieder anlegen
  if ns.SetMinimapButtonShown then pcall(ns.SetMinimapButtonShown, true) end
  if syncWasOff and ns.Sync then pcall(ns.Sync.SetEnabled, true) end
  if ns.Requests then pcall(ns.Requests.Announce) end -- Standard: Anfragen an, anderen das REQ-Flag neu melden
  if ns.ResetWindowPlace then ns.ResetWindowPlace() end
  if ns.ApplyScale then ns.ApplyScale() end
  if ns.Theme then pcall(ns.Theme.Apply) end
  local newStyle = ns.GetStyle and ns.GetStyle() or nil -- nach dem Zurücksetzen: Standard (modern)
  if oldStyle and newStyle and oldStyle ~= newStyle and ns.SetStyle then ns.SetStyle(newStyle) end
  return true
end
