-- Core: setups at runtime (ADR 0093; core.md "Setups"): the saved list, each character's setup, a
-- switch run as steps (apps on or off, minimap buttons, the way of playing, the hidden parts), the
-- fight's wait, No UI over the setup before it, the tiny button, the key and the ring. The pure part
-- is Setups.lua (B.Setups).
local _, ns = ...
local B = ns.B
local L = ns.L
local Model = B.Setups

local Setups = {}
B.UI.Setups = Setups

-- the setup a character is in changed: its id (core-contracts section 16)
B:DeclareMessage("BASTIANS_SETUP_CHANGED")

Setups.ORIGINALS = { "wanderer", "scholar", "noui" } -- "everything" joins when the welcome uses it
local waiting -- the steps a fight held back (apps on or off), run at its end

local function db()
  return ns.core and ns.core.db
end

local function char()
  return db().char
end

local function modules()
  local out = {}
  for _, app in ipairs(B.APPS) do
    if app.module ~= "Data" then
      out[#out + 1] = app.module
    end
  end
  return out
end

local function groupKeys()
  local out = {}
  for _, group in ipairs(B.UI.Screen.GAME) do
    out[#out + 1] = group.key
  end
  return out
end

-- An original, made fresh: a play preset's, or No UI (the key's ticks over the setup before it).
function Setups.Original(id)
  if id == "noui" then
    local s = Model.New("noui", L["No UI"])
    s.origin = "noui"
    return s
  end
  local preset = B.UI.Settings.PlayPreset(id)
  return preset and Model.FromPreset(preset) or nil
end

-- The account's list: { order = { id, ... }, byId = { [id] = setup } }; made once from the originals.
function Setups.List()
  local g = db().global
  local list = rawget(g, "setups")
  if type(list) ~= "table" or type(list.byId) ~= "table" then
    list = { order = {}, byId = {} }
    for _, id in ipairs(Setups.ORIGINALS) do
      list.order[#list.order + 1] = id
      list.byId[id] = Setups.Original(id)
    end
    rawset(g, "setups", list)
  end
  return list
end

function Setups.Get(id)
  return id and Model.Whole(Setups.List().byId[id]) or nil -- a part saved empty may come back missing
end

-- The setup the character is in (id), or nil before any choice.
function Setups.Current()
  return rawget(char(), "setup")
end

function Setups.Previous()
  return rawget(char(), "previous")
end

-- Makes sure an original is in the list (the welcome's "Or switch everything on").
function Setups.Ensure(id)
  local list = Setups.List()
  if not list.byId[id] then
    local s = Setups.Original(id)
    if not s then
      return nil
    end
    list.byId[id] = s
    list.order[#list.order + 1] = id
  end
  return list.byId[id]
end

-- The hidden parts of a setup as a spec for Screen.Hide, or nil when it hides nothing.
function Setups.SpecOf(setup)
  if not setup or setup.origin == "noui" then
    return nil
  end
  local spec = { apps = {}, buttons = false, game = {}, others = {}, othersAll = setup.othersAll or false }
  local any = spec.othersAll
  for module, state in pairs(setup.apps or {}) do
    if state == "hidden" then
      spec.apps[module], any = true, true
    end
  end
  for _, part in ipairs({ "game", "others" }) do
    for k, v in pairs(setup[part] or {}) do
      if v then
        spec[part][k], any = true, true
      end
    end
  end
  return any and spec or nil
end

local function runApp(step)
  local mod = ns.modules[step.module]
  local on = step.kind == "enable"
  if mod then
    if on then
      mod:Enable()
    else
      mod:Disable()
    end
  else
    for _, app in ipairs(B.UI.Settings.Apps()) do
      if app.module == step.module and B.UI.Settings.LodApps()[app.addon] then
        B.UI.Settings.SetLod(app.addon, on) -- a load-on-demand app through its load switch
      end
    end
  end
end

local function runSet(step)
  local module, key = Model.Split(step.key)
  local mod = module == "Core" and ns.core or ns.modules[module]
  if not (mod and mod.db) then
    return
  end
  if key == "enabled" then
    if step.value then
      mod:Enable()
    else
      mod:Disable()
    end
  else
    mod.db.profile[key] = step.value
  end
end

local function fighting()
  return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- Runs a diff's steps; in a fight, apps going on or off wait for its end (they may create frames).
local function run(steps)
  local held = {}
  for _, step in ipairs(steps) do
    if step.kind == "enable" or step.kind == "disable" then
      if fighting() then
        held[#held + 1] = step
      else
        runApp(step)
      end
    elseif step.kind == "button" then
      if B.UI.Launcher and B.UI.Launcher.SetAppButton then
        B.UI.Launcher.SetAppButton(step.module, step.on)
      end
    elseif step.kind == "set" then
      runSet(step)
    elseif step.kind == "tiny" and Setups.Button then
      Setups.Button.Update()
    end
  end
  if #held > 0 then
    waiting = waiting or {}
    for _, step in ipairs(held) do
      waiting[#waiting + 1] = step
    end
    return true
  end
  return false
end

-- Lays what a setup hides (No UI: the key's ticks over the setup before it, kept over /reload as
-- the key's always were); a setup that hides nothing shows everything again.
local function lay(setup, base)
  local Screen = B.UI.Screen
  if Screen.Hidden() then
    Screen.Show()
  end
  if setup and setup.origin == "noui" then
    local under = Setups.SpecOf(base)
    if under then
      Screen.Hide(Screen.Union(Screen.TickSpec(), under))
      ns.core.db.profile.screenHidden = true
    else
      Screen.Hide()
    end
    return
  end
  local own = Setups.SpecOf(setup)
  if own then
    Screen.Hide(own)
  end
end

local function playAnswer(id)
  local s = Setups.Get(id)
  if not s then
    return nil
  end
  if s.origin == "noui" then
    local prev = Setups.Get(Setups.Previous())
    return prev and prev.origin ~= "noui" and Model.PlayAnswer(prev, Setups.Original(prev.origin)) or nil
  end
  return Model.PlayAnswer(s, s.origin and Setups.Original(s.origin) or nil)
end

-- Bastians.API.Play()'s answer for the character (Settings.PlayId).
function Setups.PlayAnswer()
  return playAnswer(Setups.Current())
end

-- Switches the character to setup `id`. -> true, or false for an unknown id.
function Setups.Switch(id)
  local to = Setups.Get(id)
  if not to then
    return false
  end
  local curId = Setups.Current()
  if curId == id then
    return true
  end
  local before = Setups.PlayAnswer()
  local from = Setups.Get(curId)
  local base = from
  if from and from.origin == "noui" then
    base = Setups.Get(Setups.Previous()) -- leaving No UI: the steps start at the setup under it
  end
  local held = false
  if to.origin == "noui" then
    lay(to, base)
  else
    held = run(Model.Diff(base and base.origin ~= "noui" and base or nil, to, modules(), groupKeys()))
    lay(to)
  end
  char().previous, char().setup = curId, id
  if Setups.Button then
    Setups.Button.Update()
  end
  if held then
    B:Say(L["The rest of %s follows after the fight."], tostring(to.name))
  end
  B:Fire("BASTIANS_SETUP_CHANGED", id)
  local after = Setups.PlayAnswer()
  if after ~= before then
    B:Fire("BASTIANS_PLAY_CHANGED", after)
  end
  return true
end

-- The welcome's card and the Play as choice (Settings.ApplyPlay): the preset is written whole, as
-- it always was; the character is in that setup, as its original has it.
function Setups.Adopt(id)
  local s = Setups.Original(id)
  if not s then
    return false
  end
  local list = Setups.List()
  if not list.byId[id] then
    list.order[#list.order + 1] = id
  end
  list.byId[id] = s
  local cur = Setups.Current()
  if cur ~= id then
    rawset(char(), "previous", cur)
  end
  rawset(char(), "setup", id)
  lay(s)
  if Setups.Button then
    Setups.Button.Update()
  end
  B:Fire("BASTIANS_SETUP_CHANGED", id)
  return true
end

-- The key and the button's tap: back to the setup before; none before: nothing.
function Setups.Back()
  local prev = Setups.Previous()
  if prev and Setups.Get(prev) then
    return Setups.Switch(prev)
  end
  return false
end

-- The clear-screen key: No UI and back.
function Setups.ToggleNoUI()
  local cur = Setups.Get(Setups.Current())
  if cur and cur.origin == "noui" then
    local prev = Setups.Previous()
    if prev and Setups.Get(prev) and prev ~= Setups.Current() then
      return Setups.Switch(prev)
    end
    -- no setup under No UI (a character before the welcome): just the screen back
    char().setup, char().previous = nil, nil
    B.UI.Screen.Show()
    if Setups.Button then
      Setups.Button.Update()
    end
    return true
  end
  Setups.Ensure("noui")
  return Setups.Switch("noui")
end

-- A hand change (the Suite page's switches, a minimap button, a way-of-playing setting, the
-- page's rows) written into the character's setup; in No UI into the setup under it, whose apps
-- are the ones running.
function Setups.Note(part, key, value)
  local s = Setups.Get(Setups.Current())
  if s and s.origin == "noui" then
    s = Setups.Get(Setups.Previous())
  end
  if not s or s.origin == "noui" then
    return false
  end
  Model.Note(s, part, key, value)
  return true
end

-- After the login: the character's setup laid again (what it hides is not kept over /reload); a
-- profile from before setups moves over once.
function Setups.Restore()
  local c = char()
  if rawget(c, "setup") == nil then
    local play = ns.core.db.profile.play
    if play == "custom" then
      Setups.FromNow(L["My setup"])
    elseif play and Setups.Ensure(play) then
      rawset(c, "setup", play)
    end
  end
  local cur = Setups.Get(Setups.Current())
  if cur then
    local base = cur.origin == "noui" and Setups.Get(Setups.Previous()) or nil
    lay(cur, base)
  elseif ns.core.db.profile.screenHidden then
    B.UI.Screen.Hide() -- the key's ticks, from before setups
  end
  if Setups.Button then
    Setups.Button.Update()
  end
end

-- A new setup from what runs now (a Custom profile moving over; "New" on the page copies the
-- current setup instead). -> its id
function Setups.FromNow(name)
  local list = Setups.List()
  local id = "own" .. tostring(#list.order + 1)
  while list.byId[id] do
    id = id .. "x"
  end
  local s = Model.New(id, name)
  s.sign = string.upper(string.sub(name, 1, 1))
  for _, module in ipairs(modules()) do
    local mod = ns.modules[module]
    if mod then
      s.apps[module] = mod:IsSwitchOn() and "on" or "off"
    end
    if B.UI.Launcher and B.UI.Launcher.AppSettings then
      s.buttons[module] = not B.UI.Launcher.AppSettings(module).hide
    end
  end
  for _, key in ipairs(Model.WAY) do
    local module, k = Model.Split(key)
    local mod = module == "Core" and ns.core or ns.modules[module]
    if mod and mod.db then
      if k == "enabled" then
        s.way[key] = mod:IsSwitchOn()
      else
        s.way[key] = mod.db.profile[k]
      end
    end
  end
  list.byId[id] = s
  list.order[#list.order + 1] = id
  rawset(char(), "setup", id)
  return id
end

-- The fight is over: the apps it held back go on or off now.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function()
  if waiting then
    local steps = waiting
    waiting = nil
    for _, step in ipairs(steps) do
      runApp(step)
    end
  end
end)

ns.on("BASTIANS_SETTING_CHANGED", function(_, _, name, key)
  local way = tostring(name) .. "." .. tostring(key)
  for _, k in ipairs(Model.WAY) do
    if k == way then
      local mod = name == "Core" and ns.core or ns.modules[name]
      if mod and mod.db then
        Setups.Note("way", way, mod.db.profile[key])
      end
    end
  end
end)

-- ---------------------------------------------------------------------------------------------
-- The ring of setups (ST5): the key held, or the tiny button right-clicked
-- ---------------------------------------------------------------------------------------------

local SIGNS = { wanderer = "way_wanderer", scholar = "way_scholar", noui = "hide", everything = "settings" }
Setups.SIGNS = SIGNS

-- A setup's sign: a glyph's kind (the originals), or its letter (one's own).
function Setups.Sign(setup)
  if not setup then
    return nil, nil
  end
  local kind = SIGNS[setup.origin or ""] or SIGNS[setup.id or ""]
  if kind then
    return kind, nil
  end
  local letter = setup.sign
  if type(letter) ~= "string" or #letter ~= 1 then
    letter = string.upper(string.sub(tostring(setup.name or "?"), 1, 1))
  end
  return nil, letter
end

local ring
local page = 1

local function ringItems()
  local list = Setups.List()
  local items = {}
  local first = (page - 1) * 8
  for i = first + 1, math.min(first + 8, #list.order) do
    local s = Setups.Get(list.order[i])
    local kind = Setups.Sign(s)
    items[#items + 1] = { id = s.id, label = s.name, icon = kind or "note" }
  end
  return items, math.max(1, math.ceil(#list.order / 8))
end

local function drawRing()
  local items, pages = ringItems()
  local cur = Setups.Get(Setups.Current())
  ring:SetItems(items, cur and cur.name or L["Setups"], page, pages)
end

-- Opens the ring at the cursor, or beside `anchor` (the tiny button).
function Setups.OpenRing(anchor)
  ring = ring
    or B.UI.Ring.New("BastiansSetupRing", {
      onFire = function(_, item)
        ring:Close()
        Setups.Switch(item.id)
      end,
      onCycle = function(delta)
        local _, pages = ringItems()
        page = (page - 1 - delta) % pages + 1
        drawRing()
      end,
    })
  page = 1
  drawRing()
  if anchor and anchor.GetCenter then
    local x, y = anchor:GetCenter()
    local scale = (anchor:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    ring:OpenAt(x * scale, y * scale)
  else
    ring:OpenAtCursor()
  end
  return ring
end

function Setups.Ring()
  return ring
end

-- The key (Bindings.xml, BASTIANS_SETUP, runOnUp): a tap goes back to the setup before; held, the
-- ring opens at the cursor and the release takes the setup under it (none: nothing).
Setups.HOLD = 0.3
local holding
function Setups.Key(keystate)
  if keystate == "down" then
    if holding then
      holding:Cancel()
    end
    holding = C_Timer.NewTimer(Setups.HOLD, function()
      holding = nil
      Setups.OpenRing()
    end)
  elseif keystate == "up" then
    if holding then
      holding:Cancel()
      holding = nil
      Setups.Back()
    elseif ring and ring:IsShown() then
      local i = ring:HoveredIndex()
      local item = i and ring.items[i]
      ring:Close()
      if item then
        Setups.Switch(item.id)
      end
    end
  end
end

BINDING_NAME_BASTIANS_SETUP = L["Setups: a tap goes back, held shows them all"]

-- ---------------------------------------------------------------------------------------------
-- The tiny button (ST4): bottom right, the setup's sign, faint until the pointer is near
-- ---------------------------------------------------------------------------------------------

local Button = {}
Setups.Button = Button
local btn
Button.FAINT = 0.4

local function keyText()
  local key = B.Compat.BindingKey and B.Compat.BindingKey("BASTIANS_SETUP") or nil
  return key, key or L["not set"]
end

local function place()
  btn:ClearAllPoints()
  local spot = rawget(db().global, "setupButton")
  if type(spot) == "table" and spot.x and spot.y then
    btn:SetPoint("CENTER", UIParent, "BOTTOMLEFT", spot.x, spot.y)
  else
    btn:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -4, 4) -- the owner: "bottom right"
  end
end

local function build()
  local S = B.UI.Style
  btn = CreateFrame("Button", "BastiansSetupButton", UIParent)
  btn:SetSize(20, 20)
  btn:SetFrameStrata("MEDIUM")
  btn:SetMovable(true)
  btn:SetClampedToScreen(true)
  btn:SetHitRectInsets(-20, -20, -20, -20) -- "near": within its own width
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")
  B.UI.Ring.Seal(btn, 20)
  btn.glyph = btn:CreateTexture(nil, "OVERLAY")
  btn.glyph:SetSize(13, 13)
  btn.glyph:SetPoint("CENTER")
  btn.letter = S.text(btn, 12, S.C.accent)
  btn.letter:SetPoint("CENTER", 0, 0)
  btn.letter:SetJustifyH("CENTER")
  btn:SetAlpha(Button.FAINT)
  btn:SetScript("OnEnter", function(self)
    self:SetAlpha(1)
    local cur, prev = Setups.Get(Setups.Current()), Setups.Get(Setups.Previous())
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    S.TipLine(GameTooltip, cur and cur.name or L["Setups"], "tipText")
    if prev then
      S.TipLine(GameTooltip, L["Click: back to %s"]:format(tostring(prev.name)), "tipDim")
    end
    S.TipLine(GameTooltip, L["Right-click: all your setups"], "tipDim")
    S.TipLine(GameTooltip, L["Shift-drag: move this button"], "tipDim")
    local _, text = keyText()
    S.TipLine(GameTooltip, L["Key: %s"]:format(text), "tipDim")
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function(self)
    self:SetAlpha(Button.FAINT)
    GameTooltip:Hide()
  end)
  btn:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      Setups.OpenRing(self)
    else
      Setups.Back()
    end
  end)
  btn:SetScript("OnDragStart", function(self)
    if IsShiftKeyDown() then
      self:StartMoving()
    end
  end)
  btn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    if x and y then
      rawset(db().global, "setupButton", { x = x, y = y })
    end
  end)
  place()
end

-- Shows the character's setup's sign; hidden before any setup, and where the setup hides it (only
-- while the key is bound: there is always a way back).
function Button.Update()
  local cur = Setups.Get(Setups.Current())
  if not cur then
    if btn then
      btn:Hide()
    end
    return
  end
  if not btn then
    build()
  end
  local kind, letter = Setups.Sign(cur)
  if kind then
    btn.glyph:SetTexture(B.UI.GLYPH_PATHS[kind])
    B.UI.Style.tint(btn.glyph, B.UI.Style.C.accent)
    btn.glyph:Show()
    btn.letter:SetText("")
  else
    btn.glyph:Hide()
    btn.letter:SetText(letter or "")
  end
  local bound = keyText()
  btn:SetShown(cur.button ~= false or not bound)
end

function Button.Frame()
  return btn
end

-- ---------------------------------------------------------------------------------------------
-- Editing (the page): a change to the setup the character is in applies at once; to another, it
-- is only written down. No UI's rows are the clear-screen key's ticks.
-- ---------------------------------------------------------------------------------------------

function Setups.Edit(id, part, key, value)
  local s = Setups.Get(id)
  if not s then
    return false
  end
  if s.origin == "noui" and part ~= "button" then
    local p = ns.core.db.profile
    if part == "apps" then
      p["screen_" .. key] = value == "hidden"
    elseif part == "game" then
      p[key] = value and true or false
    elseif part == "others" then
      p["screenOther_" .. key] = value and true or nil
    elseif part == "othersAll" then
      p.screenOthersAll = key and true or false
    end
    if Setups.Current() == id then
      lay(s, Setups.Get(Setups.Previous()))
    end
    return true
  end
  local before = Model.Copy(s)
  Model.Note(s, part, key, value)
  if Setups.Current() == id then
    run(Model.Diff(before, s, modules(), groupKeys()))
    lay(s)
  end
  if Setups.Button then
    Setups.Button.Update()
  end
  return true
end

-- A new setup: a copy of `fromId` (or of the character's), named `name`. -> its id
function Setups.Copy(fromId, name)
  local list = Setups.List()
  local from = Setups.Get(fromId or Setups.Current()) or Setups.Get("wanderer")
  if from.origin == "noui" then -- No UI is the key's: a copy starts from the setup under it
    from = Setups.Get(Setups.Previous()) or Setups.Get("wanderer")
  end
  local s = Model.Copy(from)
  local n = #list.order + 1
  local id = "own" .. n
  while list.byId[id] do
    n = n + 1
    id = "own" .. n
  end
  s.id, s.origin = id, nil
  s.name = name or L["My setup %d"]:format(n)
  s.sign = string.upper(string.sub(s.name, 1, 1))
  list.byId[id] = s
  list.order[#list.order + 1] = id
  return id
end

-- Deletes one's own setup (the originals stay); the character in it goes back.
function Setups.Delete(id)
  local s = Setups.Get(id)
  if not s or s.origin then
    return false
  end
  if Setups.Current() == id then
    local back = Setups.Previous()
    Setups.Switch(back and back ~= id and Setups.Get(back) and back or "wanderer")
  end
  local list = Setups.List()
  list.byId[id] = nil
  for i, v in ipairs(list.order) do
    if v == id then
      table.remove(list.order, i)
      break
    end
  end
  if rawget(char(), "previous") == id then
    rawset(char(), "previous", nil)
  end
  return true
end

-- Back to the original: an original's record as its preset has it (No UI: the Wanderer's ticks).
function Setups.Reset(id)
  local s = Setups.Get(id)
  if not (s and s.origin) then
    return false
  end
  if s.origin == "noui" then
    local preset = B.UI.Settings.PlayPreset("wanderer")
    for key, value in pairs(preset and preset.screen or {}) do
      ns.core.db.profile[key] = value
    end
    if Setups.Current() == id then
      lay(s, Setups.Get(Setups.Previous()))
    end
    return true
  end
  local fresh = Setups.Original(s.origin)
  fresh.name = s.name
  if Setups.Current() == id then
    run(Model.Diff(s, fresh, modules(), groupKeys()))
    lay(fresh)
  end
  Setups.List().byId[id] = fresh
  return true
end

-- ---------------------------------------------------------------------------------------------
-- The page "Setups" (ST3; the board https://claude.ai/artifact/HFdR11wjJ91LtJtv5Vzkfh): the setups
-- as tiles on the left, the chosen one's rows on the right in two columns, the key and the tiny
-- button at the foot. One widget of the hub's page (Settings' option type "widget").
-- ---------------------------------------------------------------------------------------------

Setups.PAGE = { list = 220, gap = 16, row = 26, head = 58, foot = 34 }
local chosen -- the setup the page shows (nil: the character's)

local function rerender()
  if B.UI.Hub and B.UI.Hub.Refresh and B.UI.Hub.win then
    B.UI.Hub.Refresh()
  end
end

local function signFrame(parent, setup, size)
  local S = B.UI.Style
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  B.UI.Ring.Seal(f, size)
  local kind, letter = Setups.Sign(setup)
  if kind then
    local t = f:CreateTexture(nil, "OVERLAY")
    t:SetSize(size * 0.62, size * 0.62)
    t:SetPoint("CENTER")
    t:SetTexture(B.UI.GLYPH_PATHS[kind])
    S.tint(t, S.C.accent)
  else
    local fs = S.text(f, math.floor(size * 0.55), S.C.accent)
    fs:SetPoint("CENTER")
    fs:SetText(letter or "")
  end
  return f
end

local function originText(s)
  if s.origin == "noui" then
    return L["the original - the clear-screen key"]
  elseif s.origin then
    return L["the original"]
  end
  return L["yours"]
end

local function apps()
  local out = {}
  for _, app in ipairs(B.UI.Settings.Apps()) do
    local mod = ns.modules[app.module]
    if app.module ~= "Data" and (mod or B.UI.Settings.LodApps()[app.addon]) then
      out[#out + 1] = { module = app.module, title = mod and mod.title or app.module }
    end
  end
  return out
end

local function section(parent, y, x, width, label, acts)
  local S = B.UI.Style
  local fs = S.text(parent, 11, S.C.dim)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  fs:SetText(label)
  local ax = x + width
  for i = #(acts or {}), 1, -1 do
    local a = acts[i]
    local b = S.action(parent, { label = a.label, row = true, onClick = a.run })
    b:SetPoint("TOPRIGHT", parent, "TOPLEFT", ax, -y + 4)
    ax = ax - (b:GetWidth() or 60) - 4
  end
  return y + 20
end

local function rowLabel(parent, y, x, text)
  local S = B.UI.Style
  local fs = S.text(parent, 12, S.C.text)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y - 2)
  fs:SetText(text)
  return fs
end

local function segment(parent, y, rightX, items, value, onChange)
  local seg = B.UI.Style.segmented(parent, { items = items, value = value, onChange = onChange })
  seg:SetPoint("TOPRIGHT", parent, "TOPLEFT", rightX, -y)
  return seg
end

local function toggle(parent, y, rightX, icon, on, tip, onClick)
  local b = B.UI.Style.action(parent, {
    icon = icon,
    only = true,
    toggle = true,
    on = on,
    tip = tip,
    onClick = onClick,
  })
  b:SetPoint("TOPRIGHT", parent, "TOPLEFT", rightX, -y)
  return b
end

local function flip(self, apply)
  local on = not self.spec.on
  apply(on)
  self:SetOn(on)
end

-- The left column: the setups as tiles, then New, Copy and Delete or Back to the original.
local function drawList(f, list, selId, sel)
  local S = B.UI.Style
  local P = Setups.PAGE
  local y = 0
  for _, id in ipairs(list.order) do
    local s = Setups.Get(id)
    local tile = CreateFrame("Button", nil, f)
    tile:SetSize(P.list, 44)
    tile:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    tile.face = S.roundFill(tile, id == selId and S.C.selected or S.C.panel, 5)
    tile.edge = S.roundEdges(tile, id == selId and S.C.accent or S.C.cardEdge, 5)
    local sign = signFrame(tile, s, 28)
    sign:SetPoint("LEFT", 8, 0)
    tile.name = S.text(tile, 12, S.C.text)
    tile.name:SetPoint("TOPLEFT", sign, "TOPRIGHT", 8, 0)
    tile.name:SetText(s.name)
    tile.sub = S.text(tile, 10, S.C.dim)
    tile.sub:SetPoint("TOPLEFT", tile.name, "BOTTOMLEFT", 0, -2)
    tile.sub:SetText(originText(s))
    if id == Setups.Current() then
      tile.current = S.pill(tile, { label = L["current"], on = true, small = true })
      tile.current:SetPoint("RIGHT", -6, 0)
    end
    tile.id = id
    tile:SetScript("OnClick", function()
      chosen = id
      rerender()
    end)
    f.tiles[#f.tiles + 1] = tile
    y = y + 50
  end
  local bx = 0
  local function listButton(label, act)
    local b = S.action(f, {
      label = label,
      boxed = true,
      row = true,
      onClick = function()
        act()
        rerender()
      end,
    })
    b:SetPoint("TOPLEFT", f, "TOPLEFT", bx, -y)
    bx = bx + (b:GetWidth() or 50) + 4
    return b
  end
  f.new = listButton(L["New"], function()
    chosen = Setups.Copy(Setups.Current())
  end)
  f.copy = listButton(L["Copy"], function()
    chosen = Setups.Copy(selId)
  end)
  if sel.origin then
    f.reset = listButton(L["Back to the original"], function()
      Setups.Reset(selId)
    end)
  else
    f.delete = listButton(L["Delete"], function()
      Setups.Delete(selId)
      chosen = nil
    end)
  end
  return y + 26
end

-- The chosen setup's head: its sign, its name to edit, what it is, current or "Switch to it".
local function drawHead(f, selId, sel, x0, right)
  local S = B.UI.Style
  local head = signFrame(f, sel, 40)
  head:SetPoint("TOPLEFT", f, "TOPLEFT", x0, 0)
  f.name = B.UI.Widgets.Edit(f, sel.name, function(text)
    if text ~= "" then
      sel.name = text
      if not sel.origin then
        sel.sign = string.upper(string.sub(text, 1, 1))
      end
      rerender()
    end
  end)
  f.name:SetText(sel.name)
  f.name:SetPoint("TOPLEFT", head, "TOPRIGHT", 10, 2)
  f.name:SetWidth(220)
  local preset = sel.origin and B.UI.Settings.PlayPreset(sel.origin)
  local about = S.text(f, 11, S.C.dim)
  about:SetPoint("TOPLEFT", head, "TOPRIGHT", 10, -26)
  about:SetPoint("RIGHT", f, "LEFT", right - 150, 0)
  about:SetWordWrap(true)
  if sel.origin == "noui" then
    about:SetText(
      L["No UI keeps the setup you came from running; here you choose what it hides. The clear-screen key brings you here and back."] -- luacheck: ignore 631 (a locale key stays one literal)
    )
  elseif preset then
    about:SetText(preset.about)
  else
    about:SetText(L["Your own setup: what you choose here is what you get when you switch to it."])
  end
  if selId == Setups.Current() then
    f.current = S.pill(f, { label = L["current"], on = true })
    f.current:SetPoint("TOPRIGHT", f, "TOPLEFT", right, -4)
  else
    f.switch = S.action(f, {
      label = L["Switch to it"],
      primary = true,
      boxed = true,
      onClick = function()
        Setups.Switch(selId)
        rerender()
      end,
    })
    f.switch:SetPoint("TOPRIGHT", f, "TOPLEFT", right, -4)
    f.editing = S.text(f, 10, S.C.accent)
    f.editing:SetPoint("TOPRIGHT", f.switch, "BOTTOMRIGHT", 0, -4)
    f.editing:SetText(L["Nothing on the screen changes until you switch to it."])
  end
end

-- Our apps: On, Hidden, Off and the minimap button (No UI: Shown or Hidden, the key's ticks).
local function drawApps(f, selId, sel, top, ax, colW, noui)
  local P = Setups.PAGE
  local p = ns.core.db.profile
  local function all(state)
    return function()
      for _, a in ipairs(apps()) do
        Setups.Edit(selId, "apps", a.module, state)
      end
      rerender()
    end
  end
  local acts = not noui
      and {
        { label = L["All on"], run = all("on") },
        { label = L["All hidden"], run = all("hidden") },
        { label = L["All off"], run = all("off") },
      }
    or nil
  local y = section(f, top, ax, colW, L["Our apps"], acts)
  for _, a in ipairs(apps()) do
    rowLabel(f, y, ax, a.title)
    local row = { module = a.module }
    if noui then
      row.seg = segment(
        f,
        y,
        ax + colW,
        {
          { id = "shown", label = L["Shown"] },
          { id = "hidden", label = L["Hidden"] },
        },
        p["screen_" .. a.module] == false and "shown" or "hidden",
        function(_, id)
          Setups.Edit(selId, "apps", a.module, id)
        end
      )
    else
      row.seg = segment(
        f,
        y,
        ax + colW - 26,
        {
          { id = "on", label = L["On"] },
          { id = "hidden", label = L["Hidden"] },
          { id = "off", label = L["Off"] },
        },
        sel.apps[a.module] or "off",
        function(_, id)
          Setups.Edit(selId, "apps", a.module, id)
        end
      )
      row.button = toggle(
        f,
        y,
        ax + colW,
        "buttons",
        sel.buttons[a.module],
        L["Its own minimap button"],
        function(self)
          flip(self, function(on)
            Setups.Edit(selId, "buttons", a.module, on)
          end)
        end
      )
    end
    f.rows[#f.rows + 1] = row
    y = y + P.row
  end
  return y
end

-- The way of playing: the suite's words, the minimap pins, the quiet talk, the campfire.
local function drawWay(f, selId, sel, y, bx, colW)
  local S = B.UI.Style
  local P = Setups.PAGE
  local p = ns.core.db.profile
  y = section(f, y, bx, colW, L["The way of playing"])
  for _, kind in ipairs({
    { "Notice", L["The suite's notices"] },
    { "Reminder", L["Reminders"] },
    { "Step", L["Route steps"] },
    { "Arrival", L["Arrivals"] },
  }) do
    local key = "Core.words" .. kind[1]
    rowLabel(f, y, bx, kind[2])
    segment(
      f,
      y,
      bx + colW,
      {
        { id = "text", label = L["Text"] },
        { id = "voice", label = L["Voice"] },
        { id = "both", label = L["Both"] },
      },
      sel.way[key] or p["words" .. kind[1]] or "text",
      function(_, id)
        Setups.Edit(selId, "way", key, id)
      end
    )
    y = y + P.row
  end
  for _, flag in ipairs({
    { "Map.minimapPins", L["Pins on the minimap"], "spot" },
    { "Voice.Quiet.enabled", L["The quiet talk (quests by a nod)"], "voice" },
  }) do
    rowLabel(f, y, bx, flag[2])
    toggle(f, y, bx + colW, flag[3], sel.way[flag[1]] == true, flag[2], function(self)
      flip(self, function(on)
        Setups.Edit(selId, "way", flag[1], on)
      end)
    end)
    y = y + P.row
  end
  rowLabel(f, y, bx, L["The campfire"])
  local cx = bx + colW
  local parts = { "card", "ring", "beacon", "planner" }
  local labels = { L["Card"], L["Ring"], L["Beacon"], L["Planner"] }
  for i = #parts, 1, -1 do
    local key = "Campfire." .. parts[i]
    local pill = S.pill(f, {
      label = labels[i],
      on = sel.way[key] == true,
      small = true,
      onClick = function()
        Setups.Edit(selId, "way", key, sel.way[key] ~= true)
        rerender()
      end,
    })
    pill:SetPoint("TOPRIGHT", f, "TOPLEFT", cx, -y)
    cx = cx - (pill:GetWidth() or 50) - 4
  end
  return y + P.row + 4
end

-- Other addons' windows (shown now, and every one a setup named) and the game's frames.
local function drawScreen(f, selId, sel, y, bx, colW, noui)
  local P = Setups.PAGE
  local p = ns.core.db.profile
  local others, seen = B.UI.Screen.OtherFrames(), {}
  for _, n in ipairs(others) do
    seen[n] = true
  end
  local named = {}
  if noui then
    for key, on in pairs(p) do
      local name = type(key) == "string" and on and key:match("^screenOther_(.+)$")
      if name then
        named[name] = true
      end
    end
  else
    named = sel.others
  end
  for name in pairs(named) do
    if not seen[name] then
      others[#others + 1], seen[name] = name, true
    end
  end
  table.sort(others)
  y = section(f, y, bx, colW, L["Other addons' windows"])
  local all = noui and p.screenOthersAll or sel.othersAll
  rowLabel(f, y, bx, L["Everything else that is shown"])
  toggle(f, y, bx + colW, "hide", all == true, L["Hidden"], function(self)
    flip(self, function(on)
      Setups.Edit(selId, "othersAll", on)
    end)
  end)
  y = y + P.row
  for _, name in ipairs(others) do
    rowLabel(f, y, bx, name)
    toggle(f, y, bx + colW, "hide", named[name] == true, L["Hidden"], function(self)
      flip(self, function(on)
        Setups.Edit(selId, "others", name, on)
      end)
    end)
    y = y + P.row
  end
  y = section(f, y + 4, bx, colW, L["The game's frames"])
  for _, group in ipairs(B.UI.Screen.GAME) do
    local hiddenNow
    if noui then
      hiddenNow = p[group.key] == true
    else
      hiddenNow = sel.game[group.key] == true
    end
    rowLabel(f, y, bx, L[group.label])
    toggle(f, y, bx + colW, "hide", hiddenNow, L["Hidden"], function(self)
      flip(self, function(on)
        Setups.Edit(selId, "game", group.key, on)
      end)
    end)
    y = y + P.row
  end
  return y
end

-- The page's widget: built for `canvas`, its height its content's.
function Setups.Page(canvas)
  local S = B.UI.Style
  local P = Setups.PAGE
  local f = CreateFrame("Frame", nil, canvas)
  local width = math.max(640, (canvas:GetWidth() or 0) - 24)
  f:SetWidth(width)
  local list = Setups.List()
  local selId = chosen and list.byId[chosen] and chosen or Setups.Current() or list.order[1]
  local sel = Setups.Get(selId)
  f.tiles, f.rows = {}, {}
  local listH = drawList(f, list, selId, sel)
  local x0, right = P.list + P.gap, width
  drawHead(f, selId, sel, x0, right)
  local top = P.head + 6
  local colW = math.floor((right - x0 - P.gap) / 2)
  local ax, bx = x0, x0 + colW + P.gap
  local noui = sel.origin == "noui"
  local ya = drawApps(f, selId, sel, top, ax, colW, noui)
  local yb = top
  if not noui then
    yb = drawWay(f, selId, sel, yb, bx, colW)
  end
  yb = drawScreen(f, selId, sel, yb, bx, colW, noui)
  -- the foot: the key and the tiny button
  local yf = math.max(listH, ya, yb) + 10
  local key, text = keyText()
  local foot = S.text(f, 11, S.C.dim)
  foot:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -yf - 4)
  foot:SetText(L["Key: %s - a tap goes back, held shows them all"]:format(text))
  f.setKey = S.action(f, {
    label = L["Set the key"],
    boxed = true,
    row = true,
    onClick = function()
      if B.Compat.OpenKeyBindings then
        B.Compat.OpenKeyBindings()
      end
    end,
  })
  f.setKey:SetPoint("LEFT", foot, "RIGHT", 8, 0)
  rowLabel(f, yf, right - 220, L["The tiny button"])
  f.tiny = toggle(
    f,
    yf,
    right,
    "buttons",
    sel.button ~= false or not key,
    L["The tiny button"],
    function(self)
      flip(self, function(on)
        Setups.Edit(selId, "button", on)
      end)
    end
  )
  f:SetHeight(yf + P.foot)
  f.selected = selId
  return f
end

-- The hub's page (Core's `pages`): one widget.
function Setups.PageOptions()
  return {
    {
      type = "widget",
      make = function(canvas)
        return Setups.Page(canvas)
      end,
    },
  }
end

-- The page's choice (tests): which setup it shows.
function Setups.Choose(id)
  chosen = id
end
