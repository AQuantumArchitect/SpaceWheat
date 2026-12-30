"""Source contracts for the Strike bank, Gather routing, and Bell feedback."""

import re

from conftest import read_source

PROBE = "Core/Actions/ProbeActions.gd"
TERM = "Core/GameMechanics/Terminal.gd"
VAL = "UI/Core/ActionValidator.gd"
INPUT = "UI/Core/QuantumInstrumentInput.gd"
INST = "Core/Instrumentation/QuantumInstrument.gd"
GATES = "Core/Instrumentation/Handlers/GateActionHandler.gd"
FIELD = "Core/Visualization/QuantumField3D.gd"


def body(path: str, name: str) -> str:
    source = read_source(path)
    function = re.search(rf"^(?:static )?func {name}\(", source, re.MULTILINE)
    assert function is not None, f"{name}() is missing from {path}"
    return re.split(r"\n(?:static )?func ", source[function.end():], maxsplit=1)[0]


def test_gather_pays_a_bank_and_lets_an_empty_attended_plot_go() -> None:
    prep = body(PROBE, "_prepare_pop_result")
    assert re.search(r"if terminal\.has_banked\(\):\s+return _pay_bank\(", prep)
    # An attended plot with an empty bank succeeds, charges nothing and is released.
    assert '"empty_bank": true' in prep
    assert "_preflight_cost" not in prep and "_commit_cost" not in prep
    assert "return not strikes.is_empty()" in body(TERM, "has_banked")
    assert "return is_bound" in body(TERM, "can_pop")
    assert re.search(
        r"if terminal and terminal\.can_pop\(\):\s+return true\s+return false",
        body(VAL, "_can_execute_pop"),
    )


def test_gather_does_not_collapse_or_blank() -> None:
    # Gather releases the probe: it is never left bound, except the one the chart holds
    # (its bank is paid, it stays on, only Cull lets it go).
    pop = body(PROBE, "action_pop")
    for gather_step in (pop, body(PROBE, "_prepare_pop_result"), body(PROBE, "_pay_bank")):
        for call in ("action_measure(", "_project_register(", "_drain_register("):
            assert call not in gather_step
    assert "terminal_pool.release_terminal(terminal)" in pop
    assert 'harvest_result["released"] = true' in pop
    # The one place a gather keeps the probe is the held one, ahead of the release.
    assert pop.count('["released"] = false') == 1
    held = pop[:pop.index('["released"] = false')]
    assert "if bool(terminal.held_by_chart):" in held
    assert pop.index('["released"] = false') < pop.index("terminal_pool.release_terminal(terminal)")
    assert "terminal.lit" not in pop
    assert "\n\t\t_reattach_terminal_to_plot(terminal)" in body(INST, "action_pop")


def test_gather_cashes_focused_plot_only() -> None:
    dispatch = body(INPUT, "_dispatch_action_key")
    assert re.search(r"CHORD_SHIFT:\s+_perform_shift_key_action\(key\)\s+_:", dispatch)
    targets = body(INPUT, "_get_selected_positions")
    assert "positions.append(_get_grid_position())" in targets
    assert "checked_plots" not in targets
    normal_action = body(INPUT, "_perform_action")
    assert "farm, _get_selected_positions(), _get_grid_position()" in normal_action
    assert "_run_shift_batch(" not in normal_action
    assert re.search(
        r'"pop", "reap":\s+return _can_execute_pop\(farm, selected_plots\)',
        body(VAL, "can_execute_action_name"),
    )
    validator = body(VAL, "_can_execute_pop")
    assert "for pos in selected_plots:" in validator
    assert "grid.get_plot(pos)" in validator

    execute = body(INPUT, "_execute_action")
    assert "var grid_pos = _get_grid_position()" in execute
    assert re.search(
        r'^\t\t"pop":\n\t\t\tresult = _instrument\.action_pop\(grid_pos\)\n(?=\t\t\S)',
        execute,
        re.MULTILINE,
    )
    instrument_pop = body(INST, "action_pop")
    assert "var terminal = _resolve_terminal_for_harvest(grid_pos)" in instrument_pop
    assert "ProbeActions.action_pop(terminal, terminal_pool, economy, farm)" in instrument_pop
    resolve = body(INST, "_resolve_terminal_for_harvest")
    assert "farm.grid.get_plot(grid_pos)" in resolve
    assert "return plot.terminal" in resolve
    assert "return _pay_bank(terminal, economy, farm)" in body(PROBE, "_prepare_pop_result")
    pay = body(PROBE, "_pay_bank")
    assert "terminal.banked_totals()" in pay
    assert 'economy.add_resource(str(e), int(totals[e]), "pop")' in pay


def test_strike_banks_the_outcome_and_leaves_the_plot_attended() -> None:
    measure = body(PROBE, "action_measure")
    assert "terminal.bank_strike(outcome, amount, recorded_probability)" in measure
    assert "darken" not in measure and "release_" not in measure
    bank = body(TERM, "bank_strike")
    assert 'strikes.append({"resource": resource, "amount": amount, "probability": probability})' in bank
    assert "is_bound =" not in bank
    assert "strikes.clear()" not in bank


def test_strike_again_needs_no_second_attend() -> None:
    # An attended plot can be struck again at once: there is no dark state to light.
    attend = body(PROBE, "action_attend")
    assert ".light()" not in attend and "\"relit\"" not in attend
    assert re.search(r'return _noop\("already_bound",', attend)
    assert "return is_bound" in body(TERM, "can_measure")
    totals = body(TERM, "banked_totals")
    assert "for s in strikes:" in totals
    assert '+ int(s.get("amount", 0))' in totals


def test_operator_bell_leaves_a_visible_mark() -> None:
    """Attended Bell partners can show their correlation in the B microscope."""
    assert '"bell": Callable(GateActionHandler, "create_bell_pair")' in read_source(INST)
    bell = body(GATES, "create_bell_pair")
    assert '_apply_single_qubit_gate(farm, pos_a, "H")' in bell
    assert '_apply_two_qubit_gate(farm, pos_a, pos_b, "CNOT")' in bell
    assert "_refresh_viz_for_positions(positions)" in body(INST, "gate_inject")
    segments = body(FIELD, "_recompute_mi_segs")
    assert "vc.get_mutual_information(_bubbles[i].reg, _bubbles[j].reg)" in segments
    assert "segs.append(" in segments
    edges = body(FIELD, "_update_edges")
    assert "_recompute_mi_segs(vc) if show_inspection_layers" in edges
    assert "_draw_segs(_edges.mesh, _mi_segs)" in edges
