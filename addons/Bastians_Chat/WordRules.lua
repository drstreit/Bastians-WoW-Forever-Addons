-- Bastian's Chat, the word rules (ADR 0094 §5, chat.md "Word rules"): a rule is a name, words or
-- short phrases, how they match (whole word, contains), where (everywhere, or chosen places and
-- kinds) and what a hit does (a tile, the Inbox, a colour, an alarm). Here: folding a text's case
-- by our own table, a text as it is shown (links by their words, never their codes), a word's
-- edges, the spans a set of rules takes in a line (the higher rule wins a word), the marks in a
-- line, a rule's fields kept clean, a saved search as a rule. Pure: plain tables in and out, no
-- WoW API, and never string.lower or a %a class on UTF-8 (both follow the machine's locale).
local _, ns = ...

local WordRules = {}
ns.WordRules = WordRules

local byte, char, find, sub, gsub = string.byte, string.char, string.find, string.sub, string.gsub
local concat, sort, floor = table.concat, table.sort, math.floor

WordRules.MAX = 30 -- rules kept at most
WordRules.MAX_WORDS = 40 -- words of one rule
WordRules.MAX_WORD = 60 -- bytes of one word or phrase
WordRules.MAX_NAME = 24 -- bytes of a rule's name
WordRules.MAX_SPANS = 24 -- marks in one line
WordRules.NAME_ID = "name" -- the built-in rule: the player's name
-- the colours in the order the editor shows them (chat.md "Word rules"; theme tokens rule<Colour>)
WordRules.COLOURS = { "amber", "red", "slate", "violet", "moss", "gold" }
-- a new rule's colour in turn (the board's tiles: amber, violet, slate, red)
WordRules.TURN = { "amber", "violet", "slate", "red", "moss", "gold" }
WordRules.ALARMS = { "off", "notice", "alarm" }
WordRules.MATCHES = { "word", "contains" }

local COLOUR, ALARM = {}, {}
for _, c in ipairs(WordRules.COLOURS) do
  COLOUR[c] = true
end
for _, a in ipairs(WordRules.ALARMS) do
  ALARM[a] = true
end

-- ---------------------------------------------------------------------------------------------
-- Case, folded by our own table: ASCII, Latin-1, Latin Extended-A, Cyrillic. Every pair has the
-- same length in UTF-8, so a place in the folded text is the same place in the text.
-- ---------------------------------------------------------------------------------------------

local ASCII = {}
for b = 65, 90 do
  ASCII[char(b)] = char(b + 32)
end

local function two(cp) -- a code point below U+0800 in UTF-8
  return char(192 + floor(cp / 64), 128 + cp % 64)
end

local FOLD = {}
local function pair(upper, lower)
  FOLD[two(upper)] = two(lower)
end
for cp = 0xC0, 0xDE do -- Latin-1: À to Þ, but the multiplication sign
  if cp ~= 0xD7 then
    pair(cp, cp + 32)
  end
end
for cp = 0x100, 0x136, 2 do -- Latin Extended-A; İ (U+0130) and ı are no pair
  if cp ~= 0x130 then
    pair(cp, cp + 1)
  end
end
for cp = 0x139, 0x147, 2 do
  pair(cp, cp + 1)
end
for cp = 0x14A, 0x176, 2 do
  pair(cp, cp + 1)
end
pair(0x178, 0xFF) -- Ÿ
for cp = 0x179, 0x17D, 2 do
  pair(cp, cp + 1)
end
for cp = 0x400, 0x40F do -- Cyrillic: Ѐ to Џ
  pair(cp, cp + 0x50)
end
for cp = 0x410, 0x42F do -- А to Я
  pair(cp, cp + 0x20)
end
pair(0x490, 0x491) -- Ґ

function WordRules.Fold(text)
  if type(text) ~= "string" then
    return ""
  end
  text = gsub(text, "[A-Z]", ASCII)
  if find(text, "[\195-\197\208\210]") then
    text = gsub(text, "[\195-\197\208\210][\128-\191]", FOLD)
  end
  return text
end

local function trim(s)
  return (gsub(gsub(s, "^[ \t\r\n]+", ""), "[ \t\r\n]+$", ""))
end

