"""ForeverDB's API rows, as AHSync stored them (sources.md "ForeverDB API", data.md "ForeverDB's
API fills gaps" and "Raid status"): where players saw a quest's giver, its hand-in and a vendor
in Forever, and which raids Blizzard announced or opened.

The pipeline has no network and no key (CLAUDE.md section 6): AHSync fetches the API once a day
(`ahsync.collect.foreverdb_api`) and leaves `quests.json`, `vendors.json`, `dungeons.json` and
`endgame.json` in a folder this reader gets as `--foreverdb-api`. Only rows the API marks as seen
in WoW Forever are read: its Classic rows are CMaNGOS' places, which the build has from the dump
itself. Coordinates are map percent 0..100 on the row's uiMapID. Of the dungeons only ids, words,
dates and links are read, never `notAnnouncedReason` (its prose carries a watermark, sources.md).
"""

from __future__ import annotations

import datetime as dt
import json
import re
from dataclasses import dataclass, field
from pathlib import Path

SEEN = "seen in wow forever"  # the API's source label of a place players recorded
SIDES = {"alliance": "A", "horde": "H", "both": "AH", "neutral": "AH", "a": "A", "h": "H"}
KINDS = ("npc", "object")
# `raidStatus.status` as measured 26.11.2026 (`announced`, `unknown`) and documented (`open`)
RAID_WORDS = frozenset({"open", "announced", "unknown"})
ISO_DAY = re.compile(r"\d{4}-\d{2}-\d{2}")


@dataclass(frozen=True)
class QuestPlace:
    quest_id: int
    role: str  # "start" or "end"
    kind: str  # "npc" or "object"
    source_id: int  # the giver's or taker's id
    ui_map_id: int
    x_pct: float  # map percent 0..100
    y_pct: float


@dataclass(frozen=True)
class Vendor:
    id: int
    name: str | None
    title: str | None
    side: str | None  # "A", "H", "AH" or None
    ui_map_id: int
    x_pct: float
    y_pct: float


@dataclass(frozen=True)
class RaidState:
    """One instance of `/dungeons` (data.md "Raid status" RS2). `state` is what the record
    carries: open, announced (with `opens`), files (in the game files, not announced), or None
    (nothing to say: a dungeon Blizzard listed, a word or a date we cannot read)."""

    id: int  # the Map.db2 id, our dungeon record's id
    name: str | None
    kind: str | None  # dungeon | raid
    word: str | None  # `raidStatus.status` as ForeverDB wrote it
    state: str | None
    opens: str | None  # ISO date YYYY-MM-DD, only a date that reads as one
    source: str | None  # Blizzard's post the status rests on, when ForeverDB names one
    page: str | None  # ForeverDB's page of the instance


@dataclass(frozen=True)
class AnnouncedRaid:
    """A raid Blizzard announced that the client has no instance of (`/endgame`
    `announcedRaidsNotInClient`, data.md "Raid status" RS5)."""

    name: str
    opens: str | None
    source: str | None


@dataclass
class ApiRows:
    quest_places: list[QuestPlace] = field(default_factory=list)
    vendors: list[Vendor] = field(default_factory=list)
    raids: list[RaidState] = field(default_factory=list)  # every instance of `/dungeons`
    announced: list[AnnouncedRaid] = field(default_factory=list)
    build: str | None = None
    notes: list[str] = field(default_factory=list)


def _number(value: object) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value)


def _place(location: object) -> tuple[int, float, float] | None:
    """(uiMapID, x percent, y percent) of an API location that players saw, else None."""
    if not isinstance(location, dict):
        return None
    if str(location.get("source") or "").strip().lower() != SEEN:
        return None
    ui_map, x, y = location.get("uiMapId"), _number(location.get("x")), _number(location.get("y"))
    if not isinstance(ui_map, int) or isinstance(ui_map, bool) or ui_map <= 0:
        return None
    if x is None or y is None or not (0 <= x <= 100 and 0 <= y <= 100):
        return None
    return ui_map, x, y


def parse_quests(rows: object) -> list[QuestPlace]:
    out: list[QuestPlace] = []
    for row in rows if isinstance(rows, list) else []:
        if not isinstance(row, dict) or not isinstance(row.get("id"), int):
            continue
        for role, key in (("start", "starts"), ("end", "ends")):
            entry = row.get(key)
            if not isinstance(entry, dict) or entry.get("type") not in KINDS:
                continue
            place = _place(entry.get("location"))
            if place is None or not isinstance(entry.get("id"), int):
                continue
            out.append(QuestPlace(row["id"], role, entry["type"], entry["id"], *place))
    return sorted(out, key=lambda p: (p.quest_id, p.role))


