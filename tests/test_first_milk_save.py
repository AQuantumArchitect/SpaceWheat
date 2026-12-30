"""A save the game makes on its own never writes a slot the player saves to by hand.

The first group reads the source. The second runs tests/first_milk_save_probe.gd under
Godot with its own user directory: a save in each manual slot, then the first 🍼 through
the Icon verb. It fails, not skips, when Godot is missing.
"""
import os
import re
import subprocess

import pytest

from conftest import ROOT, godot_or_fail, read_source


def test_only_the_players_save_writes_a_manual_slot():
    calls = []
    for folder in ("Core", "UI", "scenes"):
        for path in sorted((ROOT / folder).rglob("*.gd")):
            rel = path.relative_to(ROOT).as_posix()
            for line in path.read_text(encoding="utf-8").splitlines():
                if re.search(r"\bsave_state\(", line) and "func save_state(" not in line:
                    calls.append(rel)
    assert calls == ["Core/GameState/SaveLoadCoordinator.gd"]
    coordinator = read_source("Core/GameState/SaveLoadCoordinator.gd")
    body = coordinator.split("func save_game(slot: int)", 1)[1].split("\nfunc ", 1)[0]
    assert "SaveStore.save_state(state, slot)" in body


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    godot_or_fail("first milk save probe")
    tmp = str(tmp_path_factory.mktemp("sw_first_milk"))
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp, RIG_UNLOCK_ALL="1")
    return subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/first_milk_save_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=400)


def test_the_first_milk_leaves_every_manual_slot_alone(probe):
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "First milk save probe:" in out and ", 0 failed" in out, out[-8000:]
