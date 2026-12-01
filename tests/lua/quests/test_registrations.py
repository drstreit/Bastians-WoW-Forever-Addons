"""Quests registrations (B5.4): status layers, hand-in and objective layers, track actions, quest
detail sections, the "Needed for quests" item section and the quest-text search provider."""

import re

from harness import WowRuntime

CORE, DATA, QUESTS = "Bastians_Core", "Bastians_Data", "Bastians_Quests"
ELWYNN_VIEW = "{ continent = 0, x1 = -300, y1 = -300, x2 = 300, y2 = 300, level = 3 }"


def boot(wow: WowRuntime, *addons: str) -> WowRuntime:
    wow.start(*(addons or (CORE, DATA, QUESTS)))
    wow.run_frames(10)
    wow.advance(0.2)  # the data-loaded refresh fires and queues the giver index job (B11.1)
    wow.run_frames(10)  # the job runs on frames
    return wow


def strip(text: str) -> str:
    text = re.sub(r"\|T[^|]*\|t ?", "", text or "")
    text = re.sub(r"\|c[0-9a-fA-F]{8}", "", text)
    return text.replace("|r", "")


def pins(wow: WowRuntime, layer: str) -> dict:
    return {p.ref: p for p in wow.eval(f"Bastians:QueryLayer('{layer}', {ELWYNN_VIEW})").values()}


def sections(wow: WowRuntime, ref: str) -> dict:
    return {s.id: s for s in wow.eval(f"Bastians:GetDetailSections('{ref}')").values()}


def texts(rows) -> list[str]:
    return [strip(r.text) for r in rows.values()]


def actions(wow: WowRuntime, ref: str) -> list[str]:
    return [a.id for a in wow.eval(f"Bastians:GetActions('{ref}', {{ source = 'test' }})").values()]


def errors(wow: WowRuntime) -> list[str]:
    return wow.errors + [
        line.text
        for line in wow.eval("Bastians:GetLog()").values()
        if line.level == "error" and "registered no data" not in line.text
    ]


def test_giver_index_is_built_in_a_job_and_the_layers_query_only_its_cells(wow: WowRuntime):
    """B11.1 low-zoom queries: giver positions in spatial buckets, built once per data load in a
    job; the status layers touch only the cells under the view (110 ms cold before, nfr.md)."""
    boot(wow)
    reg = "Bastians:GetModule('Quests').Registrations"
    assert wow.eval(f"{reg}.indexed") >= 1 and wow.eval(f"{reg}.GiverIndex()[0] ~= nil")
    cells = wow.eval(
        f"(function() local n = 0 for _, list in pairs({reg}.GiverIndex()[0]) do n = n + #list / 3 end"
        " return n end)()"
    )
    assert cells >= 1  # Marshal Dughan's spawn in Elwynn
    assert list(pins(wow, "quests.soon")) == ["npc:240"]
    far = "{ continent = 0, x1 = 20000, y1 = 20000, x2 = 20100, y2 = 20100, level = 3 }"
    assert wow.eval(f"#Bastians:QueryLayer('quests.soon', {far})") == 0
    other = "{ continent = 1, x1 = -300, y1 = -300, x2 = 300, y2 = 300, level = 3 }"
    assert wow.eval(f"#Bastians:QueryLayer('quests.soon', {other})") == 0
    # a rebuild (new data) empties the layers until the job is done, then they change once
    wow.execute(
        """
        layers = {}
        local w = Bastians:NewModule("IndexWatcher", { addon = "Bastians_Quests" })
        w:On("BASTIANS_LAYER_CHANGED", function(_, _, id) layers[#layers + 1] = id end)
        """
    )
    wow.execute(f"{reg}.BuildGiverIndex(Bastians:GetModule('Quests'))")
    assert wow.eval(f"{reg}.GiverIndex()") is None and pins(wow, "quests.soon") == {}
    wow.run_frames(5)
    assert wow.eval(f"{reg}.GiverIndex()[0] ~= nil") and list(pins(wow, "quests.soon")) == [
        "npc:240"
    ]
    assert list(wow.eval("layers").values()) == ["quests.available", "quests.soon"]
    assert errors(wow) == []


