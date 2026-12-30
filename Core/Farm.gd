class_name Farm
extends Node
const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")

# Access autoloads safely (avoids compile-time errors)
@onready var _verbose = get_node_or_null("/root/VerboseConfig")

## Farm - Pure simulation core for quantum wheat farming
## Owns all game systems and handles all game logic
## Emits signals when state changes (no UI dependencies)

# System preloads
# Grid configuration (Phase 2)

const TerminalPoolClass = preload("res://Core/GameMechanics/TerminalPool.gd")
const BiomeEvolutionBatcherClass = preload("res://Core/Environment/BiomeEvolutionBatcher.gd")
const AlignmentGraphCls = preload("res://Core/Alignment/AlignmentGraph.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")

# Icon system now lives in the shared IconRegistry autoload.

# Core simulation systems
var grid: FarmGrid
var economy  # FarmEconomy type
var _loaded_biome_count: int = 0  # Track how many biomes loaded successfully
var known_icons: Array = []  # Player icons (canonical, farm-owned)
var incorporated_icons: Array = []  # DELIBERATE ripening-incorporation ledger (Icon-hat R success path only) — gates fractal descent; separate from known_icons, which grows on mere injection/discovery too
## Indices into known_icons, one per identity-biome qubit (cap 6). -1 = empty
## qubit. Old 3-slot clones of the same pair were leftover chrome — a biome
## is the identity, and unused qubits stay empty until a word is assigned.
const IDENTITY_SLOT_MAX := 6
var active_icon_slots: Array = [0]
var reap_count: int = 0  # Number of global seasonal reaps completed
## The session clock: simulated seconds at stride one this world has run. It never wraps and it
## is saved. One writer: advance_session_clock.
var session_clock_s: float = 0.0
## What the field showed on that clock, and the strikes. Never saved; a load starts a new one.
var time_history := FieldHistory.new()
## Names this run across its saves; stamped once by ensure_run_id ("" = not yet stamped).
var run_id: String = ""
var faction_density: FactionDensityMatrix = FactionDensityMatrix.new()  # ρ over factions; drives affinity
var bridge_register: BridgeRegister = BridgeRegister.new()  # Majorana bridges: nonlocal 2×2 registers spanning biome pairs (What Connects)
var icon_atlas: IconRegistry = null  # Pair-Icon atlas (lazy-init on first use)
var faction_standings: Dictionary = {}  # faction_name -> FactionStanding (6-channel rep; written by QuestManager, read by FactionAffinity)
var highlight_uses: Dictionary = {}   # action key -> uses; Q/E/R highlight retires at 3 (ObjectiveTargets)
var story_log: Array = []              # Array[Dictionary] — fired story flag entries {id, act, display_name, arc_beat, clock_s}
var story_flags_fired: Dictionary = {} # flag_id -> phrame_index (int); prevents re-firing
var revealed_plots: Dictionary = {}    # Vector2i -> true; plots the player has focused at least once. COSMETIC ONLY (bubble reveal) — never gate mechanics on it. Persisted.
## Player's 12-qubit affinity substrate. Starts at |+⟩^⊗12 (no preferred pole);
## evolves via icon-learn rotations and settlement Lindblad jumps. Read by the
## market layer as the canonical player axial grid_pos.
var player_alignment = AlignmentGraphCls.from_uniform_superposition()
var market_lattice: MarketLattice = null    # Canonical tensor-pair market (commodity-to-commodity, biome ⊗ biome)
var grid_config: GridConfig = null  # Single source of truth for grid layout
var _bootstrap_pool: TerminalPoolClass = null  # Created at boot, transferred to instrument via set_instrument()
var instrument = null  # QuantumInstrument (set via set_instrument() after boot)
var world_tree: WorldTree = null  # The world as one tree of graphs: authored rows plus the generated insides; saved whole
## terminal_pool: canonical runtime pool surface. Uses the instrument pool once attached,
## otherwise the bootstrap pool during early boot.
var terminal_pool: TerminalPoolClass:
	get: return instrument.terminal_pool if instrument and instrument.terminal_pool else _bootstrap_pool
var biome_evolution_batcher: BiomeEvolutionBatcherClass = null  # Batched quantum evolution
var _initial_biome_boot_finalized: bool = false


## True once boot finished (biomes loaded, signature seeded, batcher finalized).
## Consumers that poll the active farm every frame (e.g. QuestManager story flags)
## MUST wait for this — evaluating against a half-booted farm reads pre-seed state.
func is_boot_finalized() -> bool:
	return _initial_biome_boot_finalized


## Mark a plot as seen by the player (cursor focus or an action on it).
## Idempotent; emits plot_revealed only on the first touch. COSMETIC — never
## gate any mechanic on the revealed set (anti-gating law).
func reveal_plot(grid_pos: Vector2i) -> void:
	if revealed_plots.has(grid_pos):
		return
	# Only assigned plot slots are revealable — don't persist junk positions.
	if grid and grid.has_method("get_plot_biome_assignments") and not grid.get_plot_biome_assignments().has(grid_pos):
		return
	revealed_plots[grid_pos] = true
	plot_revealed.emit(grid_pos)


func is_plot_revealed(grid_pos: Vector2i) -> bool:
	return revealed_plots.has(grid_pos)


## Return a plot to the unattended presentation (extract pops the bubble; the
## slot goes back to fog until the player touches it again). COSMETIC — the
## inverse of reveal_plot, same anti-gating law: never gate mechanics on it.
func unreveal_plot(grid_pos: Vector2i) -> void:
	if revealed_plots.erase(grid_pos):
		plot_unrevealed.emit(grid_pos)

# Icon system now managed by the shared IconRegistry.

# PERFORMANCE: Cached mushroom count (avoid O(n) iteration every frame)
var _cached_mushroom_count: int = 0
var _mushroom_count_dirty: bool = true  # Set true when plots change


func _log_debug(message: String) -> void:
	VerboseHelper.debug("farm", "farm", message)


func invalidate_mushroom_cache() -> void:
	# Call when plots are planted/harvested to recalculate mushroom count on next frame
	_mushroom_count_dirty = true


func _get_gsm():
	return GameStateManager


func _get_active_biome_router():
	return ActiveBiomeManager


func _get_icon_registry_autoload():
	return IconRegistry


func _exit_tree() -> void:
	# Release runtime-only refs so session shutdown does not orphan the batcher graph.
	if biome_evolution_batcher and biome_evolution_batcher.has_method("cleanup"):
		biome_evolution_batcher.cleanup()
	biome_evolution_batcher = null
	instrument = null
	_bootstrap_pool = null


func set_instrument(inst) -> void:
	# Transfer bootstrap terminal pool to instrument and store reference.
	if instrument == inst:
		return
	if instrument != null:
		instrument.action_performed.disconnect(instrument_action_performed.emit)
	instrument = inst
	inst.terminal_pool = _bootstrap_pool
	inst.action_performed.connect(instrument_action_performed.emit)


func _finalize_biome_evolution_batcher() -> void:
	# Finalize batched biome evolution setup after all biomes are loaded.

	# The batcher was created before biome loading and biomes were registered
	# during BootManager.load_biome(). The batcher owns biome process state; this
	# finalizer only verifies every loaded biome reached that single owner.
	if not biome_evolution_batcher:
		push_warning("Farm: Batcher not initialized - cannot finalize")
		return

	var registered_count = 0
	for biome_name in grid.get_biome_names():
		var biome = grid.get_biome(biome_name)
		if biome:
			biome_evolution_batcher.register_biome(biome)
			registered_count += 1

	_log_debug("Farm: Biome evolution batcher finalized (%d biomes verified)" % registered_count)


# Configuration

# Biome availability (may fail to load if icon dependencies are missing)
var biome_enabled: bool = false

# Dynamic grid sizing
const DEFAULT_PLOTS_PER_BIOME = 6  # canonical ring: G H J K L ; = 6 icons / 12 atoms
const MAX_PLOTS_PER_BIOME = 7  # J K L ; ' H G
## Standing channels follow a biome's stride up to the evolution's own cap.
const LINDBLAD_STRIDE_CAP = 32
## Thermal contracts run a detailed-balance pair: the chosen direction at the
## contract rate, the back-channel at this fraction of it. Fixed point sits at
## back/(1+back) ≈ 1/3 against the flow — warm, never pinned.
const THERMAL_BACK_RATIO = 0.5
const RAINBOW_DRAIN_MODE_DEFAULT = false

# Dynamic row mappings (built from explored biome order)
var biome_row_map: Dictionary = {}  # biome_name -> row index
var _unplaced_biomes: Array[String] = []  # places an older save charted that the world has no row for
var row_biome_map: Dictionary = {}  # row index -> biome_name
var lindblad_rainbow_accumulators: Dictionary = {}  # emoji -> fractional credits remainder

# Signals - emitted when game state changes (no UI callbacks needed)
signal state_changed(state_data: Dictionary)
signal grid_resized(new_config)  # Emitted when grid dimensions change
## Stable action source for listeners that bind before the instrument is installed.
signal instrument_action_performed(action: String, result: Dictionary)

# ═══════════════════════════════════════════════════════════════════════════════
# TERMINAL LIFECYCLE SIGNALS (ATTEND/MEASURE/POP actions)
# These trigger bubble visualization in the field
# ═══════════════════════════════════════════════════════════════════════════════

## Emitted when ATTEND binds a terminal to a quantum register
signal terminal_bound(grid_position: Vector2i, terminal_id: String, emoji_pair: Dictionary)

## Emitted when MEASURE collapses the terminal's quantum state
signal terminal_measured(grid_position: Vector2i, terminal_id: String, outcome: String, probability: float)

## Emitted when POP releases the terminal back to pool
signal terminal_released(grid_position: Vector2i, terminal_id: String, credits_earned: int)

## Emitted when a biome is loaded dynamically (for visualization updates). Fired by WorldBuilder.
signal biome_loaded(biome_name: String, biome_ref)

## Emitted BEFORE a biome is removed (for cascading cleanup)
signal biome_removed(biome_name: String)
signal world_tree_changed()  # a place was charted, or you stood somewhere else
signal session_clock_advanced(clock_s: float)
## The playhead left or reached the present (and on every transport press that moves it).
signal transport_changed(past: bool)
## A biome's icon set changed (incorporated, planted, trimmed, loaded). The one
## signal every view of a biome's icons redraws on.
signal biome_icons_changed(biome_name: String)

# ═══════════════════════════════════════════════════════════════════════════════
# OTHER SIGNALS
# ═══════════════════════════════════════════════════════════════════════════════

signal plots_entangled(pos1: Vector2i, pos2: Vector2i, bell_state: String)
signal standing_changed(faction: String, channel: String, delta: float, new_value: float)
# The identity ρ crossed a purity band (FactionDensityMatrix.band_key):
# resolving upward when learning concentrates the diagonal, blurring downward
# when a learn spreads mass across factions (or kicked coherences fade, τ=300s).
signal identity_band_changed(prev_band: String, new_band: String, purity: float, rising: bool)

## First time the player's focus lands on a plot (cursor selection or any action on it).
## Cosmetic reveal signal — the force graph wakes that plot's bubble. Fires once per plot.
signal plot_revealed(grid_pos: Vector2i)
signal plot_unrevealed(grid_pos: Vector2i)   # fog came back on a plot


# ═══════════════════════════════════════════════════════════════════════════════
# CENTRAL SIGNAL EMISSION (DRY Architecture)
# All action→signal mapping in ONE place. UI surfaces call this instead of
# emitting signals directly. This ensures headless and headed modes behave
# identically, and tests can trigger visualization by calling this method.
# ═══════════════════════════════════════════════════════════════════════════════

func emit_action_signal(action: String, result: Dictionary, grid_pos: Vector2i = GridSentinel.INVALID_POSITION) -> void:
	# Central hub for action→signal emission.

	# Simulation layer (ProbeActions) returns result dictionaries.
	# This method translates those results into appropriate Farm signals.
	# Visualization layer observes these signals to update display.

	# Args:
	# action: Action name ("attend", "measure", "pop", "reap", "build")
	# result: Dictionary returned by ProbeActions (must have "success" key)
	# grid_pos: Grid grid_pos for the action (used by most signals)
	if not result.get("success", false):
		return  # Only emit signals on successful actions

	match action:
		"attend":
			var terminal = result.get("terminal")
			if terminal:
				# Set grid_position on terminal if not already set
				if "grid_position" in terminal and grid_pos != GridSentinel.INVALID_POSITION:
					terminal.grid_position = grid_pos
				terminal_bound.emit(grid_pos, terminal.terminal_id, result.get("emoji_pair", {}))

		"measure":
			var terminal = result.get("terminal")
			var terminal_id = terminal.terminal_id if terminal else result.get("terminal_id", "")
			terminal_measured.emit(grid_pos, terminal_id,
				result.get("outcome", ""), result.get("probability", 0.0))
			# The strike's mark, on the graph and register it struck.
			time_history.add_strike(session_clock_s, str(result.get("outcome", "")),
				str(result.get("biome_name", "")), int(result.get("register_id", -1)))

		"pop":
			terminal_released.emit(grid_pos, result.get("terminal_id", ""),
				int(result.get("credits", 0)))

		"reap":
			var run: Dictionary = result.get("fast_forward", {})
			if int(run.get("evolved_steps", 0)) > 0:
				advance_session_clock(int(run.get("cycles", 0)) * PhysicsConfig.PHRAME_SIM_DT, true)
			var harvest_results = result.get("harvest_results", [])
			if harvest_results is Array and not harvest_results.is_empty():
				for harvest in harvest_results:
					var h_pos = harvest.get("grid_position", GridSentinel.INVALID_POSITION)
					var tid = harvest.get("terminal_id", "")
					var h_credits = int(harvest.get("total_credits", harvest.get("credits", 0)))
					if h_pos != GridSentinel.INVALID_POSITION and tid != "":
						terminal_released.emit(h_pos, tid, h_credits)

		"clear_all":
			# Handle array of harvest/clear results
			var harvest_results = result.get("harvest_results", result.get("terminals", []))
			for harvest in harvest_results:
				var h_pos = harvest.get("grid_position", GridSentinel.INVALID_POSITION)
				var tid = harvest.get("terminal_id", "")
				if h_pos == GridSentinel.INVALID_POSITION and harvest is Object and "grid_position" in harvest:
					h_pos = harvest.grid_position
				if tid == "" and harvest is Object and "terminal_id" in harvest:
					tid = harvest.terminal_id
				if h_pos != GridSentinel.INVALID_POSITION and tid != "":
					terminal_released.emit(h_pos, tid, int(harvest.get("total_credits", 0)))


