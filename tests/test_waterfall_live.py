"""The waterfall in the mounted field, driven through the rig (`waterfall_state`).

The past runs back from the orbs: the vines end on them while live, an orbit turns the graph and
not time, and Back carries the view down the vines and Play brings it back. These are reports and
geometry; what the vines look like needs eyes.
"""
import json
import sys
import time
from itertools import count

import pytest
from conftest import ROOT, godot_or_fail

sys.path.insert(0, str(ROOT / "🍄" / "🧪"))
from hat_keys import Hats  # noqa: E402

EPS = 1e-6


def test_the_vines_end_on_the_orbs_and_time_runs_back_along_them(rig_boot, tmp_path):
    godot_or_fail("waterfall live drive")
    rig, _proc = rig_boot(
        scenario_id="new_game_easy",
        allow_resource_injection=False,
        listener_log_path=tmp_path / "rig.log",
        extra_env={"RIG_UNLOCK_ALL": "0", "RIG_MOUNT_FIELD": "1"},
    )
    turns = count(10_000)

    def turn(action, **kwargs):
        kwargs.setdefault("timeout_s", 90)
        result = rig.run_turn(next(turns), action, **kwargs)
        assert result["ok"], result
        return result

    hats = Hats(turn)

    def waterfall(settle=2):
        return turn("waterfall_state", settle_frames=settle)["waterfall"]

    def field(settle=2):
        r = turn("bubble_state", settle_frames=settle)
        return r["bubbles"], r["field"]

    def verb(name):
        result = hats.verb(hats.carrier(name), name)
        assert result["ok"], result
        return result

    def select(pos):
        turn("tap", pos=pos, settle_frames=4)

    def head_at(state, pos):
        found = [h for h in state["heads"] if h.get("grid_pos") == pos]
        assert len(found) == 1, (pos, state["heads"])
        return found[0]

    def assert_heads_on_orbs(state):
        assert state["heads"], state
        for h in state["heads"]:
            assert h["to"] == pytest.approx(h["orb"], abs=EPS), h

    # 1. attend two plots and let the record run
    bubbles, _ = field(settle=6)
    first, second = [b["pos"] for b in sorted(bubbles, key=lambda b: b["pos"])][:2]
    for pos in (first, second):
        select(pos)
        verb("attend")
    hats.wait_sim(5, timeout=120)

    # 2. every orb has one line, the attended ones lit, and the vines end on the orbs
    bubbles, fld = field()
    state = waterfall(settle=20)
    assert state["graph"] == fld["rendering"]
    assert state["locked"] is True and state["camera_depth"] == 0.0 and state["past"] is False
    assert state["surfaces"] == state["report"]["blocks"] >= 1
    assert len(state["heads"]) == len(bubbles)
    assert sorted(tuple(h["grid_pos"]) for h in state["heads"]) == sorted(tuple(b["pos"]) for b in bubbles)
    assert_heads_on_orbs(state)
    attended = {tuple(b["pos"]) for b in bubbles if b["attended"]}
    assert attended == {tuple(first), tuple(second)}
    for h in state["heads"]:
        if tuple(h["grid_pos"]) in attended:
            assert h["kind"] == "bridge" and h["lit"] is True, h
            assert state["report"]["registers"][h["key"]]["samples"] >= 2, state["report"]["registers"]
        else:
            assert h["lit"] is False and h["kind"] == "unrecorded", h
            assert h["key"] not in state["report"]["registers"]
    struck_key = head_at(state, first)["key"]
    gathered_key = head_at(state, second)["key"]

    # 3. strike one, gather the other (which lets it go)
    select(first)
    before = float(hats.clock()["session_clock_s"])
    verb("measure")
    after = float(hats.clock()["session_clock_s"])
    bubbles, _ = field()
    bank = [b for b in bubbles if b["pos"] == first][0]["bank_badge"]["sig"]
    select(second)
    verb("pop")
    hats.wait_sim(3, timeout=120)

    # 4. the strike is on its vine; the gathered vine goes on dark
    bubbles, _ = field()
    assert [b for b in bubbles if b["pos"] == second][0]["attended"] is False, bubbles
    state = waterfall(settle=20)
    report = state["report"]
    strikes = [s for s in report["strikes"] if s["reg"] == struck_key]
    assert len(strikes) == 1, report["strikes"]
    assert before - EPS <= strikes[0]["t"] <= after + EPS
    assert strikes[0]["pole"] in ("north", "south"), strikes
    north, south = struck_key.split("/")
    assert (north if strikes[0]["pole"] == "north" else south) in bank, (strikes, bank)

    newest = max(s["t1"] for s in report["spans"])
    last_lit = max(s["t1"] for s in report["spans"]
                   if s["reg"] == gathered_key and s["kind"] in ("lit", "point"))
    tails = [d for d in report["dark"] if d["reg"] == gathered_key and d["kind"] == "tail"]
    assert len(tails) == 1, report["dark"]
    assert tails[0]["t0"] == pytest.approx(last_lit, abs=EPS)
    assert tails[0]["t1"] == pytest.approx(newest, abs=EPS)
    assert newest > last_lit + 1.0
    head = head_at(state, second)
    assert head["lit"] is False and head["kind"] == "bridge", head
    assert head["from"] == pytest.approx(report["last"][gathered_key]["pos"], abs=EPS)
    assert head["to"] == pytest.approx(head["orb"], abs=EPS)

    # 5. an orbit turns the graph, not time (the world held, nothing records)
    verb("pause")
    state = waterfall(settle=40)
    builds, axis = state["builds"], state["time_axis"]
    time.sleep(1.0)
    s2 = waterfall(settle=40)
    bubbles, fld = field()
    seen = {tuple(b["pos"]): b["screen_pos"] for b in bubbles}
    width, height = fld["viewport"]
    taken = [p["screen_pos"] for p in fld["plots"]] + [b["screen_pos"] for b in bubbles]

    def clearance(at):
        return min((at[0] - p[0]) ** 2 + (at[1] - p[1]) ** 2 for p in taken)

    # the middle band: the top of the screen is the banner's and the bottom the HUD's
    empty = max(([width * x / 20.0, height * y / 20.0] for x in range(3, 13) for y in range(8, 13)),
                key=clearance)
    assert clearance(empty) > fld["hit_radius"] ** 2, (empty, taken)
    turn("tap", screen=empty, drag_to=[empty[0] + 200.0, empty[1]], settle_frames=6)
    bubbles, _ = field()
    assert {tuple(b["pos"]): b["screen_pos"] for b in bubbles} != seen, "the drag turned nothing"
    state = waterfall(settle=20)
    assert hats.clock()["held"] is True, "the drag played the world on"
    assert state["builds"] == builds
    assert state["transform_is_pivot"] is True and state["time_axis"] == axis
    verb("pause")

    # 6. Back carries the view down the vines; Pause holds it there
    verb("play_back")
    one = waterfall()
    assert one["past"] is True and one["locked"] is False and one["camera_depth"] > 0.0, one
    time.sleep(0.5)
    two = waterfall()
    assert two["camera_depth"] > one["camera_depth"], (one["camera_depth"], two["camera_depth"])
    assert two["live_visible"] is False
    assert any(d["reg"] == gathered_key and d["kind"] == "tail" for d in two["report"]["dark"])
    assert len(two["heads"]) == len(state["heads"])
    verb("pause")
    held = waterfall(settle=6)
    time.sleep(0.5)
    assert waterfall()["camera_depth"] == held["camera_depth"] > 0.0

    # 7. Play forward to the present: the vines end on the orbs again
    for _ in range(3):
        verb("play_forward")
    deadline = time.monotonic() + 120
    while hats.clock()["past"]:
        assert time.monotonic() < deadline, hats.clock()
        time.sleep(0.2)
    state = waterfall(settle=6)
    assert state["locked"] is True and state["camera_depth"] == 0.0 and state["live_visible"] is True
    assert_heads_on_orbs(state)

    # 8. frame cost, reported for the cost step; not judged here
    _, fld = field()
    cost = fld["cost"]
    print("waterfall cost:", json.dumps({k: cost[k] for k in (
        "tick_us_mean", "tick_us_max", "waterfall_us_mean", "waterfall_us_max")}),
        "builds", state["builds"], "build_us_max", state["build_us_max"],
        "vertices", state["report"]["vertices"])
