"""Rotate-your-phone overlay (#182): shows on mobile-web portrait only."""
import json
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source

PROBE = "tests/rotate_overlay_probe.gd"


@pytest.fixture(scope="module")
def checks():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=120)
    out = result.stdout + result.stderr
    assert result.returncode == 0, out[-3000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-3000:]
    return {json.loads(l[4:])["check"]: json.loads(l[4:]) for l in result.stdout.splitlines() if l.startswith("ROT ")}


def test_rule(checks):
    r = checks["rule"]
    assert r["portrait_mobile"] is True
    assert r["landscape_mobile"] is False and r["square_mobile"] is False
    assert r["portrait_desktop"] is False


def test_live_resize_toggles_overlay(checks):
    assert checks["live"]["portrait"] is True and checks["live"]["landscape"] is False


def test_wiring():
    assert "RotateOverlay=" in read_source("project.godot")
    assert "orientation=1" in read_source("export_presets.cfg")
    assert "try_lock_landscape" in read_source("Core/Settings/DisplaySettings.gd")
