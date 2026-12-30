-- The Spike / UI/Theme.lua
-- Farb- und Maß-Token für den Stil "Modern" (eigene Werte, eigener Code). Alle Farben des
-- Stils kommen von hier: jede Region meldet sich mit einem Tokennamen an (Fill / Tint / Ink / Line),
-- Theme.Apply() malt alles neu (Schemawechsel live, kein Reload).
-- Standard im Stil Modern (seit 0.12.0): Schema "Erde", Akzent "Pfirsich". Nacht, Dusk, Gold und Blau bleiben wählbar.
local _, ns = ...
ns = ns or {}
local Theme = {}
ns.Theme = Theme

Theme.MEDIA = "Interface\\AddOns\\TheSpike\\Media\\UI\\"
Theme.SIZES = { 11, 12, 13, 14, 15, 18 } -- Größenleiter (nie unter 11)
Theme.missing = {}                         -- unbekannte Tokennamen (für Tests)

-- ---------------------------------------------------------------- Werte
local SCHEMES = {
  -- Erde: warmes Espresso-Braun, Texttöne ebenfalls warm (überschreiben FIXED)
  earth = { sidebar = "#140A02", footer = "#160B03", bg = "#1B0D03", panel = "#25140A", control = "#2E1B0E", header = "#3C2210",
            text = "#F4E9DC", textDim = "#D3BFA9", textMuted = "#B49A82" },
  dusk  = { sidebar = "#10151F", footer = "#121824", bg = "#161C2A", panel = "#1A2132", control = "#212A3D", header = "#243050" },
  night = { sidebar = "#0A0D14", footer = "#0B0F17", bg = "#0E121B", panel = "#111520", control = "#151B27", header = "#171F33" },
}
local ACCENTS = { peach = "#E0AC84", blue = "#5CC8FF", gold = "#E6B85A" }
local FIXED = {
  onAccent = "#07131C", success = "#6BD999", warning = "#F2B84B", danger = "#F06F6F",
  text = "#F2F5FB", textDim = "#BCC5D8", textMuted = "#8D97AD",
}
-- Washes: Weiß mit Alpha über der Fläche darunter
local WASH = { hover = 0.06, selected = 0.11, border = 0.10, chip = 0.07, track = 0.12, accentHover = 0.18 }
-- abgeleitet: Grundfarbe + Alpha
local TINT = {
  accentWash = { "accent", 0.16 }, accentLine = { "accent", 0.8 },
  successWash = { "success", 0.16 }, warningWash = { "warning", 0.16 },
  dangerWash = { "danger", 0.16 }, dangerHover = { "danger", 0.24 },
}
Theme.SCHEME_LIST = { "earth", "night", "dusk" }
Theme.ACCENT_LIST = { "peach", "gold", "blue" }
Theme.DEFAULT_SCHEME, Theme.DEFAULT_ACCENT = "earth", "peach"
-- Schrift auf dem Akzent: Pfirsich bekommt das dunkle Braun der Erde (Kontrast 9,41), Blau/Gold das kühle Dunkel
local ON_ACCENT = { peach = "#1B0D03" }

local hexCache = {}
local function Hex(s)
  local c = hexCache[s]
  if c then return c[1], c[2], c[3] end
  local r, g, b = s:match("#(%x%x)(%x%x)(%x%x)")
  c = { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 }
  hexCache[s] = c
  return c[1], c[2], c[3]
end

function Theme.Scheme()
  local s = ns.Settings().scheme
  return SCHEMES[s] and s or Theme.DEFAULT_SCHEME
end

function Theme.Accent()
  local a = ns.Settings().accent
  return ACCENTS[a] and a or Theme.DEFAULT_ACCENT
end

