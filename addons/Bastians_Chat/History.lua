-- Bastian's Chat, the history (ADR 0094 §13, plan-chat-reboot.md §3 and CR2, chat.md "The history"):
-- what is kept across sessions in Bastians_Chat_History's saved variables, as plain lines, and the
-- rules that trim it. Pure: plain tables in, plain tables out; Chat.lua writes and reads the table.
-- The people (CR2) are kept here for ever: their conversations, moved once from Chat's own
-- `global.convos`, and their lines in other places (`said`).
local _, ns = ...

local History = {}
ns.History = History

History.SCHEMA = 1
History.PUBLIC_MAX = 10000 -- the newest public lines kept
History.DAYS = { raid = 60, party = 21, hits = 21 } --
History.TEXT_MAX = 600 -- characters of a line kept (a long text with its links is about 500)

local DAY = 86400
local GROUP =
  { PARTY = "party", PARTY_LEADER = "party", INSTANCE_CHAT = "party", INSTANCE_CHAT_LEADER = "party" }
local RAID = { RAID = "raid", RAID_LEADER = "raid", RAID_WARNING = "raid" }
local GUILD = { GUILD = true, OFFICER = true }
local PUBLIC = { CHANNEL = true, SAY = true, YELL = true, EMOTE = true, TEXT_EMOTE = true }

-- An empty history, or the saved one made whole (an older or a damaged table keeps what fits); a
-- packed file (History.Pack) is unpacked into the tables every reader takes.
function History.Ensure(db)
  db = type(db) == "table" and db or {}
  if db.__schema == History.PACKED then
    History.Unpack(db)
  end
  db.__schema = History.SCHEMA
  for _, key in ipairs({ "public", "raid", "party", "hits" }) do
    db[key] = type(db[key]) == "table" and db[key] or {}
  end
  db.guild = type(db.guild) == "table" and db.guild or {}
  db.people = type(db.people) == "table" and db.people or {}
  return db
end

-- ---------------------------------------------------------------------------------------------
-- The people (CR2): a record per person, by the conversation's key ("Name-Realm")
-- ---------------------------------------------------------------------------------------------

local function sameLine(a, b)
  return a.at == b.at and a.text == b.text and (a.out and true or false) == (b.out and true or false)
end

