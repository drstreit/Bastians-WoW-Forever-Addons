-- Bastian's Chat, alarms (ADR 0094 §10, chat.md "Alarms"; plan-chat-reboot.md CR4): which line
-- raises a Notice or an Alarm (a place's level, a word rule's, a Game Master always), once per
-- rule or place within the cooldown; the alarms that are open until they are seen; how one
-- reaches the player (the banner over the lines, the tiles' glow, the button by the action bars,
-- a sound, the taskbar). The first part is pure: plain tables in and out, no WoW API.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local Levels = ns.Levels

local Alarm = {}
ns.Alarm = Alarm

-- the three levels of a kind, a place or a rule, in the order Rules and the menus show them
Alarm.LEVELS = { "off", "notice", "alarm" }
local LEVEL = { off = true, notice = true, alarm = true }
local RANK = { off = 0, notice = 1, alarm = 2 }

-- chat.md "The Inbox": whispers a Notice, requests a
-- Notice, everything else Off; a Game Master's whisper is an Alarm whatever is set
Alarm.DEFAULTS = {
  whisper = "notice",
  group = "off",
  guild = "off",
  requests = "notice",
  nearby = "off",
  public = "off",
  game = "off",
}
Alarm.COOLDOWN = 60 -- seconds: one alarm per rule or place within it
Alarm.COOLDOWNS = { 30, 60, 2 * 60, 5 * 60 } -- what Rules offers
Alarm.SOUNDS = { notice = "bell", alarm = "alarm" } -- the chat's own sound names (Compat)
Alarm.MAX_OPEN = 50 -- open alarms kept; the oldest goes
Alarm.BANNER_H = 34
Alarm.BUTTON = 54 -- the alarm button, round
Alarm.BUTTON_AT = { point = "BOTTOM", x = 330, y = 96 } -- right of the action bars, at first
Alarm.LONG_PRESS = 1.5 -- seconds the button is held for "all got it"
Alarm.PULSE = { notice = 2.4, alarm = 1 } -- seconds one pulse takes

-- ---------------------------------------------------------------------------------------------
-- Pure: settings, a place's level, a line's triggers, the alarm it raises
-- ---------------------------------------------------------------------------------------------

-- The settings with every missing part filled from the defaults (a copy; the saved table is not
-- changed): { byKind, override, cooldown, showButton, flash, soundOn, sound, reducedMotion }.
function Alarm.Settings(saved)
  saved = type(saved) == "table" and saved or {}
  local byKind = {}
  for kind, level in pairs(Alarm.DEFAULTS) do
    local own = type(saved.byKind) == "table" and saved.byKind[kind] or nil
    byKind[kind] = LEVEL[own] and own or level
  end
  local sound = type(saved.sound) == "table" and saved.sound or {}
  local cooldown = tonumber(saved.cooldown)
  return {
    byKind = byKind,
    override = type(saved.override) == "table" and saved.override or {},
    cooldown = (cooldown and cooldown >= 0) and cooldown or Alarm.COOLDOWN,
    showButton = saved.showButton ~= false,
    flash = saved.flash ~= false,
    soundOn = saved.soundOn ~= false,
    sound = {
      notice = type(sound.notice) == "string" and sound.notice or Alarm.SOUNDS.notice,
      alarm = type(sound.alarm) == "string" and sound.alarm or Alarm.SOUNDS.alarm,
    },
    reducedMotion = saved.reducedMotion == true,
  }
end