## The one writer of the session clock. Three callers: the physics tick, a time skip and a reap.
## A `jump` (skip, reap) has no samples inside it, so the record starts a new run after it.
func advance_session_clock(sim_s: float, jump: bool = false) -> void:
	if not is_finite(sim_s) or sim_s <= 0.0:
		return
	session_clock_s += sim_s
	if jump:
		time_history.cut()
	session_clock_advanced.emit(session_clock_s)


# ── transport: the playhead over the record ─────────────────────────────────
# The playhead and its rate live in time_history; only these and its tick write them.
# The player's own pause (PlayerShell.paused) is never touched by the past.

func is_past() -> bool:
	return time_history.is_past()


## Is time flowing? No while the playhead is back, or while the player has paused.
func world_held() -> bool:
	if is_past():
		return true
	if _player_shell_cache == null or not is_instance_valid(_player_shell_cache):
		_player_shell_cache = InstrumentLocator.resolve_player_shell(self)
	if _player_shell_cache and "paused" in _player_shell_cache:
		return bool(_player_shell_cache.paused)
	return false


## Play backward; from the present, the playhead starts at now. Again: faster.
func transport_back() -> void:
	if not is_past():
		time_history.enter_past(session_clock_s)
	time_history.play(-1)
	transport_changed.emit(true)


## Past only: play forward. Again: faster. Reaching now is live.
func transport_forward() -> void:
	if is_past():
		time_history.play(1)
		transport_changed.emit(true)


func transport_hold() -> void:
	var was: float = time_history.rate
	time_history.hold()
	if was != 0.0:
		transport_changed.emit(is_past())


## Past only: hold the playhead, or play it forward.
func transport_toggle() -> void:
	if is_past():
		time_history.toggle()
		transport_changed.emit(true)


## Put the playhead at clock `t` and hold it; at or past now is live.
func transport_seek(t: float) -> void:
	if not is_past() and t < session_clock_s:
		time_history.enter_past(session_clock_s)
	time_history.seek(t, session_clock_s)
	transport_changed.emit(is_past())


func transport_now() -> void:
	time_history.seek(session_clock_s, session_clock_s)
	transport_changed.emit(false)


## How to get back, with the keys read from the hat table.
func past_refusal_line() -> String:
	var keys: Array = []
	for verb in ["play_back", "pause", "play_forward", "play_forward"]:
		keys.append(ToolConfig.verb_key(ToolConfig.hat_for_action(verb), verb))
	return ToolConfig.PAST_REFUSAL % keys


## The one past rule: "" when verb `verb` may act (live, or a transport verb), else the
## refusal line. The past is read-only.
func refusal_in_past(verb: String) -> String:
	if not is_past() or ToolConfig.is_transport(verb):
		return ""
	return past_refusal_line()


## The time bar's marks, oldest first: one per story flag in the log (their ":done"
## beats are not marks) and one per recorded strike.
func time_marks() -> Array:
	var out: Array = []
	for entry in story_log:
		if entry.has("clock_s") and story_flags_fired.has(str(entry.get("id", ""))):
			out.append({"t": float(entry.clock_s), "kind": "story",
					"label": str(entry.get("display_name", entry.get("id", "")))})
	for mark in time_history.marks:
		var strike: Dictionary = mark.duplicate()
		strike["kind"] = "strike"
		out.append(strike)
	out.sort_custom(func(a, b): return float(a.t) < float(b.t))
	return out


func ensure_run_id() -> String:
	if run_id == "":
		run_id = "%d_%d" % [Time.get_unix_time_from_system(), randi()]
	return run_id


func _ready():
	# Ensure IconRegistry exists in headless/script harnesses that do not build the
	# full autoload stack through the normal project boot path.
	_ensure_iconregistry()

	# The world tree: the authored rows now, the generated insides as they are minted or loaded.
	world_tree = WorldTree.from_campaign(CampaignRuntime.tree_rows())
	world_tree.bind_farm(self)

	# Create core systems
	economy = FarmEconomy.new()
	add_child(economy)

	# Start with a zero-size bootstrap grid and expand once real biomes load.
	grid_config = GridConfig.new()
	grid_config.grid_width = 0
	grid_config.grid_height = 0
	grid = FarmGrid.new(grid_config.grid_width, grid_config.grid_height)
	add_child(grid)
	grid.biome_icons_changed.connect(biome_icons_changed.emit)

	# Create bootstrap terminal pool; transferred to the instrument once attached.
	var total_plots = grid_config.grid_width * grid_config.grid_height
	_bootstrap_pool = TerminalPoolClass.new(total_plots)
	if grid:
		grid.set_terminal_pool(_bootstrap_pool)

	# Create biome evolution batcher BEFORE loading biomes
	# This allows BootManager.load_biome() to register each biome as it loads
	biome_evolution_batcher = BiomeEvolutionBatcherClass.new()
	biome_evolution_batcher.initialize([], _bootstrap_pool, self)  # Initialize with empty array, biomes register individually

	biome_enabled = false
	_loaded_biome_count = 0

	# Farm intentionally stops here. GameRoot/BootManager owns initial biome
	# loading and calls finalize_initial_biome_boot() before state restore.


func finalize_initial_biome_boot() -> bool:
	# Finalize simulation wiring after BootManager has loaded initial biomes.
	if _initial_biome_boot_finalized:
		return biome_enabled

	_loaded_biome_count = grid.get_biome_names().size() if grid else 0

	if _loaded_biome_count > 0:
		biome_enabled = true
		_log_debug("Farm: %d biomes loaded successfully (via unified BootManager.load_biome)" % _loaded_biome_count)
	else:
		biome_enabled = false
		push_error("Farm: no biomes loaded - aborting boot")
		return false

	# NOTE: Operator rebuild now handled by BootManager in Stage 3A
	# This ensures deterministic ordering: IconRegistry ready → rebuild operators → verify biomes

	# Icon system now managed by the shared IconRegistry

	# Grid already created (empty) - resize after biomes load
	refresh_grid_for_biomes()

	# Validate grid configuration now that biomes are loaded
	if grid_config.grid_width > 0 and grid_config.grid_height > 0:
		var validation = grid_config.validate()
		if not validation.success:
			push_error("GridConfig validation failed:")
			for error in validation.errors:
				push_error("  - %s" % error)
			return false

	# PERFORMANCE: Connect grid signals to invalidate mushroom cache
	terminal_released.connect(func(_pos, _terminal_id, _credits): invalidate_mushroom_cache())

	# Connect economy to grid for mill/market/kitchen flour & bread processing
	grid.farm_economy = economy

	# Note: StellarForges doesn't have direct economy connection (no trading)

	# NOTE: Biomes are already wired to grid by BootManager.load_biome()
	# (No additional registration needed here - unified path handles it)

	# Register grid as metadata for UI systems
	set_meta("grid", grid)

	# Configure plot-to-biome assignments from GridConfig (biomes × plots).
	# Row ordering follows the loaded save/scenario biome order.
	if biome_enabled and grid and grid.has_method("assign_plot_to_biome"):
		for pos in grid_config.biome_assignments:
			var biome_name = grid_config.biome_assignments[pos]
			grid.assign_plot_to_biome(pos, biome_name)

	# Initialize farm-owned signature (canonical player signature)
	_ensure_signature_initialized()

	# Finalize biome evolution batcher setup
	# (Batcher was created before biome loading, biomes registered during load)
	# Now disable individual biome _process() to prevent double evolution
	_finalize_biome_evolution_batcher()
	if _verbose:
		_verbose.info("boot", "🧭", "Farm _ready checkpoint: after batcher finalization")

	# Connect economy signals to canonical farm state propagation only.
	var economy_signals = ["wheat_changed", "credits_changed", "flour_changed", "flower_changed", "labor_changed"]
	for sig_name in economy_signals:
		if economy.has_signal(sig_name) and not economy.is_connected(sig_name, _on_economy_changed):
			economy.connect(sig_name, _on_economy_changed)

	_initial_biome_boot_finalized = true
	return true


## ============================================================================
## ICONS (FARM-OWNED)
## ============================================================================

func _ensure_signature_initialized() -> void:
	# Ensure farm has a valid starting signature.
	var gsm = _get_gsm()
	if gsm and "current_state" in gsm and gsm.current_state and "known_icons" in gsm.current_state:
		var state_icons = gsm.current_state.known_icons
		if state_icons is Array and not state_icons.is_empty():
			set_known_icons(state_icons)
			return
	if known_icons.is_empty():
		set_known_icons([{"north": "🌾", "south": "👥"}])


func get_known_icons() -> Array:
	# Return player-known icons (canonical).
	return known_icons.duplicate(true)


func get_reap_count() -> int:
	return max(0, reap_count)


func set_reap_count(value: int) -> void:
	reap_count = max(0, value)


func get_known_emojis() -> Array:
	# Return unique emojis from known icons.
	return GameState.derive_known_emojis_from_icons(known_icons)


func set_known_icons(icons: Array) -> void:
	# Replace known icons with sanitized list.
	var filtered: Array = []
	var seen: Dictionary = {}
	for icon in icons:
		if not (icon is Dictionary):
			continue
		var north = icon.get("north", "")
		var south = icon.get("south", "")
		if north == "" or south == "" or north == south:
			continue
		var key = "%s|%s" % [north, south]
		if seen.has(key):
			continue
		seen[key] = true
		filtered.append({"north": north, "south": south})

	if filtered.is_empty():
		filtered = [{"north": "🌾", "south": "👥"}]

	known_icons = filtered
	if _verbose:
		_verbose.info("save", "📖", "Farm known_icons set to %d icon(s)" % known_icons.size())
	_sync_current_state_signature()


func discover_icon(north: String, south: String) -> bool:
	# Learn a new icon (farm-owned source of truth).
	if north == "" or south == "" or north == south:
		return false

	# Check if exact pair already exists
	for icon in known_icons:
		if icon.get("north", "") == north and icon.get("south", "") == south:
			return false  # Already known

	# North must be new; south may repeat across pairs.
	for icon in known_icons:
		var existing_north = icon.get("north", "")
		var existing_south = icon.get("south", "")
		if north == existing_north or north == existing_south:
			# North already known (as north or south) - can't add overlapping north
			return false

	known_icons.append({"north": north, "south": south})
	_sync_current_state_signature()
	_pump_for_icon(north, south)
	return true


func discorporate_icon(north: String, south: String) -> bool:
	# Remove a known icon from the signature — the inverse of discover_icon.
	# The signature keeps at least one voice; the last pair cannot be discorporated.
	if north == "" or south == "":
		return false
	var idx := -1
	for i in range(known_icons.size()):
		if known_icons[i].get("north", "") == north and known_icons[i].get("south", "") == south:
			idx = i
			break
	if idx < 0:
		return false
	if known_icons.size() <= 1:
		return false  # never empty the signature
	known_icons.remove_at(idx)
	for sidx in range(active_icon_slots.size()):
		if int(active_icon_slots[sidx]) == idx:
			active_icon_slots[sidx] = -1
		elif int(active_icon_slots[sidx]) > idx:
			active_icon_slots[sidx] = int(active_icon_slots[sidx]) - 1
	_sync_current_state_signature()
	return true


func get_incorporated_icons() -> Array:
	# Return the player's DELIBERATE ripening-incorporation ledger (canonical).
	# Separate from known_icons: EVERY latent fractal child world is
	# auto-discovered into known_icons the moment it's injected
	# (QuantumInstrument.action_inject_icon_pair calls farm.discover_icon
	# right before creating the child world), so a gate keyed on known_icons
	# would be vacuously true for every fractal world that could ever exist.
	# This ledger only grows via action_incorporate's success path (Icon-hat R
	# on a tracked+ripe plot) — the real "earned this" signal.
	return incorporated_icons.duplicate(true)


func set_incorporated_icons(icons: Array) -> void:
	# Replace the incorporation ledger with a sanitized, deduped list. Unlike
	# known_icons, an empty ledger is a legal state (fresh game, or any
	# pre-v7 save with no materialized FX_* worlds to migrate from).
	var filtered: Array = []
	var seen: Dictionary = {}
	for icon in icons:
		if not (icon is Dictionary):
			continue
		var north = icon.get("north", "")
		var south = icon.get("south", "")
		if north == "" or south == "" or north == south:
			continue
		var key = "%s|%s" % [north, south]
		if seen.has(key):
			continue
		seen[key] = true
		filtered.append({"north": north, "south": south})

	incorporated_icons = filtered
	if _verbose:
		_verbose.info("save", "🧬", "Farm incorporated_icons set to %d icon(s)" % incorporated_icons.size())
	_sync_current_state_signature()


