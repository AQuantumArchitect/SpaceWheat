"""Act 0 starts by exploring: the first lesson is to Chart the Forest from home,
and the lessons follow their `tutorial_step` number by one rule."""
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

from conftest import godot_or_fail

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


def test_the_drive_reports_a_chart_pressed_from_home():
    """The first lesson's Chart goes through tree_walk, not the drive's own walk; it is in
    the drive's report all the same."""
    import tree_walk

    class _Home:
        charted = False
        recorded = []

        def t(self, action, **kw):
            if action == "world_tree":
                nodes = {"r": {"name": "TheDemos", "charted": True, "parent": "", "register": -1},
                         "f": {"name": "StarterForest", "charted": self.charted, "parent": "r", "register": 0}}
                return {"world_tree": {"nodes": nodes, "path": ["r", "f"] if self.charted else ["r"]}}
            if action == "plot_glance":
                return {"plots": [{"biome": "TheDemos", "pos": [0, 0], "key": "G"}]}
            return {"active": "StarterForest" if self.charted else "TheDemos"}

        def select_plot(self, key, settle=4):
            pass

        def record_walk(self, name, presses):
            self.recorded.append((name, presses))

    home = _Home()

    class _Hats:
        def verb(self, hat, verb, settle=8):
            home.charted = True

    home.hats = _Hats()
    assert tree_walk.chart_here(home, "StarterForest") is None
    assert home.recorded == [("StarterForest", [("plot", "g"), ("verb", "chart")])]


def test_a_fresh_game_offers_wayfinding_and_chart_is_live(rig_boot):
    from honest_opening import HonestDrive
    import tree_walk

    rig, _proc = rig_boot(prefix="sw_explore_first_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"})
    driver = HonestDrive(rig)
    assert driver.step_live("wayfinding")[0] == "active", "the first lesson signs itself"
    assert driver.step_live("core_loop")[0] == ""
    # No lock on Chart: the Captain's press opens the Forest from home.
    assert tree_walk.chart_here(driver, "StarterForest") is None
    assert driver.t("biome_slots").get("active") == "StarterForest"


def test_a_lesson_counts_its_gates_from_its_offer(tmp_path):
    godot_or_fail()
    env = {**os.environ, "APPDATA": str(tmp_path), "XDG_DATA_HOME": str(tmp_path),
           "XDG_CONFIG_HOME": str(tmp_path)}
    result = subprocess.run(
        [shutil.which("godot"), "--headless", "--audio-driver", "Dummy",
         "--script", "tests/lesson_baseline_smoke.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=120,
    )
    assert result.returncode == 0, result.stdout
    assert "SCRIPT ERROR" not in result.stdout and "Parse Error" not in result.stdout, result.stdout
    assert "Lesson baseline smoke:" in result.stdout and "FAIL" not in result.stdout, result.stdout
