class_name GameState
extends Resource

## Game State - Complete snapshot of game state for save/load
## Refactored for Farm/Biome/Qubit architecture
## All game state must be serializable (no Node references!)
##
## PERSISTED:
##  - Economy: All resource inventories, tribute counts
##  - Plots: Position, type, planted state, measurement state, entanglement
##  - Goals: Progress and completion
##  - Icons: Activation levels
##  - Time: Biome elapsed time + sun/moon phase
##  - Quantum state: Complete biome_state tree (sun qubit, icons, emoji qubits)
##
## NOT PERSISTED (regenerated each load):
##  - Conspiracy network (dynamic)
##  - UI/visual state

## Meta
@export var scenario_id: String = "new_game_easy"
@export var save_timestamp: int = 0  # Unix timestamp
@export var game_time: float = 0.0  # Total playtime
@export var quantum_time_scale: float = 0.5  # Simulation speed multiplier (0.001-16.0) - Half real-time so day/night cycle is ~50s
@export var observation_stride: int = 1  # Observation stride (0=locked, 1=normal, 2+=fast forward)
# max_evolution_dt removed — derived from BiomeCharacteristics continuity sweep, not player state
# v4 = the BETA FLOOR (2026-07-10). "v3" was stamped in April and never bumped
# through the closed-system cutover / register-first / atoms-native migrations,
# so it spans incompatible eras: an April "v3" save half-loads into garbage
# (stale farm_variable_graph poisons the economy, biome ρ deserializes
# degenerate). Pre-v4 saves are refused at load (SaveStore.MIN_COMPATIBLE_
# SAVE_VERSION) — the compatibility promise to players starts at v4, and
# tests/test_save_format_freeze.py ratchets every version from there on.
# v5 = the Witness (2026-07-14): additive witness_state section. Migration
# from v4 is the empty dict → the belief field cold-boots maximally mixed,
# which is a semantically valid state (beliefs are advisory; forgetting is
# legal), so v4 saves load unchanged.
# v6 = the Quest Ledger (2026-07-16): additive quest_state section
# (QuestManager.to_save_dict: active/completed/failed/next_quest_id). Before
# this, ONLY wallet payouts survived a load — accepted commitments and the
# contract history vanished (launch-blocking QA repro). Migration from v4/v5
# is the empty dict → QuestManager.restore_from_save_dict no-ops and the
# board regenerates from persisted truth (tutorial_seen, story_flags_fired,
# known_icons) exactly as pre-v6 loads always did.
# v7 = Fractal Incorporation Ledger (2026-08-04): additive incorporated_icons
# section — the player's DELIBERATE ripening-incorporation ledger (Icon-hat R
# success path only), which now gates fractal descent (FractalWorldService.
# enter_icon). Deliberately separate from known_icons: injection alone
# auto-discovers into known_icons, so a known_icons gate would be vacuously
# true for every fractal world. Migration from v4/v5/v6 is NOT the empty dict
# (that would re-lock worlds already legitimately reached) —
# GameStateSerializer.apply_state_to_farm scans the restored biome_states for
# already-materialized FX_* synthetic biomes and seeds the ledger from their
# register-0 axis instead.
# v8 = Market locks and channels (2026-11-13): additive market_state section
# (MarketLattice.to_save_dict: the offers the player LOCKED, each with its
# frozen quote, its board row and its seconds left; and the Merchant channels
# as contracts — issuer, direction, kind, what was paid). Unheld offers are not
# saved — they requote from the saved ρ. A channel's physics stays in
# biome_states' register infra. Migration from v4–v7 is the empty dict → no
# locks, and each saved channel flag gets a synthesized contract
# (MarketLattice.sync_channels).
# v9 (2026-11-14): + highlight_uses (onboarding Q/E/R highlight retirement
# counts). Additive. Migration from v4–v8 is the empty dict → every action
# glows again until used three times; no data is lost.
# v10: plot action ids and FarmVariableGraph keys use attend.
# v11 (2026-12-11): a deal is one operator |pay><ask| (Core/Quests/Deal.gd). The quest ledger's
# and the market lock's records carry `ask`, `pay` and `pieces_done`; held deals hold one hand
# per undelivered piece. The exported fields are unchanged; the nested shape is not, and a clean
# break was chosen over a migration: a v10 save is refused through the "old save" path.
# v12: save the complete navigation tree and monotonic simulation clock.
# v11 has no session clock. Its FX_ names encode the opening addresses.
const CURRENT_SAVE_VERSION := 12

