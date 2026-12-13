class_name PlotGridDisplay
extends Control
const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")

# Preload PlotTile to ensure it's available for instantiation

# Access autoload safely (avoids compile-time errors)
@onready var _verbose = get_node_or_null("/root/VerboseConfig")

## INPUT CONTRACT (Layer 3 - Mouse Drag Selection)
## ═══════════════════════════════════════════════════════════════
## PHASE: _input() - Runs after QuantumInstrumentInput
## HANDLES: InputEventMouseButton, InputEventMouseMotion, InputEventScreenTouch
## PURPOSE: Multi-plot drag selection across the grid
## CONSUMES: ONLY when click/touch IS on a plot tile
## PASSES: All clicks NOT on plot tiles → allows bubble taps to reach Layer 5
## CRITICAL: Must NOT block non-plot clicks
## ═══════════════════════════════════════════════════════════════
##
## PlotGridDisplay - Visual representation of parametric plot grid around biomes
## Creates and manages PlotTile instances positioned in oval rings around biome centers
## Handles selection, planting visualization, and signal updates
##
## Architecture: Plots are the FOUNDATION (fixed parametric positions)

# Single-biome view: Only show tiles for the active biome
var active_biome_router: Node = null

# References
var farm: Node = null
var ui_controller: Node = null
var layout_manager: Node = null
var grid_config: GridConfig = null  # Grid configuration (Phase 7)
var biomes: Dictionary = {}  # biome_name -> BiomeBase (injected via layout manager)
var _plot_ring_active: bool = false  # WASD cursor is on the plot ring
var instrument_input: Node = null  # QII back-ref (set by QII.inject_plot_grid_display) — tile taps route through it

# Plot tiles (Vector2i -> PlotTile)
var tiles: Dictionary = {}

# Parametric positioning - SINGLE source of truth
var layout_calculator: BiomeLayoutCalculator = null
var classical_plot_positions: Dictionary = {}  # Vector2i (grid) → Vector2 (screen position)
var _biome_registry: BiomeRegistry = null

# Multi-select management (INLINED - no separate SelectionManager)
var selected_plots: Dictionary = {}  # Vector2i -> true (which plots are selected)

# Also track last single-click for operations
var current_selection: Vector2i = Vector2i.ZERO

# Drag/swipe selection state
var is_dragging: bool = false
var drag_plots: Dictionary = {}  # Plots touched during this drag
var drag_start_pos: Vector2i = GridSentinel.INVALID_POSITION
var _touch_index: int = -1  # finger driving a touch drag (-1 = none)
var _touch_origin: Vector2 = Vector2.ZERO
var _press_msec: int = 0  # when the left button went down on a plot (hold detection)
var _hold_fired_stamp: int = -1  # _press_msec of the press whose hold already fired
var _touch_dragging: bool = false  # finger has moved past the tap threshold
const TOUCH_DRAG_MIN_MOVEMENT: float = 30.0  # == TouchInputManager.TAP_MAX_MOVEMENT
var _skip_next_click: bool = false  # Skip click handler after multi-plot drag

# Signals for selection state changes
signal selection_count_changed(count: int)
signal plot_selection_changed(position: Vector2i, is_selected: bool)  # NEW: individual plot selection
signal plot_positions_changed(positions: Dictionary, biome_name: String)

# Rejection effects (for visual feedback when actions are rejected)
var rejection_effects: Array[Dictionary] = []  # [{grid_pos, start_time, reason}]
const REJECTION_EFFECT_DURATION = 1.0  # How long the effect lasts (seconds)
var time_accumulator: float = 0.0


func _ready():
	# Initialize plot grid display with parametric positioning
	_verbose.debug("ui", "🌾", "PlotGridDisplay._ready() called (Instance: %s, child_count before: %d)" % [get_instance_id(), get_child_count()])

	# Add to group for discovery by BathQuantumViz
	add_to_group("plot_grid_display")

	# Safety check: if tiles already exist, DON'T recreate them
	if tiles.size() > 0:
		_verbose.warn("ui", "⚠️", "WARNING: PlotGridDisplay._ready() called but tiles already exist! tile_count=%d" % tiles.size())
		_verbose.warn("ui", "", "This suggests _ready() was called multiple times on the same instance!")
		return

	# Configure this Control for absolute positioning
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = false  # Allow tiles to extend beyond container (they're spread around field)

	# Initialize selection (inlined - no separate manager)
	selected_plots = {}

	# BOOT SEQUENCE: Dependencies are pre-injected BEFORE add_child() in BootManager.
	# Tile creation is deferred to _ready() so we have accurate viewport/transform info.
	# Dependencies should be available when _ready() runs.
	if tiles.size() > 0:
		# Tiles already exist (hot-reload or double-init)
		_verbose.info("ui", "✅", "PlotGridDisplay ready - %d tiles already exist" % tiles.size())
		set_process(true)
		return

	# Check dependencies
	if grid_config == null:
		_verbose.debug("ui", "⏳", "PlotGridDisplay._ready(): grid_config not injected yet")
		return
	if biomes.is_empty():
		_verbose.debug("ui", "⏳", "PlotGridDisplay._ready(): biomes not injected yet")
		return
	if not layout_calculator:
		_verbose.debug("ui", "⏳", "PlotGridDisplay._ready(): layout_calculator not injected yet")
		return

	# All dependencies available - create tiles first, then position them
	# 1. Create tiles (no positioning yet - layout may not be ready)
	_create_tiles()

	# 2. Connect to ActiveBiomeManager and position tiles for initial biome
	# This uses the SAME path as biome switching (unified positioning)
	_connect_to_biome_router()

	_verbose.info("ui", "✅", "PlotGridDisplay ready - %d tiles created (clean boot)" % tiles.size())

	# TouchInputManager connection now happens in _create_tiles() after tiles are created

	# Enable processing for rejection effects animation
	set_process(true)




func show_rejection_effect(action: String, grid_pos: Vector2i, reason: String) -> void:
	# Show visual feedback when an action is rejected at a plot
	#
	# Creates a red pulsing circle effect at the plot position.
	#
	# Args:
	# action: What action was rejected (e.g., "build_wheat")
	# grid_pos: Grid position where the rejection occurred
	# reason: Why the action was rejected
	rejection_effects.append({
		"grid_pos": grid_pos,
		"start_time": time_accumulator,
		"reason": reason
	})
	queue_redraw()  # Trigger immediate visual update


func inject_grid_config(config: GridConfig) -> void:
	# Inject grid configuration - tiles will be created after biomes are injected
	if not config:
		push_error("PlotGridDisplay: Attempted to inject null GridConfig!")
		return

	grid_config = config

	# Validate configuration
	var validation = config.validate()
	if not validation.success:
		push_error("PlotGridDisplay: GridConfig validation failed:")
		for error in validation.errors:
			push_error("  - %s" % error)
		return

	if _verbose:
		_verbose.info("ui", "💉", "GridConfig injected into PlotGridDisplay")
		_verbose.debug("ui", "⏳", "Tiles will be created once biomes are injected")


func inject_layout_calculator(calculator: BiomeLayoutCalculator) -> void:
	# Inject shared BiomeLayoutCalculator (SINGLE source of truth)
	#
	# Can be called before OR after inject_biomes() - will trigger calculation when ready.
	# The calculator instance should come from QuantumForceGraph.layout_calculator.
	layout_calculator = calculator
	if _verbose:
		_verbose.info("ui", "💉", "BiomeLayoutCalculator injected into PlotGridDisplay")

	# DON'T create tiles if not in tree - viewport/transform won't be accurate
	if not is_inside_tree():
		if _verbose:
			_verbose.debug("ui", "⏳", "Not in tree yet - deferring tile creation to _ready()")
		return

	# If in tree and all deps available, create and position tiles now
	if not biomes.is_empty() and grid_config and tiles.size() == 0:
		if _verbose:
			_verbose.debug("ui", "🎨", "Layout calculator now available - creating tiles...")
		_create_tiles()
		_connect_to_biome_router()  # Positions and filters tiles (unified path)
		if _verbose:
			_verbose.info("ui", "✅", "Tiles created after layout_calculator injection")


func inject_biomes(biomes_dict: Dictionary) -> void:
	# Inject biome objects for parametric positioning
	biomes = biomes_dict
	if _verbose:
		_verbose.info("ui", "💉", "Biomes injected into PlotGridDisplay (%d biomes)" % biomes.size())

	# DON'T calculate positions or create tiles here if not in tree yet!
	# get_viewport() and get_global_transform() need the node to be in the scene tree.
	# Tiles will be created in _ready() once in tree with proper viewport info.
	if not is_inside_tree():
		if _verbose:
			_verbose.debug("ui", "⏳", "Not in tree yet - deferring tile creation to _ready()")
		return

	# If in tree and layout_calculator is available, create and position tiles now
	if layout_calculator:
		if tiles.size() == 0 and grid_config:
			if _verbose:
				_verbose.debug("ui", "🎨", "Creating tiles...")
			_create_tiles()
			_connect_to_biome_router()  # Positions and filters tiles (unified path)
			if _verbose:
				_verbose.info("ui", "✅", "Tiles created after biome injection")
	else:
		if _verbose:
			_verbose.debug("ui", "⏳", "Waiting for layout_calculator injection before positioning tiles...")


func inject_layout_manager(layout_mgr: Node) -> void:
	# Inject UILayoutManager for normalized viewport-aware positioning.
	layout_manager = layout_mgr


