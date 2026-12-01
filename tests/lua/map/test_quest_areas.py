"""The game's quest areas on Bastian's map (map.md "The game's quest areas and the account's finds",
): the layer "Quest info" draws the log's open quests with the game's own
QuestPOIFrame, one per zone in view, stretched over the zone's world rectangle; the frames follow the
camera, the hover names the quest and its open objectives, a click opens the quest; a client without
the frame type loses nothing else."""

from harness import WowRuntime

CORE, DATA, QUESTS, MAP = "Bastians_Core", "Bastians_Data", "Bastians_Quests", "Bastians_Map"
MOD = "Bastians:GetModule('Map')"
MAP_ = f"{MOD}.Map"
QA = f"{MOD}.QuestAreas"
PINS = f"{MOD}.Pins"

# quest 176 of the mock's log is open, 62 is complete; both stand on Elwynn (1429, +-200 yards)
AREAS = """
Mock.waypoints[176] = { map = 1429, x = 0.5, y = 0.5 }
Mock.waypoints[62] = { map = 1429, x = 0.3, y = 0.3 }
Mock.questBlobs[176] = { map = 1429, x = 0.5, y = 0.5, r = 0.1, tips = { 1 } }
Mock.questBlobs[62] = { map = 1429, x = 0.3, y = 0.3, r = 0.1, tips = {} }
"""


def boot(wow: WowRuntime, areas: bool = True, level: int = 5, frames: int = 1) -> WowRuntime:
    wow.start(CORE, DATA, QUESTS, MAP)
    if areas:
        wow.execute(AREAS)
    wow.run_frames(10)
    wow.slash("/bmap")
    wow.execute(f"{MAP_}.clip:SetSize(600, 400); {MAP_}.ViewChanged()")
    wow.execute(f"{MAP_}.SetKeepCentred(false); {MAP_}.Fly(0, 0, 0, {level})")
    wow.advance(0.2)  # the view settles: the frames are placed
    wow.run_frames(frames)  # the frame after: their areas are drawn
    return wow


def frame(wow: WowRuntime, ui: int = 1429):
    return wow.eval(f"{QA}.frames[{ui}]")


def test_the_open_quests_of_a_zone_are_drawn_on_the_zones_rectangle(wow: WowRuntime):
    boot(wow)
    f = frame(wow)
    assert f is not None and f.IsShown(f) is True
    assert f.blobMap == 1429
    assert wow.eval(f"{QA}.frames[1429].drawnBlobs[176]") is True
    assert wow.eval(f"{QA}.frames[1429].drawnBlobs[62]") is None  # complete: not drawn
    # level 5 = 1 px per yard: the 400-yard zone around the view's centre, its north-west corner
    # (map 0, 0) at the top left
    point = f.GetPoint(f)
    assert (point[3], point[4]) == (100, 0)
    assert (f.GetWidth(f), f.GetHeight(f)) == (400, 400)
    # the game's world map look
    assert (
        wow.eval(f"{QA}.frames[1429].blobLook.SetFillTexture")
        == "Interface\\WorldMap\\UI-QuestBlob-Inside"
    )
    # at 60 percent of the game's own strength (the setting questAreaStrength, 01.12.2026)
    assert wow.eval(f"{QA}.frames[1429].blobLook.SetFillAlpha") == 77
    assert wow.eval(f"{QA}.frames[1429].blobLook.SetBorderAlpha") == 115
    assert wow.eval(f"{QA}.stats.zones") == 1 and wow.eval(f"{QA}.stats.quests") == 1
    assert wow.errors == []


def test_the_areas_are_drawn_a_frame_after_the_frame_has_its_size(wow: WowRuntime):
    """Forever 01.12.2026: the game fixes an area's shape from the size the frame has when it is
    drawn. Drawn before the frame was placed, the areas lay in the sea at a fraction of the zone."""
    boot(wow, frames=0)
    f = frame(wow)
    assert (f.GetWidth(f), f.GetHeight(f)) == (400, 400)  # placed
    assert wow.eval(f"{QA}.frames[1429].drawnBlobs[176]") is None  # not drawn in that frame
    assert wow.eval(f"{QA}.host:GetScript('OnUpdate') ~= nil") is True
    wow.run_frames(1)
    assert wow.eval(f"{QA}.frames[1429].drawnBlobs[176]") is True
    assert (f.blobW, f.blobH) == (400, 400)  # the areas have the zone's size
    assert wow.eval(f"{QA}.stats.paints") == 1
    assert wow.eval(f"{QA}.host:GetScript('OnUpdate')") is None  # nothing ticks afterwards
    assert wow.errors == []


