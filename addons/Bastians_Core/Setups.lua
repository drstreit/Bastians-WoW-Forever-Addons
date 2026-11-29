-- Core: setups (ADR 0093; core.md "Setups"), the pure part: what a setup holds, the originals made
-- from the play presets, the steps from one setup to another, a hand change written into one, the
-- answer of Bastians.API.Play(). Plain tables in and out; no WoW API.
local _, ns = ...
local B = Bastians

local Setups = {}
B.Setups = Setups

-- The way-of-playing settings a setup holds ("<module>.<key>", split at the last dot).
Setups.WAY = {
  "Core.wordsNotice",
  "Core.wordsReminder",
  "Core.wordsStep",
  "Core.wordsArrival",
  "Map.minimapPins",
  "Campfire.card",
  "Campfire.ring",
  "Campfire.beacon",
  "Campfire.planner",
  "Voice.Quiet.enabled",
}
Setups.STATES = { "on", "hidden", "off" }

-- "<module>.<key>" -> module, key
function Setups.Split(way)
  return string.match(way, "^(.+)%.([^%.]+)$")
end

local function copy(t)
  if type(t) ~= "table" then
    return t
  end
  local out = {}
  for k, v in pairs(t) do
    out[k] = copy(v)
  end
  return out
end
Setups.Copy = copy

-- A setup: { id, name, sign, origin, apps = { [module] = "on" | "hidden" | "off" }, buttons = {
-- [module] = bool }, way = { ["Module.key"] = value }, game = { [groupKey] = true }, others = {
-- [frameName] = true }, othersAll = bool, button = bool }. No UI (origin "noui") is the clear-screen
-- key's: its rows are the key's ticks in Core's profile, laid over the setup it was switched from,
-- whose apps keep running; its record holds its name, sign and button only.
function Setups.New(id, name)
  return {
    id = id,
    name = name,
    sign = id,
    apps = {},
    buttons = {},
    way = {},
    game = {},
    others = {},
    othersAll = false,
    button = true,
  }
end

-- A play preset (Settings.PLAY_PRESETS) as a setup. The preset's `screen` ticks were the clear-screen
-- key's: they become No UI's, not this setup's.
function Setups.FromPreset(preset)
  local s = Setups.New(preset.id, preset.name)
  s.origin = preset.id
  for module, on in pairs(preset.apps or {}) do
    s.apps[module] = on and "on" or "off"
    s.buttons[module] = (preset.buttons or {})[module] and true or false
  end
  for module, values in pairs(preset.settings or {}) do
    for key, value in pairs(values) do
      s.way[module .. "." .. key] = value
    end
  end
  return s
end

local function same(a, b)
  -- a part saved empty may come back missing (saved variables): missing and empty are the same
  if
    a == nil and type(b) == "table" and next(b) == nil or b == nil and type(a) == "table" and next(a) == nil
  then
    return true
  end
  if type(a) ~= "table" or type(b) ~= "table" then
    return a == b
  end
  for k, v in pairs(a) do
    if not same(v, b[k]) then
      return false
    end
  end
  for k in pairs(b) do
    if a[k] == nil then
      return false
    end
  end
  return true
end

-- Whether a setup differs from its original in anything it holds (its name and sign aside).
function Setups.Changed(setup, original)
  if not original then
    return true
  end
  for _, part in ipairs({ "apps", "buttons", "way", "game", "others", "othersAll", "button" }) do
    if not same(setup[part], original[part]) then
      return true
    end
  end
  return false
end

local function truth(v)
  return v and true or false
end

-- The steps from `from` to `to` (from nil: every step `to` names), in the order they run:
-- disable, enable, show, hide (apps), button, set (way), game, other, othersAll, tiny.
-- `modules`: the apps' module names in their order; `groupKeys`: the game groups' keys.
local function whole(s)
  if s == nil then
    return nil
  end
  for _, part in ipairs({ "apps", "buttons", "way", "game", "others" }) do
    if type(s[part]) ~= "table" then
      s[part] = {}
    end
  end
  return s
