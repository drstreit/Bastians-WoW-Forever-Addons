-- The quest window (ADR 0091; quests.md "The quest window"): when the player talks to someone
-- with a quest, this window stands for the game's own. The speaker on the left, the page on paper
-- on the right (the quest sheet for a quest's page), the buttons in the foot. It draws what the
-- follower read and presses the game's own buttons; whatever it does not know, the game's window
-- shows instead, at once.
local _, ns = ...
local B = Bastians
local L = ns.L
local S = B.UI.Style
local Follow, Talk, Sheet, Worth, TV = B.Follow, ns.Talk, ns.Sheet, ns.Worth, ns.TalkVoice

local TW = {}
ns.TalkWindow = TW

-- the page the window shows (its kind) or nil when the talk ends (core-contracts section 16):
-- Core's welcome ticks its step on it
B:DeclareMessage("BASTIANS_QUEST_TALK")

-- one talk, one owner (ADR 0092): this window before the Orbiter's quiet talk
B.Follow.Register("Quests.Talk", 2)

TW.FOOT_H = 46
TW.PAD, TW.GAP = 12, 8
TW.ROW_H = 40
-- the paper's parts in the board's numbers (https://claude.ai/artifact/HBd4XhR1aKecUsrdgFEaGu)
TW.CHOICE_H = 104 -- a reward's card: its badge, the item, two lines of what it is to you
TW.CARD_PAD = 10 -- inside a card on the paper
TW.CARD_RADIUS = 4
TW.TWO_CARDS = 520 -- a paper this wide sets Your task and Where side by side
TW.CHAIN_DOTS = 12 -- the chain's dots on its line, at most
TW.PLATE_EDGE = 4 -- the speaker's plate: its light frame around the figure
TW.POLL = 0.25 -- while shown: a look at the game's buttons (Accept waits for the quest's text)
TW.GAME_PLACE = { 16, -116 } -- where the game's quest window stands, from the screen's top left
TW.RUN_WAIT = 5 -- seconds a run waits for the game's next page before it stops
TW.ROUTE_WAIT = 30 -- seconds "Accept and route there" waits for the quest in the log

local LABEL = {
  accept = L["Accept"],
  notnow = L["Not now"],
  continue = L["Continue"],
  handin = L["Hand in"],
  farewell = L["Farewell"],
  takeall = L["Take all that fit"],
  acceptroute = L["Accept and route there"],
  handnext = L["Hand in and take the next step"],
}
local STOPPED = {
  choice = L["Stopped at a reward choice: choose one."],
  notready = L["Stopped: the game does not take this hand-in yet."],
  unexpected = L["Stopped: the game showed a page that was not next."],
  pause = L["Stopped: you held the key that keeps the game's window."],
}
-- the paper's pooled parts, drawn again on every page (each pool's count in `used`)
local POOLS = { "texts", "rows", "choices", "bars", "acts", "figures", "cards", "rules", "dots", "tasks" }
local STATUS = { ready = L["Ready to hand in"], take = L["To take"], log = L["In your log"] }
local WHY = {
  group = L["a group quest"],
  high = L["above your level"],
  low = L["below your level"],
  full = L["your log is full"],
}

local mod -- the sub-module Quests.Talk
local win, parts
-- { game, choice, signature, read, run, note } while a talk is open, nil between talks; `run` is
-- "Take all that fit" or "Hand in and take the next step" at work, `note` why one stopped
local visit
local routeAfter -- { questID, until }: "Accept and route there" waits for the quest in the log
local hiding = false -- we hide the window ourselves (the talk ended): no close of the game's
local sinceLook = 0

local function profile()
  return mod and mod.db and mod.db.profile or {}
end

-- What the window did, for reading after a session (`BastiansQuestsDB.global.questWindowTrace`, the last
-- TW.TRACE_MAX lines): each press and whether the game's button took it, each end of a visit and
-- its cause; a close nobody of ours made keeps the call that made it (
-- "I clicked to accept it, then window closed ... but I dont have the quest", and the probe saw
-- the game's window closed without a click on any of its buttons).
TW.TRACE_MAX = 80
function TW.Trace(what)
  local parent = mod and mod.parent
  local g = parent and parent.db and parent.db.global
  if not g then
    return
  end
  local list = rawget(g, "questWindowTrace")
  if type(list) ~= "table" then
    list = {}
    rawset(g, "questWindowTrace", list)
  end
  local read = visit and visit.read
  list[#list + 1] = string.format(
    "%.2f %s %s %s",
    GetTime(),
    tostring(what),
    tostring(read and read.page or "-"),
    tostring(read and read.questID or "-")
  )
  while #list > TW.TRACE_MAX do
    table.remove(list, 1)
  end
end

local function ink(name)
  return S.Tok(parts.paper, name) or S.C[name] or S.C.text
end

-- ---------------------------------------------------------------------------------------------
-- The window's parts
-- ---------------------------------------------------------------------------------------------

local function build()
  local p = profile()
  if type(rawget(p, "window")) ~= "table" then
    rawset(p, "window", {})
  end
  if not p.window.pos then
    p.window.pos = { TW.GAME_PLACE[1], TW.GAME_PLACE[2] }
  end
  local w, h = Talk.DefaultSize(UIParent:GetWidth(), UIParent:GetHeight())
  win = B.UI.Window("BastiansQuestTalk", {
    head = "tall",
    module = "Quests",
    title = L["Quests"],
    width = w,
    height = h,
    minWidth = Talk.MIN_W,
    minHeight = Talk.MIN_H,
    db = p.window,
    -- it stands where the game's quest window stands, which runs hidden under it: it never steps
    -- aside for that window (Window.Dodge took it for a panel and moved ours on every offer)
    dodge = false,
    onResize = function()
      TW.Render(true)
    end,
    onHide = function()
      TW.Closed()
    end,
  })
  local content = win.content
  parts = {}
  -- the foot: one line of what will happen, the buttons at its right, the main act last
  parts.foot = B.UI.Widgets.Foot(content, TW.FOOT_H)
  parts.buttons = {}
  for i = 1, 3 do
    local b = S.action(parts.foot, { label = "", boxed = true, primary = i == 3 or nil })
    b:SetScript("OnClick", function(self)
      if self.act and self.enabledFlat ~= false then
        TW.Press(self.act)
      end
    end)
    parts.buttons[i] = b
  end
  -- the head (the board): who it is and where on the band, then The game's window as its tool
  parts.who = S.text(win.head, 13, S.C.dim)
  parts.who:SetJustifyH("LEFT")
  parts.who:SetWordWrap(false)
  parts.bar = win:Bar({
    tools = {
      {
        id = "game",
        label = L["The game's window"],
        tip = L["Shows the game's own quest window for this talk."],
        onClick = function()
          TW.ShowGame()
        end,
      },
    },
    onLayout = function(bar)
      local game = bar.tools.game
      local H = win.headSpec
      parts.who:ClearAllPoints()
      parts.who:SetPoint("LEFT", win.head, "LEFT", win:HeadStart() + H.pad, 0)
      if game:IsShown() then
        parts.who:SetPoint("RIGHT", game, "LEFT", -H.gap, 0)
      else
        parts.who:SetPoint("RIGHT", win.head, "RIGHT", -H.pad, 0)
      end
    end,
  })
  parts.game = parts.bar.tools.game
  -- the speaker's column: the figure on its plate (the board's light frame on the dark ground),
  -- the name in the book's display face and gold, a line of small capitals saying who it is
  parts.speaker = CreateFrame("Frame", nil, content)
  parts.speaker:SetPoint("TOPLEFT", content, "TOPLEFT", TW.PAD, -TW.PAD)
  parts.plate = CreateFrame("Frame", nil, parts.speaker)
  parts.plate:SetPoint("TOPLEFT")
  parts.plate:SetPoint("TOPRIGHT")
  parts.plate.frame = S.roundFill(parts.plate, S.C.folioPaper, 3, "BACKGROUND")
  parts.plate.ground = CreateFrame("Frame", nil, parts.plate)
  parts.plate.ground:SetPoint("TOPLEFT", TW.PLATE_EDGE, -TW.PLATE_EDGE)
  parts.plate.ground:SetPoint("BOTTOMRIGHT", -TW.PLATE_EDGE, TW.PLATE_EDGE)
  S.fill(parts.plate.ground, S.C.folioRule, "BACKGROUND")
  parts.model = CreateFrame("PlayerModel", nil, parts.plate)
  parts.model:SetPoint("TOPLEFT", TW.PLATE_EDGE, -TW.PLATE_EDGE)
  parts.model:SetPoint("BOTTOMRIGHT", -TW.PLATE_EDGE, TW.PLATE_EDGE)
  parts.name = S.heading(parts.speaker, 18)
  S.SetRole(parts.name, "bookDisplay")
  S.ink(parts.name, S.C.folioGold)
  parts.name:SetPoint("TOPLEFT", parts.plate, "BOTTOMLEFT", 0, -TW.GAP)
  parts.name:SetPoint("RIGHT", parts.speaker, "RIGHT", 0, 0)
  parts.name:SetJustifyH("LEFT")
  parts.kind = S.text(parts.speaker, 11, S.C.dim)
  S.SetRole(parts.kind, "bookCaps")
  parts.kind:SetPoint("TOPLEFT", parts.name, "BOTTOMLEFT", 0, -2)
  parts.kind:SetPoint("RIGHT", parts.speaker, "RIGHT", 0, 0)
  parts.kind:SetJustifyH("LEFT")
  parts.kind:SetWordWrap(false)
  -- the voice control under them (QW8): only with the Orbiter's voice service
  parts.voice = TV.Build(parts.speaker)
  parts.voice:SetPoint("TOPLEFT", parts.kind, "BOTTOMLEFT", 0, -TW.GAP)
  parts.voice:SetPoint("RIGHT", parts.speaker, "RIGHT", 0, 0)
  -- the speaker's tools (Map, Their page, Note: each only where its app is there) and the
  -- player's note on this person
  parts.tools = CreateFrame("Frame", nil, parts.speaker)
  parts.tools:SetHeight(22)
  parts.tools:SetPoint("RIGHT", parts.speaker, "RIGHT", 0, 0)
  parts.toolButtons = {}
  -- the player's note on this person, in the book's italic
  parts.note = S.text(parts.speaker, 13, S.C.dim)
  S.SetRole(parts.note, "bookItalic")
  parts.note:SetPoint("TOPLEFT", parts.tools, "BOTTOMLEFT", 0, -TW.GAP)
  parts.note:SetPoint("RIGHT", parts.speaker, "RIGHT", 0, 0)
  parts.note:SetJustifyH("LEFT")
  parts.note:SetJustifyV("TOP")
  parts.note:SetWordWrap(true)
  parts.note:SetMaxLines(4)
  -- the page: a sheet of paper, the words on it moved by the wheel when they are higher
  parts.paper = CreateFrame("Frame", nil, content)
  S.paper(parts.paper)
  parts.paper:SetClipsChildren(true)
  parts.paper:EnableMouseWheel(true)
  parts.paper:SetScript("OnMouseWheel", function(_, delta)
    TW.Scroll(-delta * 40)
  end)
  parts.inner = CreateFrame("Frame", nil, parts.paper)
  for _, pool in ipairs(POOLS) do
    parts[pool] = {}
  end
  parts.scroll, parts.height = 0, 0
  win.frame:HookScript("OnUpdate", function(_, elapsed)
    TV.Tick(elapsed)
    sinceLook = sinceLook + elapsed
    if sinceLook >= TW.POLL then
      sinceLook = 0
      TW.Update()
    end
  end)