def test_a_zoom_draws_the_areas_again_at_the_new_size(wow: WowRuntime):
    boot(wow)
    f = frame(wow)
    calls = wow.eval("Mock.blobCalls")
    wow.execute(f"{MAP_}.Fly(0, 0, 0, 6)")  # twice as large
    wow.advance(0.2)
    assert (f.GetWidth(f), f.GetHeight(f)) == (800, 800)
    assert (f.blobW, f.blobH) == (400, 400)  # the game keeps the old shape until drawn again
    wow.run_frames(1)
    assert (f.blobW, f.blobH) == (800, 800)
    assert wow.eval("Mock.blobCalls") == calls + 1
    wow.run_frames(3)  # once per size
    assert wow.eval("Mock.blobCalls") == calls + 1
    assert wow.eval(f"{QA}.host:GetScript('OnUpdate')") is None
    assert wow.errors == []


def test_the_areas_are_drawn_again_when_the_map_shows_again(wow: WowRuntime):
    boot(wow)
    calls = wow.eval("Mock.blobCalls")
    wow.slash("/bmap")  # closed
    wow.run_frames(2)
    assert wow.eval("Mock.blobCalls") == calls  # nothing runs while the map is hidden
    wow.slash("/bmap")  # open again
    wow.advance(0.2)
    wow.run_frames(2)
    assert wow.eval(f"{MAP_}.IsShown()") is True
    assert wow.eval("Mock.blobCalls") == calls + 1
    assert wow.eval(f"{QA}.host:GetScript('OnUpdate')") is None
    assert wow.errors == []


def test_the_areas_lie_under_the_pins_and_the_arrow(wow: WowRuntime):
    boot(wow)
    clip = wow.eval(f"{MAP_}.clip:GetFrameLevel()")
    assert wow.eval(f"{QA}.host:GetFrameLevel()") == clip + 1
    assert frame(wow).GetFrameLevel(frame(wow)) == clip + 1
    assert wow.eval(f"{PINS}.Arrow():GetParent():GetFrameLevel()") == clip + 4
    pins = [p for p in wow.eval(f"{PINS}.pinPool").values()]
    # the pins at + 2, a done quest's hand-in above them at + 3
    assert pins and all(p.GetFrameLevel(p) == clip + (3 if p.pin.top else 2) for p in pins)


def test_the_frames_follow_the_camera_without_drawing_again(wow: WowRuntime):
    boot(wow)
    calls = wow.eval("Mock.blobCalls")
    wow.execute(f"{MAP_}.Pan(50, -20)")
    point = frame(wow).GetPoint(frame(wow))
    assert (point[3], point[4]) == (150, 20)
    wow.advance(0.2)  # settles: the same quests and the same size, nothing drawn again
    wow.run_frames(2)
    assert wow.eval("Mock.blobCalls") == calls
    # zoomed out below level 3: nothing drawn, the frame goes
    wow.execute(f"{MAP_}.Fly(0, 0, 0, 2)")
    wow.advance(0.2)
    assert frame(wow) is None
    assert wow.eval(f"{QA}.stats.zones") == 0


def test_the_hover_names_the_quest_and_its_open_objectives(wow: WowRuntime):
    boot(wow)
    assert wow.eval(f"({QA}.At(300, 200))") == 176  # the zone's middle
    assert wow.eval(f"({QA}.At(110, 10))") is None  # the zone's corner: no area
    # the cursor over the map's middle (the clip's top-left corner is the screen's 0, 400 in the mock)
    wow.execute(
        f"""
        local clip = {MAP_}.clip
        clip:ClearAllPoints(); clip:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 0, 400)
        Mock.mouseOverFrame = clip
        local s = clip:GetEffectiveScale()
        Mock.cursorX, Mock.cursorY = 300 * s, 200 * s
        """
    )
    wow.execute(f"{QA}.Hover()")
    assert wow.eval(f"GameTooltip:GetOwner() == {QA}.host") is True
    lines = [line.left for line in wow.eval("GameTooltip.lines").values()]
    assert lines == ["The Fargodeep Mine", "- Explore the Fargodeep Mine"]
    assert wow.eval(f"{QA}.stats.answers") == 1
    wow.execute(f"{QA}.Hover()")  # the same area: the card is not written again
    assert wow.eval(f"{QA}.stats.answers") == 1
    wow.execute("Mock.mouseOverFrame = nil")
    wow.execute(f"{QA}.Hover()")
    assert wow.eval("GameTooltip:IsShown()") is False
    assert wow.errors == []


