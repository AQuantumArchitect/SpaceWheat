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


def test_shift_f_on_held_fogged_plot_heals_for_free(explore_rows):
    # Shift+F on Ace is mass explore, so the quote that matters is explore's.
    row = explore_rows["heal"]
    assert row["revealed"]
    assert row["healed"]
    assert row["spent"] == 0
    assert row["explore_quote"] == {}


def test_plain_f_chip_on_held_fogged_plot_is_honest_fast_forward(explore_rows):
    # Plain F there is Fast-Fwd, which honestly quotes 1 bread (#207).
    chip = explore_rows["heal"]["chip"]
    assert chip["action"] == "fast_forward"
    assert chip["cost"] == {"🍞": 1}


def test_attend_on_dark_held_plot_shows_no_cost_and_spends_no_bread(explore_rows):
    row = explore_rows["attend"]
    assert row["revealed"]
    assert row["relit"]
    assert row["spent"] == 0
    assert row["chip"]["cost"] == {}
    assert row["chip"]["action"] == "explore"
