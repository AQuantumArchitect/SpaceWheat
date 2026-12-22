"""The Deals page is one node kept across renders (tests/deals_page_persists_smoke.gd).

QuestBoard._refresh_body freed the persistent page with the rest of the body and the Deals builder
re-added the doomed node in the same frame, so the rows were on the screen on alternate heartbeats:
deal_page() read 0 and a row key picked a row other than the one drawn under it. The smoke drives
six heartbeats with the Deals frame open and polls after each frame.
"""
import shutil
import subprocess

import pytest

from conftest import ROOT

SMOKE = "tests/deals_page_persists_smoke.gd"


def test_rows_stay_on_the_screen_and_the_page_does_not_move():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run(["godot", "--headless", "--script", SMOKE], cwd=ROOT, capture_output=True,
                       text=True, encoding="utf-8", timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in r.stdout + r.stderr, tail
