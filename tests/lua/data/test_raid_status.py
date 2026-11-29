"""The raid status on the dungeon page and its tile (data.md "Raid status" RS3): the fixture World
pack's Onyxia's Lair is announced for 09.12.2026, Molten Core only in the game files, the
Deadmines has no status; the server's day decides between "Opens" and "Announced", the figure is
the date without its year (the year is the note), and every tooltip says the whole words and ends
with ForeverDB's credit."""

import calendar

import pytest
from harness import WowRuntime

CORE, DATA = "Bastians_Core", "Bastians_Data"
CREDIT = "Data from ForeverDB.net (https://foreverdb.net)"


def server_day(wow: WowRuntime, day: str) -> None:
    """The realm's clock at noon UTC of `day` (YYYY-MM-DD)."""
    y, m, d = (int(p) for p in day.split("-"))
    wow.execute(f"GetServerTime = function() return {calendar.timegm((y, m, d, 12, 0, 0))} end")


def boot(wow: WowRuntime, day: str = "2026-12-08", locale: str | None = None) -> WowRuntime:
    if locale:
        wow.execute(f"Mock.locale = '{locale}'")
    wow.start(CORE, DATA)
    server_day(wow, day)
    wow.run_frames(10)
    wow.execute('Bastians:GetService("data"):LoadPack("world")')
    wow.run_frames(5)
    return wow


def facts(wow: WowRuntime, ref: str) -> list:
    page = {s.id: s for s in wow.eval(f"Bastians:GetDetailSections('{ref}')").values()}
    return list(page["data.dungeonfacts"].rows.values())


def status_tile(wow: WowRuntime, ref: str) -> tuple | None:
    """(label, figure, note) of the status tile, or None."""
    rows = [r for r in facts(wow, ref) if r.raid]
    assert len(rows) <= 1
    return (rows[0].text, rows[0].value, rows[0].note) if rows else None


def tip(wow: WowRuntime, ref: str) -> tuple:
    wow.execute(
        f"""for _, s in ipairs(Bastians:GetDetailSections('{ref}')) do
          if s.id == 'data.dungeonfacts' then
            for _, r in ipairs(s.rows) do
              if r.raid then _G.T1, _G.T2 = r.tip() end
            end
          end
        end"""
    )
    return wow.eval("T1"), wow.eval("T2")


def tile(wow: WowRuntime, ref: str):
    return wow.eval(f"Bastians:Entity('{ref}'):Facet('tile')")


def test_onyxia_opens_on_its_day_and_is_announced_from_it(wow: WowRuntime):
    boot(wow, "2026-12-08")
    assert [r.text for r in facts(wow, "dungeon:249")] == [
        "Level", "Bosses", "Players", "Floors", "Opens",
    ]  # fmt: skip
    assert status_tile(wow, "dungeon:249") == ("Opens", "9 Dec", "2026")
    assert tip(wow, "dungeon:249") == (
        "Opens 9 Dec 2026",
        "Blizzard announced it for WoW Forever, opening on 9 Dec 2026.\n" + CREDIT,
    )
    # on the day and after it: announced, never "open" before ForeverDB says so
    for day in ("2026-12-09", "2026-12-10"):
        server_day(wow, day)
        assert status_tile(wow, "dungeon:249") == ("Announced", "9 Dec", "2026")
        assert tip(wow, "dungeon:249")[0] == "Announced for 9 Dec 2026"
    assert wow.errors == []


def test_molten_core_is_not_announced_and_the_deadmines_says_nothing(wow: WowRuntime):
    boot(wow)
    assert status_tile(wow, "dungeon:409") == ("Announced", "No", None)
    assert tip(wow, "dungeon:409") == (
        "Not announced",
        "In the game files, but Blizzard has not announced it for WoW Forever.\n" + CREDIT,
    )
    # a record without the field (the Deadmines, a pack of before): four facts as before
    assert [r.text for r in facts(wow, "dungeon:36")] == ["Level", "Bosses", "Players", "Floors"]
    assert status_tile(wow, "dungeon:36") is None
    assert wow.errors == []


def test_the_tile_says_the_state_where_the_countdown_stood(wow: WowRuntime):
    boot(wow)
    ony, molten, deadmines = (tile(wow, f"dungeon:{i}") for i in (249, 409, 36))
    assert ony.note == "opens 9 Dec" and not ony.badge.countdown
    assert molten.note == "not announced" and not molten.badge.countdown
    assert deadmines.note is None and deadmines.badge.countdown is True  # "in 4 levels" stays
    assert wow.errors == []


@pytest.mark.parametrize(
    ("status", "today", "expected"),
    [
        ("{ state = 'open' }", "2026-12-10", ("Status", "Open", None, "Open", None)),
        ("{ state = 'open', opens = '2026-12-09' }", None, ("Status", "Open", None, "Open", None)),
        ("{ state = 'announced', opens = '2026-12-09' }", "2026-12-01",
         ("Opens", "9 Dec", "2026", "Opens 9 Dec 2026", "opens 9 Dec")),
        ("{ state = 'announced', opens = '2026-12-09' }", None,  # no day known: announced
         ("Announced", "9 Dec", "2026", "Announced for 9 Dec 2026", "announced for 9 Dec")),
        ("{ state = 'files' }", "2026-12-01",
         ("Announced", "No", None, "Not announced", "not announced")),
    ],
)  # fmt: skip
def test_the_raid_state_is_a_pure_function(wow: WowRuntime, status, today, expected):
    boot(wow)
    day = f"'{today}'" if today else "nil"
    wow.execute(f"_G.R = Bastians.Data.RaidState({status}, {day})")
    r = wow.eval("R")
    assert (r.label, r.value, r.note, r.title, r.short) == expected
    assert r.text
    assert wow.errors == []


@pytest.mark.parametrize(
    "status",
    [
        "{ state = 'announced' }",  # announced without a date
        "{ state = 'announced', opens = '2026-02-30' }",  # no such day
        "{ state = 'announced', opens = '09.12.2026' }",
        "{ state = 'later' }",  # a word we do not know
        "{}",
        "nil",
        "'announced'",
    ],
)
def test_what_the_suite_cannot_read_shows_nothing(wow: WowRuntime, status):
    boot(wow)
    assert wow.eval(f"Bastians.Data.RaidState({status}, '2026-12-01') == nil") is True


def test_the_german_client_reads_the_month_as_a_word(wow: WowRuntime):
    boot(wow, "2026-12-08", locale="deDE")
    assert status_tile(wow, "dungeon:249") == ("Öffnet", "9. Dez.", "2026")
    assert tip(wow, "dungeon:249")[0] == "Öffnet am 9. Dez. 2026"
    assert tile(wow, "dungeon:249").note == "öffnet am 9. Dez."
    assert status_tile(wow, "dungeon:409") == ("Geplant", "Nein", None)
    assert tip(wow, "dungeon:409")[1].endswith("Daten von ForeverDB.net (https://foreverdb.net)")
    assert wow.errors == []
