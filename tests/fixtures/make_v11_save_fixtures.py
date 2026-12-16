#!/usr/bin/env python3
"""Regenerate tests/fixtures/v11_struck_dark.tres (and the legacy copy beside it).

A headless rig boots demos_normal into a scratch user dir, wears the Ace hat, attends
plot G on TheDemos and strikes it, then writes the save with save_game_path. The plot
is then struck and dark: its probe is still bound and its bank still holds the strike.

    python3 tests/fixtures/make_v11_save_fixtures.py   (godot on PATH)

HISTORICAL since the one attention state (instrument rework, stage 1a): a strike no longer
darkens the plot and the terminal row has no "lit" key, so this script cannot make a dark
plot on today's tree. The two .tres files were made by it on the build before that change
and are kept as they were written (they are not regenerated); tests/test_save_fixtures_v11.py
asserts what today's loader makes of them.

The legacy fixture, v11_legacy_measured.tres, is made by make_legacy_copy(): it edits a
COPY of the saved file (see that function). It is constructed, not a save from an older build.
"""
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "🍄" / "🎛️"))
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))
HERE = Path(__file__).resolve().parent
STRUCK = HERE / "v11_struck_dark.tres"
LEGACY = HERE / "v11_legacy_measured.tres"


def make_struck_dark() -> None:
    from rig_client import RigClient
    from hat_keys import Hats
    xdg = Path(tempfile.mkdtemp(prefix="sw_fixture_v11_"))
    rig = RigClient(xdg=xdg, root_from_file=ROOT / "🍄" / "🎛️" / "milk_hunt_runner.py")
    rig.clear_rig_files()
    proc = rig.start_listener(scenario_id="demos_normal", display_mode="headless",
                              allow_resource_injection=False, listener_stdout="null",
                              rig_log_profile="quiet",
                              extra_env={"RIG_UNLOCK_ALL": "0", "RIG_QUEUE_POLL_MS": "60"})
    n = [0]

    def run(action, **kw):
        n[0] += 1
        return rig.run_turn(n[0], action, timeout_s=90, **kw)

    try:
        assert RigClient.wait_for_bridge_sentinel(timeout_s=240, xdg=rig.xdg_root)
        hats = Hats(run)
        slots = {s["biome"]: str(s["key"]).lower() for s in run("biome_slots")["slots"]}
        run("press_key", key=slots["TheDemos"], settle_frames=10)
        hats.wear("ace", force=True)
        run("press_key", key="g", settle_frames=4)
        hats.verb("ace", "fast_forward", wear=False)   # attend
        hats.verb("ace", "measure", wear=False)        # strike
        terms = run("terminal_state")["terminals"]
        struck = [t for t in terms if t["bound"] and not t["lit"] and t["strikes"]]
        assert struck, terms
        r = run("save_game_path", path=str(STRUCK))
        assert r.get("saved"), r
    finally:
        RigClient.terminate_listener(proc, timeout_s=5.0)


def make_legacy_copy() -> None:
    """CONSTRUCTED, not played: a copy of v11_struck_dark.tres whose first plot is
    rewritten into the legacy measured terminal. The struck plot's ghost
    (memory_outcome / memory_probability), its bank (strikes) and its attention flag
    (lit) are dropped, and the same outcome and probability are written as the
    measured_outcome / measured_probability of a bound, measured terminal
    (has_been_measured true, is_planted true), the shape GameStateSerializer
    writes for a live measured terminal and reads back through mark_measured.
    The file declares save_version 11 like the original; no older build wrote it."""
    s = STRUCK.read_text(encoding="utf-8")
    head, sep, rest = s.partition('plots = Array[Dictionary]([{')
    first, sep2, tail = rest.partition('\n}, {')
    assert sep and sep2
    first = first.replace('"lit": false,\n', "", 1)
    first = first.replace('"memory_outcome"', '"measured_outcome"', 1)
    first = first.replace('"memory_probability"', '"measured_probability"', 1)
    start = first.index('"strikes": [{')
    end = first.index("}],\n", start) + len("}],\n")
    first = first[:start] + first[end:]
    assert '"lit"' not in first and '"strikes"' not in first and '"measured_outcome"' in first
    note = (
        "; CONSTRUCTED by tests/fixtures/make_v11_save_fixtures.py: a hand-edited copy of\n"
        "; v11_struck_dark.tres. No build wrote this file. Plot G's ghost, bank and lit flag\n"
        "; are replaced by the legacy measured_* snapshot.\n"
    )
    marker = "[resource]\n"
    assert marker in head
    head = head.replace(marker, note + marker, 1)
    LEGACY.write_text(head + sep + first + sep2 + tail, encoding="utf-8", newline="\n")


if __name__ == "__main__":
    make_struck_dark()
    make_legacy_copy()
    print("wrote", STRUCK, LEGACY)
