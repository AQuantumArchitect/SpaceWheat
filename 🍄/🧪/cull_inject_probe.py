#!/usr/bin/env python3
"""Fast-verify the two cost-gated mechanics the Act-4/5 driver depends on:
  - Grow (inject_icon, Captain shaping) with the 5🌱 + 13×south cost bridged → qubit grows + atom lands.
  - Cull (Captain shaping Q + F confirm) with the Trim price bridged → the planted register leaves
    the graph again.
Hats and verbs are pressed by name through hat_keys: no key is spelled here.
"""
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "\U0001F39B️"))
from rig_client import RigClient  # noqa: E402
from turn_driver import TurnDriver  # noqa: E402
from hat_keys import hats_from  # noqa: E402

os.environ.setdefault("RIG_DISABLE_LOOKAHEAD", "0")
PLOT = ["G", "H", "J", "K", "L", "SEMICOLON"]
# Historical per-script driver timeouts — deliberately NOT unified (SLOP_PATROL knot #8).
GO_TIMEOUT_S = 90
PRESS_TIMEOUT_S = 25
PRESS_SETTLE_FRAMES = 4

_driver = TurnDriver(start=10)


t = _driver.t


def main():
    c = RigClient()
    c.clear_rig_files(preserve_live_sentinel=False)
    proc = c.start_listener(scenario_id="demos_normal", display_mode="headless",
                            extra_env={"RIG_DISABLE_LOOKAHEAD": "0"})

    go = _driver.make_go(c, timeout_s=GO_TIMEOUT_S)

    press = _driver.make_press(c, settle_frames=PRESS_SETTLE_FRAMES, timeout_s=PRESS_TIMEOUT_S)

    def grid():
        g = go("grid_snapshot").get("grid", {})
        return g.get("biomes", g)

    def qstate(bn):
        return go("berry_state", biome=bn).get("qubits", [])

    def active_biome():
        return go("biome_slots").get("active", "")

    hats = hats_from(go, press)

    def bridge(emoji, amount):
        go("add_resource", emoji=emoji, amount=amount)

    try:
        c.wait_for_ready(proc, timeout_s=180)
        # Stand in the Village by the presses a player makes.
        import tree_walk
        walker = tree_walk.Walker(go, press, hats)
        tree_walk.walk_to(walker, "Village")

        # ---- GROW with bridged cost ----
        print("=== GROW (add a word to the Village, cost bridged) ===")
        q0 = len(qstate("Village"))
        hats.verb("captain", "inject_icon", settle=4, wear=True)
        planted = False
        grown = ("", "")
        if go("submenu_state").get("in_submenu"):
            slots = go("submenu_state").get("slots", {})
            # pick the first slot with a REAL icon (some slots are empty placeholders)
            real = [(k, v) for k, v in sorted(slots.items())
                    if v.get("north") and v.get("south")]
            if real:
                k, v = real[0]
                print(f"  offering {v.get('north')}/{v.get('south')} at slot {k}; bridging {v.get('south')}x13 + 5🌱")
                bridge(str(v.get("south", "")), 13); bridge("🌱", 5)
                press(k, 4)
                planted = True
                grown = (str(v.get("north", "")), str(v.get("south", "")))
        q1 = len(qstate("Village"))
        print(f"  Village qubits {q0} -> {q1}  (grow {'OK' if q1 > q0 else 'FAILED'}, picker {'taken' if planted else 'not offered'})")

        # ---- CULL with the Trim price bridged ----
        print("\n=== CULL (the register just grown, Captain shaping Q + F) ===")
        bridge("🐺", 30)
        for e in grown:
            if e:
                bridge(e, 6)
        target = PLOT[q1 - 1]
        press(target, 3)
        hats.verb("captain", "cull", settle=3, wear=False)
        cs1 = go("confirm_state")
        print(f"  post-Q: frame={cs1.get('current_frame')} pending={cs1.get('pending')}")
        for fi in range(1, 5):
            press("F", 3)   # the confirm key, not a verb: the first F may flatten the hint toast
            if len(qstate("Village")) < q1:
                break
        q2 = len(qstate("Village"))
        print(f"  Village qubits {q1} -> {q2}  (cull {'OK' if q2 < q1 else 'FAILED'})")
    finally:
        go("stop")
        c.terminate_listener(proc)


if __name__ == "__main__":
    main()
