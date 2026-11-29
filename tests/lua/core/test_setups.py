"""Setups (ADR 0093; core.md "Setups"): named ways of playing, each with our apps on, hidden or off,
their buttons, the way-of-playing settings, the game's frame groups and other addons' windows. The
originals come from the play presets; a switch runs only the steps that differ. The model is pure."""

from harness import WowRuntime

SETUPS = "Bastians.Setups"
SETTINGS = "Bastians.UI.Settings"
GROUPS = "{ 'screenMinimap', 'screenChat', 'screenBars', 'screenUnits' }"
MODULES = "{ 'Quests', 'Map', 'Browser', 'Voice', 'Chat' }"


def steps(wow: WowRuntime, a: str, b: str) -> list[tuple]:
    out = []
    for s in wow.eval(f"{SETUPS}.Diff({a}, {b}, {MODULES}, {GROUPS})").values():
        out.append(
            (s.kind, s.module or s.key or s.name)
            + ((s.on,) if s.kind == "button" else ())
            + ((s.hidden,) if s.kind in ("game", "other", "othersAll") else ())
        )
    return out


def test_the_model_is_pure(core: WowRuntime):
    core.execute(
        f"""
        W = {SETUPS}.FromPreset({SETTINGS}.PlayPreset('wanderer'))
        S = {SETUPS}.FromPreset({SETTINGS}.PlayPreset('scholar'))
        H = {SETUPS}.Copy(W); H.apps.Map = 'hidden'; H.game.screenChat = true
        """
    )
    # an original holds what the preset writes
    assert core.eval("W.apps.Quests, W.apps.Map, W.buttons.Map, W.buttons.Quests") == (
        "off",
        "on",
        True,
        False,
    )
    assert core.eval("W.way['Core.wordsReminder'], W.way['Voice.Quiet.enabled']") == ("voice", True)
    assert core.eval("S.way['Voice.Quiet.enabled'], S.apps.Quests") == (False, "on")
    assert core.eval("W.origin, next(W.game)") == ("wanderer", None)  # the key's ticks are No UI's
    # a setup with hidden parts: only the hiding differs, no app goes on or off
    to_hidden = steps(core, "W", "H")
    assert to_hidden == [("hide", "Map"), ("game", "screenChat", True)]
    back = steps(core, "H", "W")
    assert back == [("show", "Map"), ("game", "screenChat", False)]
    # Wanderer to Scholar: apps on and off, buttons, the way of playing; nothing hidden
    to_scholar = steps(core, "W", "S")
    assert ("enable", "Quests") in to_scholar and ("disable", "Chat") in to_scholar
    assert ("set", "Voice.Quiet.enabled") in to_scholar
    assert not any(k in ("hide", "show", "game") for k, *_ in to_scholar)
    # the disable steps come first
    kinds = [k for k, *_ in to_scholar]
    assert kinds.index("disable") < kinds.index("enable")
    # the same setup twice: nothing to do
    assert steps(core, "W", "W") == []
    # from no setup: every step the setup names
    assert ("enable", "Map") in steps(core, "nil", "W")
    # a hand change sticks to its setup only
    core.execute(
        f"{SETUPS}.Note(W, 'apps', 'Browser', 'on'); {SETUPS}.Note(W, 'game', 'screenChat', true)"
    )
    assert core.eval("W.apps.Browser, S.apps.Browser, W.game.screenChat") == ("on", "on", True)
    core.execute(f"{SETUPS}.Note(W, 'game', 'screenChat', false)")
    assert core.eval("W.game.screenChat") is None  # shown: no entry
    # the Play answer keeps its four values
    core.execute(f"W0 = {SETUPS}.FromPreset({SETTINGS}.PlayPreset('wanderer'))")
    assert core.eval(f"{SETUPS}.PlayAnswer(W0, W0)") == "wanderer"
    assert core.eval(f"{SETUPS}.PlayAnswer(W, W0)") == "custom"  # changed by hand
    core.execute(f"N = {SETUPS}.New('noui', 'No UI'); N.origin = 'noui'")
    assert (
        core.eval(f"{SETUPS}.PlayAnswer(N, nil, 'wanderer')") == "wanderer"
    )  # the old screen clear
    assert core.eval(f"{SETUPS}.Split('Voice.Quiet.enabled')") == ("Voice.Quiet", "enabled")


