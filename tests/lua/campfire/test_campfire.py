"""Bastian's Campfire (campfire.md, plan-second-wave.md S5): the model (brackets, the card's states,
the beacon's message and expiry, the chat pickup, the planner's rows), the card on the auras, the
warmth's words and events, the camp ring through Core's ring registry and Gestures, the beacon
through Comm with its map layer, the planner view, the public API, and life without the optional
apps."""

from harness import WowRuntime

CORE, DATA, GESTURES, CAMP = (
    "Bastians_Core",
    "Bastians_Data",
    "Bastians_Gestures",
    "Bastians_Campfire",
)
MOD = "Bastians:GetModule('Campfire')"
M = f"{MOD}.Model"
CAMPDATA = f"{MOD}.Camp"
W = f"{MOD}.Watch"
CARD = f"{MOD}.Card"
BEACON = f"{MOD}.Beacon"
RING = f"{MOD}.CampRing"
PLAN = f"{MOD}.Planner"
NEARBY, RESTING, STAMINA, MANA = 1283391, 1229739, 1230124, 1230587


def boot(wow: WowRuntime, *addons: str) -> WowRuntime:
    wow.start(*(addons or (CORE, DATA, GESTURES, CAMP)))
    wow.run_frames(5)
    return wow


def errors(wow: WowRuntime) -> list[str]:
    return wow.errors + [
        line.text
        for line in wow.eval("Bastians:GetLog()").values()
        if line.level == "error" and "registered no data" not in line.text
    ]


def auras(wow: WowRuntime, lua_list: str) -> None:
    wow.execute(f"Mock.auras = {lua_list}")
    wow.fire("UNIT_AURA", "player", {})
    wow.run_frames(2)


# ---- the model -----------------------------------------------------------------------------------


def test_brackets_give_the_literal_value_and_nil_beyond_or_unknown(wow: WowRuntime):
    boot(wow)
    mana = f"{CAMPDATA}.BENEFITS.mana.levels"
    assert wow.eval(f"{M}.Value({mana}, 15)") == 10  # Campfire Tooltips' live check: 10 at 15
    assert wow.eval(f"{M}.Value({mana}, 23)") == 10
    assert wow.eval(f"{M}.Value({mana}, 24)") == 15
    assert wow.eval(f"{M}.Value({mana}, 60)") == 29
    assert wow.eval(f"{M}.Value({mana}, 61)") is None
    assert wow.eval(f"{M}.Value({mana}, nil)") is None
    attack = f"{CAMPDATA}.BENEFITS.attack.levels"
    assert wow.eval(f"{M}.Value({attack}, 15)") == 20  # Lodestone at 15: 20 (the same source)
    lute = wow.eval(f"{M}.Values({CAMPDATA}.BENEFITS.lute, 35)")
    assert (lute.armor, lute.attributes, lute.resistances) == (163, 7, 6)


def test_every_feature_and_kit_has_its_item_spell_skill_and_a_known_benefit(wow: WowRuntime):
    boot(wow)
    features = list(wow.eval(f"{CAMPDATA}.FEATURES").values())
    assert len(features) == 36
    for f in features:
        assert f.item and f.spell and f.skill and f.rank in (20, 140, 300)
        assert f.tier == (3 if f.rank >= 300 else 2 if f.rank >= 140 else 1)
        assert (f.blueprint is None) == (f.rank == 20)
        if f.benefit:
            assert wow.eval(f"{CAMPDATA}.BENEFITS['{f.benefit}'] ~= nil")
    kits = list(wow.eval(f"{CAMPDATA}.KITS").values())
    assert [k.size for k in kits] == [3, 5, 10]
    assert wow.eval(f"{CAMPDATA}.BY_AURA[{STAMINA}]") == "stamina"
    assert wow.eval(f"{CAMPDATA}.BY_SPELL[1307259].name") == "Mana Well"


def card(wow: WowRuntime, inp: str):
    return wow.eval(f"{M}.Card({inp})")


def test_the_card_can_be_dragged_and_keeps_its_place(wow: WowRuntime):
    """ "the camp fire window should be movable"."""
    boot(wow)
    wow.execute(
        f"{CARD}.Refresh = {CARD}.Refresh; {W}.Card = function() return {{ show = true, state = 'near', could = {{}}, have = {{}} }} end"
    )
    wow.execute(f"{CARD}.Refresh()")
    frame = wow.eval("BastiansCampfireCard")
    assert frame.IsMovable(frame) is True
    assert frame.GetFrameStrata(frame) == "FULLSCREEN_DIALOG"  # newly opened: over the windows
    assert frame.raisedAt is not None
    assert frame.GetScript(frame, "OnDragStart") is not None
    wow.execute(
        """local f = BastiansCampfireCard
        f:ClearAllPoints()
        f:SetPoint('BOTTOMLEFT', UIParent, 'BOTTOMLEFT', 120, 80)
        f:GetScript('OnDragStop')(f)"""
    )
    saved = wow.eval(f"{MOD}.db.profile.cardPos")
    assert list(saved.values()) == ["BOTTOMLEFT", "BOTTOMLEFT", 120, 80]
    assert wow.errors == []