-- Token -> r, g, b, a
function Theme.Color(token)
  if token == "onAccent" and ON_ACCENT[Theme.Accent()] then
    local r, g, b = Hex(ON_ACCENT[Theme.Accent()]) return r, g, b, 1
  end
  local hx = SCHEMES[Theme.Scheme()][token] or FIXED[token]
  if hx then local r, g, b = Hex(hx) return r, g, b, 1 end
  if token == "accent" then local r, g, b = Hex(ACCENTS[Theme.Accent()]) return r, g, b, 1 end
  if WASH[token] then return 1, 1, 1, WASH[token] end
  local t = TINT[token]
  if t then local r, g, b = Theme.Color(t[1]) return r, g, b, t[2] end
  if token == "scrim" then return 0, 0, 0, 0.6 end
  if token == "shadow" then return 0, 0, 0, 0.7 end
  Theme.missing[token] = true
  return 1, 0, 1, 1
end

-- Hex-Text eines Tokens (für |cff…-Markup in Texten)
function Theme.Hex(token)
  local r, g, b = Theme.Color(token)
  return string.format("%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- ---------------------------------------------------------------- Painter-Registrierung
local specs = setmetatable({}, { __mode = "k" })    -- Region -> { kind, token, mul }
local watchers = setmetatable({}, { __mode = "k" }) -- Besitzer -> { fn, ... }
local fonts = setmetatable({}, { __mode = "k" })    -- FontString -> Größe

local function PxOf(f)
  local es = 1
  if f and f.GetEffectiveScale then
    local ok, v = pcall(f.GetEffectiveScale, f)
    if ok and type(v) == "number" and v > 0 then es = v end
  end
  local ph
  if type(GetPhysicalScreenSize) == "function" then
    local ok, _, h = pcall(GetPhysicalScreenSize)
    if ok and type(h) == "number" and h > 0 then ph = h end
  end
  if not ph then return 1 end
  local px = (768 / ph) / es
  if px < 0.25 or px > 4 then return 1 end
  return px
end
-- Größe eines physischen Pixels in Einheiten des Frames (Haarlinien)
function Theme.Px(f) return PxOf(f) end

local function Paint(obj, s)
  local r, g, b, a = Theme.Color(s.token)
  a = a * (s.mul or 1)
  local k = s.kind
  if k == "fill" then
    if obj.SetColorTexture then obj:SetColorTexture(r, g, b, a) end
  elseif k == "tint" then
    if obj.tsFont then obj:SetTextColor(r, g, b, a)
    elseif obj.SetVertexColor then obj:SetVertexColor(r, g, b, a) end
  elseif k == "ink" then
    if obj.SetTextColor then obj:SetTextColor(r, g, b, a) end
  elseif k == "line" then
    if obj.SetColorTexture then obj:SetColorTexture(r, g, b, a) end
    local px = PxOf(s.ref or obj)
    if s.vertical then obj:SetWidth(px) else obj:SetHeight(px) end
  end
end

local function Bind(obj, kind, token, mul, extra)
  local s = specs[obj]
  if not s then s = {} specs[obj] = s end
  s.kind, s.token, s.mul = kind, token, mul
  if extra then for k, v in pairs(extra) do s[k] = v end end
  pcall(Paint, obj, s)
  return obj
end

function Theme.Fill(tex, token, mul) return Bind(tex, "fill", token, mul) end   -- Fläche
function Theme.Tint(tex, token, mul) return Bind(tex, "tint", token, mul) end   -- Glyph / Textfarbe
function Theme.Ink(fs, token, mul) return Bind(fs, "ink", token, mul) end      -- Text

-- Haarlinie (1 physischer Pixel). vertical = senkrecht.
function Theme.Line(parent, vertical, token, mul)
  local t = parent:CreateTexture(nil, "BORDER")
  if t.SetSnapToPixelGrid then pcall(t.SetSnapToPixelGrid, t, false) end
  return Bind(t, "line", token or "border", mul, { vertical = vertical and true or false, ref = parent })
end

-- Rahmen aus vier Haarlinien (innen am Frame)
function Theme.Border(f, token, mul)
  local b = { top = Theme.Line(f, false, token, mul), bottom = Theme.Line(f, false, token, mul),
              left = Theme.Line(f, true, token, mul), right = Theme.Line(f, true, token, mul) }
  b.top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)       b.top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  b.bottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0) b.bottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  b.left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)      b.left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  b.right:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)   b.right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  function b.SetShown(v) for _, l in pairs({ b.top, b.bottom, b.left, b.right }) do l:SetShown(v) end end
  function b.SetToken(tok, m) for _, l in pairs({ b.top, b.bottom, b.left, b.right }) do Bind(l, "line", tok, m) end end
  return b
