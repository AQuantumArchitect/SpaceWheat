"""Locked hats are hidden and their keys don't switch (they toast why, #254); keyboard and tabs share one
availability (ToolConfig.is_frame_available -> UIProgression.is_hat_active)."""
import json
import subprocess
from pathlib import Path


from conftest import godot_or_fail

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


def test_battery():
    godot_or_fail()
    r = subprocess.run(
        ["godot", "--headless", "--script", "tests/hat_availability_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, timeout=300,
    )
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout, tail
