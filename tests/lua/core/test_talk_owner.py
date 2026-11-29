"""Core's follower (ADR 0091, ADR 0092): the reader of the game's quest and gossip windows, and
one owner per talk: the enabled follower of the highest rank, kept to the talk's end."""

from harness import WowRuntime


def test_one_talk_one_owner(app: WowRuntime):
    app.execute(
        """
        F = Bastians.Follow
        Bastians:NewModule("Other", { addon = "Bastians_TestApp" })
        F.Register("Other", 1)
        F.Register("TestApp", 2)
        """
    )
    assert app.eval("F.Owns('TestApp')") is True
    assert app.eval("F.Owns('Other')") is False
    # the owner is kept to the talk's end, whatever is switched meanwhile
    app.execute("Bastians:GetModule('Other'):Disable()")
    assert app.eval("F.Owns('TestApp')") is True
    app.execute("Bastians:GetModule('Other'):Enable()")
    # the owner switched off mid-talk: the next ask gives the talk to the next one
    app.execute("Bastians:GetModule('TestApp'):Disable()")
    assert app.eval("F.Owns('Other')") is True
    app.execute("Bastians:GetModule('TestApp'):Enable()")
    assert app.eval("F.Owns('Other')") is True  # still this talk's
    # the talk is over: the next one is settled again at its first ask
    app.execute("F.Ended()")
    assert app.eval("F.Owns('TestApp')") is True
    assert app.errors == []
