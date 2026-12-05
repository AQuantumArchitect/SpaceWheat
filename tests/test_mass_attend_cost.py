"""Compare resolved Ace chip quotes with actual bread spent by F and Shift+F."""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT


@pytest.fixture(scope="module")
def attend_rows(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    user_dir = str(tmp_path_factory.mktemp("attend_cost"))
    env = dict(os.environ, APPDATA=user_dir, XDG_DATA_HOME=user_dir, RIG_UNLOCK_ALL="1")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy",
         "--script", "tests/mass_attend_cost_probe.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", timeout=90,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0 and "SCRIPT ERROR" not in output, output[-6000:]
    prefix = "ATTEND_TRACE "
    rows = [json.loads(line.removeprefix(prefix)) for line in output.splitlines()
            if line.startswith(prefix)]
    return {entry["phase"]: entry["row"] for entry in rows}


def test_fresh_attend_badge_matches_single_press(attend_rows):
    row = attend_rows["single"]
    assert row["revealed"]
    assert row["spent"] == 1
    # The chip shows one verb at a time (#189): no shift_action rides along.
    assert row["chip"] == {"action": "attend", "cost": {"🍞": row["spent"]}}


def test_mass_attend_spends_the_sum_of_fresh_plot_quotes(attend_rows):
    row = attend_rows["mass"]
    assert row["revealed"] == row["spent"] == 3
    assert all(chip["action"] == "attend" for chip in row["chips"])
    assert row["spent"] == sum(chip["cost"]["🍞"] for chip in row["chips"])


def test_shift_f_on_held_fogged_plot_heals_for_free(attend_rows):
    # Shift+F on Ace is mass attend, so the quote that matters is attend's.
    row = attend_rows["heal"]
    assert row["revealed"]
    assert row["healed"]
    assert row["spent"] == 0
    assert row["attend_quote"] == {}


def test_plain_f_chip_on_held_fogged_plot_is_honest_fast_forward(attend_rows):
    # Plain F there is Fast-Fwd, which honestly quotes 1 bread (#207).
    chip = attend_rows["heal"]["chip"]
    assert chip["action"] == "fast_forward"
    assert chip["cost"] == {"🍞": 1}


def test_attend_on_dark_held_plot_shows_no_cost_and_spends_no_bread(attend_rows):
    row = attend_rows["attend"]
    assert row["revealed"]
    assert row["relit"]
    assert row["spent"] == 0
    assert row["chip"]["cost"] == {}
    assert row["chip"]["action"] == "attend"
