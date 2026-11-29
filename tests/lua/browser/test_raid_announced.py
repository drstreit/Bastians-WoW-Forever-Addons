"""The raids Blizzard announced that the client lacks (data.md "Raid status" RS5): the World pack's
`dungeon.announced` is a group at the end of the Dungeons list, a row per raid with its day and no
page, ForeverDB's credit under them; only while nothing narrows the list but Kind "Raid"."""

import re

from harness import WowRuntime
from pages import rail_click

CORE, DATA, BROWSER = "Bastians_Core", "Bastians_Data", "Bastians_Browser"
MOD = "Bastians:GetModule('Browser')"
BR = f"{MOD}.Browser"
ANNOUNCED = (
    "{ { 'Barrow Deeps (10-player)', '2026-12-09' }, { 'Hyjal Summit (20-player)', '2026-12-09' } }"
)


def strip(text: str | None) -> str:
    text = re.sub(r"\|T[^|]*\|t ?", "", text or "")
    return re.sub(r"\|c[0-9a-fA-F]{8}", "", text).replace("|r", "")


def boot(wow: WowRuntime, announced: str = ANNOUNCED) -> WowRuntime:
    wow.start(CORE, DATA, BROWSER)
    wow.run_frames(10)
    wow.advance(0.3)
    wow.execute('Bastians:GetService("data"):LoadPack("world")')
    wow.run_frames(5)
    # the fixture's pack has no API rows: the index as a night with ForeverDB's /endgame writes it
    wow.execute(
        f"""local svc = Bastians:GetService('data')
        local orig = svc.Index
        svc.Index = function(self, name, key)
          if name == 'dungeon.announced' then return {announced} end
          return orig(self, name, key)
        end"""
    )
    wow.execute(f"{BR}.OpenWindow()")
    rail_click(wow, "dungeons")
    wow.run_frames(10)
    return wow


def group(wow: WowRuntime):
    rows = list(wow.eval(f"{MOD}.tree.rows").values())
    found = [r for r in rows if r.id == "announced"]
    return found[0] if found else None


def show(wow: WowRuntime, lua: str) -> None:
    wow.execute(f"local e = {BR}.ListEntry() {lua} {BR}.ShowList(e)")
    wow.run_frames(5)


def test_the_dungeons_list_ends_with_the_raids_the_client_lacks(wow: WowRuntime):
    boot(wow)
    rows = list(wow.eval(f"{MOD}.tree.rows").values())
    g = group(wow)
    assert g is not None and rows[-1].id == "announced"  # after every dungeon of the list
    assert strip(g.text) == "Announced, not in the game yet  2"
    kids = list(g.children.values())
    assert [(k.text, k.value, k.ref) for k in kids[:2]] == [
        ("Barrow Deeps (10-player)", "9 Dec 2026", None),  # no page: the client has no instance
        ("Hyjal Summit (20-player)", "9 Dec 2026", None),
    ]
    assert strip(kids[2].text) == "Data from ForeverDB.net (https://foreverdb.net)"
    assert wow.errors == []


def test_a_narrowed_list_leaves_them_out_but_raids_keep_them(wow: WowRuntime):
    boot(wow)
    show(wow, "e.picks = { kind = 'Raid' }")
    assert group(wow) is not None  # these are raids too
    show(wow, "e.picks = { kind = 'Dungeon' }")
    assert group(wow) is None
    show(wow, "e.picks = {}")
    assert group(wow) is not None
    wow.execute(f"{BR}.FilterList('dead')")  # the search: their names are not in the list's text
    wow.run_frames(5)
    assert group(wow) is None
    assert wow.errors == []


def test_without_the_index_there_is_no_group(wow: WowRuntime):
    boot(wow, announced="{}")
    assert group(wow) is None
    assert wow.errors == []
