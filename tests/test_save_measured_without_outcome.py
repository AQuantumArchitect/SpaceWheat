"""A bound plot saved with measurement MEMORY must not load as a corrupt terminal.

Overnight wave 4 (2026-11-09): a plot with a live register, a banked strike and an
earlier collapse's ghost was saved as `has_been_measured: true` with no
`measured_outcome`; load called mark_measured(""), so every Q/R on it answered
"INVALID: measured but no outcome recorded" (a soft-lock).

One attention state (instrument rework, stage 1a) retires the whole class: there is
no measured terminal, no measurement memory and no mark_measured. A plot is attended
(a probe is bound, with its bank) or it is not. A version 11 save that still carries
the legacy keys loads as attended; its measured snapshot becomes a one-entry bank
(tests/test_save_fixtures_v11.py asserts both fixtures through the real loader).
"""
from conftest import read_source

SER = "Core/GameState/GameStateSerializer.gd"


def test_load_turns_a_legacy_measured_outcome_into_a_one_entry_bank() -> None:
    src = read_source(SER)
    assert "ProbeActions.legacy_measured_bank_entry(" in src
    assert 'plot_data.get("measured_outcome", "")' in src
    assert "mark_measured" not in src and "remember_measurement" not in src


def test_save_writes_the_bank_and_no_measurement_or_attention_keys() -> None:
    src = read_source(SER)
    assert 'plot_data["strikes"] = plot.terminal.strikes.duplicate(true)' in src
    for gone in ('plot_data["lit"]', 'plot_data["measured_outcome"]', 'plot_data["measured_probability"]',
                 'plot_data["memory_outcome"]', '"has_been_measured": has_measurement'):
        assert gone not in src, gone


def test_terminal_holds_no_measured_state() -> None:
    src = read_source("Core/GameMechanics/Terminal.gd")
    for gone in ("is_measured", "measured_outcome", "measured_probability", "mark_measured",
                 "release_register", "var lit", "func darken", "func light"):
        assert gone not in src, gone
    # The validator stays strict about what an attended terminal must carry.
    assert 'return "INVALID: bound but no emojis set"' in src
