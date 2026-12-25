"""SpineRecipe: walks compile from quest fields, not from hint prose."""
from __future__ import annotations

import re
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
DRUID = sr.hat_key("druid")
HADAMARD = sr.verb_key("druid", "hadamard")
CAPTAIN = sr.hat_key("captain")
DISCOVER = sr.verb_key("captain", "chart")


def _flags():
    return {f["id"]: f for f in sr.load_flags()}


# The step key, as the game's page table declares it: no page has a letter.
STEP = re.search(r'STEP_NEXT_KEY := "(.)"', (ROOT / "UI" / "Core" / "MenuRegistry.gd").read_text(encoding="utf-8")).group(1)


def _tutorial():
    return {s["tutorial_teaches"]: s for s in sr.load_tutorial()}


def test_targets_parse_matches_gloss_kinds():
    gloss = (ROOT / "Core" / "Quests" / "PredicateGloss.gd").read_text(encoding="utf-8")
    for t, spec in sr.TARGETS.items():
        assert '"%s"' % t in gloss
        assert spec.get("kind") in ("hat", "page", "gate", "biome")
    assert sr.TARGETS["gate_sequence_contains"]["kind"] == "gate"
    assert sr.TARGETS["biome_evolving"]["kind"] == "biome"
    assert sr.pred_keys({"type": "standing_gte"}).count(sr.STEP_KEY) == 1
    microscope = sr.pred_keys({"type": "biome_spectral_gap_gte"})
    assert sr.STEP_KEY in microscope and sr._hat_key("druid") in microscope
    # Farm verbs are not in the gate table: the hat table says which hat carries them.
    assert "attend" not in sr.GATE_FRAMES and sr.hat_for_verb("attend") == "captain"
    assert sr.hat_for_verb("measure") == "ace" and sr.hat_for_verb("pop") == "captain"
    assert sr.GATE_FRAMES["bell"] == "operator"


def test_every_lesson_signs_and_pays_itself():
    recipes = {
        name: sr.compile_quest({**step, "category": "TUTORIAL"})
        for name, step in _tutorial().items()
    }
    for name, recipe in recipes.items():
        assert recipe["auto_accept"] is True and recipe["auto_claim"] is True, name
        assert set(recipe["keys"]) >= {STEP, "G"}, name
    loop = recipes["core_loop"]
    assert loop["kind"] == "gate"
    assert set(loop["keys"]) >= {ATTEND, GATHER, STRIKE, CAPTAIN_LOOP, ACE}
    contracts = recipes["contracts"]
    assert contracts["kind"] == "contracts_kept_gte"
    assert set(contracts["keys"]) >= {STEP, "R"}
    assert recipes["wayfinding"]["kind"] == "mixed"
    assert set(recipes["superposition"]["keys"]) >= {DRUID, HADAMARD}


def test_village_to_mill_kinds():
    flags = _flags()
    wheel = sr.compile_flag(flags["arc_handover"])
    assert wheel["kind"] == "handshake"
    assert wheel["auto_claim"] is True
    assert set(wheel["keys"]) >= {STEP, "G"} and "R" not in wheel["keys"], "nothing to accept"
    stirs = sr.compile_flag(flags["village_stirs"])
    assert stirs["kind"] == "standing"
    assert STEP in stirs["keys"] and "💨" in stirs["teaches"]
    voices = sr.compile_flag(flags["new_voices"])
    breath = sr.compile_flag(flags["first_breath"])
    assert breath["kind"] == "berry"
    assert set(breath["keys"]) >= {ICON, TRACK, INCORPORATE}
    assert voices["kind"] == "gate"
    assert CAPTAIN in voices["keys"] and GROW in voices["keys"]
    door = sr.compile_flag(flags["woodlot_door"])
    assert door["kind"] == "discover"
    assert CAPTAIN in door["keys"] and DISCOVER in door["keys"]
    mill = sr.compile_flag(flags["mill_wakes"])
    assert mill["kind"] == "mixed"
    assert mill["teaches"] == []
    assert set(mill["keys"]) >= {ICON, TRACK, INCORPORATE, ACE, STEP}


def test_hint_keys_subset_of_recipe():
    flags = _flags()
    for fid in ("village_stirs", "new_voices", "woodlot_door", "mill_wakes", "arc_handover", "first_breath"):
        aq = flags[fid]["arc_quest"]
        stray = sr.hint_off_recipe({**aq, "source": "story"}, aq.get("hint") or "")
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
    assert sr.gold_off_spine(mill, [sr.HAT_FRAME_TO_KEY["icon"]]) is False
    assert sr.gold_off_spine(mill, [STEP]) is False
    assert sr.gold_off_spine(mill, [sr.HAT_FRAME_TO_KEY["operator"]]) is True

    gear = sr.compile_flag(_flags()["timber_rhythm"])
    assert sr.gold_off_spine(gear, [sr.HAT_FRAME_TO_KEY["icon"]]) is True
    assert sr.gold_off_spine(gear, ["L"]) is False
    assert sr.gold_off_spine(gear, [STEP]) is False


def test_mermaid_names_the_village_band():
    text = sr.to_mermaid()
    assert "village_stirs --> first_breath" in text
    assert "first_breath --> new_voices" in text
    assert "new_voices --> woodlot_door" in text
    assert "T0 --> druid_opens" in text
    assert "T2 --> loom_opens" in text
    assert "T4 --> T5" in text
    assert "first_harvest --> arc_handover" in text
    assert "loom_opens --> arc_handover" in text


def test_the_table_parse_names_every_hat_and_the_ace_verbs():
    assert set(sr.HAT_FRAME_TO_KEY) == {"spark", "icon", "merchant", "captain", "ace", "operator", "druid", "demos"}
    assert all(sr.FARM_KEYS) and all(sr.CHART_KEYS)
    assert sr.verb_key("captain", "attend", "shift") and sr.verb_key("captain", "reap", "shift+hold")
    assert sr.verb_key("ace", "measure", "shift") and not sr.verb_key("ace", "attend")


def test_walks_to_reads_the_last_page_step_of_a_line():
    step = sr.STEP_KEY
    assert sr.walks_to(f"▸ Arc [{step}] → Accept [R]", "Arc")
    through = f"▸ Arc [{step}] → Deals [{step}] → Claim [R]"
    assert sr.walks_to(through, "Deals") and not sr.walks_to(through, "Arc")
    assert sr.walks_to(f"📜 toast | ▸ Deals [{step}] — the 🧺 trade", "DEALS")
    assert not sr.walks_to("▸ [R] Claim", "Deals")


def test_a_branch_beat_waits_for_accept():
    flags = _flags()
    path = sr.compile_flag(flags["village_path_commons"])
    assert path["auto_accept"] is False and path["auto_claim"] is True
    assert set(path["keys"]) >= {STEP, "R", "G"}
