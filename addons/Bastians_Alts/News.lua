-- What's new of Bastian's Alts (ADR 0021): one entry per release note, newest first.
local _, ns = ...

-- { id, date = "YYYY-MM-DD", version, text }; written by tools/suite_release.py from the
-- Release-note trailers of the commits (ADR 0020), kept by hand where a sentence needs it.
ns.NEWS = {
  {
    id = "2.10.0:1",
    date = "2026-11-28",
    version = "2.10.0",
    text = "Bastian's Alts shows each character's real money again and no longer lists a character twice.",
  },
  {
    id = "2.9.0:1",
    date = "2026-11-24",
    version = "2.9.0",
    text = "The Characters window wears the suite's one look: its views as tabs in the head, your characters as chips in a band beside the search.",
  },
  {
    id = "2.2.0:1",
    date = "2026-11-11",
    version = "2.2.0",
    text = "A reload or a logout at the mailbox no longer raises an error in Alts.",
  },
  {
    id = "2.1.0:1",
    date = "2026-11-09",
    version = "2.1.0",
    text = 'A "Trainer" view lists the spells your class trainers teach you now, with cost and the nearest trainer.',
  },
  {
    id = "2.1.0:2",
    date = "2026-11-09",
    version = "2.1.0",
    text = "Your character's page names the gold to save for: the next training, riding and a mount.",
  },
  {
    id = "2.1.0:3",
    date = "2026-11-09",
    version = "2.1.0",
    text = "A dungeon's page lists your characters' runs and lockouts.",
  },
  {
    id = "2.1.0:4",
    date = "2026-11-09",
    version = "2.1.0",
    text = "Alts can forget a character you deleted, and its filter now finds class, race, place and every item held.",
  },
  {
    id = "1.2.0:12",
    date = "2026-10-31",
    version = "1.2.0",
    text = "New app Bastian's Alts: every character's bags, bank, mail and equipment in the Browser and on item tooltips, searchable, and ask another character for an item; its next mailbox visit fills the mail.",
  },
}
