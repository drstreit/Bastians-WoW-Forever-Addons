-- Bastian's Chat, the Rules window's tab "Inbox and alarms" (ADR 0094 §4 and §10, chat.md "The
-- Inbox" and "Alarms"; the approved board's screen "Rules"; plan-chat-reboot.md CR4): each kind
-- of place with what goes to the Inbox and its alarm, the exceptions (one place against its
-- kind), the player's name, and how an alarm reaches the player. Levels.lua and Alarm.lua hold
-- the rules; this is their page.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local Levels, Alarm = ns.Levels, ns.Alarm

local RulesLevels = {}
ns.RulesLevels = RulesLevels

-- lengths in game units (the board's screen "Rules", 720 by 600 there)
RulesLevels.H = 600 -- the window's height this tab is drawn for
RulesLevels.PAD_X = 12
RulesLevels.HEAD_H = 23
RulesLevels.ROW_H = 32
RulesLevels.COLS = { kind = 6, now = 238, inbox = 354, alarm = 564 }
RulesLevels.EXC_H = 26 -- an exception's row
RulesLevels.OPT_H = 22 -- a row of the two groups under them
RulesLevels.GAP = 8
RulesLevels.KINDS = { "gm", "whisper", "group", "guild", "requests", "nearby", "public", "game" }
-- a kind's words, its small line, its colour and its picture (a Core tile; none for two)
RulesLevels.SPEC = {
  gm = { "Game Master whispers", "Blizzard staff", "chanGm" },
  whisper = { "Whispers", "one to one, Battle.net too", "chanWhisper", "chat_people" },
  group = { "Group", "party, raid, instance", "chanParty", "chat_group" },
  guild = { "Guild", "guild and officer", "chanGuild", "chat_guild" },
  requests = { "Requests", "invites, ready checks, raid warnings", "text" },
  nearby = { "Nearby", "say, yell, emote", "text", "chat_nearby" },
  public = {
    "Public channels",
    "General, Trade, LFG, Services, zone, custom",
    "chanChannel",
    "chat_general",
  },
  game = { "Game", "loot, fights, quests, system, NPCs, addons", "chanSystem", "chat_game" },
}
local LEVEL_WORDS = { all = "All messages", mentions = "Mentions & hits", off = "Off" }
local ALARM_WORDS = { off = "Off", notice = "Notice", alarm = "Alarm" }
local KIND_SMALL = {
  whisper = "whisper",
  gm = "whisper",
  group = "group",
  guild = "guild",
  nearby = "nearby",
  public = "public channel",
  game = "game",
}

local pane
local parts = {}

local function caps(parent, text)
  local fs = S.SetRole(S.text(parent, 11, S.C.muted), "bookCaps")
  fs:SetText(S.SmallCaps(text))
  return fs
end

local function cell(parent, size, token)
  local fs = S.SetRole(S.text(parent, size or 12, S.C[token or "text"]), "bookSans")
  fs:SetWordWrap(false)
  fs:SetJustifyH("LEFT")
  return fs
end

local function seg(parent, words, order, onChange)
  local items = {}
  for _, id in ipairs(order) do
    items[#items + 1] = { id = id, label = L[words[id]] }
  end
  return S.segmented(parent, {
    items = items,
    height = 20,
    pad = 7,
    radius = "pill",
    quiet = true,
    size = 11,
    role = "bookSans",
    onChange = function(_, id)
      onChange(id)
    end,
  })
end

local function hairline(parent)
  local t = S.fill(parent, S.C.line, "BORDER")
  t:ClearAllPoints()
  t:SetHeight(1)
  return t
end

-- A small pill with a level's word (the fixed rows: "All messages", "Alarm").
local function pill(parent, token)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(18)
  f.token = token
  f.ground = S.roundFill(f, S.C[token], "pill")
  f.text = S.SetRole(S.text(f, 11, S.C[token]), "bookSans")
  f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
  return f
end

local function setPill(f, words, alpha)
  f.text:SetText(words)
  S.tint(f.ground, S.Tok(f, f.token), alpha or 0.24)
  f:SetWidth(math.floor((f.text:GetStringWidth() or 40) + 16 + 0.5))
end

local function chatLevels()
  local p = ns.mod.db.profile
  p.chat = type(p.chat) == "table" and p.chat or {}
  p.chat.levels = type(p.chat.levels) == "table" and p.chat.levels or {}
  return p.chat.levels
end

-- ---------------------------------------------------------------------------------------------
-- What the page sets
-- ---------------------------------------------------------------------------------------------

-- A kind's level for the Inbox (a Game Master's is fixed).
function RulesLevels.SetInbox(kind, level)
  if Levels.DEFAULTS[kind] == nil then
    return false
  end
  local levels = chatLevels()
  levels.byKind = type(levels.byKind) == "table" and levels.byKind or {}
  levels.byKind[kind] = level
  RulesLevels.Changed()
  return true
end

function RulesLevels.SetAlarm(kind, level)
  return Alarm.SetKind(kind, level) -- its news draws this page again
end

-- An exception's level set, or the place back to its kind (both levels).
function RulesLevels.SetPlaceInbox(key, level)
  ns.Board.SetLevel(key, level)
  RulesLevels.Changed()
end

function RulesLevels.BackToKind(key)
  ns.Board.SetLevel(key, nil)
  Alarm.SetPlace(key, nil)
  RulesLevels.Changed()
end

function RulesLevels.SetNameAlways(on)
  chatLevels().nameAlways = on and true or false
  RulesLevels.Changed()
end

function RulesLevels.SetInboxMode(mode)
  ns.Board.Settings().inboxMode = mode
  RulesLevels.Changed()
end

-- The Inbox and the tiles follow what was set; the page is drawn again.
function RulesLevels.Changed()
  local box = ns.Board.Frame()
  if box and box:IsVisible() then
    ns.Board.Rebuild()
  else
    ns.Board.Schedule()
  end
  RulesLevels.Draw()
end

-- The places that differ from their kind, in the Inbox or in their alarm: sorted by key.
function RulesLevels.Exceptions()
  local keys, seen = {}, {}
  local function take(t)
    for key, level in pairs(type(t) == "table" and t or {}) do
      if level ~= nil and not seen[key] and ns.Board.PlaceOfTile(key) then
        seen[key] = true
        keys[#keys + 1] = key
      end
    end
  end
  take(ns.Board.LevelSettings().override)
  take(Alarm.Config().override)
  table.sort(keys)
  return keys
end

-- What "now" says of a kind: how much of it there is.
function RulesLevels.Now(kind)
  local Compat = ns.Compat
  if kind == "gm" then
    return L["rare, and never missed"]
  elseif kind == "whisper" then
    local n = #ns.People.Order()
    return n == 1 and L["1 person"] or L["%d people"]:format(n)
  elseif kind == "group" then
    local n = Compat.GroupSize()
    if not n then
      return L["no group"]
    end
    return (Compat.InRaid() and L["a raid of %d"] or L["a party of %d"]):format(n)
  elseif kind == "guild" then
    local name = Compat.GuildName()
    return name and ("<" .. name .. ">") or L["no guild"]
  elseif kind == "requests" then
    return L["on the request bar"]
  elseif kind == "nearby" then
    return L["public"]
  elseif kind == "public" then
    return L["%d joined"]:format(#ns.Board.Channels())
  end
  return L["the Game tile"]
end

-- ---------------------------------------------------------------------------------------------
-- Building it
-- ---------------------------------------------------------------------------------------------

local function buildRow(kind)
  local spec = RulesLevels.SPEC[kind]
  local f = CreateFrame("Frame", nil, parts.table)
  f.kind = kind
  f.wash = S.fill(f, S.C.accent, "BACKGROUND")
  S.tint(f.wash, S.C.accent, 0)
  f.line = hairline(f)
  f.line:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  f.line:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(20, 20)
  f.icon:SetPoint("LEFT", f, "LEFT", RulesLevels.COLS.kind, 0)
  if spec[4] then
    f.icon:SetTexture(B.UI.IconTexture(spec[4]))
  else
    f.icon:Hide()
  end
  f.name = cell(f, 12, spec[3])
  f.name:SetPoint("TOPLEFT", f, "TOPLEFT", RulesLevels.COLS.kind + 28, -4)
  f.name:SetText(L[spec[1]])
  f.small = cell(f, 11, "dim")
  f.small:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -1)
  f.small:SetText(L[spec[2]])
  f.now = cell(f, 11.5, "muted")
  f.now:SetPoint("LEFT", f, "LEFT", RulesLevels.COLS.now, 0)
  if kind == "gm" then
    -- fixed: All messages and an Alarm
    f.fixedInbox = pill(f, "accent")
    f.fixedInbox:SetPoint("LEFT", f, "LEFT", RulesLevels.COLS.inbox, 0)
    f.fixedAlarm = pill(f, "chatAlarm")
    f.fixedAlarm:SetPoint("LEFT", f, "LEFT", RulesLevels.COLS.alarm, 0)
    f.lock = f:CreateTexture(nil, "ARTWORK")
    f.lock:SetSize(11, 11)
    f.lock:SetTexture(B.UI.GLYPH_PATHS.lock)
    f.lock:SetPoint("LEFT", f.fixedAlarm, "RIGHT", 6, 0)
    f.always = cell(f, 11, "dim")
    f.always:SetPoint("LEFT", f.lock, "RIGHT", 4, 0)
    f.always:SetText(L["always on"])
  else
    f.inbox = seg(f, LEVEL_WORDS, Levels.LEVELS, function(id)
      RulesLevels.SetInbox(kind, id)
    end)
    f.inbox:SetPoint("LEFT", f, "LEFT", RulesLevels.COLS.inbox, 0)
    f.alarm = seg(f, ALARM_WORDS, Alarm.LEVELS, function(id)
      RulesLevels.SetAlarm(kind, id)
    end)
    f.alarm:SetPoint("LEFT", f, "LEFT", RulesLevels.COLS.alarm, 0)
  end
  return f
end

local function buildException(i)
  local f = CreateFrame("Frame", nil, parts.exc)
  f:SetHeight(RulesLevels.EXC_H)
  f.name = cell(f, 12, "chanChannel")
  f.name:SetPoint("LEFT", f, "LEFT", 0, 0)
  f.small = cell(f, 11, "dim")
  f.small:SetPoint("LEFT", f.name, "RIGHT", 5, 0)
  f.inbox = seg(f, LEVEL_WORDS, Levels.LEVELS, function(id)
    RulesLevels.SetPlaceInbox(f.key, id)
  end)
  f.alarm = seg(f, ALARM_WORDS, Alarm.LEVELS, function(id)
    Alarm.SetPlace(f.key, id)
  end)
  f.back = S.action(f, {
    label = L["back to its kind"],
    boxed = true,
    height = 18,
    pad = 7,
    size = 11,
    role = "bookSans",
    onClick = function()
      RulesLevels.BackToKind(f.key)
    end,
  })
  f.back:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  parts.excRows[i] = f
  return f
end

-- A row of a group: a switch (or none) and its words; `right` a widget at the row's right.
local function option(group, words, onChange)
  local f = CreateFrame("Frame", nil, group)
  f:SetHeight(RulesLevels.OPT_H)
  local x = 0
  if onChange then
    f.toggle = S.toggle(f, {
      onChange = function(_, on)
        onChange(on)
      end,
    })
    f.toggle:SetPoint("LEFT", f, "LEFT", 0, 0)
    x = (f.toggle:GetWidth() or 26) + 8
  end
  f.text = cell(f, 12)
  f.text:SetPoint("LEFT", f, "LEFT", x, 0)
  f.text:SetText(words)
  group.rows[#group.rows + 1] = f
  return f
end

local function group(parent, title)
  local g = CreateFrame("Frame", nil, parent)
  g.title = caps(g, title)
  g.title:SetPoint("TOPLEFT", g, "TOPLEFT", 0, 0)
  g.line = hairline(g)
  g.line:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -15)
  g.line:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -15)
  g.rows = {}
  return g
end

local function picker(parent, onClick)
  return S.action(parent, {
    label = "",
    menu = true,
    boxed = true,
    height = 20,
    size = 11,
    pad = 7,
    role = "bookSans",
    onClick = onClick,
  })
end

function RulesLevels.CooldownWords(secs)
  if secs >= 120 and secs % 60 == 0 then
    return L["%d min"]:format(secs / 60)
  end
  return L["%d s"]:format(secs)
end

-- A sound's name as the page shows it (the locale's key is "sound: bell": the word alone).
local function soundWord(choices, id)
  return ((choices[id] or id):gsub("^sound: ", ""))
end

-- The sounds to choose for a level: the chat's own and SharedMedia's; chosen, it plays once.
function RulesLevels.SoundMenu(level, anchor)
  local choices = ns.Compat.SoundChoices()
  local ids = {}
  for id in pairs(choices) do
    if id ~= "none" then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids)
  local now = Alarm.Config().sound[level]
  local items = {}
  for _, id in ipairs(ids) do
    items[#items + 1] = {
      label = soundWord(choices, id),
      on = id == now,
      onClick = function()
        Alarm.SetSound(level, id)
        ns.Compat.PlaySound(id)
      end,
    }
  end
  B.UI.Menu(anchor, level == "alarm" and L["An Alarm's sound"] or L["A Notice's sound"], items, ns.mod)
  return items
