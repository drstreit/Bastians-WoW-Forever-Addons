-- The quest window's voice control (quests.md "The voice on the page", QW8): under the speaker a
-- round play or pause button with the line's progress as its ring, who reads and the time, stop
-- beside it; the page's words read along while a line with word timings plays. Through Core's
-- `voice` service (the Orbiter): without it there is no control, and everything else works.
local _, ns = ...
local B = Bastians
local L = ns.L
local S = B.UI.Style

local TV = {}
ns.TalkVoice = TV

TV.SIZE, TV.STOP = 36, 24 -- the round buttons
TV.TICK = 0.1 -- seconds between two looks at what plays, while the window shows

-- the part of a quest's line each page reads
local PART =
  { offer = "accept", progress = "progress", reward = "complete", gossip = "greeting", greeting = "greeting" }

local box -- the control
local line -- what the page reads: { ref, part, text, paragraphs = { { fs, text } } }
local marked = false -- the paragraphs show marks: they get their words back when the line ends
local since = 0

local function service()
  local v = B:GetService("voice")
  return v and v.Play and v.Now and v or nil
end

-- What a page reads: the quest's line of its part, a greeting the speaker's; the page's words for
-- the game's voice, the paragraphs drawn on the paper for reading along. Pure over its arguments.
function TV.LineOf(page, paragraphs)
  local part = page and PART[page.kind]
  if not part then
    return nil
  end
  local ref, text
  if part == "greeting" then
    ref = page.creature and ("npc:" .. page.creature) or nil
    text = page.text
  else
    local quest = page.quest or {}
    ref = quest.id and ("quest:" .. quest.id) or nil
    text = quest.text
  end
  if not ref then
    return nil
  end
  return { ref = ref, part = part, text = text, paragraphs = paragraphs or {} }
end

-- "0:12"
function TV.Clock(seconds)
  seconds = math.max(0, math.floor(seconds or 0))
  return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Whether what plays is the page's line.
function TV.IsOurs(now, l)
  return now ~= nil and l ~= nil and now.ref == l.ref and (now.part == nil or now.part == l.part)
end