func mark_icon_incorporated(north: String, south: String) -> bool:
	# Record a completed ripening-incorporation ritual (farm-owned source of
	# truth). Idempotent: re-incorporating an already-ledgered pair is still a
	# success (the ritual was genuinely completed again), just a no-op on the
	# ledger itself.
	if north == "" or south == "" or north == south:
		return false
	for icon in incorporated_icons:
		if icon.get("north", "") == north and icon.get("south", "") == south:
			return true
	incorporated_icons.append({"north": north, "south": south})
	_sync_current_state_signature()
	return true


func _ensure_icon_atlas() -> IconRegistry:
	if icon_atlas == null:
		icon_atlas = get_node_or_null("/root/IconRegistry")
	return icon_atlas


func get_market_lattice() -> MarketLattice:
	# Canonical live market authority.
	return _ensure_market_lattice()


func _ensure_market_lattice() -> MarketLattice:
	if market_lattice == null:
		market_lattice = MarketLattice.new(self)
	return market_lattice


func get_or_create_standing(faction_name: String) -> FactionStanding:
	# Return the FactionStanding for `faction_name`, lazy-creating if absent.
	# Always returns a non-null record. Mutate via the returned object's channels.
	if faction_name == "":
		return FactionStanding.new()
	if not faction_standings.has(faction_name):
		faction_standings[faction_name] = FactionStanding.new()
	return faction_standings[faction_name]


func apply_standing_deltas(faction_name: String, deltas: Dictionary, announce: bool = true) -> void:
	# Apply per-channel deltas to a faction's standing. Channel keys:
	# trust / debt / attention / access / legitimacy / entanglement.
	# Unknown keys are ignored. Faction record is created if needed.
	# announce=false: story-flag grants — the ✨/📜 card already spoke this beat.
	if faction_name == "" or deltas == null or deltas.is_empty():
		return
	var s = get_or_create_standing(faction_name)
	var trust_delta: float = float(deltas.get("trust", 0.0))
	for key in deltas:
		var v: float = float(deltas[key])
		var new_val: float = 0.0
		match key:
			"trust":
				s.trust += v
				new_val = s.trust
			"debt":
				s.debt += v
				new_val = s.debt
			"attention":
				s.attention += v
				new_val = s.attention
			"access":
				s.access += v
				new_val = s.access
			"legitimacy":
				s.legitimacy += v
				new_val = s.legitimacy
			"entanglement":
				s.entanglement += v
				new_val = s.entanglement
			_:
				continue
		if announce:
			standing_changed.emit(faction_name, str(key), v, new_val)
	# Settlement rotation: positive trust → player_alignment rotates toward the
	# faction's bits (Hamiltonian, unitary — no decoherence). Factions live in
	# pure-state Hamiltonian space; the player's substrate moves toward them
	# the same way an icon-learn does, just with magnitude scaled by trust.
	# Negative trust deltas don't actively push *away* — those are reflected
	# in the standing channels, not the affinity rotation.
	if trust_delta > 0.0:
		_apply_settlement_rotation(faction_name, trust_delta)


## Returns the faction the player is currently pinned to (empty string = detached).
## Source-of-truth: gsm.current_state.player_faction_name. Today the pin is set
## by scenario load (.tres default "The Demos") and never mutated at runtime —
## the player IS The Demos by design (see Player IS a Faction memory).
func get_pinned_faction_name() -> String:
	var gsm = _get_gsm()
	if gsm == null or gsm.current_state == null:
		return ""
	if not ("player_faction_name" in gsm.current_state):
		return ""
	return String(gsm.current_state.player_faction_name)


## True iff a faction is currently pinned (player is "playing as" it).
func is_attached_to_faction() -> bool:
	return get_pinned_faction_name() != ""


## Single entry point for trade-driven affinity mutation. Always tugs
## `Farm.player_alignment` toward the seller. If the player is attached to a
## faction, also tugs that faction's record toward the seller — keeping them
## in lockstep with the player's drift. StoryEngine.on_contract_exercised
## calls this; no other path should mutate player_alignment from trade.
func apply_player_trade_alignment(seller_affinity, rate: float) -> void:
	if seller_affinity == null or rate <= 0.0:
		return
	if player_alignment != null:
		player_alignment.lindblad_jump_toward(seller_affinity, rate)
	if not is_attached_to_faction():
		return
	if faction_density == null:
		return
	var registry = faction_density.get_registry()
	if registry == null:
		return
	var pname: String = get_pinned_faction_name()
	if pname == "":
		return
	var pinned = registry.get_by_name(pname)
	if pinned == null or pinned.alignment == null:
		return
	pinned.alignment.lindblad_jump_toward(seller_affinity, rate)


func _apply_settlement_rotation(faction_name: String, trust_delta: float) -> void:
	if trust_delta <= 0.0 or faction_density == null:
		return
	var registry = faction_density.get_registry()
	if registry == null:
		return
	var f = registry.get_by_name(faction_name)
	if f == null or f.cloud.is_empty():
		return
	# Substrate-derived θ: find a live biome qubit in the faction's signature
	# and exercise a micro-contract on it. distribute_settlement_theta handles
	# the per-faction weighted rotation — no fixed-rate constant needed.
	var lat = _ensure_market_lattice()
	for emoji in f.cloud:
		var result = lat.synthesize_and_exercise(str(emoji), faction_name)
		if result.get("ok", false):
			return


## Phase VI symmetric Hamiltonian rotation distribution.
##
## Distributes a settlement event's total rotation θ across the player and all
## participating factions, weighted by their normalized presence. Player has
## tiny presence (||standings||) at start, so factions absorb almost all of θ
## from each contract; high-engagement players get higher share. Symmetric
## math, asymmetric rate — the user's "no special cases" principle.
func distribute_settlement_theta(theta_total: float, contract) -> void:
	if theta_total <= 0.0 or contract == null:
		return
	if faction_density == null:
		return
	var registry = faction_density.get_registry()
	if registry == null:
		return

	var participants: Array = []
	# Always include the contract's issuing faction.
	var primary = registry.get_by_name(contract.faction)
	if primary != null:
		participants.append({"kind": "faction", "obj": primary})
	# Include other factions whose affinity overlaps the biome above noise floor.
	var biome = null
	for b in grid.get_all_biomes().values() if (grid and grid.has_biomes()) else []:
		var bname = BiomeBase.type_name(b)
		if str(bname) == contract.biome_name:
			biome = b
			break
	if biome != null and "affinity" in biome and biome.alignment != null:
		for f in registry.get_all():
			if f == primary or f == null or f.alignment == null:
				continue
			var k: float = float(f.alignment.overlap(biome.alignment))
			if k >= HamiltonianConfig.PRESENCE_NOISE_FLOOR:
				participants.append({"kind": "faction", "obj": f})
	# Player participates if they have any standings.
	if player_alignment != null:
		participants.append({"kind": "player", "obj": null})

	# Compute presences.
	var presences: Array = []
	var total_presence: float = 0.0
	for p in participants:
		var pres: float = 0.0
		if p.kind == "player":
			pres = _player_presence()
		else:
			pres = _faction_presence(p.obj)
		presences.append(pres)
		total_presence += pres
	if total_presence <= 0.0:
		return

	# Distribute θ proportionally; rotate each toward biome signature.
	var bits: PackedByteArray = (biome.alignment.principal_bits() if (biome != null and "affinity" in biome and biome.alignment != null) else PackedByteArray())
	if bits.size() != AlignmentGraphCls.AXIS_COUNT:
		return
	for i in range(participants.size()):
		var share: float = presences[i] / total_presence
		var theta_i: float = theta_total * share
		if theta_i <= 0.0:
			continue
		var p = participants[i]
		var graph = null
		if p.kind == "player":
			graph = player_alignment
		else:
			graph = p.obj.alignment
		if graph == null:
			continue
		for axis in range(AlignmentGraphCls.AXIS_COUNT):
			var signed_theta: float = theta_i if int(bits[axis]) == 1 else -theta_i
			graph.rotate_axis(axis, signed_theta)


func _player_presence() -> float:
	# L2 norm across all faction standing scalars. Starts at 0; grows naturally.
	if faction_standings == null or faction_standings.is_empty():
		return 0.0
	var sum_sq: float = 0.0
	for fname in faction_standings:
		var s = faction_standings[fname]
		if s == null:
			continue
		var v: float = float(s.scalar()) if s.has_method("scalar") else 0.0
		sum_sq += v * v
	return sqrt(sum_sq)


func _faction_presence(f) -> float:
	if f == null:
		return 0.0
	var icons_owned: int = 0
	if icon_atlas != null and icon_atlas.has_method("get_icons_for_faction"):
		icons_owned = icon_atlas.get_icons_for_faction(f.name).size()
	var biomes_present: int = 0
	if grid != null and grid.has_biomes():
		# Computed from signature ∩ biome atoms (replaces deleted native_factions field).
		var fbm = load("res://Core/Biomes/FactionBiomeMap.gd")
		var biomes_dict: Dictionary = grid.get_all_biomes()
		var registry = faction_density.get_registry() if faction_density != null and faction_density.has_method("get_registry") else null
		var fb_list: Array = fbm.biomes_for_faction(f.name, biomes_dict, registry) if registry != null else []
		biomes_present = fb_list.size()
	var loudness: float = 0.0
	if faction_density != null and faction_density.has_method("get_weight"):
		loudness = float(faction_density.get_weight(f.name))
	return float(icons_owned) + float(biomes_present) + loudness


func _pump_for_icon(north: String, south: String) -> void:
	# When an icon is learned, pump FactionDensityMatrix:
	# - ICON_PUMP_OWNER_RATE on the Icon's owner faction (if any)
	# - ICON_PUMP_SHARED_RATE on every other faction whose sig contains either pole
	# - register anonymous in lexicon if no faction owns the icon
	var lex = _ensure_icon_atlas()
	if lex.find_icon_by_pair(north, south).is_empty():
		lex.register_anonymous(north, south)
	var owner_name: String = ""
	for faction_owner in lex.get_factions_for_pair(north, south):
		var candidate := ""
		if faction_owner is String:
			candidate = str(faction_owner)
		elif faction_owner != null and "name" in faction_owner:
			candidate = str(faction_owner.name)
		else:
			candidate = str(owner)
		if candidate == "":
			continue
		if owner_name == "":
			owner_name = candidate
		faction_density.pump(candidate, HamiltonianConfig.ICON_PUMP_OWNER_RATE)

	var touched: Dictionary = {}
	for f in faction_density.get_registry().get_factions_for_emoji(north):
		touched[f.name] = true
	for f in faction_density.get_registry().get_factions_for_emoji(south):
		touched[f.name] = true
	if owner_name != "":
		touched.erase(owner_name)
	for fname in touched:
		faction_density.pump(fname, HamiltonianConfig.ICON_PUMP_SHARED_RATE)

	# Icon-learn affinity event: exercise a micro-contract on the icon's north
	# emoji to get a substrate-derived θ via distribute_settlement_theta.
	# Owner-less icons don't kick (no faction context to distribute toward).
	if owner_name != "":
		_ensure_market_lattice().synthesize_and_exercise(north, owner_name)


func get_icon_for_emoji(emoji: String) -> Variant:
	# Return the icon containing an emoji (or null).
	for icon in known_icons:
		if icon.get("north", "") == emoji or icon.get("south", "") == emoji:
			return icon
	return null


## The one rule for writing this farm back into the active GameState: a farm writes
## only into a state it has taken in (GameStateSerializer.apply_state_to_farm holds it
## when it is done). A farm still being built or loaded is empty, and writes nothing.
var _held_state: Resource = null


## The active GameState if this farm holds it, else null. Every farm-to-state writer
## asks here.
func mirror_state() -> Resource:
	var gsm = _get_gsm()
	if gsm and "current_state" in gsm and gsm.current_state and gsm.current_state == _held_state:
		return gsm.current_state
	return null


## The farm is about to take a state in: nothing is written back until hold_state.
func release_state() -> void:
	_held_state = null


## The farm now holds `state`, and from here on is its source of truth.
func hold_state(state: Resource) -> void:
	_held_state = state
	_sync_current_state_signature()


func _sync_current_state_signature() -> void:
	normalize_active_icon_slots()
	var state = mirror_state()
	if state:
		state.known_icons = get_known_icons()
		state.incorporated_icons = get_incorporated_icons()
		state.active_icon_slots = active_icon_slots.duplicate()


## How many identity qubits the player faction currently wears. The Demos
## starts at two (people / wheat); a later home biome can fill up to 6.
func identity_slot_count() -> int:
	var n := _identity_biome_qubit_count()
	if n <= 0:
		n = 1
	return mini(IDENTITY_SLOT_MAX, n)


func _identity_biome_qubit_count() -> int:
	var biome_name := world_tree.root_name() if world_tree != null else ""
	if grid == null or not grid.has_method("get_biome"):
		return 0
	var biome = grid.get_biome(biome_name)
	if biome == null:
		return 0
	var from_qc := 0
	if biome.has_method("get_total_register_count"):
		from_qc = int(biome.get_total_register_count())
	var from_emojis := 0
	if "emojis" in biome and biome.emojis is Array:
		from_emojis = int(biome.emojis.size())
	if from_qc > 0 and from_emojis > 0:
		return mini(from_qc, from_emojis)
	if from_qc > 0:
		return from_qc
	return from_emojis


