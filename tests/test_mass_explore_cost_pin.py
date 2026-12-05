"""Mass Explore (Shift+F) charges what Explore (F) charges, per target.

Luke, 2026-12-03: "attend says it costs 1 bread but its not actually deducting
when i'm doing mass attend." Both paths end in ProbeActions.action_explore, which
preflights and commits the cost per call, so a mass walk of N plots must spend N
times what one tap spends. tests/mass_explore_cost_pin_probe.gd boots the real game
headless and measures both.

The one explore that is free by design is a HELD plot back in fog: the terminal
was paid for when it bound, and action_explore only re-seats and reveals it.
Single and mass behave the same there, so the probe pins that too.
"""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT

PROBE = "tests/mass_explore_cost_pin_probe.gd"


@pytest.fixture(scope="module")
def rows(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    tmp = tmp_path_factory.mktemp("mass_cost")
    env = dict(os.environ)
    env["APPDATA"] = str(tmp)               # Windows: user:// lives under %APPDATA%
    env["XDG_DATA_HOME"] = str(tmp)
    env["SW_PROBE_USER_DIR_PREFIX"] = str(tmp)
    p = subprocess.run(["godot", "--headless", "--script", PROBE], cwd=ROOT, env=env,
                       capture_output=True, text=True, encoding="utf-8", errors="replace",
                       timeout=420)
    out = {}
    for line in p.stdout.splitlines():
        if line.startswith("MASS_COST "):
            r = json.loads(line[len("MASS_COST "):])
            out[r["case"]] = r
    assert out, "probe printed no MASS_COST line (rc=%s)\n%s" % (p.returncode, p.stdout[-2000:])
    return out


def test_mass_explore_spends_the_single_price_per_target(rows):
    r = rows["fresh"]
    assert r["single_delta"] == 1, r
    assert r["mass_targets"] == 3, r
    assert r["mass_delta"] == r["single_delta"] * r["mass_targets"], r


def test_held_plot_reseat_is_free_for_single_and_mass_alike(rows):
    r = rows["held"]
    assert r["mass_delta"] == r["single_delta"] * r["mass_targets"], r
