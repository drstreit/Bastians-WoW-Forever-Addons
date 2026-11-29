"""The quest window (ADR 0091; quests.md "The quest window"): when the player talks to someone
with a quest, our window stands for the game's. It follows the game's own frames (the mock's
QuestFrame, its four panels and named buttons do what the game's do) and presses the game's
buttons; whatever it does not know shows the game's window. The page model is pure."""

from harness import WowRuntime

CORE, DATA, QUESTS = "Bastians_Core", "Bastians_Data", "Bastians_Quests"
MOD = "Bastians:GetModule('Quests')"
T = f"{MOD}.Talk"
TW = f"{MOD}.TalkWindow"
WIN = "BastiansQuestTalk"


def boot(wow: WowRuntime, on: bool = True) -> WowRuntime:
    wow.start(CORE, DATA, QUESTS)
    wow.run_frames(10)
    wow.advance(0.3)
    if on:
        wow.execute("Bastians:GetModule('Quests.Talk'):Enable()")
    wow.execute(
        'Mock.unitNames.npc = "William Pestle"; Mock.guids = { npc = "Creature-0-1-0-1-253-0000ABCD" }'
    )
    return wow


def settle(wow: WowRuntime) -> None:
    wow.run_frames(5)
    wow.advance(0.1)
    wow.run_frames(5)


def page(wow: WowRuntime, panel: str, event: str, **frame) -> None:
    """The game shows one of its quest pages: the data, the panel, then the event."""
    fields = "; ".join(f"Mock.questFrame.{k} = {v}" for k, v in frame.items())
    wow.execute(fields)
    wow.execute(
        "for _, n in ipairs({ 'Greeting', 'Detail', 'Progress', 'Reward' }) do "
        "_G['QuestFrame' .. n .. 'Panel']:Hide() end "
        f"QuestFrame:Show(); QuestFrame{panel}Panel:Show()"
    )
    wow.fire(event)
    settle(wow)


def buttons(wow: WowRuntime) -> dict:
    return {b.id: b.enabled for b in wow.eval(f"{TW}.page.buttons").values()}


def press(wow: WowRuntime, ident: str) -> None:
    wow.execute(
        f"for _, b in ipairs({TW}.page.buttons) do if b.id == '{ident}' then {TW}.Press(b) end end"
    )
    settle(wow)


def calls(wow: WowRuntime) -> list[str]:
    return list(wow.eval("Mock.npcCalls").values())


def test_the_model_is_pure(core: WowRuntime):
    core.start(QUESTS)
    # the window's own size: the default, held to half the screen's width and 62 % of its height
    assert core.eval(f"{T}.DefaultSize(2844, 1200)") == (880, 560)  # 5K, the owner's
    assert core.eval(f"{T}.DefaultSize(2133, 1200)") == (880, 560)  # 2K, the client's own scale
    assert core.eval(f"{T}.DefaultSize(1920, 1080)") == (880, 560)
    assert core.eval(f"{T}.DefaultSize(1365, 768)") == (682, 476)  # UI scale 1.0: held
    assert core.eval(f"{T}.DefaultSize(800, 500)") == (560, 420)  # never under its least
    assert core.eval(f"{T}.Layout(880).speaker, {T}.Layout(880).narrow") == (236, False)
    assert core.eval(f"{T}.Layout(682).speaker, {T}.Layout(682).plate") == (168, 150)
    # what fits: the level range, no group quest, room in the log
    assert core.eval(f"{T}.Fits({{ level = 7 }}, {{ level = 8, green = 5 }})") == (True, None)
    assert core.eval(f"{T}.Fits({{ level = 11 }}, {{ level = 8, green = 5 }})") == (False, "high")
    assert core.eval(f"{T}.Fits({{ level = 1 }}, {{ level = 20, green = 5 }})") == (False, "low")
    assert core.eval(f"{T}.Fits({{ level = 8, group = true }}, {{ level = 8 }})") == (
        False,
        "group",
    )
    assert core.eval(f"{T}.Fits({{ level = 8 }}, {{ level = 8, room = false }})") == (False, "full")
    assert core.eval(f"{T}.Fits({{}}, {{ level = 8 }})") == (True, None)  # an unknown level fits
    # what is missing: unknown stays unknown, never zero
    core.execute(
        f"M = {T}.Missing({{ {{ itemID = 2592, name = 'Wool Cloth', need = 60 }}, {{ itemID = 1, need = 2 }} }}, "
        "function(id) if id == 2592 then return 12 end end)"
    )
    assert core.eval("M[1].have, M[1].short, M[2].have, M[2].short") == (12, 48, None, None)
    # whose visit it is
    assert core.eval(f"{T}.Ours({{ page = 'progress' }})") is True
    assert core.eval(f"{T}.Ours({{ page = 'gossip', active = {{}}, available = {{}} }})") is False
    assert (
        core.eval(f"{T}.Ours({{ page = 'gossip', available = {{ {{ questID = 1 }} }} }})") is True
    )
    assert core.eval(f"{T}.Ours({{ page = 'unknown' }})") is False
    # the donation's page: Continue as the game has it, and the reason in the foot
    core.execute(
        f"""P = {T}.Page({{ page = "progress", npc = {{ name = "Raedon" }}, questID = 7792,
          detail = {{ title = "A Donation of Wool", progress = "Sixty pieces." }},
          required = {{ {{ itemID = 2592, name = "Wool Cloth", need = 60 }} }},
          buttons = {{ continue = {{ visible = true, enabled = false }}, goodbye = {{ visible = true, enabled = true }} }} }},
          {{ have = function() return 12 end }})"""
    )
    assert core.eval("P.kind, P.buttons[2].id, P.buttons[2].enabled, P.buttons[2].primary") == (
        "progress",
        "continue",
        False,
        True,
    )
    assert core.eval("P.foot.id, P.foot[1], P.foot[2]") == ("short", 48, "Wool Cloth")
    # two quests of one title at a greeting are two rows (the lesson of 15.11.2026)
    core.execute(
        f"""G = {T}.Page({{ page = "greeting", npc = {{}},
          active = {{ {{ index = 1, title = "Harvesting", complete = true }}, {{ index = 2, title = "Harvesting" }} }},
          available = {{ {{ index = 1, title = "New" }} }}, buttons = {{}} }})"""
    )
    rows = [(r.status, r.title, r.id) for r in core.eval("G.rows").values()]
    assert rows == [("ready", "Harvesting", 1), ("take", "New", 1), ("log", "Harvesting", 2)]