def test_the_card_goes_near_warming_warm_fading_and_lingers_a_minute(wow: WowRuntime):
    boot(wow)
    c = card(wow, "{ now = 100, nearby = true, buffs = {}, carried = {} }")
    assert (c.state, c.show) == ("near", True)
    c = card(wow, "{ now = 100, nearby = true, resting = 142, buffs = {}, carried = {} }")
    assert (c.state, c.warmIn) == ("warming", 42)
    c = card(wow, "{ now = 100, nearby = true, resting = true, buffs = {}, carried = {} }")
    assert c.state == "warming" and c.warmIn is None
    c = card(
        wow, "{ now = 100, nearby = true, buffs = { stamina = 3700, mana = 2000 }, carried = {} }"
    )
    assert c.state == "warm" and c.left == 1900 and list(c.have.values()) == ["stamina", "mana"]
    c = card(wow, "{ now = 100, buffs = { stamina = 600 }, carried = {} }")
    assert c.state == "fading" and c.show is False
    c = card(wow, "{ now = 100, buffs = { stamina = true }, carried = {} }")
    assert c.state == "warm" and c.left is None  # an end the client did not give: unknown
    assert card(wow, "{ now = 150, seen = 100, buffs = {}, carried = {} }").show is True
    assert card(wow, "{ now = 161, seen = 100, buffs = {}, carried = {} }").show is False


def test_could_add_offers_only_what_the_camp_lacks_one_per_benefit(wow: WowRuntime):
    boot(wow)
    carried = (
        f"{{ {CAMPDATA}.BY_ITEM[279968], {CAMPDATA}.BY_ITEM[279940], {CAMPDATA}.BY_ITEM[279956],"
        f" {CAMPDATA}.BY_ITEM[279981] }}"
    )
    could = list(wow.eval(f"{M}.Could({carried}, {{ 'mana' }})").values())
    assert [f.name for f in could] == [
        "Toxin Study"
    ]  # of one benefit the best carried; the kit: no feature
    missing = list(wow.eval(f"{M}.Missing({{ 'stamina' }})").values())
    assert "stamina" not in missing and "tent" not in missing and "mana" in missing


def test_the_message_round_trip_and_what_a_receiver_refuses(wow: WowRuntime):
    boot(wow)
    wow.execute(
        f"P = {M}.Payload({{ map = 1429, x = 0.4, y = 0.6, features = {{ 'stamina', 'nope' }},"
        f" since = 40 }}, 100)"
    )
    p = wow.eval("P")
    assert (p.v, p.map, p.age) == (1, 1429, 60)
    assert list(p.features.values()) == ["stamina"]
    fire = wow.eval(f"{M}.CleanCamp(P, 5000)")
    assert (fire.map, fire.x, fire.at, fire.size) == (1429, 0.4, 4940, None)
    for bad in (
        "{ v = 1, map = 1429, x = 1.5, y = 0.5 }",
        "{ v = 1, map = -3, x = 0.5, y = 0.5 }",
        "{ map = 1429, x = 0.5, y = 0.5 }",
        "{ v = 1, map = 1429, x = 0.5, y = 0.5, age = 4000 }",
        "'camp'",
    ):
        assert wow.eval(f"({M}.CleanCamp({bad}, 100))") is None, bad
    odd = wow.eval(
        f"{M}.CleanCamp({{ v = 2, map = 1429, x = 0.5, y = 0.5, size = 7, extra = 'x' }}, 100)"
    )
    assert odd.size is None and odd.extra is None  # a newer sender's fields are ignored


def test_prune_drops_expired_fires_and_merges_one_place(wow: WowRuntime):
    boot(wow)
    kept = wow.eval(
        f"{M}.Prune({{ {{ map = 1, x = 0.5, y = 0.5, at = 100 }}, {{ map = 1, x = 0.502, y = 0.5, at = 200 }},"
        f" {{ map = 1, x = 0.9, y = 0.9, at = -5000 }} }}, 300)"
    )
    kept = list(kept.values())
    assert len(kept) == 1 and kept[0].at == 200


def test_the_chat_pickup_needs_a_map_pin_and_a_whole_camp_word(wow: WowRuntime):
    boot(wow)
    link = "|cffffff00|Hworldmap:1429:4200:6500|h[Map Pin]|h|r"
    words = "{ 'camp', 'fire' }"
    pick = wow.eval(f"{{ {M}.ChatCamp('Camp up at {link} come by', {words}) }}")
    assert list(pick.values()) == [1429, 0.42, 0.65]
    assert wow.eval(f"{M}.ChatCamp('Campaign at {link}', {words})") is None
    assert wow.eval(f"{M}.ChatCamp('a fire burns', {words})") is None
    assert wow.eval(f"({M}.ChatCamp('FIRE! {link}', {words}))") == 1429


def test_the_plan_marks_what_this_character_can_place(wow: WowRuntime):
    boot(wow)
    plan = list(wow.eval(f"{M}.Plan({{ level = 15 }})").values())
    assert all(e.canPlace is None for e in plan)  # the client did not say: unknown, not "no"
    first = plan[0]
    assert first.feature.benefit == "stamina" and first["amounts"].main == 8
    plan = list(
        wow.eval(
            f"{M}.Plan({{ level = 15, professions = {{ [171] = 150 }}, faction = 'Horde' }})"
        ).values()
    )
    by = {e.feature.name: e for e in plan}
    assert by["Mana Well"].canPlace is True and by["Fermenter"].canPlace is True
    assert by["Alchemy Laboratory"].canPlace is False and by["Lodestone"].canPlace is False
    banners = [e for e in plan if e.feature.name == "Faction Banner"]
    assert len(banners) == 1 and banners[0].feature.faction == "Horde"
    assert plan[-1].feature.benefit is None  # the services last


# ---- the app ---------------------------------------------------------------------------------------


def test_loads_alone_and_with_the_suite_and_survives_disable_and_enable(wow: WowRuntime):
    boot(wow, CORE, CAMP)
    assert wow.eval(f"{MOD}:IsEnabled()") is True
    wow.execute(f"{MOD}:Disable()")
    wow.execute(f"{MOD}:Enable()")
    wow.run_frames(2)
    assert wow.eval("Bastians:GetService('camps') ~= nil")
    assert errors(wow) == []


