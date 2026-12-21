"""Save-format freeze ratchet (beta launch, 2026-07-09; floor added 2026-07-10).

Schema changes require a save version bump and migration for every version
at or above the compatibility floor. The owner approved retiring v9 and
earlier for the plot action key rename in v10, and v10 for the deals operator
shape in v11 (a clean break: a v10 save is refused through the old-save path). Both save loaders must check
the floor before loading a resource, and the serializer guards direct calls.

When changing the schema, register the new version's field list below.
"""

import re
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[1]
GAME_STATE = PROJECT_ROOT / "Core" / "GameState" / "GameState.gd"
SAVE_STORE = PROJECT_ROOT / "Core" / "GameState" / "SaveStore.gd"
SERIALIZER = PROJECT_ROOT / "Core" / "GameState" / "GameStateSerializer.gd"

# The oldest format this release accepts.
COMPATIBILITY_FLOOR = 11

# version → exact set of @export fields that shipped under that version.
# Only the CURRENT version needs to be exhaustively right; older entries are
# historical record.
FROZEN_SCHEMAS = {
    4: {
        "scenario_id", "save_timestamp", "game_time", "quantum_time_scale",
        "observation_stride", "save_version", "advanced_mode_enabled",
        "grid_width", "grid_height",
        "all_emoji_credits", "tributes_paid", "tributes_failed",
        "known_icons", "active_icon_slots", "known_emojis",
        "atom_map_snapshot", "atom_map_snapshot_source", "atom_map_snapshot_time",
        "policy_state", "policy_graph_path", "policy_graph_jsonl",
        "balance_profile_id", "balance_workbench_config",
        "farm_variable_graph_path", "farm_variable_graph_jsonl",
        "economy_variables", "reap_count",
        "faction_density", "bridges",
        "story_flags_fired", "story_log",
        "faction_standings", "player_alignment", "player_faction_name",
        "unlocked_biomes", "unexplored_biome_pool", "active_biome_name",
        "selected_plot_positions", "revealed_plots",
        "quest_pages", "quest_board_current_page",
        "plots",
        "biotic_activation", "chaos_activation", "imperium_activation",
        "active_contracts",
        "biome_states", "plot_biome_assignments",
    },
    # v5 (2026-07-14): + witness_state — the Witness belief field (Core/Witness).
    # Additive. Migration from v4 = the empty dict → the field cold-boots
    # maximally mixed (GameStateSerializer.apply_state_to_farm passes {} to
    # WitnessOrgan.load_save_dict; blank beliefs are a valid state).
    5: {
        "scenario_id", "save_timestamp", "game_time", "quantum_time_scale",
        "observation_stride", "save_version", "advanced_mode_enabled",
        "grid_width", "grid_height",
        "all_emoji_credits", "tributes_paid", "tributes_failed",
        "known_icons", "active_icon_slots", "known_emojis",
        "atom_map_snapshot", "atom_map_snapshot_source", "atom_map_snapshot_time",
        "policy_state", "policy_graph_path", "policy_graph_jsonl",
        "balance_profile_id", "balance_workbench_config",
        "farm_variable_graph_path", "farm_variable_graph_jsonl",
        "economy_variables", "reap_count",
        "faction_density", "bridges",
        "story_flags_fired", "story_log",
        "faction_standings", "player_alignment", "player_faction_name",
        "unlocked_biomes", "unexplored_biome_pool", "active_biome_name",
        "selected_plot_positions", "revealed_plots",
        "quest_pages", "quest_board_current_page",
        "plots",
        "biotic_activation", "chaos_activation", "imperium_activation",
        "active_contracts",
        "biome_states", "plot_biome_assignments",
        "witness_state",
    },
    # v6 (2026-07-16): + quest_state — the quest ledger (QuestManager.to_save_
    # dict: active/completed/failed/next_quest_id). Additive. Migration from
    # v4/v5 = the empty dict → QuestManager.restore_from_save_dict no-ops and
    # the board regenerates from persisted truth, exactly what pre-v6 loads
    # always did (GameStateSerializer.apply_state_to_farm handles ==4/==5
    # explicitly).
    6: {
        "scenario_id", "save_timestamp", "game_time", "quantum_time_scale",
        "observation_stride", "save_version", "advanced_mode_enabled",
        "grid_width", "grid_height",
        "all_emoji_credits", "tributes_paid", "tributes_failed",
        "known_icons", "active_icon_slots", "known_emojis",
        "atom_map_snapshot", "atom_map_snapshot_source", "atom_map_snapshot_time",
        "policy_state", "policy_graph_path", "policy_graph_jsonl",
        "balance_profile_id", "balance_workbench_config",
        "farm_variable_graph_path", "farm_variable_graph_jsonl",
        "economy_variables", "reap_count",
        "faction_density", "bridges",
        "story_flags_fired", "story_log",
        "faction_standings", "player_alignment", "player_faction_name",
        "unlocked_biomes", "unexplored_biome_pool", "active_biome_name",
        "selected_plot_positions", "revealed_plots",
        "quest_pages", "quest_board_current_page",
        "plots",
        "biotic_activation", "chaos_activation", "imperium_activation",
        "active_contracts",
        "biome_states", "plot_biome_assignments",
        "witness_state",
        "quest_state",
    },
    # v7 (2026-08-04): + incorporated_icons — the DELIBERATE ripening-
    # incorporation ledger (QuantumInstrument.action_incorporate success path
    # only; Icon-hat R). Now gates the Chart (Farm.chart) — kept separate from known_icons because mere icon
    # injection already auto-discovers into known_icons, which would make a
    # known_icons-keyed gate vacuously true. Additive. Migration from
    # v4/v5/v6 is NOT the empty array (that would re-lock fractal worlds
    # already legitimately reached) — GameStateSerializer.apply_state_to_farm
    # scans biome_states for already-materialized FX_* synthetic biomes and
    # seeds the ledger from each one's register-0 axis instead.
    7: {
        "scenario_id", "save_timestamp", "game_time", "quantum_time_scale",
        "observation_stride", "save_version", "advanced_mode_enabled",
        "grid_width", "grid_height",
        "all_emoji_credits", "tributes_paid", "tributes_failed",
        "known_icons", "active_icon_slots", "known_emojis",
        "atom_map_snapshot", "atom_map_snapshot_source", "atom_map_snapshot_time",
        "policy_state", "policy_graph_path", "policy_graph_jsonl",
        "balance_profile_id", "balance_workbench_config",
        "farm_variable_graph_path", "farm_variable_graph_jsonl",
        "economy_variables", "reap_count",
        "faction_density", "bridges",
        "story_flags_fired", "story_log",
        "faction_standings", "player_alignment", "player_faction_name",
        "unlocked_biomes", "unexplored_biome_pool", "active_biome_name",
        "selected_plot_positions", "revealed_plots",
        "quest_pages", "quest_board_current_page",
        "plots",
        "biotic_activation", "chaos_activation", "imperium_activation",
        "active_contracts",
        "biome_states", "plot_biome_assignments",
        "witness_state",
        "quest_state",
        "incorporated_icons",
    },
    # v8 (2026-11-13): + market_state — the market's locks (MarketLattice.
    # to_save_dict: each locked offer with its frozen quote, its board row and
    # its seconds left). Additive. Migration from v4–v7 = the empty dict → no
    # locks (GameStateSerializer.apply_state_to_farm handles ==4..==7
    # explicitly); unheld offers were never saved and requote from ρ.
    8: {
        "scenario_id", "save_timestamp", "game_time", "quantum_time_scale",
        "observation_stride", "save_version", "advanced_mode_enabled",
        "grid_width", "grid_height",
        "all_emoji_credits", "tributes_paid", "tributes_failed",
        "known_icons", "active_icon_slots", "known_emojis",
        "atom_map_snapshot", "atom_map_snapshot_source", "atom_map_snapshot_time",
        "policy_state", "policy_graph_path", "policy_graph_jsonl",
        "balance_profile_id", "balance_workbench_config",
        "farm_variable_graph_path", "farm_variable_graph_jsonl",
        "economy_variables", "reap_count",
        "faction_density", "bridges",
        "story_flags_fired", "story_log",
        "faction_standings", "player_alignment", "player_faction_name",
        "unlocked_biomes", "unexplored_biome_pool", "active_biome_name",
        "selected_plot_positions", "revealed_plots",
        "quest_pages", "quest_board_current_page",
        "plots",
        "biotic_activation", "chaos_activation", "imperium_activation",
        "active_contracts",
        "biome_states", "plot_biome_assignments",
        "witness_state",
        "quest_state",
        "incorporated_icons",
        "market_state",
    },
    # v9 (2026-11-14): + highlight_uses — Q/E/R onboarding highlight use counts.
    # Additive; pre-v9 loads get the empty dict (everything glows until used 3x).
    9: {
        "scenario_id", "save_timestamp", "game_time", "quantum_time_scale",
        "observation_stride", "save_version", "advanced_mode_enabled",
        "grid_width", "grid_height",
        "all_emoji_credits", "tributes_paid", "tributes_failed",
        "known_icons", "active_icon_slots", "known_emojis",
        "atom_map_snapshot", "atom_map_snapshot_source", "atom_map_snapshot_time",
        "policy_state", "policy_graph_path", "policy_graph_jsonl",
        "balance_profile_id", "balance_workbench_config",
        "farm_variable_graph_path", "farm_variable_graph_jsonl",
        "economy_variables", "reap_count",
        "faction_density", "bridges",
        "story_flags_fired", "story_log",
        "faction_standings", "player_alignment", "player_faction_name",
        "unlocked_biomes", "unexplored_biome_pool", "active_biome_name",
        "selected_plot_positions", "revealed_plots",
        "quest_pages", "quest_board_current_page",
        "plots",
        "biotic_activation", "chaos_activation", "imperium_activation",
        "active_contracts",
        "biome_states", "plot_biome_assignments",
        "witness_state",
        "quest_state",
        "incorporated_icons",
        "market_state",
        "highlight_uses",
    },
}
# v10 renamed nested action keys while keeping the v9 exported fields.
FROZEN_SCHEMAS[10] = FROZEN_SCHEMAS[9]
# v11 changed the nested deal shape (ask/pay/pieces_done) and kept the exported fields.
FROZEN_SCHEMAS[11] = FROZEN_SCHEMAS[10]
# v12 (2026-12-20) added world_tree, the world as one tree of graphs: every node, authored
# ones with their `charted` flag, and the path you stand on. The v11 fields stay declared
# (a v11 save still carries them) but a v12 save writes unlocked_biomes,
# unexplored_biome_pool and active_biome_name empty and never reads them. A v11 save loads
# through the explicit `save_version == 11` branch of _restore_worlds (the authored places
# from the campaign, the generated insides recovered from the saved biome states).
FROZEN_SCHEMAS[12] = FROZEN_SCHEMAS[11] | {"world_tree"}


