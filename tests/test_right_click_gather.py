"""Right click on a plot = Q (gather); left click stays the auto F/R tap.

Source-contract pins (same convention as test_two_step_tap.py).
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
QII = (ROOT / "UI/Core/QuantumInstrumentInput.gd").read_text(encoding="utf-8")
GRID = (ROOT / "UI/PlotGridDisplay.gd").read_text(encoding="utf-8")
FARM = (ROOT / "UI/FarmView.gd").read_text(encoding="utf-8")
CONTROLS = (ROOT / "UI/Overlays/ControlsOverlay.gd").read_text(encoding="utf-8")


def _body(src, name):
    m = re.search(r"^func %s\(.*?\n(.*?)(?=^func |\Z)" % re.escape(name), src, re.DOTALL | re.MULTILINE)
    assert m, name
    return m.group(1)


def test_gather_only_fires_pop_and_never_selects_first():
    b = _body(QII, "handle_bubble_hold")
    assert '_run_action("pop"' in b
    assert "ToolConfig.get_hold_verb()" in b, "the hold verb is data, not a literal"
    assert "attend" not in b and "measure" not in b
    # no two-step select of its own: a hold never ARMS a plot, it only keeps a tap's arm
    assert "_tap_armed_pos = grid_pos" not in b
    assert "_tap_armed_pos = armed_before" in b


def test_gather_is_silent_noop_unless_pop_and_respects_overlays():
    b = _body(QII, "handle_bubble_hold")
    assert "_tap_blocked_by_overlay()" in b
    assert 'verb == "pop" and not can_gather(grid_pos)' in b
    # the no-op check precedes any focus move or dispatch
    assert b.index('verb == "pop" and not can_gather(grid_pos)') < b.index("_focus_plot")
    assert "_toast" not in b


def test_2d_right_click_routes_and_consumes():
    m = re.search(r"MOUSE_BUTTON_RIGHT:(.*?)elif event\.button_index == MOUSE_BUTTON_LEFT", GRID, re.DOTALL)
    assert m
    assert "handle_bubble_hold" in m.group(1)
    assert "set_input_as_handled" in m.group(1)


def test_3d_right_click_gathers_not_taps():
    b = _body(FARM, "_on_quantum_node_clicked")
    assert b.index("MOUSE_BUTTON_RIGHT") < b.index("handle_bubble_tap(")
    assert "handle_bubble_hold" in b


def test_left_click_path_unchanged_and_copy_mentions_right_click():
    assert "handle_bubble_tap(plot_pos)" in GRID
    assert "right click = gather the bank" in CONTROLS
