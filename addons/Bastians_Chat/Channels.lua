-- Bastian's Chat, the channels (ADR 0095, plan-chat-reboot.md CR1.2): every channel the game offers
-- here joined by itself, LookingForGroup included; a channel the player leaves stays left until they
-- join it again; the addon channels (other addons' hidden ones, ours) never a tile and their lines
-- and notices never a line; the window that lists the channels with Join and Leave.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L
local Compat, Model = ns.Compat, ns.Model

local Channels = {}
ns.Channels = Channels

Channels.JOIN_DELAY = 15 -- seconds after the login: the client's own channels keep their numbers (ADR 0050)
Channels.ZONE_DELAY = 3 -- seconds after a zone change: the client joins its zone's channels first
Channels.QUIET = 5 -- seconds in which the client's notice of our own join or leave is dropped
-- other addons' hidden channels and ours, in lower case ("ForeverDBRelay - dont
-- show that, thats an addon channel")
Channels.ADDON = { foreverdbrelay = true, bastianscamp = true, bastianstrade = true }
-- a kind's channel in English, the tile it keeps where the client named none yet
Channels.ENGLISH = {
  trade = "Trade",
  lfg = "LookingForGroup",
  services = "Services",
  general = "General",
  defense = "LocalDefense",
}
-- the kinds that are a tile at all times (ADR 0095 decision 4: they take every channel)
Channels.ALWAYS = { "trade", "lfg" }
-- the server's retail leftovers it offers too (the probe, Forever 28.11.2026: BigfootWorldChannel,
-- MeetingStone, ShadowlandsBetaDiscussion, ShadowlandsPTRDiscussion, six ChromieTime): never joined
-- by Chat; the three that CR1.2's first install joined are left once per character
Channels.LEFTOVERS = {
  "BigfootWorldChannel",
  "MeetingStone",
  "ShadowlandsBetaDiscussion",
  "ShadowlandsPTRDiscussion",
  "ChromieTime",
}
Channels.WIN_W, Channels.WIN_H, Channels.ROW_H, Channels.ICON = 380, 400, 28, 20

local mod
local ours = {} -- lower base name -> GetTime() of our own join or leave
local calling = false -- our own call to the game's join or leave (the hooks below skip it)
local win

local function char()
  local c = mod and mod.db.char
  if not c then
    return { channelsLeft = {}, channelsHeard = {} }
  end
  for _, key in ipairs({ "channelsLeft", "channelsHeard" }) do
    c[key] = type(c[key]) == "table" and c[key] or {}
  end
  return c
end

