-- Bastian's Map (map.md): the window with one camera per continent in world yards; mouse wheel zooms
-- to the cursor, dragging pans, double-click zooms in, arrow keys pan and +/- zoom; the footer shows
-- the zone and map percent under the cursor. Imagery and pins hang off `Map.layers` (Imagery.lua,
-- Pins.lua): they draw on `Map.OnView` (every change) and query on `Map.OnSettle` (100 ms after the
-- last change). Nothing runs while the window is hidden.
local ADDON, ns = ...
local B = Bastians
ns.L = ns.L or B.NewLocale()
local L = ns.L
local S = B.UI.Style
local Widgets = B.UI.Widgets
local Camera = ns.Camera

local Map = {}
ns.Map = Map

local SETTLE_DELAY = 0.1 -- seconds after the last pan or zoom before the layers are queried
local SETTLE_MAX = 1 -- ... but at most this long: kept centred, the view moves with every step
local CENTRED_PX = 0.5 -- kept centred: the camera follows once the player is this far off
local WHEEL_STEP = 0.5 -- levels per wheel notch
local KEY_PAN = 120 -- pixels per arrow key
local FOOTER_H = 20 -- the foot (the suite's board: the place under the mouse on the band's ground)
-- Continent names come from Core (the transform table lists every world map with a zone; the two
-- Azeroth continents without one). Map.CONTINENTS reads the same table.
local function continentName(continent)
  return B.Coords.ContinentName(continent)
end
Map.ContinentName = continentName
Map.CONTINENTS = setmetatable({}, {
  __index = function(_, continent)
    return continentName(continent)
  end,
})

local mod, win, clip, footer, toolbar
local cameras = {} -- continent -> Camera
local camera -- the current one
local dragging -- { x, y } last cursor position while the mouse button is down
local DRAG_SLOP = 4 -- pixels a centred map ignores: a click's wobble is not looking around
local looking = false -- the player looks elsewhere: Centred rests until the map closes
local centredLook -- the Centred button's colour (below)
local settleSince -- when the pending layer query was first asked for (SETTLE_MAX)
local settleTimer
Map.onView = {} -- fn(camera) after every view change
Map.onResize = {} -- fn(camera) per size change while the grip is held: reposition only, no loads
Map.onSettle = {} -- fn(camera, view) when the view has settled
Map.onBuild = {} -- fn(clip) once the window exists
Map.onSetting = {} -- fn(key, value) when one of the Map's settings changes (one bus handler for all)
Map.onTick = {} -- fn() ten times a second while the window is shown
Map.onEnable = {} -- fn(module) at every enable
Map.onZone = {} -- fn(uiMapID, continent) on BASTIANS_PLAYER_MOVED_ZONE (one bus handler, below)
Map.onWorld = {} -- fn() on PLAYER_ENTERING_WORLD (one event handler per module: the lists share it)
Map.onLogout = {} -- fn() on PLAYER_LOGOUT
Map.onDisable = {} -- fn() at every disable
Map.onLayerChanged = {} -- fn() when a layer changed or was registered (Pins holds the bus handler)
Map.onFocus = {} -- fn(ref, ctx) on BASTIANS_ENTITY_FOCUSED (one bus handler for all; ref nil: cleared)
Map.onSuiteHidden = {} -- fn(hidden) on BASTIANS_SUITE_HIDDEN, the key ticked for the Map (one handler)
Map.onClick = {} -- fn(sx, sy) -> true when it took a single left click on the map (the quest areas)
Map.onShow = {} -- fn() when the window shows, before the view is drawn (the quest areas)

local function db()
  return mod.db.profile
end

-- ---------------------------------------------------------------------------------------------
-- Camera and view
-- ---------------------------------------------------------------------------------------------

function Map.Camera()
  return camera
end

local function viewSize()
  local w, h = clip and clip:GetWidth() or 0, clip and clip:GetHeight() or 0
  if not w or w <= 0 then
    w = 600
  end
  if not h or h <= 0 then
    h = 400
  end
  return w, h
end

local function cameraFor(continent)
  local cam = cameras[continent]
  if not cam then
    cam = Camera.new(continent, viewSize())
    local saved = db().cameras and db().cameras[continent]
    if saved then
      cam.wx, cam.wy, cam.level = saved.wx or 0, saved.wy or 0, saved.level or 0
    end
    cameras[continent] = cam
  end
  return cam
end

local function remember()
  if not camera then
    return
  end
  db().cameras = db().cameras or {}
  db().cameras[camera.continent] = { wx = camera.wx, wy = camera.wy, level = camera.level }
  db().continent = camera.continent
end

local function settle()
  settleTimer, settleSince = nil, nil
  if not (win and win:IsShown() and camera) then
    return
  end
  remember()
  local view = camera:View(Map.PlayerWorld())
  for _, fn in ipairs(Map.onSettle) do
    fn(camera, view)
  end
end

-- After every pan or zoom: redraw now, query the layers when the view settles. While the window
-- is being resized (`sizing`, many events per second) only the resize handlers run: they move
-- what is live and draw the overview; the full draw and one layer query follow the last event
--.
function Map.ViewChanged(sizing)
  if not (win and win:IsShown() and camera) then
    return
  end
  camera:SetView(viewSize())
  if settleTimer then
    settleTimer:Cancel()
    settleTimer = nil
    if settleSince and GetTime() - settleSince >= SETTLE_MAX then
      settle() -- the view has not stood still for a second (kept centred while walking): query now
    end
  end
  if sizing then
    for _, fn in ipairs(Map.onResize) do
      fn(camera)
    end
    Map.UpdateFooter()
    return
  end
  for _, fn in ipairs(Map.onView) do
    fn(camera)
  end
  Map.UpdateFooter()
  settleSince = settleSince or GetTime()
  settleTimer = C_Timer.NewTimer(SETTLE_DELAY, settle)
