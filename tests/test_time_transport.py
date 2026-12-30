"""The Ace transport through the keyboard: back, hold, play, and the past is read-only.

One rig lane per start state (the world paused, and running), pressed by hat and verb
name. Fails, not skips, without Godot; skipped with SW_SKIP_LONG=1. Taps and swipes need a
rendered field, which the headless rig lacks: past_is_read_only_probe.gd calls those entries.
"""
import os
import sys
import time
from pathlib import Path

import pytest

from conftest import ROOT, godot_or_fail

sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                          reason="SW_SKIP_LONG=1: rig lane skipped")

BREAD = "\U0001F35E"
FAST_FORWARD_SIM_S = 120 * 0.02   # ACE_FAST_FORWARD_PHRAMES ticks of the session clock


class Lane:
    def __init__(self, rig):
        from hat_keys import Hats, MenuKeys
        self.rig = rig
        self.n = 8000
        self.hats = Hats(self.run)
        self.menu = MenuKeys(self.hats.press)

    def run(self, action, **kw):
        self.n += 1
        return self.rig.run_turn(self.n, action, timeout_s=90, **kw)

    def ace(self, verb, chord=None):
        self.hats.verb(self.hats.carrier("play_back"), verb, chord=chord)

    def clock(self):
        return self.hats.clock()

    def refusals(self):
        return [e["text"] for e in self.run("hint_ledger")["entries"] if "the past is held" in e["text"]]

    def world(self):
        return (self.run("resource_snapshot")["resources"],
                self.run("probability_map", biome="TheDemos")["probability_map"],
                self.run("get_timescale", biome="TheDemos")["timescale"],
                self.run("story_flags")["flags_fired"])


def _refused_once(lane, what, press):
    before = len(lane.refusals())
    press()
    got = lane.refusals()
    assert len(got) == before + 1, "%s: %d refusal lines, wanted one: %r" % (what, len(got) - before, got[before:])


@LONG
@pytest.mark.parametrize("start_paused", [False, True])
def test_the_ace_moves_through_the_record_and_nothing_else_acts(rig_boot, start_paused):
    godot_or_fail("time transport drive")
    rig, _proc = rig_boot(prefix="sw_time_transport_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=True,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "1"}, sentinel_timeout_s=240.0)
    lane = Lane(rig)
    hats, menu = lane.hats, lane.menu
    assert lane.run("add_resource", emoji=BREAD, amount=30).get("added")
    attender = hats.carrier("attend")
    menu.pick_row("g")
    hats.verb(attender, "attend")
    hats.wait_sim(1.0)
    assert lane.run("time_skip", phrames=2000).get("ok") is not False   # 40 sim-s of record
    hats.wait_sim(0.5)
    lane.ace("measure")
    if start_paused:
        lane.ace("pause")
    before = lane.clock()
    assert before["past"] is False and before["paused"] is start_paused, before

    lane.ace("play_back")
    first = lane.clock()
    assert first["past"] and first["held"] and first["paused"] is start_paused, first
    assert first["rate"] == -1.0, first
    held_clock = first["session_clock_s"]
    assert held_clock >= before["session_clock_s"]
    lane.ace("play_back")
    assert lane.clock()["rate"] == -8.0
    time.sleep(3.0)
    lane.ace("pause")
    still = lane.clock()
    assert still["rate"] == 0.0 and still["past"] and still["session_clock_s"] == held_clock, still
    assert held_clock - still["playhead_s"] > 3.0, "the playhead went back: %r" % still

    out = lane.run("guide_step")["step"]
    assert out["why"] == "now" and "back to now" in out["text"], out
    assert out["keys"][-1] == hats.keys(hats.carrier("play_forward"), "play_forward")["verb_key"], out
    was = lane.world()
    hats.wear(hats.carrier("play_back"))
    _refused_once(lane, "Ace Strike", lambda: lane.ace("measure"))
    _refused_once(lane, "Ace Mass Strike", lambda: lane.ace("measure", chord="shift"))
    _refused_once(lane, "Captain Gather", lambda: hats.verb(hats.carrier("pop"), "pop"))
    _refused_once(lane, "Captain Chart", lambda: hats.verb(hats.carrier("chart"), "chart"))
    _refused_once(lane, "Captain Up", lambda: hats.verb(hats.carrier("ascend"), "ascend"))
    _refused_once(lane, "clock faster", menu.clock_faster)
    _refused_once(lane, "clock slower", menu.clock_slower)
    for action, args in (("inject_icon", {"biome": "TheDemos"}), ("fire_flag", {"flag_id": "woodlot_door"}),
                         ("set_stride", {"biome": "TheDemos", "stride": 4}),
                         ("add_resource", {"emoji": BREAD, "amount": 5})):
        r = lane.run(action, **args)
        assert r.get("ok") is False and r.get("error") == "past", (action, r)
        assert "the past is held" in r.get("line", ""), r
    assert lane.world() == was, "the past changed the world"
    assert lane.clock()["session_clock_s"] == held_clock

    lane.ace("play_forward")
    on = lane.clock()
    assert on["rate"] == 1.0 and on["past"], on
    lane.ace("play_forward")
    assert lane.clock()["rate"] == 8.0
    lane.ace("play_forward")
    deadline = time.monotonic() + 60
    while lane.clock()["past"]:
        assert time.monotonic() < deadline, lane.clock()
        time.sleep(0.2)
    live = lane.clock()
    assert lane.run("guide_step")["step"].get("why") != "now", "the way back is said at the present"
    assert live["paused"] is start_paused and live["held"] is start_paused, live
    assert lane.world()[0] == was[0], "playing forward cost something"
    if start_paused:
        # Nothing ran while you looked: the whole visit left the clock where it was.
        assert live["session_clock_s"] == held_clock, live
        lane.ace("play_forward")   # Play on a paused world: resumes, free.
        resumed = lane.clock()
        assert resumed["paused"] is False and lane.world()[0] == was[0], resumed

    # Live and running: F is the paid Fast-Fwd, as before.
    state = lane.run("parity_state")
    lane.run("parity_reset", frame=state["frame"], mode=state["mode"], biome=state["biome"],
             plot_idx=state["plot_idx"], paused=False)   # silences toasts, so none owns F
    bread = lane.world()[0].get(BREAD, 0)
    t0 = lane.clock()["session_clock_s"]
    lane.ace("play_forward")
    assert lane.world()[0].get(BREAD, 0) == bread - 1
    moved = lane.clock()["session_clock_s"] - t0
    assert FAST_FORWARD_SIM_S - 1e-6 <= moved < 2 * FAST_FORWARD_SIM_S, moved
