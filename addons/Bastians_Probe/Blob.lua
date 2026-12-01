-- The probe of the game's quest areas and the account's finds (map.md "The game's quest areas and the
-- account's finds", ). `/bprobe blob`: the game's QuestPOIFrame in a window
-- of the probe over the player's zone, per quest of the log there: what it answers on a grid of map
-- fractions, at other sizes, hidden and undrawn, at the player's place against
-- C_Minimap.IsInsideQuestBlob, its tooltip indexes and lines; then a screenshot. Once by itself after
-- a login with such a quest (run key blob-2). Under the frame four small ones, each new, drawn in
-- another order (01.12.2026: on Bastian's map the areas lay in the sea at 1/1.8 of the zone and
-- kept that size at every zoom; they were drawn before the frame had its size): the screenshot
-- shows which order paints the areas into the frame. From every login, passively: the minimap's tooltip
-- under the real mouse and every loot from an object or creature (whether a hovered dot can be
-- placed, whether the finds see what a node was). Never another player's name (CLAUDE.md §8): a
-- tooltip line neither the log nor the Data knows is kept only as its shape.
-- luacheck: ignore 113 143
local _, ns = ...
local P = ns.Probe

local KEY = "blob-2"
local KEPT = 5 -- runs kept
local GRID, SMALL = 40, 20 -- cells per side: the shape, and the size variants
local MAX_QUESTS = 6
local SIZES = { 4000, 32000 } -- px, the frame's width in the size variants (height two thirds)
local W, H = 600, 400 -- the frame in the window
local VW, VH, VGAP = 141, 94, 12 -- a variant's frame under it (four in a row), the gap between two
local VARIANTS = { -- the order of each new frame's calls; the screenshot is the measurement
  { key = "drawn-sized", label = "drawn, then sized" }, -- Bastian's map until 01.12.2026
  { key = "sized-drawn", label = "sized, drawn at once" },
  { key = "sized-later", label = "sized, drawn a frame later" }, -- Bastian's map since
  { key = "clipped-later", label = "same, in a clipping frame" }, -- the map's clip cuts its children
}
local LOGIN_DELAY = 90 -- seconds after a login
local RETRY, TRIES = 60, 10 -- no quest on the map yet, or busy: look again
local SHOT_WAIT = 0.6
local HOVERS, LOOTS = 40, 30 -- passive records kept
local METHODS = {
  "SetMapID",
  "GetMapID",
  "DrawBlob",
  "DrawAll",
  "DrawNone",
  "UpdateMouseOverTooltip",
  "GetNumTooltips",
  "GetTooltipIndex",
  "SetFillTexture",
  "SetBorderTexture",
  "SetFillAlpha",
  "SetBorderAlpha",
  "SetBorderScalar",
  "EnableMerging",
  "EnableSmoothing",
}

local Blob = {}
P.blob = Blob

local win, frame -- the probe's window and its QuestPOIFrame
local session = { tries = 0 }

local function secret(v)
  local fn = rawget(_G, "issecretvalue")
  return v ~= nil and type(fn) == "function" and fn(v) == true
end

local function record()
  local db = P.db()
  db.results.blob = db.results.blob or { runs = {}, hovers = {}, loots = {} }
  local r = db.results.blob
  r.runs, r.hovers, r.loots = r.runs or {}, r.hovers or {}, r.loots or {}
  return r
end

local function keep(list, entry, most)
  list[#list + 1] = entry
  while #list > most do
    table.remove(list, 1)
  end
  return entry
end

local function lookup(obj, name)
  local ok, fn = pcall(function()
    return obj[name]
  end)
  return ok and type(fn) == "function" and fn or nil
end

local function playerPlace()
  local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local pos = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
  local x, y
  if pos and pos.GetXY then
    x, y = pos:GetXY()
  end
  if secret(mapID) or secret(x) or secret(y) then
    return nil
  end
  return mapID, x, y
end

-- The log's quests the client places on the map: { questID, x, y, complete, title, logIndex }.
local function questsOn(mapID)
  local out = {}
  local ok, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)
  for _, q in ipairs(ok and type(list) == "table" and list or {}) do
    local id = q.questID
    if type(id) == "number" and not secret(id) and #out < MAX_QUESTS then
      out[#out + 1] = {
        questID = id,
        x = q.x,
        y = q.y,
        complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(id) or false,
        title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id) or nil,
        logIndex = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id) or nil,
      }
    end
  end
  return out
end

