import os
import shutil
import subprocess

import pytest

from conftest import ROOT


def test_charge_detail_matches_arc_and_e_pauses(tmp_path):
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path), RIG_UNLOCK_ALL="1")
    result = subprocess.run(
        [godot, "--headless", "--audio-driver", "Dummy", "--script", "tests/charge_detail_smoke.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, timeout=120,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0 and "SCRIPT ERROR" not in output, output[-9000:]