-- A word or phrase as a rule keeps it: trimmed, one space between its words, no line break and
-- no escape's bar, cut at a character's edge. nil for an empty one.
function WordRules.Word(text)
  if type(text) ~= "string" then
    return nil
  end
  text = trim(gsub(gsub(text, "|", ""), "[ \t\r\n]+", " "))
  if #text > WordRules.MAX_WORD then
    local cut = WordRules.MAX_WORD
    while cut > 0 and (byte(text, cut + 1) or 0) >= 128 and (byte(text, cut + 1) or 0) < 192 do
      cut = cut - 1 -- not inside a character of several bytes
    end
    text = trim(sub(text, 1, cut))
  end
  return text ~= "" and text or nil
end

-- ---------------------------------------------------------------------------------------------
-- A text as it is shown: a link by its words, no colour code, no texture. Returns the shown text
-- and, where the text holds an escape, for each shown byte its place in the text.
-- ---------------------------------------------------------------------------------------------

function WordRules.Shown(raw)
  if type(raw) ~= "string" then
    return "", nil
  end
  if not find(raw, "|", 1, true) then
    return raw, nil
  end
  local parts, map, n = {}, {}, 0
  local i, len = 1, #raw
  local function put(text, at)
    parts[#parts + 1] = text
    for k = 0, #text - 1 do
      n = n + 1
      map[n] = at + k
    end
  end
  while i <= len do
    local bar = find(raw, "|", i, true)
    if not bar then
      put(sub(raw, i), i)
      break
    end
    if bar > i then
      put(sub(raw, i, bar - 1), i)
    end
    local c = sub(raw, bar + 1, bar + 1)
    if c == "c" then
      if sub(raw, bar + 2, bar + 2) == "n" then -- |cn<name>:
        local colon = find(raw, ":", bar + 3, true)
        i = colon and colon + 1 or bar + 3
      else
        i = bar + 10 -- |c and eight hexadecimal digits
      end
    elseif c == "r" or c == "h" or c == "t" or c == "a" or c == "k" or c == "w" or c == "W" then
      i = bar + 2
    elseif c == "H" or c == "T" or c == "A" or c == "K" then
      -- a link's code, a texture, an atlas, a protected name: gone up to its end
      local stop = find(raw, "|" .. c:lower(), bar + 2, true)
      i = stop and stop + 2 or bar + 2
    elseif c == "n" then -- a line break: an edge between two words
      parts[#parts + 1] = "\n"
      n = n + 1
      map[n] = bar
      i = bar + 2
    elseif c == "|" then -- a bar as written
      parts[#parts + 1] = "|"
      n = n + 1
      map[n] = bar
      i = bar + 2
    else
      parts[#parts + 1] = "|"
      n = n + 1
      map[n] = bar
      i = bar + 1
    end
  end
  return concat(parts), map
end

-- ---------------------------------------------------------------------------------------------
-- A word's edge (chat.md "Word rules"): between two characters of which one is no letter and no
-- digit. A letter is an ASCII letter or digit, or a character of several bytes that is no
-- punctuation; a character of a script written without spaces (Chinese, Japanese, Korean) is a
-- word of its own, an edge on both its sides.
-- ---------------------------------------------------------------------------------------------

-- Is the character that starts at byte `i` a letter that needs an edge beside it?
local function letterAt(t, i)
  local b = byte(t, i)
  if not b then
    return false
  end
  if b < 128 then
    return (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
  elseif b < 194 then
    return false -- a stray byte
  elseif b == 194 then
    return false -- U+0080 to U+00BF: no-break space, guillemets, signs
  elseif b == 195 then
    local c = byte(t, i + 1)
    return c ~= 151 and c ~= 183 -- the multiplication and the division sign
  elseif b < 226 then
    return true -- Latin, Greek, Cyrillic, Hebrew, Arabic and what else is written with spaces
  elseif b == 226 then
    return (byte(t, i + 1) or 0) >= 176 -- U+2000 to U+2BFF: punctuation, signs, arrows
  end
  return false -- U+3000 and above: scripts without spaces, their punctuation, emoji
end

-- The first byte of the character that ends at byte `i`.
local function leadOf(t, i)
  local b = byte(t, i)
  while i > 1 and b and b >= 128 and b < 192 do
    i = i - 1
    b = byte(t, i)
  end
  return i
end

-- Does the text at a..b stand as a whole word?
local function whole(t, a, b)
  if a > 1 and letterAt(t, a) and letterAt(t, leadOf(t, a - 1)) then
    return false
  end
  if b < #t and letterAt(t, leadOf(t, b)) and letterAt(t, b + 1) then
    return false
  end
  return true
end

-- The byte after the character that starts at `i`.
local function after(t, i)
  local b = byte(t, i) or 0
  if b < 192 then
    return i + 1
  elseif b < 224 then
    return i + 2
  elseif b < 240 then
    return i + 3
  end
  return i + 4
end

-- ---------------------------------------------------------------------------------------------
-- Rules compiled, and the spans they take in a line
-- ---------------------------------------------------------------------------------------------

-- A folded word as a Lua pattern: every magic character plain, a space any run of blanks.
local function pattern(word)
  word = gsub(word, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
  return (gsub(word, " ", "[ \t]+"))
end

-- A rule ready to match: { rule, id, pats = { pattern, ... }, whole, where, people }.
function WordRules.CompileRule(rule)
  local pats, seen = {}, {}
  for _, word in ipairs(type(rule.words) == "table" and rule.words or {}) do
    local w = WordRules.Word(word)
    w = w and WordRules.Fold(w)
    if w and not seen[w] then
      seen[w] = true
      pats[#pats + 1] = pattern(w)
    end
  end
  local where
  if type(rule.where) == "table" and #rule.where > 0 then
    where = {}
    for _, key in ipairs(rule.where) do
      if type(key) == "string" then
        where[WordRules.Fold(key)] = true
      end
    end
  end
  return {
    rule = rule,
    id = rule.id,
    pats = pats,
    whole = rule.match ~= "contains",
    where = where,
    people = rule.people and true or nil,
  }
end

-- The rules in their order (the higher first), each compiled: the set Scan reads.
function WordRules.Compile(rules)
  local set = {}
  for _, rule in ipairs(rules or {}) do
    if type(rule) == "table" and rule.id ~= nil and not rule.off then
      local c = WordRules.CompileRule(rule)
      if #c.pats > 0 then
        set[#set + 1] = c
      end
    end
  end
  return set
end

-- Does a rule look at a line of this place? ctx = { key (the place's key), kind (its kind), tile
-- (the tile that holds the place, where it is another's), people (a line a person wrote) }.
function WordRules.InScope(c, ctx)
  if c.people and not (ctx and ctx.people) then
    return false
  end
  if not c.where then
    return true
  end
  if not ctx then
    return false
  end
  local kind = ctx.kind == "gm" and "whisper" or ctx.kind
  for _, key in ipairs({ ctx.key, kind, ctx.tile }) do
    if type(key) == "string" and c.where[WordRules.Fold(key)] then
      return true
    end
  end
  return false
end

-- Every place a compiled rule's words stand in a folded shown text: { a, b } each.
local function candidates(c, t)
  local out = {}
  for _, pat in ipairs(c.pats) do
    local from = 1
    while from <= #t and #out < 4 * WordRules.MAX_SPANS do
      local a, b = find(t, pat, from)
      if not a then
        break
      end
      if b < a then
        from = a + 1
      elseif not c.whole or whole(t, a, b) then
        out[#out + 1] = { a, b }
        from = b + 1
      else
        from = after(t, a)
      end
    end
  end
  sort(out, function(x, y)
    if x[1] ~= y[1] then
      return x[1] < y[1]
    end
    return x[2] > y[2] -- the longer phrase first
  end)
  return out
end

-- What a set of rules takes in a line. Returns nil where no rule's word stands, else
-- { spans = { { s, e, id } ... } (bytes of `raw`, in order), hits = { [rule id] = true } }.
-- A span lies in the text as shown: a link by its words, never in its code. The higher rule
-- wins a word: a span that touches a taken one is dropped, and a rule that keeps none has no hit.
function WordRules.Scan(set, raw, ctx)
  if type(raw) ~= "string" or raw == "" or not set or #set == 0 then
    return nil
  end
  local shown, map, folded
  local taken
  local hits
  for _, c in ipairs(set) do
    if WordRules.InScope(c, ctx) then
      if not folded then
        shown, map = WordRules.Shown(raw)
        folded = WordRules.Fold(shown)
      end
      for _, span in ipairs(candidates(c, folded)) do
        local a, b = span[1], span[2]
        local free = true
        for _, t in ipairs(taken or {}) do
          if a <= t.b and b >= t.a then
            free = false
            break
          end
        end
        if free and #(taken or {}) < WordRules.MAX_SPANS then
          taken = taken or {}
          taken[#taken + 1] = { a = a, b = b, id = c.id }
          hits = hits or {}
          hits[c.id] = true
        end
      end
    end
  end
  if not taken then
    return nil
  end
  sort(taken, function(x, y)
    return x.a < y.a
  end)
  local spans = {}
  for i, t in ipairs(taken) do
    local s, e = t.a, t.b
    if map then
      s, e = map[t.a], map[t.b]
    end
    spans[i] = { s = s, e = e, id = t.id, plain = (not map) or (e - s == t.b - t.a) }
  end
  return { spans = spans, hits = hits }
end

-- ---------------------------------------------------------------------------------------------
-- The marks in a line (chat.md "Views and lines"): a hit in its rule's colour with a small
-- diamond before it. The game draws no ground behind a word.
-- ---------------------------------------------------------------------------------------------

-- The colour codes open at byte `upto` of a text, in the order they were opened.
local function openCodes(raw, upto)
  local open = {}
  local i = 1
  while true do
    local bar = find(raw, "|", i, true)
    if not bar or bar >= upto then
      break
    end
    local c = sub(raw, bar + 1, bar + 1)
    if c == "c" then
      if sub(raw, bar + 2, bar + 2) == "n" then
        local colon = find(raw, ":", bar + 3, true)
        local stop = colon or bar + 2
        open[#open + 1] = sub(raw, bar, stop)
        i = stop + 1
      else
        open[#open + 1] = sub(raw, bar, bar + 9)
        i = bar + 10
      end
    elseif c == "r" then
      open[#open] = nil
      i = bar + 2
    elseif c == "H" or c == "T" or c == "A" or c == "K" then
      local stop = find(raw, "|" .. c:lower(), bar + 2, true)
      i = stop and stop + 2 or bar + 2
    else
      i = bar + 2
    end
  end
  return open
end

-- A line with its marks. `look(id)` answers a rule's colour code ("|cffrrggbb") and what stands
-- before the word (the diamond's inline texture), or nil for a rule without a colour. A span that
-- is not one run of plain text (a colour code or a link's edge inside it) stays unmarked. Colour
-- codes open around a word are closed before it and opened again after it, so the line reads the
-- same whether the client stacks colours or not.
function WordRules.Mark(raw, spans, look)
  if type(raw) ~= "string" or type(spans) ~= "table" or #spans == 0 then
    return raw
  end
  local out, at = {}, 1
  for _, span in ipairs(spans) do
    local code, before = look(span.id)
    if code and span.plain and span.s >= at and span.e >= span.s then
      local open = openCodes(raw, span.s)
      out[#out + 1] = sub(raw, at, span.s - 1)
      out[#out + 1] = string.rep("|r", #open)
      out[#out + 1] = (before or "") .. code .. sub(raw, span.s, span.e) .. "|r"
      out[#out + 1] = concat(open)
      at = span.e + 1
    end
  end
  out[#out + 1] = sub(raw, at)
  return concat(out)
end

-- ---------------------------------------------------------------------------------------------
-- The rules' list (profile.chat.rules, plan-chat-reboot.md §3)
-- ---------------------------------------------------------------------------------------------

function WordRules.Find(list, id)
  for i, rule in ipairs(list or {}) do
    if rule.id == id then
      return rule, i
    end
  end
  return nil
end

local function nameTaken(list, name, but)
  local folded = WordRules.Fold(name)
  for _, rule in ipairs(list or {}) do
    if rule ~= but and type(rule.name) == "string" and WordRules.Fold(rule.name) == folded then
      return true
    end
  end
  return false
end

-- A name no other rule of the list has: "Runs", "Runs 2", ...
function WordRules.FreeName(list, name, but)
  name = WordRules.Word(name) or "Rule"
  if #name > WordRules.MAX_NAME then
    name = WordRules.Word(sub(name, 1, WordRules.MAX_NAME)) or "Rule"
  end
  if not nameTaken(list, name, but) then
    return name
  end
  local n = 2
  while nameTaken(list, name .. " " .. n, but) do
    n = n + 1
  end
  return name .. " " .. n
end

-- A rule's fields made valid in place: its words trimmed and each once (in any case), its match,
-- its places, its colour and alarm of the kinds there are. Unknown stays nil (no colour).
function WordRules.Clean(rule)
  local words, seen = {}, {}
  for _, word in ipairs(type(rule.words) == "table" and rule.words or {}) do
    local w = WordRules.Word(word)
    local key = w and WordRules.Fold(w)
    if w and not seen[key] and #words < WordRules.MAX_WORDS then
      seen[key] = true
      words[#words + 1] = w
    end
  end
  rule.words = words
  rule.match = rule.match == "contains" and "contains" or "word"
  if type(rule.where) == "table" then
    local where, have = {}, {}
    for _, key in ipairs(rule.where) do
      if type(key) == "string" and key ~= "" and not have[key] then
        have[key] = true
        where[#where + 1] = key
      end
    end
    rule.where = #where > 0 and where or "all"
  else
    rule.where = "all"
  end
  rule.tile = rule.tile and true or false
  rule.inbox = rule.inbox and true or false
  rule.colour = COLOUR[rule.colour] and rule.colour or nil
  rule.alarm = ALARM[rule.alarm] and rule.alarm or "off"
  return rule
end

-- A new rule at the list's end: its id the next free number, its name free, its colour the next
-- in turn; a tile and hits to the Inbox unless the fields say otherwise. nil when the list is full.
function WordRules.New(list, fields)
  if #list >= WordRules.MAX then
    return nil
  end
  fields = fields or {}
  local id, colours = 0, 0
  for _, rule in ipairs(list) do
    if type(rule.id) == "number" and rule.id > id then
      id = rule.id
    end
    if rule.id ~= WordRules.NAME_ID then
      colours = colours + 1
    end
  end
  local rule = {
    id = id + 1,
    words = fields.words or {},
    match = fields.match,
    where = fields.where,
    tile = fields.tile ~= false,
    inbox = fields.inbox ~= false,
    colour = fields.colour or WordRules.TURN[colours % #WordRules.TURN + 1],
    alarm = fields.alarm,
  }
  if fields.colour == false then
    rule.colour = nil
  end
  WordRules.Clean(rule)
  rule.name = WordRules.FreeName(list, fields.name or rule.words[1] or "Rule")
  list[#list + 1] = rule
  return rule
end

function WordRules.Delete(list, id)
  local _, i = WordRules.Find(list, id)
  if i then
    table.remove(list, i)
  end
  return i ~= nil
end

-- A word into a rule (each once, in any case). Returns whether it was added.
function WordRules.AddWord(rule, word)
  local w = WordRules.Word(word)
  if not w then
    return false
  end
  rule.words = type(rule.words) == "table" and rule.words or {}
  if #rule.words >= WordRules.MAX_WORDS then
    return false
  end
  local key = WordRules.Fold(w)
  for _, have in ipairs(rule.words) do
    if WordRules.Fold(have) == key then
      return false
    end
  end
  rule.words[#rule.words + 1] = w
  return true
end

-- The built-in rule (chat.md "Word rules"): the player's names as whole words, gold, in lines
-- people wrote; its tile, colour and alarm are the player's (`saved`), its words are not.
function WordRules.NameRule(names, saved)
  saved = type(saved) == "table" and saved or {}
  local rule = {
    id = WordRules.NAME_ID,
    builtin = true,
    people = true,
    words = names or {},
    match = "word",
    where = "all",
    tile = saved.tile == true,
    inbox = true,
    colour = saved.colour == false and "none" or saved.colour or "gold",
    alarm = saved.alarm,
  }
  WordRules.Clean(rule)
  return rule
end

-- ---------------------------------------------------------------------------------------------
-- A line's words, for the line's menu (Watch "word"): each once, in the line's order, without
-- the short ones and the numbers.
-- ---------------------------------------------------------------------------------------------

WordRules.OFFER = 10 -- words of a line its menu offers
WordRules.OFFER_MIN = 3 -- characters a word has at least

function WordRules.WordsOf(raw, limit)
  local shown = WordRules.Shown(raw)
  local out, seen = {}, {}
  local i, len = 1, #shown
  limit = limit or WordRules.OFFER
  while i <= len and #out < limit do
    if letterAt(shown, i) then
      local a, chars, digits = i, 0, 0
      while i <= len do
        local b = byte(shown, i)
        local inner = (b == 39 or b == 45) and i > a and letterAt(shown, i + 1) -- ' and - inside
        if not (letterAt(shown, i) or inner) then
          break
        end
        if b >= 48 and b <= 57 then
          digits = digits + 1
        end
        chars = chars + 1
        i = after(shown, i)
      end
      local word = sub(shown, a, i - 1)
      local key = WordRules.Fold(word)
      if chars >= WordRules.OFFER_MIN and digits < chars and not seen[key] then
        seen[key] = true
        out[#out + 1] = word
      end
    else
      i = after(shown, i)
    end
  end
  return out
end

-- ---------------------------------------------------------------------------------------------
-- A saved search (V29) or a watch as a rule (chat.md "Word rules": the migration)
-- ---------------------------------------------------------------------------------------------

-- the kinds of place a tab's kinds (the searches made from tabs: `cat:`) and a stream stand for
local CAT_KIND = {
  say = "nearby",
  whisper = "whisper",
  bnet = "whisper",
  guild = "guild",
  officer = "guild",
  group = "group",
  channel = "public",
  npc = "game",
  loot = "game",
  progress = "game",
  system = "game",
  addon = "game",
}
local STREAM_KINDS = {
  direct = { "whisper" },
  group = { "group" },
  guild = { "guild" },
  market = { "public" },
  lfg = { "public" },
  world = { "public", "nearby" },
  mine = { "game" },
  addons = { "game" },
  fight = { "game" },
}
local ALL_KINDS = { "whisper", "group", "guild", "nearby", "public", "game" }

-- The fields of a rule from a saved search { name, query, streams, sound }: its plain words and
-- quoted phrases the words, `in:` and `cat:` terms and its streams the places, a sound a Notice.
-- The second value says what the search said beyond a rule: "all" (it needed every word, the
-- rule hits on any), "more" (a word left out, a pattern, a field a rule has not), or nil.
function WordRules.FromSearch(view)
  local query = type(view) == "table" and type(view.query) == "string" and view.query or ""
  local words, where, have = {}, {}, {}
  local lost
  local function place(key)
    if not have[key] then
      have[key] = true
      where[#where + 1] = key
    end
  end
  local ors = 0
  local i, len = 1, #query
  while i <= len do
    local c = sub(query, i, i)
    if c == " " or c == "\t" or c == "(" or c == ")" then
      i = i + 1
    else
      local minus = c == "-"
      if minus then
        i = i + 1
      end
      local field = sub(query, i):match("^([a-z]+):")
      if field then
        i = i + #field + 1
      end
      local value
      c = sub(query, i, i)
      if c == '"' then
        local stop = find(query, '"', i + 1, true) or len + 1
        value = sub(query, i + 1, stop - 1)
        i = stop + 1
      elseif c == "/" and find(query, "/", i + 1, true) then
        i = find(query, "/", i + 1, true) + 1
        lost = "more" -- a pattern
      else
        local stop = find(query, "[ \t%)]", i) or len + 1
        value = sub(query, i, stop - 1)
        i = stop
      end
      if value and value ~= "" then
        if minus then
          lost = "more"
        elseif field == "in" then
          place("ch:" .. value)
        elseif field == "cat" then
          if CAT_KIND[value] then
            place(CAT_KIND[value])
          else
            lost = "more"
          end
        elseif field then
          lost = "more"
        elseif value == "OR" then
          ors = ors + 1
        else
          words[#words + 1] = value
        end
      end
    end
  end
  for stream, on in pairs(type(view) == "table" and type(view.streams) == "table" and view.streams or {}) do
    if on then
      for _, kind in ipairs(STREAM_KINDS[stream] or {}) do
        place(kind)
      end
    end
  end
  local every = true
  for _, kind in ipairs(ALL_KINDS) do
    every = every and have[kind] == true
  end
  if every then
    where = {}
  end
  sort(where)
  if not lost and #words > 1 and ors < #words - 1 then
    lost = "all"
  end
  local sound = type(view) == "table" and view.sound or nil
  return {
    name = type(view) == "table" and view.name or nil,
    words = words,
    match = "word",
    where = #where > 0 and where or "all",
    tile = true,
    inbox = true,
    alarm = (type(sound) == "string" and sound ~= "none") and "notice" or "off",
  },
    lost
end