def test_an_offer_shows_our_window_and_accept_presses_the_games_button(wow: WowRuntime):
    boot(wow)
    wow.execute("QuestFrameAcceptButton:Disable()")  # the game: until the quest's text has run
    page(
        wow,
        "Detail",
        "QUEST_DETAIL",
        title='"Kobold Candles"',
        text='"Kobold candles burn with a steady flame."',
        objectives='"Bring 8 Kobold Candles."',
        questID=60,
    )
    assert wow.eval(f"{WIN}:IsShown()") is True
    assert wow.eval("QuestFrame:IsShown()") is True and wow.eval("QuestFrame:GetAlpha()") == 0
    assert wow.eval(f"{TW}.page.kind, {TW}.page.speaker") == ("offer", "William Pestle")
    assert buttons(wow) == {"notnow": True, "accept": False}  # as the game's
    assert "still running" in wow.eval(f"{TW}.Parts().foot:GetText()")
    press(wow, "accept")
    assert calls(wow) == []  # a disabled button presses nothing
    wow.execute("QuestFrameAcceptButton:Enable()")
    wow.advance(0.3)  # the window looks at the game's buttons four times a second
    wow.run_frames(20)
    assert buttons(wow)["accept"] is True
    press(wow, "accept")
    assert calls(wow) == ["accept"]
    # the game closes its window: ours goes with it, the game's is visible again
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    assert wow.eval(f"{WIN}:IsShown()") is False and wow.eval("QuestFrame:GetAlpha()") == 1
    assert calls(wow) == ["accept"]  # our hiding did not close anything of the game's
    assert wow.errors == []


def test_a_donation_without_the_cloth_says_what_is_missing(wow: WowRuntime):
    """ "A Donation of Wool", the "!" and "absolutely nothing
    happens". A donation opens on the progress page; the game disables its Continue."""
    boot(wow)
    wow.execute("Mock.bags = Mock.bags or {}; Mock.itemCounts = { [2592] = 12 }")
    wow.execute("QuestFrameCompleteButton:Disable()")
    page(
        wow,
        "Progress",
        "QUEST_PROGRESS",
        title='"A Donation of Wool"',
        progress='"Sixty pieces clothe a sentinel."',
        questID=7792,
        completable="false",
        required="{ { 2592, 60 } }",
    )
    assert wow.eval(f"{WIN}:IsShown()") is True
    assert buttons(wow) == {"farewell": True, "continue": False}
    missing = wow.eval(f"{TW}.page.missing[1]")
    assert (missing.itemID, missing.need) == (2592, 60)
    foot = wow.eval(f"{TW}.Parts().foot:GetText()")
    assert "the game does not take it yet" in foot.lower() or "does not take this yet" in foot
    # the cloth is there: the game enables Continue, ours follows, a press continues
    wow.execute("Mock.questFrame.completable = true; QuestFrameCompleteButton:Enable()")
    wow.advance(0.3)
    wow.run_frames(20)
    assert buttons(wow)["continue"] is True
    press(wow, "continue")
    assert calls(wow) == ["continue"]
    assert wow.errors == []


def test_a_hand_in_waits_for_the_choice_and_takes_it_the_games_way(wow: WowRuntime):
    boot(wow)
    page(
        wow,
        "Reward",
        "QUEST_COMPLETE",
        title='"Kobold Candles"',
        reward='"Eight, and none of them broken."',
        questID=60,
        choices="{ { 2070, 1 }, { 4540, 1 }, { 117, 1 } }",
    )
    assert buttons(wow) == {"notnow": True, "handin": False}
    assert wow.eval(f"{TW}.Parts().foot:GetText()") == "Choose a reward first"
    wow.execute(f"{TW}.Choose(2)")
    settle(wow)
    assert wow.eval("QuestInfoFrame.itemChoice") == 2
    assert buttons(wow)["handin"] is True
    press(wow, "handin")
    assert calls(wow) == ["reward 2"]
    assert wow.errors == []


def test_a_hand_in_that_turns_into_the_next_offer_keeps_the_window(wow: WowRuntime):
    """Measured on Forever 25.11.2026: the reward panel and the window hide and the next offer
    shows at one time stamp."""
    boot(wow)
    page(wow, "Reward", "QUEST_COMPLETE", title='"One"', questID=60, choices="{}")
    assert wow.eval(f"{TW}.page.kind") == "reward"
    wow.execute(
        """QuestFrameRewardPanel:Hide(); QuestFrame:Hide()
        Mock.questFrame.title = "Two"; Mock.questFrame.questID = 61
        QuestFrame:Show(); QuestFrameDetailPanel:Show()"""
    )
    wow.fire("QUEST_FINISHED")
    wow.fire("QUEST_DETAIL")
    settle(wow)
    assert wow.eval(f"{WIN}:IsShown()") is True
    assert wow.eval(f"{TW}.page.kind, {TW}.page.quest.id") == ("offer", 61)
    assert wow.eval("QuestFrame:GetAlpha()") == 0
    assert calls(wow) == []
    assert wow.errors == []


def test_a_list_with_quests_is_ours_and_a_row_selects_as_the_game_does(wow: WowRuntime):
    boot(wow)
    wow.execute(
        """Mock.gossip = { active = { { questID = 62, title = "A Fishy Peril", isComplete = true } },
          available = { { questID = 76, title = "The Jasperlode Mine" } },
          options = { { gossipOptionID = 9, name = "Let me browse your goods." } } }
        GossipFrame:Show()"""
    )
    wow.fire("GOSSIP_SHOW")
    settle(wow)
    assert wow.eval(f"{WIN}:IsShown()") is True and wow.eval("GossipFrame:GetAlpha()") == 0
    rows = [(r.status, r.title) for r in wow.eval(f"{TW}.page.rows").values()]
    assert rows == [
        ("ready", "A Fishy Peril"),
        ("take", "The Jasperlode Mine"),
        ("option", "Let me browse your goods."),
    ]
    wow.execute(f"{MOD}.Follow.Select({TW}.page.rows[2])")
    assert any("76" in c for c in calls(wow))
    assert wow.errors == []


