#!/usr/bin/env python3
"""Probe: does the apprentice arc teach the Mill (💨/🔨)? Played at player parity.

The old probe incorporated blind keys and assumed village_stirs follows the
forest berries. It no longer does: village_stirs opens behind arc_handover,
which opens behind the reap capstone (Act 0). This probe plays the honest
opening (🍄/🧪/honest_opening.py: key presses and screen reads only) through
the Mill teaching's claim, dumping offers and active quests at each step,
then reads the known icons.
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import honest_opening as H  # noqa: E402


def probe(d, rig):
    def dump(tag):
        print("  [%s] offers=%s" % (tag, [(o.get("source_flag") or o.get("id"), o.get("faction")) for o in d.offers()]))
        print("  [%s] actives=%s" % (tag, [(q.get("source_flag") or q.get("id"), q.get("status"),
                                            round(float(q.get("progress", 0) or 0), 2)) for q in d.actives()]))
    rep = d.drive(through="act1")
    dump("after act1")
    icons = rig.run_turn(d.n + 1, "known_icons").get("icons", []) or []   # read-only
    mill = any(i.get("north") == "💨" and i.get("south") == "🔨" for i in icons)
    print("known:", ["%s/%s" % (i.get("north"), i.get("south")) for i in icons])
    print("report:", json.dumps(rep, ensure_ascii=False))
    print("\n=== RESULT mill learned:", mill, "===")
    return 0 if mill else 1


if __name__ == "__main__":
    sys.exit(H.lane(probe))
