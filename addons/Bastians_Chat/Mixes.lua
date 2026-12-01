-- Bastian's Chat, what the player does to the board's tiles (ADR 0094, plan-chat-reboot.md CR6;
-- chat.md "The board", "Views and lines"): a view of several tiles, the mixes kept as tiles of
-- their own, a tile muted for a while, a tile moved among its kind. Pure: plain tables in and out,
-- no WoW API (the clock is given).
local _, ns = ...

local Mixes = {}
ns.Mixes = Mixes

Mixes.MAX = 12 -- mixes kept as tiles
Mixes.MAX_PLACES = 8 -- tiles in one view
Mixes.NAME_MAX = 24 -- a mix's name in characters
Mixes.MORNING = 6 -- "until tomorrow" ends at the next six o'clock

-- A tile into a view's tiles, or out of them: a new list (the order they were added in) and
-- whether the tile is in it now. A view of Mixes.MAX_PLACES tiles takes no more: nil.
function Mixes.Toggle(keys, id, max)
  local out, had = {}, false
  for _, key in ipairs(keys or {}) do
    if key == id then
      had = true
    else
      out[#out + 1] = key
    end
  end
  if had then
    return out, false
  end
  if #out >= (max or Mixes.MAX_PLACES) then
    return nil, false
  end
  out[#out + 1] = id
  return out, true
end

-- Two views of the same tiles, in any order?
function Mixes.Same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then
    return false
  end
  local set = {}
  for _, key in ipairs(a) do
    set[key] = true
  end
  for _, key in ipairs(b) do
    if not set[key] then
      return false
    end
  end
  return true
end

-- The first `n` characters of a UTF-8 text (never half a character), and how many it has.
local function cut(text, n)
  local count, i = 0, 1
  while i <= #text do
    local byte = text:byte(i)
    local len = byte >= 240 and 4 or byte >= 224 and 3 or byte >= 192 and 2 or 1
    if n and count + 1 > n then
      return text:sub(1, i - 1), count
    end
    count = count + 1
    i = i + len
  end
  return text, count
end

-- A name as it is kept: no tab or line break, no space at its ends, Mixes.NAME_MAX characters at
-- most; nil for an empty one.
function Mixes.CleanName(text)
  if type(text) ~= "string" then
    return nil
  end
  text = text:gsub("[%c|]", " "):gsub("^ +", ""):gsub(" +$", "")
  if text == "" then
    return nil
  end
  return (cut(text, Mixes.NAME_MAX):gsub(" +$", ""))
end

-- The name a mix is offered: its tiles' names ("Group + Guild"), as many as the name holds,
-- the others counted ("Group + Guild + 3").
function Mixes.Name(labels)
  labels = labels or {}
  local name = ""
  for i, label in ipairs(labels) do
    local with = i == 1 and label or (name .. " + " .. label)
    local rest = #labels - i
    local _, chars = cut(with .. (rest > 0 and (" + " .. rest) or ""))
    if i > 1 and chars > Mixes.NAME_MAX then
      return Mixes.CleanName(name .. " + " .. (rest + 1))
    end
    name = with
  end
  return Mixes.CleanName(name)
end

-- The saved list made sound: { { id, name, places = { tile id, ... } }, ... }, each id a number
-- given once, a name, two tiles at least; the rest goes.
function Mixes.Clean(list)
  local out, seen = {}, {}
  for _, mix in ipairs(type(list) == "table" and list or {}) do
    if type(mix) == "table" and type(mix.id) == "number" and not seen[mix.id] then
      local places, has = {}, {}
      for _, key in ipairs(type(mix.places) == "table" and mix.places or {}) do
        if type(key) == "string" and not has[key] and #places < Mixes.MAX_PLACES then
          has[key] = true
          places[#places + 1] = key
        end
      end
      local name = Mixes.CleanName(mix.name)
      if name and #places >= 2 and #out < Mixes.MAX then
        seen[mix.id] = true
        out[#out + 1] = { id = mix.id, name = name, places = places }
      end
    end
  end
  return out
end

function Mixes.Find(list, id)
  for i, mix in ipairs(list or {}) do
    if mix.id == id then
      return mix, i
    end
  end
  return nil
end

-- The saved mix of the same tiles, or nil.
function Mixes.Of(list, keys)
  for _, mix in ipairs(list or {}) do
    if Mixes.Same(mix.places, keys) then
      return mix
    end
  end
  return nil
end

-- A mix kept: -> the mix, or nil (no name, fewer than two tiles, Mixes.MAX kept already). Its id
-- is one above the highest ever given in this list.
function Mixes.Add(list, name, places)
  name = Mixes.CleanName(name)
  if not name or type(places) ~= "table" or #places < 2 or #list >= Mixes.MAX then
    return nil
  end
  local id = 0
  for _, mix in ipairs(list) do
    id = math.max(id, mix.id)
  end
  local mix = { id = id + 1, name = name, places = {} }
  for i, key in ipairs(places) do
    if i <= Mixes.MAX_PLACES then
      mix.places[i] = key
    end
  end
  list[#list + 1] = mix
  return mix
end

function Mixes.Rename(list, id, name)
  local mix = Mixes.Find(list, id)
  name = Mixes.CleanName(name)
  if not mix or not name then
    return false
  end
  mix.name = name
  return true
end

function Mixes.Delete(list, id)
  local _, i = Mixes.Find(list, id)
  if not i then
    return false
  end
  table.remove(list, i)
  return true
end

-- `id` one place to the left (dir -1) or the right (1) in `list`, past the entries `among` does
-- not hold (a channel that has no tile now keeps its place in the order). `idOf` reads an entry's
-- id (default: the entry itself). -> whether it moved.
function Mixes.Move(list, id, dir, among, idOf)
  idOf = idOf or function(entry)
    return entry
  end
  local at
  for i, entry in ipairs(list) do
    if idOf(entry) == id then
      at = i
      break
    end
  end
  if not at then
    return false
  end
  local to = at + dir
  while list[to] ~= nil and among and not among[idOf(list[to])] do
    to = to + dir
  end
  if list[to] == nil then
    return false
  end
  list[at], list[to] = list[to], list[at]
  return true
end

-- Can `id` move that way (the tile menu offers only what does something)?
function Mixes.CanMove(list, id, dir, among, idOf)
  local copy = {}
  for i, entry in ipairs(list) do
    copy[i] = entry
  end
  return Mixes.Move(copy, id, dir, among, idOf)
end

-- `items` in the order `order` names their ids in; an item it does not name keeps its place
-- after them, in the order it came. -> a new list.
function Mixes.Ordered(items, order, idOf)
  local rank = {}
  for i, id in ipairs(type(order) == "table" and order or {}) do
    rank[id] = rank[id] or i
  end
  local out = {}
  for i, item in ipairs(items) do
    out[i] = { item = item, rank = rank[idOf(item)] or (1e6 + i) }
  end
  table.sort(out, function(a, b)
    return a.rank < b.rank
  end)
  for i, entry in ipairs(out) do
    out[i] = entry.item
  end
  return out
end

-- When a mute ends: "hour" an hour from `now`, "tomorrow" the next six o'clock of the player's
-- clock (at two at night that is the same morning). `clock`: date and time (the game's own).
function Mixes.Until(now, how, clock)
  if how == "hour" then
    return now + 3600
  end
  local d = clock.date("*t", now)
  local morning = clock.time({ year = d.year, month = d.month, day = d.day, hour = Mixes.MORNING })
  if morning <= now then
    morning = clock.time({ year = d.year, month = d.month, day = d.day + 1, hour = Mixes.MORNING })
  end
  return morning
end

-- The mute a tile is under: when it ends, or nil (none, or over). muted = { [tile id] = when }.
function Mixes.Muted(muted, id, now)
  local till = type(muted) == "table" and muted[id] or nil
  if type(till) ~= "number" or till <= now then
    return nil
  end
  return till
end
