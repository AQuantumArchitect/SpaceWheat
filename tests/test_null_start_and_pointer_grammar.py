"""NULL start and the mouse grammar as data (owner playtest, 9 Dec 2026).

Source pins for the data and the routing, plus one live rig session that drives
real keys and real mouse events:

  * the game boots at NULL: no plot focused, nothing checked, no selection circle
  * G selects (circle on), `'` returns to NULL (focus, checks, multi mode, circle)
  * Shift+`'` bulk-checks
  * taps: first selects, then attend / strike alternate; hold and right click gather
  * middle click pauses (the E key's route)
  * every keyed plot verb is safe at NULL: refused, no crash, nothing charged
"""
import re
import time
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as campaign_spec  # noqa: E402

HK = campaign_spec.hat_keys()
QII = (ROOT / "UI/Core/QuantumInstrumentInput.gd").read_text(encoding="utf-8")
TOOL = (ROOT / "Core/GameState/ToolConfig.gd").read_text(encoding="utf-8")
REG = (ROOT / "UI/Core/InputBindingRegistry.gd").read_text(encoding="utf-8")
FARM = (ROOT / "UI/FarmView.gd").read_text(encoding="utf-8")
PLOT_GRID = (ROOT / "UI/PlotGridDisplay.gd").read_text(encoding="utf-8")
FIELD = (ROOT / "Core/Visualization/QuantumField3D.gd").read_text(encoding="utf-8")
INSTRUMENT = (ROOT / "Core/Instrumentation/QuantumInstrument.gd").read_text(encoding="utf-8")


def _body(src, name):
    m = re.search(r"^func %s\(.*?\n(.*?)(?=^func |\Z)" % re.escape(name), src, re.DOTALL | re.MULTILINE)
    assert m, name
    return m.group(1)


# ---------------------------------------------------------------- source pins

def test_instrument_boots_with_no_focus():
    assert re.search(r"^var current_plot_idx: int = -1", INSTRUMENT, re.MULTILINE)


def test_the_grammar_is_data_and_every_hat_inherits_ace():
    assert '"tap_cycle": ["attend", "measure"]' in TOOL
    assert '"hold": "pop"' in TOOL
    assert "static func get_tap_cycle" in TOOL and "static func get_hold_verb" in TOOL
    # one grammar for every hat: it is a single table, read with no hat key
    assert "POINTER_GRAMMAR.get(" not in TOOL and 'POINTER_GRAMMAR["tap_cycle"]' in TOOL
    for fn in ("predict_tap_verb", "handle_bubble_tap", "handle_bubble_hold"):
        body = _body(QII, fn)
        assert "FRAME_" not in body and "get_current_frame" not in body, fn


def test_tap_never_predicts_gather_and_gather_has_its_own_read():
    body = _body(QII, "predict_tap_verb")
    assert '"pop"' not in body
    assert "func can_gather(" in QII and "func can_gather_for_focus(" in QII


def test_apostrophe_is_null_and_shift_apostrophe_bulk_checks():
    m = re.search(r'if key == "\'":(.*?)return\n', QII, re.DOTALL)
    assert m
    assert "is_shift_pressed()" in m.group(1)
    assert m.group(1).index("_toggle_bulk_check_active_biome()") < m.group(1).index("return_to_null()")
    assert "KEY_APOSTROPHE]" not in REG.split("const PLOT_ROW_KEYCODES")[1].split("\n")[0]


def test_leaving_the_ring_tells_the_renderers():
    body = _body(QII, "leave_plot_ring")
    assert "selection_changed.emit(-1" in body


def test_return_to_null_clears_all_three_things():
    body = _body(QII, "return_to_null")
    for needle in ("clear_all_checks()", "set_multi_select_mode(false)", "INVALID_POSITION", "leave_plot_ring()"):
        assert needle in body, needle