# Declared default 0 ("unstamped") ON PURPOSE: ResourceSaver omits properties
# equal to the declaration default, so if this declared 4 a fresh save would
# carry NO save_version line and be refused by its own floor. _init stamps
# the real version; stored saves override it on load.
@export var save_version: int = 0
# Keep the potentially large atlas after save_version (SaveStore scans the header).
@export var session_sim_seconds: float = 0.0
@export var fractal_atlas: Dictionary = {}
@export var advanced_mode_enabled: bool = false  # Enables advanced workbench controls in UI/tools

## Grid Dimensions (for variable-sized farms)
@export var grid_width: int = 0
@export var grid_height: int = 0

## The Witness's belief field (Core/Witness) — {spec_hash, clusters{name →
## {packed_rho, dim, roles, ...}}, observes_total, surprise}. Empty dict =
## blank field (any v4 save, or a fresh game).
@export var witness_state: Dictionary = {}

## The quest ledger (v6+): QuestManager.to_save_dict() — {active: {id →
## quest_data}, completed: Array, failed: Array, next_quest_id: int}. Empty
## dict = no ledger carried (any v4/v5 save, or a fresh game) → the restore
## no-ops and the board regenerates from persisted truth.
@export var quest_state: Dictionary = {}

## The market's locks and channels (v8+): MarketLattice.to_save_dict() —
## {locks: [contract dicts with lock_seconds_left and locked_view], channels:
## [flow contract dicts]}. Empty dict = no locks, channels synthesized from the
## register infra (any v4–v7 save, or a fresh game).
@export var market_state: Dictionary = {}

## Economy - Complete emoji credits dictionary (saves ALL resources)
## Format: {"emoji": credits_amount, ...}
@export var all_emoji_credits: Dictionary = {}
@export var tributes_paid: int = 0
@export var tributes_failed: int = 0

## Known Icons - persisted copy of the player's signature (canonical in Farm)
## Each icon is {north: String, south: String}
## These are the actual plantable qubit axes the player has learned
## Starter icon: 🌾/👥 (wheat/people - the farming foundation)
@export var known_icons: Array = [
	{"north": "🌾", "south": "👥"}
]

## The player's DELIBERATE ripening-incorporation ledger (v7+, canonical in
## Farm). Each entry is {north: String, south: String} — written ONLY by
## QuantumInstrument.action_incorporate's success path (Icon-hat R on a
## tracked+ripe plot), never by mere injection/discovery. Gates fractal
## descent (FractalWorldService.enter_icon). Empty array = no ritual
## completed yet (fresh game, or any pre-v7 save with nothing to migrate).
@export var incorporated_icons: Array = []

## Active icon slots — one index into known_icons per identity-biome qubit
## (cap 6). -1 = empty qubit. Defaults to [0] (the starter pair); Farm
## normalize_active_icon_slots() grows this to the home biome's qubit count
## and refuses to clone the same pair across unused qubits.
@export var active_icon_slots: Array = [0]

## DERIVED: known_emojis is computed from known_icons.
## Live code should not write this field directly. Use get_known_emojis() for reads.
@export var known_emojis: Array = []

## IconMap Snapshot (tooling cache; NOT canonical gameplay authority)
## Allows bash/automation to read a compact emoji-weight view without parsing runtime state.
## Structure:
## {
##   "by_emoji": {"🌾": 1.0, "👥": 0.5, ...},
##   "total": float,
##   "steps": int
## }
@export var atom_map_snapshot: Dictionary = {}
@export var atom_map_snapshot_source: String = ""  # "batcher_global" | "derived_from_icons"
@export var atom_map_snapshot_time: int = 0

## Runtime controller policy state (headless/UI automation brain memory)
@export var policy_state: Dictionary = {}
@export var policy_graph_path: String = "res://Core/Config/PolicyGraph/default.jsonl"
@export var policy_graph_jsonl: Array[String] = []