end

local used = {}
for _, pool in ipairs(POOLS) do
  used[pool] = 0
end

-- Words on the paper at x, y (units from the paper's top left), `width` wide, in the paper's ink
-- `token` and the face `role` (the book's: "bookDisplay" a title, "bookItalic" the giver's words,
-- "bookCaps" a label; nil the reader's text font). -> the y under them.
local function text(words, size, token, x, y, width, role)
  used.texts = used.texts + 1
  local fs = parts.texts[used.texts]
  if not fs then
    fs = S.text(parts.inner, size, ink(token))
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    parts.texts[used.texts] = fs
  end
  S.setSize(fs, size)
  S.SetRole(fs, role or "text")
  S.ink(fs, ink(token))
  fs:SetJustifyH("LEFT")
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  fs:SetWidth(width)
  fs:SetText(words or "")
  fs:Show()
  return y + math.max(size + 2, fs:GetStringHeight() or 0)
end

-- Words for the small capitals' face, the separator " · " between their parts left as it is: a
-- lower case of its two bytes is not one (string.lower in a Windows code page made 0xC2 0xE2).
TW.SEP = " · "
local function smallCaps(words)
  local out = {}
  for piece in string.gmatch((words or "") .. TW.SEP, "(.-)" .. TW.SEP) do
    out[#out + 1] = S.SmallCaps(piece)
  end
  return table.concat(out, TW.SEP)
end

-- A label in small capitals (a page's kind, a card's name), 11 in the soft ink.
local function caps(words, x, y, width, token)
  return text(smallCaps(words), 11, token or "dim", x, y, width, "bookCaps")
end

-- A card on the paper: its rounded edge in the paper's edge colour; what it holds is drawn into
-- the paper at the card's place (x + TW.CARD_PAD).
local function card(x, y, w, h)
  used.cards = used.cards + 1
  local f = parts.cards[used.cards]
  if not f then
    f = CreateFrame("Frame", nil, parts.inner)
    f.edge = S.roundEdges(f, ink("folioPaperEdge"), TW.CARD_RADIUS)
    parts.cards[used.cards] = f
  end
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  f:SetSize(math.max(1, w), math.max(1, h))
  f:Show()
  return f
end

-- A rule across the paper (under the giver's words, between the rows of a card). -> y under it.
local function rule(x, y, width)
  used.rules = used.rules + 1
  local f = parts.rules[used.rules]
  if not f then
    f = CreateFrame("Frame", nil, parts.inner)
    f.line = S.fill(f, ink("folioPaperEdge"), "ARTWORK")
    parts.rules[used.rules] = f
  end
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  f:SetSize(math.max(1, width), 1)
  f:Show()
  return y + 1
end

-- A round dot `size` wide (a chain's step) in the paper's `token`.
local function dot(x, y, size, token)
  used.dots = used.dots + 1
  local t = parts.dots[used.dots]
  if not t then
    t = parts.inner:CreateTexture(nil, "ARTWORK")
    t:SetTexture(S.DISC)
    parts.dots[used.dots] = t
  end
  S.tint(t, ink(token))
  t:SetSize(size, size)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  t:Show()
end

-- The game's mark of a row as the board draws it: a gold "?" to hand in, a gold "!" to take, a
-- grey "?" while it runs, each on a dark disc.
local function mark(row, status)
  row.icon:SetTexture(B.UI.GLYPH_PATHS[status == "take" and "quest" or "questActive"])
  S.tint(row.icon, ink("folioGold")) -- the book's bright gold: the paper's own gold is an ink
  row.icon:SetDesaturated(status == "log")
  row.icon:SetShown(status ~= "option")
  row.disc:SetShown(status ~= "option")
end

-- A row of a list: the game's mark, the title, one line under it, a word at the right.
local function listRow(row, y, width)
  used.rows = used.rows + 1
  local b = parts.rows[used.rows]
  if not b then
    b = CreateFrame("Button", nil, parts.inner)
    b.hover = S.fill(b, ink("primary"), "BACKGROUND")
    b.hover:Hide()
    b.disc = CreateFrame("Frame", nil, b)
    b.disc:SetSize(20, 20)
    b.disc:SetPoint("LEFT", 2, 0)
    S.roundFill(b.disc, ink("folioInk"), 10, "BACKGROUND")
    b.icon = b.disc:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("CENTER", b.disc, "CENTER", 0, 0)
    b.title = S.text(b, 13, ink("text"))
    b.title:SetPoint("TOPLEFT", 30, -5)
    b.sub = S.text(b, 11, ink("dim"))
    b.sub:SetPoint("TOPLEFT", 30, -22)
    b.sub:SetPoint("RIGHT", -90, 0) -- room for the chip at the right
    b.sub:SetWordWrap(false)
    -- "fits you" as the board's chip: the gold's fill and edge, the words in small capitals
    b.chip = CreateFrame("Frame", nil, b)
    b.chip:SetHeight(16)
    b.chip:SetPoint("RIGHT", -4, 0)
    b.chip.fill = S.roundFill(b.chip, ink("primary"), 8, "BACKGROUND")
    b.chip.fill:SetAlpha(0.4)
    b.chip.edge = S.roundEdges(b.chip, ink("primary"), 8)
    b.right = S.text(b.chip, 11, ink("text"))
    S.SetRole(b.right, "bookCaps")
    b.right:SetPoint("CENTER", b.chip, "CENTER", 0, 0)
    b.right:SetJustifyH("CENTER")
    b.rule = S.fill(b, ink("folioPaperEdge"), "BORDER")
    b.rule:ClearAllPoints()
    b.rule:SetPoint("BOTTOMLEFT")
    b.rule:SetPoint("BOTTOMRIGHT")
    b.rule:SetHeight(1)
    b:SetScript("OnEnter", function(self)
      self.hover:Show()
      self.hover:SetAlpha(0.15)
    end)
    b:SetScript("OnLeave", function(self)
      self.hover:Hide()
    end)
    b:SetScript("OnClick", function(self)
      if self.row then
        Follow.Select(self.row)
      end
    end)
    parts.rows[used.rows] = b
  end
  b.row = row
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", 0, -y)
  b:SetSize(width, TW.ROW_H)
  mark(b, row.status)
  local title = row.title or "?"
  if row.level then
    title = title .. "  " .. string.format(L["level %d"], row.level)
  end
  b.title:SetText(title)
  b.title:SetPoint("TOPLEFT", row.status == "option" and 4 or 30, row.status == "option" and -13 or -5)
  local sub, right = STATUS[row.status] or "", ""
  if row.status == "take" then
    if row.fits then
      right = L["fits you"]
    elseif row.why then
      sub = sub .. ", " .. (WHY[row.why] or row.why)
    end
  end
  if row.line and row.status ~= "option" then
    sub = sub .. " - " .. row.line
  end
  b.sub:SetText(row.status == "option" and "" or sub)
  b.right:SetText(S.SmallCaps(right))
  b.chip:SetWidth((b.right:GetStringWidth() or 40) + 12)
  b.chip:SetShown(right ~= "")
  b:SetAlpha((row.status == "take" and row.fits == false) and 0.62 or 1)
  b:Show()
  return y + TW.ROW_H
end

-- A reward choice as a card: the item, Worth's verdict ("Best for you" first) and what it is.
-- `c` is Worth.choices' comparison of the choice, nil when the item is not known at all.
local function choiceCard(choice, c, best, chosen, x, y, width)
  used.choices = used.choices + 1
  local b = parts.choices[used.choices]
  if not b then
    -- the board's card: the paper's edge, the gold's fill and edge when chosen, "Best for you"
    -- as a red badge over the item, its name in green, two lines of what it is to you
    b = CreateFrame("Button", nil, parts.inner)
    b.face = S.roundFill(b, ink("primary"), TW.CARD_RADIUS, "BACKGROUND")
    b.edge = S.roundEdges(b, ink("folioPaperEdge"), TW.CARD_RADIUS)
    b.on = S.roundEdges(b, ink("primary"), TW.CARD_RADIUS)
    b.badge = CreateFrame("Frame", nil, b)
    b.badge:SetPoint("TOPLEFT", 8, -8)
    b.badge:SetHeight(16)
    S.roundFill(b.badge, ink("folioSeal"), 3, "BACKGROUND")
    b.badge.words = S.text(b.badge, 11, ink("folioPaper"))
    S.SetRole(b.badge.words, "bookCaps")
    b.badge.words:SetPoint("LEFT", 6, 0)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(26, 26)
    b.name = S.text(b, 13, ink("good"))
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.tag = S.text(b, 11, ink("dim"))
    b.tag:SetJustifyH("LEFT")
    b.tag:SetJustifyV("TOP")
    b.tag:SetWordWrap(true)
    b.tag:SetMaxLines(2)
    b.meta = S.text(b, 11, ink("dim"))
    b.meta:SetJustifyH("LEFT")
    b.meta:SetWordWrap(false)
    b:SetScript("OnClick", function(self)
      TW.Choose(self.index)
    end)
    b:SetScript("OnEnter", function(self)
      if self.itemID and GameTooltip and GameTooltip.SetItemByID then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
      end
    end)
    b:SetScript("OnLeave", function()
      if GameTooltip then
        GameTooltip:Hide()
      end
    end)
    parts.choices[used.choices] = b
  end
  local ref = choice.itemID and ("item:" .. choice.itemID) or nil
  local entity = ref and B:Entity(ref) or nil
  b.index, b.itemID, b.chosen = choice.index, choice.itemID, chosen
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  b:SetSize(width, TW.CHOICE_H)
  -- the chosen one is filled (the face a shape: Show and Hide, as a texture answers them)
  if chosen then
    b.face:Show()
    b.on:Show()
  else
    b.face:Hide()
    b.on:Hide()
  end
  b.face:SetAlpha(0.4)
  b.badge.words:SetText(S.SmallCaps(L["Best for you"]))
  b.badge:SetWidth((b.badge.words:GetStringWidth() or 60) + 12)
  b.badge:SetShown(best and true or false)
  -- every part from the card's top: the icon under the badge where there is one, the name
  -- beside the icon, what it is to you under them
  local top = best and 30 or 8
  b.icon:ClearAllPoints()
  b.icon:SetPoint("TOPLEFT", 8, -top)
  b.name:ClearAllPoints()
  b.name:SetPoint("TOPLEFT", 42, -(top + 6))
  b.name:SetPoint("TOPRIGHT", -8, -(top + 6))
  b.tag:ClearAllPoints()
  b.tag:SetPoint("TOPLEFT", 8, -(top + 32))
  b.tag:SetPoint("TOPRIGHT", -8, -(top + 32))

  b.icon:SetTexture((c and c.icon) or (entity and entity:Icon()) or B.UI.IconTexture("item"))
  local name = (entity and entity:Name()) or (c and c.name) or string.format(L["Reward %d"], choice.index)
  if (choice.count or 1) > 1 then
    name = name .. " x" .. choice.count
  end
  b.name:SetText(name)
  local tags = {}
  if best then
    tags[#tags + 1] = L["Best for you"]
  end
  if choice.usable == false then
    tags[#tags + 1] = L["you cannot use it"]
  elseif c and c.tag then
    tags[#tags + 1] = c.tag
  end
  b.tag:SetText(table.concat(tags, ", "))
  S.ink(b.tag, ink((best or (c and c.tagGood and choice.usable ~= false)) and "good" or "dim"))
  local under = top + 32 + (#tags > 0 and 30 or 0) -- what it is: under the verdict, if any
  b.meta:ClearAllPoints()
  b.meta:SetPoint("TOPLEFT", 8, -under)
  b.meta:SetPoint("TOPRIGHT", -8, -under)
  -- what it is; the value where a price is known, "auction house unknown" where none is
  local meta = c and c.meta or ""
  local at, to = string.find(meta, L["price unknown"], 1, true)
  if c and not c.value and at then
    meta = string.sub(meta, 1, at - 1) .. L["auction house unknown"] .. string.sub(meta, to + 1)
  elseif c and c.value then
    meta = meta .. ": " .. B.UI.Money(c.value.copper)
  end
  b.meta:SetText(meta)
  b:Show()
end

-- ---------------------------------------------------------------------------------------------
-- Drawing a page
-- ---------------------------------------------------------------------------------------------

local function planWords(ready, take)
  if ready > 0 and take > 0 then
    return string.format(L["Hand in %d, then take %d"], ready, take)
  elseif ready > 0 then
    return string.format(L["Hand in %d"], ready)
  end
  return string.format(L["Take %d"], take)
end

local function footWords(page)
  local foot = page.foot
  if visit and visit.note and visit.note.signature == visit.signature then
    return STOPPED[visit.note.why] or ""
  elseif visit and visit.run then
    return L["Taking the quests, page by page. Any button of yours stops it."]
  elseif not foot then
    return ""
  elseif foot.id == "plan" then
    return planWords(foot[1], foot[2])
  elseif foot.id == "log" then
    if foot[2] then
      return string.format(L["Your quest log: %d of %d"], foot[1], foot[2])
    end
    return string.format(L["Your quest log: %d quests"], foot[1])
  elseif foot.id == "running" then
    return L["The quest's text is still running: the game takes Accept when it is done."]
  elseif foot.id == "short" then
    return string.format(L["%d %s short: the game does not take it yet."], foot[1], foot[2] or "?")
  elseif foot.id == "choose" then
    return L["Choose a reward first"]
  elseif foot.id == "chose" then
    local chosen
    for _, c in ipairs(page.choices or {}) do
      if c.index == foot[1] then
        chosen = c.itemID and B:Entity("item:" .. c.itemID):Name() or nil
      end
    end
    return string.format(L["You chose %s"], chosen or string.format(L["Reward %d"], foot[1]))
  end
  return L["The game does not take this yet"]
end

local function drawButtons(page)
  -- the main act is the last button: it stands at the right, the others to its left
  local n = #page.buttons
  local right = -B.UI.Widgets.FOOT_GRIP
  for i = 3, 1, -1 do
    local b = parts.buttons[i]
    local spec = page.buttons[n - (3 - i)]
    if spec then
      b.act = spec
      b:SetLabel(LABEL[spec.id] or spec.id)
      b:SetEnabledFlat(spec.enabled)
      b:ClearAllPoints()
      b:SetPoint("RIGHT", parts.foot, "RIGHT", right, 0)
      b:Show()
      right = right - (b:GetWidth() or 80) - 8
    else
      b.act = nil
      b:Hide()
    end
  end
  parts.foot:SetText(footWords(page))
  parts.foot.text:ClearAllPoints()
  parts.foot.text:SetPoint("LEFT", parts.foot, "LEFT", B.UI.Widgets.FOOT_PAD, 0)
  parts.foot.text:SetPoint("RIGHT", parts.foot, "RIGHT", right, 0)
end

-- What the suite knows of where an item comes from (Talk.Sources' `known`): the other characters
-- (Alts' owned service), the auction house (the prices service), the droppers (Data's item record,
-- their levels from their own records). A service that is not there leaves its part out.
TW.DROPPERS = 12 -- droppers looked at, the likeliest first

-- A dropper with the level range of its own record (level, levelMax), each nil when unknown.
local function dropper(ref, chance)
  local d = B:GetService("data")
  local typ, id = B.Entity.Parse(ref or "")
  local n = d and typ == "npc" and d:Get("npc", id) or nil
  return { ref = ref, chance = chance, levelLo = n and n.level or nil, levelHi = n and n.levelMax or nil }
end

function TW.Known(itemID)
  local known = { level = UnitLevel("player") }
  local owned = B:GetService("owned")
  known.alts = owned and owned:Of(itemID) or nil
  local prices = B:GetService("prices")
  local p = prices and prices:Price(itemID) or nil
  if p and p.median then
    known.price = { each = p.median, age = p.age }
  end
  local d = B:GetService("data")
  local r = d and d:Get("item", itemID) or nil
  if r and type(r.drops) == "table" then
    known.droppers = {}
    for i, drop in ipairs(r.drops) do
      if i > TW.DROPPERS then
        break
      end
      known.droppers[#known.droppers + 1] = dropper(drop[1], drop[2])
    end
  end
  return known
end

local AGE = { min = L["%d min old"], h = L["%d h old"], days = L["%d days old"] }
local READ = { min = L["read %d min ago"], h = L["read %d h ago"], days = L["read %d days ago"] }
local PLACE = { bags = L["bags %d"], bank = L["bank %d"], mail = L["mail %d"] }

local function ageWords(words, seconds)
  local unit, n = Talk.Age(seconds)
  return unit and string.format(words[unit], n) or nil
end

-- A share of a bar under an item: what is in the bags of what is needed (the board's 8 high bar,
-- the gold on the paper's track).
local function bar(y, width, share)
  used.bars = used.bars + 1
  local b = parts.bars[used.bars]
  if not b then
    b = CreateFrame("Frame", nil, parts.inner)
    b.back = S.roundFill(b, ink("folioPaperEdge"), 4, "BACKGROUND")
    b.back:SetAlpha(0.6)
    b.fill = CreateFrame("Frame", nil, b)
    b.fill:SetPoint("TOPLEFT")
    b.fill:SetPoint("BOTTOMLEFT")
    S.roundFill(b.fill, ink("primary"), 4, "ARTWORK")
    parts.bars[used.bars] = b
  end
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", 0, -y)
  b:SetSize(width, 8)
  share = math.max(0, math.min(1, share or 0))
  b.fill:SetWidth(math.max(1, width * share))
  b.fill:SetShown(share > 0)
  b:Show()
  return y + 8
end

-- A small button on the paper (a dropper's Map and Route), its right edge at x.
local function actButton(label, run, x, y)
  used.acts = used.acts + 1
  local b = parts.acts[used.acts]
  if not b then
    b = S.action(parts.inner, { label = "", boxed = true, row = true })
    b:SetScript("OnClick", function(self)
      if self.run then
        self.run()
      end
    end)
    parts.acts[used.acts] = b
  end
  b.run = run
  b:SetLabel(label)
  if b.Fit then
    b:Fit()
  end
  b:ClearAllPoints()
  b:SetPoint("TOPRIGHT", parts.inner, "TOPLEFT", x, -y)
  b:Show()
  return b
end

local CTX = { source = "quests.talk" }

-- The registered actions among `ids` that apply to `ref`, in that order.
local function actionsOf(ref, ids)
  local out = {}
  local all = B:GetActions(ref, CTX)
  for _, id in ipairs(ids) do
    for _, def in ipairs(all) do
      if def.id == id then
        out[#out + 1] = def
      end
    end
  end
  return out
end

local function levelWords(lo, hi)
  if not lo then
    return nil
  end
  return string.format(L["level %s"], (hi and hi > lo) and (lo .. "-" .. hi) or tostring(lo))
end

-- One row of "Where the rest can come from", from x, `width` wide.
local function sourceRow(s, x, y, width)
  if s.kind == "alt" then
    local places = {}
    for _, place in ipairs({ "bags", "bank", "mail" }) do
      if s[place] and s[place] > 0 then
        places[#places + 1] = string.format(PLACE[place], s[place])
      end
    end
    local words = s.name .. ": " .. table.concat(places, ", ")
    local read = ageWords(READ, s.read and (B.Compat.ServerTime and B.Compat.ServerTime() or time()) - s.read)
    if read then
      words = words .. " (" .. read .. ")"
    end
    if not s.canMail then
      words = words .. ", " .. L["not by mail: another realm or side"]
    end
    return text(words, 13, "text", x, y + 4, width) + 4
  elseif s.kind == "ah" then
    local words = s.sum
        and string.format(
          L["The auction house: %s each, %s for what is missing"],
          B.UI.Money(s.each),
          B.UI.Money(s.sum)
        )
      or string.format(L["The auction house: %s each"], B.UI.Money(s.each))
    local age = ageWords(AGE, s.age)
    if age then
      words = words .. " (" .. age .. ")"
    end
    return text(words, 13, "text", x, y + 4, width) + 4
  elseif s.kind == "drop" then
    local e = B:Entity(s.ref)
    local bits = { string.format(L["Dropped by %s"], e:Name() or "?") }
    bits[#bits + 1] = levelWords(s.levelLo, s.levelHi)
    local loc = e:Locations()[1]
    bits[#bits + 1] = loc and loc.map and ns.Rows.zoneName(loc.map) or nil
    local odds = s.chance and B.UI.FormatValue(s.chance, "percent") or L["odds unknown"]
    local right = x + width
    for _, def in ipairs(actionsOf(s.ref, { "route.to", "map.show" })) do
      local b = actButton(def.short or def.label, function()
        B:RunAction(def.id, s.ref, CTX)
      end, right, y + 4)
      right = right - (b:GetWidth() or 60) - 4
    end
    local after = text(table.concat(bits, ", ") .. ": " .. odds, 13, "text", x, y + 7, right - x - 4)
    return math.max(after, y + 30)
  end
  return text(L["Where to get it is not known."], 13, "dim", x, y + 4, width) + 4
end

-- The words of a quest's rewards, " · " between them: XP, money, reputation, the items it always
-- gives; with `choices` "one of 3: ..." too. nil when nothing is known.
local function rewardWords(rw, choices)
  if not rw then
    return nil
  end
  local bits = {}
  if rw.xp and rw.xp > 0 then
    bits[#bits + 1] = rw.xp .. " " .. L["XP"]
  end
  if rw.money and rw.money > 0 then
    bits[#bits + 1] = B.UI.Money(rw.money)
  end
  for _, rep in ipairs(rw.rep or {}) do
    local value = rep[2] or 0
    bits[#bits + 1] = (ns.Rows.factionName(rep[1]) or "?") .. " " .. (value > 0 and "+" or "") .. value
  end
  local function names(list)
    local out = {}
    for _, it in ipairs(list or {}) do
      local name = B:Entity("item:" .. it[1]):Name() or (L["Item"] .. " " .. it[1])
      out[#out + 1] = name .. ((it[2] or 1) > 1 and (" x" .. it[2]) or "")
    end
    return out
  end
  for _, name in ipairs(names(rw.items)) do
    bits[#bits + 1] = name
  end
  if choices and rw.choices and #rw.choices > 0 then
    bits[#bits + 1] = string.format(L["one of %d: %s"], #rw.choices, table.concat(names(rw.choices), ", "))
  end
  return #bits > 0 and table.concat(bits, " · ") or nil
end

-- A card of one label and one line (You get, Next from them) across the paper. -> y under it.
local function lineCard(label, words, y, width)
  local P = TW.CARD_PAD
  local top = y
  y = caps(label, P, top + P, width - 2 * P)
  y = text(words, 13, "text", P, y + 3, width - 2 * P) + P - 2
  card(0, top, width, y - top)
  return y
end

-- Not ready (the board's "Not ready yet: your wool"): per item the count large, a bar, and a card
-- of where the rest can come from.
local function drawMissing(page, y, width)
  local missing = page.missing or {}
  local P = TW.CARD_PAD
  for _, m in ipairs(missing) do
    local name = m.name or (m.itemID and B:Entity("item:" .. m.itemID):Name()) or "?"
    if m.have == nil then
      y = text(string.format(L["%s: %d needed"], name, m.need), 15, "text", 0, y + TW.GAP, width)
    else
      local top = y + TW.GAP
      y = text(string.format(L["%d of %d"], m.have, m.need), 26, "text", 0, top, width, "bookDisplay")
      local big = parts.texts[used.texts]:GetStringWidth() or 60
      local words = m.short > 0 and string.format(L["%s in your bags, %d short"], name, m.short)
        or string.format(L["%s in your bags"], name)
      text(words, 13, "dim", big + 8, top + 11, math.max(60, width - big - 8))
      y = bar(y + 4, width, m.have / math.max(1, m.need))
    end
    local sources = m.itemID and Talk.Sources(m, TW.Known(m.itemID)) or {}
    if #sources > 0 then
      local top = y + TW.GAP + 4
      y = caps(L["Where the rest can come from"], P, top + P, width - 2 * P)
      for i, s in ipairs(sources) do
        if i > 1 then
          y = rule(P, y + 2, width - 2 * P)
        end
        y = sourceRow(s, P, y, width - 2 * P)
      end
      y = y + P - 4
      card(0, top, width, y - top)
    end
  end
  return y
end

-- The hand-in's choices as the board's cards, three in a row where the paper is wide enough.
local function drawChoices(page, y, width)
  local choices = page.choices or {}
  if #choices < 2 then
    return y
  end
  y = caps(L["Choose one"], 0, y, width) + 4
  local compared = TW.Compare(choices)
  local best = Talk.Best(compared)
  page.best = best and choices[best] and choices[best].index or nil
  local columns = width >= TW.TWO_CARDS and 3 or (width >= 340 and 2 or 1)
  local w = (width - (columns - 1) * TW.GAP) / columns
  for i, ch in ipairs(choices) do
    local column, line = (i - 1) % columns, math.floor((i - 1) / columns)
    local top = y + line * (TW.CHOICE_H + TW.GAP)
    choiceCard(ch, compared[i], best == i, page.choice == ch.index, column * (w + TW.GAP), top, w)
  end
  return y + math.ceil(#choices / columns) * (TW.CHOICE_H + TW.GAP) - TW.GAP
end

-- Worth's comparison of the game's reward choices, in their order, each with the game's `usable`.
-- An item the client has not loaded is asked for once; ITEM_DATA_LOAD_RESULT draws again.
local asked = {}
function TW.Compare(choices)
  local entries = {}
  for i, ch in ipairs(choices or {}) do
    entries[i] = { ch.itemID or 0, ch.count or 1 }
  end
  local list = Worth.choices(entries, Worth.ClientContext())
  for i, c in ipairs(list) do
    c.usable = choices[i].usable
    if not c.loaded and choices[i].itemID and not asked[c.itemID] then
      asked[c.itemID] = true
      B.Compat.RequestItemData(c.itemID)
    end
  end
  return list
end

-- The chain's next quest at the same person, as a card: its name, level, and that it fits.
local function drawNext(page, y, width)
  if not page.next then
    return y
  end
  local qid = page.next.questID
  local title = page.next.title or (qid and B:Entity("quest:" .. qid):Name()) or "?"
  local bits = { title }
  local q = qid and ns.Logic.quest(qid) or nil
  if q and q.level then
    bits[#bits + 1] = string.format(L["level %d"], q.level)
  end
  bits[#bits + 1] = L["fits you"]
  return lineCard(L["Next from them"], table.concat(bits, " · "), y + TW.GAP + 2, width)
end

-- ---------------------------------------------------------------------------------------------
-- The offer's cards (quests.md "The offer"; the board): Your task with each step and under an item
-- the likeliest droppers as figures with level, place and odds; Where with the small map; You get.
-- ---------------------------------------------------------------------------------------------

TW.FIGURE = 44 -- a dropper's figure
TW.MAP_H = 96 -- the small map
TW.MAP_DOT = 8
TW.TASK_H = 22 -- a step's row in Your task

-- A name's click (quests.md "The pages"): its page, without the Browser the suite's entity menu;
-- a right click the menu.
local function follow(ref, button, owner)
  local open = button ~= "RightButton" and actionsOf(ref, { "browser.open" })[1] or nil
  if open then
    B:RunAction(open.id, ref, CTX)
  else
    B.UI.EntityMenu(ref, owner, CTX)
  end
end

local function creatureOf(ref)
  local typ, id = B.Entity.Parse(ref or "")
  return typ == "npc" and tonumber(id) or nil
end

-- A dropper: the figure on a dark disc, its name, its level and place under it, the odds at the
-- right (the board's row of "Dropped by").
local function figureRow(d, x, y, width)
  used.figures = used.figures + 1
  local f = parts.figures[used.figures]
  if not f then
    f = CreateFrame("Button", nil, parts.inner)
    f.disc = CreateFrame("Frame", nil, f)
    f.disc:SetPoint("TOPLEFT")
    f.disc:SetSize(TW.FIGURE, TW.FIGURE)
    S.roundFill(f.disc, ink("folioPaperEdge"), TW.FIGURE / 2, "BACKGROUND")
    f.disc.inner = CreateFrame("Frame", nil, f.disc)
    f.disc.inner:SetPoint("TOPLEFT", 2, -2)
    f.disc.inner:SetPoint("BOTTOMRIGHT", -2, 2)
    S.roundFill(f.disc.inner, ink("folioInk"), TW.FIGURE / 2 - 2, "BACKGROUND")
    f.model = CreateFrame("PlayerModel", nil, f)
    f.model:SetPoint("TOPLEFT", 2, -2)
    f.model:SetSize(TW.FIGURE - 4, TW.FIGURE - 4)
    f.odds = S.text(f, 13, ink("text"))
    f.odds:SetPoint("RIGHT", -2, 0)
    f.odds:SetJustifyH("RIGHT")
    f.words = S.text(f, 13, ink("text"))
    f.words:SetPoint("TOPLEFT", TW.FIGURE + 9, -8)
    f.words:SetPoint("RIGHT", f.odds, "LEFT", -8, 0)
    f.words:SetJustifyH("LEFT")
    f.words:SetWordWrap(false)
    f.sub = S.text(f, 11, ink("dim"))
    f.sub:SetPoint("TOPLEFT", f.words, "BOTTOMLEFT", 0, -3)
    f.sub:SetPoint("RIGHT", f.odds, "LEFT", -8, 0)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", function(self, button)
      follow(self.ref, button, self)
    end)
    parts.figures[used.figures] = f
  end
  f.ref = d.ref
  local creature = creatureOf(d.ref)
  if f.creature ~= creature then -- the same creature keeps its model: no flicker on a render
    f.creature = creature
    if creature and f.model.SetCreature then
      f.model:SetCreature(creature)
    elseif f.model.ClearModel then
      f.model:ClearModel()
    end
  end
  local e = B:Entity(d.ref)
  local sub = {}
  sub[#sub + 1] = levelWords(d.levelLo, d.levelHi)
  local loc = e:Locations()[1]
  sub[#sub + 1] = loc and loc.map and ns.Rows.zoneName(loc.map) or nil
  f.words:SetText(e:Name() or "?")
  f.sub:SetText(table.concat(sub, " · "))
  f.odds:SetText(d.chance and B.UI.FormatValue(d.chance, "percent") or L["odds unknown"])
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  f:SetSize(width, TW.FIGURE)
  f:Show()
  return y + TW.FIGURE + 4
end

-- The quest's steps from the data (ADR 0069), nil without them.
local function stepsOf(questID)
  local d = B:GetService("data")
  return d and d.Steps and d:Steps("quest:" .. questID) or nil
end

-- Under an item to get: its likeliest droppers in reach (Talk.Droppers), the label first.
local function drawDroppers(step, x, y, width)
  local _, itemID = B.Entity.Parse(step.ref or "")
  if step.step ~= "get" or type(itemID) ~= "number" then
    return y
  end
  local list = TW.Known(itemID).droppers or {}
  if #list == 0 then
    for _, ref in ipairs(step.via or {}) do
      list[#list + 1] = dropper(ref) -- who has it, the odds unknown
    end
  end
  local droppers = Talk.Droppers(list, UnitLevel("player"))
  if #droppers == 0 then
    return y
  end
  local name = B:Entity(step.ref):Name() or "?"
  y = caps(string.format(L["%s, dropped by"], name), x, y + 6, width) + 3
  for _, d in ipairs(droppers) do
    y = figureRow(d, x, y, width)
  end
  return y
end

-- A step of Your task: its icon, its name (a link), the count at the right ("0 of 8"): what the
-- bags hold of an item, nothing yet of anything else (the quest is not taken).
local function taskRow(step, x, y, width)
  used.tasks = used.tasks + 1
  local b = parts.tasks[used.tasks]
  if not b then
    b = CreateFrame("Button", nil, parts.inner)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("LEFT", 0, 0)
    b.count = S.text(b, 13, ink("dim"))
    b.count:SetPoint("RIGHT", 0, 0)
    b.count:SetJustifyH("RIGHT")
    b.name = S.text(b, 13, ink("text"))
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.name:SetPoint("RIGHT", b.count, "LEFT", -8, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
      if self.ref then
        follow(self.ref, button, self)
      end
    end)
    parts.tasks[used.tasks] = b
  end
  local e = B:Entity(step.ref)
  b.ref = step.ref
  B.UI.PaintIcon(b.icon, e:Icon() or B.UI.IconTexture(e:Type() or "other") or B.UI.IconTexture("other"))
  b.name:SetText(e:Name() or "?")
  local typ, id = B.Entity.Parse(step.ref)
  if step.count and step.count > 0 then
    local have = typ == "item" and (B.Compat.GetItemCount(id) or 0) or 0
    b.count:SetText(string.format(L["%d of %d"], math.min(have, step.count), step.count))
  else
    b.count:SetText("")
  end
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  b:SetSize(width, TW.TASK_H)
  b:Show()
  return y + TW.TASK_H
end

-- Your task: each step between taking and handing in, an item's droppers under it; without the
-- steps the giver's own words of the task. -> y under it.
local function drawTask(page, steps, x, y, width)
  y = caps(L["Your task"], x, y, width)
  local rows = 0
  for i = 2, #(steps or {}) - 1 do
    local step = steps[i]
    if step.ref then
      rows = rows + 1
      y = taskRow(step, x, y + 4, width)
      y = drawDroppers(step, x, y, width)
    end
  end
  if rows == 0 then
    local words = page.quest and page.quest.objectives
    if not words or words == "" then
      words = L["The giver tells you when you speak to them."]
    end
    y = text(words, 13, "text", x, y + 4, width)
  end
  return y
end

-- The points of the small map: the giver and each step's places on one map (the giver's), each
-- { map, x, y, ref, giver }.
local function mapPoints(steps)
  local map
  for _, p in ipairs(steps[1] and steps[1].places or {}) do
    map = map or p.map
  end
  local points = {}
  for i = 1, #steps - 1 do
    for _, p in ipairs(steps[i].places or {}) do
      map = map or p.map
      if p.map == map and p.x and p.y then
        points[#points + 1] = { map = p.map, x = p.x, y = p.y, ref = p.ref or steps[i].ref, giver = i == 1 }
      end
    end
  end
  return map, points
end

-- A small map of its own: the picture's pool, its dots, a click that shows the map there.
local function newMapFrame(parent)
  local f = CreateFrame("Button", nil, parent)
  f:SetClipsChildren(true)
  f.art, f.dots = {}, {}
  f:SetScript("OnClick", function(self)
    if self.ref then
      B:RunAction("map.show", self.ref, { source = CTX.source, points = self.points })
    end
  end)
  return f
end

-- Paints the cut of `map` around `points` into `f`, `w` by `h`: the picture, a dot per place
-- (the giver's in the accent), the player where they stand. -> true when the client had a
-- picture; without one the frame hides.
local function paintMap(f, questID, map, points, w, h)
  local Scenery = B.UI.Scenery
  local box = Scenery.MapBox(map)
  local aspect = box and box.north ~= box.south and (box.west - box.east) / (box.north - box.south) or 1.5
  local x0, y0, x1, y1 = Talk.MapBox(points, w / h, aspect)
  f:SetSize(w, h)
  if not (x0 and Scenery.DrawPicture(f, f.art, map, x0, y0, x1, y1, w, h)) then
    f:Hide()
    return false
  end
  f.ref, f.points = "quest:" .. questID, points
  for i, p in ipairs(points) do
    local spot = f.dots[i]
    if not spot then
      spot = f:CreateTexture(nil, "OVERLAY")
      spot:SetTexture(S.DISC)
      spot:SetSize(TW.MAP_DOT, TW.MAP_DOT)
      f.dots[i] = spot
    end
    S.tint(spot, ink(p.giver and "accent" or "good"))
    spot:ClearAllPoints()
    spot:SetPoint("CENTER", f, "TOPLEFT", (p.x - x0) / (x1 - x0) * w, -(p.y - y0) / (y1 - y0) * h)
    spot:Show()
  end
  for i = #points + 1, #f.dots do
    f.dots[i]:Hide()
  end
  -- the player where they stand on this map: the whole map as wide as the cut would make it
  local mw, mh = w / (x1 - x0), h / (y1 - y0)
  Scenery.MarkPlayer(f, map, mw, mh, -x0 * mw, -y0 * mh)
  f:Show()
  return true
end

-- "Where": the small map and one line of names and distances; "Where is not known" without a
-- place. The map stays out where the client has no picture of it.
local function drawWhere(questID, steps, x, y, width)
  local map, points = mapPoints(steps or {})
  y = caps(L["Where"], x, y, width) + 3
  if #points == 0 then
    return text(L["Where is not known"], 13, "dim", x, y, width)
  end
  parts.map = parts.map or newMapFrame(parts.inner)
  parts.map:ClearAllPoints()
  parts.map:SetPoint("TOPLEFT", parts.inner, "TOPLEFT", x, -y)
  if paintMap(parts.map, questID, map, points, width, TW.MAP_H) then
    y = y + TW.MAP_H + 4
  end
  -- the line: who and where, from the player
  local pmap, px, py = ns.Window.PlayerPlace()
  local words, seen = {}, {}
  for _, p in ipairs(points) do
    local name = p.ref and B:Entity(p.ref):Name() or nil
    if name and not seen[name] and #words < 3 then
      seen[name] = true
      local yards = px and ns.Window.Yards(pmap, px, py, p.map, p.x, p.y) or nil
      local where = Sheet.WhereWords({ map = pmap, x = px, y = py }, p, yards)
      words[#words + 1] = where and (name .. ": " .. where) or name
    end
  end
  if #words > 0 then
    y = text(table.concat(words, "; "), 11, "dim", x, y, width)
  end
  return y
end

-- The quest's rewards as the page shows them: the data's, the client's of this offer over them
-- (the game's window knows the offer's own).
local function rewardsOf(page, m)
  local rw = m.rewards
  local live = page.kind == "offer" and B.Compat.GetOfferRewards and B.Compat.GetOfferRewards() or nil
  if not live then
    return rw
  end
  local out = {}
  for key, value in pairs(rw or {}) do
    out[key] = value
  end
  for key, value in pairs(live) do
    out[key] = value
  end
  return out
end

-- The offer: Your task and Where side by side (one under the other on a narrow paper), then what
-- the quest gives.
local function drawOffer(page, m, y, width)
  local questID = page.quest.id
  local steps = stepsOf(questID)
  local P, gap = TW.CARD_PAD, TW.GAP
  local two = width >= TW.TWO_CARDS
  local leftW = two and math.floor((width - gap) * 0.55) or width
  local rightW = two and (width - gap - leftW) or width
  local top = y
  local taskH = drawTask(page, steps, P, top + P, leftW - 2 * P) + P - top
  local wx = two and (leftW + gap) or 0
  local wtop = two and top or (top + taskH + gap)
  local whereH = drawWhere(questID, steps, wx + P, wtop + P, rightW - 2 * P) + P - wtop
  if two then
    local h = math.max(taskH, whereH)
    card(0, top, leftW, h)
    card(wx, top, rightW, h)
    y = top + h
  else
    card(0, top, width, taskH)
    card(0, wtop, width, whereH)
    y = wtop + whereH
  end
  local words = rewardWords(rewardsOf(page, m), true)
    or L["The giver tells you the rewards when you speak to them."]
  return lineCard(L["You get"], words, y + gap, width)
end

-- A quest's page opens as the board's: what it is in small capitals, the name in the display face,
-- the chain's line, the giver's words for this page in the book's italic, a rule. -> the y under
-- it and the paragraphs as drawn (read along, QW8).
local function drawQuestHead(page, m, width)
  local bits = { L["Quest"] }
  if m.level then
    bits[#bits + 1] = string.format(L["level %d"], m.level)
  end
  if page.kind == "offer" then
    bits[#bits + 1] = m.zone
  else
    bits[#bits + 1] = L["Hand-in"]
  end
  local y = caps(table.concat(bits, " · "), 0, 0, width)
  y = text(m.title or page.quest.title or "?", 18, "text", 0, y + 2, width, "bookDisplay") + 4
  local strip = m.strip
  if strip and strip.words then
    local x = 0
    for i = 1, math.min(#(strip.kinds or {}), TW.CHAIN_DOTS) do
      local k = strip.kinds[i]
      dot(x, y + 1, 11, (k == "done" or k == "now") and "primary" or "folioPaperEdge")
      x = x + 15
    end
    local words = { strip.words }
    local last = strip.main and strip.main[#strip.main]
    if last and last ~= page.quest.id then
      words[#words + 1] = string.format(L["ends with %s"], ns.Rows.questName(last) or "?")
    end
    y = math.max(caps(table.concat(words, " · "), x + 4, y, width - x - 4), y + 13) + 4
  end
  local story = {}
  for _, p in ipairs(ns.Rows.paragraphs(page.quest.text)) do
    y = text(p, 13, "text", 0, y + 4, width, "bookItalic")
    story[#story + 1] = { fs = parts.texts[used.texts], text = p }
  end
  y = rule(0, y + 10, width) + 10
  return y, story
end

local function drawPage(page)
  local P = S.PAPER
  local width = math.max(120, parts.paper:GetWidth() - 2 * P.padSide)
  for _, pool in ipairs(POOLS) do
    used[pool] = 0
  end
  if parts.map then
    parts.map:Hide() -- the offer's small map shows again where it is drawn
  end
  local y = 0
  local paragraphs = {} -- the page's words as drawn, for reading along (QW8)
  if page.rows then
    -- the greeting: the giver's words in the book's italic, then a row per quest
    for _, p in ipairs(ns.Rows.paragraphs(page.text)) do
      y = text(p, 13, "text", 0, y, width, "bookItalic") + 4
      paragraphs[#paragraphs + 1] = { fs = parts.texts[used.texts], text = p }
    end
    if #paragraphs > 0 then
      y = y + TW.GAP
    end
    for _, row in ipairs(page.rows) do
      y = listRow(row, y, width)
    end
  else
    local quest = page.quest or {}
    local m = quest.id and Sheet.Model(quest.id, { title = quest.title }) or { title = quest.title }
    y, paragraphs = drawQuestHead(page, m, width)
    if page.kind == "offer" and quest.id then
      y = drawOffer(page, m, y, width)
    elseif page.kind == "offer" then
      y = text(quest.objectives or "", 13, "text", 0, y, width)
    end
    y = drawMissing(page, y, width)
    if page.choices and #page.choices > 1 then
      y = drawChoices(page, y, width)
    end
    if page.kind == "reward" then
      local words = rewardWords(m.rewards, false)
      if words then
        y = text(string.format(L["And always: %s"], words), 13, "text", 0, y + TW.GAP + 2, width)
      end
    elseif page.kind == "progress" then
      local words = rewardWords(m.rewards, false)
      if words then
        y = lineCard(L["You get"], words, y + TW.GAP + 2, width)
      end
    end
    y = drawNext(page, y, width)
  end
  for _, pool in ipairs(POOLS) do
    for i = used[pool] + 1, #parts[pool] do
      parts[pool][i]:Hide()
    end
  end
  parts.height = y + P.padTop + TW.PAD
  parts.inner:SetSize(width, math.max(1, y))
  parts.story = paragraphs
  TW.Scroll(0)
  return paragraphs
end

-- The speaker's figure, name, face, tools and note (the window's column and the docked form).
-- Who the speaker is, from their record: { kind = "Apothecary · level 15" (the column's small
-- capitals), who = "Apothecary · Elwynn Forest" (the head's band: who and where you stand) }.
function TW.SpeakerWords(creature)
  local d = B:GetService("data")
  local n = creature and d and d:Get("npc", creature) or nil
  local subname = n and n.subname ~= "" and n.subname or nil
  local kind = { subname or L["Quest giver"] }
  kind[#kind + 1] = n and levelWords(n.level, n.levelMax) or nil
  local who = { subname }
  local map = ns.Window.PlayerPlace()
  who[#who + 1] = map and ns.Rows.zoneName(map) or nil
  return { kind = creature and table.concat(kind, " · ") or "", who = table.concat(who, " · ") }
end

local function fillSpeaker(page)
  parts.name:SetText(page.speaker or "")
  local words = TW.SpeakerWords(page.creature)
  parts.kind:SetText(smallCaps(words.kind))
  parts.who:SetText(words.who)
  if page.creature ~= parts.shownCreature or page.speaker ~= parts.shownName then
    parts.shownCreature, parts.shownName = page.creature, page.speaker
    local here = UnitExists and UnitExists("npc")
    if parts.model.SetUnit and here then
      parts.model:SetUnit("npc")
    elseif page.creature and parts.model.SetCreature then
      parts.model:SetCreature(page.creature)
    elseif parts.model.ClearModel then
      parts.model:ClearModel()
    end
    win:SetFace(here and "npc" or nil) -- the speaker's face in the head's round portrait
    TW.Tools(page.creature)
  end
  parts.note:SetText(TW.NoteOn(page.creature) or "")
end

local function drawSpeaker(page, layout)
  local height = win.content:GetHeight() - TW.FOOT_H - 2 * TW.PAD
  parts.speaker:SetSize(layout.speaker - TW.PAD, math.max(60, height))
  -- room under the plate for the name, its kind, the voice control, the tools and the note
  parts.plate:SetHeight(math.min(layout.plate, math.max(60, height - 150)))
  fillSpeaker(page)
  win:SetTitle(page.speaker and page.speaker ~= "" and page.speaker or L["Quests"])
end

-- The speaker's tools: Map, Their page (the Browser's), Note (Notes'), each only where the app
-- that does it is there and takes this person.
local TOOLS = {
  { "map.show", L["Map"] },
  { "browser.open", L["Their page"] },
  { "notes.add", L["Note"] },
}
function TW.Tools(creature)
  local ref = creature and ("npc:" .. creature) or nil
  local have = {}
  for _, def in ipairs(ref and B:GetActions(ref, CTX) or {}) do
    have[def.id] = def
  end
  local x = 0
  for _, tool in ipairs(TOOLS) do
    local id = tool[1]
    local b = parts.toolButtons[id]
    if have[id] then
      if not b then
        b = S.action(parts.tools, { label = tool[2], boxed = true, row = true })
        b:SetScript("OnClick", function(self)
          if self.ref then
            B:RunAction(id, self.ref, CTX)
          end
        end)
        parts.toolButtons[id] = b
      end
      b.ref = ref
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", parts.tools, "TOPLEFT", x, 0)
      b:Show()
      x = x + (b:GetWidth() or 60) + 4
    elseif b then
      b:Hide()
    end
  end
  parts.tools:SetShown(x > 0)
end

-- ---------------------------------------------------------------------------------------------
-- Docked beside the game's window (quests.md "The window", the fallback): when the game's window
-- shows for a quest talk, the speaker's column stands beside it: the figure, the name, the voice
-- control, the tools, one line that says why. No buttons that act on the quest.
-- ---------------------------------------------------------------------------------------------

TW.DOCK_W, TW.DOCK_PLATE, TW.DOCK_HEAD = 320, 150, 30
local WHY_DOCKED = {
  new = L["This step is new to us. The game's window has the buttons."],
  asked = L["The game's window, as you asked. Its buttons act; here is who you talk to."],
  fight = L["In a fight the game's window stays. Its buttons act."],
  error = L["Our window ran into an error: the game's window has the buttons."],
}
local dock -- the docked form's frame; parts.speaker moves into it while it shows

local function buildDock()
  dock = CreateFrame("Frame", "BastiansQuestTalkDock", UIParent)
  dock:SetFrameStrata("HIGH")
  dock:SetClampedToScreen(true)
  dock:SetSize(TW.DOCK_W, 400)
  S.panel(dock)
  dock.title = S.heading(dock, 15)
  dock.title:SetPoint("TOPLEFT", dock, "TOPLEFT", TW.PAD, -8)
  dock.title:SetPoint("RIGHT", dock, "RIGHT", -TW.PAD, 0)
  dock.title:SetJustifyH("LEFT")
  dock.why = S.text(dock, 11, S.C.dim)
  dock.why:SetPoint("BOTTOMLEFT", dock, "BOTTOMLEFT", TW.PAD, TW.PAD)
  dock.why:SetPoint("RIGHT", dock, "RIGHT", -TW.PAD, 0)
  dock.why:SetJustifyH("LEFT")
  dock.why:SetWordWrap(true)
  dock:SetScript("OnUpdate", function(_, elapsed)
    TV.Tick(elapsed) -- the voice control follows what plays (only while the dock shows)
  end)
  dock:Hide()
end

-- The speaker's column back in the window.
local function homeSpeaker()
  parts.speaker:SetParent(win.content)
  parts.speaker:ClearAllPoints()
  parts.speaker:SetPoint("TOPLEFT", win.content, "TOPLEFT", TW.PAD, -TW.PAD)
  parts.game:Show()
  parts.bar:Layout()
end

-- Docks beside the game's window that shows, for `read` and the reason `why` (WHY_DOCKED's key).
function TW.Dock(read, why)
  local game = B.Compat.TalkFrame()
  if not (read and game) then
    TW.Undock()
    return false
  end
  if not win then
    build()
  end
  if not dock then
    buildDock()
  end
  local height = math.max(300, game:GetHeight() or 400)
  dock:SetSize(TW.DOCK_W, height)
  dock:ClearAllPoints()
  local screen = UIParent:GetRight() or UIParent:GetWidth() or 0
  if (game:GetRight() or 0) + TW.DOCK_W + 8 <= screen then
    dock:SetPoint("TOPLEFT", game, "TOPRIGHT", 8, 0)
  else
    dock:SetPoint("TOPRIGHT", game, "TOPLEFT", -8, 0) -- no room on its right
  end
  parts.speaker:SetParent(dock)
  parts.speaker:ClearAllPoints()
  parts.speaker:SetPoint("TOPLEFT", dock, "TOPLEFT", TW.PAD, -TW.DOCK_HEAD)
  parts.speaker:SetSize(TW.DOCK_W - 2 * TW.PAD, height - TW.DOCK_HEAD - 48)
  parts.plate:SetHeight(TW.DOCK_PLATE)
  parts.game:Hide() -- the game's window shows already
  local page = Talk.Page(read, TW.Facts())
  fillSpeaker(page)
  dock.title:SetText(page.speaker or "")
  dock.why:SetText(WHY_DOCKED[why] or WHY_DOCKED.new)
  TV.Show(TV.LineOf(page, {})) -- the voice of the page, without reading along
  -- the small map over the line that says why, where the quest's places are known
  local steps = read.questID and stepsOf(read.questID) or nil
  local map, points = mapPoints(steps or {})
  dock.map = dock.map or newMapFrame(dock)
  dock.map:ClearAllPoints()
  dock.map:SetPoint("BOTTOMLEFT", dock.why, "TOPLEFT", 0, TW.GAP)
  if
    not (
      steps
      and #points > 0
      and paintMap(dock.map, read.questID, map, points, TW.DOCK_W - 2 * TW.PAD, TW.MAP_H)
    )
  then
    dock.map:Hide()
  end
  parts.tools:ClearAllPoints()
  parts.tools:SetPoint(
    "TOPLEFT",
    parts.voice:IsShown() and parts.voice or parts.name,
    "BOTTOMLEFT",
    0,
    -TW.GAP
  )
  parts.tools:SetPoint("RIGHT", parts.speaker, "RIGHT", 0, 0)
  dock.reason = why
  dock:Show()
  return true
end

function TW.Undock()
  if dock and dock:IsShown() then
    dock:Hide()
    TV.Hide()
  end
  if parts and parts.speaker:GetParent() ~= win.content then
    homeSpeaker()
  end
end

-- The docked form (tests): its frame and why it shows, nil when it does not.
function TW.Docked()
  return dock and dock:IsShown() and dock.reason or nil
end

-- The player's first note on this person (Notes' section "My notes" through Core), or nil.
function TW.NoteOn(creature)
  if not creature then
    return nil
  end
  for _, section in ipairs(B:GetDetailSections("npc:" .. creature)) do
    if section.id == "notes.mine" then
      local row = section.rows and section.rows[1]
      return row and row.text or nil
    end
  end
  return nil
end

-- Moves the page's words by `by` units, held to what there is.
function TW.Scroll(by)
  local P = S.PAPER
  local room = parts.paper:GetHeight() - P.padTop
  local most = math.max(0, parts.height - room)
  parts.scroll = math.max(0, math.min(most, (parts.scroll or 0) + by))
  parts.inner:ClearAllPoints()
  parts.inner:SetPoint("TOPLEFT", parts.paper, "TOPLEFT", P.padSide, -P.padTop + parts.scroll)
end

-- Draws the page for what the follower read last. `force` draws although nothing changed.
function TW.Render(force)
  if not (win and visit and visit.read) then
    return
  end
  local signature = Talk.Signature(visit.read, visit.choice) .. "|" .. math.floor(win.frame:GetWidth())
  if not force and signature == visit.signature then
    return
  end
  if signature ~= visit.signature then
    parts.scroll = 0
  end
  visit.signature = signature
  local page = Talk.Page(visit.read, TW.Facts(), visit.choice)
  TW.page = page
  local layout = Talk.Layout(win.frame:GetWidth())
  drawSpeaker(page, layout)
  parts.paper:ClearAllPoints()
  parts.paper:SetPoint("TOPLEFT", win.content, "TOPLEFT", layout.speaker + TW.PAD, -S.PAPER.top)
  parts.paper:SetPoint("BOTTOMRIGHT", win.content, "BOTTOMRIGHT", -S.PAPER.side, TW.FOOT_H + S.PAPER.foot)
  -- the page lies on paper: every kit part on it in the paper's inks (Sheet's rule for a host's
  -- page; "too bright, hard to read" when it drew in the theme's)
  TV.Show(TV.LineOf(page, S.WithPalette(S.PaletteOf(parts.paper), drawPage, page)))
  parts.bar:Layout()
  TW.Tell(page.kind)
  -- the tools under the voice control, or under the name without it
  parts.tools:ClearAllPoints()
  parts.tools:SetPoint(
    "TOPLEFT",
    parts.voice:IsShown() and parts.voice or parts.name,
    "BOTTOMLEFT",
    0,
    -TW.GAP
  )
  parts.tools:SetPoint("RIGHT", parts.speaker, "RIGHT", 0, 0)
  drawButtons(page)
end

-- The quests the speaker gives in the data (quest.byGiver), or an empty list.
local function speakersQuests(creature)
  local d = B:GetService("data")
  return creature and d and d:Index("quest.byGiver", "npc:" .. creature) or {}
end

-- Room in the log: the most it takes less what is in it; nil when the client does not say.
local function logRoom()
  local most = B.Compat.QuestLogMax()
  return most and math.max(0, most - (ns.State.count or 0)) or nil, most
end

local function startsAt(q, ref)
  for _, s in ipairs(q and q.starts or {}) do
    if s == ref then
      return true
    end
  end
  return false
end

-- What the page model asks of the suite: whether a quest fits, its level, a count in the bags, a
-- greeting quest's id by its title, the room in the log, a route, the chain's next quest here.
function TW.Facts()
  local level = UnitLevel("player")
  local creature = visit and visit.read and visit.read.npc and visit.read.npc.creature or nil
  local free = logRoom()
  local facts = {}
  function facts.fits(questID)
    local q = questID and ns.Logic.quest(questID) or nil
    if not q then
      return nil, nil
    end
    return Talk.Fits(
      { level = q.level, group = ns.Logic.isGroup(q) },
      { level = level, green = ns.Rows.greenRange(level), room = free == nil or free > 0 }
    )
  end
  function facts.level(questID)
    local q = questID and ns.Logic.quest(questID) or nil
    return q and q.level or nil
  end
  function facts.have(itemID)
    return B.Compat.GetItemCount(itemID)
  end
  function facts.idOf(title)
    local found
    for _, qid in ipairs(speakersQuests(creature)) do
      if string.lower(ns.Rows.questName(qid) or "") == string.lower(title) then
        if found then
          return nil -- two of one title: the title does not say which
        end
        found = qid
      end
    end
    return found
  end
  function facts.free()
    return free
  end
  function facts.line(questID, status)
    if status == "log" then
      local e = ns.State.log[questID]
      for _, o in ipairs(e and e.objectives or {}) do
        if not o.finished then
          local count = (o.required and o.required > 0) and ((o.fulfilled or 0) .. "/" .. o.required .. " ")
            or ""
          return count .. (ns.Rows.objectiveLabel(o) or "")
        end
      end
      return nil
    end
    local worth = B:Entity("quest:" .. questID):Facet("worth")
    return worth and (worth.short or worth.text) or nil
  end
  function facts.log()
    local _, most = logRoom()
    return ns.State.count, most
  end
  function facts.canRoute(questID)
    for _, def in ipairs(B:GetActions("quest:" .. questID, { source = "quests.talk" })) do
      if def.id == "route.to" then
        return true
      end
    end
    return false
  end
  function facts.nextHere(questID, speaker)
    if not speaker then
      return nil
    end
    local state = ns.State.ForLogic()
    local list = { ns.Logic.nextInChain(questID, state) }
    for _, f in ipairs(ns.Logic.next(questID)) do
      list[#list + 1] = f
    end
    for _, nxt in ipairs(list) do
      local q = ns.Logic.quest(nxt)
      if q and startsAt(q, "npc:" .. speaker) and facts.fits(nxt) ~= false then
        return { questID = nxt, title = ns.Rows.questName(nxt) }
      end
    end
    return nil
  end
  return facts
end

-- ---------------------------------------------------------------------------------------------
-- Following the game
-- ---------------------------------------------------------------------------------------------

local told -- the page kind BASTIANS_QUEST_TALK said last
function TW.Tell(kind)
  if told ~= kind and mod then
    told = kind
    mod:Fire("BASTIANS_QUEST_TALK", kind)
  end
end

local function gameTakesOver()
  TW.Tell(nil)
  TV.Hide()
  B.Compat.TalkVeil(false)
  if win and win.frame:IsShown() then
    hiding = true
    win:Hide()
    hiding = false
  end
end

local function look()
  local read = Follow.Read()
  if not read then
    -- neither of the game's windows is open: the talk is over
    if visit then
      TW.Trace("ended: the game's window closed")
    end
    visit = nil
    gameTakesOver()
    TW.Undock()
    Follow.Ended()
    return
  end
  if not Follow.Owns("Quests.Talk") then
    -- the talk is another follower's (the Orbiter's quiet talk): stand aside, never unveil
    TW.Tell(nil)
    TV.Hide()
    if win and win.frame:IsShown() then
      hiding = true
      win:Hide()
      hiding = false
    end
    TW.Undock()
    return
  end
  if not visit then
    visit = { game = B.Compat.ModifierDown(profile().pauseKey or "shift") or nil }
  end
  local ours = Talk.Ours(read)
  if visit.game or not ours then
    -- the pause key or "The game's window" on a quest talk, a quest page we do not know: the
    -- game's window with ours docked beside it; a talk without a quest: the game's alone
    gameTakesOver()
    if read.page == "unknown" then
      TW.Dock(read, "new")
    elseif ours then
      TW.Dock(read, "asked")
    else
      TW.Undock()
    end
    return
  end
  if not B.Compat.TalkVeil(true) then
    gameTakesOver() -- a fight: nothing of the game's is hidden then
    TW.Dock(read, "fight")
    return
  end
  if read.page ~= "reward" then
    visit.choice = nil
  end
  visit.read = read
  if not win then
    build()
  end
  TW.Undock()
  if not win.frame:IsShown() then
    visit.signature = nil
    win:Show()
  end
  TW.Render()
  TW.Step()
end

-- Looks at the game's windows and shows, redraws or hides ours. Anything that goes wrong shows
-- the game's own window: the player is never left without a button that works.
function TW.Update()
  if not (mod and mod:IsEnabled()) then
    return
  end
  local ok, err = xpcall(look, function(e)
    return tostring(e)
  end)
  if not ok then
    TW.Trace("error: " .. tostring(err))
    visit = visit or {}
    visit.game = true
    gameTakesOver()
    pcall(TW.Dock, Follow.Read(), "error") -- the person beside the game's window, where it can
    mod:Log("error", "the quest window: %s", tostring(err))
  end
end

-- Something of the game's windows changed (Core's hooks, the visit's events): look once the
-- frame's scripts have run. A hand-in can become the next offer within one frame.
function TW.Changed()
  if mod and mod:IsEnabled() then
    mod:Coalesce("talk", 0.01, TW.Update)
  end
end

-- A run ends: why it stopped stays in the foot while the page stays ("done" says nothing).
local function stopRun(why)
  if not (visit and visit.run) then
    return
  end
  visit.run = nil
  visit.note = why ~= "done" and { why = why, signature = visit.signature } or nil
  if win and TW.page then
    drawButtons(TW.page)
  end
end

-- One step of a run on the page the game shows now, once per page: a press waits for the game
-- to move on, and a game that does not move on within TW.RUN_WAIT stops it.
function TW.Step()
  local run = visit and visit.run
  if not run then
    return
  end
  if B.Compat.ModifierDown(profile().pauseKey or "shift") then
    stopRun("pause")
    return
  end
  if run.acted == visit.signature then
    if GetTime() - (run.actedAt or 0) > TW.RUN_WAIT then
      stopRun("unexpected")
    end
    return
  end
  run.choice = visit.choice
  local step = Talk.Queue(visit.read, TW.page, run)
  if step.act == "stop" then
    stopRun(step.why)
    return
  elseif step.act == "wait" then
    return
  end
  run.acted, run.actedAt = visit.signature, GetTime()
  if step.act == "select" then
    Follow.Select(step.row)
  elseif step.act == "press" then
    Follow.Press(step.key)
  end
  if Talk.RunDone(run) then
    visit.run = nil -- the last press: nothing waits for the next page
  end
  TW.Changed()
end

local function startRun(plan, current)
  visit.note = nil
  visit.run = { plan = plan, current = current }
  drawButtons(TW.page)
  TW.Step()
end

function TW.Press(spec)
  if spec.enabled == false or not visit then
    return false
  end
  if visit.run then
    stopRun("done") -- a button of the player's ends a run
  end
  local page = TW.page or {}
  if spec.id == "takeall" then
    local plan = {}
    for i, e in ipairs(page.plan or {}) do
      plan[i] = { questID = e.questID, title = e.title, status = e.status }
    end
    startRun(plan)
    return true
  elseif spec.id == "handnext" and page.next then
    local quest = page.quest or {}
    local nxt = { questID = page.next.questID, title = page.next.title, status = "take" }
    local now = { questID = quest.id, title = quest.title, status = "ready", follow = nxt }
    startRun({ now, nxt }, now)
    return true
  end
  if spec.id == "acceptroute" and page.quest and page.quest.id then
    routeAfter = { questID = page.quest.id, ["until"] = GetTime() + TW.ROUTE_WAIT }
  end
  local game = visit.read and visit.read.buttons and visit.read.buttons[spec.key] or nil
  local pressed = Follow.Press(spec.key)
  TW.Trace(
    string.format(
      "press %s %s -> %s (game's button %s)",
      tostring(spec.id),
      tostring(spec.key),
      tostring(pressed),
      game and string.format("visible %s enabled %s", tostring(game.visible), tostring(game.enabled))
        or "unknown"
    )
  )
  TW.Changed()
  return pressed
end

-- "Accept and route there": the quest is in the log, so its places are where it is done.
function TW.QuestsChanged()
  if not routeAfter then
    return
  end
  if GetTime() > routeAfter["until"] then
    routeAfter = nil
  elseif ns.State.IsInLog(routeAfter.questID) then
    local ref = "quest:" .. routeAfter.questID
    routeAfter = nil
    mod:Coalesce("talk.route", 0.1, function()
      B:RunAction("route.to", ref, { source = "quests.talk" })
    end)
  end
end

function TW.Choose(index)
  if not (visit and index) then
    return
  end
  visit.choice = index
  Follow.Choose(index)
  TW.Render()
end

-- "The game's window": the game's own window for the rest of this talk.
function TW.ShowGame()
  if visit then
    visit.game = true
  end
  TW.Update()
end

-- Our window was closed (its button, ESC): the talk ends in the game too.
function TW.Closed()
  if hiding or not visit then
    return
  end
  -- who closed it: the close button, Escape, a parent hidden (the call that hid the window)
  local stack = rawget(_G, "debugstack")
  local where = type(stack) == "function" and stack(2, 6, 0) or ""
  local lines = string.gsub(where, "%s*\n%s*", " | ") -- one line in the trace
  TW.Trace("closed, the game's window goes too: " .. lines)
  B.Compat.TalkVeil(false)
  visit = nil
  Follow.Press("close")
end

-- The window's parts (tests).
function TW.Parts()
  return parts
end

function TW.IsShown()
  return win ~= nil and win.frame:IsShown()
end

-- Whether "Take all that fit" or "Hand in and take the next step" is at work (tests).
function TW.Running()
  return visit ~= nil and visit.run ~= nil
end

function TW.Attach(self)
  mod = self
  B.Compat.TalkWatch(TW.Changed)
  for _, event in ipairs({
    "GOSSIP_SHOW",
    "GOSSIP_CLOSED",
    "QUEST_GREETING",
    "QUEST_DETAIL",
    "QUEST_PROGRESS",
    "QUEST_COMPLETE",
    "QUEST_FINISHED",
    "BAG_UPDATE_DELAYED",
    "PLAYER_REGEN_ENABLED",
  }) do
    self:RegisterEvent(event, TW.Changed)
  end
  self:RegisterEvent("ITEM_DATA_LOAD_RESULT", function()
    if TW.IsShown() then
      TW.Render(true) -- a reward's item is known now
    end
  end)
  self:On("BASTIANS_QUESTS_CHANGED", TW.QuestsChanged)
end

function TW.Detach()
  visit, routeAfter = nil, nil
  gameTakesOver()
  TW.Undock()
end