def test_layers_show_givers_by_status_hand_ins_and_objectives(wow: WowRuntime):
    boot(wow)
    wow.execute(
        """
        layers = {}
        local w = Bastians:NewModule("LayerWatcher", { addon = "Bastians_Quests" })
        w:On("BASTIANS_LAYER_CHANGED", function(_, _, id) layers[#layers + 1] = id end)
        """
    )
    # level 12 with 176 and 62 in the log: nothing to take, 76 waits for 62 (soon layer, "blocked")
    assert pins(wow, "quests.available") == {}
    soon = pins(wow, "quests.soon")
    assert list(soon) == ["npc:240"] and soon["npc:240"].status == "blocked"
    turnin = pins(wow, "quests.turnin")
    assert list(turnin) == ["npc:240"]
    assert turnin["npc:240"].complete is True  # 62 is complete: the large "?" (ADR 0053)
    assert turnin["npc:240"].size == 30 and turnin["npc:240"].color is None
    # always to be seen: never in a cluster, above the other pins,
    # from the widest view on
    assert turnin["npc:240"].cluster is False and turnin["npc:240"].top is True
    assert wow.eval("Bastians:GetMapLayer('quests.turnin').minLevel") == 0
    # the game's mark in gold, not the tile
    assert turnin["npc:240"].icon == wow.eval("Bastians.UI.GLYPH_PATHS.questActive")
    assert turnin["npc:240"].label == "Marshal Dughan"
    spots = list(wow.eval(f"Bastians:QueryLayer('quests.objectives', {ELWYNN_VIEW})").values())
    assert [(p.ref, p.label, p.radius, p.cluster) for p in spots] == [
        ("quest:176", "The Fargodeep Mine", 60, False),
        ("quest:176", "The Fargodeep Mine", 60, False),
    ]
    assert wow.eval("Bastians.UI.IconKind")(spots[0].icon) == wow.eval(
        "Bastians.UI.MobKind()"
    )  # the monster glyph
    assert wow.eval("Bastians:GetMapLayer('quests.soon').defaultOn") is False
    assert wow.eval("Bastians:GetMapLayer('quests.available').defaultOn") is True
    # 62 handed in: 76 opens up, the giver moves from the soon layer to the available layer
    wow.execute("Mock.completedQuests = { 783, 7, 18, 62 }; table.remove(Mock.questLog, 3)")
    wow.fire("QUEST_TURNED_IN", 62, 300, 150)
    wow.fire("QUEST_LOG_UPDATE")
    wow.advance(0.2)
    available = pins(wow, "quests.available")
    assert list(available) == ["npc:240"] and available["npc:240"].status == "available"
    assert pins(wow, "quests.soon") == {}
    assert pins(wow, "quests.turnin")["npc:240"].complete is False  # only 176 left, not complete
    # an open quest's hand-in merges as every pin does (Forever 01.12.2026: alone, it lay under
    # the disc of the pins around it)
    assert pins(wow, "quests.turnin")["npc:240"].cluster is True
    assert pins(wow, "quests.turnin")["npc:240"].top is None
    assert sorted(set(wow.g.layers.values())) == [
        "quests.available",
        "quests.objectives",
        "quests.soon",
        "quests.turnin",
    ]
    assert errors(wow) == []


def test_track_and_untrack_actions_follow_the_objective_tracker(wow: WowRuntime):
    boot(wow)
    wow.execute(
        """
        tracked = {}
        local w = Bastians:NewModule("TrackWatcher", { addon = "Bastians_Quests" })
        w:On("BASTIANS_TRACKED_CHANGED", function(_, _, ref, on) tracked[#tracked + 1] = ref .. "=" .. tostring(on) end)
        """
    )
    assert "quests.track" in actions(wow, "quest:176") and "quests.untrack" not in actions(
        wow, "quest:176"
    )
    assert not {"quests.track", "quests.untrack"} & set(actions(wow, "quest:76"))  # not in the log
    wow.execute("Bastians:RunAction('quests.track', 'quest:176', { source = 'test' })")
    assert list(wow.g["Mock"].watched.values()) == [176]
    assert list(wow.g.tracked.values()) == ["quest:176=true"]
    assert wow.eval("Bastians:GetModule('Quests').State.IsTracked(176)") is True
    assert "quests.untrack" in actions(wow, "quest:176") and "quests.track" not in actions(
        wow, "quest:176"
    )
    assert "tracked" in strip(sections(wow, "quest:176")["quests.status"].rows[1].text)
    wow.execute("C_QuestLog.RemoveQuestWatch(176)")  # another addon or the default UI
    assert list(wow.g.tracked.values()) == ["quest:176=true", "quest:176=false"]
    assert "quests.track" in actions(wow, "quest:176")
    assert errors(wow) == []