func _create_tiles() -> void:
	# Create plot tiles (positioning is handled separately by _update_layout_for_active_biome)
	# Guard: Don't create tiles if they already exist
	if tiles.size() > 0:
		if _verbose:
			_verbose.warn("ui", "⚠️", "PlotGridDisplay._create_tiles(): Tiles already exist (%d), skipping" % tiles.size())
		return

	if not grid_config:
		if _verbose:
			_verbose.warn("ui", "⚠️", "PlotGridDisplay._create_tiles(): GridConfig not available")
		return

	# Get all active plots
	var active_plots = grid_config.get_all_active_plots()
	if _verbose:
		_verbose.debug("ui", "🌾", "Creating %d plot tiles..." % active_plots.size())

	for plot_config in active_plots:
		var pos = plot_config.position
		_create_tile_at(pos, plot_config.keyboard_label)

	if _verbose:
		_verbose.info("ui", "✅", "Created %d plot tiles (awaiting positioning)" % tiles.size())

	# Connect to TouchInputManager for touch selection (do it here after tiles are created)
	# CONNECT_DEFERRED ensures bubbles process tap first (they connect without DEFERRED)
	var touch_input = _get_touch_input_manager()
	if touch_input and not touch_input.tap_detected.is_connected(_on_touch_tap):
		touch_input.tap_detected.connect(_on_touch_tap, CONNECT_DEFERRED)
		if _verbose:
			_verbose.info("ui", "✅", "Touch: Tap-to-select connected with DEFERRED (bubbles have priority)")


func _create_tile_at(pos: Vector2i, label: String = "") -> void:
	# Create a single plot tile if it doesn't already exist.
	if tiles.has(pos):
		return
	var tile = PlotTile.new()
	tile.grid_position = pos
	tile.custom_minimum_size = Vector2(90, 90)

	# Disable layout mode so position is respected
	tile.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tile.set_anchor(SIDE_LEFT, 0.0)
	tile.set_anchor(SIDE_TOP, 0.0)
	tile.set_anchor(SIDE_RIGHT, 0.0)
	tile.set_anchor(SIDE_BOTTOM, 0.0)
	tile.layout_mode = 0

	# Start hidden - will be shown by _filter_tiles_for_biome
	tile.visible = false

	add_child(tile)
	tiles[pos] = tile

	if label != "":
		tile.set_label_text(label)


func apply_grid_config_update(new_config: GridConfig, new_biomes: Dictionary = {}) -> void:
	# Apply a new GridConfig after biome add/remove operations.
	if not new_config:
		return
	grid_config = new_config
	if not new_biomes.is_empty():
		biomes = new_biomes

	var active_positions: Dictionary = {}
	for plot_config in grid_config.get_all_active_plots():
		active_positions[plot_config.position] = true

	var stale_positions: Array[Vector2i] = []
	for pos in tiles.keys():
		if not active_positions.has(pos):
			stale_positions.append(pos)

	for pos in stale_positions:
		var stale_tile = tiles.get(pos, null)
		if stale_tile:
			stale_tile.queue_free()
		tiles.erase(pos)
		classical_plot_positions.erase(pos)
		selected_plots.erase(pos)
		if current_selection == pos:
			current_selection = Vector2i.ZERO

	# Create missing tiles for new positions
	for plot_config in grid_config.get_all_active_plots():
		_create_tile_at(plot_config.position, plot_config.keyboard_label)

	# Reposition for current biome (if available)
	if active_biome_router:
		var biome_name = active_biome_router.get_active_biome()
		_update_layout_for_active_biome(biome_name)
		_filter_tiles_for_biome(biome_name)


## ═══════════════════════════════════════════════════════════════════════════════
## SINGLE-BIOME VIEW FILTERING
## ═══════════════════════════════════════════════════════════════════════════════

func _connect_to_biome_router() -> void:
	# Connect to ActiveBiomeManager for single-biome view (idempotent - safe to call multiple times)
	# Skip if already fully connected and initialized
	if _biome_router_connected:
		return

	active_biome_router = get_node_or_null("/root/ActiveBiomeManager")
	if active_biome_router:
		if not active_biome_router.active_biome_changed.is_connected(_on_active_biome_changed):
			active_biome_router.active_biome_changed.connect(_on_active_biome_changed)
			if _verbose:
				_verbose.info("ui", "📡", "PlotGridDisplay connected to ActiveBiomeManager")

		# Position and filter tiles for initial biome (SAME path as biome switching)
		# CRITICAL: Defer to next frame so Control layout is finalized and get_global_transform() is accurate
		if tiles.size() > 0:
			_position_tiles_deferred.call_deferred()
	else:
		if _verbose:
			_verbose.warn("ui", "⚠️", "ActiveBiomeManager not found - showing all tiles")


func _position_tiles_deferred() -> void:
	# Deferred positioning - called after Control layout is finalized
	if _biome_router_connected:
		return  # Already done

	if not active_biome_router:
		return

	var initial_biome = active_biome_router.get_active_biome()
	_update_layout_for_active_biome(initial_biome)
	_filter_tiles_for_biome(initial_biome)
	_biome_router_connected = true

	if _verbose:
		_verbose.info("ui", "✅", "Initial tile positioning complete (deferred)")


func _on_active_biome_changed(new_biome: String, _old_biome: String) -> void:
	# Handle biome change - recalculate positions and show only tiles for the new biome
	_verbose.debug("ui", "🔄", "PlotGridDisplay: Biome changed to %s" % new_biome)

	# CRITICAL: Recalculate layout with new active_biome for proper centering
	_update_layout_for_active_biome(new_biome)

	_filter_tiles_for_biome(new_biome)


func _update_layout_for_active_biome(biome_name: String) -> void:
	# UNIFIED: Calculate and apply positions for the active biome (single-biome view)
	#
	# This is the SINGLE function for position calculation. Used for:
	# - Initial load (called from _connect_to_biome_router)
	# - Biome switching (called from _on_active_biome_changed)
	if not layout_calculator or not grid_config or biomes.is_empty():
		return

	# Get viewport size for layout calculation
	var viewport = get_viewport()
	var viewport_size = viewport.get_visible_rect().size if viewport else Vector2(1280, 720)

	# Compute layout centered on active biome
	layout_calculator.compute_layout(biomes, viewport_size, biome_name)

	_verbose.debug("ui", "📐", "Layout for '%s': center=%s, radius=%.1f" % [
		biome_name, layout_calculator.graph_center, layout_calculator.graph_radius
	])

	# Get plots in this biome
	var plots_in_biome: Array[Vector2i] = []
	for plot_config in grid_config.get_all_active_plots():
		var plot_biome = grid_config.get_biome_for_plot(plot_config.position)
		if plot_biome == biome_name:
			plots_in_biome.append(plot_config.position)

	# Clamp visible plots to number of available registers
	var register_count = _get_biome_register_count(biome_name)
	if register_count > 0 and plots_in_biome.size() > register_count:
		plots_in_biome = plots_in_biome.slice(0, register_count)

	if plots_in_biome.is_empty():
		return

	# Get screen positions - prefer biome-defined layout, then fallback to fixed layouts
	var screen_positions: Array[Vector2] = []
	var layout_positions = _get_biome_plot_layout_positions(biome_name, plots_in_biome.size(), viewport_size)
	var fallback_reason = ""
	if layout_positions.size() == plots_in_biome.size():
		screen_positions = layout_positions
		_verbose.debug("ui", "[]", "Using BIOME plot_layout for '%s'" % biome_name)
	elif plots_in_biome.size() == 4:
		# Use fixed quad positions (2x2 grid arrangement)
		screen_positions = _get_quad_screen_positions()
		fallback_reason = "FIXED quad layout (2x2 arrangement)"
		_verbose.debug("ui", "[]", "Using FIXED quad layout (2x2 arrangement)")
	elif plots_in_biome.size() == 6:
		# Use fixed hex positions, then y-shift to the plot strip area.
		screen_positions = layout_calculator.get_hex_screen_positions()
		if layout_manager:
			var action_h = layout_manager.get_action_row_height()
			var res_h = layout_manager.get_resource_bar_height()
			var strip_center_y = (res_h + action_h * 3.0 + layout_manager.viewport_size.y - action_h) / 2.0
			var hex_center_y = layout_calculator.graph_center.y
			var y_shift = strip_center_y - hex_center_y
			for i in range(screen_positions.size()):
				screen_positions[i].y += y_shift
		fallback_reason = "FIXED hex layout (shifted to strip)"
		_verbose.debug("ui", "[]", "Using FIXED hex layout (shifted to strip)")
	else:
		# Fall back to parametric for other plot counts
		var parametric_coords = layout_calculator.distribute_nodes_in_biome(biome_name, plots_in_biome.size())
		for params in parametric_coords:
			screen_positions.append(layout_calculator.get_parametric_position(
				biome_name, params["t"], params["ring"]
			))
		fallback_reason = "PARAMETRIC distribution"

	if fallback_reason != "":
		_verbose.info("ui", "🔁", "Fallback plot layout for '%s': %s" % [biome_name, fallback_reason])

	if screen_positions.is_empty():
		_verbose.warn("ui", "⚠️", "Fallback plot calculation failed for '%s' (%d plots)" % [biome_name, plots_in_biome.size()])
		return

	# Apply positions to tiles
	var biome_positions: Dictionary = {}
	for i in range(plots_in_biome.size()):
		if i >= screen_positions.size():
			break

		var grid_pos = plots_in_biome[i]
		var screen_pos = screen_positions[i]

		# Store in classical_plot_positions
		classical_plot_positions[grid_pos] = screen_pos
		biome_positions[grid_pos] = screen_pos

		# If tile exists, reposition it (handles biome switching)
		if tiles.has(grid_pos):
			var tile = tiles[grid_pos]
			var tile_size = tile.custom_minimum_size if tile.custom_minimum_size != Vector2.ZERO else Vector2(90, 90)
			# Convert screen coords to local coords (CRITICAL: same transform as _create_tiles)
			var local_pos = get_global_transform().affine_inverse() * screen_pos
			tile.position = local_pos - tile_size / 2.0

	_verbose.debug("ui", "✅", "Positioned %d plots for '%s'" % [plots_in_biome.size(), biome_name])
	plot_positions_changed.emit(biome_positions, biome_name)


