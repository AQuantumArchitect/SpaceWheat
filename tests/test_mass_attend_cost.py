"""Compare real Captain, Ace and Druid chip quotes with wallet deltas on the same field.
Every mass verb is pressed by its verb name, on the hat and key the table gives it."""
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
    assert row["available"] and row["action"] == "attend"
    assert row["cost"] == {"🍞": row["spent"]}
    assert all(chip["action"] == "attend" for chip in row["chips"])
    assert row["spent"] == sum(chip["cost"]["🍞"] for chip in row["chips"])


def test_shift_f_on_held_fogged_plot_heals_for_free(attend_rows):
    # Shift+F on the Captain is mass attend, so the quote that matters is attend's.
    row = attend_rows["heal"]
    assert row["revealed"]
    assert row["healed"]
    assert row["spent"] == 0
    assert row["mass_cost"] == row["attend_quote"] == {}


def test_plain_f_chip_on_held_fogged_plot_is_attend_and_free(attend_rows):
    # Stage 1b: plain F on the Captain is Attend, and attending a plot that is already attended
    # is a free no-op, so the chip quotes nothing. (Measured: chip cost {} on that plot.)
    chip = attend_rows["heal"]["chip"]
    assert chip["action"] == "attend"
    assert chip["cost"] == {}


def test_strike_and_gather_charge_only_the_payable_checks(attend_rows):
    strike, gather = attend_rows["strike"], attend_rows["gather"]
    assert strike["dark"] and strike["available"]
    assert strike["banked"] == strike["spent"] == 3
    assert strike["cost"] == {"👥": strike["spent"]}
    assert gather["empty_bank"] and gather["available"]
    assert gather["released"] == 4 and gather["spent"] == 3
    assert gather["cost"] == {"🧺": gather["spent"]}


def test_without_marks_only_attend_sweeps_the_field(attend_rows):
    attend, empty, full = (attend_rows[k] for k in ("fallback", "unmarked", "full"))
    assert attend["available"] and attend["attended"] == attend["spent"] >= 5
    assert attend["cost"] == {"🍞": attend["spent"]}
    assert not empty["available"] and empty["spent"] == 0 and empty["cost"] == {}
    assert full["available"] and full["spent"] == 5
    assert full["cost"] == {"👥": full["spent"]}
    assert "full batch −5👥" in full["guide"]
    assert full["walk"] == "mass strike"  # No trip to a closed rescue stall.


@pytest.mark.parametrize(("phase", "currency"), [
    ("druid_3", "🔥"), ("spin_down", "🏜"), ("spin_up", "⛰"),
])
def test_druid_chips_show_the_whole_gate_batch(attend_rows, phase, currency):
    row = attend_rows[phase]
    assert row["available"] and row["spent"] == 3
    assert row["cost"] == {currency: row["spent"]}


def test_druid_short_wallet_keeps_the_full_quote(attend_rows):
    row = attend_rows["druid_1"]
    assert row["cost"] == {"🔥": 3}
    assert not row["available"]
    assert row["spent"] == 1  # Shift still applies the paid prefix.
