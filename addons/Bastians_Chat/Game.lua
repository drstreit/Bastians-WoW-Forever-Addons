-- Bastian's Chat, the Game view (ADR 0094, chat.md "Game, Nearby, the public channels";
-- plan-chat-reboot.md CR5): the kind of a game line (a fight's recap, loot, money, a quest, experience,
-- reputation, a system line, an NPC, an addon's print), the chip of the view's head that holds it,
-- its tag; the session's sums in one line under the head; the head's chips and the Combat log
-- button. The first part is pure: plain tables in and out.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L

local Game = {}
ns.Game = Game

-- the head's chips, in the approved board's order
Game.CHIPS = { "all", "loot", "fights", "quests", "system", "npcs", "addons" }
Game.CHIP_WORDS = {
  all = "All",
  loot = "Loot",
  fights = "Fights",
  quests = "Quests",
  system = "System",
  npcs = "NPCs",
  addons = "Addons",
}
-- a line's kind: its tag's word, the theme token of its tag and its words, its chip
Game.KINDS = {
  fight = { "Fight", "chanFight", "fights" },
  xp = { "XP", "chanXp", "fights" },
  rep = { "Rep", "chanRep", "fights" },
  honor = { "Honor", "chanXp", "fights" },
  loot = { "Loot", "chanLoot", "loot" },
  money = { "Money", "chanMoney", "loot" },
  quest = { "Quest", "chanSystem", "quests" },
  system = { "System", "chanSystem", "system" },
  npc = { "NPC", "chanNpc", "npcs" },
  addon = { "Addon", "chanAddon", "addons" },
}
Game.CHIP_H = 20 -- a chip in the head (the board's .chip)
Game.CHIP_PAD = 8
Game.CHIP_GAP = 4
Game.STRIP_H = 24 -- the sums' line under the head (the board's .sumline: 12 in a room of 5 and 5)

local NPC = {
  MONSTER_SAY = true,
  MONSTER_YELL = true,
  MONSTER_EMOTE = true,
  MONSTER_WHISPER = true,
  MONSTER_PARTY = true,
  RAID_BOSS_EMOTE = true,
  RAID_BOSS_WHISPER = true,
}
local BY_TYPE = {
  LOOT = "loot",
  CURRENCY = "loot",
  MONEY = "money",
  COMBAT_XP_GAIN = "xp",
  COMBAT_FACTION_CHANGE = "rep",
  COMBAT_HONOR_GAIN = "honor",
}

-- ---------------------------------------------------------------------------------------------
-- Pure: kinds, chips, the sums
-- ---------------------------------------------------------------------------------------------

-- The kind of a record of the Game place (Levels.Place: every line that is no whisper, no group's,
-- guild's, nearby or channel line): the fight's recap by its stream, a quest's line by the client's
-- string that sorted it (accepted, completed, its rewards, its progress), a line without a chat
-- type an addon's print, then by its chat type; any other the game wrote is a system line.
function Game.Kind(rec)
  if type(rec) ~= "table" then
    return "system"
  end
  if rec.stream == "fight" then
    return "fight"
  end
  if rec.sys and rec.sys.quest then
    return "quest"
  end
  local ct = rec.chatType
  if ct == nil then
    return "addon"
  end
  if NPC[ct] then
    return "npc"
  end
  return BY_TYPE[ct] or "system"
end

-- The chip that holds a record.
function Game.ChipOf(rec)
  return Game.KINDS[Game.Kind(rec)][3]
end

-- Does the chip chosen take the record? "all" (or none) takes every one.
function Game.Takes(rec, chip)
  return chip == nil or chip == "all" or Game.ChipOf(rec) == chip
end

-- A game line's tag: its word (an English key of the locale) and its token.
function Game.TagOf(rec)
  local k = Game.KINDS[Game.Kind(rec)]
  return k[1], k[2]
end

-- The token a game line's words are drawn in where the look's colours show: a fight's recap, money,
-- an addon's print that brought no colour of its own (a plain print is white); nil: its chat type's.
function Game.Token(rec)
  if type(rec) ~= "table" then
    return nil
  end
  if rec.stream == "fight" then
    return "chanFight"
  elseif rec.chatType == "MONEY" then
    return "chanMoney"
  elseif rec.chatType == nil and not rec.who and not rec.kept then
    local r, g, b = rec.r, rec.g, rec.b
    local plain = type(r) ~= "number" or (r >= 0.99 and (g or 0) >= 0.99 and (b or 0) >= 0.99)
    return plain and "chanAddon" or nil
  end
  return nil
end

-- 12400 -> "12,400".
local function number(n)
  local s = tostring(math.floor(n + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

-- The session's sums as parts, pure: ledger = the store's ({ items = { [id] = n }, copper, xp,
-- rep = { [faction] = n }, quests = { name, ... } }), fights = the recaps' count, price(id) -> the
-- copper one is worth or nil. Returns a list of { kind, n, ... }: { "items", n, worth, all } (worth
-- nil when no item has a price, `all` false when some have none: "at least"), { "money", copper },
-- { "xp", n }, { "fights", n }, { "quests", n }, { "rep", n, faction } per faction by name. A part
-- that is nothing is left out (unknown is not zero: no worth without a price).
function Game.Sums(ledger, fights, price)
  local out = {}
  ledger = type(ledger) == "table" and ledger or {}
  local items, worth, priced, kinds = 0, 0, 0, 0
  for id, n in pairs(ledger.items or {}) do
    items, kinds = items + n, kinds + 1
    local one = price and price(id)
    if type(one) == "number" then
      worth, priced = worth + one * n, priced + 1
    end
  end
  if items > 0 then
    out[#out + 1] = {
      kind = "items",
      n = items,
      worth = priced > 0 and math.floor(worth + 0.5) or nil,
      all = priced == kinds,
    }
  end
  if (ledger.copper or 0) > 0 then
    out[#out + 1] = { kind = "money", n = ledger.copper }
  end
  if (ledger.xp or 0) > 0 then
    out[#out + 1] = { kind = "xp", n = ledger.xp }
  end
  if (fights or 0) > 0 then
    out[#out + 1] = { kind = "fights", n = fights }
  end
  local quests = #(ledger.quests or {})
  if quests > 0 then
    out[#out + 1] = { kind = "quests", n = quests }
  end
  local factions = {}
  for faction in pairs(ledger.rep or {}) do
    factions[#factions + 1] = faction
  end
  table.sort(factions)
  for _, faction in ipairs(factions) do
    local n = ledger.rep[faction]
    if n ~= 0 then
      out[#out + 1] = { kind = "rep", n = n, faction = faction }
    end
  end
  return out
end

-- The sums as one line of words; `strong(text)` marks what the board draws in the text's colour
-- (the counts), `money(copper)` writes an amount. "This session: 14 items, worth 3g 20s · 1g 12s
-- looted · 2,140 experience · 3 fights · 2 quests done · Stormwind +125".
function Game.SumsLine(parts, strong, money)
  strong = strong or function(text)
    return text
  end
  money = money or tostring
  if #parts == 0 then
    return L["Nothing yet this session"]
  end
  local words = {}
  for _, p in ipairs(parts) do
    local n = p.n
    if p.kind == "items" then
      local text = strong(n == 1 and L["1 item"] or L["%d items"]:format(n))
      if p.worth then
        text = text .. ", " .. (p.all and L["worth %s"] or L["worth at least %s"]):format(money(p.worth))
      end
      words[#words + 1] = text
    elseif p.kind == "money" then
      words[#words + 1] = L["%s looted"]:format(strong(money(n)))
    elseif p.kind == "xp" then
      words[#words + 1] = L["%s experience"]:format(strong(number(n)))
    elseif p.kind == "fights" then
      words[#words + 1] = strong(n == 1 and L["1 fight"] or L["%d fights"]:format(n))
    elseif p.kind == "quests" then
      words[#words + 1] = strong(n == 1 and L["1 quest done"] or L["%d quests done"]:format(n))
    elseif p.kind == "rep" then
      words[#words + 1] = ("%s %s%s"):format(p.faction, n >= 0 and "+" or "-", number(math.abs(n)))
    end
  end
  return L["This session:"] .. " " .. table.concat(words, " · ")
end

-- ---------------------------------------------------------------------------------------------
-- The chip chosen (this session's; All at the start)
-- ---------------------------------------------------------------------------------------------

local chosen = "all"

function Game.Chip()
  return chosen
end

function Game.SetChip(id)
  if not Game.CHIP_WORDS[id] or id == chosen then
    return false
  end
  chosen = id
  ns.Board.Rebuild()
  return true
end

-- ---------------------------------------------------------------------------------------------
-- The game's screen messages of a quest's progress ("Defias Thug slain: 9/12"; UI_INFO_MESSAGE):
-- no chat line of the game's, a line of the Game view here (the approved board draws them).
-- Sorted by the client's own strings (Relevance.SYSTEM's `info` entries), so in every language;
-- any other screen message is left alone. Returns the record, or nil.
-- ---------------------------------------------------------------------------------------------

function Game.OnInfo(text)
  if not ns.Chat.Active() or ns.Compat.IsSecret(text) then
    return nil -- a secret value is never read, not even compared
  end
  if type(text) ~= "string" or text == "" then
    return nil
  end
  local facts = ns.Chat.Facts()
  local entries = facts.system and facts.system.INFO
  local plain = ns.Model.Strip(text)
  if not entries or not ns.Record.Match(plain, entries) then
    return nil
  end
  return ns.Chat.Record({
    text = plain,
    at = time(),
    chatType = "SYSTEM",
    cat = "system",
    plain = plain:lower(),
    info = true,
  })
end

-- ---------------------------------------------------------------------------------------------
-- The head's parts and the sums' line (drawn by Board.DrawHead and Board.Layout)
-- ---------------------------------------------------------------------------------------------

local chips = {} -- [i] = the chip of Game.CHIPS[i]
local rest -- "+N": the chips that did not fit
local log -- the Combat log button
local strip -- the sums' line
local hidden = {} -- the chips behind "+N"

-- A chip of the head (the board's .chip): a pill's edge and its word, filled in the accent while
-- chosen.
local function newChip(parent)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(Game.CHIP_H)
  c.fill = S.roundFill(c, S.C.accent, "pill")
  c.edges = S.roundEdges(c, S.C.line, "pill")
  c.text = S.SetRole(S.text(c, 11, S.C.text), "bookSans")
  c.text:SetWordWrap(false)
  c.text:SetPoint("LEFT", c, "LEFT", Game.CHIP_PAD, 0)
  c:SetScript("OnEnter", S.TipEnter)
  c:SetScript("OnLeave", S.TipLeave)
  c:Hide()
  return c
end

local function fillChip(c, words, on)
  c.text:SetText(words)
  S.tint(c.fill, S.Tok(c, "accent"), on and 1 or 0)
  S.tint(c.edges, on and S.Tok(c, "accent") or S.Tok(c, "line"))
  S.ink(c.text, on and S.Tok(c, "bg") or S.Tok(c, "text"))
  c.on = on and true or nil
  local w = math.floor((c.text:GetStringWidth() or 20) + 2 * Game.CHIP_PAD + 0.5)
  c:SetWidth(w)
  c.fill:Layout() -- the pill's ends follow the width it got now
  c.edges:Layout()
  return w
end

function Game.RestMenu(anchor)
  local items = {}
  for _, id in ipairs(hidden) do
    items[#items + 1] = {
      label = L[Game.CHIP_WORDS[id]],
      on = id == chosen,
      onClick = function()
        Game.SetChip(id)
      end,
    }
  end
  B.UI.Menu(anchor, L["Game"], items, ns.mod)
  return items
end

-- The head's parts, made once on the window's head `h`; the sums' line on the pane `box`.
function Game.Build(h, box)
  for i, id in ipairs(Game.CHIPS) do
    local c = newChip(h)
    c.id = id
    c:SetScript("OnClick", function(self)
      Game.SetChip(self.id)
    end)
    chips[i] = c
  end
  rest = newChip(h)
  rest.tip, rest.tipNow = L["More kinds of line"], true
  rest:SetScript("OnClick", function(self)
    Game.RestMenu(self)
  end)
  log = S.action(h, {
    icon = "page",
    label = L["Combat log"],
    -- its name and what it does: where the head shows the pictogram alone, the tip names it
    tip = function()
      return L["Combat log"],
        L["The game's own combat log as a window, with its filters. The same button puts it back."]
    end,
    boxed = true,
    toggle = true,
    height = 18,
    pad = 7,
    glyph = 12,
    size = 11,
    role = "bookSans",
    onClick = function()
      ns.Basics.ToggleLog()
      ns.Board.DrawHead()
    end,
  })
  log:Hide()
  strip = CreateFrame("Frame", nil, box)
  strip:SetHeight(Game.STRIP_H)
  strip.ground = S.fill(strip, S.C.panel, "BACKGROUND")
  strip.rule = S.fill(strip, S.C.line, "BORDER")
  strip.rule:ClearAllPoints()
  strip.rule:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, 0)
  strip.rule:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", 0, 0)
  strip.rule:SetHeight(1)
  strip.text = S.SetRole(S.text(strip, 12, S.C.muted), "bookSans")
  strip.text:SetPoint("LEFT", strip, "LEFT", 10, 0)
  strip.text:SetPoint("RIGHT", strip, "RIGHT", -10, 0)
  strip.text:SetJustifyH("LEFT")
  strip.text:SetWordWrap(false)
  strip:EnableMouse(true)
  strip.tip = function()
    return L["This session"], Game.SumsWords()
  end
  strip:SetScript("OnEnter", S.TipEnter)
  strip:SetScript("OnLeave", S.TipLeave)
  strip:Hide()
  return strip
end

function Game.HideHead()
  for _, c in ipairs(chips) do
    c:Hide()
  end
  if rest then
    rest:Hide()
  end
  if log then
    log:Hide()
  end
end

-- The chips from `x` to `limit` on the head `h`, the Combat log button left of `right` (the head's
-- last part before find). Every chip where they fit (the approved board, from about 870 wide);
-- else as many as fit and "+N" for the others, the chosen one among those shown; the button with
-- its words where every chip shows, else its pictogram alone. Returns the chips shown.
function Game.DrawHead(h, x, limit, right)
  if not log then
    return 0
  end
  local hasLog = ns.Basics.HasLog()
  local widths, total = {}, 0
  for i, id in ipairs(Game.CHIPS) do
    widths[i] = fillChip(chips[i], L[Game.CHIP_WORDS[id]], id == chosen)
    total = total + widths[i] + (i > 1 and Game.CHIP_GAP or 0)
  end
  -- the button: with its words where the chips leave the room
  local logW = 0
  if hasLog then
    log.spec.only = nil
    log.spec.on = ns.Basics.LogShown() or nil
    S.Draw(log)
    logW = (log:GetWidth() or 80) + 6
    if x + total + logW > limit then
      log.spec.only = true
      S.Draw(log)
      logW = (log:GetWidth() or 18) + 6
    end
    log.tipNow = log.spec.only -- a pictogram alone: its name at once
    log:ClearAllPoints()
    log:SetPoint("RIGHT", right, "LEFT", -6, 0)
    log:Show()
  else
    log:Hide()
  end
  local room = limit - logW
  local shown = {}
  if x + total <= room then
    for i = 1, #chips do
      shown[i] = true
    end
  else
    local restW = fillChip(rest, "+" .. #chips, false) + Game.CHIP_GAP
    local used = 0
    local chosenAt
    for i, id in ipairs(Game.CHIPS) do
      if id == chosen then
        chosenAt = i
      end
    end
    -- the chosen chip first, then the others in their order while they fit
    if chosenAt and x + widths[chosenAt] + restW <= room then
      shown[chosenAt] = true
      used = widths[chosenAt] + Game.CHIP_GAP
    end
    for i = 1, #chips do
      if not shown[i] and x + used + widths[i] + restW <= room then
        shown[i] = true
        used = used + widths[i] + Game.CHIP_GAP
      elseif not shown[i] then
        break
      end
    end
  end
  hidden = {}
  local n = 0
  for i, c in ipairs(chips) do
    if shown[i] then
      c:ClearAllPoints()
      c:SetPoint("LEFT", h, "LEFT", x, 0)
      c:Show()
      x = x + widths[i] + Game.CHIP_GAP
      n = n + 1
    else
      c:Hide()
      hidden[#hidden + 1] = Game.CHIPS[i]
    end
  end
  if #hidden > 0 then
    fillChip(rest, "+" .. #hidden, false)
    rest:ClearAllPoints()
    rest:SetPoint("LEFT", h, "LEFT", x, 0)
    rest:Show()
  else
    rest:Hide()
  end
  return n
end

-- The sums' words without colour (the strip's tip, the tests).
function Game.SumsWords()
  local store = ns.Chat.Store()
  local parts = Game.Sums(store.ledger, ns.Fights.Count(), ns.Rows.MarketPrice)
  return Game.SumsLine(parts, nil, function(copper)
    return ns.Model.Strip(B.UI.Money(copper))
  end)
end

-- The sums' line drawn: the counts in the text's colour, the rest muted (the board's .sumline).
function Game.DrawSums()
  if not strip then
    return
  end
  local store = ns.Chat.Store()
  local parts = Game.Sums(store.ledger, ns.Fights.Count(), ns.Rows.MarketPrice)
  -- an amount without the coins' colours: a colour inside a coloured word ends that word's colour
  -- where the client does not stack them (forever-api.md X34, unmeasured)
  local text = ns.Rows.Code(strip, "text")
  strip.text:SetText(Game.SumsLine(parts, function(words)
    return text .. words .. "|r"
  end, function(copper)
    return ns.Model.Strip(B.UI.Money(copper))
  end))
  S.ink(strip.text, S.Tok(strip, "muted"))
end

function Game.Strip()
  return strip
end

-- for tests: the head's parts
function Game.Parts()
  return { chips = chips, rest = rest, log = log, strip = strip, hidden = hidden }
end