func _get_biome_plot_layout_positions(biome_name: String, plot_count: int, viewport_size: Vector2) -> Array[Vector2]:
	# Resolve plot positions from biomes.json (Biome.plot_layout).
	#
	# plot_layout entries can be:
	# - normalized coords: {x: 0..1, y: 0..1}
	# - absolute pixels: {x: >1, y: >1}
	if biome_name == "":
		return []

	if not _biome_registry:
		_biome_registry = BiomeRegistry.new()

	var biome = _biome_registry.get_by_name(biome_name)
	if not biome or not "plot_layout" in biome:
		return []

	var layout = biome.plot_layout
	if not layout or layout.size() < plot_count:
		return []

	# Detect normalized vs pixel coordinates
	var max_x = 0.0
	var max_y = 0.0
	for entry in layout:
		max_x = max(max_x, float(entry.get("x", 0.0)))
		max_y = max(max_y, float(entry.get("y", 0.0)))
	var normalized = max_x <= 1.0 and max_y <= 1.0

	var positions: Array[Vector2] = []
	for i in range(plot_count):
		var entry = layout[i]
		var x = float(entry.get("x", 0.0))
		var y = float(entry.get("y", 0.0))
		if normalized:
			positions.append(Vector2(x * viewport_size.x, y * viewport_size.y))
		else:
			positions.append(Vector2(x, y))

	return positions


func _filter_tiles_for_biome(biome_name: String) -> void:
	# Show only tiles that belong to the specified biome
	if not grid_config:
		return

	var register_count = _get_biome_register_count(biome_name)
	var visible_count = 0
	var hidden_count = 0

	for pos in tiles.keys():
		var tile = tiles[pos]
		var tile_biome = grid_config.get_biome_for_plot(pos)

		if tile_biome == biome_name and (register_count <= 0 or pos.x < register_count):
			var was_visible: bool = tile.visible
			tile.visible = true
			if not was_visible:
				update_tile_from_farm(pos)
			visible_count += 1
		else:
			tile.visible = false
			hidden_count += 1

	_verbose.debug("ui", "👁️", "Biome filter: %d tiles visible (%s), %d hidden" % [visible_count, biome_name, hidden_count])

	# Clear selection when changing biomes (plots from other biomes may be selected)
	_clear_selection_for_other_biomes(biome_name)


func _get_biome_register_count(biome_name: String) -> int:
	# Return number of registers (qubits) for a biome, or 0 if unknown.
	if biome_name == "" or biomes.is_empty():
		return 0
	if not biomes.has(biome_name):
		return 0
	var biome = biomes[biome_name]
	if biome and biome.quantum_computer and biome.quantum_computer.register_map:
		return biome.quantum_computer.register_map.num_qubits
	return 0


func _resolve_live_register(pos: Vector2i) -> Dictionary:
	# Resolve the live QC register at this grid pos (plot_idx ≡ register_id).
	# Returns {"biome": BiomeBase, "register_id": int} when the position maps to a
	# live qubit in a realized biome, else {} — lets the view render the bubble
	# straight from the quantum_computer with no terminal bound.
	var biome_name := grid_config.get_biome_for_plot(pos) if grid_config else ""
	if biome_name == "" or not biomes.has(biome_name):
		return {}
	var biome = biomes[biome_name]
	if not biome or not biome.quantum_computer or not biome.quantum_computer.register_map:
		return {}
	var register_id := pos.x
	if register_id < 0 or register_id >= biome.quantum_computer.register_map.num_qubits:
		return {}
	return {"biome": biome, "register_id": register_id}


func _clear_selection_for_other_biomes(active_biome: String) -> void:
	# Clear selections for plots not in the active biome
	var cleared_count = 0
	var to_clear: Array[Vector2i] = []

	for pos in selected_plots.keys():
		var plot_biome = grid_config.get_biome_for_plot(pos) if grid_config else ""
		if plot_biome != active_biome:
			to_clear.append(pos)

	for pos in to_clear:
		selected_plots.erase(pos)
		if tiles.has(pos):
			tiles[pos].set_checkbox_selected(false)
		cleared_count += 1

	if cleared_count > 0:
		_verbose.debug("ui", "🗑️", "Cleared %d selections from non-active biomes" % cleared_count)
		selection_count_changed.emit(selected_plots.size())


func inject_farm(farm_ref: Node) -> void:
	# Inject farm reference and connect to plot change signals
	farm = farm_ref
	if not farm:
		return

	# Update all tiles with farm data
	for pos in tiles.keys():
		update_tile_from_farm(pos)

	# PHASE 4: Connect to farm signals so PlotGridDisplay updates when plots change
	# PlotGridDisplay is plot/topology only; QuantumForceGraph owns the bubble visuals.
	# We keep these connections for tile state, selection, and plot-side feedback.
	# NOTE: _verbose may be null if called before node is in tree (pre-injection)
	if farm.has_signal("plot_planted"):
		if not farm.plot_planted.is_connected(_on_farm_plot_planted):
			farm.plot_planted.connect(_on_farm_plot_planted)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to farm.plot_planted")
	if farm.has_signal("plot_measured"):
		if not farm.plot_measured.is_connected(_on_farm_plot_measured):
			farm.plot_measured.connect(_on_farm_plot_measured)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to farm.plot_measured")
	# Connect to entanglement signals from FarmGrid
	if farm.grid and farm.grid.has_signal("entanglement_created"):
		if not farm.grid.entanglement_created.is_connected(_on_entanglement_created):
			farm.grid.entanglement_created.connect(_on_entanglement_created)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to farm.grid.entanglement_created")

	# Connect to visualization_changed signal for gate/entanglement redraws
	if farm.grid and farm.grid.has_signal("visualization_changed"):
		if not farm.grid.visualization_changed.is_connected(queue_redraw):
			farm.grid.visualization_changed.connect(queue_redraw)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to farm.grid.visualization_changed")

	# Connect to terminal_bound for ATTEND action tile updates
	if farm.has_signal("terminal_bound"):
		if not farm.terminal_bound.is_connected(_on_terminal_bound):
			farm.terminal_bound.connect(_on_terminal_bound)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to farm.terminal_bound")

	# Connect to terminal_pool terminal unbinds for cleanup (clear_all/harvest_all/reap)
	if farm.terminal_pool and farm.terminal_pool.has_signal("terminal_unbound_at"):
		if not farm.terminal_pool.terminal_unbound_at.is_connected(_on_terminal_unbound_at):
			farm.terminal_pool.terminal_unbound_at.connect(_on_terminal_unbound_at)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to terminal_pool.terminal_unbound_at")

	# Connect to biome_loaded for dynamic biome injection
	if farm.has_signal("biome_loaded"):
		if not farm.biome_loaded.is_connected(_on_biome_loaded):
			farm.biome_loaded.connect(_on_biome_loaded)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to farm.biome_loaded")

	if farm.has_signal("biome_icons_changed") and not farm.biome_icons_changed.is_connected(_on_biome_icons_changed):
		farm.biome_icons_changed.connect(_on_biome_icons_changed)

	# Connect to grid resize events (dynamic biome expansion)
	if farm.has_signal("grid_resized"):
		if not farm.grid_resized.is_connected(_on_grid_resized):
			farm.grid_resized.connect(_on_grid_resized)
			if _verbose:
				_verbose.debug("ui", "📡", "Connected to farm.grid_resized")

	if _verbose:
		_verbose.info("ui", "💉", "Farm injected into PlotGridDisplay")


func _on_grid_resized(new_config: GridConfig) -> void:
	# Handle dynamic grid resize (new biome discovered).
	apply_grid_config_update(new_config, farm.grid.get_all_biomes() if farm and farm.grid else {})


func _on_biome_loaded(_biome_name: String, _biome_ref) -> void:
	# Update injected biome map after dynamic load.
	if farm and farm.grid:
		biomes = farm.grid.get_all_biomes()
		if active_biome_router:
			var active_biome = active_biome_router.get_active_biome()
			_update_layout_for_active_biome(active_biome)
			_filter_tiles_for_biome(active_biome)


func _on_biome_icons_changed(_biome_name: String) -> void:
	refresh_all_tiles()


