"""A day in the player's language (Locale.lua B.FormatDay; data.md "Raid status", owner
26.11.2026: the month as a word, so no player reads 09.12. as 12 September)."""

import pytest
from harness import WowRuntime
from test_locales import LOCALES, registered

MONTHS = [f"{m}##month" for m in (
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
)]  # fmt: skip
LONG, SHORT = "{day} {month} {year}", "{day} {month}"


def day(wow: WowRuntime, iso: str, short: bool = False):
    arg = f"'{iso}'" if isinstance(iso, str) else "nil"
    return wow.eval(f"Bastians.FormatDay({arg}, {'true' if short else 'false'})")


def test_english_writes_the_day_the_short_month_and_the_year(wow: WowRuntime):
    wow.start("Bastians_Core")
    assert day(wow, "2026-12-09") == "9 Dec 2026"
    assert day(wow, "2026-12-09", short=True) == "9 Dec"
    assert day(wow, "2027-01-31") == "31 Jan 2027"
    assert day(wow, "2028-02-29") == "29 Feb 2028"  # a leap year
    assert wow.errors == []


@pytest.mark.parametrize(
    "iso", ["09.12.2026", "2026-9-12", "2026-13-01", "2026-00-10", "2026-02-29", "2026-04-31",
            "2026-12-00", "", "2026-12-09T00:00:00Z", None],
)  # fmt: skip
def test_what_is_no_day_gives_no_text(wow: WowRuntime, iso):
    wow.start("Bastians_Core")
    assert day(wow, iso) is None and day(wow, iso, short=True) is None


def test_german_puts_a_point_after_the_day(wow: WowRuntime):
    wow.execute("Mock.locale = 'deDE'")
    wow.start("Bastians_Core")
    assert day(wow, "2026-12-09") == "9. Dez. 2026"
    assert day(wow, "2026-03-01", short=True) == "1. März"
    assert wow.errors == []


@pytest.mark.parametrize("locale", ["deDE", *LOCALES])
def test_every_locale_names_twelve_months_and_both_orders(locale: str):
    strings = registered("Bastians_Core", locale)[locale]
    names = [strings.get(m) for m in MONTHS]
    assert all(names) and len(set(names)) == 12, names
    assert {"{day}", "{month}", "{year}"} <= set(_tokens(strings[LONG]))
    assert set(_tokens(strings[SHORT])) == {"{day}", "{month}"}


def _tokens(order: str) -> list[str]:
    import re

    return re.findall(r"\{\w+\}", order)