end

-- Eigene Malfunktion eines Besitzers (für Zustände): fn wird sofort und bei jedem Apply gerufen.
function Theme.Watch(owner, fn)
  local list = watchers[owner]
  if not list then list = {} watchers[owner] = list end
  list[#list + 1] = fn
  pcall(fn)
end

-- Alles neu malen (Schema-/Akzentwechsel, Skalierung).
function Theme.Apply()
  for obj, s in pairs(specs) do pcall(Paint, obj, s) end
  for _, list in pairs(watchers) do
    for _, fn in ipairs(list) do pcall(fn) end
  end
end

function Theme.SetScheme(name)
  if not SCHEMES[name] then return false end
  ns.Settings().scheme = name
  Theme.Apply()
  return true
end

function Theme.SetAccent(name)
  if not ACCENTS[name] then return false end
  ns.Settings().accent = name
  Theme.Apply()
  return true
end

-- ---------------------------------------------------------------- Schrift (nur Spielschrift)
local function Clamp(size)
  size = tonumber(size) or 13
  local best = Theme.SIZES[1]
  for _, s in ipairs(Theme.SIZES) do if s <= size then best = s end end
  return best
end

function Theme.NewText(parent, size, token, justify, layer)
  size = Clamp(size)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY", "GameFontNormal")
  local path = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
  local ok, res = pcall(fs.SetFont, fs, path, size, "")
  if not ok or res == false then pcall(fs.SetFontObject, fs, "GameFontNormal") end
  if fs.SetShadowOffset then pcall(fs.SetShadowOffset, fs, 1, -1) end
  if fs.SetShadowColor then pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.9) end
  fs.tsFont, fs.tsSize = true, size
  fonts[fs] = size
  if fs.SetJustifyH then fs:SetJustifyH(justify or "LEFT") end
  if fs.SetWordWrap then pcall(fs.SetWordWrap, fs, false) end
  Bind(fs, "ink", token or "text")
  return fs
end

