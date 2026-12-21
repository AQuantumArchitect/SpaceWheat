#!/usr/bin/env python3
"""One-off: the rig configs name charted places, not "unlocked biomes".

Renames `unlocked_biomes` to `charted` and drops `unexplored_biomes` in the rig's
character, world_state and starter_resources configs. Text-level, so the files keep
their layout; each result is parsed back as JSON. Safe to run twice.

    python tools/rename_unlocked_biomes.py [--check]
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "\U0001F344" / "\U0001F39B️" / "config"
TARGETS = sorted(list((CONFIG / "characters").glob("*.json"))
                 + list((CONFIG / "world_state").glob("*.json"))
                 + [CONFIG / "starter_resources.json"])
DROP = re.compile(r'[ \t]*"unexplored_biomes"\s*:\s*\[[^\]]*\]\s*,?[ \t]*\r?\n')


def convert(text: str) -> str:
    out = text.replace('"unlocked_biomes"', '"charted"')
    out = DROP.sub("", out)
    # a dropped last member leaves a dangling comma before the closing brace
    out = re.sub(r',(\s*\r?\n\s*[}\]])', r'\1', out)
    return out


def main() -> int:
    check = "--check" in sys.argv
    changed = 0
    for path in TARGETS:
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        new = convert(text)
        if new == text:
            continue
        json.loads(new)
        changed += 1
        if not check:
            path.write_text(new, encoding="utf-8", newline="")
    print("%s %d file(s)" % ("would change" if check else "changed", changed))
    return 1 if check and changed else 0


if __name__ == "__main__":
    raise SystemExit(main())