def test_quest_sections_status_chain_prerequisites_objectives_rewards_text(wow: WowRuntime):
    boot(wow)
    hogger = sections(wow, "quest:176")
    assert [s for s in hogger] == [
        "quests.status",
        "quests.objectives",  # What to do leads (ADR 0052)
        "quests.givers",
        "quests.enders",
        "quests.rewards",
        "quests.choice",  # two choices: the comparison (S7)
        "data.overview",
        "quests.text",
        "quests.needs",  # the item it asks for (S2: the section never showed, it matched no kind)
        "data.zone",
    ]
    assert [(strip(r.text), r.ref) for r in hogger["quests.needs"].rows.values()] == [
        ("Huge Gnoll Claw  from Hogger, 77 yd", "item:1931")
    ]
    # the dossier markers (C2): one-cell blocks, Chain and Quest text across the row, links
    assert hogger["quests.givers"]["def"].block.columns == 1
    defs = {k: v["def"] for k, v in hogger.items()}
    assert defs["quests.text"].block.wide is True and defs["data.zone"].link == "zone"
    assert (
        defs["quests.objectives"].block.wide is True
        and hogger["quests.objectives"].title == "What to do"
    )
    assert texts(hogger["quests.status"].rows) == ["In the log 0/1"]
    # who gives and takes the quest, with a link to their page
    givers = list(hogger["quests.givers"].rows.values())
    assert [r.ref for r in givers] == ["object:1734"]  # the fixture's Wanted poster
    enders = list(hogger["quests.enders"].rows.values())
    assert [r.ref for r in enders] == ["npc:240"] and enders[0].text.startswith("Marshal Dughan")
    assert texts(hogger["quests.objectives"].rows) == ["Explore the Fargodeep Mine  0/1"]  # live
    rewards = list(hogger["quests.rewards"].rows.values())
    assert [(strip(r.text), r.ref, r.value, r.valueKind, r.note) for r in rewards] == [
        ("Money", None, 150, "money", None),
        ("Choice: Blood Saber", "item:1185", None, None, None),  # no prices service: unknown
        ("Choice: Light Leather x2", "item:2318", None, None, None),
    ]
    assert texts(hogger["quests.text"].rows) == ["Quest texts are not loaded. Click to load them."]
    wow.execute("Bastians:GetDetailSections('quest:176')[8].rows[1].onClick()")  # the text
    wow.run_frames(5)
    text = sections(wow, "quest:176")["quests.text"].rows
    assert texts(text) == [  # the story only: the task stands in What to do (ADR 0052)
        "Hogger has terrorised the farms of Elwynn long enough.",
        "You have done Elwynn a great service.",
    ]
    assert texts(sections(wow, "quest:176")["quests.objectives"].rows) == [
        "Bring Huge Gnoll Claw to Marshal Dughan in Goldshire.",  # came with the pack
        "Explore the Fargodeep Mine  0/1",
    ]
    assert all(r.note is None and r.kind == "para" for r in text.values())
    # out of the log: the objectives come from the data
    wow.execute("table.remove(Mock.questLog, 2)")
    wow.fire("QUEST_LOG_UPDATE")
    wow.advance(0.2)
    hogger = sections(wow, "quest:176")
    assert texts(hogger["quests.status"].rows) == ["Available"]
    objectives = list(hogger["quests.objectives"].rows.values())
    assert [(strip(r.text), r.ref) for r in objectives] == [
        ("Bring Huge Gnoll Claw to Marshal Dughan in Goldshire.", None),
        ("loot: Hogger", "npc:448"),
    ]
    # a chain quest: its prerequisites
    jasper = sections(wow, "quest:76")
    assert texts(jasper["quests.status"].rows) == ["Needs: The Fargodeep Mine"]
    assert "quests.chain" not in jasper  # the chain is a subject of its own (ADR 0055)
    assert texts(jasper["quests.after"].rows) == [
        "one of: [7] The Fargodeep Mine  Chain 1/3",
    ]
    assert jasper["quests.after"]["def"].link == "after"
    assert [r.ref for r in jasper["quests.unlocks"].rows.values()] == ["quest:11"]
    assert "quests.unlocks" not in hogger  # nothing follows Hogger
    assert "quests.objectives" not in jasper
    # a quest without known rewards says so
    assert texts(jasper["quests.rewards"].rows)[0].startswith("The giver tells you")
    assert errors(wow) == []


def test_item_needed_for_quests_section_and_tooltip(wow: WowRuntime):
    boot(wow)
    claw = sections(wow, "item:1931")
    assert "quests.needed" in claw
    rows = list(claw["quests.needed"].rows.values())
    assert [(r.text, r.kind) for r in rows] == [("In your log", "section")]  # the category row
    assert [(strip(r.text), r.ref, r.value) for r in rows[0].children.values()] == [
        ('Wanted: "Hogger"  In your log 0/1', "quest:176", 11)
    ]
    tips = wow.eval("Bastians:GetTooltipRows('item:1931')")
    assert [strip(r.text) for r in tips.values()] == ['Wanted: "Hogger"  In your log 0/1']
    assert "quests.needed" not in sections(wow, "item:2589")
    assert errors(wow) == []


def test_search_provider_offers_the_text_pack_then_searches_it(wow: WowRuntime):
    boot(wow)
    search = """
      hits = nil
      Bastians:Search(%r, { limit = 10 }, function(results, done) if done then hits = results end end)
    """
    wow.execute(search % "terrorised")
    wow.run_frames(10)
    offer = [h for h in wow.g.hits.values() if h.ref is None]
    assert [h.label for h in offer] == ["Load quest texts to search them"]
    wow.execute("for _, h in ipairs(hits) do if h.action then h.action() end end")
    wow.run_frames(5)
    assert wow.eval("Bastians:GetService('data'):PackLoaded('text')") is True
    wow.execute(search % "terrorised")
    wow.run_frames(10)
    hits = [(h.ref, h.label, h.note, h.score) for h in wow.g.hits.values()]
    assert hits == [("quest:176", 'Wanted: "Hogger"', "quest text", 0.5)]
    wow.execute(search % "te")  # too short for a text search: no offer, no text hits
    wow.run_frames(10)
    assert not [h for h in wow.g.hits.values() if h.note == "quest text" or h.ref is None]
    assert errors(wow) == []


