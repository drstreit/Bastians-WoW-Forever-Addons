-- Bastian's Chat, the Rules window (ADR 0094 §5, chat.md "Word rules"; the approved board's
-- screen "Words"; plan-chat-reboot.md CR3): the word rules as a table (rule, words, where, tile,
-- inbox, colour, alarm), "+ New word rule", and the chosen rule's editor: its name, how it
-- matches, where it looks, its words as chips, what a hit does, its colour, and a line as it will
-- look. Its other tab, "Inbox and alarms" (CR4), is RulesLevels.lua; "Junk" comes with CR7.
-- RuleBook keeps the rules.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local WordRules, RuleBook = ns.WordRules, ns.RuleBook

local RulesWindow = {}
ns.RulesWindow = RulesWindow

-- lengths in game units (the board's screen "Words", 1 unit = 1.2 px there)
RulesWindow.W, RulesWindow.H = 720, 480
RulesWindow.MIN_W, RulesWindow.MIN_H = 660, 440
RulesWindow.PAD_X = 12
RulesWindow.HEAD_H = 23 -- the table's head
RulesWindow.ROW_H, RulesWindow.ROW_TALL = 24, 34 -- a rule's row; the built-in one's two lines
RulesWindow.ROWS = 5 -- rows the table shows before it scrolls
RulesWindow.ROWS_MIN = 2
-- where the table's columns begin, from its left
RulesWindow.COLS = { rule = 6, words = 98, where = 340, tile = 493, inbox = 528, colour = 576, alarm = 630 }
RulesWindow.ED_PAD_X, RulesWindow.ED_PAD_Y = 12, 10 -- the editor's box
RulesWindow.ED_X = 71 -- where the editor's rows begin, right of their labels
RulesWindow.ED_GAP = 8 -- between two of its rows
RulesWindow.CHIP_H = 20
RulesWindow.SWATCH = 16
-- a rule's place in words (Board.WhereWord): the kinds the "where" menu offers
RulesWindow.KINDS = { "whisper", "group", "guild", "nearby", "public", "game" }
RulesWindow.COLOUR_WORDS =
  { amber = "Amber", red = "Red", slate = "Slate", violet = "Violet", moss = "Moss", gold = "Gold" }
RulesWindow.SAMPLE_NAME = "Wynn" -- who says the editor's sample line (invented)
-- the window's tabs in the board's order, each with the head's hint
RulesWindow.TABS = {
  {
    id = "levels",
    label = "Inbox and alarms",
    hint = "A new channel follows its kind. Right-click a tile for an exception.",
  },
  { id = "words", label = "Word rules", hint = "Right-click a line in the chat: Watch a word." },
}

local win -- the window (Bastians.UI.Window)
local parts = {} -- its parts
local state = { sel = nil, adding = false, tab = "words" }

local function token(colour)
  return RuleBook.Token(colour)
end

-- A rule's name as the table and the board show it.
function RulesWindow.NameOf(rule)
  return rule.builtin and L["Your name"] or rule.name or ""
end

-- Where a rule looks, in words: "everywhere", or its places.
function RulesWindow.WhereWords(rule)
  if type(rule.where) ~= "table" then
    return L["everywhere"]
  end
  local out = {}
  for _, key in ipairs(rule.where) do
    out[#out + 1] = ns.Board.WhereWord(key)
  end
  return table.concat(out, ", ")
end

function RulesWindow.Selected()
  local rule = state.sel ~= nil and RuleBook.Get(state.sel) or nil
  if not rule then
    rule = RuleBook.All()[1]
    state.sel = rule and rule.id or nil
  end
  return rule
end

-- ---------------------------------------------------------------------------------------------
-- The table's rows
-- ---------------------------------------------------------------------------------------------

local function caps(parent, text)
  local fs = S.SetRole(S.text(parent, 11, S.C.muted), "bookCaps")
  fs:SetText(S.SmallCaps(text))
  return fs
end

local function cell(f, size, role)
  local fs = S.SetRole(S.text(f, size or 12, S.C.text), role or "bookSans")
  fs:SetWordWrap(false)
  fs:SetJustifyH("LEFT")
  return fs
end

local function makeRow(parent)
  local f = CreateFrame("Button", nil, parent)
  f.sel = S.fill(f, S.C.accent, "BACKGROUND")
  S.tint(f.sel, S.C.accent, 0)
  f.hl = S.fill(f, S.C.hover, "HIGHLIGHT")
  f.line = S.fill(f, S.C.line, "BORDER")
  f.line:ClearAllPoints()
  f.line:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  f.line:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  f.line:SetHeight(1)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(16, 16)
  f.name = cell(f)
  f.small = cell(f, 11)
  f.words = cell(f)
  f.where = cell(f)
  f.tile = cell(f)
  f.inbox = cell(f)
  f.swatch = CreateFrame("Frame", nil, f)
  f.swatch:SetSize(13, 13)
  f.swatch.fill = S.roundFill(f.swatch, S.C.ruleAmber, 3)
  f.alarmTag = CreateFrame("Frame", nil, f)
  f.alarmTag:SetHeight(16)
  f.alarmTag.ground = S.roundFill(f.alarmTag, S.C.accent, 3)
  f.alarmTag.text = S.SetRole(S.text(f.alarmTag, 11, S.C.accent), "bookCaps")
  f.alarmTag.text:SetPoint("CENTER", f.alarmTag, "CENTER", 0, 0)
  f.off = cell(f)
  f:SetScript("OnClick", function(self)
    if self.item then
      RulesWindow.Select(self.item.rule.id)
    end
  end)
  return f
end

local function yesNo(fs, f, on)
  fs:SetText(on and L["yes"] or L["no"])
  S.ink(fs, S.Tok(f, on and "accent" or "dim"))
end

-- item = { kind = "rule", rule }
local function fillRow(f, item, width)
  local rule = item.rule
  local C = RulesWindow.COLS
  f.item = item
  local h = rule.builtin and RulesWindow.ROW_TALL or RulesWindow.ROW_H
  local chosen = state.sel == rule.id
  S.tint(f.sel, S.Tok(f, "accent"), chosen and 0.08 or 0)
  S.tint(f.line, S.Tok(f, "line"), 0.55)
  local function at(region, x, dy)
    region:ClearAllPoints()
    region:SetPoint("LEFT", f, "LEFT", x, dy or 0)
  end
  local nameX = C.rule
  if rule.builtin then
    f.icon:Hide()
  else
    f.icon:SetTexture(B.UI.IconTexture(rule.colour and ("rule_" .. rule.colour) or "track"))
    at(f.icon, C.rule)
    f.icon:Show()
    nameX = C.rule + 16 + 6
  end
  f.name:SetText(RulesWindow.NameOf(rule))
  f.name:SetWidth(C.words - nameX - 6)
  S.ink(f.name, S.Tok(f, "text"))
  at(f.name, nameX, rule.builtin and 7 or 0)
  if rule.builtin then
    f.small:SetText(L["built in"])
    S.ink(f.small, S.Tok(f, "dim"))
    at(f.small, nameX, -7)
    f.small:Show()
  else
    f.small:Hide()
  end
  f.words:SetText(table.concat(rule.words or {}, ", "))
  f.words:SetWidth(C.where - C.words - 8)
  S.ink(f.words, S.Tok(f, #rule.words > 0 and "text" or "dim"))
  if #rule.words == 0 then
    f.words:SetText(L["no word yet"])
  end
  at(f.words, C.words)
  f.where:SetText(RulesWindow.WhereWords(rule))
  f.where:SetWidth(C.tile - C.where - 8)
  at(f.where, C.where)
  yesNo(f.tile, f, rule.tile)
  at(f.tile, C.tile)
  yesNo(f.inbox, f, rule.inbox)
  at(f.inbox, C.inbox)
  local tok = token(rule.colour)
  if tok then
    S.tint(f.swatch.fill, S.Tok(f, tok), 1)
    at(f.swatch, C.colour)
    f.swatch:Show()
  else
    f.swatch:Hide()
  end
  f.alarmTag:Hide()
  f.off:Hide()
  if rule.alarm == "notice" or rule.alarm == "alarm" then
    local loud = rule.alarm == "alarm"
    f.alarmTag.text:SetText(S.LabelCaps(f.alarmTag.text, loud and L["Alarm"] or L["Notice"]))
    S.ink(f.alarmTag.text, S.Tok(f, loud and "chatNew" or "accent"))
    S.tint(f.alarmTag.ground, S.Tok(f, loud and "chatNewRule" or "accent"), loud and 0.26 or 0.22)
    f.alarmTag:SetWidth(math.floor((f.alarmTag.text:GetStringWidth() or 30) + 12 + 0.5))
    at(f.alarmTag, C.alarm)
    f.alarmTag:Show()
  else
    f.off:SetText(L["off"])
    S.ink(f.off, S.Tok(f, "dim"))
    at(f.off, C.alarm)
    f.off:Show()
  end
  f:SetWidth(width)
  return h
end

RulesWindow.ROW_KINDS = { rule = { make = makeRow, fill = fillRow } }

-- ---------------------------------------------------------------------------------------------
-- The editor's parts
-- ---------------------------------------------------------------------------------------------

-- A word's chip: the word in the rule's colour on a fifth of it, an x at its right that takes
-- the word out.
local function newChip(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetHeight(RulesWindow.CHIP_H)
  c.fill = S.roundFill(c, S.C.accent, "pill")
  c.text = S.SetRole(S.text(c, 11, S.C.text), "bookSans")
  c.text:SetWordWrap(false)
  c.text:SetPoint("LEFT", c, "LEFT", 8, 0)
  c.x = CreateFrame("Button", nil, c)
  c.x:SetSize(16, RulesWindow.CHIP_H)
  c.x:SetPoint("RIGHT", c, "RIGHT", -2, 0)
  c.x.label = S.SetRole(S.text(c.x, 11, S.C.text), "bookSans")
  c.x.label:SetPoint("CENTER", c.x, "CENTER", 0, 0)
  c.x.label:SetText("x")
  c.x.tip = L["Take this word out"]
  c.x:SetScript("OnEnter", S.TipEnter)
  c.x:SetScript("OnLeave", S.TipLeave)
  c.x:SetScript("OnClick", function(self)
    RulesWindow.RemoveWord(self:GetParent().index)
  end)
  return c
end

-- Draws a chip; `fixed`: a word that cannot go (the character's own name). -> its width.
local function fillChip(c, word, index, tok, fixed)
  c.index = index
  c.text:SetText(word)
  local colour = tok and S.Tok(c, tok) or S.Tok(c, "text")
  S.ink(c.text, colour)
  S.ink(c.x.label, colour)
  S.tint(c.fill, tok and S.Tok(c, tok) or S.Tok(c, "line"), tok and 0.22 or 0.5)
  c.x:SetShown(not fixed)
  local w = math.floor(8 + (c.text:GetStringWidth() or 30) + (fixed and 8 or 20) + 0.5)
  c:SetWidth(w)
  c.fill:Layout()
  c:Show()
  return w
end

local function newSwatch(parent, colour)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(RulesWindow.SWATCH, RulesWindow.SWATCH)
  b.colour = colour
  b.ring = CreateFrame("Frame", nil, b)
  b.ring:SetPoint("TOPLEFT", b, "TOPLEFT", -3, 3)
  b.ring:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 3, -3)
  b.ring:SetSize(RulesWindow.SWATCH + 6, RulesWindow.SWATCH + 6)
  b.ring.edges = S.roundEdges(b.ring, S.C.text, 5)
  b.ring:Hide()
  if colour then
    b.fill = S.roundFill(b, S.C[token(colour)], 4)
  else
    b.edges = S.roundEdges(b, S.C.line, 4) -- no colour: an empty square
  end
  b.tip = colour and L[RulesWindow.COLOUR_WORDS[colour]] or L["No colour"]
  b.tipNow = true
  b:SetScript("OnEnter", S.TipEnter)
  b:SetScript("OnLeave", S.TipLeave)
  b:SetScript("OnClick", function(self)
    RulesWindow.Set("colour", self.colour)
  end)
  return b
end

local function seg(parent, items, onChange)
  return S.segmented(parent, {
    items = items,
    height = 20,
    pad = 8,
    radius = "pill",
    quiet = true,
    size = 11,
    role = "bookSans",
    onChange = function(_, id)
      onChange(id)
    end,
  })
end

local function small(parent, spec)
  spec.boxed, spec.height, spec.pad, spec.size, spec.role = true, 18, 7, 11, "bookSans"
  return S.action(parent, spec)
end

-- A line of the editor's own inputs: the kit's search box, plain, 20 high.
local function input(parent, hint, width)
  local box = S.search(parent, hint, true)
  box:SetSize(width, 20)
  box:SetTextInsets(8, 8, 0, 0)
  box.clear:Hide()
  box.tip = nil
  return box
end

local function buildEditor(c)
  local ed = CreateFrame("Frame", nil, c)
  ed.ground = S.roundFill(ed, S.C.panel, 5)
  ed.edges = S.roundEdges(ed, S.C.line, 5)
  ed.labels = {}
  for _, key in ipairs({ "name", "match", "where", "words", "does", "alarm", "colour", "looks like" }) do
    ed.labels[key] = caps(ed, L[key])
  end
  ed.name = input(ed, L["the rule's name"], 150)
  ed.name:SetScript("OnTextChanged", function(self)
    self.hint:SetShown((self:GetText() or "") == "")
    self.clear:Hide()
  end)
  local function commitName(self)
    local rule = RulesWindow.Selected()
    local text = self:GetText() or ""
    if rule and not rule.builtin and text ~= rule.name then
      RulesWindow.Set("name", text)
    end
  end
  ed.name:SetScript("OnEnterPressed", function(self)
    commitName(self)
    self:ClearFocus()
  end)
  ed.name:SetScript("OnEditFocusLost", commitName)
  ed.match = seg(ed, {
    { id = "word", label = L["Whole word"] },
    { id = "contains", label = L["Contains"] },
  }, function(id)
    RulesWindow.Set("match", id)
  end)
  ed.where = S.action(ed, {
    label = L["everywhere"],
    menu = true,
    boxed = true,
    height = 20,
    size = 11,
    pad = 7,
    role = "bookSans",
    onClick = function(self)
      RulesWindow.WhereMenu(self)
    end,
  })
  ed.chips = {}
  ed.add = CreateFrame("Button", nil, ed)
  ed.add:SetHeight(RulesWindow.CHIP_H)
  ed.add.spec = { dashed = true }
  ed.add.edges = S.roundEdges(ed.add, S.C.line, "pill")
  ed.add.text = S.SetRole(S.text(ed.add, 11, S.C.muted), "bookSans")
  ed.add.text:SetPoint("CENTER", ed.add, "CENTER", 0, 0)
  ed.add.text:SetText(L["+ word"])
  ed.add:SetScript("OnClick", function()
    RulesWindow.AddingWord(true)
  end)
  ed.word = input(ed, L["a word or a short phrase"], 150)
  ed.word:SetScript("OnTextChanged", function(self)
    self.hint:SetShown((self:GetText() or "") == "")
    self.clear:Hide()
  end)
  ed.word:SetScript("OnEnterPressed", function(self)
    local text = self:GetText() or ""
    if text:find("%S") then
      self:SetText("")
      RulesWindow.AddWord(text) -- the line stays for the next word
    else
      RulesWindow.AddingWord(false)
    end
  end)
  ed.word:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    RulesWindow.AddingWord(false)
  end)
  ed.word:SetScript("OnEditFocusLost", function(self)
    local text = self:GetText() or ""
    self:SetText("")
    if state.adding then
      state.adding = false
      if text:find("%S") then
        RulesWindow.AddWord(text)
      else
        RulesWindow.Draw()
      end
    end
  end)
  ed.word:Hide()
  ed.tile = S.toggle(ed, {
    onChange = function(_, on)
      RulesWindow.Set("tile", on)
    end,
  })
  ed.tileText = cell(ed)
  ed.tileText:SetText(L["Own tile on the board"])
  ed.inbox = S.toggle(ed, {
    onChange = function(_, on)
      RulesWindow.Set("inbox", on)
    end,
  })
  ed.inboxText = cell(ed)
  ed.inboxText:SetText(L["Hits go to the Inbox"])
  ed.alarm = seg(ed, {
    { id = "off", label = L["Off"] },
    { id = "notice", label = L["Notice"] },
    { id = "alarm", label = L["Alarm"] },
  }, function(id)
    RulesWindow.Set("alarm", id)
  end)
  ed.swatches = { newSwatch(ed, nil) }
  for _, colour in ipairs(WordRules.COLOURS) do
    ed.swatches[#ed.swatches + 1] = newSwatch(ed, colour)
  end
  ed.up = small(ed, {
    label = L["Higher"],
    tip = L["A higher rule wins a word two rules share"],
    onClick = function()
      RulesWindow.Move(-1)
    end,
  })
  ed.down = small(ed, {
    label = L["Lower"],
    tip = L["A higher rule wins a word two rules share"],
    onClick = function()
      RulesWindow.Move(1)
    end,
  })
  ed.delete = small(ed, {
    label = L["Delete rule"],
    onClick = function()
      RulesWindow.Delete()
    end,
  })
  ed.tag = CreateFrame("Frame", nil, ed)
  ed.tag.bg = S.roundFill(ed.tag, S.C.chanChannel, 3)
  ed.tag.text = S.SetRole(S.text(ed.tag, 10.5, S.C.chanChannel), "bookCaps")
  ed.tag.text:SetPoint("CENTER", ed.tag, "CENTER", 0, 0)
  ed.prev = ed:CreateFontString(nil, "ARTWORK")
  ed.prev:SetJustifyH("LEFT")
  ed.prev:SetWordWrap(false)
  ed.note = S.SetRole(S.text(ed, 11, S.C.dim), "bookSans")
  ed.note:SetJustifyH("LEFT")
  ed.note:SetWordWrap(true)
  return ed
end

local function build()
  local m = ns.mod
  local char = m.db.char
  char.rulesWin = type(char.rulesWin) == "table" and char.rulesWin or {} -- its place and size
  win = B.UI.Window("BastiansChatRules", {
    module = "Chat",
    title = L["Bastian's Chat · Rules"],
    width = RulesWindow.W,
    height = RulesWindow.H,
    minWidth = RulesWindow.MIN_W,
    minHeight = RulesWindow.MIN_H,
    db = char.rulesWin,
    strata = "DIALOG",
    onResize = function(_, sizing)
      if not sizing then
        RulesWindow.Layout()
        RulesWindow.Draw()
      end
    end,
  })
  local head = win.head
  parts.pic = head:CreateTexture(nil, "ARTWORK")
  parts.pic:SetSize(16, 16)
  parts.pic:SetTexture(B.UI.Pictogram("settings") or B.UI.GLYPH_PATHS.track)
  S.tint(parts.pic, S.C.accent, 1)
  parts.title = S.SetRole(S.text(head, 13, S.C.accent), "bookCaps")
  parts.title:SetText(L["Rules"])
  parts.tabs = {}
  for _, tab in ipairs(RulesWindow.TABS) do
    local b = CreateFrame("Button", nil, head)
    b:SetHeight(22)
    b.id = tab.id
    b.fill = S.roundFill(b, S.C.accent, 4)
    b.text = S.SetRole(S.text(b, 12, S.C.bg), "bookCaps")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.text:SetText(S.LabelCaps(b.text, L[tab.label]))
    b:SetScript("OnClick", function(self)
      RulesWindow.ShowTab(self.id)
    end)
    parts.tabs[tab.id] = b
  end
  parts.hint = S.SetRole(S.text(head, 11, S.C.muted), "bookSans")
  parts.hint:SetWordWrap(false)
  parts.hint:SetJustifyH("RIGHT")
  local c = win.content
  parts.table = CreateFrame("Frame", nil, c)
  parts.heads = {}
  for _, key in ipairs({ "rule", "words", "where", "tile", "inbox", "colour", "alarm" }) do
    parts.heads[key] = caps(parts.table, L[key])
  end
  parts.headLine = S.fill(parts.table, S.C.line, "BORDER")
  parts.area = CreateFrame("Frame", nil, parts.table)
  parts.list = B.UI.VirtualList.New(parts.area, { kinds = RulesWindow.ROW_KINDS })
  parts.new = CreateFrame("Button", nil, c)
  parts.new:SetHeight(16)
  parts.new.text = S.SetRole(S.text(parts.new, 11, S.C.accent), "bookSans")
  parts.new.text:SetPoint("LEFT", parts.new, "LEFT", 0, 0)
  parts.new.text:SetText(L["+ New word rule"])
  parts.new:SetScript("OnClick", function()
    RulesWindow.New()
  end)
  parts.ed = buildEditor(c)
  win.frame:HookScript("OnShow", function()
    RulesWindow.Layout()
    RulesWindow.Draw()
  end)
  win.frame:HookScript("OnHide", function()
    state.adding = false
    RuleBook.Sweep() -- a new rule left without a word goes
  end)
  ns.View.Dress(win)
end

-- ---------------------------------------------------------------------------------------------
-- Laying it out
-- ---------------------------------------------------------------------------------------------

local function contentSize()
  local frame = win.frame
  local top, side, bottom = win:Insets()
  return math.max(0, (frame:GetWidth() or 0) - 2 * side), math.max(0, (frame:GetHeight() or 0) - top - bottom)
end

local function layHead()
  local head = win.head
  local x = win:HeadStart()
  parts.pic:ClearAllPoints()
  parts.pic:SetPoint("LEFT", head, "LEFT", x, 0)
  x = x + 16 + 7
  parts.title:ClearAllPoints()
  parts.title:SetPoint("LEFT", head, "LEFT", x, 0)
  x = x + (parts.title:GetStringWidth() or 40) + 7
  for _, tab in ipairs(RulesWindow.TABS) do
    local b = parts.tabs[tab.id]
    local on = state.tab == tab.id
    local w = math.floor((b.text:GetStringWidth() or 60) + 20 + 0.5)
    b:SetWidth(w)
    b:ClearAllPoints()
    b:SetPoint("LEFT", head, "LEFT", x, 0)
    S.tint(b.fill, S.Tok(b, "accent"), on and 1 or 0)
    S.ink(b.text, S.Tok(b, on and "bg" or "muted"))
    if on then
      parts.hint:SetText(L[tab.hint])
    end
    x = x + w + 2
  end
  local first, room = win:HeadEnd()
  parts.hint:ClearAllPoints()
  if first then
    parts.hint:SetPoint("RIGHT", first, "LEFT", -8, 0)
  else
    parts.hint:SetPoint("RIGHT", head, "RIGHT", -(room or 10), 0)
  end
end

-- The editor's rows from its top; returns its height. Its chips wrap.
local function layEditor(width)
  local ed = parts.ed
  local rule = RulesWindow.Selected()
  local X, GAP = RulesWindow.ED_X, RulesWindow.ED_GAP
  local right = width - RulesWindow.ED_PAD_X
  local y = RulesWindow.ED_PAD_Y
  local function label(key, rowH, x)
    local fs = ed.labels[key]
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", ed, "TOPLEFT", x or RulesWindow.ED_PAD_X, -(y + rowH / 2))
    fs:Show()
    return (x or RulesWindow.ED_PAD_X) + (fs:GetStringWidth() or 30) + 6
  end
  local function put(widget, x, rowH)
    widget:ClearAllPoints()
    widget:SetPoint("LEFT", ed, "TOPLEFT", x, -(y + rowH / 2))
    return x + (widget:GetWidth() or 0)
  end
  -- name, match, where
  label("name", 20)
  local x = put(ed.name, X, 20) + 10
  x = label("match", 20, x)
  x = put(ed.match, x, 20) + 10
  x = label("where", 20, x)
  put(ed.where, x, 20)
  y = y + 20 + GAP
  -- words: the chips, then "+ word" or the line a word is typed into
  label("words", RulesWindow.CHIP_H)
  local cx = X
  local flow = { ed.add }
  for _, chip in ipairs(ed.chips) do
    if chip:IsShown() then
      table.insert(flow, #flow, chip)
    end
  end
  if state.adding then
    flow[#flow] = ed.word
  end
  for _, widget in ipairs(flow) do
    local w = widget:GetWidth() or 60
    if cx > X and cx + w > right then
      cx = X
      y = y + RulesWindow.CHIP_H + 4
    end
    put(widget, cx, RulesWindow.CHIP_H)
    cx = cx + w + 6
  end
  y = y + RulesWindow.CHIP_H + GAP
  -- does: its tile, the Inbox, the alarm
  label("does", 20)
  x = put(ed.tile, X, 20) + 6
  put(ed.tileText, x, 20)
  x = x + (ed.tileText:GetStringWidth() or 120) + 10
  x = put(ed.inbox, x, 20) + 6
  put(ed.inboxText, x, 20)
  x = x + (ed.inboxText:GetStringWidth() or 120) + 10
  x = label("alarm", 20, x)
  put(ed.alarm, x, 20)
  y = y + 20 + GAP
  -- colour; the rule's order and its end at the right
  label("colour", RulesWindow.SWATCH)
  x = X
  for _, sw in ipairs(ed.swatches) do
    put(sw, x, RulesWindow.SWATCH)
    x = x + RulesWindow.SWATCH + 6
  end
  local rx = right
  for _, b in ipairs({ ed.delete, ed.down, ed.up }) do
    if b:IsShown() then
      b:ClearAllPoints()
      b:SetPoint("RIGHT", ed, "TOPLEFT", rx, -(y + RulesWindow.SWATCH / 2))
      rx = rx - (b:GetWidth() or 50) - 6
    end
  end
  y = y + RulesWindow.SWATCH + GAP
  -- looks like
  label("looks like", 17)
  x = X
  if ed.tag:IsShown() then
    x = put(ed.tag, X, 17) + 5
  end
  put(ed.prev, x, 17)
  ed.prev:SetWidth(math.max(40, right - x))
  y = y + 17 + GAP
  ed.note:ClearAllPoints()
  ed.note:SetPoint("TOPLEFT", ed, "TOPLEFT", X, -y)
  ed.note:SetWidth(math.max(40, right - X))
  y = y + math.max(12, ed.note:GetStringHeight() or 12)
  local h = math.floor(y + RulesWindow.ED_PAD_Y + 0.5)
  ed:SetSize(width, h)
  ed.ground:Layout()
  ed.edges:Layout()
  ed.labels.name:SetShown(rule ~= nil)
  return h
end

function RulesWindow.Layout()
  if not win then
    return
  end
  layHead()
  local cw, ch = contentSize()
  -- the tab shown: the levels' page (RulesLevels), or the word rules' table and editor
  local levels = state.tab == "levels"
  for _, part in ipairs({ parts.table, parts.new, parts.ed }) do
    part:SetShown(not levels)
  end
  if levels then
    local pane = ns.RulesLevels.Build(win.content)
    pane:ClearAllPoints()
    pane:SetPoint("TOPLEFT", win.content, "TOPLEFT", 0, 0)
    pane:Show()
    ns.RulesLevels.Layout(cw, ch)
    return
  elseif ns.RulesLevels.Pane() then
    ns.RulesLevels.Pane():Hide()
  end
  local pad = RulesWindow.PAD_X
  local width = math.max(0, cw - 2 * pad)
  local edH = layEditor(width)
  -- the table takes what the editor leaves: five rows as drawn, never fewer than two
  local newH = 16
  local room = ch - 4 - RulesWindow.HEAD_H - 8 - newH - 8 - edH - 10
  local rowsH = math.max(
    RulesWindow.ROWS_MIN * RulesWindow.ROW_H,
    math.min(room, RulesWindow.ROWS * RulesWindow.ROW_H + 10)
  )
  local c = win.content
  parts.table:ClearAllPoints()
  parts.table:SetPoint("TOPLEFT", c, "TOPLEFT", pad, -4)
  parts.table:SetSize(width, RulesWindow.HEAD_H + rowsH)
  for key, fs in pairs(parts.heads) do
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", parts.table, "TOPLEFT", RulesWindow.COLS[key], -(RulesWindow.HEAD_H / 2 + 1))
  end
  parts.headLine:ClearAllPoints()
  parts.headLine:SetPoint("TOPLEFT", parts.table, "TOPLEFT", 0, -(RulesWindow.HEAD_H - 1))
  parts.headLine:SetPoint("TOPRIGHT", parts.table, "TOPRIGHT", 0, -(RulesWindow.HEAD_H - 1))
  parts.headLine:SetHeight(1)
  parts.area:ClearAllPoints()
  parts.area:SetPoint("TOPLEFT", parts.table, "TOPLEFT", 0, -RulesWindow.HEAD_H)
  parts.area:SetSize(width, rowsH)
  parts.list.scroll:SetSize(math.max(1, width - B.UI.VirtualList.BAR_ROOM), rowsH)
  parts.list:Layout()
  local y = 4 + RulesWindow.HEAD_H + rowsH + 8
  parts.new:ClearAllPoints()
  parts.new:SetPoint("TOPLEFT", c, "TOPLEFT", pad, -y)
  parts.new:SetWidth(math.floor((parts.new.text:GetStringWidth() or 90) + 4 + 0.5))
  y = y + newH + 8
  parts.ed:ClearAllPoints()
  parts.ed:SetPoint("TOPLEFT", c, "TOPLEFT", pad, -y)
end

-- ---------------------------------------------------------------------------------------------
-- Drawing it
-- ---------------------------------------------------------------------------------------------

-- A line as the chosen rule will mark it: its first word in a sentence of someone's, in the
-- rule's colour with the diamond, "via <rule>" where its hits go to the Inbox.
function RulesWindow.Preview(rule, frame)
  local word = rule.words[1]
  if not word then
    return ""
  end
  local text = L["%s: anyone for %s tonight?"]:format(RulesWindow.SAMPLE_NAME, word)
  local found =
    WordRules.Scan(WordRules.Compile({ { id = rule.id, words = { word }, match = "contains" } }), text, nil)
  -- the last span is the word's (the speaker's name may hold it too)
  local spans = found and { found.spans[#found.spans] } or {}
  text = WordRules.Mark(text, spans, function()
    return RuleBook.LookOf(frame, rule)
  end)
  if rule.inbox and not rule.builtin then
    text = text .. RuleBook.ViaText(frame, rule)
  end
  return text
end

-- The names of the built-in rule that cannot go: the character and the alts (the words added can).
local function fixedNames()
  local own = {}
  local levels = ns.Board.LevelSettings()
  for _, word in ipairs(levels.names or {}) do
    own[WordRules.Fold(word)] = true
  end
  return own
end

local function drawEditor()
  local ed = parts.ed
  local rule = RulesWindow.Selected()
  if not rule then
    ed:Hide()
    return
  end
  ed:Show()
  local builtin = rule.builtin == true
  local tok = token(rule.colour)
  if not ed.name:HasFocus() then
    ed.name:SetText(RulesWindow.NameOf(rule))
  end
  ed.name.hint:SetShown((ed.name:GetText() or "") == "")
  ed.name:EnableMouse(not builtin) -- the built-in rule's name is not the player's to change
  if builtin and ed.name:HasFocus() then
    ed.name:ClearFocus()
  end
  ed.name:SetAlpha(builtin and 0.6 or 1)
  ed.match:SetValue(rule.match)
  ed.match:SetAlpha(builtin and 0.6 or 1)
  ed.where:SetLabel(RulesWindow.WhereWords(rule))
  ed.where:SetAlpha(builtin and 0.6 or 1)
  -- the words
  local added = builtin and fixedNames() or nil
  for i, word in ipairs(rule.words) do
    local chip = ed.chips[i] or S.WithPalette(S.PaletteOf(ed), newChip, ed)
    ed.chips[i] = chip
    fillChip(chip, word, i, tok, builtin and not added[WordRules.Fold(word)])
  end
  for i = #rule.words + 1, #ed.chips do
    ed.chips[i]:Hide()
  end
  ed.add.text:SetText(builtin and L["+ name"] or L["+ word"])
  ed.add:SetWidth(math.floor((ed.add.text:GetStringWidth() or 40) + 16 + 0.5))
  ed.add.edges:Layout()
  S.dashEdges(ed.add)
  ed.add:SetShown(not state.adding)
  ed.word:SetShown(state.adding)
  -- what a hit does
  ed.tile:SetOn(rule.tile)
  ed.inbox:SetOn(rule.inbox)
  ed.inbox:SetAlpha(builtin and 0.6 or 1)
  ed.alarm:SetValue(rule.alarm)
  for _, sw in ipairs(ed.swatches) do
    local on = sw.colour == rule.colour
    sw.ring:SetShown(on)
    S.setEdges(sw.ring.edges, S.Tok(ed, "text"), 1)
    if sw.fill then
      S.tint(sw.fill, S.Tok(ed, token(sw.colour)), 1)
    end
  end
  local list = RuleBook.List()
  local _, index = WordRules.Find(list, rule.id)
  ed.delete:SetShown(not builtin)
  ed.up:SetShown(not builtin and index ~= nil and index > 1)
  ed.down:SetShown(not builtin and index ~= nil and index < #list)
  -- looks like
  local where = type(rule.where) == "table" and rule.where[1] or nil
  local tag = where and ns.Board.WhereWord(where) or L["General"]
  ed.tag.text:SetText(S.LabelCaps(ed.tag.text, tag))
  local tagTok = S.Tok(ed, "chanChannel")
  S.ink(ed.tag.text, tagTok)
  S.tint(ed.tag.bg, tagTok, 0.16)
  ed.tag:SetSize(math.floor((ed.tag.text:GetStringWidth() or 30) + 8 + 0.5), 15)
  ed.tag:SetShown(#rule.words > 0)
  ns.Rows.BoardFont(ed.prev)
  ed.prev:SetText(S.ReadableText(RulesWindow.Preview(rule, ed), ed))
  S.ink(ed.prev, tagTok)
  ed.note:SetText(
    builtin
        and L["Your character's name and your alts' names are always here; add the short names people call you. A line with one of them reaches the Inbox."] -- luacheck: ignore 631 (a locale key stays one literal)
      or L['The game draws no ground behind a word: a mark is the rule\'s colour and a small diamond. Whole words match in every language: "öl" finds "Öl", not "Ölfass".'] -- luacheck: ignore 631 (a locale key stays one literal)
  )
end

function RulesWindow.Draw()
  if not (win and win:IsShown()) then
    return
  end
  if state.tab == "levels" then
    RulesWindow.Layout()
    return ns.RulesLevels.Draw()
  end
  local items = {}
  for _, rule in ipairs(RuleBook.All()) do
    items[#items + 1] = { kind = "rule", rule = rule }
  end
  RulesWindow.Selected() -- a rule that went leaves the first one chosen
  drawEditor()
  RulesWindow.Layout() -- the chips' flow gives the editor its height, the table the rest
  parts.list:SetItems(items)
end

-- ---------------------------------------------------------------------------------------------
-- What the player does
-- ---------------------------------------------------------------------------------------------

function RulesWindow.Select(id)
  if state.sel ~= id then
    state.adding = false
  end
  state.sel = id
  RulesWindow.Draw()
end

-- A field of the chosen rule set (the built-in rule: its tile, colour and alarm alone).
function RulesWindow.Set(field, value)
  local rule = RulesWindow.Selected()
  if not rule then
    return false
  end
  local ok = RuleBook.Set(rule.id, field, value)
  if not ok then
    RulesWindow.Draw() -- a switch the rule does not take goes back
  end
  return ok
end

-- The words the player added to their names (chat.md "The Inbox": the character, the alts and
-- the words added): profile.chat.levels.names.
local function ownNames()
  local p = ns.mod.db.profile
  p.chat = type(p.chat) == "table" and p.chat or {}
  p.chat.levels = type(p.chat.levels) == "table" and p.chat.levels or {}
  p.chat.levels.names = type(p.chat.levels.names) == "table" and p.chat.levels.names or {}
  return p.chat.levels.names
end

function RulesWindow.AddWord(text)
  local rule = RulesWindow.Selected()
  if not rule then
    return false
  end
  local ok
  if rule.builtin then
    local word = WordRules.Word(text)
    local key = word and WordRules.Fold(word)
    ok = word ~= nil
    for _, have in ipairs(rule.words) do
      ok = ok and WordRules.Fold(have) ~= key
    end
    if ok then
      table.insert(ownNames(), word)
      ns.Chat.NamesChanged()
    end
  else
    ok = RuleBook.AddWord(rule.id, text)
  end
  if not ok then
    RulesWindow.Draw()
  end
  return ok
end

function RulesWindow.RemoveWord(index)
  local rule = RulesWindow.Selected()
  local word = rule and rule.words[index]
  if not word then
    return false
  end
  if rule.builtin then
    local key = WordRules.Fold(word)
    local names = ownNames()
    for i = #names, 1, -1 do
      if WordRules.Fold(names[i]) == key then
        table.remove(names, i)
        ns.Chat.NamesChanged()
        return true
      end
    end
    return false
  end
  return RuleBook.RemoveWord(rule.id, index)
end

-- The line a word is typed into, shown in "+ word"'s place.
function RulesWindow.AddingWord(on)
  state.adding = on and true or false
  RulesWindow.Draw()
  if state.adding then
    pcall(parts.ed.word.SetFocus, parts.ed.word)
  end
end

function RulesWindow.Move(by)
  local rule = RulesWindow.Selected()
  return rule ~= nil and RuleBook.Move(rule.id, by)
end

function RulesWindow.Delete()
  local rule = RulesWindow.Selected()
  if not rule or rule.builtin then
    return false
  end
  state.sel = nil
  return RuleBook.Delete(rule.id)
end

-- Where the chosen rule looks: everywhere, the kinds, the channels on the board. The menu stays
-- for the next choice.
function RulesWindow.WhereMenu(anchor)
  local rule = RulesWindow.Selected()
  if not rule or rule.builtin then
    return nil
  end
  local have = {}
  for _, key in ipairs(type(rule.where) == "table" and rule.where or {}) do
    have[key] = true
  end
  local items = {
    {
      label = L["everywhere"],
      on = type(rule.where) ~= "table",
      onClick = function()
        RulesWindow.Set("where", "all")
      end,
    },
  }
  local function entry(key)
    items[#items + 1] = {
      label = ns.Board.WhereWord(key),
      on = have[key] == true,
      onClick = function()
        local where = {}
        for _, k in ipairs(type(rule.where) == "table" and rule.where or {}) do
          if k ~= key then
            where[#where + 1] = k
          end
        end
        if not have[key] then
          where[#where + 1] = key
        end
        RulesWindow.Set("where", where)
        RulesWindow.WhereMenu(anchor)
      end,
    }
  end
  for _, kind in ipairs(RulesWindow.KINDS) do
    entry(kind)
  end
  local seen = {}
  for _, id in ipairs(ns.Board.Channels()) do
    seen[id] = true
    entry(id)
  end
  for key in pairs(have) do -- a channel of the rule the player has left since
    if key:sub(1, 3) == "ch:" and not seen[key] then
      entry(key)
    end
  end
  B.UI.Menu(anchor, L["where"], items, ns.mod)
  return items
end

-- ---------------------------------------------------------------------------------------------
-- Opening and closing
-- ---------------------------------------------------------------------------------------------

-- The window, on a rule when one is named.
-- The levels' page laid out again (its chips and exceptions changed their sizes).
function RulesWindow.LayoutPane()
  if win and state.tab == "levels" then
    ns.RulesLevels.Layout(contentSize())
  end
end

-- A tab shown: "levels" (Inbox and alarms) or "words" (the word rules). The levels' page is
-- drawn for a window 600 high: a lower one grows to it.
function RulesWindow.ShowTab(tab)
  if not win then
    build()
  end
  state.tab = tab == "levels" and "levels" or "words"
  state.adding = false
  if state.tab == "levels" and (win.frame:GetHeight() or 0) < ns.RulesLevels.H then
    win.frame:SetHeight(ns.RulesLevels.H)
  end
  win:Show()
  RulesWindow.Layout()
  RulesWindow.Draw()
  return win
end

-- The word rules shown, `id`'s chosen.
function RulesWindow.Show(id)
  if not win then
    build()
  end
  state.tab = "words"
  if id ~= nil and RuleBook.Get(id) then
    state.sel = id
    state.adding = false
  end
  win:Show()
  RulesWindow.Layout()
  RulesWindow.Draw()
  return win
end

-- A new rule, chosen, its first word asked for. A rule left without a word goes when the window
-- closes.
function RulesWindow.New()
  local rule = RuleBook.New({ name = L["New rule"] })
  if not rule then
    B:Say(L["No more than %d word rules."], WordRules.MAX)
    return nil
  end
  RulesWindow.Show(rule.id)
  RulesWindow.AddingWord(true)
  return rule
end

function RulesWindow.Hide()
  if win then
    win:Hide()
  end
end

function RulesWindow.Toggle()
  if win and win:IsShown() then
    win:Hide()
  else
    RulesWindow.Show()
  end
end

function RulesWindow.Window()
  return win
end

function RulesWindow.Parts()
  return parts
end

function RulesWindow.State()
  return state
end

RuleBook.On(function()
  RulesWindow.Draw()
end)