CORE, DATA, QUESTS, MAP, BROWSER, VOICE = (
    "Bastians_Core",
    "Bastians_Data",
    "Bastians_Quests",
    "Bastians_Map",
    "Bastians_Browser",
    "Bastians_Voice",
)
UI = "Bastians.UI.Setups"


def enabled(wow: WowRuntime, module: str) -> bool:
    return wow.eval(f"Bastians:GetModule('{module}'):IsEnabled()") is True


def test_switching_runs_only_what_differs_and_the_key_is_no_ui_and_back(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP, BROWSER, VOICE)
    wow.run_frames(5)
    wow.execute(f"{SETTINGS}.ApplyPlay('wanderer')")  # the welcome's card
    assert wow.eval(f"{UI}.Current()") == "wanderer"
    assert not enabled(wow, "Quests") and enabled(wow, "Map")
    wow.execute(
        "Seen = {}; Bastians:GetModule('Map'):On('BASTIANS_SETUP_CHANGED', "
        "function(_, _, id) Seen[#Seen + 1] = id end)"
    )
    # to the Scholar by a switch: Quests and the Browser on, the Wanderer's words off
    assert wow.eval(f"{UI}.Switch('scholar')") is True
    assert enabled(wow, "Quests") and enabled(wow, "Browser")
    assert wow.eval("Bastians:GetModule('Map').db.profile.minimapPins") is True
    assert wow.eval(f"{UI}.Current(), {UI}.Previous()") == ("scholar", "wanderer")
    assert wow.eval(f"{SETTINGS}.PlayId()") == "scholar"
    # a tap of the key goes back
    wow.execute(f"{UI}.Back()")
    assert wow.eval(f"{UI}.Current()") == "wanderer" and not enabled(wow, "Quests")
    # a hand change sticks to the setup the character is in
    wow.execute(f"{UI}.Note('apps', 'Browser', 'on'); Bastians:GetModule('Browser'):Enable()")
    wow.execute(f"{UI}.Switch('scholar'); {UI}.Back()")
    assert enabled(wow, "Browser")  # still on in the Wanderer
    assert wow.eval(f"{SETTINGS}.PlayId()") == "custom"
    # the clear-screen key: No UI and back; the apps keep running under it
    wow.execute("Bastians.UI.Screen.Toggle()")
    assert wow.eval(f"{UI}.Current()") == "noui"
    assert wow.eval("Bastians.UI.Screen.Hidden()") is True and enabled(wow, "Map")
    assert wow.eval(f"{SETTINGS}.PlayId()") == "custom"  # the setup under it answers
    # a hand change in No UI goes to the setup under it, whose apps are the ones running
    wow.execute(f"{UI}.Note('apps', 'Quests', 'on')")
    assert wow.eval(f"{UI}.Get('wanderer').apps.Quests") == "on"
    wow.execute(f"{UI}.Note('apps', 'Quests', 'off')")
    wow.execute("Bastians.UI.Screen.Toggle()")
    assert wow.eval(f"{UI}.Current()") == "wanderer"
    assert wow.eval("Bastians.UI.Screen.Hidden()") is False
    assert list(wow.eval("Seen").values()) == [
        "scholar",
        "wanderer",
        "scholar",
        "wanderer",
        "noui",
        "wanderer",
    ]
    assert wow.errors == []


