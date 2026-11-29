-- Locale tables: English text is the key and the fallback (CLAUDE.md §5).
local _, ns = ...
local B = ns.B

-- A key may carry a context after "##" where one English word needs two translations ("Rare" the
-- item quality, "Rare##rank" the NPC: "Selten" and "Rar" in German); untranslated, the text before
-- the marker shows.
local function missing(_, key)
  if type(key) == "string" then
    local at = string.find(key, "##", 1, true)
    if at then
      return string.sub(key, 1, at - 1)
    end
  end
  return key
end

-- Bastians.NewLocale() returns a table L where L["Text"] is the translation or the English key itself.
-- L:Register("deDE", { ["Text"] = "Übersetzung" }) adds a translation that is used when the client runs
-- that locale. Core and every app call this once and share nothing else.
function B.NewLocale()
  local L = {}
  local current = GetLocale()
  local function register(_, locale, strings)
    if locale == current then
      for key, value in pairs(strings) do
        rawset(L, key, value)
      end
    end
  end
  rawset(L, "Register", register)
  return setmetatable(L, { __index = missing })
end

B.L = B.NewLocale()
ns.L = B.L
local L = B.L

-- A day in the player's language (data.md "Raid status", the month as a word, so
-- no player reads 09.12. as 12 September): "2026-12-09" -> "9 Dec 2026", with `short` "9 Dec";
-- nil for anything that does not read YYYY-MM-DD or is no day. Each locale names the twelve months
-- and gives the two orders; the names are read on first use, after the locale files registered.
local months
function B.FormatDay(iso, short)
  if type(iso) ~= "string" then
    return nil
  end
  local y, m, d = string.match(iso, "^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if not (y and m and d) or m < 1 or m > 12 or d < 1 then
    return nil
  end
  local last = ({ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 })[m]
  if m == 2 and (y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) then
    last = 29
  end
  if d > last then
    return nil
  end
  months = months
    or {
      L["Jan##month"],
      L["Feb##month"],
      L["Mar##month"],
      L["Apr##month"],
      L["May##month"],
      L["Jun##month"],
      L["Jul##month"],
      L["Aug##month"],
      L["Sep##month"],
      L["Oct##month"],
      L["Nov##month"],
      L["Dec##month"],
    }
  local order = short and L["{day} {month}"] or L["{day} {month} {year}"]
  local parts = { day = tostring(d), month = months[m], year = tostring(y) }
  return (string.gsub(order, "{(%a+)}", parts))
end
