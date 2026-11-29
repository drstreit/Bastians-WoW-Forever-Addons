-- Core: the follower (ADR 0091, ADR 0092; quests.md "Follow, never model"): reads what the game's
-- quest and gossip windows show into a plain table and presses the game's own buttons, for Quests'
-- window and the Orbiter's quiet talk alike, and gives each talk to one of them. No drawing and no
-- quest knowledge in here; every name of a game frame is Compat's.
local _, ns = ...
local B = Bastians

local Follow = {}
B.Follow = Follow

local KEYS = { "accept", "decline", "continue", "complete", "goodbye", "greetbye" }

local function creatureOf(guid)
  if type(guid) ~= "string" then
    return nil
  end
  -- "Creature-0-<server>-<instance>-<zone>-<id>-<spawn>"
  local kind, id = string.match(guid, "^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)")
  return (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end

-- What the game shows now, or nil when neither of its windows is open:
-- { page, npc = { name, creature }, buttons = { <key> = { visible, enabled } }, and for a list
-- active, available, options, text; for a quest's page questID, detail, required, choices }.
function Follow.Read()
  local C = B.Compat
  local page = C.TalkPage()
  if not page then
    return nil
  end
  local read = {
    page = page,
    npc = { name = UnitName("npc"), creature = creatureOf(UnitGUID("npc")) },
    buttons = {},
  }
  for _, key in ipairs(KEYS) do
    local visible, enabled = C.TalkButton(key)
    if visible ~= nil then
      read.buttons[key] = { visible = visible, enabled = enabled }
    end
  end
  if page == "gossip" then
    read.active, read.available = C.GossipQuests()
    read.options = C.GossipOptions()
    read.text = C.TalkGreeting()
  elseif page == "greeting" then
    read.active, read.available = C.GreetingQuests()
    read.options = {}
    read.text = C.TalkGreeting()
  elseif page ~= "unknown" then
    read.questID = C.QuestID()
    read.detail = C.QuestDetail()
    if page == "progress" then
      read.required = C.TalkRequired()
      for _, r in ipairs(read.required) do
        r.have = r.itemID and C.GetItemCount(r.itemID) or nil
      end
    elseif page == "reward" then
      read.choices = C.QuestChoices()
    end
  end
  return read
end

-- Presses one of the game's buttons; "close" (and a button the game does not have) ends the talk.
function Follow.Press(key)
  local C = B.Compat
  if key ~= "close" and C.TalkPress(key) then
    return true
  end
  if key == "close" or key == "decline" or key == "goodbye" or key == "greetbye" then
    return C.NpcClose() and true or false
  end
  return false
end

-- Picks a row of a list as the game's own row does.
function Follow.Select(row)
  return B.Compat.NpcSelect(row.list, row.what, row.id)
end

function Follow.Choose(index)
  return B.Compat.TalkChoose(index)
end

-- One talk, one owner (ADR 0092 decision 4): each follower registers with a rank; the enabled
-- follower of the highest rank owns a talk from its first ask to Follow.Ended (the talk is over).
-- An owner switched off mid-talk gives it to the next one at the next ask.
local followers, owner = {}, nil

function Follow.Register(module, rank)
  for _, f in ipairs(followers) do
    if f.module == module then
      f.rank = rank
      return
    end
  end
  followers[#followers + 1] = { module = module, rank = rank }
end

local function enabled(name)
  local mod = ns.modules[name]
  return mod ~= nil and mod:IsEnabled()
end

function Follow.Owns(module)
  if owner == nil or not enabled(owner) then
    local best
    for _, f in ipairs(followers) do
      if enabled(f.module) and (best == nil or f.rank > best.rank) then
        best = f
      end
    end
    owner = best and best.module or nil
  end
  return owner == module
end

function Follow.Ended()
  owner = nil
end
