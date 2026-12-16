"""VerbGrammar is the one table for QERF / MULTI / Reap.

MULTI (or Shift) swaps the dock to batch verbs. Reap is the season
chord (Ctrl+Shift+F), not a QERF shift. Toasts, chips, unlock
keys, and tests read this file.
"""
import json
import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def src(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_verb_grammar_is_the_qerf_table() -> None:
    g = src("UI/Core/VerbGrammar.gd")
    # The chord is spelled from the hat table, never written down: no REAP_CHORD
    # string, no single-chord test (is_reap_chord), no per-verb toast table.
    assert "func reap_chord" in g and 'REAP_CHORD :=' not in g
    assert "is_reap_chord" not in g and "MASS_ATTEND_TOAST" not in g
    assert "func project_chip" in g
    assert "func is_multi_live" in g
    assert "func is_ctrl_live" in g and "func live_chord" in g


def test_ace_q_shift_is_mass_gather_not_reap() -> None:
    tools = src("Core/GameState/ToolConfig.gd")
    ace = tools.split("FRAME_ACE: {")[1].split("FRAME_OPERATOR:")[0]
    q_chip = ace.split('"Q":')[1].split('"E":')[0]
    r_chip = ace.split('"R":')[1].split('"F":')[0]
    f_chip = ace.split('"F":')[1]
    assert '"shift_action": "pop"' in q_chip
    assert '"shift_label": "Mass Gather"' in q_chip
    assert '"shift_action": "reap"' not in q_chip
    assert '"shift_action": "measure"' in r_chip
    assert '"shift_label": "Mass Strike"' in r_chip
    assert '"shift_action": "attend"' in f_chip
    assert '"shift_label": "Mass Attend"' in f_chip
    assert '"ctrl_shift_action": "reap"' in f_chip


def test_multi_click_arms_batch_and_explains_plot_taps() -> None:
    """The MULTI chip arms plot selection and tells the player how to add plots."""
    ctx = src("UI/Managers/UIContextController.gd")
    assert 'Callable(quantum_input, "toggle_multi_select_mode")' in ctx
    qii = src("UI/Core/QuantumInstrumentInput.gd")
    toggle = qii.split("func set_multi_select_mode(", 1)[1].split("\nfunc ", 1)[0]
    assert "multi_select_mode = on" in toggle
    assert "if on and n == 0 and _instrument:" in toggle
    assert "toggle_check(gp)" in toggle
    assert "multi_select_mode_changed.emit(on, n)" in toggle
    assert '_toast_note("MULTI — tap plots to add them. Tap MULTI again to go back.")' in toggle

    tap = qii.split("func handle_bubble_tap(", 1)[1].split("\nfunc ", 1)[0]
    assert "if shift or multi_select_mode:\n\t\ttoggle_check(grid_pos)" in tap
    invoke = qii.split("func invoke_action(", 1)[1].split("\nfunc ", 1)[0]
    assert "_dispatch_action_key(action_key, shift, ctrl)" in invoke
    keyboard = qii.split("func _unhandled_key_input(", 1)[1].split("\nfunc ", 1)[0]
    assert "_dispatch_action_key(key, event.is_shift_pressed()," in keyboard
    shell = src("UI/PlayerShell.gd")
    pointer = shell.split("func _route_action_key(", 1)[1].split("\nfunc ", 1)[0]
    assert pointer.index("shift = shift or instrument_input.multi_select_mode") < pointer.index(
        "instrument_input.invoke_action"
    )


def test_qerf_swaps_instead_of_cramming() -> None:
    row = src("UI/Widgets/ActionPreviewRow.gd")
    apply = row.split("func _apply_button_projection")[1].split("func _adjust_label_for_cost")[0]
    assert "shift_hint" not in apply
    assert "%s)" % "shift" not in apply
    ctx = src("UI/Managers/UIContextController.gd")
    process = ctx.split("func _process(", 1)[1].split("\nfunc ", 1)[0]
    frame = ctx.split("func _build_frame_actions(", 1)[1].split("\nfunc ", 1)[0]
    assert "VerbGrammar.is_multi_live(" in process
    assert ctx.count("VerbGrammar.is_multi_live(") == 1
    assert "VerbGrammar.project_chip(action_info, chord)" in frame
    assert "VerbGrammar.live_chord(" in process or "_chord_live" in process
    assert frame.index("VerbGrammar.project_chip(") < frame.index("_project_action_info(action_info, chip_ctx)")  # cost is annotated inside the projection


def test_shift_and_ctrl_shift_f_have_separate_actions() -> None:
    qii = src("UI/Core/QuantumInstrumentInput.gd")
    dispatch = qii.split("func _dispatch_action_key(", 1)[1].split("\nfunc ", 1)[0]
    assert "match ToolConfig.chord_of(shift, ctrl)" in dispatch
    assert "_perform_ctrl_shift_key_action(key)" in dispatch and "_perform_shift_key_action(key)" in dispatch
    assert "_mass_attend" not in qii
    ctrl = qii.split("func _perform_ctrl_shift_key_action(", 1)[1].split("\nfunc ", 1)[0]
    assert "ToolConfig.chord_verb(" in ctrl and "ToolConfig.CHORD_CTRL_SHIFT" in ctrl
    assert 'event.echo or event.keycode == KEY_SHIFT' in qii


@pytest.mark.xfail(
    strict=True,
    raises=AssertionError,
    reason="The in-game Guide advertises a season button that the action bar never mounts.",
)
def test_reap_is_the_season_button() -> None:
    """The Guide's advertised season button must be available to pointer players."""
    overlay = src("UI/Overlays/ControlsOverlay.gd")
    guide = overlay.split("func _guide_core_loop(", 1)[1].split("\nfunc ", 1)[0]
    if "or the season button" in guide:
        bars = src("UI/Managers/ActionBarManager.gd")
        assert "ReapButton" in bars and "reap_requested.connect(" in bars


def test_unlock_keys_match_the_grammar() -> None:
    """Gate Reap at its lesson and keep the tutorial's walk and spotlight on its chord."""
    prog = src("UI/Core/UIProgression.gd")
    assert "VERB_UNLOCK_STEP" not in prog
    runtime = json.loads(src("Core/Quests/data/campaign_runtime.json"))["verb_unlocks"]
    assert runtime["reap"] == {"step": 5}
    assert runtime["hadamard"] == {"step": 3}
    assert runtime["build_gate"] == {"step": 4}
    qii = src("UI/Core/QuantumInstrumentInput.gd")
    reap = qii.split("func _perform_ctrl_shift_key_action(", 1)[1].split("\nfunc ", 1)[0]
    assert reap.index("is_verb_active(") < reap.index("_run_action(")
    config = src("Core/Quests/data/tutorial_arc.json")
    lessons = [lesson["tutorial_teaches"] for lesson in json.loads(config)["steps"]]
    assert lessons[3:6] == ["superposition", "entanglement", "reap_season"]
    guide = src("Core/Campaign/Guide.gd")
    season = guide.split("static func _reap(", 1)[1].split("\nstatic func ", 1)[0]
    assert 'parts.append(["Reap the season", "ctrl+shift+F"])' in season
    assert 'return _chord(parts, q, "reap")' in season
    verb = prog.split("static func _verb_line(", 1)[1].split("\nstatic func ", 1)[0]
    assert 'if step == 5:\n\t\treturn "▸ %s %s" % [VerbGrammar.reap_chord(), ask]' in verb
    target = prog.split("static func objective_target(", 1)[1].split("\nstatic func ", 1)[0]
    assert 'if step == 5:\n\t\t\treturn {"key": _verb_key_of("reap", ToolConfig.CHORD_CTRL_SHIFT), "hat": _hat_key_carrying("reap")' in target


def test_player_copy_uses_attend_for_the_plot_verb() -> None:
    quoted = re.compile(r'"(?:[^"\\]|\\.)*"')
    old_verb = r"(?:un)?explor(?:e[ds]?|ing|ation)"
    old_plot_copy = re.compile(
        rf"^explore$|^explore\s+(?:blocked|failed)\b|\b(?:mass|multi)[- ]{old_verb}\b"
        rf"|\b{old_verb}\s+(?:(?:a|the|each|every|any|all|one|this|selected|sleeping|whole)\s+)*"
        r"(?:plots?|qubits?|bubbles?|registers?|field|it|first)\b"
        rf"|(?:\b(?:ace|f|shift\+f)|\[f\])\W+(?:to\s+)?{old_verb}\b"
        rf"|\bto {old_verb}(?=$|\s*[—.!?,])",
        re.IGNORECASE,
    )
    hits = []
    for directory in ("Core", "UI"):
        for path in sorted((ROOT / directory).rglob("*")):
            if path.suffix not in {".gd", ".json", ".tscn", ".tres"}:
                continue
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if line.lstrip().startswith("#"):
                    continue
                for string in quoted.findall(line):
                    if old_plot_copy.search(string[1:-1]):
                        hits.append(f"{path.relative_to(ROOT)}:{number}: {string}")
    assert not hits, "\n".join(hits)