def test_the_card_follows_the_auras_and_the_warmth_speaks_once(wow: WowRuntime):
    boot(wow)
    wow.execute("Told = {} ; Bastians.Tell = function(_, _, kind, text) Told[#Told + 1] = text end")
    wow.execute(
        "Warmed = {} ; Bastians:GetModule('Core'):On('BASTIANS_CAMP_WARMED', function(_, _, who) Warmed[#Warmed + 1] = who or 'nil' end)"
    )
    assert wow.eval(f"{CARD}.IsShown()") is False
    auras(wow, f"{{ {{ name = 'Campfire Nearby', spellId = {NEARBY} }} }}")
    assert wow.eval(f"{CARD}.IsShown()") is True
    heading = wow.eval(f"{CARD}.Frame().headingText")
    assert heading == "A fire nearby"
    wow.execute("Mock.bags[279968] = 1")  # a First Aid Kit in the bags
    wow.fire("BAG_UPDATE_DELAYED")
    wow.advance(1)
    wow.run_frames(3)
    assert "You could add: First Aid Kit." in wow.eval(f"{CARD}.Frame().sentence")
    now = wow.eval("GetTime()")
    auras(
        wow,
        f"{{ {{ spellId = {NEARBY} }}, {{ spellId = {RESTING}, expirationTime = {now + 42} }} }}",
    )
    assert "0:42 until you are warm." in wow.eval(f"{CARD}.Frame().sentence")
    auras(
        wow,
        f"{{ {{ spellId = {NEARBY} }}, {{ spellId = {STAMINA}, expirationTime = {now + 3600} }},"
        f" {{ spellId = {MANA}, expirationTime = {now + 3500} }} }}",
    )
    assert wow.eval(f"{CARD}.Frame().headingText") == "You are warm"
    assert list(wow.eval("Told").values()) == ["You are warm."]
    assert list(wow.eval("Warmed").values()) == ["nil"]
    auras(
        wow,
        f"{{ {{ spellId = {NEARBY} }}, {{ spellId = {STAMINA}, expirationTime = {now + 3600} }} }}",
    )
    assert list(wow.eval("Told").values()) == ["You are warm."]  # once, not per aura change
    assert len(list(wow.eval(f"{MOD}.db.char.log").values())) == 1
    wow.advance(3000)  # ten minutes before the earliest end
    assert list(wow.eval("Told").values())[-1] == "The fire's warmth is fading."
    assert errors(wow) == []


def test_a_strangers_camp_asks_to_thank_the_host_in_courtesy(wow: WowRuntime):
    boot(wow, CORE, DATA, GESTURES, "Bastians_Courtesy", CAMP)
    wow.execute(
        "UnitSex = function() return 3 end; GetGameTime = function() return 9, 0 end;"
        " C_Weather = { GetCurrentWeather = function() return { type = 0, intensity = 0 } end }"
    )
    wow.execute("Mock.guids = { party1 = 'Player-1-1' } ; Mock.unitNames = { party1 = 'Tobb' }")
    auras(
        wow,
        f"{{ {{ spellId = {STAMINA}, expirationTime = GetTime() + 3600, sourceUnit = 'party1' }} }}",
    )
    pending = wow.eval("Bastians:GetModule('Courtesy').Courtesy.Pending()")
    assert pending.kind == "camp" and pending.who == "Tobb"
    assert (
        wow.eval(
            "Bastians:GetModule('Courtesy').Courtesy.Words(Bastians:GetModule('Courtesy').Courtesy.Pending())"
        )
        == "Tobb's camp warmed you"
    )


def test_the_camp_ring_is_a_fourth_ring_only_while_the_app_and_its_setting_are_on(wow: WowRuntime):
    boot(wow)
    g = "Bastians:GetModule('Gestures').Ring"
    assert wow.eval(f"{g}.Pages()") == 4
    ids = list(wow.eval(f"{RING}.Ids()").values())
    assert ids == ["sit", "warm", "offer", "invite", "thank", "story", "share", "bow"]
    wow.execute(f"{g}.SetPage(4)")
    assert wow.eval(f"{g}.Current().name") == "Camp"
    items = list(wow.eval(f"{RING}.Items()").values())
    offer = items[2]
    assert offer.disabled is True  # nothing in the bags the camp lacks
    wow.execute("Mock.bags[279956] = 1")
    wow.fire("BAG_UPDATE_DELAYED")
    wow.advance(1)
    offer = list(wow.eval(f"{RING}.Items()").values())[2]
    assert (
        offer.label == "Mana Well"
        and offer.secure.type == "item"
        and offer.secure.item == "item:279956"
    )
    assert wow.eval(f"{g}.Open()") is True
    assert wow.eval(f"{g}.Fire(1)") is True  # Sit
    assert [e.token for e in wow.eval("Mock.emotes").values()][-1] == "SIT"
    wow.execute(
        f"{MOD}.db.profile.ring = false ; Bastians:Fire('BASTIANS_SETTING_CHANGED', 'Campfire', 'ring', false)"
    )
    assert wow.eval(f"{g}.Pages()") == 3 and wow.eval(f"{g}.Page()") == 1
    wow.execute(
        f"{MOD}.db.profile.ring = true ; Bastians:Fire('BASTIANS_SETTING_CHANGED', 'Campfire', 'ring', true)"
    )
    assert wow.eval(f"{g}.Pages()") == 4
    wow.execute(f"{MOD}:Disable()")
    assert wow.eval(f"{g}.Pages()") == 3
    assert errors(wow) == []