-- A channel's name without its number ("5. OOC") and its zone ("Trade - City").
function Channels.Base(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  name = name:match("^%d+%.%s*(.-)$") or name
  local b = Model.ChannelBase(name)
  return b ~= "" and b or nil
end

function Channels.IsAddon(name)
  local b = Channels.Base(name)
  return b ~= nil and Channels.ADDON[b:lower()] == true
end

-- A channel's kind in the client's language (trade, lfg, services, general, defense), or nil for a
-- custom one.
function Channels.Kind(name)
  local facts = ns.Chat.Facts and ns.Chat.Facts()
  return facts and facts.words and ns.Words.ChannelKind(facts.words, name) or nil
end

-- A chat line came through a channel: a custom one is a tile from now on (an addon's carries none).
function Channels.Heard(name)
  local b = Channels.Base(name)
  if b and not Channels.IsAddon(b) and not Channels.Kind(b) then
    char().channelsHeard[b] = true
  end
end

-- Whether a joined channel stands on the board: never an addon channel, a game channel always, a
-- custom one once a chat line came through it or the player joined it in the window.
function Channels.Shown(name)
  local b = Channels.Base(name)
  if not b or Channels.IsAddon(b) then
    return false
  end
  return Channels.Kind(b) ~= nil or char().channelsHeard[b] == true
end

function Channels.Left(name)
  local b = Channels.Base(name)
  return b ~= nil and char().channelsLeft[b:lower()] == true
end

-- The tile's channel of a kind: the one the board keeps (it never moves), else the joined channel
-- of the kind's main name (Trade, not Trade (Local)), else any joined one of the kind, else the
-- English name. Kept until the channel list changes (Board.TileOf asks it for every line).
local tileNames = {}
function Channels.TileName(kind, order)
  if tileNames[kind] then
    return tileNames[kind]
  end
  local name
  for _, id in ipairs(order or {}) do
    if type(id) == "string" and id:sub(1, 3) == "ch:" and Channels.Kind(id:sub(4)) == kind then
      name = id:sub(4)
      break
    end
  end
  if not name then
    local facts = ns.Chat.Facts and ns.Chat.Facts()
    local words = facts and facts.words and facts.words.channels and facts.words.channels[kind]
    local main, any = words and words[1], nil
    for _, ch in ipairs(Compat.Channels()) do
      if Channels.Kind(ch.name) == kind then
        any = any or ch.name
        if main and ch.name:lower():gsub("%s+", "") == main then
          name = ch.name
          break
        end
      end
    end
    name = name or any
  end
  name = name or Channels.ENGLISH[kind]
  if order then
    tileNames[kind] = name -- only once the board's order was asked: then it holds the tile
  end
  return name
end

local function joinedSet()
  local set = {}
  for _, ch in ipairs(Compat.Channels()) do
    set[ch.name:lower()] = ch.id or true
  end
  return set
end

local function call(fn, name)
  calling = true
  local ok, result = pcall(fn, name)
  calling = false
  return ok and result
end

-- The retail leftovers CR1.2's first install joined, left once per character (`char.channelsCleaned`).
-- -> the number left.
function Channels.Clean()
  local c = char()
  if c.channelsCleaned then
    return 0
  end
  c.channelsCleaned = 1
  local joined, n = joinedSet(), 0
  for _, name in ipairs(Channels.LEFTOVERS) do
    if joined[name:lower()] then
      ours[name:lower()] = GetTime()
      if call(Compat.LeaveChannel, name) then
        n = n + 1
      end
    end
  end
  return n
end

-- Joins every game channel the server offers here (General, Trade, Trade (Local), LocalDefense,
-- LookingForGroup, Services: a channel of a known kind; never the server's retail leftovers) that
-- is not joined and that the player did not leave (the setting "Join every channel the game
-- offers", on). -> the number of joins made.
function Channels.Ensure()
  if not mod or not mod:IsEnabled() or mod.db.profile.autoJoin == false then
    return 0
  end
  Channels.Clean()
  local offered = Compat.ServerChannels()
  if not offered then
    return 0
  end
  local joined, n = joinedSet(), 0
  for _, name in ipairs(offered) do
    local key = name:lower()
    local game = Channels.Kind(name) ~= nil
    if game and not joined[key] and not Channels.Left(name) and not Channels.IsAddon(name) then
      ours[key] = GetTime()
      if call(Compat.JoinChannel, name) then
        n = n + 1
      end
    end
  end
  if n > 0 then
    Channels.Changed()
  end
  return n
end

-- The player's own join (the window): a tile at once, never "left" again.
function Channels.Join(name)
  local b = Channels.Base(name)
  if not b or Channels.IsAddon(b) then
    return false
  end
  local c = char()
  c.channelsLeft[b:lower()] = nil
  if not Channels.Kind(b) then
    c.channelsHeard[b] = true
  end
  ours[b:lower()] = GetTime()
  local ok = call(Compat.JoinChannel, b)
  Channels.Changed()
  return ok
end

-- The player's own leave (the window): kept left until they join it again.
function Channels.Leave(name)
  local b = Channels.Base(name)
  if not b then
    return false
  end
  char().channelsLeft[b:lower()] = true
  ours[b:lower()] = GetTime()
  local ok = call(Compat.LeaveChannel, b)
  Channels.Changed()
  return ok
end

-- The game's /join and /leave (and other addons' calls) reach the same lists: a leave of a game or
-- custom channel by the player is kept, a join clears it. Never our own calls, never an addon channel.
local function onGameCall(verb, name)
  if calling or not mod then
    return
  end
  local b = Channels.Base(type(name) == "string" and name or nil)
  if not b or Channels.IsAddon(b) then
    return
  end
  local c = char()
  if verb == "leave" then
    c.channelsLeft[b:lower()] = true
  else
    c.channelsLeft[b:lower()] = nil
  end
  Channels.Changed()
end

-- Whether a captured line is dropped before the store: a line or a notice of an addon channel, the
-- client's notice of our own join or leave (Channels.QUIET seconds).
function Channels.Drops(line)
  local ct = type(line) == "table" and line.chatType or nil
  if ct ~= "CHANNEL" and ct ~= "CHANNEL_NOTICE" and ct ~= "CHANNEL_NOTICE_USER" then
    return false
  end
  local b = Channels.Base(line.channel)
  if not b then
    return false
  end
  if Channels.IsAddon(b) then
    return true
  end
  if ct == "CHANNEL" then
    Channels.Heard(b)
    return false
  end
  local at = ours[b:lower()]
  return at ~= nil and GetTime() - at <= Channels.QUIET
end

-- ---------------------------------------------------------------------------------------------
-- The window (ADR 0095 decision 2): the game's channels here and the custom ones, joined or not
-- ---------------------------------------------------------------------------------------------

-- The window's rows: { name, kind, number, count, joined, offered, left }, the game's channels
-- first (in the kinds' order), then the custom ones by name; never an addon channel.
function Channels.Rows()
  local rows, byKey = {}, {}
  local function row(name)
    local b = Channels.Base(name)
    if not b or Channels.IsAddon(b) then
      return nil
    end
    local key = b:lower()
    if not byKey[key] then
      byKey[key] = { name = b, kind = Channels.Kind(b), left = Channels.Left(b) }
      rows[#rows + 1] = byKey[key]
    end
    return byKey[key]
  end
  for _, ch in ipairs(Compat.Channels()) do
    local r = row(ch.name)
    if r then
      r.joined, r.number = true, ch.id
    end
  end
  local leftover = {}
  for _, name in ipairs(Channels.LEFTOVERS) do
    leftover[name:lower()] = true
  end
  for _, name in ipairs(Compat.ServerChannels() or {}) do
    -- the server's retail leftovers only while joined (above): no row of their own
    local r = not leftover[name:lower()] and row(name) or byKey[name:lower()]
    if r then
      r.offered = true
    end
  end
  for name in pairs(char().channelsHeard) do
    row(name)
  end
  for _, d in ipairs(Compat.ChannelDetails()) do
    local r = byKey[(d.name or ""):lower()]
    if r then
      r.count = d.count
    end
  end
  local ORDER = { trade = 1, lfg = 2, services = 3, general = 4, defense = 5 }
  table.sort(rows, function(a, b)
    local ka, kb = ORDER[a.kind or ""] or 9, ORDER[b.kind or ""] or 9
    if ka ~= kb then
      return ka < kb
    end
    return a.name:lower() < b.name:lower()
  end)
  return rows
end

local function rowWords(r)
  local state
  if r.joined then
    state = r.number and L["joined as %d"]:format(r.number) or L["joined"]
  elseif r.left then
    state = L["left by you"]
  elseif r.offered then
    state = L["offered here"]
  else
    state = L["not here"]
  end
  if r.count then
    state = state .. " · " .. L["%d in it"]:format(r.count)
  end
  return state
end

local function makeRow(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(Channels.ROW_H)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(Channels.ICON, Channels.ICON)
  f.icon:SetPoint("LEFT", f, "LEFT", 4, 0)
  f.name = S.SetRole(S.text(f, 12, S.C.text), "bookSans")
  f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 2)
  f.state = S.SetRole(S.text(f, 10.5, S.C.dim), "bookSans")
  f.state:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -1)
  f.button = S.action(f, {
    label = L["Join"],
    onClick = function()
      local r = f.row
      if r then
        if r.joined then
          Channels.Leave(r.name)
        else
          Channels.Join(r.name)
        end
      end
    end,
  })
  f.button:SetPoint("RIGHT", f, "RIGHT", -4, 0)
  return f
end

local function fillRow(f, r)
  f.row = r
  f.icon:SetTexture(B.UI.IconTexture(ns.Board.CHANNEL_KINDS[r.kind or ""] or "chat_general"))
  f.name:SetText(r.kind == "lfg" and L["LFG"] .. " (" .. r.name .. ")" or r.name)
  f.state:SetText(rowWords(r))
  local label = r.joined and L["Leave"] or L["Join"]
  if f.button.SetLabel then
    f.button:SetLabel(label)
  elseif f.button.label then
    f.button.label:SetText(label)
  end
  f:Show()
end

local function build()
  local c0 = char()
  c0.channelsWin = type(c0.channelsWin) == "table" and c0.channelsWin or {} -- its place and size
  win = B.UI.Window("BastiansChatChannels", {
    module = "Chat",
    title = L["Channels"],
    width = Channels.WIN_W,
    height = Channels.WIN_H,
    db = c0.channelsWin,
    strata = "DIALOG",
  })
  local c = win.content
  win.rows = {}
  local box = S.search(c, L["Join a channel by its name"], true)
  box:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 6, 8)
  box:SetPoint("RIGHT", c, "RIGHT", -84, 0)
  box:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    self.clear:SetShown(text ~= "")
  end)
  local function joinTyped()
    local text = strtrim(box:GetText() or "")
    if text ~= "" then
      Channels.Join(text)
      box:SetText("")
      box:ClearFocus()
    end
  end
  box:SetScript("OnEnterPressed", joinTyped)
  win.box = box
  win.join = S.action(c, { icon = "plus", label = L["Join"], primary = true, onClick = joinTyped })
  win.join:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -6, 6)
  win.note = S.text(c, 10.5, S.C.dim)
  win.note:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 8)
  win.note:SetPoint("RIGHT", c, "RIGHT", -6, 0)
  win.note:SetJustifyH("LEFT")
  win.note:SetText(L["Trade and Services come in the capitals only. Addon channels are not listed."])
  ns.View.Dress(win)
