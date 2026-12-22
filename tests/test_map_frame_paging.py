"""N's Map frame reaches every charted place (tests/map_frame_paging_smoke.gd).

The hint said the paging keys page the Map, but nothing paged it: with more than six charted
places the rest could not be reached. The smoke charts fourteen, walks the row keys and the page
key from the binding tables, and reads the hint.
"""
import shutil
import subprocess

import pytest

from conftest import ROOT

SMOKE = "tests/map_frame_paging_smoke.gd"


def test_every_charted_place_is_reachable_and_the_hint_is_true():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run(["godot", "--headless", "--script", SMOKE], cwd=ROOT, capture_output=True,
                       text=True, encoding="utf-8", timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in r.stdout + r.stderr, tail


def test_no_key_letter_in_the_map_hint_source():
    src = (ROOT / "UI/Overlays/InspectorOverlay.gd").read_text(encoding="utf-8")
    assert "W/S pages" not in src