def test_share_sends_a_camp_message_and_a_received_fire_is_a_pin_for_an_hour(wow: WowRuntime):
    boot(wow)
    wow.execute("Told = {} ; Bastians.Tell = function(_, _, kind, text) Told[#Told + 1] = text end")
    assert wow.eval(f"({BEACON}.Share())") is None  # no group, no guild
    wow.execute("Mock.groupSize = 2 ; Mock.inGuild = true")
    assert wow.eval(f"{BEACON}.Share()") == 2
    wow.advance(2)
    sent = [m for m in wow.eval("Mock.addonMessages").values() if "|camp|" in m.text]
    assert {m.channel for m in sent} == {"PARTY", "GUILD"}
    assert len(list(wow.eval(f"{BEACON}.Fires()").values())) == 1  # our own, marked mine
    value = "{ v = 1, map = 1453, x = 0.3, y = 0.7, features = { 'mana' }, age = 120 }"
    assert wow.eval(f"{BEACON}.Receive({value})") is True
    assert list(wow.eval("Told").values()) == ["A friend lit a fire in Stormwind City."]
    fires = list(wow.eval(f"{BEACON}.Fires()").values())
    assert len(fires) == 2 and all(f.chat is None for f in fires)
    saved = wow.eval(f"{MOD}.db.global.fires")
    assert all(getattr(f, "sender", None) is None for f in saved.values())  # no name is kept
    pins = list(
        wow.eval("Bastians:GetMapLayer('campfire.fires').query({ continent = 0 })").values()
    )
    assert len(pins) == 2 and {p.icon for p in pins} == {"campfire"}
    wow.execute("local t = time ; time = function() return t() + 3700 end")
    assert list(wow.eval(f"{BEACON}.Fires()").values()) == []
    assert errors(wow) == []


PUBLIC = f"{MOD}.Public"
FIRE = "1|{id}|1/1|camp|" + "t" + "s1:vn1;" + "s3:mapn1453;" + "s1:xn{x};" + "s1:yn0.7;" + "e"


def channel_fire(wow: WowRuntime, sender: str, i: int, x: float = 0.3) -> None:
    text = FIRE.replace("{id}", str(i)).replace("{x}", str(x))
    wow.execute(f"Bastians.Comm.Receive('Bastians', {text!r}, 'CHANNEL', {sender!r})")


def test_the_public_channel_is_off_until_switched_on_then_capped_and_blockable(wow: WowRuntime):
    """#20: off by default, no channel joined; switched on it joins a hidden temporary channel
    after a delay, a share goes there too (at most once in five minutes), a stranger's fire comes
    in once per five minutes with the name in memory only, a blocked name is dropped, twenty at
    most; switched off it leaves."""
    boot(wow)
    wow.advance(20)
    assert wow.eval(f"{MOD}.db.profile.public") is False
    assert wow.eval("Mock.channels.BastiansCamp") is None
    channel_fire(wow, "Stranger-Realm", 1)
    assert list(wow.eval(f"{BEACON}.Fires()").values()) == []  # off: nothing comes in
    wow.execute(f"{MOD}.db.profile.public = true; {PUBLIC}.Apply()")
    assert wow.eval(f"{PUBLIC}.Number()") == 1
    assert wow.eval("Mock.removedFrom.BastiansCamp") >= 1  # kept out of the chat windows
    channel_fire(wow, "Stranger-Realm", 2)
    channel_fire(wow, "Stranger-Realm", 3)  # the same sender again at once: dropped
    fires = list(wow.eval(f"{BEACON}.Fires()").values())
    assert len(fires) == 1 and fires[0].public is True
    saved = wow.eval(f"{MOD}.db.global.fires")
    assert all(getattr(f, "sender", None) is None for f in saved.values())  # no name saved
    pins = list(
        wow.eval("Bastians:GetMapLayer('campfire.fires').query({ continent = 0 })").values()
    )
    assert pins[0].label == "A fire burns here (since 0 min, shared by Stranger)"
    wow.execute(f"{MOD}.Campfire.Slash('block Pest')")
    assert wow.eval(f"{PUBLIC}.Blocked('Pest-OtherRealm')") is True
    channel_fire(wow, "Pest-OtherRealm", 4)
    assert len(list(wow.eval(f"{BEACON}.Fires()").values())) == 1
    assert wow.eval(f"{PUBLIC}.BlockedText()") == "pest"
    for n in range(30):  # many strangers: twenty at most
        channel_fire(wow, f"Many{n}-Realm", 100 + n, x=round(0.02 * n + 0.32, 2))
    assert len(list(wow.eval(f"{BEACON}.Fires()").values())) == 20
    # a share goes to the channel too, once in five minutes
    wow.execute("Mock.addonMessages = {}")
    assert wow.eval(f"{BEACON}.Share()") == 1
    assert wow.eval(f"({BEACON}.Share())") is None  # nobody else and the channel waits
    wow.advance(2)
    sent = [m for m in wow.eval("Mock.addonMessages").values() if "|camp|" in m.text]
    assert [(m.channel, m.target) for m in sent] == [("CHANNEL", 1)]
    wow.execute(f"{MOD}.db.profile.public = false; {PUBLIC}.Apply()")
    assert wow.eval("Mock.channels.BastiansCamp") is None and wow.eval(f"{PUBLIC}.Number()") is None
    assert errors(wow) == []