-- What the frame answers on an n x n grid of map fractions (cell centres): the cells inside, per
-- questID, the first inside cell, and with `rows` the shape (# inside, . outside, ! error, s secret).
local function grid(f, n, rows)
  local update = lookup(f, "UpdateMouseOverTooltip")
  if not update then
    return { err = "no UpdateMouseOverTooltip" }
  end
  local out = { n = n, inside = 0, ids = {}, errors = 0, secret = 0 }
  local shape = {}
  for r = 1, n do
    local y = (r - 0.5) / n
    local line = {}
    for c = 1, n do
      local x = (c - 0.5) / n
      local ok, q = pcall(update, f, x, y)
      local mark = "."
      if not ok then
        out.errors, mark = out.errors + 1, "!"
        out.err = out.err or tostring(q)
      elseif secret(q) then
        out.secret, mark = out.secret + 1, "s"
      elseif q then
        out.inside, mark = out.inside + 1, "#"
        out.ids[q] = (out.ids[q] or 0) + 1
        out.first = out.first or { x, y }
      end
      line[c] = mark
    end
    shape[r] = table.concat(line)
  end
  out.rows = rows and shape or nil
  return out
end

local function cellAt(g, x, y)
  if not (g and g.rows and x and y) then
    return nil
  end
  local r = math.min(g.n, math.max(1, math.floor(y * g.n) + 1))
  local c = math.min(g.n, math.max(1, math.floor(x * g.n) + 1))
  return string.sub(g.rows[r], c, c)
end

local function getWindow()
  if win then
    win:Show()
    return win
  end
  win = CreateFrame("Frame", "BastiansProbeBlob", UIParent)
  win:SetSize(W + 20, H + 60 + VH + 40)
  win:SetPoint("CENTER")
  win:SetFrameStrata("TOOLTIP")
  win:SetFrameLevel(100)
  local bg = win:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.05, 0.05, 0.08, 0.92)
  win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  win.title:SetPoint("TOPLEFT", 10, -8)
  win.sub = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.sub:SetPoint("TOPLEFT", 10, -26)
  win.edge = win:CreateTexture(nil, "BORDER") -- the frame's rectangle, faint
  win.edge:SetPoint("TOPLEFT", 10, -50)
  win.edge:SetSize(W, H)
  win.edge:SetColorTexture(0.2, 0.25, 0.3, 0.6)
  win.you = win:CreateTexture(nil, "OVERLAY")
  win.you:SetTexture("Interface\\Minimap\\MinimapArrow")
  win.you:SetSize(24, 24)
  return win
end

local function newFrame(out)
  if frame then
    return frame
  end
  local ok, f = pcall(CreateFrame, "QuestPOIFrame", nil, getWindow())
  out.create = { ok = ok, err = not ok and tostring(f) or nil }
  if not ok then
    return nil
  end
  frame = f
  return f
end

-- Four new frames under the large one, every quest drawn on each, in four orders of the calls.
-- A new frame per run: a used one has had its size for many frames.
local function drawVariants(out, mapID, quests)
  for _, old in ipairs(win.variants or {}) do
    old.frame:Hide()
    old.holder:Hide()
    old.label:Hide()
  end
  win.variants = {}
  out.variants = {}
  local function look(f)
    P.tryMethod(f, "SetFillTexture", "Interface\\WorldMap\\UI-QuestBlob-Inside")
    P.tryMethod(f, "SetBorderTexture", "Interface\\WorldMap\\UI-QuestBlob-Outside")
    P.tryMethod(f, "SetFillAlpha", 128)
    P.tryMethod(f, "SetBorderAlpha", 192)
    P.tryMethod(f, "SetBorderScalar", 1)
    P.tryMethod(f, "SetMapID", mapID or 0)
  end
  local function draw(f)
    P.tryMethod(f, "DrawNone")
    for _, q in ipairs(quests) do
      P.tryMethod(f, "DrawBlob", q.questID, true)
    end
  end
  for i, v in ipairs(VARIANTS) do
    local left, top = 10 + (i - 1) * (VW + VGAP), 50 + H + 24
    local holder = CreateFrame("Frame", nil, win)
    holder:SetPoint("TOPLEFT", win, "TOPLEFT", left, -top)
    holder:SetSize(VW, VH)
    if v.key == "clipped-later" and holder.SetClipsChildren then
      holder:SetClipsChildren(true)
    end
    local edge = holder:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0.2, 0.25, 0.3, 0.6)
    local label = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, 3)
    label:SetText(i .. ": " .. v.label)
    local ok, f = pcall(CreateFrame, "QuestPOIFrame", nil, holder)
    if ok and f then
      local function size()
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
        f:SetSize(VW, VH)
      end
      look(f)
      if v.key == "drawn-sized" then
        draw(f)
        size()
      elseif v.key == "sized-drawn" then
        size()
        draw(f)
      else
        size()
        C_Timer.After(0, function()
          draw(f)
        end)
      end
      win.variants[#win.variants + 1] = { frame = f, holder = holder, label = label }
      out.variants[i] = v.key
    else
      holder:Hide()
      label:Hide()
      out.variants[i] = v.key .. ": " .. tostring(f)
    end
  end
end

local function place(f, w, h, shown)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -50)
  f:SetSize(w, h)
  f:SetShown(shown ~= false)
