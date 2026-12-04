import json
import os
from pathlib import Path
import shutil
import subprocess

import pytest


PROJECT_ROOT = Path(__file__).resolve().parents[1]
ACTION_PREVIEW = PROJECT_ROOT / "UI" / "Widgets" / "ActionPreviewRow.gd"
QUEST_BOARD = PROJECT_ROOT / "UI" / "Overlays" / "QuestBoard.gd"
ICON_SUBMENU = PROJECT_ROOT / "UI" / "Core" / "Submenus" / "IconInjectionSubmenu.gd"


def test_action_preview_uses_runtime_economy_surface() -> None:
    src = ACTION_PREVIEW.read_text(encoding="utf-8")
    assert "EconomyConstants" not in src
    assert "ActionCostRuntime" not in src


def test_quest_board_uses_runtime_economy_surface() -> None:
    src = QUEST_BOARD.read_text(encoding="utf-8")
    assert "EconomyConstants" not in src
    assert "ActionCostRuntime" not in src


def test_icon_submenu_uses_runtime_injection_cost_surface() -> None:
    src = ICON_SUBMENU.read_text(encoding="utf-8")
    assert '_get_injection_cost(farm, south)' in src
    assert 'return {"energy": 1}' not in src
    assert "ActionCostRuntime.get_action_cost(" in src


def test_multi_badges_match_keyboard_spend(tmp_path):
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    env = dict(os.environ, XDG_DATA_HOME=str(tmp_path), APPDATA=str(tmp_path), RIG_UNLOCK_ALL="1")
    result = subprocess.run(
        [godot, "--headless", "--audio-driver", "Dummy", "--script", "tests/mass_explore_cost_probe.gd"],
        cwd=PROJECT_ROOT, env=env, capture_output=True, text=True, encoding="utf-8", timeout=120,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output[-4000:]
    assert "SCRIPT ERROR" not in output, output[-4000:]
    prices = json.loads(next(line.removeprefix("MULTI_COST ") for line in result.stdout.splitlines()
                            if line.startswith("MULTI_COST {")))
    for verb in ("explore", "strike", "druid"):
        price = prices[verb]
        assert price["spent"] > 1, prices
        assert price["badge"] == f'−{price["spent"]}', prices
    assert prices["strike"]["targets"] == prices["strike"]["spent"], prices
    druid = prices["druid"]
    assert not druid["available"] and druid["funded"], prices
    assert druid["held_after_refusal"] == 1, prices
    assert druid["refusal"]["cost"]["🔥"] == druid["spent"], prices
    assert f'{druid["spent"]}🔥' in druid["refusal"]["message"], prices
    for verb in ("spark", "drain"):
        assert len(prices[verb]["badges"]) > 2, prices
        assert prices[verb]["badges"] == prices[verb]["spent"], prices
    assert len(set(prices["spark"]["badges"].values())) > 1, prices
