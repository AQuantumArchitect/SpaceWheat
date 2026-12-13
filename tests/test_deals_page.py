"""The Deals page on the C board (UI/Overlays/QuestBoard.gd, UI/Widgets/GlyphPage.gd).

One page of glyph lines replaces Market [Y] and Commitments [U]. Every line the page holds
is a whole sentence of the language (scope + clauses), so each one goes through the
reference parser in tests/test_glyph_language.py. The board opens on this page.
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from test_glyph_language import check_form
from conftest import read_source

ROOT = Path(__file__).resolve().parents[1]
PROBE = "tests/deals_page_probe.gd"


@pytest.fixture(scope="module")
def probe():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(["godot", "--headless", "--script", PROBE], cwd=ROOT,
                            capture_output=True, text=True, timeout=240, env=dict(os.environ))
    out = result.stdout + result.stderr
    assert result.returncode == 0, out[-3000:]
    assert "0 failed" in out, out[-3000:]
    lines = [l[len("DEALS_LINE "):] for l in out.splitlines() if l.startswith("DEALS_LINE ")]
    opened = [json.loads(l[len("DEALS_OPEN "):]) for l in out.splitlines() if l.startswith("DEALS_OPEN ")]
    return {"lines": lines, "open": opened[0] if opened else {}}


def test_every_line_of_the_page_parses_with_the_reference_parser(probe):
    assert len(probe["lines"]) == 7
    for sentence in probe["lines"]:
        p = check_form(sentence)               # parses AND round-trips
        assert p["scope"].startswith("faction/"), sentence
        assert p["clauses"][0][0] == "operator", sentence


def test_a_live_ask_is_a_forecast_and_a_settled_one_is_not(probe):
    lines = probe["lines"]
    live = [l for l in lines if "~" in l]
    settled = [l for l in lines if "~" not in l]
    assert live and settled
    assert any("🌾×6~" in l for l in live)
    assert any(re.search(r"⟨🌾×3\|", l) for l in settled), "a table trade's ask is settled, no ~"


def test_a_moved_quote_carries_its_arrow_and_where_it_stood(probe):
    moved = [l for l in probe["lines"] if "▲" in l or "▼" in l]
    assert moved, "an offer whose marginal moved since it was last looked at carries an arrow"
    assert any(l.rstrip().endswith("🌾×5 ▲") for l in moved), moved


def test_a_held_deal_shows_what_it_still_owes_and_a_light(probe):
    held = [l for l in probe["lines"] if "🚦" in l]
    assert len(held) == 2
    part = [l for l in held if "🧺×1  🚦" in l and "⟨🌾×3 🧺×1|" in l]
    assert part, "the part-delivered trade names the piece still owed, then the light"


def test_the_board_opens_on_the_deals_page_and_c_has_two_tabs(probe):
    assert probe["open"]["frame"] == "deals"
    assert probe["open"]["frames"] == ["manifold", "deals"]


def test_the_old_tabs_and_row_builders_are_gone():
    board = read_source("UI/Overlays/QuestBoard.gd")
    for gone in ("FRAME_MARKET", "FRAME_COMMITMENTS", "_make_offer_row", "_make_commitment_row",
                 "_build_market_body", "_build_commitments_body", "_market_rows", "_commitments_rows",
                 "_held_count", "COMMITMENTS_VIEW"):
        assert gone not in board, gone
    # the hands cap lives in QuestManager only
    assert "const HANDS_MAX" not in board
    qm = read_source("Core/Quests/QuestManager.gd")
    assert "const HANDS_MAX: int = 6" in qm
    assert "hands_held()" in qm
