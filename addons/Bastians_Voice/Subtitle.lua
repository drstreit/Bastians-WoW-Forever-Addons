-- The quiet talk's subtitles (voice.md "The quiet talk"): low on the screen, no box, the speaker's
-- name in the accent, the text in the theme's ink, a dim hint under it. They take no mouse; "Move
-- the subtitles" shows a sample to drag. Their place: the player's, else Spoken's subtitle frame,
-- else 18 % of the screen's height above its bottom.
local _, ns = ...
local B = Bastians
local S = B.UI.Style
local L = ns.L

local Sub = {}
ns.Subtitle = Sub

local WIDTH = 900
local frame
local gen = 0 -- a later Play, Line or Hide makes an earlier one's timers do nothing
local profile = function()
  return {}
end

function Sub.Init(getProfile)
  profile = getProfile
end

local function build()
  frame = CreateFrame("Frame", "BastiansQuietSubtitle", UIParent)
  frame:SetSize(WIDTH, 140)
  frame:SetFrameStrata("MEDIUM")
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(false)
  frame.name = S.text(frame, 15, S.C.accent)
  frame.name:SetPoint("TOP", 0, 0)
  frame.name:SetJustifyH("CENTER")
  frame.text = S.text(frame, 18, S.C.text)
  frame.text:SetPoint("TOP", frame.name, "BOTTOM", 0, -4)
  frame.text:SetWidth(WIDTH)
  frame.text:SetJustifyH("CENTER")
  frame.hint = S.text(frame, 12, S.C.dim)
  frame.hint:SetPoint("TOP", frame.text, "BOTTOM", 0, -6)
  frame.hint:SetWidth(WIDTH)
  frame.hint:SetJustifyH("CENTER")
  frame:SetScript("OnMouseDown", function(self)
    self:StartMoving()
  end)
  frame:SetScript("OnMouseUp", function(self)
    self:StopMovingOrSizing()
    local s = self:GetScale() or 1
    local x, y = self:GetCenter()
    if x and y then
      profile().subtitlePoint = { x = x * s, y = y * s }
    end
    Sub.Sample(false)
  end)
  frame:Hide()
end

function Sub.Frame()
  if not frame then
    build()
  end
  return frame
end

-- Where the subtitles stand (UIParent's units): the player's spot, Spoken's frame, the default.
function Sub.Place()
  local f = Sub.Frame()
  local p = profile()
  local s = p.subtitleScale or 1
  f:SetScale(s)
  f:ClearAllPoints()
  local x, y
  if type(p.subtitlePoint) == "table" then
    x, y = p.subtitlePoint.x, p.subtitlePoint.y
  end
  if not (x and y) then
    x, y = ns.SpokenData.SubtitleSpot()
  end
  if x and y then
    f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
  else
    f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, UIParent:GetHeight() * 0.18 / s)
  end
end

local function show(name, text, hint)
  local f = Sub.Frame()
  Sub.Place()
  f.name:SetText(name or "")
  f.text:SetText(text or "")
  f.hint:SetText(hint or "")
  f:Show()
  return f
end

-- Shows `chunks` (Quiet.Chunks) one after another under `name`; the last stays, `hint` shows under
-- it once the text has run, and `done` is called then.
function Sub.Play(name, chunks, hint, done)
  gen = gen + 1
  local mine = gen
  local f = show(name, "", "")
  local function finish()
    if gen == mine then
      f.hint:SetText(hint or "")
      if done then
        done()
      end
    end
  end
  local function step(i)
    if gen ~= mine then
      return
    end
    local c = chunks[i]
    if not c then
      finish()
      return
    end
    f.text:SetText(c.text)
    C_Timer.After(c.seconds, function()
      if i < #chunks then
        step(i + 1)
      else
        finish()
      end
    end)
  end
  step(1)
end

-- One line under `name` (the accepted quest, what is missing, the hint after a voice line); gone
-- after `hold` seconds when given.
function Sub.Line(name, text, hint, hold)
  gen = gen + 1
  local mine = gen
  show(name, text, hint)
  if hold then
    C_Timer.After(hold, function()
      if gen == mine then
        Sub.Hide()
      end
    end)
  end
end

function Sub.Hint(text)
  if frame and frame:IsShown() then
    frame.hint:SetText(text or "")
  end
end

function Sub.Hide()
  gen = gen + 1
  if frame then
    frame:Hide()
  end
end

-- What shows (tests, the trace): { name, text, hint } or nil.
function Sub.Texts()
  if not (frame and frame:IsShown()) then
    return nil
  end
  return { name = frame.name:GetText(), text = frame.text:GetText(), hint = frame.hint:GetText() }
end

-- "Move the subtitles": a sample that takes the mouse; dropped, it keeps its place and goes.
function Sub.Sample(on)
  local f = Sub.Frame()
  if on then
    Sub.Line(
      L["The quiet talk"],
      L["The words of a quest stand here. Drag them where you like."],
      L["Let go to keep this place."]
    )
    f:EnableMouse(true)
  else
    f:EnableMouse(false)
    Sub.Hide()
  end
end