def test_resting_by_a_fire_joins_the_public_channel_and_a_minute_after_leaves(wow: WowRuntime):
    """ADR 0095 decision 6 ("auto joined when I sit at a campfire - and left
    when standing up"): with the switch off, the rest by a fire joins the channel; standing up
    leaves it a minute later, unless the player sat down again."""
    boot(wow)
    wow.advance(20)
    assert wow.eval("Mock.channels.BastiansCamp") is None
    now = wow.eval("GetTime()")
    sitting = (
        f"{{ {{ spellId = {NEARBY} }}, {{ spellId = {RESTING}, expirationTime = {now + 60} }} }}"
    )
    auras(wow, sitting)
    assert wow.eval("Mock.channels.BastiansCamp") is not None
    assert wow.eval(f"{PUBLIC}.Resting()") is True
    auras(wow, f"{{ {{ spellId = {NEARBY} }} }}")  # stood up
    wow.advance(30)
    assert wow.eval("Mock.channels.BastiansCamp") is not None  # the minute's grace
    auras(wow, sitting)  # sat down again within the minute: stays
    wow.advance(40)
    assert wow.eval("Mock.channels.BastiansCamp") is not None
    auras(wow, f"{{ {{ spellId = {NEARBY} }} }}")
    wow.advance(61)
    assert wow.eval("Mock.channels.BastiansCamp") is None
    assert wow.eval(f"{PUBLIC}.Resting()") is False
    assert errors(wow) == []


def test_a_camp_posted_in_chat_becomes_a_faded_pin(wow: WowRuntime):
    boot(wow)
    wow.fire("CHAT_MSG_SAY", "camp here |Hworldmap:1429:5000:5000|h[Map Pin]|h", "Grimtok")
    fires = list(wow.eval(f"{BEACON}.Fires()").values())
    assert len(fires) == 1 and fires[0].chat is True and fires[0].x == 0.5
    pins = list(
        wow.eval("Bastians:GetMapLayer('campfire.fires').query({ continent = 0 })").values()
    )
    assert pins[0].size == 12 and pins[0].color is not None
    wow.execute(f"{MOD}.db.profile.chatPickup = false")
    wow.fire("CHAT_MSG_SAY", "fire |Hworldmap:1429:1000:1000|h[Map Pin]|h", "Grimtok")
    assert len(list(wow.eval(f"{BEACON}.Fires()").values())) == 1


def test_the_planner_rows_and_unknown_values(wow: WowRuntime):
    boot(wow)
    wow.execute("Mock.level = 15")
    rows = list(wow.eval(f"({PLAN}.Rows())").values())
    titles = [r.text for r in rows]
    assert titles[0] == "My camp now"
    stamina = next(r for r in rows if r.text.startswith("Stamina"))
    kit = next(iter(stamina.children.values()))
    assert kit.title == "First Aid Kit" and kit.value == "+8 Stamina"
    assert "Power Word: Fortitude" in stamina.text
    # a feature's facts stand on short lines (W9; one line of all of them needed 347 units of
    # 282, the windows probe of 23.11.2026): the skill and the tier, then where it comes from
    assert kit.meta == "First Aid 20, tier 1"
    assert list(kit.metaMore.values())[:1] == ["from the trainer or a quest"]
    assert "First Aid 20, tier 1, from the trainer or a quest" in kit.text  # the search reads all
    wow.execute("Mock.level = 0")
    rows = list(wow.eval(f"({PLAN}.Rows())").values())
    stamina = next(r for r in rows if r.text.startswith("Stamina"))
    assert next(iter(stamina.children.values())).value == "unknown"
    assert errors(wow) == []


def test_the_public_api_reads_the_camp_and_says_nil_without_it(wow: WowRuntime):
    boot(wow, CORE, CAMP)
    camp = wow.eval("Bastians.API.Camp()")
    assert camp.state == "away" and camp.nearby is False and camp.buffs == 0 and camp.fires == 0
    wow.execute(f"{MOD}:Disable()")
    assert wow.eval("Bastians.API.Camp()") is None


def test_the_presets_set_the_campfire_sides(wow: WowRuntime):
    boot(wow)
    wow.execute("Bastians.UI.Settings.ApplyPlay('wanderer')")
    p = wow.eval(f"{MOD}.db.profile")
    assert (p.card, p.ring, p.beacon, p.planner) == (True, True, True, False)
    wow.execute("Bastians.UI.Settings.ApplyPlay('scholar')")
    p = wow.eval(f"{MOD}.db.profile")
    assert (p.card, p.ring, p.beacon, p.planner) == (True, False, True, True)
    assert wow.eval(f"{MOD}:IsEnabled()") is True


# ---- the flame -------------------------------

OFFER = f"{MOD}.Offer"
FIRST_AID, TOXIN_STUDY, LODESTONE = 279968, 279940, 279960
BASIC_KIT, EXPERT_KIT, VIOLET_TOY, VIOLET_AURA = 279981, 279974, 289439, 1328375


def near(wow: WowRuntime, *more: str) -> None:
    extra = "".join(f", {m}" for m in more)
    auras(wow, f"{{ {{ spellId = {NEARBY} }}{extra} }}")


def carry(wow: WowRuntime, *items: int) -> None:
    for item in items:
        wow.execute(f"Mock.bags[{item}] = 1")
    wow.fire("BAG_UPDATE_DELAYED")
    wow.advance(1)
    wow.run_frames(3)


def attr(wow: WowRuntime, button: str, name: str):
    return wow.eval(f"{button}:GetAttribute('{name}')")