func rebuild_from_grid() -> void:
	# Phase 5: Rebuild plot tiles from grid configuration after loading a save
	#
	# Called by GameStateManager.apply_state_to_game() to rebuild UI from simulation.
	# This clears old tiles and recreates them based on current grid_config and farm state.
	_verbose.info("ui", "🔄", "PlotGridDisplay: Rebuilding from grid configuration...")

	# Clear existing tiles
	for tile in tiles.values():
		tile.queue_free()
	tiles.clear()

	# Recreate tiles if we have the necessary data
	if grid_config and not biomes.is_empty():
		_create_tiles()
		# Position and filter tiles using unified path
		if active_biome_router:
			var current_biome = active_biome_router.get_active_biome()
			_update_layout_for_active_biome(current_biome)
			_filter_tiles_for_biome(current_biome)

		# Update tiles with current farm data if farm is available
		if farm:
			for pos in tiles.keys():
				update_tile_from_farm(pos)

			_verbose.info("ui", "✅", "PlotGridDisplay rebuilt: %d tiles recreated and synced with farm" % tiles.size())
	else:
		_verbose.warn("ui", "⚠️", "PlotGridDisplay rebuild incomplete: grid_config=%s, biomes=%d" % [
			"available" if grid_config else "null",
			biomes.size()
		])


func inject_ui_controller(controller: Node) -> void:
	# Inject UI controller for callbacks
	ui_controller = controller
	if _verbose:
		_verbose.debug("ui", "📡", "UI controller injected into PlotGridDisplay")


func wire_to_farm(farm_ref: Node) -> void:
	# Standard farm-wiring entrypoint.
	#
	# This method encapsulates all initialization needed when a farm is injected.
	inject_farm(farm_ref)
	if _verbose:
		_verbose.debug("ui", "📡", "PlotGridDisplay wired to farm")


func set_active_ring(active: bool) -> void:
	_plot_ring_active = active
	for grid_pos in tiles:
		tiles[grid_pos].set_active_ring(active and tiles[grid_pos].is_selected)


func set_selected_plot(pos: Vector2i) -> void:
	# Update visual selection to show which plot is selected
	# Clear previous selection
	for tile_pos in tiles.keys():
		tiles[tile_pos].set_selected(false)
		if _plot_ring_active:
			tiles[tile_pos].set_active_ring(false)

	# Highlight new selection
	if tiles.has(pos):
		current_selection = pos
		tiles[pos].set_selected(true)
		if _plot_ring_active:
			tiles[pos].set_active_ring(true)
		# NOTE: no reveal here — this funnel also serves programmatic repoints
		# (biome switch, overlay restore). Reveal fires only from deliberate
		# selection in QII._select_plot / set_active_selection.
		_verbose.debug("ui", "🎯", "Selected plot: %s" % pos)


## Deselect all tiles and reset cursor selection. Called by QII.leave_plot_ring()
## when WASD cursor leaves layer 3.
func clear_selection() -> void:
	for tile_pos in tiles.keys():
		tiles[tile_pos].set_selected(false)
		tiles[tile_pos].set_active_ring(false)
	current_selection = Vector2i(-1, -1)


func set_plot_checked(pos: Vector2i, is_checked: bool) -> void:
	# Update checkbox visual state for multi-select.
	#
	# Args:
	# pos: Grid position of the plot
	# is_checked: Whether the plot should show as checked
	if tiles.has(pos):
		tiles[pos].set_checkbox_selected(is_checked)
		_verbose.debug("ui", "☑" if is_checked else "☐", "Checkbox: %s" % pos)


func update_tile_from_farm(pos: Vector2i) -> void:
	# Update tile visual state directly from live farm plot data.
	if not tiles.has(pos):
		return

	var tile = tiles[pos]
	if not farm or not farm.grid:
		tile.set_plot_data(null, pos, -1)
		return

	var plot = farm.grid.get_plot(pos)
	var terminal = plot.terminal if plot else null

	if not plot and not terminal and _resolve_live_register(pos).is_empty():
		# Truly empty - no plot, no terminal, and not a live QC register.
		# set_plot_data no-ops when the tile is already empty.
		tile.set_plot_data(null, pos, -1)
		return

	var ui_data = _transform_plot_to_ui_data(pos, plot, terminal)
	tile.set_plot_data(ui_data, pos, -1)


## PHASE 4: PLOT TRANSFORMATION HELPER

## Wall-clock finite-difference Berry rate per tracked register. Samples at
## ≥0.5s spacing, EMA-smoothed (α=0.3); a |Δφ| > π/2 jump in one interval is a
## collapse/reseed discontinuity — reset the sample instead of reporting a
## garbage rate. Returns {"rate": rad/s, "eta_s": seconds-to-ripe or -1}.
var _berry_rate_samples: Dictionary = {}

func _berry_rate_sample(biome_name: String, qid: int, phase_abs: float) -> Dictionary:
	var key := "%s:%d" % [biome_name, qid]
	var now_ms := Time.get_ticks_msec()
	var prev: Dictionary = _berry_rate_samples.get(key, {})
	if prev.is_empty():
		_berry_rate_samples[key] = {"t_ms": now_ms, "phase": phase_abs, "rate": 0.0}
		return {"rate": 0.0, "eta_s": -1.0}
	var dt := float(now_ms - int(prev["t_ms"])) / 1000.0
	var rate := float(prev.get("rate", 0.0))
	if dt >= 0.5:
		var dphi: float = phase_abs - float(prev["phase"])
		if absf(dphi) > PI / 2.0:
			# Discontinuity (collapse cut the walk) — reseed the sampler.
			_berry_rate_samples[key] = {"t_ms": now_ms, "phase": phase_abs, "rate": 0.0}
			return {"rate": 0.0, "eta_s": -1.0}
		var inst: float = maxf(dphi, 0.0) / dt
		rate = rate * 0.7 + inst * 0.3
		_berry_rate_samples[key] = {"t_ms": now_ms, "phase": phase_abs, "rate": rate}
	var eta := -1.0
	if rate > 1e-4:
		eta = maxf(TAU - phase_abs, 0.0) / rate
	return {"rate": rate, "eta_s": eta}


## "3🌾 2🧺": what a strike has banked on this plot, waiting for Q.
func _bank_text(terminal) -> String:
	if terminal == null or not terminal.has_method("banked_totals"):
		return ""
	var parts: PackedStringArray = []
	var totals: Dictionary = terminal.banked_totals()
	for emoji in totals:
		parts.append(GlyphLanguage.count(str(emoji), int(totals[emoji])))
	return " ".join(parts)


