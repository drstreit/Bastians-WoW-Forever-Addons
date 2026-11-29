-- Bastian's Chat, the finder (ADR 0094 decision 6, plan-chat-reboot.md CR2, chat.md "The finder"):
-- a window to find a person again by what they said, their look, when and where the player met
-- them and what they did together, with the player's own note; a star puts them on the board for
-- good. The query is pure (Finder.Run, Finder.Counts); the window follows the approved board's
-- People screen (People.dc.html: 720 by 470, the band, the results, the chosen person).
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local Compat, Model = ns.Compat, ns.Model

local Finder = {}
ns.Finder = Finder

-- lengths in game units (the approved board, 1 unit = 1.2 px there)
Finder.W, Finder.H = 720, 470
Finder.MIN_W, Finder.MIN_H = 700, 380
Finder.RESULTS_W = 372 -- the results' column
Finder.ROW_H = 65 -- a result: 7 + the name 15.6 + 3 + the line 15.6 + 3 + where 13.2 + 7
Finder.FACE, Finder.BADGE = 34, 17 -- a result's portrait and its class badge
Finder.BIG, Finder.BIG_BADGE = 56, 24 -- the chosen person's
Finder.CHIP_H = 20
Finder.CLASS_DOT = 18
Finder.PAD_X, Finder.PAD_Y = 10, 7 -- the band's
Finder.GAP_X, Finder.GAP_Y = 5, 6
Finder.DET_X, Finder.DET_Y, Finder.DET_GAP = 14, 12, 10 -- the chosen person's column
Finder.DEBOUNCE = 0.15 -- seconds after the last key before the search runs
Finder.WEEK = 7 * 86400
Finder.LINES = 6 -- lines with the word under the chosen person, at most

Finder.WHO = { "all", "favs", "waiting", "friends", "guild", "grouped", "strangers" }
Finder.WHO_WORDS = {
  all = "All",
  favs = "Favourites",
  waiting = "Waiting",
  friends = "Friends",
  guild = "Guild",
  grouped = "Grouped with",
  strangers = "Strangers",
}
Finder.WHEN = { "today", "week", "older" }
Finder.WHEN_WORDS = { today = "Today", week = "This week", older = "Older" }
Finder.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
-- a line's place in words (the history's place keys, Levels.Place)
Finder.PLACE_WORDS = {
  whisper = "whisper",
  group = "group",
  guild = "guild",
  officer = "officer",
  nearby = "nearby",
  game = "game",
}
Finder.MET_WORDS = { whisper = "in a whisper", group = "in a group", trade = "trading" }
Finder.DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }

-- ---------------------------------------------------------------------------------------------
-- The query (pure but for People.Seen, itself pure)
-- ---------------------------------------------------------------------------------------------