def test_the_flame_is_no_box_and_its_clicks_sit_share_and_hide(wow: WowRuntime):
    boot(wow)
    near(wow)
    f = f"{CARD}.Frame()"
    assert wow.eval(f"{f}:GetWidth()") == wow.eval(f"{CARD}.SIZE")
    assert wow.eval(f"{f}.close") is None  # the box's buttons are gone
    assert wow.eval(f"{f}.flame:GetTexture()").endswith("flame")
    assert wow.eval(f"{f}.headingText") == "A fire nearby"
    assert wow.eval(f"{f}.time:GetText()") == ""  # no time known: nothing written
    wow.execute(
        "Emoted = {} ; Bastians.Compat.Emote = function(t) Emoted[#Emoted + 1] = t return true end"
    )
    wow.execute(f"Shared = 0 ; {BEACON}.Share = function() Shared = Shared + 1 return true end")
    assert wow.eval(f"{CARD}.Click('LeftButton')") == "sit"
    assert list(wow.eval("Emoted").values()) == ["SIT"]
    assert wow.eval(f"{CARD}.Click('RightButton')") == "share"
    assert wow.eval("Shared") == 1
    wow.execute(f"{MOD}.db.profile.beacon = false")
    assert wow.eval(f"{CARD}.Click('RightButton')") is None  # the beacon is off: nothing is sent
    wow.execute("IsShiftKeyDown = function() return true end")
    assert wow.eval(f"{CARD}.Click('LeftButton')") == "hide"
    assert wow.eval(f"{CARD}.IsShown()") is False
    assert errors(wow) == []


def test_the_release_of_a_drag_is_no_click(wow: WowRuntime):
    boot(wow)
    near(wow)
    wow.execute(
        "Emoted = 0 ; Bastians.Compat.Emote = function() Emoted = Emoted + 1 return true end"
    )
    wow.execute(
        f"""local f = {CARD}.Frame()
        f:GetScript('OnMouseDown')(f)
        f:GetScript('OnDragStart')(f)
        f:GetScript('OnDragStop')(f)
        f:GetScript('OnClick')(f, 'LeftButton')"""
    )
    assert wow.eval("Emoted") == 0
    wow.execute(
        f"""local f = {CARD}.Frame()
        f:GetScript('OnMouseDown')(f)
        f:GetScript('OnClick')(f, 'LeftButton')"""
    )
    assert wow.eval("Emoted") == 1  # the next plain click counts again
    assert errors(wow) == []


def test_the_flame_shows_the_state_and_the_time(wow: WowRuntime):
    boot(wow)
    m = M
    assert wow.eval(f"(select(1, {m}.Flame('warm', 0)))") > wow.eval(
        f"(select(1, {m}.Flame('near', 0)))"
    )
    for state in ("near", "warming", "warm", "fading", "away"):
        for t in (0, 0.7, 3.1, 11.9):
            size = wow.eval(f"(select(1, {m}.Flame('{state}', {t})))")
            outer = wow.eval(f"(select(2, {m}.Flame('{state}', {t})))")
            heart = wow.eval(f"(select(3, {m}.Flame('{state}', {t})))")
            assert 0 < size <= 1.1 and 0 < outer <= 1 and 0 < heart <= 1
    assert wow.eval(f"{m}.Fill('warming', 30)") == 0.5
    assert wow.eval(f"{m}.Fill('warming', nil)") == 1  # a time nobody knows does not fill it
    assert wow.eval(f"{m}.Fill('warm', 30)") == 1
    now = wow.eval("GetTime()")
    near(wow, f"{{ spellId = {RESTING}, expirationTime = {now + 42} }}")
    assert wow.eval(f"{CARD}.Frame().time:GetText()") == "0:42"
    assert wow.eval(f"{CARD}.Frame().sweep:IsShown()") is False
    near(wow, f"{{ spellId = {STAMINA}, expirationTime = {now + 1800} }}")
    assert wow.eval(f"{CARD}.Frame().time:GetText()") == "30:00"
    assert wow.eval(f"{CARD}.Frame().sweep:IsShown()") is True
    assert wow.eval(f"{CARD}.Frame().sweep.cooldown.duration") == 3600
    assert errors(wow) == []


def test_what_is_offered_is_the_best_of_what_the_character_can_place(wow: WowRuntime):
    boot(wow)
    items = f"{{ {MOD}.Camp.BY_ITEM[{FIRST_AID}], {MOD}.Camp.BY_ITEM[{TOXIN_STUDY}] }}"
    could = lambda ctx: [  # noqa: E731
        v.name for v in wow.eval(f"{M}.Could({items}, {{}}, {ctx})").values()
    ]
    assert could("nil") == ["Toxin Study"]  # the highest rank of one benefit
    assert could("{ professions = { [129] = 50 } }") == ["First Aid Kit"]  # the rank he has
    assert could("{ professions = { [185] = 300 } }") == []  # not his profession
    assert could("{ professions = {} }") == ["Toxin Study"]  # no answer is unknown, not "none"
    assert could(f"{{ cooling = {{ [{TOXIN_STUDY}] = true }} }}") == ["First Aid Kit"]
    assert could("{ placedHere = true }") == []
    kits = f"{{ {MOD}.Camp.BY_ITEM[{BASIC_KIT}], {MOD}.Camp.BY_ITEM[{EXPERT_KIT}], {MOD}.Camp.BY_ITEM[{FIRST_AID}] }}"
    assert [v.name for v in wow.eval(f"{M}.Kits({kits})").values()] == [
        "Expert Campfire Kit",
        "Basic Campfire Kit",
    ]
    assert (
        next(iter(wow.eval(f"{M}.Kits({kits}, {{ [185] = 150 }})").values())).name
        == "Basic Campfire Kit"
    )
    assert errors(wow) == []


