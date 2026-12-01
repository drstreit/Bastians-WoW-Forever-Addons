"""The developer probe's `/bprobe blob` (map.md "The game's quest areas and the account's finds",
): on the mock it must record, per quest of the log on the player's map,
what the game's QuestPOIFrame answers on a grid (the shape), at other sizes, hidden and undrawn, at
the player's place against C_Minimap.IsInsideQuestBlob, its tooltip indexes and lines; then a
screenshot. It runs once by itself after a login with such a quest. From every login it keeps the
minimap's tooltip under the real mouse (a line nobody knows only as its shape, never a name) and the
loot of objects and creatures. What the real client answers is for the client."""

from harness import WowRuntime

CORE, DATA, QUESTS, MAP = "Bastians_Core", "Bastians_Data", "Bastians_Quests", "Bastians_Map"
RESULT = "BastiansProbeDB.results.blob"
AREAS = """
Mock.waypoints[176] = { map = 1429, x = 0.42, y = 0.65 }
Mock.questBlobs[176] = { map = 1429, x = 0.42, y = 0.65, r = 0.1, tips = { 1 } }
Mock.insideQuestBlob[176] = true
"""


def boot(wow: WowRuntime, areas: bool = True) -> WowRuntime:
    wow.start(CORE, DATA, QUESTS, MAP)
    if areas:
        wow.execute(AREAS)
    wow.run_frames(5)
    wow.load_addon("Bastians_Probe")
    wow.fire("ADDON_LOADED", "Bastians_Probe")
    return wow


def finish(wow: WowRuntime) -> None:
    for _ in range(120):
        wow.advance(1 / 30)
        if wow.eval(f"{RESULT} and {RESULT}.runs[#{RESULT}.runs].done ~= nil"):
            return


def last_run(wow: WowRuntime):
    return wow.eval(f"{RESULT}.runs[#{RESULT}.runs]")


def test_the_probe_records_the_frames_answers_per_quest(wow: WowRuntime):
    boot(wow)
    shots = wow.eval("Mock.screenshots")
    wow.slash("/bprobe blob")
    finish(wow)
    run = last_run(wow)
    assert run.done is not None and run.reason == "by hand"
    assert run.map == 1429 and run.onMap == 1 and run.create.ok is True
    assert run.methods.UpdateMouseOverTooltip is True and run.methods.DrawBlob is True
    q = run.quests[1]
    assert q.questID == 176 and q.title == "The Fargodeep Mine"
    rows = list(q.grid.rows.values())
    assert len(rows) == 40 and all(len(r) == 40 for r in rows)
    assert q.grid.inside > 0 and q.grid.ids[176] == q.grid.inside
    assert "#" in rows[25]  # y 0.65: the circle's row
    assert q.cellAtPlayer == "#" and q.insideAPI.ret[1] is True
    assert q.atPlayer.ret[1] == 176
    assert q.sizes["4000"] == q.small and q.sizes["32000"] == q.small  # the mock ignores the size
    assert q.undrawn == 0  # the mock answers only what is drawn
    assert q.tips[1].index == 1 and q.tips[1].poiLine.ret[1] == "Explore the Fargodeep Mine"
    assert wow.eval("Mock.screenshots") == shots + 1
    # four new frames under it, each drawn in another order (01.12.2026): the screenshot shows
    # which order paints the areas into the frame; the mock's assumption is the third and fourth
    assert list(run.variants.values()) == [
        "drawn-sized",
        "sized-drawn",
        "sized-later",
        "clipped-later",
    ]
    sizes = [
        (v.frame.blobW, v.frame.blobH, v.frame.drawnBlobs[176])
        for v in wow.eval("BastiansProbeBlob.variants").values()
    ]
    assert sizes == [(0, 0, True), (0, 0, True), (141, 94, True), (141, 94, True)]
    assert wow.eval("BastiansProbeBlob.variants[4].holder.clips") is True
    assert wow.errors == []


def test_a_client_without_the_frame_type_is_recorded(wow: WowRuntime):
    boot(wow)
    wow.execute("Mock.noQuestPOIFrame = true")
    wow.slash("/bprobe blob")
    run = last_run(wow)
    assert run.create.ok is False and "QuestPOIFrame" in run.create.err
    assert run.done is not None
    assert wow.errors == []


def test_it_runs_once_by_itself_after_a_login_with_a_quest_on_the_map(wow: WowRuntime):
    boot(wow, areas=False)
    wow.fire("PLAYER_LOGIN")
    wow.advance(91)  # no quest on the map: it looks again a minute later
    assert wow.eval(f"{RESULT} == nil or #{RESULT}.runs == 0") is True
    wow.execute(AREAS)
    wow.advance(61)
    finish(wow)
    assert last_run(wow).reason == "login"
    assert wow.eval("BastiansProbeDB.sequences['blob-2'] ~= nil") is True
    wow.fire("PLAYER_LOGIN")  # the next login: the run key holds it
    wow.advance(200)
    assert wow.eval(f"#{RESULT}.runs") == 1
    assert wow.errors == []


def test_the_minimap_tooltip_is_kept_without_names_and_the_loot_by_kind(wow: WowRuntime):
    boot(wow)
    wow.fire("PLAYER_LOGIN")
    # the game's minimap tooltip as tooltip data: an objective of the log, and a name nobody knows
    wow.execute(
        "Mock.Tooltip(Enum.TooltipDataType.MinimapMouseover, nil, nil, "
        "{ { leftText = 'Explore the Fargodeep Mine' }, { leftText = 'Somebody' } })"
    )
    hover = wow.eval(f"{RESULT}.hovers[1]")
    assert hover.how == "data"
    assert hover.lines[1] == "Explore the Fargodeep Mine"
    assert hover.lines[2].shape == "Aaaaaaaa"  # only its shape
    assert hover.offset is not None and hover.size is not None
    # the tooltip shown over the minimap itself (the client's own way), half a second later
    wow.advance(1)
    wow.execute(
        'GameTooltip:Hide(); GameTooltip:SetOwner(Minimap, "ANCHOR_CURSOR"); GameTooltip:Show()'
    )
    assert wow.eval(f"{RESULT}.hovers[2].how") == "owner"
    wow.execute(
        """
        Mock.loot = { fishing = false, slots = {
          { item = 2447, name = "Peacebloom", quantity = 1, source = "GameObject-0-1-0-0-1617-0000000001" },
          { item = 4306, name = "Silk Cloth", quantity = 1, source = "Player-1-00000001" },
        } }
        """
    )
    wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 2366)
    wow.fire("LOOT_OPENED")
    loot = wow.eval(f"{RESULT}.loots[1]")
    assert loot.cast == 2366
    assert (loot.slots[1].kind, loot.slots[1].id, loot.slots[1].item) == ("GameObject", 1617, 2447)
    assert loot.slots[2].kind == "Player" and loot.slots[2].id is None
    assert wow.errors == []
