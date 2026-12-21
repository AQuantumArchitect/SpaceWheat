"""The two owner rulings from #229's day-1 decision list, pinned in source.

Both were open design questions the codebase had answered by accident, in
different places, differently. These are source-shape assertions rather than
live-run ones: the point is that the RULE has exactly one home and no second
copy drifts back in, which is the failure mode both of these already had once.

Ruling (a) — HARD RULE: the identity biome cannot be culled.
Ruling (b) — a skipped Act-0 tutorial step retires at act >= 2.
"""
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent

FARM = ROOT / "Core/Farm.gd"
TREE = ROOT / "Core/Instrumentation/WorldTree.gd"
QUEST = ROOT / "Core/Quests/Quest.gd"
QM = ROOT / "Core/Quests/QuestManager.gd"
PIPELINE = ROOT / "Core/Quests/QuestPipeline.gd"
QII = ROOT / "UI/Core/QuantumInstrumentInput.gd"


def src(p: Path) -> str:
    return p.read_text(encoding="utf-8")


# ── Ruling (a): you cannot cull your own home ───────────────────────────────

def test_identity_biome_has_one_accessor() -> None:
    farm = src(FARM)
    assert "func identity_biome_name() -> String:" in farm, (
        "Farm.identity_biome_name() is the single authority for 'where did this run begin'. "
        "Without it every guard re-derives home differently, which is how the old "
        "faction-proxy guard ended up a no-op in new_game_easy."
    )
    # Derived from the world tree's root: no GameState field, no scenario read, no save_version bump.
    body = farm.split("func identity_biome_name() -> String:")[1].split("\nfunc ")[0]
    assert "world_tree.root_name()" in body, "identity is the root of the world tree"
    assert "SaveStore.load_scenario(" not in farm


def test_cull_gate_refuses_the_identity_biome() -> None:
    farm = src(FARM)
    can = farm.split("func can_remove_biome()")[1].split("\nfunc ")[0]
    assert "_cull_gate_for(" in can, (
        "can_remove_biome must consult the identity rule through _cull_gate_for. "
        "It is the ONE gate both the keyboard and mouse paths reach "
        "(ActionValidator pre-press) and that remove_biome re-checks."
    )
    gate = farm.split("func _cull_gate_for(")[1].split("\nfunc ")[0]
    assert "identity_biome_name()" in gate, "the identity rule lives in _cull_gate_for"
    assert "cannot cull your own home" in gate, "the refusal must say why, in player words"
    assert 'biome_name == "Woodlot"' in gate, "Woodlot is mill-protected timber country"
    assert "never cull Woodlot" in gate
    assert "named_cull_target" not in farm, "the picker is retired with the slot row"


def test_seed_places_are_declared_once() -> None:
    tree = src(TREE)
    assert "func is_seed(" in tree, "the seed places have one predicate, on the tree"
    seed = tree.split("func is_seed(")[1].split("\nfunc ")[0]
    assert 'door_beats(node_id) == ["boot"]' in seed and "price(node_id).is_empty()" in seed
    assert '"StarterForest", "Village"' not in tree, "no second list of the seed pair"
    farm = src(FARM)
    assert "world_tree.is_seed(" in farm.split("func _cull_gate_for(")[1].split("\nfunc ")[0]
    assert "SEED_BIOMES" not in farm


def test_nothing_irreversible_happens_before_the_gate_agrees() -> None:
    """The ordering bug: liquidation used to run BEFORE the veto, so a refused cull
    still banked the payout and released the biome's terminals. Now the gate is read
    first, you step out of the place second, and only then is it closed."""
    body = src(FARM).split("func remove_biome()")[1].split("\nfunc ")[0]
    gate_at = body.find("can_remove_biome()")
    step_out_at = body.find("stand_in(")
    close_at = body.find("close_inside(")
    assert gate_at != -1 and step_out_at != -1 and close_at != -1, "remove_biome shape changed"
    assert gate_at < step_out_at < close_at, (
        "the gate must be consulted BEFORE you step out, and you step out BEFORE the place is closed"
    )
    close = src(FARM).split("func close_inside(")[1].split("\nfunc ")[0]
    assert "_liquidate_biome_resources(" in close or "_unbuild_biome(" in close