def test_the_foot_icon_places_what_the_camp_lacks_and_goes_away(wow: WowRuntime):
    boot(wow)
    near(wow)
    assert wow.eval(f"{OFFER}.Foot()") is None or wow.eval(f"{OFFER}.Foot():IsShown()") is False
    carry(wow, FIRST_AID, LODESTONE)
    foot = f"{OFFER}.Foot()"
    assert wow.eval(f"{foot}:IsShown()") is True
    assert attr(wow, foot, "useOnKeyDown") is False  # hears the release only, so it acts on it
    assert attr(wow, foot, "type1") == "item"
    assert attr(wow, foot, "item") == f"item:{FIRST_AID}"
    # every offer its own icon, side by side ("only get one option here
    # on screen"); the second stands right of the first, each a click to use
    second = f"{OFFER}.Feet()[2]"
    assert wow.eval(f"{second}:IsShown()") is True
    assert attr(wow, second, "type1") == "item"
    assert attr(wow, second, "item") == f"item:{LODESTONE}"
    assert wow.eval(f"{second}:GetName()") == "BastiansCampfireFoot2"
    x1 = wow.eval(f"select(4, {foot}:GetPoint(1))")
    x2 = wow.eval(f"select(4, {second}:GetPoint(1))")
    assert x2 > x1
    wow.execute(f"local b = {foot} ; b:GetScript('PostClick')(b, 'RightButton')")
    assert attr(wow, foot, "item") == f"item:{FIRST_AID}"  # the right click changes nothing now
    wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 1307254)  # the Lodestone is placed
    wow.advance(1)
    wow.run_frames(3)
    assert wow.eval(f"{foot}:IsShown()") is False  # one per player and camp
    assert wow.eval(f"{second}:IsShown()") is False
    auras(wow, "{}")
    near(wow)
    assert wow.eval(f"{foot}:IsShown()") is True  # away and back: another camp
    assert errors(wow) == []


def test_the_foot_icon_is_not_touched_in_combat(wow: WowRuntime):
    boot(wow)
    near(wow)
    carry(wow, FIRST_AID)
    foot = f"{OFFER}.Foot()"
    wow.fire("PLAYER_REGEN_DISABLED")
    assert wow.eval(f"{foot}:IsShown()") is False
    wow.execute("Mock.combat = true")
    carry(wow, LODESTONE)  # a mock's secure frame raises when it is touched now
    assert wow.eval(f"{foot}:IsShown()") is False
    assert wow.eval(f"{CARD}.IsShown()") is True  # the flame itself stays
    wow.execute("Mock.combat = false")
    wow.fire("PLAYER_REGEN_ENABLED")
    assert wow.eval(f"{foot}:IsShown()") is True
    assert errors(wow) == []


def test_the_violet_dust_follows_the_features_while_it_can_be_thrown(wow: WowRuntime):
    boot(wow)
    near(wow)
    foot = f"{OFFER}.Foot()"
    wow.execute(f"Mock.toys[{VIOLET_TOY}] = true")
    wow.execute(f"{CARD}.Refresh()")
    assert attr(wow, foot, "type1") == "toy"
    assert attr(wow, foot, "toy") == VIOLET_TOY
    assert attr(wow, foot, "item") is None
    carry(wow, FIRST_AID)
    assert attr(wow, foot, "item") == f"item:{FIRST_AID}"  # the feature first
    assert attr(wow, f"{OFFER}.Feet()[2]", "toy") == VIOLET_TOY  # the dust beside it
    assert attr(wow, f"{OFFER}.Feet()[2]", "type1") == "toy"
    wow.execute(f"Mock.bags[{FIRST_AID}] = 0")
    carry(wow)
    near(wow, f"{{ spellId = {VIOLET_AURA} }}")
    assert wow.eval(f"{foot}:IsShown()") is False  # the flames are violet already
    near(wow)
    assert wow.eval(f"{foot}:IsShown()") is True
    wow.execute(f"Mock.toyUsable[{VIOLET_TOY}] = false ; {CARD}.Refresh()")
    assert wow.eval(f"{foot}:IsShown()") is False  # the event is over
    wow.advance(5)  # a cooldown that started at the clock's zero reads as none
    wow.execute(
        f"Mock.toyUsable[{VIOLET_TOY}] = nil ; Mock.itemCooldowns[{VIOLET_TOY}] = {{ start = GetTime(), duration = 1800 }}"
    )
    wow.execute(f"{CARD}.Refresh()")
    assert wow.eval(f"{foot}:IsShown()") is False  # thrown lately
    assert errors(wow) == []


def test_the_minimap_button_lights_the_best_kit_away_from_a_fire(wow: WowRuntime):
    boot(wow)
    light = f"{OFFER}.Light()"
    assert wow.eval(light) is None
    carry(wow, BASIC_KIT, EXPERT_KIT)
    assert wow.eval(f"{light}:IsShown()") is True
    assert attr(wow, light, "item") == f"item:{EXPERT_KIT}"
    wow.execute(f"local b = {light} ; b:GetScript('PostClick')(b, 'RightButton')")
    assert attr(wow, light, "item") == f"item:{BASIC_KIT}"
    near(wow)
    assert wow.eval(f"{light}:IsShown()") is False  # a fire is here already
    auras(wow, "{}")
    assert wow.eval(f"{light}:IsShown()") is True
    wow.advance(5)  # a cooldown that started at the clock's zero reads as none
    wow.execute(
        f"Mock.itemCooldowns[{BASIC_KIT}] = {{ start = GetTime(), duration = 600 }} ; {OFFER}.Refresh()"
    )
    assert wow.eval(f"{light}:GetAlpha()") < 1  # it says it is cooling down
    wow.advance(601)
    wow.run_frames(3)
    assert wow.eval(f"{light}:GetAlpha()") == 1
    wow.execute(f"{MOD}.db.profile.lightButton = false ; {OFFER}.Refresh()")
    assert wow.eval(f"{light}:IsShown()") is False
    assert errors(wow) == []


