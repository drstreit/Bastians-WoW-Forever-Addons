-- Bastian's Alts (alts.md, ADR 0041): the account's characters and what each carries. The model
-- (pure, over the saved `global` table), the recording of this character, and the registrations
-- that show it in the Browser: the character entity and list, its page, an item's holders, the
-- search, and asking another character for an item by mail (Mail.lua writes the mail).
local ADDON, ns = ...
local B = Bastians
ns.L = ns.L or B.NewLocale()
local L = ns.L
local S = B.UI.Style

local Alts = {}
ns.Alts = Alts

Alts.SCAN_DELAY = 0.5 -- seconds after the last bag event before the bags are read again
Alts.LINK_QUALITY = 2 -- a row keeps its link from this quality on (a suffix lives in the link)
Alts.SLOT_NAMES = {
  [1] = "Head",
  [2] = "Neck",
  [3] = "Shoulder",
  [4] = "Shirt",
  [5] = "Chest",
  [6] = "Waist",
  [7] = "Legs",
  [8] = "Feet",
  [9] = "Wrist",
  [10] = "Hands",
  [11] = "Finger",
  [12] = "Finger",
  [13] = "Trinket",
  [14] = "Trinket",
  [15] = "Back",
  [16] = "Main hand",
  [17] = "Off hand",
  [18] = "Ranged",
  [19] = "Tabard",
}
Alts.PLACES = { "bags", "bank", "mail", "worn" }
Alts.PLACE_WORDS = { bags = "Bags", bank = "Bank", mail = "Mail", worn = "Worn" }

local mod
local ownerIndex -- Alts.Owned's index over every character's items, dropped by changed()

-- a character's record or a request changed (core-contracts §16)
B:DeclareMessage("BASTIANS_ALTS_CHANGED")
-- a character of the account was forgotten (deleted in the game): its key "Name-Realm"
B:DeclareMessage("BASTIANS_CHARACTER_FORGOTTEN")

-- ---------------------------------------------------------------------------------------------
-- The model: plain tables in and out (the saved `global` table is handed in), no WoW API
-- ---------------------------------------------------------------------------------------------

local Model = {}
Alts.Model = Model

-- The key of the one recorded character of this name that has a realm; nil for none or several.
function Model.KeyOfName(characters, name)
  local found
  for key, c in pairs(characters) do
    if c.name == name and type(c.realm) == "string" and c.realm ~= "" then
      if found then
        return nil
      end
      found = key
    end
  end
  return found
end

-- A record a session without a realm made ("Name-") goes into the character's own record: the
-- newer one's fields win, the requests follow it.
local function mergeRealmless(global)
  for key, c in pairs(global.characters) do
    local into = (c.realm == nil or c.realm == "") and Model.KeyOfName(global.characters, c.name)
    if into and into ~= key then
      local t = global.characters[into]
      local newer = (c.seen or 0) >= (t.seen or 0)
      for k, v in pairs(c) do
        if k ~= "realm" and (newer or t[k] == nil) then
          t[k] = v
        end
      end
      global.characters[key] = nil
      for _, r in ipairs(global.requests) do
        r.asker = r.asker == key and into or r.asker
        r.holder = r.holder == key and into or r.holder
      end
    end
  end
end

function Model.Ensure(global)
  global.characters = type(global.characters) == "table" and global.characters or {}
  global.requests = type(global.requests) == "table" and global.requests or {}
  mergeRealmless(global)
  -- the money saved before 28.11.2026 was read at the logout, where the client answers 0: unknown
  -- until the character logs in again (CLAUDE.md §4.2)
  if not global.moneyAtLogin then
    for _, c in pairs(global.characters) do
      if c.money == 0 then
        c.money = nil
      end
    end
    global.moneyAtLogin = true
  end
  return global
end

-- The item id of a link ("|Hitem:2589:..." or "item:2589"), nil for anything else.
function Model.LinkID(link)
  return type(link) == "string" and tonumber(string.match(link, "item:(%d+)")) or nil
end

