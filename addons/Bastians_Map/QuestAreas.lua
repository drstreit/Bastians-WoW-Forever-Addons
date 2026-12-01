-- The game's quest areas on Bastian's map and on Bastian's minimap (map.md "The game's quest areas
-- and the account's finds"; 01.12.2026): the layer "Quest info" draws
-- the blue areas of the log's quests with the game's own QuestPOIFrame, one per zone in view,
-- stretched over the zone's world rectangle as the game's world map stretches it over its canvas;
-- the hover names the quest and its open objectives, a click opens it. Two views draw them, each
-- with its own frames on its own camera: the map, and the minimap on our styles with the square
-- shape (a frame cannot be cut round; in the game's style the game draws its own).
local _, ns = ...
local B = Bastians
local L = ns.L
local S = B.UI.Style
local Map = ns.Map
local Layers = ns.Layers

local QuestAreas = { views = {} }
ns.QuestAreas = QuestAreas

QuestAreas.LAYER = "map.questinfo"
QuestAreas.MIN_LEVEL = 3 -- the map: a zone fills a good part of the view
QuestAreas.MAX_PX = 32768 -- a zone drawn wider is left out (assumed the most the game paints)
QuestAreas.FILL = "Interface\\WorldMap\\UI-QuestBlob-Inside"
QuestAreas.BORDER = "Interface\\WorldMap\\UI-QuestBlob-Outside"
QuestAreas.FILL_ALPHA, QuestAreas.BORDER_ALPHA = 128, 192 -- the game's world map (QuestBlobPinMixin)
-- How strong the blue is, in percent of the game's own (the setting `questAreaStrength`; owner,
-- Forever 01.12.2026: "make the blue a bit lighter - or even better - make it a config item")
QuestAreas.STRENGTH = 60
QuestAreas.REFRESH = 0.2 -- seconds: quest log updates come in bursts
QuestAreas.KEEP = 2 -- seconds a zone's quests are kept (the minimap asks four times a second)
QuestAreas.MINI_HOVER = 0.2 -- seconds between the looks under the mouse on the minimap

-- A view: the frames of the zones it draws now, on its host frame.
local function newView(id, minLevel, source)
  local v = {
    id = id,
    minLevel = minLevel,
    source = source, -- the context of a click (B:Focus)
    frames = {}, -- uiMapID -> its QuestPOIFrame while the zone is wanted
    free = {}, -- frames no zone needs now
    wanted = {}, -- the zones drawn now: { ui, quests, key, x1, y1, x2, y2 } (world yards)
    stats = { frames = 0, zones = 0, quests = 0, answers = 0, paints = 0 },
  }
  QuestAreas.views[id] = v
  return v
end

local MAP = newView("map", QuestAreas.MIN_LEVEL, "map")
local MINI = newView("mini", 0, "minimap")
-- the map's view under the names it had before the minimap's came (01.12.2026)
QuestAreas.frames, QuestAreas.free, QuestAreas.stats = MAP.frames, MAP.free, MAP.stats
QuestAreas.stats.unavailable = false -- the client has no such frame: no view draws

local mod
local refreshTimer, miniTicker

-- A method of the game's frame, or nil: the client answers nil for a method it lacks (the mock
-- raises, so the lookup is protected).
local function method(f, name)
  local ok, fn = pcall(function()
    return f[name]
  end)
  return ok and type(fn) == "function" and fn or nil
end

local function call(f, name, ...)
  local fn = method(f, name)
  if fn then
    return pcall(fn, f, ...)
  end
  return false, "no " .. name
end

function QuestAreas.IsOn()
  local def = B:GetMapLayer(QuestAreas.LAYER)
  return def ~= nil and ns.Pins.IsLayerOn(def)
end

-- The setting as a factor of the game's own alphas, 0 to 1.
function QuestAreas.Strength()
  local p = mod and tonumber(mod.db.profile.questAreaStrength) or QuestAreas.STRENGTH
  return math.max(0, math.min(100, p)) / 100
end

local function look(f)
  local s = QuestAreas.Strength()
  call(f, "SetFillAlpha", math.floor(QuestAreas.FILL_ALPHA * s + 0.5))
  call(f, "SetBorderAlpha", math.floor(QuestAreas.BORDER_ALPHA * s + 0.5))
end

