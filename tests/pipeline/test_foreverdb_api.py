"""ForeverDB's API rows in the build (sources/foreverdb_api.py, canon.merge_fdb_api; data.md
"ForeverDB's API fills gaps"): only what players saw, only where nothing else has a value."""

import json
from pathlib import Path

import pytest

from bastians_build.build import render_raid_status
from bastians_build.canon import Sources, merge_fdb_api, merge_fdb_raid_status
from bastians_build.model import World
from bastians_build.sources import foreverdb_api as api

SEEN = "seen in WoW Forever"
CLASSIC = "Classic data (CMaNGOS)"


def end(kind: str, source_id: int, place: tuple | None, source: str = SEEN) -> dict:
    location = None
    if place:
        location = {"uiMapId": place[0], "x": place[1], "y": place[2], "source": source}
    return {"type": kind, "id": source_id, "location": location, "source": source}


QUESTS = [
    {
        "id": 2,
        "starts": end("item", 16305, None, CLASSIC),
        "ends": end("npc", 12696, (1440, 73.8, 61.5)),
    },
    {
        "id": 5,
        "starts": end("npc", 261, (1429, 48.2, 42.9)),
        "ends": end("object", 31, (1429, 10, 20)),
    },
    {"id": 7, "starts": end("npc", 300, (1429, 30.0, 30.0), CLASSIC), "ends": None},
    {"id": 8, "starts": end("npc", 301, (1429, 130.0, 30.0)), "ends": end("npc", 302, (0, 1, 1))},
    {"id": "x"},
    "not a row",
]  # fmt: skip
VENDORS = [
    {"id": 54, "name": "Corina Steele", "title": "Weaponsmith", "side": "Alliance",
     "mapId": 1429, "x": 41.6, "y": 65.8, "seenInForever": True},
    {"id": 55, "name": "Old Hand", "side": "Horde", "mapId": 1411, "x": 1, "y": 2,
     "seenInForever": False},
    {"id": 56, "name": "No Place", "side": "Alliance", "mapId": 1429, "x": None, "y": 2,
     "seenInForever": True},
]  # fmt: skip


def test_only_places_players_saw_are_read():
    places = api.parse_quests(QUESTS)
    assert places == [
        api.QuestPlace(2, "end", "npc", 12696, 1440, 73.8, 61.5),
        api.QuestPlace(5, "end", "object", 31, 1429, 10.0, 20.0),
        api.QuestPlace(5, "start", "npc", 261, 1429, 48.2, 42.9),
    ]  # no item giver, no Classic place, no point off the map, no map 0
    assert api.parse_vendors(VENDORS) == [
        api.Vendor(54, "Corina Steele", "Weaponsmith", "A", 1429, 41.6, 65.8)
    ]
    assert api.parse_quests({"data": []}) == [] and api.parse_vendors(None) == []


def test_the_folder_is_read_and_a_missing_file_is_a_note(tmp_path: Path):
    (tmp_path / "quests.json").write_text(json.dumps(QUESTS), encoding="utf-8")
    (tmp_path / "meta.json").write_text('{"build": "1.60.1.70862"}', encoding="utf-8")
    rows = api.read_api(tmp_path)
    assert len(rows.quest_places) == 3 and rows.vendors == [] and rows.build == "1.60.1.70862"
    assert rows.notes == [
        f"ForeverDB API: no {name} in {tmp_path}"
        for name in ("vendors.json", "dungeons.json", "endgame.json")
    ]
    assert rows.raids == [] and rows.announced == []
    (tmp_path / "vendors.json").write_text("{half", encoding="utf-8")
    with pytest.raises(ValueError):
        api.read_api(tmp_path)  # a half-written hand-over is an error, not "no rows"


def world() -> World:
    w = World(client="forever")
    w.add("quest", 2, {"name": "Sharptalon's Claw", "endPlaces": [[1440, 0.1, 0.1, "eq"]]})
    w.add("quest", 5, {"name": "Open", "starts": ["npc:999"]})
    w.add("npc", 261, {"name": "Guard Thomas"})
    w.add("npc", 12696, {"name": "Senani", "spawns": [[1440, 0.7, 0.6, "classic"]]})
    w.add("object", 31, {"name": "Old Lion Statue"})
    w.add("npc", 54, {"name": "Corina Steele", "flags": ["vendor"]})
    return w


