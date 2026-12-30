"""The ending gap (stage 2, step 2d): at the island_free beat the live Village's spectral gap
is at or under the bar's fire point, with the mill and without it.

tools/assays/village_gap_probe.gd boots the real game (demos_normal), starts the campaign
fixture at island_free and reads the Village's live gap with the game's own code; quick mode
stops after the beat's readings. tools/assays/gap_fire_point.gd bisects the real
QuestMath.soft_gate_inv score for where the gap bar actually fires. The bar never moves: 0.55
centre, 0.03 width, 0.85 fire threshold, so it fires at 0.52398.

A missing Godot is a failure here, not a skip.
"""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT

BAR = 0.524
FIRE_POINT = 0.52398


def _godot(script, args, tmp, timeout=600):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    cmd = ["godot", "--headless", "--audio-driver", "Dummy", "--script", script]
    if args:
        cmd += ["--"] + args
    result = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=timeout, env=env)
    out = result.stdout + result.stderr
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    return out


@pytest.fixture(scope="module")
def gap(tmp_path_factory):
    out = _godot("tools/assays/village_gap_probe.gd", ["quick"], tmp_path_factory.mktemp("village_gap"))
    rows = {}
    for line in out.splitlines():
        if line.startswith("GAP "):
            row = json.loads(line[4:])
            rows[row["check"]] = row
    for tag in ("boot", "island_free", "island_free_mill", "time"):
        assert tag in rows, (tag, out[-3000:])
    return rows


@pytest.fixture(scope="module")
def fire(tmp_path_factory):
    out = _godot("tools/assays/gap_fire_point.gd", [], tmp_path_factory.mktemp("fire_point"), timeout=120)
    found = {}
    for line in out.splitlines():
        if line.startswith("FIRE "):
            _, mode, bound = line.split(" ", 2)
            found[mode] = float(bound.split("<=")[1])
    assert set(found) == {"alone", "with_two_other_bars_at_1"}, out[-2000:]
    return found


def test_the_fixture_reaches_island_free(gap):
    row = gap["island_free"]
    # `unreproduced` lists beats whose objectives the fixture cannot replay (gate ledgers and
    # the like); the fixture still reaches the beat with its flags and its Village.
    assert row["fixture_ok"], row
    assert row["axes"] == ["👥/🍞", "🔥/❄", "💰/⚙", "🪵/🪓", "💧/🌊"], row  # the main path's five


def test_the_live_village_gap_at_island_free_is_at_or_under_the_bar(gap):
    row = gap["island_free"]
    assert 0.0 < row["gap_live"] <= BAR, row
    assert abs(row["gap_live"] - row["gap_direct"]) < 1e-9, row
    assert abs(row["gap_live"] - row["gap_preview"]) < 1e-6, row


def test_with_and_without_the_mill_the_gap_is_at_or_under_the_bar(gap):
    row = gap["island_free_mill"]
    assert 0.0 < row["gap_with_mill"] <= BAR, row
    assert 0.0 < row["gap_without_mill"] <= BAR, row


def test_the_gap_holds_after_time_with_the_village_attended(gap):
    row = gap["time"]
    assert row["attend_ok"], row
    assert 0.0 < row["gap_after_600_frames_attended"] <= BAR, row


def test_the_bar_fires_at_the_same_point_as_ever(fire):
    # The gap bar alone fires at 0.52398; inside smooth_and with the other two bars at 1.0 the
    # same bar fires higher (the product of three soft gates), 0.54303 as measured.
    assert abs(fire["alone"] - FIRE_POINT) < 1e-4, fire
    assert abs(fire["with_two_other_bars_at_1"] - 0.54303) < 1e-4, fire