-- The typed words as a pattern that finds them in any case (the ASCII letters; another letter as
-- typed until CR3's word rules fold the other alphabets). Nil for nothing typed.
function Finder.Pattern(text)
  text = type(text) == "string" and strtrim(text) or ""
  if text == "" then
    return nil
  end
  local pat = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
  pat = pat:gsub("[A-Za-z]", function(c)
    return "[" .. c:lower() .. c:upper() .. "]"
  end)
  return pat
end

local function sameLine(a, b)
  return a.at == b.at and a.text == b.text
end

local function newestFirst(a, b)
  if (a.at or 0) ~= (b.at or 0) then
    return (a.at or 0) > (b.at or 0)
  end
  return (a.text or "") < (b.text or "")
end

-- A person's lines: their conversation (place "whisper", the player's own with `out`), their
-- lines elsewhere (`said`) and `extra` (the history's lines by them); a line in two lists once.
-- `pat`: only the lines it finds. Newest first.
function Finder.LinesOf(c, extra, pat)
  local out = {}
  local function take(l, place)
    if type(l) == "table" and type(l.text) == "string" and (not pat or Model.Strip(l.text):find(pat)) then
      out[#out + 1] = { at = l.at, place = place or l.place, text = l.text, out = l.out }
    end
  end
  for _, l in ipairs(type(c.lines) == "table" and c.lines or {}) do
    take(l, "whisper")
  end
  for _, l in ipairs(type(c.said) == "table" and c.said or {}) do
    take(l)
  end
  for _, l in ipairs(extra or {}) do
    take(l)
  end
  table.sort(out, newestFirst)
  local keep = {}
  for _, l in ipairs(out) do
    if not (keep[#keep] and sameLine(keep[#keep], l)) then
      keep[#keep + 1] = l
    end
  end
  return keep
end

-- How many lines a person has kept (their conversation and elsewhere).
function Finder.Total(c)
  return #(type(c.lines) == "table" and c.lines or {}) + #(type(c.said) == "table" and c.said or {})
end

-- Does the pattern find their name, guild, the zone they were met in, their race or class?
function Finder.FieldsMatch(c, pat)
  local info = type(c.info) == "table" and c.info or {}
  local met = type(c.met) == "table" and c.met or {}
  local fields = { Model.ShortName(c.name), info.guild, met.zone, c.raceName, c.className or info.className }
  for i = 1, 5 do -- not ipairs: an unknown field is nil and the rest must still be read
    local v = fields[i]
    if type(v) == "string" and v:find(pat) then
      return true
    end
  end
  return false
end

-- Is a person of a band's kind? opts: favs (a set of keys), rel(key), waits(key).
function Finder.Is(kind, key, c, opts)
  if kind == "all" then
    return true
  elseif kind == "favs" then
    return opts.favs ~= nil and opts.favs[key] == true
  elseif kind == "waiting" then
    return (c.unread or 0) > 0 or (opts.waits ~= nil and opts.waits(key) == true)
  elseif kind == "grouped" then
    local t = type(c.together) == "table" and c.together or {}
    return type(t.groups) == "table" and (t.groups.n or 0) > 0
  end
  local rel = opts.rel and opts.rel(key) or nil
  if kind == "friends" then
    return rel == "friend" or rel == "bnet"
  elseif kind == "guild" then
    return rel == "guild"
  elseif kind == "strangers" then
    return rel == "stranger"
  end
  return false
end

-- Does a person pass the band: who, when (today: since `dayStart`; this week; older), the classes
-- chosen (none: all; `opts.classOf(key, c)` the client's answer for their GUID), the zone they were
-- met in?
function Finder.Takes(key, c, opts)
  if opts.who and opts.who ~= "all" and not Finder.Is(opts.who, key, c, opts) then
    return false
  end
  if opts.when then
    local at = ns.People.Seen(c)
    local now = opts.now or time()
    if opts.when == "today" and not (at and at >= (opts.dayStart or now)) then
      return false
    elseif opts.when == "week" and not (at and now - at < Finder.WEEK) then
      return false
    elseif opts.when == "older" and at and now - at < Finder.WEEK then
      return false
    end
  end
  if opts.classes and next(opts.classes) ~= nil then
    local class = (opts.classOf and opts.classOf(key, c))
      or c.class
      or (type(c.info) == "table" and c.info.class)
    if not (type(class) == "string" and opts.classes[class:upper()]) then
      return false
    end
  end
  if opts.zone then
    local met = type(c.met) == "table" and c.met or {}
    if met.zone ~= opts.zone then
      return false
    end
  end
  return true
end

-- The people the band and the words find: opts = { text, who, when, classes, zone, now, dayStart,
-- favs, rel, waits, hist = function(pattern) -> { [key] = { lines } } }. -> { results = { { key,
-- c, at, hits = { lines newest first }, hit, total } }, lines (the lines found), said (every
-- person found by a line), pattern, extra (the history's lines found) }; newest first.
function Finder.Run(people, opts)
  opts = opts or {}
  local pat = Finder.Pattern(opts.text)
  local extra = pat and opts.hist and opts.hist(pat) or {}
  local results, lines, said = {}, 0, pat ~= nil
  for key, c in pairs(type(people) == "table" and people or {}) do
    if type(c) == "table" and Finder.Takes(key, c, opts) then
      local entry
      if pat then
        local hits = Finder.LinesOf(c, extra[key], pat)
        if #hits > 0 or Finder.FieldsMatch(c, pat) then
          entry =
            { key = key, c = c, hits = hits, hit = hits[1], at = hits[1] and hits[1].at or ns.People.Seen(c) }
          lines = lines + #hits
          said = said and #hits > 0
        end
      else
        local last = c.lines and c.lines[#c.lines] or nil
        local elsewhere = c.said and c.said[#c.said] or nil
        if elsewhere and (not last or (elsewhere.at or 0) > (last.at or 0)) then
          last = elsewhere
        end
        entry = { key = key, c = c, hits = {}, at = ns.People.Seen(c) }
        if last then
          entry.hit = { at = last.at, place = last.place or "whisper", text = last.text, out = last.out }
        end
      end
      if entry then
        entry.total = Finder.Total(c)
        results[#results + 1] = entry
      end
    end
  end
  table.sort(results, function(a, b)
    if (a.at or 0) ~= (b.at or 0) then
      return (a.at or 0) > (b.at or 0)
    end
    return a.key < b.key
  end)
  return { results = results, lines = lines, said = said and #results > 0, pattern = pat, extra = extra }
end

-- How many people each kind of the band holds (the words and the other filters aside).
function Finder.Counts(people, opts)
  local out = {}
  for _, kind in ipairs(Finder.WHO) do
    out[kind] = 0
  end
  for key, c in pairs(type(people) == "table" and people or {}) do
    if type(c) == "table" then
      for _, kind in ipairs(Finder.WHO) do
        if Finder.Is(kind, key, c, opts or {}) then
          out[kind] = out[kind] + 1
        end
      end
    end
  end
  return out
end

-- The zones people were met in, the most first, then by name.
function Finder.Zones(people)
  local n = {}
  for _, c in pairs(type(people) == "table" and people or {}) do
    local zone = type(c) == "table" and type(c.met) == "table" and c.met.zone or nil
    if type(zone) == "string" and zone ~= "" then
      n[zone] = (n[zone] or 0) + 1
    end
  end
  local zones = {}
  for zone in pairs(n) do
    zones[#zones + 1] = zone
  end
  table.sort(zones, function(a, b)
    if n[a] ~= n[b] then
      return n[a] > n[b]
    end
    return a < b
  end)
  return zones, n
end

-- "today 21:08", "yesterday 21:08", "Sun 19:40" within a week, else "18.11. 19:40" (and the year
-- when it is not this one's).
function Finder.When(t, now)
  if type(t) ~= "number" then
    return ""
  end
  now = now or time()
  local hm = date("%H:%M", t)
  local day, today = date("%Y-%m-%d", t), date("%Y-%m-%d", now)
  if day == today then
    return L["today %s"]:format(hm)
  elseif day == date("%Y-%m-%d", now - 86400) then
    return L["yesterday %s"]:format(hm)
  elseif now - t < Finder.WEEK then
    return L[Finder.DAYS[tonumber(date("%w", t)) + 1]] .. " " .. hm
  elseif date("%Y", t) == date("%Y", now) then
    return date("%d.%m.", t) .. " " .. hm
  end
  return date("%d.%m.%Y", t)
end

-- A line's place in words: "whisper", "Trade", "guild", ...
function Finder.PlaceWords(place)
  if type(place) ~= "string" then
    return ""
  end
  if place:sub(1, 3) == "ch:" then
    return place:sub(4)
  end
  local w = Finder.PLACE_WORDS[place]
  return w and L[w] or place
end

-- The plain text of a line with the found words in `code` (a colour code) and back: links shown
-- by their words, never cut inside a code.
function Finder.Marked(text, pat, code)
  local plain = Model.Strip(text or "")
  if not pat or not code then
    return plain
  end
  local out, from = {}, 1
  while true do
    local a, b = plain:find(pat, from)
    if not a or b < a then
      break
    end
    out[#out + 1] = plain:sub(from, a - 1)
    out[#out + 1] = code .. plain:sub(a, b) .. "|r"
    from = b + 1
  end
  out[#out + 1] = plain:sub(from)
  return table.concat(out)
end

-- ---------------------------------------------------------------------------------------------
-- What the window shows: the state of the band and the words, the results
-- ---------------------------------------------------------------------------------------------

local win -- the window (Bastians.UI.Window)
local parts = {} -- its parts
local state = { text = "", who = "all", when = nil, classes = {}, zone = nil, chosen = nil }
local found -- the last Finder.Run
local pending -- a search waits for the last key

local function P()
  return ns.People
end

local function favSet()
  local set = {}
  for _, key in ipairs(ns.Board.Settings().favs) do
    set[key] = true
  end
  return set
end

-- The history's lines by the people that the pattern finds: { [key] = { lines } }.
local function historyHits(pat)
  local db = ns.Chat.History and ns.Chat.History()
  if not db then
    return {}
  end
  local keyOf = {}
  local out = {}
  local function scan(list)
    for _, l in ipairs(list) do
      local who = type(l) == "table" and l.who
      if type(who) == "string" then
        local key = keyOf[who]
        if key == nil then
          key = P().KeyFor(who) or false
          keyOf[who] = key
        end
        if key and type(l.text) == "string" and Model.Strip(l.text):find(pat) then
          out[key] = out[key] or {}
          table.insert(out[key], l)
        end
      end
    end
  end
  for _, kind in ipairs({ "public", "party", "raid" }) do
    scan(db[kind] or {})
  end
  for _, list in pairs(db.guild or {}) do
    scan(list)
  end
  return out
end

-- The options of the query as the window holds them.
function Finder.Options(now)
  now = now or time()
  local t = date("*t", now)
  local dayStart = now - ((t.hour or 0) * 3600 + (t.min or 0) * 60 + (t.sec or 0))
  return {
    text = state.text,
    who = state.who,
    when = state.when,
    classes = state.classes,
    zone = state.zone,
    now = now,
    dayStart = dayStart,
    favs = favSet(),
    rel = P().Rel,
    waits = P().Waits,
    classOf = function(key)
      local look = ns.Board.LookOf(key)
      return look and look.class or nil
    end,
    hist = historyHits,
  }
end

function Finder.State()
  return state
end

-- The results shown (for tests and the probe): the keys in their order.
function Finder.Found()
  local out = {}
  for _, r in ipairs(found and found.results or {}) do
    out[#out + 1] = r.key
  end
  return out
end

function Finder.Last()
  return found
end

-- ---------------------------------------------------------------------------------------------
-- The window's parts
-- ---------------------------------------------------------------------------------------------

local function disc(frame, d, layer, sub)
  local t = frame:CreateTexture(nil, layer, nil, sub)
  t:SetTexture(S.DISC)
  t:SetSize(d, d)
  t:SetPoint("CENTER", frame, "CENTER", 0, 0)
  return t
end

-- A word of the band ("who", "when"): the labels' small capitals, muted.
local function label(parent, text)
  local fs = S.SetRole(S.text(parent, 11, S.C.muted), "bookCaps")
  fs:SetText(S.SmallCaps(text))
  return fs
end

-- A chip of the band (the board's .chip): a pill's edge, its words and a count; filled in the
-- accent while chosen. `glyph`: a pictogram before the words (the favourites' star).
local function newChip(parent, onClick, glyph)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(Finder.CHIP_H)
  c.fill = S.roundFill(c, S.C.accent, "pill")
  c.edges = S.roundEdges(c, S.C.line, "pill")
  if glyph then
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(11, 11)
    c.icon:SetTexture(B.UI.GLYPH_PATHS[glyph])
  end
  c.text = S.SetRole(S.text(c, 11, S.C.text), "bookSans")
  c.text:SetWordWrap(false)
  c.count = S.SetRole(S.text(c, 11, S.C.muted), "bookSans")
  c:SetScript("OnClick", function(self)
    onClick(self)
  end)
  return c
end

-- Draws a chip: its words, its count (nil: none), chosen or not. -> its width.
local function fillChip(c, words, count, on)
  local x = 8
  if c.icon then
    c.icon:ClearAllPoints()
    c.icon:SetPoint("LEFT", c, "LEFT", x, 0)
    S.tint(c.icon, on and S.Tok(c, "bg") or S.Tok(c, "accent"))
    x = x + 11 + 4
  end
  c.text:SetText(words)
  c.text:ClearAllPoints()
  c.text:SetPoint("LEFT", c, "LEFT", x, 0)
  x = x + (c.text:GetStringWidth() or 30)
  if count then
    c.count:SetText(tostring(count))
    c.count:ClearAllPoints()
    c.count:SetPoint("LEFT", c.text, "RIGHT", 4, 0)
    c.count:Show()
    x = x + 4 + (c.count:GetStringWidth() or 8)
  else
    c.count:Hide()
  end
  S.tint(c.fill, S.Tok(c, "accent"), on and 1 or 0)
  S.tint(c.edges, on and S.Tok(c, "accent") or S.Tok(c, "line"))
  S.ink(c.text, on and S.Tok(c, "bg") or S.Tok(c, "text"))
  S.ink(c.count, on and S.Tok(c, "bg") or S.Tok(c, "muted"))
  c.on = on and true or nil
  local w = math.floor(x + 8 + 0.5)
  c:SetWidth(w)
  c.fill:Layout() -- the pill's ends follow the width it got now
  c.edges:Layout()
  return w
end

-- A class's round badge of the band; a gold ring around it while chosen.
local function newClassDot(parent, class)
  local d = CreateFrame("Button", nil, parent)
  d:SetSize(Finder.CLASS_DOT, Finder.CLASS_DOT)
  d.class = class
  d.ring = disc(d, Finder.CLASS_DOT + 6, "BACKGROUND", 1)
  d.gap = disc(d, Finder.CLASS_DOT + 3, "BACKGROUND", 2)
  d.pic = d:CreateTexture(nil, "ARTWORK")
  d.pic:SetAllPoints(d)
  d.pic:SetTexture(B.UI.IconTexture(ns.Faces.CLASSES[class]))
  S.tint(d.ring, S.C.accent)
  S.tint(d.gap, S.C.panel)
  d.tipNow = true
  d:SetScript("OnEnter", S.TipEnter)
  d:SetScript("OnLeave", S.TipLeave)
  d:SetScript("OnClick", function(self)
    Finder.ToggleClass(self.class)
  end)
  return d
end

-- A person's portrait with its class badge at the foot (the board's .face and .cls).
local function newPortrait(parent, size, badge, kind)
  local f = ns.Board.NewFace(parent, size, kind)
  f.badge = f:CreateTexture(nil, "OVERLAY")
  f.badge:SetSize(badge, badge)
  f.badgeSize = badge
  return f
end

local function paintPortrait(f, key, live)
  local c = P().Convo(key)
  ns.Board.PaintFace(f, key, false)
  local unit = live and c and not P().IsBNet(key) and Compat.UnitOf(c.name)
  if unit and Compat.Portrait(f.pic, unit) then
    f.pic:SetTexCoord(0, 1, 0, 1) -- the person nearby: the game's live portrait (owner's Q6)
    f.live = true
  else
    f.live = nil
  end
  local look = ns.Board.LookOf(key) or {}
  local kind = type(look.class) == "string" and ns.Faces.CLASSES[look.class:upper()]
  f.badge:ClearAllPoints()
  local off = math.floor(f.badgeSize / 3 + 0.5)
  f.badge:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", off, -off + 1)
  if kind then
    f.badge:SetTexture(B.UI.IconTexture(kind))
    f.badge:Show()
  else
    f.badge:Hide()
  end
end

-- The name in the client's class colour, else the whisper's.
local function inkName(fs, key)
  local look = ns.Board.LookOf(key) or {}
  local r, g, b = Compat.ClassColor(look.class)
  if r then
    S.inked[fs] = nil
    fs:SetTextColor(r, g, b) -- the client's class colour, a value
  else
    S.ink(fs, S.Tok(fs, "chanWhisper"))
  end
end

-- "Dwarf Warrior 23 · <Iron Vigil>": the parts known; `long`: "Dwarf Warrior, level 23".
function Finder.WhoWords(c, long)
  local info = type(c.info) == "table" and c.info or {}
  local who = {}
  if c.raceName then
    who[#who + 1] = c.raceName
  end
  local className = c.className or info.className
  if className then
    who[#who + 1] = className
  end
  local first = table.concat(who, " ")
  if info.level then
    if long then
      first = first ~= "" and L["%s, level %d"]:format(first, info.level) or L["level %d"]:format(info.level)
    else
      first = first ~= "" and (first .. " " .. info.level) or L["level %d"]:format(info.level)
    end
  end
  local parts_ = {}
  if first ~= "" then
    parts_[#parts_ + 1] = first
  end
  if info.guild then
    parts_[#parts_ + 1] = "<" .. info.guild .. ">"
  end
  return table.concat(parts_, " · ")
end

-- A result's row (the board's .pr).
local function makeRow(parent)
  local f = CreateFrame("Button", nil, parent)
  f.wash = S.fill(f, S.C.accent, "BACKGROUND")
  f.bar = S.fill(f, S.C.accent, "BORDER")
  f.bar:ClearAllPoints()
  f.bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  f.bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  f.bar:SetWidth(3)
  f.hl = S.fill(f, S.C.hover, "HIGHLIGHT")
  f.face = newPortrait(f, Finder.FACE, Finder.BADGE, "find")
  f.face:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -7)
  f.name = S.SetRole(S.text(f, 13, S.C.text), "bookSans")
  f.name:SetWordWrap(false)
  f.name:SetPoint("TOPLEFT", f, "TOPLEFT", 10 + Finder.FACE + 10, -8)
  f.who = S.SetRole(S.text(f, 11, S.C.muted), "bookSans")
  f.who:SetWordWrap(false)
  f.who:SetJustifyH("LEFT")
  f.star = CreateFrame("Button", nil, f)
  f.star:SetSize(16, 16)
  f.star:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -7)
  f.star.icon = f.star:CreateTexture(nil, "ARTWORK")
  f.star.icon:SetAllPoints(f.star)
  f.star.icon:SetTexture(B.UI.GLYPH_PATHS.star)
  f.star.tipNow = true
  f.star:SetScript("OnEnter", S.TipEnter)
  f.star:SetScript("OnLeave", S.TipLeave)
  f.star:SetScript("OnClick", function(self)
    local key = self:GetParent().key
    if key then
      Finder.ToggleFav(key)
    end
  end)
  f.wait = CreateFrame("Frame", nil, f)
  f.wait:SetHeight(14)
  f.wait:SetPoint("TOPRIGHT", f.star, "BOTTOMRIGHT", 0, -6)
  f.wait.fill = S.roundFill(f.wait, S.C.folioSeal, "pill")
  f.wait.text = S.SetRole(S.text(f.wait, 10, S.C.folioSealText), "bookSans")
  f.wait.text:SetPoint("CENTER", f.wait, "CENTER", 0, 0)
  f.wait.text:SetText(L["waits"])
  f.who:SetPoint("LEFT", f.name, "RIGHT", 6, 0)
  f.who:SetPoint("RIGHT", f.star, "LEFT", -6, 0)
  f.line = S.SetRole(S.text(f, 12, S.C.text), "bookSans")
  f.line:SetWordWrap(false)
  f.line:SetJustifyH("LEFT")
  f.line:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
  f.line:SetPoint("RIGHT", f.wait, "LEFT", -6, 0)
  f.where = S.SetRole(S.text(f, 11, S.C.dim), "bookSans")
  f.where:SetWordWrap(false)
  f.where:SetJustifyH("LEFT")
  f.where:SetPoint("TOPLEFT", f.line, "BOTTOMLEFT", 0, -3)
  f.where:SetPoint("RIGHT", f, "RIGHT", -10, 0)
  f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  f:SetScript("OnClick", function(self, button)
    if not self.key then
      return
    end
    if button == "RightButton" then
      Finder.Menu(self.key, self)
    else
      Finder.Choose(self.key)
    end
  end)
  f:SetScript("OnDoubleClick", function(self)
    if self.key then
      Finder.Whisper(self.key)
    end
  end)
  return f
end

-- "whisper · today 21:08 · Westfall": a line's place and time, the zone they were met in when the
-- line is the meeting's.
local function whereWords(r)
  local hit = r.hit
  if not hit then
    local met = type(r.c.met) == "table" and r.c.met or nil
    if met then
      return L["met %s"]:format(Finder.When(met.at)) .. (met.zone and (" · " .. met.zone) or "")
    end
    return ""
  end
  return Finder.PlaceWords(hit.place) .. " · " .. Finder.When(hit.at)
end

local function fillRow(f, r)
  local key, c = r.key, r.c
  f.key = key
  local on = state.chosen == key
  S.tint(f.wash, S.Tok(f, "accent"), on and 0.11 or 0)
  f.bar:SetShown(on)
  paintPortrait(f.face, key, false)
  f.name:SetText(Model.ShortName(c.name or key))
  inkName(f.name, key)
  f.who:SetText(Finder.WhoWords(c))
  local fav = favSet()[key] == true
  S.tint(f.star.icon, fav and S.Tok(f, "accent") or S.Tok(f, "dim"))
  f.star.tip = fav and L["No longer a favourite"] or L["Favourite: on the board for good"]
  f.star:SetShown(not P().IsBNet(key))
  local waits = Finder.Is("waiting", key, c, { waits = P().Waits })
  if waits then
    f.wait:SetWidth(math.max(30, (f.wait.text:GetStringWidth() or 24) + 10))
    f.wait:Show()
  else
    f.wait:SetWidth(1)
    f.wait:Hide()
  end
  local hit = r.hit
  local text = hit and Finder.Marked(hit.text, found and found.pattern, S.H.accent) or L["No line yet"]
  if hit and hit.out then
    text = L["You"] .. ": " .. text
  end
  f.line:SetText(text)
  f.where:SetText(whereWords(r))
  return Finder.ROW_H
end

Finder.KINDS = {
  fperson = {
    make = makeRow,
    fill = function(f, item)
      return fillRow(f, item.r)
    end,
  },
}

-- ---------------------------------------------------------------------------------------------
-- Building the window
-- ---------------------------------------------------------------------------------------------

local function buildBand(c)
  local band = CreateFrame("Frame", nil, c)
  band:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
  band:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
  band:SetHeight(2 * Finder.PAD_Y + 2 * Finder.CHIP_H + Finder.GAP_Y)
  band.ground = S.fill(band, S.C.panel, "BACKGROUND")
  band.rule = S.fill(band, S.C.line, "BORDER")
  band.rule:ClearAllPoints()
  band.rule:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT", 0, 0)
  band.rule:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT", 0, 0)
  band.rule:SetHeight(1)
  band.who = label(band, L["who"])
  band.chips = {}
  for _, kind in ipairs(Finder.WHO) do
    band.chips[kind] = newChip(band, function()
      Finder.SetWho(kind)
    end, kind == "favs" and "star" or nil)
  end
  band.when = label(band, L["when"])
  band.whens = {}
  for _, kind in ipairs(Finder.WHEN) do
    band.whens[kind] = newChip(band, function()
      Finder.SetWhen(state.when ~= kind and kind or nil)
    end)
  end
  band.sep1 = S.fill(band, S.C.line, "ARTWORK")
  band.class = label(band, L["class"])
  band.dots = {}
  for _, class in ipairs(Finder.CLASSES) do
    band.dots[class] = newClassDot(band, class)
  end
  band.sep2 = S.fill(band, S.C.line, "ARTWORK")
  band.met = label(band, L["met in"])
  band.zone = S.action(band, {
    label = L["any zone"],
    menu = true,
    boxed = true,
    height = Finder.CHIP_H,
    size = 11,
    pad = 7,
    role = "bookSans",
    onClick = function(self)
      Finder.ZoneMenu(self)
    end,
  })
  return band
end

local function buildDetail(c)
  local d = CreateFrame("Frame", nil, c)
  d.face = newPortrait(d, Finder.BIG, Finder.BIG_BADGE, "big")
  d.face:SetPoint("TOPLEFT", d, "TOPLEFT", Finder.DET_X, -Finder.DET_Y)
  d.name = S.SetRole(S.text(d, 20, S.C.text), "bookDisplay")
  d.name:SetWordWrap(false)
  d.name:SetJustifyH("LEFT")
  d.name:SetPoint("TOPLEFT", d.face, "TOPRIGHT", 13, -2)
  d.name:SetPoint("RIGHT", d, "RIGHT", -Finder.DET_X, 0)
  d.who = S.SetRole(S.text(d, 12, S.C.muted), "bookSans")
  d.who:SetWordWrap(false)
  d.who:SetJustifyH("LEFT")
  d.who:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -4)
  d.who:SetPoint("RIGHT", d, "RIGHT", -Finder.DET_X, 0)
  d.seen = S.SetRole(S.text(d, 12, S.C.muted), "bookSans")
  d.seen:SetWordWrap(false)
  d.seen:SetJustifyH("LEFT")
  d.seen:SetPoint("TOPLEFT", d.who, "BOTTOMLEFT", 0, -4)
  d.seen:SetPoint("RIGHT", d, "RIGHT", -Finder.DET_X, 0)
  local function act(spec)
    spec.height, spec.size, spec.glyph, spec.pad = 22, 11, 12, 9
    spec.role = spec.role or "bookSans"
    spec.boxed = true
    return S.action(d, spec)
  end
  d.whisper = act({
    icon = "chat_nearby",
    label = L["Whisper"],
    primary = true,
    onClick = function()
      if state.chosen then
        Finder.Whisper(state.chosen)
      end
    end,
  })
  d.whisper:SetPoint("TOPLEFT", d.face, "BOTTOMLEFT", 0, -Finder.DET_GAP - 2)
  d.fav = act({
    icon = "star",
    label = L["Favourite"],
    toggle = true,
    onClick = function()
      if state.chosen then
        Finder.ToggleFav(state.chosen)
      end
    end,
  })
  d.fav:SetPoint("LEFT", d.whisper, "RIGHT", 6, 0)
  d.invite = act({
    icon = "invite",
    label = L["Invite"],
    onClick = function()
      local p = state.chosen and P().Convo(state.chosen)
      if p and not P().IsBNet(state.chosen) then
        Compat.Invite(p.name)
      end
    end,
  })
  d.invite:SetPoint("LEFT", d.fav, "RIGHT", 6, 0)
  d.more = act({
    icon = "more",
    label = L["More"],
    only = true,
    onClick = function(self)
      if state.chosen then
        Finder.Menu(state.chosen, self)
      end
    end,
  })
  d.more:SetPoint("LEFT", d.invite, "RIGHT", 6, 0)
  -- met, together, talked about: a word in the labels' small capitals, its value beside it
  d.keys, d.values = {}, {}
  for i, word in ipairs({ "met", "together", "talked about" }) do
    d.keys[i] = label(d, L[word])
    d.keys[i]:SetJustifyH("LEFT")
    d.values[i] = S.SetRole(S.text(d, 12, S.C.text), "bookSans")
    d.values[i]:SetJustifyH("LEFT")
    d.values[i]:SetWordWrap(false)
  end
  d.topics = {}
  -- the note, written in place (the board's dashed box; Core's edge is solid)
  d.note = S.search(d, L["Your note: what you want to remember of them"], true)
  d.note.face:Hide()
  if d.note.lens then
    d.note.lens:Hide()
  end
  d.note:SetScript("OnEditFocusLost", function(self)
    if self.key then
      P().SetNote(self.key, self:GetText())
    end
  end)
  d.note:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
  end)
  d.note:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    self.clear:SetShown(false)
  end)
  d.lines = label(d, "")
  d.lines:SetJustifyH("LEFT")
  d.quotes = {}
  d.empty = S.SetRole(S.text(d, 12, S.C.dim), "bookSans")
  d.empty:SetPoint("CENTER", d, "CENTER", 0, 0)
  d.empty:SetWidth(260)
  d.empty:SetJustifyH("CENTER")
  return d
end

local function build()
  local m = ns.mod
  local char = m.db.char
  char.peopleWin = type(char.peopleWin) == "table" and char.peopleWin or {} -- its place and size
  win = B.UI.Window("BastiansChatPeople", {
    module = "Chat",
    title = L["Bastian's Chat · People"],
    width = Finder.W,
    height = Finder.H,
    minWidth = Finder.MIN_W,
    minHeight = Finder.MIN_H,
    db = char.peopleWin,
    strata = "DIALOG",
    onResize = function(_, sizing)
      if not sizing then
        Finder.Layout()
      end
    end,
  })
  local head = win.head
  parts.pic = head:CreateTexture(nil, "ARTWORK")
  parts.pic:SetSize(16, 16)
  parts.pic:SetTexture(B.UI.IconTexture("chat_people"))
  parts.title = S.SetRole(S.text(head, 13, S.C.accent), "bookCaps")
  parts.title:SetText(L["People"])
  parts.box = S.search(head, L["a word they said, a name, a zone, a guild"], true)
  parts.box:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    self.clear:SetShown(text ~= "")
    Finder.Search(text, true)
  end)
  parts.box:SetScript("OnEnterPressed", function(self)
    Finder.Search(self:GetText() or "")
    self:ClearFocus()
  end)
  parts.count = S.SetRole(S.text(head, 11, S.C.muted), "bookSans")
  parts.count:SetWordWrap(false)
  local c = win.content
  parts.band = buildBand(c)
  parts.results = CreateFrame("Frame", nil, c)
  parts.results:SetPoint("TOPLEFT", parts.band, "BOTTOMLEFT", 0, 0)
  parts.results:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 0, 0)
  parts.results:SetWidth(Finder.RESULTS_W)
  parts.rule = S.fill(parts.results, S.C.line, "BORDER")
  parts.rule:ClearAllPoints()
  parts.rule:SetPoint("TOPRIGHT", parts.results, "TOPRIGHT", 0, 0)
  parts.rule:SetPoint("BOTTOMRIGHT", parts.results, "BOTTOMRIGHT", 0, 0)
  parts.rule:SetWidth(1)
  parts.rcount = S.SetRole(S.text(parts.results, 11, S.C.muted), "bookSans")
  parts.rcount:SetWordWrap(false)
  parts.rcount:SetJustifyH("LEFT")
  parts.rcount:SetPoint("TOPLEFT", parts.results, "TOPLEFT", 10, -7)
  parts.rcount:SetPoint("RIGHT", parts.results, "RIGHT", -10, 0)
  parts.area = CreateFrame("Frame", nil, parts.results)
  parts.area:SetPoint("TOPLEFT", parts.results, "TOPLEFT", 0, -24)
  parts.area:SetPoint("BOTTOMRIGHT", parts.results, "BOTTOMRIGHT", -1, 0)
  parts.list = B.UI.VirtualList.New(parts.area, { kinds = Finder.KINDS })
  parts.none = S.SetRole(S.text(parts.area, 12, S.C.dim), "bookSans")
  parts.none:SetPoint("TOP", parts.area, "TOP", 0, -30)
  parts.none:SetWidth(Finder.RESULTS_W - 40)
  parts.none:SetJustifyH("CENTER")
  parts.detail = buildDetail(c)
  parts.detail:SetPoint("TOPLEFT", parts.results, "TOPRIGHT", 0, 0)
  parts.detail:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
  win.frame:HookScript("OnShow", function()
    Finder.Layout()
    Finder.Draw()
  end)
  ns.View.Dress(win)
end

-- ---------------------------------------------------------------------------------------------
-- Laying it out and drawing it
-- ---------------------------------------------------------------------------------------------

-- The head: the People tile and its name (the strip of the game's frame names the window), the
-- search line as wide as the head allows, the count at its right.
local function layHead()
  local head = win.head
  local x = win:HeadStart()
  local framed = win.gameFramed or win.stripless
  parts.pic:ClearAllPoints()
  parts.title:ClearAllPoints()
  if framed then
    parts.pic:SetPoint("LEFT", head, "LEFT", x, 0)
    parts.pic:Show()
    x = x + 16 + 7
    parts.title:SetPoint("LEFT", head, "LEFT", x, 0)
    parts.title:Show()
    x = x + (parts.title:GetStringWidth() or 50) + 7
  else
    parts.pic:Hide()
    parts.title:Hide()
  end
  local first, room = win:HeadEnd()
  parts.count:ClearAllPoints()
  if first then
    parts.count:SetPoint("RIGHT", first, "LEFT", -8, 0)
  else
    parts.count:SetPoint("RIGHT", head, "RIGHT", -(room or 10), 0)
  end
  parts.box:ClearAllPoints()
  parts.box:SetPoint("LEFT", head, "LEFT", x, 0)
  parts.box:SetPoint("RIGHT", parts.count, "LEFT", -7, 0)
end

-- The band's two rows: who; when, class, met in.
local function layBand()
  local band = parts.band
  local x, y = Finder.PAD_X, -Finder.PAD_Y
  local function place(widget, w, gap)
    widget:ClearAllPoints()
    widget:SetPoint(
      "TOPLEFT",
      band,
      "TOPLEFT",
      x,
      y - (Finder.CHIP_H - (widget:GetHeight() or Finder.CHIP_H)) / 2
    )
    x = x + w + (gap or Finder.GAP_X)
  end
  local function word(fs)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", band, "TOPLEFT", x, y - Finder.CHIP_H / 2)
    x = x + (fs:GetStringWidth() or 24) + 6
  end
  word(band.who)
  for _, kind in ipairs(Finder.WHO) do
    local chip = band.chips[kind]
    place(chip, chip:GetWidth() or 60)
  end
  x, y = Finder.PAD_X, -Finder.PAD_Y - Finder.CHIP_H - Finder.GAP_Y
  word(band.when)
  for _, kind in ipairs(Finder.WHEN) do
    local chip = band.whens[kind]
    place(chip, chip:GetWidth() or 60)
  end
  local function sep(t)
    x = x + 3
    t:ClearAllPoints()
    t:SetSize(1, 16)
    t:SetPoint("LEFT", band, "TOPLEFT", x, y - Finder.CHIP_H / 2)
    x = x + 1 + 3 + Finder.GAP_X
  end
  sep(band.sep1)
  word(band.class)
  for _, class in ipairs(Finder.CLASSES) do
    local d = band.dots[class]
    d:ClearAllPoints()
    d:SetPoint("LEFT", band, "TOPLEFT", x, y - Finder.CHIP_H / 2)
    x = x + Finder.CLASS_DOT + Finder.GAP_X
  end
  sep(band.sep2)
  word(band.met)
  place(band.zone, band.zone:GetWidth() or 80)
end

function Finder.Layout()
  if not win then
    return
  end
  layHead()
  layBand()
  -- the sizes set beside the anchors (the mock lays nothing out from anchors, as in Board.Layout)
  local frame = win.frame
  local top, side, bottom = win:Insets()
  local cw = math.max(0, (frame:GetWidth() or 0) - 2 * side)
  local ch = math.max(0, (frame:GetHeight() or 0) - top - bottom)
  local bandH = parts.band:GetHeight() or 0
  parts.band:SetWidth(cw)
  parts.results:SetSize(Finder.RESULTS_W, math.max(0, ch - bandH))
  local lh = math.max(0, ch - bandH - 24)
  parts.area:SetSize(Finder.RESULTS_W - 1, lh)
  parts.list.scroll:SetSize(math.max(1, Finder.RESULTS_W - 1 - B.UI.VirtualList.BAR_ROOM), lh)
  parts.list:Layout()
  parts.detail:SetSize(math.max(0, cw - Finder.RESULTS_W), math.max(0, ch - bandH))
  parts.box:SetWidth(math.max(80, (parts.box:GetWidth() or 0)))
end

-- The band's counts and choices.
local function drawBand()
  local band = parts.band
  local counts = Finder.Counts(P().All(), Finder.Options())
  for _, kind in ipairs(Finder.WHO) do
    fillChip(band.chips[kind], L[Finder.WHO_WORDS[kind]], counts[kind], state.who == kind)
  end
  for _, kind in ipairs(Finder.WHEN) do
    fillChip(band.whens[kind], L[Finder.WHEN_WORDS[kind]], nil, state.when == kind)
  end
  for _, class in ipairs(Finder.CLASSES) do
    local d = band.dots[class]
    local on = state.classes[class] == true
    d.ring:SetShown(on)
    d.gap:SetShown(on)
    d.pic:SetAlpha((next(state.classes) == nil or on) and 1 or 0.45)
    d.tip = (rawget(_G, "LOCALIZED_CLASS_NAMES_MALE") or {})[class] or class
  end
  band.zone:SetLabel(state.zone or L["any zone"])
  layBand()
  return counts
end

-- "5 people said "boomstick" · 8 lines · newest first".
local function countWords(f)
  local n = #f.results
  local people = n == 1 and L["1 person"] or L["%d people"]:format(n)
  local bold = S.H.text .. people .. "|r"
  if not f.pattern then
    return L["%s · newest first"]:format(bold)
  elseif f.said then
    return L['%s said "%s" · %d lines · newest first']:format(bold, strtrim(state.text), f.lines)
  end
  return L['%s match "%s" · %d lines · newest first']:format(bold, strtrim(state.text), f.lines)
end

-- "6 whispers · one trade, 2g 10s · grouped 3 times": what they did together.
function Finder.TogetherWords(c)
  local bits = {}
  local whispers = #(type(c.lines) == "table" and c.lines or {})
  if whispers > 0 then
    bits[#bits + 1] = whispers == 1 and L["one whisper"] or L["%d whispers"]:format(whispers)
  end
  local t = type(c.together) == "table" and c.together or {}
  local trades = type(t.trades) == "table" and t.trades or nil
  if trades and (trades.n or 0) > 0 then
    local w = trades.n == 1 and L["one trade"] or L["%d trades"]:format(trades.n)
    if (trades.copper or 0) > 0 then
      w = w .. ", " .. B.UI.Money(trades.copper)
    end
    bits[#bits + 1] = w
  end
  local groups = type(t.groups) == "table" and t.groups or nil
  if groups and (groups.n or 0) > 0 then
    bits[#bits + 1] = groups.n == 1 and L["grouped once"] or L["grouped %d times"]:format(groups.n)
  end
  return table.concat(bits, " · ")
end

-- "Tue 18.11., Ironforge, on Trade": when and where they met.
function Finder.MetWords(c)
  local met = type(c.met) == "table" and c.met or nil
  if not met then
    return ""
  end
  local bits = { Finder.When(met.at) }
  if met.zone then
    bits[#bits + 1] = met.zone
  end
  local place = met.place
  if Finder.MET_WORDS[place] then
    bits[#bits + 1] = L[Finder.MET_WORDS[place]]
  elseif type(place) == "string" and place:sub(1, 3) == "ch:" then
    bits[#bits + 1] = L["on %s"]:format(place:sub(4))
  end
  return table.concat(bits, ", ")
end

-- The words a person's topics leave out: their name, the player's names.
local function skipWords(c)
  local skip = { [P().Fold(Model.ShortName(c.name or ""))] = true }
  for _, n in ipairs(ns.Chat.MentionWords and ns.Chat.MentionWords() or {}) do
    if type(n) == "string" then
      skip[P().Fold(n)] = true
    end
  end
  return skip
end

local function topicPill(d, i)
  local t = d.topics[i]
  if not t then
    t = CreateFrame("Frame", nil, d)
    t:SetHeight(16)
    t.edges = S.roundEdges(t, S.C.line, "pill")
    t.text = S.SetRole(S.text(t, 11, S.C.text), "bookSans")
    t.text:SetPoint("CENTER", t, "CENTER", 0, 0)
    d.topics[i] = t
  end
  return t
end

local function quoteRow(d, i)
  local q = d.quotes[i]
  if not q then
    q = CreateFrame("Frame", nil, d)
    q.bar = S.fill(q, S.C.line, "BORDER")
    q.bar:ClearAllPoints()
    q.bar:SetPoint("TOPLEFT", q, "TOPLEFT", 0, 0)
    q.bar:SetPoint("BOTTOMLEFT", q, "BOTTOMLEFT", 0, 0)
    q.bar:SetWidth(2)
    q.when = S.SetRole(S.text(q, 11, S.C.dim), "bookSans")
    q.when:SetPoint("TOPLEFT", q, "TOPLEFT", 8, 0)
    q.text = S.SetRole(S.text(q, 12, S.C.text), "bookSans")
    q.text:SetJustifyH("LEFT")
    q.text:SetWordWrap(true)
    q.text:SetPoint("TOPLEFT", q.when, "BOTTOMLEFT", 0, -1)
    d.quotes[i] = q
  end
  return q
end

-- The chosen person (the board's .det): portrait, name, who, online and when they last spoke, the
-- actions, met, together, talked about, the note, their lines with the words.
function Finder.DrawDetail()
  local d = parts.detail
  local key = state.chosen
  local c = key and P().Convo(key)
  local shownParts = {
    d.face,
    d.name,
    d.who,
    d.seen,
    d.whisper,
    d.fav,
    d.invite,
    d.more,
    d.note,
    d.lines,
  }
  for _, w in ipairs(shownParts) do
    w:SetShown(c ~= nil)
  end
  for i = 1, 3 do
    d.keys[i]:Hide()
    d.values[i]:Hide()
  end
  for _, t in ipairs(d.topics) do
    t:Hide()
  end
  for _, q in ipairs(d.quotes) do
    q:Hide()
  end
  if not c then
    d.empty:SetText(#(found and found.results or {}) > 0 and L["Choose someone on the left."] or "")
    d.empty:Show()
    return
  end
  d.empty:Hide()
  paintPortrait(d.face, key, true)
  d.name:SetText(Model.ShortName(c.name or key))
  d.who:SetText(Finder.WhoWords(c, true))
  local info = P().Info(key) or {}
  local seen = {}
  if info.online ~= nil then
    seen[#seen + 1] = info.online and (info.zone and L["online in %s"]:format(info.zone) or L["online"])
      or L["offline"]
  end
  local last = c.last or c.seen
  if last then
    seen[#seen + 1] = L["last spoke %s"]:format(Finder.When(last))
  end
  d.seen:SetText(table.concat(seen, " · "))
  local fav = favSet()[key] == true
  d.fav.spec.on = fav
  d.fav:SetLabel(L["Favourite"])
  local bn = P().IsBNet(key)
  d.fav:SetShown(not bn)
  d.invite:SetShown(not bn)
  -- met, together, talked about
  local width = (d:GetWidth() or 320) - 2 * Finder.DET_X
  local keyW = 0
  for i = 1, 3 do
    keyW = math.max(keyW, d.keys[i]:GetStringWidth() or 60)
  end
  local y = -(Finder.DET_Y + Finder.BIG + Finder.DET_GAP + 2 + 22 + Finder.DET_GAP)
  local rows = {}
  local met = Finder.MetWords(c)
  if met ~= "" then
    rows[#rows + 1] = { 1, met }
  end
  local tog = Finder.TogetherWords(c)
  if tog ~= "" then
    rows[#rows + 1] = { 2, tog }
  end
  local texts = {}
  for _, l in ipairs(Finder.LinesOf(c)) do
    if not l.out then
      table.insert(texts, 1, l.text) -- the oldest first
    end
  end
  local topics = P().Topics(texts, skipWords(c))
  if #topics > 0 then
    rows[#rows + 1] = { 3, topics }
  end
  for _, row in ipairs(rows) do
    local i = row[1]
    local k, v = d.keys[i], d.values[i]
    k:ClearAllPoints()
    k:SetPoint("TOPLEFT", d, "TOPLEFT", Finder.DET_X, y - 1)
    k:Show()
    if i == 3 then
      local x = Finder.DET_X + keyW + 12
      local pat = found and found.pattern
      for n, word in ipairs(row[2]) do
        local t = topicPill(d, n)
        t.text:SetText(word)
        local hit = pat and word:find(pat) ~= nil
        S.ink(t.text, hit and S.Tok(t, "accent") or S.Tok(t, "text"))
        S.tint(t.edges, hit and S.Tok(t, "accent") or S.Tok(t, "line"))
        local w = math.floor((t.text:GetStringWidth() or 30) + 12 + 0.5)
        if x + w > Finder.DET_X + width then
          break
        end
        t:SetWidth(w)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", d, "TOPLEFT", x, y)
        t:Show()
        x = x + w + 4
      end
      y = y - 16 - 5
    else
      v:SetText(row[2])
      v:ClearAllPoints()
      v:SetPoint("TOPLEFT", d, "TOPLEFT", Finder.DET_X + keyW + 12, y)
      v:SetPoint("RIGHT", d, "RIGHT", -Finder.DET_X, 0)
      v:Show()
      y = y - 16 - 5
    end
  end
  -- the note, written in place
  y = y - (Finder.DET_GAP - 5)
  d.note.key = key
  d.note:ClearAllPoints()
  d.note:SetPoint("TOPLEFT", d, "TOPLEFT", Finder.DET_X, y)
  d.note:SetPoint("RIGHT", d, "RIGHT", -Finder.DET_X, 0)
  if not d.note:HasFocus() then
    d.note:SetText(c.note or "")
  end
  d.note.hint:SetShown((d.note:GetText() or "") == "")
  y = y - 22 - Finder.DET_GAP
  -- their lines: with the words while there are words, else the newest
  local pat = found and found.pattern
  -- the history's lines the search found already (one scan a search)
  local lines = Finder.LinesOf(c, pat and found.extra and found.extra[key] or nil, pat)
  local total = Finder.Total(c)
  if pat then
    d.lines:SetText(
      S.SmallCaps(L['lines with "%s"']:format(strtrim(state.text)))
        .. "  "
        .. S.H.accent
        .. L["%d of %d"]:format(#lines, math.max(total, #lines))
        .. "|r"
    )
  else
    d.lines:SetText(S.SmallCaps(L["their last lines"]) .. "  " .. S.H.accent .. tostring(total) .. "|r")
  end
  d.lines:ClearAllPoints()
  d.lines:SetPoint("TOPLEFT", d, "TOPLEFT", Finder.DET_X, y)
  d.lines:SetShown(#lines > 0)
  y = y - 11 - 6
  local bottom = -((d:GetHeight() or 300) - Finder.DET_Y)
  for i = 1, math.min(#lines, Finder.LINES) do
    local l = lines[i]
    local q = quoteRow(d, i)
    q.when:SetText(Finder.When(l.at) .. " · " .. Finder.PlaceWords(l.place))
    local text = Finder.Marked(l.text, pat, S.H.accent)
    q.text:SetText(l.out and (L["You"] .. ": " .. text) or text)
    q.text:SetWidth(width - 8)
    local h = 13 + 1 + math.max(15, q.text:GetStringHeight() or 15)
    if y - h < bottom then
      break
    end
    q:ClearAllPoints()
    q:SetPoint("TOPLEFT", d, "TOPLEFT", Finder.DET_X, y)
    q:SetSize(width, h)
    q:Show()
    y = y - h - 5
  end
end

-- Everything again: the band, the count, the results, the chosen person.
function Finder.Draw()
  if not (win and win:IsShown()) then
    return
  end
  local people = P().All()
  local n = 0
  for _ in pairs(people) do
    n = n + 1
  end
  parts.count:SetText(n == 1 and L["1 person"] or L["%d people"]:format(n))
  drawBand()
  found = Finder.Run(people, Finder.Options())
  if state.chosen and not people[state.chosen] then
    state.chosen = nil
  end
  if not state.chosen or not Finder.Shows(state.chosen) then
    state.chosen = found.results[1] and found.results[1].key or state.chosen
  end
  local items = {}
  for i, r in ipairs(found.results) do
    items[i] = { kind = "fperson", r = r }
  end
  parts.list:SetItems(items)
  parts.rcount:SetText(countWords(found))
  if #items == 0 then
    parts.none:SetText(
      n == 0 and L["Nobody yet: the people you whisper, group and trade with are kept here."]
        or L["Nobody fits. Fewer words or another choice in the band."]
    )
    parts.none:Show()
  else
    parts.none:Hide()
  end
  Finder.DrawDetail()
end

-- Is a person among the results shown?
function Finder.Shows(key)
  for _, r in ipairs(found and found.results or {}) do
    if r.key == key then
      return true
    end
  end
  return false
end

-- ---------------------------------------------------------------------------------------------
-- What the player does
-- ---------------------------------------------------------------------------------------------

-- The words typed: the search runs a moment after the last key (`typed`), at once otherwise.
function Finder.Search(text, typed)
  state.text = type(text) == "string" and text or ""
  if parts.box and (parts.box:GetText() or "") ~= state.text then
    parts.box:SetText(state.text)
  end
  if typed then
    local token = {}
    pending = token
    C_Timer.After(Finder.DEBOUNCE, function()
      if pending == token then
        pending = nil
        Finder.Draw()
      end
    end)
    return
  end
  pending = nil
  Finder.Draw()
end

function Finder.SetWho(kind)
  state.who = kind or "all"
  Finder.Draw()
end

function Finder.SetWhen(kind)
  state.when = kind
  Finder.Draw()
end

function Finder.ToggleClass(class)
  state.classes[class] = (not state.classes[class]) or nil
  Finder.Draw()
end

function Finder.SetZone(zone)
  state.zone = zone
  Finder.Draw()
end

-- A person chosen: their detail on the right, the row marked.
function Finder.Choose(key)
  state.chosen = key
  if parts.list then
    parts.list:Refresh()
  end
  Finder.DrawDetail()
end

-- A person on the board for good, or no longer (Board.ToggleFav).
function Finder.ToggleFav(key)
  local on = ns.Board.ToggleFav(key)
  Finder.Draw()
  return on
end

-- Their conversation on the board, the input line on them.
function Finder.Whisper(key)
  local c = P().Convo(key)
  if not c then
    return false
  end
  return ns.Board.ShowPerson(key, true)
end

-- "...": Add friend, Copy name, Ignore, Who, WoW Armory link; their conversation's own items.
function Finder.MenuItems(key)
  local c = P().Convo(key)
  if not c then
    return nil
  end
  local items = {}
  items[#items + 1] = {
    label = L["Whisper"],
    onClick = function()
      Finder.Whisper(key)
    end,
  }
  if not P().IsBNet(key) then
    items[#items + 1] = {
      label = L["Add friend"],
      onClick = function()
        Compat.AddFriend(c.name)
      end,
    }
    items[#items + 1] = {
      label = L["Copy name"],
      onClick = function()
        ns.View.Copy(c.name)
      end,
    }
    items[#items + 1] = {
      label = L["Ignore"],
      onClick = function()
        Compat.Ignore(c.name)
      end,
    }
    items[#items + 1] = {
      label = L["Who"],
      onClick = function()
        Compat.Who(c.name)
      end,
    }
    local link = Compat.ArmoryLink(c.name)
    if link then
      items[#items + 1] = {
        label = L["WoW Armory link"],
        onClick = function()
          ns.View.Copy(link) -- an addon opens no browser: the link to copy
        end,
      }
    end
  end
  return items, Model.ShortName(c.name)
end

function Finder.Menu(key, anchor)
  local items, title = Finder.MenuItems(key)
  if not items then
    return nil
  end
  B.UI.Menu(anchor, title, items, ns.mod)
  return items
end

-- The zones people were met in, "any zone" first.
function Finder.ZoneMenu(anchor)
  local zones, n = Finder.Zones(P().All())
  local items = {
    {
      label = L["any zone"],
      on = state.zone == nil,
      onClick = function()
        Finder.SetZone(nil)
      end,
    },
  }
  for _, zone in ipairs(zones) do
    items[#items + 1] = {
      label = zone .. "  " .. n[zone],
      on = state.zone == zone,
      onClick = function()
        Finder.SetZone(zone)
      end,
    }
  end
  B.UI.Menu(anchor, L["met in"], items, ns.mod)
  return items
end

-- ---------------------------------------------------------------------------------------------
-- Opening and closing
-- ---------------------------------------------------------------------------------------------

function Finder.Show()
  if not win then
    build()
  end
  win:Show()
  Finder.Layout()
  Finder.Draw()
  return win
end

function Finder.Hide()
  if win then
    win:Hide()
  end
end

function Finder.Toggle()
  if win and win:IsShown() then
    win:Hide()
  else
    Finder.Show()
  end
end

function Finder.Window()
  return win
end

function Finder.Parts()
  return parts
end

-- The people changed (a line, a read, a star): drawn again while the window shows.
function Finder.OnPeople()
  if win and win:IsShown() and not pending then
    Finder.Draw()
  end
end
