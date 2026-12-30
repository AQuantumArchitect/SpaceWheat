"""The honest drive's stalled-clock routine, against the real game.

HonestDrive.let_clock_run (🍄/🧪/honest_opening.py) lets simulated time pass while the
drive watches a board's asks. When the simulated clock has not moved the world is paused or
dormant (nothing attended), and unstall_clock acts as a player would: the pause verb, or the
Captain's Attend. tests/test_honest_opening.py pins that routine on a scripted rig; the drive's
real runs never entered it. These two cases stand at a real board in each stalled state and
call the drive's own let_clock_run. (Since the chart holds a probe on every charted place, the first
case is the awake world; the dormant branch is pinned on the scripted rig.)

How the board is reached. A fresh boot at player parity (RIG_UNLOCK_ALL=0) has the Deals
board locked until the opening is played (3 to 5 minutes of drive). The repo's existing
fixture for "stand somewhere in the campaign" is the rig's `start_at_beat` (the same one
tests/test_market_redeals_on_new_icon.py and tests/test_dev_start_at_beat.py use); it is
called once, on the rig, outside the drive (which refuses it), at `first_breath`, where the
Village market is open. Everything after is keys a player can press, sent by the drive's own
helpers: the Village biome key, the market key, the Deals tab, the hat and verb keys. Reads
go through the rig's read-only verbs. Nothing here sets game state by a back door.
"""
import sys
import time

import pytest

from conftest import ROOT

sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

BIOME = "Village"


@pytest.fixture
def stand(rig_boot):
    import honest_opening as H
    rig, _ = rig_boot(prefix="sw_patient_wait_", scenario_id="demos_normal", display_mode="headless",
                      allow_resource_injection=False, listener_stdout="null", rig_log_profile="quiet",
                      extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    started = rig.run_turn(9000, "start_at_beat", timeout_s=90, id="first_breath", wait_frames=0)
    assert started.get("ok") and started.get("fired"), started
    return H.HonestDrive(rig, log=print)


def attended(d):
    """The plots the player attended: a probe the chart holds is not the player's."""
    return [(p["biome"], p["key"]) for p in d.t("plot_glance")["plots"]
            if p.get("attended") and not p.get("held_by_chart")]


def held(d):
    return [(p["biome"], p["key"]) for p in d.t("plot_glance")["plots"] if p.get("held_by_chart")]


def session_s(d):
    return float(d.hats.clock()["session_clock_s"])


# The stretch of the session clock the drive is asked to wait here: at 0.2 sim-s a second,
# three seconds of a running world.
STRETCH_S = 0.6


def checked(d):
    return d.t("instrument_state").get("checked_plots") or []


def sim_s(d):
    return float(d.t("market_quote").get("sim_s", -1.0))


ABSENT = "A Faction That Is Not On The Board"


def watch_target(d):
    """The faction the wait watches. The deals are dealt afresh each time the board opens, so a
    live faction's ask may be a bargain and cut the wait short before it stalls. The routine
    under test is about the clock, not the price: watch a faction with no ask on the board
    (read off the live quote), which can never come within reach."""
    assert ABSENT not in {o["faction"] for o in d.t("market_quote").get("offers", [])}
    return ABSENT


def clock_moves(d, wall=1.5):
    a = sim_s(d)
    time.sleep(wall)
    b = sim_s(d)
    return b != a, (a, b)


def test_a_charted_world_with_nothing_attended_by_the_player_is_awake_and_the_wait_presses_nothing(stand):
    """A charted place keeps a probe attended (stage 2c), so the world a player stands in after the
    opening is never dormant: the clock runs with no plot attended by the player, and the stalled
    clock routine finds nothing to fix. (The dormant branch, a fresh boot's, is pinned on the
    scripted rig in tests/test_honest_opening.py.)"""
    d = stand
    d.act = "act1"
    assert held(d), "the chart holds a probe on every charted place"
    assert attended(d) == [] and checked(d) == []
    assert d.attention_state() == (False, False), "not paused, and not dormant: the held probes attend the world"
    worn0 = d.hats.worn()
    wallet0 = d.wallet()
    d.open_deals(BIOME)
    assert d.t("board_state")["visible"] is True
    faction = watch_target(d)
    moved, span = clock_moves(d)
    assert moved, "awake: the simulated clock runs with nothing the player attended (%s)" % (span,)

    s0 = session_s(d)
    assert d.let_clock_run(faction, BIOME, sim_s=STRETCH_S) is False
    assert session_s(d) - s0 >= STRETCH_S, "the wait spanned that stretch of the session clock"

    assert not d._acts.get("attend") and not d._acts.get("resume"), d._acts
    assert attended(d) == [] and checked(d) == []
    assert d.hats.worn() == worn0
    assert d.t("board_state")["visible"] is True
    assert d._sim_elapsed > 0.5, d._sim_elapsed
    assert d.wallet() == wallet0, "nothing was bought or spent"


def test_a_paused_world_is_resumed_by_the_pause_verb_and_the_board_comes_back(stand):
    d = stand
    d.act = "act1"
    # One plot attended by the keys a player presses: the plot, then the Captain's Attend.
    d.to_biome(BIOME)
    plot = next(p for p in d.field_plots(BIOME))
    d.select_plot(plot["key"].lower())
    d.attend()
    first = attended(d)
    assert len(first) == 1 and first[0][0] == BIOME, first
    clear = checked(d)
    # Pause the world by the verb's name, on the hat that carries it.
    d.hats.verb(d.hats.carrier("pause"), "pause", settle=6)
    d.hats.wear("captain")
    worn0 = d.hats.worn()
    assert d.t("parity_state")["paused"] is True
    d.open_deals(BIOME)
    assert d.t("board_state")["visible"] is True
    faction = watch_target(d)
    moved, span = clock_moves(d)
    assert not moved, "paused: the simulated clock stands still (%s)" % (span,)

    s0 = session_s(d)
    time.sleep(0.5)
    assert session_s(d) == s0, "paused: the session clock stands still too"
    assert d.let_clock_run(faction, BIOME, sim_s=STRETCH_S) is False
    assert session_s(d) - s0 >= STRETCH_S, "resumed: the wait spanned that stretch of the session clock"

    assert d._acts.get("resume") == 1, (d._acts, d._resume_refused)
    assert d._resume_refused is None and not d._acts.get("attend")
    assert d.t("parity_state")["paused"] is False
    assert attended(d) == first, "nothing new was attended"
    assert checked(d) == clear
    assert d.hats.worn() == worn0
    assert d.t("board_state")["visible"] is True
    moved, span = clock_moves(d)
    assert moved, "after the resume the simulated clock runs (%s)" % (span,)
    assert d._sim_elapsed > 0.5, d._sim_elapsed
