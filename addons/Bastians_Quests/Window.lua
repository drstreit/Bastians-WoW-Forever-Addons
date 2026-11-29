-- The Quests views and pages (quests.md, ADR 0012, ADR 0013): My quests (the log), All quests and
-- Attunements as views of the one window (the Browser hosts them, core-contracts §7b); the zone page
-- (Zone and Here of old) and the chain live on entity pages as detail sections (Registrations.lua);
-- the secure quest-item bar of the log view; and a fallback host (this addon's own window) that shows
-- the same views and pages in a game without the Browser. Views talk only to the host they are
-- given; rebuilds are coalesced by the host.
local _, ns = ...
local B = Bastians
local L = ns.L
local S = B.UI.Style
local Widgets = B.UI.Widgets
local State, V, R = ns.State, ns.Views, ns.Rows

local W = {}
ns.Window = W

-- { key, title }: the view id is "quests." .. key
local VIEWS = {
  { "log", "My quests" },
  { "all", "All quests" },
  { "attune", "Attunements" },
  { "class", "Class quests" }, -- quests.md "Class quests" (catalog review A3.1)
}
W.VIEWS = VIEWS
W.REFRESH = "BASTIANS_QUESTS_VIEWS" -- Quests' own re-render message (bags, factions, Spoken)
local ITEM_BUTTONS = 8
local RENDER_DELAY = 0.05

local mod
local itemBar -- the secure quest-item bar of the log view
local barHost -- the host the bar sits next to, while the log view is shown

local function db()
  return mod.db.profile
end

local function data()
  return B:GetService("data")
end

local function viewID(key)
  return "quests." .. key
end

-- The player's map and position on it (map fractions); nil in instances without a map.
local function playerPlace()
  local _, _, _, map, x, y = B.Coords.Player()
  return map, x, y
end
W.PlayerPlace = playerPlace

-- The map a view shows: the one chosen in its args, else the player's.
local function currentMap(args)
  return (args and args.map) or (playerPlace())
end

-- The player's position on `map` (map fractions) when the player is on it, else nil.
local function playerOn(map)
  local pm, x, y = playerPlace()
  if map and map == pm then
    return x, y
  end
  return nil, nil
end
W.PlayerOn = playerOn

-- ---------------------------------------------------------------------------------------------
-- Quest text and quest item sources for the log view
-- ---------------------------------------------------------------------------------------------

local function questItemOf(entry)
  local item = B.Compat.GetQuestItem(entry.index)
  if item and item.inBags then
    return item
  end
  return nil
end

-- ---------------------------------------------------------------------------------------------
-- The secure quest-item bar (SecureActionButtonTemplate, type "item"). The host's tree must not
-- hold secure buttons (ADR 0012), so the log view shows the usable quest items of the log in a
-- strip of its own next to the host window. Created, filled, moved and hidden out of combat only
-- (CLAUDE.md golden rule 6): in combat the wish is kept and PLAYER_REGEN_ENABLED carries it out. It is
-- placed by screen coordinates, never anchored to the host, so the host stays free to move and hide.
-- ---------------------------------------------------------------------------------------------

local pendingItems, pendingHide

local function makeItemBar()
  if itemBar or InCombatLockdown() then
    return itemBar
  end
  itemBar = CreateFrame("Frame", "BastiansQuestsItemBar", UIParent)
  itemBar:SetSize(30, 30)
  itemBar:SetFrameStrata("FULLSCREEN_DIALOG")
  S.panel(itemBar, S.C.panel)
  itemBar:Hide()
  itemBar.buttons = {}
  for i = 1, ITEM_BUTTONS do
    local b = CreateFrame("Button", "BastiansQuestsItem" .. i, itemBar, "SecureActionButtonTemplate")
    b:SetSize(26, 26)
    b:SetPoint("TOP", itemBar, "TOP", 0, -2 - (i - 1) * 28)
    -- both, as Blizzard's action buttons: a mouse click always acts on its release, a key binding
    -- on the press when "cast on key down" is on (SecureActionButton_OnClick); only "AnyDown"
    -- left a mouse click without effect for players with that setting (01.11.2026)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "item")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.edges = S.border(b, S.C.accent)
    b:SetScript("OnEnter", function(self)
      if not (GameTooltip and self.itemID) then
        return
      end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(self.itemID)
      end
      if self.title then
        S.TipLine(GameTooltip, self.title, "tipGold")
      end
      S.TipLine(GameTooltip, L["Click: use the quest item"], "tipDim")
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
      if GameTooltip then
        GameTooltip:Hide()
      end
    end)
    b:Hide()
    itemBar.buttons[i] = b
  end
  W.itemBar = itemBar
  return itemBar