## Balance profile state (shared between headless and UI)
@export var balance_profile_id: String = "default"
@export var balance_workbench_config: Dictionary = {}
@export var farm_variable_graph_path: String = "res://Core/Config/FarmVariableGraph/default.jsonl"  # Optional source path used to seed this state.
@export var farm_variable_graph_jsonl: Array[String] = []  # Canonical tunable parameter graph rows.
# Transient seed only: the runtime source is FarmEconomy (loaded from default.jsonl) and this
# is overwritten by the runtime mirror at serialize time. Derived from the single BalanceConfig
# spec (no re-hardcoded literal) and re-seeded by ensure_balance_workbench_defaults().
@export var economy_variables: Dictionary = BalanceConfig.DEFAULTS.get("economy_variables", {}).duplicate(true)
@export var reap_count: int = 0

## FactionDensityMatrix serialization: {faction_name: float} summing to 1.0.
## Empty dict → farm re-initializes uniform on load.
@export var faction_density: Dictionary = {}

## Majorana bridge bank (BridgeRegister.to_dict): live nonlocal 2×2 registers
## spanning biome pairs + lifetime counters (What Connects). Empty dict → no
## bridges; additive field, older saves load clean.
@export var bridges: Dictionary = {}

## Story flags and narrative log (v3+). story_flags_fired maps flag_id → phrame_index.
## story_log is an ordered Array of fired-flag entries shown in the Z/Y Story tab.
## Both are empty on new saves (no flags fired yet).
@export var story_flags_fired: Dictionary = {}
@export var story_log: Array = []
## Onboarding highlight retirement: action key ("Q"/"E"/"R") -> times used.
## Past 3 the action stops glowing (UI/Core/ObjectiveTargets.gd).
@export var highlight_uses: Dictionary = {}

## Per-faction multi-channel standings (v2). Empty dict → all zero on load.
## Format: {faction_name: {trust, debt, attention, access, legitimacy, entanglement}}
## See Core/Factions/FactionStanding.gd for the channel semantics.
## v1 saves leave this empty; consumers must tolerate absence.
@export var faction_standings: Dictionary = {}

## Player AlignmentGraph serialization (v3). Empty dict → farm re-initializes to
## |+⟩^⊗12 (uniform superposition; player has no preferred axial pole yet).
## Format: AlignmentGraph.to_dict() output ({version, axis_count, weights, kets}).
@export var player_alignment: Dictionary = {}

## Faction the player is currently attached to. Default scenario pins to
## "The Demos"; other scenarios may pin to a different faction; free play
## (no scenario) leaves this as "The Demos" unless the player detaches via
## the Z surface. Empty string = detached (no faction is being mutated by
## player trade).
@export var player_faction_name: String = "The Demos"

## Unlocked Biomes - loaded exactly from save/scenario state.
@export var unlocked_biomes: Array[String] = []

## Pool of unexplored biomes (assigned to active TYUIOP spindle slots dynamically)
## These are available but not yet assigned to keyboard slots
@export var unexplored_biome_pool: Array[String] = ["BioticFlux", "StellarForges", "FungalNetworks", "VolcanicWorlds"]

## Active biome in the observation spindle when save was captured
@export var active_biome_name: String = ""

## Selection State (player's configured multi-select for batch operations)
## Array of Vector2i positions of selected/checked plots
## Allows saving complex selection configurations before executing actions
@export var selected_plot_positions: Array = []  # Array of Vector2i

## Plots the player has focused at least once (cosmetic bubble reveal).
## Array of Vector2i. Absent/empty on pre-reveal saves → serializer pre-reveals all.
@export var revealed_plots: Array = []


static func derive_known_emojis_from_icons(icons: Array) -> Array:
	var emojis: Array = []
	for icon in icons:
		if not (icon is Dictionary):
			continue
		var north = str(icon.get("north", ""))
		var south = str(icon.get("south", ""))
		if north != "" and north not in emojis:
			emojis.append(north)
		if south != "" and south not in emojis:
			emojis.append(south)
	return emojis


## Get known emojis (derived from known_icons).
func get_known_emojis() -> Array:
	return derive_known_emojis_from_icons(known_icons)


## Get the icon containing a given emoji (returns null if not found)
func get_icon_for_emoji(emoji: String) -> Variant:
	for icon in known_icons:
		if icon.get("north", "") == emoji or icon.get("south", "") == emoji:
			return icon
	return null


func get_known_icons() -> Array:
	return known_icons


func _set(property: StringName, value) -> bool:
	if property == "known_icons":
		known_icons = _normalize_known_icons(value)
		return true
	return false


