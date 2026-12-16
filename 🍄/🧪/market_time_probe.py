#!/usr/bin/env python3
"""Measure how a board offer's ask moves over time and under honest actions (2026-12-12).

Boots a fresh player-parity lane, drives the honest opening until it reaches the
Millwright's Union step (the first Village-board delivery of village_stirs), then
measures with read verbs (market_quote, resource_snapshot, ...) and honest key presses.

    python 🍄/🧪/market_time_probe.py scout            # arrive, print the quote inputs
    python 🍄/🧪/market_time_probe.py watch SECONDS     # left alone; normal clock, then max
    python 🍄/🧪/market_time_probe.py act NAME          # one honest action alone, from arrival

Every sample line is JSON on stdout (prefix `S `). Nothing is injected.
"""
from __future__ import annotations

import json
import os
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "\U0001F39B️"))
import honest_opening as H  # noqa: E402

FACTION = "Millwright's Union"


class Arrived(Exception):
    pass


class ProbeDrive(H.HonestDrive):
    """The honest drive, stopped where it would first buy from the Millwright's Union."""

    def millwright_delivery(self, faction=FACTION, pays=None, biome="Village"):
        if faction == FACTION and pays is None and biome == "Village" and not getattr(self, "_free", False):
            raise Arrived()
        return super().millwright_delivery(faction, pays=pays, biome=biome)


def boot(prefix="sw_mtime_"):
    from rig_client import RigClient
    root = Path(tempfile.mkdtemp(prefix=prefix))
    for k in ("APPDATA", "XDG_DATA_HOME", "SW_PROBE_USER_DIR_PREFIX"):
        os.environ[k] = str(root)
    rig = RigClient(xdg=root, root_from_file=HERE.parent / "\U0001F39B️" / "milk_hunt_runner.py")
    rig.clear_rig_files()
    proc = rig.start_listener(scenario_id="demos_normal", display_mode="headless",
                              allow_resource_injection=False, listener_stdout="null",
                              rig_log_profile="quiet", extra_env={"RIG_UNLOCK_ALL": "0"})
    rig.wait_for_ready(proc, timeout_s=240)
    return rig, proc


def arrive(rig):
    d = ProbeDrive(rig, log=lambda *a: None)
    t0 = time.time()
    try:
        d.drive(through="act1")
    except Arrived:
        pass
    else:
        raise SystemExit("drive never reached the Millwright step: %s" % json.dumps(d.report))
    d.arrival_wall_s = time.time() - t0
    return d


def open_deals(d):
    d.open_deals("Village")


def sample(d, tag=""):
    q = d.t("market_quote")
    w = d.wallet()
    mill = [o for o in q.get("offers", []) if o["faction"] == FACTION]
    v = q.get("village") or {}
    stand = mill[0]["standing_factor"] if mill else None
    row = {"tag": tag, "wall": round(time.time() - d.t0, 1), "stride": q.get("stride"),
           "sim_s": round(float(q.get("sim_s", -1)), 2), "frame": q.get("frame_id"),
           "wallet": {k: w.get(k, 0) for k in ("👥", "🧺", "🌱", "🔨", "📜", "🍞")},
           "kT": round(float(v.get("kT", -1)), 3), "s_norm": round(float(v.get("s_norm", -1)), 3),
           "marg": {k: round(x, 3) for k, x in (v.get("marginals") or {}).items()},
           "mill": [{k: (round(x, 4) if isinstance(x, float) else x) for k, x in o.items()
                     if k in ("id", "resource", "board_ask", "ask", "p_live", "p_prior", "standing_factor",
                              "ask_cap", "cap_binding")} for o in mill],
           "n_offers": len(q.get("offers", [])),
           "pool": [(o["faction"][:6], o["resource"], o["ask"], o["ask_cap"]) for o in q.get("offers", [])]}
    print("S " + json.dumps(row, ensure_ascii=False), flush=True)
    return row


def watch(d, secs, tag, every=2.0):
    end = time.time() + secs
    while time.time() < end:
        sample(d, tag)
        time.sleep(every)


def clock_max(d, presses=5):
    for _ in range(presses):
        d.menu.clock_faster(4)


VK = None


def village_plots(d):
    return [p["key"].lower() for p in d.t("plot_glance").get("plots", [])
            if p.get("biome") == "Village" and not p.get("empty")]


def pause_verb(d):
    """Press the pause verb as a player does: close the board (its keys are not the
    field's), wear the hat that carries `pause` (looked up, not named), press it, wear
    the hat worn before, reopen the board. No bare E or F pauses or resumes anything."""
    worn = d.hats.worn()
    d.menu.close()
    d.hats.verb(d.hats.carrier("pause"), "pause", settle=6)
    if worn and d.hats.worn() != worn:
        d.hats.wear(worn)
    open_deals(d)


