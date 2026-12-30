"""The gloss and the spotlight name the same key: tests/predicate_target_smoke.gd
walks every PredicateGloss.TARGETS type, its prose and its target."""
import subprocess

from conftest import ROOT, godot_or_fail


def test_the_predicate_target_smoke_passes():
    godot_or_fail("cannot boot the real game")
    r = subprocess.run(["godot", "--headless", "--script", "tests/predicate_target_smoke.gd"], cwd=ROOT,
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in r.stdout + r.stderr, tail
