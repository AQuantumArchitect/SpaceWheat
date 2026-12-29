"""The number the gloss names for a soft bar is the number the quest needs:
tests/gloss_bar_smoke.gd reads each gloss and scores it with the quest's scorer."""
import subprocess

from conftest import ROOT, godot_or_fail


def test_the_gloss_names_the_bar_the_scorer_scores():
    godot_or_fail("cannot run the real scorer")
    r = subprocess.run(["godot", "--headless", "--script", "tests/gloss_bar_smoke.gd"], cwd=ROOT,
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
    tail = (r.stdout + r.stderr)[-6000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in r.stdout + r.stderr, tail
