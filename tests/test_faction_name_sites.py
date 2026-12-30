"""Every place code prints a faction's name writes it with its quoted pair
(tests/faction_name_sites_probe.gd; docs/GLYPH_LANGUAGE.md section 17)."""
import json
import subprocess

from conftest import ROOT, godot_or_fail
from test_glyph_language import NOT_CANONICAL, parse_faction_name, render_faction_name

PROBE = "res://tests/faction_name_sites_probe.gd"


def test_no_printed_faction_name_is_bare():
    godot_or_fail()
    r = subprocess.run(["godot", "--headless", "--script", PROBE], cwd=ROOT,
                       capture_output=True, text=True, encoding="utf-8", timeout=600)
    out = r.stdout + r.stderr
    assert r.returncode == 0, out[-6000:]
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in out, out[-6000:]
    # every Atlas faction bubble is a line of the language: the quoted pair alone
    labels = [json.loads(l.split(" ", 1)[1]) for l in r.stdout.splitlines()
              if l.startswith("BUBBLE_LABEL ")]
    data = json.loads((ROOT / "Core/Factions/data/factions.json").read_text(encoding="utf-8"))
    named = {f["name"]: f["name_icon"] for f in data if f.get("name_icon")}
    assert sorted(row["name"] for row in labels) == sorted(named)
    for row in labels:
        p = parse_faction_name(row["label"])
        assert render_faction_name(p) == row["label"]
        assert p == {"name": "", "south": NOT_CANONICAL.sub("", named[row["name"]]["pole_1"]),
                     "north": NOT_CANONICAL.sub("", named[row["name"]]["pole_0"])}, row