end
Setups.Whole = whole

function Setups.Diff(from, to, modules, groupKeys)
  from, to = whole(from), whole(to)
  local steps = { disable = {}, enable = {}, show = {}, hide = {}, button = {}, set = {} }
  local rest = {}
  for _, m in ipairs(modules or {}) do
    local a, b = from and from.apps[m] or nil, to.apps[m]
    if b and a ~= b then
      if b == "off" then
        steps.disable[#steps.disable + 1] = { kind = "disable", module = m }
        if a == "hidden" then
          steps.show[#steps.show + 1] = { kind = "show", module = m }
        end
      else
        if a == nil or a == "off" then
          steps.enable[#steps.enable + 1] = { kind = "enable", module = m }
        end
        if b == "hidden" then
          steps.hide[#steps.hide + 1] = { kind = "hide", module = m }
        elseif a == "hidden" then
          steps.show[#steps.show + 1] = { kind = "show", module = m }
        end
      end
    end
    local wasButton = from and from.buttons[m]
    if to.buttons[m] ~= nil and (from == nil or truth(wasButton) ~= truth(to.buttons[m])) then
      steps.button[#steps.button + 1] = { kind = "button", module = m, on = truth(to.buttons[m]) }
    end
  end
  for _, key in ipairs(Setups.WAY) do
    local value = to.way[key]
    if value ~= nil and (from == nil or from.way[key] ~= value) then
      steps.set[#steps.set + 1] = { kind = "set", key = key, value = value }
    end
  end
  for _, key in ipairs(groupKeys or {}) do
    local a, b = from and truth(from.game[key]), truth(to.game[key])
    if from == nil and b or (from ~= nil and a ~= b) then
      rest[#rest + 1] = { kind = "game", key = key, hidden = b }
    end
  end
  local names, seen = {}, {}
  for _, set in ipairs({ from and from.others or {}, to.others }) do
    for name in pairs(set) do
      if not seen[name] then
        seen[name] = true
        names[#names + 1] = name
      end
    end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local a, b = from and truth(from.others[name]), truth(to.others[name])
    if from == nil and b or (from ~= nil and a ~= b) then
      rest[#rest + 1] = { kind = "other", name = name, hidden = b }
    end
  end
  if from == nil and to.othersAll or (from ~= nil and truth(from.othersAll) ~= truth(to.othersAll)) then
    rest[#rest + 1] = { kind = "othersAll", hidden = truth(to.othersAll) }
  end
  if from == nil or truth(from.button) ~= truth(to.button) then
    rest[#rest + 1] = { kind = "tiny", shown = truth(to.button) }
  end
  local out = {}
  for _, kind in ipairs({ "disable", "enable", "show", "hide", "button", "set" }) do
    for _, step in ipairs(steps[kind]) do
      out[#out + 1] = step
    end
  end
  for _, step in ipairs(rest) do
    out[#out + 1] = step
  end
  return out
end

-- A hand change written into the setup (the player's, never an app's own): `part` is "apps",
-- "buttons", "way", "game", "others", "othersAll" or "button".
function Setups.Note(setup, part, key, value)
  whole(setup)
  if part == "othersAll" or part == "button" then
    setup[part] = truth(key)
    return
  end
  local t = setup[part]
  if type(t) == "table" then
    if (part == "game" or part == "others") and not value then
      value = nil -- shown: no entry
    end
    t[key] = value
  end
end

-- Bastians.API.Play()'s answer (its four values stay, ADR 0093 decision 7): an original's origin
-- while it is unchanged, "custom" for any other setup, and in No UI the answer of the setup before
-- it (No UI is the old screen clear, which never changed the answer).
function Setups.PlayAnswer(setup, original, previousAnswer)
  if not setup then
    return nil
  end
  if setup.origin == "noui" then
    return previousAnswer
  end
  if setup.origin and setup.origin ~= "noui" and not Setups.Changed(setup, original) then
    return setup.origin
  end
  return "custom"
end

ns.Setups = Setups
