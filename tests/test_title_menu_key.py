"""The title screen opens the system menu by the key the game uses for it, and its hint
spells that key from the binding table. No other letter opens it.

tests/title_menu_key_probe.gd boots the real title and presses at it. A missing Godot is a
failure here, not a skip.
"""
import json
import os
import subprocess

from conftest import ROOT, godot_or_fail


def test_the_title_opens_the_menu_by_the_games_key(tmp_path):
    godot_or_fail()
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path),
               SW_PROBE_USER_DIR_PREFIX=str(tmp_path))
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", "tests/title_menu_key_probe.gd"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=600, env=env)
    out = result.stdout + result.stderr
    lines = [l for l in out.splitlines() if l.startswith("TITLE ")]
    assert "SCRIPT ERROR" not in out and lines, out[-4000:]
    got = json.loads(lines[0][len("TITLE "):])
    assert got["label"], got
    assert got["hint"].endswith("  ·  %s for menu" % got["label"]), got
    assert got["after_x"] is False, got
    assert got["after_key"] is True, got
    assert got["after_key_again"] is False, got
    assert got["run_started"] is False, got
