"""The cage (owner playtest, 9 Dec): every LIT qubit wears three thin great-circle rings,
each carrying one bar (the Bloch vector projected onto that ring's plane); the focused
qubit wears one camera-facing dial instead, the checked ones the same dial in cyan; the
focused dial and its bar glow, the checked ones while multi-select is live; a dark plot
has none; and the marks the cage replaced are gone. Plus #302: the state dot draws after
the pole emoji.

The headless drive reads what the field DRAWS (node transforms and materials, through
`bubble_state`), then restates the expected bars from the GlyphReading r/theta/phi the
same read reports.
"""
import json
import math
import re
from itertools import count
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
FIELD = ROOT / "Core/Visualization/QuantumField3D.gd"

RETIRED = {"eq", "axisline", "ring", "phase_light"}
AXES = {"XY": ("x", "y"), "YZ": ("y", "z"), "ZX": ("z", "x")}


def bloch(reading):
    r, th, ph = reading["r"], reading["theta"], reading["phi"]
    st = math.sin(th)
    return {"x": r * st * math.cos(ph), "y": r * math.cos(th), "z": r * st * math.sin(ph)}


def expected_bars(reading, min_len=0.012):
    v = bloch(reading)
    out = {}
    for plane, (a, b) in AXES.items():
        length = math.hypot(v[a], v[b])
        if length >= min_len:
            out[plane] = (math.atan2(v[b], v[a]), length)
    return out


def angle_gap(a, b):
    return abs((a - b + math.pi) % math.tau - math.pi)


def body(name):
    parts = FIELD.read_text(encoding="utf-8").split("func %s(" % name)
    assert len(parts) > 1, name
    return parts[1].split("\nfunc ")[0]


# ---------------------------------------------------------------- source pins

def test_the_state_dot_draws_after_the_pole_emoji_302():
    src = FIELD.read_text(encoding="utf-8")
    prio = int(re.search(r"const DOT_PRIORITY := (\d+)", src).group(1))
    assert prio > 0
    assert "dmat.render_priority = DOT_PRIORITY" in src
    assert "dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA" in src, (
        "an opaque dot is drawn before the alpha pass the emoji sit in"
    )
    pole = body("_pole_sprite")
    assert "no_depth_test = true" in pole, "the emoji still read through the ball"
    sprite_prio = int(re.search(r"sp\.render_priority = (-?\d+)", pole).group(1))
    assert sprite_prio < prio, "the emoji must sit below the dot's render priority"


def test_the_retired_marks_are_not_built_any_more():
    src = FIELD.read_text(encoding="utf-8")
    spawn = body("_spawn")
    for gone in ("TorusMesh", "axisline", "BoxMesh"):
        assert gone not in spawn, f"_spawn still builds {gone}"
    for gone in ("_build_phi_lights", "_hide_phi_light", "_lights", "LIGHT_RADIUS", "VC.ripeness"):
        assert gone not in src, f"{gone} is a retired mark"
    assert "ripeness" not in (ROOT / "Core/Visualization/VisualizationConstants.gd").read_text(encoding="utf-8")


def test_multi_live_reaches_the_field_from_the_one_asker_and_not_from_input():
    ctl = (ROOT / "UI/Managers/UIContextController.gd").read_text(encoding="utf-8")
    assert '"set_multi_live"' in ctl and "_multi_live" in ctl
    assert "Input." not in body("set_multi_live") and "is_key_pressed" not in FIELD.read_text(encoding="utf-8")


def test_the_cage_meshes_are_built_once_and_shared():
    spawn_cage = body("_spawn_cage")
    assert "_cage_ring_mesh" in spawn_cage and "_cage_bar_mesh" in spawn_cage
    for fresh in ("ArrayMesh.new", "SphereMesh.new", "TorusMesh.new"):
        assert fresh not in spawn_cage


# ------------------------------------------------------------------- the drive

def _stand_in_the_forest(rig):
    """A new game stands in the root; the test reads a booted Forest, so walk there by key."""
    import sys
    from pathlib import Path
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "\U0001F344" / "\U0001F9EA"))
    from honest_opening import HonestDrive
    HonestDrive(rig, log=lambda *_a, **_k: None).to_biome("StarterForest")


