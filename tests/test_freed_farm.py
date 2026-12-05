"""get_active_farm() on a freed farm reads as null, with no SCRIPT ERROR (#222)."""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT

PROBE = "tests/freed_farm_probe.gd"


def test_freed_farm_reads_as_null(tmp_path):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path))
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=120, env=env)
    out = result.stdout + result.stderr
    assert result.returncode == 0, out[-3000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-3000:]
    rows = [json.loads(l[len("FREED "):]) for l in result.stdout.splitlines() if l.startswith("FREED ")]
    assert rows and rows[0] == {"check": "freed", "live_ok": True, "is_null": True, "cleared": True}, out[-3000:]


def test_guard_has_no_null_precheck():
    src = open(os.path.join(ROOT, "Core/GameState/GameStateManager.gd"), encoding="utf-8").read()
    assert "active_farm != null and not is_instance_valid" not in src
