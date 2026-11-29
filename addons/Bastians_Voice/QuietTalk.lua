-- The quiet talk (voice.md "The quiet talk", ADR 0092): the Wanderer's quest talk without a window.
-- The game's quest window keeps running, invisible (Core's veil); the quest is heard (Spoken) or
-- read in subtitles; a nod (the game's emote, the Yes key) or a "no" presses the game's own buttons
-- through Core's follower. Anything it does not know shows the game's window.
local _, ns = ...
local B = Bastians
local L = ns.L
local Quiet, Sub = ns.Quiet, ns.Subtitle

local QT = {}
ns.QuietTalk = QT
QT.Subtitle = Sub

local OWNER = "Voice.Quiet"
local TRACE_MAX = 200
local SKIP_KEEP = 30 -- seconds a "no" at a giver is kept for the next talk with them
local STUCK = 2 -- seconds a list may stay after we picked a quest on it before the game's window
local NODS = { NOD = "yes", YES = "yes", NO = "no" }

local mod -- the sub-module while enabled
local visit -- the talk in progress
local lastSkip -- { creature, at, skipped }: a "no" survives the game's closing between two pages
local ticker, hooked, heard, ring
local keepUntil = 0 -- the accepted line is read to its end, after the talk too

B.Follow.Register(OWNER, 1)

local function profile()
  return mod and mod.db and mod.db.profile or {}
end

-- The trace (read after the owner's sessions): "<time> <what> <page> <questID>", the last 200.
function QT.Trace(what, read)
  local parent = mod and mod.parent
  local g = parent and parent.db and parent.db.global
  if not g then
    return
  end
  local list = rawget(g, "quietTrace")
  if type(list) ~= "table" then
    list = {}
    rawset(g, "quietTrace", list)
  end
  list[#list + 1] = string.format(
    "%.2f %s %s %s",
    GetTime(),
    tostring(what),
    tostring(read and read.page or "-"),
    tostring(read and read.questID or "-")
  )
  while #list > TRACE_MAX do
    table.remove(list, 1)
  end
end

local function stopTicker()
  if ticker then
    ticker:Cancel()
    ticker = nil
  end
end

local function closeRing()
  if ring and ring:IsShown() then
    ring:Close()
  end
end

-- The game's window takes the talk (or the talk ended): our veil off, nothing of ours left but a
-- line that is still being read (the accepted quest).
local function letGo(why, read)
  if visit and visit.veiled then
    B.Compat.TalkVeil(false)
    visit.veiled = false
  end
  stopTicker()
  closeRing()
  if why then
    if visit then
      visit.told = true
    end
    Sub.Hide()
    QT.Trace("game: " .. why, read)
  end
end

local function speaker(read)
  return read and read.npc and read.npc.name or (read and read.detail and read.detail.title) or ""
end

local function hintFor(read)
  if not profile().hint then
    return ""
  end
  local notNow = L["/no or walk away: not now"]
  if read.page == "progress" then
    local parts = {}
    for _, m in ipairs(Quiet.Missing(read)) do
      if m.have then
        parts[#parts + 1] = L["Bring %s: %d of %d"]:format(tostring(m.name or "?"), m.have, m.need or 1)
      else
        parts[#parts + 1] = L["Bring %s: %d"]:format(tostring(m.name or "?"), m.need or 1)
      end
    end
    if #parts > 0 then
      return table.concat(parts, " - ") .. " - " .. notNow
    end
    return L["Nod to hand it in"] .. " - " .. notNow
  elseif read.page == "reward" then
    if #(read.choices or {}) > 1 then
      return L["Nod to choose your reward"] .. " - " .. notNow
    end
    return L["Nod to hand it in"] .. " - " .. notNow
  end
  return L["Nod to accept"] .. " - " .. notNow
end

-- A quest page's voice or subtitles, once per page of a talk. Where Spoken has the page's line,
-- Spoken speaks it (its autoplay, else the Orbiter after half a second, never twice); our subtitles
-- show only where there is none.
local function speak(read)
  local part = Quiet.Part(read.page)
  local key = tostring(read.questID) .. ":" .. tostring(part)
  if visit.played[key] then
    return
  end
  visit.played[key] = true
  visit.voiced, visit.heard, visit.hinted, visit.since = nil, nil, nil, GetTime()
  local SD = ns.SpokenData
  local title = read.detail and read.detail.title
  local line = read.questID and SD.Spoken() and SD.QuestSound(read.questID, title, part)
  if line then
    visit.voiced = key
    Sub.Hide()
    QT.Trace("voice " .. tostring(part), read)
    C_Timer.After(0.5, function()
      if not (visit and visit.voiced == key) then
        return
      end
      local now = ns.Voice.NowPage()
      local ref = "quest:" .. read.questID
      if not (now and now.ref == ref and now.part == part) then
        ns.Voice.PlayPage(ref, { part = part })
      end
    end)
    return
  end
  QT.Trace("subtitles " .. tostring(part), read)
  Sub.Play(speaker(read), Quiet.Chunks(Quiet.Text(read)), hintFor(read))
end

-- Presses the game's button for an answer, with what follows it.
local function press(key, read)
  local accepted = key == "accept"
    and {
      questID = read.questID,
      title = read.detail and read.detail.title,
      goal = read.detail and read.detail.objectives,
    }
  local done = B.Follow.Press(key)
  QT.Trace((done and "pressed " or "refused ") .. key, read)
  if done and accepted then
    Sub.Line(L["Accepted: %s"]:format(tostring(accepted.title or "")), accepted.goal or "", "", 5)
    keepUntil = GetTime() + 5
    mod:Fire("BASTIANS_VOICE_NOD", accepted.questID, "accept")
  elseif done and key == "complete" then
    mod:Fire("BASTIANS_VOICE_NOD", read.questID, "complete")
  end
  return done
end

-- The reward ring (Core's ring kit): one wedge per reward, the game's tooltip on hover; a click
-- takes that reward and hands the quest in.
local function openRing(read)
  ring = ring
    or B.UI.Ring.New("BastiansQuietRewards", {
      onFire = function(index)
        local now = B.Follow.Read()
        if now and now.page == "reward" then
          B.Follow.Choose(index)
          press("complete", now)
        end
        ring:Close()
      end,
    })
  local items = {}
  for i, c in ipairs(read.choices or {}) do
    local itemID = c.itemID
    local info = itemID and B.Compat.GetItemInfo(itemID) or nil
    items[i] = {
      label = info and info.name or L["A reward"],
      texture = c.icon or (itemID and B.Compat.ItemIcon(itemID)) or nil, -- the game's own picture first
      onTip = itemID and function(tip)
        tip:SetItemByID(itemID)
      end or nil,
    }
  end
  ring:SetItems(items, L["Your reward"])
  ring:OpenAtCursor()
  Sub.Hint(L["Choose a reward - /no or Escape: later"])
  QT.Trace("ring", read)
end

-- A yes or a no, from the emote hook or a key. -> whether it did something
function QT.Say(said, how)
  heard = true
  if not (mod and visit and visit.veiled) then
    return false
  end
  local read = B.Follow.Read()
  QT.Trace(said .. " (" .. how .. ")", read)
  if said == "no" and ring and ring:IsShown() then
    closeRing()
    Sub.Hint(hintFor(read))
    return true
  end
  local act = Quiet.Answer(read, said)
  if not act then
    return false
  end
  if said == "no" and read.page == "offer" then
    Quiet.Skip(visit.skipped, read.questID, read.detail and read.detail.title)
  end
  if act.choose then
    B.Follow.Choose(act.choose)
  end
  if act.press then
    press(act.press, read)
  elseif act.wait then
    visit.pending = act.wait
    Sub.Hint(L["Taken as soon as the giver has finished."])
  elseif act.ring then
    openRing(read)
  elseif act.missing then
    Sub.Line(speaker(read), "", hintFor(read))
  end
  return true
end

local function newVisit(read)
  local creature = read.npc and read.npc.creature
  local skipped = {}
  if lastSkip and lastSkip.creature == creature and GetTime() - lastSkip.at < SKIP_KEEP then
    skipped = lastSkip.skipped
  end
  lastSkip = { creature = creature, at = GetTime(), skipped = skipped }
  return {
    game = B.Compat.ModifierDown(profile().pauseKey or "shift") or nil,
    skipped = skipped,
    selected = {},
    played = {},
  }
end

-- A list of quests only: the next one is picked at once, the hand-ins first.
local function onList(read, sig)
  if visit.sig == sig then
    if GetTime() - (visit.pickedAt or 0) > STUCK then
      visit.game = true -- the game did not move on: its own window decides
      letGo("stuck", read)
    end
    return
  end
  visit.sig = sig
  local row = Quiet.Queue(read, visit.skipped)[1]
  if visit.selected[row.key] then
    visit.game = true -- the game showed the list again with the same quest first
    letGo("again", read)
    return
  end
  visit.selected[row.key], visit.pickedAt = true, GetTime()
  B.Follow.Select(row)
  QT.Trace("select " .. row.what .. " " .. tostring(row.id), read)
end

-- Core's follower read the game's windows: take the page, wait, or let the game's window show.
local function look()
  local read = B.Follow.Read()
  if not read then
    if visit then
      QT.Trace("end")
      if GetTime() >= keepUntil then
        Sub.Hide()
      end
    end
    letGo(nil)
    visit = nil
    B.Follow.Ended()
    return
  end
  if not B.Follow.Owns(OWNER) then
    letGo(nil)
    return
  end
  if not visit then
    visit = newVisit(read)
    QT.Trace("begin", read)
  end
  if visit.game then
    if not visit.told then
      letGo("pause", read)
    end
    return
  end
  if not Quiet.Takes(read, visit.skipped) then
    if visit.veiled or visit.page ~= read.page then
      visit.page = read.page
      letGo(read.page == "unknown" and "unknown" or "not quiet", read)
    end
    return
  end
  if not B.Compat.TalkVeil(true) then
    visit.game = true
    letGo("fight", read)
    return
  end
  visit.veiled, visit.page = true, read.page
  if not ticker then
    ticker = C_Timer.NewTicker(0.25, function()
      QT.Update()
    end)
  end
  local sig = read.page .. ":" .. tostring(read.questID)
  if read.page == "greeting" or read.page == "gossip" then
    onList(read, sig)
    return
  end
  if visit.sig ~= sig then
    visit.sig, visit.pending = sig, nil
    closeRing()
    speak(read)
  end
  if visit.pending then
    local act = Quiet.Answer(read, "yes")
    if act and act.press == visit.pending then
      visit.pending = nil
      press(act.press, read)
    end
  end
  if visit.voiced and not visit.hinted then
    if ns.Voice.NowPage() then
      visit.heard = true
    elseif visit.heard or GetTime() - (visit.since or 0) > 3 then
      visit.hinted = true -- the line has run (or never started): what to do now
      Sub.Line(speaker(read), "", hintFor(read))
    end
  end
end

-- Looks at the game's windows. Anything that goes wrong shows the game's window: the player is
-- never left without a button that works.
function QT.Update()
  if not (mod and mod:IsEnabled()) then
    return
  end
  local ok, err = pcall(look)
  if not ok then
    if visit then
      visit.game = true
    end
    pcall(letGo, "error", nil)
    mod:Log("error", "the quiet talk: %s", tostring(err))
  end
end

function QT.Changed()
  if mod and mod:IsEnabled() then
    mod:Coalesce("quiet", 0.01, QT.Update)
  end
end

-- The keys (Bindings.xml): Yes plays the nod at the giver, which the emote hook hears (and where it
-- does not, the key answers itself); Not now says no.
function QT.Yes()
  if not (visit and visit.veiled) then
    return false
  end
  heard = false
  B.Compat.Emote("NOD", "npc")
  if not heard then
    return QT.Say("yes", "key")
  end
  return true
end

function QT.NotNow()
  return QT.Say("no", "key")
end

local function onEmote(token)
  local said = type(token) == "string" and NODS[string.upper(token)]
  if said and mod and mod:IsEnabled() then
    QT.Say(said, "emote")
  end
end

function QT.Attach(self)
  mod = self
  Sub.Init(profile)
  if not hooked and type(DoEmote) == "function" then
    hooksecurefunc("DoEmote", onEmote) -- once; it answers only while a quiet talk is open
    hooked = true
  end
  B.Compat.TalkWatch(QT.Changed) -- Core keeps the watcher; Changed asks whether we are on
  for _, event in ipairs({
    "GOSSIP_SHOW",
    "GOSSIP_CLOSED",
    "QUEST_GREETING",
    "QUEST_DETAIL",
    "QUEST_PROGRESS",
    "QUEST_COMPLETE",
    "QUEST_FINISHED",
    "BAG_UPDATE_DELAYED",
  }) do
    self:RegisterEvent(event, QT.Changed)
  end
end

function QT.Detach()
  letGo(nil)
  Sub.Hide()
  visit = nil
  mod = nil
end

-- The talk in progress (tests): the visit's table or nil.
function QT.Visit()
  return visit
end