end

-- One quest: drawn alone, its grid, the variants, the player's cell, the tooltip at an inside cell.
local function oneQuest(f, q, px, py)
  local rec = { questID = q.questID, complete = q.complete, title = q.title, poi = { q.x, q.y } }
  P.tryMethod(f, "DrawNone")
  rec.draw = P.tryMethod(f, "DrawBlob", q.questID, true)
  rec.grid = grid(f, GRID, true)
  rec.sizes = {}
  for _, w in ipairs(SIZES) do
    place(f, w, math.floor(w * 2 / 3), true)
    rec.sizes[tostring(w)] = grid(f, SMALL).inside
  end
  place(f, W, H, false)
  rec.hidden = grid(f, SMALL).inside
  place(f, W, H, true)
  P.tryMethod(f, "DrawNone")
  rec.undrawn = grid(f, SMALL).inside
  P.tryMethod(f, "DrawBlob", q.questID, true)
  rec.small = grid(f, SMALL).inside -- drawn again, at the variants' grid
  rec.insideAPI = P.try(C_Minimap and C_Minimap.IsInsideQuestBlob, q.questID)
  if px and py then
    rec.atPlayer = P.tryMethod(f, "UpdateMouseOverTooltip", px, py)
    rec.cellAtPlayer = cellAt(rec.grid, px, py)
  end
  local first = rec.grid.first
  if first then
    rec.atFirst = P.tryMethod(f, "UpdateMouseOverTooltip", first[1], first[2])
    rec.numTooltips = P.tryMethod(f, "GetNumTooltips")
    local n = rec.numTooltips.ok and tonumber(rec.numTooltips.ret[1]) or 0
    rec.tips = {}
    for i = 1, math.min(n, 8) do
      local idx = P.tryMethod(f, "GetTooltipIndex", i)
      local index = idx.ok and idx.ret[1] or nil
      local tip = { index = index }
      if type(index) == "number" and q.logIndex then
        tip.poiLine = P.try(rawget(_G, "GetQuestPOILeaderBoard"), index, q.logIndex)
      end
      rec.tips[i] = tip
    end
    if q.logIndex then
      rec.count = P.try(rawget(_G, "GetNumQuestLeaderBoards"), q.logIndex)
      rec.logLine = P.try(rawget(_G, "GetQuestLogLeaderBoard"), 1, q.logIndex)
    end
  end
  return rec
end

local function finishRun(out, f, quests, px, py, onDone)
  -- for the screenshot: every quest of the map drawn, the player's arrow on the frame
  P.tryMethod(f, "DrawNone")
  for _, q in ipairs(quests) do
    P.tryMethod(f, "DrawBlob", q.questID, true)
  end
  place(f, W, H, true)
  local okVariants, errVariants = pcall(drawVariants, out, out.map, quests)
  if not okVariants then
    out.variantsErr = tostring(errVariants)
  end
  if px and py then
    win.you:ClearAllPoints()
    win.you:SetPoint("CENTER", win, "TOPLEFT", 10 + px * W, -(50 + py * H))
    win.you:Show()
  else
    win.you:Hide()
  end
  win.sub:SetText(
    string.format(
      "map %s, %d quest(s): every one drawn; the arrow is you; below: four orders of the calls",
      tostring(out.map),
      #quests
    )
  )
  C_Timer.After(SHOT_WAIT, function()
    out.screenshot = P.try(rawget(_G, "Screenshot"))
    out.done = P.now()
    P.say(
      "blob: %d quest(s) on map %s recorded, screenshot taken; /reload saves it (/bprobe hide)",
      #quests,
      tostring(out.map)
    )
    if onDone then
      onDone(out)
    end
  end)
end