def act(d, name):
    """One honest action alone. Keys only, each pressed by hat and verb name."""
    d.menu.close()                        # the board is open: its keys are not the field's
    d.go_biome(d.biome_key("Village"), settle=10)
    plots = village_plots(d)
    if name == "strike":          # attend then strike each Village plot
        for k in plots:
            d.select_plot(k); d.attend(); d.strike()
    elif name == "strikegather":  # the drive's own gather: attend, strike, gather on each plot
        for k in plots:
            d.select_plot(k); d.attend(); d.strike(); d.gather_bank()
    elif name == "massstrike":    # shift-select all Village plots, strike
        d.clear_marks()
        for k in plots:
            d.select_plot(k, settle=6, mark=True)
        d.strike(settle=10, mass=True)
    elif name == "attend":
        for k in plots:
            d.select_plot(k); d.attend()
    elif name == "gather":
        for k in plots:
            d.select_plot(k); d.gather_bank()
    elif name in ("spin_up", "spin_down"):   # Druid on the people register (Village plot G), X axis
        d.hats.wear("druid", settle=6)
        d.hats.select_mode("druid", "X")
        d.select_plot("g")
        d.hats.verb("druid", "rotate_up" if name == "spin_up" else "rotate_down", settle=10, wear=False)
    elif name == "plant":                    # Icon: Add Icon word on an empty Village plot
        d.hats.wear("icon", settle=6)
        empty = [p["key"] for p in d.t("plot_glance").get("plots", [])
                 if p.get("biome") == "Village" and p.get("empty")]
        if empty:
            d.select_plot(empty[0].lower(), settle=6)
            d.hats.verb("icon", "inject_icon", settle=10, wear=False)
            sm = d.t("submenu_state")
            print("PLANT picker", json.dumps(sm, ensure_ascii=False)[:600], flush=True)
            sm = d.t("submenu_state")
            if sm.get("in_submenu") and (sm.get("slots") or {}):
                d.menu.pick_word(sorted(sm["slots"])[0], settle=12)   # the first word the picker offers
    elif name == "deliver":                  # a kept Millwright delivery (standing moves)
        d.menu.close()
        d._free = True
        why = d.millwright_delivery()
        d._free = False
        print("DELIVER", why, flush=True)
        open_deals(d)
    elif name == "wait":
        pass
    else:
        raise SystemExit("unknown action " + name)
    open_deals(d)


def main(argv):
    mode = argv[1] if len(argv) > 1 else "scout"
    rig, proc = boot()
    try:
        d = arrive(rig)
        d.t0 = time.time()
        print("ARRIVED wall %.0fs" % d.arrival_wall_s, flush=True)
        open_deals(d)
        sample(d, "arrival")
        if mode == "watch":          # passive: normal clock, then max, then the board's Refresh
            secs = float(argv[2]) if len(argv) > 2 else 60
            watch(d, secs, "normal")
            clock_max(d, int(argv[3]) if len(argv) > 3 else 3)
            watch(d, secs, "max", every=1.0)
            for i in range(3):
                d.menu.refresh(8)         # the board's own Refresh chip (a menu press)
                sample(d, "refresh%d" % i)
        elif mode == "act":          # one action alone, at the normal clock
            name = argv[2]
            watch(d, 16, "before")
            act(d, name)
            sample(d, "after+0")
            watch(d, float(argv[3]) if len(argv) > 3 else 40, "after")
        elif mode == "fine":         # fine passive sampling at the normal clock, then Refresh and reopen tests
            watch(d, float(argv[2]) if len(argv) > 2 else 60, "fine", every=0.0)
            for i in range(3):
                d.menu.refresh(8)
                watch(d, 4, "after-refresh%d" % i, every=1.0)
            d.menu.close()
            watch(d, 3, "closed", every=1.5)
            open_deals(d)
            watch(d, 4, "reopened", every=1.0)
        elif mode == "pause":        # the pause verb: does it freeze the sim clock, and does the next press play on?
            for step in ("pause", "play on", "pause", "play on"):
                pause_verb(d)
                watch(d, 3, "after " + step, every=1.0)
        elif mode == "reroll":       # reopen the board N times: the pool is re-dealt each time
            n = int(argv[2]) if len(argv) > 2 else 15
            for i in range(n):
                d.menu.close()
                open_deals(d)
                time.sleep(1.2)
                sample(d, "reopen%d" % i)
            d.menu.refresh(8)
            watch(d, 2, "refresh", every=1.0)
        elif mode == "long":         # passive, stride 8, sampled finely: the slow envelope
            clock_max(d, 3)
            watch(d, float(argv[2]) if len(argv) > 2 else 180, "long", every=0.0)
        elif mode == "inspect":
            print(json.dumps(d.t("plot_glance"))[:200])
        elif mode == "scout":
            time.sleep(10)
            sample(d, "t+10")
    except BaseException:
        import traceback
        traceback.print_exc()
        raise
    finally:
        rig.terminate_listener(proc)


if __name__ == "__main__":
    main(sys.argv)
