"""Seating (stage 2b.1): the words the tree's doors promise take their seats in the root.

tests/seating_probe.gd boots the real game (demos_normal) and reports tagged JSON lines:

- BOOT: the Demos holds 👥/🌾, 🦅/🐇 and 💰/⚙ from the start of a new game;
- BEAT: the ledger_opens beat seats 🦅/🩸 as the next register, once (a second seating pass finds it);
- GROW: a word seated into a free register leaves every old register's marginal where it was
  (to 1e-12) and starts in |0>, turned only by the one dawn kick every planted register gets;
- FULL: with the root full, the next seated word relabels the LAST register that is neither kept
  (🦅/🐇, 💰/⚙, 🦅/🩸 hold doors) nor holds a charted inside; the registers kept do not move;
- V11: a version 11 save whose root holds one register loads with the seats added, the old
  register's marginal unchanged to 1e-12, and each new register starting from |0>.

A missing Godot is a failure here, not a skip.
"""
import json
import math
import os
import shutil
import subprocess

import pytest

from conftest import ROOT

PROBE = "tests/seating_probe.gd"
TAGS = ("BOOT", "BEAT", "GROW", "FULL", "V11")
BOOT_WORDS = ["\U0001f465/\U0001f33e", "\U0001f985/\U0001f407", "\U0001f4b0/\u2699"]


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("seating")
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


def test_a_new_game_roots_with_three_seats(probe):
    b = probe["BOOT"]
    assert b["root"] == "TheDemos"
    assert b["axes"] == BOOT_WORDS, b
    assert b["seat_rows"] == 5, b


def test_a_beat_seats_its_word_once_as_the_next_register(probe):
    b = probe["BEAT"]
    assert b["pair"] == "\U0001f985/\U0001fa78", b
    assert b["before"] == BOOT_WORDS and b["after"] == BOOT_WORDS + [b["pair"]], b
    assert b["qubits"] == 4, b
    assert probe["FULL"]["idempotent_beat"] is True


def test_a_seated_word_leaves_the_old_registers_alone_and_starts_near_zero(probe):
    g = probe["GROW"]
    assert g["success"] and g["qubit"] == 4 and g["registers"] == 5, g
    assert g["old_drift"] < 1e-12, g
    kick = g["dawn_kick"]
    assert g["new_p1"] == pytest.approx(math.sin(kick / 2) ** 2, abs=1e-9), g
    assert g["new_p0"] == pytest.approx(math.cos(kick / 2) ** 2, abs=1e-9), g


def test_a_full_root_relabels_the_last_register_that_is_not_kept(probe):
    f = probe["FULL"]
    assert f["capacity"] == len(f["before"]) == 5, f
    assert f["kept"] == [False, True, True, True, False], f
    assert f["target"] == 4 and f["success"] and f["qubit"] == 4, f
    assert f["after"][:4] == f["before"][:4], f
    assert f["after"][4] != f["before"][4] and f["after"][4] == "\U0001f9ff/\U0001faac", f


def test_a_version_11_root_gains_its_seats_and_keeps_its_old_register(probe):
    v = probe["V11"]
    assert v["loaded"] is True
    assert v["saved_registers"] == 1 and v["saved_dim"] == 2, v
    assert v["axes"] == BOOT_WORDS, v
    assert v["registers"] == 3, v
    assert v["old_marginal_err"] < 1e-12, v
    p1 = math.sin(v["dawn_kick"] / 2) ** 2
    assert len(v["new"]) == 2
    for m in v["new"]:
        assert m["p1"] == pytest.approx(p1, abs=1e-9) and m["p0"] == pytest.approx(1 - p1, abs=1e-9), m
