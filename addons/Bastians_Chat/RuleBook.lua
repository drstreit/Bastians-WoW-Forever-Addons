-- Bastian's Chat, the player's word rules (ADR 0094 §5, chat.md "Word rules"; plan-chat-reboot.md
-- CR3): the list in the profile with the built-in rule of the player's name at its end, the set
-- compiled once per change, what the rules take in a record's line (hits, kept with the record
-- until the rules change), the marks of a line as it is drawn, and the saved
-- searches of version 3 moved into rules once per profile. WordRules.lua is the pure part.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local WordRules, Levels = ns.WordRules, ns.Levels

local RuleBook = {}
ns.RuleBook = RuleBook

RuleBook.NAMES_SECS = 60 -- the player's names are read again this often (an alt logged in since)
RuleBook.DIAMOND = 8 -- the mark's diamond before a word, in the line's units
RuleBook.DIAMOND_TEX = "Interface\\AddOns\\Bastians_Core\\Media\\Glyphs\\diamond"

local version = 1 -- grows with every change of a rule or of the player's names
local all, set -- the rules with the name rule at their end; compiled
local namesKey, namesAt
local listeners = {}

local function chat()
  local p = ns.mod.db.profile
  p.chat = type(p.chat) == "table" and p.chat or {}
  return p.chat
end

-- The player's own rules, in their order (the higher wins a word): profile.chat.rules.
function RuleBook.List()
  local c = chat()
  c.rules = type(c.rules) == "table" and c.rules or {}
  return c.rules
end

-- What the player chose for the built-in rule: { tile, colour, alarm }.
function RuleBook.NameSettings()
  local c = chat()
  c.nameRule = type(c.nameRule) == "table" and c.nameRule or {}
  return c.nameRule
end

-- The player's names as written (Chat.NameWords: the character, the alts, the words added).
local function names()
  return ns.Chat.NameWords and ns.Chat.NameWords() or {}
end

local function drop()
  all, set = nil, nil
  version = version + 1
end

