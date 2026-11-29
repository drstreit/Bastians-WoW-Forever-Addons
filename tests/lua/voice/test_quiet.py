"""The quiet talk (voice.md "The quiet talk", ADR 0092): the Wanderer's quests by a nod. The game's
quest window runs invisible; the quest is heard (Spoken) or read in subtitles; a nod, /no or the
keys press the game's own buttons through Core's follower. The model is pure."""

from harness import WowRuntime

CORE, DATA, QUESTS, VOICE = "Bastians_Core", "Bastians_Data", "Bastians_Quests", "Bastians_Voice"
SPOKEN = ("Spoken", "Spoken_Quests", "Spoken_Places", "Spoken_Readables", "Spoken_NPCs")
V = "Bastians:GetModule('Voice')"
Q = f"{V}.Quiet"
M = f"{V}.QuietModel"
OFFER = {
    "title": '"Kobold Candles"',
    "text": '"Kobold candles burn with a steady flame."',
    "objectives": '"Bring 8 Kobold Candles."',
    "questID": 999,  # the Spoken test double has no line for 999
}


def boot(wow: WowRuntime, *addons: str, on: bool = True) -> WowRuntime:
    wow.start(*(addons or (CORE, DATA, *SPOKEN, VOICE)))
    wow.run_frames(10)
    wow.advance(0.3)
    if on:
        wow.execute("Bastians:GetModule('Voice.Quiet'):Enable()")
    wow.execute(
        'Mock.unitNames.npc = "Marshal Dughan"; Mock.guids = { npc = "Creature-0-1-0-1-240-0000ABCD" }'
    )
    return wow


def settle(wow: WowRuntime) -> None:
    wow.run_frames(5)
    wow.advance(0.1)
    wow.run_frames(5)


def page(wow: WowRuntime, panel: str, event: str, **frame) -> None:
    """The game shows one of its quest pages: the data, the panel, then the event."""
    fields = "; ".join(f"Mock.questFrame.{k} = {v}" for k, v in frame.items())
    if fields:
        wow.execute(fields)
    wow.execute(
        "for _, n in ipairs({ 'Greeting', 'Detail', 'Progress', 'Reward' }) do "
        "_G['QuestFrame' .. n .. 'Panel']:Hide() end "
        f"QuestFrame:Show(); QuestFrame{panel}Panel:Show()"
    )
    wow.fire(event)
    settle(wow)


def calls(wow: WowRuntime) -> list[str]:
    return list(wow.eval("Mock.npcCalls").values())


def subtitle(wow: WowRuntime):
    return wow.eval(f"{Q}.Subtitle.Texts()")


def trace(wow: WowRuntime) -> list[str]:
    return list((wow.eval(f"{V}.db.global.quietTrace") or {}).values())


