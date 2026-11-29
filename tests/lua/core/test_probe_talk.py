"""The talk probe (ADR 0091, forever-api.md T1): what the game's quest and gossip windows do
during a visit, written beside the events, so the quest window can follow them. On the mock the
frames are made here: the record's shape and the commands are held, the game's answers are not."""

from harness import WowRuntime

RESULT = "BastiansProbeDB.results.talk"
FRAMES = """
for _, n in ipairs({ "QuestFrameGreetingPanel", "QuestFrameDetailPanel", "QuestFrameProgressPanel", "QuestFrameRewardPanel" }) do
  local f = CreateFrame("Frame", n, QuestFrame)
  f:Hide()
end
CLICKED = {}
for n, parent in pairs({
  QuestFrameAcceptButton = QuestFrameDetailPanel, QuestFrameDeclineButton = QuestFrameDetailPanel,
  QuestFrameCompleteButton = QuestFrameProgressPanel, QuestFrameGoodbyeButton = QuestFrameProgressPanel,
  QuestFrameCompleteQuestButton = QuestFrameRewardPanel, QuestFrameGreetingGoodbyeButton = QuestFrameGreetingPanel,
}) do
  local b = CreateFrame("Button", n, parent)
  b:SetScript("OnClick", function() CLICKED[#CLICKED + 1] = n end)
end
function IsQuestCompletable() return COMPLETABLE end
"""


def boot(wow: WowRuntime) -> WowRuntime:
    wow.start("Bastians_Core")
    wow.run_frames(5)
    wow.execute(FRAMES)
    wow.load_addon("Bastians_Probe")
    wow.fire("ADDON_LOADED", "Bastians_Probe")
    return wow


def lines(wow: WowRuntime) -> list:
    return list(wow.eval(f"{RESULT}.lines").values())


def test_a_donation_is_recorded_as_the_game_shows_it(wow: WowRuntime):
    boot(wow)
    wow.execute("SlashCmdList.BASTIANSPROBE('talk')")
    present = wow.eval(f"{RESULT}.present")
    assert present.QuestFrameProgressPanel is True and present.QuestFrameCompleteButton is True
    # gossip, the click, the progress page, no cloth
    wow.execute("GossipFrame:Show()")
    wow.fire("GOSSIP_SHOW")
    wow.execute("GossipFrame:Hide()")
    wow.fire("GOSSIP_CLOSED")
    wow.execute("COMPLETABLE = false; QuestFrameCompleteButton:Disable()")
    wow.execute("QuestFrame:Show(); QuestFrameProgressPanel:Show()")
    wow.fire("QUEST_PROGRESS")
    seen = [(ln.what, ln.name) for ln in lines(wow)]
    assert ("show", "GossipFrame") in seen and ("event", "GOSSIP_SHOW") in seen
    assert ("hide", "GossipFrame") in seen and ("show", "QuestFrameProgressPanel") in seen
    last = lines(wow)[-1]
    assert (last.what, last.name) == ("event", "QUEST_PROGRESS")
    assert list(last.shown.values()) == ["QuestFrame", "QuestFrameProgressPanel"]
    assert last.buttons.QuestFrameCompleteButton.enabled is False
    assert last.completable.ret[1] is False
    assert wow.errors == []


def test_hiding_pressing_and_stopping(wow: WowRuntime):
    boot(wow)
    wow.execute("SlashCmdList.BASTIANSPROBE('talk')")
    wow.execute("QuestFrame:Show(); QuestFrameDetailPanel:Show()")
    wow.execute("SlashCmdList.BASTIANSPROBE('talk hide')")
    assert wow.eval("QuestFrame:GetAlpha()") == 0 and wow.eval("GossipFrame:GetAlpha()") == 1
    wow.execute("SlashCmdList.BASTIANSPROBE('talk press accept')")
    assert list(wow.eval("CLICKED").values()) == ["QuestFrameAcceptButton"]
    press = next(ln for ln in lines(wow) if ln.what == "press")
    assert press.name == "QuestFrameAcceptButton" and press.ok is True
    wow.execute("SlashCmdList.BASTIANSPROBE('talk press nonsense')")
    wow.execute("SlashCmdList.BASTIANSPROBE('talk show')")
    assert wow.eval("QuestFrame:GetAlpha()") == 1
    count = len(lines(wow))
    wow.execute("SlashCmdList.BASTIANSPROBE('talk stop')")
    wow.fire("QUEST_FINISHED")
    assert len(lines(wow)) == count + 1  # the stop itself, nothing after it
    assert wow.eval(f"{RESULT}.stopped") is True
    assert wow.errors == []


