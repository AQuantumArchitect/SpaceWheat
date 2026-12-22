"""Core/Campaign/Guide.gd names no place of the world tree.

Which graphs exist and where the home is come from the tree (charted_names,
root_name); a place spelled in the guide's code would be a table of routes
beside the graph.
"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_the_guide_spells_no_place_name():
    campaign = json.loads((ROOT / "Core/Campaign/campaign.json").read_text(encoding="utf-8"))
    places = {n["name"] for n in campaign["world_tree"]["nodes"]}
    assert {"TheDemos", "Village", "Woodlot"} <= places, places
    src = (ROOT / "Core/Campaign/Guide.gd").read_text(encoding="utf-8")
    code = "\n".join(l for l in src.splitlines() if not l.lstrip().startswith("#"))
    hits = sorted({p for p in places if re.search(r'"%s"' % re.escape(p), code)})
    assert hits == [], "Guide.gd spells place names as string literals: %s" % hits