def _declared_version() -> int:
    src = GAME_STATE.read_text(encoding="utf-8")
    m = re.search(r"^const CURRENT_SAVE_VERSION\s*:?=\s*(\d+)", src, re.M)
    assert m, "GameState.gd must declare CURRENT_SAVE_VERSION"
    # The @export declaration must stay 0 (unstamped) — ResourceSaver elides
    # declaration-default values, and an elided save_version line would make
    # every fresh save fail its own compatibility floor.
    d = re.search(r"^@export var save_version:\s*int\s*=\s*(\d+)", src, re.M)
    assert d and int(d.group(1)) == 0, (
        "@export var save_version must declare 0 and be stamped in _init "
        "(see the elision note in GameState.gd)"
    )
    assert re.search(r"save_version\s*=\s*CURRENT_SAVE_VERSION", src), (
        "GameState._init must stamp save_version = CURRENT_SAVE_VERSION"
    )
    return int(m.group(1))


def _declared_floor() -> int:
    src = SAVE_STORE.read_text(encoding="utf-8")
    m = re.search(r"^const MIN_COMPATIBLE_SAVE_VERSION\s*=\s*(\d+)", src, re.M)
    assert m, "SaveStore.gd must declare MIN_COMPATIBLE_SAVE_VERSION"
    return int(m.group(1))


