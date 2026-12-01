import os
import shutil
import subprocess
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.skipif(shutil.which("godot") is None, reason="Godot not on PATH")
def test_demos_claim_autosaves_and_continues_without_replaying(tmp_path):
    env = {**os.environ, "APPDATA": str(tmp_path), "XDG_DATA_HOME": str(tmp_path)}
    run = subprocess.run(
        ["godot", "--headless", "--path", str(ROOT), "--script", "tests/demos_completion_smoke.gd"],
        cwd=ROOT, env=env, capture_output=True, encoding="utf-8", errors="replace", timeout=60,
    )
    assert run.returncode == 0 and "Demos completion: 13 passed, 0 failed" in run.stdout, (
        run.stdout + run.stderr
    )
