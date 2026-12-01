-- Bastian's Chat rebooted (ADR 0094, plan-chat-reboot.md CR1): the main window as a board of tiles
-- beside one conversation. The board (200 wide, the full height under the title strip) shows every
-- place as a tile that never moves while shown; the conversation takes the rest: the head over the
-- lines, the lines, the input line. The Inbox (by the levels of Levels.lua) is the start view.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local Compat, Model, Levels, Faces, Mixes = ns.Compat, ns.Model, ns.Levels, ns.Faces, ns.Mixes

local Board = {}
ns.Board = Board

-- lengths in game units (chat.md "The window"; the approved board, 1 unit = 1.2 px there)
Board.MIN_W, Board.MIN_H = 440, 280
Board.FIRST_W, Board.FIRST_H = 766, 371 -- the window the first time the board shows (the owner's)
Board.BOARD_W = 200 -- the board's column
Board.HIDE_BELOW = 600 -- narrower than this the board hides; who waits moves into the head
Board.PAD_X, Board.PAD_Y = 6, 7
Board.COLS = 4
Board.GAP_X, Board.GAP_Y = 3, 4
Board.TILE_H = 46 -- a tile: the picture 26, its name in 11
Board.TILE_MIN_H = 38 -- the tiles shrink to this where the board's rows would not fit
Board.TILE_TOP = 4 -- the picture's room above it in a tile
Board.PIC = 26
Board.SEP = 13 -- a section's rule with its room above and below (6, 1, 6)
-- the find line in the head: its width at rest (the small window's), wide, its lens
Board.FIND_SMALL, Board.FIND_NARROW, Board.FIND_WIDE, Board.FIND_LENS = 96, 64, 220, 11
Board.INPUT_H = 26
Board.ASKS_H = 26
Board.PLATES_H = 24 -- the proposed answers' row in a person's view (V12)
Board.CHIP_H = 20 -- a chip in the head (the small window's who waits)
Board.TARGET_H = 18 -- the input line's target chip
Board.HEAD_BUTTON, Board.HEAD_GLYPH = 20, 15 -- the head's own buttons and their pictograms
Board.SEAL, Board.SEAL_RIM = 14, 1.5 -- a count on the seal, the band's ring around it
Board.ACTIVE_SECS = 30 * 60 -- whoever spoke in the last half hour is active
Board.PEOPLE_ROWS = 2 -- people's rows on the board; who does not fit is counted on People
Board.RAIL_W = 0 -- the Front's contract (the request bar and People read it); no rail here
Board.MAX = 600 -- lines a view holds
Board.LFG_SECS = 15 * 60 -- an LFG post is gone from LFG after this (ADR 0095 decision 4)
Board.AGE_EVERY = 60 -- seconds: Trade's and LFG's ages drawn again while one of them shows
-- a person's rings (chat.md "Portraits"): the class colour, the gap, the gold of their turn
Board.RINGS = {
  tile = { ring = 2, gap = 1.2, turn = 1.4 },
  head = { ring = 1.5, gap = 1.1, turn = 1.2 },
  run = { ring = 1.5, gap = 1.1, turn = 1.2 },
  chip = { ring = 1.2, gap = 1, turn = 1 },
  find = { ring = 2, gap = 1.2, turn = 1.4 }, -- the finder's results (CR2)
  big = { ring = 3, gap = 1.5, turn = 1.5 }, -- the finder's chosen person
}

-- a tile's picture: Core's tiles (plan-chat-reboot.md §4)
Board.KINDS = {
  inbox = "chat_inbox",
  group = "chat_group",
  guild = "chat_guild",
  all = "chat_all",
  people = "chat_people",
  game = "chat_game",
  nearby = "chat_nearby",
  plus = "chat_plus",
  mixed = "chat_mix", -- a view of several tiles (CR6)
}
Board.LABELS = {
  inbox = "Inbox",
  group = "Group",
  guild = "Guild",
  all = "All",
  people = "People",
  game = "Game",
  nearby = "Nearby",
  plus = "Rule",
  mixed = "Mixed",
}
-- a public channel's picture by its kind (Words.ChannelKind: in every client language)
Board.CHANNEL_KINDS = { trade = "chat_trade", lfg = "chat_lfg", services = "chat_services" }
-- the input line's target by its slash command, and the channel colour it is drawn in
Board.TARGETS = {
  s = { "Say", "chanSay" },
  y = { "Yell", "chanYell" },
  p = { "Party", "chanParty" },
  ra = { "Raid", "chanRaid" },
  i = { "Instance", "chanParty" },
  g = { "Guild", "chanGuild" },
  o = { "Officer", "chanOfficer" },
}
Board.SLASH = {
  SAY = "/s ",
  YELL = "/y ",
  PARTY = "/p ",
  RAID = "/ra ",
  INSTANCE_CHAT = "/i ",
  GUILD = "/g ",
  OFFICER = "/o ",
}
-- a line's tag (in the Inbox, All, a rule's view): the place's word and colour
local TAGS = {
  WHISPER = { "Whisper", "chanWhisper" },
  WHISPER_INFORM = { "Whisper", "chanWhisper" },
  AFK = { "Whisper", "chanWhisper" },
  DND = { "Whisper", "chanWhisper" },
  BN_WHISPER = { "Whisper", "chanBnet" },
  BN_WHISPER_INFORM = { "Whisper", "chanBnet" },
  PARTY = { "Party", "chanParty" },
  PARTY_LEADER = { "Party", "chanParty" },
  RAID = { "Raid", "chanRaid" },
  RAID_LEADER = { "Raid", "chanRaid" },
  RAID_WARNING = { "Raid warning", "chanWarning" },
  INSTANCE_CHAT = { "Instance", "chanParty" },
  INSTANCE_CHAT_LEADER = { "Instance", "chanParty" },
  GUILD = { "Guild", "chanGuild" },
  GUILD_ACHIEVEMENT = { "Guild", "chanGuild" },
  OFFICER = { "Officer", "chanOfficer" },
  SAY = { "Say", "chanSay" },
  YELL = { "Yell", "chanYell" },
  EMOTE = { "Emote", "chanEmote" },
  TEXT_EMOTE = { "Emote", "chanEmote" },
  LOOT = { "Loot", "chanLoot" },
  MONEY = { "Money", "chanLoot" },
  CURRENCY = { "Loot", "chanLoot" },
  COMBAT_XP_GAIN = { "Experience", "chanXp" },
  COMBAT_FACTION_CHANGE = { "Reputation", "chanRep" },
  SYSTEM = { "System", "chanSystem" },
  SKILL = { "System", "chanSystem" },
  ACHIEVEMENT = { "System", "chanSystem" },
  MONSTER_SAY = { "NPC", "chanNpc" },
  MONSTER_YELL = { "NPC", "chanNpc" },
  MONSTER_EMOTE = { "NPC", "chanNpc" },
  MONSTER_WHISPER = { "NPC", "chanNpc" },
  RAID_BOSS_EMOTE = { "NPC", "chanNpc" },
  RAID_BOSS_WHISPER = { "NPC", "chanNpc" },
}
local LEVEL_WORDS = { all = "All messages", mentions = "Mentions and hits", off = "Off" }
local ALARM_WORDS = { off = "Off", notice = "Notice", alarm = "Alarm" }

local win -- View's record of the main window (W)
local box -- the pane in the window's content: find, the lines, the plates, the requests, input
local list -- the lines (a VirtualList)
local aside -- the board's column (the window's aside)
local head = {} -- the parts in the window's head
local tiles = {} -- [id] = a tile's button
local rules = {} -- the sections' rules on the board
-- inbox, all, place (key), person (key), people, rule (key), mix (keys = { tile id, ... }, saved =
-- the kept mix's id or nil: several tiles in one view, CR6)
local view = { kind = "inbox" }
local mark -- "N new" in a place's or a rule's view: { id, n }; a person's: { line, n }
local divider -- the Inbox's "N new" item in the list shown
local shownKeys = {} -- [repost key] = the item of the newest post shown (a repost hides the older)
local narrow = false -- the board hidden: by width or by hand
local attached = false
-- Where Enter writes (ADR 0094 §8, CR1.1): a tile's choice since the player last wrote, else
-- where the player last wrote, else the game's own (Board.Target)
local chosen -- a slash command chosen by a click on a tile or in the chip's menu
local wrote -- where the player last wrote (a sticky chat type): a slash, or "bn" (Battle.net)
local wasGrouped -- in a group when last looked (the group's "since")
local groupSince -- when the group formed this session
-- The lines not yet read, this session (chat.md "Badges"): one state per line. A line is read
-- when its place, its person or its rule is opened, or by Mark all read; the Inbox shows and
-- counts what is unread (the approved board: its count stays while it shows).
local unread = {} -- [record id] = { key = placeKey, hit, inbox, rules = { [rule id] = true } }
local byKey = {} -- [placeKey] = { [record id] = true }
local byRule = {} -- [rule id] = { [record id] = true }
local counts = {} -- [placeKey] = { lines, hits }
local ruleCounts = {} -- [rule id] = n
local inboxN = 0
local arrivals = {} -- people's keys in the order they became active (the board's slots)
local seenChannels = {} -- [base name] = true: a channel a line came from this session
local find = { words = nil } -- the find line
local pending = false -- a redraw of the tiles is due
local feed -- Trade's or LFG's posts as cards while the view shows them so (Rows.NewFeed, CR5)
local shownDay -- the day of the last line the main window's list holds (a day's word at midnight)
local naming -- the head's name line is open: { keys, id (a kept mix renamed) } (CR6)
local muteTimer -- runs out with the next mute that ends (the tiles are drawn again then)

local function store()
  return ns.Chat.Store()
end

local function P()
  return ns.People
end

local function short(name)
  return Model.ShortName(name)
end

local function isPerson(id)
  return type(id) == "string" and id:sub(1, 2) == "w:"
end

local function isRule(id)
  return type(id) == "string" and id:sub(1, 5) == "rule:"
end

-- A rule tile's rule id: a number, or "name" (the built-in rule of the player's name).
local function ruleOf(id)
  local key = id:sub(6)
  return tonumber(key) or key
end

-- What the player did with CR6's parts this session, counts only (/bprobe chatreboot reads them,
-- X38 to X41: does a Ctrl+click arrive, does a tile's drag, do the keys): never a name or a word.
local useCounts = {}
function Board.Count(what)
  useCounts[what] = (useCounts[what] or 0) + 1
end

function Board.UseCounts()
  local out = {}
  for what, n in pairs(useCounts) do
    out[what] = n
  end
  return out
end

-- A kept mix's tile: "mix:<id>" (CR6).
local function isMix(id)
  return type(id) == "string" and id:sub(1, 4) == "mix:"
end

local function mixOf(id)
  return tonumber(id:sub(5))
end

local function boardShown()
  return ns.View.LayoutKind() == "board"
end

-- ---------------------------------------------------------------------------------------------
-- Settings (plan-chat-reboot.md §3): profile.chat.levels and profile.chat.board
-- ---------------------------------------------------------------------------------------------

local function chatSettings()
  local p = ns.mod.db.profile
  p.chat = type(p.chat) == "table" and p.chat or {}
  return p.chat
end

function Board.Settings()
  local c = chatSettings()
  c.board = type(c.board) == "table" and c.board or {}
  local b = c.board
  b.order = type(b.order) == "table" and b.order or {}
  b.favs = type(b.favs) == "table" and b.favs or {}
  b.cards = type(b.cards) == "table" and b.cards or {} -- [trade | lfg] = true: its posts as cards
  -- CR6: the kept mixes { { id, name, places }, ... }, the rule tiles' order { rule id, ... } (the
  -- rules' own order says which wins a word, never where its tile stands), the mutes
  -- { [tile id] = when it ends }
  b.mixes = type(b.mixes) == "table" and b.mixes or {}
  b.rules = type(b.rules) == "table" and b.rules or {}
  b.muted = type(b.muted) == "table" and b.muted or {}
  return b
end

-- Is a tile muted (chat.md "The board": Mute for an hour, until tomorrow)? -> when it ends, or nil.
function Board.Muted(id)
  local muted = Board.Settings().muted
  if next(muted) == nil then
    return nil
  end
  return Mixes.Muted(muted, id, time())
end

-- The levels as Levels.lua reads them (the defaults of chat.md filled in).
function Board.LevelSettings()
  local c = chatSettings()
  c.levels = type(c.levels) == "table" and c.levels or {}
  return Levels.Settings(c.levels)
end

-- An exception for one place, or back to its kind (nil).
function Board.SetLevel(placeKey, level)
  local c = chatSettings()
  c.levels = type(c.levels) == "table" and c.levels or {}
  c.levels.override = type(c.levels.override) == "table" and c.levels.override or {}
  c.levels.override[placeKey] = level
  Board.Schedule()
end

-- ---------------------------------------------------------------------------------------------
-- Who a person is (the board's portraits, chat.md "Portraits")
-- ---------------------------------------------------------------------------------------------

-- What the client told of a GUID, asked once a session (X20: race and sex assumed).
function Board.LookOfGuid(guid)
  return P().LookOfGuid(guid)
end

-- A person's look by their record: race, sex and class of their GUID (the client's answer this
-- session, else what the record kept since CR2), the class the conversation's info knows, a Game
-- Master's mark, the GUID (the real face's number). Every part unknown stays nil.
function Board.LookOf(key)
  local c = key and P().Convo(key)
  if not c then
    return nil
  end
  local look = { guid = c.guid }
  local g = c.guid and Board.LookOfGuid(c.guid)
  for _, field in ipairs({ "race", "sex", "class", "raceName", "className" }) do
    look[field] = (g and g[field]) or c[field]
  end
  local info = c.info
  if not look.class and type(info) == "table" then
    look.class, look.className = info.class, info.className
  end
  look.gm = c.gm and true or nil
  return look
end

-- A disc of `d` in `frame`'s middle (Core's Disc: rings, dots, seals' grounds).
local function disc(frame, d, layer, sub)
  local t = frame:CreateTexture(nil, layer, nil, sub)
  t:SetTexture(S.DISC)
  t:SetSize(d, d)
  t:SetPoint("CENTER", frame, "CENTER", 0, 0)
  return t
end

-- A person's round picture: the picture cropped round, a ring of the class colour around it, a
-- gold ring outside that while it is their turn. `kind` = tile, head, run or chip (Board.RINGS).
function Board.NewFace(parent, size, kind)
  local r = Board.RINGS[kind or "tile"] or Board.RINGS.tile
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.turn = disc(f, size + 2 * (r.ring + r.gap + r.turn), "BACKGROUND", 1)
  f.gap = disc(f, size + 2 * (r.ring + r.gap), "BACKGROUND", 2)
  f.ring = disc(f, size + 2 * r.ring, "BORDER", 0)
  f.pic = f:CreateTexture(nil, "ARTWORK")
  f.pic:SetAllPoints(f)
  B.Compat.AddMask(f.pic, S.DISC) -- one round mask (three at most a texture, CLAUDE.md §12)
  S.tint(f.gap, S.C.panel)
  S.tint(f.turn, S.C.accent)
  f.turn:Hide()
  f.gap:Hide()
  return f
end

