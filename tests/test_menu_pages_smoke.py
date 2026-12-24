"""Every page opens through one host, on the real stack and overlays (tests/menu_pages_smoke.gd)."""
import os
import subprocess

from conftest import ROOT, godot_or_fail


def test_menu_pages_smoke():
    godot_or_fail()
    env = {k: v for k, v in os.environ.items() if k != "RIG_UNLOCK_ALL"}
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/menu_pages_smoke.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8",
        errors="replace", timeout=300,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output[-5000:]
    assert "0 failed" in result.stdout, output[-5000:]
    assert "SCRIPT ERROR" not in output, output[-5000:]


def test_the_rig_opens_pages_by_id(rig_boot):
    """The rig's show_page verb is the game's own door: a page id in, the page on screen out."""
    rig, _proc = rig_boot(prefix="sw_pytest_show_page_", scenario_id="new_game_easy")
    opened = rig.run_turn(1, "show_page", page="controls/guide", timeout_s=60)
    assert opened["ok"] and opened["opened"] and opened["page"] == "controls/guide", opened
    unknown = rig.run_turn(2, "show_page", page="quests", timeout_s=60)
    assert unknown["opened"] is False and unknown["page"] == "controls/guide", unknown
