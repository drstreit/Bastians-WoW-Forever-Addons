-- Quest views (quests.md): Zone, Active, All quests and Chains as row trees. Pure over Logic, State
-- and Rows: every builder takes plain values and returns rows plus counts, so the tests run them
-- without the window. Ported from AHSyncGuide Tab_Zone.lua and Tab_Active.lua.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local Logic, State, R, Rec = ns.Logic, ns.State, ns.Rows, ns.Recommend
local C = R.COLOR -- the theme's text codes, read at use (ST3)

local V = {}
ns.Views = V

V.TITLES = {
  turnin = "Hand in",
  active = "In progress",
  available = "Take",
  soon = "Soon",
  onward = "Onward",
  blocked = "Prerequisite elsewhere",
  done = "Done",
}
V.ORDER = { "turnin", "active", "available", "soon", "onward", "blocked", "done" }

local CATEGORIES = {
  { "chain", "Chains" },
  { "group", "Group and dungeon" },
  { "class", "Class" },
  { "profession", "Profession" },
  { "single", "Single quests" },
}

-- ---------------------------------------------------------------------------------------------
-- Zone view
-- ---------------------------------------------------------------------------------------------

-- "Take" split into chains, group, class, profession and single quests, each a folded category.
local function availableRows(view, state, map, px, py)
  local avail = {}
  for _, g in ipairs(view.available) do
    for _, qid in ipairs(g.quests) do
      avail[#avail + 1] = qid
    end
  end
  local by = { chain = {}, group = {}, class = {}, profession = {}, single = {} }
  local chains, chainOrder = {}, {}
  for _, qid in ipairs(avail) do
    local cat = Logic.category(qid, state)
    if cat == "single" and Logic.isGroup(Logic.quest(qid)) then
      cat = "group"
    end
    if cat == "chain" then
      local ch = Logic.chain(qid, state)
      if not chains[ch.id] then
        chains[ch.id] = ch
        chainOrder[#chainOrder + 1] = ch
      end
    else
      table.insert(by[cat], qid)
    end
  end
  table.sort(chainOrder, function(a, b)
    local la = Logic.quest(a.quests[1]).level or 0
    local lb = Logic.quest(b.quests[1]).level or 0
    if la ~= lb then
      return la < lb
    end
    return a.id < b.id
  end)
  local cats = {}
  for _, c in ipairs(CATEGORIES) do
    local key, title = c[1], c[2]
    local children, n
    if key == "chain" then
      children = {}
      for _, ch in ipairs(chainOrder) do
        children[#children + 1] = R.chain(ch, state, map)
      end
      n = #chainOrder
    else
      children = R.groups(Logic.group(by[key], map, "start", px, py), state, map, key, "start")
      n = #by[key]
    end
    if n > 0 then
      cats[#cats + 1] = {
        id = "c:" .. key,
        text = C.grey .. L[title] .. "  " .. n .. "|r",
        children = children,
      }
    end
  end
  return cats, #avail
end

local function blockedRows(blocked, state, map)
  local out = {}
  for _, b in ipairs(blocked) do
    local first = b.missing[1]
    local fq = Logic.quest(first)
    local fm = fq and Logic.startMap(fq)
    local extra = "  " .. C.grey .. L["first"] .. ":|r " .. R.questName(first)
    if fm then
      extra = extra .. C.grey .. " (" .. R.zoneName(fm) .. ")|r"
    end
    local row = R.quest(b.qid, state, { status = "prereq", map = map, extra = extra })
    row.missing = b.missing
    out[#out + 1] = row
  end
  return out
end

local function onwardRows(onward, onZone)
  local out = {}
  for _, o in ipairs(onward) do
    local lead = o.n == 1 and L["quest leads there"] or L["quests lead there"]
    local text = C.orange .. "> |r" .. C.white .. (o.name or R.zoneName(o.map)) .. "|r  " .. C.grey
    local band = R.band(o)
    if band ~= "" then
      text = text .. band .. " - "
    end
    text = text .. o.n .. " " .. lead .. "|r"
    out[#out + 1] = R.zone(o.map, text, onZone)
  end
  return out
end

-- The zone view for `map`: sections in V.ORDER, each with a count; px, py are the player's map
-- fractions when the player is on that map. opts: { showDone, onZone(map), progressOf(qid) }.
-- Returns rows, counts (section key -> number), view (the Logic result).
function V.zone(map, state, px, py, opts)
  opts = opts or {}
  if not map then
    return { R.note("note:nomap", L["No zone: the map position is unknown here."]) }, {}
  end
  if not Logic.knows(map) then
    return { R.note("note:unknown", L["No quest data for this zone."]) }, {}
  end
  local view = Logic.zoneView(map, state, px, py)
  local onward = Logic.onward(map, state)
  local roots, counts = {}, {}
  local T = V.TITLES

  counts.turnin = view.counts.turnin
  if counts.turnin > 0 then
    local rows = R.groups(view.turnin, state, map, "turnin", "turnin")
    roots[#roots + 1] = R.section("turnin", L[T.turnin], counts.turnin, rows)
  end
  counts.active = view.counts.active
  if counts.active > 0 then
    local rows = R.groups(view.active, state, map, "active", "turnin")
    for _, g in ipairs(rows) do
      for _, row in ipairs(g.children or {}) do
        local progress = opts.progressOf and opts.progressOf(row.qid)
        if progress and progress ~= "" then
          row.text = row.text .. "  " .. C.grey .. progress .. " " .. L["objectives"] .. "|r"
        end
      end
    end
    roots[#roots + 1] = R.section("active", L[T.active], counts.active, rows)
  end
  local cats, nAvail = availableRows(view, state, map, px, py)
  counts.available = nAvail
  if nAvail > 0 then
    roots[#roots + 1] = R.section("available", L[T.available], nAvail, cats)
  end
  counts.soon = view.counts.soon
  if counts.soon > 0 then
    local rows = R.groups(view.soon, state, map, "soon", "start")
    local suffix = " (" .. L["up to level"] .. " " .. (state.level + Logic.SOON) .. ")"
    roots[#roots + 1] = R.section("soon", L[T.soon], counts.soon, rows, suffix)
  end
  counts.onward = #onward
  if #onward > 0 then
    roots[#roots + 1] = R.section("onward", L[T.onward], #onward, onwardRows(onward, opts.onZone))
  end
  counts.blocked = view.counts.blocked
  if counts.blocked > 0 then
    local rows = blockedRows(view.blocked, state, map)
    roots[#roots + 1] = R.section("blocked", L[T.blocked], counts.blocked, rows)
  end
  counts.done = view.counts.done or 0
  if opts.showDone and counts.done > 0 then
    local rows = R.groups(view.done, state, map, "done", "start")
    roots[#roots + 1] = R.section("done", L[T.done], counts.done, rows)
  end
  if counts.turnin + counts.active + counts.available + counts.soon == 0 then
    table.insert(roots, 1, R.note("note:none", L["No quests (left) here for this character."]))
  end
  return roots, counts, view
end

-- The summary line under the zone toolbar.
function V.zoneSummary(counts)
  local parts = { (counts.available or 0) .. " " .. L["to take"] }
  if (counts.turnin or 0) > 0 then
    parts[#parts + 1] = counts.turnin .. " " .. L["to hand in"]
  end
  if (counts.active or 0) > 0 then
    parts[#parts + 1] = counts.active .. " " .. L["in progress"]
  end
  if (counts.soon or 0) > 0 then
    parts[#parts + 1] = counts.soon .. " " .. L["soon"]
  end
  return table.concat(parts, " - ")
end

-- ---------------------------------------------------------------------------------------------
-- Active view: the quest log, sorted by what to do on the viewed map
-- ---------------------------------------------------------------------------------------------

-- Where a log entry sends the player now (ADR 0069, quests.md "Where a quest sends you"): the
-- nearest place of the quest's open steps, as Core derives its Locations() from the facet
-- `steps`: on the viewed map before any other, else the nearest by straight line, else the
-- lowest map id. The same place the Map, Route and the distance read. Sets map, x, y, target
-- ("turnin" or "objective"), src ("client" for the client's own place) and d. No place: map nil.
local function placeEntry(row, e, map, px, py)
  local yards = px
    and function(toMap, toX, toY)
      return ns.Window.Yards(map, px, py, toMap, toX, toY)
    end
  local where = { map = map, x = px, y = py, yards = yards or nil }
  local p, d = Logic.NearestPlace(B:Entity("quest:" .. e.questID):Locations(), where)
  row.map, row.x, row.y = p and p.map or nil, p and p.x or nil, p and p.y or nil
  row.src = p and p.src == "client" and "client" or nil
  if p then
    row.target = p.kind == "turnin" and "turnin" or "objective"
  else
    row.target = e.isComplete and "turnin" or "objective"
  end
  row.d = (p and p.map == map) and d or math.huge
end

-- Where a log quest sends the player now: { map, x, y, target, src, d }, as on its row.
function V.PlaceOf(e, map, px, py)
  local place = {}
  placeEntry(place, e, map, px, py)
  return place
end

-- One quest of the log as two lines (ADR 0053): its name, then the one thing to know (R.nextStep).
-- What else there is lives on the sheet. opts: { questItem(entry) -> { itemID, icon, link } or nil,
-- onOpen(questID) (a left click), sectioned (the row stands under the view's headings: a done
-- quest's line is who takes it) }.
function V.activeRow(e, state, map, px, py, opts)
  opts = opts or {}
  local q = Logic.quest(e.questID)
  local row = R.quest(e.questID, state, {
    status = e.isComplete and "complete" or "log",
    title = e.title,
    map = map,
    where = e.isComplete and "turnin" or "start",
  })
  row.id = "a:" .. e.questID
  row.entry = e
  row.block = true -- the row lights as one under the mouse
  placeEntry(row, e, map, px, py)
  local level = (q and q.level) or e.level
  local title = R.levelColor(level, state.level)
    .. (level and ("[" .. level .. "] ") or "")
    .. (e.title or R.questName(e.questID))
    .. "|r"
  local step, more = R.nextStep(e, q, map, opts.sectioned)
  row.title, row.meta, row.metaMore = title, step, more
  row.text = title .. "  " .. step .. (more and more[1] and ("  " .. table.concat(more, "  ")) or "")
  row.icon = B.UI.IconTexture(e.isComplete and "done" or "questActive")
  row.worth, row.value, row.valueKind = false, nil, nil -- the worth stands on the sheet
  if opts.onOpen then
    row.onClick = function()
      opts.onOpen(e.questID)
    end
  end
  local item = opts.questItem and opts.questItem(e)
  if item then
    row.useItem, row.itemIcon = item.itemID, item.icon -- for the secure bar beside the frame
  end
  return row
end

-- The active view for the viewed map. Returns rows and a summary table { log, here, goals, hidden }.
-- opts (besides activeRow's): hideDone = true leaves out the complete quests (ready to hand in),
-- trackedOnly = true only keeps the quests on the objective tracker (isTracked(qid), State's by
-- default); the tracker's filters. The hidden count goes to the summary.
function V.active(map, px, py, opts)
  opts = opts or {}
  if opts.sectioned == nil then
    opts.sectioned = true -- the view's own headings; a host that drops them says `false`
  end
  local state = State.ForLogic()
  local isTracked = opts.isTracked or State.IsTracked
  local here, goals, doneElsewhere, doneUnknown = {}, {}, {}, {}
  local byZone, zoneOrder = {}, {}
  local hidden = 0
  for _, qid in ipairs(State.order) do
    local e = State.log[qid]
    if (opts.hideDone and e.isComplete) or (opts.trackedOnly and not isTracked(qid)) then
      hidden = hidden + 1
    else
      local row = V.activeRow(e, state, map, px, py, opts)
      if e.isComplete and row.map == map then
        here[#here + 1] = row
      elseif e.isComplete and row.map == nil then
        doneUnknown[#doneUnknown + 1] = row -- no data for the hand-in: say so, never "elsewhere"
      elseif e.isComplete then
        doneElsewhere[#doneElsewhere + 1] = row
      elseif row.map == map then
        goals[#goals + 1] = row -- objective spots here, or the hand-in here when no spot is known
      else
        local m = row.map or 0
        local z = byZone[m]
        if not z then
          local name = m ~= 0 and R.zoneName(m) or L["Unknown place"]
          z = {
            id = "az:" .. m,
            ref = m ~= 0 and ("zone:" .. m) or nil,
            text = C.grey .. name .. "|r",
            children = {},
            group = true, -- a click folds the group
          }
          byZone[m] = z
          zoneOrder[#zoneOrder + 1] = z
        end
        z.children[#z.children + 1] = row
      end
    end
  end
  local function byDistance(list)
    table.sort(list, function(a, b)
      if a.d ~= b.d then
        return a.d < b.d
      end
      return (a.entry.title or "") < (b.entry.title or "")
    end)
  end
  byDistance(here)
  byDistance(goals)
  local roots = {}
  if #here > 0 then
    roots[#roots + 1] = R.section("a_turnin", L["Hand in, this zone"], #here, here)
  end
  if #goals > 0 then
    roots[#roots + 1] = R.section("a_goals", L["In progress"], #goals, goals)
  end
  if #zoneOrder > 0 then
    local n = 0
    for _, z in ipairs(zoneOrder) do
      n = n + #z.children
      z.text = z.text .. "  " .. C.grey .. #z.children .. "|r"
    end
    roots[#roots + 1] = R.section("a_elsewhere", L["Elsewhere"], n, zoneOrder)
  end
  if #doneElsewhere > 0 then
    roots[#roots + 1] = R.section("a_done", L["Hand in, elsewhere"], #doneElsewhere, doneElsewhere)
  end
  if #doneUnknown > 0 then
    roots[#roots + 1] = R.section("a_unknown", L["Complete, place unknown"], #doneUnknown, doneUnknown)
  end
  if State.count == 0 then
    roots[#roots + 1] = R.note("a_note", L["The quest log is empty."])
  elseif hidden == State.count then
    local why = opts.trackedOnly and L["No tracked quest: track one from its row, or switch Tracked off."]
      or L["Every quest in the log is complete and hidden: switch Hide done off."]
    roots[#roots + 1] = R.note("a_note", why)
  end
  return roots, { log = State.count, here = #here, goals = #goals, hidden = hidden }
end

-- The Tales section of My quests (quests.md "Tales in the tracker"): the library service's open
-- leads, { { tale, title, id, text } }, one row each; onOpen(tale) opens that tale's journal. Nil
-- without a lead.
function V.tales(leads, onOpen)
  if not (leads and #leads > 0) then
    return nil
  end
  local rows = {}
  for _, ld in ipairs(leads) do
    local head = C.white .. (ld.text or "") .. "|r"
    local meta = C.grey .. (ld.title or ld.tale) .. "|r"
    rows[#rows + 1] = {
      id = "lead:" .. ld.tale .. ":" .. ld.id,
      text = head .. "  " .. meta,
      title = head, -- a two-line host draws the tale's title under the lead (R2)
      meta = meta,
      onClick = function()
        onOpen(ld.tale)
      end,
      tooltip = function(tip)
        S.TipLine(tip, ld.title or ld.tale, "tipGold")
        S.TipLine(tip, L["Click: open the journal"], "tipDim")
      end,
    }
  end
  return R.section("a_tales", L["Tales"], #rows, rows)
end

function V.activeSummary(s)
  local text = s.log
    .. " "
    .. L["in the log"]
    .. " - "
    .. s.here
    .. " "
    .. L["to hand in"]
    .. " - "
    .. s.goals
    .. " "
    .. L["objectives here"]
  if s.hidden and s.hidden > 0 then
    text = text .. " - " .. s.hidden .. " " .. L["hidden"]
  end
  return text
end

-- ---------------------------------------------------------------------------------------------
-- All quests: every quest the data knows, by zone, with status, type and level filters
-- ---------------------------------------------------------------------------------------------

V.STATUS = { "available", "log", "done", "soon", "later", "blocked", "inactive", "never" }
V.STATUS_LABEL = {
  available = "Available",
  log = "In log",
  done = "Done",
  soon = "Soon",
  later = "Later",
  blocked = "Blocked",
  inactive = "Not offered now",
  never = "Not for this character",
}
V.KINDS = {
  "any",
  "Group",
  "Dungeon",
  "Raid",
  "Class",
  "Profession",
  "Forever",
  "Holiday",
  "Repeatable",
  "PvP",
  "Escort",
}
V.BANDS = { "any", "1-10", "11-20", "21-30", "31-40", "41-50", "51-60" }

-- Logic status -> chip key.
function V.statusKey(st, q, state)
  if st == "available" or st == "log" or st == "done" or st == "inactive" then
    return st
  elseif st == "level" then
    if (q.minLevel or 0) - state.level <= Logic.SOON then
      return "soon"
    end
    return "later"
  elseif st == "prereq" or st == "skill" or st == "rep" then
    return "blocked"
  end
  return "never"
end

local function hasKind(q, kind)
  if kind == "any" or kind == nil then
    return true
  elseif kind == "Group" then
    return q.qtype == 1
  elseif kind == "Dungeon" then
    return q.qtype == 81 or Logic.hasFlag(q, "instance")
  elseif kind == "Raid" then
    return q.qtype == 62
  elseif kind == "PvP" then
    return q.qtype == 41
  elseif kind == "Escort" then
    return q.qtype == 84
  elseif kind == "Class" then
    return (q.classes and q.classes > 0) or Logic.hasFlag(q, "class")
  elseif kind == "Profession" then
    return q.skill ~= nil or Logic.hasFlag(q, "profession")
  elseif kind == "Forever" then
    return q.foreverOnly == true
  elseif kind == "Holiday" then
    return q.holiday ~= nil
  elseif kind == "Repeatable" then
    return Logic.hasFlag(q, "repeatable")
  end
  return true
end

-- The kinds of a quest (V.KINDS without "any"), "Normal" for none: the Quests list's Type facet.
function V.KindsOf(q)
  local out = {}
  for _, kind in ipairs(V.KINDS) do
    if kind ~= "any" and hasKind(q, kind) then
      out[#out + 1] = kind
    end
  end
  if #out == 0 then
    return "Normal"
  end
  return #out == 1 and out[1] or out
end

local function inBand(q, band)
  if band == "any" or band == nil then
    return true
  end
  local lo, hi = string.match(band, "^(%d+)%-(%d+)$")
  lo, hi = tonumber(lo), tonumber(hi)
  local level = q.level
  return level ~= nil and level >= lo and level <= hi
end

-- filter = { status (chip key or nil), kind (V.KINDS entry), band (V.BANDS entry) }. `yield` is
-- called every 100 quests (Jobs), `textOf(qid)` adds quest text to the search string when given.
-- Returns rows (zone sections in level order, folded), counts per status key, total shown.
function V.all(state, filter, yield, textOf)
  filter = filter or {}
  local byZone, order = {}, {}
  local counts, shown, n = {}, 0, 0
  for _, qid in ipairs(Logic.allQuestIDs()) do
    n = n + 1
    if yield and n % 100 == 0 then
      yield()
    end
    local q = Logic.quest(qid)
    local st = Logic.status(qid, state)
    local key = V.statusKey(st, q, state)
    counts[key] = (counts[key] or 0) + 1
    if
      (filter.status == nil or filter.status == key)
      and hasKind(q, filter.kind)
      and inBand(q, filter.band)
    then
      shown = shown + 1
      local m = Logic.startMap(q) or 0
      local z = byZone[m]
      if not z then
        z = { map = m, children = {} }
        byZone[m] = z
        order[#order + 1] = z
      end
      local row = R.quest(qid, state, { status = st, map = m })
      if textOf then
        local text = textOf(qid)
        if text then
          row.search = string.lower(R.questName(qid) .. " " .. text)
        end
      end
      z.children[#z.children + 1] = row
    end
  end
  for _, z in ipairs(order) do
    local info = z.map ~= 0 and Logic.zoneInfo(z.map) or nil
    z.med = info and info.med or 999
    z.name = z.map ~= 0 and R.zoneName(z.map) or L["Unknown zone"]
    z.band = R.band(info)
  end
  table.sort(order, function(a, b)
    if a.med ~= b.med then
      return a.med < b.med
    end
    return a.map < b.map
  end)
  local roots = {}
  for _, z in ipairs(order) do
    local suffix = z.band ~= "" and ("  " .. z.band) or ""
    local section = R.section("all:" .. z.map, z.name, #z.children, z.children, suffix)
    section.collapsed = true
    section.ref = z.map ~= 0 and ("zone:" .. z.map) or nil
    roots[#roots + 1] = section
  end
  if #roots == 0 then
    roots[1] = R.note("note:none", L["No quests match the filter."])
  end
  return roots, counts, shown
end

-- Chips for the status facet with counts.
function V.statusChips(counts)
  local chips = {}
  for _, key in ipairs(V.STATUS) do
    if (counts[key] or 0) > 0 then
      chips[#chips + 1] = { key = key, label = L[V.STATUS_LABEL[key]], count = counts[key] }
    end
  end
  return chips
end

-- ---------------------------------------------------------------------------------------------
-- Here: the ranked recommendations for the viewed map and the next areas
-- ---------------------------------------------------------------------------------------------

-- ctx as Recommend.rank takes it (log, px, py, distance, travel, price, grouped, weights, times);
-- `faction` for the planner, `onZone(map)` for the zone rows. Returns rows and a summary table.
function V.here(map, state, ctx, faction, onZone)
  if not map then
    return { R.note("note:nomap", L["No zone: the map position is unknown here."]) }, { recs = 0, areas = 0 }
  end
  if not Logic.knows(map) then
    return { R.note("note:unknown", L["No quest data for this zone."]) }, { recs = 0, areas = 0 }
  end
  local areas = Rec.nextAreas(map, state, faction)
  ctx.nextZones = ctx.nextZones or Rec.nextZoneSet(areas)
  local recs = Rec.rank(map, state, ctx)
  local roots = {}
  local rows, hiddenRows = {}, {}
  local hidden = ctx.hidden or {}
  for _, rec in ipairs(recs) do
    local entry = rec.inLog and ctx.log and ctx.log[rec.qid] or nil
    local row = R.quest(rec.qid, state, {
      map = map,
      where = rec.inLog and "turnin" or "start",
      title = entry and entry.title or nil, -- the client's title wins, as in the Active view
      extra = "  " .. C.grey .. rec.reason .. "|r",
    })
    row.score = rec.score
    row.value = string.format("%.0f/%s", rec.score, L["min"])
    row.valueKind = "text"
    if hidden[rec.qid] then
      -- hidden by the player: out of the ranking, listed apart, greyed
      row.id = "hidden:" .. rec.qid
      row.color = S.C.muted
      hiddenRows[#hiddenRows + 1] = row
    else
      row.id = "rec:" .. rec.qid
      row.rank = #rows + 1
      if rec.score == 0 then
        row.color = S.C.dim
      end
      rows[#rows + 1] = row
    end
  end
  if #rows > 0 then
    roots[#roots + 1] = R.section("recs", L["Do now"], #rows, rows)
  else
    roots[#roots + 1] = R.note("note:norecs", L["Nothing to do here for this character."])
  end
  if #hiddenRows > 0 then
    local section = R.section("hidden", L["Hidden"], #hiddenRows, hiddenRows)
    section.collapsed = true -- folded until the player looks
    roots[#roots + 1] = section
  end
  local areaRows = {}
  for _, z in ipairs(areas) do
    local text = C.orange
      .. "> |r"
      .. C.white
      .. (z.name or R.zoneName(z.map))
      .. "|r  "
      .. C.grey
      .. R.band(z)
    if #z.leads > 0 then
      local lead = #z.leads == 1 and L["quest leads there"] or L["quests lead there"]
      text = text .. " - " .. #z.leads .. " " .. lead
    end
    text = text .. "|r"
    local row = R.zone(z.map, text, onZone)
    row.children = {}
    for _, qid in ipairs(z.leads) do
      row.children[#row.children + 1] = R.quest(qid, state, { map = map, where = "lead" })
    end
    areaRows[#areaRows + 1] = row
  end
  if #areaRows > 0 then
    local suffix = " (" .. L["level"] .. " " .. (state.level + 1) .. "-" .. (state.level + 3) .. ")"
    roots[#roots + 1] = R.section("areas", L["Next areas"], #areaRows, areaRows, suffix)
  end
  return roots, { recs = #recs, areas = #areas }
end

function V.hereSummary(s)
  return s.recs .. " " .. L["recommendations"] .. " - " .. s.areas .. " " .. L["next areas"]
end

-- ---------------------------------------------------------------------------------------------
-- Attunements: the lists of the character's faction with one row per step
-- ---------------------------------------------------------------------------------------------

V.STANDINGS = R.STANDINGS -- the names of the standings live with the progress rows (Rows.lua)

-- the colour of a list's raid chip (data.md "Raid status" RS4): open the good ground, announced
-- the gold one, a raid only in the game files the quiet pill
local RAID_TOKEN = { open = "good", announced = "gold" }

-- ctx = { hasItem(itemID) -> bool, rep(factionID) -> { name, standing } or nil,
-- raid(instanceID) -> the data service's RaidState or nil }.
-- Returns rows and a summary table { total, complete }.
function V.attunements(state, faction, ctx)
  ctx = ctx or {}
  local list = Logic.attunements(faction)
  if #list == 0 then
    return { R.note("note:none", L["No attunements known for this faction and client."]) }, {
      total = 0,
      complete = 0,
    }
  end
  -- a list whose raid is only in the game files goes last, folded (RS4): its chain stays as it is
  local raids, ordered, late = {}, {}, {}
  for _, a in ipairs(list) do
    local raid = a.instance and ctx.raid and ctx.raid(a.instance) or nil
    raids[a] = raid
    if raid and raid.state == "files" then
      late[#late + 1] = a
    else
      ordered[#ordered + 1] = a
    end
  end
  for _, a in ipairs(late) do
    ordered[#ordered + 1] = a
  end
  local roots, complete = {}, 0
  for _, a in ipairs(ordered) do
    -- the progress chain: an attunement is a chain with reputation
    -- and item steps, drawn by the same renderer as a quest chain
    local list_ = {}
    for _, step in ipairs(a.steps or {}) do
      list_[#list_ + 1] = { kind = step[1], id = step[2], label = step[3], standing = step[4] }
    end
    local steps, sum = R.progress(list_, state, ctx, { key = "att:" .. a.id })
    local done = sum.done
    local n = #(a.steps or {})
    if n > 0 and done == n then
      complete = complete + 1
    end
    local suffix = ""
    if not a.verified then
      suffix = suffix .. "  " .. C.orange .. L["unverified"] .. "|r"
    end
    if a.note then
      suffix = suffix .. "  " .. C.grey .. a.note .. "|r"
    end
    local section = R.section("att:" .. a.id, a.name, done .. "/" .. n, steps)
    section.text = section.text .. suffix
    -- the board's small-capitals heading is built from title, count and suffix (Tree.lua): without
    -- the suffix it lost "unverified" and the note (found 26.11.2026)
    section.suffix = suffix
    local raid = raids[a]
    if raid and raid.chip then
      section.chip = { text = raid.chip, token = RAID_TOKEN[raid.state] }
    end
    section.collapsed = (n > 0 and done == n) or (raid ~= nil and raid.state == "files")
    roots[#roots + 1] = section
  end
  return roots, { total = #list, complete = complete }
end

function V.attunementSummary(s)
  return s.complete .. " " .. L["of"] .. " " .. s.total .. " " .. L["attunements complete"]
end

-- ---------------------------------------------------------------------------------------------
-- Chains: one quest's chain, or every chain with a quest of the viewed zone
-- ---------------------------------------------------------------------------------------------

function V.chains(map, state, qid)
  if qid then
    local ch = Logic.chain(qid, state)
    if not ch then
      return {
        R.quest(qid, state, { map = map, zone = true }),
        R.note("note:single", L["This quest is not part of a chain."]),
      }
    end
    local row = R.chain(ch, state, map)
    row.collapsed = false
    return { row }
  end
  local seen, chains = {}, {}
  for _, id in ipairs(Logic.questsOfZone(map)) do
    local ch = Logic.chain(id, state)
    if ch and not seen[ch.id] then
      seen[ch.id] = true
      chains[#chains + 1] = ch
    end
  end
  table.sort(chains, function(a, b)
    local la = Logic.quest(a.quests[1]).level or 0
    local lb = Logic.quest(b.quests[1]).level or 0
    if la ~= lb then
      return la < lb
    end
    return a.id < b.id
  end)
  local rows = {}
  for _, ch in ipairs(chains) do
    local row = R.chain(ch, state, map)
    row.collapsed = true
    rows[#rows + 1] = row
  end
  if #rows == 0 then
    rows[1] = R.note("note:nochains", L["No quest chains in this zone."])
  end
  return rows
end
