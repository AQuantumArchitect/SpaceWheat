"""'Already done' is a silent no-op, not an error (issue #85, owner call 2026-11-14).

Attend on an attended plot, Strike on a struck plot, Gather with nothing
banked, and an already-planted state return success + noop, carry no
player-facing `message`, and never reach the refusal toast. Real refusals keep
their honest sentences.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def src(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def _fn(text, head):
    return text.split(head)[1].split("\nfunc ")[0].split("\nstatic func ")[0]


def test_probe_actions_already_states_are_noops():
    p = src("Core/Actions/ProbeActions.gd")
    assert 'return {"success": true, "noop": true, "already": already, "detail": detail}' in p
    assert '_noop("already_bound"' in p
    assert '"error": "already_bound"' not in p
    # one attention state: there is no "already measured" plot to refuse
    assert "already_measured" not in p


def test_noop_carries_no_player_message():
    p = src("Core/Actions/ProbeActions.gd")
    helper = _fn(p, "static func _noop(")
    assert '"message"' not in helper


def test_already_planted_is_a_noop():
    g = src("Core/Instrumentation/Handlers/GateActionHandler.gd")
    assert '"already_planted"' in g and 'result["noop"] = true' in g
    assert 'result["error"] = "already_planted"' not in g


def test_instrument_short_circuits_noops():
    q = src("Core/Instrumentation/QuantumInstrument.gd")
    assert 'bool(result.get("noop", false)) and str(result.get("already", "")) == "already_bound"' in q
    assert q.count('if bool(result.get("noop", false)):') >= 2
    assert '"already": "already_gathered"' in q
    # an unattended plot still gets the honest refusal
    assert '"error": "no_terminal"' in _fn(q, "func action_pop(")


def test_mass_attend_with_nothing_fresh_is_silent():
    u = src("UI/Core/QuantumInstrumentInput.gd")
    # Mass Attend is the Shift chord of an F entry: _perform_shift_key_action sweeps.
    mass = _fn(u, "func _perform_shift_key_action(")
    sweep = mass.split("batch_positions(current_frame_name, action_key)", 1)[1].split("# Destructive bulk", 1)[0]
    silent = sweep.split('if positions.is_empty() and sweep_kind != "":', 1)[1].split("if positions.is_empty():", 1)[0]
    assert "_toast_player" not in silent and "already done" in silent


def test_noop_logs_detail_not_toast():
    u = src("UI/Core/QuantumInstrumentInput.gd")
    log = _fn(u, "func _log_action_result(")
    assert 'result.get("noop", false)' in log and "result.get(\"detail\"" in log


def test_shift_verbs_act_on_the_selection_not_the_field():
    """#108: Shift+F/R/Q act on the marked (or tapped) plot; only with nothing
    selected does Mass Attend fall back to the current biome's fog."""
    u = src("UI/Core/QuantumInstrumentInput.gd")
    sel = _fn(u, "func _selection_here(")
    assert "_tap_armed_pos" in sel and "checked_plots" in sel
    shift = _fn(u, "func _perform_shift_key_action(")
    assert "batch_positions(current_frame_name, action_key)" in shift
    # the whole-biome fallback (the entry's shift_sweep) sits behind the empty-selection check
    mass = _fn(u, "func batch_positions(")
    assert "shift_sweep" in mass
    assert mass.index("_selection_here()") < mass.index("_sweep_positions(")
