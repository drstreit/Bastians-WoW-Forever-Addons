"""The game's quest areas on Bastian's minimap (map.md "Quest info on the minimap"; owner, Forever
01.12.2026: "quest zones should be a layer there"): on our styles in the square view the layer
"Quest info" draws them with frames of our own on the minimap's camera, at any zoom, with the hover
card and the click of the map; the game's own are switched off there so nothing shows twice; the
round view and the game's style keep the game's own."""

from harness import WowRuntime

CORE, DATA, QUESTS, MAP = "Bastians_Core", "Bastians_Data", "Bastians_Quests", "Bastians_Map"
MOD = "Bastians:GetModule('Map')"
MINI = f"{MOD}.Mini"
QA = f"{MOD}.QuestAreas"
VIEW = f"{QA}.views.mini"
PINS = f"{MOD}.Pins"

# quest 176 of the mock's log is open; it stands on Elwynn (1429, +-200 yards around the origin)
AREAS = """
Mock.waypoints[176] = { map = 1429, x = 0.5, y = 0.5 }
Mock.questBlobs[176] = { map = 1429, x = 0.5, y = 0.5, r = 0.1, tips = { 1 } }
"""


def setting(wow: WowRuntime, key: str, value: str) -> None:
    wow.execute(
        f"{MOD}.db.profile.{key} = {value}; "
        f"Bastians:Fire('BASTIANS_SETTING_CHANGED', {MOD}.name, '{key}', {value})"
    )


def boot(wow: WowRuntime, shape: str = "SQUARE", style: str = "physical") -> WowRuntime:
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.execute(AREAS)
    wow.execute("Mock.GroundSwitch(false)")  # our own zoom and drag (no dots layer)
    wow.execute("Mock.playerMapPos = { x = 0.5, y = 0.5 }")  # the player on the zone's middle
    wow.execute(f"{MOD}.db.profile.miniWarned = true; {MOD}.db.profile.miniShape = '{shape}'")
    wow.fire("PLAYER_ENTERING_WORLD")
    wow.run_frames(5)
    if style != "game":
        wow.execute(f"{MINI}.SetStyle('{style}')")
    look_at_the_zone(wow)
    return wow


def look_at_the_zone(wow: WowRuntime, level: float = 4) -> None:
    """The view at a level, following the player on the zone's middle; a frame later the areas
    are drawn."""
    wow.execute(f"{MINI}.Camera().level = {level}; {MINI}.Render()")
    wow.run_frames(1)


def frame(wow: WowRuntime, ui: int = 1429):
    return wow.eval(f"{VIEW}.frames[{ui}]")


def test_the_square_view_of_our_styles_draws_the_areas_with_our_frames(wow: WowRuntime):
    boot(wow)
    assert wow.eval(f"({QA}.MiniShows())") is True
    f = frame(wow)
    assert f is not None and f.IsShown(f) is True
    assert wow.eval(f"{VIEW}.frames[1429].drawnBlobs[176]") is True
    # on the minimap's clip, over its tiles and under the dots layer and the pins
    assert wow.eval(f"{VIEW}.host:GetParent() == {MINI}.clip") is True
    clip = wow.eval(f"{MINI}.clip:GetFrameLevel()")
    view = wow.eval(f"{MINI}.view:GetFrameLevel()")
    assert wow.eval(f"{VIEW}.host:GetFrameLevel()") == clip + 1
    assert clip + 1 < view + wow.eval(f"{MINI}.DOTS_LEVEL")
    # level 4 = half a pixel per yard: the 400-yard zone is 200 px, around the view's middle
    assert (f.GetWidth(f), f.GetHeight(f)) == (200, 200)
    assert (f.blobW, f.blobH) == (200, 200)  # drawn at that size, a frame after it was placed
    half = wow.eval(f"{MINI}.Size()") / 2
    point = f.GetPoint(f)
    assert (point[3], point[4]) == (half - 100, -(half - 100))
    assert wow.eval(f"{VIEW}.stats.zones") == 1 and wow.eval(f"{VIEW}.stats.paints") == 1
    # the map's own view is untouched: its window is closed
    assert wow.eval(f"next({QA}.frames)") is None
    assert wow.errors == []


def test_the_games_own_areas_go_where_ours_draw(wow: WowRuntime):
    boot(wow)
    areas = wow.eval("Minimap.blobAreas")
    assert (areas.Inside, areas.Outside) == (0, 0)
    assert wow.eval(f"{MINI}.stats.gameAreas") == 2 and wow.eval(f"{MINI}.areasHidden") is True
    # the layer off: ours go, the game's stay off (the layer's switch holds for all of them)
    wow.execute(f"{PINS}.SetLayerOn('map.questinfo', false)")
    assert frame(wow) is None and wow.eval(f"({QA}.MiniShows())") is False
    assert wow.eval("Minimap.blobAreas.Inside") == 0
    wow.execute(f"{PINS}.SetLayerOn('map.questinfo', true)")
    assert frame(wow) is not None
    # back to the game's style: ours go; the game's have no known value to come back to, a line
    # says once that the next /reload brings them
    said = "come back with the next /reload"
    assert not [line for line in wow.eval("Mock.chat").values() if said in line]
    wow.execute(f"{MINI}.SetStyle('game')")
    assert frame(wow) is None
    assert wow.eval("Minimap.blobAreas.Inside") == 0  # never a guessed value
    assert len([line for line in wow.eval("Mock.chat").values() if said in line]) == 1
    wow.execute(f"{MINI}.SetStyle('physical'); {MINI}.SetStyle('game')")
    assert len([line for line in wow.eval("Mock.chat").values() if said in line]) == 1
    assert wow.errors == []


