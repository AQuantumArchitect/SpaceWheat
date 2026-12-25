#!/usr/bin/env python3
"""Mint a campaign checkpoint save (owner directive 2026-07-12: fleets start
from solid save files once an act is fleet-proven complete).

Plays Act 0 and Act 1 through the one honest drive (honest_opening.py: key
presses only, no injection, locks on), checks the act's flags all fired, then
banks the save into 🍄/🧪/checkpoints/<name>.tres + manifest.

Usage: python3 mint_checkpoint.py act1_complete
"""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import honest_opening  # noqa: E402

CKPT_DIR = Path(__file__).resolve().parent / "checkpoints"

# Act-1 chain: what "solidly complete" means for this checkpoint.
ACT1_FLAGS = ["first_harvest", "loom_opens", "arc_handover", "village_stirs"]


def main() -> int:
    name = sys.argv[1] if len(sys.argv) > 1 else "act1_complete"
    CKPT_DIR.mkdir(parents=True, exist_ok=True)

    def mint(drive, rig) -> int:
        report = drive.drive(through="act1")
        fired = drive.flags()
        missing = [f for f in ACT1_FLAGS if f not in fired]
        print("fired:", sorted(fired.keys()))
        if report.get("stopped_at") or missing:
            print("NOT SOLID — stopped at %s (%s), missing flags: %s"
                  % (report.get("stopped_at"), report.get("why"), missing))
            return 1

        ckpt_path = CKPT_DIR / ("%s.tres" % name)
        # A harness verb, not a move of play: it goes past the drive's verb gate.
        drive.n += 1
        r = rig.run_turn(drive.n, "save_game_path", path=str(ckpt_path), timeout_s=90)
        if not r.get("saved"):
            print("save failed:", json.dumps(r)[:200])
            return 1
        manifest = {
            "name": name,
            "minted": time.strftime("%Y-%m-%d %H:%M"),
            "flags_fired": sorted(fired.keys()),
            "criterion": "act 0-1 road as the honest opening drive plays it",
        }
        (CKPT_DIR / ("%s.json" % name)).write_text(
            json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8")
        print("CHECKPOINT MINTED:", ckpt_path)
        return 0

    return honest_opening.lane(mint)


if __name__ == "__main__":
    sys.exit(main())
