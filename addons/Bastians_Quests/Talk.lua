-- The quest window's pages as plain tables (ADR 0091; quests.md "The quest window"): what the
-- follower read goes in, a page comes out. Nothing of WoW in here, so all of it is tested.
local _, ns = ...
local Talk = {}
ns.Talk = Talk

-- The window in UI units: its default, its least, and the most of the screen it takes by itself
--.
Talk.W, Talk.H, Talk.MIN_W, Talk.MIN_H = 880, 560, 560, 420
Talk.SHARE_W, Talk.SHARE_H = 0.5, 0.62
Talk.NARROW = 760 -- under this width the speaker's column is the narrow one
Talk.SPEAKER, Talk.SPEAKER_NARROW = 236, 168
Talk.PLATE, Talk.PLATE_NARROW = 232, 150

function Talk.DefaultSize(screenW, screenH)
  local w, h = Talk.W, Talk.H
  if type(screenW) == "number" and screenW > 0 then
    w = math.min(w, math.floor(screenW * Talk.SHARE_W))
  end
  if type(screenH) == "number" and screenH > 0 then
    h = math.min(h, math.floor(screenH * Talk.SHARE_H))
  end
  return math.max(Talk.MIN_W, w), math.max(Talk.MIN_H, h)
end

-- The speaker's column and plate for a window this wide.
function Talk.Layout(width)
  local narrow = (width or Talk.W) < Talk.NARROW
  return {
    narrow = narrow,
    speaker = narrow and Talk.SPEAKER_NARROW or Talk.SPEAKER,
    plate = narrow and Talk.PLATE_NARROW or Talk.PLATE,
  }
end

