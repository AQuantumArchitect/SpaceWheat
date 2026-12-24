#!/usr/bin/env python3
"""Capture the lint states: boot the real game on the rig and, per state, write
<state>.json (rig `ui_lint_dump`) and <state>.png (viewport screenshot) plus manifest.json.

Run under a virtual display with a software renderer so goldens stay comparable:
  nice xvfb-run -a -s "-screen 0 1280x720x24" python3 tools/ui_lint_capture.py OUTDIR
"""
import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "\U0001F344" / "\U0001F39B️"))
sys.path.insert(0, str(ROOT / "\U0001F344" / "\U0001F9EA"))
from rig_client import RigClient  # noqa: E402
from turn_driver import TurnDriver  # noqa: E402
from hat_keys import hats_from, page_ids  # noqa: E402

_driver = TurnDriver(start=0)


def main(out: Path) -> int:
    out.mkdir(parents=True, exist_ok=True)
    os.environ.setdefault("RIG_RENDERING_DRIVER", "opengl3")
    c = RigClient()
    c.clear_rig_files(preserve_live_sentinel=False)
    proc = c.start_listener(scenario_id="demos_normal", display_mode="headed",
                            extra_env={"RIG_DRIVE_TITLE": "1", "RIG_SKIP_WELCOME": "1",
                                       "RIG_DISABLE_LOOKAHEAD": "0",
                                       "RIG_RENDERING_DRIVER": "opengl3"})
    go = _driver.make_go(c, timeout_s=120)
    press = _driver.make_press(c, settle_frames=5, timeout_s=30)
    hats = hats_from(go, press)
    states = []

    def snap(name, profile="desktop"):
        d = go("ui_lint_dump")
        s = go("screenshot", path=f"user://rig/lint_{name}.png").get("screenshot", {})
        rec = {"state": name, "profile": profile, "viewport": d.get("viewport"),
               "controls": d.get("controls", [])}
        (out / f"{name}.json").write_text(json.dumps(rec, ensure_ascii=False), encoding="utf-8")
        if s.get("saved"):
            (out / f"{name}.png").write_bytes(Path(s["abs"]).read_bytes())
        states.append({"state": name, "snapshot": f"{name}.json", "png": f"{name}.png"})
        print(f"captured {name}: {len(rec['controls'])} controls")

    try:
        c.wait_for_ready(proc, timeout_s=300)
        snap("title")
        go("start_from_title", keys=["F"], settle_frames=10)
        hats.wear("icon", settle=8, force=True)  # dismiss anything modal, selects Icon hat
        press("ESCAPE", 4)
        go("presentation", toasts=False, banner=False)
        hats.wear("spark", settle=5, force=True)
        snap("empty_farm")
        hats.wear("icon", settle=5, force=True)
        snap("hat_icon")
        # Every other hat, in the table's order (the Spark and the Icon were shot above).
        for entry in hats.table():
            hat = entry["hat"]
            if hat in ("spark", "icon"):
                continue
            hats.wear(hat, settle=4, force=True)
            snap("hat_" + hat)
        press("Z", 5)
        snap("surf_z")
        press("Z", 3)
        for page in page_ids():
            # A page still locked on this save does not open: no shot under its name.
            if go("show_page", page=page).get("opened"):
                snap("surf_" + page.replace("/", "_"))
                press("ESCAPE", 3)
            else:
                print(f"locked, not captured: {page}")
        press("ESCAPE", 5)
        snap("pause_menu")
        press("ESCAPE", 4)
        # No phone state yet: set_window_size does not change the logical viewport under
        # xvfb (stays 1280x720), so a "phone" shot would be a desktop layout wearing a label.
        # lint_snapshot supports profile="phone"; capturing a real touch layout is a follow-up.
    finally:
        (out / "manifest.json").write_text(json.dumps({"states": states}, indent=1), encoding="utf-8")
        try:
            go("stop")
        finally:
            c.terminate_listener(proc)
    return 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1] if len(sys.argv) > 1 else "/tmp/ui_lint_run")))