def test_the_model_is_pure(core: WowRuntime):
    core.start(VOICE)
    # which pages are quiet: a quest's page; a list of quests only, one of them to do
    assert core.eval(f"{M}.Takes({{ page = 'offer' }})") is True
    assert core.eval(f"{M}.Takes({{ page = 'unknown' }})") is False
    vendor = "{ page = 'gossip', options = { { id = 1 } }, available = { { questID = 5 } } }"
    assert core.eval(f"{M}.Takes({vendor})") is False
    only = "{ page = 'gossip', options = {}, available = { { questID = 5 } } }"
    assert core.eval(f"{M}.Takes({only})") is True
    busy = "{ page = 'gossip', options = {}, active = { { questID = 5 } } }"
    assert core.eval(f"{M}.Takes({busy})") is False  # in the log, not yet complete
    # the queue: hand-ins first, then the quests to take, the skipped left out
    core.execute(
        "R = { page = 'greeting', "
        "active = { { index = 1, title = 'Old' }, { index = 2, title = 'Done', complete = true } }, "
        "available = { { index = 1, title = 'New' }, { index = 2, title = 'Other' } } }"
        f"; S = {{}}; {M}.Skip(S, nil, 'New')"
    )
    rows = [(r.what, r.id, r.title) for r in core.eval(f"{M}.Queue(R, S)").values()]
    assert rows == [("active", 2, "Done"), ("available", 2, "Other")]

    # what a yes and a no do on a quest's page
    def yes(read: str):
        return core.eval(f"{M}.Answer({read}, 'yes')")

    on, off = "{ visible = true, enabled = true }", "{ visible = true, enabled = false }"
    assert yes(f"{{ page = 'offer', buttons = {{ accept = {on} }} }}").press == "accept"
    assert yes(f"{{ page = 'offer', buttons = {{ accept = {off} }} }}").wait == "accept"
    assert yes(f"{{ page = 'progress', buttons = {{ continue = {off} }} }}").missing is True
    assert yes("{ page = 'reward', choices = { {}, {} } }").ring is True
    one = yes(f"{{ page = 'reward', choices = {{ {{}} }}, buttons = {{ complete = {on} }} }}")
    assert (one.choose, one.press) == (1, "complete")
    assert core.eval(f"{M}.Answer({{ page = 'offer' }}, 'no').press") == "decline"
    assert core.eval(f"{M}.Answer({{ page = 'reward' }}, 'no').press") == "close"
    assert core.eval(f"{M}.Answer({{ page = 'gossip' }}, 'yes')") is None
    # the subtitles: sentences gathered up to 160 characters, read at 15 a second, 2.5 s at least
    core.execute(f"C = {M}.Chunks('Hello there.  Kobolds took the mine! Bring 8 candles.')")
    assert core.eval("#C, C[1].text") == (1, "Hello there. Kobolds took the mine! Bring 8 candles.")
    assert abs(core.eval("C[1].seconds") - 52 / 15) < 1e-9
    assert core.eval(f"{M}.Chunks('Hi.')[1].seconds") == 2.5
    core.execute(f"C = {M}.Chunks(string.rep('word ', 50) .. 'end.')")
    assert core.eval("#C") == 2 and core.eval("#C[1].text <= 160 and #C[2].text <= 160") is True
    assert core.eval(f"#{M}.Chunks(nil)") == 0
    # what is missing; an unknown count stays unknown
    core.execute(
        f"X = {M}.Missing({{ required = {{ {{ name = 'Wool Cloth', need = 60, have = 12 }}, "
        "{ name = 'Linen', need = 2 }, { name = 'Done', need = 1, have = 1 } } })"
    )
    assert core.eval("#X, X[1].have, X[2].have") == (2, 12, None)
    assert core.eval(f"{M}.Part('reward'), {M}.Part('gossip')") == ("complete", None)


def test_the_subtitles_run_chunk_by_chunk_and_end_with_the_hint(wow: WowRuntime):
    boot(wow)
    wow.execute(
        f"{Q}.Subtitle.Play('Marshal Dughan', {M}.Chunks("
        "'Kobolds have taken the mine. ' .. string.rep('Candles burn there. ', 9)), 'Nod to accept')"
    )
    first = subtitle(wow)
    assert first.name == "Marshal Dughan" and first.text.startswith("Kobolds") and first.hint == ""
    wow.advance(15)
    last = subtitle(wow)
    assert last.text != first.text and last.hint == "Nod to accept"
    assert wow.eval("BastiansQuietSubtitle:IsMouseEnabled()") is False  # it takes no mouse
    # its place: 18 % of the screen's height above the bottom where Spoken's frame does not stand
    assert wow.eval("(BastiansQuietSubtitle:GetPoint(1))") == "BOTTOM"
    assert wow.eval("select(2, BastiansQuietSubtitle:GetPoint(1)) == UIParent") is True
    # the player's spot wins
    wow.execute(
        "Bastians:GetModule('Voice.Quiet').db.profile.subtitlePoint = { x = 400, y = 300 }"
        f"; {Q}.Subtitle.Place()"
    )
    assert wow.eval("(BastiansQuietSubtitle:GetPoint(1))") == "CENTER"
    assert wow.errors == []