def test_the_api_fills_gaps_and_changes_nothing_that_has_a_value():
    w = world()
    s = Sources(client="forever")
    s.fdb_api = api.ApiRows(
        quest_places=[
            *api.parse_quests(QUESTS),
            api.QuestPlace(404, "start", "npc", 1, 1429, 1.0, 1.0),  # no such quest
        ],
        vendors=[
            *api.parse_vendors(VENDORS),
            api.Vendor(900, "Mira Newstall", "Trade Goods", "A", 1453, 50.0, 50.0),
            api.Vendor(901, "Mar\u00eda Nueva", None, "H", 1454, 50.0, 50.0),  # localized: out
            api.Vendor(902, None, None, None, 1454, 50.0, 50.0),  # no name: left out
        ],
        build="1.60.1.70862",
    )
    merge_fdb_api(w, s)
    q2, q5 = w.get("quest", 2), w.get("quest", 5)
    assert q2["endPlaces"] == [[1440, 0.1, 0.1, "eq"]]  # named already: kept
    assert q2["ends"] == ["npc:12696"]  # the taker was unknown: named
    assert q5["startPlaces"] == [[1429, 0.482, 0.429, "fdb"]]
    assert q5["endPlaces"] == [[1429, 0.1, 0.2, "fdb"]]
    assert q5["starts"] == ["npc:999"] and q5["ends"] == ["object:31"]
    assert w.get("npc", 261)["spawns"] == [[1429, 0.482, 0.429, "fdb"]]  # a giver without a place
    assert w.get("npc", 12696)["spawns"] == [[1440, 0.7, 0.6, "classic"]]  # had one: kept
    assert w.get("object", 31)["spawns"] == [[1429, 0.1, 0.2, "fdb"]]
    assert w.get("npc", 54)["spawns"] == [[1429, 0.416, 0.658, "fdb"]]
    assert w.get("npc", 900) == {
        "name": "Mira Newstall",
        "subname": "Trade Goods",
        "faction": "A",
        "flags": ["vendor"],
        "spawns": [[1453, 0.5, 0.5, "fdb"]],
        "src": "forever",
    }
    assert w.get("npc", 901) is None and w.get("npc", 902) is None and w.get("quest", 404) is None
    assert w.notes == [
        "ForeverDB API (build 1.60.1.70862): 4 seen quest places and 4 seen vendors read; "
        "filled 1 quest starts, 1 hand-ins, 2 givers' places, 1 vendors' places, "
        "1 vendors no other source had"
    ]


def test_without_the_api_rows_nothing_changes():
    w = world()
    w.add("dungeon", 249, {"name": "Onyxia's Lair", "kind": "raid"})
    before = json.dumps(w.records, sort_keys=True)
    merge_fdb_api(w, Sources(client="forever"))
    merge_fdb_raid_status(w, Sources(client="forever"))
    assert json.dumps(w.records, sort_keys=True) == before and w.notes == []
    assert w.raid_status == [] and render_raid_status(w) == []


# The raid status (data.md "Raid status" RS2): rows as `/dungeons` gave them on 26.11.2026,
# shortened; the reason's prose carries ForeverDB's watermark (zero-width characters)
POST = "https://us.forums.blizzard.com/en/wow/t/world-of-warcraft-forever-raid-overview/2387820/1"
MARK = "⁣​‌⁣"


def instance(i: int, name: str, kind: str, announced: bool, status: dict | None) -> dict:
    return {
        "id": i,
        "name": name,
        "kind": kind,
        "announced": announced,
        "raidStatus": status,
        "status": "classic",  # where ForeverDB's row comes from, not whether it is open
        "notAnnouncedReason": None if announced else f"Not listed{MARK} by Blizzard.",
        "url": f"https://foreverdb.net/dungeon/{i}",
    }


DUNGEONS = [
    instance(249, "Onyxia's Lair", "raid", True,
             {"status": "announced", "opens": "2026-12-09", "source": POST}),
    instance(409, "Molten Core", "raid", False,
             {"status": "unknown", "opens": None, "source": None}),
    instance(36, "The Deadmines", "dungeon", True, None),
    instance(3109, "Manor Mistmantle", "dungeon", False, None),
    instance(531, "Ahn'Qiraj Temple", "raid", True,
             {"status": "open", "opens": "2026-09-31", "source": POST}),  # no such day
    instance(533, "Naxxramas", "raid", False,
             {"status": "soon", "opens": None, "source": POST}),  # a word we do not know
    instance(309, "Zul'Gurub", "raid", True,
             {"status": "announced", "opens": "09.12.2026", "source": POST}),
    instance(469, "Blackwing Lair", "raid", True,
             {"status": "announced", "opens": None, "source": None}),
    {"id": True, "name": "not an id"},
    "not a row",
]  # fmt: skip
ENDGAME = {
    "announcedRaidsNotInClient": [
        {"name": "Hyjal Summit (20-player)", "status": "announced", "opens": "2026-12-09",
         "source": POST},
        {"name": "Barrow Deeps (10-player)", "status": "announced", "opens": "2026-12-09",
         "source": POST},
        {"name": "", "opens": "2026-12-09"},
    ],
    "raidsChecked": "2026-11-19",
}  # fmt: skip


