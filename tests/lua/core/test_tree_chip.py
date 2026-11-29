"""A section's chip (Tree.lua putChip; data.md "Raid status" RS4): the badge's pill right after a
section's name, the rest of the heading after the pill, in the board's small capitals and in a
plain tree; a pooled row that drew a chip hides it for a row without one."""

from harness import WowRuntime


def tree(core: WowRuntime, caps: bool) -> None:
    core.execute(
        f"""local parent = CreateFrame("Frame", nil, UIParent)
        T = Bastians.UI.Tree(parent, {{ db = {{}}, capsSections = {str(caps).lower()} }})
        T.scroll:SetSize(400, 200)"""
    )


def drawn(core: WowRuntime) -> list[tuple]:
    out = []
    for f in core.eval("T.pool").values():
        if not f.IsShown(f) or f.row is None:
            continue
        chip = f.chip if f.chip is not None and f.chip.IsShown(f.chip) else None
        after = f.after if f.after is not None and f.after.IsShown(f.after) else None
        out.append(
            (
                str(f.row.id),
                chip.label.GetText(chip.label) if chip else None,
                after.GetText(after) if after else None,
                chip is not None and chip.GetLeft(chip) >= f.text.GetLeft(f.text),
            )
        )
    return out


def test_the_chip_stands_after_the_name_and_the_count_after_the_chip(core: WowRuntime):
    tree(core, caps=True)
    core.execute(
        """T:SetRows({
          { id = "a", kind = "section", title = "Onyxia's Lair", count = "0/9",
            suffix = "  unverified", chip = { text = "opens 9 Dec", token = "gold" },
            children = { { id = "a1", text = "step" } } },
          { id = "b", kind = "section", title = "The Deadmines", count = "1/3",
            children = { { id = "b1", text = "step" } } },
        })"""
    )
    rows = {r[0]: r for r in drawn(core)}
    _, chip, after, right_of_name = rows["a"]
    assert chip == "opens 9 Dec" and right_of_name is True
    assert "0/9" in after and "unverified" in after
    assert rows["b"][1] is None and rows["b"][2] is None  # no chip: one heading as before
    assert core.errors == []


def test_a_plain_tree_puts_the_chip_after_the_rows_head(core: WowRuntime):
    tree(core, caps=False)
    core.execute(
        """T:SetRows({
          { id = "a", kind = "section", text = "MOLTEN CORE  0/1", chipHead = "MOLTEN CORE",
            chipRest = "  0/1", chip = { text = "not announced" } },
          { id = "b", kind = "section", text = "BLACKWING LAIR", chip = { text = "not announced" } },
        })"""
    )
    rows = {r[0]: r for r in drawn(core)}
    assert rows["a"][1:3] == ("not announced", "  0/1")
    assert rows["b"][1:3] == ("not announced", None)  # without a head of its own: after the text
    # the same pooled rows, now without chips: none is left over
    core.execute(
        """T:SetRows({ { id = "c", kind = "section", text = "ZUL'GURUB" },
          { id = "d", kind = "section", text = "NAXXRAMAS" } })"""
    )
    assert [(r[1], r[2]) for r in drawn(core)] == [(None, None), (None, None)]
    assert core.errors == []
