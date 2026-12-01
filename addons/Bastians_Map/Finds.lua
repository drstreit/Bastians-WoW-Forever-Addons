-- The account's finds (map.md "The game's quest areas and the account's finds"; owner, Forever
-- 29.11.2026: "these are the theoretical finds, not the ones I see with my profession talent. So I
-- propose we add these real finds to that layer"): every gathering node the account loots is kept
-- with where and how often (Core's loot happening); the resource layer draws those spawns larger
-- with the count, and a find the data lacks as a pin of its own.
local _, ns = ...
local B = Bastians
local L = ns.L
local Map = ns.Map

local Finds = { stats = { new = 0, merged = 0, skipped = 0 } }
ns.Finds = Finds

Finds.MERGE_YARDS = 15 -- a find this near a kept one of the same object counts there
Finds.MATCH_YARDS = 20 -- a data spawn this near a find is the found one
Finds.SAME_NODE_YARDS, Finds.SAME_NODE_SECONDS = 5, 60 -- one node's slots and tries count once
Finds.MAX = 5000 -- finds kept, the oldest by last time dropped
Finds.PIN = 20 -- px, a found node's pin (the others are 16)
Finds.PRIORITY = 56 -- ahead of every spawn (35), and named on the map (Pins.LABEL_PRIORITY 55)

local mod, watch
local lastNode -- { o, c, x, y, at }: the node looted last

local function list()
  local g = mod and mod.db and mod.db.global
  if not g then
    return nil
  end
  g.finds = g.finds or {}
  return g.finds
end

function Finds.List()
  return list() or {}
end

local function round(v)
  return math.floor(v * 10 + 0.5) / 10
end

-- Whether an object is a gathering node of the data (its poi role "gather" or "gather.<kind>").
function Finds.IsNode(ref)
  local poi = B:Entity(ref):Facet("poi")
  for _, role in ipairs(poi and poi.roles or {}) do
    if role == "gather" or string.sub(role, 1, 7) == "gather." then
      return true
    end
  end
  return false
end

-- A find of object `id` at (continent, wx, wy), server time `at`, into `finds` (pure on its
-- arguments): counted at the same object's nearest find within MERGE_YARDS (its place the running
-- mean), else a new one; beyond MAX the oldest by last time goes. -> "merged" or "new"
function Finds.Add(finds, id, continent, wx, wy, at)
  local best, bestD
  for _, f in ipairs(finds) do
    if f.o == id and f.c == continent then
      local d = (f.x - wx) ^ 2 + (f.y - wy) ^ 2
      if d <= Finds.MERGE_YARDS ^ 2 and (not bestD or d < bestD) then
        best, bestD = f, d
      end
    end
  end
  if best then
    local n = best.n + 1
    best.x, best.y = round(best.x + (wx - best.x) / n), round(best.y + (wy - best.y) / n)
    best.n, best.l = n, at
    return "merged"
  end
  finds[#finds + 1] = { o = id, c = continent, x = round(wx), y = round(wy), n = 1, f = at, l = at }
  if #finds > Finds.MAX then
    local oldest = 1
    for i, f in ipairs(finds) do
      if f.l < finds[oldest].l then
        oldest = i
      end
    end
    table.remove(finds, oldest)
  end
  return "new"
end

-- Core's loot happening, one per looted slot: a slot from a gathering node is a find where the
-- character stands (the node is within reach). Fishing is left out: the angler stands away from
-- the pool. The slots and tries of one node count once.
function Finds.OnLoot(_, payload)
  local ref = type(payload) == "table" and payload.from or nil
  local id = type(ref) == "string" and tonumber(string.match(ref, "^object:(%d+)$")) or nil
  if not id or payload.fishing then
    return
  end
  if not Finds.IsNode(ref) then
    Finds.stats.skipped = Finds.stats.skipped + 1
    return
  end
  local continent, wx, wy = B.Coords.Player()
  local finds = list()
  if not (continent and wx and wy and finds) then
    return -- an instance: no world position
  end
  local at = B.Compat.ServerTime()
  local last = lastNode
  if
    last
    and last.o == id
    and last.c == continent
    and (last.x - wx) ^ 2 + (last.y - wy) ^ 2 <= Finds.SAME_NODE_YARDS ^ 2
    and at - last.at <= Finds.SAME_NODE_SECONDS
  then
    last.at = at
    return
  end
  lastNode = { o = id, c = continent, x = wx, y = wy, at = at }
  local how = Finds.Add(finds, id, continent, wx, wy, at)
  Finds.stats[how] = Finds.stats[how] + 1
end

local function findLines(f, ago)
  return {
    { text = string.format(L["Gathered here by you: %d"], f.n), color = "good" },
    { text = string.format(L["Last gathered %s"], ago(f.l)) },
  }
end

-- The resource layer's pins with the account's finds (pure on its arguments): a spawn pin of the
-- same object within MATCH_YARDS of a find grows, moves ahead and gets the find's lines; a find in
-- view without such a spawn is a pin of its own. `look.icon(ref)`, `look.name(ref)` and
-- `look.ago(at)` give the node's icon, its name and the time's words.
function Finds.Merge(pins, finds, view, look)
  for _, f in ipairs(finds or {}) do
    if f.c == view.continent and f.x >= view.x1 and f.x <= view.x2 and f.y >= view.y1 and f.y <= view.y2 then
      local ref = "object:" .. f.o
      local best, bestD
      for _, p in ipairs(pins) do
        if p.ref == ref and p.wx and not p.found then
          local d = (p.wx - f.x) ^ 2 + (p.wy - f.y) ^ 2
          if d <= Finds.MATCH_YARDS ^ 2 and (not bestD or d < bestD) then
            best, bestD = p, d
          end
        end
      end
      local lines = findLines(f, look.ago)
      if best then
        best.found = f
        best.size, best.priority = Finds.PIN, Finds.PRIORITY
        local all = {}
        for _, line in ipairs(best.lines or {}) do
          all[#all + 1] = line
        end
        for _, line in ipairs(lines) do
          all[#all + 1] = line
        end
        best.lines = all
      else
        pins[#pins + 1] = {
          ref = ref,
          wx = f.x,
          wy = f.y,
          icon = look.icon(ref),
          label = look.name(ref),
          size = Finds.PIN,
          priority = Finds.PRIORITY,
          lines = lines,
          found = f,
        }
      end
    end
  end
  return pins
end

-- The node layer's pins with the account's finds (Layers.lua, the query of `map.nodes`).
function Finds.ForView(pins, view, icon)
  return Finds.Merge(pins, Finds.List(), view, {
    icon = function()
      return B.UI.IconTexture(icon)
    end,
    name = function(ref)
      return B:Entity(ref):Name()
    end,
    ago = function(at)
      return ns.Characters.Ago(at)
    end,
  })
end

table.insert(Map.onEnable, function(self)
  mod = self
  if not watch then
    watch = B.Facts.Watch(self, "loot", Finds.OnLoot) -- the loot events only while watched (Facts)
  end
end)

table.insert(Map.onDisable, function()
  if watch then
    B.Facts.Unwatch(watch)
    watch = nil
  end
  lastNode = nil
end)

ns.mod.Finds = Finds
