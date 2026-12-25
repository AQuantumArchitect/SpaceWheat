"""The game teaches by having the player do the thing, not by doing it for them.

Playtest 2026-10-23:
  * the Millwright lesson is the whole board loop: take a contract on the Market
    (one is guaranteed) and deliver it; the lesson signs and pays itself
  * story beats with an objective are never claimed on Accept
  * the forest lesson attends the whole field first (Shift+F), then the
    Druid and the Operator act on what the player can see
  * F attends, R strikes as often as you like (each strike banks its
    harvest on the plot), Q gathers the bank and returns the plot to fog
  * Reap is a held Shift+Q on the Captain; Shift+F is mass attend
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def src(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _steps() -> list:
    d = json.loads(src("Core/Quests/data/tutorial_arc.json"))
    return d.get("steps", d) if isinstance(d, dict) else d


def test_contracts_lesson_pays_itself_and_guarantees_its_contract():
    step = next(s for s in _steps() if s.get("tutorial_teaches") == "contracts")
    assert not [s for s in _steps() if "signed" in s], "no lesson is signed by hand"
    assert step["biome"] == "Village", "the lesson's place is its arc's place"
    lo = step["lesson_offer"]
    assert lo["faction"] == "Millwright's Union" and lo["give"] == {"🌾": 2}
    assert step["state_predicates"][0]["type"] == "contracts_kept_gte"
    board = src("UI/Overlays/QuestBoard.gd")
    assert "_lesson_offers(bname)" in board.split("func _supply_offers")[1].split("\nfunc ")[0]
    guide = src("Core/Campaign/Guide.gd")
    deliver = guide.split("static func _deliver_to(")[1].split("\nstatic func ")[0]
    assert "lesson_offer" in deliver and "home_override" in deliver


def test_beats_with_an_objective_are_not_claimed_on_accept():
    hs = src("Core/Quests/QuestManager.gd").split("func _handshake_auto_claims(")[1].split("\nfunc ")[0]
    assert "story_flags_fired.has(src_flag)" not in hs
    assert "preds.is_empty()" in hs


def test_forest_lessons_survey_the_field_first():
    walks = json.loads(src("Core/Campaign/campaign.json"))["guide"]["walks"]
    # Wayfinding teaches mass strike/gather (not Shift+F); superposing one
    # attended qubit does not survey, and the pair gate still opens the field first.
    assert "mass_strike" in walks["lesson:wayfinding"]
    assert "mass_gather" in walks["lesson:wayfinding"]
    assert "survey" not in walks["lesson:wayfinding"]
    w = walks["lesson:superposition"]
    assert "survey" not in w
    assert w.index("go:StarterForest") < w.index("reveal") < w.index("hat:druid") < w.index("plot_verb:E")
    w = walks["lesson:entanglement"]
    assert w.index("survey") < next(i for i, s in enumerate(w) if s.startswith("hat:"))
    guide = src("Core/Campaign/Guide.gd")
    assert '"shift+" + _verb("attend")' in guide.split("static func _survey(")[1].split("\nstatic func ")[0]


def test_strike_banks_and_gather_pays_the_bank():
    term = src("Core/GameMechanics/Terminal.gd")
    assert "func bank_strike(" in term
    assert "return is_bound" in term.split("func can_pop()")[1].split("\nfunc ")[0]
    probe = src("Core/Actions/ProbeActions.gd")
    measure = probe.split("static func action_measure(")[1].split("\nstatic func ")[0]
    assert "terminal.bank_strike(" in measure
    assert "_finalize_measurement_terminal(" not in measure, "a strike keeps the probe on the plot"
    pop = probe.split("static func _prepare_pop_result(")[1].split("\nstatic func ")[0]
    assert "_pay_bank(" in pop


def test_reap_is_a_held_shift_q_and_shift_f_is_mass_attend():
    # The chord is spelled from the hat table, not stored as a string.
    assert "func reap_chord" in src("UI/Core/VerbGrammar.gd")
    qii = src("UI/Core/QuantumInstrumentInput.gd")
    assert "CHORD_SHIFT:" in qii and "CHORD_CTRL_SHIFT" not in qii and "_mass_attend" not in qii
    assert '"hold+shift+" + ToolConfig.verb_key(_carrier("reap"), "reap"' in src("Core/Campaign/Guide.gd")


def test_reap_is_blocked_while_a_market_commitment_is_open():
    qi = src("Core/Instrumentation/QuantumInstrument.gd")
    body = qi.split("func action_reap()")[1].split("\nfunc ")[0]
    # The gate sits before the reap is dispatched, so key and season button share it.
    assert body.index("_open_market_commitments()") < body.index("ProbeActions.action_reap")
    assert '"commitments_outstanding"' in body and "Deals" in body
    # It reads market holds only: Charge lessons never block.
    helper = qi.split("func _open_market_commitments()")[1].split("\nfunc ")[0]
    assert "commitment_quests()" in helper and "charge_quests" not in helper
    qm = src("Core/Quests/QuestManager.gd")
    assert "func is_market_hold(q: Dictionary) -> bool:\n\treturn not is_charge_hold(q)" in qm


def test_free_probe_never_gathers_the_plots_the_step_needs():
    guide = src("Core/Campaign/Guide.gd")
    ft = guide.split("static func _free_terminal(")[1].split("\nstatic func ")[0]
    assert "protect.has(tcol)" in ft


def test_campaign_planting_uses_live_biome_signatures():
    import shutil
    import subprocess

    import pytest

    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/quest_planting_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, timeout=90,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0 and "0 failed" in output and "SCRIPT ERROR" not in output, output
