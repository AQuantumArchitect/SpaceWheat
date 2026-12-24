#!/usr/bin/env python3
"""Measure Berry-phase ripening rate in any biome, without campaign discovery.

Charts the target place through the world tree with the rig's seed verb (its
ancestors first), then: Druid-Hadamard plot 0,
Icon-track it, and curve phase vs time. Settles "does this biome ripen?" in
two minutes flat (used to clear Lanternfall of a suspected content bug:
phase hit -76 rad in 1800 phrames — the endgame drive's failure was key
choreography, not physics).

Usage: python3 🍄/🧪/ripen_probe.py [BiomeName]
"""
import sys, shutil, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent / "🎛️"))
from rig_client import RigClient  # noqa: E402
from hat_keys import hats_from  # noqa: E402

TARGET = sys.argv[1] if len(sys.argv) > 1 else "Lanternfall"
SCEN_ID = "demos_normal"


def main():
    xdg = Path(tempfile.mkdtemp(prefix="sw_ripen_"))
    c = RigClient(xdg=xdg)
    c.clear_rig_files()
    proc = c.start_listener(scenario_id=SCEN_ID, listener_stdout="null")
    try:
        assert RigClient.wait_for_bridge_sentinel(timeout_s=120, xdg=c.xdg_root)
        t = [1100]

        def step(a, **k):
            t[0] += 1
            return c.run_turn(t[0], a, timeout_s=90, **k)

        def press(key, settle=4):
            t[0] += 1
            return c.run_turn(t[0], "press_key", key=key, settle_frames=settle)

        hats = hats_from(step, press)
        # The place is charted through the tree, as the seed verb does, parents first:
        # a fresh boot charts the root alone, and the verb refuses a place whose parent
        # is not charted. The chain comes from the tree's own report.
        parents = step("biome_slots").get("parents") or {}
        chain, at = [], TARGET
        while at in parents and parents[at]:
            chain.insert(0, at)
            at = parents[at]
        seeded = step("configure_seed_state", charted=chain or [TARGET], active_biome=TARGET)
        assert TARGET in ((seeded.get("seed_state") or {}).get("charted") or []), f"{TARGET} was not charted: {seeded}"
        print(f"── ripening curve: {TARGET} plot 0")
        hats.wear("druid"); press("G"); press("E")   # Hadamard off the pole
        hats.wear("icon"); press("G"); press("F")   # Berry tracking on
        for i in range(6):
            step("time_skip", phrames=300)
            q = (step("berry_state", biome=TARGET).get("qubits") or [{}])[0]
            print(f"  t={300 * (i + 1):4d}  phase={q.get('phase', 0):+9.4f}  "
                  f"tracked={q.get('tracked')}  ripe={q.get('ripe')}")
        step("stop")
    finally:
        RigClient.terminate_listener(proc)
        shutil.rmtree(xdg, ignore_errors=True)


if __name__ == "__main__":
    main()
