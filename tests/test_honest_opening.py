"""The opening, played honestly — a fresh boot at PLAYER PARITY.

RIG_UNLOCK_ALL=0 (locked hats/menus redirect), resource injection OFF, and the
drive (🍄/🧪/honest_opening.py) may only send key presses plus the read verbs
a sighted player's eyes stand in for — no fire_flag, grant_standing,
time_skip, accept_quest or claim seams (it refuses them itself).

Core Loop starts active. The drive accepts Contracts, Wayfinding,
Superposition, Entanglement and Reap the Season on the Arc, then claims
each on Charge after doing its work. Wayfinding reveals the Starter Forest
and uses the orbit grace period, Mass Strike and Mass Gather.
The test requires progress through new_voices and prints the drive report
with the first stage that could not be reached and its reason.

Long (≈2–5 min headless): skip with SW_SKIP_LONG=1; skipped without godot.
"""
import json
import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                          reason="SW_SKIP_LONG=1 — honest opening drive skipped")

REQUIRED = [
    "act0:core_loop", "act0:contracts", "act0:wayfinding",
    "act0:superposition", "act0:entanglement", "act0:reap_season",
    "first_harvest", "arc_handover:offered", "arc_handover:accepted",
    "village_stirs:offered", "village_stirs:accepted",
    "village_stirs:ready", "village_stirs:claimed",
    "first_breath:offered", "first_breath:claimed",
    "spiral_breaks:claimed", "new_voices:claimed",
]


def test_the_honest_drive_never_reaches_for_a_seam():
    import honest_opening as H
    assert H.INPUT_VERBS == {"press_key"}
    banned = {"fire_flag", "grant_standing", "add_resource", "set_resource", "time_skip",
              "accept_quest", "accept_offer", "complete_quest", "complete_or_claim",
              "claim_quest", "consume_berry", "start_at_beat", "discover_biome", "inject_icon"}
    assert not (H.READ_VERBS & banned)


@LONG
@pytest.mark.timeout(2700)  # the suite runs --timeout=300; this drive plays minutes of real time
def test_fresh_boot_plays_the_opening_at_player_parity(rig_boot):
    import honest_opening as H
    rig, _proc = rig_boot(prefix="sw_honest_opening_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    rep = H.drive(rig, log=print, through="new_voices")
    print("HONEST OPENING:", json.dumps(rep, ensure_ascii=False))
    missing = [s for s in REQUIRED if s not in rep["reached"]]
    assert not missing, "honest drive stopped at %s: %s (reached %s)" % (
        rep.get("stopped_at"), rep.get("why"), rep["reached"])


# ---- the patient purchase (2026-12-12): watch the price, re-deal, wait, report -------------
# Owner: "we're trying to time the market because the market is attached to the state". A
# price out of reach is a bad moment to buy, not a bug; the drive neither gives up after a
# few refreshes nor reaches for a seam. These run on a scripted rig (no Godot): they pin the
# routine's bounds and its report line. The real-game evidence is the drive above and
# docs/history/2026-12-12-market-dynamics.md.

class _ScriptedRig:
    """A board that shows one Millwright offer; `cheap_after` closes-and-reopens turn it
    into one the wallet covers. The Village clock advances 3 sim-s per quote read."""

    def __init__(self, cheap_after=None):
        self.sim, self.keys, self.escapes, self.cheap_after = 0.0, [], 0, cheap_after
        self.wall = 0.0

    def run_turn(self, n, action, timeout_s=0, **kw):
        if action == "press_key":
            self.keys.append(kw.get("key"))
            self.escapes += kw.get("key") == "escape"
            return {"ok": True}
        if action == "market_quote":
            self.sim = (self.sim + 3.0) % 20.0
            return {"sim_s": self.sim, "stride": 1, "offers": [
                {"faction": "Millwright's Union", "resource": "\U0001F465", "ask": 250}]}
        if action == "board_state":
            return {"deal_page": 0}
        if action == "resource_snapshot":
            return {"resources": {"resources": {"\U0001F465": 85, "\U0001F35E": 100}}}
        if action == "biome_slots":
            return {"slots": [{"biome": "Village", "key": "y"}]}
        if action == "overlay_text":
            cheap = self.cheap_after is not None and self.escapes >= self.cheap_after
            row = "|\U0001F35E\u27e9\u27e8\U0001F35E\u00d78~|" if cheap else "|\U0001F35E\u27e9\u27e8\U0001F465\u00d7250~|"
            return {"lines": [{"text": "faction/Millwright's Union@x"}, {"text": "[G]"}, {"text": row}]}
        return {"ok": True}


def _drive(monkeypatch, rig):
    import types
    import honest_opening as H
    clock = types.SimpleNamespace(now=0.0)
    stub = types.SimpleNamespace(time=lambda: clock.now,
                                 sleep=lambda s: setattr(clock, "now", clock.now + s))
    monkeypatch.setattr(H, "time", stub)
    d = H.HonestDrive(rig, log=lambda *a: None)
    d.PATIENT_BUDGET_SIM_S, d.PATIENT_BUDGET_WALL_S = 120.0, 600.0
    return d


def test_patient_pick_redeals_then_takes_the_offer_that_comes_into_reach(monkeypatch):
    rig = _ScriptedRig(cheap_after=3)
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is not None and why is None
    rec = d.report["patience"][-1]
    assert rec["dear_on_arrival"] is True and rec["redeals"] == 3 and rec["waits"] == 0
    assert "e" not in rig.keys, "E pauses the world and re-deals nothing; the drive never presses it"


def test_patient_pick_that_never_comes_reports_the_price_series_and_stops(monkeypatch):
    rig = _ScriptedRig(cheap_after=None)
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is None
    assert "PRICE UNREACHABLE" in why and "MILLWRIGHT-UNLOCKABLE" in why
    assert "redeal" in why and "wait" in why and "series [" in why and "wallet" in why
    assert "\U0001F465\u00d7250" in why
    assert d._sim_elapsed >= d.PATIENT_BUDGET_SIM_S, "it must spend its sim-time budget, not give up early"
