"""A path load leaves one instrument and one probe pool (the story shelf, the autosaves).

`load_and_apply_path` swaps the Farm under a live scene. When the new farm kept
its own bootstrap pool while the shell's instrument kept the old farm's, every
probe verb worked on a pool nobody rendered: a Cull moved columns and left the
probes behind, and the chart refused to open the plot.
"""
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
PROBE = "res://tests/load_instrument_probe.gd"
TAGS = ("LOAD", "CULL")


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("load_instrument_probe")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=600, env=env)
    out = result.stdout + result.stderr
    lines = {}
    for line in out.splitlines():
        tag, _, payload = line.partition(" ")
        if tag in TAGS:
            lines[tag] = json.loads(payload)
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    missing = [t for t in TAGS if t not in lines]
    assert not missing, (missing, out[-3000:])
    return lines


def test_the_loaded_farm_and_the_shell_share_one_instrument(probe):
    load = probe["LOAD"]
    assert load["saved"] and load["loaded"] and load["new_farm"], load
    assert load["farm_has_the_shells_instrument"], load
    assert load["one_probe_pool"], load


def test_a_cull_after_a_load_moves_the_probe_with_its_column(probe):
    cull = probe["CULL"]
    assert probe["LOAD"]["grown"] >= 1 and cull["attended"] and cull["culled"], cull
    moved = [p for p in cull["probes"] if p["north"] == cull["expected_north"]]
    assert moved and moved[0]["register"] == moved[0]["column"] == cull["expected_column"], cull
    assert all(p["register"] == p["column"] for p in cull["probes"]), cull