func _get(property: StringName):
	if property == "known_icons":
		return known_icons
	return null


static func _normalize_known_icons(raw) -> Array:
	var out: Array = []
	if raw is Array:
		for icon in raw:
			if not (icon is Dictionary):
				continue
			var north = str(icon.get("north", ""))
			var south = str(icon.get("south", ""))
			if north == "" or south == "" or north == south:
				continue
			out.append({"north": north, "south": south})
	if out.is_empty():
		return [{"north": "🌾", "south": "👥"}]
	return out

## Quest Board - Multi-Page Memory System
@export var quest_pages: Dictionary = {}
# Structure: {
#   0: [slot0_dict, slot1_dict, slot2_dict, slot3_dict],
#   1: [slot0_dict, slot1_dict, slot2_dict, slot3_dict],
#   ...
# }
# Each slot_dict: {quest_id, offered_quest, faction, state}

@export var quest_board_current_page: int = 0

## Plots - Array of serialized plot states (from FarmGrid)
@export var plots: Array[Dictionary] = []
# Each plot dictionary contains:
#   position: Vector2i - Grid coordinates (x, y)
#   type_name: String - plot type ("wheat", "mushroom", etc.)
#   is_planted: bool - Currently has an active crop
#   register_id, biome_name, north_emoji, south_emoji, strikes: an attended plot (a bound probe) and its bank
#       (older v11 saves may also carry lit, has_been_measured, measured_outcome: read as attended / a one-entry bank)
#   theta_frozen: bool - Measurement locked the theta value (stops Hamiltonian drift)
#   entangled_with: Array[Vector2i] - Positions of entangled plots (bidirectional)
#   persistent_gates: Array[Dictionary] - Persistent gate infrastructure (survives harvest)
#       Each gate: {type: String, active: bool, linked_plots: Array[Vector2i]}
#       Types: "bell_phi_plus", "cluster", "measure_trigger"
#
# NOTE: Quantum state details (theta, phi, radius, energy, berry_phase) are NOT persisted.
#       They regenerate when plots are planted from the biome environment.
#       This avoids serialization complexity while maintaining deterministic behavior.

## Icons
@export var biotic_activation: float = 0.0
@export var chaos_activation: float = 0.0
@export var imperium_activation: float = 0.0

## Contracts
@export var active_contracts: Array[Dictionary] = []
# Each contract: {title, description, reward, requirements, faction}

## Phase 2: Multi-Biome Architecture
## Each biome has its own quantum state, independent evolution
@export var biome_states: Dictionary = {}
# Structure: biome_name → biome_state_dict
# {
#   "BioticFlux": {
#     "time_elapsed": float,
#     "quantum_states": [{position, theta, phi, radius, energy, north_emoji, south_emoji}, ...],
#
#     # Phase 5.1: Gate infrastructure (entanglement gates persist across saves)
#     "bell_gates": [[Vector2i, ...], ...],  # Array of position arrays (pairs, triplets, clusters)
#     # Example: [[Vector2i(0,0), Vector2i(1,0)], [Vector2i(2,0), Vector2i(3,0), Vector2i(4,0)]]
#     # First is a pair gate, second is a triplet gate
#
#     # Phase 3: Bath-first mode support
#     "use_bath_mode": bool,  # True if biome uses QuantumBath
#     "bath_state": {  # Only if use_bath_mode=true
#       "emojis": [String, ...],  # Emoji basis
#       "amplitudes": {"emoji": {real: float, imag: float}, ...},
#       "bath_time": float
#     },
#     "active_projections": [  # Only if use_bath_mode=true
#       {"position": Vector2i, "north": String, "south": String},
#       ...
#     ]
#   },
#   "Market": {...},
#   "Forest": {...},
#   "Kitchen": {...}
# }

## Phase 2: Plot-to-Biome Assignments
## Maps each plot position to its assigned biome
@export var plot_biome_assignments: Dictionary = {}
# Structure: String(Vector2i) → biome_name
# Example: "(0, 0)" → "Market", "(2, 0)" → "BioticFlux"

# Between ResourceLoader and apply_state_to_farm, boot needs registry names
# only. Farm initialization also mirrors its default signature into current_state.
# Keep the original values until the farm is ready. Never export this staging data.
var _before_boot: Dictionary = {}


