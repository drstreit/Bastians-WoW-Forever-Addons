-- Bastian's Chat, Trade and LFG shared by the suite's players (ADR 0095 decision 5, CR1.2): an offer,
-- a service or a group post one player hears goes over a hidden channel to the others, whose Trade
-- and LFG show it with where it was heard and its age. One hop, passed once for all, within limits;
-- names are kept like any public line's.
local _, ns = ...
local B = Bastians
local Compat, Model = ns.Compat, ns.Model

local Share = {}
ns.Share = Share

Share.CHANNEL = "BastiansTrade" -- one temporary channel for the realm and faction (never a tile)
Share.KIND = "trade" -- Core's Comm kind, taken from a custom channel (public)
Share.VERSION = 1
Share.JOIN_DELAY = 16 -- seconds after the login, after the game's channels and Channels.Ensure
Share.WAIT_MIN, Share.WAIT_MAX = 1, 5 -- seconds before a post is passed on: another player may be first
Share.SAME_SECS = 120 -- the same poster and text within this is the same post
Share.EVERY = 10 -- seconds between two posts a player passes on
Share.QUEUE = 6 -- the newest posts waiting to be passed on; older ones are dropped
Share.FROM_MAX = 30 -- posts a minute taken from one sender, more are dropped
Share.BODY_MAX = 512 -- characters of a post's text taken in
Share.NAME_MAX = 64
Share.LFG_SECS = 15 * 60 -- an LFG post older than this is not taken (ADR 0095 decision 4)
Share.AGE_MAX = 24 * 3600
-- what is passed on: said, yelled and the game's public channels (never a custom one: it may be private)
Share.TYPES = { CHANNEL = true, SAY = true, YELL = true }

local mod
local number -- the channel's number while joined
local heardAt = {} -- post key -> GetTime(): heard directly (a passed copy of it is not taken)
local passedAt = {} -- post key -> GetTime(): passed on by us or taken in from another player
local waiting = {} -- post key -> true while its wait runs
local queue = {} -- payloads to send, oldest first
local lastSent -- GetTime() of our last pass
local pumping = false
local from = {} -- sender -> { at, n }: this minute's posts from them
local counts = { heard = 0, passed = 0, sent = 0, taken = 0, dropped = {} }

local function on()
  return mod ~= nil and mod:IsEnabled() and mod.db.profile.share ~= false
end

local function short(name)
  return (type(name) == "string" and name:match("^([^%-]+)") or ""):lower()
end

-- A post's key: its poster and its plain words.
function Share.Key(name, plain)
  if type(name) ~= "string" or type(plain) ~= "string" or plain == "" then
    return nil
  end
  return short(name) .. "\n" .. plain
end

local function recent(map, key, now)
  local at = key and map[key]
  return at ~= nil and (now or GetTime()) - at < Share.SAME_SECS
end

local function prune(now)
  for _, map in ipairs({ heardAt, passedAt }) do
    for key, at in pairs(map) do
      if now - at >= Share.SAME_SECS then
        map[key] = nil
      end
    end
  end
end

local function drop(why)
  counts.dropped[why] = (counts.dropped[why] or 0) + 1
  return nil, why
end

-- Whether a record is one to pass on: an offer, a service or a group post of a person, said,
-- yelled or in one of the game's channels, not secret, not junk, not itself passed on.
function Share.Passes(rec)
  if type(rec) ~= "table" or rec.shared or rec.secret or rec.junk then
    return false
  end
  if rec.stream ~= "market" and rec.stream ~= "lfg" then
    return false
  end
  if not Share.TYPES[rec.chatType] or not (rec.who and type(rec.who.name) == "string") then
    return false
  end
  if type(rec.body) ~= "string" or rec.body == "" or type(rec.plain) ~= "string" then
    return false
  end
  if rec.chatType == "CHANNEL" then
    local base = ns.Channels.Base(rec.channel)
    return base ~= nil and not ns.Channels.IsAddon(base) and ns.Channels.Kind(base) ~= nil
  end
  return true
end

local function payload(rec)
  local chan = rec.chatType == "CHANNEL" and ns.Channels.Base(rec.channel) or rec.chatType
  return {
    v = Share.VERSION,
    n = rec.who.name,
    b = rec.body,
    c = chan,
    z = Compat.ZoneName(),
    k = rec.stream == "lfg" and "l" or "m",
    t = rec.t, -- the age is reckoned when it goes out
  }
end

local function channelNumber()
  if not number then
    number = B.Compat.ChannelNumber(Share.CHANNEL)
  end
  return number
end

local pump
pump = function()
  if pumping or #queue == 0 or not on() then
    return
  end
  local now = GetTime()
  local wait = lastSent and (lastSent + Share.EVERY - now) or 0
  if wait > 0 then
    pumping = true
    C_Timer.After(wait, function()
      pumping = false
      pump()
    end)
    return
  end
  local p = table.remove(queue) -- the newest first: an old offer is worth the least
  local n = channelNumber()
  if not n then
    queue = {}
    return
  end
  p.a = math.max(0, time() - (p.t or time()))
  p.t = nil
  if B.Comm.Send(Share.KIND, p, "CHANNEL", n) then
    counts.sent = counts.sent + 1
  end
  lastSent = now
  if #queue > 0 then
    pump()
  end
