"""Exercise authored key tokens and the Timber Teaching's live Charge card."""
import shutil
import subprocess

import pytest

from conftest import ROOT


def test_charge_hint_uses_live_state_and_binding_data():
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(
        [godot, "--headless", "--audio-driver", "Dummy", "--script", "tests/key_hint_smoke.gd"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        timeout=30,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output
    assert "Key hint smoke passed" in output and "SCRIPT ERROR" not in output, output