def test_an_offer_without_a_line_is_read_and_taken_by_a_nod(wow: WowRuntime):
    boot(wow)
    wow.execute("QuestFrameAcceptButton:Disable()")  # the game: until the quest's text has run
    page(wow, "Detail", "QUEST_DETAIL", **OFFER)
    assert wow.eval("QuestFrame:IsShown()") is True and wow.eval("QuestFrame:GetAlpha()") == 0
    shown = subtitle(wow)
    assert shown.name == "Marshal Dughan" and "Kobold candles" in shown.text
    wow.execute("DoEmote('NOD', 'npc')")  # a typed /nod is the game's emote
    settle(wow)
    assert calls(wow) == []  # Accept is still disabled: the nod waits
    wow.execute("QuestFrameAcceptButton:Enable()")
    wow.advance(0.3)
    assert calls(wow) == ["accept"]
    done = subtitle(wow)
    assert done.name == "Accepted: Kobold Candles" and done.text == "Bring 8 Kobold Candles."
    wow.execute("QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    assert wow.eval("QuestFrame:GetAlpha()") == 1
    assert any("yes (emote)" in t for t in trace(wow))
    assert any("pressed accept" in t for t in trace(wow))
    assert wow.errors == []


def test_an_offer_with_a_line_is_heard_and_the_yes_key_nods(wow: WowRuntime):
    boot(wow)
    page(wow, "Detail", "QUEST_DETAIL", **{**OFFER, "questID": 176})
    assert subtitle(wow) is None  # no subtitles of ours under a line
    wow.advance(0.6)  # Spoken's autoplay did not start it: the Orbiter does, once
    q = list(wow.eval("Spoken:GetQueue()").values())
    assert len(q) == 1 and q[0].questID == 176
    wow.advance(1)
    assert len(list(wow.eval("Spoken:GetQueue()").values())) == 1  # never twice
    wow.execute(f"{Q}.Yes()")
    settle(wow)
    assert list(wow.eval("Mock.emotes").values())[-1].token == "NOD"  # the key nods at the giver
    assert calls(wow) == ["accept"]
    assert wow.errors == []


def test_no_the_pause_key_and_a_fight_show_the_games_window(wow: WowRuntime):
    boot(wow)
    page(wow, "Detail", "QUEST_DETAIL", **OFFER)
    wow.execute("DoEmote('NO')")
    settle(wow)
    assert wow.eval("QuestFrame:IsShown()") is False  # the game's Decline
    wow.fire("QUEST_FINISHED")
    settle(wow)
    assert wow.eval("QuestFrame:GetAlpha()") == 1
    # Shift held as a talk begins: the game's window this time
    wow.execute("Mock.shift = true")
    page(wow, "Detail", "QUEST_DETAIL", **OFFER)
    assert wow.eval("QuestFrame:GetAlpha()") == 1 and subtitle(wow) is None
    wow.execute("Mock.shift = false; QuestFrame:Hide()")
    wow.fire("QUEST_FINISHED")
    settle(wow)
    # a fight: nothing of the game's is hidden
    wow.execute("Mock.combat = true")
    page(wow, "Detail", "QUEST_DETAIL", **OFFER)
    assert wow.eval("QuestFrame:GetAlpha()") == 1
    assert any("game: fight" in t for t in trace(wow))
    assert wow.errors == []


def test_the_donation_names_what_is_missing(wow: WowRuntime):
    boot(wow)
    wow.execute("Mock.bags = { [2592] = 12 }; QuestFrameCompleteButton:Disable()")
    page(
        wow,
        "Progress",
        "QUEST_PROGRESS",
        title='"A Donation of Wool"',
        progress='"Sixty pieces clothe a sentinel."',
        questID=7792,
        required="{ { 2592, 60 } }",
    )
    wow.execute("DoEmote('NOD')")
    settle(wow)
    assert calls(wow) == []  # the game does not take it yet
    assert "12 of 60" in subtitle(wow).hint
    wow.execute("QuestFrameCompleteButton:Enable(); DoEmote('NOD')")
    settle(wow)
    assert calls(wow) == ["continue"]  # the game's Continue: the cloth is there
    assert wow.errors == []


def test_a_list_goes_hand_ins_first_and_a_no_skips(wow: WowRuntime):
    boot(wow)
    wow.execute(
        "Mock.greeting = { active = { { title = 'Done', complete = true } }, "
        "available = { { title = 'First' }, { title = 'Second' } } }"
    )
    page(wow, "Greeting", "QUEST_GREETING")
    assert calls(wow) == ["greeting active 1"]
    page(wow, "Detail", "QUEST_DETAIL", **{**OFFER, "title": '"First"'})
    wow.execute("DoEmote('NO')")  # the game's Decline closes the window
    settle(wow)
    wow.execute("Mock.greeting.active = {}")
    page(wow, "Greeting", "QUEST_GREETING")
    assert calls(wow)[-1] == "greeting available 2"  # First is left behind, Second is next
    assert wow.errors == []


def test_a_vendor_with_a_quest_shows_the_games_gossip(wow: WowRuntime):
    boot(wow)
    wow.execute(
        "Mock.gossip = { active = {}, available = { { questID = 33, title = 'Wolves' } }, "
        "options = { { gossipOptionID = 1, name = 'Let me browse your goods.' } } }"
    )
    wow.execute("GossipFrame:Show()")
    wow.fire("GOSSIP_SHOW")
    settle(wow)
    assert wow.eval("GossipFrame:GetAlpha()") == 1 and calls(wow) == []
    assert wow.errors == []


def test_quests_window_on_as_well_takes_the_talk(wow: WowRuntime):
    boot(wow, CORE, DATA, *SPOKEN, QUESTS, VOICE)
    wow.execute("Bastians:GetModule('Quests.Talk'):Enable()")
    page(wow, "Detail", "QUEST_DETAIL", **OFFER)
    assert wow.eval("BastiansQuestTalk:IsShown()") is True
    assert subtitle(wow) is None
    wow.execute("DoEmote('NOD')")
    settle(wow)
    assert calls(wow) == []  # the quiet talk does not answer a talk it does not own
    assert wow.errors == []


def test_switched_off_and_on_at_runtime(wow: WowRuntime):
    boot(wow)
    page(wow, "Detail", "QUEST_DETAIL", **OFFER)
    wow.execute("Bastians:GetModule('Voice.Quiet'):Disable()")
    settle(wow)
    assert wow.eval("QuestFrame:GetAlpha()") == 1 and subtitle(wow) is None
    wow.execute("DoEmote('NOD')")
    settle(wow)
    assert calls(wow) == []
    wow.execute("Bastians:GetModule('Voice.Quiet'):Enable()")
    wow.fire("QUEST_DETAIL")
    settle(wow)
    assert wow.eval("QuestFrame:GetAlpha()") == 0
    assert wow.errors == []


def test_without_spoken_the_words_carry_everything(wow: WowRuntime):
    boot(wow, CORE, DATA, VOICE)
    page(wow, "Detail", "QUEST_DETAIL", **{**OFFER, "questID": 176})
    assert "Kobold candles" in subtitle(wow).text
    wow.execute("QuestFrameAcceptButton:Enable()")
    wow.execute(f"{Q}.Yes()")
    settle(wow)
    assert calls(wow) == ["accept"]
    assert wow.errors == []


def test_a_hand_in_with_three_rewards_opens_the_ring(wow: WowRuntime):
    boot(wow)
    page(
        wow,
        "Reward",
        "QUEST_COMPLETE",
        title='"Wolves"',
        reward='"Well done."',
        questID=999,
        choices="{ { 2589, 1 }, { 2592, 1 }, { 765, 1 } }",
    )
    wow.advance(3)  # the giver's words have run: the hint
    assert "choose your reward" in subtitle(wow).hint
    wow.execute("DoEmote('NOD')")
    settle(wow)
    assert wow.eval("BastiansQuietRewards:IsShown()") is True
    assert wow.eval("BastiansQuietRewards.ring.items[2].texture") is not None
    assert wow.eval("BastiansQuietRewards.ring.wedges[2].tinted") is False  # its own colours
    # /no closes the ring; the hand-in waits for the next nod
    wow.execute("DoEmote('NO')")
    settle(wow)
    assert wow.eval("BastiansQuietRewards:IsShown()") is False and calls(wow) == []
    wow.execute("DoEmote('NOD')")
    settle(wow)
    wow.execute("BastiansQuietRewards.ring.wedges[2]:Click()")
    settle(wow)
    assert wow.eval("QuestInfoFrame.itemChoice") == 2
    assert calls(wow)[-1] == "reward 2"
    assert wow.eval("BastiansQuietRewards:IsShown()") is False
    assert wow.errors == []


def test_one_reward_is_taken_with_the_hand_in(wow: WowRuntime):
    boot(wow)
    page(
        wow,
        "Reward",
        "QUEST_COMPLETE",
        title='"Wolves"',
        reward='"Well done."',
        questID=999,
        choices="{ { 2589, 1 } }",
    )
    wow.execute("DoEmote('NOD')")
    settle(wow)
    assert calls(wow)[-1] == "reward 1"
    assert wow.errors == []


def test_the_wanderer_has_the_quiet_talk_and_a_nod_ticks_the_bonus(wow: WowRuntime):
    boot(wow, on=False)
    assert wow.eval("Bastians:GetModule('Voice.Quiet'):IsEnabled()") is False  # off by default
    wow.execute("Bastians.UI.Settings.ApplyPlay('wanderer')")
    assert wow.eval("Bastians:GetModule('Voice.Quiet'):IsEnabled()") is True
    steps = {s.id: s for s in wow.eval("Bastians.UI.Welcome.Steps('wanderer')").values()}
    assert steps["nod"].bonus is True and steps["nod"].done is False
    page(wow, "Detail", "QUEST_DETAIL", **OFFER)
    wow.execute("QuestFrameAcceptButton:Enable(); DoEmote('NOD')")
    settle(wow)
    steps = {s.id: s for s in wow.eval("Bastians.UI.Welcome.Steps('wanderer')").values()}
    assert steps["nod"].done is True
    assert wow.errors == []