def test_a_setup_of_ones_own_hides_its_parts_and_a_fight_holds_the_apps(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP, BROWSER, VOICE)
    wow.run_frames(5)
    wow.execute(f"{SETTINGS}.ApplyPlay('scholar')")
    wow.execute(
        f"local list = {UI}.List(); local s = Bastians.Setups.Copy({UI}.Get('scholar'))"
        "; s.id, s.name, s.origin, s.sign = 'market', 'Market day', nil, 'M'"
        "; s.apps.Quests = 'off'; s.game.screenTracker = true"
        "; list.byId.market = s; list.order[#list.order + 1] = 'market'"
    )
    wow.execute(f"{UI}.Switch('market')")
    assert not enabled(wow, "Quests")
    assert wow.eval("Bastians.UI.Screen.Hidden()") is True  # its own hidden part: the tracker
    assert wow.eval("Bastians.UI.Screen.Active().game.screenTracker") is True
    # in a fight the apps wait, the rest happens at once
    wow.execute("Mock.combat = true")
    wow.execute(f"{UI}.Switch('scholar')")
    assert not enabled(wow, "Quests") and wow.eval("Bastians.UI.Screen.Hidden()") is False
    wow.execute("Mock.combat = false")
    wow.fire("PLAYER_REGEN_ENABLED")
    assert enabled(wow, "Quests")
    assert wow.errors == []