-- The log's quests: questID -> true while not complete (Compat's log, read once per update).
local open
local zoneQuests = {} -- uiMapID -> { at = GetTime(), list = sorted questIDs }
local function openQuests()
  if not open then
    open = {}
    for _, e in ipairs(B.Compat.GetQuestLogEntries and B.Compat.GetQuestLogEntries() or {}) do
      if not e.isComplete then
        open[e.questID] = true
      end
    end
  end
  return open
end

-- The open log quests the client places on a zone, sorted; kept for QuestAreas.KEEP seconds and
-- until the log changes.
function QuestAreas.Quests(ui)
  local now = GetTime()
  local kept = zoneQuests[ui]
  if kept and now - kept.at < QuestAreas.KEEP then
    return kept.list
  end
  local out, seen = {}, {}
  local mine = openQuests()
  for _, q in ipairs(B.Compat.GetQuestsOnMap(ui) or {}) do
    if mine[q.questID] and not seen[q.questID] then
      seen[q.questID] = true
      out[#out + 1] = q.questID
    end
  end
  table.sort(out)
  zoneQuests[ui] = { at = now, list = out }
  return out
end

-- The zones to draw for the camera, each with its quests and its world rectangle. `questsOf`
-- (ui -> sorted questIDs) is QuestAreas.Quests in the game, a table in the tests; `minLevel` the
-- view's (the map's when not given).
function QuestAreas.Wanted(cam, questsOf, minLevel)
  local out = {}
  if not (cam and cam.level and cam.level >= (minLevel or QuestAreas.MIN_LEVEL)) then
    return out
  end
  local x1, y1, x2, y2 = cam:Bounds()
  local scale = cam:Scale()
  for _, r in ipairs(Layers.ZoneRects(cam.continent)) do
    local inView = r.x1 <= x2 and r.x2 >= x1 and r.y1 <= y2 and r.y2 >= y1
    local px = math.max(r.x2 - r.x1, r.y2 - r.y1) * scale
    if inView and px <= QuestAreas.MAX_PX then
      local quests = questsOf(r.ui) or {}
      if #quests > 0 then
        out[#out + 1] = {
          ui = r.ui,
          quests = quests,
          key = table.concat(quests, ","),
          x1 = r.x1,
          y1 = r.y1,
          x2 = r.x2,
          y2 = r.y2,
          area = (r.x2 - r.x1) * (r.y2 - r.y1),
        }
      end
    end
  end
  table.sort(out, function(a, b) -- the smallest zone first: it answers the hover first
    if a.area ~= b.area then
      return a.area < b.area
    end
    return a.ui < b.ui
  end)
  return out
end

-- The zone's map on the view: its north-west corner (map 0, 0) at the top left, south-east at the
-- bottom right, in pixels from the view's top-left corner. The size comes from the scale alone, so
-- moving the view never changes it.
local function rect(w, cam)
  local sx1, sy1 = cam:ToScreen(w.x2, w.y2)
  local scale = cam:Scale()
  return sx1, sy1, (w.y2 - w.y1) * scale, (w.x2 - w.x1) * scale
end

-- The game fixes an area's shape when it is drawn, from the size the frame had then, and hangs it
-- on the frame's bottom-left corner: a frame resized afterwards keeps the old shape (Forever
-- 01.12.2026: areas drawn before the frame had its size lay in the sea at 1/1.8 of the zone, and
-- stayed that large at every zoom; a new frame drawn in the frame of its creation paints them in
-- the wrong place even when sized first). So the areas are drawn after the frame is placed, a
-- frame later, and again whenever its size changed (the game's world map does the same on every
-- scale change, QuestBlobPinMixin:OnCanvasScaleChanged: "need to wait until end of the frame").
local function paint(v, f)
  f.dirty = nil
  if f.paintedMap ~= f.map then
    call(f, "SetMapID", f.map)
    f.paintedMap = f.map
  end
  call(f, "DrawNone")
  for _, q in ipairs(f.quests or {}) do
    call(f, "DrawBlob", q, true)
  end
  f.paintedW, f.paintedH = f.width, f.height
  v.stats.paints = v.stats.paints + 1
end

