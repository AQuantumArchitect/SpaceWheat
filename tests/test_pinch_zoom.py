"""Issue #177: pinch-to-zoom the 3D field.

Source pins always run; the headless smoke skips when godot is not on PATH.
"""
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
FIELD = (ROOT / "Core" / "Visualization" / "QuantumField3D.gd").read_text(encoding="utf-8")
SMOKE = ROOT / "tests" / "pinch_zoom_smoke.gd"


def test_pinch_is_wired_and_clamped():
    assert "func zoom_by(" in FIELD
    assert "InputEventScreenDrag" in FIELD.split("func _input(")[1]
    assert "const CAM_DIST_MIN := 0.5" in FIELD
    assert "const CAM_DIST_MAX := 1.5" in FIELD


def test_pinch_suppresses_emulated_mouse():
    gi = FIELD.split("func _gui_input(")[1].split("\n\n\n")[0]
    assert gi.index("_pinch_blocking") < gi.index("_try_pick")


def test_rack_ignores_pinch():
    grid = (ROOT / "UI" / "PlotGridDisplay.gd").read_text(encoding="utf-8")
    assert "is_pinching" in grid.split("func _touch_drag_button")[1].split("func _touch_drag_motion")[0]


def test_browser_page_zoom_stays_off():
    html = (ROOT / "web" / "spacewheat_shell.html").read_text(encoding="utf-8")
    assert "user-scalable=no" in html and "touch-action: none" in html


def test_headless_pinch_smoke():
    if shutil.which("godot") is None:
        pytest.skip("godot not on PATH")
    proc = subprocess.run(
        ["godot", "--headless", "--path", str(ROOT), "--script", str(SMOKE)],
        capture_output=True, text=True, timeout=120,
    )
    assert proc.returncode == 0, proc.stdout[-2000:] + proc.stderr[-2000:]