def test_the_round_view_and_the_games_style_keep_the_games_own(wow: WowRuntime):
    boot(wow, shape="ROUND")
    assert frame(wow) is None
    assert tuple(wow.eval(f"{{ {QA}.MiniShows() }}").values()) == (False, "round")
    assert wow.eval("next(Minimap.blobAreas)") is None  # the game's areas are not touched
    assert "square shape" in wow.eval(f"{QA}.MiniNote()")
    # squared: ours come, the note goes
    setting(wow, "miniShape", "'SQUARE'")
    wow.run_frames(1)
    assert frame(wow) is not None and wow.eval(f"{QA}.MiniNote()") is None
    assert wow.errors == []


def test_the_games_style_draws_none_of_ours(wow: WowRuntime):
    boot(wow, style="game")
    assert frame(wow) is None
    assert tuple(wow.eval(f"{{ {QA}.MiniShows() }}").values()) == (False, "game")
    assert wow.eval("next(Minimap.blobAreas)") is None
    assert wow.errors == []


def test_a_zoom_draws_again_and_a_move_does_not(wow: WowRuntime):
    boot(wow)
    f = frame(wow)
    calls = wow.eval("Mock.blobCalls")
    # a walk: the frame moves with the view, nothing is drawn again
    wow.execute(f"Mock.playerMapPos.x = 0.55; {MINI}.Render()")
    assert f.GetPoint(f)[3] != wow.eval(f"{MINI}.Size()") / 2 - 100
    wow.run_frames(2)
    assert wow.eval("Mock.blobCalls") == calls
    # a zoom step: twice the size, drawn once more a frame later
    look_at_the_zone(wow, level=5)
    assert (f.GetWidth(f), f.GetHeight(f)) == (400, 400)
    assert (f.blobW, f.blobH) == (400, 400)
    assert wow.eval("Mock.blobCalls") == calls + 1
    wow.execute(f"{MINI}.Render()")
    wow.run_frames(3)
    assert wow.eval("Mock.blobCalls") == calls + 1
    assert wow.eval(f"{VIEW}.host:GetScript('OnUpdate')") is None  # nothing ticks afterwards
    assert wow.errors == []


def test_the_hover_and_the_click_of_the_map(wow: WowRuntime):
    boot(wow)
    half = wow.eval(f"{MINI}.Size()") / 2
    # the look under the mouse runs only while the minimap has areas
    wow.execute(
        f"""
        local clip = {MINI}.clip
        Mock.mouseOverFrame = clip
        local s = clip:GetEffectiveScale()
        Mock.cursorX, Mock.cursorY = (clip:GetLeft() + {half}) * s, (clip:GetTop() - {half}) * s
        """
    )
    wow.advance(0.25)
    assert wow.eval(f"GameTooltip:GetOwner() == {VIEW}.host") is True
    lines = [line.left for line in wow.eval("GameTooltip.lines").values()]
    assert lines[0] == "The Fargodeep Mine"
    assert wow.eval(f"{VIEW}.stats.answers") == 1
    # a left click that was no drag opens the quest
    wow.execute(f"{MINI}.clip:GetScript('OnMouseDown')({MINI}.clip, 'LeftButton')")
    wow.execute(f"{MINI}.clip:GetScript('OnMouseUp')({MINI}.clip, 'LeftButton')")
    assert wow.eval("Bastians:Focused()") == "quest:176"
    # the layer off: no areas, no look under the mouse
    wow.execute("GameTooltip:Hide()")
    answers = wow.eval(f"{VIEW}.stats.answers")
    wow.execute(f"{PINS}.SetLayerOn('map.questinfo', false)")
    wow.advance(1)
    assert wow.eval(f"{VIEW}.stats.answers") == answers
    assert wow.errors == []


def test_the_strength_is_a_setting_for_both_views(wow: WowRuntime):
    boot(wow)
    # 60 percent of the game's own by default
    assert wow.eval(f"{VIEW}.frames[1429].blobLook.SetFillAlpha") == 77
    assert wow.eval(f"{VIEW}.frames[1429].blobLook.SetBorderAlpha") == 115
    calls = wow.eval("Mock.blobCalls")
    setting(wow, "questAreaStrength", "100")
    assert wow.eval(f"{VIEW}.frames[1429].blobLook.SetFillAlpha") == 128
    assert wow.eval(f"{VIEW}.frames[1429].blobLook.SetBorderAlpha") == 192
    wow.run_frames(1)
    assert wow.eval("Mock.blobCalls") == calls + 1  # drawn again with the new strength
    page = [o.key for o in wow.eval(f"{MOD}.options").values() if o.key]
    assert "questAreaStrength" in page
    assert wow.errors == []


def test_a_fight_holds_the_games_areas_until_it_ends(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.execute(AREAS)
    wow.execute("Mock.GroundSwitch(false)")
    wow.execute(f"{MOD}.db.profile.miniWarned = true; {MOD}.db.profile.miniShape = 'SQUARE'")
    wow.fire("PLAYER_ENTERING_WORLD")
    wow.run_frames(5)
    wow.execute("Mock.combat = true")
    wow.execute(f"{MINI}.SetStyle('physical')")
    assert wow.eval("next(Minimap.blobAreas)") is None  # nothing of the game's moves in a fight
    wow.execute("Mock.combat = false")
    wow.fire("PLAYER_REGEN_ENABLED")
    assert wow.eval("Minimap.blobAreas.Inside") == 0
    assert wow.errors == []