local function onUpdate(v)
  local now, waiting = GetTime(), false
  for _, f in pairs(v.frames) do
    if f.dirty then
      if now > f.dirty then
        paint(v, f)
      else
        waiting = true -- placed in this very frame: the next one draws it
      end
    end
  end
  if not waiting then
    v.watching = false
    v.host:SetScript("OnUpdate", nil) -- no work without a reason (CLAUDE.md golden rule 7)
  end
end

local function markDirty(v, f)
  f.dirty = GetTime()
  if not v.watching then
    v.watching = true
    v.host:SetScript("OnUpdate", v.onUpdate)
  end
end

local function place(v, f, w, cam)
  local left, top, width, height = rect(w, cam)
  f.left, f.top, f.width, f.height = left, top, width, height
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", v.host, "TOPLEFT", left, -top)
  f:SetSize(math.max(1, width), math.max(1, height))
  if f.paintedW ~= width or f.paintedH ~= height then
    markDirty(v, f)
  end
end

local function note(err)
  if not QuestAreas.stats.unavailable then
    QuestAreas.stats.unavailable = true
    QuestAreas.stats.err = tostring(err)
    if mod then
      B:Log(mod, "warn", "the game's quest areas are not available: %s", tostring(err))
    end
  end
end

local function newFrame(v)
  local ok, f = pcall(CreateFrame, "QuestPOIFrame", nil, v.host)
  if not (ok and f) then
    note(f)
    return nil
  end
  for _, need in ipairs({ "SetMapID", "DrawBlob", "DrawNone", "UpdateMouseOverTooltip" }) do
    if not method(f, need) then
      note("no " .. need)
      f:Hide()
      return nil
    end
  end
  call(f, "SetFillTexture", QuestAreas.FILL)
  call(f, "SetBorderTexture", QuestAreas.BORDER)
  look(f)
  call(f, "SetBorderScalar", 1)
  f:SetFrameLevel(v.host:GetFrameLevel())
  f:EnableMouse(false) -- the view's own drag and click stay its clip's
  return f
end