-- The alarm level of a place (Levels.Place): a Game Master's whisper is an Alarm, fixed; a
-- request's is its kind's (a raid warning lies in the group's place, whose exception is the
-- group chat's); else the place's exception, else its kind's.
function Alarm.Level(place, settings)
  if place.kind == "gm" then
    return "alarm"
  end
  local own = place.kind ~= "requests" and settings.override[place.key] or nil
  if LEVEL[own] then
    return own
  end
  return settings.byKind[place.kind] or Alarm.DEFAULTS[place.kind] or "off"
end

-- What a line triggers: { { source, level, always }, ... }. line = { place = { key, kind }, own,
-- junk, auto (an automatic answer: away, busy), rules = { { id, alarm }, ... } }: the rules that
-- hit it. The player's own lines and junk trigger nothing; an automatic answer not its place.
function Alarm.Triggers(line, settings)
  local out = {}
  if type(line) ~= "table" or line.own or line.junk then
    return out
  end
  local place = line.place
  if place and not line.auto then
    local level = Alarm.Level(place, settings)
    if level ~= "off" then
      local gm = place.kind == "gm"
      out[#out + 1] = {
        source = gm and "gm" or (place.kind .. ":" .. tostring(place.key)),
        level = level,
        always = gm or nil, -- never held by the cooldown
      }
    end
  end
  for _, rule in ipairs(line.rules or {}) do
    if rule.alarm == "notice" or rule.alarm == "alarm" then
      out[#out + 1] = { source = "rule:" .. tostring(rule.id), level = rule.alarm, rule = rule.id }
    end
  end
  return out
end

-- The alarm a line raises, or nil: one per line at the highest level of its triggers; a rule or
-- a place that raised one within the cooldown raises nothing (the line is marked and counted all
-- the same). state = { settings, last = { [source] = when } }; `now` in seconds.
-- -> { level, sources, rule (the first rule that raised it), byRule (no place did), at, id, key,
-- kind }.
function Alarm.Raise(state, line, now)
  local settings = state.settings
  state.last = state.last or {}
  local level, sources, rule, placed = nil, {}, nil, false
  for _, t in ipairs(Alarm.Triggers(line, settings)) do
    local last = state.last[t.source]
    if t.always or not last or now - last >= settings.cooldown then
      state.last[t.source] = now
      sources[#sources + 1] = t.source
      if t.rule ~= nil then
        rule = rule == nil and t.rule or rule
      else
        placed = true
      end
      if not level or RANK[t.level] > RANK[level] then
        level = t.level
      end
    end
  end
  if not level then
    return nil
  end
  return {
    level = level,
    sources = sources,
    rule = rule,
    byRule = (rule ~= nil and not placed) or nil,
    at = now,
    id = line.id,
    key = line.place and line.place.key or nil,
    kind = line.place and line.place.kind or nil,
  }
end

-- The alarm the banner and the button show first: the highest level, of those the newest.
function Alarm.TopOf(list)
  local top
  for _, a in ipairs(list) do
    if not top or RANK[a.level] >= RANK[top.level] then
      top = a
    end
  end
  return top
end

-- ---------------------------------------------------------------------------------------------
-- The player's settings (profile.chat.alarms, plan-chat-reboot.md §3)
-- ---------------------------------------------------------------------------------------------

local state = { last = {} } -- the cooldowns of this session
local open = {} -- the alarms not yet seen, in the order they came
local askWas = {} -- [request id] = its state when last seen: a request alarms when it opens
local banner, button
local AUTO = { AFK = true, DND = true }
-- the requests of the request bar (invites, ready checks, ...): the kind "requests"
local REQUESTS = { invite = true, duel = true, trade = true, summon = true, resurrect = true, ready = true }

local function saved()
  local p = ns.mod.db.profile
  p.chat = type(p.chat) == "table" and p.chat or {}
  p.chat.alarms = type(p.chat.alarms) == "table" and p.chat.alarms or {}
  return p.chat.alarms
end

function Alarm.Config()
  return Alarm.Settings(saved())
end

-- Are the alarms at work: the chat runs and shows its board (the layouts before it have their
-- own sounds until they go, CR7)?
function Alarm.Active()
  return ns.Chat.Active() and ns.View.LayoutKind() == "board"
end

-- A kind's level; a place's exception (nil: back to its kind); one of the other choices
-- (cooldown, showButton, flash, soundOn, reducedMotion); a level's sound.
function Alarm.SetKind(kind, level)
  if Alarm.DEFAULTS[kind] == nil or not LEVEL[level] then
    return false
  end
  local a = saved()
  a.byKind = type(a.byKind) == "table" and a.byKind or {}
  a.byKind[kind] = level
  Alarm.Changed()
  return true
end

function Alarm.SetPlace(key, level)
  if level ~= nil and not LEVEL[level] then
    return false
  end
  local a = saved()
  a.override = type(a.override) == "table" and a.override or {}
  a.override[key] = level
  Alarm.Changed()
  return true
end

function Alarm.Set(field, value)
  saved()[field] = value
  Alarm.Changed()
end

function Alarm.SetSound(level, name)
  local a = saved()
  a.sound = type(a.sound) == "table" and a.sound or {}
  a.sound[level] = name
  Alarm.Changed()
end

-- ---------------------------------------------------------------------------------------------
-- The open alarms
-- ---------------------------------------------------------------------------------------------

function Alarm.List()
  return open
end

function Alarm.Count()
  return #open
end

function Alarm.Top()
  return Alarm.TopOf(open)
end

-- The glow of a tile: the highest level of the open alarms that touch it, or nil.
function Alarm.TileLevel(id)
  local best
  for _, a in ipairs(open) do
    if a.tiles[id] and (not best or RANK[a.level] > RANK[best]) then
      best = a.level
    end
  end
  return best
end

-- The level of a line's open alarm (its tag says "alarm" while an Alarm is open), or nil.
function Alarm.LineLevel(id)
  if #open == 0 or id == nil then
    return nil
  end
  for _, a in ipairs(open) do
    if a.id == id then
      return a.level
    end
  end
  return nil
end

-- The highest level of the open alarms `which` names (the People tile: whoever has no tile).
function Alarm.LevelWhere(which)
  local best
  for _, a in ipairs(open) do
    if which(a) and (not best or RANK[a.level] > RANK[best]) then
      best = a.level
    end
  end
  return best
end

-- Sound and taskbar: the level's sound on the Master channel (the client plays it in the
-- background only with its own option, Alarm.BackgroundSound), the taskbar's flash for an Alarm.
function Alarm.Reach(a, settings)
  if settings.soundOn then
    ns.Compat.PlaySound(settings.sound[a.level])
  end
  if a.level == "alarm" and settings.flash then
    ns.Compat.Flash()
  end
end

local function push(a)
  open[#open + 1] = a
  while #open > Alarm.MAX_OPEN do
    table.remove(open, 1)
  end
  Alarm.Changed()
end

-- Every open alarm `gone` names is seen. -> how many.
local function close(gone)
  local n = 0
  for i = #open, 1, -1 do
    if gone(open[i]) then
      table.remove(open, i)
      n = n + 1
    end
  end
  if n > 0 then
    Alarm.Changed()
  end
  return n
end

-- A line came from someone else (Board.Note): `hits` the word rules it hit, `read` whether the
-- window shows its place (the alarm reaches the player and is seen at once). -> the alarm or nil.
function Alarm.OnLine(rec, place, hits, read, now)
  if type(rec) ~= "table" or rec.own or rec.junk or not Alarm.Active() then
    return nil
  end
  local rules
  if hits then
    for _, rule in ipairs(ns.RuleBook.All()) do -- in the rules' order: the first names the alarm
      if hits[rule.id] and (rule.alarm == "notice" or rule.alarm == "alarm") then
        rules = rules or {}
        rules[#rules + 1] = { id = rule.id, alarm = rule.alarm }
      end
    end
  end
  state.settings = Alarm.Config()
  local line = { id = rec.id, place = place, auto = AUTO[rec.chatType], rules = rules }
  local a = Alarm.Raise(state, line, now or GetTime())
  if not a then
    return nil
  end
  a.rec = rec
  a.person = place.person
  -- in a fight the chat holds every line but the group's back and is quiet (ADR 0077): a Notice
  -- of such a line stays open and rings nothing; an Alarm rings whatever goes on
  local quiet = a.level == "notice" and ns.Combat.Fighting() and not ns.Combat.Draws(rec)
  if not quiet then
    Alarm.Reach(a, state.settings)
  end
  if not read then
    local Board = ns.Board
    a.tiles = { [Board.TileOf(place.key)] = true }
    if Levels.InInbox(rec, place, Board.LevelSettings()) then
      a.tiles.inbox = true
    end
    for _, source in ipairs(a.sources) do
      if source:sub(1, 5) == "rule:" then
        a.tiles[source] = true
      end
    end
    push(a)
  end
  return a
end

-- A request of the request bar changed (the store's "ask"): one that opens raises its kind's
-- alarm; answered or gone, its alarm is seen.
function Alarm.OnAsk(ask, now)
  if type(ask) ~= "table" or ask.id == nil then
    return nil
  end
  local was = askWas[ask.id]
  askWas[ask.id] = ask.state
  if ask.state ~= "open" then
    close(function(a)
      return a.ask ~= nil and a.ask.id == ask.id
    end)
    return nil
  end
  if was == "open" or not REQUESTS[ask.kind] or not Alarm.Active() then
    return nil
  end
  state.settings = Alarm.Config()
  local a = Alarm.Raise(state, { place = { key = ask.kind, kind = "requests" } }, now or GetTime())
  if not a then
    return nil
  end
  a.ask = ask
  a.tiles = {}
  Alarm.Reach(a, state.settings)
  push(a)
  return a
end

-- A line was read (its place, its person or its rule opened): its alarm is seen.
function Alarm.SeenLine(id)
  if #open == 0 or id == nil then
    return
  end
  close(function(a)
    return a.id == id
  end)
end

-- "Got it": the alarm shown first (or `a`) is seen; its line stays unread. -> the alarm.
function Alarm.GotIt(a)
  a = a or Alarm.Top()
  if not a then
    return nil
  end
  close(function(other)
    return other == a
  end)
  return a
end

-- All got it (the button's long press, Mark all read).
function Alarm.GotAll()
  return close(function()
    return true
  end)
end

-- Got it, and the line opens: a person's conversation, the rule's view where a rule alone raised
-- it, else the place's; a request: the window with its request bar.
function Alarm.Open(a)
  a = Alarm.GotIt(a)
  if not a then
    return nil
  end
  local Board = ns.Board
  ns.View.ShowInbox()
  if a.ask then
    return a
  end
  if a.person and (a.kind == "gm" or a.kind == "whisper") and Board.ShowPerson(a.person, false) then
    return a
  end
  if a.byRule and ns.RuleBook.Get(a.rule) then
    Board.Show("rule", a.rule)
  elseif a.key and a.kind ~= "gm" and a.kind ~= "whisper" then
    Board.Show("place", Board.TileOf(a.key))
  else
    Board.Show("inbox")
  end
  return a
end

-- Something changed (an alarm came or was seen, a setting): the button, the banner, the tiles.
function Alarm.Changed()
  Alarm.DrawButton()
  if ns.Board and ns.Board.OnAlarm then
    ns.Board.OnAlarm()
  end
  if ns.RulesLevels then
    ns.RulesLevels.Draw() -- Rules' page "Inbox and alarms", while it shows
  end
end

-- The chat stopped or the layout went: nothing is open.
function Alarm.Clear()
  open, askWas = {}, {}
  state.last = {}
  if button then
    button:Hide()
  end
  if banner then
    banner:Hide()
  end
end

-- ---------------------------------------------------------------------------------------------
-- Reach in the background (chat.md "Alarms"): the client plays no sound while another window has
-- the focus unless its option "Sound in Background" is on
-- ---------------------------------------------------------------------------------------------

-- true or false; nil where the client does not tell.
function Alarm.BackgroundSound()
  local v = ns.Compat.CVar("Sound_EnableSoundWhenGameIsInBG")
  if v == nil then
    return nil
  end
  return v == "1"
end

function Alarm.SetBackgroundSound(on)
  return ns.Compat.SetCVar("Sound_EnableSoundWhenGameIsInBG", on and "1" or "0")
end

-- ---------------------------------------------------------------------------------------------
-- A pulse: the frame's opacity swings between `low` and 1 while it shows
-- ---------------------------------------------------------------------------------------------

local function pulse(frame, level, low)
  frame.pulseLow, frame.pulseSecs = low, Alarm.PULSE[level] or Alarm.PULSE.notice
  if frame.pulsing then
    return
  end
  frame.pulsing = true
  frame.pulseT = 0
  frame:SetScript("OnUpdate", function(self, elapsed)
    self.pulseT = (self.pulseT + (elapsed or 0)) % self.pulseSecs
    local k = 0.5 - 0.5 * math.cos(2 * math.pi * self.pulseT / self.pulseSecs)
    self:SetAlpha(self.pulseLow + (1 - self.pulseLow) * k)
  end)
end

local function still(frame)
  frame.pulsing = nil
  frame:SetScript("OnUpdate", nil)
  frame:SetAlpha(1)
end

local function tokenOf(level)
  return level == "alarm" and "chatAlarm" or "accent"
end

-- ---------------------------------------------------------------------------------------------
-- A tile's glow (chat.md "The board": red for an open Alarm, gold for a Notice, until seen)
-- ---------------------------------------------------------------------------------------------

function Alarm.NewGlow(tile)
  local g = CreateFrame("Frame", nil, tile)
  g:SetAllPoints(tile)
  g.soft = g:CreateTexture(nil, "BACKGROUND")
  g.soft:SetTexture(S.GLOW)
  g.soft:SetPoint("CENTER", g, "CENTER", 0, 0)
  g.fill = S.roundFill(g, S.C.chatAlarm, 5)
  g.edges = S.roundEdges(g, S.C.chatAlarm, 5)
  g:Hide()
  return g
end

function Alarm.PaintGlow(g, level, w, h)
  if not level then
    if g:IsShown() then
      still(g)
      g:Hide()
    end
    return
  end
  local token = tokenOf(level)
  g.alarmLevel = level
  g.soft:SetSize(w + 14, h + 14)
  S.tint(g.soft, S.Tok(g, token), 0.55)
  S.tint(g.fill, S.Tok(g, token), 0.16)
  S.tint(g.edges, S.Tok(g, token), 1)
  g:Show()
  if Alarm.Config().reducedMotion then
    still(g) -- nothing pulses inside the window
  else
    pulse(g, level, 0.55)
  end
end

-- ---------------------------------------------------------------------------------------------
-- The banner over the lines: a bell, the level, the place's tag, the name and the text (cut),
-- Open, Got it, "+N"
-- ---------------------------------------------------------------------------------------------

local function smallButton(parent, label, onClick)
  return S.action(parent, {
    label = label,
    boxed = true,
    height = 18,
    pad = 7,
    size = 11,
    role = "bookSans",
    onClick = onClick,
  })
end

function Alarm.BuildBanner(parent)
  if banner then
    return banner
  end
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(Alarm.BANNER_H)
  f.ground = S.fill(f, S.C.chatAlarm, "BACKGROUND")
  f.rule = S.fill(f, S.C.chatAlarm, "BORDER")
  f.rule:ClearAllPoints()
  f.rule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  f.rule:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  f.rule:SetHeight(1)
  f.bell = f:CreateTexture(nil, "ARTWORK")
  f.bell:SetSize(16, 16)
  f.bell:SetTexture(B.UI.GLYPH_PATHS.bell)
  f.bell:SetPoint("LEFT", f, "LEFT", 10, 0)
  f.lvl = S.SetRole(S.text(f, 13, S.C.chatAlarmText), "bookCaps")
  f.lvl:SetPoint("LEFT", f.bell, "RIGHT", 8, 0)
  f.tag = CreateFrame("Frame", nil, f)
  f.tag:SetHeight(15)
  f.tag.bg = S.roundFill(f.tag, S.C.chanChannel, 3)
  f.tag.text = S.SetRole(S.text(f.tag, 10.5, S.C.chanChannel), "bookCaps")
  f.tag.text:SetPoint("CENTER", f.tag, "CENTER", 0, 0)
  f.msg = S.SetRole(S.text(f, 13, S.C.text), "bookSans")
  f.msg:SetJustifyH("LEFT")
  f.msg:SetWordWrap(false)
  f.more = S.SetRole(S.text(f, 11, S.C.muted), "bookSans")
  f.open = smallButton(f, L["Open"], function()
    Alarm.Open()
  end)
  -- "Got it" filled in the level's colour (the kit's primary button is the gold alone)
  f.got = CreateFrame("Button", nil, f)
  f.got:SetHeight(18)
  f.got.fill = S.roundFill(f.got, S.C.chatAlarm, 4)
  f.got.text = S.SetRole(S.text(f.got, 12, S.C.bg), "bookCaps")
  f.got.text:SetPoint("CENTER", f.got, "CENTER", 0, 0)
  f.got:SetScript("OnClick", function()
    Alarm.GotIt()
  end)
  f:Hide()
  banner = f
  return f
end

-- What the banner says of an alarm: the tag's word and colour, the words.
function Alarm.Words(a)
  if a.ask then
    return L["Request"], "chanSystem", ns.Asks.Text(a.ask, a.ask.last and ns.Chat.Store():Get(a.ask.last))
  end
  local rec = a.rec
  local place = Levels.Place(rec)
  local word, token = ns.Board.Tag(rec, place)
  return word, token, ns.Rows.LineText(rec, nil, banner) or ""
end

-- Draws the banner for the alarm shown first; hidden with none. -> whether it shows.
function Alarm.DrawBanner(width)
  local f = banner
  if not f then
    return false
  end
  local a = Alarm.Active() and Alarm.Top() or nil
  if not a then
    f:Hide()
    return false
  end
  local token = tokenOf(a.level)
  local ink = a.level == "alarm" and "chatAlarmText" or "accent"
  S.tint(f.ground, S.Tok(f, token), 0.24)
  S.tint(f.rule, S.Tok(f, token), 1)
  S.tint(f.bell, S.Tok(f, ink), 1)
  S.ink(f.lvl, S.Tok(f, ink))
  f.lvl:SetText(S.LabelCaps(f.lvl, a.level == "alarm" and L["Alarm"] or L["Notice"]))
  local word, tagToken, words = Alarm.Words(a)
  f.tag.text:SetText(S.LabelCaps(f.tag.text, word or ""))
  S.ink(f.tag.text, S.Tok(f, tagToken))
  S.tint(f.tag.bg, S.Tok(f, tagToken), 1 / 6)
  f.tag:SetWidth(math.floor((f.tag.text:GetStringWidth() or 30) + 10 + 0.5))
  f.tag:ClearAllPoints()
  f.tag:SetPoint("LEFT", f.lvl, "RIGHT", 8, 0)
  S.ink(f.msg, S.Tok(f, a.ask and "text" or tagToken))
  f.msg:SetText(words)
  -- from the right: Got it, Open, "+N"
  S.tint(f.got.fill, S.Tok(f, token), 1)
  S.ink(f.got.text, S.Tok(f, "bg"))
  f.got.text:SetText(S.LabelCaps(f.got.text, L["Got it"]))
  f.got:SetWidth(math.floor((f.got.text:GetStringWidth() or 36) + 14 + 0.5))
  f.got:ClearAllPoints()
  f.got:SetPoint("RIGHT", f, "RIGHT", -8, 0)
  f.open:ClearAllPoints()
  f.open:SetPoint("RIGHT", f.got, "LEFT", -8, 0)
  local right = 8 + (f.got:GetWidth() or 50) + 8 + (f.open:GetWidth() or 40) + 8
  local rest = #open - 1
  f.more:SetShown(rest > 0)
  if rest > 0 then
    f.more:SetText("+" .. rest)
    f.more:ClearAllPoints()
    f.more:SetPoint("RIGHT", f.open, "LEFT", -8, 0)
    right = right + (f.more:GetStringWidth() or 14) + 8
  end
  local left = 10 + 16 + 8 + (f.lvl:GetStringWidth() or 40) + 8 + (f.tag:GetWidth() or 40) + 8
  f.msg:ClearAllPoints()
  f.msg:SetPoint("LEFT", f.tag, "RIGHT", 8, 0)
  f.msg:SetWidth(math.max(20, (width or f:GetWidth() or 400) - left - right))
  f.shown = a
  f:Show()
  return true
end

function Alarm.Banner()
  return banner
end

-- ---------------------------------------------------------------------------------------------
-- The alarm button (BastiansChatAlarm): round, ours (the game's action bars are secure),
-- movable, by the action bars at first, shown while an alarm is open. Click: got it and the line
-- opens; held for 1.5 s: all got it; right click: Open, Got it, Rules.
-- ---------------------------------------------------------------------------------------------

local function disc(frame, d, layer, sub)
  local t = frame:CreateTexture(nil, layer, nil, sub)
  t:SetTexture(S.DISC)
  t:SetSize(d, d)
  t:SetPoint("CENTER", frame, "CENTER", 0, 0)
  return t
end

function Alarm.ButtonMenu(anchor)
  local items = {
    {
      label = L["Open"],
      onClick = function()
        Alarm.Open()
      end,
    },
    {
      label = L["Got it"],
      onClick = function()
        Alarm.GotIt()
      end,
    },
    {
      label = L["Rules"],
      onClick = function()
        ns.RulesWindow.ShowTab("levels")
      end,
    },
  }
  B.UI.Menu(anchor, L["Bastian's Chat"], items, ns.mod)
  return items
end

local function placeButton(b)
  local at = saved().button
  at = (type(at) == "table" and type(at.point) == "string") and at or Alarm.BUTTON_AT
  b:ClearAllPoints()
  b:SetPoint(at.point, UIParent, at.rel or at.point, at.x or 0, at.y or 0)
end

local function buildButton()
  local d = Alarm.BUTTON
  local b = CreateFrame("Button", "BastiansChatAlarm", UIParent)
  b:SetSize(d, d)
  b:SetFrameStrata("HIGH")
  b:SetClampedToScreen(true)
  b:SetMovable(true)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b.halo = CreateFrame("Frame", nil, b)
  b.halo:SetAllPoints(b)
  b.halo:SetFrameLevel(math.max(0, (b:GetFrameLevel() or 1) - 1))
  b.halo.soft = b.halo:CreateTexture(nil, "BACKGROUND")
  b.halo.soft:SetTexture(S.GLOW)
  b.halo.soft:SetSize(d + 52, d + 52)
  b.halo.soft:SetPoint("CENTER", b.halo, "CENTER", 0, 0)
  b.dark = disc(b, d + 2, "BACKGROUND", 1)
  b.rim = disc(b, d, "BORDER", 0)
  b.face = disc(b, d - 6, "ARTWORK", 0)
  b.shine = disc(b, d - 30, "ARTWORK", 1)
  b.shine:ClearAllPoints()
  b.shine:SetPoint("CENTER", b, "CENTER", -5, 7)
  b.count = S.SetRole(S.text(b, 22, S.C.bright, "OVERLAY"), "bookSans")
  b.count:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.tipNow = true
  b.tip = function()
    local n = #open
    return n == 1 and L["1 alarm"] or L["%d alarms"]:format(n),
      L["Click: got it, and the line opens. Hold: all of them. Right click: more. Drag to move."]
  end
  b:SetScript("OnEnter", S.TipEnter)
  b:SetScript("OnLeave", S.TipLeave)
  b:SetScript("OnMouseDown", function(self, mouse)
    if mouse ~= "LeftButton" then
      return
    end
    local at = GetTime()
    self.downAt, self.held = at, false
    C_Timer.After(Alarm.LONG_PRESS, function()
      if self.downAt == at and not self.dragging then
        self.held = true
        Alarm.GotAll()
      end
    end)
  end)
  b:SetScript("OnMouseUp", function(self)
    self.downAt = nil
  end)
  b:SetScript("OnDragStart", function(self)
    self.dragging, self.downAt = true, nil
    self:StartMoving()
  end)
  b:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    self.dragging = false
    local point, _, rel, x, y = self:GetPoint(1)
    if point then
      saved().button = { point = point, rel = rel, x = x, y = y }
    end
  end)
  b:SetScript("OnClick", function(self, mouse)
    if mouse == "RightButton" then
      return Alarm.ButtonMenu(self)
    end
    if self.held then
      self.held = false -- the long press took them all
      return
    end
    Alarm.Open()
  end)
  b:Hide()
  return b
end

-- The button drawn: hidden with no alarm open (or switched off), else the count, the highest
-- level's colour and pulse (it pulses with reduced motion too: it is outside the window).
function Alarm.DrawButton()
  local n = #open
  if n == 0 or not Alarm.Active() or not Alarm.Config().showButton then
    if button and button:IsShown() then
      still(button.halo)
      button:Hide()
    end
    return false
  end
  if not button then
    button = buildButton()
    placeButton(button)
  end
  local b = button
  local level = Alarm.Top().level
  local token = tokenOf(level)
  b.alarmLevel = level
  S.tint(b.dark, S.C.bg, 1)
  S.tint(b.rim, S.C.accent, 0.6)
  S.tint(b.face, S.C[token], 1)
  S.tint(b.shine, S.C[level == "alarm" and "chatAlarmText" or "bright"], 0.3)
  S.tint(b.halo.soft, S.C[token], 0.95)
  S.ink(b.count, level == "alarm" and S.C.bright or S.C.bg)
  b.count:SetText(n > 99 and "99+" or tostring(n))
  b:Show()
  pulse(b.halo, level, 0.35)
  return true
end

function Alarm.Button()
  return button
end

-- ---------------------------------------------------------------------------------------------
-- The migration, once per profile (chat.md "Alarms"): the sounds of the layouts before the board
-- (V24, silent on the board) become levels where a level says the same. A sound on the group's
-- or the guild's stream: that kind a Notice; a sound on the player's name: the built-in rule a
-- Notice. A whisper and a request are a Notice by default; the market's and LFG's streams have
-- no place of their own (a word rule or a channel's tile says it). -> how many levels it set, or
-- nil when this profile was migrated before.
-- ---------------------------------------------------------------------------------------------

function Alarm.Migrate(p)
  p.chat = type(p.chat) == "table" and p.chat or {}
  local c = p.chat
  if c.alarmsFromSounds then
    return nil
  end
  c.alarmsFromSounds = true
  c.alarms = type(c.alarms) == "table" and c.alarms or {}
  local a = c.alarms
  a.byKind = type(a.byKind) == "table" and a.byKind or {}
  local n = 0
  local function rings(name)
    return type(name) == "string" and name ~= "none"
  end
  local sounds = type(p.sounds) == "table" and p.sounds or {}
  local streams = type(sounds.streams) == "table" and sounds.streams or {}
  for _, kind in ipairs({ "group", "guild" }) do
    if rings(streams[kind]) and a.byKind[kind] == nil then
      a.byKind[kind] = "notice"
      n = n + 1
    end
  end
  local asks = type(sounds.asks) == "table" and sounds.asks or {}
  if rings(asks.mention) then
    c.nameRule = type(c.nameRule) == "table" and c.nameRule or {}
    if c.nameRule.alarm == nil then
      c.nameRule.alarm = "notice"
      n = n + 1
    end
  end
  return n
end

-- for tests: nothing open, the cooldowns forgotten
function Alarm.Reset()
  open, askWas = {}, {}
  state.last = {}
  Alarm.Changed()
end

BINDING_HEADER_BASTIANS_CHAT = "Bastian's Chat"
BINDING_NAME_BASTIANS_CHAT_GOT_IT = L["Got it: the alarm shown first is seen"]
-- the board's keys (CR6; chat.md "Windows of their own, keys, copying": none set)
BINDING_NAME_BASTIANS_CHAT_INBOX = L["Show the Inbox"]
BINDING_NAME_BASTIANS_CHAT_NEXT = L["Next who waits: their conversation"]
BINDING_NAME_BASTIANS_CHAT_PEOPLE = L["People: find someone again"]
BINDING_NAME_BASTIANS_CHAT_FIND = L["Find in the chat"]
BINDING_NAME_BASTIANS_CHAT_BOARD = L["The board on or off"]