def test_a_kit_is_never_the_foot_icon_and_no_kit_no_minimap_button(wow: WowRuntime):
    boot(wow)
    carry(wow, FIRST_AID)
    assert wow.eval(f"{OFFER}.Light()") is None  # a camp item alone lights nothing
    near(wow)
    carry(wow, BASIC_KIT)
    assert attr(wow, f"{OFFER}.Foot()", "item") == f"item:{FIRST_AID}"
    assert errors(wow) == []


def test_while_auras_are_hidden_the_last_reading_stands(wow: WowRuntime):
    """BugGrabber, Forever 08.11.2026: "Auras cannot be accessed when secret while tainted"."""
    boot(wow)
    near(wow)
    wow.execute("Mock.aurasSecret = true")  # the mock raises as the client does when they are read
    wow.fire("UNIT_AURA", "player", {})
    wow.run_frames(2)
    assert wow.eval(f"{W}.State().nearby") is True  # unknown is not "no fire"
    wow.execute("Mock.aurasSecret = false ; Mock.auras = {}")
    wow.fire("PLAYER_REGEN_ENABLED")
    assert wow.eval(f"{W}.State().nearby") is False  # read again after the fight
    assert errors(wow) == []


def test_the_company_at_the_fire_and_sitting_down(wow: WowRuntime):
    """Greeting the fire: Courtesy names the people there.
    Company() lists the other players the client names (the group, the nameplates, the target)
    that carry a fire's aura, once each, by first name; sitting down tells the bus."""
    boot(wow)
    wow.execute(
        "UnitIsPlayer = function(u) return u ~= nil end;"
        " Mock.guids = { party1 = 'Player-1-1', nameplate1 = 'Player-1-2', nameplate2 = 'Player-1-3',"
        "  target = 'Player-1-2' };"
        " Mock.unitNames = { party1 = 'Tobb Ironfoot', nameplate1 = 'Alda Vey', nameplate2 = 'Brann',"
        "  target = 'Alda Vey' };"
        f" Mock.unitAuras = {{ party1 = {{ {{ spellId = {NEARBY} }} }}, nameplate1 = {{ {{ spellId = {RESTING} }} }},"
        f"  nameplate2 = {{}}, target = {{ {{ spellId = {RESTING} }} }} }};"
        " Mock.namePlates = { 'nameplate1', 'nameplate2' }"
    )
    assert list(wow.eval(f"{W}.Company()").values()) == ["Alda", "Tobb"]  # Brann is not at a fire
    assert list(wow.eval("Bastians:GetService('camps').Company()").values()) == ["Alda", "Tobb"]
    wow.execute("Mock.aurasSecret = true")
    assert list(wow.eval(f"{W}.Company()").values()) == []  # hidden in a fight: nobody known
    wow.execute("Mock.aurasSecret = false")
    wow.execute(
        "Sat = {} ; Bastians:GetModule('Core'):On('BASTIANS_CAMP_SAT', function(_, _, who)"
        " Sat[#Sat + 1] = who or 'nil' end)"
    )
    auras(wow, f"{{ {{ spellId = {NEARBY} }} }}")
    assert wow.eval("#Sat") == 0  # near a fire is not sitting
    auras(
        wow,
        f"{{ {{ spellId = {NEARBY} }}, {{ spellId = {RESTING}, expirationTime = GetTime() + 60 }} }}",
    )
    assert list(wow.eval("Sat").values()) == ["nil"]
    auras(
        wow,
        f"{{ {{ spellId = {NEARBY} }}, {{ spellId = {RESTING}, expirationTime = GetTime() + 59 }} }}",
    )
    assert wow.eval("#Sat") == 1  # still sitting: told once
    assert errors(wow) == []


def test_the_planner_in_the_browser_keeps_its_lines_short(wow: WowRuntime):
    """W9 (ADR 0084): the planner draws in the Browser's rows. Its level stands in the band
    ("Values at level 15" needed 113 units of the old bar's 112), where the numbers come from is
    a paragraph under the rows (as the view's summary it needed 517 units of 264), and a
    feature's row takes a line per fact."""
    boot(wow, CORE, DATA, GESTURES, CAMP, "Bastians_Browser")
    wow.execute("Mock.level = 15")
    br = "Bastians:GetModule('Browser')"
    wow.execute(f"{br}.Browser.OpenWindow(); {PLAN}.Open()")
    wow.run_frames(5)
    assert wow.eval(f"{br}.Browser.Current().id") == "campfire.planner"
    labels = [
        c.text
        for c in wow.eval(f"{br}.band.controls").values()
        if getattr(c, "kind", None) == "label"
    ]
    assert labels == ["Values at level 15"]
    assert (wow.eval(f"{br}.summary:GetText()") or "") == ""
    flat = list(wow.eval(f"{br}.tree.flat").values())
    assert flat[-1].kind == "para" and "Numbers from Campfire Tooltips (GPLv3)" in flat[-1].text
    kit = next(r for r in flat if r.title == "First Aid Kit")
    assert kit.meta == "First Aid 20, tier 1" and len(list(kit.metaMore.values())) >= 1
    assert errors(wow) == []


def test_campfire_works_with_core_alone(wow: WowRuntime):
    """W9's gate (ADR 0083): the app loads and works with Core alone: no Data, no other app."""
    boot(wow, CORE, CAMP)
    assert wow.eval(f"{MOD}:IsEnabled()") is True
    assert wow.eval("Bastians:GetModule('Data')") is None
    rows = list(wow.eval(f"({PLAN}.Rows())").values())
    assert rows[0].text == "My camp now"
    assert errors(wow) == []