## Collapse leftover 3-slot clones: each known icon occupies at most one
## qubit, unused qubits stay -1, length matches the identity biome (≤6).
func normalize_active_icon_slots() -> void:
	var want := identity_slot_count()
	var max_idx: int = known_icons.size() - 1
	var used: Dictionary = {}
	var out: Array = []
	for s in active_icon_slots:
		if out.size() >= want:
			break
		var i := int(s)
		if i < 0 or i > max_idx or used.has(i):
			out.append(-1)
			continue
		used[i] = true
		out.append(i)
	while out.size() < want:
		out.append(-1)
	active_icon_slots = out


# Public setter so the Self identity picker can rebind a qubit without poking
# into the array directly. slot_idx in [0, IDENTITY_SLOT_MAX); icon_idx is
# index into known_icons, or -1 to clear.
func set_active_icon_slot(slot_idx: int, icon_idx: int) -> bool:
	if slot_idx < 0 or slot_idx >= IDENTITY_SLOT_MAX:
		return false
	if icon_idx < -1 or icon_idx >= known_icons.size():
		return false
	normalize_active_icon_slots()
	while active_icon_slots.size() <= slot_idx:
		active_icon_slots.append(-1)
	if slot_idx >= identity_slot_count():
		return false
	if icon_idx >= 0:
		for i in range(active_icon_slots.size()):
			if i != slot_idx and int(active_icon_slots[i]) == icon_idx:
				active_icon_slots[i] = -1
	active_icon_slots[slot_idx] = icon_idx
	_sync_current_state_signature()
	return true


## Rebuild quantum operators after biomes have initialized
func rebuild_all_biome_operators() -> void:
	# Rebuild quantum operators for all biomes

	# Called by BootManager in Stage 3A after IconRegistry is confirmed ready.
	# This ensures all biomes have complete Hamiltonian and Lindblad operators
	# even if they initialized before IconRegistry loaded all icons.
	if not biome_enabled:
		return

	_verbose.info("boot", "🔧", "Rebuilding operators for loaded biomes...")
	for biome_name in grid.get_biome_names():
		var biome = grid.get_biome(biome_name)
		if biome and biome.has_method("rebuild_quantum_operators"):
			biome.rebuild_quantum_operators()
	_verbose.info("boot", "✓", "Loaded biome operators rebuilt")


## Called by BootManager in Stage 3A to finalize setup before simulation starts
func finalize_setup() -> void:
	# Finalize farm setup after all basic initialization.

	# Called by BootManager.boot() after biomes are loaded and verified.
	# Quantum verification already happened in BootManager.load_biome().
	_verbose.info("boot", "✓", "Farm setup finalized (%d biomes active)" % _loaded_biome_count)


## Called by BootManager in Stage 3D to enable simulation processing
func enable_simulation() -> void:
	# Enable the farm simulation to start processing quantum evolution.

	# Called by BootManager.boot() after UI is initialized.
	# This enables _process() to evolve quantum states in biomes.
	set_process(true)
	set_physics_process(true)

	# Enable biome processing (only for non-batched biomes)
	# Batched biomes stay disabled - BiomeEvolutionBatcher handles their updates
	if biome_enabled and grid:
		for biome_name in grid.get_biome_names():
			var biome = grid.get_biome(biome_name)
			if biome and not biome.get_meta("batched_evolution", false):
				biome.set_process(true)
		if _verbose:
			_verbose.info("boot", "✓", "All biome processing enabled (batched biomes use BiomeEvolutionBatcher)")

	if _verbose:
		_verbose.info("boot", "✓", "Farm simulation process enabled")


func _process(delta: float):
	# Visual updates only - runs at 60+ FPS independent of quantum simulation
	var t0 = Time.get_ticks_usec()
	# Process grid UI updates (mills, markets, kitchens, etc.)
	if grid:
		grid._process(delta)
	var t1 = Time.get_ticks_usec()

	# Handle passive composting (visual effects)
	_process_mushroom_composting(delta)
	var t2 = Time.get_ticks_usec()

	# A playing playhead moves on wall frames; reaching now is live again.
	if is_past():
		var was: float = time_history.rate
		time_history.tick(PhysicsConfig.sim_dt(delta), session_clock_s)
		if time_history.rate != was:   # held at the start, or live at now
			transport_changed.emit(is_past())

	FrameCostLedger.add_us("viz_farm", t2 - t0)
	if Engine.get_process_frames() % 60 == 0:
		# Use 'trace' category (WARN by default, only shown if explicitly enabled at DEBUG level)
		if _verbose:
			_verbose.debug("trace", "🚜", "Farm Process Trace: Total %d us (Grid: %d, Compost: %d)" % [t2 - t0, t1 - t0, t2 - t1])


var _player_shell_cache = null  # Cached PlayerShell ref for pause flag.


func _physics_process(delta: float) -> void:
	# Physics simulation - runs at fixed 20Hz.

	# Short-circuits while the world is held (world_held): the player paused it, or the
	# playhead is back in the record. See UI/Core/KEYBOARD_GRAMMAR.md.
	# Any halt tells the evolution layer it is not stepping; the batcher's
	# evolution_running signal is the one thing music follows.
	if world_held():
		if biome_evolution_batcher:
			biome_evolution_batcher.hold_evolution()
		return

	var gsm = _get_gsm()
	if gsm and "phase" in gsm and int(gsm.phase) != int(SessionLifecycle.SessionPhase.RUNNING):
		if biome_evolution_batcher:
			biome_evolution_batcher.hold_evolution()
		return

	# Nothing attended = dormant: the world is parked exactly where the
	# player left it. Nothing below touches ρ either (Lindblad pumps, gated
	# channels, bridges, faction decay, market locks) — the same as a pause.
	if biome_evolution_batcher and biome_evolution_batcher.is_attention_dormant():
		biome_evolution_batcher.hold_evolution()
		return

	# Past every halt above, this tick is time the world runs.
	advance_session_clock(PhysicsConfig.sim_dt(delta))

	# BATCHED QUANTUM EVOLUTION (moved here for visual/physics separation)
	# Runs at fixed 20Hz, independent of visual framerate (60+ FPS)
	if biome_evolution_batcher:
		biome_evolution_batcher.physics_process(delta)

	var rest_us := Time.get_ticks_usec()
	# Faction density matrix Lindblad decay — off-diagonal coherences
	# (alliance memory built by harvests) fade over ~5 min wall time.
	# Diagonal untouched: affinity is preserved until the next pop event.
	if faction_density:
		faction_density.apply_lindblad_decay(delta)
		_poll_identity_band(delta)

	# Majorana bridges: each spans two biomes and decoheres only at the PRODUCT
	# of its ends' local wet rates — a closed-country anchor makes it immortal
	# (BridgeRegister; What Connects).
	if bridge_register:
		bridge_register.tick(delta, self)

	# Lindblad pump/drain effects
	_process_lindblad_effects(delta)

	# Authored nonlinear channels (the basins' hearts)
	_process_gated_channels(delta)

	# Market locks hold for seconds of PLAY: this tick is skipped while paused,
	# so a paused world holds every lock where it is.
	if market_lattice != null:
		market_lattice.tick_locks(delta)
	FrameCostLedger.add_us("viz_farm_physics_rest", Time.get_ticks_usec() - rest_us)


# ── identity band watch ──────────────────────────────────────────────────────
var _identity_band: String = ""       # "" = not yet read (boot/load adopts silently)
var _identity_band_accum: float = 0.0
const IDENTITY_BAND_POLL_S: float = 1.0
const IDENTITY_BAND_HYSTERESIS: float = 0.02


func reset_identity_band_watch() -> void:
	# Called after a save is applied so the first post-load reading adopts the
	# loaded soul's band silently instead of whispering a phantom crossing.
	_identity_band = ""
	_identity_band_accum = 0.0


func _poll_identity_band(delta: float) -> void:
	# Watch the identity ρ's purity band and announce crossings — the soul's
	# speaking moments (resolve / blur), voiced by whoever holds the most of
	# the player (QuantumInstrumentInput._on_identity_band_changed).
	_identity_band_accum += delta
	if _identity_band_accum < IDENTITY_BAND_POLL_S:
		return
	_identity_band_accum = 0.0
	var p: float = float(faction_density.get_purity())
	var raw: String = FactionDensityMatrix.band_key(p)
	if _identity_band == "":
		_identity_band = raw
		return
	if raw == _identity_band:
		return
	# Hysteresis: acknowledge a crossing only clear of the boundary, so a pump
	# landing right on a threshold doesn't stutter whispers.
	var rising: bool = FactionDensityMatrix.band_rank(raw) > FactionDensityMatrix.band_rank(_identity_band)
	var boundary: float = FactionDensityMatrix.band_floor(raw if rising else _identity_band)
	if rising and p < boundary + IDENTITY_BAND_HYSTERESIS:
		return
	if not rising and p >= boundary - IDENTITY_BAND_HYSTERESIS:
		return
	var prev := _identity_band
	_identity_band = raw
	identity_band_changed.emit(prev, raw, p, rising)


func time_skip_phrames(phrames: int, delta: float = PhysicsConfig.PHRAME_DT) -> Dictionary:
	# Advance farm physics/evolution synchronously for deterministic headless rig control.
	var steps = max(0, int(phrames))
	var dt = max(0.000001, float(delta))
	var debug_time_skip = RuntimeEnv.debug_timeskip()
	var skip_lindblad = RuntimeEnv.time_skip_skip_lindblad()
	if steps <= 0:
		return {"ok": true, "success": true, "phrames": 0, "delta": dt}

	if debug_time_skip:
		_log_debug("[TIME_SKIP] begin steps=%d dt=%.6f skip_lindblad=%s" % [steps, dt, str(skip_lindblad)])

	var evolved_steps = 0
	var skipped_steps = 0
	var evolve_mode = "?"   # which engine actually evolved: "native" (C++) or "direct" (GDScript ref)
	if biome_evolution_batcher and biome_evolution_batcher.has_method("run_time_skip_cycles"):
		var direct_result = biome_evolution_batcher.run_time_skip_cycles(steps, dt)
		evolved_steps = int(direct_result.get("evolved_steps", 0))
		skipped_steps = int(direct_result.get("skipped_biomes", 0))
		evolve_mode = str(direct_result.get("mode", "?"))
		if debug_time_skip:
			_log_debug("[TIME_SKIP] direct_result=%s" % str(direct_result))
	elif biome_evolution_batcher and biome_evolution_batcher.has_method("run_additional_cycles"):
		var batch_result = biome_evolution_batcher.run_additional_cycles(steps)
		evolved_steps = int(batch_result.get("evolved_steps", 0))
		skipped_steps = int(batch_result.get("skipped_due_empty_buffer", 0))
		if debug_time_skip:
			_log_debug("[TIME_SKIP] additional_cycles_result=%s" % str(batch_result))
	else:
		for _i in range(steps):
			if biome_evolution_batcher:
				biome_evolution_batcher.physics_process(dt)
				evolved_steps += 1

	# Lindblad accumulation is farm-level and should track skipped phrames as well.
	if not skip_lindblad:
		if debug_time_skip:
			_log_debug("[TIME_SKIP] applying_lindblad_effects steps=%d" % steps)
		for _i in range(steps):
			_process_lindblad_effects(dt)
			_process_gated_channels(dt)
	else:
		if debug_time_skip:
			_log_debug("[TIME_SKIP] lindblad_effects_skipped")

	if debug_time_skip:
		_log_debug("[TIME_SKIP] end evolved=%d skipped=%d" % [evolved_steps, skipped_steps])

	# The batchers count evolved_steps once per biome per packet, so it only says whether
	# anything ran: the clock moves by the phrames asked for.
	if evolved_steps > 0:
		advance_session_clock(steps * PhysicsConfig.sim_dt(dt), true)

	return {
		"ok": true,
		"success": true,
		"phrames": steps,
		"delta": dt,
		"evolved_steps": evolved_steps,
		"skipped_steps": skipped_steps,
		"evolve_mode": evolve_mode
	}


