"""The session clock: one count of the simulated time this world has run, saved, never wrapped.

The first group reads the source. The second runs tests/session_clock_probe.gd under Godot
with its own user directory; it fails, not skips, when Godot is missing.
"""
import os
import subprocess

import pytest

from conftest import ROOT, godot_or_fail, read_source

SOURCE_DIRS = ("Core", "UI", "scenes", "Scenarios")


def _sources():
    for d in SOURCE_DIRS:
        for pattern in ("*.gd", "*.tres"):
            yield from (ROOT / d).rglob(pattern)


def test_the_clock_has_one_writer():
    farm = read_source("Core/Farm.gd")
    assert farm.count("session_clock_s += ") == 1
    # Three callers: the physics tick, a time skip, a reap.
    assert farm.count("advance_session_clock(") == 4
    writers = [p.name for p in _sources()
               if "session_clock_s +=" in p.read_text(encoding="utf-8")
               or "advance_session_clock(" in p.read_text(encoding="utf-8")]
    assert writers == ["Farm.gd"], writers


def test_the_dead_game_time_field_is_gone():
    hits = [str(p.relative_to(ROOT)) for p in _sources()
            if "game_time =" in p.read_text(encoding="utf-8")
            or ".game_time" in p.read_text(encoding="utf-8")
            or "var game_time" in p.read_text(encoding="utf-8")]
    assert hits == []


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    godot_or_fail("session clock probe")
    tmp = str(tmp_path_factory.mktemp("sw_session_clock"))
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp)
    return subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/session_clock_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=400)


def test_the_probe_passes(probe):
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "Session clock probe:" in out and ", 0 failed" in out, out[-8000:]