def test_rewards_show_money_xp_reputation_items_and_spell_or_say_none(wow: WowRuntime):
    """ "CLUCK!" showed no details; a quest page must say what the quest earns."""
    boot(wow)
    wow.execute(
        """
        local Logic = Bastians:GetModule('Quests').Logic
        local q = Mock.Keep(Logic.quest(62))
        q.rewards = { money = 125, xp = 480, rep = { { 72, 150 }, { 54, -25 } },
          spell = 13563, spellName = "Summon Chicken Egg", src = "classic" }
        Mock.Keep(Logic.quest(176)).rewards = nil
        """
    )
    rows = list(sections(wow, "quest:62")["quests.rewards"].rows.values())
    got = [(strip(r.text), r.value) for r in rows]
    assert got[0] == ("Money", 125)
    assert got[1][0].startswith("Experience") and got[1][1] == 480
    assert got[2] == ("Reputation: Faction 72", "+150") and got[3] == (
        "Reputation: Faction 54",
        "-25",
    )
    assert rows[3].color is not None  # a loss is red
    # the side factions name themselves (Forever 23.10.2026: "Reputation: Faction 67")
    wow.execute(
        "Mock.Keep(Bastians:GetModule('Quests').Logic.quest(76)).rewards = { rep = { { 67, 75 }, { 469, 75 } } }"
    )
    sides = [strip(r.text) for r in sections(wow, "quest:76")["quests.rewards"].rows.values()]
    assert "Reputation: Horde" in sides and "Reputation: Alliance" in sides
    assert got[4] == ("On completion: Summon Chicken Egg", None)
    assert all(r.note is None for r in rows)
    none = list(sections(wow, "quest:176")["quests.rewards"].rows.values())
    assert len(none) == 1 and strip(none[0].text).startswith("The giver tells you")
    assert errors(wow) == []


def test_hide_action_takes_a_quest_out_of_do_here_and_tags_it(wow: WowRuntime):
    """R3: the hide icon on a quest not in the log
    hides it from the ranking, the same icon unhides; the row tag says "(hidden)"; the set
    survives a reload per character."""
    boot(wow)
    assert "quests.hide" in actions(wow, "quest:76") and "quests.hide" not in actions(
        wow, "quest:176"
    )
    assert wow.eval("Bastians:RowTag('quest:76')") is None
    wow.execute("Bastians:RunAction('quests.hide', 'quest:76', { source = 'test' })")
    assert wow.eval("Bastians:GetModule('Quests').State.IsHidden(76)") is True
    assert wow.eval("Bastians:RowTag('quest:76')") == "hidden"
    assert wow.eval("Bastians:GetAction('quests.hide').active('quest:76')") is True
    assert wow.eval("Bastians:GetModule('Quests').db.char.hidden[76]") is True
    fresh = wow.reload()
    fresh.run_frames(5)
    assert fresh.eval("Bastians:GetModule('Quests').State.IsHidden(76)") is True
    fresh.execute("Bastians:RunAction('quests.hide', 'quest:76', { source = 'test' })")
    assert fresh.eval("Bastians:RowTag('quest:76')") is None
    assert fresh.eval("Bastians:GetModule('Quests').db.char.hidden[76]") is None
    assert errors(fresh) == []