def test_what_is_not_ours_stays_the_games(wow: WowRuntime):
    boot(wow)
    # a guard, a vendor's talk: a gossip without a quest
    wow.execute(
        "Mock.gossip = { active = {}, available = {}, options = { { gossipOptionID = 1, name = 'Where is the inn?' } } }"
    )
    wow.execute("GossipFrame:Show()")
    wow.fire("GOSSIP_SHOW")
    settle(wow)
    assert wow.eval(f"{TW}.IsShown()") is False and wow.eval("GossipFrame:GetAlpha()") == 1
    wow.execute("GossipFrame:Hide()")
    wow.fire("GOSSIP_CLOSED")
    settle(wow)
    # a page the window does not know: the quest window with none of its four panels
    wow.execute(
        "for _, n in ipairs({ 'Greeting', 'Detail', 'Progress', 'Reward' }) do _G['QuestFrame' .. n .. 'Panel']:Hide() end"
    )
    wow.execute("QuestFrame:Show()")
    wow.fire("QUEST_DETAIL")
    settle(wow)
    assert wow.eval(f"{TW}.IsShown()") is False and wow.eval("QuestFrame:GetAlpha()") == 1
    wow.execute("QuestFrame:Hide()")
    settle(wow)
    # in a fight nothing of the game's is hidden
    wow.execute("Mock.combat = true")
    page(wow, "Detail", "QUEST_DETAIL", title='"X"', questID=60)
    assert wow.eval(f"{TW}.IsShown()") is False and wow.eval("QuestFrame:GetAlpha()") == 1
    assert wow.errors == []


def test_the_games_window_on_demand_and_closing_ours_ends_the_talk(wow: WowRuntime):
    boot(wow)
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    assert wow.eval(f"{WIN}:IsShown()") is True
    wow.execute(f"{TW}.ShowGame()")
    settle(wow)
    assert wow.eval(f"{WIN}:IsShown()") is False and wow.eval("QuestFrame:GetAlpha()") == 1
    assert calls(wow) == []  # the talk goes on in the game's window
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    # the next talk is ours again; closing our window closes the game's
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    assert wow.eval(f"{WIN}:IsShown()") is True
    wow.execute(f"{WIN}:Hide()")
    assert "close quest" in calls(wow)
    assert wow.eval("QuestFrame:GetAlpha()") == 1
    assert wow.errors == []


def test_the_runs_and_the_best_choice_are_pure(core: WowRuntime):
    core.start(QUESTS)
    core.execute(
        """ROWS = {
          { status = "ready", questID = 62, title = "A" },
          { status = "take", questID = 76, title = "B", fits = true },
          { status = "take", questID = 77, title = "C", fits = false },
          { status = "take", questID = 78, title = "D", fits = true },
          { status = "log", questID = 79, title = "E" } }"""
    )
    # the hand-ins first, then what fits; a full log takes as many as the hand-ins free
    assert core.eval(
        f"#({T}.Plan(ROWS)), select(2, {T}.Plan(ROWS)), select(3, {T}.Plan(ROWS))"
    ) == (
        3,
        1,
        2,
    )
    assert core.eval(f"select(3, {T}.Plan(ROWS, 0))") == 1
    core.execute(f"RUN = {{ plan = ({T}.Plan(ROWS)) }}")

    def step(read: str) -> tuple:
        core.execute(f"S = {T}.Queue({read}, {{ rows = ROWS }}, RUN)")
        return core.eval("S.act, S.key or (S.row and S.row.questID) or S.why")

    on = "{ visible = true, enabled = true }"
    off = "{ visible = true, enabled = false }"
    assert step('{ page = "gossip" }') == ("select", 62)
    assert step(f'{{ page = "progress", questID = 62, buttons = {{ continue = {on} }} }}') == (
        "press",
        "continue",
    )
    assert step(
        f'{{ page = "reward", questID = 62, choices = {{}}, buttons = {{ complete = {on} }} }}'
    ) == (
        "press",
        "complete",
    )
    assert step('{ page = "gossip" }') == ("select", 76)
    assert step(f'{{ page = "offer", questID = 76, buttons = {{ accept = {off} }} }}') == (
        "wait",
        None,
    )
    assert step(f'{{ page = "offer", questID = 76, buttons = {{ accept = {on} }} }}') == (
        "press",
        "accept",
    )
    # the game shows a page that is not next: the run stops
    assert step('{ page = "gossip" }') == ("select", 78)
    assert step(f'{{ page = "offer", questID = 99, buttons = {{ accept = {on} }} }}') == (
        "stop",
        "unexpected",
    )
    # a reward choice stops it; nothing left: done
    core.execute("RUN = { plan = { { questID = 62, status = 'ready' } } }")
    assert step('{ page = "gossip" }') == ("select", 62)
    assert step(
        f'{{ page = "reward", questID = 62, choices = {{ {{}}, {{}} }}, buttons = {{ complete = {on} }} }}'
    ) == (
        "stop",
        "choice",
    )
    core.execute("RUN = { plan = {} }")
    assert step('{ page = "gossip" }') == ("stop", "done")
    # a greeting names a quest by title only: the title finds it
    core.execute("RUN = { plan = { { title = 'Kobold Candles', status = 'take' } } }")
    core.execute("ROWS = { { status = 'take', title = 'kobold candles', id = 2 } }")
    core.execute(f"S = {T}.Queue({{ page = 'greeting' }}, {{ rows = ROWS }}, RUN)")
    assert core.eval("S.act, S.row.id") == ("select", 2)
    # best for you: the larger upgrade the character can use, else the best value; a tie is none
    best = f"{T}.Best"
    assert (
        core.eval(
            f"{best}({{ {{ upgrade = true, delta = 3 }}, {{ upgrade = true, delta = 5 }}, {{}} }})"
        )
        == 2
    )
    assert (
        core.eval(
            f"{best}({{ {{ upgrade = true, delta = 5, usable = false }}, {{ best = true }} }})"
        )
        == 2
    )
    assert (
        core.eval(f"{best}({{ {{ upgrade = true, delta = 5 }}, {{ upgrade = true, delta = 5 }} }})")
        is None
    )
    assert core.eval(f"{best}({{ {{}}, {{ best = true }} }})") == 2
    assert core.eval(f"{best}({{}})") is None


