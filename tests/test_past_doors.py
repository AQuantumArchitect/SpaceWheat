"""The past is read-only through every door, and its views tell the truth.

Runs tests/past_doors_probe.gd under Godot (real UI and renderer, synthesized keys) with
its own user directory; it fails, not skips, when Godot is missing.
"""
import os
import subprocess

from conftest import ROOT, godot_or_fail


def test_pages_banner_chip_load_and_cull_in_the_past(tmp_path):
    godot_or_fail("past doors probe")
    tmp = str(tmp_path)
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp, RIG_UNLOCK_ALL="1")
    probe = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", "tests/past_doors_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=400)
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "Past doors probe:" in out and ", 0 failed" in out, out[-8000:]