def test_quest_places_follow_the_status_and_the_band_shows_giver_targets_hand_in(wow: WowRuntime):
    """R7: a quest's Locations() are the places of its next step (the
    giver before it is taken, the targets while open, the hand-in when complete; the client's
    waypoint fills in for missing targets); the actions Giver, Targets and Hand-in show each
    kind on the map and are greyed when no source has the place."""
    boot(wow, CORE, DATA, QUESTS, "Bastians_Map")
    REG = "Bastians:GetModule('Quests').Registrations"
    # not in the log (76): the giver; in the log and open (176, the fixture's log): the targets
    assert [p.kind for p in wow.eval("Bastians:Entity('quest:76'):Locations()").values()] == [
        "giver"
    ]
    assert all(
        p.kind == "objective" for p in wow.eval("Bastians:Entity('quest:176'):Locations()").values()
    )
    kinds = [p.kind for p in wow.eval("Bastians:Entity('quest:176'):AllLocations()").values()]
    assert "giver" in kinds and "objective" in kinds and "turnin" in kinds
    ids = actions(wow, "quest:176")
    assert {"quests.giver", "quests.targets", "quests.turnin"} <= set(ids)
    assert (
        wow.eval("Bastians:ActionEnabled('quests.giver', 'quest:176', { source = 'test' })") is True
    )
    assert (
        wow.eval("Bastians:ActionEnabled('quests.targets', 'quest:176', { source = 'test' })")
        is True
    )
    # complete: the hand-in
    wow.execute(
        "for _, e in ipairs(Mock.questLog) do if e.questID == 176 then e.complete = true end end"
    )
    wow.fire("QUEST_LOG_UPDATE")
    wow.advance(0.3)
    wow.run_frames(3)
    assert [p.kind for p in wow.eval("Bastians:Entity('quest:176'):Locations()").values()] == [
        "turnin"
    ]
    # the Targets action shows the targets whatever the status: the waypoint lands on one
    wow.execute("Bastians:RunAction('quests.targets', 'quest:176', { source = 'test' })")
    wp = wow.eval("Bastians:GetModule('Map').Waypoints.Get()")
    assert wp is not None and wp.map == 1429
    targets = [
        (round(p.x, 2), round(p.y, 2))
        for p in wow.eval(f"{REG}.QuestPlaces('quest:176', 'objective')").values()
    ]
    assert (round(wp.x, 2), round(wp.y, 2)) in targets
    # a quest without targets in any source: Targets is listed but greyed
    assert wow.eval(f"#{REG}.QuestPlaces('quest:76', 'objective')") == 0
    assert (
        wow.eval("Bastians:ActionEnabled('quests.targets', 'quest:76', { source = 'test' })")
        is False
    )
    assert (
        wow.eval("Bastians:ActionEnabled('quests.giver', 'quest:76', { source = 'test' })") is True
    )
    assert errors(wow) == []


def test_which_reward_compares_the_choices_against_the_gear_and_follows_loads(wow: WowRuntime):
    """S7 (browser.md Should row): a quest with two choices or more gets the wide two-line block
    "Which reward": the client's kind, level and stats, the value, the worn item and the verdicts;
    an item the client has not cached is requested once and the block re-renders when it arrives;
    a gear change re-renders too; one choice or none: no block."""
    boot(wow)
    wow.execute(
        """
        Mock.items[1185] = { name = "Blood Saber", quality = 2, level = 7, class = "Weapon",
          subclass = "One-Handed Swords", equipLoc = "INVTYPE_WEAPON", sell = 200, stack = 1,
          icon = 135274, stats = { ITEM_MOD_STRENGTH_SHORT = 3, ITEM_MOD_STAMINA_SHORT = 2 } }
        Mock.items[2092] = { name = "Worn Dagger", quality = 1, level = 3, class = "Weapon",
          subclass = "Daggers", equipLoc = "INVTYPE_WEAPON", sell = 10, stack = 1, icon = 135641 }
        Mock.equipped[16] = 2092
        Mock.lateItems[2318] = { name = "Light Leather", quality = 1, level = 5,
          class = "Tradeskill", subclass = "Leather", equipLoc = "", sell = 25, stack = 20,
          icon = 134252 }
        """
    )
    hogger = sections(wow, "quest:176")
    assert list(hogger)[:6] == [
        "quests.status",
        "quests.objectives",
        "quests.givers",
        "quests.enders",
        "quests.rewards",
        "quests.choice",
    ]
    block = hogger["quests.choice"]["def"].block
    assert (block.wide, block.twoLine, block.limit) == (True, True, 6)
    rows = list(hogger["quests.choice"].rows.values())
    assert [(strip(r.title), r.meta, r.ref, r.value, r.valueKind) for r in rows] == [
        (
            "Blood Saber  best value, upgrade",  # both priced: the saber is worth more
            "One-Handed Swords, item level 7, +3 Strength, +2 Stamina, "
            "you wear Worn Dagger (item level 3), vendor price",
            "item:1185",
            200,
            "money",
        ),
        (
            "Light Leather x2",
            "not loaded by the client yet, vendor price",  # the pack's sell price (25 x 2)
            "item:2318",
            50,
            "money",
        ),
    ]
    assert rows[0].icon == 135274  # the client's icon; the entity's fallback for the other
    assert strip(rows[0].text).startswith("Blood Saber  best value, upgrade  One-Handed")  # cards
    requests = list(wow.eval("Mock.itemLoadRequests").values())
    # asked (once by Quests, once by Data's icon provider); the claw for the Needs row's icon
    assert set(requests) == {1931, 2318}
    wow.eval("Bastians:GetDetailSections('quest:176')")  # a second build asks nothing new
    assert list(wow.eval("Mock.itemLoadRequests").values()) == requests
    # the load result arrives: the block says what the item is
    wow.advance(0.3)
    wow.run_frames(5)
    rows = list(sections(wow, "quest:176")["quests.choice"].rows.values())
    assert rows[1].meta == "Leather, vendor price"
    # the gear changes (the saber equipped): no upgrade any more
    wow.execute("Mock.equipped[16] = 1185")
    wow.fire("PLAYER_EQUIPMENT_CHANGED", 16, True)
    wow.advance(0.3)
    wow.run_frames(5)
    rows = list(sections(wow, "quest:176")["quests.choice"].rows.values())
    assert strip(rows[0].title) == "Blood Saber  best value, no upgrade"
    assert "you wear Blood Saber (item level 7)" in rows[0].meta
    # one choice or none: no block
    wow.execute(
        """
        local Logic = Bastians:GetModule('Quests').Logic
        Mock.Keep(Logic.quest(76)).rewards = { choices = { { 1185, 1 } } }
        """
    )
    assert "quests.choice" not in sections(wow, "quest:76")
    assert "quests.choice" not in sections(wow, "quest:62")
    assert errors(wow) == []