func _process_lindblad_effects(delta: float) -> void:
	# Persistent Lindblad pump/drain (the Merchant frame's channels) runs
	# wherever the biome's regime is open — per biome, below (is_open_here). The
	# world switch is NOT a gate here: What Fades opens biomes one at a time long
	# before the endgame door, and a contract signed in open country must tick
	# there (owner ruling 2026-11-11). Sealed ground still never ticks a stray flag.
	if not grid:
		return

	if not grid or not grid.has_biomes():
		return
	var rainbow_mode = _is_rainbow_drain_mode()
	var processed_structural_flux: Dictionary = {}
	var harvestable_drain_biomes: Dictionary = {}

	for biome_name in grid.get_biome_names():
		var biome = grid.get_biome(str(biome_name))
		if not biome or not biome.quantum_computer:
			continue
		var qc = biome.quantum_computer
		if not ("register_infrastructure" in qc) or qc.register_infrastructure.is_empty():
			continue
		# Openness is a place: Merchant channels run only where the regime is
		# open. Flags may survive on sealed ground (old saves, later regime
		# flips) — they simply never tick there. The enclave holds.
		if not qc.is_open_here():
			continue
		var effective_delta = _get_lindblad_effective_delta_for_biome(biome, delta)
		if effective_delta <= 0.0:
			continue
		for reg_id in qc.register_infrastructure.keys():
			var infra: Dictionary = qc.register_infrastructure[reg_id]
			if not bool(infra.get("lindblad_pump_active", false)) and not bool(infra.get("lindblad_drain_active", false)):
				continue

			if str(biome_name) != "" and not processed_structural_flux.has(str(biome_name)):
				_accumulate_sink_flux_from_biome_rates(str(biome_name), biome, effective_delta)
				processed_structural_flux[str(biome_name)] = true

			var pair = _get_lindblad_pair_for_register(biome, int(reg_id))
			if pair.is_empty():
				continue

			var channel_kind = str(infra.get("lindblad_channel_kind", "damp"))

			if bool(infra.get("lindblad_pump_active", false)):
				var target = pair.get("north", "")
				if target != "":
					var pump_rate = float(infra.get("lindblad_pump_rate", 0.5))
					qc.apply_drive(target, pump_rate, effective_delta)
					if channel_kind == "thermal":
						# Detailed balance: the back-rate keeps the plot mixed —
						# thermal import arrives warm, never pinned.
						var back_qubit = qc.register_map.qubit(target)
						if back_qubit >= 0:
							qc.apply_decay(back_qubit, pump_rate * THERMAL_BACK_RATIO, effective_delta)

			if bool(infra.get("lindblad_drain_active", false)):
				var north = pair.get("north", "")
				var south = pair.get("south", "")
				var axis_emoji = north if north != "" else south
				if axis_emoji != "" and qc.register_map.has(axis_emoji):
					var qubit_idx = qc.register_map.qubit(axis_emoji)
					var drain_rate = float(infra.get("lindblad_drain_rate", 0.5))
					if channel_kind == "dephase":
						# Pure phase damping: coherence out, populations untouched,
						# nothing to credit — payment is deferred through kT.
						if qc.has_method("apply_dephase"):
							qc.apply_dephase(qubit_idx, drain_rate, effective_delta)
						continue

					var sample_emoji = north if north != "" and qc.register_map.has(north) else axis_emoji
					var before_pop = qc.get_population(sample_emoji)
					var before_flux = 0.0
					if qc.has_method("get_sink_flux"):
						before_flux = float(qc.get_sink_flux(axis_emoji))

					qc.apply_decay(qubit_idx, drain_rate, effective_delta)

					var can_harvest = bool(infra.get("lindblad_harvest_visible", false))
					if rainbow_mode:
						if can_harvest and str(biome_name) != "":
							harvestable_drain_biomes[str(biome_name)] = biome
					elif can_harvest:
						var drained_probability = 0.0
						if qc.has_method("get_sink_flux"):
							var after_flux = float(qc.get_sink_flux(axis_emoji))
							drained_probability = max(0.0, after_flux - before_flux)
							if drained_probability > 0.0 and qc.has_method("consume_sink_flux"):
								drained_probability = float(qc.consume_sink_flux(axis_emoji, drained_probability))
						if drained_probability <= 0.0:
							var after_pop = qc.get_population(sample_emoji)
							drained_probability = max(0.0, before_pop - after_pop)
						if drained_probability <= 0.0:
							drained_probability = max(0.0, before_pop) * drain_rate * effective_delta
						_accumulate_lindblad_harvest_infra(qc, int(reg_id), axis_emoji, drained_probability, str(biome_name))

					if channel_kind == "thermal" and north != "" and qc.register_map.has(north):
						# Detailed balance: the back-rate keeps the plot warm — the
						# reap bank survives a thermal export (credit measured first).
						qc.apply_drive(north, drain_rate * THERMAL_BACK_RATIO, effective_delta)

	if rainbow_mode and not harvestable_drain_biomes.is_empty():
		_harvest_rainbow_sink_flux(harvestable_drain_biomes)


func _process_gated_channels(delta: float) -> void:
	# The basins' hearts: authored gated_lindblad_source rows — nonlinear
	# self-feeding channels whose rate is rate·ρ_gate^power (inverse:
	# rate·(1−ρ_gate^power)). These cannot live in the static operator list
	# (the native engine consumes fixed rates), so they tick here as exact
	# mean-field Kraus jumps — the same pattern as the player's standing
	# channels. This is what makes the urn fill itself, the tide refuse to
	# flip back, the wilt feed on wilt. Openness is a place: sealed ground
	# never runs them. Validated headlessly by tools/channel_assay.py.
	if not grid or not grid.has_biomes():
		return
	var rate_scale: float = float(BalanceConfig.get_physics().get("lindblad_rate_scale", 1.0))
	for biome_name in grid.get_biome_names():
		var biome = grid.get_biome(str(biome_name))
		if not biome or not biome.quantum_computer:
			continue
		if not biome.has_method("get_gated_lindblad_channels"):
			continue
		var qc = biome.quantum_computer
		if not qc.is_open_here():
			continue
		var channels: Array = biome.get_gated_lindblad_channels()
		if channels.is_empty():
			continue
		var effective_delta = _get_lindblad_effective_delta_for_biome(biome, delta)
		if effective_delta <= 0.0:
			continue
		for ch in channels:
			var source = str(ch.get("source", ""))
			var target = str(ch.get("target", ""))
			var gate = str(ch.get("gate", ""))
			if not (qc.has(source) and qc.has(target) and qc.has(gate)):
				continue  # primed — waits for the axes, like the linear terms
			var p_gate: float = clampf(float(qc.get_population(gate)), 0.0, 1.0)
			var gate_val: float = pow(p_gate, float(ch.get("power", 1.0))) if p_gate > 0.0 else 0.0
			if bool(ch.get("inverse", false)):
				gate_val = maxf(0.0, 1.0 - gate_val)
			var rate_eff: float = float(ch.get("rate", 0.0)) * rate_scale * gate_val
			if rate_eff <= 0.0:
				continue
			qc.apply_jump_channel(
				qc.qubit(source), qc.pole(source),
				qc.qubit(target), qc.pole(target),
				rate_eff, effective_delta)


## The simulated time a standing channel ticks this frame: the shared clock
## (PhysicsConfig.sim_dt of the wall delta) times the biome's stride, capped
## at 32× like the evolution itself — the same time H gets, so each phrame
## composes channel then H. Resolution (max_evolution_dt) doesn't enter: it is
## accuracy, not time (owner ruling 2026-11-13).
func _get_lindblad_effective_delta_for_biome(biome, frame_delta: float) -> float:
	var base_delta = PhysicsConfig.sim_dt(maxf(0.0, float(frame_delta)))
	if base_delta <= 0.0:
		return 0.0
	if not biome:
		return base_delta

	var stride = 1
	if "observation_stride" in biome:
		stride = max(0, int(biome.observation_stride))
	if stride <= 0:
		return 0.0
	return base_delta * float(mini(stride, LINDBLAD_STRIDE_CAP))


func _accumulate_sink_flux_from_biome_rates(biome_name: String, biome, dt: float) -> void:
	if dt <= 0.0 or not biome or not biome.quantum_computer:
		return
	if not biome.quantum_computer.has_method("accumulate_sink_flux_from_rates"):
		return
	if not biome_evolution_batcher or not biome_evolution_batcher.has_method("get_biome_sink_flux_rates"):
		return
	var sink_rates = biome_evolution_batcher.get_biome_sink_flux_rates(biome_name)
	if sink_rates is Dictionary and not sink_rates.is_empty():
		biome.quantum_computer.accumulate_sink_flux_from_rates(sink_rates, dt)


func _get_lindblad_pair_for_register(biome, register_id: int) -> Dictionary:
	if not biome or register_id < 0:
		return {}
	if biome.has_method("get_register_emoji_pair"):
		return biome.get_register_emoji_pair(register_id)
	if biome.viz_cache and biome.viz_cache.has_method("get_axis"):
		var axis = biome.viz_cache.get_axis(register_id)
		if axis is Dictionary:
			return {"north": str(axis.get("north", "")), "south": str(axis.get("south", ""))}
	return {}


func _accumulate_lindblad_harvest_infra(qc, register_id: int, emoji: String, drained_probability: float, biome_name: String = "") -> void:
	if not economy or not qc or register_id < 0 or emoji == "":
		return
	var q2c = EconomyConstants.get_quantum_to_credits(economy)
	var credits = max(0.0, drained_probability) * q2c
	if credits <= 0.0:
		return

	var accum = float(qc.get_register_infra_field(register_id, "lindblad_drain_accumulator", 0.0)) + credits
	if _verbose and Engine.get_process_frames() % 120 == 0:
		_verbose.debug("lindblad", "accum", "register %d %s=%.6f" % [register_id, emoji, accum])
	var whole_credits = int(accum)
	if whole_credits <= 0:
		qc.set_register_infra_field(register_id, "lindblad_drain_accumulator", accum)
		return

	accum -= whole_credits
	qc.set_register_infra_field(register_id, "lindblad_drain_accumulator", accum)
	# The channel's running total, read by its row on Commitments.
	qc.set_register_infra_field(register_id, "lindblad_credited_total",
			int(qc.get_register_infra_field(register_id, "lindblad_credited_total", 0)) + whole_credits)
	economy.add_resource(emoji, whole_credits, "lindblad_drain", biome_name)


func _is_rainbow_drain_mode() -> bool:
	return RuntimeEnv.flag("SW_RAINBOW_DRAIN_MODE", RAINBOW_DRAIN_MODE_DEFAULT)


func _harvest_rainbow_sink_flux(active_drain_biomes: Dictionary) -> void:
	if not economy:
		return
	for biome_name in active_drain_biomes.keys():
		var biome = active_drain_biomes[biome_name]
		if not biome or not biome.quantum_computer or not biome.quantum_computer.has_method("get_all_sink_fluxes"):
			continue
		var fluxes = biome.quantum_computer.get_all_sink_fluxes()
		if not (fluxes is Dictionary) or fluxes.is_empty():
			continue
		for emoji in fluxes.keys():
			var requested = maxf(0.0, float(fluxes.get(emoji, 0.0)))
			if requested <= 0.0:
				continue
			var consumed = requested
			if biome.quantum_computer.has_method("consume_sink_flux"):
				consumed = float(biome.quantum_computer.consume_sink_flux(str(emoji), requested))
			if consumed <= 0.0:
				continue
			var q2c = EconomyConstants.get_quantum_to_credits(economy)
			var credits = consumed * q2c
			var accum = float(lindblad_rainbow_accumulators.get(emoji, 0.0)) + credits
			var whole = int(accum)
			if whole > 0:
				economy.add_resource(str(emoji), whole, "lindblad_rainbow", str(biome_name))
				accum -= whole
			lindblad_rainbow_accumulators[emoji] = maxf(0.0, accum)


func _process_mushroom_composting(delta: float):
	# Passive composting: converts detritus → mushrooms based on planted mushroom count

	# Composting rate scales with number of planted mushrooms
	# Ratio: 2 detritus → 1 mushroom
	# A held world composts nothing (world_held: the pause and the past alike).
	if not economy or not grid or world_held():
		return

	# PERFORMANCE: Use cached mushroom count instead of iterating every frame
	if _mushroom_count_dirty:
		_cached_mushroom_count = 0
		for y in range(grid.grid_height):
			for x in range(grid.grid_width):
				var plot = grid.get_plot(Vector2i(x, y))
				if plot and plot.is_active() and plot.plot_type_name == "mushroom":
					_cached_mushroom_count += 1
		_mushroom_count_dirty = false

	if _cached_mushroom_count == 0:
		return  # No composting without mushrooms

	# Only compost if we have detritus
	var detritus_amount = economy.get_resource("🍂")
	if detritus_amount <= 0:
		return

	# Composting parameters
	const COMPOSTING_RATE = 1.0  # 1 detritus per second per mushroom
	const COMPOSTING_RATIO = 0.5  # 2 detritus → 1 mushroom

	# Calculate composting power (scales with mushroom count)
	var activation = min(1.0, float(_cached_mushroom_count) / 4.0)  # Full power at 4 mushrooms
	var detritus_per_frame = COMPOSTING_RATE * activation * delta

	# Accumulate fractional detritus
	if not has_meta("composting_accumulator"):
		set_meta("composting_accumulator", 0.0)

	var accumulator = get_meta("composting_accumulator") + detritus_per_frame

	# Only convert when we've accumulated at least 2 detritus (makes 1 mushroom)
	if accumulator < 2.0:
		set_meta("composting_accumulator", accumulator)
		return

	# Convert accumulated detritus → mushrooms at 2:1 ratio
	var detritus_to_convert = int(accumulator)
	var mushrooms_produced = int(detritus_to_convert * COMPOSTING_RATIO)

	if mushrooms_produced > 0:
		var detritus_consumed = mushrooms_produced * 2  # 2 detritus per mushroom

		# Perform the conversion
		if economy.remove_resource("🍂", detritus_consumed, "composting"):
			economy.add_resource("🍄", mushrooms_produced, "composting")
			# Reset accumulator, keeping remainder
			set_meta("composting_accumulator", accumulator - detritus_consumed)

			_verbose.debug("economy", "🍄", "Composting: %d 🍂 → %d 🍄 (%.1f%% activation, %d mushrooms planted)" % [detritus_consumed, mushrooms_produced, activation * 100, _cached_mushroom_count])
		else:
			# Conversion failed, keep accumulator for next frame
			set_meta("composting_accumulator", accumulator)


## GRID CONFIGURATION (Phase 2 → Single-Biome View → Quantum Instrument)
##
## NEW ARCHITECTURE: Each biome has N independent plots (dynamic).
## Only one biome visible at a time.
## Homerow keys select plots within the current biome.
##
## Grid dimensions are derived from:
##   width  = max plot count across loadable biomes (min 5)
##   height = number of explored biomes loaded into the farm

