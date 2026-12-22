"""Per-frame work runs for what is drawn, and a latched parse is not redone.

Pins step 2e's waste removal: the gated-channel parse is latched once its authored
source answered; the objective banner and the key pulse share one resolution of the
live objective per poll (Guide.next_step stays uncached); a plot tile of a graph the
player does not stand in does not tick. Headless Godot, no rig.
"""
import os
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def test_view_work_smoke():
    if shutil.which("godot") is None:
        raise AssertionError("godot is not on PATH")
    r = subprocess.run(["godot", "--headless", "--script", "tests/view_work_for_the_drawn_graph_smoke.gd"],
                       cwd=ROOT, capture_output=True, text=True, timeout=300,
                       encoding="utf-8", errors="replace")
    out = r.stdout + r.stderr
    assert "smoke: 17 passed, 0 failed" in out and r.returncode == 0, out[-2500:]