def test_cull_refusal_quotes_the_real_reason() -> None:
    """A rule refusal that says 'nothing valid to act on here' reads as 'no guard
    exists' — which is how a tester files the hard rule as missing."""
    qii = src(QII)
    assert '"remove_biome":' in qii, "remove_biome needs its own block-reason arm"
    arm = qii.split('"remove_biome":')[1].split('"inject_icon"')[0]
    assert "can_remove_biome()" in arm, (
        "the toast must quote Farm's own gate message, not the generic fallback"
    )


# ── Ruling (b): Act-0 tutorial steps retire at act >= 2 ─────────────────────

def test_retire_is_a_general_quest_field_not_a_tutorial_branch() -> None:
    quest = src(QUEST)
    assert '"retire_predicates"' in quest, (
        "retirement belongs on the canonical quest schema so any source can declare it"
    )


def test_no_second_retire_spelling_survives() -> None:
    """`expires` was declared in three places and read in none. Leaving a dead
    retire flag beside a live one is the duplicate-authority trap."""
    for path in (QUEST, PIPELINE):
        assert '"expires"' not in src(path), (
            f"{path.name} still declares a dead `expires` flag alongside retire_predicates"
        )


def test_act_predicate_is_registered_and_uses_the_act_authority() -> None:
    qm = src(QM)
    assert '"act_at_least"' in qm, "act_at_least must be a registered predicate type"
    assert "FLAG_PREDICATE_TYPES" in qm
    types_block = qm.split("const FLAG_PREDICATE_TYPES := [")[1].split("]")[0]
    assert "act_at_least" in types_block, (
        "act_at_least must be in FLAG_PREDICATE_TYPES or it is never routed"
    )
    assert "StoryAtlas.current_act(" in qm, (
        "the act must come from StoryAtlas.current_act — the contiguous-prefix authority — "
        "not a fresh reading of story_flags_fired"
    )


def test_retirement_is_not_a_failure() -> None:
    qm = src(QM)
    assert "func retire_quest(" in qm, "retirement needs its own terminal"
    body = qm.split("func retire_quest(")[1].split("\nfunc ")[0]
    assert "_apply_standing_deltas" not in body, (
        "retiring an outgrown tutorial step must not dock standing — that is fail_quest's "
        "job and outgrowing a step is not a broken promise"
    )
    assert "active_quests.erase(" in body, (
        "it must actually LEAVE active_quests: any TUTORIAL entry there outranks every arc "
        "quest in UIProgression._objective_rank, so merely hiding it in the board would "
        "leave the objective banner hijacked"
    )


def test_sweep_runs_even_without_a_live_biome() -> None:
    """_physics_process returns early when current_biome is null — which is exactly
    the state a freshly-loaded save is in, and exactly when a stale step is back."""
    body = src(QM).split("func _physics_process(")[1].split("\nfunc ")[0]
    sweep_at = body.find("_sweep_retired_quests()")
    guard_at = body.find("if current_biome == null")
    assert sweep_at != -1, "_physics_process must sweep retirements"
    assert guard_at != -1, "the current_biome guard moved — recheck this ordering"
    assert sweep_at < guard_at, (
        "the retire sweep must run ABOVE the current_biome early-return, or retirement "
        "stalls on exactly the fresh-load frames it is needed for"
    )


@pytest.mark.parametrize("act", [2])
def test_the_retire_default_is_resolved_at_evaluation_not_stamped_at_load(act: int) -> None:
    """Originally the default was stamped onto each step in _load_tutorial_arc().
    That reached only quests BUILT by the loader — a quest restored from a save
    written before the rule existed carried an empty retire_predicates and could
    never retire. Since any TUTORIAL entry outranks every arc quest in
    _objective_rank, one stale Act-0 step hijacked the objective banner for the
    rest of that save's life. A literalist dropped at the Act-4 fork found the
    banner still steering it to the tutorial's biome, not the campaign's choice."""
    qm = src(QM)
    assert f"const TUTORIAL_RETIRE_ACT := {act}" in qm, "the act threshold needs one named home"
    resolver = qm.split("func _retire_predicates_for(")[1].split("\nfunc ")[0]
    assert "TUTORIAL_RETIRE_ACT" in resolver, (
        "the default must be applied where retirement is DECIDED, so it reaches "
        "restored saves as well as freshly-loaded arcs"
    )
    assert "authored" in resolver, "a step that authors its own predicates keeps them"
    loader = qm.split("func _load_tutorial_arc()")[1].split("\nfunc ")[0]
    assert "retire_predicates" not in loader, (
        "the loader must NOT also stamp a copy — two authorities for one rule is "
        "how the restored-save hole opened in the first place"
    )