def _exported_fields() -> set:
    src = GAME_STATE.read_text(encoding="utf-8")
    return set(re.findall(r"^@export var (\w+)", src, re.M))


def test_current_version_has_a_frozen_schema() -> None:
    version = _declared_version()
    assert version in FROZEN_SCHEMAS, (
        f"save_version={version} has no entry in FROZEN_SCHEMAS. "
        "Add its field list here so the schema stays ratcheted."
    )


def test_schema_unchanged_without_version_bump() -> None:
    version = _declared_version()
    frozen = FROZEN_SCHEMAS[version]
    live = _exported_fields()
    added = sorted(live - frozen)
    removed = sorted(frozen - live)
    assert not added and not removed, (
        f"GameState schema changed under save_version={version} "
        f"(added={added}, removed={removed}). External beta saves would break "
        "silently. Bump save_version, add a migration branch in "
        "GameStateSerializer.apply_state_to_farm, and refreeze the schema "
        "in FROZEN_SCHEMAS (see module docstring)."
    )


def test_floor_is_the_approved_compatibility_floor() -> None:
    # The deals operator shape explicitly retires v10 and earlier (owner ruling, 11 Dec).
    assert _declared_floor() == COMPATIBILITY_FLOOR, (
        f"MIN_COMPATIBLE_SAVE_VERSION moved off the approved floor ({COMPATIBILITY_FLOOR}). "
        "If this is intentional, players below the new floor lose their "
        "saves: get an explicit owner sign-off and update COMPATIBILITY_FLOOR here."
    )


