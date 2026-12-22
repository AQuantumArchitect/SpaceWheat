"""The campaign's world is its tree: a place with no row in `world_tree` is not in this campaign.
Every committed rig character and world-state config names tree places only, and the seed tool
refuses a name with no row (nonzero exit, the names)."""
import json
import re
import subprocess
import sys

from conftest import ROOT

CONFIG = ROOT / "🍄" / "🎛️" / "config"
RIG = ROOT / "🍄" / "🎛️"


def _tree_names():
    rows = json.loads((ROOT / "Core/Campaign/campaign.json").read_text(encoding="utf-8"))["world_tree"]["nodes"]
    return {r["name"] for r in rows}, next(r["name"] for r in rows if not r.get("parent"))


def _named(node, found):
    if isinstance(node, dict):
        for k, v in node.items():
            if k == "charted" and isinstance(v, list):
                found += [("charted", x) for x in v if isinstance(x, str)]
            elif k == "active_biome" and isinstance(v, str) and v:
                found.append(("active_biome", v))
            else:
                _named(v, found)
    elif isinstance(node, list):
        for v in node:
            _named(v, found)


def test_every_committed_config_names_tree_places_only():
    names, _root = _tree_names()
    bad, seen = [], 0
    for f in sorted(CONFIG.rglob("*.json")):
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except ValueError:
            continue
        found = []
        _named(data, found)
        seen += len(found)
        bad += [(f.name, k, v) for k, v in found if v not in names]
    assert seen > 100, seen
    assert not bad, bad


def test_the_seed_tool_refuses_a_name_with_no_row_and_names_it():
    r = subprocess.run([sys.executable, "milk_hunt_seed_save.py", "--slot", "9", "--unlock-biome", "Village",
                        "--unlock-biome", "PastoralCommons", "--active-biome", "Nowhere"],
                       cwd=RIG, capture_output=True, text=True, encoding="utf-8", timeout=60)
    out = r.stdout + r.stderr
    assert r.returncode != 0, out
    assert "PastoralCommons" in out and "Nowhere" in out and "Village" not in out.split("no row")[-1], out