local function round(parent, size, kind, run, tip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.disc = b:CreateTexture(nil, "BACKGROUND")
  b.disc:SetTexture(S.DISC)
  b.disc:SetAllPoints()
  S.tint(b.disc, S.C.panel)
  b.ring = b:CreateTexture(nil, "BORDER")
  b.ring:SetTexture(S.RingFor(size / 2))
  b.ring:SetAllPoints()
  S.tint(b.ring, S.C.line)
  b.glyph = b:CreateTexture(nil, "OVERLAY")
  b.glyph:SetSize(size * 0.6, size * 0.6)
  b.glyph:SetPoint("CENTER")
  S.tint(b.glyph, S.C.text)
  function b.SetGlyph(self, k)
    if self.kind ~= k then
      self.kind = k
      self.glyph:SetTexture(B.UI.GLYPH_PATHS[k] or B.UI.IconTexture(k))
    end
  end
  b:SetGlyph(kind)
  b.tip = tip
  b:SetScript("OnEnter", S.TipEnter)
  b:SetScript("OnLeave", S.TipLeave)
  b:SetScript("OnClick", run)
  return b
end

function TV.Build(parent)
  box = CreateFrame("Frame", nil, parent)
  box:SetHeight(TV.SIZE)
  box.play = round(box, TV.SIZE, "play", function()
    TV.Toggle()
  end, L["Play or pause the page's line"])
  box.play:SetPoint("LEFT", box, "LEFT", 0, 0)
  -- the line's progress as the play button's ring: a cooldown swipe, as the Orbiter's hub
  local ring = CreateFrame("Cooldown", nil, box.play, "CooldownFrameTemplate")
  ring:SetAllPoints(box.play)
  ring:EnableMouse(false)
  for _, call in ipairs({ "SetDrawEdge", "SetDrawBling", "SetHideCountdownNumbers" }) do
    if ring[call] then
      ring[call](ring, call == "SetHideCountdownNumbers")
    end
  end
  if ring.SetReverse then
    ring:SetReverse(true)
  end
  if ring.SetSwipeColor then
    local c = S.C.accent
    ring:SetSwipeColor(c[1], c[2], c[3], 0.45)
  end
  box.ring = ring
  box.stop = round(box, TV.STOP, "stop", function()
    local v = service()
    if v then
      v.Stop()
    end
    TV.Refresh()
  end, L["Stop"])
  box.stop:SetPoint("LEFT", box.play, "RIGHT", 6, 0)
  box.who = S.text(box, 11, S.C.text)
  box.who:SetPoint("TOPLEFT", box.stop, "TOPRIGHT", 8, 4)
  box.who:SetPoint("RIGHT", box, "RIGHT", 0, 0)
  box.who:SetJustifyH("LEFT")
  box.who:SetWordWrap(false)
  box.time = S.text(box, 11, S.C.dim)
  box.time:SetPoint("TOPLEFT", box.who, "BOTTOMLEFT", 0, -2)
  box:Hide()
  return box
end

-- The page's paragraphs get their own words back.
local function unmark()
  if marked and line then
    for _, p in ipairs(line.paragraphs) do
      if p.fs and p.fs.SetText then
        p.fs:SetText(p.text)
      end
    end
  end
  marked = false
end

local function readAlong(v, now)
  if not (now and now.word and v.ReadAlong and #line.paragraphs > 0) then
    unmark()
    return
  end
  local texts = {}
  for i, p in ipairs(line.paragraphs) do
    texts[i] = p.text
  end
  local out = v.ReadAlong(texts, S.H.accent, S.H.dim)
  if not out then
    unmark()
    return
  end
  for i, p in ipairs(line.paragraphs) do
    p.fs:SetText(out[i] or p.text)
  end
  marked = true
end

-- Draws the control for what plays now.
function TV.Refresh()
  local v = service()
  if not (box and v and line) then
    if box then
      box:Hide()
    end
    return
  end
  box:Show()
  local now = v.Now()
  if TV.IsOurs(now, line) then
    box.play:SetGlyph(now.paused and "play" or "pause")
    box.stop:Show()
    box.who:SetText(now.tts and L["The game's voice reads"] or L["Spoken reads"])
    if now.length and now.elapsed then
      box.time:SetText(TV.Clock(now.elapsed) .. " / " .. TV.Clock(now.length))
      if not now.paused and box.ring.SetCooldown then
        box.ring:SetCooldown(GetTime() - now.elapsed, now.length)
      end
    else
      box.time:SetText("")
    end
    readAlong(v, now)
  else
    box.play:SetGlyph("play")
    box.stop:Hide()
    box.who:SetText(L["Play the page's line"])
    box.time:SetText("")
    if box.ring.Clear then
      box.ring:Clear()
    end
    unmark()
  end
end

-- Plays the page's line, or pauses what plays of it (the game's voice has no pause: it stops).
-- Never a second start of a line that plays already (Spoken's autoplay may have started it).
function TV.Toggle()
  local v = service()
  if not (v and line) then
    return false
  end
  if TV.IsOurs(v.Now(), line) then
    v.Pause()
  else
    v.Play(line.ref, { part = line.part, text = line.text })
  end
  TV.Refresh()
  return true
end

-- The page the window shows now (TV.LineOf's, nil for none).
function TV.Show(l)
  if line and (not l or l.ref ~= line.ref or l.part ~= line.part) then
    unmark()
  end
  line = l
  TV.Refresh()
end

function TV.Hide()
  unmark()
  line = nil
  if box then
    box:Hide()
  end
end

-- The window's tick while it shows: a look every TV.TICK seconds.
function TV.Tick(elapsed)
  since = since + (elapsed or 0)
  if since >= TV.TICK then
    since = 0
    if line then
      TV.Refresh()
    end
  end
end

-- The control (tests).
function TV.Box()
  return box
end
