"""Ace F charges once at the player boundary, including while ripening berries."""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT


@pytest.fixture(scope="module")
def fast_forward(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    user_dir = str(tmp_path_factory.mktemp("fast_forward"))
    env = dict(os.environ, APPDATA=user_dir, XDG_DATA_HOME=user_dir,
               SW_PROBE_USER_DIR_PREFIX=user_dir, RIG_UNLOCK_ALL="1")
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/fast_forward_cost_probe.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", timeout=120,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output[-4000:]
    assert "SCRIPT ERROR" not in output and "Parse Error" not in output, output[-4000:]
    prefix = "FAST_FORWARD_COST "
    rows = [json.loads(line[len(prefix):]) for line in output.splitlines()
            if line.startswith(prefix)]
    assert len(rows) == 1, output[-4000:]
    return rows[0]


def test_first_forward_resumes_without_a_skip_or_charge(fast_forward):
    resume = fast_forward["resumed"]
    assert resume["free"] and not resume["paused"]
    assert resume["chip"]["label"] == "Forward" and resume["chip"]["cost"] == {}
    assert resume["bread"] == 3 and resume["chunks"] == 0
    assert len(resume["presses"]) == 1 and resume["presses"][0]["success"]


def test_repeated_forward_charges_the_chip_price(fast_forward):
    assert fast_forward["paid"]
    chip = fast_forward["chip"]
    assert chip["action"] == "fast_forward"
    assert chip["label"] == "Forward"
    assert chip["cost"] == {"🍞": 1}
    single = fast_forward["single"]
    assert single["bread"] == 2
    assert single["chunks"] == 1
    assert len(single["presses"]) == 1 and single["presses"][0]["success"]


def test_tracked_berry_still_costs_one_bread(fast_forward):
    tracked = fast_forward["tracked"]
    assert tracked["bread"] == 1
    assert tracked["chunks"] > 1
    assert len(tracked["presses"]) == 1 and tracked["presses"][0]["success"]


def test_empty_wallet_refuses_before_skipping(fast_forward):
    resume = fast_forward["empty_resume"]
    assert not resume["paused"] and resume["bread"] == resume["chunks"] == 0
    assert len(resume["presses"]) == 1 and resume["presses"][0]["success"]
    refused = fast_forward["refused"]
    assert refused["bread"] == 0
    assert refused["chunks"] == 0
    assert len(refused["presses"]) == 1
    assert refused["presses"][0]["success"] is False
    assert refused["presses"][0]["error"] == "insufficient_resources"
    assert refused["route"] == "supply:🍞"


def test_direct_rig_skip_stays_free(fast_forward):
    direct = fast_forward["direct"]
    assert direct["bread"] == 0
    assert direct["chunks"] == 1
    assert direct["presses"] == []


def test_older_save_inherits_new_price_and_keeps_overrides(fast_forward):
    assert fast_forward["restored_costs"] == {
        "fast_forward": {"🍞": 1},
        "attend": {"🍞": 2},
    }
