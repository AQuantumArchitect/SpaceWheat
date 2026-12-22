"""tree_walk.chart_here charts an authored place through the real keyboard road.

An authored place's register is whichever register of its parent graph carries its
pair now; the rig's `world_tree` verb must report it (never -1 for a place whose
parent holds its pair), and `chart_here` must end standing in the inside it charted.
Boots one rig lane headless (about a minute); skipped with SW_SKIP_LONG=1.
"""
import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                          reason="SW_SKIP_LONG=1: rig lane skipped")


@LONG
def test_chart_here_charts_the_woodlot_from_the_village_and_stands_in_it(rig_boot):
    import tree_walk
    from honest_opening import HonestDrive
    rig, _proc = rig_boot(prefix="sw_tree_walk_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=True,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    drive = HonestDrive(rig, log=print)
    started = rig.run_turn(9001, "start_at_beat", timeout_s=120, id="woodlot_door", wait_frames=0)
    assert started.get("ok"), started
    node = tree_walk.node_named(drive, "Woodlot")
    assert node is not None and not node["charted"], node
    assert node["register"] >= 0, "an authored place reports the register its parent carries: %s" % node
    rig.run_turn(9002, "add_resource", timeout_s=60, emoji="\U0001F4DC", amount=10)
    # A fresh boot charts the root alone and the scenario has charted the Village
    # from its plot: the walk from the root into the Village is Chart, as a player
    # presses it, and only then the Woodlot is charted from inside the Village.
    village = tree_walk.node_named(drive, "Village")
    assert village is not None and village["charted"], village
    assert drive.t("biome_slots").get("active") == "TheDemos", "the walk starts at the root"
    presses = tree_walk.walk_to(drive, "Village")
    assert ("verb", "chart") in presses, presses
    assert tree_walk.chart_here(drive, "Woodlot") is None
    assert tree_walk.node_named(drive, "Woodlot")["charted"]
    assert drive.t("biome_slots").get("active") == "Woodlot"