-- Compat's container rows as the saved rows { itemID, count, bound, link }.
function Model.Rows(slots)
  local out = {}
  for _, s in ipairs(slots or {}) do
    if s.itemID then
      local link = (s.quality or 0) >= Alts.LINK_QUALITY and s.link or nil
      out[#out + 1] = { s.itemID, s.count or 1, s.bound and true or nil, link }
    end
  end
  return out
end

-- Where a character holds what: { [itemID] = { bags, bank, mail, worn, bound } } (counts; `bound`
-- the soulbound part of bags and bank, which mail cannot carry).
function Model.Places(c)
  local out = {}
  local function add(id, place, n, bound)
    local e = out[id]
    if not e then
      e = { bags = 0, bank = 0, mail = 0, worn = 0, bound = 0 }
      out[id] = e
    end
    e[place] = e[place] + n
    if bound and (place == "bags" or place == "bank") then
      e.bound = e.bound + n
    end
  end
  for _, place in ipairs({ "bags", "bank", "mail" }) do
    for _, r in ipairs(c[place] or {}) do
      add(r[1], place, r[2] or 1, r[3])
    end
  end
  for _, link in pairs(c.equipped or {}) do
    local id = Model.LinkID(link)
    if id then
      add(id, "worn", 1, true)
    end
  end
  return out
end

-- The characters holding an item: { key, char, bags, bank, mail, worn, total, free } by total,
-- `free` what mail can carry (bags and bank, not soulbound).
function Model.Holders(global, itemID)
  local out = {}
  for key, c in pairs(global.characters or {}) do
    local e = Model.Places(c)[itemID]
    if e then
      local total = e.bags + e.bank + e.mail + e.worn
      out[#out + 1] = {
        key = key,
        char = c,
        bags = e.bags,
        bank = e.bank,
        mail = e.mail,
        worn = e.worn,
        total = total,
        free = math.max(0, e.bags + e.bank - e.bound),
      }
    end
  end
  table.sort(out, function(a, b)
    if a.total ~= b.total then
      return a.total > b.total
    end
    return a.key < b.key
  end)
  return out
end

-- Whether a mail can go from one character to the other: the same realm and faction.
function Model.CanMail(a, b)
  return a ~= nil and b ~= nil and a.realm == b.realm and a.faction == b.faction
end

-- The holders `asker` may ask for an item: other characters it can mail with, something free.
function Model.Askable(global, asker, itemID)
  local me = global.characters[asker]
  local out = {}
  for _, h in ipairs(Model.Holders(global, itemID)) do
    if h.key ~= asker and h.free > 0 and Model.CanMail(me, h.char) then
      out[#out + 1] = h
    end
  end
  return out
end

-- The `owned` service's answer (core-contracts section 11; quests.md "Not ready"): the account's
-- other characters that hold the item, { { key, name, bags, bank, mail, bound, read, canMail } }
-- by what they hold. A place never recorded counts nil, not 0 (unknown is not zero); `read` is
-- the newest of the places' readings, nil when none says when; `canMail` whether `me` can mail
-- with that character. Worn items are not counted: they are not to be had.
function Model.OwnedOf(global, myKey, itemID)
  local out = {}
  local me = global.characters and global.characters[myKey]
  for key, c in pairs(global.characters or {}) do
    local e = key ~= myKey and type(c) == "table" and Model.Places(c)[itemID] or nil
    if e and e.bags + e.bank + e.mail > 0 then
      local read
      for _, at in ipairs({ c.bagsAt or false, c.bankAt or false, c.mailAt or false }) do
        if at and (read == nil or at > read) then
          read = at
        end
      end
      local function recorded(place)
        return c[place] ~= nil or c[place .. "At"] ~= nil
      end
      out[#out + 1] = {
        key = key,
        name = c.name or key,
        bags = recorded("bags") and e.bags or nil,
        bank = recorded("bank") and e.bank or nil,
        mail = recorded("mail") and e.mail or nil,
        bound = e.bound, -- soulbound in bags and bank: theirs, not to be sent
        total = e.bags + e.bank + e.mail,
        read = read,
        canMail = Model.CanMail(me, c),
      }
    end
  end
  table.sort(out, function(a, b)
    if a.total ~= b.total then
      return a.total > b.total
    end
    return a.key < b.key
  end)
  return out
end

-- Asks every askable holder for all it can send; an earlier request of the same asker for the
-- item goes. Returns the new requests.
function Model.Ask(global, asker, itemID, now)
  local keep = {}
  for _, r in ipairs(global.requests) do
    if not (r.asker == asker and r.item == itemID) then
      keep[#keep + 1] = r
    end
  end
  local made = {}
  for _, h in ipairs(Model.Askable(global, asker, itemID)) do
    local r = { item = itemID, count = h.free, holder = h.key, asker = asker, at = now }
    keep[#keep + 1] = r
    made[#made + 1] = r
  end
  global.requests = keep
  return made
end

-- What others ask of `holder`, by asker in the order asked: { { asker, items = { {item, count} } } }.
function Model.RequestsFor(global, holder)
  local groups, byAsker = {}, {}
  for _, r in ipairs(global.requests) do
    if r.holder == holder then
      local g = byAsker[r.asker]
      if not g then
        g = { asker = r.asker, items = {} }
        byAsker[r.asker] = g
        groups[#groups + 1] = g
      end
      g.items[#g.items + 1] = { r.item, r.count }
    end
  end
  return groups
end

-- The requests a character made or received: { request, index } (the index cancels it).
function Model.RequestsOf(global, key)
  local out = {}
  for i, r in ipairs(global.requests) do
    if r.holder == key or r.asker == key then
      out[#out + 1] = { request = r, index = i }
    end
  end
  return out
end

function Model.Cancel(global, index)
  table.remove(global.requests, index)
end

-- The key of the character named `name` on `realm` (a mail's recipient), nil when not recorded.
function Model.KeyOf(global, name, realm)
  if type(name) ~= "string" then
    return nil
  end
  local whole = string.lower(name)
  for key, c in pairs(global.characters) do
    if c.full and string.lower(c.full) == whole and (realm == nil or c.realm == realm) then
      return key
    end
  end
  local short, other = string.match(name, "^([^%-]+)%-(.+)$")
  name, realm = short or name, other or realm
  local want = string.lower(name)
  for key, c in pairs(global.characters) do
    if string.lower(c.name or "") == want and (realm == nil or c.realm == realm) then
      return key
    end
  end
  return nil
end

-- The `account` service's Names (Chat's "your name", chat.md "The Inbox"): the short names of the
-- account's characters, `name` as UnitName gave it and never the realm, each once, sorted; {} when
-- none is known. A record without a name adds nothing (unknown is not a name).
function Model.Names(global)
  local out, seen = {}, {}
  local characters = type(global) == "table" and global.characters
  for _, c in pairs(type(characters) == "table" and characters or {}) do
    local name = type(c) == "table" and type(c.name) == "string" and string.match(c.name, "^([^%-]+)")
    if name and not seen[name] then
      seen[name] = true
      out[#out + 1] = name
    end
  end
  table.sort(out)
  return out
end

-- Forgets a character and every request it made or received. -> whether there was one.
function Model.Forget(global, key)
  if not global.characters[key] then
    return false
  end
  global.characters[key] = nil
  local keep = {}
  for _, r in ipairs(global.requests) do
    if r.holder ~= key and r.asker ~= key then
      keep[#keep + 1] = r
    end
  end
  global.requests = keep
  return true
end

-- A mail went from `holder` to `recipient` (a name): the requests it answers go down by what it
-- carried, and the recipient's recorded mailbox gains the items. `items` = { [itemID] = count }.
function Model.Sent(global, holder, recipient, items, now)
  local from = global.characters[holder]
  local to = Model.KeyOf(global, recipient, from and from.realm)
  if not to then
    return nil
  end
  local keep = {}
  for _, r in ipairs(global.requests) do
    local went = r.holder == holder and r.asker == to and items[r.item]
    if went then
      r.count = r.count - went
    end
    if not (went and r.count <= 0) then
      keep[#keep + 1] = r
    end
  end
  global.requests = keep
  local c = global.characters[to]
  if c then
    c.mail = c.mail or {}
    for id, n in pairs(items) do
      c.mail[#c.mail + 1] = { id, n }
    end
    c.mailAt = c.mailAt or now
  end
  return to
end

-- ---------------------------------------------------------------------------------------------
-- Recording this character
-- ---------------------------------------------------------------------------------------------

local function global()
  return mod.db.global
end

-- The realm the client names, nil for its empty answer (forever-api.md: `GetRealmName()` may
-- answer "" for whole sessions; on 28.11.2026 seven characters stood twice in the Browser).
function Alts.Realm()
  local realm = GetRealmName()
  return (type(realm) == "string" and realm ~= "") and realm or nil
end

-- This character's key. Without a realm it is the one recorded character of this name that has
-- one, so such a session reaches the record it always had; two of them: no guess (Helpers.Key).
function Alts.Key()
  local name = UnitName("player") or "?"
  local realm = Alts.Realm()
  if realm then
    return name .. "-" .. realm
  end
  return Model.KeyOfName(global().characters, name) or (name .. "-")
end

local function now()
  return B.Compat.ServerTime and B.Compat.ServerTime() or time()
end

function Alts.Me()
  local key = Alts.Key()
  local c = global().characters[key]
  if not c then
    c = {}
    global().characters[key] = c
  end
  return c, key
end

local function changed()
  ownerIndex = nil
  B:InvalidateEntities("character")
  B:Fire("BASTIANS_ALTS_CHANGED")
end

-- `logout`: the client is leaving and answers 0 for the money (Forever 28.11.2026: every
-- character's saved money was 0, Syndicator's of the same characters, read without the logout,
-- were not), so the money the session last read stays.
function Alts.RecordFacts(logout)
  local c = Alts.Me()
  local facts = B.Compat.GetPlayerFacts()
  c.name, c.realm = (UnitName("player")), Alts.Realm() or c.realm
  c.full = B.Compat.FullName("player") -- what a mail needs (Forever: with the surname)
  c.class, c.race, c.faction, c.level = facts.class, facts.race, facts.faction, facts.level
  if not logout then
    c.money = B.Compat.GetMoney()
  end
  c.zone = B.Coords.PlayerMap() or c.zone
  c.seen = now()
end

function Alts.RecordBags()
  local c = Alts.Me()
  c.bags, c.bagsAt = Model.Rows(B.Compat.GetBagItems()), now()
end

function Alts.RecordEquipped()
  local c = Alts.Me()
  c.equipped = B.Compat.GetEquippedLinks()
end

function Alts.RecordBank()
  local c = Alts.Me()
  c.bank, c.bankAt = Model.Rows(B.Compat.GetContainerItems(B.Compat.BankBags())), now()
end

function Alts.RecordMail()
  local rows, money = B.Compat.GetInboxItems()
  if not rows then
    return
  end
  local c = Alts.Me()
  c.mail, c.mailMoney, c.mailAt = Model.Rows(rows), money, now()
end

-- What this character knows (alts.md "Knowledge", "known by you,
-- MyAltName, MyAltName2"): the spell book at login and when it changes, the open profession's
-- learned recipes whenever its window lists them. `ids` = { [spellID] = true }; nil adds nothing.
function Alts.RecordKnown(ids)
  if type(ids) ~= "table" then
    return false
  end
  local c = Alts.Me()
  c.known = c.known or {}
  local added = false
  for id in pairs(ids) do
    if c.known[id] == nil then
      added = true
    end
    c.known[id] = true
  end
  c.knownAt = now()
  return added
end

-- Who knows a spell or recipe: this character (the client's answer, else the record), and the
-- other characters that recorded it, by name.
function Alts.Known(spellID)
  spellID = tonumber(spellID)
  if not spellID then
    return nil
  end
  local mine, myKey = Alts.Me()
  local me = B.Compat.IsSpellKnown(spellID)
  if me == nil then
    me = mine.known and mine.known[spellID] == true or nil
  end
  local alts = {}
  for key, c in pairs(global().characters) do
    if key ~= myKey and type(c) == "table" and c.known and c.known[spellID] then
      alts[#alts + 1] = c.name or key
    end
  end
  table.sort(alts)
  return { me = me, alts = alts }
end

-- Everything this character can read now (the bank and the mailbox only while open).
function Alts.RecordAll()
  Alts.RecordFacts()
  Alts.RecordBags()
  Alts.RecordEquipped()
  Alts.RecordKnown(B.Compat.KnownSpells())
  changed()
end

-- Who owns an item (the Browser's Owned filter): "You", "Your characters" or "Nobody"; an index
-- over every character's places, built on the first ask and dropped when anything changes.
local ownerIndexGen -- the filter generation the index was built at (Core bumps it on the message)
function Alts.Owned(itemID)
  local gen = B:FilterGeneration("alts.owned")
  if not ownerIndex or ownerIndexGen ~= gen then
    ownerIndex, ownerIndexGen = {}, gen
    local myKey = select(2, Alts.Me())
    for key, c in pairs(global().characters) do
      if type(c) == "table" then
        local function own(id)
          if id then
            local o = ownerIndex[id] or {}
            ownerIndex[id] = o
            if key == myKey then
              o.me = true
            else
              o.alt = true
            end
          end
        end
        for id in pairs(Model.Places(c)) do -- bags, bank, mail and worn (Model.Places)
          own(id)
        end
      end
    end
  end
  local o = ownerIndex[tonumber(itemID) or 0]
  if o and o.me then
    return "You"
  elseif o and o.alt then
    return "Your characters"
  end
  return "Nobody"
end
local OWNED_ORDER = { You = 1, ["Your characters"] = 2, Nobody = 3 }

-- The card row of an item's page: "You have it: worn, bags 2; Bankalt: bank 40", nil when nobody.
function Alts.OwnedRow(ref)
  local typ, id = B.Entity.Parse(ref)
  if typ ~= "item" or type(id) ~= "number" or not mod then
    return nil
  end
  local myKey = select(2, Alts.Me())
  local parts = {}
  local holders = Model.Holders(global(), id)
  table.sort(holders, function(a, b) -- you first, then the others by what they hold
    if (a.key == myKey) ~= (b.key == myKey) then
      return a.key == myKey
    end
    return (a.total or 0) > (b.total or 0)
  end)
  for _, h in ipairs(holders) do
    local places = {}
    for _, place in ipairs(Alts.PLACES) do
      if h[place] > 0 then
        places[#places + 1] = place == "worn" and L["worn"]
          or (string.lower(L[Alts.PLACE_WORDS[place]]) .. " " .. h[place])
      end
    end
    local who = h.key == myKey and L["You have it"] or (h.char.name or h.key)
    parts[#parts + 1] = who .. ": " .. table.concat(places, ", ")
  end
  if #parts == 0 then
    return nil
  end
  return { { text = table.concat(parts, "; "), color = S.C.good } }
end

-- The card row of a recipe's page: "Known by: you, Bankalt" (a recipe's id is its spell's).
function Alts.KnownRow(ref)
  local typ, id = B.Entity.Parse(ref)
  if typ ~= "recipe" or type(id) ~= "number" then
    return nil
  end
  local k = Alts.Known(id)
  local names = {}
  if k and k.me then
    names[#names + 1] = L["you"]
  end
  for _, name in ipairs(k and k.alts or {}) do
    names[#names + 1] = name
  end
  if #names == 0 then
    return nil
  end
  return { { text = string.format(L["Known by: %s"], table.concat(names, ", ")), color = S.C.good } }
end

-- ---------------------------------------------------------------------------------------------
-- The pages (core-contracts §4, §7)
-- ---------------------------------------------------------------------------------------------

local function charOf(ref)
  local typ, key = B.Entity.Parse(ref)
  if typ ~= "character" or not mod then
    return nil
  end
  return global().characters[tostring(key)], tostring(key)
end

local function className(c)
  local classes = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
  return c.class and (type(classes) == "table" and classes[c.class] or L[c.class]) or nil
end

Alts.FORGET_SECONDS = 5 -- how long the second click may take
local forgetting -- { key, at }: the character the first click named

-- Forgets a character deleted in the game. The first click asks, a second
-- one within FORGET_SECONDS does it. Logging in with it records it again. -> whether it is gone.
function Alts.Forget(key)
  local c = global().characters[key]
  if not c or key == Alts.Key() then
    return false
  end
  local clock = GetTime()
  if not (forgetting and forgetting.key == key and clock - forgetting.at <= Alts.FORGET_SECONDS) then
    forgetting = { key = key, at = clock }
    B:Say(L["Forget %s? Use the action again within 5 seconds."], c.name or key)
    return false
  end
  forgetting = nil
  Model.Forget(global(), key)
  B:Say(L["%s is forgotten. Logging in with that character records it again."], c.name or key)
  B:InvalidateEntities("character")
  B:Fire("BASTIANS_CHARACTER_FORGOTTEN", key)
  B:Fire("BASTIANS_ALTS_CHANGED")
  return true
end

function Alts.ClassIcon(c)
  if c and c.class then
    return "Interface\\Icons\\ClassIcon_" .. c.class
  end
  return B.UI.IconTexture("other")
end

local function zoneName(map)
  return map and B:Entity("zone:" .. map):Name() or nil
end

-- All we know of a character, for the Characters list's filter ("name,
-- class, place, really all info we have ... also what they have in inventory"): asked only once a
-- filter is typed.
function Alts.FilterWords(record)
  local c = record.c
  local parts = {}
  for _, word in ipairs({ className(c) or false, c.class or false, c.race or false, c.faction or false }) do
    if word then
      parts[#parts + 1] = word
    end
  end
  parts[#parts + 1] = c.realm
  parts[#parts + 1] = zoneName(c.zone)
  if c.level then
    parts[#parts + 1] = L["Level"] .. " " .. c.level
  end
  for id in pairs(Model.Places(c)) do
    parts[#parts + 1] = B:Entity("item:" .. id):Name()
  end
  return table.concat(parts, " ")
end

local function itemText(id, link)
  local name = B:Entity("item:" .. id):Name() or (link and string.match(link, "%[(.-)%]")) or ("item " .. id)
  return name
end

-- "3 h ago", "2 days ago" for a time read; nil without one.
function Alts.Age(at, nowTime)
  if not at then
    return nil
  end
  local s = math.max(0, (nowTime or now()) - at)
  if s < 3600 then
    return string.format(L["%d min ago"], math.floor(s / 60))
  elseif s < 86400 then
    return string.format(L["%d h ago"], math.floor(s / 3600))
  end
  return string.format(L["%d days ago"], math.floor(s / 86400))
end

-- The rows of one place, one per item (stacks summed), by name.
local function placeRows(list)
  if not list then
    return nil
  end
  local sum, links, order = {}, {}, {}
  for _, r in ipairs(list) do
    local id = r[1]
    if not sum[id] then
      order[#order + 1] = id
      sum[id] = 0
    end
    sum[id] = sum[id] + (r[2] or 1)
    links[id] = links[id] or r[4]
  end
  local rows = {}
  for _, id in ipairs(order) do
    rows[#rows + 1] = {
      text = itemText(id, links[id]),
      ref = "item:" .. id,
      icon = B:Entity("item:" .. id):Icon(),
      value = sum[id],
      valueKind = "number",
    }
  end
  table.sort(rows, function(a, b)
    return a.text < b.text
  end)
  return rows
end

local function placeTitle(word, field)
  return function(ref)
    local c = charOf(ref)
    local age = c and Alts.Age(c[field])
    return L[word] .. (age and ("  " .. S.H.muted .. age .. "|r") or "")
  end
end

local function overviewRows(ref)
  local c = charOf(ref)
  if not c then
    return nil
  end
  local rows = {}
  if c.level then
    rows[#rows + 1] = { text = L["Level"], value = c.level, valueKind = "number" }
  end
  if c.money then
    rows[#rows + 1] = { text = L["Money"], value = c.money, valueKind = "money" }
  end
  if c.mailMoney and c.mailMoney > 0 then
    rows[#rows + 1] = { text = L["Money in the mail"], value = c.mailMoney, valueKind = "money" }
  end
  local zone = zoneName(c.zone)
  if zone then
    rows[#rows + 1] = { text = L["Last in"] .. ": " .. zone, ref = "zone:" .. c.zone }
  end
  local seen = Alts.Age(c.seen)
  if seen then
    rows[#rows + 1] = { text = L["Last seen"], value = seen }
  end
  local runs = ns.Runs and ns.Runs.OverviewRow(c) -- dungeon runs (A2.5)
  if runs then
    rows[#rows + 1] = runs
  end
  -- this character's gold goals (alts.md "Gold goals", A5.5): the next training, riding, a mount
  if c == Alts.Me() and ns.Train then
    for _, row in ipairs(ns.Train.GoalRows() or {}) do
      rows[#rows + 1] = row
    end
  end
  return rows
end

local function equipmentRows(ref)
  local c = charOf(ref)
  if not (c and c.equipped and next(c.equipped)) then
    return nil
  end
  local rows = {}
  for slot = 1, 19 do
    local link = c.equipped[slot]
    local id = Model.LinkID(link)
    if id then
      rows[#rows + 1] = {
        text = itemText(id, link) .. "  " .. S.H.muted .. L[Alts.SLOT_NAMES[slot]] .. "|r",
        ref = "item:" .. id,
        icon = B:Entity("item:" .. id):Icon(),
      }
    end
  end
  return rows
end

local function requestRows(ref)
  local c, key = charOf(ref)
  if not c then
    return nil
  end
  local rows = {}
  for _, e in ipairs(Model.RequestsOf(global(), key)) do
    local r = e.request
    local other = global().characters[r.holder == key and r.asker or r.holder]
    local who = other and other.name or "?"
    local words = r.holder == key and string.format(L["%s asks for it"], who)
      or string.format(L["asked of %s"], who)
    local index = e.index
    rows[#rows + 1] = {
      text = itemText(r.item) .. "  " .. S.H.muted .. words .. "|r",
      icon = B:Entity("item:" .. r.item):Icon(),
      value = r.count,
      valueKind = "number",
      tooltip = function(tip)
        S.TipLine(tip, itemText(r.item), "tipText")
        S.TipLine(tip, L["Click: cancel this request"], "tipDim")
      end,
      onClick = function()
        Model.Cancel(global(), index)
        changed()
      end,
    }
  end
  return #rows > 0 and rows or nil
end

-- "Your characters have it" on an item's page: a row per holder, its places in grey.
function Alts.HolderRows(ref)
  local typ, id = B.Entity.Parse(ref)
  if typ ~= "item" or type(id) ~= "number" or not mod then
    return nil
  end
  local rows = {}
  for _, h in ipairs(Model.Holders(global(), id)) do
    local parts = {}
    for _, place in ipairs(Alts.PLACES) do
      if h[place] > 0 then
        parts[#parts + 1] = L[Alts.PLACE_WORDS[place]] .. " " .. h[place]
      end
    end
    rows[#rows + 1] = {
      text = (h.char.name or h.key) .. "  " .. S.H.muted .. table.concat(parts, ", ") .. "|r",
      ref = "character:" .. h.key,
      icon = Alts.ClassIcon(h.char),
      value = h.total,
      valueKind = "number",
    }
  end
  return #rows > 0 and rows or nil
end

local function holderTipRows(ref)
  local rows = Alts.HolderRows(ref)
  for _, row in ipairs(rows or {}) do
    row.text = string.gsub(row.text, "  .*$", "") .. ": " .. row.value -- "Bankalt: 60"
    row.value, row.icon = nil, nil
  end
  return rows
end

-- ---------------------------------------------------------------------------------------------
-- Asking for an item
-- ---------------------------------------------------------------------------------------------

function Alts.Ask(itemID)
  local made = Model.Ask(global(), Alts.Key(), itemID, now())
  if #made == 0 then
    B:Say(L["None of your characters on this realm and side has this item to send."])
  else
    local names = {}
    for _, r in ipairs(made) do
      local c = global().characters[r.holder]
      names[#names + 1] = string.format("%s (%d)", c and c.name or r.holder, r.count)
    end
    B:Say(
      string.format(
        L["Asked %s for %s. Their next visit to a mailbox fills the mail."],
        table.concat(names, ", "),
        itemText(itemID)
      )
    )
  end
  changed()
  return made
end

-- ---------------------------------------------------------------------------------------------
-- Search (core-contracts §7a): items the characters hold, by name
-- ---------------------------------------------------------------------------------------------

function Alts.Search(query, limit, yield, q)
  q = q or B.Query.Compile(query) -- the suite's search syntax (ADR 0045)
  if q.empty or not mod then
    return {}
  end
  local totals, seen = {}, {}
  for _, c in pairs(global().characters) do
    for id, e in pairs(Model.Places(c)) do
      totals[id] = (totals[id] or 0) + e.bags + e.bank + e.mail + e.worn
      seen[id] = true
    end
  end
  local out, n = {}, 0
  for id in pairs(seen) do
    n = n + 1
    if yield and n % 200 == 0 then
      yield()
    end
    local name = B:Entity("item:" .. id):Name()
    local score = q:Score(name)
    if score then
      out[#out + 1] = {
        ref = "item:" .. id,
        label = name,
        score = score >= 0.9 and 80 or 60,
        note = L["Alts"] .. ": " .. totals[id],
      }
    end
  end
  table.sort(out, function(a, b)
    return a.label < b.label
  end)
  while limit and #out > limit do
    out[#out] = nil
  end
  return out
end

-- ---------------------------------------------------------------------------------------------
-- The module
-- ---------------------------------------------------------------------------------------------

local function register(self)
  B:RegisterEntityType(self, {
    type = "character",
    -- the sheet reads in tabs (ADR 0058, PH5): Overview (the facts as tiles, the goals), then
    -- Equipment, Bags, Bank, Mail, Requests; a place not read yet says so
    chapters = {
      { id = "equipment", tab = true },
      { id = "bags", tab = true, always = true, label = L["Bags"], empty = L["The bags were not read yet."] },
      {
        id = "bank",
        tab = true,
        always = true,
        label = L["Bank"],
        empty = L["The bank was not read yet: open it once on this character."],
      },
      {
        id = "mail",
        tab = true,
        always = true,
        label = L["Mail"],
        empty = L["The mailbox was not read yet: open one on this character."],
      },
      { id = "requests", tab = true },
      { id = "notes", tail = true },
    },
    name = function(key)
      local c = global().characters[tostring(key)]
      return c and c.name or nil
    end,
    icon = function(key)
      local c = global().characters[tostring(key)]
      return c and Alts.ClassIcon(c) or nil
    end,
    summary = function(key)
      local c = global().characters[tostring(key)]
      if not c then
        return nil
      end
      local parts = {}
      if c.level then
        parts[#parts + 1] = L["Level"] .. " " .. c.level .. (className(c) and (" " .. className(c)) or "")
      end
      local zone = zoneName(c.zone)
      if zone then
        parts[#parts + 1] = zone
      end
      return #parts > 0 and table.concat(parts, ", ") or nil
    end,
    fields = function(key)
      local c = global().characters[tostring(key)]
      return c and { level = c.level, realm = c.realm, faction = c.faction } or nil
    end,
  })
  -- the stat tiles of Characters (ADR 0058, PH4)
  local function allChars()
    local out = {}
    for key, c in pairs(global().characters) do
      out[#out + 1] = { key = key, c = c }
    end
    return out
  end
  local CHANGED = { "BASTIANS_ALTS_CHANGED" }
  B:RegisterStat(self, {
    id = "alts.stat.count",
    rail = "characters",
    order = 10,
    title = L["Characters"],
    invalidateOn = CHANGED,
    build = function()
      return { value = #allChars() }
    end,
  })
  B:RegisterStat(self, {
    id = "alts.stat.gold",
    rail = "characters",
    order = 20,
    title = L["Gold on all"],
    invalidateOn = CHANGED,
    build = function()
      local sum, known = 0, false
      for _, it in ipairs(allChars()) do
        if it.c.money then
          sum, known = sum + it.c.money, true
        end
      end
      return { value = known and B.UI.Money(sum) or nil }
    end,
  })
  B:RegisterStat(self, {
    id = "alts.stat.level",
    rail = "characters",
    order = 30,
    title = L["Highest level"],
    invalidateOn = CHANGED,
    build = function()
      local best
      for _, it in ipairs(allChars()) do
        if it.c.level and (not best or it.c.level > best.c.level) then
          best = it
        end
      end
      if not best then
        return { value = nil }
      end
      return { value = best.c.level, note = best.c.name or best.key, ref = "character:" .. best.key }
    end,
  })
  B:RegisterStat(self, {
    id = "alts.stat.runs",
    rail = "characters",
    order = 40,
    title = L["Dungeon runs"],
    invalidateOn = CHANGED,
    build = function()
      local total = 0
      for _, it in ipairs(allChars()) do
        for _, r in pairs(type(it.c.runs) == "table" and it.c.runs or {}) do
          total = total + (r.n or 0)
        end
      end
      return { value = total }
    end,
  })
  B:RegisterList(self, {
    type = "character",
    label = "Characters",
    glyph = "banker",
    facet = "realm",
    noNear = true, -- a handful of rows: every character, wherever it stands
    ids = function()
      local keys = {}
      for key in pairs(global().characters) do
        keys[#keys + 1] = key
      end
      table.sort(keys)
      return keys
    end,
    record = function(key)
      local c = global().characters[key]
      if not c then
        return nil
      end
      return { name = c.name or key, level = c.level, zone = c.zone, realm = c.realm, c = c }
    end,
    value = function(r)
      return r.realm
    end,
    suffix = function(r)
      local words = {}
      words[#words + 1] = className(r.c)
      if r.c.money then
        words[#words + 1] = B.UI.Money(r.c.money)
      end
      return #words > 0 and table.concat(words, ", ") or nil
    end,
    words = Alts.FilterWords,
    ref = function(key)
      return "character:" .. key
    end,
  })
  local INVALIDATE = { "BASTIANS_ALTS_CHANGED" }
  local function section(def)
    def.invalidateOn = def.invalidateOn or INVALIDATE
    B:RegisterDetailSection(self, def)
  end
  -- the Owned facet of the item lists ("a filter 'owned by you' and
  -- 'owned by an alt'")
  B:RegisterFilter(self, {
    id = "alts.owned",
    kind = "facet",
    types = { "item" },
    label = L["Owned"],
    invalidateOn = INVALIDATE,
    value = function(ref)
      local typ, id = B.Entity.Parse(ref)
      return typ == "item" and Alts.Owned(id) or nil
    end,
    labels = function(key)
      return L[key]
    end,
    order = function(key)
      return OWNED_ORDER[key] or 9
    end,
  })
  -- the owned service (core-contracts section 11; quests.md "Not ready"): which of the account's
  -- other characters hold an item, in bags, bank and mail, as last read
  B:ProvideService(self, "owned", {
    Of = function(_, itemID)
      return type(itemID) == "number" and Model.OwnedOf(global(), Alts.Key(), itemID) or {}
    end,
  }, { priority = 100 })
  -- the account service (#14): the gold of the account's characters as last seen; their short
  -- names for Chat's "your name" (ADR 0094, plan-chat-reboot.md CR1)
  B:ProvideService(self, "account", {
    Money = function()
      return ns.Feed.Total()
    end,
    Names = function()
      return Model.Names(global())
    end,
  }, { priority = 100 })
  -- the knowledge service (core-contracts section 11): who knows a spell or recipe
  B:ProvideService(self, "knowledge", {
    Known = function(_, spellID)
      return Alts.Known(spellID)
    end,
  }, { priority = 100 })
  -- the requests service (core-contracts section 11, ADR 0058 PH6): what the other characters
  -- asked this one for, by item: { { name, count }, ... } in the order asked
  B:ProvideService(self, "requests", {
    For = function(_, itemID)
      local out = {}
      for _, g in ipairs(Model.RequestsFor(global(), Alts.Key())) do
        for _, it in ipairs(g.items) do
          if it[1] == itemID then
            local c = global().characters[g.asker]
            out[#out + 1] = { name = c and c.name or g.asker, count = it[2] }
          end
        end
      end
      return out
    end,
  }, { priority = 100 })
  section({
    id = "alts.overview",
    chapter = "facts", -- on the sheet (ADR 0054)
    title = L["Overview"],
    types = { "character" },
    order = 10,
    block = { stats = true }, -- the facts as tiles (ADR 0058, PH5)
    build = overviewRows,
  })
  section({
    id = "alts.equipment",
    chapter = "equipment",
    title = L["Equipment"],
    types = { "character" },
    order = 20,
    block = { limit = 19 },
    build = equipmentRows,
  })
  section({
    id = "alts.bags",
    chapter = "bags",
    title = placeTitle("Bags", "bagsAt"),
    types = { "character" },
    order = 30,
    block = { limit = 12 },
    build = function(ref)
      local c = charOf(ref)
      return c and placeRows(c.bags) or nil
    end,
  })
  section({
    id = "alts.bank",
    chapter = "bank",
    title = placeTitle("Bank", "bankAt"),
    types = { "character" },
    order = 31,
    block = { limit = 12 },
    build = function(ref)
      local c = charOf(ref)
      return c and placeRows(c.bank) or nil
    end,
  })
  section({
    id = "alts.mail",
    chapter = "mail",
    title = placeTitle("Mail", "mailAt"),
    types = { "character" },
    order = 32,
    block = { limit = 12 },
    build = function(ref)
      local c = charOf(ref)
      return c and placeRows(c.mail) or nil
    end,
  })
  section({
    id = "alts.requests",
    chapter = "requests",
    title = L["Requests"],
    types = { "character" },
    order = 15,
    cache = false, -- a click cancels a row at once
    build = requestRows,
  })
  section({
    id = "alts.holders",
    chapter = "yours", -- on the sheet (ADR 0054)
    title = L["Your characters have it"],
    types = { "item" },
    order = 18,
    block = { limit = 6 },
    build = Alts.HolderRows,
    tooltip = { max = 3, build = holderTipRows },
  })
  -- the band says it at once ("a clear indication on each node's detail
  -- page if I or an alt owns it"): one card row, the status words under the name
  section({
    id = "alts.owned",
    title = L["Owned"],
    types = { "item" },
    order = 17,
    card = true,
    build = Alts.OwnedRow,
  })
  section({
    id = "alts.known",
    title = L["Known by"],
    types = { "recipe" },
    order = 17,
    card = true,
    build = Alts.KnownRow,
  })
  B:RegisterAction(self, {
    id = "alts.ask",
    main = true, -- a button of the sheet (ADR 0054)
    label = L["Ask my characters for this"],
    types = { "item" },
    order = 45,
    when = function(ref)
      local _, id = B.Entity.Parse(ref)
      return type(id) == "number" and #Model.Askable(global(), Alts.Key(), id) > 0
    end,
    run = function(ref)
      local _, id = B.Entity.Parse(ref)
      Alts.Ask(id)
    end,
  })
  B:RegisterAction(self, {
    id = "alts.forget",
    label = L["Forget this character"],
    types = { "character" },
    order = 90,
    when = function(ref)
      local _, key = B.Entity.Parse(ref)
      return key ~= Alts.Key() and global().characters[tostring(key)] ~= nil
    end,
    run = function(ref)
      local _, key = B.Entity.Parse(ref)
      Alts.Forget(tostring(key))
    end,
  })
  B:RegisterSearchProvider(self, {
    id = "alts.items",
    label = L["Your characters"],
    priority = 60,
    search = Alts.Search,
  })
end

local function scheduleBags(self)
  self:Coalesce("bags", Alts.SCAN_DELAY, function()
    Alts.RecordBags()
    if Alts.bankOpen then
      Alts.RecordBank()
    end
    changed()
  end)
end

mod = B:NewModule("Alts", {
  news = ns.NEWS, -- What's new (ADR 0021)
  addon = ADDON,
  open = function()
    Alts.Toggle() -- the launcher's second click closes (7fce01a)
  end,
  title = L["Alts"],
  apiVersion = 1,
  optional = { "Bastians_Data", "Bastians_Browser" },
  defaults = {
    profile = { window = {}, tree = {} }, -- the window's place and size, its folds (Window.lua)
    global = { characters = {}, requests = {} },
  },
  OnEnable = function(self)
    Model.Ensure(self.db.global)
    register(self)
    ns.Feed.Register(self) -- the broker displays' feed (ADR 0043)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
      Alts.RecordAll()
      ns.Runs.OnEnteringWorld() -- a dungeon run, the raid info (A2.5)
    end)
    self:RegisterEvent("BAG_UPDATE_DELAYED", scheduleBags)
    -- the spell book and the open profession window (alts.md "Knowledge")
    self:RegisterEvent("SPELLS_CHANGED", function(me)
      me:Coalesce("known", 2, function()
        if Alts.RecordKnown(B.Compat.KnownSpells()) then
          changed()
        end
      end)
    end)
    for _, event in ipairs({ "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_SHOW" }) do
      self:RegisterEvent(event, function(me)
        me:Coalesce("recipes", 0.5, function()
          if Alts.RecordKnown(B.Compat.OpenRecipes()) then
            changed()
          end
        end)
      end)
    end
    self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
      Alts.RecordEquipped()
      changed()
    end)
    for _, event in ipairs({ "PLAYER_MONEY", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA" }) do
      self:RegisterEvent(event, function()
        Alts.RecordFacts()
        changed()
      end)
    end
    -- the facts only: nothing shows any more, and Core may have pruned the empty lists already
    self:RegisterEvent("PLAYER_LOGOUT", function()
      Alts.RecordFacts(true)
    end)
    self:RegisterEvent("BANKFRAME_OPENED", function()
      Alts.bankOpen = true
      Alts.RecordBank()
      changed()
    end)
    self:RegisterEvent("BANKFRAME_CLOSED", function()
      Alts.bankOpen = false
    end)
    self:RegisterEvent("PLAYERBANKSLOTS_CHANGED", scheduleBags)
    self:RegisterEvent("MAIL_INBOX_UPDATE", function()
      Alts.RecordMail()
      changed()
    end)
    if ns.Mail then
      ns.Mail.Attach(self)
    end
    ns.Window.Register(self)
    ns.Train.Register(self) -- the trainer view (catalog review A5.7)
    ns.Runs.Register(self) -- dungeon runs and lockouts (catalog review A2.5)
    -- one bus handler per message per module (Core replaces an earlier one): the mail strip and
    -- the window both follow a change
    self:On("BASTIANS_ALTS_CHANGED", function()
      if ns.Mail then
        ns.Mail.Update()
      end
      ns.Window.Schedule()
    end)
    if IsLoggedIn and IsLoggedIn() then
      Alts.RecordAll()
    end
  end,
})
Alts.mod = mod
mod.Alts = Alts

-- `/balts`: this character in the Browser's Characters, the characters on the left and its page in
-- tabs on the right (, R5: "this window does not make sense", the Browser
-- has it); ~~the Alts window~~ only without the Browser, as every
-- app works alone.
function Alts.Open()
  local ref = "character:" .. tostring(Alts.Key())
  if B:RunAction("browser.open", ref, { source = "alts", withList = true }) ~= false then
    return true
  end
  return ns.Window.Open(Alts.Key())
end

function Alts.Toggle()
  if ns.Window.IsShown and ns.Window.IsShown() then
    return ns.Window.Toggle()
  end
  return Alts.Open()
end

SLASH_BASTIANSALTS1 = "/balts"
SlashCmdList.BASTIANSALTS = function(msg)
  if string.match(msg or "", "^%s*train") then
    ns.Train.Open() -- the trainer view (A5.7)
    return
  end
  Alts.Open()
end
