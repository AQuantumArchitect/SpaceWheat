"""Free navigation exposes the authored doors before story flags fire."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
FARM = ROOT / "Core" / "Farm.gd"
PROG = ROOT / "UI" / "Core" / "UIProgression.gd"
QII = ROOT / "UI" / "Core" / "QuantumInstrumentInput.gd"
TOOLS = ROOT / "Core" / "GameState" / "ToolConfig.gd"
CHIPS = ROOT / "Core" / "UI" / "ChipResolverRegistry.gd"
CAPTAIN = ROOT / "Core" / "UI" / "CaptainChipResolvers.gd"
CONTROLS = ROOT / "UI" / "Overlays" / "ControlsOverlay.gd"
FLAGS = ROOT / "Core" / "Quests" / "data" / "story_flags.json"
RUNTIME = ROOT / "Core" / "Quests" / "data" / "campaign_runtime.json"


def src(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def test_chart_battery_drives_the_real_discover():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/captain_chart_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, timeout=300,
    )
    tail = (result.stdout + result.stderr)[-3000:]
    assert result.returncode == 0, f"chart battery failed:\n{tail}"
    assert "Captain chart smoke:" in result.stdout, tail
    assert " 0 failed" in result.stdout, f"chart battery reported failures:\n{tail}"
    assert "SCRIPT ERROR" not in result.stdout + result.stderr, tail


def test_every_door_beat_charts_a_biome_at_the_chart_price():
    flags = json.loads(src(FLAGS))
    doors = {f["id"]: f["chart"] for f in flags if f.get("chart")}
    runtime = json.loads(src(RUNTIME))
    assert runtime["charts"] == doors
    assert doors["woodlot_door"] == "Woodlot"
    assert doors["lantern_door"] == "Lanternfall"
    assert runtime["chart_cost"] == {}


def test_chart_preview_and_keyboard_share_a_seat():
    assert "captain.r_chart" in src(TOOLS)
    assert "CaptainChipResolvers.resolve_r(ctx)" in src(CHIPS)
    assert "ctx.focused_axis()" in src(CAPTAIN)
    assert "_travel(biome_name, _instrument.current_plot_idx, false)" in src(QII)
    assert "action_enter_icon" in src(QII)
    assert "action_ascend_fractal" in src(QII)
    assert "KEY_BRACKETRIGHT" not in src(QII)


def test_guide_walks_the_route_without_a_price_or_cull():
    walk = src(PROG).split("static func _discover_walk_line()", 1)[1].split("static func ", 1)[0]
    assert "_route_hint(" in walk
    assert "_chart_short" not in walk and "_slots_full()" not in walk
    assert "chart_target_biome()" in walk