-- Two lists of lines as one, by time, a line in both once.
local function mergeLines(a, b)
  local all = {}
  for _, list in ipairs({ a or {}, b or {} }) do
    for _, l in ipairs(list) do
      if type(l) == "table" and type(l.at) == "number" then
        all[#all + 1] = l
      end
    end
  end
  table.sort(all, function(x, y)
    if x.at ~= y.at then
      return x.at < y.at
    end
    return (x.text or "") < (y.text or "")
  end)
  local out = {}
  for _, l in ipairs(all) do
    local prev = out[#out]
    if not (prev and sameLine(prev, l)) then
      out[#out + 1] = l
    end
  end
  return out
end

-- The conversations of Chat's own saved variables (`global.convos`) into the history's people,
-- once (plan-chat-reboot.md CR2 step 2): a person in both keeps every line once and what either
-- knew. -> how many conversations moved. The caller empties `convos` afterwards.
function History.MovePeople(db, convos)
  local moved = 0
  for key, c in pairs(type(convos) == "table" and convos or {}) do
    if type(key) == "string" and type(c) == "table" then
      local p = db.people[key]
      if not p then
        db.people[key] = c
      else
        p.lines = mergeLines(p.lines, c.lines)
        for field, v in pairs(c) do
          if p[field] == nil then
            p[field] = v
          end
        end
        p.unread = math.max(p.unread or 0, c.unread or 0)
        p.last = math.max(p.last or 0, c.last or 0)
        if p.last == 0 then
          p.last = nil
        end
      end
      moved = moved + 1
    end
  end
  return moved
end

-- Does a record hold anything (a line, a line elsewhere, a note, something done together)? A
-- conversation opened and never written in goes at the next start, as before.
function History.Holds(p)
  if type(p) ~= "table" then
    return false
  end
  return (type(p.lines) == "table" and #p.lines > 0)
    or (type(p.said) == "table" and #p.said > 0)
    or (type(p.note) == "string" and p.note ~= "")
    or type(p.together) == "table"
end

-- The people who hold nothing go. -> how many.
function History.KeepPeople(db)
  local gone = {}
  for key, p in pairs(db.people) do
    if not History.Holds(p) then
      gone[#gone + 1] = key
    end
  end
  for _, key in ipairs(gone) do
    db.people[key] = nil
  end
  return #gone
end

-- Where a record goes: "public", "guild", "raid", "party", or nil (a whisper stays with its
-- person, a game line with the session). A secret line and a Battle.net one are never kept.
function History.KindOf(rec)
  if type(rec) ~= "table" or rec.secret or rec.junk then
    return nil
  end
  local ct = rec.chatType
  if rec.who and rec.who.bn then
    return nil
  end
  if GUILD[ct] then
    return "guild"
  elseif RAID[ct] then
    return "raid"
  elseif GROUP[ct] then
    return "party"
  elseif PUBLIC[ct] then
    return "public"
  end
  return nil
end

-- A record as a kept line: { at, who, ct, place, text, k, hit }. `place` the board's place key
-- ("ch:Trade", "nearby", "guild", ...), `k` "m" for an offer or a service, "l" for a group post,
-- `hit` true when it names the player or a rule took it (kept 21 days at least).
function History.Line(rec, place, hit)
  if type(rec) ~= "table" or type(rec.body) ~= "string" or rec.body == "" then
    return nil
  end
  local text = rec.body
  if #text > History.TEXT_MAX then
    text = text:sub(1, History.TEXT_MAX)
  end
  return {
    at = rec.t,
    who = rec.who and rec.who.name or nil,
    ct = rec.chatType,
    place = place,
    text = text,
    k = rec.stream == "market" and "m" or rec.stream == "lfg" and "l" or nil,
    hit = hit and true or nil,
  }
end

-- Keeps a line in its list; a line that names the player or a rule hit is also kept 21 days
-- (`hits`). `guildName` files a guild line under its guild.
function History.Add(db, kind, line, guildName)
  if not (kind and line) then
    return false
  end
  if kind == "guild" then
    local name = type(guildName) == "string" and guildName ~= "" and guildName or "?"
    db.guild[name] = db.guild[name] or {}
    local list = db.guild[name]
    list[#list + 1] = line
  else
    local list = db[kind]
    list[#list + 1] = line
  end
  if line.hit and kind == "public" then
    db.hits[#db.hits + 1] = line
  end
  return true
end

local function dropOlder(list, before)
  local keep = {}
  for _, l in ipairs(list) do
    if type(l) == "table" and type(l.at) == "number" and l.at >= before then
      keep[#keep + 1] = l
    end
  end
  return keep
end

-- The rules (chat.md "The history"): public the newest PUBLIC_MAX, raid 60 days, party and the
-- hits 21 days, the guild for ever while the file stays under its limit (History.Guard). -> the
-- number of lines dropped.
function History.Keep(db, now)
  local dropped = 0
  local public = db.public
  if #public > History.PUBLIC_MAX then
    local cut = #public - History.PUBLIC_MAX
    local keep = {}
    for i = cut + 1, #public do
      keep[#keep + 1] = public[i]
    end
    db.public = keep
    dropped = dropped + cut
  end
  for kind, days in pairs(History.DAYS) do
    local before = #db[kind]
    db[kind] = dropOlder(db[kind], now - days * DAY)
    dropped = dropped + before - #db[kind]
  end
  return dropped + History.Guard(db, now) -- under the file's limit (History.Guard)
end

-- The kept lines one list holds (`kind`, a guild's for "guild") that `match(line)` takes, newest
-- first, older than `before` (a time; nil: all), at most `limit`.
function History.Lines(db, kinds, match, before, limit)
  local out = {}
  local lists = {}
  for _, kind in ipairs(kinds) do
    if kind == "guild" then
      for _, list in pairs(db.guild) do
        lists[#lists + 1] = list
      end
    elseif db[kind] then
      lists[#lists + 1] = db[kind]
    end
  end
  for _, list in ipairs(lists) do
    for i = #list, 1, -1 do
      local l = list[i]
      if type(l) == "table" and type(l.at) == "number" and (not before or l.at < before) and match(l) then
        out[#out + 1] = l
      end
    end
  end
  table.sort(out, function(a, b)
    return a.at > b.at
  end)
  if limit and #out > limit then
    for i = #out, limit + 1, -1 do
      out[i] = nil
    end
  end
  return out
end

-- Counts for Rules and the probe: lines per list, the guilds, the people and their lines.
function History.Counts(db)
  local guild = 0
  for _, list in pairs(db.guild) do
    guild = guild + #list
  end
  local people, said = 0, 0
  for _, p in pairs(db.people or {}) do
    if type(p) == "table" then
      people = people + 1
      said = said
        + #(type(p.lines) == "table" and p.lines or {})
        + #(type(p.said) == "table" and p.said or {})
    end
  end
  return {
    public = #db.public,
    raid = #db.raid,
    party = #db.party,
    hits = #db.hits,
    guild = guild,
    people = people,
    peopleLines = said,
  }
end

-- How many bytes the client's file of the history takes, about: the client writes a table's every
-- field on a line of its own (`["text"] = "...",` and its tabs), a list's item with `-- [n]`.
-- Measured 27.11.2026: 216 bytes a kept line with the people's records (plan-chat-reboot.md §8).
local FIELD = 11 -- `["` `"] = ` `,` and the line's end, beside the tabs of its depth
local ITEM = 10 -- a list item's `, -- [n]` and the line's end, beside the tabs and the number

local function sizeOf(v, depth)
  local t = type(v)
  if t == "string" then
    return #v + 2
  elseif t == "number" then
    return #tostring(v)
  elseif t == "boolean" then
    return v and 4 or 5
  elseif t ~= "table" then
    return 0
  end
  local n = 3 + depth -- the opening brace's line end, the closing brace and its tabs
  for k, item in pairs(v) do
    if type(k) == "number" then
      n = n + depth + 1 + ITEM + #tostring(k) + sizeOf(item, depth + 1)
    else
      n = n + depth + 1 + FIELD + #tostring(k) + sizeOf(item, depth + 1)
    end
  end
  return n
end

-- The file's size as the client writes it: the packed form (History.Pack).
function History.Size(db)
  return sizeOf(History.Pack(db), 0)
end

-- ---------------------------------------------------------------------------------------------
-- The file's form: a saved-variables
-- file is one Lua chunk, and Lua 5.1 reads at most 262,143 distinct constants in one (measured on
-- the mock: a file of 140,000 lines as tables was refused). So each line is written as one string
-- of its fields (about one constant a line, not two), unpacked at the next start into the tables
-- every reader takes; and a guard keeps the file under the limit, the oldest guild lines first,
-- never the people's.
-- ---------------------------------------------------------------------------------------------

History.PACKED = 2 -- the file's schema when its lines are packed
History.LIMIT = 262143 -- Lua 5.1's distinct constants in one chunk (MAXARG_Bx)
History.BUDGET = 250000 -- what the guard holds the file to: room for the keys and the records
History.PER_PERSON = 40 -- distinct values a person's record holds beside its lines, at most about
History.BESIDE = 500 -- the keys, the guilds' names and the rest

local SEP = "\t" -- a tab: no chat line carries one (a tab in a text becomes a space)
-- the fields of a packed line by its list, the text last (it may hold anything but a tab)
local FIELDS = {
  line = { "at", "who", "ct", "place", "k", "hit", "text" }, -- public, guild, raid, party, hits
  convo = { "at", "out", "text" }, -- a person's whispers
  said = { "at", "place", "text" }, -- a person's lines elsewhere
}
local NUMBERS = { at = true }
local FLAGS = { hit = true, out = true }
local PATTERNS = {}
for kind, fields in pairs(FIELDS) do
  PATTERNS[kind] = "^" .. string.rep("([^\t]*)\t", #fields - 1) .. "(.*)$"
end

-- One line as one string of its fields.
function History.PackLine(l, kind)
  local out = {}
  for i, field in ipairs(FIELDS[kind]) do
    local v = l[field]
    if FLAGS[field] then
      v = v and "1" or ""
    elseif v == nil then
      v = ""
    else
      v = tostring(v):gsub(SEP, " ")
    end
    out[i] = v
  end
  return table.concat(out, SEP)
end

-- A packed line back into its table; nil for a string that is no line of the kind.
function History.UnpackLine(s, kind)
  if type(s) ~= "string" then
    return type(s) == "table" and s or nil -- a line of the tables' form stays as it is
  end
  local values = { s:match(PATTERNS[kind]) }
  if #values == 0 then
    return nil
  end
  local l = {}
  for i, field in ipairs(FIELDS[kind]) do
    local v = values[i]
    if FLAGS[field] then
      l[field] = v == "1" or nil
    elseif NUMBERS[field] then
      l[field] = tonumber(v)
    elseif v ~= "" then
      l[field] = v
    end
  end
  if type(l.at) ~= "number" then
    return nil
  end
  return l
end

local function packList(list, kind, memo)
  local out = {}
  for _, l in ipairs(type(list) == "table" and list or {}) do
    if type(l) == "table" then
      local s = memo and memo[l] or History.PackLine(l, kind)
      if memo then
        memo[l] = s
      end
      out[#out + 1] = s
    end
  end
  return out
end

local function unpackList(list, kind, memo)
  local out = {}
  for _, s in ipairs(type(list) == "table" and list or {}) do
    local l = memo and type(s) == "string" and memo[s] or History.UnpackLine(s, kind)
    if l then
      if memo and type(s) == "string" then
        memo[s] = l
      end
      out[#out + 1] = l
    end
  end
  return out
end

-- The history as the file holds it: a copy with every line packed, the records' other fields as
-- they are (the tables in memory stay untouched).
function History.Pack(db)
  local memo = {} -- a public line also in `hits` is one string
  local out = { __schema = History.PACKED, cut = db.cut }
  for _, key in ipairs({ "public", "hits", "raid", "party" }) do
    out[key] = packList(db[key], "line", memo)
  end
  out.guild = {}
  for name, list in pairs(db.guild or {}) do
    out.guild[name] = packList(list, "line", memo)
  end
  out.people = {}
  for key, p in pairs(db.people or {}) do
    if type(p) == "table" then
      local copy = {}
      for field, v in pairs(p) do
        copy[field] = v
      end
      copy.lines = packList(p.lines, "convo")
      if type(p.said) == "table" then
        copy.said = packList(p.said, "said")
      end
      out.people[key] = copy
    end
  end
  return out
end

-- A packed file's lines back into tables, in place.
function History.Unpack(db)
  local memo = {} -- the same string in public and hits is one table again
  for _, key in ipairs({ "public", "hits", "raid", "party" }) do
    db[key] = unpackList(db[key], "line", memo)
  end
  local guild = {}
  for name, list in pairs(type(db.guild) == "table" and db.guild or {}) do
    guild[name] = unpackList(list, "line", memo)
  end
  db.guild = guild
  for _, p in pairs(type(db.people) == "table" and db.people or {}) do
    if type(p) == "table" then
      p.lines = unpackList(p.lines, "convo")
      if type(p.said) == "table" then
        p.said = unpackList(p.said, "said")
      end
    end
  end
  db.__schema = History.SCHEMA
  return db
end

-- About how many distinct constants the packed file holds, never fewer: a line each, a record's
-- other fields, the rest.
function History.Constants(db)
  local n, people = History.BESIDE, 0
  for _, key in ipairs({ "public", "raid", "party", "hits" }) do
    n = n + #db[key] -- a hit still in the public lines is the same string: counted twice, safely
  end
  for _, list in pairs(db.guild) do
    n = n + #list
  end
  for _, p in pairs(db.people) do
    if type(p) == "table" then
      people = people + 1
      n = n + #(type(p.lines) == "table" and p.lines or {}) + #(type(p.said) == "table" and p.said or {})
    end
  end
  return n + people * History.PER_PERSON
end

-- The guard (option 3): while the file would hold more than BUDGET, the oldest guild lines go,
-- across every guild; never a person's line. `db.cut` keeps how many went and when the last did.
-- -> how many went, and true when the file is still over (the people alone fill it).
function History.Guard(db, now)
  local over = History.Constants(db) - History.BUDGET
  if over <= 0 then
    return 0, false
  end
  local all = {}
  for name, list in pairs(db.guild) do
    for i, l in ipairs(list) do
      all[#all + 1] = { name = name, i = i, at = type(l) == "table" and l.at or 0 }
    end
  end
  table.sort(all, function(a, b)
    if a.at ~= b.at then
      return a.at < b.at
    end
    if a.name ~= b.name then
      return a.name < b.name
    end
    return a.i < b.i
  end)
  local drop = {}
  local n = math.min(over, #all)
  for k = 1, n do
    drop[all[k].name] = drop[all[k].name] or {}
    drop[all[k].name][all[k].i] = true
  end
  for name, gone in pairs(drop) do
    local keep = {}
    for i, l in ipairs(db.guild[name]) do
      if not gone[i] then
        keep[#keep + 1] = l
      end
    end
    db.guild[name] = keep
  end
  if n > 0 then
    local cut = type(db.cut) == "table" and db.cut or { n = 0 }
    cut.n = (cut.n or 0) + n
    cut.at = now
    db.cut = cut
  end
  return n, History.Constants(db) > History.BUDGET
end
