"""The step list and the menu row follow story progress (tests/menu_row_progression_smoke.gd)."""
import subprocess

from conftest import ROOT, godot_or_fail


def test_graph_chip_battery():
    godot_or_fail()
    r = subprocess.run(
        ["godot", "--headless", "--script", "tests/menu_row_progression_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300,
    )
    out = r.stdout + r.stderr
    assert r.returncode == 0, out[-3000:]
    assert "SCRIPT ERROR" not in out, out[-3000:]
    assert "0 failed" in r.stdout, out[-3000:]