def test_the_cage_on_a_booted_biome(rig_boot, tmp_path):
    rig, _ = rig_boot(
        scenario_id="new_game_easy",
        allow_resource_injection=False,
        listener_log_path=tmp_path / "rig.log",
        extra_env={"RIG_UNLOCK_ALL": "0", "RIG_MOUNT_FIELD": "1"},
    )
    _stand_in_the_forest(rig)
    turns = count(10_000)

    def turn(action, **kwargs):
        kwargs.setdefault("timeout_s", 60)
        result = rig.run_turn(next(turns), action, **kwargs)
        assert result["ok"], result
        return result

    def look(settle=3):
        r = turn("bubble_state", settle_frames=settle)
        return r["bubbles"], r["field"]

    # Boot: nothing is attended and nothing is selected (the NULL start), so no plot wears a
    # dial, and a dark plot reads nothing: no bar, no cage, no retired node, anywhere.
    bubbles, field = look(settle=6)
    assert len(bubbles) >= 3, field["registers"]
    for b in bubbles:
        assert not b["lit"]
        assert b["cage"]["rings"] == 0 and b["cage"]["bars"] == [], json.dumps(b)
        assert not (RETIRED & set(b["marks"])), b["marks"]
    assert all(b["cage"]["dial"] == "" for b in bubbles), "NULL start: no dial until G or a tap"

    # Attend the second plot, then the first: the first is focused (ONE glowing dial, no rings
    # on the ball), the second is lit and unfocused, so it wears the cage.
    turn("press_key", key="h")
    turn("press_key", key="f")
    turn("press_key", key="g")
    turn("press_key", key="f")
    bubbles, field = look()
    assert bubbles[0]["lit"] and bubbles[1]["lit"] and not bubbles[2]["lit"]
    focus = bubbles[0]["cage"]
    assert focus["dial"] == "focus" and focus["glow"] and focus["rings"] == 0 and focus["bars"] == []
    assert field["plots"][0]["dial"] == "focus" and field["plots"][0]["glow"]
    cage = bubbles[1]["cage"]
    assert cage["dial"] == "" and not cage["glow"]
    assert cage["rings"] == 3
    reading = cage["reading"]
    want = expected_bars(reading)
    got = {bar["plane"]: bar for bar in cage["bars"]}
    assert set(got) == set(want), (got, want, reading)
    assert got, "a bubble off the pole has bars"
    for plane, (angle, length) in want.items():
        assert got[plane]["length"] == pytest.approx(length, abs=1e-3), plane
        if length > 0.05:
            assert angle_gap(got[plane]["angle"], angle) < 1e-3, plane
        assert got[plane]["length"] <= reading["r"] + 1e-3, "a bar never outruns the vector"
    assert 0.0 <= reading["ask"] <= 1.0
    assert cage["brightness"] == pytest.approx(0.18 + 0.72 * reading["ask"], abs=1e-3)

    # Check the first plot (a second press of its key), then move focus: it keeps the checked
    # dial (no rings) and, with multi-select off, does not glow.
    turn("press_key", key="g")
    turn("press_key", key="h")
    bubbles, field = look()
    assert field["plots"][0]["checked"] and not field["plots"][0]["focused"]
    assert bubbles[0]["cage"]["dial"] == "checked" and bubbles[0]["cage"]["rings"] == 0
    assert bubbles[0]["cage"]["bars"] == []
    assert not field["multi_live"] and not bubbles[0]["cage"]["glow"]
    assert bubbles[1]["cage"]["dial"] == "focus" and bubbles[1]["cage"]["glow"]

    # Multi-select live: the checked dial and its bar now glow too.
    assert turn("multi_select", on=True)["multi_select_mode"]
    bubbles, field = look(settle=6)
    assert field["multi_live"]
    assert field["plots"][0]["checked"] and field["plots"][0]["glow"]
    assert bubbles[0]["cage"]["glow"]
    assert turn("multi_select", on=False)["multi_select_mode"] is False
    bubbles, field = look(settle=6)
    assert not field["multi_live"] and not bubbles[0]["cage"]["glow"]
