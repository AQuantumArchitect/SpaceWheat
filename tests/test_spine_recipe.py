"""SpineRecipe: walks compile from quest fields, not from hint prose."""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HIVE = ROOT / "🍄" / "🧪" / "hive"
sys.path.insert(0, str(HIVE))
import spine_recipe as sr  # noqa: E402

# Hat and verb keys are asked of the table (ToolConfig.gd, parsed by spine_recipe), never typed here.
ACE = sr.hat_key("ace")
CAPTAIN_LOOP = sr.hat_key("captain")
ATTEND = sr.verb_key("captain", "attend")
STRIKE = sr.verb_key("ace", "measure")
GATHER = sr.verb_key("captain", "pop")
ICON = sr.hat_key("icon")
TRACK = sr.verb_key("icon", "toggle_berry_track")
INCORPORATE = sr.verb_key("icon", "incorporate_icon")
GROW = sr.verb_key("captain", "inject_icon")
SHAPE = sr.captain_mode_key("shaping")
DRUID = sr.hat_key("druid")
HADAMARD = sr.verb_key("druid", "hadamard")
CAPTAIN = sr.hat_key("captain")
DISCOVER = sr.verb_key("captain", "discover_biome")


def _flags():
    return {f["id"]: f for f in sr.load_flags()}


def _tutorial():
    return {s["tutorial_teaches"]: s for s in sr.load_tutorial()}


def test_targets_parse_matches_gloss_kinds():
    gloss = (ROOT / "Core" / "Quests" / "PredicateGloss.gd").read_text(encoding="utf-8")
    for t, spec in sr.TARGETS.items():
        assert '"%s"' % t in gloss
        assert spec.get("kind") in ("hat", "menu", "gate", "biome")
    assert sr.TARGETS["gate_sequence_contains"]["kind"] == "gate"
    assert sr.TARGETS["biome_evolving"]["kind"] == "biome"
    # Farm verbs are not in the gate table: the hat table says which hat carries them.
    assert "attend" not in sr.GATE_FRAMES and sr.hat_for_verb("attend") == "captain"
    assert sr.hat_for_verb("measure") == "ace" and sr.hat_for_verb("pop") == "captain"
    assert sr.GATE_FRAMES["bell"] == "operator"


def test_tutorial_clocks_follow_signed_lessons():
    recipes = {
        name: sr.compile_quest({**step, "category": "TUTORIAL"})
        for name, step in _tutorial().items()
    }
    loop = recipes.pop("core_loop")
    assert loop["auto_accept"] is True and loop["auto_claim"] is True
    assert loop["kind"] == "gate"
    assert set(loop["keys"]) >= {ATTEND, GATHER, STRIKE, CAPTAIN_LOOP, ACE}
    for name, recipe in recipes.items():
        assert recipe["auto_accept"] is False, name
        assert recipe["auto_claim"] is False, name
        assert set(recipe["keys"]) >= {"X", "Y", "U", "R"}, name
    contracts = recipes["contracts"]
    assert contracts["kind"] == "contracts_kept_gte"
    assert set(contracts["keys"]) >= {"C", "Y", "U"}
    assert recipes["wayfinding"]["kind"] == "mixed"
    assert set(recipes["superposition"]["keys"]) >= {DRUID, HADAMARD}


