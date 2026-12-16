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
    pr = rep["presses"]
    assert pr["total"] == pr["sent"] > 0
    assert set(pr["by_class"]) == {"menu", "farm", "nav"}
    for act in ("act0", "act1"):
        assert pr["by_act"][act]["total"] > 0, act


class _CountingRig:
    """Answers the reads the named presses make (two hats, the Captain worn first);
    records every key sent and wears the hat a hat key names."""

    HATS = [{"hat": "captain", "hat_key": "7", "modes": [{"mode": "tending", "mode_index": 0, "mode_key": "1"},
                                                          {"mode": "shaping", "mode_index": 1, "mode_key": "2"}]},
            {"hat": "ace", "hat_key": "8", "modes": [{"mode": "probe", "mode_index": 0, "mode_key": "1"}]}]
    VERBS = {("captain", "attend"): "F", ("captain", "pop"): "Q", ("ace", "measure"): "R",
             ("captain", "reap"): "Q"}

    def __init__(self):
        self.keys = []
        self.worn = "captain"

    def run_turn(self, n, action, timeout_s=60, **kw):
        if action == "press_key":
            self.keys.append((kw["key"], kw.get("shift", False)))
            for h in self.HATS:
                if kw["key"] == h["hat_key"]:
                    self.worn = h["hat"]
            return {}
        if action == "confirm_state":
            return {"current_frame": self.worn}
        if action == "parity_state":
            return {"mode": 0}
        if action == "hat_table":
            return {"hats": self.HATS}
        if action == "hat_keys":
            key = self.VERBS[(kw["hat"], kw["verb"])]
            chord = "ctrl+shift" if kw["verb"] == "reap" else ""
            return {"ok": True, "verb_key": key, "mode_index": 0, "mode_key": "1", "chord": chord,
                    "presses": [{"mode_index": 0, "mode_key": "1", "key": key, "chord": chord}]}
        raise AssertionError(action)


def test_presses_are_counted_by_class_and_act_and_add_up_to_the_total_sent():
    import honest_opening as H
    rig = _CountingRig()
    d = H.HonestDrive(rig, log=lambda *_: None)
    d.act = "act0"
    d.menu.open_arc()                     # menu
    d.menu.close()                        # menu
    d.go_biome("b")                       # nav
    d.select_plot("g")                    # farm
    d.attend()                            # farm: the Captain is worn first, no hat switch
    d.act = "act1"
    d.go_biome("b")                       # nav
    d.strike()                            # nav (wear the Ace) + farm
    d.gather_bank()                       # nav (back to the Captain) + farm
    rep = d.press_report()
    assert rep["by_act"]["act0"] == {"menu": 2, "farm": 2, "nav": 1, "total": 5}
    assert rep["by_act"]["act1"] == {"menu": 0, "farm": 2, "nav": 3, "total": 5}
    assert rep["by_class"] == {"menu": 2, "farm": 4, "nav": 4}
    assert rep["total"] == rep["sent"] == len(rig.keys) == 10
    # The keyboard loop crosses hats twice per attend, strike, gather; the report counts them.
    assert rep["hat_switches"] == {"setup": 0, "act0": 0, "act1": 2, "act2": 0}
    assert rep["loop_hat_switches"] == rep["hat_switches"]
    assert rep["loop_verbs"] == {"setup": 0, "act0": 1, "act1": 2, "act2": 0}


def test_every_press_the_drive_sends_has_a_class():
    import honest_opening as H
    d = H.HonestDrive(_CountingRig(), log=lambda *_: None)
    with pytest.raises(AssertionError):
        d.press("x", kind="other")