-- Alle Schriftzeichenfolgen des Stils (Tests: Größe >= 11)
function Theme.Fonts()
  local out = {}
  for fs, size in pairs(fonts) do out[#out + 1] = { fs = fs, size = size } end
  return out
end

-- Spielvorlage (GameFont…) -> Größe + Token, für übernommene Inhalte (Berufe, Rezepte, Patchnotes)
function Theme.FromTemplate(parent, template, justify)
  template = tostring(template or "GameFontHighlightSmall")
  local size = template:find("Small") and 12 or (template:find("Large") and 15 or 13)
  local token = "text"
  if template:find("Disable") then token = "textMuted"
  elseif template:find("NormalSmall") then token = "textDim" end
  return Theme.NewText(parent, size, token, justify)
end

-- ---------------------------------------------------------------- Glyphen und Kapseln
-- Glyph als Textur; scheitert das Laden, steht ein ASCII-Zeichen da (nie ein leeres Quadrat).
local FALLBACK = { check = "v", close = "x", plus = "+", minus = "-", search = "?", reset = "o", dot = "*",
  ["chevron-down"] = "v", ["chevron-up"] = "^", ["chevron-right"] = ">", ["chevron-left"] = "<",
  gear = "*", eye = "o", users = "*", book = "=", note = "=", hammer = "*" }

function Theme.Glyph(parent, name, size, token)
  local tex = parent:CreateTexture(nil, "ARTWORK")
  tex:SetSize(size, size)
  local ok = pcall(tex.SetTexture, tex, Theme.MEDIA .. name)
  if ok then
    tex.tsGlyph = name
    return Bind(tex, "tint", token or "textDim")
  end
  tex:Hide()
  local fs = Theme.NewText(parent, size < 14 and 11 or 13, token or "textDim", "CENTER")
  fs:SetText(FALLBACK[name] or "*")
  fs:SetSize(size, size)
  fs.tsGlyph = name
  return fs
end

-- Breiten der drei Kapselteile (linke Hälfte, gestreckte Mitte, rechte Hälfte); Summe = w
function Theme.CapsuleParts(w, h)
  w = math.max(w, h)
  return h / 2, w - h, h / 2
end

-- Kapsel der festen Höhe h: linke Hälfte + gestreckte Mitte + rechte Hälfte derselben Kreisscheibe.
-- Die Breite folgt dem Frame (cap.frame). Ohne Textur: eine einfache Fläche.
function Theme.Capsule(parent, h, token, mul)
  local cap = { parts = {}, h = h }
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(h)
  cap.frame = f
  local DISC = Theme.MEDIA .. "disc-64"
  local function Part(coordL, coordR)
    local t = f:CreateTexture(nil, "BACKGROUND")
    if t.SetSnapToPixelGrid then pcall(t.SetSnapToPixelGrid, t, false) end
    if t.SetTexelSnappingBias then pcall(t.SetTexelSnappingBias, t, 0) end
    local ok = pcall(t.SetTexture, t, DISC)
    if not ok then return nil end
    t:SetTexCoord(coordL, coordR, 0, 1)
    return t
  end
  local l, m, r = Part(0, 0.5), Part(0.49, 0.51), Part(0.5, 1)
  if l and m and r then
    l:SetSize(h / 2, h)
    r:SetSize(h / 2, h)
    l:SetPoint("LEFT", f, "LEFT", 0, 0)
    r:SetPoint("RIGHT", f, "RIGHT", 0, 0)
    m:SetPoint("TOPLEFT", l, "TOPRIGHT", 0, 0)
    m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT", 0, 0)
    cap.parts = { l, m, r }
    cap.disc = true
  else
    local t = f:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints(f)
    cap.parts = { t }
  end
  function cap.SetToken(tok, mul2)
    for _, t in ipairs(cap.parts) do
      if cap.disc then Bind(t, "tint", tok, mul2) else Bind(t, "fill", tok, mul2) end
    end
  end
  cap.SetToken(token or "chip", mul)
  return cap
end

-- Kreis (Knopf, Statuspunkt) aus der Scheibe
function Theme.Disc(parent, size, token, layer)
  local t = parent:CreateTexture(nil, layer or "OVERLAY")
  t:SetSize(size, size)
  local ok = pcall(t.SetTexture, t, Theme.MEDIA .. "disc-64")
  if ok then return Bind(t, "tint", token) end
  return Bind(t, "fill", token)
end

-- ---------------------------------------------------------------- Bewegung (immer optional)
-- Kurzes Einblenden; scheitert die Animation, ist das Fenster einfach sofort da.
function Theme.FadeIn(f, dur)
  dur = dur or 0.12
  if not (f and f.CreateAnimationGroup) then return false end
  local ok = pcall(function()
    local g = f.tsFade
    if not g then
      g = f:CreateAnimationGroup()
      local a = g:CreateAnimation("Alpha")
      a:SetFromAlpha(0)
      a:SetToAlpha(1)
      a:SetDuration(dur)
      if a.SetSmoothing then a:SetSmoothing("OUT") end
      g:SetScript("OnFinished", function() f:SetAlpha(1) end)
      f.tsFade = g
    end
    g:Stop()
    g:Play()
  end)
  if ok and C_Timer and C_Timer.After then C_Timer.After(dur + 0.3, function() pcall(f.SetAlpha, f, 1) end) end
  return ok
end