-- Paints a picture of the chain (Faces.Chain) on a texture: the first that draws (a file the
-- client lacks leaves GetTexture nil, CLAUDE.md §12; Core's tiles always draw). -> how.
function Board.PaintPicture(pic, look)
  for _, pick in ipairs(Faces.Chain(look, Faces.index)) do
    local how, a, crop = pick[1], pick[2], pick[3]
    if Faces.IsFile(how) then
      pic:SetTexture(a)
      pic:SetTexCoord(crop[1], crop[2], crop[3], crop[4])
      if pic:GetTexture() ~= nil then
        return how
      end
    else
      pic:SetTexture(B.UI.IconTexture(a))
      pic:SetTexCoord(0, 1, 0, 1)
      return how
    end
  end
  return nil
end

-- Paints a face: `key` a person's conversation key, or "me". `turn`: the gold ring.
function Board.PaintFace(f, key, turn)
  local look = key == "me" and Compat.PlayerLook() or Board.LookOf(key) or {}
  local how = Board.PaintPicture(f.pic, look)
  local r, g, b = Compat.ClassColor(look.class)
  if look.gm then
    S.tint(f.ring, S.Tok(f, "chanGm") or S.C.chanGm)
  elseif r then
    S.painted[f.ring] = nil
    f.ring:SetVertexColor(r, g, b, 1) -- the client's class colour, a value
  else
    S.tint(f.ring, S.Tok(f, "line") or S.C.line)
  end
  S.tint(f.gap, S.Tok(f, "panel") or S.C.panel)
  S.tint(f.turn, S.Tok(f, "accent") or S.C.accent)
  f.turn:SetShown(turn == true)
  f.gap:SetShown(turn == true)
  return how
end

-- ---------------------------------------------------------------------------------------------
-- Places and their unread lines (chat.md "Badges")
-- ---------------------------------------------------------------------------------------------

-- the Guild tile holds the guild's and the officers' places
local TILE_OF_PLACE = { officer = "guild" }

-- The channels of the trade kind are one tile ("verschmelze trade, tradelocal und
-- den addon channel zu einem"): Trade, Trade (Local) and what the shared feed brings.
local function tradeTile(placeKey)
  if type(placeKey) ~= "string" or placeKey:sub(1, 3) ~= "ch:" then
    return nil
  end
  if ns.Channels.Kind(placeKey:sub(4)) ~= "trade" then
    return nil
  end
  return "ch:" .. ns.Channels.TileName("trade", Board.Settings().order)
end

function Board.TileOf(placeKey)
  return TILE_OF_PLACE[placeKey] or tradeTile(placeKey) or placeKey
end

function Board.PlacesOf(id)
  if id == "guild" then
    return { "guild", "officer" }
  end
  if tradeTile(id) == id then
    local out, seen = { id }, { [id] = true }
    for key in pairs(byKey) do
      if not seen[key] and tradeTile(key) == id then
        seen[key] = true
        out[#out + 1] = key
      end
    end
    return out
  end
  return { id }
end

-- The word rules that stand as a tile (CR3; chat.md "Word rules"), where the player moved them
-- (CR6: `board.rules`; a rule not moved stands after those, in the rules' own order).
function Board.Rules()
  local ruled = ns.RuleBook.Tiles()
  local order = Board.Settings().rules
  if #order == 0 then
    return ruled
  end
  return Mixes.Ordered(ruled, order, function(rule)
    return rule.id
  end)
end

-- Is a line's place muted now (its tile's mute; never a Game Master)? Kept on the place, where
-- Levels reads it: nothing of a muted place reaches the Inbox or its tile's badge.
local function quiet(place)
  if place.muted == nil then
    place.muted = place.kind ~= "gm" and Board.Muted(Board.TileOf(place.key)) ~= nil
  end
  return place.muted
end

local function inInbox(rec, place, s)
  quiet(place)
  return Levels.InInbox(rec, place, s)
end

-- Does a view read a line as it comes: its place's tile, its person, a rule that hit it?
local function reads(v, place, ruleHits)
  if v.kind == "place" then
    return Board.TileOf(place.key) == v.key
  elseif v.kind == "person" then
    return place.key == "w:" .. tostring(v.key)
  elseif v.kind == "rule" then
    return ruleHits ~= nil and ruleHits[v.key] == true
  elseif v.kind == "mix" then
    local tile = Board.TileOf(place.key)
    for _, id in ipairs(v.keys) do
      if id == tile or (isRule(id) and ruleHits ~= nil and ruleHits[ruleOf(id)] == true) then
        return true
      end
    end
  end
  return false
end

-- Does a window show a line's place now (the line is read as it comes)? The Inbox and All read
-- nothing; a rule's view reads its hits; a mixed view each of its tiles; a place out in a window
-- of its own is read there (CR6: read state is shared).
local function readHere(rec, place, ruleHits)
  if not boardShown() or not ns.Combat.Draws(rec) then
    return false
  end
  if box and box:IsVisible() and reads(view, place, ruleHits) then
    return true
  end
  for _, pane in ipairs(ns.Places.Panes()) do
    if reads(pane.view, place, ruleHits) then
      return true
    end
  end
  return false
end

-- One line read: out of every count it was in.
local function forget(id)
  local e = unread[id]
  if not e then
    return
  end
  unread[id] = nil
  local set = byKey[e.key]
  if set then
    set[id] = nil
  end
  local c = counts[e.key]
  if c then
    c.lines = c.lines - 1
    if e.hit then
      c.hits = c.hits - 1
    end
  end
  if e.inbox then
    inboxN = inboxN - 1
  end
  ns.Alarm.SeenLine(id) -- a line read is an alarm seen
  for name in pairs(e.rules or {}) do
    if byRule[name] then
      byRule[name][id] = nil
    end
    ruleCounts[name] = (ruleCounts[name] or 1) - 1
  end
end

-- The unread lines' place in the Inbox reckoned again (a tile was muted, or its mute ended): a
-- muted place's lines leave the Inbox's count and come back with the mute's end.
local function reInbox()
  local s = Board.LevelSettings()
  for id, e in pairs(unread) do
    local rec = store():Get(id)
    if rec then
      local now = inInbox(rec, Levels.Place(rec), s)
      if now ~= e.inbox then
        e.inbox = now
        inboxN = inboxN + (now and 1 or -1)
      end
    end
  end
end

-- A line came from someone else: unread in its place (a whisper: its person), in the Inbox when
-- it goes there, in the rules it hits; unless the window shows it (also while hidden).
function Board.Note(rec)
  if type(rec) ~= "table" or rec.own or rec.junk or not rec.id then
    return
  end
  local place = Levels.Place(rec)
  local s = Board.LevelSettings()
  local hits = ns.RuleBook.Apply(rec) -- the rules it hits; its name and Inbox marks for Levels
  local read = readHere(rec, place, hits)
  if not quiet(place) then -- a muted place raises nothing (chat.md "The board")
    ns.Alarm.OnLine(rec, place, hits, read) -- a Notice or an Alarm (chat.md "Alarms")
  end
  if read then
    return
  end
  local e = {
    key = place.key,
    hit = Levels.Names(rec) or Levels.Hits(rec),
    inbox = inInbox(rec, place, s),
    rules = hits,
  }
  unread[rec.id] = e
  byKey[e.key] = byKey[e.key] or {}
  byKey[e.key][rec.id] = true
  local c = counts[e.key] or { lines = 0, hits = 0 }
  counts[e.key] = c
  c.lines = c.lines + 1
  if e.hit then
    c.hits = c.hits + 1
  end
  if e.inbox then
    inboxN = inboxN + 1
  end
  for name in pairs(hits or {}) do
    byRule[name] = byRule[name] or {}
    byRule[name][rec.id] = true
    ruleCounts[name] = (ruleCounts[name] or 0) + 1
  end
end

-- The first unread line of a set and how many (a view's "N new").
local function firstOf(set)
  local first, n = nil, 0
  for id in pairs(set or {}) do
    n = n + 1
    if not first or id < first then
      first = id
    end
  end
  return first, n
end

-- A place opened (or a person: "w:<key>"): its lines are read, in the Inbox and the rules too.
function Board.MarkRead(key)
  local ids = {}
  for id in pairs(byKey[key] or {}) do
    ids[#ids + 1] = id
  end
  for _, id in ipairs(ids) do
    forget(id)
  end
  byKey[key] = nil
end

-- A rule's view opened: its hits are read, in their places too.
function Board.MarkRule(rule)
  local ids = {}
  for id in pairs(byRule[rule] or {}) do
    ids[#ids + 1] = id
  end
  for _, id in ipairs(ids) do
    forget(id)
  end
  byRule[rule], ruleCounts[rule] = nil, nil
end

-- "Mark all read": every place, every rule, every conversation.
function Board.MarkAllRead()
  unread, byKey, byRule, counts, ruleCounts, inboxN = {}, {}, {}, {}, {}, 0
  mark = nil
  ns.Alarm.GotAll()
  P().MarkAllRead()
  Board.Rebuild()
end

-- Lines the store let go (its rings keep a few hundred a stream) are not counted any more.
local function prune()
  local gone = {}
  for id in pairs(unread) do
    if not store():Get(id) then
      gone[#gone + 1] = id
    end
  end
  for _, id in ipairs(gone) do
    forget(id)
  end
end

-- The unread counts of a place: { lines, hits }.
function Board.Unread(key)
  local c = counts[key]
  return { lines = c and c.lines or 0, hits = c and c.hits or 0 }
end

function Board.InboxUnread()
  return inboxN
end

function Board.IsUnread(id)
  return unread[id] ~= nil
end

-- A tile's badge (Levels.Badge): { count } or { dot } or nil. A person's lines are their
-- conversation's unread count (kept across a reload), their hits this session's.
function Board.BadgeOf(id)
  local s = Board.LevelSettings()
  if id == "inbox" then
    return Levels.Badge({ key = "inbox" }, { lines = inboxN }, s)
  elseif id == "all" or id == "plus" or id == "more" then
    return nil
  elseif id == "people" then
    local n = Board.Overflow()
    return n > 0 and { count = n } or nil
  elseif isPerson(id) then
    local c = P().Convo(id:sub(3))
    local lines = c and c.unread or 0
    local place = { key = id, kind = (c and c.gm) and "gm" or "whisper" }
    quiet(place)
    return Levels.Badge(place, { lines = lines, hits = math.min(lines, Board.Unread(id).hits) }, s)
  elseif isRule(id) then
    return Levels.Badge({ key = id, rule = true }, { hits = ruleCounts[ruleOf(id)] or 0 }, s)
  elseif isMix(id) then
    -- a kept mix: what its tiles count, as one
    local mix = Mixes.Find(Board.Settings().mixes, mixOf(id))
    local badges = {}
    for _, key in ipairs(mix and mix.places or {}) do
      if not isMix(key) then
        badges[#badges + 1] = Board.BadgeOf(key) or false
      end
    end
    return Levels.Merge(badges)
  elseif Board.Muted(id) then
    return nil -- a muted place shows nothing (chat.md "Badges")
  end
  local badges = {}
  for _, key in ipairs(Board.PlacesOf(id)) do
    local place = Board.PlaceOfTile(key)
    badges[#badges + 1] = place and Levels.Badge(place, Board.Unread(key), s) or false
  end
  return Levels.Merge(badges)
end

-- ---------------------------------------------------------------------------------------------
-- The tiles (chat.md "The board"): three sections; a tile never moves while it is shown
-- ---------------------------------------------------------------------------------------------

-- Is a person active: unread lines, or spoken with in the last half hour?
local function active(c, now)
  return c ~= nil and ((c.unread or 0) > 0 or (now - (c.last or 0)) < Board.ACTIVE_SECS)
end

-- The people's slots: who became active is added at the end, who is not any more leaves; the
-- order is never sorted again while they stay (plan-chat-reboot.md CR1 step 3).
function Board.Arrive(now)
  now = now or time()
  local all = P().All()
  local keep, seen = {}, {}
  for _, key in ipairs(arrivals) do
    if active(all[key], now) and not seen[key] then
      keep[#keep + 1] = key
      seen[key] = true
    end
  end
  local new = {}
  for key, c in pairs(all) do
    if not seen[key] and active(c, now) then
      new[#new + 1] = key
    end
  end
  table.sort(new, function(a, b) -- who came first, first (by their last line, then by name)
    local la, lb = all[a].last or 0, all[b].last or 0
    if la ~= lb then
      return la < lb
    end
    return a < b
  end)
  for _, key in ipairs(new) do
    keep[#keep + 1] = key
  end
  arrivals = keep
  return arrivals
end

-- The people on the board: the favourites in the player's order (those with a conversation),
-- then the active ones in the order they came; at most the slots of two rows beside the People
-- tile. Returns the keys and the ones that did not fit.
function Board.PeopleSlots(now)
  local favs = Board.Settings().favs
  local out, seen, over = {}, {}, {}
  local room = Board.PEOPLE_ROWS * Board.COLS - 1
  for _, key in ipairs(favs) do
    if not seen[key] and P().Convo(key) then
      seen[key] = true
      if #out < room then
        out[#out + 1] = key
      else
        over[#over + 1] = key
      end
    end
  end
  for _, key in ipairs(Board.Arrive(now)) do
    if not seen[key] then
      if #out < room then
        out[#out + 1] = key
      else
        over[#over + 1] = key
      end
      seen[key] = true
    end
  end
  return out, over
end

-- How many who wait did not fit on the board (counted on People).
function Board.Overflow()
  local _, over = Board.PeopleSlots()
  local n = 0
  for _, key in ipairs(over) do
    local c = P().Convo(key)
    if c and (c.unread or 0) > 0 then
      n = n + 1
    end
  end
  return n
end

-- The joined public channels, kept in the order they came (board.order): a zone's General keeps
-- one tile in every zone (by its base name). Never an addon channel, a custom one once a line came
-- through it; Trade and LFG stand at all times, joined or not: they take every channel (ADR 0095).
function Board.Channels()
  local order = Board.Settings().order
  local have = {}
  for i = #order, 1, -1 do
    local id = order[i]
    if type(id) == "string" and id:sub(1, 3) == "ch:" and ns.Channels.IsAddon(id:sub(4)) then
      table.remove(order, i) -- an addon channel the board once took (ForeverDBRelay, 28.11.2026)
    else
      have[id] = true
    end
  end
  local always = {}
  for _, kind in ipairs(ns.Channels.ALWAYS) do
    always[kind] = true
  end
  local joined = {}
  local function join(name)
    if type(name) ~= "string" or name == "" or not ns.Channels.Shown(name) then
      return
    end
    local kind = ns.Channels.Kind(name)
    if ns.Channels.Left(name) and not always[kind or ""] then
      return -- a channel the player left gives its tile back, whatever came through it before
    end
    if kind == "trade" then
      name = ns.Channels.TileName("trade", order) -- one tile for every trade channel
    end
    joined["ch:" .. name] = true
    if not have["ch:" .. name] then
      order[#order + 1] = "ch:" .. name
      have["ch:" .. name] = true
    end
  end
  for _, ch in ipairs(Compat.Channels()) do
    join(ch.name)
  end
  for name in pairs(seenChannels) do
    join(name)
  end
  for _, kind in ipairs(ns.Channels.ALWAYS) do
    join(ns.Channels.TileName(kind, order))
  end
  -- a game channel the board once took keeps its tile (CR5): the client leaves a zone's General
  -- and LocalDefense before it joins the next zone's, and Services ends at a city's gate; the tile
  -- stands through both and goes only when the player leaves the channel
  for _, id in ipairs(order) do
    if type(id) == "string" and id:sub(1, 3) == "ch:" and ns.Channels.Kind(id:sub(4)) then
      join(id:sub(4))
    end
  end
  local out = {}
  for _, id in ipairs(order) do
    if joined[id] then
      out[#out + 1] = id
    end
  end
  return out
end

-- The three sections' tile ids (Views and groups; People; Channels and rules).
function Board.Sections(now)
  local people = {}
  for _, key in ipairs(Board.PeopleSlots(now)) do
    people[#people + 1] = "w:" .. key
  end
  people[#people + 1] = "people"
  local third = { "game", "nearby" }
  for _, id in ipairs(Board.Channels()) do
    third[#third + 1] = id
  end
  for _, rule in ipairs(Board.Rules()) do
    third[#third + 1] = "rule:" .. tostring(rule.id)
  end
  for _, mix in ipairs(Board.Settings().mixes) do -- the kept mixes (CR6)
    third[#third + 1] = "mix:" .. tostring(mix.id)
  end
  third[#third + 1] = "plus"
  return { { "inbox", "group", "guild", "all" }, people, third }
end

-- Where the tiles stand in a column `width` by `height` (pure): the tile's width and height and
-- per section its tiles' places. The tiles are 46 high while the rows fit (the approved board's
-- six); more rows shrink them to TILE_MIN_H (chat.md acceptance 1: every tile shows); past that
-- the last section is cut, its last shown place counting the rest. Returns { w, h, sections =
-- { { x, y } per tile }, rules = { y }, cut = n, bottom }.
function Board.Grid(counts_, width, height)
  local cols = Board.COLS
  local tileW = (width - 2 * Board.PAD_X - (cols - 1) * Board.GAP_X) / cols
  local rowsOf = {}
  local rows, gaps = 0, 0
  for i, n in ipairs(counts_) do
    rowsOf[i] = math.max(1, math.ceil(n / cols))
    rows = rows + rowsOf[i]
    gaps = gaps + (rowsOf[i] - 1) * Board.GAP_Y
  end
  local fixed = 2 * Board.PAD_Y + (#counts_ - 1) * Board.SEP + gaps
  local tileH = math.floor((height - fixed) / math.max(1, rows))
  tileH = math.max(Board.TILE_MIN_H, math.min(Board.TILE_H, tileH))
  local cut = 0
  local need = fixed + rows * tileH
  local last = #counts_
  while need > height and rowsOf[last] > 1 do
    rowsOf[last] = rowsOf[last] - 1
    need = need - tileH - Board.GAP_Y
  end
  local fits = rowsOf[last] * cols
  if counts_[last] > fits then
    cut = counts_[last] - fits + 1 -- the last place shows "+N"
  end
  local out = { w = tileW, h = tileH, sections = {}, rules = {}, cut = cut }
  local y = Board.PAD_Y
  for i, n in ipairs(counts_) do
    local pos = {}
    local shown = (i == last) and math.min(n, fits) or n
    for k = 1, shown do
      local col, row = (k - 1) % cols, math.floor((k - 1) / cols)
      pos[k] = { x = Board.PAD_X + col * (tileW + Board.GAP_X), y = y + row * (tileH + Board.GAP_Y) }
    end
    out.sections[i] = pos
    y = y + rowsOf[i] * tileH + (rowsOf[i] - 1) * Board.GAP_Y
    if i < #counts_ then
      out.rules[i] = y + (Board.SEP - 1) / 2
      y = y + Board.SEP
    end
  end
  out.bottom = y + Board.PAD_Y
  return out
end

-- A channel's kind in the client's language (trade, lfg, services, general, defense), or nil.
local function channelKind(name)
  local facts = ns.Chat.Facts and ns.Chat.Facts()
  return facts and facts.words and ns.Words.ChannelKind(facts.words, name) or nil
end

-- A channel's tile: its picture by kind, its name ("LookingForGroup" is LFG).
local function channelSpec(id)
  local name = id:sub(4)
  local kind = channelKind(name)
  return Board.CHANNEL_KINDS[kind or ""] or "chat_general", kind == "lfg" and L["LFG"] or name
end

-- A rule's words and places in one line: "deadmines, dm, vc · LFG, General, Group".
function Board.RuleLine(rule)
  local parts = { table.concat(rule.words or {}, ", ") }
  if type(rule.where) == "table" then
    local where = {}
    for _, key in ipairs(rule.where) do
      where[#where + 1] = Board.WhereWord(key)
    end
    parts[#parts + 1] = table.concat(where, ", ")
  end
  return table.concat(parts, " · ")
end

-- A place or a kind of a rule's "where" in words: "Whispers", "Public channels", a channel's name.
local WHERE_WORDS = {
  whisper = "Whispers",
  group = "Group",
  guild = "Guild",
  officer = "Officer",
  nearby = "Nearby",
  public = "Public channels",
  game = "Game",
}
function Board.WhereWord(key)
  if type(key) ~= "string" then
    return ""
  end
  if key:sub(1, 3) == "ch:" then
    local name = key:sub(4)
    return channelKind(name) == "lfg" and L["LFG"] or name
  end
  return WHERE_WORDS[key] and L[WHERE_WORDS[key]] or key
end

-- What a tile shows: { kind (a Core tile) or person (a key), label, tip }.
function Board.Spec(id)
  if isPerson(id) then
    local key = id:sub(3)
    local c = P().Convo(key)
    return { person = key, label = short(c and c.name or key), tip = c and c.name or key }
  elseif id:sub(1, 3) == "ch:" then
    local kind, label = channelSpec(id)
    return { kind = kind, label = label, tip = id:sub(4) }
  elseif isRule(id) then
    local rule = ns.RuleBook.Get(ruleOf(id))
    local name = rule and (rule.builtin and L["Your name"] or rule.name) or id:sub(6)
    -- a rule without a colour: the eye on Core's own tile
    return { kind = (rule and rule.colour) and ("rule_" .. rule.colour) or "track", label = name, tip = name }
  elseif isMix(id) then
    local mix = Mixes.Find(Board.Settings().mixes, mixOf(id))
    local name = mix and mix.name or L["Mixed"]
    return { kind = "chat_mix", label = name, tip = name }
  elseif id == "more" then
    return { kind = "chat_plus", label = "", tip = L["More places"] }
  end
  return { kind = Board.KINDS[id], label = L[Board.LABELS[id] or id], tip = L[Board.LABELS[id] or id] }
end

-- A count on the seal's red, with the band's ring of `rim` around it (none in a chip).
local function newSeal(parent, rim, level)
  local b = CreateFrame("Frame", nil, parent)
  b:SetFrameLevel((parent:GetFrameLevel() or 1) + (level or 4))
  b.rimW = rim
  if rim > 0 then
    b.rim = S.roundFill(b, S.C.panel, "pill")
  end
  b.fill = CreateFrame("Frame", nil, b)
  b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", rim, -rim)
  b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -rim, rim)
  b.fill.ground = S.roundFill(b.fill, S.C.folioSeal, "pill")
  b.text = S.SetRole(S.text(b.fill, 10, S.C.folioSealText), "bookSans")
  b.text:SetPoint("CENTER", b.fill, "CENTER", 0, 0)
  b:Hide()
  return b
end

-- The seal's count and its size: the seal 14 high, at least as wide, the ring outside it.
local function fillSeal(b, n)
  b.text:SetText(n > 99 and "99+" or tostring(n))
  local w = math.max(Board.SEAL, (b.text:GetStringWidth() or 6) + 6)
  b:SetSize(w + 2 * b.rimW, Board.SEAL + 2 * b.rimW)
  b.fill:SetSize(w, Board.SEAL)
  b:Show()
end

-- A dot of `size` with the band's ring of 1.5 around it (a grey dot, the group's live dot).
local function newDot(parent, size, token)
  local p = CreateFrame("Frame", nil, parent)
  p:SetFrameLevel((parent:GetFrameLevel() or 1) + 4)
  p:SetSize(size + 3, size + 3)
  p.rim = disc(p, size + 3, "BACKGROUND", 0)
  S.tint(p.rim, S.C.panel)
  p.dot = disc(p, size, "ARTWORK", 0)
  S.tint(p.dot, S.C[token])
  p:Hide()
  return p
end

-- A small pictogram on a disc of the band (the star, the pen).
local function newPip(parent, size, glyph, iconSize, token)
  local p = CreateFrame("Frame", nil, parent)
  p:SetFrameLevel((parent:GetFrameLevel() or 1) + 4)
  p:SetSize(size, size)
  p.disc = disc(p, size, "BACKGROUND", 0)
  S.tint(p.disc, S.C.panel)
  p.icon = p:CreateTexture(nil, "ARTWORK")
  p.icon:SetPoint("CENTER", p, "CENTER", 0, 0)
  p.icon:SetTexture(B.UI.GLYPH_PATHS[glyph])
  p.icon:SetSize(iconSize, iconSize)
  S.tint(p.icon, S.C[token])
  p:Hide()
  return p
end

local function makeTile(id)
  local t = CreateFrame("Button", nil, aside)
  t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  t.on = CreateFrame("Frame", nil, t)
  t.on:SetAllPoints(t)
  t.on.fill = S.roundFill(t.on, S.C.accent, 5)
  t.on.edges = S.roundEdges(t.on, S.C.accent, 5)
  t.on:Hide()
  t.hover = CreateFrame("Frame", nil, t)
  t.hover:SetAllPoints(t)
  t.hover.fill = S.roundFill(t.hover, S.C.text, 5)
  t.hover:Hide()
  t.glow = ns.Alarm.NewGlow(t) -- an open Alarm or Notice (chat.md "The board")
  t.pic = CreateFrame("Frame", nil, t)
  t.pic:SetSize(Board.PIC, Board.PIC)
  t.icon = t.pic:CreateTexture(nil, "ARTWORK")
  t.icon:SetAllPoints(t.pic)
  t.face = Board.NewFace(t.pic, Board.PIC, "tile")
  t.face:SetPoint("CENTER", t.pic, "CENTER", 0, 0)
  t.face:Hide()
  t.label = S.SetRole(S.text(t, 11, S.C.muted), "bookSans")
  t.label:SetWordWrap(false)
  t.label:SetJustifyH("CENTER")
  t.badge = newSeal(t, Board.SEAL_RIM)
  t.dot = newDot(t, 7, "muted")
  t.live = newDot(t, 8, "accent")
  t.fav = newPip(t, 12, "star", 10, "accent")
  t.pen = newPip(t, 12, "rename", 8, "text")
  t.out = newPip(t, 13, "undock", 9, "text") -- the place is out in a window of its own (CR6)
  t.mute = newPip(t, 13, "quiet", 9, "muted") -- muted for a while (CR6)
  t.gm = CreateFrame("Frame", nil, t)
  t.gm:SetFrameLevel((t:GetFrameLevel() or 1) + 5)
  t.gm:SetSize(16, 11)
  t.gm.ground = S.roundFill(t.gm, S.C.chanGm, 2)
  t.gm.text = S.SetRole(S.text(t.gm, 8, S.C.bg), "bookSans")
  t.gm.text:SetPoint("CENTER", t.gm, "CENTER", 0, 0)
  t.gm.text:SetText(L["GM"])
  t.gm:Hide()
  t.id = id
  t:SetScript("OnClick", function(self, button)
    Board.Click(self.id, button, self)
  end)
  t:SetScript("OnEnter", function(self)
    self.hover:Show()
    S.TipEnter(self)
  end)
  t:SetScript("OnLeave", function(self)
    self.hover:Hide()
    S.TipLeave(self)
  end)
  t.tip = function(self)
    return Board.Tip(self.id)
  end
  t.tipNow = true -- at once
  -- dragged out of the window, the tile's place stands in a window of its own (V32; chat.md "The
  -- board")
  ns.Places.Draggable(t, function(self)
    return (not self.more) and Board.OutId(self.id) or nil
  end)
  return t
end

local function tileFor(id)
  local t = tiles[id]
  if not t then
    t = S.WithPalette(S.PaletteOf(aside), makeTile, id)
    tiles[id] = t
  end
  return t
end

-- Is the tile part of the view shown (its gold frame)?
function Board.IsOn(id)
  if view.kind == "inbox" or view.kind == "all" or view.kind == "people" then
    return id == view.kind
  elseif view.kind == "person" then
    return id == "w:" .. tostring(view.key)
  elseif view.kind == "rule" then
    return id == "rule:" .. tostring(view.key)
  elseif view.kind == "mix" then
    if view.saved and id == "mix:" .. tostring(view.saved) then
      return true
    end
    for _, key in ipairs(view.keys) do
      if key == id then
        return true
      end
    end
    return false
  end
  return id == view.key
end

-- Is the tile's place out in a window of its own (dimmed, with the window's mark)?
function Board.IsOut(id)
  local out = Board.OutId(id)
  return out ~= nil and ns.Places.IsOut(out)
end

local function drafted(key)
  local drafts = ns.mod.db.char.drafts
  return type(drafts) == "table" and type(drafts[key]) == "string" and drafts[key] ~= ""
end

-- Is it a person's turn: their line is the last one?
function Board.Turn(key)
  local c = P().Convo(key)
  local last = c and c.lines and c.lines[#c.lines]
  return last ~= nil and not last.out
end

local function isFav(key)
  for _, k in ipairs(Board.Settings().favs) do
    if k == key then
      return true
    end
  end
  return false
end

-- Draws one tile: picture, name, the seal or a dot, star, pen, the gold frame, dimmed.
local function paintTile(t, id, w, h, more)
  local spec = Board.Spec(id)
  t.id = id
  t:SetSize(w, h)
  local top = math.max(2, math.min(Board.TILE_TOP, h - Board.PIC - 5 - 11))
  t.pic:ClearAllPoints()
  t.pic:SetPoint("TOP", t, "TOP", 0, -top)
  t.label:ClearAllPoints()
  t.label:SetPoint("TOP", t.pic, "BOTTOM", 0, -math.max(2, math.min(5, h - Board.PIC - 11 - top)))
  t.label:SetWidth(w - 4)
  local on = Board.IsOn(id)
  t.on:SetShown(on)
  S.tint(t.on.fill, S.Tok(t, "accent"), 0.14)
  S.tint(t.on.edges, S.Tok(t, "accent"), 1)
  S.tint(t.hover.fill, S.Tok(t, "text"), 0.06)
  S.ink(t.label, S.Tok(t, on and "text" or "muted"))
  t.fav:Hide()
  t.pen:Hide()
  t.gm:Hide()
  t.live:Hide()
  t.out:Hide()
  t.mute:Hide()
  if spec.person then
    t.icon:Hide()
    t.face:Show()
    local look = Board.LookOf(spec.person) or {}
    Board.PaintFace(t.face, spec.person, Board.Turn(spec.person))
    t.fav:SetShown(isFav(spec.person))
    t.pen:SetShown(drafted(spec.person))
    t.gm:SetShown(look.gm == true)
  else
    t.face:Hide()
    t.icon:Show()
    t.icon:SetTexture(B.UI.IconTexture(spec.kind))
  end
  t.label:SetText(more and ("+" .. more) or spec.label or "")
  local badge = (not more) and Board.BadgeOf(id) or nil
  t.badge:Hide()
  t.dot:Hide()
  if badge and badge.count then
    fillSeal(t.badge, badge.count)
    t.badge:ClearAllPoints()
    t.badge:SetPoint("TOPRIGHT", t.pic, "TOPRIGHT", 9 + Board.SEAL_RIM, 5 + Board.SEAL_RIM)
  elseif badge and badge.dot then
    t.dot:ClearAllPoints()
    t.dot:SetPoint("TOPRIGHT", t.pic, "TOPRIGHT", 4.5, 3.5)
    t.dot:Show()
  end
  t.fav:ClearAllPoints()
  t.fav:SetPoint("TOPLEFT", t.pic, "TOPLEFT", -7, 5)
  t.pen:ClearAllPoints()
  t.pen:SetPoint("BOTTOMRIGHT", t.pic, "BOTTOMRIGHT", 7, -4)
  t.gm:ClearAllPoints()
  t.gm:SetPoint("BOTTOMLEFT", t.pic, "BOTTOMLEFT", -6, -4)
  -- the group: dimmed without one, a live dot in one (chat.md "The board")
  local dim = false
  if id == "group" then
    local size = Compat.GroupSize()
    dim = not size
    if size then
      t.live:ClearAllPoints()
      t.live:SetPoint("BOTTOMRIGHT", t.pic, "BOTTOMRIGHT", 4.5, -4.5)
      t.live:Show()
    end
  end
  -- out in a window of its own: dimmed, with the window's mark (a click brings the window forward)
  local out = (not more) and Board.IsOut(id)
  if out then
    dim = true
    t.pen:Hide()
    t.out:ClearAllPoints()
    t.out:SetPoint("BOTTOMRIGHT", t.pic, "BOTTOMRIGHT", 7, -4)
    t.out:Show()
  end
  -- muted: no badge (Board.BadgeOf), the struck bell where it would stand
  if (not more) and not badge and Board.PlaceOfTile(id) and Board.Muted(id) then
    t.mute:ClearAllPoints()
    t.mute:SetPoint("TOPRIGHT", t.pic, "TOPRIGHT", 7, 5)
    t.mute:Show()
  end
  for _, part in ipairs({ t.pic, t.label, t.badge, t.dot }) do
    part:SetAlpha(dim and 0.4 or 1)
  end
  ns.Alarm.PaintGlow(t.glow, (not more) and ns.Alarm.TileLevel(id) or nil, w, h)
  if t.glow:IsShown() then
    t.on:Hide() -- the glow stands for the gold frame while it shows (the board's screen "Alarm")
  end
  t.more = more
  t:Show()
end

-- The column's size: the window's height under the title strip (the mock lays nothing out).
local function columnSize()
  local frame = win.win.frame
  local fh = frame:GetHeight() or 0
  local top, _, bottom = win.win:Insets()
  return Board.BOARD_W, fh - (top - (win.win.headH or 0)) - bottom
end

-- The board drawn: the tiles where the grid puts them, the rules between the sections.
function Board.DrawTiles()
  pending = false
  if not aside or narrow or not win or not boardShown() then
    return
  end
  local sections = Board.Sections(time())
  local n = {}
  for i, ids in ipairs(sections) do
    n[i] = #ids
  end
  local width, height = columnSize()
  local g = Board.Grid(n, width, height)
  local used = {}
  for i, ids in ipairs(sections) do
    local pos = g.sections[i]
    for k, xy in ipairs(pos) do
      local id = ids[k]
      local more
      if i == #sections and g.cut > 0 and k == #pos then
        id, more = "more", g.cut
      end
      local t = tileFor(id)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", aside, "TOPLEFT", xy.x, -xy.y)
      paintTile(t, id, g.w, g.h, more)
      used[id] = true
    end
  end
  for id, t in pairs(tiles) do
    if not used[id] then
      t:Hide()
    end
  end
  -- an alarm of someone who has no tile glows on People (who does not fit is counted there)
  if used.people then
    local level = ns.Alarm.LevelWhere(function(a)
      return a.person ~= nil and not used["w:" .. a.person]
    end)
    if level then
      ns.Alarm.PaintGlow(tiles.people.glow, level, g.w, g.h)
    end
  end
  for i, y in ipairs(g.rules) do
    local r = rules[i]
    if not r then
      r = S.fill(aside, S.C.line, "BORDER")
      rules[i] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", aside, "TOPLEFT", Board.PAD_X + 3, -y)
    r:SetPoint("TOPRIGHT", aside, "TOPRIGHT", -(Board.PAD_X + 3), -y)
    r:SetHeight(1)
    r:Show()
  end
  Board.grid = g
end

-- A redraw of the tiles and the head soon (many lines in a moment draw them once).
function Board.Schedule()
  if pending then
    return
  end
  pending = true
  C_Timer.After(0.1, function()
    if pending then
      Board.DrawTiles()
      Board.DrawHead()
    end
  end)
end

-- What a tile's tooltip says: its whole name, and where its lines go.
function Board.Tip(id)
  local spec = Board.Spec(id)
  local title = spec.tip or spec.label or ""
  local own = Board.IsOut(id) and L["In a window of its own: a click brings it forward"] or nil
  if isRule(id) then
    local rule = ns.RuleBook.Get(ruleOf(id))
    local line = rule and Board.RuleLine(rule) or nil
    return title, (line and own) and (line .. "\n" .. own) or line or own
  elseif isMix(id) then
    local mix = Mixes.Find(Board.Settings().mixes, mixOf(id))
    local names = {}
    for _, key in ipairs(mix and mix.places or {}) do
      names[#names + 1] = Board.Spec(key).label or key
    end
    local line = table.concat(names, " · ")
    return title, own and (line .. "\n" .. own) or line
  end
  local place = Board.PlaceOfTile(id)
  if place then
    local level = Levels.Level(place, Board.LevelSettings())
    local line = L["Goes to the Inbox: %s"]:format(L[LEVEL_WORDS[level]])
    local alarm = ns.Alarm.Level(place, ns.Alarm.Config())
    if alarm ~= "off" then
      line = line .. "\n" .. L["Alarm: %s"]:format(L[ALARM_WORDS[alarm]])
    end
    local till = place.kind ~= "gm" and Board.Muted(id)
    if till then
      line = line .. "\n" .. L["Muted until %s"]:format(date("%H:%M", till))
    end
    if own then
      line = line .. "\n" .. own
    end
    return title, line
  end
  return title, own
end

-- The place of a tile (or of a place's key) for its level, nil for one without.
function Board.PlaceOfTile(id)
  if isPerson(id) then
    local c = P().Convo(id:sub(3))
    return { key = id, kind = (c and c.gm) and "gm" or "whisper" }
  elseif id == "group" then
    return { key = "group", kind = "group" }
  elseif id == "guild" or id == "officer" then
    return { key = id, kind = "guild" }
  elseif id == "nearby" or id == "game" then
    return { key = id, kind = id }
  elseif type(id) == "string" and id:sub(1, 3) == "ch:" then
    return { key = id, kind = "public" }
  end
  return nil
end

-- ---------------------------------------------------------------------------------------------
-- Views and their lines (chat.md "Views and lines")
-- ---------------------------------------------------------------------------------------------

-- The kind of a channel's view (trade, lfg, ...), kept with the view; false for any other view.
function Board.ViewKind(v)
  if type(v) ~= "table" then
    return false
  end
  if v.chanKind == nil then
    local key = v.kind == "place" and type(v.key) == "string" and v.key or ""
    v.chanKind = key:sub(1, 3) == "ch:" and channelKind(key:sub(4)) or false
  end
  return v.chanKind
end

-- An LFG post older than Board.LFG_SECS is gone from LFG ("everything more than
-- 15 min is void").
local function stale(rec, now)
  return type(rec.t) == "number" and (now or time()) - rec.t > Board.LFG_SECS
end

-- Does one tile of a mixed view take a record: a person's whispers, a rule's hits, a place's
-- lines (Trade and LFG as their own views take them)? `kinds`: the view's channel kinds, kept.
local function tileTakes(id, rec, place, kinds)
  if isPerson(id) then
    return place.key == id
  elseif isRule(id) then
    local hits = ns.RuleBook.Apply(rec)
    return hits ~= nil and hits[ruleOf(id)] == true
  end
  local kind = kinds[id]
  if kind == nil then
    kind = id:sub(1, 3) == "ch:" and channelKind(id:sub(4)) or false
    kinds[id] = kind
  end
  if kind == "lfg" and stale(rec) then
    return false
  end
  if Board.TileOf(place.key) == id then
    return true
  end
  if kind == "trade" then
    return rec.stream == "market"
  elseif kind == "lfg" then
    return rec.stream == "lfg"
  end
  return false
end

-- Does a view take a record? Trade takes every offer and service, LFG every group post, from any
-- channel, say, yell and the shared feed (ADR 0095 decision 4). A mixed view takes what any of its
-- tiles takes (CR6). `v.own`: a window of its own (the Game view's chip is the main window's).
function Board.Matches(rec, v, place, s)
  if rec.junk then
    return false
  end
  if v.kind == "inbox" then
    ns.RuleBook.Apply(rec)
    return inInbox(rec, place, s)
  elseif v.kind == "all" then
    return true
  elseif v.kind == "place" then
    local kind = Board.ViewKind(v)
    if kind == "lfg" and stale(rec) then
      return false
    end
    if Board.TileOf(place.key) == v.key then
      -- the head's chip (CR5)
      return v.key ~= "game" or v.own == true or ns.Game.Takes(rec, ns.Game.Chip())
    end
    if kind == "trade" then
      return rec.stream == "market"
    elseif kind == "lfg" then
      return rec.stream == "lfg"
    end
    return false
  elseif v.kind == "rule" then
    local hits = ns.RuleBook.Apply(rec)
    return hits ~= nil and hits[v.key] == true
  elseif v.kind == "mix" then
    v.kinds = v.kinds or {}
    for _, id in ipairs(v.keys) do
      if tileTakes(id, rec, place, v.kinds) then
        return true
      end
    end
  end
  return false
end

-- The tag of a line where places mix: its place's word (a channel: its name, LFG by its kind),
-- " · mentions you" where the player's name brought it; its colour.
function Board.Tag(rec, place, why)
  local t = TAGS[rec.chatType]
  local word, token
  if place.kind == "public" then
    word, token = place.channel or "", "chanChannel"
    if channelKind(word) == "lfg" then
      word = L["LFG"]
    end
    if rec.shared and rec.shared.zone then
      word = word .. " · " .. rec.shared.zone -- where a player of the suite heard it (ADR 0095)
    end
  elseif place.kind == "gm" then
    word, token = L["Game Master"], "chanGm"
  elseif place.kind == "game" then
    local w, tok = ns.Game.TagOf(rec) -- fight, loot, money, quest, xp, rep, system, npc, addon
    word, token = L[w], tok
  elseif t then
    word, token = L[t[1]], t[2]
  else
    word, token = L["Game"], "chanSystem"
  end
  if why == "names" then
    word = word .. " · " .. (narrow and L["you"] or L["mentions you"])
  end
  return word, token
end

-- Does a line need the player (its faint gold wash): a whisper to them, their name, a GM?
function Board.Needs(rec, place)
  if rec.own then
    return false
  end
  return place.kind == "gm" or place.kind == "whisper" or Levels.Names(rec)
end

-- One line of the view `v` (the main window's, or a window's of its own).
local function lineItem(v, rec, place, tags, s)
  local item = { kind = "bline", rec = rec, need = Board.Needs(rec, place) }
  local kind = v.kind == "place" and Board.ViewKind(v)
  if kind == "trade" or kind == "lfg" then
    -- every channel in one view: each line's age, its place's word where it came from elsewhere
    item.age = true
    tags = rec.shared ~= nil or Board.TileOf(place.key) ~= v.key
  elseif v.kind == "place" and v.key == "game" then
    tags = true -- the Game view names each line's kind (the approved board's screen "Game")
  end
  if tags then
    local level = Levels.Level(place, s)
    local names = Levels.Names(rec)
    local why = names and level ~= "all" and "names" or nil
    item.tag, item.tagToken = Board.Tag(rec, place, why)
    -- "via Rule" closes a line the Inbox shows because of a rule (chat.md "Views and lines")
    if v.kind == "inbox" and level == "mentions" and not names and place.kind ~= "gm" then
      item.via = ns.RuleBook.Via(rec)
    end
  end
  if rec.own and place.person then
    local c = P().Convo(place.person)
    item.toName = short(c and c.name or place.person)
  end
  return item
end

-- The items of a person's conversation: days, "N new", runs with their portrait.
local function personItems(key)
  local c = P().Convo(key)
  local q = find.words and ns.Find.Query(find.words)
  local match = q and function(l)
    return q:Match(ns.Find.LineRec(c, l)) == true
  end or nil
  local items = {}
  for _, it in ipairs(P().Items(c, mark, time(), match)) do
    if it.kind == "run" then
      it.kind, it.key = "brun", key
    elseif it.kind == "day" then
      it.kind = "bday"
    elseif it.kind == "newdiv" then
      it.kind = "bnew"
    end
    items[#items + 1] = it
  end
  return items
end

-- A kept line of the history as a record the rows draw (id -1: older than every live one, never
-- unread); made once per line.
local histRecs = setmetatable({}, { __mode = "k" })
function Board.HistoryRec(l)
  local rec = histRecs[l]
  if rec then
    return rec
  end
  local channel = type(l.place) == "string" and l.place:sub(1, 3) == "ch:" and l.place:sub(4) or nil
  rec = {
    id = -1,
    t = l.at,
    chatType = l.ct,
    channel = channel,
    body = l.text,
    text = l.text,
    plain = Model.Strip(l.text or ""):lower(),
    who = l.who and { name = l.who } or nil,
    stream = l.k == "m" and "market" or l.k == "l" and "lfg" or nil,
    own = l.who ~= nil and l.who == Compat.PlayerName(),
    kept = true,
  }
  histRecs[l] = rec
  return rec
end

-- The history's lines a place's view or All takes, older than the store's oldest it shows, newest
-- first ("search should search current and old messages in trade - but show
-- their age"); none for the Inbox and the people.
local KEPT_VIEWS = { place = true, all = true, rule = true, mix = true }
local function keptLines(v, live, room, q, s)
  local db = ns.Chat.History and ns.Chat.History()
  if not db or room <= 0 or not KEPT_VIEWS[v.kind] then
    return {}
  end
  local before = live[1] and live[1].t or nil
  local kind = v.kind == "place" and Board.ViewKind(v)
  local now = time()
  -- an offer or a group post posted again shows once, the newest (as the store's reposts)
  local posted = {}
  for _, rec in ipairs(live) do
    if rec.who and rec.who.name and rec.body and (rec.stream == "market" or rec.stream == "lfg") then
      posted[rec.who.name .. "\n" .. rec.body] = true
    end
  end
  -- a rule's view: its hits of 21 days too (a public line that left the newest 10,000)
  local lists = { "public", "guild", "raid", "party" }
  local once
  local ruled = v.kind == "rule"
  for _, id in ipairs(v.kind == "mix" and v.keys or {}) do
    ruled = ruled or isRule(id)
  end
  if ruled then
    lists[#lists + 1] = "hits"
    once = {}
  end
  local lines = ns.History.Lines(db, lists, function(l)
    if once then
      local key = tostring(l.at) .. "\n" .. (l.who or "") .. "\n" .. (l.text or "")
      if once[key] then
        return false
      end
      once[key] = true
    end
    if l.k then
      local key = (l.who or "") .. "\n" .. (l.text or "")
      if posted[key] then
        return false
      end
      posted[key] = true
    end
    if v.kind == "place" then
      local here = Board.TileOf(l.place) == v.key
        or (kind == "trade" and l.k == "m")
        or (kind == "lfg" and l.k == "l")
      if not here or (kind == "lfg" and now - l.at > Board.LFG_SECS) then
        return false
      end
    end
    local rec = Board.HistoryRec(l)
    return Board.Matches(rec, v, Levels.Place(rec), s) and (not q or q:Match(rec) == true)
  end, before, room)
  local out = {}
  for i = #lines, 1, -1 do
    out[#out + 1] = Board.HistoryRec(lines[i])
  end
  return out
end

-- Does Trade's or LFG's view show its posts as cards (the head's switch, kept per kind)? -> the
-- kind, or nil.
function Board.CardsOf(v)
  local kind = type(v) == "table" and v.kind == "place" and Board.ViewKind(v)
  if (kind == "trade" or kind == "lfg") and Board.Settings().cards[kind] then
    return kind
  end
  return nil
end

-- Trade's or LFG's posts as cards (V14, V18, V45; chat.md "Game, Nearby, the public channels"): an
-- offer with its price against the market, a dungeon with its posts, each with a button that
-- whispers; a post posted again stands once with its count; a line that is neither (a service, a
-- word in Trade) stays a line with its age. The session's posts (the history's lines carry no
-- offer to read): Trade's all of them, LFG's the last 15 minutes.
local function cardItems(p, kind, s, q)
  local places = {}
  local v = p.view
  p.feed = ns.Rows.NewFeed({
    board = true,
    byDungeon = kind == "lfg",
    line = function(rec)
      return lineItem(v, rec, places[rec] or Levels.Place(rec), false, s)
    end,
  })
  local recs = store():Query({
    match = function(rec)
      local place = Levels.Place(rec)
      places[rec] = place
      return Board.Matches(rec, v, place, s) and not (q and not q:Match(rec))
    end,
  })
  for _, rec in ipairs(recs) do
    p.feed:Add(rec)
  end
  if kind == "lfg" then
    ns.Rows.OrderBoard(p.feed.items, Compat.PlayerLevel())
  end
  return p.feed.items
end

local function dayOf(t)
  return date("%Y-%m-%d", t or 0)
end

-- The items of a pane's view (the main window's, or a window's of its own): the newest Board.MAX
-- lines it takes, a repost shown once (the newest); the Inbox's "N new" before its first unread
-- line, a place's before what was unread when it was opened. Older than the session's, the
-- history's lines (Chat.History); a day's word stands before the lines of another day (CR6: the
-- Group view holds the past groups' lines, the Guild's go back for ever). p = { view, mark, words }
-- in; `divider`, `shownKeys`, `feed` out.
local function itemsOf(p)
  p.divider, p.shownKeys, p.feed = nil, {}, nil
  local v = p.view
  local s = Board.LevelSettings()
  local tags = v.kind ~= "place"
  local q = p.words and ns.Find.Query(p.words)
  local cards = Board.CardsOf(v)
  if cards then
    return cardItems(p, cards, s, q)
  end
  local inbox = v.kind == "inbox"
  local unreadOnly = inbox and Board.Settings().inboxMode == "unread"
  local places = {}
  local recs = store():Query({
    latest = true,
    limit = Board.MAX,
    match = function(rec)
      local place = Levels.Place(rec)
      places[rec] = place
      if not Board.Matches(rec, v, place, s) or (q and not q:Match(rec)) then
        return false
      end
      return not unreadOnly or (unread[rec.id] ~= nil and unread[rec.id].inbox)
    end,
  })
  local kept = keptLines(v, recs, Board.MAX - #recs, q, s)
  if #kept > 0 then
    for _, rec in ipairs(kept) do
      places[rec] = Levels.Place(rec)
    end
    for _, rec in ipairs(recs) do
      kept[#kept + 1] = rec
    end
    recs = kept
  end
  local items = {}
  local from, n
  local pm = p.mark
  if inbox and not unreadOnly then
    for id, e in pairs(unread) do
      if e.inbox and (not from or id < from) then
        from = id
      end
    end
    n = inboxN
  elseif pm and pm.id and (pm.n or 0) > 0 then
    from, n = pm.id, pm.n
  end
  local chipped = v.kind == "place" and v.key == "game" and not v.own and ns.Game.Chip() ~= "all"
  if (q or chipped) and from then
    -- the find line's words, the Game view's chip: "N new" counts the unread lines they let through
    n = 0
    local were = (not inbox) and pm and pm.ids or nil -- a place: what was unread when it opened
    for _, rec in ipairs(recs) do
      local e = unread[rec.id]
      if rec.id >= from and ((e and (not inbox or e.inbox)) or (were and were[rec.id])) then
        n = n + 1
      end
    end
    if n == 0 then
      from = nil
    end
  end
  -- a day's word where the lines of two days meet, and before the first line of an earlier day
  -- (Trade and LFG show each line's age instead)
  local kind = v.kind == "place" and Board.ViewKind(v)
  local days = kind ~= "trade" and kind ~= "lfg"
  local now = time()
  local lastDay = dayOf(now)
  for _, rec in ipairs(recs) do
    if days and type(rec.t) == "number" then
      local day = dayOf(rec.t)
      if day ~= lastDay then
        lastDay = day
        items[#items + 1] = { kind = "bday", label = P().DayLabel(rec.t, now) }
      end
    end
    if from and not p.divider and rec.id >= from then
      p.divider = { kind = "bnew", n = n }
      items[#items + 1] = p.divider
    end
    local item = lineItem(v, rec, places[rec], tags, s)
    if rec.key then
      p.shownKeys[rec.key] = item
    end
    items[#items + 1] = item
  end
  p.lastDay = lastDay
  return items
end

-- The items of the view the main window shows.
function Board.Items()
  divider, shownKeys, feed = nil, {}, nil
  if view.kind == "person" then
    return personItems(view.key)
  elseif view.kind == "people" then
    return P().ListItems(P().Order(), P().Waits)
  end
  local p = { view = view, mark = mark, words = find.words }
  local items = itemsOf(p)
  divider, shownKeys, feed = p.divider, p.shownKeys, p.feed
  shownDay = p.lastDay
  return items
end

-- A line added at the end of a pane's list (p = { view, list, feed, divider, shownKeys, words,
-- empty }): a repost hides its older post; in the Inbox an unread line counts on "N new" (made
-- before it when there was none).
local function appendTo(p, rec, place, s)
  local l = p.list
  if p.feed then -- Trade's or LFG's cards: a new card, a dungeon's card grown, a repost's older card gone
    local added, changed = p.feed:Add(rec)
    if changed then
      l:Invalidate(changed)
    end
    if added then
      l:Append(added)
      if p.empty then
        p.empty:Hide()
      end
    end
    return
  end
  local v = p.view
  if v.kind == "inbox" and unread[rec.id] and unread[rec.id].inbox and not p.words then
    if p.divider then
      p.divider.n = p.divider.n + 1
      l:Refresh()
    elseif Board.Settings().inboxMode ~= "unread" then
      p.divider = { kind = "bnew", n = 1 }
      l:Append(p.divider)
    end
  end
  -- the first line after midnight: its day's word (where the view names days)
  local kind = v.kind == "place" and Board.ViewKind(v)
  if kind ~= "trade" and kind ~= "lfg" and type(rec.t) == "number" then
    local day = dayOf(rec.t)
    if p.lastDay and day ~= p.lastDay then
      l:Append({ kind = "bday", label = P().DayLabel(rec.t, time()) })
    end
    p.lastDay = day
  end
  local item = lineItem(v, rec, place, v.kind ~= "place", s)
  if rec.key then
    local older = p.shownKeys[rec.key]
    if older and not older.hidden then
      older.hidden = true
      l:Invalidate(older)
    end
    p.shownKeys[rec.key] = item
  end
  l:Append(item)
  if p.empty then
    p.empty:Hide()
  end
end

-- A line into the main window's list.
local function append(rec, place, s)
  local p = {
    view = view,
    list = list,
    feed = feed,
    divider = divider,
    shownKeys = shownKeys,
    words = find.words,
    empty = box.empty,
    lastDay = shownDay,
  }
  appendTo(p, rec, place, s)
  divider, shownDay = p.divider, p.lastDay
end

-- ---------------------------------------------------------------------------------------------
-- The head (chat.md "Views and lines": it starts with the board button, ends with find, the lock
-- and Rules; the small window carries who waits as chips)
-- ---------------------------------------------------------------------------------------------

local function newChip(parent)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(Board.CHIP_H)
  c.edges = S.roundEdges(c, S.C.line, "pill")
  c.face = Board.NewFace(c, 14, "chip")
  c.face:SetPoint("LEFT", c, "LEFT", 3, 0)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(15, 15)
  c.icon:SetPoint("LEFT", c, "LEFT", 3, 0)
  c.text = S.SetRole(S.text(c, 11, S.C.text), "bookSans")
  c.text:SetWordWrap(false)
  c.count = newSeal(c, 0, 2)
  c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  c:SetScript("OnClick", function(self, button)
    if self.id then
      Board.Click(self.id, button, self)
    elseif self.rest then
      Board.RestMenu(self)
    end
  end)
  c:SetScript("OnEnter", S.TipEnter)
  c:SetScript("OnLeave", S.TipLeave)
  return c
end

-- A chip of the small window: a person (portrait, name, count), the group, "+N".
local function fillChip(c, id, rest)
  c.id, c.rest = id, rest
  local x = 8
  c.face:Hide()
  c.icon:Hide()
  c.count:Hide()
  if rest then
    c.text:SetText("+" .. rest)
    S.ink(c.text, S.Tok(c, "text"))
  else
    local spec = Board.Spec(id)
    if spec.person then
      Board.PaintFace(c.face, spec.person, Board.Turn(spec.person))
      c.face:Show()
      x = 3 + 14 + 4
      S.ink(c.text, S.Tok(c, "text"))
    else
      c.icon:SetTexture(B.UI.IconTexture(spec.kind))
      c.icon:Show()
      x = 3 + 15 + 4
      S.ink(c.text, S.Tok(c, "chanParty"))
    end
    c.text:SetText(spec.label or "")
    local badge = Board.BadgeOf(id)
    if badge and badge.count then
      fillSeal(c.count, badge.count)
    end
  end
  c.text:ClearAllPoints()
  c.text:SetPoint("LEFT", c, "LEFT", x, 0)
  local w = x + (c.text:GetStringWidth() or 20) + 8
  if c.count:IsShown() then
    c.count:ClearAllPoints()
    c.count:SetPoint("LEFT", c.text, "RIGHT", 4, 0)
    w = w + 4 + c.count:GetWidth()
  end
  c:SetWidth(math.floor(w + 0.5))
  S.tint(c.edges, S.Tok(c, "line"))
  c.tip = id and Board.Spec(id).tip or L["More places"]
  c:Show()
  return c:GetWidth()
end

-- One of the head's own buttons: a pictogram alone, 20 high, its glyph 15 (the board's .qb).
local function headButton(h, spec)
  spec.only, spec.row = true, true
  spec.height, spec.glyph = Board.HEAD_BUTTON, Board.HEAD_GLYPH
  return S.action(h, spec)
end

local buildFind, findWide -- the find line in the head (below, with its own section)

local function buildHead()
  local h = win.win.head
  head.board = headButton(h, {
    icon = "sidebar",
    label = L["Hide the board"],
    toggle = true,
    on = true,
    onClick = function()
      Board.ToggleBoard()
    end,
  })
  head.pic = h:CreateTexture(nil, "ARTWORK")
  head.pic:SetSize(16, 16)
  head.face = Board.NewFace(h, 20, "head")
  head.face:Hide()
  head.name = S.SetRole(S.text(h, 13, S.C.accent), "bookCaps")
  head.name:SetWordWrap(false)
  head.sub = S.SetRole(S.text(h, 11, S.C.muted), "bookSans")
  head.sub:SetWordWrap(false)
  head.seg = S.segmented(h, {
    items = { { id = "timeline", label = L["Timeline"] }, { id = "unread", label = L["Unread only"] } },
    value = Board.Settings().inboxMode == "unread" and "unread" or "timeline",
    height = 20,
    pad = 8,
    radius = "pill",
    quiet = true,
    size = 11,
    role = "bookSans",
    onChange = function(_, id)
      Board.Settings().inboxMode = id
      Board.Rebuild()
    end,
  })
  -- Trade's and LFG's posts as lines or as cards (CR5; the choice is kept per kind)
  head.form = S.segmented(h, {
    items = {
      {
        id = "lines",
        label = L["Lines"],
        tip = L["Every post as a line with its age, the earlier sessions' too"],
      },
      {
        id = "cards",
        label = L["Cards"],
        tip = L["Offers with their price against the market, groups by dungeon"],
      },
    },
    value = "lines",
    height = 20,
    pad = 8,
    radius = "pill",
    quiet = true,
    size = 11,
    role = "bookSans",
    onChange = function(_, id)
      local kind = view.kind == "place" and Board.ViewKind(view)
      if kind == "trade" or kind == "lfg" then
        Board.Settings().cards[kind] = (id == "cards") or nil
        Board.Rebuild()
        Board.Ages()
      end
    end,
  })
  head.form:Hide()
  head.star = headButton(h, {
    icon = "star",
    label = L["Favourite: on the board for good"],
    toggle = true,
    onClick = function()
      if view.kind == "person" then
        Board.ToggleFav(view.key)
      end
    end,
  })
  head.invite = S.action(h, {
    icon = "invite",
    label = L["Invite"],
    boxed = true,
    height = 18,
    pad = 7,
    glyph = 12,
    size = 11,
    role = "bookSans",
    onClick = function()
      local c = view.kind == "person" and P().Convo(view.key)
      if c and not P().IsBNet(view.key) then
        Compat.Invite(c.name)
      end
    end,
  })
  head.more = headButton(h, {
    icon = "more",
    label = L["More"],
    onClick = function(self)
      if view.kind == "person" then
        Board.TileMenu("w:" .. view.key, self) -- the person's tile's menu: one place for all
      end
    end,
  })
  head.check = headButton(h, {
    icon = "done",
    label = L["Mark all read"],
    onClick = function()
      Board.MarkAllRead()
    end,
  })
  head.find = buildFind(h)
  -- every channel here and the player's own, Join and Leave ("the
  -- '/bchat channels' command should be a button on the chat window to make that easy with a nice
  -- symbol"): Core's mast with its waves, right of find
  head.channels = headButton(h, {
    icon = "channels",
    label = L["Channels"],
    onClick = function()
      ns.Channels.Toggle()
    end,
  })
  head.keep = headButton(h, {
    icon = "plus",
    label = L["Keep these words as a tile"],
    onClick = function()
      Board.KeepWords()
    end,
  })
  head.keep:Hide()
  head.chips = {}
  -- a mixed view (CR6): a chip per tile with a cross, a star that keeps the mix as a tile of its
  -- own, the line its name is typed in
  head.mix = {}
  head.mixStar = headButton(h, {
    icon = "star",
    label = L["Keep this mix as a tile"],
    toggle = true,
    onClick = function()
      Board.StarMix()
    end,
  })
  head.mixStar:Hide()
  head.mixName = S.search(h, L["Name this mix"], true)
  head.mixName:SetHeight(Board.HEAD_BUTTON)
  head.mixName:SetMaxLetters(Mixes.NAME_MAX)
  head.mixName.tip = L["Enter keeps the name, Escape leaves it"]
  head.mixName:SetScript("OnTextChanged", function(self)
    self.hint:SetShown((self:GetText() or "") == "")
  end)
  head.mixName:SetScript("OnEnterPressed", function(self)
    Board.NameDone(self:GetText())
  end)
  head.mixName:SetScript("OnEscapePressed", function()
    Board.NameDone(nil)
  end)
  head.mixName:Hide()
end

-- Where the window's own pictograms begin at the head's right (its lock, its options: Rules);
-- the small window hides the lock (chat.md "The small window": find and Rules).
local function headRight()
  local lock = win.win.lock
  if lock and lock:IsShown() then
    return lock
  end
  return win.win.options or win.win.close
end

-- Who waits, as chips (the small window, chat.md "The small window"): the people with unread
-- lines on the board and behind People, then the group with a count.
local function drawChips(x, right)
  local ids = {}
  local slots, over = Board.PeopleSlots(time())
  for _, list_ in ipairs({ slots, over }) do
    for _, key in ipairs(list_) do
      local c = P().Convo(key)
      if c and (c.unread or 0) > 0 then
        ids[#ids + 1] = "w:" .. key
      end
    end
  end
  local g = Board.BadgeOf("group")
  if g and g.count then
    ids[#ids + 1] = "group"
  end
  local h = win.win.head
  local shown, i = 0, 0
  for _, id in ipairs(ids) do
    i = i + 1
    local c = head.chips[i] or S.WithPalette(S.PaletteOf(h), newChip, h)
    head.chips[i] = c
    local w = fillChip(c, id)
    if x + w + ((#ids - i) > 0 and 40 or 0) > right then
      c:Hide()
      i = i - 1
      break
    end
    c:ClearAllPoints()
    c:SetPoint("LEFT", h, "LEFT", x, 0)
    x = x + w + 4
    shown = shown + 1
  end
  head.restIds = {}
  for k = shown + 1, #ids do
    head.restIds[#head.restIds + 1] = ids[k]
  end
  if #head.restIds > 0 then
    i = i + 1
    local c = head.chips[i] or S.WithPalette(S.PaletteOf(h), newChip, h)
    head.chips[i] = c
    local w = fillChip(c, nil, #head.restIds)
    c:ClearAllPoints()
    c:SetPoint("LEFT", h, "LEFT", x, 0)
    x = x + w + 4
  end
  for k = i + 1, #head.chips do
    head.chips[k]:Hide()
  end
  return x
end

-- A chip of a mixed view (chat.md "Views and lines": "one chip per place with a cross"): the
-- tile's picture, its name, the cross; a click takes the tile out of the view, a right click is
-- the tile's menu. `rest`: "+N" for the tiles the head has no room for (a menu).
local function newMixChip(parent)
  local c = newChip(parent)
  c.cross = S.SetRole(S.text(c, 11, S.C.dim), "bookSans")
  c.cross:SetText("x") -- the game's fonts lack the multiplication sign (CLAUDE.md §12)
  c:SetScript("OnClick", function(self, button)
    if self.rest then
      Board.MixRestMenu(self)
    elseif button == "RightButton" then
      Board.TileMenu(self.id, self)
    else
      Board.ToggleInMix(self.id)
    end
  end)
  return c
end

local function fillMixChip(c, id, rest)
  c.id, c.rest = id, rest
  c.face:Hide()
  c.icon:Hide()
  c.count:Hide()
  local x, tail = 8, 8
  if rest then
    c.text:SetText("+" .. rest)
    c.cross:Hide()
    c.tip = L["More places"]
  else
    local spec = Board.Spec(id)
    if spec.person then
      Board.PaintFace(c.face, spec.person, false)
      c.face:Show()
      x = 3 + 14 + 4
    elseif spec.kind then
      c.icon:SetTexture(B.UI.IconTexture(spec.kind))
      c.icon:Show()
      x = 3 + 15 + 4
    end
    c.text:SetText(spec.label or "")
    c.cross:ClearAllPoints()
    c.cross:SetPoint("LEFT", c.text, "RIGHT", 5, 0)
    c.cross:Show()
    S.ink(c.cross, S.Tok(c, "dim"))
    tail = 5 + (c.cross:GetStringWidth() or 6) + 7
    c.tip = L["%s: a click takes it out of this view"]:format(spec.tip or spec.label or "")
  end
  S.ink(c.text, S.Tok(c, "text"))
  c.text:ClearAllPoints()
  c.text:SetPoint("LEFT", c, "LEFT", x, 0)
  c:SetWidth(math.floor(x + (c.text:GetStringWidth() or 20) + tail + 0.5))
  S.tint(c.edges, S.Tok(c, "line"))
  c:Show()
  return c:GetWidth()
end

-- The mixed view's chips from `x` to `right`; what does not fit is counted on "+N".
local function drawMixChips(x, right)
  local h = win.win.head
  local keys = view.keys
  local i, shown = 0, 0
  for k, id in ipairs(keys) do
    i = i + 1
    local c = head.mix[i] or S.WithPalette(S.PaletteOf(h), newMixChip, h)
    head.mix[i] = c
    local w = fillMixChip(c, id)
    if x + w + ((#keys - k) > 0 and 40 or 0) > right and shown > 0 then
      c:Hide()
      i = i - 1
      break
    end
    c:ClearAllPoints()
    c:SetPoint("LEFT", h, "LEFT", x, 0)
    x = x + w + 4
    shown = shown + 1
  end
  head.mixRest = {}
  for k = shown + 1, #keys do
    head.mixRest[#head.mixRest + 1] = keys[k]
  end
  if #head.mixRest > 0 then
    i = i + 1
    local c = head.mix[i] or S.WithPalette(S.PaletteOf(h), newMixChip, h)
    head.mix[i] = c
    local w = fillMixChip(c, nil, #head.mixRest)
    c:ClearAllPoints()
    c:SetPoint("LEFT", h, "LEFT", x, 0)
    x = x + w + 4
  end
  for k = i + 1, #head.mix do
    head.mix[k]:Hide()
  end
  return x
end

-- The group's line in its head: how many, since when (when it formed this session).
local function groupLine()
  local size = Compat.GroupSize()
  if not size then
    return nil
  end
  local parts = { L["%d members"]:format(size) }
  if groupSince then
    parts[#parts + 1] = L["since %s"]:format(date("%H:%M", groupSince))
  end
  return table.concat(parts, " · ")
end

-- "Night Elf Hunter, level 24 · Westfall · online": the parts known.
function Board.PersonLine(c, look, key)
  local info = c and P().Info(key) or {}
  local who = {}
  if look.raceName then
    who[#who + 1] = look.raceName
  end
  local className = look.className or info.className
  if className then
    who[#who + 1] = className
  end
  local parts = {}
  local first = table.concat(who, " ")
  if info.level then
    first = first ~= "" and L["%s, level %d"]:format(first, info.level) or L["level %d"]:format(info.level)
  end
  if first ~= "" then
    parts[#parts + 1] = first
  end
  if info.zone then
    parts[#parts + 1] = info.zone
  end
  if info.online ~= nil then
    parts[#parts + 1] = info.online and L["online"] or L["offline"]
  end
  return table.concat(parts, " · ")
end

-- The head drawn for the view shown.
function Board.DrawHead()
  if not (win and head.board) or not boardShown() then
    return
  end
  local h = win.win.head
  local x = win.win:HeadStart() - (win.win.gameFramed and 2 or 0) -- the board's head pads 8
  head.board:ClearAllPoints()
  head.board:SetPoint("LEFT", h, "LEFT", x, 0)
  head.board.spec.on = not narrow
  head.board.spec.label = narrow and L["Show the board"] or L["Hide the board"]
  S.Draw(head.board)
  head.board:Show()
  x = x + (head.board:GetWidth() or Board.HEAD_BUTTON) + 7
  head.pic:Hide()
  head.face:Hide()
  head.sub:Hide()
  local person = view.kind == "person" and view.key or nil
  if person then
    Board.PaintFace(head.face, person, Board.Turn(person))
    head.face:ClearAllPoints()
    head.face:SetPoint("LEFT", h, "LEFT", x, 0)
    head.face:Show()
    x = x + 20 + 7
    local c = P().Convo(person)
    local look = Board.LookOf(person) or {}
    S.SetRole(head.name, "bookSans")
    head.name:SetText(short(c and c.name or person))
    local r, g, b = Compat.ClassColor(look.class)
    if r then
      S.inked[head.name] = nil
      head.name:SetTextColor(r, g, b)
    else
      S.ink(head.name, S.Tok(h, "chanWhisper"))
    end
  else
    local id = (view.kind == "rule" and "rule:" .. tostring(view.key))
      or (view.kind == "place" and view.key)
      or (view.kind == "mix" and (view.saved and "mix:" .. tostring(view.saved) or "mixed"))
      or view.kind
    local spec = Board.Spec(id)
    if spec.kind then
      head.pic:SetTexture(B.UI.IconTexture(spec.kind))
      head.pic:ClearAllPoints()
      head.pic:SetPoint("LEFT", h, "LEFT", x, 0)
      head.pic:Show()
      x = x + 16 + 7
    end
    S.SetRole(head.name, "bookCaps")
    head.name:SetText(spec.label or "") -- as written: the small capitals' face keeps the capital
    S.ink(head.name, S.Tok(h, "accent"))
  end
  head.name:ClearAllPoints()
  head.name:SetPoint("LEFT", h, "LEFT", x, 0)
  head.name:Show()
  x = x + (head.name:GetStringWidth() or 40) + 7
  -- the right side: Rules (the window's options) and its lock, find, keep its words, Mark all read
  if win.win.lock then
    win.win.lock:SetShown(not narrow)
  end
  local first = headRight()
  local W = h:GetWidth() or 0
  if W <= 0 then
    -- not laid out yet (and on the mock): the window's width beside the board
    local _, side = win.win:Insets()
    W = math.max(0, (win.win.frame:GetWidth() or 0) - 2 * (side or 0) - (narrow and 0 or Board.BOARD_W))
  end
  local _, room = win.win:HeadEnd()
  local rightW = room or 8
  head.channels:ClearAllPoints()
  if first then
    head.channels:SetPoint("RIGHT", first, "LEFT", -4, 0)
  else
    head.channels:SetPoint("RIGHT", h, "RIGHT", -8, 0)
  end
  head.channels:Show()
  rightW = rightW + 4 + (head.channels:GetWidth() or Board.HEAD_BUTTON)
  head.find:ClearAllPoints()
  head.find:SetPoint("RIGHT", head.channels, "LEFT", -4, 0)
  head.keep:SetShown(find.words ~= nil)
  head.check:SetShown(view.kind == "inbox" and not narrow)
  if naming and naming.view ~= view then
    naming = nil -- another view came while a mix was being named
  end
  local mixed = view.kind == "mix" and not narrow
  head.mixStar:SetShown(mixed and (view.saved ~= nil or #view.keys >= 2))
  local fw = narrow and Board.FIND_NARROW or Board.FIND_SMALL
  if findWide() then
    -- wide, but the view's name, the Inbox's switch and the buttons beside the line keep their
    -- places
    local others = 0
    for _, b in ipairs({ head.keep, head.check, head.mixStar }) do
      if b:IsShown() then
        others = others + 4 + (b:GetWidth() or Board.HEAD_BUTTON)
      end
    end
    if view.kind == "inbox" and not narrow then
      others = others + (head.seg:GetWidth() or 0) + 7
    end
    local free = W > 0 and (W - rightW - 4 - others - x - 8) or Board.FIND_WIDE
    fw = math.max(fw, math.min(Board.FIND_WIDE, free))
  end
  head.find:SetWidth(math.floor(fw + 0.5))
  head.find:Show()
  rightW = rightW + 4 + fw
  local right = head.find
  if head.keep:IsShown() then
    head.keep:ClearAllPoints()
    head.keep:SetPoint("RIGHT", right, "LEFT", -4, 0)
    right = head.keep
    rightW = rightW + 4 + (head.keep:GetWidth() or Board.HEAD_BUTTON)
  end
  if head.check:IsShown() then
    head.check:ClearAllPoints()
    head.check:SetPoint("RIGHT", right, "LEFT", -4, 0)
    right = head.check
    rightW = rightW + 4 + (head.check:GetWidth() or Board.HEAD_BUTTON)
  end
  if head.mixStar:IsShown() then
    head.mixStar.spec.on = view.saved ~= nil
    head.mixStar.spec.label = view.saved and L["No longer a tile"] or L["Keep this mix as a tile"]
    S.Draw(head.mixStar)
    head.mixStar:ClearAllPoints()
    head.mixStar:SetPoint("RIGHT", right, "LEFT", -4, 0)
    right = head.mixStar
    rightW = rightW + 4 + (head.mixStar:GetWidth() or Board.HEAD_BUTTON)
  end
  -- the view's own controls
  head.mixName:SetShown(naming ~= nil and mixed)
  for _, c in ipairs(head.mix) do
    c:Hide()
  end
  head.seg:Hide()
  head.form:Hide()
  head.star:Hide()
  head.invite:Hide()
  head.more:Hide()
  ns.Game.HideHead()
  for _, c in ipairs(head.chips) do
    c:Hide()
  end
  local limit = W > 0 and (W - rightW - 8) or 400
  local formKind = view.kind == "place" and Board.ViewKind(view)
  if narrow then
    drawChips(x, limit)
  elseif mixed and naming then
    -- the mix's name is typed where its chips stand
    head.mixName:ClearAllPoints()
    head.mixName:SetPoint("LEFT", h, "LEFT", x, 0)
    head.mixName:SetWidth(math.max(80, math.min(200, limit - x)))
  elseif mixed then
    drawMixChips(x, limit)
  elseif view.kind == "place" and view.key == "game" then
    ns.Game.DrawHead(h, x, limit, right) -- its chips, the Combat log (chat.md "Views and lines")
  elseif (formKind == "trade" or formKind == "lfg") and x + (head.form:GetWidth() or 0) <= limit then
    head.form:SetValue(Board.CardsOf(view) and "cards" or "lines")
    head.form:ClearAllPoints()
    head.form:SetPoint("LEFT", h, "LEFT", x, 0)
    head.form:Show()
  elseif view.kind == "inbox" and x + (head.seg:GetWidth() or 0) <= limit then
    head.seg:SetValue(Board.Settings().inboxMode == "unread" and "unread" or "timeline")
    head.seg:ClearAllPoints()
    head.seg:SetPoint("LEFT", h, "LEFT", x, 0)
    head.seg:Show()
  elseif person then
    local c = P().Convo(person)
    head.more:ClearAllPoints()
    head.more:SetPoint("RIGHT", right, "LEFT", -4, 0)
    head.more:Show()
    local before = head.more
    if not P().IsBNet(person) then
      head.invite:ClearAllPoints()
      head.invite:SetPoint("RIGHT", before, "LEFT", -6, 0)
      head.invite:Show()
      before = head.invite
    end
    if not P().IsBNet(person) then
      head.star.spec.on = isFav(person)
      S.Draw(head.star)
      head.star:ClearAllPoints()
      head.star:SetPoint("RIGHT", before, "LEFT", -6, 0)
      head.star:Show()
      before = head.star
    end
    head.sub:SetText(Board.PersonLine(c, Board.LookOf(person) or {}, person))
    head.sub:ClearAllPoints()
    head.sub:SetPoint("LEFT", h, "LEFT", x, 0)
    head.sub:SetPoint("RIGHT", before, "LEFT", -7, 0)
    head.sub:Show()
  elseif view.kind == "rule" then
    local rule = ns.RuleBook.Get(view.key)
    if rule then
      head.sub:SetText(Board.RuleLine(rule)) -- its words, and where it looks
      head.sub:ClearAllPoints()
      head.sub:SetPoint("LEFT", h, "LEFT", x, 0)
      head.sub:SetPoint("RIGHT", right, "LEFT", -7, 0)
      head.sub:Show()
    end
  elseif view.kind == "place" and view.key == "group" then
    local line = groupLine()
    if line then
      head.sub:SetText(line)
      head.sub:ClearAllPoints()
      head.sub:SetPoint("LEFT", h, "LEFT", x, 0)
      head.sub:SetPoint("RIGHT", right, "LEFT", -7, 0)
      head.sub:Show()
    end
  end
end

-- ---------------------------------------------------------------------------------------------
-- The input line (chat.md "The input line"): the target's chip, then the game's own bar
-- ---------------------------------------------------------------------------------------------

-- A bar's target as the board names it: "/p ", "/w Lyra-Realm ", "/2 ", "bn" (a Battle.net
-- whisper: its name is the client's protected string), nil where the bar names none. `attr`: the
-- attribute that holds the chat type, "chatType" (what the bar is set on) or "stickyType" (where
-- the game goes back after a line was sent or the bar was left with Escape).
function Board.HeadOf(bar, attr)
  local chatType = Compat.BarAttr(bar, attr or "chatType")
  if chatType == "WHISPER" then
    local tell = Compat.BarAttr(bar, "tellTarget")
    return type(tell) == "string" and tell ~= "" and ("/w " .. tell .. " ") or nil
  elseif chatType == "BN_WHISPER" then
    return "bn"
  elseif chatType == "CHANNEL" then
    local n = Compat.ChannelNumber(Compat.BarAttr(bar, "channelTarget"))
    return n and ("/" .. n .. " ") or nil
  end
  return Board.SLASH[chatType]
end

-- The game's own target before the player wrote in our window: the sticky type of the bar Enter
-- opens (Say at login: the game's default, owner "games default").
function Board.GameTarget()
  return Board.HeadOf(Compat.EnterBar(), "stickyType") or "/s "
end

-- The game's own fallbacks (ChatFrameUtil.OpenChat, the bar's ResetChatType): the group's or the
-- guild's command with no group or no guild is Say.
function Board.Possible(slash)
  if slash == "/p " or slash == "/i " then
    return Compat.GroupSize() and slash or "/s "
  elseif slash == "/ra " then
    return (Compat.GroupSize() and Compat.InRaid()) and slash or "/s "
  elseif slash == "/g " or slash == "/o " then
    return Compat.GuildName() and slash or "/s "
  end
  return slash
end

-- Where Enter writes, what the chip names: a slash command ("/p ", "/w Lyra-Realm ", "/2 ") or
-- "bn". A click on a tile (or the chip's menu) chooses until the player writes; else where the
-- player last wrote (the game's sticky type, kept by us as the line went out: a click that opened
-- the bar on a whisper and was left does not move it); else the game's own (
-- "Pressing enter should always target the last chat openened").
function Board.Target()
  return Board.Possible(chosen or wrote or Board.GameTarget())
end

-- Two targets the same: a whisper's name in any case, with or without its realm.
local function sameTarget(a, b)
  if a == b then
    return true
  end
  local ta = type(a) == "string" and a:match("^/w (.-)%s*$") or nil
  local tb = type(b) == "string" and b:match("^/w (.-)%s*$") or nil
  return ta ~= nil and tb ~= nil and short(ta):lower() == short(tb):lower()
end

-- "to Party", and the colour of the target: the slash command it is kept as.
function Board.TargetWords(slash)
  if slash == "bn" then
    return L["to %s"]:format(L["Battle.net"]), "chanBnet"
  end
  local cmd, rest = (slash or "/s "):match("^/(%S+)%s*(.-)%s*$")
  if cmd == "w" and rest and rest ~= "" then
    return L["to %s"]:format(short(rest)), "chanWhisper"
  elseif cmd and tonumber(cmd) then
    local n = tonumber(cmd)
    for _, ch in ipairs(Compat.Channels()) do
      if ch.id == n then
        return L["to %s"]:format(channelKind(ch.name) == "lfg" and L["LFG"] or ch.name), "chanChannel"
      end
    end
    return L["to %s"]:format(cmd), "chanChannel"
  end
  local t = Board.TARGETS[cmd or "s"] or Board.TARGETS.s
  return L["to %s"]:format(L[t[1]]), t[2]
end

local function barOpen()
  for _, b in ipairs(Compat.EditBoxes()) do
    if b:IsShown() and b:GetParent() == (win and win.win.frame) then
      return true
    end
  end
  return false
end

function Board.DrawTarget()
  if not (box and box.input) then
    return
  end
  local open = barOpen()
  local inp = box.input
  inp.chip:SetShown(not open)
  inp.ph:SetShown(not open)
  inp.hint:SetShown(not open and not narrow)
  if open then
    return
  end
  local words, token = Board.TargetWords(Board.Target())
  local c = S.Tok(inp, token) or S.C.chanSay
  inp.chip.text:SetText(words)
  S.ink(inp.chip.text, c)
  S.tint(inp.chip.fill, c, 0.12)
  S.tint(inp.chip.edges, c, 0.55)
  S.tint(inp.chip.arrow, c, 1)
  local w = (inp.chip.text:GetStringWidth() or 40) + 8 + 4 + 9 + 6
  inp.chip:SetWidth(math.floor(w + 0.5))
  inp.ph:SetText(narrow and L["Enter to write"] or L["Enter to write, or click a line to answer there"])
end

local function buildInput()
  local inp = CreateFrame("Button", nil, box)
  inp:SetHeight(Board.INPUT_H)
  inp.ground = S.fill(inp, S.C.panel, "BACKGROUND")
  inp.rule = S.fill(inp, S.C.line, "BORDER")
  inp.rule:ClearAllPoints()
  inp.rule:SetPoint("TOPLEFT", inp, "TOPLEFT", 0, 0)
  inp.rule:SetPoint("TOPRIGHT", inp, "TOPRIGHT", 0, 0)
  inp.rule:SetHeight(1)
  local chip = CreateFrame("Button", nil, inp)
  chip:SetHeight(Board.TARGET_H)
  chip:SetPoint("LEFT", inp, "LEFT", 8, 0)
  chip.fill = S.roundFill(chip, S.C.chanSay, "pill")
  chip.edges = S.roundEdges(chip, S.C.chanSay, "pill")
  chip.text = S.SetRole(S.text(chip, 11, S.C.chanSay), "bookSans")
  chip.text:SetPoint("LEFT", chip, "LEFT", 8, 0)
  chip.arrow = chip:CreateTexture(nil, "ARTWORK")
  chip.arrow:SetTexture(B.UI.GLYPH_PATHS.chevron)
  chip.arrow:SetSize(9, 9)
  chip.arrow:SetPoint("LEFT", chip.text, "RIGHT", 4, 0)
  chip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  chip:SetScript("OnClick", function(self)
    Board.TargetMenu(self)
  end)
  chip.tip = L["Where Enter writes. Click for another target."]
  chip:SetScript("OnEnter", S.TipEnter)
  chip:SetScript("OnLeave", S.TipLeave)
  inp.chip = chip
  inp.ph = S.SetRole(S.text(inp, 13, S.C.dim), "bookSans")
  inp.ph:SetPoint("LEFT", chip, "RIGHT", 8, 0)
  inp.ph:SetWordWrap(false)
  inp.hint = S.SetRole(S.text(inp, 11, S.C.dim), "bookSans")
  inp.hint:SetPoint("RIGHT", inp, "RIGHT", -18, 0)
  inp.hint:SetText(L["/w /p /g /s as always"])
  inp:SetScript("OnClick", function()
    local t = Board.Target()
    Compat.OpenChat(t ~= "bn" and t or "")
  end)
  box.input = inp
end

-- The targets offered: who waits, the group, the guild, the channels, Say, Yell.
function Board.Targets()
  local out = {}
  for _, key in ipairs(Board.PeopleSlots(time())) do
    local c = P().Convo(key)
    if c and not P().IsBNet(key) then
      out[#out + 1] = { slash = "/w " .. c.name .. " ", label = short(c.name) }
    end
  end
  if Compat.GroupSize() then
    out[#out + 1] =
      { slash = Compat.InRaid() and "/ra " or "/p ", label = L[Compat.InRaid() and "Raid" or "Party"] }
  end
  if Compat.GuildName() then
    out[#out + 1] = { slash = "/g ", label = L["Guild"] }
  end
  for _, ch in ipairs(Compat.Channels()) do
    out[#out + 1] = { slash = "/" .. ch.id .. " ", label = ch.name }
  end
  out[#out + 1] = { slash = "/s ", label = L["Say"] }
  out[#out + 1] = { slash = "/y ", label = L["Yell"] }
  return out
end

function Board.TargetMenu(anchor)
  local items = {}
  local now = Board.Target()
  for _, t in ipairs(Board.Targets()) do
    items[#items + 1] = {
      label = t.label,
      on = sameTarget(now, t.slash),
      onClick = function()
        Board.SetTarget(t.slash)
        Compat.OpenChat(t.slash)
      end,
    }
  end
  B.UI.Menu(anchor, L["Write to"], items, ns.mod)
  return items
end

-- A click on a tile or in the chip's menu chooses where Enter writes, until the player writes.
function Board.SetTarget(slash)
  if slash then
    chosen = slash
    Board.DrawTarget()
  end
end

-- The command a tile sets the input line on (chat.md: Group in a group, Guild in a guild, a
-- channel, Nearby's Say; a person whispers; the Inbox, All, Game and a rule leave it).
function Board.TargetOf(id)
  if id == "group" then
    return Compat.GroupSize() and (Compat.InRaid() and "/ra " or "/p ") or nil
  elseif id == "guild" then
    return Compat.GuildName() and "/g " or nil
  elseif id == "nearby" then
    return "/s "
  elseif type(id) == "string" and id:sub(1, 3) == "ch:" then
    local name = id:sub(4)
    for _, ch in ipairs(Compat.Channels()) do
      if ch.name == name then
        return "/" .. ch.id .. " "
      end
    end
  end
  return nil
end

-- The half-typed whisper to the person shown, kept for them (a reload keeps it).
function Board.KeepDraft()
  local key = Board.ShownPerson()
  local c = key and P().Convo(key)
  if not c then
    return nil
  end
  local drafts = ns.mod.db.char.drafts
  for _, b in ipairs(Compat.EditBoxes()) do
    if b:IsShown() then
      local text = b:GetText() or ""
      local chatType, tell = Compat.BarTarget(b)
      if text ~= "" and chatType == "WHISPER" and tell and short(tell):lower() == short(c.name):lower() then
        drafts[key] = text
        b:SetText("")
        return text
      end
    end
  end
  return nil
end

Board.DRAFT_TRIES = 5 -- frames a person's draft waits for the game's own text to be set

-- A person's draft into the bar once the game has set the bar's own text: the game sets what
-- ChatFrameUtil.OpenChat was given on the bar's next OnUpdate (its field `setText` is 1 until
-- then), which would wipe a text put in before. Kept for them again when it cannot go in.
local function putDraft(bar, key, text, tries)
  C_Timer.After(0, function()
    if bar.setText == 1 and tries < Board.DRAFT_TRIES then
      return putDraft(bar, key, text, tries + 1)
    end
    local drafts = ns.mod.db.char.drafts
    local _, tell = Compat.BarTarget(bar)
    local c = P().Convo(key)
    local onThem = c and tell and short(tell):lower() == short(c.name):lower()
    if bar:IsShown() and (bar:GetText() or "") == "" and onThem and not InCombatLockdown() then
      bar:SetText(text)
    elseif not drafts[key] then
      drafts[key] = text
    end
  end)
end

-- The player opened the game's bar (Enter, or a click on the input line): an empty bar is set on
-- the target when the game's own differs (the game reads a channel command as soon as it is set,
-- forever-api.md X14), a person's draft follows; never in a fight, never over a typed text. A bar
-- a click opened on a line's channel takes that line's command a moment later (the game's own
-- deferred text). Returns the command it put in, or nil.
function Board.OnBarOpen(bar)
  if box then
    box.input.chip:Hide()
    box.input.ph:Hide()
    box.input.hint:Hide()
  end
  if not (box and box:IsVisible()) or InCombatLockdown() then
    return nil
  end
  if not bar or (bar:GetText() or "") ~= "" then
    return nil
  end
  local want = Board.Target()
  local typed
  if want and want ~= "bn" and not sameTarget(Board.HeadOf(bar), want) then
    bar:SetText(want)
    typed = want
  end
  local key = Board.ShownPerson()
  local c = key and P().Convo(key)
  local drafts = ns.mod.db.char.drafts
  if c and drafts[key] and sameTarget(want, "/w " .. c.name .. " ") then
    local draft = drafts[key]
    drafts[key] = nil
    putDraft(bar, key, draft, 0)
  end
  return typed
end

-- A line went out of the game's bar (the game added it to the bar's history): where it went is
-- where Enter writes from now on, as the game keeps it (a sticky chat type; a yell or an emote
-- leaves it). The tile's choice is used up.
function Board.OnBarSent(bar)
  local chatType = Compat.BarAttr(bar, "chatType")
  if not Compat.Sticky(chatType) then
    return nil
  end
  local went = Board.HeadOf(bar)
  if not went then
    return nil
  end
  wrote, chosen = went, nil
  C_Timer.After(0, Board.DrawTarget)
  return went
end

-- The bar closed (sent, Escape, or left): the chip names the target again. Nothing else changes:
-- a bar a click opened and the player left keeps no say over Enter.
function Board.OnBarClose()
  if not box or not boardShown() then
    return
  end
  C_Timer.After(0, Board.DrawTarget)
end

-- ---------------------------------------------------------------------------------------------
-- The find line: words over the view shown (the suite's search syntax, Find.lua). A small input
-- in the head at all times, wide while it has the focus or holds words (
-- "should be directly a small input line thatgrows in width on enter"); every key filters the
-- view at once.
-- ---------------------------------------------------------------------------------------------

-- What the find line did this session, counts only (/bprobe chatreboot reads them, X28: the
-- owner's "no reaction in the chat"): keys typed, views drawn with words, lines then shown.
function Board.FindCounts()
  return {
    typed = find.typed or 0,
    drawn = find.drawn or 0,
    shown = find.shown,
    focus = head.find ~= nil and head.find:HasFocus() or false,
    words = find.words ~= nil,
  }
end

function buildFind(h)
  local f = S.search(h, L["Find"], true)
  f:SetHeight(Board.HEAD_BUTTON)
  f:SetTextInsets(Board.FIND_LENS + 9, 20, 0, 0)
  f.lens = f:CreateTexture(nil, "ARTWORK")
  f.lens:SetTexture(B.UI.Pictogram("search")) -- the head's lens, as the button had it
  f.lens:SetSize(Board.FIND_LENS, Board.FIND_LENS)
  f.lens:SetPoint("LEFT", f, "LEFT", 6, 0)
  S.tint(f.lens, S.C.dim, 1)
  f.hint:ClearAllPoints()
  f.hint:SetPoint("LEFT", f, "LEFT", Board.FIND_LENS + 9, 0)
  f.hint:SetWordWrap(false)
  f.tip = function()
    return L["Find in the chat"], L["Find: words; -word leaves out"]
  end
  f:SetScript("OnTextChanged", function(self, user)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    self.clear:SetShown(text ~= "")
    if find.applying then
      return
    end
    if user then
      find.typed = (find.typed or 0) + 1
    end
    local words = text:find("%S") and text or nil
    if words == find.words then
      return
    end
    find.words = words
    Board.Rebuild()
  end)
  f:SetScript("OnEscapePressed", function()
    Board.CloseFind()
  end)
  f:SetScript("OnEditFocusGained", function()
    Board.DrawHead()
  end)
  f:SetScript("OnEditFocusLost", function()
    Board.DrawHead()
  end)
  return f
end

-- Is the find line wide: while it has the focus or holds words?
function findWide()
  return head.find ~= nil and (head.find:HasFocus() or find.words ~= nil)
end

-- The find line takes the keys (the "+" tile, the menus' Find, a key binding later).
function Board.ToggleFind()
  if not head.find then
    return
  end
  if head.find:HasFocus() then
    head.find:ClearFocus()
  else
    pcall(head.find.SetFocus, head.find)
  end
  Board.DrawHead()
end

-- Escape in the find line: its words go, the view shows whole again.
function Board.CloseFind()
  if not head.find then
    return
  end
  find.applying = true
  head.find:SetText("")
  find.applying = nil
  head.find:ClearFocus()
  local had = find.words ~= nil
  find.words = nil
  if had then
    Board.Rebuild()
  else
    Board.DrawHead()
  end
end

-- The words of the find line kept as a word rule with a tile of its own (CR3): its plain words
-- and quoted phrases, any of which hits. Returns the rule's id.
function Board.KeepWords()
  local words = find.words
  if not words or words == "" then
    return nil
  end
  local fields = ns.WordRules.FromSearch({ name = words, query = words })
  if #fields.words == 0 then
    return nil
  end
  local rule = ns.RuleBook.New(fields)
  if not rule then
    B:Say(L["No more than %d word rules."], ns.WordRules.MAX)
    return nil
  end
  Board.CloseFind()
  Board.Show("rule", rule.id)
  return rule.id
end

-- ---------------------------------------------------------------------------------------------
-- Build and layout
-- ---------------------------------------------------------------------------------------------

-- The proposed answers' row in a person's view (V12): People.DrawPlates fills it.
local function buildPlates()
  local plates = CreateFrame("Frame", nil, box)
  plates:SetHeight(Board.PLATES_H)
  plates.label = S.SetRole(S.text(plates, 11, S.C.muted), "bookCaps")
  plates.label:SetPoint("LEFT", plates, "LEFT", 8, 0)
  plates.label:SetText(S.LabelCaps(plates.label, L["Answer"]))
  plates.buttons = {}
  plates:Hide()
  box.plates = plates
end

function Board.Build(W)
  if box then
    if ns.Asks.Adopt then
      ns.Asks.Adopt(box)
    end
    return box
  end
  win = W
  local content = W.win.content
  box = CreateFrame("Frame", nil, content)
  box:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
  box:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
  box.area = CreateFrame("Frame", nil, box)
  list = B.UI.VirtualList.New(box.area, {
    kinds = ns.Rows.KINDS,
    stick = true,
    bottomUp = true,
    max = Board.MAX,
    onBelow = function(n)
      Board.DrawBelow(n)
    end,
  })
  box.list = list
  box.newer = S.action(box.area, {
    icon = "plus",
    label = "",
    row = true,
    boxed = true,
    onClick = function()
      list:ScrollToEnd()
    end,
  })
  box.newer:SetPoint("BOTTOM", box.area, "BOTTOM", 0, 3)
  box.newer:Hide()
  box.empty = S.SetRole(S.text(box.area, 12, S.C.dim), "bookSans")
  box.empty:SetPoint("CENTER", box.area, "CENTER", 0, 0)
  box.empty:SetWidth(280)
  box.empty:SetJustifyH("CENTER")
  ns.Asks.Build(box)
  box.alarm = ns.Alarm.BuildBanner(box)
  buildPlates()
  buildInput()
  buildHead()
  ns.Game.Build(W.win.head, box) -- the Game view's chips, its Combat log button, the sums' line
  box:SetScript("OnShow", function()
    Board.Layout()
    Board.Reshow() -- what came while the window was closed: read where it shows
  end)
  box:SetScript("OnSizeChanged", function()
    if box:IsVisible() then
      Board.Layout()
    end
  end)
  box:Hide()
  -- once per profile: the window the board was drawn for (766 by 371, its least 440 by 280)
  local s = Board.Settings()
  if not s.sized then
    s.sized = true
    local frame = W.win.frame
    local fw, fh = frame:GetWidth() or 0, frame:GetHeight() or 0
    if fw < Board.FIRST_W - 1 or fh < Board.FIRST_H - 1 then
      frame:SetSize(math.max(fw, Board.FIRST_W), math.max(fh, Board.FIRST_H))
      W.win:SavePlace()
    end
  end
  return box
end

-- The board's column painted once: the band's ground, its rule at the right.
local function paintAside(a)
  if a.painted then
    return
  end
  a.painted = true
  a.ground = S.fill(a, S.C.panel, "BACKGROUND")
  a.edge = S.fill(a, S.C.line, "BORDER")
  a.edge:ClearAllPoints()
  a.edge:SetPoint("TOPRIGHT", a, "TOPRIGHT", 0, 0)
  a.edge:SetPoint("BOTTOMRIGHT", a, "BOTTOMRIGHT", 0, 0)
  a.edge:SetWidth(1)
end

-- Is the board hidden: by hand, or the window too narrow for it?
function Board.Narrow()
  return narrow
end

function Board.Layout()
  if not (box and win) then
    return
  end
  if win.win.titleText ~= L["Bastian's Chat"] then
    win.win:SetTitle(L["Bastian's Chat"]) -- the name the game's lists and the window's tip use
  end
  -- no title strip: the head's row is the board's ("remove the
  -- 'Bastian Chat' - that is pixel wasted - remove the full row")
  win.win:SetStripless(true)
  -- the head's ground as the board draws it (the dark table's bar, its gradient)
  win.win:SetHeadPalette(S.DarkTable(win.win.frame) and S.FolioPalette() or nil)
  local frame = win.win.frame
  local fw, fh = frame:GetWidth() or 0, frame:GetHeight() or 0
  local was = narrow
  narrow = (fw > 0 and fw < Board.HIDE_BELOW) or Board.Settings().hidden == true
  local a = win.win:SetAside(narrow and 0 or Board.BOARD_W)
  if a then
    aside = a
    S.WithPalette(S.PaletteOf(frame), paintAside, a)
  end
  local top, side, bottom = win.win:Insets()
  local cw = math.max(0, fw - 2 * side - (narrow and 0 or Board.BOARD_W))
  local ch = math.max(0, fh - top - bottom)
  box:SetSize(cw, ch) -- the mock lays nothing out from anchors: the sizes are set
  -- an open alarm's banner over the lines (chat.md "Alarms")
  local y = 0
  box.alarm:ClearAllPoints()
  box.alarm:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  box.alarm:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
  box.alarm:SetWidth(cw)
  if ns.Alarm.DrawBanner(cw) then
    y = ns.Alarm.BANNER_H
  end
  -- the session's sums under the Game view's head (chat.md "Game, Nearby, the public channels")
  local strip = ns.Game.Strip()
  if strip and view.kind == "place" and view.key == "game" then
    strip:ClearAllPoints()
    strip:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -y)
    strip:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, -y)
    strip:SetWidth(cw)
    ns.Game.DrawSums()
    strip:Show()
    y = y + ns.Game.STRIP_H
  elseif strip then
    strip:Hide()
  end
  local foot = Board.INPUT_H
  box.input:ClearAllPoints()
  box.input:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
  box.input:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
  box.input:SetWidth(cw)
  for _, row in ipairs({ { box.asks, Board.ASKS_H }, { box.plates, Board.PLATES_H } }) do
    local f, h = row[1], row[2]
    if f and f:IsShown() then
      f:ClearAllPoints()
      f:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, foot)
      f:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, foot)
      f:SetHeight(h)
      f:SetWidth(cw)
      foot = foot + h
    end
  end
  local lh = math.max(0, ch - y - foot)
  box.area:ClearAllPoints()
  box.area:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -y)
  box.area:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, foot)
  box.area:SetSize(cw, lh)
  list.scroll:SetSize(math.max(1, cw - B.UI.VirtualList.BAR_ROOM), lh)
  list:Layout()
  Board.DrawTiles()
  Board.DrawHead()
  Board.DrawTarget()
  if was ~= narrow and box:IsVisible() then
    Board.Rebuild() -- the tags' words differ ("you" in the small window)
  end
end

-- The view shown, drawn again (lines held in a fight come now).
function Board.Rebuild()
  if not (box and box:IsVisible()) then
    return
  end
  -- the sums' line comes and goes with the Game view: the lines give it their room
  local strip = ns.Game.Strip()
  local game = view.kind == "place" and view.key == "game"
  if strip and strip:IsShown() ~= game then
    Board.Layout()
  elseif game then
    ns.Game.DrawSums()
  end
  prune()
  local items = Board.Items()
  list.gap = feed and ns.Rows.BOARD_GAP or 0
  list.stuck = true
  list:SetItems(items)
  if find.words then
    find.drawn = (find.drawn or 0) + 1
    local n = 0
    for _, it in ipairs(items) do
      if it.rec or it.kind == "brun" then
        n = n + 1
      end
    end
    find.shown = n
  end
  box.empty:SetShown(#items == 0)
  if #items == 0 then
    local cards = Board.CardsOf(view)
    box.empty:SetText(
      find.words and L["No line holds these words."]
        or view.kind == "inbox" and L["Nothing waits for you."]
        or cards == "trade" and L["No offer yet this session."]
        or cards == "lfg" and L["No group post in the last 15 minutes."]
        or L["No lines here yet."]
    )
  end
  ns.Asks.Draw() -- the request bar (invites, ready checks, a GM's chip): a whisper is its tile
  if view.kind == "person" then
    P().DrawPlates()
  else
    Board.ShowPlates(false)
  end
  Board.DrawTiles()
  Board.DrawHead()
  Board.DrawTarget()
end

-- "N new lines" under a list scrolled up.
function Board.DrawBelow(n)
  if not box then
    return
  end
  if (n or 0) > 0 then
    box.newer:SetLabel(n == 1 and L["1 new line"] or L["%d new lines"]:format(n))
    box.newer:Show()
  else
    box.newer:Hide()
  end
end

-- The board hidden or shown by hand (the head's first button).
function Board.ToggleBoard()
  local s = Board.Settings()
  local frame = win and win.win.frame
  local fw = frame and frame:GetWidth() or 0
  if narrow and fw > 0 and fw < Board.HIDE_BELOW then
    -- too narrow for the board: the window grows to hold it
    s.hidden = false
    frame:SetWidth(Board.HIDE_BELOW)
    win.win:SavePlace()
  else
    s.hidden = not narrow
  end
  Board.Layout()
end

-- The layout gives the window back (another layout takes it): the head's parts, the aside, the
-- head's ground, the name.
function Board.TakeHead(W, on)
  if on then
    return
  end
  ns.Alarm.Clear() -- the alarms are the board's (the older layouts ring by their own sounds)
  if head.board then
    for _, part in ipairs({ head.board, head.pic, head.face, head.name, head.sub, head.seg, head.star }) do
      part:Hide()
    end
    for _, part in ipairs({ head.invite, head.more, head.check, head.find, head.keep, head.channels }) do
      part:Hide()
    end
    for _, c in ipairs(head.chips) do
      c:Hide()
    end
    for _, c in ipairs(head.mix) do
      c:Hide()
    end
    head.mixStar:Hide()
    head.mixName:Hide()
    head.form:Hide()
    ns.Game.HideHead()
    if ns.Game.Strip() then
      ns.Game.Strip():Hide()
    end
  end
  if W and W.win.SetAside then
    W.win:SetAside(0)
    W.win:SetHeadPalette(nil)
    W.win:SetStripless(false)
  end
  if W and W.win.titleText == L["Bastian's Chat"] then
    W.win:SetTitle(L["Chat"])
  end
  if W and W.win.lock then
    W.win.lock:Show()
  end
end

function Board.ShowWindows() end -- the decks' own windows have no board counterpart

-- ---------------------------------------------------------------------------------------------
-- Clicks and views
-- ---------------------------------------------------------------------------------------------

-- A tile clicked: its place shown (a person's out in a window of its own: that window to the
-- front); a right click: its menu.
function Board.Click(id, button, frame)
  if button == "RightButton" then
    return Board.TileMenu(id, frame)
  end
  if id == "more" then
    return Board.RestMenu(frame)
  end
  -- a place out in a window of its own: that window to the front (chat.md "The board")
  local out = Board.OutId(id)
  if out and ns.Places.IsOut(out) then
    return ns.Places.Detach(out)
  end
  -- Ctrl+click: into the view shown, or out of it (the Inbox and All stand alone)
  if IsControlKeyDown() and Board.Mixable(id) then
    Board.Count("ctrlTile")
    return Board.ToggleInMix(id)
  end
  Board.Count("tile")
  if id == "inbox" or id == "all" then
    return Board.Show(id)
  elseif id == "people" then
    return Board.ShowPeople()
  elseif id == "plus" then
    return ns.RulesWindow.New() -- a new word rule, in the Rules window (chat.md "The board")
  elseif isPerson(id) then
    return Board.ShowPerson(id:sub(3), true)
  elseif isRule(id) then
    return Board.Show("rule", ruleOf(id))
  elseif isMix(id) then
    return Board.ShowSaved(mixOf(id))
  end
  return Board.Show("place", id, true)
end

local readPerson -- a person's conversation read (below, with Board.ShowPerson)

-- The tiles of a view opened (a mixed view's, a window's of its own): their unread lines are read,
-- in the Inbox and the rules too. -> the mark for "N new": { id (the first), n, ids }, or nil.
local function openTiles(ids)
  local first, n, set = nil, 0, {}
  local function take(lines)
    for id in pairs(lines or {}) do
      if not set[id] then
        set[id] = true
        n = n + 1
        if not first or id < first then
          first = id
        end
      end
    end
  end
  for _, tile in ipairs(ids) do
    if isRule(tile) then
      take(byRule[ruleOf(tile)])
    else
      for _, pk in ipairs(Board.PlacesOf(tile)) do
        take(byKey[pk])
      end
    end
  end
  for _, tile in ipairs(ids) do
    if isRule(tile) then
      Board.MarkRule(ruleOf(tile))
    elseif isPerson(tile) then
      readPerson(tile:sub(3))
    else
      for _, pk in ipairs(Board.PlacesOf(tile)) do
        Board.MarkRead(pk)
      end
    end
  end
  return first and { id = first, n = n, ids = set } or nil
end

-- Does the tile stand for something that is there: a conversation, a rule, a kept mix, a channel
-- that has a tile, one of the fixed places?
function Board.TileValid(id)
  if isPerson(id) then
    return P().Convo(id:sub(3)) ~= nil
  elseif isRule(id) then
    return ns.RuleBook.Get(ruleOf(id)) ~= nil
  elseif isMix(id) then
    return Mixes.Find(Board.Settings().mixes, mixOf(id)) ~= nil
  elseif id == "group" or id == "guild" or id == "game" or id == "nearby" then
    return true
  elseif type(id) == "string" and id:sub(1, 3) == "ch:" then
    for _, ch in ipairs(Board.Channels()) do
      if ch == id then
        return true
      end
    end
  end
  return false
end

-- Can a tile be part of a mixed view: a place (a person's whispers too) or a rule? The Inbox and
-- All stand alone; People, "+" and a kept mix are no place.
function Board.Mixable(id)
  return isRule(id) or Board.PlaceOfTile(id) ~= nil
end

-- One tile's own view (the last tile left of a mixed view).
local function showTile(id)
  if isPerson(id) then
    return Board.ShowPerson(id:sub(3))
  elseif isRule(id) then
    return Board.Show("rule", ruleOf(id))
  end
  return Board.Show("place", id)
end

-- Several tiles in one view (chat.md "Views and lines": Mixed): every line any of them takes, each
-- with its place's tag; the tiles are read as they are opened. `saved`: the kept mix shown (else
-- the kept mix of the same tiles, if there is one: its star is lit).
function Board.ShowKeys(keys, saved)
  Board.KeepDraft()
  local same = view.kind == "mix" and Mixes.Same(view.keys, keys)
  local kept = saved and Mixes.Find(Board.Settings().mixes, saved) or Mixes.Of(Board.Settings().mixes, keys)
  local m = openTiles(keys)
  if m or not same then
    mark = m
  end
  view = { kind = "mix", keys = keys, saved = kept and kept.id or nil }
  Board.Rebuild()
  return true
end

-- A kept mix shown: its tiles that are there now.
function Board.ShowSaved(id)
  local mix = Mixes.Find(Board.Settings().mixes, id)
  if not mix then
    return false
  end
  local keys = {}
  for _, key in ipairs(mix.places) do
    if Board.TileValid(key) and not Board.IsOut(key) then
      keys[#keys + 1] = key
    end
  end
  return Board.ShowKeys(keys, id)
end

-- Ctrl+click on a tile (or its chip's cross): into the view shown, or out of it. From the Inbox
-- and All the tile is shown alone; the last tile of a view stays.
function Board.ToggleInMix(id)
  if not Board.Mixable(id) then
    return false
  end
  local keys = {}
  if view.kind == "mix" then
    keys = view.keys
  elseif view.kind == "place" then
    keys = { view.key }
  elseif view.kind == "person" then
    keys = { "w:" .. view.key }
  elseif view.kind == "rule" then
    keys = { "rule:" .. tostring(view.key) }
  end
  local next_ = Mixes.Toggle(keys, id)
  if not next_ then
    B:Say(L["A view holds %d places at most."], Mixes.MAX_PLACES)
    return false
  elseif #next_ == 0 then
    return false
  elseif #next_ == 1 then
    return showTile(next_[1])
  end
  return Board.ShowKeys(next_)
end

-- A tile's place went out into a window of its own: the main window shows something else.
function Board.Leave(id)
  if view.kind == "mix" then
    if view.saved and id == "mix:" .. tostring(view.saved) then
      return Board.Show("inbox")
    end
    for _, key in ipairs(view.keys) do
      if key == id then
        local rest = Mixes.Toggle(view.keys, id)
        if #rest == 0 then
          return Board.Show("inbox")
        elseif #rest == 1 then
          return showTile(rest[1])
        end
        return Board.ShowKeys(rest)
      end
    end
  elseif Board.IsOn(id) then
    return Board.Show("inbox")
  end
end

-- The view as it was, drawn again (the window shown again, a rule or a mix that changed).
function Board.Reshow()
  if view.kind == "mix" then
    return Board.ShowKeys(view.keys, view.saved)
  end
  return Board.Show(view.kind, view.key)
end

-- The star of a mixed view's head: its name is asked, then the mix is a tile of its own (chat.md
-- "Views and lines"; "yes"); lit, the mix is a tile no longer.
function Board.StarMix()
  if view.kind ~= "mix" then
    return nil
  end
  local mixes = Board.Settings().mixes
  if view.saved then
    return Board.DeleteMix(view.saved)
  end
  if #view.keys < 2 then
    return nil
  elseif #mixes >= Mixes.MAX then
    B:Say(L["No more than %d mixes as tiles."], Mixes.MAX)
    return nil
  end
  local labels = {}
  for i, key in ipairs(view.keys) do
    labels[i] = Board.Spec(key).label or key
  end
  naming = { view = view, keys = view.keys }
  Board.AskName(Mixes.Name(labels) or L["Mixed"])
  return true
end

-- The head's name line opened on `text`, its words selected.
function Board.AskName(text)
  if not head.mixName then
    return
  end
  head.mixName:SetText(text or "")
  Board.DrawHead()
  pcall(head.mixName.SetFocus, head.mixName)
  head.mixName:HighlightText()
end

-- The name line answered: Enter with its text (a new mix kept, a kept one renamed), Escape with
-- nil. -> the mix.
function Board.NameDone(text)
  local n = naming
  naming = nil
  if head.mixName then
    head.mixName:ClearFocus()
  end
  local mixes = Board.Settings().mixes
  local mix
  if n and text and Mixes.CleanName(text) then
    if n.id then
      Mixes.Rename(mixes, n.id, text)
      mix = Mixes.Find(mixes, n.id)
    else
      mix = Mixes.Add(mixes, text, n.keys)
      if mix and view.kind == "mix" and Mixes.Same(view.keys, n.keys) then
        view.saved = mix.id
      end
    end
  end
  Board.DrawTiles()
  Board.DrawHead()
  ns.Places.Retitle()
  return mix
end

-- A kept mix's tile menu: Rename (the mix shown, its name in the head's line), Delete.
function Board.RenameMix(id)
  local mix = Mixes.Find(Board.Settings().mixes, id)
  if not mix or not Board.ShowSaved(id) then
    return false
  end
  naming = { view = view, id = id }
  Board.AskName(mix.name)
  return true
end

function Board.DeleteMix(id)
  ns.Places.Dock("t:mix:" .. tostring(id))
  if not Mixes.Delete(Board.Settings().mixes, id) then
    return false
  end
  if view.kind == "mix" and view.saved == id then
    view.saved = nil -- the view stays, a mix not kept
  end
  Board.DrawTiles()
  Board.DrawHead()
  return true
end

-- A view shown. A place or a rule opened is read: "N new" stands before what was unread there
-- for this visit. The Inbox and All read nothing.
function Board.Show(kind, key, byClick)
  if kind == "person" then
    return Board.ShowPerson(key, byClick)
  end
  -- a place or a rule that is out in a window of its own (an alarm's "Open", a menu): that window
  -- comes forward, the main window keeps its view
  local tile = (kind == "place" and key) or (kind == "rule" and "rule:" .. tostring(key)) or nil
  if tile and Board.IsOut(tile) then
    return ns.Places.Detach(Board.OutId(tile))
  end
  if kind ~= view.kind or key ~= view.key then
    Board.KeepDraft()
    mark = nil
  end
  view = { kind = kind, key = key }
  if kind == "place" then
    local first, n, ids = nil, 0, {}
    for _, pk in ipairs(Board.PlacesOf(key)) do
      local f, c = firstOf(byKey[pk])
      n = n + c
      if f and (not first or f < first) then
        first = f
      end
      for id in pairs(byKey[pk] or {}) do
        ids[id] = true
      end
    end
    if first then
      mark = { id = first, n = n, ids = ids }
    end
    for _, pk in ipairs(Board.PlacesOf(key)) do
      Board.MarkRead(pk)
    end
  elseif kind == "rule" then
    local first, n = firstOf(byRule[key])
    if first then
      mark = { id = first, n = n }
    end
    Board.MarkRule(key)
  end
  if byClick and kind == "place" then
    Board.SetTarget(Board.TargetOf(key))
  end
  Board.Rebuild()
  Board.Ages()
end

-- Trade's and LFG's ages drawn again once a minute while one of them shows; LFG loses the posts
-- that grew older than 15 minutes (ADR 0095 decision 4). No ticker while neither shows.
local ageTicker
local function agesWanted()
  local kind = view.kind == "place" and Board.ViewKind(view)
  return (kind == "trade" or kind == "lfg") and boardShown() and box ~= nil and box:IsVisible(), kind
end

-- The cards' feed while Trade or LFG shows its posts so (for tests).
function Board.Feed()
  return feed
end

function Board.Ages()
  if ageTicker or not agesWanted() then
    return
  end
  ageTicker = C_Timer.NewTicker(Board.AGE_EVERY, function()
    local want, kind = agesWanted()
    if not want then
      ageTicker:Cancel()
      ageTicker = nil
    elseif kind == "lfg" then
      Board.Rebuild()
    elseif list then
      list:Refresh()
    end
  end)
end

function Board.AgeTicking()
  return ageTicker ~= nil
end

-- What the window shows when its place left it (a person out in a window of their own): the
-- Inbox, the start view.
function Board.ShowMix()
  Board.Show("inbox")
end

-- A stream of the menus shown alone: Group and Guild are places; the rest is All.
function Board.Solo(id)
  if id == "group" or id == "guild" then
    return Board.Show("place", id, true)
  end
  return Board.Show("all")
end

-- The People tile: the finder (CR2, chat.md "The finder"), its own window.
function Board.ShowPeople()
  return ns.Finder.Show()
end

-- A person's conversation read: their count, their lines in the Inbox and the rules, their chip
-- on the request bar.
function readPerson(key)
  local People = P()
  local c = key and People.Convo(key)
  if not c then
    return
  end
  c.unread = 0
  Board.MarkRead("w:" .. key)
  local bn = People.IsBNet(key) and c.bnID or nil
  for _, a in ipairs(store().asks) do
    local same = (bn and a.bn == bn) or (not bn and a.who and short(a.who) == short(c.name))
    if a.kind == "whisper" and a.state == "open" and same and (a.unread or 0) > 0 then
      a.unread = 0
      store():Notify("ask", a)
    end
  end
  People.Changed(key)
end

-- A person's place: their conversation, "N new" before what was unread, the input line on them
-- when the player asked for it.
function Board.ShowPerson(key, byClick)
  local People = P()
  local c = key and People.Convo(key)
  if not c then
    return false
  end
  ns.View.ShowInbox()
  if ns.Places.IsOut("p:" .. key) then
    return ns.Places.Detach("p:" .. key) -- their own window comes to the front
  end
  if Board.ShownPerson() ~= key then
    Board.KeepDraft()
    local n = c.unread or 0
    mark = { key = key, n = n, line = n > 0 and People.FirstNew(c, n) or nil }
  end
  view = { kind = "person", key = key }
  readPerson(key)
  Board.Rebuild()
  if byClick and not People.IsBNet(key) then
    local drafts = ns.mod.db.char.drafts
    local draft = drafts[key] or ""
    drafts[key] = nil
    Board.SetTarget("/w " .. c.name .. " ")
    Compat.OpenChat("/w " .. c.name .. " " .. draft)
  end
  return true
end

function Board.ShowsPerson(key)
  return view.kind == "person" and view.key == key
end

function Board.ShownPerson()
  return view.kind == "person" and view.key or nil
end

-- The view shown, for the windows of their own (Places): a person, or the whole mix.
function Board.Place()
  if view.kind == "person" then
    return "person", view.key
  end
  return "stream", view.kind == "place" and view.key or "all"
end

function Board.View()
  return view
end

function Board.DrawRail()
  Board.DrawTiles()
end

function Board.Detach(id)
  return ns.Places.Detach(id)
end

function Board.SetFilter(text)
  if not head.find then
    return
  end
  find.applying = true
  head.find:SetText(text or "")
  find.applying = nil
  find.words = (text and text:find("%S")) and text or nil
  Board.Rebuild()
end

-- The find line's words (the menus add to them: "Leave out <name>").
function Board.Query()
  return find.words
end

function Board.SelectText()
  ns.View.Copy(ns.Menus.ShownText())
end

-- The chat's minimap and feed badge counts the whispers alone (chat.md "Badges"; the decks
-- added the group's lines).
function Board.GroupUnread()
  return 0
end

function Board.PlatesFrame()
  return box and box.plates or nil
end

function Board.ShowPlates(on)
  if not box then
    return
  end
  on = (on and view.kind == "person") and true or false
  if box.plates:IsShown() ~= on then
    box.plates:SetShown(on)
    Board.Layout()
  end
end

function Board.Frame()
  return box
end

-- A tile's place as a window of its own (Places; chat.md "Windows of their own": any tile): a
-- person "p:<key>" (their conversation with its own input line), every other tile "t:<tile id>"
-- (its view as the board draws it); nil for the Inbox, All, People and "+", which stay.
function Board.OutId(id)
  if isPerson(id) then
    return "p:" .. id:sub(3)
  elseif isRule(id) or isMix(id) or Board.PlaceOfTile(id) ~= nil then
    return "t:" .. id
  end
  return nil
end

-- The view a tile's window of its own shows (never a person's: Places draws their conversation).
function Board.ViewOf(id)
  if isRule(id) then
    return { kind = "rule", key = ruleOf(id), own = true }
  elseif isMix(id) then
    local mix = Mixes.Find(Board.Settings().mixes, mixOf(id))
    if not mix then
      return nil
    end
    local keys = {}
    for _, key in ipairs(mix.places) do
      if Board.TileValid(key) then
        keys[#keys + 1] = key
      end
    end
    return { kind = "mix", keys = keys, saved = mix.id, own = true }
  elseif Board.PlaceOfTile(id) ~= nil and not isPerson(id) then
    return { kind = "place", key = id, own = true }
  end
  return nil
end

-- A pane: one tile's view in a list that is not the main window's (a window of its own). Places
-- holds it; the board fills it and adds the lines that come.
function Board.NewPane(id, list_)
  local v = Board.ViewOf(id)
  if not v then
    return nil
  end
  return { tile = id, view = v, list = list_ }
end

-- A pane's window opened: its tiles are read, "N new" before what was unread there.
function Board.PaneOpen(p)
  p.view = Board.ViewOf(p.tile) or p.view -- a kept mix's tiles as they are now
  local m = openTiles(p.view.kind == "mix" and p.view.keys or { p.tile })
  if m then
    p.mark = m
  end
  Board.Schedule()
end

-- A pane's items; `words`: its window's own filter line.
function Board.PaneItems(p, words)
  p.words = (type(words) == "string" and words:find("%S")) and words or nil
  return itemsOf(p)
end

-- Every tile's menu ("rechtsklick soll auf alle kacheln funktionieren"; "Mach
-- 'eigenes fenster' ganz nach oben"; a person's tile with the head's "..." in one place):
-- "Window of its own" first, the tile's own actions, then where its lines go (the levels).
function Board.TileMenuItems(id)
  local items = {}
  local out = Board.OutId(id)
  if out and ns.Places.IsOut(out) then
    items[#items + 1] = {
      label = L["Back into the chat window"],
      onClick = function()
        ns.Places.Dock(out)
      end,
    }
  elseif out and ns.Places.Valid(out) then
    items[#items + 1] = {
      label = L["Window of its own"],
      onClick = function()
        Board.Detach(out)
      end,
    }
  end
  local person = isPerson(id) and id:sub(3) or nil
  if person then
    for _, it in ipairs(P().MenuItems(person, false) or {}) do
      items[#items + 1] = it
    end
  elseif id == "inbox" or id == "all" then
    items[#items + 1] = {
      label = L["Mark all read"],
      onClick = function()
        Board.MarkAllRead()
      end,
    }
  elseif id == "people" then
    items[#items + 1] = {
      label = L["New conversation"],
      onClick = function()
        P().NewMenu(tiles.people or aside)
      end,
    }
  elseif id == "plus" then
    items[#items + 1] = {
      label = L["New word rule"],
      onClick = function()
        ns.RulesWindow.New()
      end,
    }
    items[#items + 1] = {
      label = L["Word rules"],
      onClick = function()
        ns.RulesWindow.Show()
      end,
    }
    items[#items + 1] = {
      label = L["Find"],
      onClick = function()
        Board.ToggleFind()
      end,
    }
  elseif isRule(id) then
    local rule = ruleOf(id)
    items[#items + 1] = {
      label = L["Edit rule"],
      onClick = function()
        ns.RulesWindow.Show(rule)
      end,
    }
    if (ruleCounts[rule] or 0) > 0 then
      items[#items + 1] = {
        label = L["Mark read"],
        onClick = function()
          Board.MarkRule(rule)
          Board.Schedule()
        end,
      }
    end
  elseif id == "more" then
    items[#items + 1] = {
      label = L["More places"],
      onClick = function()
        Board.RestMenu(tiles.more)
      end,
    }
  elseif id == "game" and ns.Basics.HasLog() then
    items[#items + 1] = {
      label = L["Combat log"],
      on = ns.Basics.LogShown(),
      onClick = function()
        ns.Basics.ToggleLog()
        Board.DrawHead()
      end,
    }
  elseif isMix(id) then
    local mix = mixOf(id)
    items[#items + 1] = {
      label = L["Rename"],
      onClick = function()
        Board.RenameMix(mix)
      end,
    }
    items[#items + 1] = {
      label = L["Delete"],
      onClick = function()
        Board.DeleteMix(mix)
      end,
    }
  elseif id == "group" and Board.PastGroups() then
    -- the lines of the groups before (the history: a party's 21 days, a raid's 60), each day
    -- under its word
    items[#items + 1] = {
      label = L["Past groups"],
      onClick = function()
        Board.Show("place", "group")
      end,
    }
  end
  if type(id) == "string" and id:sub(1, 3) == "ch:" then
    items[#items + 1] = {
      label = L["Channels"],
      onClick = function()
        ns.Channels.Show()
      end,
    }
  end
  local place = Board.PlaceOfTile(id)
  if place and place.kind ~= "gm" then
    local s = Board.LevelSettings()
    local keys = person and { id } or Board.PlacesOf(id)
    items[#items + 1] = { label = L["Goes to the Inbox"], header = true }
    for _, level in ipairs(Levels.LEVELS) do
      items[#items + 1] = {
        label = L[LEVEL_WORDS[level]],
        on = Levels.Level(place, s) == level,
        onClick = function()
          for _, key in ipairs(keys) do
            Board.SetLevel(key, level)
          end
        end,
      }
    end
    local as = ns.Alarm.Config()
    items[#items + 1] = { label = L["Alarm"], header = true }
    for _, level in ipairs(ns.Alarm.LEVELS) do
      items[#items + 1] = {
        label = L[ALARM_WORDS[level]],
        on = ns.Alarm.Level(place, as) == level,
        onClick = function()
          for _, key in ipairs(keys) do
            ns.Alarm.SetPlace(key, level)
          end
        end,
      }
    end
    if s.override[place.key] or as.override[place.key] then
      items[#items + 1] = {
        label = L["Back to its kind"],
        onClick = function()
          for _, key in ipairs(keys) do
            Board.SetLevel(key, nil)
            ns.Alarm.SetPlace(key, nil)
          end
        end,
      }
    end
    -- quiet for a while: no badge, no alarm, nothing of it in the Inbox (chat.md "The board")
    local till = Board.Muted(id)
    if till then
      items[#items + 1] = {
        label = L["Unmute (muted until %s)"]:format(date("%H:%M", till)),
        onClick = function()
          Board.Mute(id, nil)
        end,
      }
    else
      items[#items + 1] = {
        label = L["Mute for an hour"],
        onClick = function()
          Board.Mute(id, "hour")
        end,
      }
      items[#items + 1] = {
        label = L["Mute until tomorrow"],
        onClick = function()
          Board.Mute(id, "tomorrow")
        end,
      }
    end
  elseif isRule(id) then
    local rule = ns.RuleBook.Get(ruleOf(id))
    if rule then
      items[#items + 1] = { label = L["Alarm"], header = true }
      for _, level in ipairs(ns.Alarm.LEVELS) do
        items[#items + 1] = {
          label = L[ALARM_WORDS[level]],
          on = (rule.alarm or "off") == level,
          onClick = function()
            ns.RuleBook.Set(rule.id, "alarm", level)
          end,
        }
      end
    end
  end
  -- its place on the board, among its kind (chat.md "The board": a tile moves only by the player)
  for _, move in ipairs({ { -1, "Move left" }, { 1, "Move right" } }) do
    if Board.CanMove(id, move[1]) then
      items[#items + 1] = {
        label = L[move[2]],
        onClick = function()
          Board.Move(id, move[1])
        end,
      }
    end
  end
  if person and not P().IsBNet(person) then
    items[#items + 1] = {
      label = isFav(person) and L["No longer a favourite"] or L["Favourite: on the board for good"],
      onClick = function()
        Board.ToggleFav(person)
      end,
    }
  end
  return items
end

-- Does the history hold lines of groups before this one (the Group tile's "Past groups")?
function Board.PastGroups()
  local db = ns.Chat.History and ns.Chat.History()
  return db ~= nil and (#(db.party or {}) > 0 or #(db.raid or {}) > 0)
end

-- A tile muted for an hour or until tomorrow's six o'clock (`how` "hour", "tomorrow"), or not any
-- more (nil): while it lasts its badge shows nothing, its lines raise no alarm and stay out of the
-- Inbox; they are still unread in their place. A Game Master is never muted.
function Board.Mute(id, how)
  local place = Board.PlaceOfTile(id)
  if not place or place.kind == "gm" then
    return nil
  end
  local muted = Board.Settings().muted
  local till = how and Mixes.Until(time(), how, { date = date, time = time }) or nil
  muted[id] = till
  Board.MuteClock()
  reInbox()
  if box and box:IsVisible() and boardShown() then
    Board.Rebuild() -- the Inbox loses or gets its lines
  else
    Board.Schedule()
  end
  return till
end

-- One timer for the mute that ends next: the tiles are drawn again then (no ticking meanwhile).
function Board.MuteClock()
  if muteTimer then
    muteTimer:Cancel()
    muteTimer = nil
  end
  local muted, now, soon = Board.Settings().muted, time(), nil
  for id, till in pairs(muted) do
    if type(till) ~= "number" or till <= now then
      muted[id] = nil
    elseif not soon or till < soon then
      soon = till
    end
  end
  if soon then
    muteTimer = C_Timer.NewTimer(soon - now + 1, function()
      muteTimer = nil
      Board.MuteClock()
      reInbox()
      if box and box:IsVisible() and boardShown() then
        Board.Rebuild()
      else
        Board.Schedule()
      end
    end)
  end
  return soon
end

-- The list a tile's place on the board is kept in: a favourite among the favourites, a channel
-- among the channels, a rule among the rule tiles, a kept mix among the mixes. -> the list, the
-- tile's id in it, the ids that have a tile now (nil: all), how an entry names its id, the
-- settings' field the list is written to when the tile moves; nil for a tile that stands where it
-- stands.
local function moveList(id)
  local s = Board.Settings()
  if isPerson(id) then
    local key, among = id:sub(3), {}
    for _, fav in ipairs(s.favs) do
      among[fav] = P().Convo(fav) ~= nil
    end
    if not among[key] then
      return nil
    end
    return s.favs, key, among
  elseif isRule(id) then
    local order = {} -- the rule tiles as they stand now, written down when one moves
    for i, rule in ipairs(Board.Rules()) do
      order[i] = rule.id
    end
    return order, ruleOf(id), nil, nil, "rules"
  elseif isMix(id) then
    return s.mixes, mixOf(id), nil, function(mix)
      return mix.id
    end
  elseif type(id) == "string" and id:sub(1, 3) == "ch:" then
    local among = {}
    for _, ch in ipairs(Board.Channels()) do
      among[ch] = true
    end
    return s.order, id, among
  end
  return nil
end

function Board.CanMove(id, dir)
  local l, key, among, idOf = moveList(id)
  return l ~= nil and Mixes.CanMove(l, key, dir, among, idOf)
end

-- A tile one place to the left (-1) or the right (1) among its kind; kept.
function Board.Move(id, dir)
  local l, key, among, idOf, field = moveList(id)
  if not l or not Mixes.Move(l, key, dir, among, idOf) then
    return false
  end
  if field then
    Board.Settings()[field] = l
  end
  Board.DrawTiles()
  return true
end

function Board.TileMenu(id, anchor)
  local items = Board.TileMenuItems(id)
  if #items == 0 then
    return nil
  end
  local title = Board.Spec(id).tip
  B.UI.Menu(anchor, (title and title ~= "") and title or L["Chat"], items, ns.mod)
  return items
end

-- The tiles of a mixed view the head has no room for: a click takes one out of the view.
function Board.MixRestMenu(anchor)
  local items = {}
  for _, id in ipairs(head.mixRest or {}) do
    items[#items + 1] = {
      label = L["%s: a click takes it out of this view"]:format(Board.Spec(id).tip or id),
      onClick = function()
        Board.ToggleInMix(id)
      end,
    }
  end
  B.UI.Menu(anchor, L["More places"], items, ns.mod)
  return items
end

-- The places that did not fit (the board's "+N", the small window's "+N").
function Board.RestMenu(anchor)
  local items = {}
  local ids = head.restIds or {}
  if anchor and anchor.more then -- the board's last tile: the channels and rules cut off
    local third = Board.Sections(time())[3]
    local g = Board.grid
    ids = {}
    for k = #third - (g and g.cut or 0) + 1, #third do
      ids[#ids + 1] = third[k]
    end
  end
  for _, id in ipairs(ids) do
    items[#items + 1] = {
      label = Board.Spec(id).tip or id,
      onClick = function()
        Board.Click(id, "LeftButton")
      end,
    }
  end
  B.UI.Menu(anchor, L["More places"], items, ns.mod)
  return items
end

-- A person on the board for good, or no longer (a Battle.net friend's conversation lasts one
-- session: never a favourite).
function Board.ToggleFav(key)
  if not key or P().IsBNet(key) then
    return nil
  end
  local favs = Board.Settings().favs
  for i, k in ipairs(favs) do
    if k == key then
      table.remove(favs, i)
      Board.Schedule()
      Board.DrawHead()
      return false
    end
  end
  favs[#favs + 1] = key
  Board.Schedule()
  Board.DrawHead()
  return true
end

-- ---------------------------------------------------------------------------------------------
-- News: the store's lines, the people's changes, the group
-- ---------------------------------------------------------------------------------------------

function Board.OnStore(what, value)
  if what == "ask" then
    ns.Alarm.OnAsk(value) -- a request that opens is its kind's alarm
    if boardShown() and box and box:IsVisible() then
      ns.Asks.Draw()
    end
    Board.Schedule()
    return
  end
  if what ~= "add" or type(value) ~= "table" then
    return
  end
  local rec = value
  local place = Levels.Place(rec)
  if place.kind == "public" and place.channel then
    seenChannels[place.channel] = true
  end
  Board.Note(rec)
  if not boardShown() then
    return
  end
  if
    (rec.gain or rec.stream == "fight")
    and box
    and box:IsVisible()
    and view.kind == "place"
    and view.key == "game"
  then
    ns.Game.DrawSums() -- the session's sums under the Game view's head
  end
  if box and box:IsVisible() and list and view.kind ~= "person" and view.kind ~= "people" then
    local s = Board.LevelSettings()
    local q = find.words and ns.Find.Query(find.words)
    local unreadOnly = view.kind == "inbox" and Board.Settings().inboxMode == "unread"
    if
      Board.Matches(rec, view, place, s)
      and (not q or q:Match(rec))
      and ns.Combat.Draws(rec)
      and (not unreadOnly or (unread[rec.id] and unread[rec.id].inbox))
    then
      append(rec, place, s)
    end
  end
  -- the tiles out in windows of their own (CR6): the line into each that takes it
  for _, pane in ipairs(ns.Places.Panes()) do
    local s = Board.LevelSettings()
    local q = pane.words and ns.Find.Query(pane.words)
    if Board.Matches(rec, pane.view, place, s) and (not q or q:Match(rec)) and ns.Combat.Draws(rec) then
      appendTo(pane, rec, place, s)
    end
  end
  Board.Schedule()
end

-- A conversation changed (a whisper came or went out): the person's tile, their view. A
-- conversation read elsewhere (answered, its window of its own) is read in the Inbox too.
function Board.OnPeople(key)
  local c = key and P().Convo(key)
  -- a person in a mixed view that shows (the main window's, a window's of its own) is read there
  if c and (c.unread or 0) > 0 and boardShown() then
    local shown = box and box:IsVisible() and reads(view, { key = "w:" .. key }) and view.kind == "mix"
    for _, pane in ipairs(ns.Places.Panes()) do
      shown = shown or reads(pane.view, { key = "w:" .. key })
    end
    if shown then
      c.unread = 0
    end
  end
  if c and (c.unread or 0) == 0 and byKey["w:" .. key] then
    Board.MarkRead("w:" .. key)
  end
  if not box then
    return
  end
  if view.kind == "person" and key == view.key and box:IsVisible() then
    if c then
      c.unread = 0
    end
    list.stuck = true
    list:SetItems(personItems(key))
    P().DrawPlates()
  elseif view.kind == "people" and box:IsVisible() then
    list:SetItems(P().ListItems(P().Order(), P().Waits))
  end
  Board.Schedule()
end

-- The group came or went: its tile, and when it formed (the head's "since").
function Board.OnGroup()
  local size = Compat.GroupSize()
  if size and wasGrouped == false then
    groupSince = time()
  elseif not size then
    groupSince = nil
  end
  wasGrouped = size ~= nil
  Board.Schedule()
end

function Board.Attach()
  if attached then
    return
  end
  attached = true
  wasGrouped = Compat.GroupSize() ~= nil -- a group at login: when it formed is not known
  store():On(Board.OnStore)
  ns.RuleBook.On(Board.OnRules)
  local s = Board.Settings()
  s.mixes = Mixes.Clean(s.mixes) -- the kept mixes, made sound once
  Board.MuteClock() -- a mute kept over a reload ends when it ends
end

-- ---------------------------------------------------------------------------------------------
-- The keys (Bindings.xml, chat.md "Windows of their own, keys, copying"): none set; each does
-- nothing while the chat is off or shows another layout
-- ---------------------------------------------------------------------------------------------

local function keysWork()
  return ns.Chat.Active() and boardShown()
end

-- Who waits, in the board's order: the people with unread lines, on the board and behind People.
function Board.Waiting()
  local out = {}
  local slots, over = Board.PeopleSlots(time())
  for _, keys in ipairs({ slots, over }) do
    for _, key in ipairs(keys) do
      local c = P().Convo(key)
      if c and (c.unread or 0) > 0 then
        out[#out + 1] = key
      end
    end
  end
  return out
end

-- "Next who waits": the next person with unread lines (after the one shown), their conversation
-- and the input line's target on them; Enter writes. -> their key, or nil when nobody waits.
function Board.NextWaiting()
  if not keysWork() then
    return nil
  end
  Board.Count("keyNext")
  local waiting = Board.Waiting()
  local key = waiting[1]
  if not key then
    return nil
  end
  local c = P().Convo(key)
  if not Board.ShowPerson(key) then
    return nil
  end
  if c and not P().IsBNet(key) then
    Board.SetTarget("/w " .. c.name .. " ")
  end
  return key
end

function Board.KeyInbox()
  if not keysWork() then
    return false
  end
  Board.Count("keyInbox")
  ns.View.ShowInbox()
  Board.Show("inbox")
  return true
end

function Board.KeyPeople()
  if not keysWork() then
    return false
  end
  Board.Count("keyPeople")
  ns.Finder.Toggle()
  return true
end

function Board.KeyBoard()
  if not keysWork() or not (box and box:IsVisible()) then
    return false
  end
  Board.Count("keyBoard")
  Board.ToggleBoard()
  return true
end

function Board.KeyFind()
  if not keysWork() or not head.find then
    return false
  end
  Board.Count("keyFind")
  ns.View.ShowInbox()
  pcall(head.find.SetFocus, head.find)
  Board.DrawHead()
  return true
end

-- An alarm came or was seen, or a setting of theirs changed: the banner takes or gives its room
-- over the lines, the tiles glow or stop.
function Board.OnAlarm()
  if not (box and win and boardShown()) then
    return
  end
  local shown = box.alarm:IsShown()
  local want = ns.Alarm.Active() and ns.Alarm.Top() ~= nil
  if shown ~= want then
    Board.Layout()
  else
    if want then
      ns.Alarm.DrawBanner(box:GetWidth())
    end
    Board.DrawTiles()
  end
  if list and box:IsVisible() then
    list:Refresh() -- a line's tag says "alarm" while its Alarm is open
  end
end

-- The word rules changed: a rule that went takes its view and its counts with it, the lines are
-- read and marked again.
function Board.OnRules()
  for id in pairs(byRule) do
    if not ns.RuleBook.Get(id) then
      Board.MarkRule(id)
    end
  end
  if view.kind == "rule" and not ns.RuleBook.Get(view.key) then
    view = { kind = "inbox" }
    mark = nil
  elseif view.kind == "mix" then
    -- a mixed view loses the rule that went; one tile left is that tile's own view
    local keys = {}
    for _, key in ipairs(view.keys) do
      if not isRule(key) or ns.RuleBook.Get(ruleOf(key)) then
        keys[#keys + 1] = key
      end
    end
    if #keys ~= #view.keys then
      view = #keys == 0 and { kind = "inbox" } or { kind = "mix", keys = keys, saved = view.saved }
      mark = nil
    end
  end
  ns.Places.Refill() -- the windows of their own: a rule's hits, the marks
  if box and box:IsVisible() and boardShown() then
    Board.Rebuild()
  else
    Board.Schedule()
  end
end

-- for tests: the state behind the board
function Board.State()
  return {
    view = view,
    mark = mark,
    unread = unread,
    counts = counts,
    inboxN = inboxN,
    arrivals = arrivals,
    narrow = narrow,
    target = Board.Target(),
    chosen = chosen,
    wrote = wrote,
    naming = naming,
  }
end

function Board.Tiles()
  return tiles
end

function Board.Head()
  return head
end
