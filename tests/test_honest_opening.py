"""The opening, played honestly — a fresh boot at PLAYER PARITY.

RIG_UNLOCK_ALL=0 (locked hats/menus redirect), resource injection OFF, and the
drive (🍄/🧪/honest_opening.py) may only send key presses plus the read verbs
a sighted player's eyes stand in for — no fire_flag, grant_standing,
time_skip, accept_quest or claim seams (it refuses them itself).

Core Loop starts active. The drive accepts Contracts, Wayfinding,
Superposition, Entanglement and Reap the Season on the Arc, then claims
each on Charge after doing its work. Wayfinding reveals the Starter Forest
and uses the orbit grace period, Mass Strike and Mass Gather.
The test requires progress through new_voices and prints the drive report
with the first stage that could not be reached and its reason.

Long (≈2–5 min headless): skip with SW_SKIP_LONG=1; skipped without godot.
"""
import json
import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                          reason="SW_SKIP_LONG=1 — honest opening drive skipped")

REQUIRED = [
    "act0:core_loop", "act0:contracts", "act0:wayfinding",
    "act0:superposition", "act0:entanglement", "act0:reap_season",
    "first_harvest", "arc_handover:offered", "arc_handover:accepted",
    "village_stirs:offered", "village_stirs:accepted",
    "village_stirs:ready", "village_stirs:claimed",
    "first_breath:offered", "first_breath:claimed",
    "spiral_breaks:claimed", "new_voices:claimed",
]


def test_the_honest_drive_never_reaches_for_a_seam():
    import honest_opening as H
    assert H.INPUT_VERBS == {"press_key"}
    banned = {"fire_flag", "grant_standing", "add_resource", "set_resource", "time_skip",
              "accept_quest", "accept_offer", "complete_quest", "complete_or_claim",
              "claim_quest", "consume_berry", "start_at_beat", "discover_biome", "inject_icon"}
    assert not (H.READ_VERBS & banned)


@LONG
@pytest.mark.timeout(2700)  # the suite runs --timeout=300; this drive plays minutes of real time
def test_fresh_boot_plays_the_opening_at_player_parity(rig_boot):
    import honest_opening as H
    rig, _proc = rig_boot(prefix="sw_honest_opening_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    rep = H.drive(rig, log=print, through="new_voices")
    print("HONEST OPENING:", json.dumps(rep, ensure_ascii=False))
    missing = [s for s in REQUIRED if s not in rep["reached"]]
    assert not missing, "honest drive stopped at %s: %s (reached %s)" % (
        rep.get("stopped_at"), rep.get("why"), rep["reached"])