local function release(v, ui)
  local f = v.frames[ui]
  if f then
    call(f, "DrawNone")
    f.drawnKey, f.dirty, f.paintedW, f.paintedH = nil, nil, nil, nil
    f:Hide()
    v.frames[ui] = nil
    v.free[#v.free + 1] = f
  end
end

local function hideCard(v)
  if v.hovered then
    v.hovered = nil
    if GameTooltip:GetOwner() == v.host then
      GameTooltip:Hide()
    end
  end
end

-- Draws the view's wanted zones: a frame per zone, placed here; its areas are drawn a frame later,
-- again only when its quests or its size changed. `show` false takes every frame away.
local function draw(v, cam, show)
  v.wanted = show and QuestAreas.Wanted(cam, QuestAreas.Quests, v.minLevel) or {}
  local keep, quests = {}, 0
  for _, w in ipairs(v.wanted) do
    local f = v.frames[w.ui] or table.remove(v.free) or newFrame(v)
    if not f then
      break -- the client has no such frame: nothing is drawn
    end
    v.frames[w.ui] = f
    keep[w.ui] = true
    f.map, f.quests = w.ui, w.quests
    place(v, f, w, cam)
    if f.drawnKey ~= w.key or f.drawnMap ~= w.ui then
      f.drawnKey, f.drawnMap = w.key, w.ui
      markDirty(v, f)
    end
    f:Show()
    quests = quests + #w.quests
  end
  for ui in pairs(v.frames) do
    if not keep[ui] then
      release(v, ui)
    end
  end
  if not next(keep) then
    hideCard(v)
  end
  local n = 0
  for _ in pairs(v.frames) do
    n = n + 1
  end
  v.stats.frames, v.stats.zones, v.stats.quests = n + #v.free, n, quests
end

-- The frames move with the camera; a zoom changes their size, so their areas are drawn again a
-- frame later (place), a move draws nothing.
local function reposition(v, cam)
  for _, w in ipairs(v.wanted) do
    local f = v.frames[w.ui]
    if f then
      place(v, f, w, cam)
    end
  end
end

-- The quest under a point of the view (pixels from its top-left), or nil: the zone's frame answers
-- for the point as its map's fractions, the smallest zone first. -> questID, indexes, ui
local function at(v, sx, sy)
  if not (sx and sy) then
    return nil
  end
  for _, w in ipairs(v.wanted) do
    local f = v.frames[w.ui]
    if f and f.width and f.width > 0 and f.height > 0 then
      local x, y = (sx - f.left) / f.width, (sy - f.top) / f.height
      if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        local ok, questID, n = call(f, "UpdateMouseOverTooltip", x, y)
        if ok and questID then
          local indexes = {}
          for i = 1, tonumber(n) or 0 do
            local okIndex, index = call(f, "GetTooltipIndex", i)
            indexes[#indexes + 1] = okIndex and index or nil
          end
          return questID, indexes, w.ui
        end
      end
    end
  end
  return nil
end

local function showCard(v, questID, indexes)
  local card = B.Compat.QuestAreaLines(questID, indexes)
  if not card then
    hideCard(v)
    return
  end
  GameTooltip:SetOwner(v.host, "ANCHOR_CURSOR_RIGHT", 5, 2)
  S.TipLine(GameTooltip, card.title or "?", "tipText")
  for _, line in ipairs(card.lines) do
    S.TipLine(GameTooltip, "- " .. line, "tipDim", true)
  end
  GameTooltip:Show()
end

-- The card of the area under the mouse. A tooltip another frame owns (a pin's, the game's
-- minimap's) is left alone, as the game's world map leaves it.
local function hover(v)
  if not (v.host and next(v.frames) and v.clip and v.clip:IsMouseOver()) then
    hideCard(v)
    return
  end
  local owner = GameTooltip:GetOwner()
  if owner and owner ~= v.host and GameTooltip:IsShown() then
    return
  end
  local questID, indexes, ui = at(v, v.cursor())
  if not questID then
    hideCard(v)
    return
  end
  local key = ui .. ":" .. questID .. ":" .. table.concat(indexes, ",")
  if v.hovered and v.hovered.key == key and owner == v.host then
    return
  end
  v.stats.answers = v.stats.answers + 1
  v.hovered = { ui = ui, questID = questID, key = key }
  showCard(v, questID, indexes)
end

-- A click on an area opens its quest (a quest pin's way, Pins.lua). -> true when it took the click
local function click(v, sx, sy)
  if not next(v.frames) then
    return false
  end
  local questID = at(v, sx, sy)
  if not questID then
    return false
  end
  local ref, ctx = "quest:" .. questID, { source = v.source, button = "LeftButton" }
  hideCard(v)
  B:Focus(ref, ctx)
  if B:GetAction("quests.sheet") then
    B:RunAction("quests.sheet", ref, ctx)
  end
  return true
end

local function build(v, clip)
  v.clip = clip
  v.host = CreateFrame("Frame", nil, clip)
  v.host:SetAllPoints(clip)
  v.host:SetFrameLevel((clip:GetFrameLevel() or 1) + 1) -- above the ground, under the pins
  v.onUpdate = function()
    onUpdate(v)
  end
end

local function clear(v)
  for ui in pairs(v.frames) do
    release(v, ui)
  end
  v.wanted = {}
  hideCard(v)
end

-- ---------------------------------------------------------------------------------------------
-- The map
-- ---------------------------------------------------------------------------------------------

function QuestAreas.Draw(cam)
  cam = cam or Map.Camera()
  local show = MAP.host and cam and Map.IsShown() and QuestAreas.IsOn() and not QuestAreas.stats.unavailable
  draw(MAP, cam, show)
end

function QuestAreas.Reposition(cam)
  reposition(MAP, cam)
end

function QuestAreas.At(sx, sy)
  return at(MAP, sx, sy)
end

-- Ten times a second while the map shows (Map.onTick).
function QuestAreas.Hover()
  hover(MAP)
end

function QuestAreas.Click(sx, sy)
  return click(MAP, sx, sy)
end

-- ---------------------------------------------------------------------------------------------
-- Bastian's minimap (Mini.lua calls these; "quest zones should be a
-- layer there")
-- ---------------------------------------------------------------------------------------------

-- Whether our frames draw on the minimap now; else why: "hidden", "game" (the game's style: the
-- game's minimap draws its own), "round" (a frame cannot be cut round), "off" (the layer).
function QuestAreas.MiniShows()
  local Mini = ns.Mini
  local frame = Mini and Mini.Frame()
  if not (MINI.host and frame and frame:IsShown() and Mini.Camera()) then
    return false, "hidden"
  elseif Mini.Style() == "game" then
    return false, "game"
  elseif Mini.Shape() ~= "SQUARE" then
    return false, "round"
  elseif not QuestAreas.IsOn() then
    return false, "off"
  end
  return true
end

-- The settings' line while the round view keeps our areas away (CLAUDE.md golden rule 4), else nil.
function QuestAreas.MiniNote()
  local _, why = QuestAreas.MiniShows()
  if why == "round" then
    return L["Quest info: the blue quest areas show on Bastian's minimap styles with the square shape only."]
  end
  return nil
end

function QuestAreas.BuildMini(clip)
  build(MINI, clip)
  MINI.cursor = function()
    return ns.Mini.CursorInView()
  end
end

-- The look under the mouse runs only while the minimap has areas.
local function syncMiniHover()
  local want = next(MINI.frames) ~= nil
  if want and not miniTicker then
    miniTicker = C_Timer.NewTicker(QuestAreas.MINI_HOVER, function()
      hover(MINI)
    end)
  elseif miniTicker and not want then
    miniTicker:Cancel()
    miniTicker = nil
  end
end

-- With every redraw of the minimap (Mini.Render): the zones in its view at any zoom.
function QuestAreas.DrawMini()
  if not MINI.host then
    return
  end
  local show = QuestAreas.MiniShows() and not QuestAreas.stats.unavailable
  draw(MINI, show and ns.Mini.Camera() or nil, show)
  syncMiniHover()
end

-- Every frame of a walk or a drag (Mini's follow): places only.
function QuestAreas.RepositionMini(cam)
  reposition(MINI, cam)
end

-- A left click on the minimap's ground that was no drag. -> true when an area took it
function QuestAreas.ClickMini(sx, sy)
  return click(MINI, sx, sy)
end

-- The minimap goes (the setting, the module): its frames with it.
function QuestAreas.ClearMini()
  clear(MINI)
  syncMiniHover()
end

-- ---------------------------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------------------------

local function refresh()
  refreshTimer = nil
  QuestAreas.Draw()
  QuestAreas.DrawMini()
end

-- The log changed: drawn again once the burst is over, only while a view shows.
local function logChanged()
  open, zoneQuests = nil, {}
  local mini = ns.Mini and ns.Mini.Frame()
  if refreshTimer or not (Map.IsShown() or (mini and mini:IsShown())) then
    return
  end
  refreshTimer = C_Timer.NewTimer(QuestAreas.REFRESH, refresh)
end

table.insert(Map.onBuild, function(c)
  build(MAP, c)
  MAP.cursor = Map.CursorPos
  QuestAreas.host = MAP.host
end)

table.insert(Map.onEnable, function(self)
  mod = self
  B:RegisterMapLayer(self, {
    id = QuestAreas.LAYER,
    icon = "quest",
    label = L["Quest info"],
    defaultOn = true,
    minLevel = QuestAreas.MIN_LEVEL,
    query = function()
      return {} -- the areas are the game's frames, not pins
    end,
  })
  self:RegisterEvent("QUEST_LOG_UPDATE", logChanged)
end)

table.insert(Map.onSettle, function(cam)
  QuestAreas.Draw(cam)
end)
-- the map shows again: drawn again, as the game's world map does at every show (its pin's OnShow)
table.insert(Map.onShow, function()
  for _, f in pairs(MAP.frames) do
    markDirty(MAP, f)
  end
end)
table.insert(Map.onView, QuestAreas.Reposition)
table.insert(Map.onResize, QuestAreas.Reposition)
table.insert(Map.onLayerChanged, function()
  QuestAreas.Draw()
  QuestAreas.DrawMini()
end)
table.insert(Map.onTick, QuestAreas.Hover)
table.insert(Map.onClick, QuestAreas.Click)
-- the strength: every frame takes the new alphas and is drawn again
table.insert(Map.onSetting, function(key)
  if key == "questAreaStrength" then
    for _, v in pairs(QuestAreas.views) do
      for _, f in pairs(v.frames) do
        look(f)
        markDirty(v, f)
      end
      for _, f in ipairs(v.free) do
        look(f)
      end
    end
  end
end)
table.insert(Map.onDisable, function()
  clear(MAP)
  QuestAreas.ClearMini()
  if refreshTimer then
    refreshTimer:Cancel()
    refreshTimer = nil
  end
end)

ns.mod.QuestAreas = QuestAreas