end

-- items = { { itemID, icon, title } } of the log view or the Here column; nil hides the bar.
-- `host` (C4) names the frame the bar sits next to from now on.
function W.SetItemBar(items, host)
  if host then
    barHost = host
  end
  pendingItems, pendingHide = items, items == nil
  if InCombatLockdown() then
    W.combatLocked = true
    return
  end
  W.combatLocked = false
  if items == nil then
    if itemBar then
      itemBar:Hide()
    end
    return
  end
  local bar = makeItemBar()
  if not bar then
    return
  end
  local n = 0
  for i, b in ipairs(bar.buttons) do
    local it = items[i]
    if it then
      n = i
      if b.itemID ~= it.itemID then
        b:SetAttribute("item", "item:" .. it.itemID)
        b.itemID = it.itemID
        b.icon:SetTexture(it.icon or C_Item.GetItemIconByID(it.itemID) or 134400)
      end
      b.title = it.title
      b:Show()
    else
      b.itemID = nil
      b:Hide()
    end
  end
  if n == 0 then
    bar:Hide()
    return
  end
  local frame = barHost and barHost.frame
  local right, top = frame and frame:GetRight(), frame and frame:GetTop()
  bar:SetHeight(4 + n * 28)
  bar:ClearAllPoints()
  if right and top then
    bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", right + 2, top - 60)
  else
    bar:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0) -- the host did not say where it is
  end
  bar:Show()
end

-- ---------------------------------------------------------------------------------------------
-- The views: each renders into the host it is given (core-contracts §7b)
-- ---------------------------------------------------------------------------------------------