def test_loads_refuse_below_floor() -> None:
    src = SAVE_STORE.read_text(encoding="utf-8")
    for fn in ("load_state(", "load_state_by_path("):
        body_start = src.find(f"static func {fn}")
        assert body_start >= 0, f"SaveStore.{fn} missing"
        # The compatibility check must appear in the function body before the
        # ResourceLoader call.
        body = src[body_start:body_start + 1600]
        assert "is_save_compatible" in body.split("ResourceLoader")[0], (
            f"SaveStore.{fn} must refuse pre-floor saves BEFORE ResourceLoader "
            "touches them (a pre-beta save half-loads into garbage)."
        )


def test_serializer_accepts_floor_through_current() -> None:
    version = _declared_version()
    floor = _declared_floor()
    src = SERIALIZER.read_text(encoding="utf-8")
    m = re.search(
        r"state\.save_version\s*<\s*SaveStore\.MIN_COMPATIBLE_SAVE_VERSION"
        r"\s+or\s+state\.save_version\s*>\s*GameState\.CURRENT_SAVE_VERSION",
        src,
    )
    assert m, (
        "GameStateSerializer.apply_state_to_farm must keep the explicit "
        "supported-version range guard (MIN_COMPATIBLE_SAVE_VERSION .. "
        "CURRENT_SAVE_VERSION) on state.save_version."
    )
    # Every superseded version from the floor up needs an explicit
    # migration/compat branch.
    for old in range(floor, version):
        assert re.search(rf"state\.save_version\s*==\s*{old}\b", src), (
            f"No explicit handling for legacy save_version=={old} in "
            "GameStateSerializer.apply_state_to_farm."
        )


WORLD_TREE = PROJECT_ROOT / "Core" / "Instrumentation" / "WorldTree.gd"


def test_v12_writes_the_old_world_lists_empty_and_the_tree_whole() -> None:
    src = SERIALIZER.read_text(encoding="utf-8")
    for line in (
        "state.unlocked_biomes.assign([])",
        "state.unexplored_biome_pool.assign([])",
        'state.active_biome_name = ""',
        "state.world_tree = farm.world_tree.to_dict()",
    ):
        assert line in src, f"the v12 save must carry the world only in world_tree: missing {line!r}"
    tree = WORLD_TREE.read_text(encoding="utf-8")
    # to_dict keeps every node's flags, so authored nodes carry `charted`.
    assert '"nodes": saved' in tree and 'saved[id]["register"] = register_of' in tree


def test_the_v11_lists_are_read_only_for_a_pre_v12_save() -> None:
    tree = WORLD_TREE.read_text(encoding="utf-8")
    body = tree[tree.index("static func from_state"):]
    gate = body.index("int(state.save_version) >= 12")
    legacy = body.index("state.unlocked_biomes")
    assert gate < legacy, "from_state must return before the v11 lists unless the save is older than v12"
    assert "return from_campaign(CampaignRuntime.tree_rows())" in body[gate:legacy], (
        "a v12 state with no tree is the campaign's boot rows, never the v11 lists"
    )
