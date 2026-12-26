"""Every place code prints a faction's name writes it with its quoted pair
(tests/faction_name_sites_probe.gd; docs/GLYPH_LANGUAGE.md section 17)."""
import subprocess

from conftest import ROOT, godot_or_fail

PROBE = "res://tests/faction_name_sites_probe.gd"


def test_no_printed_faction_name_is_bare():
    godot_or_fail()
    r = subprocess.run(["godot", "--headless", "--script", PROBE], cwd=ROOT,
                       capture_output=True, text=True, encoding="utf-8", timeout=600)
    out = r.stdout + r.stderr
    assert r.returncode == 0, out[-6000:]
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in out, out[-6000:]