def dughan(wow: WowRuntime) -> None:
    """Marshal Dughan (npc 240) gives The Fargodeep Mine (62) and then The Jasperlode Mine (76)."""
    wow.execute(
        'Mock.unitNames.npc = "Marshal Dughan"; Mock.guids = { npc = "Creature-0-1-0-1-240-0000ABCD" }'
    )


def gossip(wow: WowRuntime, active: str, available: str) -> None:
    wow.execute(
        f"QuestFrame:Hide(); Mock.gossip = {{ active = {active}, available = {available}, options = {{}} }}"
        "; GossipFrame:Show()"
    )
    wow.fire("GOSSIP_SHOW")
    settle(wow)


def test_take_all_that_fit_hands_in_then_takes_page_by_page(wow: WowRuntime):
    boot(wow)
    dughan(wow)
    gossip(
        wow,
        '{ { questID = 62, title = "The Fargodeep Mine", isComplete = true } }',
        '{ { questID = 76, title = "The Jasperlode Mine" } }',
    )
    assert buttons(wow) == {"farewell": True, "takeall": True}
    assert wow.eval(f"{TW}.Parts().foot:GetText()") == "Hand in 1, then take 1"
    press(wow, "takeall")
    assert calls(wow) == ["gossip active 62"]
    assert wow.eval(f"{TW}.Running()") is True
    # the game: the progress page, then the reward page without a choice
    wow.execute("GossipFrame:Hide()")
    page(
        wow,
        "Progress",
        "QUEST_PROGRESS",
        title='"The Fargodeep Mine"',
        questID=62,
        completable="true",
    )
    assert calls(wow)[-1] == "continue"
    page(wow, "Reward", "QUEST_COMPLETE", title='"The Fargodeep Mine"', questID=62, choices="{}")
    assert calls(wow)[-1] == "reward 0"
    # back at the list: the next one; its offer waits until the game takes Accept
    gossip(wow, "{}", '{ { questID = 76, title = "The Jasperlode Mine" } }')
    assert calls(wow)[-1] == "gossip available 76"
    wow.execute("GossipFrame:Hide(); QuestFrameAcceptButton:Disable()")
    page(wow, "Detail", "QUEST_DETAIL", title='"The Jasperlode Mine"', questID=76)
    assert calls(wow)[-1] == "gossip available 76"
    wow.execute("QuestFrameAcceptButton:Enable()")
    wow.advance(0.3)
    wow.run_frames(20)
    assert calls(wow)[-1] == "accept"
    assert wow.eval(f"{TW}.Running()") is False  # nothing left to do
    assert calls(wow).count("accept") == 1
    assert wow.errors == []


def test_take_all_that_fit_stops_at_a_reward_choice_and_on_any_button(wow: WowRuntime):
    boot(wow)
    dughan(wow)
    gossip(wow, '{ { questID = 62, title = "The Fargodeep Mine", isComplete = true } }', "{}")
    assert wow.eval(f"{TW}.Parts().foot:GetText()") == "Hand in 1"
    press(wow, "takeall")
    wow.execute("GossipFrame:Hide()")
    page(
        wow,
        "Reward",
        "QUEST_COMPLETE",
        questID=62,
        title='"The Fargodeep Mine"',
        choices="{ { 2070, 1 }, { 4540, 1 } }",
    )
    assert wow.eval(f"{TW}.Running()") is False
    assert wow.eval(f"{TW}.Parts().foot:GetText()") == "Stopped at a reward choice: choose one."
    assert "reward" not in " ".join(calls(wow))
    # the player chooses: the note goes with the page's change, Hand in is theirs
    wow.execute(f"{TW}.Choose(1)")
    settle(wow)
    assert wow.eval(f"{TW}.Parts().foot:GetText()").startswith("You chose")
    # a run that the player interrupts with a button of theirs
    gossip(wow, '{ { questID = 62, title = "The Fargodeep Mine", isComplete = true } }', "{}")
    wow.execute("Mock.npcCalls = {}")
    wow.execute(
        f"for _, b in ipairs({TW}.page.buttons) do if b.id == 'takeall' then {TW}.Press(b) end end"
        f"; for _, b in ipairs({TW}.page.buttons) do if b.id == 'farewell' then {TW}.Press(b) end end"
    )
    assert wow.eval(f"{TW}.Running()") is False
    assert wow.errors == []


def test_hand_in_and_take_the_next_step_from_the_same_person(wow: WowRuntime):
    boot(wow)
    dughan(wow)
    page(wow, "Reward", "QUEST_COMPLETE", title='"The Fargodeep Mine"', questID=62, choices="{}")
    assert buttons(wow) == {"notnow": True, "handnext": True, "handin": True}
    assert wow.eval(f"{TW}.page.next.questID") == 76
    texts = [t.GetText(t) for t in wow.eval(f"{TW}.Parts().texts").values() if t.IsShown(t)]
    # the board's card: its label in small capitals, the quest, its level, that it fits
    assert "next from them" in [t.lower() for t in texts]
    nxt = [t for t in texts if t.endswith(" · fits you")]
    assert len(nxt) == 1 and "level " in nxt[0]
    press(wow, "handnext")
    assert calls(wow) == ["reward 0"]
    # the game shows the next quest's offer within one frame: accepted when the game takes it
    wow.execute(
        """QuestFrameRewardPanel:Hide(); Mock.questFrame.title = "The Jasperlode Mine"
        Mock.questFrame.questID = 76; QuestFrameDetailPanel:Show()"""
    )
    wow.fire("QUEST_DETAIL")
    settle(wow)
    assert calls(wow) == ["reward 0", "accept"]
    assert wow.eval(f"{TW}.Running()") is False
    # another giver's quest after a hand-in is not taken
    page(wow, "Reward", "QUEST_COMPLETE", title='"The Fargodeep Mine"', questID=62, choices="{}")
    wow.execute("Mock.npcCalls = {}")
    press(wow, "handnext")
    wow.execute(
        """QuestFrameRewardPanel:Hide(); Mock.questFrame.title = "Other"
        Mock.questFrame.questID = 11; QuestFrameDetailPanel:Show()"""
    )
    wow.fire("QUEST_DETAIL")
    settle(wow)
    assert calls(wow) == ["reward 0"]
    assert wow.eval(f"{TW}.Running()") is False
    assert wow.errors == []