def test_the_setup_survives_a_reload_and_a_profile_moves_over(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.run_frames(5)
    # a profile from before setups: the Wanderer chosen, no setup yet
    wow.execute("Bastians:GetModule('Core').db.profile.play = 'wanderer'")
    wow.execute(f"{UI}.Restore()")
    assert wow.eval(f"{UI}.Current()") == "wanderer"
    wow.execute("Bastians.UI.Screen.Toggle()")  # into No UI
    wow = wow.reload()
    wow.run_frames(5)
    wow.advance(2)  # the login lays the setup again after 1.5 s
    assert wow.eval(f"{UI}.Current()") == "noui"
    assert wow.eval("Bastians.UI.Screen.Hidden()") is True
    wow.execute("Bastians.UI.Screen.Toggle()")
    assert (
        wow.eval(f"{UI}.Current()") == "wanderer"
        and wow.eval("Bastians.UI.Screen.Hidden()") is False
    )
    assert wow.errors == []


def test_the_tiny_button_and_the_key(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.run_frames(5)
    assert wow.eval("BastiansSetupButton") is None  # no setup chosen yet: no button
    wow.execute(f"{SETTINGS}.ApplyPlay('wanderer'); {UI}.Switch('scholar')")
    button = "BastiansSetupButton"
    assert wow.eval(f"{button}:IsShown()") is True
    assert wow.eval(f"{button}:GetAlpha()") == 0.4  # faint until the pointer is near
    assert wow.eval(f"({button}:GetPoint(1))") == "BOTTOMRIGHT"
    assert wow.eval(f"{button}.glyph:GetTexture()").endswith("way_scholar")
    wow.execute(f"{button}:GetScript('OnEnter')({button})")
    assert wow.eval(f"{button}:GetAlpha()") == 1
    # a click goes back; a right-click opens the ring at the button
    wow.execute(f"{button}:Click('LeftButton')")
    assert wow.eval(f"{UI}.Current()") == "wanderer"
    assert wow.eval(f"{button}.glyph:GetTexture()").endswith("way_wanderer")
    wow.execute(f"{button}:Click('RightButton')")
    assert wow.eval("BastiansSetupRing:IsShown()") is True
    labels = [w.label.GetText(w.label) for w in wow.eval(f"{UI}.Ring().wedges").values() if w.item]
    assert labels[:3] == ["The Wanderer", "The Scholar", "No UI"]
    wow.execute(f"{UI}.Ring().wedges[3]:Click()")  # No UI from the ring
    assert wow.eval(f"{UI}.Current()") == "noui" and wow.eval("Bastians.UI.Screen.Hidden()") is True
    # the key: a tap goes back; held, the ring opens and the release takes what is under it
    wow.execute(f"{UI}.Key('down'); {UI}.Key('up')")
    assert wow.eval(f"{UI}.Current()") == "wanderer"
    wow.execute(f"{UI}.Key('down')")
    wow.advance(0.4)
    assert wow.eval("BastiansSetupRing:IsShown()") is True
    wow.execute(f"{UI}.Key('up')")  # released off the ring: nothing
    assert (
        wow.eval("BastiansSetupRing:IsShown()") is False
        and wow.eval(f"{UI}.Current()") == "wanderer"
    )
    # a setup hides the button only while the key is bound
    wow.execute(f"{UI}.Get('wanderer').button = false; {UI}.Button.Update()")
    assert wow.eval(f"{button}:IsShown()") is True
    assert wow.errors == []


def render_page(wow: WowRuntime):
    wow.execute(
        "PageCanvas = PageCanvas or CreateFrame('Frame', nil, UIParent); PageCanvas:SetSize(1000, 900)"
        "; Bastians.UI.Settings.Render(PageCanvas, Bastians:GetModule('Core'), "
        "Bastians.UI.Settings.Page(Bastians:GetModule('Core'), 'setups'))"
    )
    return "PageCanvas.widgets[1]"


def test_the_page_lists_the_setups_and_edits_the_chosen_one(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP, BROWSER, VOICE)
    wow.run_frames(5)
    wow.execute(f"{SETTINGS}.ApplyPlay('wanderer')")
    page = render_page(wow)
    names = [t.name.GetText(t.name) for t in wow.eval(f"{page}.tiles").values()]
    assert names == ["The Wanderer", "The Scholar", "No UI"]
    assert wow.eval(f"{page}.selected") == "wanderer" and wow.eval(f"{page}.current") is not None
    # the Scholar chosen on the page: its rows, "Switch to it", nothing on the screen changes
    wow.execute(f"{page}.tiles[2]:Click()")
    wow.execute(f"{UI}.Choose('scholar')")
    page = render_page(wow)
    assert wow.eval(f"{page}.selected") == "scholar" and wow.eval(f"{page}.switch") is not None
    rows = {r.module: r for r in wow.eval(f"{page}.rows").values()}
    assert rows["Quests"].seg.spec.value == "on"
    wow.execute(f"{page}.rows[1].seg:Part('off'):Click()")  # Quests off in the Scholar
    assert wow.eval(f"{UI}.Get('scholar').apps.Quests") == "off"
    assert not enabled(wow, "Quests")  # off already (the Wanderer); and the Wanderer is untouched
    assert wow.eval(f"{UI}.Get('wanderer').apps.Quests") == "off"
    # edits of the current setup apply at once
    wow.execute(f"{UI}.Choose('wanderer')")
    page = render_page(wow)
    quests = next(
        i for i, r in enumerate(wow.eval(f"{page}.rows").values()) if r.module == "Quests"
    )
    wow.execute(f"{page}.rows[{quests + 1}].seg:Part('on'):Click()")
    assert enabled(wow, "Quests") and wow.eval(f"{SETTINGS}.PlayId()") == "custom"
    # No UI's rows are the key's ticks: Shown or Hidden
    wow.execute(f"{UI}.Choose('noui')")
    page = render_page(wow)
    assert wow.eval(f"{page}.rows[1].seg.spec.items[1].id") == "shown"
    wow.execute(f"{page}.rows[1].seg:Part('shown'):Click()")
    assert (
        wow.eval(f"Bastians:GetModule('Core').db.profile['screen_' .. {page}.rows[1].module]")
        is False
    )
    # New makes one's own, which can be deleted; an original can only go back
    wow.execute(f"{page}.new:Click()")
    page = render_page(wow)
    assert len(list(wow.eval(f"{page}.tiles").values())) == 4
    own = wow.eval(f"{page}.selected")
    assert own.startswith("own") and wow.eval(f"{page}.delete") is not None
    wow.execute(f"{page}.delete:Click()")
    page = render_page(wow)
    assert len(list(wow.eval(f"{page}.tiles").values())) == 3
    assert wow.errors == []


def test_the_public_api_names_the_setup_and_play_keeps_its_answers(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, MAP)
    wow.run_frames(5)
    assert wow.eval("Bastians.API.Setup()") is None  # before any choice
    wow.execute(f"{SETTINGS}.ApplyPlay('wanderer')")
    s = wow.eval("Bastians.API.Setup()")
    assert (s.id, s.name, s.origin) == ("wanderer", "The Wanderer", "wanderer")
    assert wow.eval("Bastians.API.Play()") == "wanderer"
    wow.execute("Bastians.UI.Screen.Toggle()")
    assert wow.eval("Bastians.API.Setup().origin") == "noui"
    assert wow.eval("Bastians.API.Play()") == "wanderer"  # No UI answers as the setup under it
    assert wow.errors == []
