-- Bastian's Chat, the Inbox's levels (ADR 0094 §4, chat.md "The Inbox: levels by kind,
-- exceptions by place"): the place and kind of a line, whether it goes to the Inbox, what a
-- tile's badge counts, the player's names. Pure: plain tables in and out, no WoW API.
local _, ns = ...

local Levels = {}
ns.Levels = Levels

-- the three levels of a kind or a place, in the order Rules and the tile menu show them
Levels.LEVELS = { "all", "mentions", "off" }
local LEVEL = { all = true, mentions = true, off = true }

-- the kinds of place, in the order of chat.md's table; "gm" is fixed (All messages, Alarm)
Levels.KINDS = { "gm", "whisper", "group", "guild", "requests", "nearby", "public", "game" }

-- chat.md "The Inbox"
Levels.DEFAULTS = {
  whisper = "all",
  group = "all",
  guild = "all",
  requests = "all",
  nearby = "mentions",
  public = "mentions",
  game = "mentions",
}

local WHISPER = {
  WHISPER = true,
  WHISPER_INFORM = true,
  BN_WHISPER = true,
  BN_WHISPER_INFORM = true,
  AFK = true,
  DND = true,
}
local INCOMING = { WHISPER = true, BN_WHISPER = true }
local GROUP = {
  PARTY = true,
  PARTY_LEADER = true,
  RAID = true,
  RAID_LEADER = true,
  INSTANCE_CHAT = true,
  INSTANCE_CHAT_LEADER = true,
}
local NEARBY = { SAY = true, YELL = true, EMOTE = true, TEXT_EMOTE = true }
local CHANNEL = { CHANNEL = true, COMMUNITIES_CHANNEL = true }
-- the asks that mean the line names the player or is on the watch list (Relevance; V19's items
-- and dungeons stay the watch list); the word rules set rec.names and rec.hits (RuleBook.Apply)
local NAMES = { mention = true }
local HITS = { watch = true }

-- A Game Master's or a developer's flag on a whisper (CHAT_MSG_WHISPER's sixth argument; probe
-- X2, X25: assumed until one comes).
function Levels.IsGM(rec)
  local who = type(rec) == "table" and rec.who or nil
  if not who then
    return false
  end
  return who.rel == "gm" or who.flags == "GM" or who.flags == "DEV"
end

-- The person a whisper belongs to: the partner's name (the client names the partner as the
-- sender of the player's own whisper too), a Battle.net friend by the account's id.
function Levels.Person(rec)
  local who = type(rec) == "table" and rec.who or nil
  if not who then
    return nil
  end
  if who.bn then
    return "bn:" .. tostring(who.bn)
  end
  return who.name
end

-- The place and kind of a record: { key, kind, person, channel }. `key` is the plan's placeKey
-- (plan-chat-reboot.md §3): "w:<name>", "group", "guild", "officer", "nearby", "game",
-- "ch:<channel's base name>". A raid warning is the group's place and the requests' kind; a
-- group member's say, yell and emote are the group's (Relevance marks them `grouped`).
function Levels.Place(rec)
  local ct = type(rec) == "table" and rec.chatType or nil
  if WHISPER[ct] then
    local person = Levels.Person(rec)
    if person then
      local kind = (INCOMING[ct] and Levels.IsGM(rec)) and "gm" or "whisper"
      return { key = "w:" .. person, kind = kind, person = person }
    end
    return { key = "game", kind = "game" }
  end
  if ct == "RAID_WARNING" then
    return { key = "group", kind = "requests" }
  end
  if GROUP[ct] then
    return { key = "group", kind = "group" }
  end
  if ct == "GUILD" or ct == "GUILD_ACHIEVEMENT" then
    return { key = "guild", kind = "guild" }
  end
  if ct == "OFFICER" then
    return { key = "officer", kind = "guild" }
  end
  if NEARBY[ct] then
    if rec.who and rec.who.grouped then
      return { key = "group", kind = "group" }
    end
    return { key = "nearby", kind = "nearby" }
  end
  if CHANNEL[ct] and type(rec.channel) == "string" and rec.channel ~= "" then
    -- a zone's channel by its base name, one place in every zone: the client's ninth argument
    -- may carry the zone ("General - Elwynn Forest"; Model.ChannelBase, not measured on Forever)
    local base = rec.channel:match("^(.-)%s+%-%s+.+$") or rec.channel
    return { key = "ch:" .. base, kind = "public", channel = base }
  end
  return { key = "game", kind = "game" }
end

-- The level of a place: its exception, else its kind's, else the default of chat.md; a Game
-- Master's whisper is All messages whatever is set. settings = { byKind, override }.
function Levels.Level(place, settings)
  if place.kind == "gm" then
    return "all"
  end
  local override = settings and settings.override
  local own = override and override[place.key]
  if LEVEL[own] then
    return own
  end
  local byKind = settings and settings.byKind
  local level = byKind and byKind[place.kind]
  if LEVEL[level] then
    return level
  end
  return Levels.DEFAULTS[place.kind] or "mentions"
end

-- Whether a line names the player (Relevance's mention) and whether a rule with "hits to the
-- Inbox" hits it (or the watch list). A secret line is never read: neither (chat.md).
function Levels.Names(rec)
  if type(rec) ~= "table" or rec.secret or rec.own then
    return false
  end
  return (rec.ask and NAMES[rec.ask.kind]) and true or (rec.names and true or false)
end

function Levels.Hits(rec)
  if type(rec) ~= "table" or rec.secret or rec.own then
    return false
  end
  return (rec.ask and HITS[rec.ask.kind]) and true or (rec.hits and true or false)
end

-- Whether a line goes to the Inbox (chat.md's table, in this order):
--   a Game Master's whisper                                   -> in
--   the place's level is All messages                         -> in
--   it names the player, at Mentions and hits or nameAlways   -> in
--   the level is Off                                          -> out (rule hits too)
--   a rule with "hits to the Inbox" hits it                   -> in
-- A muted place (`place.muted`, the tile menu's Mute, CR6) sends nothing, the player's name
-- neither; a Game Master is never muted.
-- settings = { byKind, override, nameAlways }; `place` from Levels.Place.
function Levels.InInbox(rec, place, settings)
  place = place or Levels.Place(rec)
  if place.kind == "gm" then
    return true
  end
  if place.muted then
    return false
  end
  local level = Levels.Level(place, settings)
  if level == "all" then
    return true
  end
  local nameAlways = not settings or settings.nameAlways ~= false
  if Levels.Names(rec) and (level == "mentions" or nameAlways) then
    return true
  end
  if level == "off" then
    return false
  end
  return Levels.Hits(rec)
end

-- A line from someone else, counted on its place's badge: not the player's own, not junk.
function Levels.FromOthers(rec)
  return type(rec) == "table" and not rec.own and not rec.junk
end

-- A tile's badge (chat.md "Badges"): { count = n } for a number on the seal, { dot = true } for
-- a grey dot, nil for nothing. unread = { lines = n, hits = m }: the place's unread lines from
-- others and, of them, the ones that name the player or hit a rule. `place` = { key, kind, rule,
-- muted }: the Inbox counts its unread lines, a rule its hits, All nothing, a muted place nothing.
function Levels.Badge(place, unread, settings)
  local lines = unread and unread.lines or 0
  local hits = unread and unread.hits or 0
  if place.muted or place.key == "all" then
    return nil
  end
  if place.key == "inbox" or place.rule then
    local n = place.rule and hits or lines
    return n > 0 and { count = n } or nil
  end
  local level = Levels.Level(place, settings)
  if level == "all" and lines > 0 then
    return { count = lines }
  end
  if level == "mentions" and hits > 0 then
    return { count = hits }
  end
  if lines > 0 then
    return { dot = true }
  end
  return nil
end

-- The badges of the places a tile holds (Guild: guild and officer) as one: the numbers add up; a
-- dot shows only where no place has a number.
function Levels.Merge(badges)
  local count, dot = 0, false
  for _, b in ipairs(badges) do
    if b and b.count then
      count = count + b.count
    elseif b and b.dot then
      dot = true
    end
  end
  if count > 0 then
    return { count = count }
  end
  return dot and { dot = true } or nil
end

-- The player's names (chat.md "The Inbox"): the character's name without its realm, the alts'
-- names (Bastian's Alts through Core's account service, when it is there) and the words the
-- player added. Lowercase, each once, in that order; empty and non-text entries left out. With
-- `fold` (the word rules' own case folding) the names come as written, each once in any case.
function Levels.PlayerNames(character, alts, words, fold)
  local out, seen = {}, {}
  local function add(name, realm)
    if type(name) ~= "string" then
      return
    end
    if realm then -- a character's "Name-Realm"; a word of the player's keeps its hyphen ("Jean-Luc")
      name = name:match("^([^%-]+)") or name
    end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
      return
    end
    local key = fold and fold(name) or name:lower()
    if not seen[key] then
      seen[key] = true
      out[#out + 1] = fold and name or key
    end
  end
  add(character, true)
  for _, name in ipairs(alts or {}) do
    add(name, true)
  end
  for _, word in ipairs(words or {}) do
    add(word)
  end
  return out
end

-- The settings with every missing part filled from the defaults (a copy; the saved table is not
-- changed): { byKind, override, nameAlways, names }.
function Levels.Settings(saved)
  saved = type(saved) == "table" and saved or {}
  local byKind = {}
  for kind, level in pairs(Levels.DEFAULTS) do
    local own = type(saved.byKind) == "table" and saved.byKind[kind] or nil
    byKind[kind] = LEVEL[own] and own or level
  end
  return {
    byKind = byKind,
    override = type(saved.override) == "table" and saved.override or {},
    nameAlways = saved.nameAlways ~= false,
    names = type(saved.names) == "table" and saved.names or {},
  }
end