func _transform_plot_to_ui_data(pos: Vector2i, plot, terminal = null) -> Dictionary:
	# Transform WheatPlot/Terminal state → plot display dictionary.
	#
	# Handles both:
	# - Traditional planted plots (plot.is_active())
	# - Terminal-bound plots from ATTEND action (terminal.is_bound)
	# Get entangled plots from the plot data
	var entangled_list = []
	if plot and plot.entangled_plots:
		entangled_list = plot.entangled_plots.keys()

	var terminal_active = terminal and (terminal.is_bound or terminal.is_measured)
	# Live QC register (plot_idx ≡ register_id): the bubble renders straight from
	# the quantum_computer even with NO terminal — watching the substrate is free.
	# A terminal only overlays the collapsed outcome after a strike (Measure).
	var live := _resolve_live_register(pos)
	var memory = plot.get_measurement_memory() if plot and plot.has_method("get_measurement_memory") else {}
	var memory_visible = not terminal_active and live.is_empty() and bool(memory.get("has_memory", false))

	var ui_data = {
		"position": pos,
		# Source priority: terminal (measured overlay) > live QC register > plot state.
		"is_planted": terminal_active or (not live.is_empty()) or (plot and plot.is_active()),
		"type_name": plot.plot_type_name if plot else "terminal",
		"north_emoji": "",
		"south_emoji": "",
		"north_probability": 0.0,
		"south_probability": 0.0,
		"has_been_measured": terminal != null and terminal.is_measured,
		"bank_text": _bank_text(terminal),
		"memory_visible": memory_visible,
		"memory_outcome": str(memory.get("outcome", "")),
		"memory_north_emoji": str(memory.get("north_emoji", "")),
		"memory_south_emoji": str(memory.get("south_emoji", "")),
		"memory_probability": float(memory.get("probability", 0.0)),
		"entangled_plots": entangled_list,
		"lindblad_pump_active": plot and plot.lindblad_pump_active,
		"lindblad_drain_active": plot and plot.lindblad_drain_active,
		# Berry-phase ripeness — the incorporate cue. Surfaced on the bubble so the
		# player can see a tracked register filling toward 2π and glowing when ripe.
		"berry_tracked": false,
		"berry_phase": 0.0,
		"berry_threshold": TAU,
		"berry_ripe": false,
	}

	# Read Berry state from whichever biome owns this register (plot_idx ≡ register_id,
	# so the register is pos.x). Works whether the view is live-QC or terminal-bound.
	var berry_biome = null
	if not live.is_empty():
		berry_biome = live["biome"]
	elif terminal_active:
		berry_biome = biomes.get(terminal.bound_biome_name, null)
	# Openness is a place: a channel runs (and shows) only on open ground.
	ui_data["lindblad_open"] = berry_biome.quantum_computer.is_open_here() \
		if berry_biome and berry_biome.quantum_computer else BalanceConfig.dissipative_enabled()
	if berry_biome and berry_biome.quantum_computer and berry_biome.quantum_computer.berry_register:
		var br = berry_biome.quantum_computer.berry_register
		var qid := int(pos.x)
		if br.is_tracked(qid):
			ui_data["berry_tracked"] = true
			ui_data["berry_phase"] = br.get_phase(qid)
			ui_data["berry_threshold"] = br.get_ripe_threshold(qid)
			ui_data["berry_ripe"] = br.is_ripe(qid)
			# Rate + ETA: wall-clock finite difference (automatically honest
			# about the −/= clock dial and stride). The ring shows position;
			# the ETA shows velocity — the ~20× per-register rate spread had
			# NO on-screen signal, and a rabi-0 axis (rate ≈ 0) read as
			# "tracking is broken". Named berry_rate, never "ripeness" (that
			# word is taken by the marginal-derived bubble-glow quantity).
			var rate_info := _berry_rate_sample(str(berry_biome.get_biome_type()), qid,
					absf(float(ui_data["berry_phase"])))
			ui_data["berry_rate"] = rate_info.get("rate", 0.0)
			ui_data["berry_eta_s"] = rate_info.get("eta_s", -1.0)

	# CASE 1: Terminal-bound or measured (from ATTEND/MEASURE) - takes priority for emoji display
	if terminal_active:
		ui_data["north_emoji"] = terminal.north_emoji
		ui_data["south_emoji"] = terminal.south_emoji

		# If measured, show the measured outcome
		if terminal.is_measured:
			ui_data["has_been_measured"] = true
			# Set probability to 1.0 for measured outcome
			if terminal.measured_outcome == terminal.north_emoji:
				ui_data["north_probability"] = 1.0
				ui_data["south_probability"] = 0.0
			elif terminal.measured_outcome == terminal.south_emoji:
				ui_data["north_probability"] = 0.0
				ui_data["south_probability"] = 1.0
			else:
				ui_data["north_probability"] = 0.5
				ui_data["south_probability"] = 0.5
		else:
			# Get probabilities from biome's quantum_computer (unmeasured bound state)
			var north_prob = 0.5
			var south_prob = 0.5
			# Resolve biome from terminal's biome name
			var biome = biomes.get(terminal.bound_biome_name, null)

			if biome and biome.quantum_computer:
				north_prob = biome.get_emoji_probability(terminal.north_emoji)
				south_prob = biome.get_emoji_probability(terminal.south_emoji)

				# Normalize to ensure they sum to 1.0
				var total = north_prob + south_prob
				if total > 0.0:
					north_prob /= total
					south_prob /= total

			ui_data["north_probability"] = north_prob
			ui_data["south_probability"] = south_prob

	# CASE 1b: Live QC register, no terminal — the default "watch the substrate"
	# view. Emoji axis + probabilities come straight from the biome's quantum_computer.
	elif not live.is_empty():
		var lbiome = live["biome"]
		var reg_id: int = int(live["register_id"])
		var ax: Dictionary = lbiome.quantum_computer.register_map.axis(reg_id)
		var n_emoji := str(ax.get("north", ""))
		var s_emoji := str(ax.get("south", ""))
		ui_data["north_emoji"] = n_emoji
		ui_data["south_emoji"] = s_emoji
		var n_prob: float = lbiome.get_emoji_probability(n_emoji)
		var s_prob: float = lbiome.get_emoji_probability(s_emoji)
		var tot := n_prob + s_prob
		if tot > 0.0:
			n_prob /= tot
			s_prob /= tot
		ui_data["north_probability"] = n_prob
		ui_data["south_probability"] = s_prob

	# CASE 2: Traditional planted plot (no terminal, or terminal doesn't override)
	elif plot and plot.is_active() and plot.parent_biome and plot.bath_subplot_id >= 0:
		var emojis = plot.get_plot_emojis()
		ui_data["north_emoji"] = emojis["north"]
		ui_data["south_emoji"] = emojis["south"]

		# Model C: Get probabilities from parent biome's quantum_computer
		var north_prob = 0.5  # Default fallback
		var south_prob = 0.5  # Default fallback

		if plot.parent_biome.quantum_computer:
			# Query quantum_computer for actual emoji probabilities
			north_prob = plot.parent_biome.get_emoji_probability(emojis["north"])
			south_prob = plot.parent_biome.get_emoji_probability(emojis["south"])

			# Normalize to ensure they sum to 1.0 (for display purposes)
			var total = north_prob + south_prob
			if total > 0.0:
				north_prob /= total
				south_prob /= total

		ui_data["north_probability"] = north_prob
		ui_data["south_probability"] = south_prob

	# Known-word glow (#105): the strike multiplier's own check, on whatever
	# axis this tile shows.
	var vtier: String = str(ProbeActions.vocabulary_tier(farm, str(ui_data["north_emoji"]), str(ui_data["south_emoji"])).get("tier", "none"))
	ui_data["word_known"] = vtier == ProbeActions.TIER_ICON
	ui_data["emoji_shared"] = vtier == ProbeActions.TIER_EMOJI
	return ui_data


# Converter removed: _get_plot_type_string() - no longer needed with plot_type_name


func refresh_all_tiles() -> void:
	# Refresh all tiles from current farm state (used after save/load)
	_verbose.info("ui", "🔄", "PlotGridDisplay: Refreshing all tiles...")
	for pos in tiles.keys():
		update_tile_from_farm(pos)
	_verbose.info("ui", "✅", "PlotGridDisplay: All %d tiles refreshed" % tiles.size())


func _refresh_live_tiles() -> void:
	# Quiet ~5 Hz refresh so live-QC bubbles + Berry ripeness rings stay current.
	# Only VISIBLE tiles: the 2026-08-16 hitch train was this loop calling
	# set_plot_data (and queue_redraw) on all ~192 tiles every 200 ms. Hidden
	# tiles do not need a live berry ring, and PlotTile now no-ops unchanged
	# snapshots so a visible empty tile is free too.
	var t0 := Time.get_ticks_usec()
	for pos in tiles.keys():
		var tile = tiles[pos]
		if tile == null or not tile.visible:
			continue
		update_tile_from_farm(pos)
	FrameCostLedger.add_us("viz_pgd_live", Time.get_ticks_usec() - t0)



## Direct farm signal handlers

func _on_farm_plot_planted(pos: Vector2i, plant_type: String) -> void:
	# Handle plot planted event from farm - PHASE 4: Direct signal
	_verbose.debug("ui", "🌱", "Farm.plot_planted received at PlotGridDisplay")
	update_tile_from_farm(pos)


func _on_farm_plot_measured(pos: Vector2i, outcome: String) -> void:
	# Handle plot measured event from farm - update tile to show collapsed emoji
	_verbose.debug("ui", "👁️", "Farm.plot_measured received at PlotGridDisplay: %s → %s" % [pos, outcome])
	update_tile_from_farm(pos)


func _on_entanglement_created(pos_a: Vector2i, pos_b: Vector2i) -> void:
	# Handle entanglement created event - update both tiles to show entanglement ring
	_verbose.debug("ui", "🔗", "Entanglement created: %s ↔ %s - updating tiles" % [pos_a, pos_b])
	update_tile_from_farm(pos_a)
	update_tile_from_farm(pos_b)
	queue_redraw()  # Trigger connection line drawing immediately


func _on_terminal_bound(pos: Vector2i, _terminal_id: String, _emoji_pair: Dictionary) -> void:
	# Handle terminal bound event from ATTEND action - update tile to show bound terminal
	_verbose.debug("ui", "🔍", "Farm.terminal_bound received at PlotGridDisplay: %s" % pos)
	update_tile_from_farm(pos)


func _on_terminal_unbound_at(pos: Vector2i, _terminal_id: String) -> void:
	# Handle terminal unbind (clear/reap/harvest) - update tile to clear terminal visuals.
	_verbose.debug("ui", "🧹", "TerminalPool.terminal_unbound_at received at PlotGridDisplay: %s" % pos)
	update_tile_from_farm(pos)



## KEYBOARD SELECTION SUPPORT

func select_plot_by_key(action: String) -> void:
	# Select plot by input action name (e.g., 'select_plot_t' for T key)
	if not grid_config:
		push_error("PlotGridDisplay: GridConfig not injected!")
		return

	var pos = grid_config.keyboard_layout.get_position_for_action(action)
	if pos == GridSentinel.INVALID_POSITION:
		push_error("PlotGridDisplay: Unknown keyboard action: %s" % action)
		return

	set_selected_plot(pos)

	# Notify controllers
	if ui_controller and ui_controller.has_method("on_plot_selected"):
		ui_controller.on_plot_selected(pos)

	_verbose.debug("ui", "⌨️", "Selected plot %s via keyboard action %s" % [pos, action])


## MULTI-SELECT SUPPORT (NEW)

func toggle_plot_selection(pos: Vector2i) -> void:
	# Toggle a plot in the multi-select group (NEW)
	if not tiles.has(pos):
		_verbose.warn("ui", "⚠️", "Invalid plot position: %s" % pos)
		return

	if not tiles[pos]:
		_verbose.warn("ui", "⚠️", "Tile at %s not found!" % pos)
		return

	# Toggle selection
	var now_selected: bool
	if selected_plots.has(pos):
		selected_plots.erase(pos)
		now_selected = false
	else:
		selected_plots[pos] = true
		now_selected = true

	# Update visual
	tiles[pos].set_checkbox_selected(now_selected)

	_verbose.debug("ui", "☑️", "Plot %s %s (total selected: %d)" % [pos, "selected" if now_selected else "deselected", selected_plots.size()])
	plot_selection_changed.emit(pos, now_selected)  # NEW: emit individual selection change
	selection_count_changed.emit(selected_plots.size())