def test_the_raid_status_follows_the_table():
    raids, notes = api.parse_dungeons(DUNGEONS)
    by_id = {r.id: (r.state, r.opens) for r in raids}
    assert by_id == {
        36: (None, None),  # a dungeon Blizzard listed: nothing to say
        249: ("announced", "2026-12-09"),
        309: (None, None),  # announced, but the date is no date
        409: ("files", None),
        469: (None, None),  # announced without a date
        531: ("open", None),  # open, the date is no day
        533: (None, None),  # a word we do not know
        3109: ("files", None),  # a dungeon in the files, not announced
    }
    assert notes == [
        "ForeverDB API: dungeon 531 Ahn'Qiraj Temple: opening date '2026-09-31' is no "
        "YYYY-MM-DD date",
        "ForeverDB API: dungeon 533 Naxxramas: raid status 'soon' is a word the build does not "
        "know",
        "ForeverDB API: dungeon 309 Zul'Gurub: opening date '09.12.2026' is no YYYY-MM-DD date",
    ]
    assert api.parse_dungeons({"data": []}) == ([], [])
    assert [a.name for a in api.parse_endgame(ENDGAME)] == [
        "Barrow Deeps (10-player)",
        "Hyjal Summit (20-player)",
    ]
    assert api.parse_endgame(None) == [] and api.parse_endgame({"x": 1}) == []


def raid_world() -> World:
    w = World(client="forever")
    for i, name, kind in (
        (249, "Onyxia's Lair", "raid"),
        (409, "Molten Core", "raid"),
        (36, "The Deadmines", "dungeon"),
        (531, "Ahn'Qiraj Temple", "raid"),
    ):
        w.add("dungeon", i, {"name": name, "kind": kind, "src": "forever"})
    return w  # fmt: skip


def test_the_records_get_the_status_and_never_the_prose(tmp_path: Path):
    (tmp_path / "dungeons.json").write_text(json.dumps(DUNGEONS), encoding="utf-8")
    (tmp_path / "endgame.json").write_text(json.dumps(ENDGAME), encoding="utf-8")
    rows = api.read_api(tmp_path)
    s = Sources(client="forever")
    s.fdb_api = rows
    w = raid_world()
    merge_fdb_raid_status(w, s)
    assert w.get("dungeon", 249)["status"] == {"state": "announced", "opens": "2026-12-09"}
    assert w.get("dungeon", 409)["status"] == {"state": "files"}
    assert w.get("dungeon", 531)["status"] == {"state": "open"}
    assert "status" not in w.get("dungeon", 36)  # the Deadmines: four tiles as before
    text = json.dumps(w.records, ensure_ascii=False)
    assert "Not listed" not in text and not any(c in text for c in MARK)
    assert w.notes == [
        "ForeverDB API raid status: 8 instances read; 1 open, 1 announced with a date, "
        "1 in the game files only; 1 without a dungeon record here: 3109"
    ]
    # the build report: every raid with its links, the raids the client lacks last
    report = "\n".join(render_raid_status(w))
    assert "| Onyxia's Lair | 249 | announced | announced | 2026-12-09 | " + POST in report
    molten = "| Molten Core | 409 | unknown | files | - | - | https://foreverdb.net/dungeon/409 |"
    assert molten in report
    assert "| Naxxramas | 533 | soon | no field |" in report
    assert "The Deadmines" not in report and "Manor Mistmantle" not in report  # no raids
    assert report.index("| Zul'Gurub |") < report.index("| Barrow Deeps (10-player) | - |")
    assert "| Hyjal Summit (20-player) | - | announced | no field | 2026-12-09 |" in report
    assert "Not listed" not in report and not any(c in report for c in MARK)


def test_the_world_pack_lists_the_raids_the_client_lacks(tmp_path: Path):
    # RS5: `dungeon.announced` = {1: [name, opens], ...} by name; empty without the API's rows
    from bastians_build.derive import build_index

    (tmp_path / "dungeons.json").write_text(json.dumps(DUNGEONS), encoding="utf-8")
    (tmp_path / "endgame.json").write_text(json.dumps(ENDGAME), encoding="utf-8")
    s = Sources(client="forever")
    s.fdb_api = api.read_api(tmp_path)
    w = raid_world()
    merge_fdb_raid_status(w, s)
    assert build_index(w, "dungeon.announced") == {
        1: ["Barrow Deeps (10-player)", "2026-12-09"],
        2: ["Hyjal Summit (20-player)", "2026-12-09"],
    }
    assert build_index(raid_world(), "dungeon.announced") == {}