# Resource metadata belongs to this particular checkpoint file. A regular
# capture creates a fresh GameState, so it never inherits the shelf label.
func mark_story_checkpoint(beat_id: String, title: String, sequence: int, point: Dictionary) -> void:
	set_meta("story_checkpoint", {
		"beat_id": beat_id, "display_name": title, "sequence": sequence,
		"point": point.duplicate(true),
	})


func story_checkpoint_info() -> Dictionary:
	var info = get_meta("story_checkpoint", {})
	if not info is Dictionary or str(info.get("beat_id", "")).is_empty():
		return {}
	return {
		"beat_id": str(info.beat_id), "display_name": str(info.get("display_name", info.beat_id)),
		"scenario_id": scenario_id, "sequence": int(info.get("sequence", 0)),
		"sim_time_s": session_sim_seconds, "save_timestamp": save_timestamp,
	}


func prepare_for_boot() -> void:
	_before_boot = {
		"order": unlocked_biomes.duplicate(),
		"active": active_biome_name,
		"known": known_icons.duplicate(true),
		"incorporated": incorporated_icons.duplicate(true),
		"slots": active_icon_slots.duplicate(),
	}
	unlocked_biomes = unlocked_biomes.filter(func(b): return not b.begins_with("FX_"))
	if unlocked_biomes.is_empty():
		for biome_name in biome_states:
			if not str(biome_name).begins_with("FX_"):
				unlocked_biomes.append(str(biome_name))
	if active_biome_name not in unlocked_biomes and not unlocked_biomes.is_empty():
		active_biome_name = unlocked_biomes[0]


func restore_boot_fields() -> void:
	if _before_boot.is_empty():
		return
	unlocked_biomes = _before_boot.order
	active_biome_name = _before_boot.active
	known_icons = _before_boot.known
	incorporated_icons = _before_boot.incorporated
	active_icon_slots = _before_boot.slots
	_before_boot.clear()


func _init():
	save_version = CURRENT_SAVE_VERSION
	save_timestamp = int(Time.get_unix_time_from_system())
	ensure_balance_workbench_defaults()
	ensure_policy_state_defaults()


## Convenience method to create state for a specific grid size
static func create_for_grid(width: int, height: int):
	var resource = Resource.new()
	resource.set_script(load("res://Core/GameState/GameState.gd"))
	var state = resource as GameState
	state.grid_width = width
	state.grid_height = height

	# Reinitialize plots for the given grid size
	state.plots.clear()
	for y in range(height):
		for x in range(width):
			state.plots.append({
				"position": Vector2i(x, y),
				"type_name": "wheat",
				"is_planted": false,
				"theta_frozen": false,
				"entangled_with": [],
				"persistent_gates": [],
				"lindblad_pump_active": false,
				"lindblad_drain_active": false,
				"lindblad_pump_rate": 0.5,
				"lindblad_drain_rate": 0.5
			})

	return state


func get_save_display_name() -> String:
	# Get human-readable save name
	var time = Time.get_datetime_dict_from_unix_time(save_timestamp)
	return "%02d/%02d/%04d %02d:%02d" % [
		time.month, time.day, time.year,
		time.hour, time.minute
	]


const BALANCE_SCHEMA_VERSION: int = 2

func set_balance_config_value(path: Array, value: Variant) -> void:
	if path.is_empty():
		return
	if not (balance_workbench_config is Dictionary):
		balance_workbench_config = {}
	var node := balance_workbench_config
	for i in range(path.size() - 1):
		var key = path[i]
		if typeof(node.get(key)) != TYPE_DICTIONARY:
			node[key] = {}
		node = node[key]
	node[path[-1]] = value