def test_village_to_mill_kinds():
    flags = _flags()
    wheel = sr.compile_flag(flags["arc_handover"])
    assert wheel["kind"] == "handshake"
    assert wheel["auto_claim"] is True
    assert set(wheel["keys"]) >= {"X", "Y", "R"}
    stirs = sr.compile_flag(flags["village_stirs"])
    assert stirs["kind"] == "standing"
    assert "C" in stirs["keys"] and "💨" in stirs["teaches"]
    voices = sr.compile_flag(flags["new_voices"])
    breath = sr.compile_flag(flags["first_breath"])
    assert breath["kind"] == "berry"
    assert set(breath["keys"]) >= {"U", ICON, TRACK, INCORPORATE}
    assert SHAPE not in breath["keys"]
    assert voices["kind"] == "gate"
    assert set(voices["keys"]) >= {"Y", CAPTAIN, SHAPE, GROW}
    assert ICON not in voices["keys"]
    timber = sr.compile_flag(flags["woodlot_wakes"])
    assert set(timber["keys"]) >= {"Y", CAPTAIN, SHAPE, GROW}
    assert ICON not in timber["keys"]
    door = sr.compile_flag(flags["woodlot_door"])
    assert door["kind"] == "discover"
    assert set(door["keys"]) >= {"Y", "G", CAPTAIN, "1", DISCOVER}
    assert SHAPE not in door["keys"]
    mill = sr.compile_flag(flags["mill_wakes"])
    assert mill["kind"] == "mixed"
    assert mill["teaches"] == []
    assert set(mill["keys"]) >= {CAPTAIN, SHAPE, GROW, ICON, TRACK, INCORPORATE, ACE, "X", "U", "C", "Y"}


def test_web_routes_follow_bookmarks_and_chart_each_seat():
    assert sr.route_keys("TheDemos") == ["T"]
    assert sr.route_keys("PastoralCommons") == ["I"]
    assert sr.route_keys("BloodLedger") == ["O"]
    assert sr.route_keys("Woodlot") == ["Y", CAPTAIN, "1", "G", DISCOVER]
    assert sr.route_keys("FreshwaterSpring") == ["Y", CAPTAIN, "1", "H", DISCOVER]
    assert sr.route_keys("ZenoLatch") == ["O", CAPTAIN, "1", "H", DISCOVER, "G", DISCOVER]
    assert sr.route_keys("NullingChamber") == ["O", CAPTAIN, "1", "H", DISCOVER, "H", DISCOVER]
    assert sr.route_keys("unmapped") == []
    assert sr.kind({"state_predicates": [{"type": "biome_evolving", "biome": "BloodLedger"}]}) == "travel"
    spring = sr.compile_flag(_flags()["spring_door"], unlocked_biomes=["FreshwaterSpring"])
    assert set(spring["keys"]) >= {"Y", "H", CAPTAIN, DISCOVER}
    assert not sr.gold_off_spine(spring, ["H"])
    assert sr.gold_off_spine(spring, ["J"])


def test_growth_and_incorporation_do_not_borrow_the_arc_accept_key():
    assert sr.GROW_KEYS == (CAPTAIN, "2", GROW)
    assert sr.BERRY_KEYS == (ICON, TRACK, INCORPORATE)
    assert all(sr.GROW_KEYS + sr.BERRY_KEYS)
    assert sr.hat_for_verb("inject_icon") == "captain"
    assert sr.hat_for_verb("incorporate_icon") == "icon"
    assert sr.verb_key("icon", "inject_icon") == ""
    for pred in ({"type": "gate_sequence_contains", "gate": "inject_icon"},
                 {"type": "atom_in_biome"}, {"type": "home_biome_has_emoji"}):
        assert set(sr.pred_keys(pred)) >= set(sr.GROW_KEYS)
        assert ICON not in sr.pred_keys(pred)
    assert set(sr.pred_keys({"type": "icon_incorporated"})) == set(sr.BERRY_KEYS)


def test_hint_keys_subset_of_recipe():
    flags = _flags()
    for fid in ("village_stirs", "new_voices", "woodlot_door", "mill_wakes", "arc_handover", "first_breath",
                "woodlot_contact", "woodlot_wakes", "spring_door", "spring_contact", "ledger_opens",
                "lantern_door", "lantern_wakes", "watching_keeps", "hiding_in_the_light"):
        aq = flags[fid]["arc_quest"]
        quest = {**aq, "source": "story", "scope": flags[fid].get("scope")}
        stray = sr.hint_off_recipe(quest, aq.get("hint") or "")
        assert stray == [], "%s hint names %s outside the compiled keys" % (fid, stray)
    steps = _tutorial()
    for name, step in steps.items():
        q = {**step, "category": "TUTORIAL"}
        stray = sr.hint_off_recipe(q, step.get("tutorial_hint") or "")
        assert stray == [], "%s tutorial_hint names %s outside the compiled keys" % (name, stray)


