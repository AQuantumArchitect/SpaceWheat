"""One Chart for every inside (stage 2b.1): an authored place and a generated one open
through the same Farm.chart.

tests/chart_one_path_probe.gd boots the real game (demos_normal) and, for the Woodlot (its door
fired) and for an inside of an incorporated pair under the Forest, reports the same fields:

- a Chart that cannot pay leaves the path, the grid and the wallet where they were;
- the price is paid once, in full, and no other resource moves;
- the inside's plots are assigned in the grid, its operators are built (a non-empty
  Hamiltonian), the batcher holds it, and you stand in it;
- Up is free and stands you in the parent; Chart again is a free step in.

A missing Godot is a failure here, not a skip. The source pin keeps both kinds on the one
function: neither QuantumInstrument nor the input layer builds a world by any other road.
"""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source

PROBE = "tests/chart_one_path_probe.gd"
TAGS = ("CASE_authored", "CASE_generated")
CHECKS = ("START", "GEN")


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("chart_one_path")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=600, env=env)
    out = result.stdout + result.stderr
    lines = {}
    for line in out.splitlines():
        tag, _, payload = line.partition(" ")
        if tag in TAGS + CHECKS:
            lines[tag] = json.loads(payload)
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    missing = [t for t in TAGS + CHECKS if t not in lines]
    assert not missing, (missing, out[-3000:])
    return lines


def test_the_door_is_fired_by_the_story_and_the_generated_inside_sits_on_a_live_register(probe):
    start = probe["START"]
    assert start["ok"] and start["fired_door"] and start["door_open"], start
    assert probe["GEN"]["node_at"] is True and probe["GEN"]["register"] >= 0, probe["GEN"]


@pytest.mark.parametrize("tag", TAGS)
def test_a_chart_that_cannot_pay_changes_nothing(probe, tag):
    b = probe[tag]["broke"]
    assert b == {"refused": True, "path_same": True, "grid_same": True, "wallet_same": True,
                 "uncharted": True}, probe[tag]


@pytest.mark.parametrize("tag", TAGS)
def test_the_price_is_paid_once_and_the_inside_is_built(probe, tag):
    c = probe[tag]
    assert c["success"] and c["entered"] is False and c["charted"], c
    assert c["price"] and c["paid_once"], c
    assert c["assigned"], c
    assert c["h_nonzero"] and c["batched"], c
    assert c["standing"], c


@pytest.mark.parametrize("tag", TAGS)
def test_up_is_free_and_chart_again_is_a_free_step_in(probe, tag):
    c = probe[tag]
    assert c["up_free"], c
    assert c["again_free"], c


def test_the_two_kinds_charge_different_prices_through_the_one_function(probe):
    assert probe["CASE_authored"]["price"] == {"\U0001f4dc": 5}
    assert "\U0001f4dc" not in probe["CASE_generated"]["price"]


def test_nothing_builds_a_world_by_another_road():
    qi = read_source("Core/Instrumentation/QuantumInstrument.gd")
    chart = qi.split("func action_chart(")[1].split("\nfunc ")[0]
    assert "farm.chart(node_id)" in chart
    qii = read_source("UI/Core/QuantumInstrumentInput.gd")
    for road in ("build_inside(", "restore_charted(", "load_biome(", "materialize("):
        assert road not in qii, road
    assert "action_chart(" in qii or "farm.chart(" in qii