func clear_all_selection() -> void:
	# Clear all plot selections ([ key)
	# Emit deselection for each plot before clearing
	for pos in selected_plots.keys():
		plot_selection_changed.emit(pos, false)

	selected_plots.clear()

	# Update all tiles
	for pos in tiles.keys():
		tiles[pos].set_checkbox_selected(false)

	_verbose.debug("ui", "🗑️", "All selections cleared")
	selection_count_changed.emit(0)


func select_all_plots() -> void:
	# Select all plots in the active biome (] key)
	# Get active biome
	var active_biome = ""
	var biome_mgr = get_node_or_null("/root/ActiveBiomeManager")
	if biome_mgr and biome_mgr.has_method("get_active_biome"):
		active_biome = biome_mgr.get_active_biome()

	# Emit deselection for currently selected plots
	for pos in selected_plots.keys():
		plot_selection_changed.emit(pos, false)

	# Clear current selections first
	selected_plots.clear()

	# Select all plots in the active biome
	var count = 0
	for pos in tiles.keys():
		var tile = tiles[pos]
		if grid_config:
			var plot_biome = grid_config.get_biome_for_plot(pos)
			if plot_biome == active_biome:
				selected_plots[pos] = true
				tile.set_checkbox_selected(true)
				plot_selection_changed.emit(pos, true)  # NEW: emit selection
				count += 1
			else:
				tile.set_checkbox_selected(false)
		else:
			# No grid config - select all visible tiles
			if tile.visible:
				selected_plots[pos] = true
				tile.set_checkbox_selected(true)
				plot_selection_changed.emit(pos, true)  # NEW: emit selection
				count += 1

	_verbose.debug("ui", "✅", "Selected all %d plots in %s" % [count, active_biome])
	selection_count_changed.emit(count)


func get_selected_plots() -> Array[Vector2i]:
	# Get selected plots in the ACTIVE biome only.
	#
	# Filters out any stale selections from other biomes.
	var result: Array[Vector2i] = []

	# Get active biome to filter selections
	var active_biome = ""
	var biome_mgr = get_node_or_null("/root/ActiveBiomeManager")
	if biome_mgr and biome_mgr.has_method("get_active_biome"):
		active_biome = biome_mgr.get_active_biome()

	for pos in selected_plots.keys():
		# Only include if this plot belongs to the active biome
		if grid_config:
			var plot_biome = grid_config.get_biome_for_plot(pos)
			if active_biome == "" or plot_biome == active_biome:
				result.append(pos)
		else:
			result.append(pos)

	return result


func get_selected_plot_count() -> int:
	# Get number of selected plots (NEW)
	return selected_plots.size()


func get_selected_plot() -> Vector2i:
	# Get currently selected plot position
	return current_selection


## QUAD LAYOUT FOR 4 PLOTS

func _get_quad_screen_positions() -> Array[Vector2]:
	# Get fixed screen positions for 4 plots in a 2x2-ish arrangement.
	#
	# Layout (matching the shared homerow plot bindings):
	# [0] [1] [2] [3]
	# J   K   L   ;
	#
	# Positions are arranged horizontally with slight vertical offset for visual interest.
	# Uses UILayoutManager.get_play_area_center() for proper centering within the play area.
	if not layout_calculator:
		return []

	# Center in the strip between the 3 top selection bars and QERF at the bottom.
	var ui_layout = layout_manager
	var center: Vector2
	if ui_layout:
		var action_h = ui_layout.get_action_row_height()
		var res_h = ui_layout.get_resource_bar_height()
		var strip_top = res_h + action_h * 3.0
		var strip_bottom = ui_layout.viewport_size.y - action_h
		center = Vector2(ui_layout.viewport_size.x / 2.0, (strip_top + strip_bottom) / 2.0)
	else:
		center = layout_calculator.graph_center

	var radius = layout_calculator.graph_radius

	# Horizontal spacing between plots
	var h_spacing = radius * 0.55

	# Calculate positions - horizontal row with slight wave pattern
	var positions: Array[Vector2] = []

	# 4 plots arranged horizontally
	for i in range(4):
		var x_offset = (i - 1.5) * h_spacing  # Center the row
		var y_offset = sin(i * PI / 3) * radius * 0.15  # Subtle wave
		positions.append(center + Vector2(x_offset, y_offset))

	return positions


## PARAMETRIC POSITIONING - PUBLIC API FOR QUANTUM GRAPH

func get_classical_plot_positions() -> Dictionary:
	# Get parametric plot positions for QuantumForceGraph tethering
	#
	# Returns: Dictionary mapping Vector2i (grid position) → Vector2 (screen position)
	#
	# This allows QuantumForceGraph to read plots as the foundation and tether
	# quantum bubbles to fixed plot positions.
	return classical_plot_positions.duplicate()


func get_plot_position(grid_pos: Vector2i) -> Vector2:
	# Get parametric screen position for a specific plot
	return classical_plot_positions.get(grid_pos, Vector2.ZERO)


func _get_touch_input_manager() -> Node:
	# Guarded /root/ lookup, not the bare autoload identifier — a bare identifier is a
	# compile error in any harness that loads this script without the autoload registered
	# (same law as BiomeInspectorOverlay's IconRegistry fix, fable push 2026-08-03).
	return get_node_or_null("/root/TouchInputManager")


## DRAG/SWIPE BATCH SELECTION

func _input(event: InputEvent) -> void:
	# Handle drag/swipe selection across multiple plots
	#
	# NOTE: Single clicks/taps are handled via TouchInputManager.tap_detected signal
	# connected in _create_tiles(). This function handles:
	# - Mouse press on plot: Start drag tracking
	# - Mouse motion: Add plots to drag selection
	# - Mouse release: End drag and select all dragged plots
	#
	# An invisible rack must not eat input: in 3D mode the rack is hidden but its
	# tiles still hold real screen rects, so without this gate it kept starting
	# drags and consuming releases the 3D field needed (_input runs before the
	# GUI phase — hiding a Control does NOT stop _input delivery).
	if not visible:
		return
	# Godot re-sends a touch as an emulated mouse event; the touch path above
	# already handled the real one, so don't count it twice.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			# Right click = the hat's hold verb (Ace: Q, gather). Consume press AND
			# release so nothing else (menus, other handlers) sees the right button
			# over a plot.
			var rpos = _get_plot_at_screen_position(event.global_position)
			if rpos != GridSentinel.INVALID_POSITION:
				if event.pressed and instrument_input != null and instrument_input.has_method("handle_bubble_hold"):
					instrument_input.handle_bubble_hold(rpos)
				get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			# Middle click = the E key (Pause), through the key's own route.
			if event.pressed:
				var mid_shell = InstrumentLocator.resolve_player_shell(self)
				if mid_shell != null and mid_shell.has_method("_route_action_key"):
					mid_shell._route_action_key("E")
				get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				# Start drag tracking if pressing on a plot
				var plot_pos = _get_plot_at_screen_position(event.global_position)
				if plot_pos != GridSentinel.INVALID_POSITION:
					_press_msec = Time.get_ticks_msec()
					_start_drag(plot_pos)
					# Hold fires at the mark with the button still down.
					var hold_stamp := _press_msec
					get_tree().create_timer(PlotTile.LONG_PRESS_TIME).timeout.connect(
						_fire_hold.bind(hold_stamp, plot_pos))
					# Don't consume - let TouchInputManager also track for tap detection
					_verbose.debug("ui", "📱", "PlotGridDisplay: Started drag tracking at %s" % plot_pos)
			else:
				# End drag. Only a completed MULTI-plot drag consumes the release.
				# A plain click's release MUST reach TouchInputManager so
				# tap_detected can arbitrate bubble-tap vs tile-tap — stations
				# sit ON their plot tiles now, and consuming every release here
				# silently killed the whole one-finger tap loop.
				if is_dragging:
					var was_multi: bool = drag_plots.size() > 1
					# A hold (half a second or more, still on one plot) is the right click.
					var hold_done: bool = _hold_fired_stamp == _press_msec
					_end_drag()
					if hold_done:
						get_viewport().set_input_as_handled()
					if was_multi:
						get_viewport().set_input_as_handled()
						_verbose.debug("ui", "✅", "Consumed by PlotGridDisplay (multi-drag end)")

	elif event is InputEventMouseMotion:
		if is_dragging:
			# Check if cursor is over a new plot
			var plot_pos = _get_plot_at_screen_position(event.global_position)
			if plot_pos != GridSentinel.INVALID_POSITION:
				if not drag_plots.has(plot_pos):
					_drag_over_plot(plot_pos)

	elif event is InputEventScreenTouch:
		_touch_drag_button(event)
	elif event is InputEventScreenDrag:
		_touch_drag_motion(event)


## Touch drag-select. One finger, same helpers as the mouse path. The finger
## must travel TouchInputManager.TAP_MAX_MOVEMENT before it counts as a drag,
## so a tap (which tap_detected routes) never starts a multi-select. Nothing
## here consumes a press or a motion; only a finished multi-plot drag eats
## its release, exactly like the mouse.
func _touch_drag_button(event: InputEventScreenTouch) -> void:
	if event.pressed:
		if _touch_index != -1:
			return  # one finger only; a second finger is ignored
		for f in get_tree().get_nodes_in_group("quantum_field_3d"):
			if f.has_method("is_pinching") and f.is_pinching():
				return  # a pinch on the 3D field is not a rack selection (#177)
		var plot_pos = _get_plot_at_screen_position(event.position)
		if plot_pos == GridSentinel.INVALID_POSITION:
			return
		_touch_index = event.index
		_touch_origin = event.position
		_touch_dragging = false
		_start_drag(plot_pos)
	elif event.index == _touch_index:
		var was_multi: bool = _touch_dragging and drag_plots.size() > 1
		_touch_index = -1
		_touch_dragging = false
		_end_drag()
		if was_multi:
			get_viewport().set_input_as_handled()