end

-- A record stored (Chat.Record): an offer or a group post heard is passed on after a short wait,
-- unless another player passed it meanwhile.
function Share.OnRecord(rec)
  if not on() or not Share.Passes(rec) then
    return
  end
  local key = Share.Key(rec.who.name, rec.plain)
  if not key then
    return
  end
  local now = GetTime()
  prune(now)
  heardAt[key] = now
  counts.heard = counts.heard + 1
  if waiting[key] or recent(passedAt, key, now) then
    return
  end
  waiting[key] = true
  local p = payload(rec)
  local wait = Share.WAIT_MIN + math.random() * (Share.WAIT_MAX - Share.WAIT_MIN)
  C_Timer.After(wait, function()
    waiting[key] = nil
    if recent(passedAt, key) or not on() then
      return -- another player was first
    end
    passedAt[key] = GetTime()
    counts.passed = counts.passed + 1
    queue[#queue + 1] = p
    while #queue > Share.QUEUE do
      table.remove(queue, 1)
      drop("queue")
    end
    pump()
  end)
end

local function str(v, max)
  return type(v) == "string" and v ~= "" and #v <= max and v or nil
end

-- A post from another player of the suite: checked, limited, then a captured line like a heard one
-- (the spam rules, the store, Trade or LFG). -> true when taken, or nil and why not.
function Share.Take(value, sender, channel)
  if channel ~= "CHANNEL" or not on() then
    return drop("off")
  end
  if type(value) ~= "table" or value.v ~= Share.VERSION or type(sender) ~= "string" then
    return drop("shape")
  end
  local name, body = str(value.n, Share.NAME_MAX), str(value.b, Share.BODY_MAX)
  local chan, zone = str(value.c, 40), str(value.z, 80)
  local age = tonumber(value.a)
  if
    not (name and body and (value.k == "m" or value.k == "l") and age and age >= 0 and age <= Share.AGE_MAX)
  then
    return drop("shape")
  end
  local now = GetTime()
  local f = from[sender]
  if not f or now - f.at >= 60 then
    f = { at = now, n = 0 }
    from[sender] = f
  end
  f.n = f.n + 1
  if f.n > Share.FROM_MAX then
    return drop("rate")
  end
  local senders = mod.db.profile.spam and mod.db.profile.spam.senders or {}
  if senders[sender] or Compat.IsIgnored(name) or Compat.IsIgnored(Model.ShortName(name)) then
    return drop("blocked")
  end
  if value.k == "l" and age > Share.LFG_SECS then
    return drop("old")
  end
  if not name:find("-", 1, true) then
    local realm = sender:match("%-(.+)$") -- the poster's realm where they named none: the sender's
    if realm then
      name = name .. "-" .. realm
    end
  end
  local plain = Model.Strip(body):lower()
  local key = Share.Key(name, plain)
  prune(now)
  if recent(passedAt, key, now) then
    return drop("known") -- taken already, or passed on by us
  end
  passedAt[key] = now -- another player passed it: ours stays home
  if recent(heardAt, key, now) then
    return drop("known") -- heard directly: the direct line stands
  end
  local said = chan == "SAY" or chan == "YELL"
  local ct = said and chan or "CHANNEL"
  local line = {
    text = "[" .. (chan or "?") .. "] [" .. name .. "]: " .. body,
    at = time() - math.floor(age),
    chatType = ct,
    cat = Model.Category(ct),
    channel = not said and chan or nil,
    sender = name,
    msg = body,
    plain = plain,
    secret = false,
    own = false,
    shared = { by = sender, zone = zone },
  }
  line.public = Model.IsPublic(line)
  counts.taken = counts.taken + 1
  ns.Chat.Route(line)
  return true
end

-- Joins or leaves the channel as the switch says.
function Share.Apply()
  if on() then
    if not channelNumber() then
      number = B.Compat.JoinChannel(Share.CHANNEL) -- temporary, out of every chat window (Core)
    end
  else
    if number or B.Compat.ChannelNumber(Share.CHANNEL) then
      B.Compat.LeaveChannel(Share.CHANNEL)
    end
    number, queue = nil, {}
  end
  return number
end

-- What the feed did this session, counts only (/bchat share, the probe's X30).
function Share.Counts()
  local dropped = {}
  for k, v in pairs(counts.dropped) do
    dropped[k] = v
  end
  return {
    heard = counts.heard,
    passed = counts.passed,
    sent = counts.sent,
    taken = counts.taken,
    dropped = dropped,
    joined = number ~= nil,
    waiting = #queue,
  }
end

function Share.Attach(m)
  mod = m
  B.Comm.Register(m, Share.KIND, Share.Take, { public = true })
  C_Timer.After(Share.JOIN_DELAY, Share.Apply)
end

-- Tests only: forget the session's posts, waits and limits.
function Share.Reset()
  heardAt, passedAt, waiting, queue, from = {}, {}, {}, {}, {}
  lastSent, pumping, number = nil, false, nil
  counts = { heard = 0, passed = 0, sent = 0, taken = 0, dropped = {} }
end
