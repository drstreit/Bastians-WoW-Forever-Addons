-- What's new of the suite as a whole (ADR 0021): one entry per release note, newest first.
local _, ns = ...

-- { id, date = "YYYY-MM-DD", version, text }; written by tools/suite_release.py from the
-- Release-note trailers of the commits (ADR 0020), kept by hand where a sentence needs it.
ns.NEWS = {
  {
    id = "2.10.0:1",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The welcome's two cards and the Browser's pages lie on paper with a soft shadow, as the book's pages do.",
  },
  {
    id = "2.10.0:2",
    date = "2026-11-28",
    version = "2.10.0",
    text = "Pictures on the welcome's cards and in Bastian's Book have round corners, like the paper they lie on.",
  },
  {
    id = "2.10.0:3",
    date = "2026-11-28",
    version = "2.10.0",
    text = "A character's Overview no longer writes its title over the tabs.",
  },
  {
    id = "2.10.0:4",
    date = "2026-11-28",
    version = "2.10.0",
    text = "A quest window of the suite's own (off by default, Quests' settings): the speaker in 3D, the quest on paper, what a donation still lacks, and buttons that press the game's own.",
  },
  {
    id = "2.10.0:5",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The quest window takes all quests that fit in one click, hands in and takes the next step, routes to a quest you accept and names the best reward for you.",
  },
  {
    id = "2.10.0:6",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The quest window says where the rest of a donation can come from (your other characters, the auction house, who drops it) and shows an offer's droppers with their odds and a small map.",
  },
  {
    id = "2.10.0:7",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The quest window reads the page aloud with the spoken word marked, shows who you talk to with their map, page and note, and stands beside the game's window when that one shows.",
  },
  {
    id = "2.10.0:8",
    date = "2026-11-28",
    version = "2.10.0",
    text = "A profile that had the Orbiter's conversation on gets the new quest window on, and the quest list shows each quest's progress.",
  },
  {
    id = "2.10.0:9",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The Orbiter's quiet talk: talk to a quest giver and nod (/nod or a key) to take the quest, no window; the words are spoken or stand low on the screen, the Wanderer starts with it.",
  },
  {
    id = "2.10.0:10",
    date = "2026-11-28",
    version = "2.10.0",
    text = "Setups: switch between the Wanderer, the Scholar, No UI and your own setups with one key or a tiny button in the bottom-right corner; each keeps its own apps, buttons and hidden frames.",
  },
  {
    id = "2.10.0:11",
    date = "2026-11-28",
    version = "2.10.0",
    text = "A raid's page shows whether Blizzard has announced it for WoW Forever and the day it opens, with the month written out in your language.",
  },
  {
    id = "2.10.0:12",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The Attunements tab shows each raid's status beside its name, puts raids not announced for WoW Forever last, and says again which lists are unverified.",
  },
  {
    id = "2.10.0:13",
    date = "2026-11-28",
    version = "2.10.0",
    text = "A quest you can hand in shows a large gold question mark on the map, at the one who takes it and beside its page.",
  },
  {
    id = "2.10.0:14",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The chat window stays where you put it when a vendor, a mailbox or the auction house opens.",
  },
  {
    id = "2.10.0:15",
    date = "2026-11-28",
    version = "2.10.0",
    text = "The Dungeons list ends with the raids announced for WoW Forever that are not in the game yet, with the day they open.",
  },
  {
    id = "2.10.0:16",
    date = "2026-11-28",
    version = "2.10.0",
    text = "Routes keep to the roads: a road up to a third longer than the way across country is the one you are sent along.",
  },
  {
    id = "2.10.0:17",
    date = "2026-11-28",
    version = "2.10.0",
    text = "Windows move and resize smoothly with the cursor; Bastian's Chat no longer jumps larger or to the top of the screen when you touch its corner or move it.",
  },
  {
    id = "2.10.0:18",
    date = "2026-11-28",
    version = "2.10.0",
    text = "A character's Level, Money and Last seen no longer stand over its Equipment, Bags, Bank and Mail tabs.",
  },
  {
    id = "2.9.0:1",
    date = "2026-11-24",
    version = "2.9.0",
    text = "Every window opens in the book's frame: a tall head with the app's mark for windows you read, a low one for what stays on screen, filters in a band of their own, and the book's faces for headings and labels.",
  },
  {
    id = "2.9.0:2",
    date = "2026-11-24",
    version = "2.9.0",
    text = "Bastian's Book opens on a table set for you: the newest gold story and six wonders near you and at your level, a note from Bastian and a door to every chapter; tiles lift under the mouse.",
  },
  {
    id = "2.9.0:3",
    date = "2026-11-24",
    version = "2.9.0",
    text = "A wonder's page in Bastian's Book says how to get it: every source is a link with its zone, level and odds or price, and can be shown on the map or routed to; zones in the book are drawn whole, also where you have not been.",
  },
  {
    id = "2.9.0:4",
    date = "2026-11-24",
    version = "2.9.0",
    text = "The settings window's list of apps scrolls in a low window, a character's Bank and Mail tabs carry their names, and resizing the minimap buttons' window no longer raises an error.",
  },
  {
    id = "2.9.0:5",
    date = "2026-11-24",
    version = "2.9.0",
    text = "Bastian's Book: every shelf can be read as a list that says how to get each wonder and which ones you already have; Collections opens as one.",
  },
  {
    id = "2.9.0:6",
    date = "2026-11-24",
    version = "2.9.0",
    text = 'Bastian\'s Book: "Your record" is now "Your diary", a journal by the day with a line for every find, your progress per collection and zone, an album of your companions and mounts, and a dated stamp on what you have done.',
  },
  {
    id = "2.9.0:7",
    date = "2026-11-24",
    version = "2.9.0",
    text = "My quests and the quest log wear the suite's one look: Lock in the frame's head, the filters as chips in a band, the views as tabs, and a done quest's line names who takes it.",
  },
  {
    id = "2.9.0:8",
    date = "2026-11-24",
    version = "2.9.0",
    text = "The map's search and buttons stand in the window's head in the suite's one look; the map fills the window from edge to edge.",
  },
  {
    id = "2.9.0:9",
    date = "2026-11-24",
    version = "2.9.0",
    text = "The large numbers on stat tiles (a character's level, counts) are drawn in the text font, so 17 no longer reads as I7.",
  },
  {
    id = "2.9.0:10",
    date = "2026-11-24",
    version = "2.9.0",
    text = "The Notes window wears the suite's one look: New list, Import and Share in its head, the chosen list with Rename and Remove in a foot.",
  },
  {
    id = "2.9.0:11",
    date = "2026-11-24",
    version = "2.9.0",
    text = "Icons without a label (the map's layer icons, a window's options and close) show their name the moment the mouse is on them, even with button tips switched off.",
  },
  {
    id = "2.9.0:12",
    date = "2026-11-24",
    version = "2.9.0",
    text = "Bastian's Book: on the Atlas a rare is its round portrait, a moment after its zone is opened for the first time.",
  },
}
