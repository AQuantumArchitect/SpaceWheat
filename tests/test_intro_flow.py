"""The first minute speaks from one voice: tests/intro_flow_smoke.gd boots Welcome,
the offer toasts, the HintToast and the Arc postcard and checks what each says."""
import subprocess

from conftest import ROOT, godot_or_fail


def test_the_intro_flow_smoke_passes():
    godot_or_fail("cannot boot the real game")
    r = subprocess.run(["godot", "--headless", "--script", "tests/intro_flow_smoke.gd"], cwd=ROOT,
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in r.stdout + r.stderr, tail
