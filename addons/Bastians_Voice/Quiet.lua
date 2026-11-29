-- The quiet talk's model (voice.md "The quiet talk", ADR 0092), pure: which of the game's pages are
-- quiet, what a yes or a no does on one, which quest of a list comes next, the subtitles' chunks.
local _, ns = ...

local Quiet = {}
ns.Quiet = Quiet

Quiet.CPS = 15 -- characters a second the subtitles are read at
Quiet.MIN = 2.5 -- seconds a chunk stays at least
Quiet.MAX = 160 -- characters a chunk holds at most

local PARTS = { offer = "accept", progress = "progress", reward = "complete" }

-- The part of Spoken Quests' line a page is: "accept", "progress", "complete", or nil.
function Quiet.Part(page)
  return PARTS[page]
end

local function lower(s)
  return type(s) == "string" and string.lower(s) or nil
end

-- A "no" on an offer leaves the quest behind for this talk: by its id and by its title (a
-- greeting's rows have no id).
function Quiet.Skip(skipped, questID, title)
  if questID then
    skipped["q:" .. questID] = true
  end
  if lower(title) then
    skipped["t:" .. lower(title)] = true
  end
end

local function isSkipped(skipped, questID, title)
  if questID ~= nil and skipped["q:" .. questID] then
    return true
  end
  return lower(title) ~= nil and skipped["t:" .. lower(title)] == true
end

-- The quests of a list in the quiet talk's order: the hand-ins the game marks complete, then the
-- quests to take, the skipped left out (a quest in the log not yet complete is not one of them).
-- -> { { list, what, id, title, questID, key } }; `list`, `what` and `id` are what Core's
-- Follow.Select takes.
function Quiet.Queue(read, skipped)
  skipped = skipped or {}
  local out = {}
  local function add(q, what)
    local id = read.page == "gossip" and q.questID or q.index
    if id ~= nil and not isSkipped(skipped, q.questID, q.title) then
      out[#out + 1] = {
        list = read.page,
        what = what,
        id = id,
        title = q.title,
        questID = q.questID,
        key = what .. ":" .. tostring(id) .. ":" .. tostring(lower(q.title)),
      }
    end
  end
  for _, q in ipairs(read.active or {}) do
    if q.complete then
      add(q, "active")
    end
  end
  for _, q in ipairs(read.available or {}) do
    add(q, "available")
  end
  return out
end

-- Whether a page is the quiet talk's: a quest's page, or a list whose choices are quests only and
-- one of them is to do. A gossip with options of its own (a vendor, a trainer, a flight master, a
-- line to say) is the game's.
function Quiet.Takes(read, skipped)
  if type(read) ~= "table" then
    return false
  end
  if PARTS[read.page] then
    return true
  end
  if read.page == "greeting" or read.page == "gossip" then
    return #(read.options or {}) == 0 and #Quiet.Queue(read, skipped) > 0
  end
  return false
end

local function can(read, key)
  local b = read.buttons and read.buttons[key]
  return b ~= nil and b.visible == true and b.enabled == true
end

-- What a yes or a no does on a quest's page: { press = key } now, { wait = key } once the game
-- enables it, { choose = i, press = key } the one reward and the hand-in, { ring = true } the
-- reward ring, { missing = true } say again what is missing; nil nothing.
function Quiet.Answer(read, said)
  if type(read) ~= "table" then
    return nil
  end
  local page = read.page
  if said ~= "yes" then
    if page == "offer" then
      return { press = "decline" }
    elseif page == "progress" or page == "reward" then
      return { press = "close" }
    end
    return nil
  end
  if page == "offer" then
    return can(read, "accept") and { press = "accept" } or { wait = "accept" }
  elseif page == "progress" then
    return can(read, "continue") and { press = "continue" } or { missing = true }
  elseif page == "reward" then
    local n = #(read.choices or {})
    if n > 1 then
      return { ring = true }
    end
    local out = can(read, "complete") and { press = "complete" } or { wait = "complete" }
    out.choose = n == 1 and 1 or nil
    return out
  end
  return nil
end

-- The text of a page for the subtitles where Spoken has no line.
function Quiet.Text(read)
  local d = read and read.detail or {}
  local page = read and read.page
  if page == "offer" then
    if d.text and d.objectives then
      return d.text .. "\n\n" .. d.objectives
    end
    return d.text or d.objectives
  elseif page == "progress" then
    return d.progress
  elseif page == "reward" then
    return d.reward
  end
  return read and read.text or nil
end

-- What a progress page still lacks: { { name, need, have } }; `have` nil where the count is
-- unknown (unknown is not zero, CLAUDE.md §4.2).
function Quiet.Missing(read)
  local out = {}
  for _, r in ipairs(read and read.required or {}) do
    if r.have == nil or r.have < (r.need or 1) then
      out[#out + 1] = { name = r.name, need = r.need, have = r.have }
    end
  end
  return out
end

-- The subtitles of a text: its sentences gathered up to MAX characters, each chunk with its time
-- on the screen (its length at CPS, at least MIN). A sentence longer than MAX is cut at a space.
-- Lengths are bytes: a text in three-byte characters stays longer on the screen, as it should.
function Quiet.Chunks(text)
  local out = {}
  if type(text) ~= "string" then
    return out
  end
  text = string.gsub(text, "%s+", " ")
  text = string.gsub(text, "^ ", "")
  text = string.gsub(text, " $", "")
  local pieces = {}
  local function piece(s)
    while #s > Quiet.MAX do
      local at = Quiet.MAX
      while at > 1 and string.sub(s, at, at) ~= " " do
        at = at - 1
      end
      if at > 1 then
        pieces[#pieces + 1] = string.sub(s, 1, at - 1)
        s = string.sub(s, at + 1)
      else
        pieces[#pieces + 1] = string.sub(s, 1, Quiet.MAX) -- no space: a hard cut
        s = string.sub(s, Quiet.MAX + 1)
      end
    end
    if s ~= "" then
      pieces[#pieces + 1] = s
    end
  end
  local start = 1
  while start <= #text do
    local _, b = string.find(text, "[%.!%?]+[\"')]* ", start)
    if not b then
      piece(string.sub(text, start))
      break
    end
    piece(string.sub(text, start, b - 1))
    start = b + 1
  end
  local current = ""
  local function push()
    if current ~= "" then
      out[#out + 1] = { text = current, seconds = math.max(Quiet.MIN, #current / Quiet.CPS) }
    end
  end
  for _, p in ipairs(pieces) do
    if current == "" then
      current = p
    elseif #current + 1 + #p <= Quiet.MAX then
      current = current .. " " .. p
    else
      push()
      current = p
    end
  end
  push()
  return out
end