def test_a_reward_choice_names_the_best_for_you(wow: WowRuntime):
    boot(wow)
    # two choices the game knows; the second the character cannot use
    page(
        wow,
        "Reward",
        "QUEST_COMPLETE",
        title='"X"',
        questID=60,
        choices="{ { 2070, 1 }, { 4540, 1, false } }",
    )
    cards = [c for c in wow.eval(f"{TW}.Parts().choices").values() if c.IsShown(c)]
    assert len(cards) == 2
    assert cards[1].tag.GetText(cards[1].tag) == "you cannot use it"
    for c in cards:
        meta = c.meta.GetText(c.meta)
        assert "auction house unknown" in meta or ":" in meta  # a price, or none known
    assert wow.errors == []


def test_accept_and_route_there_routes_once_the_quest_is_in_the_log(wow: WowRuntime):
    boot(wow)
    dughan(wow)
    page(wow, "Detail", "QUEST_DETAIL", title='"The Jasperlode Mine"', questID=76)
    assert buttons(wow) == {"notnow": True, "accept": True}  # no Route: no route button
    assert wow.eval(f"{TW}.Parts().foot:GetText()").startswith("Your quest log: ")
    wow.execute(
        """Ran = nil
        Bastians:RegisterAction(Bastians:GetModule('Quests'), { id = 'route.to', label = 'Route to',
          types = { 'quest' }, order = 1, run = function(ref) Ran = ref end })"""
    )
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    page(wow, "Detail", "QUEST_DETAIL", title='"The Jasperlode Mine"', questID=76)
    assert buttons(wow) == {"notnow": True, "acceptroute": True, "accept": True}
    press(wow, "acceptroute")
    assert calls(wow) == ["accept"]
    assert wow.eval("Ran") is None  # not before the quest is in the log
    wow.execute(
        "Mock.questLog[#Mock.questLog + 1] = { questID = 76, title = 'The Jasperlode Mine',"
        " level = 9, complete = false, objectives = {} }"
    )
    wow.fire("QUEST_ACCEPTED", 76)
    wow.fire("QUEST_LOG_UPDATE")
    settle(wow)
    wow.advance(0.5)
    wow.run_frames(10)
    assert wow.eval("Ran") == "quest:76"
    assert wow.errors == []


def test_where_the_rest_can_come_from_is_pure(core: WowRuntime):
    core.start(QUESTS)
    core.execute(
        f"""SRC = {T}.Sources({{ itemID = 2589, need = 60, have = 20, short = 40 }}, {{
          level = 10,
          alts = {{ {{ name = "Bankalt", bags = 40, bank = 15, read = 7, canMail = true }} }},
          price = {{ each = 25, age = 7200 }},
          droppers = {{ {{ ref = "npc:1", chance = 12 }}, {{ ref = "npc:2" }}, {{ ref = "npc:3", chance = 45.5, levelLo = 11 }},
            {{ ref = "npc:4", chance = 90, levelLo = 30 }} }} }})"""
    )
    kinds = [(s.kind, s.name or s.ref or s.sum) for s in core.eval("SRC").values()]
    # the other characters, the auction house for what is missing, the droppers in reach by odds,
    # an unknown chance last and never as 0; one far above the character is out of reach
    assert kinds == [
        ("alt", "Bankalt"),
        ("ah", 1000),
        ("drop", "npc:3"),
        ("drop", "npc:1"),
        ("drop", "npc:2"),
    ]
    assert (
        core.eval(f"#{T}.Sources({{ need = 2, have = 2, short = 0 }}, {{}})") == 0
    )  # nothing short
    assert core.eval(f"{T}.Sources({{ need = 2, short = 1 }}, {{}})[1].kind") == "none"
    # an unknown count in the bags: what is missing is not known, so no sum
    core.execute(f"SRC = {T}.Sources({{ need = 2 }}, {{ price = {{ each = 5 }} }})")
    assert core.eval("SRC[1].kind, SRC[1].sum") == ("ah", None)
    assert core.eval(f"{T}.Age(90)") == ("min", 1)
    assert core.eval(f"{T}.Age(7300)") == ("h", 2)
    assert core.eval(f"{T}.Age(200000)") == ("days", 2)
    assert core.eval(f"{T}.Age(nil)") is None


BANKALT = """{ name = "Bankalt", realm = "Mock Realm", class = "WARRIOR", faction = "Alliance",
  level = 20, bags = { { 2589, 40 } }, bagsAt = GetServerTime() - 172800, bank = { { 2589, 15 } } }"""


def donation(wow: WowRuntime, item: int = 2589) -> None:
    """A donation of 60 Linen Cloth with 20 in the bags: the game disables its Continue."""
    wow.execute(f"Mock.bags[{item}] = 20; QuestFrameCompleteButton:Disable()")
    page(
        wow,
        "Progress",
        "QUEST_PROGRESS",
        title='"A Donation of Linen"',
        progress='"Sixty pieces."',
        questID=7791,
        required=f"{{ {{ {item}, 60 }} }}",
    )


def shown_texts(wow: WowRuntime) -> list[str]:
    return [t.GetText(t) for t in wow.eval(f"{TW}.Parts().texts").values() if t.IsShown(t)]