func ensure_balance_workbench_defaults() -> bool:
	var defaults = _default_balance_workbench_config()
	if not (balance_workbench_config is Dictionary):
		balance_workbench_config = {}
	if balance_workbench_config.is_empty():
		balance_workbench_config = defaults
		return true
	var saved_version = int(balance_workbench_config.get("balance_schema_version", 0))
	var migrating = saved_version < BALANCE_SCHEMA_VERSION
	if not balance_workbench_config.has("profile_id"):
		balance_workbench_config["profile_id"] = defaults.get("profile_id", "default")
	if not balance_workbench_config.has("display_name"):
		balance_workbench_config["display_name"] = defaults.get("display_name", "Default Runtime Balance")
	var tuning = balance_workbench_config.get("tuning", {})
	if not (tuning is Dictionary):
		tuning = {}
	for key in defaults.get("tuning", {}).keys():
		if migrating or not tuning.has(key):
			tuning[key] = defaults["tuning"][key]
	balance_workbench_config["tuning"] = tuning
	balance_workbench_config["balance_schema_version"] = BALANCE_SCHEMA_VERSION
	var roi_notes = balance_workbench_config.get("action_roi_notes", {})
	if not (roi_notes is Dictionary):
		roi_notes = {}
	for key in defaults.get("action_roi_notes", {}).keys():
		if not roi_notes.has(key):
			roi_notes[key] = defaults["action_roi_notes"][key]
	balance_workbench_config["action_roi_notes"] = roi_notes
	var quest_notes = balance_workbench_config.get("quest_reward_notes", {})
	if not (quest_notes is Dictionary):
		quest_notes = {}
	for key in defaults.get("quest_reward_notes", {}).keys():
		if not quest_notes.has(key):
			quest_notes[key] = defaults["quest_reward_notes"][key]
	balance_workbench_config["quest_reward_notes"] = quest_notes
	if balance_profile_id == "":
		balance_profile_id = str(balance_workbench_config.get("profile_id", "default"))
	if not (economy_variables is Dictionary):
		economy_variables = {}
	for key in ["quantum_to_credits", "max_biome_qubits"]:
		if not economy_variables.has(key):
			economy_variables[key] = defaults.get("economy_variables", {}).get(key, BalanceConfig.DEFAULTS["economy_variables"][key])
	return migrating


func ensure_policy_state_defaults() -> void:
	if not (policy_state is Dictionary):
		policy_state = {}
	if not policy_state.has("version"):
		policy_state["version"] = 1
	if not policy_state.has("profile"):
		policy_state["profile"] = "default"
	if not policy_state.has("step_count"):
		policy_state["step_count"] = 0
	# UCB-specific defaults — skip if quantum_register policy is active
	if str(policy_state.get("policy_type", "")) != "quantum_register":
		if not policy_state.has("epsilon"):
			policy_state["epsilon"] = 0.18
		if not policy_state.has("ucb_scale"):
			policy_state["ucb_scale"] = 1.10
		if not policy_state.has("action_stats"):
			policy_state["action_stats"] = {}
	if not (policy_graph_jsonl is Array):
		policy_graph_jsonl = []
	if policy_graph_path == "":
		policy_graph_path = "res://Core/Config/PolicyGraph/default.jsonl"


func _default_balance_workbench_config() -> Dictionary:
	return {
		"balance_schema_version": BALANCE_SCHEMA_VERSION,
		"profile_id": "default",
		"display_name": "Default Runtime Balance",
		# Numeric tuning + economy_variables are NOT hardcoded here — they derive from
		# BalanceConfig.DEFAULTS (built from the single TUNABLES spec, mirrored in
		# default.jsonl), so there is no third copy to drift out of sync.
		"tuning": BalanceConfig.DEFAULTS.get("tuning", {}).duplicate(true),
		"economy_variables": BalanceConfig.DEFAULTS.get("economy_variables", {}).duplicate(true),
		"action_roi_notes": {
			"attend": "Unlocks one terminal cycle; prerequisite for measure/pop.",
			"measure": "Collapses state and unlocks deterministic harvest paths.",
			"pop": "Single terminal payoff from measured outcome, driven by icon-map mass and purity.",
			"reap": "Season change: fast-forward, collect sink flux, and broad harvest across active biomes.",
			"discover_biome": "Long-term expansion unlock; increases future terminal surface area.",
			"remove_biome": "Liquidates one non-core biome from its live quantum state and frees the slot.",
			"inject_icon": "Converts known icons into biome terminals and new learning options.",
			"remove_icon": "Emergency rollback action; expensive by design.",
			"lindblad_pump": "Raises local population/energy; setup cost for stronger harvest curves.",
			"lindblad_drain": "Removes unstable population; useful for stabilizing noisy plots.",
			"quest_reroll": "Short-horizon quest quality control."
		},
		"quest_reward_notes": {
			"resource_reward_min_per_emoji": "Floor per resource emoji in split payouts."
		}
	}
