"""Compare resolved Ace chip quotes with actual bread spent by F and Shift+F."""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT


@pytest.fixture(scope="module")
def explore_rows(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    user_dir = str(tmp_path_factory.mktemp("explore_cost"))
    env = dict(os.environ, APPDATA=user_dir, XDG_DATA_HOME=user_dir, RIG_UNLOCK_ALL="1")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy",
         "--script", "tests/mass_explore_cost_probe.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", timeout=90,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0 and "SCRIPT ERROR" not in output, output[-6000:]
    prefix = "EXPLORE_TRACE "
    rows = [json.loads(line.removeprefix(prefix)) for line in output.splitlines()
            if line.startswith(prefix)]
    return {entry["phase"]: entry["row"] for entry in rows}


def test_fresh_explore_badge_matches_single_press(explore_rows):
    row = explore_rows["single"]
    assert row["revealed"]
    assert row["spent"] == 1
    assert row["chip"] == {
        "action": "explore", "cost": {"🍞": row["spent"]}, "shift_action": "reap",
    }


def test_mass_explore_spends_the_sum_of_fresh_plot_quotes(explore_rows):
    row = explore_rows["mass"]
    assert row["revealed"] == row["spent"] == 3
    assert all(chip["action"] == "explore" for chip in row["chips"])
    assert row["spent"] == sum(chip["cost"]["🍞"] for chip in row["chips"])


@pytest.mark.parametrize("phase", ["heal", "attend"])
def test_held_fogged_plot_shows_no_cost_and_spends_no_bread(explore_rows, phase):
    row = explore_rows[phase]
    assert row["revealed"]
    assert row["spent"] == 0
    assert row["chip"]["cost"] == {}
    if phase == "heal":
        assert row["healed"]
        assert row["explore_quote"] == {}
    else:
        assert row["relit"]
        assert row["chip"]["action"] == "explore"