def test_abandon_action_asks_the_game_then_the_quest_leaves_the_log(wow: WowRuntime):
    """Owner, Forever launch night 05.11.2026: the window had no way to cancel a quest. The action
    opens the game's own confirmation; nothing happens until the player's Yes."""
    boot(wow)
    assert "quests.abandon" in actions(wow, "quest:176")
    assert "quests.abandon" not in actions(wow, "quest:76")  # not in the log
    wow.execute("Bastians:RunAction('quests.abandon', 'quest:176', { source = 'test' })")
    popup = wow.g["Mock"].popup
    assert popup.which == "ABANDON_QUEST" and popup[1] == "The Fargodeep Mine"
    assert wow.eval("C_QuestLog.GetAbandonQuest()") == 176
    assert wow.eval("Bastians:GetModule('Quests').State.IsInLog(176)") is True  # not before the Yes
    wow.execute("Mock.AcceptPopup()")
    wow.advance(0.2)
    wow.run_frames(5)
    assert wow.eval("Bastians:GetModule('Quests').State.IsInLog(176)") is False
    assert "quests.abandon" not in actions(wow, "quest:176")
    assert errors(wow) == []


def test_abandon_names_the_items_the_quest_takes_back(wow: WowRuntime):
    """ "bad argument #3 to 'SetFormattedText' (string expected, got
    table)". The client answers item ids; the popup wants their names as one text."""
    boot(wow)
    wow.execute(
        """Mock.items[9001] = { name = "Sealed Letter" }
        Mock.items[9002] = { name = "Old Key" }
        Mock.abandonItems = { 9001, 9003, 9002 }"""  # 9003: the client does not know it yet
    )
    wow.execute("Bastians:RunAction('quests.abandon', 'quest:176', { source = 'test' })")
    popup = wow.g["Mock"].popup
    assert popup.which == "ABANDON_QUEST_WITH_ITEMS" and popup[1] == "The Fargodeep Mine"
    assert popup[2] == "Sealed Letter, Old Key"
    wow.execute("Mock.abandonItems = { 9003 }")  # no name at all: the plain question, no empty list
    wow.execute("Bastians:RunAction('quests.abandon', 'quest:176', { source = 'test' })")
    assert wow.g["Mock"].popup.which == "ABANDON_QUEST"
    assert errors(wow) == []


def test_quest_tooltip_rows_carry_the_chain_and_the_rewards_without_experience(wow: WowRuntime):
    """Owner, Forever launch night 05.11.2026: the Orbiter's quest marks showed no reward; "gold,
    items and renown, and the chain"."""
    boot(wow)
    wow.execute(
        """
        local Logic = Bastians:GetModule('Quests').Logic
        Mock.Keep(Logic.quest(62)).rewards = { money = 125, xp = 480, rep = { { 72, 150 } }, items = { { 2589, 5 } } }
        """
    )
    rows = [
        (strip(r.text), r.value) for r in wow.eval("Bastians:GetTooltipRows('quest:62')").values()
    ]
    texts = [t for t, _ in rows]
    assert any(t.startswith("Quest chain") for t in texts) == wow.eval(
        "Bastians:GetModule('Quests').Logic.chain(62, Bastians:GetModule('Quests').State.ForLogic()) ~= nil"
    )
    assert ("Money", 125) in rows
    assert ("Reputation: Faction 72", "+150") in rows
    assert any("Linen Cloth" in t for t in texts)
    assert not any(t.startswith("Experience") for t in texts)
    # the game's tooltip host draws them the same way
    wow.execute("GameTooltip:ClearLines() Bastians.UI.TipRows(GameTooltip, 'quest:62')")
    lines = [strip(ln.left) for ln in wow.eval("GameTooltip.lines").values()]
    assert "Money" in lines
    assert errors(wow) == []