def parse_vendors(rows: object) -> list[Vendor]:
    out: list[Vendor] = []
    for row in rows if isinstance(rows, list) else []:
        if not isinstance(row, dict) or not isinstance(row.get("id"), int):
            continue
        if row.get("seenInForever") is not True:
            continue
        ui_map, x, y = row.get("mapId"), _number(row.get("x")), _number(row.get("y"))
        if not isinstance(ui_map, int) or isinstance(ui_map, bool) or ui_map <= 0:
            continue
        if x is None or y is None or not (0 <= x <= 100 and 0 <= y <= 100):
            continue
        side = SIDES.get(str(row.get("side") or "").strip().lower())
        name = row.get("name") if isinstance(row.get("name"), str) else None
        title = row.get("title") if isinstance(row.get("title"), str) else None
        out.append(Vendor(row["id"], name, title, side, ui_map, x, y))
    return sorted(out, key=lambda v: v.id)


def _text(value: object) -> str | None:
    return value.strip() or None if isinstance(value, str) else None


def iso_day(value: object) -> str | None:
    """A date that reads YYYY-MM-DD and is one, else None (data.md "Raid status" RS2)."""
    if not isinstance(value, str) or not ISO_DAY.fullmatch(value):
        return None
    try:
        dt.date.fromisoformat(value)
    except ValueError:
        return None
    return value


def raid_state(announced: object, word: str | None, opens: str | None) -> str | None:
    """The table of data.md "Raid status" RS2: what a dungeon record's `status.state` is."""
    if word == "open":
        return "open"
    if word == "announced" and opens:
        return "announced"
    if announced is False and word in (None, "unknown"):
        return "files"
    return None  # a dungeon Blizzard listed, `announced` without a date, a word we do not know


def parse_dungeons(rows: object) -> tuple[list[RaidState], list[str]]:
    """Every instance of `/dungeons` with its state, and the notes: a word we do not know, a
    date that does not read as one."""
    out: list[RaidState] = []
    notes: list[str] = []
    for row in rows if isinstance(rows, list) else []:
        if not isinstance(row, dict) or not isinstance(row.get("id"), int):
            continue
        if isinstance(row["id"], bool):
            continue
        status = row.get("raidStatus") if isinstance(row.get("raidStatus"), dict) else {}
        word = _text(status.get("status"))
        word = word.lower() if word else None
        raw_opens = status.get("opens")
        opens = iso_day(raw_opens)
        name = _text(row.get("name"))
        where = f"ForeverDB API: dungeon {row['id']} {name or ''}".rstrip()
        if word is not None and word not in RAID_WORDS:
            notes.append(f"{where}: raid status {word!r} is a word the build does not know")
        if raw_opens is not None and opens is None:
            notes.append(f"{where}: opening date {raw_opens!r} is no YYYY-MM-DD date")
        out.append(
            RaidState(
                id=row["id"],
                name=name,
                kind=_text(row.get("kind")),
                word=word,
                state=raid_state(row.get("announced"), word, opens),
                opens=opens,
                source=_text(status.get("source")),
                page=_text(row.get("url")),
            )
        )
    return sorted(out, key=lambda r: r.id), notes


def parse_endgame(data: object) -> list[AnnouncedRaid]:
    """`/endgame`'s raids that Blizzard announced and the client lacks, by name."""
    rows = data.get("announcedRaidsNotInClient") if isinstance(data, dict) else None
    out: list[AnnouncedRaid] = []
    for row in rows if isinstance(rows, list) else []:
        name = _text(row.get("name")) if isinstance(row, dict) else None
        if name:
            out.append(AnnouncedRaid(name, iso_day(row.get("opens")), _text(row.get("source"))))
    return sorted(out, key=lambda r: r.name)


def _read(path: Path) -> object:
    return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else None


def read_api(folder: Path) -> ApiRows:
    """The folder's `quests.json`, `vendors.json`, `dungeons.json`, `endgame.json` and
    `meta.json`. A missing file is a note, a file that is no JSON an error (a half-written
    hand-over must not pass as "no rows")."""
    rows = ApiRows()
    quests, vendors = _read(folder / "quests.json"), _read(folder / "vendors.json")
    dungeons, endgame = _read(folder / "dungeons.json"), _read(folder / "endgame.json")
    for name, value in (
        ("quests.json", quests),
        ("vendors.json", vendors),
        ("dungeons.json", dungeons),
        ("endgame.json", endgame),
    ):
        if value is None:
            rows.notes.append(f"ForeverDB API: no {name} in {folder}")
    rows.quest_places = parse_quests(quests)
    rows.vendors = parse_vendors(vendors)
    rows.raids, raid_notes = parse_dungeons(dungeons)
    rows.notes.extend(raid_notes)
    rows.announced = parse_endgame(endgame)
    meta = _read(folder / "meta.json")
    if isinstance(meta, dict) and meta.get("build"):
        rows.build = str(meta["build"])
    return rows
