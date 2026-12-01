"""The account's finds (map.md "The game's quest areas and the account's finds", owner, Forever
29.11.2026): every gathering node the account loots is kept with where and how often; the resource
layer draws those spawns larger with the count, and a find the data lacks as a pin of its own."""

from harness import WowRuntime

CORE, DATA, QUESTS, MAP = "Bastians_Core", "Bastians_Data", "Bastians_Quests", "Bastians_Map"
MOD = "Bastians:GetModule('Map')"
FINDS = f"{MOD}.Finds"
HERB = "GameObject-0-1-0-0-1731-0000000001"  # a node's GUID: the object id in the sixth field


def boot(wow: WowRuntime) -> WowRuntime:
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.run_frames(10)
    # the fixture world has no gathering node: object 1731 is one for these tests
    wow.execute(f"{FINDS}.IsNode = function(ref) return ref == 'object:1731' end")
    return wow


def loot(wow: WowRuntime, source: str = HERB, slots: int = 1, fishing: bool = False) -> None:
    flag = "true" if fishing else "false"
    wow.execute(
        f"Mock.loot = {{ fishing = {flag}, slots = {{}} }}; for i = 1, {slots} do Mock.loot.slots[i] = "
        f"{{ item = 2447, name = 'Peacebloom', quantity = 1, source = '{source}' }} end"
    )
    wow.fire("LOOT_OPENED")
    for i in range(slots, 0, -1):
        wow.fire("LOOT_SLOT_CLEARED", i)


def finds(wow: WowRuntime) -> list:
    return [(f.o, f.c, f.x, f.y, f.n) for f in wow.eval(f"{FINDS}.List()").values()]


def test_a_gathered_node_is_kept_where_the_character_stands_and_counted(wow: WowRuntime):
    boot(wow)
    loot(wow, slots=2)  # two slots of one node: one find
    assert finds(wow) == [(1731, 0, -60, 32, 1)]  # the mock player's place (Elwynn 42, 65)
    wow.advance(30)
    loot(wow)  # the same node tried again within a minute: still one
    assert finds(wow)[0][4] == 1
    wow.advance(600)  # respawned: counted there
    loot(wow)
    assert finds(wow)[0][4] == 2
    found = wow.eval(f"{FINDS}.List()[1]")
    assert found.l > found.f
    assert wow.eval(f"{MOD}.db.global.finds[1].o") == 1731  # account-wide
    assert wow.errors == []


def test_other_loot_fishing_and_instances_are_no_finds(wow: WowRuntime):
    boot(wow)
    loot(wow, source="GameObject-0-1-0-0-1734-0000000001")  # the Wanted Poster: not a node
    loot(wow, source="Creature-0-1-0-0-299-0000000001")  # a wolf
    loot(wow, fishing=True)  # the angler stands away from the pool
    wow.execute("Mock.playerMap = nil")  # an instance: no world position
    loot(wow)
    assert finds(wow) == []
    assert wow.eval(f"{FINDS}.stats.skipped") == 1
    assert wow.errors == []


def test_finds_merge_near_each_other_and_the_oldest_go_beyond_the_cap(wow: WowRuntime):
    boot(wow)
    wow.execute(
        f"""
        T = {{}}
        {FINDS}.Add(T, 1731, 0, 100, 100, 10)
        {FINDS}.Add(T, 1731, 0, 110, 100, 20)   -- 10 yards: the same spawn, the place the mean
        {FINDS}.Add(T, 1731, 0, 140, 100, 30)   -- 30 yards from the mean: another spawn
        {FINDS}.Add(T, 2040, 0, 105, 100, 40)   -- another object
        {FINDS}.Add(T, 1731, 1, 105, 100, 50)   -- another continent
        """
    )
    rows = [(f.o, f.c, f.x, f.y, f.n, f.l) for f in wow.eval("T").values()]
    assert rows == [
        (1731, 0, 105, 100, 2, 20),
        (1731, 0, 140, 100, 1, 30),
        (2040, 0, 105, 100, 1, 40),
        (1731, 1, 105, 100, 1, 50),
    ]
    wow.execute(f"{FINDS}.MAX = 4; {FINDS}.Add(T, 999, 0, 0, 0, 60)")
    assert [f.l for f in wow.eval("T").values()] == [30, 40, 50, 60]  # the oldest by last time went


def test_the_layer_marks_found_spawns_and_adds_the_ones_the_data_lacks(wow: WowRuntime):
    boot(wow)
    wow.execute(
        f"""
        P = {{
          {{ ref = "object:1731", wx = 10, wy = 10, lines = {{ "a spawn" }}, priority = 35 }},
          {{ ref = "object:1731", wx = 100, wy = 100, priority = 35 }},
        }}
        local F = {{
          {{ o = 1731, c = 0, x = 12, y = 9, n = 3, f = 1, l = GetServerTime() - 7200 }},
          {{ o = 999, c = 0, x = 50, y = 50, n = 1, f = 1, l = GetServerTime() }},
          {{ o = 1731, c = 1, x = 10, y = 10, n = 9, f = 1, l = 1 }},   -- another continent
          {{ o = 1731, c = 0, x = 900, y = 900, n = 9, f = 1, l = 1 }}, -- out of view
        }}
        R = {FINDS}.Merge(P, F, {{ continent = 0, x1 = -200, y1 = -200, x2 = 200, y2 = 200 }}, {{
          icon = function() return "icon" end,
          name = function(ref) return ref end,
          ago = function(at) return "AGO" end,
        }})
        """
    )
    pins = list(wow.eval("R").values())
    assert len(pins) == 3
    found, plain, own = pins
    assert found.size == 20 and found.priority == 56
    assert [line if isinstance(line, str) else line.text for line in found.lines.values()] == [
        "a spawn",
        "Gathered here by you: 3",
        "Last gathered AGO",
    ]
    assert plain.size is None and plain.priority == 35  # 127 yards from the find: not it
    assert (own.ref, own.wx, own.wy, own.size, own.label) == (
        "object:999",
        50,
        50,
        20,
        "object:999",
    )


def test_the_resource_layer_shows_the_accounts_finds(wow: WowRuntime):
    boot(wow)
    loot(wow)
    view = "{ continent = 0, x1 = -200, y1 = -200, x2 = 200, y2 = 200, level = 6 }"
    pins = list(wow.eval(f"Bastians:QueryLayer('map.nodes', {view})").values())
    mine = [p for p in pins if p.ref == "object:1731"]
    assert len(mine) == 1 and (mine[0].wx, mine[0].wy) == (-60, 32)
    lines = [line.text for line in mine[0].lines.values()]
    assert lines == ["Gathered here by you: 1", "Last gathered just now"]
    # not on the minimap: the game's tracking shows its live dots there
    minimap = (
        "{ continent = 0, x1 = -200, y1 = -200, x2 = 200, y2 = 200, level = 6, minimap = true }"
    )
    assert len(wow.eval(f"Bastians:QueryLayer('map.nodes', {minimap})")) == 0
    assert wow.errors == []


def test_disabling_the_map_stops_listening_to_the_loot(wow: WowRuntime):
    boot(wow)
    assert wow.eval("Bastians.Facts.IsListening('LOOT_SLOT_CLEARED')") is True
    wow.execute(f"{MOD}:Disable()")
    assert wow.eval("Bastians.Facts.IsListening('LOOT_SLOT_CLEARED')") is False
    wow.execute(f"{MOD}:Enable()")
    loot(wow)
    assert finds(wow)[0][4] == 1  # one watch again, not two
    assert wow.errors == []
