"""The honest drive, act by act from the shelf (keyboard only, no unlock, no injection).

Each case boots its own lane, loads the story-shelf snapshot the case before
banked (the act3 case starts from a fresh game and plays acts 0-3), plays its
acts by keys and banks the next. The cases run in file order; the snapshot paths
travel in pytest's cache.

Measured wall time of the cases on a desktop: act3 460 s, act4 135 s, act5 110 s,
act6 220 s. Nothing here enforces a bound on them.
"""
import json
import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "\U0001F344" / "\U0001F9EA"))  # 🍄/🧪

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                          reason="SW_SKIP_LONG: multi-minute honest drive")

# case -> the act whose snapshot it resumes from, and the acts it plays.
CASES = {"act3": (None, ("act0", "act1", "act2", "act3")), "act4": ("act3", ("act4",)),
         "act5": ("act4", ("act5",)), "act6": ("act5", ("act6",))}
# Beats that are not on the road to the ending: the milk side arc, the four
# village paths the drive does not take, and act 4's purity reading.
# island_stops_asking is a side beat the ending does not wait on, and the drive does
# not play it: it asks Tr(rho^2) >= 0.55 and the drive's runs read 0.028 after act 3,
# 0.072 at the act 5 snapshot and 0.055 after three incorporate passes. It looks
# unreachable in play (docs/KNOWN_ISSUES.md).
SIDE_BEATS = {"milk_runs_out", "find_the_milk", "milk_at_home", "island_stops_asking",
              "village_path_industrial", "village_path_artisan", "village_path_watched",
              "village_path_cemetery"}
UNTAKEN_PATHS = {b for b in SIDE_BEATS if b.startswith("village_path_")}


def _snapshot(request, act):
    path = request.config.cache.get("honest_campaign/" + act, "")
    assert path and Path(path).is_file(), "no %s snapshot: run the earlier cases of this file first" % act
    return path


@LONG
@pytest.mark.parametrize("act", list(CASES))
def test_act_by_act_from_the_shelf(act, rig_boot, request):
    import honest_opening as H
    before, played = CASES[act]
    resume = {"act": before, "path": _snapshot(request, before)} if before else None
    rig, _proc = rig_boot(prefix="sw_honest_%s_" % act, scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    rep = H.drive(rig, log=print, through=act, resume=resume)
    print("HONEST %s:" % act, json.dumps(rep, ensure_ascii=False))
    assert rep["stopped_at"] is None, "stopped at %s: %s (reached %s)" % (
        rep["stopped_at"], rep["why"], rep["reached"])
    missing = set().union(*(H.beats_of(a) for a in played)) - SIDE_BEATS - set(rep["fired"])
    assert not missing, "beats that never fired: %s" % sorted(missing)
    unpaid = set().union(*(H.beats_of(a) for a in played)) & set(rep["held"])
    unpaid -= SIDE_BEATS
    assert not unpaid, "charges of this case still held at its end: %s" % sorted(unpaid)
    # A path the drive did not choose may open its door; it is never taken on.
    untaken = UNTAKEN_PATHS & set(rep["fired"])
    assert not untaken & set(rep["held"]), (untaken, rep["held"])
    assert not [s for s in rep["reached"] if s.split(":")[0] in UNTAKEN_PATHS], rep["reached"]
    print("untaken paths open: %s; still offered: %s" % (sorted(untaken), sorted(untaken & set(rep["offered"]))))
    shelf = rep["shelf"][act]
    assert shelf["beat_id"] in H.beats_of(act), shelf
    assert Path(shelf["path"]).is_file(), shelf
    keep = request.config.cache.mkdir("honest_campaign_saves") / (act + ".tres")
    keep.write_bytes(Path(shelf["path"]).read_bytes())
    request.config.cache.set("honest_campaign/" + act, str(keep))