end

-- Draws the window's rows again (a join, a leave, the game's channel list changed).
function Channels.Draw()
  if not (win and win:IsShown()) then
    return
  end
  local c = win.content
  local rows = Channels.Rows()
  for i, r in ipairs(rows) do
    local f = win.rows[i] or makeRow(c)
    win.rows[i] = f
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -4 - (i - 1) * Channels.ROW_H)
    f:SetPoint("RIGHT", c, "RIGHT", -4, 0)
    fillRow(f, r)
  end
  for i = #rows + 1, #win.rows do
    win.rows[i]:Hide()
    win.rows[i].row = nil
  end
end

function Channels.Show()
  if not win then
    build()
  end
  win:Show()
  Channels.Draw()
  return win
end

function Channels.Toggle()
  if win and win:IsShown() then
    win:Hide()
  else
    Channels.Show()
  end
end

function Channels.Window()
  return win
end

-- The board and the window follow a change of the channel list.
function Channels.Changed()
  tileNames = {}
  C_Timer.After(0, function()
    Channels.Draw()
    if ns.Board.Schedule then
      ns.Board.Schedule()
    end
  end)
end

function Channels.Attach(m)
  mod = m
  local hooked = Channels.hooked
  if not hooked then
    Channels.hooked = true
    for _, name in ipairs({ "JoinPermanentChannel", "JoinChannelByName", "JoinTemporaryChannel" }) do
      if type(rawget(_G, name)) == "function" then
        hooksecurefunc(name, function(channel)
          onGameCall("join", channel)
        end)
      end
    end
    if type(rawget(_G, "LeaveChannelByName")) == "function" then
      hooksecurefunc("LeaveChannelByName", function(channel)
        onGameCall("leave", channel)
      end)
    end
  end
  m:RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
    C_Timer.After(Channels.ZONE_DELAY, Channels.Ensure)
  end)
  m:RegisterEvent("CHANNEL_UI_UPDATE", function()
    Channels.Changed()
  end)
  C_Timer.After(Channels.JOIN_DELAY, Channels.Ensure)
end