def test_a_quest_and_its_giver_say_their_tile(wow: WowRuntime):
    """ADR 0056, the facet "tile": Quests answers a quest's state as its picture, the giver with
    the quest's first mark as the line and its place in its chain; Data adds the level. A giver
    carries the number of quests it has for the character now, and none when it has none."""
    boot(wow)
    tile = wow.eval("Bastians:Entity('quest:62'):Facet('tile')")
    assert tile.line == "Marshal Dughan" and tile.mark.text == "1/3"
    assert tile.icon.endswith("done")  # in the log and ready: it looks done (ADR 0053)
    assert (tile.badge.text, tile.badge.level) == ("7", 7)  # Data's part of the same tile
    assert wow.eval("Bastians:Entity('quest:176'):Facet('tile').line") == "Wanted Poster, Group"
    assert wow.eval("Bastians:Entity('quest:176'):Facet('tile').mark") is None  # no chain
    assert wow.eval("Bastians:Entity('quest:999999'):Facet('tile')") is None  # unknown stays unsaid
    # Marshal Dughan: one quest in the log, one waiting for it: nothing to take, no mark
    assert wow.eval("Bastians:Entity('npc:240'):Facet('tile').mark") is None
    wow.execute("table.remove(Mock.questLog, 3)")  # the mine abandoned: he has it again
    wow.fire("QUEST_LOG_UPDATE")
    wow.advance(0.3)
    wow.run_frames(5)
    mark = wow.eval("Bastians:Entity('npc:240'):Facet('tile').mark")
    assert (mark.text, mark.token) == ("!1", "svcQuest")
    assert wow.eval("Bastians:Entity('quest:62'):Facet('tile').icon").endswith("quest")
    assert wow.errors == []


def test_a_zone_lists_its_chains_and_what_it_means_for_each(wow: WowRuntime):
    """quests.md "A zone's sheet": "Chains here", a row per chain with a step in the zone, by how
    far the character is; the second line says the step the character is on, where the way
    starts, or which steps are there."""
    boot(wow)
    quests = "Bastians:GetModule('Quests')"
    root = wow.eval(f"{quests}.Logic.chainRoot(76)")
    elwynn = sections(wow, "zone:1429")["quests.zone.chains"]
    assert elwynn["def"].chapter == "chains" and elwynn["def"].title == "Chains here"
    assert [(r.ref, r.text, r.meta) for r in elwynn.rows.values()] == [
        (f"chain:{root}", "The Fargodeep Mine", "Step 1 of 3: The Fargodeep Mine"),
    ]
    westfall = sections(wow, "zone:1436")["quests.zone.chains"]
    assert [r.meta for r in westfall.rows.values()] == ["Step 3 of 3 is here"]
    assert "quests.zone.chains" not in sections(wow, "zone:1453")  # no chain passes there
    # the words, case by case (an entry of Logic.chainsAmong)
    words = f"{quests}.Chains.HereWords"
    chain = "{ state = '%s', now = %s, main = { 62, 76, 11, 176, 62, 76, 11 } }"
    start = chain % ("start", 1)
    assert wow.eval(f"{words}({{ chain = {start}, steps = {{ 1, 2 }}, side = 0 }})") == (
        "Starts here with Marshal Dughan"
    )
    later = chain % ("later", "nil")
    assert wow.eval(f"{words}({{ chain = {later}, steps = {{ 3, 4, 5 }}, side = 0 }})") == (
        "Steps 3 to 5 of 7 are here"
    )
    assert wow.eval(f"{words}({{ chain = {later}, steps = {{ 2, 5, 7 }}, side = 1 }})") == (
        "3 of its 7 steps are here"
    )
    assert wow.eval(f"{words}({{ chain = {later}, steps = {{}}, side = 2 }})") == (
        "Side quests here: 2"
    )
    on = chain % ("on", 4)
    assert wow.eval(f"{words}({{ chain = {on}, steps = {{ 1, 2 }}, side = 0 }})") == (
        "Steps 1 to 2 of 7 are here"  # the character is on a step elsewhere
    )
    # two chains of one name say where their way starts
    names = wow.eval(
        f"{quests}.Chains.Names({{"
        " { id = 1, name = 'The Missing Diplomat', main = { 62 }, zones = { 1429 } },"
        " { id = 2, name = 'The Missing Diplomat', main = { 62 }, zones = { 1436 } },"
        " { id = 3, name = 'Alone', main = { 62 }, zones = { 1429 } } })"
    )
    assert dict(names.items()) == {
        1: "The Missing Diplomat - Elwynn Forest",
        2: "The Missing Diplomat - Westfall",
        3: "Alone",
    }
    assert wow.errors == []