func _create_grid_config() -> GridConfig:
	# Create grid configuration - single source of truth for layout

	# Quantum Instrument Layout: dynamic grid
	# width  = max plot count across loadable biomes (min 5)
	# height = explored biomes count

	# Keyboard layout:
	# Homerow keys map to columns 0..N-1 (N=grid_width)
	var config = GridConfig.new()
	var explored_biomes = _get_loaded_biomes_in_order()
	if explored_biomes.is_empty():
		return null
	var grid_width = _get_max_biome_plot_count(explored_biomes)
	var grid_height = explored_biomes.size()
	config.grid_width = grid_width
	config.grid_height = grid_height

	# Build dynamic row maps based on explored biome order
	_rebuild_biome_row_maps(explored_biomes)

	# Create keyboard layout configuration
	var keyboard = KeyboardLayoutConfig.new()
	var homerow_keys = InputBindingRegistry.get_plot_keys()

	# Homerow → positions 0..N-1 (within active biome, y determined at runtime)
	var neutral_keys = []
	for i in range(grid_width):
		var key_label = homerow_keys[i] if i < homerow_keys.size() else str(i + 1)
		neutral_keys.append(key_label)
		var pos = Vector2i(i, 0)  # Default to y=0, remapped at runtime
		keyboard.action_to_position["plot_neutral_" + str(i)] = pos
		keyboard.position_to_label[pos] = key_label.to_upper()
		# Also add labels for other biome rows (same x grid_pos, different y)
		for biome_row in range(1, grid_height):
			keyboard.position_to_label[Vector2i(i, biome_row)] = key_label.to_upper()

	config.keyboard_layout = keyboard

	# =========================================================================
	# PLOT CONFIGURATIONS - N plots per biome, dynamic total
	# Each biome has independent quantum state and plots
	# =========================================================================

	for biome_name in explored_biomes:
		var biome_row = biome_row_map[biome_name]
		for i in range(grid_width):
			var plot = PlotConfig.new()
			plot.position = Vector2i(i, biome_row)
			plot.is_active = true
			plot.keyboard_label = neutral_keys[i].to_upper()
			plot.input_action = "plot_neutral_" + str(i)
			plot.biome_name = biome_name
			config.plots.append(plot)

			# Set up biome assignment
			config.biome_assignments[Vector2i(i, biome_row)] = biome_name

	return config


## The rows of the grid: the rows already laid keep their place (a plot sits on
## its row), then the charted places not yet laid follow in tree order, then any
## other biome the grid holds. Rows are the tree's charted places and nothing else
## decides which places exist.
func _get_loaded_biomes_in_order() -> Array[String]:
	var charted: Array[String] = world_tree.charted_names() if world_tree != null else []
	var loaded: Array[String] = []
	var laid: Array = row_biome_map.keys()
	laid.sort()
	for row in laid:
		var laid_name := str(row_biome_map[row])
		if laid_name in charted and _is_biome_loaded(laid_name) and laid_name not in loaded:
			loaded.append(laid_name)
	for biome_name in charted:
		if _is_biome_loaded(biome_name) and biome_name not in loaded:
			loaded.append(biome_name)
	if grid:
		for biome_name in grid.get_biome_names():
			if biome_name not in loaded:
				loaded.append(biome_name)
	return loaded


func _is_biome_loaded(biome_name: String) -> bool:
	# Check if a biome instance is loaded on this Farm.
	return grid != null and grid.get_biome(biome_name) != null


func _get_max_biome_plot_count(biome_names: Array[String]) -> int:
	# Compute max plot count across biome layouts (fallback to DEFAULT_PLOTS_PER_BIOME).
	var max_count = 0
	for bname in biome_names:
		var biome = _get_loaded_biome_ref(bname)
		if biome and biome.quantum_computer and biome.quantum_computer.register_map:
			var count = biome.quantum_computer.register_map.num_qubits
			if count > max_count:
				max_count = count
			continue
		# Fallback: use biome registry plot_layout if biome not loaded yet
		var biome_registry = load("res://Core/Biomes/BiomeRegistry.gd").new()
		var biome_data = biome_registry.get_by_name(name)
		if biome_data and "plot_layout" in biome_data:
			var count2 = biome_data.plot_layout.size()
			if count2 > max_count:
				max_count = count2
	if max_count <= 0:
		max_count = DEFAULT_PLOTS_PER_BIOME
	# Floor at the full ring so every biome always has empty injection slots up to 6 qubits;
	# cap at MAX_PLOTS_PER_BIOME. (grid_width = max(current qubits) alone is circular.)
	return clampi(max_count, DEFAULT_PLOTS_PER_BIOME, MAX_PLOTS_PER_BIOME)


func _get_loaded_biome_ref(biome_name: String):
	return grid.get_biome(biome_name) if grid else null


func _clear_loaded_biome_ref(biome_name: String) -> void:
	var meta_name = WorldBuilder.biome_meta_key(biome_name)
	if has_meta(meta_name):
		remove_meta(meta_name)


func _release_terminals_in_biome(biome_name: String) -> void:
	if not terminal_pool:
		return

	var terminals_to_release: Array = []
	for terminal in terminal_pool.get_all_terminals():
		if not terminal:
			continue
		var terminal_biome = str(terminal.bound_biome_name)
		if terminal_biome == biome_name:
			terminals_to_release.append(terminal)

	for terminal in terminals_to_release:
		if terminal_pool.has_method("release_terminal"):
			terminal_pool.release_terminal(terminal)
		else:
			terminal_pool.unbind_terminal(terminal)


func _liquidate_biome_resources(biome_name: String, biome) -> Dictionary:
	var out := {
		"flux_totals": {},
		"icon_totals": {},
		"total_flux_credits": 0,
		"total_icon_credits": 0,
		"total_credits": 0
	}
	if not biome or not biome.quantum_computer or not economy:
		return out

	var flux_to_credits = float(BalanceService.get_tuning_value(self, "flux_to_credits"))
	var removal_base_yield = float(BalanceService.get_tuning_value(self, "reap_base_yield")) * 0.5
	var qc = biome.quantum_computer

	var fluxes: Dictionary = qc.get_all_sink_fluxes() if qc.has_method("get_all_sink_fluxes") else {}
	for emoji in fluxes.keys():
		var raw_flux = float(fluxes.get(emoji, 0.0))
		var credits = int(raw_flux * flux_to_credits)
		if credits <= 0:
			continue
		economy.add_resource(str(emoji), credits, "cull_flux")
		out["flux_totals"][emoji] = int(out["flux_totals"].get(emoji, 0)) + credits
		out["total_flux_credits"] = int(out["total_flux_credits"]) + credits
	if qc.has_method("reset_sink_flux"):
		qc.reset_sink_flux()

	var mass_map = ProbeActions._resolve_mass_map_for_biome(biome)
	var by_emoji: Dictionary = mass_map.get("by_emoji", {})
	var total_mass = float(mass_map.get("total", 0.0))
	if total_mass > 0.0:
		for emoji in by_emoji.keys():
			var mass = float(by_emoji.get(emoji, 0.0))
			if mass <= 0.0:
				continue
			var mass_fraction = mass / total_mass
			var purity = ProbeActions._resolve_emoji_purity(biome, str(emoji))
			var credits = int(mass_fraction * removal_base_yield * maxf(purity, 0.25))
			if credits <= 0:
				continue
			economy.add_resource(str(emoji), credits, "cull_iconmap")
			out["icon_totals"][emoji] = int(out["icon_totals"].get(emoji, 0)) + credits
			out["total_icon_credits"] = int(out["total_icon_credits"]) + credits

	out["total_credits"] = int(out["total_flux_credits"]) + int(out["total_icon_credits"])
	out["biome_name"] = biome_name
	return out


func _rebuild_biome_row_maps(biome_list: Array[String]) -> void:
	# Rebuild row mappings based on explored biome order.
	biome_row_map.clear()
	row_biome_map.clear()
	for i in range(biome_list.size()):
		var biome_name = biome_list[i]
		biome_row_map[biome_name] = i
		row_biome_map[i] = biome_name


func refresh_grid_for_biomes() -> bool:
	# Rebuild grid_config and resize grid/terminal_pool when real biomes are loaded.
	var old_biomes := row_biome_map.duplicate()
	var new_config = _create_grid_config()
	if not new_config:
		push_error("Farm.refresh_grid_for_biomes(): no loaded biomes available")
		return false

	var resized = false
	if not grid_config or new_config.grid_width != grid_config.grid_width or new_config.grid_height != grid_config.grid_height:
		resized = true

	grid_config = new_config

	# A Cull packs the rows above it up one: what stands on a moved row moves with it.
	var move := _position_after_rows_moved.bind(old_biomes)
	var moved := _lift_off_moved_positions(move)

	if resized and grid:
		if grid.has_method("resize_grid"):
			grid.resize_grid(grid_config.grid_width, grid_config.grid_height)
		else:
			grid.grid_width = grid_config.grid_width
			grid.grid_height = grid_config.grid_height

		# Ensure plots exist for new positions
		for plot_cfg in grid_config.get_all_active_plots():
			grid.get_plot(plot_cfg.position)

		# Resize terminal pool to match new grid size
		if terminal_pool:
			terminal_pool.resize(grid_config.grid_width * grid_config.grid_height)

	_seat_on_moved_positions(moved)

	# A plot assigned to a biome on a row the biome has left is stale.
	if grid:
		var assigned: Dictionary = grid.get_plot_biome_assignments()
		for pos in assigned.keys():
			var owner_name := str(assigned[pos])
			if biome_row_map.has(owner_name) and int(biome_row_map[owner_name]) != int(pos.y):
				grid.clear_plot_biome_assignment(pos)

	# Re-assign plot-to-biome mappings (safe even if unchanged)
	if grid and grid.has_method("assign_plot_to_biome"):
		for pos in grid_config.biome_assignments:
			grid.assign_plot_to_biome(pos, grid_config.biome_assignments[pos])

	if resized:
		grid_resized.emit(grid_config)

	return resized


## A Cull packs the register list, and a plot's column is its register: what stood right of the
## culled column on its biome's row moves one left, so a register is held on one plot alone. The
## cursor stays where it is, on the register that slid under it.
func pack_register_columns(biome_name: String, removed: int) -> void:
	var move := _position_after_column_removed.bind(get_biome_row(biome_name), removed)
	_seat_on_moved_positions(_lift_off_moved_positions(move, true))


func _position_after_column_removed(pos: Vector2i, row: int, removed: int) -> Vector2i:
	if pos.y != row or pos.x < removed:
		return pos
	if pos.x == removed:
		return GridSentinel.INVALID_POSITION
	return Vector2i(pos.x - 1, pos.y)


## Every store keyed by a grid position follows `move` (old position -> new, or INVALID_POSITION
## when its place is gone), here, once: the probes, the plots' entanglement records, the fog, the
## biomes' bell-gate records and the instrument's selection. (Persistent gates ride on registers,
## not positions.) What it returns goes back on with _seat_on_moved_positions.
func _lift_off_moved_positions(move: Callable, cursor_stays := false) -> Dictionary:
	var lifted := {"probes": _lift_probes(move), "links": _lift_entanglement(move)}
	_follow_fog(move)
	_follow_bell_gates_and_selection(move, cursor_stays)
	return lifted


func _seat_on_moved_positions(lifted: Dictionary) -> void:
	_seat_probes(lifted["probes"])
	_seat_entanglement(lifted["links"])


## Where a position laid under the old rows stands now: its column, on the row its
## biome has today. INVALID_POSITION when the biome is gone, the position itself
## when the old rows held no biome there.
func _position_after_rows_moved(pos: Vector2i, old_biomes: Dictionary) -> Vector2i:
	var owner_name := str(old_biomes.get(pos.y, ""))
	if owner_name == "":
		return pos
	if not biome_row_map.has(owner_name):
		return GridSentinel.INVALID_POSITION
	return Vector2i(pos.x, int(biome_row_map[owner_name]))


## Take every probe whose place moved off its old plot, before the grid is
## resized (the old plots are still addressable). Returns [{terminal, pos}].
func _lift_probes(move: Callable) -> Array:
	var lifted: Array = []
	if grid == null or terminal_pool == null:
		return lifted
	for terminal in terminal_pool.get_bound_terminals():
		var from: Vector2i = terminal.grid_position
		if from == GridSentinel.INVALID_POSITION:
			continue
		var to: Vector2i = move.call(from)
		if to == from or to == GridSentinel.INVALID_POSITION:
			continue
		var plot = grid.get_plot(from)
		if plot and plot.terminal == terminal:
			plot.terminal = null
		lifted.append({"terminal": terminal, "pos": to})
	return lifted


func _seat_probes(lifted: Array) -> void:
	for move in lifted:
		var terminal = move["terminal"]
		var to: Vector2i = move["pos"]
		terminal.grid_position = to
		var plot = grid.get_plot(to) if grid != null else null
		if plot:
			plot.terminal = terminal
		terminal.state_changed.emit(terminal)


## The fog is cosmetic and keyed by position: it follows its plot.
func _follow_fog(move: Callable) -> void:
	var followed: Dictionary = {}
	for pos in revealed_plots:
		var to: Vector2i = move.call(pos)
		if to != GridSentinel.INVALID_POSITION:
			followed[to] = true
	revealed_plots = followed


