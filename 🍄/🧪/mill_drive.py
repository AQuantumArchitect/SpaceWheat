#!/usr/bin/env python3
"""Drive the opening to the Mill by KEYBOARD at player parity, then read the plant price.

Replaces the blind-key drive (it never signed the Act 0 lessons, so
village_stirs never opened; it also ran on an injected wallet). This one is
the honest opening (🍄/🧪/honest_opening.py) through the Mill teaching's
claim, then reads — from the screen's "Critically low" panel and the wallet —
what the Mill plant costs against what the player holds.
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import honest_opening as H  # noqa: E402


def run(d, rig):
    rep = d.drive(through="act1")
    if "village_stirs:claimed" not in rep["reached"]:
        print("Mill NOT learned — stopped at", rep.get("stopped_at"), ":", rep.get("why"))
        return 1
    print("Mill learned (village_stirs claimed). deliveries kept:", rep["deliveries"])
    print("wallet:", json.dumps(d.wallet(), ensure_ascii=False))
    for ln in d.lines():
        if "blocks Plant" in ln or "Critically low" in ln:
            print("  panel:", ln.replace("\n", " | "))
    return 0


if __name__ == "__main__":
    sys.exit(H.lane(run))