def test_middle_click_pauses_by_action_id_on_any_hat():
    b = _body(FARM, "_on_quantum_node_clicked")
    assert "MOUSE_BUTTON_MIDDLE" in b and 'invoke_verb("pause")' in b and '_route_action_key' not in b.split("MOUSE_BUTTON_RIGHT")[0]
    assert "MOUSE_BUTTON_MIDDLE" in FIELD and "MOUSE_BUTTON_MIDDLE" in PLOT_GRID and 'invoke_verb("pause")' in PLOT_GRID


def test_a_tap_on_an_attended_plot_strikes_instead_of_attending_again():
    body = _body(QII, "handle_bubble_tap")
    assert "already_measured" not in body and "_gather_gesture_words" not in body
    applies = _body(QII, "_tap_verb_applies")
    assert 'if verb == "attend":' in applies and "return terminal == null" in applies


def test_hold_reuses_the_plot_tile_constant_and_fires_before_release():
    assert "PlotTile.LONG_PRESS_TIME" in FIELD
    proc = FIELD.split("func _process(dt: float)")[1].split("func _")[0]
    assert "_hold_armed" in proc and "_hold_fired = true" in proc and "MOUSE_BUTTON_RIGHT" in proc


def test_plot_verbs_refuse_at_null_before_charging():
    body = _body(QII, "_execute_action")
    assert "PLOT_VERBS.has(action_name)" in body
    assert body.index("PLOT_VERBS.has(action_name)") < body.index('match action_name:')


# ------------------------------------------------------------------ live rig

PLOT = [0, 0]  # TheDemos' one plot, where the demos_normal boot stands


@pytest.fixture
def seat(rig_boot):
    rig, _proc = rig_boot(
        prefix="sw_pytest_null_pointer_",
        load_slot=None,
        scenario_id="demos_normal",
        allow_resource_injection=True,
        listener_stdout="null",
        rig_log_profile="quiet",
        extra_env={
            "RIG_QUEUE_POLL_MS": "80", "RIG_SKIP_WELCOME": "1",
            "RIG_MOUNT_FIELD": "1", "RIG_UNLOCK_ALL": "0",
        },
    )
    turn = [1]

    class Seat:
        def t(self, action, **kw):
            turn[0] += 1
            return rig.run_turn(turn[0], action, timeout_s=60.0, **kw)

        def key(self, key, shift=False, frames=6):
            return self.t("press_key", key=key, shift=shift, settle_frames=frames)

        def state(self):
            return self.t("instrument_state")

        def verbs(self):
            led = self.t("dispatch_ledger", clear=True)
            return [(e["action"], e["success"]) for e in led.get("ledger", [])]

        def tap(self, **kw):
            return self.t("tap", pos=PLOT, settle_frames=14, **kw)

        def wallet(self):
            return self.t("resource_snapshot").get("resources", {})

    return Seat()


def test_boot_is_null_and_g_brings_the_circle(seat):
    st = seat.state()
    assert st["current_plot_idx"] == -1, st
    assert st["checked_plots"] == [], st
    assert st["multi_select_mode"] is False
    assert st["field_sel_plot"] == -1, st      # no selection circle at boot
    seat.key("g")
    st = seat.state()
    assert st["current_plot_idx"] == 0, st
    assert st["field_sel_plot"] == 0, st       # G brings it back
    assert st["cursor_layer"] == 3, st
    assert st["checked_plots"] == [], st       # the first press only focuses
    seat.key("g")
    st = seat.state()
    assert st["current_plot_idx"] == 0, st
    assert st["checked_plots"] == [PLOT], st   # the second marks it for a batch

    seat.key("'")
    seat.key(HK["ace"])                       # leave the plot ring
    seat.key("g", shift=True)
    st = seat.state()
    assert st["checked_plots"] == [PLOT], st
    assert st["current_plot_idx"] == -1, st   # Shift checks without focusing
    assert st["field_sel_plot"] == -1, st


