"""A newly incorporated icon is easy to find in The Demos (#193)."""

import os
import shutil
import subprocess

import pytest

from conftest import ROOT


def test_incorporation_toast_opens_demos_and_open_field_refreshes(tmp_path):
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    env = dict(
        os.environ,
        APPDATA=str(tmp_path),
        XDG_DATA_HOME=str(tmp_path),
        SW_PROBE_USER_DIR_PREFIX=str(tmp_path),
        RIG_SKIP_WELCOME="1",
        SW_CLASSIC_2D="0",
    )
    result = subprocess.run(
        [godot, "--headless", "--audio-driver", "Dummy", "--fixed-fps", "30",
         "--script", "tests/incorporation_demos_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=300, env=env,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output[-7000:]
    assert "SCRIPT ERROR" not in output and "Parse Error" not in output, output[-7000:]
    assert "Incorporation and The Demos:" in output