-- The run. `reason` is "login" or "by hand"; onDone(out) after the screenshot.
function Blob.Run(reason, onDone)
  local db = P.db()
  local out = { at = P.now(), build = db.meta and db.meta.build, reason = reason, quests = {} }
  keep(record().runs, out, KEPT)
  local mapID, px, py = playerPlace()
  out.map, out.player = mapID, { px, py }
  out.mapInfo = P.try(C_Map and C_Map.GetMapInfo, mapID)
  out.questPOI = P.try(rawget(_G, "GetCVarBool"), "questPOI")
  local quests = mapID and questsOn(mapID) or {}
  out.onMap = #quests
  local w = getWindow()
  w.title:SetText("Bastian's probe: the game's quest areas (/bprobe hide)")
  local f = newFrame(out)
  if not f then
    w.sub:SetText("no QuestPOIFrame: " .. tostring(out.create and out.create.err))
    out.done = P.now()
    P.say("blob: the client made no QuestPOIFrame: %s", tostring(out.create and out.create.err))
    if onDone then
      onDone(out)
    end
    return out
  end
  out.methods = {}
  for _, name in ipairs(METHODS) do
    out.methods[name] = lookup(f, name) and true or false
  end
  place(f, W, H, true)
  P.tryMethod(f, "SetFillTexture", "Interface\\WorldMap\\UI-QuestBlob-Inside")
  P.tryMethod(f, "SetBorderTexture", "Interface\\WorldMap\\UI-QuestBlob-Outside")
  P.tryMethod(f, "SetFillAlpha", 128)
  P.tryMethod(f, "SetBorderAlpha", 192)
  P.tryMethod(f, "SetBorderScalar", 1)
  out.setMap = P.tryMethod(f, "SetMapID", mapID or 0)
  out.getMap = P.tryMethod(f, "GetMapID")
  local i = 0
  local function step()
    i = i + 1
    local q = quests[i]
    if not q then
      finishRun(out, f, quests, px, py, onDone)
      return
    end
    local ok, rec = pcall(oneQuest, f, q, px, py)
    out.quests[i] = ok and rec or { questID = q.questID, err = tostring(rec) }
    C_Timer.After(0, step) -- one quest per frame
  end
  step()
  return out
end

-- Once by itself after a login, when a quest of the log stands on the player's map and nothing else
-- runs; the run key is set when it has run.
local function due()
  local db = P.db()
  return not (db.sequences and db.sequences[KEY])
end

local function tryLogin()
  if not due() then
    return
  end
  session.tries = session.tries + 1
  local mapID = playerPlace()
  local fighting = InCombatLockdown and InCombatLockdown()
  if P.busy() or fighting or not mapID or #questsOn(mapID) == 0 then
    if session.tries < TRIES then
      C_Timer.After(RETRY, tryLogin)
    end
    return
  end
  Blob.Run("login", function()
    local db = P.db()
    db.sequences = db.sequences or {}
    db.sequences[KEY] = { at = P.now(), build = db.meta and db.meta.build }
  end)
end

-- ---------------------------------------------------------------------------------------------
-- Passive: the minimap's tooltip under the real mouse, the loot of objects and creatures
-- ---------------------------------------------------------------------------------------------

local known -- texts the log and the Data know, made once per login: lower case -> true

local function knownTexts()
  if known then
    return known
  end
  known = {}
  local n = C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries() or 0
  for i = 1, n do
    local info = C_QuestLog.GetInfo and C_QuestLog.GetInfo(i)
    if info and info.title and not secret(info.title) then
      known[string.lower(info.title)] = true
    end
    if info and info.questID and info.questID > 0 then
      for _, o in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
        if type(o.text) == "string" and not secret(o.text) then
          known[string.lower(o.text)] = true
        end
      end
    end
  end
  return known
end

-- A tooltip line as it may be kept: verbatim when the log or the Data knows it, else its shape.
local function keepLine(text)
  if type(text) ~= "string" or secret(text) then
    return secret(text) and "<secret>" or nil
  end
  local plain = string.gsub(string.gsub(string.gsub(text, "|c%x%x%x%x%x%x%x%x", ""), "|r", ""), "|T.-|t", "")
  if knownTexts()[string.lower(plain)] then
    return plain
  end
  local core = rawget(_G, "Bastians")
  local d = core and core.GetService and core:GetService("data")
  if d and d.Find then
    for _, typ in ipairs({ "node", "object", "npc" }) do
      local ok, hits = pcall(d.Find, d, typ, plain, 4)
      for _, hit in ipairs(ok and hits or {}) do
        if type(hit.name) == "string" and string.lower(hit.name) == string.lower(plain) then
          return plain
        end
      end
    end
  end
  return { shape = (string.gsub(string.gsub(string.gsub(plain, "%u", "A"), "%l", "a"), "[\128-\255]+", "?")) }
end

local lastHover = -math.huge