## The plots' entanglement records, keyed by plot and so by the position the plot stands at. When any
## position moved: every record is read as a pair of positions, both ends remapped, and cleared off
## the old plots (returned for _seat_entanglement, after the grid is resized).
func _lift_entanglement(move: Callable) -> Array:
	var links: Array = []
	if grid == null:
		return links
	var plots: Dictionary = grid.get_all_plots()
	var any_moved := false
	for pos in plots:
		if move.call(pos) != pos:
			any_moved = true
			break
	if not any_moved:
		return links
	var position_of: Dictionary = {}
	for pos in plots:
		position_of[plots[pos].plot_id] = pos
	for pos in plots:
		var plot = plots[pos]
		if plot.entangled_plots.is_empty():
			continue
		var from: Vector2i = move.call(pos)
		if from != GridSentinel.INVALID_POSITION:
			for partner_id in plot.entangled_plots:
				if not position_of.has(partner_id):
					continue
				var to: Vector2i = move.call(position_of[partner_id])
				if to != GridSentinel.INVALID_POSITION:
					links.append({"from": from, "to": to, "strength": float(plot.entangled_plots[partner_id])})
		plot.entangled_plots.clear()
	return links


func _seat_entanglement(links: Array) -> void:
	if grid == null:
		return
	for link in links:
		var plot = grid.get_plot(link["from"])
		var partner = grid.get_plot(link["to"])
		if plot != null and partner != null and plot.has_method("add_entanglement"):
			plot.add_entanglement(partner.plot_id, float(link["strength"]))


## The biomes' bell-gate records are positions, and so is the instrument's selection (the plot it
## last picked and the plots it has checked): they follow their plot; a place that is gone takes
## its records and its picks with it (the cursor alone stays put when `cursor_stays`).
func _follow_bell_gates_and_selection(move: Callable, cursor_stays: bool) -> void:
	if grid != null:
		for biome in grid.get_all_biomes().values():
			if not ("bell_gates" in biome):
				continue
			var kept: Array = []
			for gate in biome.bell_gates:
				var moved_gate: Array = []
				for pos in gate:
					var to: Vector2i = move.call(pos)
					if to != GridSentinel.INVALID_POSITION:
						moved_gate.append(to)
				if moved_gate.size() == gate.size():
					kept.append(moved_gate)
			biome.bell_gates = kept
	if instrument == null:
		return
	var selected: Vector2i = instrument.last_selected_position
	if selected != GridSentinel.INVALID_POSITION:
		var moved_to: Vector2i = move.call(selected)
		if moved_to != GridSentinel.INVALID_POSITION or not cursor_stays:
			selected = moved_to
	var checked: Array[Vector2i] = []
	for pos in instrument.checked_plots:
		var to: Vector2i = move.call(pos)
		if to != GridSentinel.INVALID_POSITION:
			checked.append(to)
	instrument.follow_moved_positions(selected, checked)


func get_biome_row(biome_name: String) -> int:
	# Get the row (y-coordinate) for a biome
	return biome_row_map.get(biome_name, 0)


func get_biome_for_row(row: int) -> String:
	# Get the biome name for a row (y-coordinate)
	return row_biome_map.get(row, "")


## Public API - Game Operations

## The whole gate of a Chart on this node, as data: the tree's own refusals
## (unknown node, parent not charted, door closed, depth cap, incorporation),
## the slots, and the price. The one reader of the chip, the validator and
## Farm.chart. {ok, node_id, name, price, entered?} or {ok: false, error,
## message, node_id, name, price, short?}.
func can_chart(node_id: String) -> Dictionary:
	if world_tree == null:
		return {"ok": false, "error": "no_tree", "message": "The world tree is not built", "node_id": node_id}
	var gate: Dictionary = world_tree.can_chart(node_id, self)
	var biome_name := str(world_tree.nodes.get(node_id, {}).get("name", ""))
	if not bool(gate.get("ok", false)):
		return {"ok": false, "error": gate.get("error", "blocked"), "message": gate.get("message", "Chart blocked"),
			"node_id": node_id, "name": biome_name, "price": {}}
	if world_tree.is_charted(node_id):
		return {"ok": true, "node_id": node_id, "name": biome_name, "price": {}, "entered": true}
	var price: Dictionary = world_tree.price(node_id)

	var cost_gate: Dictionary = ActionCostRuntime.preflight_action(self, "chart", {"price": price})
	if not bool(cost_gate.get("ok", false)):
		return {"ok": false, "error": "insufficient_funds", "short": true,
			"message": "Chart %s %s" % [biome_name, str(cost_gate.get("message", "needs more than you hold"))],
			"node_id": node_id, "name": biome_name, "price": price}
	return {"ok": true, "node_id": node_id, "name": biome_name, "price": price}


## Whether a place's door is open: generated insides and boot rows always are;
## an authored place opens when one of its door beats has fired, its arc quest
## is not yet claimed or dismissed, and the beat is live (QuestManager); or
## while a live quest or offer asks for berries in its country.
func door_is_open(node_id: String) -> bool:
	if world_tree == null or not world_tree.nodes.has(node_id):
		return false
	if not world_tree.is_authored(node_id):
		return true
	var beats: Array = world_tree.door_beats(node_id)
	if "boot" in beats:
		return true
	var qm = InstrumentLocator.resolve_quest_manager(self, self)
	for beat_id in beats:
		if not story_flags_fired.has(str(beat_id)):
			continue
		if qm != null and qm.has_method("flag_door_is_resolved") \
				and bool(qm.flag_door_is_resolved(str(beat_id))):
			continue
		if qm != null and qm.has_method("flag_is_live") and not bool(qm.flag_is_live(str(beat_id))):
			continue
		return true
	# Live berry country: a quest asking for berries there opens its door.
	var want := str(world_tree.nodes[node_id].get("name", ""))
	if qm != null:
		var berry_q: Array = []
		if "active_quests" in qm:
			for q in qm.active_quests.values():
				if q is Dictionary:
					berry_q.append(q)
		if qm.has_method("get_story_offers"):
			for q in qm.get_story_offers():
				if q is Dictionary:
					berry_q.append(q)
		for q in berry_q:
			for pred in q.get("state_predicates", []):
				if pred is Dictionary and str(pred.get("type", "")) == "berry_consumed_count_gte" \
						and str(pred.get("biome", "")).strip_edges() == want:
					return true
	return false


## The T ring: the places that sit beside the one you stand in, one entry per
## ring key (empty at the root, which has no parent).
func parent_ring() -> Array:
	if world_tree == null:
		return []
	var up := world_tree.parent(world_tree.current())
	return world_tree.ring(up) if up != "" else []


## The node behind a register of a graph: what Chart opens when the cursor
## is on that plot ("" when the graph has no such register).
func node_at_cursor(biome_name: String, register_id: int) -> String:
	if world_tree == null or register_id < 0:
		return ""
	var graph_id: String = world_tree.node_for_biome(biome_name)
	return world_tree.node_at(graph_id, register_id) if graph_id != "" else ""


## The places whose door is open and that are not charted yet, in story-flag
## file order, then the berry doors. What the banner and the guide point at;
## Chart itself always acts on the node under the cursor.
func open_doors() -> Array[String]:
	var out: Array[String] = []
	if world_tree == null:
		return out
	var qm = InstrumentLocator.resolve_quest_manager(self, self)
	var beats: Array[String] = []
	if qm != null and qm.has_method("get_all_story_flags"):
		for flag in qm.get_all_story_flags():
			if flag is Dictionary:
				beats.append(str(flag.get("id", "")))
	for row in CampaignRuntime.tree_rows():
		if not (row is Dictionary):
			continue
		for beat in row.get("door", []):
			if not beats.has(str(beat)):
				beats.append(str(beat))
	var seen: Dictionary = {}
	for beat_id in beats:
		var name := CampaignRuntime.door_for(beat_id)
		var id := world_tree.node_for_biome(name) if name != "" else ""
		if id == "" or seen.has(id) or world_tree.is_charted(id):
			continue
		if world_tree.door_beats(id).has("boot") or not story_flags_fired.has(beat_id):
			continue
		if door_is_open(id):
			seen[id] = true
			out.append(id)
	for row in CampaignRuntime.tree_rows():
		if not (row is Dictionary):
			continue
		var id2 := world_tree.node_for_biome(str(row.get("name", "")))
		if id2 == "" or seen.has(id2) or world_tree.is_charted(id2) or world_tree.door_beats(id2).has("boot"):
			continue
		if door_is_open(id2):
			seen[id2] = true
			out.append(id2)
	return out


## The name of the first open, uncharted door (or "").
func open_door_name() -> String:
	var doors := open_doors()
	return str(world_tree.nodes[doors[0]].get("name", "")) if not doors.is_empty() else ""


## Cull's gate, as data. The register under the cursor of a graph is a node of
## the world tree; the tree says whether it may go (the root, the place you stand
## in or under, a register an authored place hangs from), and the graph says the
## rest: a cursor on a plot, and a graph keeps its last icon. A refusal carries
## its WorldTree.REFUSALS key as `error`.
func can_cull(biome_name: String, register_id: int) -> Dictionary:
	if world_tree == null:
		return {"ok": false, "error": "no_tree", "message": "The world tree is not built"}
	var graph_id := world_tree.node_for_biome(biome_name)
	if graph_id == "":
		return {"ok": false, "error": "unknown_world", "message": WorldTree.REFUSALS["unknown_world"] % biome_name}
	var biome = _get_loaded_biome_ref(biome_name)
	var rm = biome.quantum_computer.register_map if biome != null and biome.quantum_computer != null else null
	if rm == null or register_id < 0 or register_id >= int(rm.num_qubits):
		return {"ok": false, "error": "cull_no_target", "message": WorldTree.REFUSALS["cull_no_target"]}
	var node_id := world_tree.node_at(graph_id, register_id)
	var code := world_tree.cull_code(node_id)
	if code != "":
		return {"ok": false, "error": code, "node_id": node_id, "message": world_tree.cull_refusal(node_id)}
	if int(rm.num_qubits) < 2:
		return {"ok": false, "error": "cull_last", "node_id": node_id, "message": WorldTree.REFUSALS["cull_last"]}
	return {"ok": true, "node_id": node_id, "graph_id": graph_id, "biome_name": biome_name, "register": register_id,
		"charted": world_tree.is_charted(node_id)}


## The one liquidation function: close a node and everything charted inside it,
## deepest first. Each built place pays out its flux and mass, loses its probes,
## and leaves the grid and the batcher; the node (and every charted place under
## it) is charted no more. Authored nodes stay in the tree; only Cull removes one.
func close_inside(node_id: String) -> Dictionary:
	if world_tree == null or not world_tree.nodes.has(node_id):
		return {"success": false, "error": "unknown_world", "message": WorldTree.REFUSALS["unknown_world"] % node_id}
	var total := {"flux_totals": {}, "icon_totals": {}, "total_flux_credits": 0,
		"total_icon_credits": 0, "total_credits": 0, "biome_name": str(world_tree.nodes[node_id].get("name", ""))}
	var closed_names: Array[String] = []
	for id in world_tree.close(node_id):
		release_chart_probe(id)
		var name := str(world_tree.nodes[id].get("name", ""))
		var biome = _get_loaded_biome_ref(name)
		if biome == null:
			continue
		_merge_liquidation(total, _unbuild_biome(name, biome))
		closed_names.append(name)
	refresh_grid_for_biomes()
	_emit_state_changed()
	world_tree_changed.emit()
	return {"success": true, "closed": closed_names, "liquidation": total}


## Pay out a built place and take it out of the grid and the batcher.
func _unbuild_biome(biome_name: String, biome) -> Dictionary:
	var liquidation := _liquidate_biome_resources(biome_name, biome)
	_release_terminals_in_biome(biome_name)
	biome_removed.emit(biome_name)
	if biome_evolution_batcher and biome_evolution_batcher.has_method("unregister_biome"):
		biome_evolution_batcher.unregister_biome(biome)
	if grid and grid.has_method("unregister_biome"):
		grid.unregister_biome(biome_name)
	_clear_loaded_biome_ref(biome_name)
	_loaded_biome_count = maxi(0, _loaded_biome_count - 1)
	if is_instance_valid(biome):
		biome.queue_free()
	return liquidation


## A place an older save charted that the world has no row for: built at load so
## its saved state has somewhere to land, closed by close_unplaced_biomes.
func note_unplaced_biome(biome_name: String) -> void:
	if biome_name not in _unplaced_biomes:
		_unplaced_biomes.append(biome_name)


## Close those places with the usual payout. Returns the names closed.
func close_unplaced_biomes() -> Array[String]:
	var closed: Array[String] = []
	for biome_name in _unplaced_biomes:
		var biome = _get_loaded_biome_ref(biome_name)
		if biome == null:
			continue
		_unbuild_biome(biome_name, biome)
		closed.append(biome_name)
	_unplaced_biomes.clear()
	if not closed.is_empty():
		refresh_grid_for_biomes()
		_emit_state_changed()
	return closed


func _merge_liquidation(total: Dictionary, part: Dictionary) -> void:
	for key in ["flux_totals", "icon_totals"]:
		for emoji in part.get(key, {}):
			total[key][emoji] = int(total[key].get(emoji, 0)) + int(part[key][emoji])
	for key in ["total_flux_credits", "total_icon_credits", "total_credits"]:
		total[key] = int(total[key]) + int(part.get(key, 0))