def test_a_donation_says_where_the_rest_can_come_from(wow: WowRuntime):
    wow.start(CORE, DATA, QUESTS, "Bastians_Alts")
    wow.run_frames(10)
    for pack in ("world", "items"):
        wow.execute(f'Bastians:GetService("data"):LoadPack("{pack}")')
    wow.advance(0.3)
    wow.execute("Bastians:GetModule('Quests.Talk'):Enable()")
    wow.execute(
        f"Bastians:GetModule('Alts').db.global.characters['Bankalt-Mock Realm'] = {BANKALT}"
        """; Bastians:ProvideService(Bastians:GetModule('Quests'), 'prices', {
            Price = function(_, id) if id == 2589 then return { median = 25, age = 7200 } end end })"""
    )
    donation(wow)
    texts = shown_texts(wow)
    # the board: the count large, what it is and how many are short beside it, a bar
    assert "20 of 60" in texts and any(t.endswith(" in your bags, 40 short") for t in texts)
    assert "where the rest can come from" in [t.lower() for t in texts]
    assert "Bankalt: bags 40, bank 15 (read 2 days ago)" in texts
    ah = [t for t in texts if t.startswith("The auction house: ")]
    assert len(ah) == 1 and ah[0].endswith("(2 h old)")
    drops = [t for t in texts if t.startswith("Dropped by ")]
    assert drops[0].startswith("Dropped by Hogger, level 11")  # the likeliest first
    assert len(drops) == 2
    bars = [b for b in wow.eval(f"{TW}.Parts().bars").values() if b.IsShown(b)]
    assert len(bars) == 1
    assert wow.errors == []


def test_a_donation_without_any_source_says_so(wow: WowRuntime):
    boot(wow)  # no Alts, no prices, an item nobody knows
    donation(wow, 999999)
    texts = shown_texts(wow)
    assert "Where to get it is not known." in texts
    assert not any(t.startswith("The auction house") for t in texts)
    assert wow.errors == []


def test_the_droppers_and_the_map_cut_are_pure(core: WowRuntime):
    core.start(QUESTS)
    core.execute(
        f"""D = {T}.Droppers({{ {{ ref = "a", chance = 5 }}, {{ ref = "b" }}, {{ ref = "c", chance = 50, levelLo = 30 }},
          {{ ref = "d", chance = 20 }}, {{ ref = "e", chance = 1 }} }}, 10)"""
    )
    assert [d.ref for d in core.eval("D").values()] == ["d", "a", "e"]  # in reach, by odds, three
    assert (
        len(core.eval(f"{T}.Droppers({{ {{ ref = 'c', levelLo = 30 }} }})")) == 1
    )  # level unknown
    # a cut holds every point with its margin, in the frame's shape, inside the map
    core.execute(
        f"X0, Y0, X1, Y1 = {T}.MapBox({{ {{ x = 0.4, y = 0.5 }}, {{ x = 0.6, y = 0.55 }} }}, 4, 1.5)"
    )
    x0, y0, x1, y1 = core.eval("X0, Y0, X1, Y1")
    assert x0 <= 0.36 and x1 >= 0.64 and y0 <= 0.46 and y1 >= 0.59
    assert abs((x1 - x0) * 1.5 / (y1 - y0) - 4) < 1e-6
    core.execute(f"X0, Y0, X1, Y1 = {T}.MapBox({{ {{ x = 0.99, y = 0.01 }} }}, 4, 1.5)")
    x0, y0, x1, y1 = core.eval("X0, Y0, X1, Y1")
    assert x0 >= 0 and x1 <= 1 and y0 >= 0 and y1 <= 1
    assert core.eval(f"{T}.MapBox({{}}, 4, 1.5)") is None


def test_an_offer_names_the_droppers_and_where_it_is_done(wow: WowRuntime):
    boot(wow)
    for pack in ("world", "items"):
        wow.execute(f'Bastians:GetService("data"):LoadPack("{pack}")')
    wow.run_frames(5)
    page(wow, "Detail", "QUEST_DETAIL", title='"Wanted: Hogger"', questID=176)
    texts = shown_texts(wow)
    lower = [t.lower() for t in texts]
    # the board: a page's kind, Your task with the step's row, the droppers under it
    assert "your task" in lower and "huge gnoll claw, dropped by" in lower
    figures = [f for f in wow.eval(f"{TW}.Parts().figures").values() if f.IsShown(f)]
    assert len(figures) == 1
    fig = figures[0]
    assert fig.words.GetText(fig.words) == "Hogger"
    assert fig.sub.GetText(fig.sub).startswith("level 11")
    assert fig.odds.GetText(fig.odds) == "odds unknown"
    assert wow.eval(f"{TW}.Parts().figures[1].creature") == 448
    tasks = [b for b in wow.eval(f"{TW}.Parts().tasks").values() if b.IsShown(b)]
    assert [b.name.GetText(b.name) for b in tasks] == ["Huge Gnoll Claw"]
    assert tasks[0].count.GetText(tasks[0].count) == "0 of 1"
    assert "where" in lower and "you get" in lower
    cards = [c for c in wow.eval(f"{TW}.Parts().cards").values() if c.IsShown(c)]
    assert len(cards) == 3  # Your task, Where, You get
    # the giver (a poster) and the claw's places: names and how far (the mock has no map picture)
    assert "Wanted Poster: Right here; Huge Gnoll Claw: South-west, about 130 yards" in texts
    # docked beside the game's window the places come along (the mock has no picture: no map)
    wow.execute(f"{TW}.ShowGame()")
    settle(wow)
    assert wow.eval(f"{TW}.Docked()") == "asked"
    assert wow.eval("BastiansQuestTalkDock.map:IsShown()") is False
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    # a quest the data does not know: no droppers, no map
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    texts = shown_texts(wow)
    assert "Where is not known" in texts and not any(t.endswith(", dropped by") for t in texts)
    assert wow.errors == []


def test_switched_off_nothing_changes(wow: WowRuntime):
    boot(wow, on=False)
    assert wow.eval("Bastians:GetModule('Quests.Talk'):IsEnabled()") is False  # off by default
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    assert wow.eval(WIN) is None and wow.eval("QuestFrame:GetAlpha()") == 1
    # switched on in the middle of a talk it takes over, switched off it gives the window back
    wow.execute("Bastians:GetModule('Quests.Talk'):Enable()")
    wow.fire("QUEST_DETAIL")
    settle(wow)
    assert wow.eval(f"{WIN}:IsShown()") is True
    wow.execute("Bastians:GetModule('Quests.Talk'):Disable()")
    settle(wow)
    assert wow.eval(f"{WIN}:IsShown()") is False and wow.eval("QuestFrame:GetAlpha()") == 1
    assert wow.errors == []


