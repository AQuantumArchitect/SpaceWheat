"""Pieces and hands of a deal (Core/Quests/Deal.gd, QuestManager).

A deal is |pay><ask| with one piece per ask emoji. R delivers the next piece the wallet
covers, the pay lands with the last piece, every undelivered piece holds one hand, and an
accept that needs more hands than are free is refused whole with the numbers.
"""
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
PROBE = "tests/deals_pieces_probe.gd"


@pytest.fixture(scope="module")
def cases():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(["godot", "--headless", "--script", PROBE], cwd=ROOT,
                            capture_output=True, text=True, timeout=240, env=dict(os.environ))
    out = result.stdout + result.stderr
    got = {}
    for line in out.splitlines():
        if line.startswith("DEAL_PIECES "):
            d = json.loads(line[len("DEAL_PIECES "):])
            got[d.pop("case")] = d
    assert got, "the probe printed no DEAL_PIECES lines:\n" + out[-2000:]
    return got


def test_a_partial_delivery_lands_one_piece_and_frees_one_hand(cases):
    c = cases["partial_delivery"]
    assert c["need_on_offer"] == 2 and c["accepted"]
    assert c["hands_after_accept"] == 2, "a deal with two pieces holds two hands"
    assert c["first_press"] and c["pieces_done_1"] == ["🌾"]
    assert c["hands_after_piece"] == 1, "a delivered piece frees its hand at once"
    assert c["still_active"] and not c["pay_granted_early"], "the pay waits for the last piece"
    assert c["mirror_after_piece"] == ["🧺", 1], "the legacy mirror follows the next undelivered piece"


def test_the_pay_lands_with_the_last_piece(cases):
    c = cases["partial_delivery"]
    assert not c["second_press_short"], "R does nothing while no piece is covered"
    assert "deliver needs" in c["error_short"] and "🧺" in c["error_short"]
    assert c["second_press"] and c["done"]
    assert c["hands_end"] == 0
    assert c["pay"] == 4, "the table's get, once"
    assert c["completed_n"] == 1


def test_nothing_covered_says_what_is_missing(cases):
    c = cases["not_affordable"]
    assert not c["ok"] and "deliver needs" in c["error"] and "you hold 0" in c["error"]
    assert c["hands"] == 2


def test_a_refused_accept_names_the_numbers(cases):
    c = cases["refusal"]
    assert not c["accepted"] and not c["active"]
    assert c["held"] == 5 and c["free"] == 1
    assert c["message"] == "needs 2 hands, 1 free (holding 5 of 6)"


def test_a_refusal_changes_nothing(cases):
    c = cases["refusal_is_whole"]
    assert c["small_accepted"], "a deal that fits is still taken"
    assert c["held"] == 6 and c["free"] == 0


def test_abandoning_a_part_delivered_deal_costs_its_undelivered_piece_only(cases):
    c = cases["abandon_per_piece"]
    assert c["failed_n"] == 1
    # One piece left, so one piece's cost: the same standing change a one-piece deal pays.
    assert c["standing_partial"] == c["standing_single"], (c["standing_partial"], c["standing_single"])
