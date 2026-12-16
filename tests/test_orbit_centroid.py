"""Orbit camera pivots on the centroid of rendered nodes (#178)."""
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
FIELD = ROOT / "Core/Visualization/QuantumField3D.gd"


def _src() -> str:
    return FIELD.read_text(encoding="utf-8")


def test_the_pivot_is_the_pinned_centre_of_mass_of_the_graph():
    """The force graph pins its centre of mass on the origin (FieldForceLayout.step), so the
    pivot never needs an offset: a lone register sits on the pivot and orbits in place."""
    s = _src()
    assert "func _set_orbit_anchor(" in s
    rebuild = s.split("func _rebuild(")[1].split("\nfunc ")[0]
    assert "_set_orbit_anchor(Vector3.ZERO)" in rebuild
    assert "_layout_pos" not in s and "SHELL" not in s, "the fixed shell is retired"
    layout = (ROOT / "Core/Visualization/FieldForceLayout.gd").read_text(encoding="utf-8")
    assert "Centre of mass pinned" in layout


def test_framing_measures_camera_to_pivot():
    s = _src().split("func _update_camera_framing(")[1].split("\nfunc ")[0]
    assert "_cam.position - _pivot.position" in s


def test_orbit_gate_still_recorded():
    s = _src()
    assert "_note_orbit()" in s and "ORBIT_LESSON_PX" in s
    assert "_pivot.rotate_object_local(Vector3.UP" in s


def test_headless_orbit_centroid():
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run([godot, "--headless", "--path", str(ROOT), "--script",
                        "res://tests/test_orbit_centroid.gd"],
                       capture_output=True, text=True, timeout=180)
    assert r.returncode == 0, r.stdout + r.stderr