FAKE_VOICE = """Played, NowIs = nil, nil
Bastians:ProvideService(Bastians:GetModule('Quests'), 'voice', {
  Can = function() return true end,
  Speak = function() return true end,
  Play = function(ref, opts) Played = { ref = ref, part = opts.part, text = opts.text }; return true end,
  Stop = function() NowIs = nil; return true end,
  Pause = function() NowIs.paused = true; return true end,
  Now = function() return NowIs end,
  ReadAlong = function(texts) if NowIs and NowIs.word then return { "<marked> " .. texts[1] } end end })"""


def test_the_voice_control_plays_the_pages_line_and_reads_along(wow: WowRuntime):
    """quests.md "The voice on the page" (QW8), through Core's voice service (the Orbiter's)."""
    tv = f"{MOD}.TalkVoice"
    boot(wow)
    offer = {
        "title": '"Kobold Candles"',
        "text": '"Kobold candles burn with a steady flame."',
        "questID": 60,
    }
    page(wow, "Detail", "QUEST_DETAIL", **offer)
    assert wow.eval(f"{tv}.Box():IsShown()") is False  # without the Orbiter: no control
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    wow.execute(FAKE_VOICE)
    page(wow, "Detail", "QUEST_DETAIL", **offer)
    box = f"{tv}.Box()"
    assert wow.eval(f"{box}:IsShown()") is True
    assert wow.eval(f"{box}.who:GetText()") == "Play the page's line"
    assert wow.eval(f"{box}.stop:IsShown()") is False
    wow.execute(f"{tv}.Toggle()")
    assert wow.eval("Played.ref, Played.part, Played.text") == (
        "quest:60",
        "accept",
        "Kobold candles burn with a steady flame.",
    )
    # the line plays: the control follows it, and the story is read along
    wow.execute(
        "NowIs = { ref = 'quest:60', part = 'accept', elapsed = 5, length = 10, word = 2, speaking = true }"
    )
    wow.run_frames(12)  # the control looks every 0.1 s
    assert wow.eval(f"{box}.who:GetText(), {box}.time:GetText()") == ("Spoken reads", "0:05 / 0:10")
    assert wow.eval(f"{box}.play.kind") == "pause" and wow.eval(f"{box}.stop:IsShown()") is True
    story = f"{TW}.Parts().story[1].fs"
    assert wow.eval(f"{story}:GetText()") == "<marked> Kobold candles burn with a steady flame."
    # a second click pauses, never a second start; the end gives the words back
    wow.execute(f"Played = nil; {tv}.Toggle()")
    assert wow.eval("Played") is None and wow.eval("NowIs.paused") is True
    wow.execute("NowIs = nil")
    wow.run_frames(12)  # the control looks every 0.1 s
    assert wow.eval(f"{story}:GetText()") == "Kobold candles burn with a steady flame."
    assert wow.eval(f"{box}.who:GetText()") == "Play the page's line"
    # the line of a list is the speaker's greeting
    assert (
        wow.eval(f"{tv}.LineOf({{ kind = 'gossip', creature = 240, text = 'Hi' }}).ref")
        == "npc:240"
    )
    assert wow.eval(f"{tv}.LineOf({{ kind = 'reward', quest = {{ id = 7 }} }}).part") == "complete"
    assert wow.eval(f"{tv}.Clock(75)") == "1:15"
    assert wow.errors == []


def test_the_games_window_with_ours_docked_beside_it(wow: WowRuntime):
    """quests.md "The window": where the game's window shows for a quest talk, the speaker's
    column docks beside it with one line that says why; a talk without a quest has no dock."""
    boot(wow)
    dock = f"{TW}.Docked()"
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    assert wow.eval(dock) is None
    wow.execute(f"{TW}.ShowGame()")
    settle(wow)
    assert wow.eval(dock) == "asked" and wow.eval(f"{WIN}:IsShown()") is False
    assert wow.eval("BastiansQuestTalkDock.title:GetText()") == "William Pestle"
    assert wow.eval(f"{TW}.Parts().speaker:GetParent() == BastiansQuestTalkDock") is True
    assert wow.eval(f"{TW}.Parts().game:IsShown()") is False  # the game's window shows already
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    assert wow.eval(dock) is None  # the talk is over
    # the next talk is ours: the column is back in the window
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    assert wow.eval(f"{WIN}:IsShown()") is True and wow.eval(dock) is None
    assert wow.eval(f"{TW}.Parts().speaker:GetParent() ~= BastiansQuestTalkDock") is True
    assert wow.eval(f"{TW}.Parts().game:IsShown()") is True
    # a quest page we do not know: docked, "new to us"
    wow.execute(
        "for _, n in ipairs({ 'Greeting', 'Detail', 'Progress', 'Reward' }) do _G['QuestFrame' .. n .. 'Panel']:Hide() end"
    )
    wow.fire("QUEST_DETAIL")
    settle(wow)
    assert wow.eval(dock) == "new"
    assert wow.eval("BastiansQuestTalkDock.why:GetText()").startswith("This step is new to us.")
    wow.execute("QuestFrame:Hide()")
    settle(wow)
    # in a fight: the game's window, ours docked
    wow.execute("Mock.combat = true")
    page(wow, "Detail", "QUEST_DETAIL", title='"X"', questID=60)
    assert wow.eval(dock) == "fight" and wow.eval("QuestFrame:GetAlpha()") == 1
    wow.execute("Mock.combat = false; QuestFrame:Hide()")
    settle(wow)
    # a guard: the game's window alone
    wow.execute(
        "Mock.gossip = { active = {}, available = {}, options = { { gossipOptionID = 1, name = 'The inn?' } } }"
        "; GossipFrame:Show()"
    )
    wow.fire("GOSSIP_SHOW")
    settle(wow)
    assert wow.eval(dock) is None
    assert wow.errors == []


