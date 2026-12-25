"""A save made with a ready story charge comes back paid, through both load lanes.

Runs tests/ready_charge_load_probe.gd under Godot (the real app, real save and load) with
its own user directory; it fails, not skips, when Godot is missing.
"""
import os
import subprocess

from conftest import ROOT, godot_or_fail


def test_a_ready_charge_is_paid_on_load(tmp_path):
    godot_or_fail("ready charge load probe")
    tmp = str(tmp_path)
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp)
    probe = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", "tests/ready_charge_load_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=400)
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "economy not connected" not in out, out[-8000:]
    assert "Ready charge load probe:" in out and ", 0 failed" in out, out[-8000:]
