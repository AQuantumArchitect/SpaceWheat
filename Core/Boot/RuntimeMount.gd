class_name RuntimeMount
extends RefCounted

## Attaches view-side stuff to a live Farm: visualization (force graph, atlases, layout),
## UI mount (FarmUI, PlotGridDisplay, QuantumInstrumentInput, FarmSurface, SnapshotService),
## and music check.
##
## Owns:
## - stage_visualization (Stage 3B)
## - stage_ui (Stage 3C, async)
## - stage_music (Stage 3E)
## - bubble quality decision + emoji atlas collection helpers
##
## RefCounted; takes farm/shell/quantum_viz Nodes as parameters from the orchestrator.

const PerfOptimizer = preload("res://Core/Settings/PerformanceOptimizer.gd")

var _verbose  # Injected from BootManager (VerboseConfig)


func _init(verbose) -> void:
	_verbose = verbose


func stage_visualization(farm: Node, quantum_viz: Node) -> void:
	# Stage 3B: Initialize visualization (force graph, atlases, layout).
	# Returns silently on early-out paths (headless, null viz); orchestrator emits the
	# `visualization_ready` signal regardless, matching original behavior.
	_verbose.info("boot", "📍", "Stage 3B: Visualization")
	var is_headless = RuntimeEnv.is_headless()

	if not quantum_viz:
		if is_headless:
			_verbose.info("boot", "ℹ️", "Headless rig: QuantumViz unavailable (expected)")
		else:
			_verbose.warn("boot", "⚠️", "QuantumViz is null - skipping visualization")
		return

	# Register biomes with QuantumForceGraph (direct - no controller middleman)
	if not quantum_viz.layout_calculator:
		if is_headless:
			_verbose.info("boot", "ℹ️", "Headless rig: layout calculator unavailable (expected)")
		else:
			_verbose.warn("boot", "⚠️", "BiomeLayoutCalculator not created - visualization disabled")
		return

	_verbose.info("boot", "✓", "QuantumForceGraph created")
	_verbose.info("boot", "✓", "BiomeLayoutCalculator ready")
	_verbose.info("boot", "✓", "Layout positions computed")

	# Collect biomes for setup (canonical source: farm.grid)
	var biomes = {}
	if farm.biome_enabled and farm.grid:
		for biome_name in farm.grid.get_biome_names():
			var biome = farm.grid.get_biome(biome_name)
			if biome:
				biomes[biome_name] = biome

	# Quantum visualization setup (direct QuantumForceGraph - no controller)
	if biomes.size() > 0:
		_verbose.info("boot", "💭", "Setting up quantum visualization...")
		for biome_name in biomes:
			quantum_viz.biomes[biome_name] = biomes[biome_name]

		# Initialize layout and setup.
		# setup() hydrates any already-bound terminals from the TerminalPool,
		# including save/restore state, before we attach the live farm signals.
		quantum_viz.update_layout(true)
		var farm_grid = farm.grid if "grid" in farm else null
		var terminal_pool = farm.terminal_pool if "terminal_pool" in farm else null
		quantum_viz.setup(biomes, farm_grid, terminal_pool)

		# Wire farm signals → QuantumForceGraph so new explores create bubbles.
		# setup() handles current state hydration; connect_to_farm() is the live delta lane.
		if quantum_viz.has_method("connect_to_farm"):
			quantum_viz.connect_to_farm(farm)

		# Re-run layout NOW that biome_evolution_batcher is wired.
		# update_layout() pushes biome oval centers to the batcher's cache so they can be
		# forwarded to the C++ ForceGraphEngine once it finishes async initialization.
		quantum_viz.update_layout(false)

		# Seed node positions from layout calculator before C++ engine takes over.
		# This gives sane initial positions so there's no one-frame pile-up at origin.
		if quantum_viz.quantum_nodes.size() > 0:
			for node in quantum_viz.quantum_nodes:
				if node and node.biome_name and quantum_viz.layout_calculator:
					var new_pos = quantum_viz.layout_calculator.get_parametric_position(
						node.biome_name, node.parametric_t, node.parametric_ring
					)
					node.position = new_pos
					node.classical_anchor = new_pos
			_verbose.info("boot", "🔄", "Seeded %d node positions from layout" % quantum_viz.quantum_nodes.size())

		_verbose.info("boot", "✓", "Quantum viz ready")

	# Pre-compile GPU shaders before creating force graph (requires Vulkan RenderingDevice)
	var _rd_check = RenderingServer.create_local_rendering_device()
	var _has_rd = _rd_check != null
	if _rd_check:
		_rd_check.free()
	if biomes.size() > 0:
		_verbose.info("boot", "🎨", "Building emoji atlas...")

		# Collect all emojis (biomes JSON + factions JSON + runtime from loaded biomes)
		var all_emojis = collect_all_emojis(biomes)
		_verbose.info("boot", "🎨", "  Total unique: %d emojis" % all_emojis.size())

		# Build atlas with graceful fallback (skip in headless mode)
		var EmojiAtlasBatcherClass = load("res://Core/Visualization/EmojiAtlasBatcher.gd")
		var atlas_batcher = EmojiAtlasBatcherClass.new()

		if is_headless:
			_verbose.info("boot", "ℹ️", "Headless mode detected - skipping atlas build (text fallback)")
		else:
			# Try to build atlas, but don't fail if it errors
			_verbose.info("boot", "🎨", "  Attempting atlas build (may take 10-30 seconds)...")
			atlas_batcher.build_atlas_cached(all_emojis, quantum_viz)
			if atlas_batcher._atlas_built:
				_verbose.info("boot", "✓", "Emoji atlas ready (%d emojis)" % atlas_batcher._emoji_uvs.size())
			else:
				_verbose.warn("boot", "⚠️", "Atlas build failed - using text fallback for all emojis")

		# Pass atlas to quantum viz (even if empty - will use text fallback)
		if quantum_viz.has_method("set_emoji_atlas_batcher"):
			quantum_viz.set_emoji_atlas_batcher(atlas_batcher)

		# Build bubble shape atlas for GPU-accelerated bubble rendering
		_verbose.info("boot", "🔮", "Building bubble atlas...")
		var BubbleAtlasBatcherClass = load("res://Core/Visualization/BubbleAtlasBatcher.gd")
		var bubble_atlas = BubbleAtlasBatcherClass.new()
		if bubble_atlas.build_atlas():
			_verbose.info("boot", "✓", "Bubble atlas ready (%d templates)" % bubble_atlas._template_uvs.size())

			var bubble_quality := resolve_bubble_quality(bubble_atlas)
			bubble_atlas.set_graphics_quality(bubble_quality)
			_verbose.info("boot", "🖥️", "Bubble quality: %s" % bubble_quality_name(bubble_atlas, bubble_quality))

			# Pass atlas to the quantum viz graph for use by bubble renderer
			if quantum_viz.has_method("set_bubble_atlas_batcher"):
				quantum_viz.set_bubble_atlas_batcher(bubble_atlas)
		else:
			_verbose.warn("boot", "⚠️", "Bubble atlas build failed - using C++ fallback")

	# Initial explored terminals are sourced from save/scenario state
	# (GameStateSerializer plot restore), not hardcoded boot-time auto-explore.


