"""Act 0 starts by exploring: the first lesson is to Chart the Forest from home,
and the lessons follow their `tutorial_step` number by one rule."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))


def _data(name):
    return json.loads((ROOT / "Core/Quests/data" / name).read_text(encoding="utf-8"))


def test_lesson_zero_is_wayfinding_in_the_forests_arc():
    lesson = _data("tutorial_arc.json")["steps"][0]
    assert lesson["tutorial_teaches"] == "wayfinding" and lesson["tutorial_step"] == 0
    runtime = _data("campaign_runtime.json")
    held = runtime["lesson_arcs"]["wayfinding"]["arc"]
    arc = next(a for a in runtime["arcs"] if a["id"] == held)
    forest = next(n for n in runtime["world_tree"]["nodes"] if n["name"] == "StarterForest")
    assert held == "forest" and arc["at"] == forest["path"]
    assert lesson["state_predicates"][0] == {"type": "active_biome_is", "biome": "StarterForest"}


def test_no_welded_chain_is_left():
    assert "chain_unlocks" not in (ROOT / "Core/Quests/Quest.gd").read_text(encoding="utf-8")
    manager = (ROOT / "Core/Quests/QuestManager.gd").read_text(encoding="utf-8")
    assert "_process_chain_unlocks" not in manager
    # The one mention left strips the field from old saves.
    assert [l.strip() for l in manager.splitlines() if "chain_unlocks" in l and not l.strip().startswith("#")] \
        == ['rq0.erase("chain_unlocks")']


def test_a_fresh_game_offers_wayfinding_and_chart_is_live(rig_boot):
    from honest_opening import HonestDrive
    import tree_walk

    rig, _proc = rig_boot(prefix="sw_explore_first_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"})
    driver = HonestDrive(rig)
    assert driver.step_live("wayfinding")[0] == "offer"
    assert driver.step_live("core_loop")[0] == ""
    # No lock on Chart: the Captain's press opens the Forest from home.
    assert tree_walk.chart_here(driver, "StarterForest") is None
    assert driver.t("biome_slots").get("active") == "StarterForest"
