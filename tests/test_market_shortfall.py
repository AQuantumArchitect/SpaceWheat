"""A disabled plant option links to the stall that pays its missing atom."""
import os
import shutil
import subprocess

import pytest

from conftest import ROOT


def test_plant_shortfall_uses_the_live_market(tmp_path):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    env = dict(os.environ, XDG_DATA_HOME=str(tmp_path), APPDATA=str(tmp_path),
               RIG_UNLOCK_ALL="1")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/market_shortfall_probe.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, timeout=120,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output[-5000:]
    assert "MARKET_SHORTFALL_OK" in output and "SCRIPT ERROR" not in output, output[-5000:]