def test_a_click_on_an_area_opens_its_quest(wow: WowRuntime):
    boot(wow)
    assert wow.eval(f"{QA}.Click(110, 10)") is False  # no area there
    assert wow.eval(f"{QA}.Click(300, 200)") is True
    assert wow.eval("Bastians:Focused()") == "quest:176"
    assert wow.errors == []


def test_the_layer_off_shows_nothing_and_a_finished_quest_goes(wow: WowRuntime):
    boot(wow)
    wow.execute(f"{PINS}.SetLayerOn('map.questinfo', false)")
    assert frame(wow) is None and wow.eval(f"{QA}.stats.zones") == 0
    assert wow.eval(f"({QA}.At(300, 200))") is None
    wow.execute(f"{PINS}.SetLayerOn('map.questinfo', true)")
    assert frame(wow) is not None
    # the quest is done: the log's update takes its area away
    wow.execute(
        "for _, e in ipairs(Mock.questLog) do if e.questID == 176 then e.complete = true end end"
    )
    wow.fire("QUEST_LOG_UPDATE")
    wow.advance(0.3)
    assert frame(wow) is None
    assert wow.errors == []


def test_the_layer_is_on_the_bar_and_not_on_the_minimap(wow: WowRuntime):
    boot(wow)
    layer = wow.eval("Bastians:GetMapLayer('map.questinfo')")
    assert layer.label == "Quest info" and layer.defaultOn is True and layer.minLevel == 3
    assert (
        len(
            wow.eval(
                "Bastians:QueryLayer('map.questinfo', { continent = 0, x1 = -1, y1 = -1, x2 = 1, y2 = 1, level = 5 })"
            )
        )
        == 0
    )


def test_a_client_without_the_frame_type_draws_nothing_else_is_kept(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.execute("Mock.noQuestPOIFrame = true")
    wow.execute(AREAS)
    wow.run_frames(10)
    wow.slash("/bmap")
    wow.execute(f"{MAP_}.clip:SetSize(600, 400); {MAP_}.ViewChanged()")
    wow.execute(f"{MAP_}.SetKeepCentred(false); {MAP_}.Fly(0, 0, 0, 5)")
    wow.advance(0.2)
    assert frame(wow) is None
    assert wow.eval(f"{QA}.stats.unavailable") is True
    warns = [x.text for x in wow.eval("Bastians:GetLog()").values() if x.level == "warn"]
    assert any("quest areas are not available" in w for w in warns)
    assert [p for p in wow.eval(f"{PINS}.pinPool").values() if p.IsShown(p)]  # the pins still draw
    assert wow.errors == []


def test_the_area_card_follows_the_games_world_map(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.execute(
        """
        local e = Mock.questLog[2]
        e.objectives = {
          { text = "Rats slain: 3/10", type = "monster", finished = false },
          { text = "Explore the mine", type = "event", finished = true },
          { text = "Candles: 0/4", type = "item", finished = false },
        }
        """
    )
    own = wow.eval("Bastians.Compat.QuestAreaLines(176, { 3, 2, 1 })")
    assert own.title == "The Fargodeep Mine"
    assert list(own.lines.values()) == ["Candles: 0/4", "Rats slain: 3/10"]  # the area's order
    every = wow.eval("Bastians.Compat.QuestAreaLines(176, { 1 })")  # fewer than the quest has
    assert list(every.lines.values()) == ["Rats slain: 3/10", "Candles: 0/4"]
    assert wow.eval("Bastians.Compat.QuestAreaLines(999)") is None  # not in the log