func _touch_drag_motion(event: InputEventScreenDrag) -> void:
	if event.index != _touch_index or not is_dragging:
		return
	if not _touch_dragging:
		if _touch_origin.distance_to(event.position) < TOUCH_DRAG_MIN_MOVEMENT:
			return
		_touch_dragging = true
	var plot_pos = _get_plot_at_screen_position(event.position)
	if plot_pos != GridSentinel.INVALID_POSITION and not drag_plots.has(plot_pos):
		_drag_over_plot(plot_pos)


func _on_touch_tap(grid_pos: Vector2) -> void:
	# Handle touch tap on a plot tile — the tile IS the station's ground, so a
	# tile tap routes through the SAME one-finger seam as a bubble tap
	# (QII.handle_bubble_tap: unrevealed → wake, live → measure, measured → pop).
	# Spatial hierarchy via consume flag: whichever handler (bubble/tile) claims
	# the tap first wins; both route to the same seam so order doesn't matter.
	_verbose.debug("ui", "🎯", "PlotGridDisplay._on_touch_tap received! Position: %s" % grid_pos)
	# Same invisible-rack gate as _input(): a hidden rack's tiles still pass the
	# rect test in _get_plot_at_screen_position (only per-TILE visibility is
	# checked there), so in 3D mode this handler used to consume the tap and
	# double-dispatch handle_bubble_tap against the 3D field's own pick.
	if not visible:
		return
	var touch_input = _get_touch_input_manager()
	if not touch_input:
		return

	# PRIORITY CHECK: If bubble already consumed this tap, skip plot processing
	if touch_input.is_current_tap_consumed():
		_verbose.debug("ui", "⏩", "Tap already consumed by bubble, skipping plot selection")
		return

	var plot_pos = _get_plot_at_screen_position(grid_pos)
	_verbose.debug("ui", "", "Converted to plot grid grid_pos: %s" % plot_pos)
	if plot_pos != GridSentinel.INVALID_POSITION:
		touch_input.consume_current_tap()
		if instrument_input != null and instrument_input.has_method("handle_bubble_tap"):
			instrument_input.handle_bubble_tap(plot_pos)
			_verbose.debug("ui", "✅", "Tile tap routed to QII.handle_bubble_tap: %s" % plot_pos)
		else:
			# Fallback (no QII wired, e.g. bare-viz harnesses): legacy checkbox toggle.
			toggle_plot_selection(plot_pos)
			_verbose.debug("ui", "✅", "Plot checkbox toggled via touch tap: %s" % plot_pos)
	else:
		# NO PLOT: Let tap pass through
		_verbose.debug("ui", "⏩", "Touch tap at %s - no plot found" % grid_pos)


## The hold mark arrived: if that same press is still down on one plot, fire the
## hat's hold verb now (the release then does nothing more).
func _fire_hold(stamp: int, pos: Vector2i) -> void:
	if not is_dragging or stamp != _press_msec or drag_plots.size() > 1 or drag_start_pos != pos:
		return
	if instrument_input != null and instrument_input.has_method("handle_bubble_hold"):
		_hold_fired_stamp = stamp
		instrument_input.handle_bubble_hold(pos)


func _start_drag(pos: Vector2i) -> void:
	# Start drag selection from this plot
	is_dragging = true
	drag_plots.clear()
	drag_start_pos = pos
	# First plot in drag is automatically included
	drag_plots[pos] = true
	_verbose.debug("ui", "📱", "Drag started at %s" % pos)


func _drag_over_plot(pos: Vector2i) -> void:
	# Add plot to drag selection (if not already added)
	if not drag_plots.has(pos):
		drag_plots[pos] = true
		# Visual feedback - immediately toggle during drag
		if tiles.has(pos):
			tiles[pos].set_checkbox_selected(true)
		_verbose.debug("ui", "📱", "Drag over %s (total: %d plots)" % [pos, drag_plots.size()])


func _end_drag() -> void:
	# End drag selection - toggle all dragged plots
	is_dragging = false

	if drag_plots.size() <= 1:
		# Single plot or empty - handled by normal click
		drag_plots.clear()
		drag_start_pos = GridSentinel.INVALID_POSITION
		return

	# Multi-plot drag completed - skip the click handler that will fire next
	_skip_next_click = true

	# Toggle all dragged plots
	_verbose.debug("ui", "📱", "Drag ended - selecting %d plots: %s" % [drag_plots.size(), drag_plots.keys()])
	for pos in drag_plots.keys():
		if not selected_plots.has(pos):
			selected_plots[pos] = true
			if tiles.has(pos):
				tiles[pos].set_checkbox_selected(true)
			plot_selection_changed.emit(pos, true)  # NEW: emit selection
		# Note: We don't toggle off during drag - drag is always additive

	selection_count_changed.emit(selected_plots.size())
	drag_plots.clear()
	drag_start_pos = GridSentinel.INVALID_POSITION


func _get_plot_at_screen_position(screen_pos: Vector2) -> Vector2i:
	# Find which plot (if any) is at the given screen position
	# Check each VISIBLE tile using global rect
	for pos in tiles.keys():
		var tile = tiles[pos]
		# Skip hidden tiles (tiles from non-active biomes)
		if not tile.visible:
			continue
		var rect = tile.get_global_rect()
		if rect.has_point(screen_pos):
			return pos

	return GridSentinel.INVALID_POSITION  # No plot at this position


## ============================================================================
## GATE & ENTANGLEMENT LINE VISUALIZATION
## ============================================================================

var _time_accumulator: float = 0.0
var _check_connections_timer: float = 0.0
var _live_refresh_timer: float = 0.0  # throttle for live substrate/ripeness refresh
var _biome_router_connected: bool = false  # Track if we've done initial biome router setup


func _get_tile_center(grid_pos: Vector2i) -> Vector2:
	# Get center position for a tile in local coordinates for drawing.
	#
	# Uses the tile's actual rendered position rather than classical_plot_positions,
	# so drawing coordinates match where tiles are actually displayed.
	if tiles.has(grid_pos):
		var tile = tiles[grid_pos]
		# Convert tile's global center to PlotGridDisplay's local coords
		var global_center = tile.get_global_rect().get_center()
		return get_global_transform().affine_inverse() * global_center
	return Vector2.ZERO

func _process(delta: float) -> void:
	var t0 = Time.get_ticks_usec()
	# Update animation time and periodically check for connections to draw
	_time_accumulator += delta
	_check_connections_timer += delta
	time_accumulator += delta
	var t1 = Time.get_ticks_usec()

	# OPTIMIZATION: Viewport culling - only show tiles that are on-screen
	_apply_viewport_culling()
	var _t1b = Time.get_ticks_usec()

	# CRITICAL: Redraw EVERY FRAME while rejection effects are active (they're animated!)
	if rejection_effects.size() > 0:
		queue_redraw()
	var t2 = Time.get_ticks_usec()

	# Remove expired rejection effects
	for i in range(rejection_effects.size() - 1, -1, -1):
		var effect = rejection_effects[i]
		var age = time_accumulator - effect.start_time
		if age >= REJECTION_EFFECT_DURATION:
			rejection_effects.remove_at(i)
	var t3 = Time.get_ticks_usec()

	# Check for connections every 0.2 seconds (not every frame for performance)
	if _check_connections_timer >= 0.2:
		_check_connections_timer = 0.0
		if _has_visual_connections():
			queue_redraw()
	var t4 = Time.get_ticks_usec()

	# Live substrate refresh: the view-from-QC bubbles (probabilities) and the Berry
	# ripeness rings only change when tiles are re-read from farm state. Nothing else
	# drives that on a tick, so the substrate would look frozen between events. Refresh
	# at ~5 Hz so probabilities drift and ripeness fills visibly during play/fast-forward.
	_live_refresh_timer += delta
	if _live_refresh_timer >= 0.2:
		_live_refresh_timer = 0.0
		_refresh_live_tiles()
	var t5 = Time.get_ticks_usec()
	FrameCostLedger.add_us("viz_pgd", t5 - t0)

	if Engine.get_process_frames() % 60 == 0:
		_verbose.trace("ui", "⏱️", "PGD Process Trace: Total %d us (Sync: %d, Rejection: %d, Cleanup: %d, Connections: %d)" % [t4 - t0, t1 - t0, t2 - t1, t3 - t2, t4 - t3])

	# Report timing to UIPerformanceTracker
	var tracker = get_node_or_null("/root/UIPerformanceTracker")
	if tracker:
		tracker.record_time("PlotGridDisplay._process", t5 - t0)
	elif Engine.get_process_frames() % 300 == 0 and _verbose:
		_verbose.trace("ui", "⏱️", "UIPerformanceTracker autoload not found")