## Chart: the one way into a graph. Gate, price, pay, build the inside, stand
## in it. A node that is already charted is a free step inside.
func chart(node_id: String) -> Dictionary:
	var gate: Dictionary = can_chart(node_id)
	if not bool(gate.get("ok", false)):
		return {"success": false, "blocked": true, "error": gate.get("error", "blocked"),
			"message": gate.get("message", "Chart blocked"), "short": bool(gate.get("short", false)),
			"node_id": node_id, "biome_name": gate.get("name", "")}
	var biome_name := str(gate.get("name", ""))
	if bool(gate.get("entered", false)):
		var stepped := stand_in(node_id)
		if not bool(stepped.get("success", false)):
			return stepped
		return {"success": true, "entered": true, "paid": {}, "node_id": node_id, "biome_name": biome_name,
			"depth": world_tree.depth(node_id), "active_path": world_tree.path.duplicate(), "cost": {}}
	var price: Dictionary = gate.get("price", {})
	# Pay before anything is built or entered: a Chart that cannot pay changes nothing.
	if not ActionCostRuntime.commit_cost(self, price, "chart"):
		return {"success": false, "error": "cost_commit_failed", "node_id": node_id, "biome_name": biome_name,
			"message": "Chart %s failed: unable to spend cost." % biome_name}
	var restored := restore_charted(node_id)
	if not bool(restored.get("success", false)):
		return restored
	var stood := stand_in(node_id)
	if not bool(stood.get("success", false)):
		return stood
	world_tree_changed.emit()
	return {"success": true, "entered": false, "paid": price, "cost": price, "node_id": node_id,
		"biome_name": biome_name, "depth": world_tree.depth(node_id), "active_path": world_tree.path.duplicate(),
		"message": "Charted %s!" % biome_name}


## Up: a free step out to the graph that holds this one.
func go_up() -> Dictionary:
	if world_tree == null:
		return {"success": false, "error": "no_tree", "message": "The world tree is not built"}
	var here := world_tree.current()
	var up := world_tree.parent(here)
	if up == "":
		return {"success": false, "error": "at_root", "message": "The root has no parent."}
	var result := stand_in(up)
	if bool(result.get("success", false)):
		result["left_world_id"] = here
		result["parent_world_id"] = up
		world_tree_changed.emit()
	return result


## Step to the place that sits beside this one on the parent ring (T = ring
## index 0 .. P = 5). Refuses at the root, on an empty key, on a place that is
## not charted yet, and on the place you already stand in.
func step_to_sibling(index: int) -> Dictionary:
	if world_tree == null:
		return {"success": false, "error": "no_tree", "message": "The world tree is not built"}
	var up := world_tree.parent(world_tree.current())
	if up == "":
		return {"success": false, "error": "at_root", "message": "The root has no parent."}
	for entry in world_tree.ring(up):
		if int(entry.get("register", -1)) != index:
			continue
		var node_id := str(entry.get("node_id", ""))
		if not bool(entry.get("charted", false)):
			return {"success": false, "error": "uncharted", "message": "Chart it from the place above: Up, then Chart."}
		if node_id == world_tree.current():
			return {"success": false, "error": "here", "message": "You are already in %s." % str(entry.get("name", ""))}
		return stand_in(node_id)
	return {"success": false, "error": "empty", "message": "Nothing sits on that key."}


## The one mover: the only thing that changes where you stand. Refuses a node
## that is not charted.
func stand_in(node_id: String) -> Dictionary:
	if world_tree == null or not world_tree.nodes.has(node_id):
		return {"success": false, "error": "unknown_world", "message": WorldTree.REFUSALS["unknown_world"] % node_id}
	if not world_tree.is_charted(node_id):
		return {"success": false, "error": "uncharted", "message": WorldTree.REFUSALS["uncharted"]}
	var biome_name := str(world_tree.nodes[node_id].get("name", ""))
	var abm = _get_active_biome_router()
	if abm == null:
		return {"success": false, "error": "no_router", "message": "ActiveBiomeManager not available"}
	var to_path: Array = world_tree.path_to(node_id)
	world_tree.path = to_path
	abm._apply_active(biome_name)
	return {"success": true, "node_id": node_id, "biome_name": biome_name, "depth": world_tree.depth(node_id),
		"active_path": world_tree.path.duplicate()}


## Build the world a tree node stands for and register it with the grid and
## the batcher. Idempotent: a world that is already built is returned as it is.
## Authored nodes load from the registry; a generated node materializes from
## its stored seed. It builds, it does not pay and it does not stand you in it.
func build_inside(node_id: String) -> Node:
	if world_tree == null or not world_tree.nodes.has(node_id):
		return null
	var node: Dictionary = world_tree.nodes[node_id]
	var biome_name := str(node.get("name", ""))
	if grid != null and grid.has_biome(biome_name):
		return grid.get_biome(biome_name)
	var boot_runtime = get_node_or_null("/root/BootManager")
	if boot_runtime == null:
		push_error("BootManager not found")
		return null
	# The grid is sized for the new inside before it is installed.
	refresh_grid_for_biomes()
	if bool(node.get("authored", false)):
		var result: Dictionary = boot_runtime.load_biome(biome_name, self)
		if not bool(result.get("success", false)):
			push_error("Failed to load biome '%s': %s" % [biome_name, str(result.get("message", "Unknown error"))])
			return null
		return grid.get_biome(biome_name)
	var mat: Dictionary = ProceduralIconBiome.materialize(node.get("seed", {}), biome_name, self)
	if not bool(mat.get("success", false)):
		push_warning("Inner world %s did not build: %s" % [biome_name, str(mat.get("error", ""))])
		return null
	var installed: Dictionary = boot_runtime.install_biome(biome_name, mat.get("biome"), self)
	if not bool(installed.get("success", false)):
		push_warning("Inner world %s did not install: %s" % [biome_name, str(installed.get("message", ""))])
		return null
	return grid.get_biome(biome_name)


## The one path that makes a node charted: build it, mark it. Chart calls it
## after paying; save load, the campaign fixture and the rig's seed verb call it
## with no gate and no price (they restore a state, they do not play).
func restore_charted(node_id: String) -> Dictionary:
	if world_tree == null or not world_tree.nodes.has(node_id):
		return {"success": false, "error": "unknown_world", "message": WorldTree.REFUSALS["unknown_world"] % node_id}
	var biome = build_inside(node_id)
	var biome_name := str(world_tree.nodes[node_id].get("name", ""))
	if biome == null:
		return {"success": false, "error": "build_failed", "biome_name": biome_name,
			"message": "The world inside %s did not build." % biome_name}
	world_tree.mark_charted(node_id)
	hold_chart_probe(node_id)
	return {"success": true, "node_id": node_id, "biome_name": biome_name}


## A charted icon stays attended: the chart holds a probe on the register of
## the parent graph the icon hangs from, so the inside always has a reading
## from its parent and keeps evolving when you leave. A register that is
## already attended is marked, not bound twice. The root hangs from nothing,
## so nothing is held for it. Derived on every chart, never saved.
func hold_chart_probe(node_id: String) -> void:
	var held := _chart_probe_spot(node_id)
	if held.is_empty() or terminal_pool == null:
		return
	var register := int(held["register"])
	var parent_name := str(held["parent_name"])
	var terminal = terminal_pool.get_terminal_for_register(register, parent_name)
	if terminal == null:
		terminal = terminal_pool.get_unbound_terminal()
		if terminal == null:
			push_warning("Chart: no free probe to hold %s on %s" % [node_id, parent_name])
			return
		var biome = grid.get_biome(parent_name)
		var pair: Dictionary = biome.get_register_emoji_pair(register) if biome.has_method("get_register_emoji_pair") else {}
		if not terminal_pool.bind_terminal(terminal, register, parent_name, pair):
			return
		var row := get_biome_row(parent_name)
		terminal.grid_position = Vector2i(register, row) if row >= 0 else GridSentinel.INVALID_POSITION
		if terminal.grid_position != GridSentinel.INVALID_POSITION and grid != null:
			var plot = grid.get_plot(terminal.grid_position)
			if plot:
				plot.terminal = terminal
			reveal_plot(terminal.grid_position)
	terminal.held_by_chart = true


## The chart holds a probe for every charted place (a load re-derives them).
func hold_chart_probes() -> void:
	if world_tree == null:
		return
	for id in world_tree.charted_ids():
		hold_chart_probe(id)


## Let go of the probe the chart holds for this node (Cull closing it).
func release_chart_probe(node_id: String) -> void:
	var held := _chart_probe_spot(node_id)
	if held.is_empty() or terminal_pool == null:
		return
	var terminal = terminal_pool.get_terminal_for_register(int(held["register"]), str(held["parent_name"]))
	if terminal == null or not bool(terminal.held_by_chart):
		return
	# Letting go never throws a bank away: pay it out first, as Gather does.
	if economy != null and terminal.has_banked():
		var bank: Dictionary = terminal.banked_totals()
		for e in bank:
			economy.add_resource(str(e), int(bank[e]), "pop")
		terminal.strikes.clear()
		terminal.state_changed.emit(terminal)
	if terminal.grid_position != GridSentinel.INVALID_POSITION and grid != null:
		var plot = grid.get_plot(terminal.grid_position)
		if plot and plot.terminal == terminal:
			plot.terminal = null
	terminal_pool.release_terminal(terminal)


## The register of the built parent graph a node hangs from, {} when there is
## none (the root, a parent that is not built, a register that moved away).
func _chart_probe_spot(node_id: String) -> Dictionary:
	if world_tree == null or grid == null or not world_tree.nodes.has(node_id):
		return {}
	var parent_id := world_tree.parent(node_id)
	if parent_id == "":
		return {}
	var parent_name := str(world_tree.nodes[parent_id].get("name", ""))
	if not grid.has_biome(parent_name):
		return {}
	var register := world_tree.register_of(node_id)
	if register < 0:
		return {}
	return {"register": register, "parent_name": parent_name}


## Seat every word the tree's rows promise into the graph that holds it: a row
## whose seat is boot, or a beat that has fired, and whose parent graph is
## built. Idempotent (a pair already seated is found, not seated twice).
func seat_due_doors() -> void:
	if world_tree == null or instrument == null:
		return
	for row in CampaignRuntime.tree_rows():
		if not (row is Dictionary):
			continue
		var parent_name := str(row.get("parent", ""))
		var seat := str(row.get("seat", ""))
		if parent_name == "" or seat == "" or (seat != "boot" and not story_flags_fired.has(seat)):
			continue
		if grid == null or not grid.has_biome(parent_name):
			continue
		var poles := str(row.get("path", [""]).back()).split("/")
		if poles.size() != 2:
			continue
		var seated: Dictionary = instrument.seat_icon(parent_name, str(poles[0]), str(poles[1]))
		if bool(seated.get("success", false)) and not bool(seated.get("already_seated", false)):
			world_tree_changed.emit()


func entangle_plots(pos1: Vector2i, pos2: Vector2i, bell_state: String = "phi_plus") -> bool:
	# Create entanglement between two plots with specified Bell state

	# Args:
	# pos1: Grid grid_pos of first plot
	# pos2: Grid grid_pos of second plot
	# bell_state: "phi_plus" (same correlation), "psi_plus" (opposite correlation)

	# Returns:
	# bool: True if successful, False if failed

	# Emits: plots_entangled signal on success
	if not grid:
		return false

	var plot1 = grid.get_plot(pos1)
	var plot2 = grid.get_plot(pos2)

	if not plot1 or not plot1.is_active():
		return false

	if not plot2 or not plot2.is_active():
		return false

	var result = grid.create_entanglement(pos1, pos2, bell_state)

	if result:
		plots_entangled.emit(pos1, pos2, bell_state)
		_emit_state_changed()
		return true
	else:
		return false

func get_plot(grid_pos: Vector2i):
	# Get plot at given grid grid_pos (returns FarmPlot or subclass)
	if grid:
		return grid.get_plot(grid_pos)
	return null


func get_state() -> Dictionary:
	# Get complete game state snapshot for serialization
	if not grid or not economy:
		return {}

	var state = {
		"economy": economy.get_all_resources(),
		"plots": []
	}

	# Collect all plot states
	for y in range(grid.grid_height):
		for x in range(grid.grid_width):
			var pos = Vector2i(x, y)
			var plot = grid.get_plot(pos)
			if plot:
				state["plots"].append({
					"position": pos,
					"is_planted": plot.is_active(),
					"emoji": plot.get_semantic_emoji() if plot.is_active() else ""
				})

	return state


## Private Helpers - Biome Access

func _ensure_iconregistry() -> void:
	# Ensure IconRegistry exists in harnesses that bypass normal autoload boot.

	# In normal gameplay: IconRegistry is autoload at /root/IconRegistry
	# In script/headless harnesses: create a local root child if needed
	var icon_registry = _get_icon_registry_autoload()
	if icon_registry:
		# Already exists (normal game mode)
		return

	# Harness mode: create IconRegistry on demand
	var IconRegistryScript = load("res://Core/Factions/IconRegistry.gd")
	if not IconRegistryScript:
		push_error("Failed to load IconRegistry.gd!")
		return

	icon_registry = IconRegistryScript.new()
	icon_registry.name = "IconRegistry"
	# Use get_tree() if available, otherwise just initialize locally
	var tree = get_tree()
	if tree and tree.root:
		tree.root.add_child(icon_registry)
		icon_registry._ready()  # Trigger initialization
		if _verbose:
			_verbose.info("test", "✓", "Test mode: IconRegistry initialized with %d icons" % icon_registry.atoms.size())
	else:
		# Headless mode without scene tree - just initialize locally
		icon_registry._ready()
		if _verbose:
			_verbose.info("test", "✓", "Headless mode: IconRegistry initialized with %d icons" % icon_registry.atoms.size())


func _emit_state_changed() -> void:
	# Emit state_changed signal with current game state
	state_changed.emit(get_state())


func _on_economy_changed(_value) -> void:
	# Handle economy signal
	_emit_state_changed()
