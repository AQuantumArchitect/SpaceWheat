"""A save button never writes over another run's save unasked.

Runs tests/save_buttons_probe.gd under Godot with its own user directory: the real app,
the system menu's three save buttons, full slots, one empty slot and a loaded run. It
fails, not skips, when Godot is missing.
"""
import os
import subprocess

import pytest

from conftest import ROOT, godot_or_fail


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    godot_or_fail("save buttons probe")
    tmp = str(tmp_path_factory.mktemp("sw_save_buttons"))
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp, RIG_UNLOCK_ALL="1")
    return subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/save_buttons_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=400)


def test_the_save_buttons_never_write_another_runs_save(probe):
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "Save buttons probe:" in out and ", 0 failed" in out, out[-8000:]
