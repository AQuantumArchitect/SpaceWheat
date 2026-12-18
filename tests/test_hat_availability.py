"""Locked hats are hidden and their keys don't switch (they toast why, #254); keyboard and tabs share one
availability (ToolConfig.is_frame_available -> UIProgression.is_hat_active)."""
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = ROOT / "Core" / "Quests" / "data" / "campaign_runtime.json"
TOOLS = ROOT / "Core" / "GameState" / "ToolConfig.gd"


def test_captain_ace_and_demos_are_ungated():
    hats = json.loads(RUNTIME.read_text(encoding="utf-8"))["unlocks"]["hats"]
    for h in ("spark", "icon", "merchant", "operator", "druid"):
        assert h in hats, f"{h} hat must be gated by a beat"
    assert {"ace", "captain", "demos"}.isdisjoint(hats)


def test_keyboard_availability_reads_the_progression_table():
    src = TOOLS.read_text(encoding="utf-8")
    assert "is_hat_active" in src
    assert "every hat is always selectable" not in src


def test_battery(tmp_path):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run(
        ["godot", "--headless", "--script", "tests/hat_availability_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=300,
        env=dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path),
                 SW_PROBE_USER_DIR_PREFIX=str(tmp_path)),
    )
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout, tail