def test_the_speakers_tools_and_note(wow: WowRuntime):
    boot(wow)
    wow.execute(
        """local Q = Bastians:GetModule('Quests')
        Bastians:RegisterAction(Q, { id = 'map.show', label = 'Show on map', short = 'Map',
          types = { 'npc' }, order = 1, run = function(ref) Shown = ref end })
        Bastians:RegisterAction(Q, { id = 'browser.open', label = 'Open', types = { 'npc' }, order = 2,
          run = function(ref) Opened = ref end })
        Bastians:RegisterDetailSection(Q, { id = 'notes.mine', title = 'My notes', types = { 'npc' },
          build = function() return { { text = 'Sells thread, cheap.' } } end })"""
    )
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    tools = wow.eval(f"{TW}.Parts().toolButtons")
    assert tools["map.show"].IsShown(tools["map.show"]) is True
    assert tools["browser.open"].IsShown(tools["browser.open"]) is True
    assert tools["notes.add"] is None  # no Notes: no Note
    wow.execute(f"{TW}.Parts().toolButtons['browser.open']:Click()")
    assert wow.eval("Opened") == "npc:253"
    assert wow.eval(f"{TW}.Parts().note:GetText()") == "Sells thread, cheap."
    assert wow.errors == []


def test_the_conversation_switch_passes_to_the_quest_window(wow: WowRuntime):
    """quests.md QW10: a profile that had the Orbiter's conversation on gets the quest window on;
    the Orbiter tells Core (Bastians:Inherit), Quests never reads the Orbiter's file."""
    wow.execute(
        "BastiansVoiceDB = { profiles = { Default = { modules = { Talk = { enabled = true } } } } }"
    )
    wow.start(CORE, DATA, QUESTS, "Bastians_Voice")
    wow.run_frames(10)
    assert wow.eval("Bastians:GetModule('Quests.Talk'):IsEnabled()") is True
    assert wow.eval("BastiansQuestsDB.profiles.Default.modules.Talk.enabled") is True
    assert wow.errors == []


def test_the_players_own_choice_of_the_quest_window_stands(wow: WowRuntime):
    wow.execute(
        "BastiansVoiceDB = { profiles = { Default = { modules = { Talk = { enabled = true } } } } }"
        "; BastiansQuestsDB = { profiles = { Default = { modules = { Talk = { enabled = false } } } } }"
    )
    wow.start(CORE, DATA, QUESTS, "Bastians_Voice")
    wow.run_frames(10)
    assert wow.eval("Bastians:GetModule('Quests.Talk'):IsEnabled()") is False
    assert wow.errors == []


def test_inherit_waits_for_a_module_that_is_not_there_yet(core: WowRuntime):
    assert core.eval("Bastians:Inherit('LateApp', 'enabled', true)") is False
    core.execute(
        "Bastians:NewModule('LateApp', { addon = 'Bastians_Core', defaults = { profile = { enabled = false, size = 2 } } })"
    )
    core.run_frames(5)
    assert core.eval("Bastians:GetModule('LateApp'):IsEnabled()") is True
    # a saved choice is never overwritten; a key without one takes the value
    assert core.eval("Bastians:Inherit('LateApp', 'enabled', false)") is False
    assert core.eval("Bastians:Inherit('LateApp', 'size', 5)") is True
    assert core.eval("Bastians:GetModule('LateApp').db.profile.size") == 5
    assert core.eval("Bastians:Inherit('LateApp', 'size', 7)") is False
    assert core.errors == []


def test_the_window_tells_the_suite_which_page_it_shows(wow: WowRuntime):
    boot(wow)
    wow.execute(
        "Heard = {}; Bastians:GetModule('Data'):On('BASTIANS_QUEST_TALK',"
        " function(_, _, kind) Heard[#Heard + 1] = kind or 'none' end)"
    )
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    assert list(wow.eval("Heard").values()) == ["offer", "none"]
    assert not any(
        "not in the catalogue" in line.text for line in wow.eval("Bastians:GetLog()").values()
    )
    assert wow.errors == []


def test_a_list_row_says_a_log_quests_progress(wow: WowRuntime):
    boot(wow)
    wow.execute(
        """Mock.gossip = { active = { { questID = 176, title = "The Fargodeep Mine" } }, available = {},
          options = {} }
        GossipFrame:Show()"""
    )
    wow.fire("GOSSIP_SHOW")
    settle(wow)
    row = wow.eval(f"{TW}.page.rows[1]")
    assert row.status == "log" and row.line == "0/1 Explore the Fargodeep Mine"
    sub = wow.eval(f"{TW}.Parts().rows[1].sub:GetText()")
    assert sub == "In your log - 0/1 Explore the Fargodeep Mine"
    assert wow.errors == []


def test_the_window_keeps_a_trace_and_never_steps_aside(wow: WowRuntime):
    """ "I clicked to accept it, then window closed ... but I dont have
    the quest"; the probe saw the game's window close without a click on any of its buttons. The
    window keeps a trace of its presses and of every end of a visit, a close by hand with the call
    that made it. It stands where the game's hidden quest window stands and never steps aside for
    it (Window.Dodge took that window for a panel)."""
    boot(wow)
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    assert wow.eval("BastiansQuestTalk:IsShown()") is True
    assert wow.eval("Bastians.UI.Windows.BastiansQuestTalk.dodged") is None
    assert wow.eval("select(2, BastiansQuestTalk:GetPoint(1)) == QuestFrame") is False
    press(wow, "accept")
    trace = list(wow.eval("Bastians:GetModule('Quests').db.global.questWindowTrace").values())
    assert any(
        "press accept accept -> true (game's button visible true enabled true)" in t for t in trace
    )
    # a close of ours: the game's window goes too, and the trace says who closed it
    wow.execute("Mock.npcCalls = {}")
    page(wow, "Detail", "QUEST_DETAIL", title='"Kobold Candles"', questID=60)
    wow.execute("BastiansQuestTalk:Hide()")
    settle(wow)
    trace = list(wow.eval("Bastians:GetModule('Quests').db.global.questWindowTrace").values())
    assert any(
        t.startswith(tuple("0123456789")) and "closed, the game's window goes too" in t
        for t in trace
    )
    assert len(trace) <= wow.eval(f"{TW}.TRACE_MAX")
    assert wow.errors == []