end

-- The player's world position as { continent, wx, wy } or nil (instances).
function Map.PlayerWorld()
  local continent, wx, wy = B.Coords.Player()
  if not continent then
    return nil
  end
  return { continent, wx, wy }
end

-- Switch to a continent (keeps that continent's camera).
function Map.SetContinent(continent)
  Map.LookAround() -- the player looks at another continent
  camera = cameraFor(continent)
  if toolbar and toolbar.continent then
    toolbar.continent:SetValue(continent)
  end
  Map.ViewChanged()
end

-- Centre the camera on a world point, optionally at a level, switching continents when needed.
-- Flying elsewhere rests Keep centred, as dragging does (another
-- continent snapped back to the player's at once); `follow` is the player's own position.
local function fly(continent, wx, wy, level, follow)
  if not follow then
    Map.LookAround()
  end
  if not win then
    Map.Open()
  end
  if not camera or camera.continent ~= continent then
    camera = cameraFor(continent)
    if toolbar and toolbar.continent then
      toolbar.continent:SetValue(continent)
    end
  end
  camera:Center(wx, wy)
  if level then
    camera:SetLevel(level)
  end
  Map.ViewChanged()
end

function Map.Fly(continent, wx, wy, level)
  fly(continent, wx, wy, level)
end

-- Centre on the player; false when the player has no world position.
-- Fits several world points into the view (an NPC with several spawn areas,
-- a quest with its giver and its targets): the camera centres on their box at the level that
-- holds it with a margin; one point flies as Map.Fly does at `level`.
-- Centre the view on the points at `level`. The view never zooms out below `level` (owner,
-- 22.10.2026: three wolf spawns fitted at a far zoom became one icon; the player's zoom stays,
-- zoomed in to the zone level at least). With `fit`, the level drops until the box fits: for a
-- whole zone, where seeing all of it is the point.
-- The group of `points` around the one nearest to the player (world yards; the first point without
-- a player on this continent): that point, and every point within Map.GROUP_YARDS of it.
Map.GROUP_YARDS = 250
function Map.NearestGroup(points, px, py)
  local first = points[1]
  if px and py then
    local best
    for _, p in ipairs(points) do
      local d = (p.wx - px) ^ 2 + (p.wy - py) ^ 2
      if not best or d < best then
        first, best = p, d
      end
    end
  end
  local group = {}
  for _, p in ipairs(points) do
    if (p.wx - first.wx) ^ 2 + (p.wy - first.wy) ^ 2 <= Map.GROUP_YARDS ^ 2 then
      group[#group + 1] = p
    end
  end
  return group, first
end

-- Returns the point the view went to when the places lay too far apart for it, else nil.
function Map.FitWorld(continent, points, level, fit)
  if not points or #points == 0 then
    return
  end
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs(points) do
    x1, y1 = math.min(x1, p.wx), math.min(y1, p.wy)
    x2, y2 = math.max(x2, p.wx), math.max(y2, p.wy)
  end
  local cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
  local extent = math.max(x2 - x1, y2 - y1)
  if not fit or #points == 1 or extent < 50 then
    -- places further apart than the view (a quest's two camps): their middle shows neither
    --;
    -- the group nearest to the player, there
    local yards = math.min(clip:GetWidth() or 600, clip:GetHeight() or 400) * 32 / 2 ^ level
    if #points > 1 and extent > yards * 0.8 then
      local p = Map.PlayerWorld()
      local here = p and p[1] == continent
      local group, nearest = Map.NearestGroup(points, here and p[2] or nil, here and p[3] or nil)
      local gx, gy = 0, 0
      for _, g in ipairs(group) do
        gx, gy = gx + g.wx, gy + g.wy
      end
      Map.Fly(continent, gx / #group, gy / #group, level)
      return nearest
    end
    Map.Fly(continent, cx, cy, level)
    return
  end
  if not win then
    Map.Open()
  end
  local view = math.min(clip:GetWidth() or 600, clip:GetHeight() or 400)
  -- pixels per yard at level L is 2^L / 32: the level where the box with its margin fits
  local fitLevel = math.floor(math.log((view * 32) / (extent * 1.4)) / math.log(2))
  Map.Fly(continent, cx, cy, math.max(Camera.MIN_LEVEL, math.min(Camera.MAX_LEVEL, fitLevel)))
end

function Map.CenterOnPlayer()
  local p = Map.PlayerWorld()
  if not p then
    return false
  end
  looking = false -- the Player button: back to the player, and following again
  centredLook()
  fly(p[1], p[2], p[3], nil, true)
  return true
end

-- ---------------------------------------------------------------------------------------------
-- Keep centred: the player stays in the middle of the map while
-- moving; the zoom stays the player's. Not the old Follow, which flew to the Browser's pages
-- (removed in round 2). On by default, and only the button switches it off (owner, Forever
-- 08.11.2026: "only if the player disables it it stays that way, currently it switches off all
-- the time"): looking around (a drag, another continent, a place flown to) rests it until the
-- map closes or the Player button is pressed; the next open follows again.
-- ---------------------------------------------------------------------------------------------

function Map.KeepCentred()
  return mod ~= nil and db().centred ~= false and not looking
end

-- The player looks elsewhere: the map stops following until it closes. No change to the choice.
function Map.LookAround()
  if not looking then
    looking = true
    centredLook()
  end
end

function centredLook()
  local b = toolbar and toolbar.centred
  if not b then
    return
  end
  local on = Map.KeepCentred()
  b.token = on and "accent" or "dim"
  b:SetOn(on) -- the tool lit while the map follows (the look draws it, ADR 0046)
end

function Map.SetKeepCentred(on)
  if not mod then
    return
  end
  db().centred = on and true or false
  looking = false
  centredLook()
  if on then
    Map.CenterOnPlayer()
  end
end

-- Each frame while kept centred: the camera follows once the player is half a pixel off its middle.
function Map.FollowPlayer()
  if not (Map.KeepCentred() and camera and not dragging) then
    return false
  end
  local p = Map.PlayerWorld()
  if not p then
    return false
  end
  if p[1] ~= camera.continent then
    fly(p[1], p[2], p[3], nil, true)
    return true
  end
  local sx, sy = camera:ToScreen(p[2], p[3])
  local w, h = viewSize()
  if math.abs(sx - w / 2) < CENTRED_PX and math.abs(sy - h / 2) < CENTRED_PX then
    return false
  end
  camera:Center(p[2], p[3])
  Map.ViewChanged()
  return true
end

-- ---------------------------------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------------------------------

-- The cursor in pixels from the clip's top-left corner.
function Map.CursorPos()
  local x, y = GetCursorPosition()
  local scale = clip:GetEffectiveScale()
  if not scale or scale == 0 then
    scale = 1
  end
  return x / scale - (clip:GetLeft() or 0), (clip:GetTop() or 0) - y / scale
end

function Map.ZoomAt(sx, sy, delta)
  if camera and camera:ZoomAt(sx, sy, delta) then
    Map.ViewChanged()
  end
end

function Map.Pan(dx, dy)
  if camera then
    camera:Pan(dx, dy)
    Map.ViewChanged()
  end
end

local function onWheel(_, delta)
  local sx, sy = Map.CursorPos()
  Map.ZoomAt(sx, sy, (delta > 0 and 1 or -1) * WHEEL_STEP)
end

local function onMouseDown(_, button)
  if button == "LeftButton" then
    local x, y = GetCursorPosition()
    dragging = { x = x, y = y }
  end
end

local DOUBLE_CLICK = 0.4 -- seconds between two left clicks that count as one double-click
local lastClick = { at = -1, x = 0, y = 0 }

-- A plain Frame has no OnDoubleClick script (only Buttons do; the client refused it on 20.10.2026),
-- so a second left click within DOUBLE_CLICK seconds and 6 px of the first zooms in one level.
local function onMouseUp(_, button)
  if button == "LeftButton" then
    local moved = dragging and dragging.moved
    dragging = nil
    if moved then
      lastClick.at = -1 -- the end of a drag is not a click
      return
    end
    local sx, sy = Map.CursorPos()
    local now = GetTime()
    if
      now - lastClick.at <= DOUBLE_CLICK
      and math.abs(sx - lastClick.x) <= 6
      and math.abs(sy - lastClick.y) <= 6
    then
      lastClick.at = -1
      Map.ZoomAt(sx, sy, 1)
    else
      lastClick.at, lastClick.x, lastClick.y = now, sx, sy
      for _, fn in ipairs(Map.onClick) do
        if fn(sx, sy) then
          lastClick.at = -1 -- taken (an area's quest opened): no double click follows
          break
        end
      end
    end
  elseif button == "RightButton" and Map.OnRightClick then
    Map.OnRightClick(Map.CursorPos())
  end
end

local lastFooter = 0

-- Only while the window is shown: follow a drag, refresh the footer ten times a second.
local function onUpdate(_, elapsed)
  if dragging then
    local x, y = GetCursorPosition()
    local scale = clip:GetEffectiveScale()
    if not scale or scale == 0 then
      scale = 1
    end
    local dx, dy = (x - dragging.x) / scale, (dragging.y - y) / scale
    local far = dragging.moved or not Map.KeepCentred() or dx * dx + dy * dy >= DRAG_SLOP * DRAG_SLOP
    if far and (dx ~= 0 or dy ~= 0) then
      dragging.x, dragging.y, dragging.moved = x, y, true
      Map.LookAround() -- the player looks around: the map rests until it closes (R27.9)
      Map.Pan(dx, dy)
    end
  else
    Map.FollowPlayer()
  end
  lastFooter = lastFooter + (elapsed or 0)
  if lastFooter >= 0.1 then
    lastFooter = 0
    Map.UpdateFooter()
    for _, fn in ipairs(Map.onTick) do
      fn()
    end
  end
end

local KEYS = {
  LEFT = function()
    Map.Pan(KEY_PAN, 0)
  end,
  RIGHT = function()
    Map.Pan(-KEY_PAN, 0)
  end,
  UP = function()
    Map.Pan(0, KEY_PAN)
  end,
  DOWN = function()
    Map.Pan(0, -KEY_PAN)
  end,
  HOME = function()
    Map.CenterOnPlayer()
  end,
}
local ZOOM_KEYS = { ["+"] = 1, ["="] = 1, NUMPADPLUS = 1, ["-"] = -1, NUMPADMINUS = -1 }

local function onKeyDown(frame, key)
  if InCombatLockdown() then
    return -- retail forbids SetPropagateKeyboardInput in combat: the keys pass on (set before it)
  end
  local handler = KEYS[key]
  if handler then
    handler()
    frame:SetPropagateKeyboardInput(false)
  elseif key == "ESCAPE" and ns.Focus and ns.Focus.Escape() then
    frame:SetPropagateKeyboardInput(false) -- the focus went; a second Esc closes the window
  elseif ZOOM_KEYS[key] then
    Map.ZoomAt(camera.width / 2, camera.height / 2, ZOOM_KEYS[key])
    frame:SetPropagateKeyboardInput(false)
  else
    frame:SetPropagateKeyboardInput(true) -- anything else keeps working as usual
  end
end

-- ---------------------------------------------------------------------------------------------
-- Footer: the zone and map percent under the cursor
-- ---------------------------------------------------------------------------------------------

-- "Elwynn Forest 42.0, 65.0" for a world point, or the continent name when no zone contains it.
function Map.Describe(continent, wx, wy)
  local uiMapID = B.Coords.BestMap(continent, wx, wy)
  if uiMapID then
    local x, y = B.Coords.ToMap(continent, wx, wy, uiMapID)
    local name = B:Entity("zone:" .. uiMapID):Name()
    if not name then
      local info = C_Map.GetMapInfo(uiMapID)
      name = info and info.name or ("map " .. uiMapID)
    end
    if x and y then
      return string.format("%s %.1f, %.1f", name, x * 100, y * 100), uiMapID, x, y
    end
    return name, uiMapID
  end
  return L[continentName(continent) or ("continent " .. tostring(continent))], nil
end

-- The travel time from the character to a world point, as words ("12 min"; "~12 min" when the
-- last stretch is a straight line), from the graph's time cache (catalog review A4.2, 07.11.2026).
-- One memo lookup: nil until a job has filled the cell (the footer asks again ten times a second),
-- on another continent than the character's, or where the graph has no network. Unknown says nothing.
function Map.TimeTo(continent, wx, wy)
  local g = B:GetService("graph")
  if not g then
    return nil
  end
  local seconds, approx = g:Time({ map = continent, wx = wx, wy = wy })
  local words = B.UI.Duration(seconds)
  if words and approx then
    return "~" .. words
  end
  return words
end

function Map.UpdateFooter()
  if not (footer and camera) then
    return
  end
  local sx, sy = Map.CursorPos()
  local text, away
  if sx >= 0 and sy >= 0 and sx <= camera.width and sy <= camera.height then
    local wx, wy = camera:ToWorld(sx, sy)
    text = Map.Describe(camera.continent, wx, wy)
    away = Map.TimeTo(camera.continent, wx, wy)
  else
    text = L[continentName(camera.continent) or "?"]
  end
  footer:SetText(
    string.format(
      "%s   %s" .. S.H.muted .. "%s %.1f|r",
      text,
      away and (away .. "   ") or "",
      L["zoom"],
      camera.level
    )
  )
end

-- ---------------------------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------------------------

local function build()
  win = B.UI.Window("BastiansMapFrame", {
    head = "tall", -- a window opened to read (ADR 0084 decision 3)
    module = "Map", -- the options button opens this page (R27.1)
    title = L["Map"],
    width = 760,
    height = 560,
    minWidth = 400,
    minHeight = 300,
    maxWidth = B.UI.NO_LIMIT, -- as wide as the player wants; Dock narrows it for the Browser
    maxHeight = B.UI.NO_LIMIT,
    db = db().window,
    onShow = function()
      clip:SetScript("OnUpdate", onUpdate)
      for _, fn in ipairs(Map.onShow) do
        fn()
      end
      Map.FollowPlayer() -- opens on the player, not a frame later
      Map.ViewChanged()
    end,
    onHide = function()
      clip:SetScript("OnUpdate", nil) -- no work while hidden (CLAUDE.md golden rule 7)
      dragging = nil
      looking = false -- the next open follows the player again
      centredLook()
      if settleTimer then
        settleTimer:Cancel()
        settleTimer = nil
      end
      remember()
    end,
    onResize = function(_, sizing)
      Map.LayoutToolbar() -- the rows first: they decide where the map begins
      Map.ViewChanged(sizing)
    end,
  })
  local content = win.content

  -- The toolbar's parts are the head's tools (ADR 0084 decisions 2 and 3, W9; map.md "The one
  -- look"): words in an outline, laid out by Core's bar, on rows of their own under a head too
  -- narrow. `toolbar` keeps their names for the map's other files and the tests.
  toolbar = {}
  local continents = {}
  for id, name in pairs(B.Coords.Continents()) do
    continents[#continents + 1] = { key = id, label = L[name] }
  end
  table.sort(continents, function(a, b)
    return a.label < b.label
  end)
  ns.Search.Attach(toolbar, win.head) -- the search box (Search.lua, map.md B8.6)
  local function zoom(dir)
    return function()
      Map.ZoomAt(camera.width / 2, camera.height / 2, dir)
    end
  end
  local head = win:Bar({
    wrapTools = true, -- at the least width the tools stand under the head, the search stays whole
    search = { frame = toolbar.search },
    tools = {
      { id = "continent", label = "", menu = true },
      {
        id = "player",
        label = L["Player"],
        tip = L["Centre the map on you. Right click: your characters, share your location."],
        onClick = function(self, button)
          if button == "RightButton" then
            ns.Characters.OpenMenu(self) -- the account's characters and sharing (R26.16)
            return
          end
          if not Map.CenterOnPlayer() then
            B:Say(L["No map position here (instance?)"])
          end
        end,
      },
      {
        id = "centred",
        label = L["Centred"],
        tip = function()
          local text = "The map follows you and centres on you whenever it opens. Looking around lets go "
            .. "until you close it; click to switch this off for good."
          return L["Keep me centred"], L[text]
        end,
        onClick = function()
          Map.SetKeepCentred(not Map.KeepCentred())
        end,
      },
      -- the Browser and the Route window, one click away
      {
        id = "browser",
        label = L["Browser"],
        tip = L["Open or close the Browser."],
        onClick = function()
          B:OpenApp("Browser")
        end,
      },
      {
        id = "route",
        label = L["Route"],
        tip = L["Open or close the route's step list."],
        onClick = function()
          B:OpenApp("Route")
        end,
      },
      { id = "zoomOut", label = "-", tip = L["Zoom out (or the mouse wheel)."], onClick = zoom(-1) },
      { id = "zoomIn", label = "+", tip = L["Zoom in (or the mouse wheel)."], onClick = zoom(1) },
      -- full screen and back: the head's one filled plate
      {
        id = "full",
        label = L["Full"],
        primary = true,
        tip = L["Full screen, and back."],
        onClick = function(self)
          win:ToggleFullScreen()
          self:SetLabel(win:IsFullScreen() and L["Window"] or L["Full"])
          Map.LayoutToolbar()
        end,
      },
    },
  })
  for id, tool in pairs(head.tools) do
    toolbar[id] = tool
  end
  toolbar.browser.app, toolbar.route.app = "Browser", "Route"
  toolbar.player:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  toolbar.zoomOut.tipNow, toolbar.zoomIn.tipNow = true, true -- a sign, no word: its name at once
  toolbar.full:SetLabel(win:IsFullScreen() and L["Window"] or L["Full"])
  -- the continent: a select (a tool with a small arrow); its choices by name
  local continent = toolbar.continent
  continent.values = {}
  for _, c in ipairs(continents) do
    continent.values[c.key] = c.label
  end
  function continent.SetValue(self, key)
    self.current = key
    self:SetLabel(tostring(self.values[key] or key or ""))
    win.headBar:Layout() -- the word's width changed
  end
  function continent.GetValue(self)
    return self.current
  end
  continent:SetScript("OnClick", function(self)
    local m = B.UI.FilterMenuFrame()
    if m and m:IsShown() and m.anchor == self then
      m:Hide()
      return
    end
    B.UI.FilterMenu({
      choices = continents,
      active = self.current,
      all = false,
      onSelect = function(key)
        Map.SetContinent(key)
      end,
    }, self)
  end)
  centredLook()

  clip = CreateFrame("Frame", nil, content)
  -- the map from edge to edge under the head (or the tools' rows), down to the foot
  clip:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
  clip:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, FOOTER_H)
  clip:SetClipsChildren(true)
  -- parchment, not black: the sea is transparent in the overview cells and the zone art under it
  -- arrives late on a streaming client
  -- the clip's background: parchment like Blizzard's sea, at the bottom: the zone art is drawn on
  -- the clip too (BACKGROUND -4 to 0), and the sea at the default sublevel 0 had covered it, so
  -- the Blizzard style showed parchment only
  clip.sea = S.fill(clip, S.C.sea)
  clip.sea:SetDrawLayer("BACKGROUND", -8)
  clip:EnableMouse(true)
  clip:EnableMouseWheel(true)
  clip:SetScript("OnMouseWheel", onWheel)
  clip:SetScript("OnMouseDown", onMouseDown)
  clip:SetScript("OnMouseUp", onMouseUp)
  clip:EnableKeyboard(true)
  clip:SetScript("OnKeyDown", onKeyDown)
  clip:SetPropagateKeyboardInput(true)
  -- before the combat lockdown begins: the keys pass on for the whole fight (onKeyDown leaves them)
  clip:RegisterEvent("PLAYER_REGEN_DISABLED")
  clip:SetScript("OnEvent", function(self)
    self:SetPropagateKeyboardInput(true)
  end)

  footer = Widgets.Foot(content, FOOTER_H) -- the place under the mouse, on the band's ground

  Map.win, Map.clip, Map.footer, Map.toolbar = win, clip, footer, toolbar
  for _, fn in ipairs(Map.onBuild) do
    fn(clip)
  end
  Map.LayoutToolbar()
end

-- A tool another file of the map brings (the City map, Dock): into the head's bar before the
-- zoom, under its name in `Map.toolbar`.
function Map.AddTool(spec)
  local tool = win.headBar:AddTool(spec, "zoomOut")
  toolbar[spec.id] = tool
  return tool
end

-- The head's tools as the apps and the art allow them, laid out by Core's bar: in the head while
-- it has room, on rows of their own under it on a narrow window (the
-- buttons overlapped), the search always in the head. The map begins under those rows. Returns
-- the number of rows (the head's own is the first).
function Map.LayoutToolbar()
  local bar = Map.toolbar
  if not (bar and bar.search and win and win.headBar) then
    return 0
  end
  -- the buttons of other apps' windows only while the app is there
  for _, name in ipairs({ "route", "browser" }) do
    bar[name]:SetShown(B:HasApp(bar[name].app))
  end
  if bar.city then -- the City & dungeon map, only with its art (ADR 0065)
    bar.city:SetShown(ns.City.Available())
  end
  local head = win.headBar
  head:Layout()
  bar.rows = 1 + head.toolRows
  if clip then
    clip:ClearAllPoints()
    clip:SetPoint("TOPLEFT", win.content, "TOPLEFT", 0, -head:Room())
    clip:SetPoint("BOTTOMRIGHT", win.content, "BOTTOMRIGHT", 0, FOOTER_H)
  end
  return bar.rows
end

-- An app came or went: its toolbar button with it (Route, Browser).
table.insert(Map.onEnable, function(self)
  self:On("BASTIANS_MODULE_STATE", function()
    Map.LayoutToolbar()
  end)
end)

-- Open on the player's continent (or the last one) centred on the player the first time.
function Map.Open()
  if not (mod and mod:IsEnabled()) then
    return false
  end
  local first = win == nil
  if not win then
    build()
  end
  if not camera then
    local p = Map.PlayerWorld()
    camera = cameraFor(p and p[1] or db().continent or 0)
    if p and first and not (db().cameras and db().cameras[camera.continent]) then
      camera:Center(p[2], p[3])
      camera:SetLevel(3)
    end
    toolbar.continent:SetValue(camera.continent)
  end
  if win:IsShown() then
    win:Show() -- to the front
    Map.ViewChanged()
  else
    win:Show()
  end
  return true
end

function Map.Toggle()
  if win and win:IsShown() then
    win:Hide()
  else
    Map.Open()
  end
end

function Map.Hide()
  if win then
    win:Hide()
  end
end

-- Opens the map on a uiMap: the view fitted to its corners from `level` (the zone level by
-- default). The zone page's "Show on map" and the M key use it; nil for a map without transform.
function Map.ShowUiMap(uiMapID, level)
  local continent, cx, cy = B.Coords.ToWorld(uiMapID, 0.5, 0.5)
  if not continent then
    return false
  end
  Map.Open()
  local points = { { wx = cx, wy = cy } }
  for _, corner in ipairs({ { 0, 0 }, { 1, 1 } }) do
    local c, wx, wy = B.Coords.ToWorld(uiMapID, corner[1], corner[2])
    if c == continent then
      points[#points + 1] = { wx = wx, wy = wy }
    end
  end
  Map.FitWorld(continent, points, level or ns.Waypoints.ZONE_LEVEL, true)
  return true
end

function Map.IsShown()
  return win ~= nil and win:IsShown()
end

-- ---------------------------------------------------------------------------------------------
-- The map style: "physical" (the ground: native minimap tiles over Map
-- Art's overview, the zone art underneath) or a baked style whose addon is installed (Styles.lua):
-- "blizzard" (the game's paintings as one seamless map, ADR 0036), "modern", "pencil",
-- "parchment" (ADR 0027)
-- ---------------------------------------------------------------------------------------------

-- Every style the player can pick now: the physical map, then the installed ones by order.
function Map.StyleList()
  local out = { "physical" }
  for _, st in ipairs(ns.Styles.List()) do
    out[#out + 1] = st.key
  end
  return out
end

local function known(style)
  return style == "physical" or ns.Styles.Get(style) ~= nil
end

-- The style chosen, or "physical" when it is unknown here (its addon gone or for the other client).
function Map.Style()
  local style = mod and db().mapStyle
  return style and known(style) and style or "physical"
end

-- The style a continent is drawn in: the chosen one, or the physical map where it has no cells.
function Map.StyleOn(continent)
  return ns.Styles.On(Map.Style(), continent)
end

-- The style's name for the bar and the settings.
function Map.StyleTitle(style)
  if style == "physical" then
    return L["Physical"]
  end
  local st = ns.Styles.Get(style)
  return st and L[st.title] or style
end

-- Switches the style as the settings panel does, so every listener of the setting hears it.
function Map.SetStyle(style)
  if not mod or not known(style) or style == Map.Style() then
    return
  end
  db().mapStyle = style
  B:Fire("BASTIANS_SETTING_CHANGED", mod.name, "mapStyle", style)
end

table.insert(Map.onSetting, function(key)
  if key == "mapStyle" then
    if Map.bar then
      Map.bar.Refresh()
    end
    if Map.IsShown() then
      Map.ViewChanged()
    end
  end
end)

-- ---------------------------------------------------------------------------------------------
-- Module
-- ---------------------------------------------------------------------------------------------

-- Runs every function of a hook list, each one even when another fails, and raises the first error
-- afterwards, so Core's guard still logs and counts it (a failing handler
-- before Mini's on PLAYER_ENTERING_WORLD kept the game's minimap after every reload).
local function runAll(list, ...)
  local first
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, ...)
    if not ok and first == nil then
      first = err
    end
  end
  if first ~= nil then
    error(first, 0)
  end
end
Map.RunAll = runAll

mod = B:NewModule("Map", {
  news = ns.NEWS, -- What's new (ADR 0021)
  addon = ADDON,
  open = function()
    Map.Toggle()
  end,
  title = L["Map"],
  apiVersion = 1,
  data = { "world" },
  optional = {
    "Bastians_Map_Art",
    "Bastians_Map_Blizzard",
    "Bastians_Map_Modern",
    "Bastians_Map_Pencil",
    "Bastians_Map_Parchment",
  },
  defaults = {
    profile = {
      window = {},
      city = { window = {}, layers = {} }, -- the City & dungeon map (ADR 0065): its own filters
      cameras = {},
      layers = {},
      continent = 0,
      mapStyle = "physical",
      centred = true, -- the player in the middle while moving, the button's word (R27.9)
      nativeTiles = true,
      overviewArt = true,
      minimapPins = true, -- the layers on the game's minimap (S5)
      barOpen = true, -- the layer bar over the top of the map
      minimapMax = 20,
      minimapGoal = true, -- the route's arrow at the rim
      -- Bastian's minimap: on by default, the game's live minimap first
      miniMap = true,
      miniStyle = "game",
      miniShape = "ROUND",
      miniSize = 200,
      miniLevel = 4,
      miniButtonBox = true,
      miniBorder = true, -- the frame around the view
      miniWarned = false, -- the warning before the first of our styles was shown and accepted
      miniTracked = true, -- the game's tracking dots read back onto our styles (Tracked.lua)
      questAreaStrength = 60, -- the blue of the layer "Quest info", percent of the game's own
      buttonBox = {},
    },
    global = { characters = {} }, -- the last place of every character of the account (R26.16)
  },
  options = {
    { type = "header", label = L["Imagery"] },
    {
      type = "select",
      key = "mapStyle",
      label = L["Map style"],
      values = function()
        local out = {}
        for _, style in ipairs(Map.StyleList()) do
          out[style] = Map.StyleTitle(style)
        end
        return out
      end,
    },
    { type = "toggle", key = "nativeTiles", label = L["Native minimap tiles at close zoom"] },
    {
      type = "note",
      text = function()
        return ns.Tiles.Note()
      end,
    },
    { type = "toggle", key = "overviewArt", label = L["Overview textures from Bastian's Map Art"] },
    { type = "header", label = L["Quest info"] },
    {
      type = "range",
      key = "questAreaStrength", -- QuestAreas.lua: the map and the minimap
      label = L["How strong the blue quest areas are (100 is the game's own blue)"],
      min = 20,
      max = 100,
      step = 10,
    },
    { type = "header", label = L["The game's map"] },
    {
      type = "toggle",
      key = "openWithM",
      label = L["Open Bastian's map instead of the game's (instances and caves stay on the game's map)"],
      default = false, -- off until checked in game (map.md, Should row; GameMap.lua)
    },
    {
      type = "toggle",
      key = "overlayGameMap",
      label = L["Draw Bastian's map art over the game's map"],
      default = false,
    },
    {
      type = "note",
      text = function()
        return ns.Overview.Note()
      end,
    },
  },
  -- the minimap on a page of its own in the options
  pages = {
    {
      id = "minimap",
      title = L["Minimap"],
      icon = "zone", -- the hub's pictogram (02.11.2026)
      options = {
        {
          type = "toggle",
          key = "miniMap",
          label = L["Bastian's minimap in place of the game's (search, styles, layers, the button box)"],
          default = true,
        },
        {
          type = "select",
          key = "miniStyle",
          label = L["Minimap style"],
          values = function()
            local out = {}
            for _, style in ipairs(ns.Mini.StyleList()) do
              out[style] = ns.Mini.StyleTitle(style)
            end
            return out
          end,
        },
        {
          type = "select",
          key = "miniShape",
          label = L["Minimap shape"],
          values = function()
            return { ROUND = L["Round"], SQUARE = L["Square"] }
          end,
        },
        { type = "toggle", key = "miniBorder", label = L["A frame around the minimap"], default = true },
        {
          type = "range",
          key = "miniSize",
          label = L["Minimap size (or Alt + mouse wheel on it)"],
          min = 120,
          max = 400,
          step = 10,
        },
        {
          type = "toggle",
          key = "miniButtonBox",
          label = L["Pack the addons' minimap buttons into one box"],
          default = true,
        },
        {
          type = "execute",
          icon = "buttons",
          label = L["Put every minimap button back into the box"],
          func = function()
            ns.MiniButtons.AllIntoBox()
          end,
        },
        {
          type = "toggle",
          key = "cityNudge", -- CityLink.lua (map.md "The ways in"): on Bastian's minimap or the game's
          label = L["A city map button on the minimap in a city"],
          default = true,
        },
        {
          type = "toggle",
          key = "minimapPins",
          label = L["Show the map's layers on the minimap (the nearest pins, arrows at the rim)"],
          default = true,
        },
        {
          type = "range",
          key = "minimapMax",
          label = L["Pins on the minimap at most"],
          min = 5,
          max = 40,
          step = 5,
        },
        {
          type = "toggle",
          key = "minimapGoal",
          label = L["While routing, an arrow at the minimap's edge points straight to where the step ends"],
          default = true,
        },
        {
          type = "toggle",
          key = "miniTracked",
          label = L["On Bastian's styles, show the herbs, ore and creatures the game's tracking finds"],
          default = true,
        },
        {
          type = "note",
          text = function()
            return ns.Tracked.Note()
          end,
        },
        {
          type = "note",
          text = function()
            return ns.QuestAreas.MiniNote()
          end,
        },
      },
    },
  },
  OnEnable = function(self)
    self.db.profile.keepCentred = nil -- before 08.11.2026: every drag saved it off
    runAll(Map.onEnable, self)
    self:On("BASTIANS_SETTING_CHANGED", function(_, _, name, key, value)
      if name == self.name then
        runAll(Map.onSetting, key, value)
      end
    end)
    self:On("BASTIANS_PLAYER_MOVED_ZONE", function(_, _, uiMapID, continent)
      runAll(Map.onZone, uiMapID, continent)
    end)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
      runAll(Map.onWorld)
    end)
    self:RegisterEvent("PLAYER_LOGOUT", function()
      runAll(Map.onLogout)
    end)
    self:On("BASTIANS_ENTITY_FOCUSED", function(_, _, ref, ctx)
      runAll(Map.onFocus, ref, ctx)
    end)
    -- the clear-screen key (plan-round4 F1, plan-launch-review R5.6): the minimap pins follow, only
    -- while the page "Hidden by the key" ticks the Map; the key's return always passes
    self:On("BASTIANS_SUITE_HIDDEN", function(_, _, hidden)
      local Screen = B.UI.Screen
      if hidden and Screen and Screen.Hides and not Screen.Hides("Map") then
        return
      end
      runAll(Map.onSuiteHidden, hidden == true)
    end)
  end,
  OnDisable = function()
    Map.Hide()
    runAll(Map.onDisable)
  end,
})
ns.mod = mod
mod.Map = Map
mod.Camera = Camera

BINDING_HEADER_BASTIANS_MAP = "Bastian's Map" -- one header per addon (plan-launch-review I4)
BINDING_NAME_BASTIANS_MAP = L["Open Bastian's Map"]

SLASH_BASTIANSMAP1 = "/bmap"
SlashCmdList.BASTIANSMAP = function(msg)
  msg = string.lower(strtrim(msg or ""))
  if msg == "" then
    Map.Toggle()
  elseif msg == "player" or msg == "me" then
    Map.Open()
    Map.CenterOnPlayer()
  elseif msg == "ek" or msg == "0" then
    Map.Open()
    Map.SetContinent(0)
  elseif msg == "kalimdor" or msg == "1" then
    Map.Open()
    Map.SetContinent(1)
  elseif msg == "stats" then
    for _, line in ipairs(Map.Stats()) do
      B:Say(line)
    end
  else
    B:Say(L["Usage: /bmap [player | ek | kalimdor | stats]"])
  end
end

-- What the imagery layers hold right now, one line each, plus the first live textures of the native
-- and the overview layer as the client describes them (the diagnosis the owner pastes, map.md).
function Map.Stats()
  local Tiles, Overview, Imagery, Pins = ns.Tiles, ns.Overview, ns.Imagery, ns.Pins
  local lines = {}
  if not camera then
    lines[1] = L["The map has not been opened yet."]
    return lines
  end
  lines[#lines + 1] = string.format(
    "%s %s, %s %.1f, %dx%d px, %s",
    L["Map"],
    tostring(continentName(camera.continent) or camera.continent),
    L["zoom"],
    camera.level,
    camera.width,
    camera.height,
    B.Client or "?"
  )
  local function layer(name, obj)
    lines[#lines + 1] = string.format(
      "%s: shown %d, wanted %d, skipped %d, pooled %d",
      name,
      obj.stats.shown,
      obj.stats.wanted,
      obj.stats.skipped,
      #obj.free
    )
    for _, line in ipairs(Tiles.Describe(obj, 3)) do
      lines[#lines + 1] = "  " .. line
    end
  end
  layer(L["Minimap tiles"] .. " (" .. (Tiles.Note() or "") .. ")", Tiles)
  layer(L["Overview cells"] .. " (" .. (Overview.Note() or "") .. ")", Overview)
  lines[#lines + 1] = string.format(
    "%s: %d %s, %d %s",
    L["Zone art"],
    Imagery.stats.textures,
    L["textures"],
    Imagery.stats.zones,
    L["zones"]
  )
  -- what the client hands over for the continent at all (R28: the Blizzard style drew nothing on
  -- retail): the maps found under it, and how many of them have art tiles
  local zones, withArt = Imagery.Zones(camera.continent), 0
  for _, z in ipairs(zones) do
    withArt = withArt + (#z.tiles > 0 and 1 or 0)
  end
  lines[#lines + 1] =
    string.format("  %s %d, %s %d, %s %s", L["maps"], #zones, L["with art"], withArt, L["style"], Map.Style())
  local first = Imagery.pool[1]
  if first then
    local w, h = first:GetSize()
    lines[#lines + 1] = string.format(
      "  %s %s shown=%s %dx%d",
      L["first"],
      tostring(first:GetTexture()),
      tostring(first:IsShown()),
      math.floor((w or 0) + 0.5),
      math.floor((h or 0) + 0.5)
    )
  end
  for _, z in ipairs(Imagery.Drawn(camera)) do
    lines[#lines + 1] = string.format(
      "  map %d %s depth %d, %d %s, %dx%d px",
      z.map,
      tostring(z.name),
      z.depth,
      z.tiles,
      L["art tiles"],
      z.w,
      z.h
    )
  end
  lines[#lines + 1] = string.format(
    "%s: %d %s, %d %s, %d %s, %d %s, %d %s",
    L["Pins"],
    Pins.stats.pins,
    L["pins"],
    Pins.stats.clusters,
    L["clusters"],
    Pins.stats.areas,
    L["areas"],
    Pins.stats.lines,
    L["lines"],
    Pins.stats.labels,
    L["labels"]
  )
  return lines
end