def test_it_records_by_itself_and_notes_a_button_that_changes(wow: WowRuntime):
    """automatic probes over manual checks. No command: the first visit after
    the load starts the record; the game enabling Accept when the text has run is a line; an
    action the game blocks is a line; the record before is kept."""
    wow.execute(
        "BastiansProbeDB = { results = { talk = { at = 'before', lines = { { what = 'old' } } } } }"
    )
    boot(wow)
    wow.execute("QuestFrameAcceptButton:Disable(); QuestFrame:Show(); QuestFrameDetailPanel:Show()")
    wow.fire("QUEST_DETAIL")
    assert wow.eval("BastiansProbeDB.results.talkOld[1].at") == "before"
    assert lines(wow)[-1].buttons.QuestFrameAcceptButton.enabled is False
    wow.run_frames(30)
    count = len(lines(wow))
    wow.execute("QuestFrameAcceptButton:Enable()")
    wow.run_frames(30)  # the sampler looks four times a second
    change = lines(wow)[-1]
    assert len(lines(wow)) == count + 1 and (change.what, change.name) == ("change", "buttons")
    assert change.buttons.QuestFrameAcceptButton.enabled is True
    wow.fire("ADDON_ACTION_BLOCKED", "Bastians_Probe", "QuestFrame:Hide()")
    blocked = lines(wow)[-1]
    assert (blocked.what, blocked.addon, blocked.func) == (
        "blocked",
        "Bastians_Probe",
        "QuestFrame:Hide()",
    )
    # nothing is sampled once the quest window is gone
    wow.execute("QuestFrame:Hide()")
    count = len(lines(wow))
    wow.execute("QuestFrameAcceptButton:Disable()")
    wow.run_frames(30)
    assert len(lines(wow)) == count
    assert wow.errors == []


def test_the_strip_stands_in_for_the_games_window(wow: WowRuntime):
    boot(wow)
    wow.execute("SlashCmdList.BASTIANSPROBE('talk strip')")
    strip = "BastiansProbeTalkStrip"
    wow.execute("QuestFrameAcceptButton:Disable(); QuestFrame:Show(); QuestFrameDetailPanel:Show()")
    assert wow.eval("QuestFrame:GetAlpha()") == 0 and wow.eval("QuestFrame:IsShown()") is True
    assert wow.eval(f"{strip}:IsShown()") is True
    assert wow.eval(f"{strip}.text:GetText()") == "probe: offer"
    assert wow.eval(f"{strip}.buttons.accept:IsShown()") is True
    assert wow.eval(f"{strip}.buttons.accept:IsEnabled()") is False  # as the game's
    assert wow.eval(f"{strip}.buttons.continue:IsShown()") is False  # another page's button
    wow.execute("QuestFrameAcceptButton:Enable()")
    wow.run_frames(30)
    assert wow.eval(f"{strip}.buttons.accept:IsEnabled()") is True
    wow.execute(f"{strip}.buttons.accept:Click()")
    assert list(wow.eval("CLICKED").values()) == ["QuestFrameAcceptButton"]
    assert not any(ln.what == "gameclick" for ln in lines(wow))  # the probe's own press
    wow.execute("QuestFrameDeclineButton:Click()")  # the mouse found the invisible button
    assert lines(wow)[-1].what == "gameclick" and lines(wow)[-1].veiled is True
    # the game's own window for this visit, then everything back when it closes
    wow.execute(f"{strip}.game:Click()")
    assert wow.eval("QuestFrame:GetAlpha()") == 1
    wow.execute("QuestFrame:Hide()")
    assert wow.eval(f"{strip}:IsShown()") is False and wow.eval("QuestFrame:GetAlpha()") == 1
    # a greeting keeps the game's window: its quests are the game's own rows
    wow.execute("QuestFrameDetailPanel:Hide(); QuestFrame:Show(); QuestFrameGreetingPanel:Show()")
    assert wow.eval("QuestFrame:GetAlpha()") == 1
    assert wow.eval(f"{strip}.text:GetText()") == "probe: greeting (the game's window shows)"
    assert wow.errors == []