def test_a_chain_is_a_subject_with_a_tile_and_a_page(wow: WowRuntime):
    """ADR 0055 (PA5.2): `chain:<root>` is an entity of Quests. Its name is the chain's, its
    summary the steps and levels, its place the step the player is on; its tile says the steps
    and the zones, the levels as the badge, the progress as the mark, the next step; its page
    lists the way, then where it goes."""
    boot(wow)
    quests = "Bastians:GetModule('Quests')"
    root = wow.eval(f"{quests}.Logic.chainRoot(76)")
    ref = f"chain:{root}"
    e = f"Bastians:Entity('{ref}')"
    assert wow.eval(f"{e}:Name()") == "The Fargodeep Mine"
    assert wow.eval(f"{e}:Summary()") == "3 steps, Level 7-10"
    assert wow.eval(f"{e}:Icon()").endswith("chain")
    assert wow.eval(f"#{e}:Locations()") > 0  # where its current step is
    assert [c.id for c in wow.eval(f"Bastians:GetChapters('chain', {root})").values()][:5] == [
        "steps",
        "side",
        "others",
        "rewards",
        "zones",
    ]
    tile = wow.eval(f"{e}:Facet('tile')")
    assert tile.line == "3 steps, 2 zones"
    assert (tile.badge.text, tile.badge.level, tile.badge.levelHi) == ("7-10", 7, 10)
    # quest 62 is in the log (ready to hand in): on the way, nothing done yet
    assert (tile.mark.text, tile.mark.token) == ("0/3", "typeChain")
    assert tile.note == "Next: The Fargodeep Mine"
    found = sections(wow, ref)
    steps = [(r.ref, strip(r.text)) for r in found["quests.chain.steps"].rows.values()]
    assert steps == [
        ("quest:62", "1. The Fargodeep Mine"),
        ("quest:76", "2. The Jasperlode Mine"),
        ("quest:11", "3. Riverpaw Gnoll Bounty"),
    ]
    assert [r.ref for r in found["quests.chain.zones"].rows.values()] == ["zone:1429", "zone:1436"]
    assert "quests.chain.side" not in found and "quests.chain.others" not in found  # none here
    # a step handed in: the tile follows
    wow.execute(
        "table.remove(Mock.questLog, 3); Mock.completedQuests[#Mock.completedQuests + 1] = 62"
    )
    wow.execute(f"{quests}.State.MarkDone(62)")
    wow.fire("QUEST_LOG_UPDATE")
    wow.advance(0.3)
    wow.run_frames(5)
    tile = wow.eval(f"{e}:Facet('tile')")
    assert tile.mark.text == "1/3" and tile.note == "Next: The Jasperlode Mine"
    # no chain, no subject
    assert wow.eval("Bastians:Entity('chain:424242'):Name()") is None
    assert wow.eval("Bastians:Entity('chain:424242'):Facet('tile')") is None
    assert wow.errors == []


QUEST_LINES = """
QL = { asked = 0, list = {} }
C_QuestLine = C_QuestLine or {}
C_QuestLine.GetAvailableQuestLines = function(map)
  if map == Mock.playerMap then return QL.list end
  return {}
end
C_QuestLine.RequestQuestLinesForMap = function(map) QL.asked = QL.asked + 1 end
"""


def test_the_clients_offers_stand_in_where_our_data_has_no_giver(wow: WowRuntime):
    """the minimap showed two quests to take the big map lacked.
    The layer adds what the client offers on the player's map (its world map's "!"), never a log
    quest, a hidden one or one a giver pin of ours stands for; an empty answer asks the client
    once a minute, and QUESTLINE_UPDATE draws the layer again."""
    boot(wow)
    wow.execute(QUEST_LINES)
    wow.execute(
        """
        layers = {}
        local w = Bastians:NewModule("LineWatcher", { addon = "Bastians_Quests" })
        w:On("BASTIANS_LAYER_CHANGED", function(_, _, id) layers[#layers + 1] = id end)
        local c, wx, wy = Bastians.Coords.ToWorld(Mock.playerMap, 0.42, 0.65)
        HERE = { continent = c, x1 = wx - 200, y1 = wy - 200, x2 = wx + 200, y2 = wy + 200, level = 3 }
        """
    )

    def offered() -> dict:
        return {
            p.ref: p
            for p in wow.eval("Bastians:QueryLayer('quests.available', HERE)").values()
            if getattr(p, "client", None)
        }

    assert offered() == {}
    assert wow.eval("QL.asked") == 1  # nothing known yet: the client is asked
    offered()
    assert wow.eval("QL.asked") == 1  # once a minute per map
    wow.execute(
        """QL.list = {
          { questID = 90001, questName = 'Logs for the Camp', x = 0.43, y = 0.64 },
          { questID = 90002, questName = 'A Secret', x = 0.42, y = 0.65, isHidden = true },
          { questID = 176, questName = 'Wanted: Gnoll', x = 0.42, y = 0.65 },
        }"""
    )
    pins_now = offered()
    assert list(pins_now) == ["quest:90001"]  # 176 is in the log, 90002 hidden
    p = pins_now["quest:90001"]
    assert p.status == "available" and p.label == "Logs for the Camp" and p.cluster is True
    assert list(p.quests.values()) == [90001]
    wow.fire("QUESTLINE_UPDATE")
    wow.advance(0.6)
    assert "quests.available" in list(wow.eval("layers").values())
    assert errors(wow) == []