def test_apostrophe_returns_to_null_and_shift_apostrophe_bulk_checks(seat):
    seat.key("g")
    seat.key("h", shift=True)                  # one check
    st = seat.state()
    assert st["checked_plots"], st
    seat.key("'")                              # NULL: focus, checks, circle
    st = seat.state()
    assert st["current_plot_idx"] == -1, st
    assert st["checked_plots"] == [], st
    assert st["multi_select_mode"] is False
    assert st["field_sel_plot"] == -1, st
    seat.key("'", shift=True)                  # bulk-check
    st = seat.state()
    assert st["checked_plots"], st
    assert st["current_plot_idx"] == -1, st    # bulk-check does not pick a plot
    seat.key("'", shift=True)                  # toggles clear
    assert seat.state()["checked_plots"] == []


def test_apostrophe_also_turns_multi_mode_off(seat):
    seat.key("g")
    chips = [c for c in seat.t("clickables").get("clickables", [])
             if "MULTI" in str(c.get("label", "")).upper() or "MULTI" in str(c.get("name", "")).upper()]
    assert chips, "no MULTI chip on screen"
    cx, cy = chips[0]["center"]
    seat.t("tap", screen=[cx, cy], settle_frames=8)
    assert seat.state()["multi_select_mode"] is True
    seat.key("'")
    st = seat.state()
    assert st["multi_select_mode"] is False and st["current_plot_idx"] == -1, st
    assert st["checked_plots"] == [], st


def test_keyed_plot_verbs_are_safe_at_null(seat):
    seat.verbs()
    before = seat.wallet()
    for hat, k in (("ace", "r"), ("ace", "q"), ("druid", "e"), ("druid", "q"), ("operator", "r"),
                   ("operator", "q"), ("icon", "r"), ("spark", "r"), ("spark", "q"), ("ace", "f")):
        seat.key(HK[hat])
        seat.key(k)
    st = seat.state()
    assert st["current_plot_idx"] == -1, st
    fired = [(a, ok) for a, ok in seat.verbs()
             if a in ("attend", "measure", "pop", "hadamard", "rotate_up", "rotate_down",
                      "build_gate", "spark_north", "spark_south")]
    assert not any(ok for _a, ok in fired), f"a plot verb succeeded at NULL: {fired}"
    after = seat.wallet()
    # Only Ace F (fast-forward, a global verb) may spend, and only the staple it always spends.
    changed = {k for k in set(before) | set(after) if before.get(k) != after.get(k)}
    assert changed <= {"🍞"}, (changed, before, after)


def test_tap_cycle_hold_right_click_and_middle(seat):
    seat.verbs()
    # tap 1 selects the plot, and does nothing else
    seat.tap()
    st = seat.state()
    assert st["current_plot_idx"] == 0 and st["field_sel_plot"] == 0, st
    assert seat.verbs() == []
    # further taps: attend once, then strike (and strike again): a struck plot stays
    # attended, so there is nothing to attend a second time
    seen = []
    for _ in range(4):
        seat.tap()
        seen += [a for a, ok in seat.verbs() if ok]
    assert seen == ["attend", "measure", "measure", "measure"], seen
    # the plot is struck and attended: right click gathers and lets it go
    seat.t("tap", pos=PLOT, button="right", settle_frames=14)
    assert seat.verbs() == [("pop", True)]
    # nothing banked now: right click and hold stay silent no-ops
    seat.t("tap", pos=PLOT, button="right", settle_frames=14)
    assert seat.verbs() == []
    # attend + strike again, then a real 0.65 s hold gathers
    seat.tap()
    seat.tap()
    assert [a for a, ok in seat.verbs() if ok] == ["attend", "measure"]
    seat.t("tap", pos=PLOT, hold_ms=650, settle_frames=14)
    assert seat.verbs() == [("pop", True)]   # exactly one: the release after a fired hold adds nothing
    # a quick press is a tap, never a hold
    seat.tap()
    assert [a for a, _ok in seat.verbs()] == ["attend"]


def test_middle_click_pauses_whichever_hat_is_worn(seat):
    assert seat.t("parity_state")["paused"] is False
    seat.t("tap", screen=[663, 500], button="middle", settle_frames=8)
    assert seat.t("parity_state")["paused"] is True
