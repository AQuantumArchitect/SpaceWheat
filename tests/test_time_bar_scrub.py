"""The time bar is a slider over the record, and a live page in the past is veiled.

Runs tests/time_bar_scrub_probe.gd under Godot (real UI and renderer, synthesized pointer
and key events) with its own user directory; it fails, not skips, when Godot is missing.
"""
import os
import subprocess

import pytest

from conftest import ROOT, godot_or_fail


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    godot_or_fail("time bar scrub probe")
    tmp = str(tmp_path_factory.mktemp("sw_time_bar"))
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp, RIG_UNLOCK_ALL="1")
    return subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/time_bar_scrub_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=400)


def test_the_bar_scrubs_the_record_and_pages_are_veiled_in_the_past(probe):
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "Time bar probe:" in out and ", 0 failed" in out, out[-8000:]