-- Whether a quest to take fits the character: in its level range (the game's yellow or green),
-- no group quest, room in the log. `q` = { level, group }, `ctx` = { level, green, room }.
-- -> fits, why ("group", "high", "low", "full"; nil when it fits)
function Talk.Fits(q, ctx)
  q, ctx = q or {}, ctx or {}
  if ctx.room == false then
    return false, "full"
  end
  if q.group then
    return false, "group"
  end
  if q.level and ctx.level then
    local diff = q.level - ctx.level
    if diff >= 3 then
      return false, "high"
    elseif diff < -2 and -diff > (ctx.green or 0) then
      return false, "low"
    end
  end
  return true, nil
end

-- What a progress page still lacks. `required` = { { itemID, name, need } }, `have(itemID)` the
-- count in the bags or nil when nobody knows (unknown is not zero).
function Talk.Missing(required, have)
  local out = {}
  for _, r in ipairs(required or {}) do
    local got = r.itemID and have and have(r.itemID) or nil
    out[#out + 1] = {
      itemID = r.itemID,
      name = r.name,
      need = r.need or 1,
      have = got,
      short = got and math.max(0, (r.need or 1) - got) or nil,
    }
  end
  return out
end

Talk.SOURCES = 3 -- rows of one kind under an item that is short
Talk.REACH = 3 -- levels above the character a dropper may stand and still count as reachable

-- Where the rest of a short item can come from (quests.md "Not ready"), one row per source that
-- knows something, in this order: the account's other characters, the auction house, the best
-- droppers the character can reach. `m` is a row of Talk.Missing; `known` = { alts = the owned
-- service's answer, price = { each, age }, droppers = { { ref, chance, levelLo, levelHi } },
-- level = the character's }. Nothing short: no rows; nothing known: one row of kind "none".
function Talk.Sources(m, known)
  if not m or (m.short ~= nil and m.short <= 0) then
    return {}
  end
  known = known or {}
  local out = {}
  for _, a in ipairs(known.alts or {}) do
    if #out >= Talk.SOURCES then
      break
    end
    out[#out + 1] = {
      kind = "alt",
      name = a.name,
      bags = a.bags,
      bank = a.bank,
      mail = a.mail,
      read = a.read,
      canMail = a.canMail,
    }
  end
  local price = known.price
  if price and price.each then
    out[#out + 1] = {
      kind = "ah",
      each = price.each,
      sum = m.short and price.each * m.short or nil, -- what is missing, where that is known
      age = price.age,
    }
  end
  for _, d in ipairs(Talk.Droppers(known.droppers, known.level)) do
    out[#out + 1] =
      { kind = "drop", ref = d.ref, chance = d.chance, levelLo = d.levelLo, levelHi = d.levelHi }
  end
  if #out == 0 then
    out[1] = { kind = "none" }
  end
  return out
end

-- The droppers worth naming: those the character can reach (not more than Talk.REACH levels
-- above it; an unknown level counts), the likeliest first, an unknown chance last and never as 0;
-- at most Talk.SOURCES. `list` = { { ref, chance, levelLo, levelHi } }.
function Talk.Droppers(list, level)
  local drops = {}
  for _, d in ipairs(list or {}) do
    local lo = d.levelLo
    if d.ref and not (level and lo and lo > level + Talk.REACH) then
      drops[#drops + 1] = d
    end
  end
  table.sort(drops, function(a, b)
    if (a.chance or -1) ~= (b.chance or -1) then
      return (a.chance or -1) > (b.chance or -1)
    end
    return tostring(a.ref) < tostring(b.ref)
  end)
  for i = #drops, Talk.SOURCES + 1, -1 do
    drops[i] = nil
  end
  return drops
end

-- The cut of a map the small map shows (quests.md "The offer"): every point inside with a margin,
-- as wide against high as `ratio` (the frame's width over its height) on a map whose own width
-- over height is `aspect`, inside the map. Points in map fractions { x, y }. -> x0, y0, x1, y1
-- or nil without a point.
Talk.MAP_MARGIN, Talk.MAP_SPAN = 0.04, 0.12 -- around the points; the least height of a cut
function Talk.MapBox(points, ratio, aspect)
  local x0, y0, x1, y1
  for _, p in ipairs(points or {}) do
    if p.x and p.y then
      x0, x1 = math.min(x0 or p.x, p.x), math.max(x1 or p.x, p.x)
      y0, y1 = math.min(y0 or p.y, p.y), math.max(y1 or p.y, p.y)
    end
  end
  if not x0 then
    return nil
  end
  ratio, aspect = ratio or 1, aspect or 1
  local m = Talk.MAP_MARGIN
  local w, h = x1 - x0 + 2 * m, math.max(Talk.MAP_SPAN, y1 - y0 + 2 * m)
  -- as shown, a cut is w * aspect wide for h high: widen or heighten it to the frame's shape
  if w * aspect / h < ratio then
    w = ratio * h / aspect
  else
    h = w * aspect / ratio
  end
  w, h = math.min(1, w), math.min(1, h)
  local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
  local fx0 = math.max(0, math.min(1 - w, cx - w / 2))
  local fy0 = math.max(0, math.min(1 - h, cy - h / 2))
  return fx0, fy0, fx0 + w, fy0 + h
end

-- How old a reading is, for words: "min", "h" or "days" and the number; nil when unknown.
function Talk.Age(seconds)
  if type(seconds) ~= "number" or seconds < 0 then
    return nil
  end
  if seconds < 3600 then
    return "min", math.floor(seconds / 60)
  elseif seconds < 86400 then
    return "h", math.floor(seconds / 3600)
  end
  return "days", math.floor(seconds / 86400)
end

-- Whether a visit is the quest window's: a quest page, or a list that holds a quest. A gossip
-- without a quest (a guard, a vendor's talk) and a page nobody knows are the game's.
function Talk.Ours(read)
  if not read then
    return false
  end
  local page = read.page
  if page == "offer" or page == "progress" or page == "reward" then
    return true
  elseif page == "gossip" or page == "greeting" then
    return #(read.active or {}) + #(read.available or {}) > 0
  end
  return false
end

-- What "Take all that fit" does at a list (quests.md "The greeting"): the finished quests first,
-- then each quest to take that fits, in the rows' order, no more than the log takes. `free` is
-- the room in the log, nil when nobody knows; a hand-in makes room. -> plan, ready, take
function Talk.Plan(rows, free)
  local plan, ready, take = {}, 0, 0
  for _, r in ipairs(rows or {}) do
    if r.status == "ready" then
      ready = ready + 1
      plan[#plan + 1] = { questID = r.questID, title = r.title, status = "ready" }
    end
  end
  local room = free and (free + ready) or nil
  for _, r in ipairs(rows or {}) do
    if r.status == "take" and r.fits and (room == nil or take < room) then
      take = take + 1
      plan[#plan + 1] = { questID = r.questID, title = r.title, status = "take" }
    end
  end
  return plan, ready, take
end

local function sameQuest(e, questID, title)
  if e.questID and questID then
    return e.questID == questID
  end
  return type(e.title) == "string"
    and type(title) == "string"
    and string.lower(e.title) == string.lower(title)
end

local function pressable(read, key)
  local b = read.buttons and read.buttons[key]
  return b ~= nil and b.visible and b.enabled and true or false
end

-- What a run of "Take all that fit" or "Hand in and take the next step" does on the page the
-- game shows now. `page` is Talk.Page's for `read`; `run` = { plan = { { questID, title, status,
-- done, follow } }, current, choice } is changed as it goes: the entry being done is `current`,
-- an entry's `follow` is the one the game shows next by itself (the chain's next offer).
-- -> { act = "select", row } | { act = "press", key } | { act = "wait" } | { act = "stop", why }
-- with why "done", "choice", "notready", "unexpected".
function Talk.Queue(read, page, run)
  if not (read and run) then
    return { act = "stop", why = "unexpected" }
  end
  local kind = read.page
  if kind == "gossip" or kind == "greeting" then
    if run.current then
      run.current.done = true -- the game is back at its list: that one is over
      run.current = nil
    end
    for _, e in ipairs(run.plan or {}) do
      if not e.done then
        for _, row in ipairs(page and page.rows or {}) do
          if row.status == e.status and sameQuest(e, row.questID, row.title) then
            run.current = e
            return { act = "select", row = row }
          end
        end
        e.done = true -- not listed any more: the game took it out
      end
    end
    return { act = "stop", why = "done" }
  end
  local e = run.current
  local detail = read.detail or {}
  if not (e and sameQuest(e, read.questID, detail.title)) then
    return { act = "stop", why = "unexpected" }
  end
  if kind == "offer" and e.status == "take" then
    if pressable(read, "accept") then
      e.done, run.current = true, nil
      return { act = "press", key = "accept" }
    end
    return { act = "wait" } -- the quest's text still runs
  elseif kind == "progress" and e.status == "ready" then
    if pressable(read, "continue") then
      return { act = "press", key = "continue" }
    end
    return { act = "stop", why = "notready" }
  elseif kind == "reward" and e.status == "ready" then
    if #(read.choices or {}) > 1 and not run.choice then
      return { act = "stop", why = "choice" }
    end
    if pressable(read, "complete") then
      e.done, run.current = true, e.follow
      return { act = "press", key = "complete" }
    end
    return { act = "wait" }
  end
  return { act = "stop", why = "unexpected" }
end

-- Whether a run has nothing left to do.
function Talk.RunDone(run)
  if run and run.current then
    return false
  end
  for _, e in ipairs(run and run.plan or {}) do
    if not e.done then
      return false
    end
  end
  return true
end

-- "Best for you" among the reward choices (quests.md "The hand-in"): Worth.choices' list, each
-- with `usable` as the game says it. An upgrade the character can use, the largest step when
-- there are several; else Worth's best value. A tie names none. -> the position in the list or nil
function Talk.Best(list)
  local best, top, tie = nil, nil, false
  for i, c in ipairs(list or {}) do
    if c.upgrade == true and c.usable ~= false then
      local step = c.delta or c.level or 0
      if top == nil or step > top then
        best, top, tie = i, step, false
      elseif step == top then
        tie = true
      end
    end
  end
  if best then
    return not tie and best or nil
  end
  for i, c in ipairs(list or {}) do
    if c.best and c.usable ~= false then
      return i
    end
  end
  return nil
end

-- `state` is the game's button as read ({ visible, enabled }), false for a button the page needs
-- and the game does not show, nil for one the page can do without (closing stands in for it).
local function button(id, key, state, primary)
  local enabled = true
  if state == false then
    enabled = false
  elseif state ~= nil then
    enabled = state.visible and state.enabled and true or false
  end
  return { id = id, key = key, enabled = enabled, primary = primary or nil }
end

-- The rows of a gossip or greeting list: to hand in first, then to take, then running, then what
-- else can be said. Every quest is a row of its own, never merged by title.
local function rows(read, facts)
  local list = read.page == "greeting" and "greeting" or "gossip"
  local out = {}
  local function quest(q, what, status)
    -- a greeting names a quest to take only by its title: the speaker's quests may know its id
    local questID = q.questID or (q.title and facts.idOf(q.title, status)) or nil
    local fits, why
    if status == "take" then
      fits, why = facts.fits(questID)
    end
    out[#out + 1] = {
      list = list,
      what = what,
      id = list == "greeting" and q.index or q.questID,
      questID = questID,
      title = q.title,
      status = status,
      fits = fits,
      why = why,
      level = questID and facts.level(questID) or nil,
      line = questID and facts.line(questID, status) or nil, -- the progress, or what it is worth
    }
  end
  for _, q in ipairs(read.active or {}) do
    if q.complete then
      quest(q, "active", "ready")
    end
  end
  for _, q in ipairs(read.available or {}) do
    quest(q, "available", "take")
  end
  for _, q in ipairs(read.active or {}) do
    if not q.complete then
      quest(q, "active", "log")
    end
  end
  for _, o in ipairs(read.options or {}) do
    out[#out + 1] = { list = list, what = "option", id = o.id, title = o.name, status = "option" }
  end
  return out
end

local function none()
  return nil
end

local NO_FACTS = {
  fits = function()
    return nil, nil
  end,
  level = none,
  idOf = none,
  free = none,
  log = none,
  canRoute = none,
  nextHere = none,
  line = none,
}

-- The page for what the follower read. `facts` = { fits(questID) -> fits, why, level(questID),
-- have(itemID), idOf(title, status) -> questID (a greeting's), free() -> room in the log,
-- log() -> count, most, canRoute(questID), nextHere(questID, creature) -> { questID, title } (the
-- chain's next quest from the same person when it fits), line(questID, status) -> a list row's
-- words under its title (a log quest's progress, else what it is worth) }; `choice` the reward
-- chosen so far.
-- -> { kind, speaker, text, rows, plan, quest, missing, choices, choice, next, foot = { id, ... },
-- buttons = { { id, key, enabled, primary } } }
function Talk.Page(read, facts, choice)
  facts = setmetatable(facts or {}, { __index = NO_FACTS })
  local detail = read.detail or {}
  local buttons = read.buttons or {}
  local page = {
    kind = read.page,
    speaker = read.npc and read.npc.name or nil,
    creature = read.npc and read.npc.creature or nil,
    buttons = {},
  }
  if read.page == "gossip" or read.page == "greeting" then
    page.text = read.text
    page.rows = rows(read, facts)
    -- the gossip list has no named button of the game's: Farewell closes the talk
    page.buttons[1] = button("farewell", read.page == "greeting" and "greetbye" or "close", buttons.greetbye)
    if read.page == "gossip" then
      page.buttons[1].enabled = true
    end
    local plan, ready, take = Talk.Plan(page.rows, facts.free())
    if #plan > 0 then
      page.plan = plan
      page.buttons[2] = { id = "takeall", key = "takeall", enabled = true, primary = true }
      page.foot = { id = "plan", ready, take }
    end
    return page
  end
  page.quest = { id = read.questID, title = detail.title, objectives = detail.objectives }
  if read.page == "offer" then
    page.quest.text = detail.text
    page.buttons[1] = button("notnow", "decline", buttons.decline)
    local accept = button("accept", "accept", buttons.accept or false, true)
    if read.questID and facts.canRoute(read.questID) then
      -- accept, then the route to where the quest is done (only with Route and a known place)
      page.buttons[2] = { id = "acceptroute", key = "accept", enabled = accept.enabled }
    end
    page.buttons[#page.buttons + 1] = accept
    if not accept.enabled then
      page.foot = { id = "running" } -- the game enables Accept when the quest's text has run
    else
      local count, most = facts.log()
      if count then
        page.foot = { id = "log", count, most }
      end
    end
  elseif read.page == "progress" then
    page.quest.text = detail.progress or detail.text
    page.missing = Talk.Missing(read.required, facts.have)
    page.buttons[1] = button("farewell", "goodbye", buttons.goodbye)
    page.buttons[2] = button("continue", "continue", buttons.continue or false, true)
    if not page.buttons[2].enabled then
      page.foot = { id = "notyet" }
      for _, m in ipairs(page.missing) do
        if m.short and m.short > 0 then
          page.foot = { id = "short", m.short, m.name }
          break
        end
      end
    end
  elseif read.page == "reward" then
    page.quest.text = detail.reward or detail.text
    page.choices = read.choices or {}
    page.choice = choice
    if #page.choices == 1 then
      page.choice = page.choices[1].index -- the game takes the only one by itself
    end
    page.next = read.questID and facts.nextHere(read.questID, page.creature) or nil
    page.buttons[1] = button("notnow", "close", nil)
    local handin = button("handin", "complete", buttons.complete or false, true)
    if #page.choices > 1 and not page.choice then
      handin.enabled = false
      page.foot = { id = "choose" }
    elseif page.choice and #page.choices > 1 then
      page.foot = { id = "chose", page.choice }
    elseif not handin.enabled then
      page.foot = { id = "notyet" }
    end
    if page.next then
      -- hands in, and accepts only when the game's next page is the offer of that quest
      page.buttons[2] = { id = "handnext", key = "complete", enabled = handin.enabled }
    end
    page.buttons[#page.buttons + 1] = handin
  end
  return page
end

-- Whether two reads would draw the same page: the window redraws only on a change.
function Talk.Signature(read, choice)
  if not read then
    return ""
  end
  local parts = { tostring(read.page), tostring(read.questID), tostring(choice) }
  for _, key in ipairs({ "accept", "decline", "continue", "complete", "goodbye", "greetbye" }) do
    local b = read.buttons and read.buttons[key]
    parts[#parts + 1] = b and ((b.visible and "v" or "-") .. (b.enabled and "e" or "-")) or "  "
  end
  for _, list in ipairs({ read.active or {}, read.available or {}, read.options or {} }) do
    for _, q in ipairs(list) do
      parts[#parts + 1] = tostring(q.questID or q.id or q.index) .. (q.complete and "!" or "")
    end
  end
  for _, r in ipairs(read.required or {}) do
    parts[#parts + 1] = tostring(r.itemID) .. "x" .. tostring(r.need) .. "/" .. tostring(r.have)
  end
  return table.concat(parts, "|")
end
