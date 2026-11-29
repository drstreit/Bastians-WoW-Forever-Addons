-- Bastian's Chat, which picture a person gets (ADR 0094 §7, chat.md "Portraits"): a real face of the
-- faces tool, else the client's painted race portrait by race and sex, else the round portrait of
-- the character screen, else their class's badge, else Core's person. Pure.
local _, ns = ...

local Faces = {}
ns.Faces = Faces

-- GetPlayerInfoByGUID's englishRace and the portrait's word for it ("Scourge" is Undead)
Faces.RACES = {
  BloodElf = "BloodElf",
  Draenei = "Draenei",
  Dwarf = "Dwarf",
  Gnome = "Gnome",
  Human = "Human",
  NightElf = "NightElf",
  Orc = "Orc",
  Tauren = "Tauren",
  Troll = "Troll",
  Scourge = "Undead",
  Undead = "Undead",
}
-- the round portraits' word for a race (FileDataIDs 130900 to 130919: "Scourge" there)
Faces.ROUND_RACES = {
  BloodElf = "BloodElf",
  Draenei = "Draenei",
  Dwarf = "Dwarf",
  Gnome = "Gnome",
  Human = "Human",
  NightElf = "NightElf",
  Orc = "Orc",
  Tauren = "Tauren",
  Troll = "Troll",
  Scourge = "Scourge",
  Undead = "Scourge",
}
-- the client's sex values (GetPlayerInfoByGUID's fifth, UnitSex): 1 unknown, 2 male, 3 female
Faces.SEX = { [2] = "Male", [3] = "Female" }
-- the classes of a Forever character by their file name, and their badge's kind
Faces.CLASSES = {
  WARRIOR = "badge_warrior",
  PALADIN = "badge_paladin",
  HUNTER = "badge_hunter",
  ROGUE = "badge_rogue",
  PRIEST = "badge_priest",
  SHAMAN = "badge_shaman",
  MAGE = "badge_mage",
  WARLOCK = "badge_warlock",
  DRUID = "badge_druid",
}
-- the painted portraits (FileDataIDs 236439 to 236458, in every Forever client; read by path,
-- never shipped: CLAUDE.md §8); the crop inside the icon's own frame
Faces.PORTRAIT = "Interface\\Icons\\Achievement_Character_%s_%s"
Faces.CROP = { 6 / 64, 58 / 64, 6 / 64, 58 / 64 }
-- the character screen's round portraits (round, on black): the whole texture
Faces.ROUND = "Interface\\CharacterFrame\\TemporaryPortrait-%s-%s"
-- a real face the faces tool wrote on the player's PC (CR2b), by the character's number
Faces.FACE = "Interface\\AddOns\\Bastians_Chat_Faces\\Faces\\%d"
Faces.WHOLE = { 0 / 64, 64 / 64, 0 / 64, 64 / 64 }

-- The character's number of a player's GUID (chat.md "The real face"): its last part read as a
-- hexadecimal number ("Player-6944-00754C49" is 7687241); nil for anything else.
function Faces.Number(guid)
  local hex = type(guid) == "string" and guid:match("^Player%-%d+%-(%x+)$")
  return hex and tonumber(hex, 16) or nil
end

-- Every picture a person may get, the best first: { how, path or a Core tile's kind, crop }.
-- look = { guid, race (englishRace), sex (2 or 3), class (file name) }, any part nil when unknown;
-- `index` the faces tool's { [number] = fetched at } (nil without the tool). A file the client
-- lacks is skipped by the painter (its GetTexture stays nil, CLAUDE.md §12); the last two are
-- Core's own tiles and always draw.
function Faces.Chain(look, index)
  look = type(look) == "table" and look or {}
  local out = {}
  local n = type(index) == "table" and Faces.Number(look.guid) or nil
  if n and index[n] then
    out[#out + 1] = { "face", Faces.FACE:format(n), Faces.WHOLE }
  end
  local sex = Faces.SEX[look.sex]
  local race = Faces.RACES[look.race]
  if race and sex then
    out[#out + 1] = { "race", Faces.PORTRAIT:format(race, sex), Faces.CROP }
    out[#out + 1] = { "round", Faces.ROUND:format(sex, Faces.ROUND_RACES[look.race]), Faces.WHOLE }
  end
  local badge = type(look.class) == "string" and Faces.CLASSES[look.class:upper()]
  if badge then
    out[#out + 1] = { "class", badge }
  end
  out[#out + 1] = { "person", "person" }
  return out
end

-- The best picture of a person: how ("face", "race", "round", "class", "person"), then the path
-- and its crop, or the Core tile's kind.
function Faces.Picture(look, index)
  local first = Faces.Chain(look, index)[1]
  if first[3] then
    return first[1], first[2], first[3]
  end
  return first[1], first[2]
end

-- Is this a file of the client's (or the tool's), not a Core tile?
function Faces.IsFile(how)
  return how == "face" or how == "race" or how == "round"
end