-- Something of the rules changed (a rule made, edited, deleted; the name rule's choices): every
-- record is read again when it is next asked, and whoever shows rules draws again.
function RuleBook.Changed()
  drop()
  for _, fn in ipairs(listeners) do
    fn()
  end
end

-- The player's names changed by hand (a word added in the Rules window).
function RuleBook.NamesChanged()
  namesAt, namesKey = nil, nil
  RuleBook.Changed()
end

function RuleBook.On(fn)
  listeners[#listeners + 1] = fn
end

function RuleBook.Version()
  return version
end

-- The names read again once a minute: a change is a change of the rules.
local function renew()
  local now = GetTime()
  if namesAt and now - namesAt < RuleBook.NAMES_SECS then
    return
  end
  namesAt = now
  local key = table.concat(names(), "\n")
  if namesKey ~= nil and key ~= namesKey then
    drop()
  end
  namesKey = key
end

-- Every rule in its order, the player's name last (the board's table).
function RuleBook.All()
  renew()
  if not all then
    all = {}
    for _, rule in ipairs(RuleBook.List()) do
      if type(rule) == "table" and rule.id ~= nil then
        all[#all + 1] = rule
      end
    end
    all[#all + 1] = WordRules.NameRule(names(), RuleBook.NameSettings())
  end
  return all
end

function RuleBook.Get(id)
  return (WordRules.Find(RuleBook.All(), id))
end

-- The rules that stand as a tile on the board: with words and their tile switched on.
function RuleBook.Tiles()
  local out = {}
  for _, rule in ipairs(RuleBook.All()) do
    if rule.tile and #rule.words > 0 then
      out[#out + 1] = rule
    end
  end
  return out
end

local function compiled()
  local rules = RuleBook.All()
  if not set then
    set = WordRules.Compile(rules)
  end
  return set
end

-- ---------------------------------------------------------------------------------------------
-- A record's line against the rules
-- ---------------------------------------------------------------------------------------------

-- Where a record's line was said, for a rule's places.
local function context(rec)
  local place = Levels.Place(rec)
  local tile = ns.Board and ns.Board.TileOf(place.key) or nil
  return {
    key = place.key,
    kind = place.kind,
    tile = tile ~= place.key and tile or nil,
    people = rec.who ~= nil and ns.Intent.PEOPLE[rec.chatType] == true,
  }
end

-- The rules a record's line hits, kept with the record until the rules change: rec.ruleHits
-- ({ [rule id] = true } or nil), rec.names (the player's name stands in it), rec.hits (a rule
-- with "hits to the Inbox" took it; Levels reads both). The player's own lines and secret ones
-- hit nothing (chat.md: "marked, never hits or alarms"; a secret text is never read).
function RuleBook.Apply(rec)
  if type(rec) ~= "table" then
    return nil
  end
  local rules = compiled()
  if rec.ruleV == version then
    return rec.ruleHits
  end
  rec.ruleV = version
  rec.ruleHits, rec.names, rec.hits = nil, nil, nil
  if rec.secret or rec.own or rec.junk then
    return nil
  end
  local text = rec.body or rec.text
  local found = type(text) == "string" and WordRules.Scan(rules, text, context(rec)) or nil
  if not found then
    return nil
  end
  rec.ruleHits = found.hits
  for id in pairs(found.hits) do
    if id == WordRules.NAME_ID then
      rec.names = true
    else
      local rule = RuleBook.Get(id)
      if rule and rule.inbox then
        rec.hits = true
      end
    end
  end
  return rec.ruleHits
end

-- The first rule (in the rules' order) that brought a line into the Inbox, for "via Rule".
function RuleBook.Via(rec)
  local hits = RuleBook.Apply(rec)
  if not hits then
    return nil
  end
  for _, rule in ipairs(RuleBook.All()) do
    if hits[rule.id] and rule.inbox and rule.id ~= WordRules.NAME_ID then
      return rule
    end
  end
  return nil
end

-- ---------------------------------------------------------------------------------------------
-- Marks (chat.md "Views and lines"): a hit in its rule's colour, a small diamond before it
-- ---------------------------------------------------------------------------------------------

function RuleBook.Token(colour)
  return colour and ("rule" .. colour:sub(1, 1):upper() .. colour:sub(2)) or nil
end

-- A rule's colour code and its diamond as `frame`'s look has them; nil for a rule without a
-- colour (plain colour marking is the rule's colour alone, chat.md).
function RuleBook.LookOf(frame, rule)
  local token = rule and RuleBook.Token(rule.colour)
  if not token then
    return nil
  end
  local code = ns.Rows.Code(frame, token)
  local c = S.Tok(frame, token) or S.C[token]
  if code == "" or type(c) ~= "table" then
    return nil
  end
  local d = RuleBook.DIAMOND
  local diamond = ("|T%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t"):format(
    RuleBook.DIAMOND_TEX,
    d,
    d,
    math.floor((c[1] or 1) * 255 + 0.5),
    math.floor((c[2] or 1) * 255 + 0.5),
    math.floor((c[3] or 1) * 255 + 0.5)
  )
  return code, diamond
end

-- A line's text with the rules' marks. `text` is the line as it is drawn (links, icons, colour
-- codes and all); `ctx` where it was said (context's fields), or a record. The player's own
-- lines are marked too.
function RuleBook.Mark(text, ctx, frame)
  if type(text) ~= "string" or text == "" then
    return text
  end
  local rules = compiled()
  if #rules == 0 then
    return text
  end
  if ctx and ctx.chatType then
    if ctx.secret then
      return text
    end
    ctx = context(ctx)
  end
  local found = WordRules.Scan(rules, text, ctx)
  if not found then
    return text
  end
  return WordRules.Mark(text, found.spans, function(id)
    return RuleBook.LookOf(frame, RuleBook.Get(id))
  end)
end

-- "via Runs" in the rule's colour, after a line the rule brought into the Inbox.
function RuleBook.ViaText(frame, rule)
  local words = L["via %s"]:format(rule.name or "")
  local code = RuleBook.LookOf(frame, rule)
  if not code then
    code = ns.Rows.Code(frame, "dim")
  end
  return "  " .. code .. words .. "|r"
end

-- ---------------------------------------------------------------------------------------------
-- Editing (the Rules window, the menus)
-- ---------------------------------------------------------------------------------------------

-- A new rule of the player's; nil when the list is full (the caller says so).
function RuleBook.New(fields)
  local rule = WordRules.New(RuleBook.List(), fields)
  if rule then
    RuleBook.Changed()
  end
  return rule
end

function RuleBook.Delete(id)
  local gone = WordRules.Delete(RuleBook.List(), id)
  if gone then
    RuleBook.Changed()
  end
  return gone
end

-- A rule's field set: the built-in rule keeps only its tile, colour and alarm (in the profile's
-- nameRule; its words are the player's names).
function RuleBook.Set(id, field, value)
  if id == WordRules.NAME_ID then
    if field ~= "tile" and field ~= "colour" and field ~= "alarm" then
      return false
    end
    local s = RuleBook.NameSettings()
    if field == "colour" then
      s.colour = value or false
    else
      s[field] = value
    end
    RuleBook.Changed()
    return true
  end
  local rule = WordRules.Find(RuleBook.List(), id)
  if not rule then
    return false
  end
  if field == "name" then
    local name = WordRules.Word(value)
    if not name then
      return false
    end
    rule.name = WordRules.FreeName(RuleBook.List(), name, rule)
  else
    rule[field] = value
    WordRules.Clean(rule)
  end
  RuleBook.Changed()
  return true
end

-- A word into a rule, or out of it by its place.
function RuleBook.AddWord(id, word)
  local rule = WordRules.Find(RuleBook.List(), id)
  if not rule or not WordRules.AddWord(rule, word) then
    return false
  end
  RuleBook.Changed()
  return true
end

function RuleBook.RemoveWord(id, index)
  local rule = WordRules.Find(RuleBook.List(), id)
  if not rule or not rule.words[index] then
    return false
  end
  table.remove(rule.words, index)
  RuleBook.Changed()
  return true
end

-- A rule one place up or down (the higher wins a word).
function RuleBook.Move(id, by)
  local list = RuleBook.List()
  local _, i = WordRules.Find(list, id)
  local j = i and i + by
  if not i or j < 1 or j > #list then
    return false
  end
  list[i], list[j] = list[j], list[i]
  RuleBook.Changed()
  return true
end

-- Rules without a word (a new one the player left empty) go: when the Rules window closes.
function RuleBook.Sweep()
  local list = RuleBook.List()
  local gone = false
  for i = #list, 1, -1 do
    if type(list[i]) ~= "table" or type(list[i].words) ~= "table" or #list[i].words == 0 then
      table.remove(list, i)
      gone = true
    end
  end
  if gone then
    RuleBook.Changed()
  end
  return gone
end

-- ---------------------------------------------------------------------------------------------
-- The migration (chat.md "Word rules"): once per profile each saved search (V29) and each watch
-- of ADR 0077 (a tab that became a search) is a rule with its words, a tile and hits to the
-- Inbox, its sound a Notice. The searches stay where the old layouts read them until CR7. A
-- search without a word (a tab that took a whole channel or kind) makes no rule: a place's level
-- and alarm say that; it keeps its sound until the saved searches go (CR7).
-- Returns how many rules it made and how many of them say less than their search did; nil when
-- this profile was migrated before.
-- ---------------------------------------------------------------------------------------------

function RuleBook.Migrate(p)
  p.chat = type(p.chat) == "table" and p.chat or {}
  local c = p.chat
  if c.rulesFromSearches then
    return nil
  end
  c.rulesFromSearches = true
  c.rules = type(c.rules) == "table" and c.rules or {}
  local made, loose = 0, 0
  for _, view in ipairs(type(p.views) == "table" and p.views or {}) do
    local fields, lost = WordRules.FromSearch(view)
    if #fields.words > 0 then
      local rule = WordRules.New(c.rules, fields)
      if rule then
        view.rule = rule.id -- the search's sound is its rule's on the board (Views.OnStore)
        made = made + 1
        if lost then
          loose = loose + 1
        end
      end
    end
  end
  if made > 0 then
    drop()
  end
  return made, loose
end

-- for tests: the names read again, every line too
function RuleBook.Reset()
  namesAt = nil
  drop()
end