local function hovered(how, lines)
  local now = GetTime()
  if now - lastHover < 0.5 then
    return -- one record per half second while the mouse rests on a dot
  end
  lastHover = now
  local x, y = GetCursorPosition()
  local s = Minimap:GetEffectiveScale() or 1
  local cx, cy = Minimap:GetCenter()
  local entry = {
    at = P.now(),
    how = how,
    lines = {},
    offset = cx and { x / s - cx, y / s - cy } or nil, -- minimap units right and up of its centre
    size = { Minimap:GetWidth(), Minimap:GetHeight() },
    zoom = P.tryMethod(Minimap, "GetZoom"),
    radius = P.try(C_Minimap and C_Minimap.GetViewRadius),
    rotate = P.try(rawget(_G, "GetCVar"), "rotateMinimap"),
    place = { playerPlace() },
  }
  for i, line in ipairs(lines) do
    if i > 6 then
      break
    end
    entry.lines[i] = keepLine(line)
  end
  keep(record().hovers, entry, HOVERS)
end

local function tooltipLines()
  local out = {}
  for i = 1, math.min(GameTooltip:NumLines() or 0, 6) do
    local fs = _G["GameTooltipTextLeft" .. i]
    out[#out + 1] = fs and fs:GetText() or nil
  end
  return out
end

local hooked = false
local function hookTooltips()
  if hooked then
    return
  end
  hooked = true
  local processor = rawget(_G, "TooltipDataProcessor")
  local kinds = type(Enum) == "table" and Enum.TooltipDataType
  if processor and processor.AddTooltipPostCall and kinds and kinds.MinimapMouseover then
    pcall(processor.AddTooltipPostCall, kinds.MinimapMouseover, function(_, data)
      local lines = {}
      for _, l in ipairs(type(data) == "table" and data.lines or {}) do
        lines[#lines + 1] = l.leftText
      end
      local ok, err = pcall(hovered, "data", lines)
      if not ok then
        record().hoverError = tostring(err) -- kept for the next look, the game goes on
      end
    end)
  end
  GameTooltip:HookScript("OnShow", function(tip)
    if tip:GetOwner() == Minimap then
      local ok, err = pcall(hovered, "owner", tooltipLines())
      if not ok then
        record().hoverError = tostring(err)
      end
    end
  end)
end

local lastCast -- { spellID, at } the player's last cast
local events

local function onLoot()
  local n = GetNumLootItems and GetNumLootItems() or 0
  local entry = { at = P.now(), slots = {}, fishing = IsFishingLoot and IsFishingLoot() or false }
  entry.place = { playerPlace() }
  if lastCast and GetTime() - lastCast.at < 5 then
    entry.cast = lastCast.spellID
  end
  for i = 1, math.min(n, 8) do
    local guid = GetLootSourceInfo and GetLootSourceInfo(i)
    local link = GetLootSlotLink and GetLootSlotLink(i)
    local slot = { item = type(link) == "string" and tonumber(string.match(link, "item:(%d+)")) or nil }
    if type(guid) == "string" and not secret(guid) then
      local kind, id = string.match(guid, "^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
      if kind == "GameObject" or kind == "Creature" or kind == "Vehicle" then
        slot.kind, slot.id = kind, tonumber(id)
      else
        slot.kind = string.match(guid, "^(%a+)") or "?" -- a player's or an item's: the kind only
      end
    elseif secret(guid) then
      slot.kind = "<secret>"
    end
    entry.slots[i] = slot
  end
  keep(record().loots, entry, LOOTS)
end

local function listen()
  if events then
    return
  end
  events = CreateFrame("Frame")
  events:RegisterEvent("LOOT_OPENED")
  events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
  events:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "LOOT_OPENED" then
      local ok, err = pcall(onLoot)
      if not ok then
        record().lootError = tostring(err)
      end
    elseif unit == "player" and not secret(spellID) then
      lastCast = { spellID = spellID, at = GetTime() }
    end
  end)
end

-- the probe's hooks (Probe.lua): the command, its help line, the login step
P.commands.blob = function(arg)
  if arg == "hide" then
    if win then
      win:Hide()
    end
    return
  end
  Blob.Run("by hand")
end
P.help[#P.help + 1] = "/bprobe blob - the game's quest areas: QuestPOIFrame over your zone, its answers on a"
  .. " grid, at your place, its tooltip lines, a screenshot (once by itself after a login with a quest"
  .. " on your map); the minimap's tooltip and the loot of nodes are recorded from every login"
P.onLogin[#P.onLogin + 1] = function()
  known = nil
  hookTooltips()
  listen()
  if due() then
    C_Timer.After(LOGIN_DELAY, tryLogin)
  end
end
P.onHide[#P.onHide + 1] = function()
  if win then
    win:Hide()
  end
end