def test_every_arc_quest_compiles_keys():
    missing = []
    for flag in sr.load_flags():
        aq = flag.get("arc_quest")
        if not isinstance(aq, dict) or not aq:
            continue
        rec = sr.compile_flag(flag)
        if not rec["keys"]:
            missing.append(flag["id"])
    assert missing == [], "arc_quest compiled empty keys: %s" % missing


def test_live_recipe_pair_missing_outranks_children():
    fired = ["first_harvest", "loom_opens", "arc_handover", "village_stirs", "first_breath"]
    rec = sr.live_recipe(fired, known_icons=[])
    assert rec is not None
    assert rec["id"] == "village_stirs"
    assert rec["clock"] == "unsigned_or_language"

    tracked = sr.live_recipe(fired, completed_flags=[])
    assert tracked is not None
    assert tracked["id"] == "first_breath"

    known = [{"north": "💨", "south": "🔨"}]
    breath = sr.live_recipe(fired, known_icons=known)
    assert breath is not None
    assert breath["id"] == "first_breath"

    # A ledger claim opens the next quest even before its flag fires.
    after_breath = sr.compile_live_from_dump({
        "flags_fired": fired,
        "known_icons": known,
        "completed_flags": ["first_breath"],
    })
    assert after_breath is not None
    assert after_breath["id"] == "spiral_breaks"

    # Older dumps can use a fired child as evidence of a passed door.
    woodlot = sr.live_recipe(fired + ["new_voices", "woodlot_door"], known_icons=known)
    assert woodlot is not None
    assert woodlot["id"] == "woodlot_door"


def test_gold_off_spine_follows_current_mill_objectives():
    rec = sr.live_recipe(["loop_remembers", "mill_wakes"], known_icons=[])
    assert rec is not None
    assert rec["id"] == "loop_remembers"
    mill = sr.live_recipe(
        ["loop_remembers", "mill_wakes"], completed_flags=["loop_remembers"],
    )
    assert mill is not None
    assert mill["id"] == "mill_wakes"
    assert sr.gold_off_spine(mill, ["5"]) is False
    assert sr.gold_off_spine(mill, ["C"]) is False
    assert sr.gold_off_spine(mill, ["9"]) is True

    gear = sr.compile_flag(_flags()["timber_rhythm"])
    assert sr.gold_off_spine(gear, ["5"]) is True
    assert sr.gold_off_spine(gear, ["L"]) is False
    assert sr.gold_off_spine(gear, ["C"]) is False


def test_mermaid_names_the_village_band():
    text = sr.to_mermaid()
    assert "village_stirs --> first_breath" in text
    assert "first_breath --> new_voices" in text
    assert "new_voices --> woodlot_door" in text
    assert "T2 --> druid_opens" in text
    assert "T3 --> loom_opens" in text
    assert "T4 --> T5" in text
    assert "first_harvest --> arc_handover" in text
    assert "loom_opens --> arc_handover" in text


def test_the_table_parse_names_every_hat_and_the_ace_verbs():
    assert set(sr.HAT_FRAME_TO_KEY) == {"spark", "icon", "merchant", "captain", "ace", "operator", "druid", "demos"}
    assert sr.hat_key("demos") == "`"
    assert all(sr.FARM_KEYS) and all(sr.DISCOVER_KEYS)
    assert sr.verb_key("captain", "attend", "shift") and sr.verb_key("captain", "reap", "ctrl+shift")
    assert sr.verb_key("ace", "measure", "shift") and not sr.verb_key("ace", "attend")