end

function RulesLevels.CooldownMenu(anchor)
  local now = Alarm.Config().cooldown
  local items = {}
  for _, secs in ipairs(Alarm.COOLDOWNS) do
    items[#items + 1] = {
      label = RulesLevels.CooldownWords(secs),
      on = secs == now,
      onClick = function()
        Alarm.Set("cooldown", secs)
      end,
    }
  end
  B.UI.Menu(anchor, L["Once per rule or channel within"], items, ns.mod)
  return items
end

-- The pane, built once in the Rules window's content.
function RulesLevels.Build(content)
  if pane then
    return pane
  end
  pane = CreateFrame("Frame", nil, content)
  parts.table = CreateFrame("Frame", nil, pane)
  parts.heads = {}
  for key, words in pairs({ kind = "kind", now = "now", inbox = "goes to the inbox", alarm = "alarm" }) do
    parts.heads[key] = caps(parts.table, L[words])
  end
  parts.headLine = hairline(parts.table)
  parts.rows = {}
  for _, kind in ipairs(RulesLevels.KINDS) do
    parts.rows[kind] = buildRow(kind)
  end
  -- the exceptions
  parts.exc = group(pane, L["Exceptions: one channel against its kind"])
  parts.excRows = {}
  parts.excNone = cell(parts.exc, 12, "dim")
  parts.excNone:SetText(L["None. A right click on a tile sets one."])
  parts.excMore = cell(parts.exc, 11, "dim")
  -- the player's name
  local name = group(pane, L["Your name"])
  parts.name = name
  name.chipRow = CreateFrame("Frame", nil, name)
  name.chipRow:SetHeight(RulesLevels.OPT_H)
  name.rows[1] = name.chipRow
  name.chips = {}
  name.add = CreateFrame("Button", nil, name.chipRow)
  name.add:SetHeight(20)
  name.add.spec = { dashed = true }
  name.add.edges = S.roundEdges(name.add, S.C.line, "pill")
  name.add.text = S.SetRole(S.text(name.add, 11, S.C.muted), "bookSans")
  name.add.text:SetPoint("CENTER", name.add, "CENTER", 0, 0)
  name.add.text:SetText(L["+ name"])
  name.add:SetScript("OnClick", function()
    -- one place edits the names: the built-in rule's editor
    ns.RulesWindow.Show(ns.WordRules.NAME_ID)
    ns.RulesWindow.AddingWord(true)
  end)
  name.alts = cell(name.chipRow, 11, "dim")
  name.alts:SetText(L["and your alts' names"])
  name.always = option(name, L["Your name reaches the Inbox even where it is Off"], RulesLevels.SetNameAlways)
  name.mode = option(name, L["Open the Inbox as"])
  name.mode.seg = seg(
    name.mode,
    { timeline = "Timeline", unread = "Unread only" },
    { "timeline", "unread" },
    RulesLevels.SetInboxMode
  )
  name.mode.seg:SetPoint("RIGHT", name.mode, "RIGHT", 0, 0)
  -- how an alarm reaches the player
  local reach = group(pane, L["How an alarm reaches you"])
  parts.reach = reach
  reach.button = option(reach, L["The alarm button by your action bars"], function(on)
    Alarm.Set("showButton", on)
  end)
  reach.flash = option(reach, L["Flash the taskbar while the game is in the background"], function(on)
    Alarm.Set("flash", on)
  end)
  reach.sound = option(reach, L["A sound on the Master channel"], function(on)
    Alarm.Set("soundOn", on)
  end)
  -- a sound per level (the plan's data), each a select
  reach.sound.alarm = picker(reach.sound, function(self)
    RulesLevels.SoundMenu("alarm", self)
  end)
  reach.sound.alarm:SetPoint("RIGHT", reach.sound, "RIGHT", 0, 0)
  reach.sound.alarm.tip = L["An Alarm's sound"]
  reach.sound.notice = picker(reach.sound, function(self)
    RulesLevels.SoundMenu("notice", self)
  end)
  reach.sound.notice.tip = L["A Notice's sound"]
  reach.cooldown = option(reach, L["Once per rule or channel within"])
  reach.cooldown.pick = picker(reach.cooldown, function(self)
    RulesLevels.CooldownMenu(self)
  end)
  reach.cooldown.pick:SetPoint("RIGHT", reach.cooldown, "RIGHT", 0, 0)
  reach.still = option(reach, L["Nothing pulses inside the chat window"], function(on)
    Alarm.Set("reducedMotion", on)
  end)
  -- the client's own "Sound in Background": said, with a button, while it is off
  reach.bg = CreateFrame("Frame", nil, reach)
  reach.bg:SetHeight(RulesLevels.OPT_H + 8)
  reach.bg.text = cell(reach.bg, 11, "dim")
  reach.bg.text:SetWordWrap(true)
  reach.bg.text:SetPoint("LEFT", reach.bg, "LEFT", 0, 0)
  reach.bg.text:SetText(L["The game plays no sound while it is in the background."])
  reach.bg.on = S.action(reach.bg, {
    label = L["Switch it on"],
    boxed = true,
    height = 18,
    pad = 7,
    size = 11,
    role = "bookSans",
    onClick = function()
      Alarm.SetBackgroundSound(true)
      RulesLevels.Draw()
    end,
  })
  reach.bg.on:SetPoint("RIGHT", reach.bg, "RIGHT", 0, 0)
  reach.rows[#reach.rows + 1] = reach.bg
  pane:Hide()
  return pane
end

-- ---------------------------------------------------------------------------------------------
-- Laying it out, drawing it
-- ---------------------------------------------------------------------------------------------

-- A group's rows under its title; returns its height. Hidden rows take no room.
local function layGroup(g, width)
  g:SetWidth(width)
  local y = 16 + 4
  for _, row in ipairs(g.rows) do
    if row:IsShown() then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -y)
      row:SetWidth(width)
      y = y + (row:GetHeight() or RulesLevels.OPT_H)
    end
  end
  g:SetHeight(y)
  return y
end

function RulesLevels.Layout(width, height)
  if not pane then
    return
  end
  local pad, GAP = RulesLevels.PAD_X, RulesLevels.GAP
  local w = math.max(0, width - 2 * pad)
  pane:SetSize(width, height)
  -- the table
  local C = RulesLevels.COLS
  parts.table:ClearAllPoints()
  parts.table:SetPoint("TOPLEFT", pane, "TOPLEFT", pad, -4)
  local tableH = RulesLevels.HEAD_H + #RulesLevels.KINDS * RulesLevels.ROW_H
  parts.table:SetSize(w, tableH)
  for key, fs in pairs(parts.heads) do
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", parts.table, "TOPLEFT", C[key], -(RulesLevels.HEAD_H / 2 + 1))
  end
  parts.headLine:ClearAllPoints()
  parts.headLine:SetPoint("TOPLEFT", parts.table, "TOPLEFT", 0, -(RulesLevels.HEAD_H - 1))
  parts.headLine:SetPoint("TOPRIGHT", parts.table, "TOPRIGHT", 0, -(RulesLevels.HEAD_H - 1))
  for i, kind in ipairs(RulesLevels.KINDS) do
    local row = parts.rows[kind]
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", parts.table, "TOPLEFT", 0, -(RulesLevels.HEAD_H + (i - 1) * RulesLevels.ROW_H))
    row:SetSize(w, RulesLevels.ROW_H)
    row.now:SetWidth(C.inbox - C.now - 8)
    row.small:SetWidth(C.now - C.kind - 34)
  end
  -- the two groups stand at the foot; the exceptions take what lies between
  local colW = math.floor((w - 16) / 2)
  local nameH = layGroup(parts.name, colW)
  local reachH = layGroup(parts.reach, colW)
  local footH = math.max(nameH, reachH)
  local y = 4 + tableH + GAP
  local room = height - y - GAP - footH - 6 - 20
  local keys = RulesLevels.Exceptions()
  local fit = math.max(1, math.floor(room / RulesLevels.EXC_H))
  local shown = math.min(#keys, fit)
  if #keys > fit then
    shown = math.max(1, fit - 1) -- the last line counts the rest
  end
  parts.excShown = shown
  for i = 1, shown do
    local row = parts.excRows[i] or buildException(i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", parts.exc, "TOPLEFT", 0, -(20 + (i - 1) * RulesLevels.EXC_H))
    row:SetWidth(w)
    row.inbox:ClearAllPoints()
    row.inbox:SetPoint("LEFT", row, "LEFT", C.inbox - 160, 0)
    row.alarm:ClearAllPoints()
    row.alarm:SetPoint("LEFT", row.inbox, "RIGHT", 12, 0)
  end
  parts.excNone:ClearAllPoints()
  parts.excNone:SetPoint("TOPLEFT", parts.exc, "TOPLEFT", 0, -24)
  parts.excMore:ClearAllPoints()
  parts.excMore:SetPoint("TOPLEFT", parts.exc, "TOPLEFT", 0, -(24 + shown * RulesLevels.EXC_H))
  local lines = math.max(1, shown + ((#keys > shown) and 1 or 0))
  local excH = 20 + lines * RulesLevels.EXC_H
  parts.exc:ClearAllPoints()
  parts.exc:SetPoint("TOPLEFT", pane, "TOPLEFT", pad, -y)
  parts.exc:SetSize(w, excH)
  y = y + excH + GAP
  parts.name:ClearAllPoints()
  parts.name:SetPoint("TOPLEFT", pane, "TOPLEFT", pad, -y)
  parts.reach:ClearAllPoints()
  parts.reach:SetPoint("TOPLEFT", pane, "TOPLEFT", pad + colW + 16, -y)
  -- the name's chips in a row
  local name = parts.name
  local x = 0
  for _, chip in ipairs(name.chips) do
    if chip:IsShown() then
      chip:ClearAllPoints()
      chip:SetPoint("LEFT", name.chipRow, "LEFT", x, 0)
      x = x + (chip:GetWidth() or 40) + 6
    end
  end
  name.add:SetWidth(math.floor((name.add.text:GetStringWidth() or 40) + 16 + 0.5))
  name.add:ClearAllPoints()
  name.add:SetPoint("LEFT", name.chipRow, "LEFT", x, 0)
  name.alts:ClearAllPoints()
  name.alts:SetPoint("LEFT", name.add, "RIGHT", 8, 0)
  -- the Notice's sound left of the Alarm's
  local sound = parts.reach.sound
  sound.notice:ClearAllPoints()
  sound.notice:SetPoint("RIGHT", sound.alarm, "LEFT", -6, 0)
  parts.reach.bg.text:SetWidth(math.max(40, colW - (parts.reach.bg.on:GetWidth() or 70) - 8))
  RulesLevels.needH = y + footH + 6
end

local function nameChip(i)
  local name = parts.name
  local c = name.chips[i]
  if not c then
    c = CreateFrame("Frame", nil, name.chipRow)
    c:SetHeight(20)
    c.fill = S.roundFill(c, S.C.ruleGold, "pill")
    c.text = S.SetRole(S.text(c, 11, S.C.ruleGold), "bookSans")
    c.text:SetPoint("CENTER", c, "CENTER", 0, 0)
    name.chips[i] = c
  end
  return c
end

function RulesLevels.Draw()
  if not (pane and pane:IsVisible()) then
    return
  end
  ns.RulesWindow.LayoutPane() -- the exceptions' rows as they are now
  local levels = ns.Board.LevelSettings()
  local alarms = Alarm.Config()
  for _, kind in ipairs(RulesLevels.KINDS) do
    local row = parts.rows[kind]
    row.now:SetText(RulesLevels.Now(kind))
    S.tint(row.line, S.Tok(row, "line"), 0.55)
    if kind == "gm" then
      S.tint(row.wash, S.Tok(row, "accent"), 0.08)
      setPill(row.fixedInbox, L[LEVEL_WORDS.all], 0.24)
      setPill(row.fixedAlarm, L[ALARM_WORDS.alarm], 0.26)
      S.ink(row.fixedAlarm.text, S.Tok(row, "chatAlarmText"))
      S.tint(row.lock, S.Tok(row, "dim"), 1)
    else
      row.inbox:SetValue(levels.byKind[kind])
      row.alarm:SetValue(alarms.byKind[kind])
    end
  end
  -- the exceptions
  local keys = RulesLevels.Exceptions()
  local shown = math.min(parts.excShown or 0, #keys)
  for i, row in ipairs(parts.excRows) do
    local key = keys[i]
    if i <= shown and key then
      local place = ns.Board.PlaceOfTile(key)
      row.key = key
      local person = key:sub(1, 2) == "w:"
      row.name:SetText(person and ns.Model.ShortName(key:sub(3)) or ns.Board.WhereWord(key))
      S.ink(row.name, S.Tok(row, person and "chanWhisper" or "chanChannel"))
      row.small:SetText(L[KIND_SMALL[place.kind] or "public channel"])
      row.inbox:SetValue(Levels.Level(place, levels))
      row.alarm:SetValue(Alarm.Level(place, alarms))
      row:Show()
    else
      row:Hide()
    end
  end
  parts.excNone:SetShown(#keys == 0)
  parts.excMore:SetShown(#keys > shown)
  if #keys > shown then
    parts.excMore:SetText(L["and %d more: a right click on their tiles"]:format(#keys - shown))
  end
  -- the player's names: the character, the alts, the words added
  local names = ns.Chat.NameWords and ns.Chat.NameWords() or {}
  local name = parts.name
  for i, word in ipairs(names) do
    local c = nameChip(i)
    c.text:SetText(word)
    S.ink(c.text, S.Tok(c, "ruleGold"))
    S.tint(c.fill, S.Tok(c, "ruleGold"), 0.22)
    c:SetWidth(math.floor((c.text:GetStringWidth() or 30) + 16 + 0.5))
    c:SetShown(i <= 4) -- a row's worth; the built-in rule's editor shows them all
  end
  for i = #names + 1, #name.chips do
    name.chips[i]:Hide()
  end
  name.always.toggle:SetOn(levels.nameAlways)
  name.mode.seg:SetValue(ns.Board.Settings().inboxMode == "unread" and "unread" or "timeline")
  -- how an alarm reaches the player
  local reach = parts.reach
  reach.button.toggle:SetOn(alarms.showButton)
  reach.flash.toggle:SetOn(alarms.flash)
  reach.sound.toggle:SetOn(alarms.soundOn)
  local choices = ns.Compat.SoundChoices()
  reach.sound.notice:SetLabel(soundWord(choices, alarms.sound.notice))
  reach.sound.alarm:SetLabel(soundWord(choices, alarms.sound.alarm))
  reach.cooldown.pick:SetLabel(RulesLevels.CooldownWords(alarms.cooldown))
  reach.still.toggle:SetOn(alarms.reducedMotion)
  local silent = alarms.soundOn and Alarm.BackgroundSound() == false
  if reach.bg:IsShown() ~= silent then
    reach.bg:SetShown(silent)
  end
  ns.RulesWindow.LayoutPane()
end

function RulesLevels.Pane()
  return pane
end

function RulesLevels.Parts()
  return parts
end
