#!/usr/bin/env python3
"""World-tree test drive via the SpaceWheat instrument rig.

Grow an icon into the graph the player stands in (the root on a fresh boot),
try to Chart the inside that hangs from its register, read the tree, and go Up.
A word not yet incorporated is refused by the gate (error not_incorporated): the
drive passes on that refusal as well as on a chart.
Nothing is written outside the rig's own files: the tree is in the save.
"""
from __future__ import annotations

import json
import os
import sys
import time
from pathlib import Path

ROOT = Path(os.environ.get("PROJECT_ROOT", Path(__file__).resolve().parents[2]))
sys.path.insert(0, str(ROOT / "🍄" / "🎛️"))

from rig_client import RigClient  # type: ignore  # noqa: E402


def tree_of(blob) -> dict:
    """The world_tree/v1 dict out of a world_tree turn ({} when the turn gave none)."""
    t = (blob or {}).get("world_tree") or {}
    if isinstance(t, dict) and isinstance(t.get("world_tree"), dict):
        t = t["world_tree"]
    return t if isinstance(t, dict) and t.get("schema") == "world_tree/v1" else {}


def main() -> int:
    c = RigClient()
    c.clear_rig_files(preserve_live_sentinel=False)
    print("starting listener…", flush=True)
    proc = c.start_listener(scenario_id=os.environ.get("RIG_SCENARIO", "demos_normal"))
    try:
        c.wait_for_ready(proc, timeout_s=int(os.environ.get("RIG_READY_TIMEOUT", "300")))
        turn = 1

        def go(action: str, **kw):
            nonlocal turn
            print(f"\n=== turn {turn} {action} {kw} ===", flush=True)
            r = c.run_turn(turn, action, **kw)
            turn += 1
            print(json.dumps(r, indent=2, ensure_ascii=False)[:5000], flush=True)
            return r

        go("instrument_state")
        go("resource_snapshot")
        r_atlas = go("world_tree")
        tree = tree_of(r_atlas)
        # A fresh boot charts the root alone: Grow and Chart in the graph the tree stands in.
        root = (tree.get("nodes") or {}).get(tree.get("root"), {}) if tree else {}
        home = str(root.get("name", ""))
        if not home:
            print("no root in the world tree turn", flush=True)
            return 2
        # fund inject cost (sprout + energy poles)
        go("set_resource", emoji="🌱", amount=50)
        go("set_resource", emoji="⚡", amount=50)
        go("set_resource", emoji="☀", amount=20)
        r_inj = go("inject_icon", biome=home, north="☀", south="⚡")
        if not ((r_inj or {}).get("inject_result") or {}).get("success"):
            # fallback: auto-pick injectable icon
            r_inj = go("inject_icon", biome=home)
        inj = (r_inj or {}).get("inject_result") or {}
        print("inject summary:", json.dumps(inj, ensure_ascii=False)[:1200], flush=True)

        reg = int(inj.get("qubit_index", -1)) if isinstance(inj, dict) else -1
        r_enter = go("chart", biome=home, register_id=max(reg, 0))
        r_atlas2 = go("world_tree")
        r_asc = go("ascend")
        r_atlas3 = go("world_tree")

        go("stop")
        ei = (r_enter or {}).get("chart") or {}
        ok_enter = bool(ei.get("success"))
        ok_inj = bool(isinstance(inj, dict) and inj.get("success"))
        charted_after = [n.get("name") for n in (tree_of(r_atlas2).get("nodes") or {}).values() if n.get("charted")]
        print("\nDRIVE COMPLETE inject_ok=", ok_inj, "enter_ok=", ok_enter,
              "charted_after_chart=", charted_after, flush=True)
        if not ok_enter:
            print("chart refused:", ei.get("error"), ei.get("message"), flush=True)
        # A word just grown is not incorporated: the gate refuses the chart with its own line, and
        # that refusal is the expected end of a fresh game's first Grow (incorporating takes the
        # Icon hat's track and a ripe word, which this drive does not play).
        gated = str(ei.get("error", "")) == "not_incorporated"
        return 0 if (ok_inj and (ok_enter or gated)) else 2
    finally:
        try:
            c.terminate_listener(proc)
        except Exception as e:
            print("terminate:", e, flush=True)
        time.sleep(0.5)


if __name__ == "__main__":
    raise SystemExit(main())