func _apply_viewport_culling() -> void:
	# OPTIMIZATION: Hide tiles that are off-screen to reduce rendering overhead.
	#
	# Only tiles within viewport + margin are rendered.
	# With 7 tiles on-screen (max) instead of 192, this is a 27x reduction in rendering!
	var viewport = get_viewport()
	if not viewport:
		return

	var viewport_rect = viewport.get_visible_rect()
	var margin = 100.0  # Extra margin to catch tiles being scrolled in
	var culling_rect = viewport_rect.grow(margin)

	# Track stats
	var visible_count = 0
	var culled_count = 0

	for pos in tiles:
		var tile = tiles[pos]
		if not tile:
			continue

		# Skip if already hidden by biome filter
		if tile.visible == false:
			culled_count += 1
			continue

		# Get tile's global rect
		var tile_rect = tile.get_global_rect()

		# Check if tile intersects with viewport + margin
		if culling_rect.intersects(tile_rect):
			tile.visible = true
			visible_count += 1
		else:
			tile.visible = false
			culled_count += 1

	# Debug output (every 5 seconds)
	if Engine.get_process_frames() % 300 == 0:
		_verbose.trace("ui", "📐", "Viewport culling: %d visible, %d culled (%.1fx reduction)" % [
			visible_count, culled_count, float(visible_count + culled_count) / max(visible_count, 1)
		])


func _has_visual_connections() -> bool:
	# Check if there are any visual connections to draw.
	#
	# Only checks for persistent gate infrastructure - entanglement
	# visualization is now delegated to biomes.
	if not farm or not farm.grid:
		return false

	# Check for any persistent gates (plot-level infrastructure)
	for pos in farm.grid.get_plot_positions():
		var plot = farm.grid.get_plot(pos)
		if plot and plot.has_method("get_active_gates"):
			var gates = plot.get_active_gates()
			if not gates.is_empty():
				return true

	return false


func _draw() -> void:
	# Draw persistent gate infrastructure between plots.
	#
	# NOTE: Entanglement lines (1-E) are NOT drawn here.
	# Biomes are responsible for rendering qubit-level entanglement visuals.
	# PlotGridDisplay only draws plot-level infrastructure (gates from 2-Q).
	var t0 = Time.get_ticks_usec()

	# ALWAYS draw rejection effects (even if farm is null)
	# These are drawn at z-index=2, above the UI (z-index=1)
	_draw_rejection_effects()

	if not farm or not farm.grid:
		return

	# Draw persistent gate infrastructure only
	# (entanglement visualization is delegated to biomes)
	_draw_persistent_gate_infrastructure()

	var t1 = Time.get_ticks_usec()
	var tracker = get_node_or_null("/root/UIPerformanceTracker")
	if tracker:
		tracker.record_time("PlotGridDisplay._draw", t1 - t0)


func _draw_rejection_effects():
	# Draw red pulsing circles for rejected actions
	#
	# Visual feedback when player tries to do something invalid (e.g., plant incompatible crop).
	# Effect pulses/grows outward from plot position and fades after REJECTION_EFFECT_DURATION.
	for effect in rejection_effects:
		var grid_pos = effect.grid_pos
		var age = time_accumulator - effect.start_time

		# Get plot screen position
		var plot_pos = classical_plot_positions.get(grid_pos)
		if not plot_pos:
			continue  # Plot not found

		# Animation progress (0.0 to 1.0)
		var progress = clamp(age / REJECTION_EFFECT_DURATION, 0.0, 1.0)

		# Red color with fade
		var red = Color(1.0, 0.2, 0.2, 1.0 - progress)

		# Pulsing expansion
		var base_radius = 30.0
		var max_radius = 60.0
		var pulse_radius = base_radius + (max_radius - base_radius) * progress

		# Draw outer glow ring (thicker, semi-transparent)
		var glow_color = red
		glow_color.a = (1.0 - progress) * 0.3
		draw_arc(plot_pos, pulse_radius, 0, TAU, 32, glow_color, 8.0, true)

		# Draw main ring (thinner, more opaque)
		var ring_color = red
		ring_color.a = 1.0 - progress
		draw_arc(plot_pos, pulse_radius, 0, TAU, 32, ring_color, 3.0, true)


func _draw_entanglement_lines() -> void:
	# Draw entanglement connection lines between entangled plots.
	#
	# Uses plot positions from classical_plot_positions.
	# Entanglement data comes from plot.entangled_plots dictionary.
	if not farm or not farm.grid:
		return

	var drawn_pairs: Dictionary = {}  # Track drawn pairs to avoid duplicates

	for pos in classical_plot_positions:
		var plot = farm.grid.get_plot(pos)
		if not plot or not plot.is_active():
			continue

		var _screen_pos = classical_plot_positions[pos]

		# Draw lines to all entangled partners
		for partner_id in plot.entangled_plots.keys():
			# Find partner plot position
			for other_pos in farm.grid.get_plot_positions():
				var other_plot = farm.grid.get_plot(other_pos)
				if other_plot and other_plot.plot_id == partner_id:
					# Create unique key to avoid drawing twice
					var key = str(min(pos.x * 100 + pos.y, other_pos.x * 100 + other_pos.y)) + "_" + str(max(pos.x * 100 + pos.y, other_pos.x * 100 + other_pos.y))
					if drawn_pairs.has(key):
						continue
					drawn_pairs[key] = true

					# Get tile centers for both plots
					var center_a = _get_tile_center(pos)
					var center_b = _get_tile_center(other_pos)

					if center_a != Vector2.ZERO and center_b != Vector2.ZERO:
						# Draw pulsing cyan entanglement line
						var pulse = (sin(_time_accumulator * 3.0) + 1.0) / 2.0
						var entangle_color = Color(0.3, 0.9, 1.0, 0.5 + pulse * 0.3)  # Cyan
						var line_width = 2.0 + pulse * 1.5

						draw_line(center_a, center_b, entangle_color, line_width)

					break


func _draw_persistent_gate_infrastructure() -> void:
	# Draw persistent gate infrastructure at plot positions.
	#
	# Gates are stored in plot.persistent_gates array.
	# Visual styles:
	# - Bell gates (2 plots): Gold/amber solid connection
	# - Cluster gates (3+ plots): Purple hub-and-spoke pattern
	if not farm or not farm.grid:
		return

	var drawn_gates: Dictionary = {}  # Track drawn gates to avoid duplicates

	for pos in farm.grid.get_plot_positions():
		var plot = farm.grid.get_plot(pos)
		if not plot:
			continue

		# Check for persistent gates on this plot
		var active_gates = plot.get_active_gates() if plot.has_method("get_active_gates") else []

		for gate in active_gates:
			var gate_type = gate.get("type", "")
			var linked_plots: Array = gate.get("linked_plots", [])

			if linked_plots.is_empty():
				continue

			# Create unique gate key to avoid duplicate draws
			var sorted_positions = linked_plots.duplicate()
			sorted_positions.sort()
			var gate_key = "%s_%s" % [gate_type, str(sorted_positions)]

			if drawn_gates.has(gate_key):
				continue
			drawn_gates[gate_key] = true

			# Collect tile center positions for linked plots
			var screen_positions: Array[Vector2] = []
			for linked_pos in linked_plots:
				var center = _get_tile_center(linked_pos)
				if center != Vector2.ZERO:
					screen_positions.append(center)

			if screen_positions.size() < 2:
				continue

			# Draw based on gate type
			match gate_type:
				"bell":
					_draw_bell_gate(screen_positions)
				"cluster":
					_draw_cluster_gate(screen_positions)
				_:
					_draw_bell_gate(screen_positions)


func _draw_bell_gate(positions: Array[Vector2]) -> void:
	# Draw Bell gate (2-node) as gold/amber connection with brackets
	if positions.size() < 2:
		return

	var p1 = positions[0]
	var p2 = positions[1]

	# Slow pulse for infrastructure (architectural, not particle-like)
	var pulse = (sin(_time_accumulator * 0.8) + 1.0) / 2.0
	var gate_color = Color(1.0, 0.75, 0.2, 0.6 + pulse * 0.2)  # Golden amber
	var line_width = 3.0 + pulse

	# Draw main connection line
	draw_line(p1, p2, gate_color, line_width)

	# Draw corner brackets at each end
	var bracket_size = 8.0
	var dir = (p2 - p1).normalized()
	var perp = Vector2(-dir.y, dir.x)

	# Bracket at p1
	draw_line(p1 + perp * bracket_size, p1 - perp * bracket_size, gate_color, line_width * 0.7)

	# Bracket at p2
	draw_line(p2 + perp * bracket_size, p2 - perp * bracket_size, gate_color, line_width * 0.7)


func _draw_cluster_gate(positions: Array[Vector2]) -> void:
	# Draw Cluster gate (N-node) as purple hub-and-spoke pattern
	if positions.size() < 2:
		return

	# Calculate centroid
	var centroid = Vector2.ZERO
	for pos in positions:
		centroid += pos
	centroid /= positions.size()

	# Slow pulse for infrastructure
	var pulse = (sin(_time_accumulator * 0.6) + 1.0) / 2.0
	var gate_color = Color(0.7, 0.4, 1.0, 0.5 + pulse * 0.2)  # Purple
	var line_width = 2.5 + pulse * 0.5

	# Draw spokes from centroid to each node
	for pos in positions:
		draw_line(centroid, pos, gate_color, line_width)

		# Draw small circle at each node
		draw_circle(pos, 5.0, gate_color)

	# Draw hub circle at centroid
	draw_circle(centroid, 8.0 + pulse * 2.0, gate_color)
