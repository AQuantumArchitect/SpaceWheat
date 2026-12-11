"""Player-facing contracts for Playthrough, Berry and knot progression."""

import shutil
import subprocess

import pytest

from conftest import ROOT, read_source as src


def test_contracts_name_arc_y_not_guide_i() -> None:
    board = src("UI/Overlays/QuestBoard.gd")
    gloss = src("Core/Quests/PredicateGloss.gd")
    rooms = src("UI/Core/SurfaceRooms.gd")
    assert "[X→I]" not in board
    assert "Arc X→I" not in gloss
    assert "SurfaceRooms.walk_open_offers" in board
    assert 'return "▸ [X] then Arc [%s]" % KEY_OFFERS' in rooms
    assert 'KEY_OFFERS := "Y"' in rooms
    assert 'KEY_INFO := "I"' in rooms


@pytest.fixture(scope="module")
def probe_output() -> str:
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/arc_grammar_and_knot_honesty_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, timeout=120,
    )
    output = result.stdout + result.stderr
    assert result.returncode in (0, 1), output
    assert "SCRIPT ERROR" not in output, output
    return output


def assert_probe_passed(output: str, case: str) -> None:
    assert any(line.startswith(f"{case}: ") and line.endswith(" 0 failed")
               for line in output.splitlines()), output


def test_keyboard_x_then_y_opens_arc(probe_output: str) -> None:
    """X opens Playthrough and Y selects its Arc tab."""
    assert_probe_passed(probe_output, "arc_keyboard")


def test_ace_f_fast_fwd_when_berry_tracked(probe_output: str) -> None:
    """Tracking the focused Berry loop keeps Ace F on Fast-Fwd."""
    assert_probe_passed(probe_output, "berry_fast_forward")


def test_linking_valid_needs_closed_lifts(probe_output: str) -> None:
    """Walk It Twice rejects open lifts even when Wind Twice scores their winding."""
    assert_probe_passed(probe_output, "closed_lifts")


def test_critical_arc_offer_outranks_earlier_optional_offer(probe_output: str) -> None:
    """An earlier optional offer must not displace the current campaign gate."""
    assert_probe_passed(probe_output, "arc_priority")


def test_hint_toast_stays_on_screen(probe_output: str) -> None:
    """A displayed hint toast remains inside the viewport and above the action rows."""
    assert_probe_passed(probe_output, "toast_layout")


def test_accepted_arc_is_now_not_open(probe_output: str) -> None:
    """Accepting an Arc offer moves it off the open list and into Charge."""
    assert_probe_passed(probe_output, "accepted_arc")


def test_knot_accept_is_not_a_handshake(probe_output: str) -> None:
    """Accepting Wind Twice keeps the objective active for the player."""
    assert_probe_passed(probe_output, "knot_accept")
