import os
import shutil
import subprocess

import pytest

from conftest import ROOT


@pytest.mark.skipif(shutil.which("godot") is None, reason="Godot not on PATH")
def test_demos_biome_rail_preserves_travel_focus_and_fallback(tmp_path):
    env = {**os.environ, "APPDATA": str(tmp_path), "XDG_DATA_HOME": str(tmp_path)}
    run = subprocess.run(
        ["godot", "--headless", "--path", str(ROOT), "--script", "tests/demos_biome_rail_smoke.gd"],
        cwd=ROOT,
        env=env,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        timeout=30,
    )
    assert run.returncode == 0 and "Demos biome rail: 0 failed" in run.stdout, (
        run.stdout + run.stderr
    )
