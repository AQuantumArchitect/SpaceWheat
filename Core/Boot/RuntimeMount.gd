class_name RuntimeMount
extends RefCounted

## Attaches view-side stuff to a live Farm: the UI mount (FarmUI, PlotGridDisplay,
## QuantumInstrumentInput, FarmSurface, SnapshotService) and the music check.
##
## Owns:
## - stage_ui (Stage 3C, async)
## - stage_music (Stage 3E)
##
## RefCounted; takes farm/shell Nodes as parameters from the orchestrator.

var _verbose  # Injected from BootManager (VerboseConfig)


func _init(verbose) -> void:
	_verbose = verbose


func stage_ui(farm: Node, shell: Node, world_builder) -> void:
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

		# The plot rack needs its own BiomeLayoutCalculator.
		if plot_grid_display.has_method("inject_layout_calculator"):
			plot_grid_display.inject_layout_calculator(BiomeLayoutCalculator.new())
			_verbose.info("boot", "✓", "PlotGridDisplay layout_calculator: own")

		# Owner ruling 2026-08-03 (supersedes 2026-08-02's "separate fixed panel"
		# ruling): seeing the 2D rack live alongside the 3D field, Luke doesn't
		# want it on screen. Hide it; it keeps tracking plot/selection state
		# underneath (QuantumInstrumentInput still routes through it below).
		# PlotGridDisplay gates its own _input/_on_touch_tap on this same
		# `visible` flag (polish pass 2026-08-04) — hiding alone left the rack
		# invisibly eating taps and double-dispatching them against the 3D
		# field's picks; the selection ring now lives in QuantumField3D
		# (set_focused_plot), fed by QII.selection_changed.
		plot_grid_display.visible = false

		if farm.grid and farm.grid.has_biomes():
			plot_grid_display.inject_biomes(farm.grid.get_all_biomes())
			_verbose.info("boot", "✓", "PlotGridDisplay dependencies pre-injected")
		else:
			_verbose.warn("boot", "⚠️", "No biomes to inject - PlotGridDisplay will have no tiles")

		# The field renderer FarmView holds (GameRoot mounts it before boot_runtime).
		var field_renderer: Node = null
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
		# A bound method: the shell outlives this renderer, and Godot drops the
		# connection when the renderer is freed.
		if field_renderer and shell.has_signal("paused_changed") \
				and field_renderer.has_method("set_world_held"):
			if not shell.paused_changed.is_connected(field_renderer.set_world_held):
				shell.paused_changed.connect(field_renderer.set_world_held)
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
		reward_layer.setup(farm, farm_ui.resource_panel)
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
				var act_cb := func(flag_id: String, flag: Dictionary):
					if CampaignFixture.replaying:
						return  # a start-at-beat fixture replaying ancestors earns no postcards
					var act: int = int(flag.get("act", -1))
					if act < 0 or not ("story_flags_fired" in farm_ref):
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
				if not shell.quest_manager.story_flag_fired.is_connected(act_cb):
					shell.quest_manager.story_flag_fired.connect(act_cb)
					_verbose.info("boot", "📮", "Act-postcard listener armed")

				# island_free ceremony (and the demo's 🍼 win, #123): a
				# real close (title → postcard montage → stats → credits →
				# door). Headed only, same guard as postcards; the flag has
				# already fired when this spawns (pure presentation).
				var shell_ref = shell
				var overlay_layer_ref = shell_overlay_layer
				var ending_cb := func(_flag_id: String, flag: Dictionary):
					# The main campaign's ending, or the demo's win (#123).
					EndingOverlay.spawn_for_flag(flag, overlay_layer_ref, farm_ref, shell_ref)
				if not shell.quest_manager.story_flag_fired.is_connected(ending_cb):
					shell.quest_manager.story_flag_fired.connect(ending_cb)
					_verbose.info("boot", "🚪", "island_free ceremony listener armed")

	# Story shelf and autosave ring: every story beat writes its shelf file and, with a
	# 5-minute heartbeat, the 3 rotating auto slots (SaveLoadCoordinator.autosave is
	# throttled and boot-gated). Runs headless too — rig sessions deserve recovery as well.
	var gsm_auto = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm_auto and "save_load" in gsm_auto and gsm_auto.save_load:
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
	bind_farm_listeners(farm, shell, gsm_auto)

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


## What listens to one farm through the shell, which outlives it: the hold, and the story
## beats' shelf and autosave writes. stage_ui binds the booted farm; a path load binds the
## farm it built (GameStateManager._refresh_runtime_bindings).
static func bind_farm_listeners(farm: Node, shell: Node, gsm: Node) -> void:
	if not farm.transport_changed.is_connected(shell._on_transport_changed):
		farm.transport_changed.connect(shell._on_transport_changed)
	shell._on_transport_changed(farm.is_past())
	var quests = shell.get("quest_manager")
	if quests == null or gsm == null or gsm.get("save_load") == null:
		return
	# A bound Callable counts as connected whatever it is bound to, so the last farm's
	# shelf hook has to go before this one's can be connected.
	var shelve: Callable = gsm.save_load.shelve_story_beat.bind(farm.get_instance_id())
	if quests.story_flag_fired.is_connected(shelve):
		quests.story_flag_fired.disconnect(shelve)
	quests.story_flag_fired.connect(shelve)
	if not quests.story_flag_fired.is_connected(gsm.save_load.autosave_on_beat):
		quests.story_flag_fired.connect(gsm.save_load.autosave_on_beat)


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