func resolve_bubble_quality(bubble_atlas) -> int:
	var override := RuntimeEnv.bubble_quality_override()
	match override:
		"low":
			return bubble_atlas.GraphicsQuality.LOW
		"medium", "med":
			return bubble_atlas.GraphicsQuality.MEDIUM
		"high":
			return bubble_atlas.GraphicsQuality.HIGH
		_:
			pass

	if PerfOptimizer.detect_software_renderer():
		return bubble_atlas.GraphicsQuality.LOW
	return bubble_atlas.GraphicsQuality.HIGH


func bubble_quality_name(bubble_atlas, quality: int) -> String:
	match quality:
		bubble_atlas.GraphicsQuality.LOW:
			return "LOW"
		bubble_atlas.GraphicsQuality.MEDIUM:
			return "MEDIUM"
		bubble_atlas.GraphicsQuality.HIGH:
			return "HIGH"
		_:
			return "UNKNOWN(%d)" % quality


func stage_ui(farm: Node, shell: Node, quantum_viz: Node, world_builder) -> void:
	# Stage 3C: Initialize UI (FarmUI, PlotGridDisplay, QuantumInstrumentInput, FarmSurface,
	# SnapshotService). Async — caller must `await`.
	# `world_builder` is needed only for ensure_quantum_instrument() — kept stateless.
	_verbose.info("boot", "📍", "Stage 3C: UI Initialization")

	# Verify shell is a PlayerShell with expected methods
	if not shell.has_method("load_farm_ui"):
		push_error("BootManager: shell is not a PlayerShell! Type: %s, Script: %s" % [
			shell.get_class(),
			shell.get_script().resource_path if shell.get_script() else "no script"
		])
		return

	# Load and instantiate FarmUI scene
	_verbose.info("boot", "🔍", "Loading FarmUI.tscn...")
	var farm_ui_scene = load("res://UI/FarmUI.tscn")
	assert(farm_ui_scene != null, "FarmUI.tscn not found!")

	_verbose.info("boot", "🔍", "Instantiating FarmUI...")
	var farm_ui = farm_ui_scene.instantiate() as Control
	assert(farm_ui != null, "FarmUI failed to instantiate!")
	_verbose.info("boot", "✓", "FarmUI instantiated")

	# INJECT DEPENDENCIES BEFORE ADD_CHILD
	# This allows PlotGridDisplay._ready() to have all dependencies available,
	# creating tiles synchronously during tree entry (cleaner boot sequence).
	var plot_grid_display = farm_ui.get_node("PlotGridDisplay")
	if plot_grid_display:
		# Inject in order: farm → grid_config → layout_calculator → biomes
		plot_grid_display.inject_farm(farm)
		plot_grid_display.inject_grid_config(farm.grid_config)

		# The plot rack needs its own BiomeLayoutCalculator regardless of which
		# graph renderer is active — it used to piggyback on QuantumForceGraph's
		# instance, which left the rack unpositioned (all tiles stacked at the
		# origin) whenever the 3D field replaced it. RefCounted, no renderer
		# dependency, so it's cheap to own independently (owner ruling 2026-08-02:
		# the 2D rack is a separate fixed panel, not spatially tied to 3D).
		if plot_grid_display.has_method("inject_layout_calculator"):
			var calc: BiomeLayoutCalculator = quantum_viz.layout_calculator if quantum_viz else BiomeLayoutCalculator.new()
			plot_grid_display.inject_layout_calculator(calc)
			_verbose.info("boot", "✓", "PlotGridDisplay layout_calculator: %s" % ("QuantumForceGraph's" if quantum_viz else "standalone (3D mode)"))

		# Owner ruling 2026-08-03 (supersedes 2026-08-02's "separate fixed panel"
		# ruling above): seeing the 2D rack live alongside the 3D field, Luke
		# doesn't want it on screen. Hide it in 3D mode only; it keeps tracking
		# plot/selection state underneath (QuantumInstrumentInput still routes
		# through it below). PlotGridDisplay gates its own _input/_on_touch_tap
		# on this same `visible` flag (polish pass 2026-08-04) — hiding alone
		# left the rack invisibly eating taps and double-dispatching them
		# against the 3D field's picks; the selection ring now lives in
		# QuantumField3D (set_focused_plot), fed by QII.selection_changed.
		if not quantum_viz:
			plot_grid_display.visible = false

		if farm.grid and farm.grid.has_biomes():
			plot_grid_display.inject_biomes(farm.grid.get_all_biomes())
			_verbose.info("boot", "✓", "PlotGridDisplay dependencies pre-injected")
		else:
			_verbose.warn("boot", "⚠️", "No biomes to inject - PlotGridDisplay will have no tiles")

		# Wire plot positions to QuantumForceGraph for tethering (2D-only: the 3D field's
		# orbs have their own Fibonacci layout, no tile tethering)
		if quantum_viz and plot_grid_display.has_signal("plot_positions_changed"):
			if not plot_grid_display.plot_positions_changed.is_connected(quantum_viz.update_plot_positions):
				plot_grid_display.plot_positions_changed.connect(quantum_viz.update_plot_positions)
				_verbose.info("boot", "📡", "PlotGridDisplay connected to QuantumForceGraph anchors")

		# The LIVE field renderer — the 2D force graph, or the 3D cognifold field
		# FarmView holds in 3D mode (GameRoot mounts it before boot_runtime, so it
		# exists by now). These two contracts used to be quantum_viz-guarded, which
		# silently dropped them in 3D: MI webs/trails were always-on and pause didn't
		# freeze the field.
		var field_renderer: Node = quantum_viz
		if field_renderer == null:
			var fv = shell.get_tree().get_first_node_in_group("farm_view")
			if fv != null and fv.has_method("get_field_renderer"):
				field_renderer = fv.get_field_renderer()

		# Inspection layers follow the B microscope: the default view is the
		# clean metro map; deep-physics webs draw only while B is open.
		if field_renderer and field_renderer.has_method("on_overlay_changed") \
				and shell.overlay_manager and shell.overlay_manager.has_signal("overlay_changed"):
			if not shell.overlay_manager.overlay_changed.is_connected(field_renderer.on_overlay_changed):
				shell.overlay_manager.overlay_changed.connect(field_renderer.on_overlay_changed)
				_verbose.info("boot", "📡", "OverlayManager connected to field-renderer inspection layers")

		# E-pause freezes the renderer's idle motion — motion means "time is passing".
		if field_renderer and shell.has_signal("paused_changed") \
				and field_renderer.has_method("set_time_flow_scale"):
			var flow_cb := func(is_paused: bool):
				field_renderer.set_time_flow_scale(0.0 if is_paused else 1.0)
			if not shell.paused_changed.is_connected(flow_cb):
				shell.paused_changed.connect(flow_cb)
				_verbose.info("boot", "📡", "PlayerShell pause connected to sim-flow clock")

	# NOW add to tree - _ready() runs with all dependencies available
	_verbose.info("boot", "🔍", "Mounting FarmUI in shell (triggers _ready)...")
	shell.load_farm_ui(farm_ui)
	_verbose.info("boot", "✓", "FarmUI mounted in shell")

	# Set farm reference in PlayerShell (needed for quest board)
	shell.farm = farm
	_verbose.info("boot", "✓", "Farm reference set in PlayerShell")

	# Setup remaining FarmUI parts (ResourcePanel wiring, signal connections)
	# PlotGridDisplay injection is idempotent - guards prevent double tile creation
	_verbose.info("boot", "🔍", "Calling farm_ui.setup_farm()...")
	farm_ui.setup_farm(farm)
	_verbose.info("boot", "✓", "farm_ui.setup_farm() complete")

	# Create and inject QuantumInstrumentInput (single input projection)
	_verbose.info("boot", "🔍", "Creating QuantumInstrumentInput...")
	var instrument_input = Node.new()
	var QuantumInstrumentScript = load("res://UI/Core/QuantumInstrumentInput.gd")
	instrument_input.set_script(QuantumInstrumentScript)
	instrument_input.name = "QuantumInstrumentInput"
	_verbose.info("boot", "🔍", "Adding QuantumInstrumentInput to shell (triggers _ready)...")
	shell.add_child(instrument_input)
	_verbose.info("boot", "✓", "QuantumInstrumentInput added to tree")

	# Inject dependencies
	instrument_input.inject_farm(farm)
	if plot_grid_display:
		instrument_input.inject_plot_grid_display(plot_grid_display)

		# Connect multi-select checkbox signal to PlotGridDisplay
		instrument_input.plot_checked.connect(plot_grid_display.set_plot_checked)
		_verbose.info("boot", "✓", "Multi-select checkbox signals connected")
	farm_ui.instrument_input = instrument_input

	# CRITICAL: Connect instrument_input signals to action bar AFTER instrument_input exists
	# (farm_setup_complete fires too early, before instrument_input is created)
	if shell.has_method("connect_to_quantum_input"):
		shell.connect_to_quantum_input()
		_verbose.info("boot", "✓", "QuantumInstrumentInput connected to action bars")

	var instrument = world_builder.ensure_quantum_instrument(farm)
	shell.quantum_instrument = instrument
	instrument_input.inject_instrument(instrument)
	_verbose.info("boot", "🎛️", "QuantumInstrument ready (unified game mechanics API)")

	# Mount FarmSurface — the live instrument's snapshot contract.
	const FarmSurfaceScript = preload("res://UI/Core/FarmSurface.gd")
	var farm_surface = FarmSurfaceScript.new()
	farm_surface.name = "FarmSurface"
	shell.add_child(farm_surface)
	var abm = (Engine.get_main_loop().root.get_node_or_null("/root/ActiveBiomeManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	farm_surface.bind(instrument, abm)
	if farm_surface.has_method("bind_tool_input"):
		farm_surface.bind_tool_input(instrument_input)
	farm_surface.mount()
	if "farm_surface" in shell:
		shell.farm_surface = farm_surface
	_verbose.info("boot", "🔭", "FarmSurface mounted (surface snapshot contract)")

	# Loop-feedback layer (Mini-Metro pass): floating "+N emoji" pop rewards +
	# the pinned contract chip. Cosmetic-only listeners on existing signals.
	var shell_overlay_layer = shell.get_node_or_null("OverlayLayer")
	if shell_overlay_layer:
		# Tear down leftover session chrome FIRST. Minting FloatingRewardLayer
		# before this loop used to queue_free the brand-new gather fliers
		# (ContractChip / ActFilament survived only because they are created
		# after the sweep).
		if "quest_manager" in shell and shell.quest_manager:
			for leftover in ["ContractChip", "ActFilament", "FloatingRewardLayer"]:
				var old = shell_overlay_layer.get_node_or_null(leftover)
				if old and is_instance_valid(old):
					old.queue_free()
			var old_spot = shell.get_node_or_null("ObjectiveSpotlight")
			if old_spot and is_instance_valid(old_spot):
				old_spot.queue_free()

		var reward_layer = FloatingRewardLayer.new()
		reward_layer.name = "FloatingRewardLayer"
		reward_layer.z_index = 90  # above overlays (≤18), below toasts (100)
		shell_overlay_layer.add_child(reward_layer)
		reward_layer.setup(farm, quantum_viz, farm_ui.resource_panel)
		_verbose.info("boot", "✨", "FloatingRewardLayer ready (pop → +N flier)")

		if "quest_manager" in shell and shell.quest_manager:
			# The contract corner derives its top from the layout manager —
			# the old hand-tuned 140/202 tracked "resource bar + one chip band"
			# and went stale every re-band.
			var lm = shell.get("layout_manager")
			var corner_top := 140.0
			if lm != null and lm.has_method("get_resource_bar_height") \
					and lm.has_method("get_action_row_height"):
				corner_top = float(lm.get_resource_bar_height()) \
					+ float(lm.get_action_row_height())
				# + the TimeBar placeholder (2026-08-25), which now sits between
				# the resource strip and the first chip band.
				if lm.has_method("get_time_bar_height"):
					corner_top += float(lm.get_time_bar_height())

			var contract_chip = ContractChip.new()
			contract_chip.name = "ContractChip"
			contract_chip.z_index = 90
			shell_overlay_layer.add_child(contract_chip)
			contract_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			# Sits directly at corner_top now — ActFilament moved out from
			# above it (bottom-left declutter, 2026-08-25), so no extra
			# vertical block is needed to clear the banner anymore.
			contract_chip.offset_top = corner_top
			contract_chip.offset_right = -20.0
			contract_chip.offset_left = -190.0
			contract_chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			contract_chip.setup(shell.quest_manager, shell.overlay_manager)
			_verbose.info("boot", "📋", "ContractChip ready (pinned active contracts)")

			# Act filament — the objective banner: the ONE live objective as
			# screen text. Bottom-RIGHT (2026-08-25, second pass). It left the
			# crowded top-right corner for bottom-LEFT earlier the same day,
			# which put it straight on top of the field's portal rail — the
			# labelled biome orbs run down the empty LEFT side
			# (QuantumField3D._rebuild_portals pins them at x = -4.2). The
			# right side is the genuinely free corner, so the whole
			# banner+toast column lives there; PlayerShell's HintToastStack
			# still stacks upward from just above it.
			# Tap still opens X (Arc).
			var act_filament = ActFilament.new()
			act_filament.name = "ActFilament"
			# Absolute z with the toast stack (140): relative 90 used to DRAW
			# under a later full-rect menu's pick. PlayerShell raises this
			# column to last-child after mint so tree order matches the z.
			act_filament.z_as_relative = false
			act_filament.z_index = 140
			shell_overlay_layer.add_child(act_filament)
			act_filament.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
			act_filament.offset_right = -20.0
			act_filament.offset_left = -20.0 - ActFilament.BANNER_WIDTH
			# QERF band + hat/mode band (2026-08-24 re-band) + a breathing gap,
			# so the banner sits just above the bottom action-bar stack rather
			# than touching it. PlayerShell's HintToastStack mirrors this exact
			# formula to know where the banner's TOP edge lands.
			var bottom_reserved := 2.0 * float(lm.get_action_row_height()) + 16.0 if lm != null and lm.has_method("get_action_row_height") else 158.0
			act_filament.offset_bottom = -bottom_reserved
			act_filament.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			act_filament.setup(shell.quest_manager, farm, shell.overlay_manager)
			if shell.has_method("raise_notification_column"):
				shell.raise_notification_column()
			_verbose.info("boot", "🧵", "ActFilament ready (objective banner, bottom-right)")

			# Objective spotlight — the SAME live objective ActFilament speaks,
			# but shown: a looping pulse on whichever menu/hat chip is next.
			# Renders nothing of its own; only reaches into action_bar_manager's
			# existing rows, so it doesn't need OverlayLayer real estate.
			if "action_bar_manager" in shell and shell.action_bar_manager:
				var objective_spotlight = ObjectiveSpotlight.new()
				objective_spotlight.name = "ObjectiveSpotlight"
				shell.add_child(objective_spotlight)
				objective_spotlight.setup(shell.action_bar_manager)
				_verbose.info("boot", "✨", "ObjectiveSpotlight ready (next-target pulse)")

			# Act postcards: when a fired flag COMPLETES its act, auto-capture a
			# postcard — the player's per-act "solution stats" card (headed only;
			# the capture reads real viewport pixels).
			if not DisplayServer.get_name().to_lower().contains("headless") \
					and shell.quest_manager.has_signal("story_flag_fired"):
				var qm_ref = shell.quest_manager
				var farm_ref = farm
				var act_cb := func(_flag_id: String, flag: Dictionary):
					if CampaignFixture.replaying or bool(flag.get("ending", false)):
						return  # Finale postcards are earned on claim.
					var act: int = int(flag.get("act", -1))
					if act < 0 or not is_instance_valid(farm_ref) or not ("story_flags_fired" in farm_ref):
						return
					if not qm_ref.has_method("get_all_story_flags"):
						return
					# StoryAtlas.act_complete honors branch_group: the five
					# village_path_* doors are mutually optional — requiring
					# ALL of them made the act-5 postcard unreachable.
					if not StoryAtlas.act_complete(act, farm_ref.story_flags_fired,
							qm_ref.get_all_story_flags(), str(flag.get("campaign", ""))):
						return
					var cap = farm_ref.get_tree().get_first_node_in_group("postcard_capture")
					if cap != null and cap.has_method("capture"):
						cap.capture("📮 Act %d complete (%s) — postcard saved" % [int(flag.get("campaign_act", act)), StoryAtlas.campaign_title_for_flag(flag)])
				qm_ref.story_flag_fired.connect(act_cb)
				farm.tree_exiting.connect(func():
					if is_instance_valid(qm_ref) and qm_ref.story_flag_fired.is_connected(act_cb):
						qm_ref.story_flag_fired.disconnect(act_cb)
				, CONNECT_ONE_SHOT)
				_verbose.info("boot", "📮", "Act-postcard listener armed")

	# Autosave ring: every story beat + a 5-minute heartbeat write into the
	# 3 rotating auto slots (SaveLoadCoordinator.autosave is throttled and
	# boot-gated). Runs headless too — rig sessions deserve recovery as well.
	var gsm_auto = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm_auto and "save_load" in gsm_auto and gsm_auto.save_load:
		if "quest_manager" in shell and shell.quest_manager \
				and shell.quest_manager.has_signal("story_flag_fired"):
			var auto_cb := func(_flag_id: String, _flag: Dictionary):
				# Deferred: the flag fires mid-action; capture at a frame boundary.
				gsm_auto.save_load.call_deferred("autosave", "story beat")
			var autosave_quests: QuestManager = shell.quest_manager
			autosave_quests.story_flag_fired.connect(auto_cb)
			farm.tree_exiting.connect(func():
				if is_instance_valid(autosave_quests) and autosave_quests.story_flag_fired.is_connected(auto_cb):
					autosave_quests.story_flag_fired.disconnect(auto_cb)
			, CONNECT_ONE_SHOT)
		if "quest_manager" in shell and shell.quest_manager:
			var quests: QuestManager = shell.quest_manager
			var ending_id := str(CampaignRuntime.campaign(StoryAtlas.MAIN_CAMPAIGN).get("ending", ""))
			var finish_cb := func(quest_id: int, _rewards: Dictionary):
				if ending_id == "" or CampaignFixture.replaying:
					return
				for row in quests.completed_quests:
					if int(row.get("id", -1)) == quest_id and str(row.get("source_flag", "")) == ending_id:
						_finish_demos.call_deferred(farm, shell, gsm_auto)
						break
			quests.quest_completed.connect(finish_cb)
			farm.tree_exiting.connect(func():
				if is_instance_valid(quests) and quests.quest_completed.is_connected(finish_cb):
					quests.quest_completed.disconnect(finish_cb)
			, CONNECT_ONE_SHOT)
		var auto_timer := Timer.new()
		auto_timer.name = "AutosaveHeartbeat"
		auto_timer.wait_time = 300.0
		auto_timer.autostart = true
		auto_timer.timeout.connect(func():
			if is_instance_valid(gsm_auto) and gsm_auto.get("save_load") != null:
				gsm_auto.save_load.autosave("heartbeat")
		)
		shell.add_child(auto_timer)
		_verbose.info("boot", "🔁", "Autosave ring armed (story beats + 5-min heartbeat)")

	# Create SnapshotService for diagnostics/state snapshots shared by UI + headless runners
	const SnapshotServiceClass = preload("res://Core/Instrumentation/SnapshotService.gd")
	var snapshot_service = SnapshotServiceClass.new()
	snapshot_service.name = "SnapshotService"
	shell.add_child(snapshot_service)
	shell.snapshot_service = snapshot_service
	snapshot_service.setup(farm, shell)
	snapshot_service.inject_instrument(instrument)
	_verbose.info("boot", "🎛️", "SnapshotService ready (diagnostics + rig snapshots)")

	_verbose.info("boot", "✓", "QuantumInstrumentInput created (Musical Spindle)")


func _finish_demos(farm: Node, shell: Node, gsm: Node) -> void:
	if not is_instance_valid(farm) or not is_instance_valid(shell) or gsm.active_farm != farm:
		return
	# Capture after StoryEngine writes the payoff. The opening beat may have
	# just occupied the ordinary timed autosave.
	gsm.save_load.autosave("The Demos completed", true)
	if RuntimeEnv.is_headless():
		return
	var layer := shell.get_node_or_null("OverlayLayer")
	if layer == null or layer.has_node("EndingOverlay"):
		return
	var capture := farm.get_tree().get_first_node_in_group("postcard_capture")
	if capture != null and capture.has_method("capture"):
		await capture.capture("📮 The Demos complete — postcard saved")
	if not is_instance_valid(layer) or not is_instance_valid(farm) or gsm.active_farm != farm:
		return
	var ending := EndingOverlay.new()
	ending.name = "EndingOverlay"
	layer.add_child(ending)
	ending.begin(farm, shell)


func stage_music() -> void:
	# Stage 3E: Seed initial music track.
	_verbose.info("boot", "📍", "Stage 3E: Music")

	var music = (Engine.get_main_loop().root.get_node_or_null("/root/MusicManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not music:
		_verbose.warn("boot", "⚠️", "MusicManager not found - skipping music")
		return

	var abm = (Engine.get_main_loop().root.get_node_or_null("/root/ActiveBiomeManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	var active_biome: String = abm.get_active_biome() if abm and abm.has_method("get_active_biome") else ""
	if not active_biome.is_empty():
		music.play_biome_track(active_biome)
		_verbose.info("boot", "🎵", "Music started: %s" % active_biome)
	else:
		_verbose.info("boot", "🔇", "No active biome — music starts silent")


func collect_all_emojis(biomes: Dictionary) -> Array:
	# Extract ALL unique emojis for atlas building.
	# Uses IconRegistry.build_emoji_universe() to get emojis from BiomeRegistry +
	# FactionRegistry, plus runtime emojis from currently loaded biomes.
	var icon_registry = (Engine.get_main_loop().root.get_node_or_null("/root/IconRegistry") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	# Start with all emojis from BiomeRegistry + FactionRegistry
	var unique_emojis: Dictionary = {}
	for emoji in icon_registry.build_emoji_universe():
		unique_emojis[emoji] = true

	# Also include runtime emojis from currently loaded biomes
	for biome_name in biomes:
		var biome = biomes[biome_name]
		if not biome:
			continue

		# PRIMARY SOURCE: Use viz_cache.get_emojis() if available (most complete)
		if biome.has_method("get_emoji_pair_for_qubit") or (biome.has_meta("viz_cache") or "viz_cache" in biome):
			if biome.viz_cache and biome.viz_cache.has_method("get_emojis"):
				var biome_emojis = biome.viz_cache.get_emojis()
				if biome_emojis:
					for emoji in biome_emojis:
						unique_emojis[emoji] = true
					continue  # Got emojis from viz_cache, skip to next biome

		# FALLBACK: Use quantum_computer register_map
		if not biome.quantum_computer:
			continue

		var qc = biome.quantum_computer
		var register_map = qc.register_map
		if not register_map:
			continue

		# Get all emojis from register map coordinates
		if "coordinates" in register_map:
			for emoji in register_map.coordinates.keys():
				if not emoji.is_valid_ascii():
					unique_emojis[emoji] = true

		# Also get from axes (north/south poles)
		if "axes" in register_map:
			for axis_id in register_map.axes:
				var axis = register_map.axes[axis_id]
				if axis.has("north") and not axis.north.is_valid_ascii():
					unique_emojis[axis.north] = true
				if axis.has("south") and not axis.south.is_valid_ascii():
					unique_emojis[axis.south] = true

	return unique_emojis.keys()