-- The usable quest items of the log view's rows, for the item bar.
local function itemsOf(rows)
  local out, seen = {}, {}
  local function walk(list)
    for _, row in ipairs(list or {}) do
      if row.useItem and not seen[row.useItem] then
        seen[row.useItem] = true
        out[#out + 1] = { itemID = row.useItem, icon = row.itemIcon, title = row.itemTitle or row.title }
      end
      walk(row.children)
    end
  end
  walk(rows)
  return out
end

W.ItemsOf = itemsOf -- the Here column's "My quests here" section feeds the bar the same way (C4)
W.QuestItemOf = questItemOf

-- The tracker's filters: profile flags the log view's toolbar and the
-- settings hub toggle; "My quests here" in the Here column honours them too. Returns an opts
-- table for Views.active with the filters set.
function W.LogFilters()
  local p = db()
  return {
    hideDone = p.logHideDone == true,
    trackedOnly = p.logTrackedOnly == true,
  }
end

-- The open leads of the Library's tales for My quests (quests.md "Tales in the tracker"), through
-- the library service only; nil without the Library or with the setting off.
function W.Leads()
  local lib = db().logTales ~= false and B:GetService("library")
  return lib and lib:Leads() or nil
end

-- Whether My quests shows the leads where the player looks while playing: the tracker frame on and
-- the setting on (the Library's own lead card stays away then, library.md 10.3).
function W.ShowsLeads()
  return db().logTales ~= false and ns.Tracker ~= nil and ns.Tracker.Enabled() or false
end

-- A toggle of the log view (core-contracts §7b): a chip on a band, filled while on; a click
-- flips the profile flag.
local function logToggle(host, key, label, tip)
  local p = db()
  return {
    id = key,
    kind = "toggle",
    on = p[key] == true,
    align = "right",
    label = label,
    tooltip = tip,
    onClick = function()
      p[key] = p[key] ~= true
      host:Render()
    end,
  }
end

-- My quests: the log sorted by what to do on the player's map, with the item bar.
local function renderLog(host, args)
  local map = currentMap(args)
  local name = map and R.zoneName(map) or L["Unknown zone"]
  local controls = {
    { id = "zone", kind = "label", text = name },
    logToggle(host, "logHideDone", L["Hide done"], L["Hide the complete quests (ready to hand in)."]),
    logToggle(host, "logTrackedOnly", L["Tracked"], L["Show only the quests on the objective tracker."]),
  }
  if B:GetService("route") then -- the quest round (R26.4): only while Route can plan it
    controls[#controls + 1] = {
      id = "round",
      kind = "button",
      shape = "chip", -- beside the two toggles, as the board draws it
      align = "right",
      label = L["Quest round"],
      tooltip = L["A route through every open quest and every hand-in of the log, in the best order."],
      onClick = function()
        ns.Round.Start()
      end,
    }
  end
  host:SetControls(controls)
  local px, py = playerOn(map)
  local opts = W.LogFilters()
  opts.questItem, opts.onOpen = questItemOf, ns.Sheet.Toggle
  local rows, s = V.active(map, px, py, opts)
  local tales = V.tales(W.Leads(), function(tale)
    local lib = B:GetService("library")
    if lib then
      lib:Open(tale)
    end
  end)
  if tales then
    table.insert(rows, 1, tales) -- first: a lead is short and few are open (quests.md)
  end
  host:SetRows(rows)
  host:SetSummary(V.activeSummary(s))
  W.SetItemBar(itemsOf(rows))
end

local function renderAll(host)
  local kinds, bands = {}, {}
  for _, k in ipairs(V.KINDS) do
    kinds[#kinds + 1] = { key = k, label = k == "any" and L["Any type"] or L[k] }
  end
  for _, b in ipairs(V.BANDS) do
    bands[#bands + 1] = { key = b, label = b == "any" and L["Any level"] or b }
  end
  host:SetControls({
    {
      id = "kind",
      kind = "select",
      value = db().allKind or "any",
      options = kinds,
      onChange = function(key)
        db().allKind = key
        host:Render()
      end,
    },
    {
      id = "band",
      kind = "select",
      value = db().allBand or "any",
      options = bands,
      onChange = function(key)
        db().allBand = key
        host:Render()
      end,
    },
    {
      id = "texts",
      kind = "button",
      align = "right",
      label = L["load texts"],
      onClick = function()
        local d = data()
        if d then
          d:LoadPack("text")
        end
      end,
    },
  })
  local filter = { status = db().allStatus, kind = db().allKind, band = db().allBand }
  local d = data()
  local textOf
  if d and d:PackLoaded("text") then
    textOf = function(qid)
      local rec = d:Get("questText", qid)
      return rec and rec.details or nil
    end
  end
  -- a build that runs for these filters shows its rows when done: a quest event per loot started
  -- it again and again, so it never finished
  local buildKey = table.concat(
    { tostring(filter.status), tostring(filter.kind), tostring(filter.band) },
    "|"
  ) .. (textOf and "|text" or "")
  local job = W.allJob
  if job and not (job:IsDone() or job:IsCancelled()) and W.allKey == buildKey then
    host:SetSummary(L["Building the list ..."])
    return
  end
  local state = State.ForLogic()
  host:SetSummary(L["Building the list ..."])
  host:SetChips({}, nil, nil)
  host:SetRows({ R.note("note:building", L["Building the list ..."]) })
  local rows, counts
  W.allKey = buildKey
  W.allJob = host:Job("quests-all", function(yield)
    local shown
    rows, counts, shown = V.all(state, filter, yield, textOf)
    counts.shown = shown
  end, function()
    W.allRows, W.allCounts = rows, counts
    local text = tostring(counts.shown or 0) .. " " .. L["quests shown"]
    if not (d and d:PackLoaded("text")) then
      text = text .. "  " .. R.COLOR.grey .. L["(titles only; load the quest texts to search them)"] .. "|r"
    end
    host:SetSummary(text)
    host:SetChips(V.statusChips(counts), db().allStatus, function(key)
      db().allStatus = key
      host:Render()
    end, L["Status"]) -- one pill of the filter bar (ADR 0016)
    host:SetRows(rows)
  end)
end

-- Straight-line yards between two map points through the world transforms; nil when unknown.
local function distanceYards(m1, x1, y1, m2, x2, y2)
  local c1, wx1, wy1 = B.Coords.ToWorld(m1, x1, y1)
  local c2, wx2, wy2 = B.Coords.ToWorld(m2, x2, y2)
  if not (c1 and c2) or c1 ~= c2 then
    return nil
  end
  return math.sqrt((wx1 - wx2) ^ 2 + (wy1 - wy2) ^ 2)
end

W.Yards = distanceYards

-- Seconds through the travel service (Data's shim over the world graph's cache); false when the
-- graph holds the place but has no time for it yet (an unknown leg, ranked again on
-- BASTIANS_GRAPH_TIMES); nil without an answer (no network there, a leg that does not start at the
-- character), where the straight line stands in.
local function travelSeconds(m1, x1, y1, m2, x2, y2)
  local travel = B:GetService("travel")
  if not travel then
    return nil
  end
  local c1, wx1, wy1 = B.Coords.ToWorld(m1, x1, y1)
  local c2, wx2, wy2 = B.Coords.ToWorld(m2, x2, y2)
  if not (c1 and c2) then
    return nil
  end
  local seconds, why = travel:Estimate({ c1, wx1, wy1 }, { c2, wx2, wy2 })
  if seconds then
    return seconds
  end
  return why == "unknown" and false or nil
end

local function priceOf(itemID)
  local prices = B:GetService("prices")
  local p = prices and prices:Price(itemID) or nil
  return p and p.median or nil
end

-- The scoring context from the settings and the services (Recommend.rank).
function W.RecommendContext(map)
  local px, py = playerOn(map)
  local p = db()
  return {
    px = px,
    py = py,
    log = State.log,
    hidden = State.hidden, -- the quests hidden from Do here (R3): left out of the ranking rows
    grouped = B.Compat.IsInGroup(),
    weights = { gold = p.weightGold, unlock = p.weightUnlock, next = p.weightNext },
    objectiveTime = {
      slay = p.timeSlay,
      loot = p.timeLoot,
      object = p.timeObject,
      event = p.timeEvent,
      delivery = p.timeDelivery,
    },
    distance = distanceYards,
    travel = travelSeconds,
    price = priceOf,
  }
end

local function renderAttune(host)
  host:SetControls({})
  local state = State.ForLogic()
  local rows, s = V.attunements(state, State.facts.faction, {
    hasItem = function(id)
      return B.Compat.GetItemCount(id) > 0
    end,
    rep = B.Compat.GetReputation,
    -- the raid's state as a chip after the list's name (data.md "Raid status" RS4)
    raid = function(instanceID)
      local service = data()
      return service and service.RaidState and service:RaidState(instanceID) or nil
    end,
  })
  host:SetRows(rows)
  host:SetSummary(V.attunementSummary(s))
end

-- Class quests (quests.md "Class quests", catalog review A3.1, 07.11.2026): every quest the data
-- restricts to classes and that this character's class and race may take, under the status headers
-- of the shared quest rows, by level in each. The ids are built once per data generation and
-- character in a job over every quest; a render after that draws them at once with fresh statuses
-- (a click on a class quest emptied the list to "Building the list ..."
-- and scanned every quest again).
local function drawClass(host, ids)
  local Logic = ns.Logic
  host:SetRows(ns.Registrations.QuestRowsFor(ids, true, "class") or {})
  if #ids == 0 then
    local facts = B.Compat.GetPlayerFacts()
    host:SetSummary(string.format(L["No class quests known for %s."], facts.className or facts.class or "?"))
    return
  end
  local state = State.ForLogic()
  local done = 0
  for _, qid in ipairs(ids) do
    if Logic.status(qid, state) == "done" then
      done = done + 1
    end
  end
  host:SetSummary(string.format(L["%d of %d class quests done"], done, #ids))
end

local function classKey()
  local facts = B.Compat.GetPlayerFacts()
  return tostring(ns.Logic.generation) .. ":" .. tostring(facts.class) .. ":" .. tostring(facts.race)
end

local function renderClass(host)
  host:SetControls({})
  local key = classKey()
  if W.classIds and W.classKey == key then
    drawClass(host, W.classIds)
    return
  end
  local job = W.classJob
  if job and not (job:IsDone() or job:IsCancelled()) and W.classJobKey == key then
    host:SetSummary(L["Building the list ..."])
    return
  end
  host:SetSummary(L["Building the list ..."])
  host:SetChips({}, nil, nil)
  local Logic = ns.Logic
  local state = State.ForLogic()
  local ids = {}
  W.classJobKey = key
  W.classJob = host:Job("quests-class", function(yield)
    local n = 0
    for _, qid in ipairs(Logic.allQuestIDs()) do
      n = n + 1
      if yield and n % 100 == 0 then
        yield()
      end
      local q = Logic.quest(qid)
      if q and Logic.isClassQuest(q) and Logic.canEverTake(q, state) then
        ids[#ids + 1] = qid
      end
    end
  end, function()
    W.classIds, W.classKey = ids, key
    drawClass(host, ids)
  end)
end

local RENDER = {
  log = renderLog,
  all = renderAll,
  attune = renderAttune,
  class = renderClass,
}

-- ---------------------------------------------------------------------------------------------
-- The fallback host: this addon's own window, used when no other host (the Browser) provides the
-- `views` service. It shows the Quests views and, as plain rows, any entity page (ADR 0013: the
-- zone page and the quest page are the player's way in).
-- ---------------------------------------------------------------------------------------------

local TREE_LEFT, TREE_RIGHT = 6, 20 -- the rows' room beside the fold marks and the scroll bar
local SUM_TOP, SUM_H, SUM_FOOT = 8, 14, 6 -- the line that says what is shown (the board: 13)

local win, tree, bar, search, summary, tabs
local dossier -- the page renderer (Bastians.UI.Dossier, C2), in the tree's place while a page shows
local shown -- { id, args } of the view, or { page = ref } of the page, in the fallback window
local fallbackJob

local function fallbackHost(entry)
  local def = B:GetView(entry.id)
  local host = { args = entry.args, frame = win and win.frame, id = entry.id }
  function host.SetRows(_, rows)
    tree:SetRows(rows or {})
  end
  function host.SetSummary(_, text)
    summary:SetText(text or "")
  end
  function host.SetChips(_, chips, active, onChip, title)
    W.SetStatusChips(chips, active, onChip, title)
  end
  function host.SetControls(_, controls)
    bar:SetControls(controls)
  end
  function host.Job(_, name, fn, onDone)
    if fallbackJob then
      fallbackJob:Cancel()
    end
    fallbackJob = B.Jobs:Run(def and def.owner or mod, name, fn, {
      onDone = function(job)
        if job.cancelled or shown ~= entry then
          return
        end
        fallbackJob = nil
        if onDone then
          onDone()
        end
      end,
    })
    return fallbackJob
  end
  function host.Render()
    W.Render() -- a click (a chip, a zone, a filter) shows at once; events coalesce through W.Schedule
  end
  function host.IsShown()
    return win ~= nil and win:IsShown() and shown == entry
  end
  return host
end

local function leaveFallback()
  if fallbackJob then
    fallbackJob:Cancel()
    fallbackJob = nil
  end
  if W.shownView then
    local id = W.shownView
    W.shownView = nil
    B:ViewEvent(id, "hide")
  end
end

-- A view's chips in the window's band, one chip per choice with its count and All first (the
-- board's status row); a click on the chosen one or on All clears the choice.
function W.SetStatusChips(chips, active, onChip, title)
  local dims = {}
  if chips and #chips > 1 then
    dims[1] = {
      id = "chips1",
      title = title, -- the row's label in the band
      chips = true,
      choices = chips,
      active = active ~= nil and { [active] = true } or nil,
      onSelect = function(key)
        if onChip then
          onChip(key ~= active and key or nil)
        end
      end,
    }
  end
  bar.blockLabel = dims[1] and dims[1].title or nil
  tree:SetFilters(dims)
end

local function build()
  win = B.UI.Window("BastiansQuestsFrame", {
    head = "tall", -- a window opened to read (ADR 0084 decision 3)
    module = "Quests", -- the options button opens this page (R27.1)
    title = L["Quests"],
    width = 560,
    height = 580,
    minWidth = 550,
    db = db().window,
    onShow = function()
      W.Render()
    end,
    onHide = function()
      leaveFallback()
    end,
    onResize = function()
      W.LayoutOwn()
      if tree then
        tree:Refresh()
      end
      if dossier then
        dossier:Refresh()
      end
    end,
  })
  local content = win.content
  -- the views as the head's tabs (ADR 0084 decision 3): on a head too narrow for them a row of
  -- their own under it
  local items = {}
  for _, t in ipairs(VIEWS) do
    items[#items + 1] = { id = viewID(t[1]), label = L[t[2]] }
  end
  tabs = win:Bar({
    tabs = {
      items = items,
      onChange = function(id)
        B:ShowView(id, {})
      end,
    },
    onLayout = function()
      W.LayoutOwn()
    end,
  })
  -- the band under the head: the search, the view's controls, its status chips (the board)
  bar = Widgets.ControlBand(content, { search = L["Search quests ..."] })
  bar.onHeight = function()
    if tree then
      tree:Refresh()
    end
  end
  search = bar.search
  search:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    if text == "" then
      self.hint:Show()
      self.clear:Hide()
    else
      self.hint:Hide()
      self.clear:Show()
    end
    if shown and shown.page and dossier then
      dossier:SetQuery(text)
    elseif tree then
      tree:SetQuery(text)
    end
  end)

  summary = S.text(content, 13, S.C.dim)
  summary:SetPoint("TOPLEFT", bar.frame, "BOTTOMLEFT", 15, -SUM_TOP)
  summary:SetPoint("TOPRIGHT", bar.frame, "BOTTOMRIGHT", -15, -SUM_TOP)
  summary:SetHeight(SUM_H)
  summary:SetJustifyH("LEFT")
  summary:SetWordWrap(false)

  -- the view's chips stand in the band, on a row of their own under the controls
  local chipHost = CreateFrame("Frame", nil, bar.frame)
  chipHost:SetHeight(1)
  tree = B.UI.Tree(content, {
    db = db().tree,
    ctx = { source = "quests" },
    capsSections = true, -- the sections as quiet headings (the board)
    filterHost = chipHost,
    onFilterHeight = function(_, chipsH)
      bar:SetBlockHeight(chipsH)
    end,
    onClick = function(row, button)
      if row.onClick and button ~= "RightButton" then
        row.onClick(row, button)
      elseif row.ref and button == "RightButton" then
        B.UI.EntityMenu(row.ref, nil, { source = "quests" })
      elseif row.group and row.hasChildren then
        tree:ToggleFold(row) -- a zone group folds on click
      elseif row.ref then
        B:ShowPage(row.ref) -- every ref in a row leads to its page, as in the Browser
      elseif row.hasChildren then
        tree:ToggleFold(row)
      end
    end,
  })
  bar.onBlockWidth = function(w)
    tree:SetFilterWidth(w)
  end
  bar:SetBlock(chipHost)
  tree.scroll:ClearAllPoints()
  tree.scroll:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", TREE_LEFT - 15, -SUM_FOOT)
  tree.scroll:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -TREE_RIGHT, 6)

  -- the page renderer (C2): the same dossier the Browser draws, in the tree's place on a page
  dossier = B.UI.Dossier(content, {
    ctx = { source = "quests" },
    onClick = function(row, button)
      if row.onClick and button ~= "RightButton" then
        row.onClick(row, button)
      elseif row.ref and button == "RightButton" then
        B.UI.EntityMenu(row.ref, nil, { source = "quests" })
      elseif row.ref then
        B:ShowPage(row.ref)
      end
    end,
  })
  dossier.frame:ClearAllPoints()
  dossier.frame:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", TREE_LEFT - 15, -SUM_FOOT)
  dossier.frame:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -TREE_RIGHT, 6)
  dossier:Hide()
  W.win, W.tree, W.bar, W.search, W.summary, W.dossier = win, tree, bar, search, summary, dossier
  W.tabs = tabs
  W.LayoutOwn()
end

-- The band's place and width: under the head, or under the tabs' own row on a narrow window.
function W.LayoutOwn()
  if not (win and bar and tabs) then
    return
  end
  local content = win.content
  local top = tabs:Room()
  bar.frame:ClearAllPoints()
  bar.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
  bar.frame:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -top)
  bar:Layout(content:GetWidth())
end

-- The tree (views) and the dossier (pages) share the space under the search box; one shows.
local function showTree(on)
  if on then
    dossier:Hide()
    tree.scroll:Show()
    tree.bar:Show()
  else
    tree:SetFilters({}) -- a page has no status chips
    tree.scroll:Hide()
    tree.bar:Hide()
    dossier:Show()
  end
end

-- Render what the fallback window shows now (the hot path is the coalesced W.Schedule).
function W.Render()
  if not (win and win:IsShown() and shown) then
    return
  end
  if shown.page then
    leaveFallback()
    local e = B:Entity(shown.page)
    win:SetTitle(e:Name() or shown.page)
    tabs.tabs:SetValue(nil) -- a page is no view: no tab is the shown one
    bar:SetControls({})
    showTree(false)
    local sections = dossier:Sections(shown.page) -- built in the page's palette
    dossier:SetSubject(shown.page, sections, { source = "quests" })
    if e:Name() == nil and #sections == 0 then
      summary:SetText(L["No data for this entity. Is Bastian's Data installed and loaded?"])
    else
      summary:SetText("")
    end
    return
  end
  showTree(true)
  win:SetTitle(L["Quests"]) -- the shown view is the head's filled tab
  tabs.tabs:SetValue(shown.id)
  local host = fallbackHost(shown)
  if W.shownView ~= shown.id then
    leaveFallback()
    W.shownView = shown.id
    B:ViewEvent(shown.id, "show", host)
  end
  W.SetStatusChips(nil)
  B:RenderView(shown.id, host)
end

local function fallbackOpen(entry)
  if not win then
    build()
  end
  shown = entry
  if win:IsShown() then
    win:Show() -- to the front
    W.Render()
  else
    win:Show() -- onShow renders
  end
  return true
end

-- Shows a view in the fallback window (the `views` service at priority 10).
local function fallbackShow(id, args)
  if not (mod and mod:IsEnabled() and B:GetView(id)) then
    return false
  end
  return fallbackOpen({ id = id, args = args or {} })
end

-- Shows an entity page in the fallback window.
local function fallbackPage(ref)
  if not (mod and mod:IsEnabled() and B.Entity.Parse(ref)) then
    return false
  end
  return fallbackOpen({ page = ref })
end

-- ---------------------------------------------------------------------------------------------
-- The facade the rest of the addon uses
-- ---------------------------------------------------------------------------------------------

-- The zone page of a map (the player's without one): the way in since ADR 0013. Since C4 a host
-- with a Here column (the Browser: `Open`) is opened as it is, the Here column is the zone.
function W.OpenZone(map, page)
  local host = B:GetService("views")
  if map == nil and not page and host and host.Open then
    return host:Open()
  end
  map = map or playerPlace()
  if not map then
    B:Say(L["No zone: the map position is unknown here."])
    return false
  end
  return B:ShowPage("zone:" .. map)
end

-- Open: "zone" | "here" (arg = map or nil: the zone page), "log" (the view), "all", "attune", a
-- quest id (its page); nil opens the player's zone page. Goes to the active host: the Browser,
-- else the fallback window.
function W.Open(which, arg)
  if not (mod and mod:IsEnabled()) then
    return false
  end
  if which == nil then
    return W.OpenZone(arg) -- the window with the Here column (C4), the zone page without one
  elseif which == "zone" or which == "here" then
    return W.OpenZone(arg, true) -- the zone page as the subject, said so
  elseif which == "active" then
    which = "log"
  end
  if tonumber(which) then
    return B:ShowPage("quest:" .. tonumber(which))
  end
  if not B:GetView(viewID(which)) then
    return false
  end
  return B:ShowView(viewID(which), {})
end

-- The Quests view shown by the active host, or nil.
local function shownQuestsView()
  local host = B:GetService("views")
  local id = host and host.Current and host:Current() or nil
  if id and string.sub(id, 1, 7) == "quests." then
    return id
  end
  return nil
end

-- True while the active host shows a Quests view or a zone page (what /bq toggles); a host with
-- a Here column (C4) counts as shown whenever its window is.
function W.IsShown()
  if shownQuestsView() then
    return true
  end
  local host = B:GetService("views")
  if host and host.Open then
    return host:IsShown() and true or false
  end
  local page = host and host.CurrentPage and host:CurrentPage() or nil
  return page ~= nil and B.Entity.Parse(page) == "zone"
end

-- The map the log view shows: the player's (args given: that view's).
function W.CurrentMap(args)
  return currentMap(args)
end

function W.Toggle()
  if W.IsShown() then
    W.Hide()
  else
    W.Open()
  end
end

function W.Hide()
  local host = B:GetService("views")
  if W.IsShown() and host and host.Hide then
    host:Hide()
  end
  if win then
    win:Hide()
  end
end

-- The module is switched off: its own window and the item bar go; another host (the Browser) stays
-- open and says the view is not available (ADR 0012: one shared window).
function W.HideOwn()
  if win then
    win:Hide()
  end
  barHost = nil
  W.SetItemBar(nil)
end

-- Coalesced rebuild, used by every event that may change a row: the zone sections forget their
-- rows, the fallback window renders, any other host hears W.REFRESH (every Quests view lists it in
-- invalidateOn, and so do the zone sections).
function W.Schedule()
  if not mod then
    return
  end
  if ns.Registrations and ns.Registrations.InvalidateZone then
    ns.Registrations.InvalidateZone()
  end
  if ns.Tracker then
    ns.Tracker.Schedule() -- the tracker frame follows the same changes (R6)
  end
  ns.Sheet.Schedule()
  if win and win:IsShown() then
    mod:Coalesce("render", RENDER_DELAY, W.Render)
  end
  if not (win and win:IsShown()) then
    mod:Coalesce("views", RENDER_DELAY, function() -- not "refresh": that key is the log refresh
      mod:Fire(W.REFRESH)
    end)
  end
end

-- Wiring done once per enable: the views, the fallback host, events.
function W.Register(self)
  mod = self -- BASTIANS_QUESTS_CHANGED reaches the host through each view's invalidateOn
  B:DeclareMessage(W.REFRESH)
  for i, t in ipairs(VIEWS) do
    local key = t[1]
    B:RegisterView(self, {
      id = viewID(key),
      title = L[t[2]],
      group = L["Quests"],
      rail = "quests", -- the Atlas's rail entry (ADR 0058)
      order = i * 10,
      pinned = key == "log" or nil, -- "My quests" is a toolbar button of the host
      -- All quests is the Browser's Quests list with its Status and Type filters (owner, retail
      -- 31.10.2026); a host with that list leaves the view out, this addon's own window keeps it
      coveredBy = key == "all" and "quest" or nil,
      render = function(host, args)
        RENDER[key](host, args)
      end,
      summary = key == "log" and function()
        return tostring(State.count or 0) .. " " .. L["in the log"]
      end or nil,
      -- All quests does not follow the names arriving (BASTIANS_ENTITY_CHANGED): each one built
      -- the whole list again, and its rows asked for the next names (retail 31.10.2026)
      invalidateOn = key == "all" and { "BASTIANS_QUESTS_CHANGED", W.REFRESH } or {
        "BASTIANS_QUESTS_CHANGED",
        "BASTIANS_TRACKED_CHANGED", -- the "Tracked" filter and the tracked tag of a row
        "BASTIANS_ENTITY_CHANGED",
        "BASTIANS_PLAYER_MOVED_ZONE",
        "BASTIANS_TALE_CHANGED", -- a lead of the Tales section opened or answered (quests.md)
        W.REFRESH,
      },
      onShow = key == "log" and function(host)
        barHost = host
      end or nil,
      onHide = key == "log" and function()
        barHost = nil
        W.SetItemBar(nil)
      end or nil,
    })
  end
  B:ProvideService(self, "views", {
    Show = function(_, id, args)
      return fallbackShow(id, args)
    end,
    ShowPage = function(_, ref)
      return fallbackPage(ref)
    end,
    IsShown = function(_, id)
      return win ~= nil and win:IsShown() and shown ~= nil and shown.id == id
    end,
    Current = function()
      if win and win:IsShown() and shown and shown.id then
        return shown.id, shown.args
      end
      return nil
    end,
    CurrentPage = function()
      if win and win:IsShown() and shown then
        return shown.page
      end
      return nil
    end,
    Hide = function()
      if win then
        win:Hide()
      end
    end,
  }, { priority = 10 })
  -- the fallback window follows the world like the Browser does through each view's invalidateOn
  self:On("BASTIANS_ENTITY_CHANGED", W.Schedule)
  self:On("BASTIANS_REWARD_INFO_CHANGED", W.Schedule) -- a reward item loaded, gear changed (S7)
  self:On("BASTIANS_PLAYER_MOVED_ZONE", W.Schedule)
  self:On("BASTIANS_GRAPH_TIMES", W.Schedule) -- the ranking's ways from the character got times
  self:On("BASTIANS_TRACKED_CHANGED", W.Schedule)
  self:On("BASTIANS_ACTION_STATE", W.Schedule) -- Voice's play buttons turn into stop and back
  self:On("BASTIANS_TALE_CHANGED", W.Schedule) -- the Tales section: the tracker frame too
  self:On("BASTIANS_THEME_CHANGED", function() -- the colour codes of the rows (ST3)
    W.Schedule()
    if ns.Tracker then
      ns.Tracker.Render()
    end
  end)
  self:On("BASTIANS_SETTING_CHANGED", function(_, _, name, key) -- the hub's tracker toggles
    if name == self.name then
      if ns.Tracker then
        ns.Tracker.Apply() -- the frame, its lock and the game-tracker claim follow the settings
      end
      W.Schedule()
    elseif key == "mapStyle" then
      W.Schedule() -- the mini maps' style
    end
  end)
  self:RegisterEvent("BAG_UPDATE_DELAYED", function()
    if ns.Registrations then
      ns.Registrations.ResetCaches() -- a book picked up: its place offers nothing any more
    end
    W.Schedule() -- quest items appear and vanish with the bags, not with the log
  end)
  self:RegisterEvent("UPDATE_FACTION", W.Schedule)
  self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if W.combatLocked then
      if pendingHide then
        W.SetItemBar(nil)
      else
        W.SetItemBar(pendingItems)
      end
    end
  end)
end

-- Key binding name (the binding system reads this global; see Bindings.xml)
BINDING_HEADER_BASTIANS_QUESTS = "Bastian's Quests" -- one header per addon (plan-launch-review I4)
BINDING_NAME_BASTIANS_QUESTS = L["Open Bastian's Quests"]

SLASH_BASTIANSQUESTS1 = "/bq"
SlashCmdList.BASTIANSQUESTS = function(msg)
  msg = string.lower(strtrim(msg or ""))
  if msg == "" then
    W.Toggle()
  elseif msg == "tracker" then
    ns.Tracker.Toggle() -- the log view in its own frame, on or off (R6)
  elseif msg == "journey" then
    ns.Journey.Print() -- this session's XP, gold, kills and quests per zone (S3)
  elseif msg == "round" then
    ns.Round.Start() -- every open quest and hand-in as one route (R26.4)
  elseif
    msg == "here"
    or msg == "zone"
    or msg == "log"
    or msg == "active"
    or msg == "all"
    or msg == "attune"
    or msg == "class"
  then
    W.Open(msg)
  elseif tonumber(msg) then
    W.Open(tonumber(msg))
  else
    B:Say(L["Usage: /bq [here | log | all | attune | class | tracker | journey | round | <questID>]"])
  end
end
