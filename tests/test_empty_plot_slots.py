"""Drive the Demos field through the same input routes as a player."""
import json
from itertools import combinations, count
from math import dist

import pytest


def test_demos_empty_slots(rig_boot, tmp_path):
    rig, _ = rig_boot(
        scenario_id="demos_normal",
        allow_resource_injection=True,
        listener_log_path=tmp_path / "rig.log",
        extra_env={"RIG_UNLOCK_ALL": "0", "RIG_MOUNT_FIELD": "1"},
    )
    turns = count(1)

    def turn(action, **kwargs):
        if action == "tap":
            kwargs.setdefault("settle_frames", 2)
        result = rig.run_turn(next(turns), action, timeout_s=60, **kwargs)
        assert result["ok"], result
        return result

    def plots(settle_frames=0):
        return turn("bubble_state", settle_frames=settle_frames)["field"]["plots"]

    def state():
        result = turn("instrument_state")
        return result["current_plot_idx"], result["checked_plots"]

    field = turn("bubble_state")["field"]
    before = field["plots"]
    assert [p["key"] for p in before] == list("GHJKL;"), json.dumps(field)
    assert [p["occupied"] for p in before] == [True] * 5 + [False]
    width, height = field["viewport"]
    assert all(0 < x < width and 0 < y < height for x, y in (p["screen_pos"] for p in before)), json.dumps(field)
    spacing = min(dist(a["screen_pos"], b["screen_pos"]) for a, b in combinations(before, 2))
    assert spacing > 0
    print(f"Demos at {width:g}×{height:g}: minimum plot spacing {spacing:.1f}px, hit radius {field['hit_radius']:.1f}px")
    ground = before[5]["pos"]

    turn("press_key", key="SEMICOLON")
    focused = state()
    assert focused == (5, [])
    assert plots()[5]["focused"]
    turn("press_key", key="SEMICOLON")
    marked = state()
    assert marked == (5, [ground])
    assert plots()[5]["checked"]

    turn("press_key", key="SEMICOLON", shift=True)
    turn("press_key", key="g")
    turn("dispatch_ledger", clear=True)
    turn("tap", pos=ground)
    assert state() == focused
    turn("tap", pos=ground)
    assert state() == marked
    assert plots()[5]["focused"] and plots()[5]["checked"]
    assert turn("dispatch_ledger")["ledger"] == []

    turn("tap", pos=ground, shift=True)
    assert state() == focused
    for slot in before[:5]:
        turn("tap", pos=slot["pos"], touch=True)
        assert state() == (slot["pos"][0], [])
    turn("tap", pos=ground, touch=True)
    assert state() == focused

    # The last slot is the only empty target. Swiping there cannot build a gate.
    turn("dispatch_ledger", clear=True)
    turn("tap", pos=before[0]["pos"], drag_to=plots()[5]["screen_pos"])
    assert turn("dispatch_ledger")["ledger"] == []
    turn("tap", pos=ground)
    assert turn("add_resource", emoji="🌱", amount=5)["added"]
    planted = turn("inject_icon", biome="TheDemos", north="👥", south="🌾")
    assert planted["inject_result"]["success"], planted
    after = plots(settle_frames=3)
    assert [p["occupied"] for p in after] == [True] * 6
    # A graph moves the plots that are in it; the shelf does not move. Every plot that sat on
    # the shelf before and still does keeps its slot's screen position (slots are keyed by
    # plot index, never by who is lit), and every plot is on the shelf or a graph node.
    assert all("shelf" in p and "slot" in p for p in after), json.dumps(after)
    assert [p["slot"] for p in after] == list(range(6))
    for old, new in zip(before, after):
        if old["shelf"] and new["shelf"]:
            assert new["screen_pos"] == pytest.approx(old["screen_pos"], abs=0.1)
        assert all(0 < c for c in new["screen_pos"]), json.dumps(new)

    turn("dispatch_ledger", clear=True)
    turn("tap", pos=after[0]["pos"], drag_to=after[1]["screen_pos"])
    assert [entry["action"] for entry in turn("dispatch_ledger")["ledger"]] == ["build_gate"]
