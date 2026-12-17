class_name OverlayManager
extends Node

# Access autoload safely (avoids compile-time errors)
@onready var _verbose = get_node_or_null("/root/VerboseConfig")
## Centralizes management of all overlays (Quests, Knowledge, Network, Map, System Menu)
## Handles overlay visibility, positioning, and menu actions.
## Save/load is owned by the X system surface (EscapeMenu, Keep tab) — there is
## no standalone save/load overlay.

# Preload dependencies

# Unified overlay stack system
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const OverlayBaseClass = preload("res://UI/Core/OverlayBase.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")

# Overlay instances
var quest_board: QuestBoard  # New modal 4-slot quest board (primary interface)
var escape_menu: EscapeMenu
# keyboard_hint_button REMOVED - controls/help now lives on Z
var biome_inspector: BiomeInspectorOverlay  # Biome inspection overlay
var map_meta_overlay: MapMetaOverlay  # Biome × faction map overlay

# Unified overlay registry
var overlays: Dictionary = {}  # _name → OverlayBase instance
var _pending_pair_scope: Array = []  # [biome_a_name, biome_b_name] passed from N → C
# Active overlay is tracked by OverlayStackManager
var inspector_overlay = null  # Density matrix inspector
var controls_overlay = null  # Keyboard controls reference
var atlas_overlay = null  # QubitAtlasOverlay
var welcome_overlay = null  # First-run welcome / how-to-play splash

# Reference to unified overlay stack (set by PlayerShell)
var overlay_stack = null  # OverlayStackManager

# Dependencies
var layout_manager
var quest_manager
var farm  # Farm reference for biome inspector

# Signals for menu actions
signal menu_resumed()

# Overlay stack signals
signal overlay_changed(overlay_name: String, is_open: bool)

# Once-per-lifetime latch for create_overlays(); a second call is a boot bug.
var _overlays_created: bool = false


func setup(layout_mgr, quest_mgr = null) -> void:
	# Initialize OverlayManager with required dependencies. The old 5-arg
	# signature (icon system, faction manager, conspiracy net) was retired-
	# system residue — every extra slot was passed null and never read.
	layout_manager = layout_mgr
	quest_manager = quest_mgr
	_verbose.info("ui", "📋", "OverlayManager initialized")


func set_overlay_stack(stack) -> void:
	# Set reference to OverlayStackManager for overlay management.
	overlay_stack = stack
	_verbose.info("ui", "📋", "OverlayManager connected to OverlayStackManager")


func _get_current_biome(farm_ref):
	# Get the current active biome object from farm (not the hardcoded biotic_flux)
	if not farm_ref:
		return null

	var current_biome_name := ""
	var observation = farm_ref.observation_frame if "observation_frame" in farm_ref else null
	if observation and observation.has_method("get_neutral_biome"):
		current_biome_name = observation.get_neutral_biome()
	elif farm_ref and farm_ref.has_method("get_current_biome"):
		var biome = farm_ref.get_current_biome()
		if biome and "biome_name" in biome:
			current_biome_name = str(biome.biome_name)

	if current_biome_name.is_empty():
		return null

	# Look up biome object in grid
	if farm_ref.grid and farm_ref.grid.has_biome(current_biome_name):
		return farm_ref.grid.get_biome(current_biome_name)

	return null


func _resolve_farm() -> Node:
	# Resolve the active farm through the current runtime authority graph.
	if farm and is_instance_valid(farm):
		return farm
	return InstrumentLocator.resolve_active_farm(self)


## ========================================
## VISIBILITY-BASED PROCESS MANAGEMENT
## ========================================

func _setup_visibility_processing(panel: Node) -> void:
	# Configure panel to enable/disable processing based on visibility.

	# When panel becomes visible, enable processing (_process() runs).
	# When panel becomes invisible, disable processing (saves CPU).
	if not panel:
		return

	# Disable processing initially if panel is hidden
	if panel.has_method("set_process"):
		if "visible" in panel and not panel.visible:
			panel.set_process(false)
			_verbose.debug("ui", "⏸️", "Disabled processing for hidden panel: %s" % panel.name)

	# Connect visibility change signal to toggle processing
	if panel.has_signal("visibility_changed"):
		panel.visibility_changed.connect(func():
			if panel.has_method("set_process"):
				panel.set_process(panel.visible)
				if panel.visible:
					_verbose.debug("ui", "▶️", "Enabled processing for panel: %s" % panel.name)
				else:
					_verbose.debug("ui", "⏸️", "Disabled processing for panel: %s" % panel.name)
		)


func create_overlays(parent: Control) -> void:
	# Create all overlay panels and add them to parent — once per manager
	# lifetime. The manager is built fresh by each PlayerShell and this has
	# exactly one call site; a second call means two boots are driving one
	# manager. That's a real bug: fail LOUD, never silently skip.
	if _overlays_created:
		push_error("OverlayManager.create_overlays() called twice — duplicate boot path feeding one manager")
		return
	_overlays_created = true

	if not layout_manager:
		push_error("OverlayManager: layout_manager not set before create_overlays()")
		return

	# Force parent (OverlayLayer) to update its size based on anchors
	parent.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.set("layout_mode", 1)  # Control.LayoutMode.ANCHORS (enum not exposed to GDScript)
	# Force immediate size update
	if parent.is_inside_tree():
		var viewport_size = parent.get_viewport().get_visible_rect().size
		parent.set_size(viewport_size)
		_verbose.debug("ui", "📏", "OverlayLayer forced to size: %s" % viewport_size)

	# Create Quest Board (New Modal 4-Slot System - Primary Interface)
	quest_board = QuestBoard.new()
	if layout_manager:
		quest_board.set_layout_manager(layout_manager)
	if quest_manager:
		quest_board.set_quest_manager(quest_manager)
	quest_board.visible = false
	quest_board.z_index = 14
	parent.add_child(quest_board)

	# Connect signals
	quest_board.quest_accepted.connect(_on_quest_board_quest_accepted)
	quest_board.quest_completed.connect(_on_quest_board_quest_completed)
	quest_board.quest_abandoned.connect(_on_quest_board_quest_abandoned)
	_verbose.info("ui", "📋", "Quest Board created (C key)")
	_setup_visibility_processing(quest_board)

	# SimStatsOverlay merged into InspectorOverlay (N key) — perf stats live there.

	# Create Escape Menu
	escape_menu = EscapeMenu.new()
	if layout_manager and escape_menu.has_method("set_layout_manager"):
		escape_menu.set_layout_manager(layout_manager)
	escape_menu.z_index = 18  # System tier - below action bars
	escape_menu.deactivate()
	parent.add_child(escape_menu)
	register_overlay("escape_menu", escape_menu)

	# Connect escape menu signals
	escape_menu.resume_pressed.connect(_on_menu_resume)
	_verbose.info("ui", "🎮", "Escape menu created (ESC to toggle)")
	_setup_visibility_processing(escape_menu)

	# KeyboardHintButton removed - controls/help now lives on the Z shell menu

	# Create Biome Inspector Overlay (now extends Control with internal CanvasLayer)
	biome_inspector = BiomeInspectorOverlay.new()
	# z_index managed by OverlayStackManager via overlay_tier property
	parent.add_child(biome_inspector)
	biome_inspector.overlay_closed.connect(_on_biome_inspector_closed)
	_verbose.info("ui", "🌍", "Biome inspector overlay created (B to toggle)")
	_setup_visibility_processing(biome_inspector)

	# Create unified overlays
	_create_overlays(parent)

	# Update positions after layout is ready
	await get_tree().process_frame
	update_positions()


func update_positions() -> void:
	# Update positions of all overlays based on layout_manager
	if not layout_manager:
		return



func _on_biome_inspector_closed() -> void:
	# Handle biome inspector overlay closed signal
	pass


# _create_keyboard_hint_button REMOVED
# Z opens ControlsOverlay via PlayerShell, and M is the biome × faction map.


# ============================================================================
# MENU SIGNAL HANDLERS
# ============================================================================

func _on_menu_resume() -> void:
	# Resume from the system menu — close every open overlay so the player
	# returns to the live game in one step, regardless of how deep the stack
	# was when they hit R.
	close_all_overlays()
	menu_resumed.emit()


func _on_quest_board_quest_accepted(quest: Dictionary) -> void:
	# Handle when player accepts a quest from quest board
	_verbose.info("quest", "📋", "Quest accepted from board: %s - %s" % [quest.get("faction", ""), quest.get("body", "")])


func _on_quest_board_quest_completed(quest_id: int, _rewards: Dictionary) -> void:
	# Handle when player completes a quest from quest board
	_verbose.info("quest", "🎉", "Quest completed from board: ID %d" % quest_id)


func _on_quest_board_quest_abandoned(quest_id: int) -> void:
	# Handle when player abandons a quest from quest board
	_verbose.info("quest", "❌", "Quest abandoned from board: ID %d" % quest_id)


# ============================================================================
# OVERLAY STACK SYSTEM
# ============================================================================
# Overlays extend OverlayBase and are registered here for stack-based
# management and shared keyboard routing.

func _create_overlays(parent: Control) -> void:
	# Create and register all stack-managed overlays.
	_verbose.info("ui", "📊", "Creating overlay stack...")

	# Uniform sites go through _spawn_registered_overlay (slop knot #20). The
	# three sites with signal wiring interleaved (quest_board / escape_menu /
	# biome_inspector, in create_overlays above) stay verbatim on purpose:
	# their connect-vs-add_child ordering is load-bearing (#197/#243 history).

	# Inspector Overlay (density matrix visualization; centers its own panel)
	inspector_overlay = _spawn_registered_overlay(
		parent, InspectorOverlay.new(), "inspector", {"z_index": 11})

	# Controls Overlay (keyboard reference)
	controls_overlay = _spawn_registered_overlay(
		parent, ControlsOverlay.new(), "controls", {"z_index": 11})

	# Welcome / how-to-play splash (shown once on first run by GameRoot;
	# dismiss begins tutorial). Modal tier; no visibility processing —
	# GameRoot drives it directly.
	welcome_overlay = _spawn_registered_overlay(
		parent, WelcomeOverlay.new(), "welcome",
		{"z_index": 14, "visibility_processing": false})

	# Atom Atlas (V — atoms / icons / signature / affinity)
	atlas_overlay = _spawn_registered_overlay(
		parent, QubitAtlasOverlay.new(), "atlas", {"z_index": 11})

	# Register existing overlays that already implement OverlayBase methods
	if quest_board:
		register_overlay("quests", quest_board)

	# BiomeInspectorOverlay already implements OverlayBase methods
	if biome_inspector:
		register_overlay("biome_detail", biome_inspector)

	# M surface — biome × faction relationships
	map_meta_overlay = _spawn_registered_overlay(
		parent, MapMetaOverlay.new(), "map_meta")

	# Neighborhood Graph — GraphEdit cluster view of the active biome's reservoir.
	# No top-level keybind yet (ZXCVBNM is full + in flux); reachable as a menu
	# button via MenuRegistry (keycode -1). Assign a key when the keymap settles.
	_spawn_registered_overlay(
		parent, NeighborhoodGraphOverlay.new(), "neighborhood_graph")

	_verbose.info("ui", "📊", "Overlay stack created with %d overlays" % overlays.size())


## Shared spawn for the UNIFORM overlay sites (slop knot #20): z-index →
## layout manager → add_child → registration → visibility processing, in
## exactly the order every one of these sites already used. Sites that
## interleave signal connects do NOT come through here.
func _spawn_registered_overlay(parent: Control, node, reg_name: String, opts: Dictionary = {}):
	if opts.has("z_index"):
		node.z_index = int(opts["z_index"])
	if layout_manager and node.has_method("set_layout_manager"):
		node.set_layout_manager(layout_manager)
	parent.add_child(node)
	register_overlay(reg_name, node)
	if bool(opts.get("visibility_processing", true)):
		_setup_visibility_processing(node)
	return node


func register_overlay(_name: String, overlay) -> void:
	# Register an overlay for stack management.

	# Args:
	# _name: Unique identifier (e.g., "inspector", "quests")
	# overlay: OverlayBase instance
	if overlays.has(_name):
		_verbose.warn("ui", "⚠️", "overlay '%s' already registered, replacing" % _name)

	# Anonymous nodes ("@Control@276") make stack forensics unreadable — every
	# registered overlay carries its registry key as its node name.
	if overlay is Node and str(overlay.name).begins_with("@"):
		overlay.name = _name

	overlays[_name] = overlay
	if overlay is OverlayBaseClass and MenuRegistry.is_information_overlay(_name):
		overlay.install_menu_navigation(step_menu_page, close_all_overlays)
		if overlay is Surface:
			var refresh := _refresh_page_title.bind(overlay)
			if not overlay.overlay_opened.is_connected(refresh):
				overlay.overlay_opened.connect(refresh)
				overlay.frame_changed.connect(refresh.unbind(2))
	if overlay and overlay.has_signal("overlay_closed"):
		var close_callable = Callable(self, "_on_registered_overlay_closed").bind(_name)
		if not overlay.overlay_closed.is_connected(close_callable):
			overlay.overlay_closed.connect(close_callable)
	_verbose.info("ui", "📋", "Registered overlay: %s" % _name)


func unregister_overlay(_name: String) -> void:
	# Unregister an overlay.
	if overlays.has(_name):
		overlays.erase(_name)
		_verbose.info("ui", "📋", "Unregistered overlay: %s" % _name)


# The mounted tab is the page cursor. A notification, direct tab click or
# legacy shortcut can change it without going through step_menu_page().
func _menu_page() -> String:
	if overlay_stack.is_empty():
		return "play"
	var top = overlay_stack.get_top()
	var menu = overlays.find_key(top)
	if menu == null or not MenuRegistry.is_information_overlay(menu):
		return ""  # system, welcome, debug or another modal owns input
	return menu + "/" + top.frame_id if top is Surface else menu


func _refresh_page_title(surface: Surface) -> void:
	if surface != get_active_overlay():
		return
	var hat := ToolConfig.get_current_frame()
	var label := "The Demos" if hat == "demos" else ToolConfig.get_frame_name_label(hat)
	surface.set_title("%s · %s" % [label, MenuRegistry.page_label(_menu_page())])


## Shell hook for unclaimed key presses after the active overlay gets first refusal.
func handle_menu_page_key(event: InputEvent) -> bool:
	var direction := MenuRegistry.page_step(event)
	return direction != 0 and step_menu_page(direction)


## Both arrows and both keys land here. Skip unavailable routes before
## changing the stack, including tabs absent from a reduced build.
func step_menu_page(direction: int) -> bool:
	if not overlay_stack or direction == 0:
		return false
	var current := _menu_page()
	if current.is_empty():
		return false
	var pages := MenuRegistry.pages_for_hat(ToolConfig.get_current_frame())
	# An out-of-hat tab entered via a shortcut steps from the Farm boundary.
	var index := maxi(0, pages.find(current))
	for offset in range(1, pages.size() + 1):
		var page := pages[posmod(index + signi(direction) * offset, pages.size())]
		if page == "play":
			close_all_overlays()
			return true
		var menu := page.get_slice("/", 0)
		var frame := page.get_slice("/", 1) if page.contains("/") else ""
		var target = overlays.get(menu)
		if not target is OverlayBaseClass or not UIProgression.is_menu_active(menu):
			continue
		if frame != "" and (not target is Surface or frame not in target.frame_ids):
			continue
		# Controls must choose its tab before the first render. The board
		# resets to live Deals on activation, so select Manifold afterwards.
		if menu == "controls":
			target.open_on_tab(frame)
		var already_open: bool = target == get_active_overlay()
		if not already_open:
			toggle_overlay(menu)
		if page == "quests/deals":
			if already_open:
				target.show_commitments_focused()  # leave History
		elif menu != "controls" and frame != "":
			target.set_frame(frame)
		target.scroll_menu_to_top()
		return true
	return false


## Open the C surface (quests) scoped to a tensor pair. Call this instead of
## open_overlay("quests") when transferring scope from the N network frame.
func open_overlay_with_pair(_name: String, biome_a_name: String, biome_b_name: String) -> bool:
	_pending_pair_scope = [biome_a_name, biome_b_name]
	return open_overlay(_name)


## Write a pair scope without opening an overlay. N calls this on GHJKL selection
## so that when the player presses C (ZXCVBNM ring), the scope is already set.
func set_pending_pair_scope(biome_a_name: String, biome_b_name: String) -> void:
	_pending_pair_scope = [biome_a_name, biome_b_name]


func open_overlay(_name: String) -> bool:
	# Open an overlay by _name.

	# Uses OverlayStackManager for unified overlay management.
	# Returns true if overlay was opened successfully.
	if not overlays.has(_name):
		# Overlays not ready yet (or were torn down by reset()). Silent no-op.
		return false

	var overlay = overlays[_name]
	var farm_ref = _resolve_farm()

	if _name == "inspector" and overlay.has_method("set_biome"):
		if farm_ref and farm_ref.has_method("get_current_biome"):
			var biome = farm_ref.get_current_biome()
			if biome:
				overlay.set_biome(biome)

	# QuestBoard needs quest_manager and current_biome
	if _name == "quests":
		if overlay.has_method("set_quest_manager") and quest_manager:
			overlay.set_quest_manager(quest_manager)
		if overlay.has_method("set_biome") and farm_ref:
			var biome = _get_current_biome(farm_ref)
			if biome:
				overlay.set_biome(biome)
		# Pair-mode scope (N → C handoff). Cleared after read so reopening the
		# C surface without explicit scope returns to single-biome mode.
		if _pending_pair_scope.size() == 2 and overlay.has_method("set_pair_scope"):
			var scope_a: String = str(_pending_pair_scope[0])
			var scope_b: String = str(_pending_pair_scope[1])
			overlay.set_pair_scope(scope_a, scope_b)
			_announce_contract_scope(scope_a, scope_b)
			_pending_pair_scope = []
		elif overlay.has_method("clear_pair_scope"):
			overlay.clear_pair_scope()

	# MapMetaOverlay needs the active farm and biome.
	if _name == "map_meta":
		if farm_ref:
			overlay.farm = farm_ref
		if overlay.has_method("set_biome") and farm_ref:
			var biome = _get_current_biome(farm_ref)
			if biome:
				overlay.set_biome(biome)

	# BiomeInspectorOverlay needs farm reference
	if _name == "biome_detail":
		if farm_ref:
			overlay.farm = farm_ref

	# Use OverlayStackManager for unified management
	if overlay_stack:
		overlay_stack.push(overlay)
	else:
		# Fallback: activate directly when no stack manager is available
		overlay.activate()

	_verbose.info("ui", "📖", "Opened overlay: %s" % _name)
	_log_overlay_open_next_frame(_name, overlay)
	overlay_changed.emit(_name, true)
	_raise_toast_column()
	return true


func _announce_contract_scope(biome_a_name: String, biome_b_name: String) -> void:
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell and shell.has_method("show_hint"):
		shell.show_hint("[color=#cfe6ff]N → C scope:[/color] %s × %s" % [biome_a_name, biome_b_name])


func warm_shell_surfaces(force_refresh: bool = false) -> void:
	# Prewarm shell-level overlay caches before the title card is shown or
	# before the first visible open. Safe to call repeatedly.
	if escape_menu and escape_menu.has_method("warm_cache"):
		escape_menu.warm_cache(force_refresh)


func _log_overlay_open_next_frame(_name: String, overlay: Control) -> void:
	# Deferred one-frame diagnostics for overlay open visibility/layering issues.
	if not is_inside_tree():
		return
	call_deferred("_log_overlay_open_next_frame_deferred", _name, overlay)


func _log_overlay_open_next_frame_deferred(_name: String, overlay: Control) -> void:
	# Deferred one-frame diagnostics for overlay open visibility/layering issues.
	if not is_inside_tree():
		return
	var top_name = "none"
	var stack_size = 0
	if overlay_stack:
		stack_size = overlay_stack.size()
		var top = overlay_stack.get_top()
		if top:
			top_name = top.name

	var panel_exists = false
	if overlay and overlay.has_method("get_panel"):
		panel_exists = overlay.get_panel() != null

	var msg = "overlay='%s' visible=%s in_tree=%s z=%d size=%.1fx%.1f pos=(%.1f,%.1f) panel=%s stack_top=%s stack_size=%d" % [
		_name,
		overlay.visible if overlay else false,
		overlay.is_inside_tree() if overlay else false,
		overlay.z_index if overlay else -1,
		overlay.size.x if overlay else 0.0,
		overlay.size.y if overlay else 0.0,
		overlay.global_position.x if overlay else 0.0,
		overlay.global_position.y if overlay else 0.0,
		panel_exists,
		top_name,
		stack_size
	]
	_verbose.info("ui", "🔎", "QuestOverlayFrame+1 %s" % msg)
	_verbose.info("test", "🧪", "QuestOverlayFrame+1 %s" % msg)


func close_overlay() -> void:
	# Close the top overlay on the stack.
	if not overlay_stack:
		return

	var top = overlay_stack.get_top()
	if not top:
		return

	var overlay_name = top.overlay_name if top.get("overlay_name") else top.name
	overlay_stack.pop()

	_verbose.info("ui", "📕", "Closed overlay: %s" % overlay_name)
	overlay_changed.emit(overlay_name, false)


func _close_registered_overlay(_name: String) -> void:
	# Close a registered overlay through the current runtime authority.
	if not overlays.has(_name):
		return

	var overlay = overlays[_name]
	if overlay_stack and overlay_stack.has_overlay(overlay):
		overlay_stack.pop_overlay(overlay)
	else:
		if overlay.has_method("deactivate"):
			overlay.deactivate()
		else:
			overlay.visible = false

	overlay_changed.emit(_name, false)


func _on_registered_overlay_closed(_name: String) -> void:
	# Synchronize stack state when a registered overlay closes itself.
	if not overlays.has(_name) or not overlay_stack:
		return

	var overlay = overlays[_name]
	if overlay_stack.dismiss_overlay(overlay):
		overlay_changed.emit(_name, false)


func close_all_overlays() -> void:
	# Close all registered overlays (used by logger config for mutual exclusion).
	if not overlay_stack:
		return

	for overlay_key in overlays.keys():
		var overlay = overlays[overlay_key]
		if overlay_stack.has_overlay(overlay):
			overlay_stack.pop_overlay(overlay)
			overlay_changed.emit(overlay_key, false)


func reset() -> void:
	# Deactivate all overlays and drop farm-scoped refs for the new session.
	# Overlay nodes and overlay_stack are app-lifetime (same as PlayerShell)
	# and stay registered so ESC / ZXCVBNM keep working after a restart.
	close_all_overlays()
	if escape_menu:
		if escape_menu.has_method("deactivate"):
			escape_menu.deactivate()
		if escape_menu.has_method("invalidate_cached_save_slots"):
			escape_menu.invalidate_cached_save_slots()
	# Drop only farm-scoped refs; overlay refs and stack are kept alive.
	farm = null
	quest_manager = null


## The objective portal's tap (ActFilament): the LINK half of tracker +
## link. Opens the playthrough surface landed on the Arc tab — X → I in
## one touch, the mouse/touch door the parity audits kept flagging.
## Radio-button semantics like toggle_overlay, but never CLOSES: re-tapping
## the portal re-asserts the Arc instead of bouncing the overlay shut.
func open_controls_on_arc() -> void:
	open_event_home("arc")


## Open (never close) the menu a notification's path chip names.
## Path is the breadcrumb on the toast (`[XY]`, `[V]`, `[C]`); route ids
## (`arc`, `commitments:12`) share this door so a body-tap never expands
## in place — it goes where the information is stored.
func open_event_home(key: String, quest_id: int = -1) -> void:
	var k := str(key).strip_edges()
	var ku := k.to_upper()
	# Do not flatten the toast that sent us here. The card stays above the
	# menu so its text rides with the player (wave 8 literalist lost the
	# Arc instruction the moment X opened).
	_raise_toast_column()
	if k.begins_with("supply:"):
		open_board_on_supply(k.substr(7))
		return
	if k.begins_with("biome:"):
		scoot_toward(k.substr(6))
		return
	if k.begins_with("commitments"):
		var view := "history" if k == "commitments_history" else "active"
		var qid := quest_id
		var parts := k.split(":")
		if parts.size() == 2 and parts[1].is_valid_int():
			qid = int(parts[1])
		open_board_on_commitments(qid, view)
		return
	# X's tabs share C's grammar (SurfaceRooms): XT Self, XY Arc,
	# XI Guide, XO Story.
	var x_tab := _x_tab_for(ku)
	if x_tab != "":
		_ensure_open("controls")
		var controls = overlays.get("controls")
		if controls != null and controls.has_method("show_tab_named"):
			controls.show_tab_named(x_tab)
		return
	if ku == "V" or ku == "ATLAS":
		_ensure_open("atlas")
		return
	if ku == "Q" or ku == "C" or ku == "QUESTS" or ku == "BOARD":
		open_board_on_commitments()
		return
	if ku == "N" or ku == "INSPECTOR":
		_ensure_open("inspector")
		return
	if ku == "M" or ku == "MAP":
		_ensure_open("map_meta")
		return
	if ku == "B" or ku == "BIOME":
		_ensure_open("biome_detail")
		return
	if ku == "Z" or ku == "SYSTEM":
		_ensure_open("escape_menu")
		return
	if ku == "X" or ku == "CONTROLS":
		_ensure_open("controls")


## X tab named by a home key: a tab name ("ARC") or X plus its key ("XY").
static func _x_tab_for(ku: String) -> String:
	if ku == "ARC" or ku == "XY":
		return "arc"
	if ku == "GUIDE" or ku == "XI":
		return "guide"
	if ku == "STORY" or ku == "XO":
		return "story"
	if ku == "SELF" or ku == "XT":
		return "self"
	return ""


func is_event_home_open(key: String) -> bool:
	var k := str(key).strip_edges()
	var ku := k.to_upper()
	if k.begins_with("supply:"):
		return false  # the walk can be needed while the board is open on another biome/tab
	if k.begins_with("commitments") or ku == "Q" or ku == "C" or ku == "QUESTS" or ku == "BOARD":
		return _overlay_is_open("quests")
	var x_tab := _x_tab_for(ku)
	if x_tab != "":
		if not _overlay_is_open("controls"):
			return false
		var controls = overlays.get("controls")
		return controls != null and controls.has_method("is_on_tab") and bool(controls.is_on_tab(x_tab))
	if ku == "V" or ku == "ATLAS":
		return _overlay_is_open("atlas")
	return false


func _overlay_is_open(overlay_name: String) -> bool:
	if not overlays.has(overlay_name):
		return false
	var overlay = overlays[overlay_name]
	return overlay != null and overlay_stack != null and overlay_stack.has_overlay(overlay)


func _flatten_toasts_for_home(key: String) -> void:
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell != null and shell.has_method("flatten_toasts_for_home"):
		shell.flatten_toasts_for_home(key)


func _raise_toast_column() -> void:
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell != null and shell.has_method("raise_notification_column"):
		shell.raise_notification_column()


func _ensure_open(overlay_name: String) -> void:
	if not overlays.has(overlay_name):
		return
	var overlay = overlays[overlay_name]
	if not (overlay_stack and overlay_stack.has_overlay(overlay)):
		toggle_overlay(overlay_name)


## The commitments door — same semantics as open_controls_on_arc but for the
## quest board: open (never close) landed on Commitments, optionally with one
## quest's row selected. ContractChip's ready-glow taps here; toast routes
## will share it.
func open_board_on_commitments(quest_id: int = -1, view: String = "active") -> void:
	if not overlays.has("quests"):
		return
	var overlay = overlays["quests"]
	if not (overlay_stack and overlay_stack.has_overlay(overlay)):
		toggle_overlay("quests")
	if overlay.has_method("show_commitments_focused"):
		overlay.show_commitments_focused(quest_id, view)


## The supply door (toast route "supply:<emoji>", owner ruling 2026-10-29):
## stand in the biome whose board carries the rescue trade for `emoji` (the
## Village), open the board on Market, and select that trade's row. Navigation
## ONLY — the row is left disarmed, so the player's own two taps (or R) accept.
func open_board_on_supply(emoji: String) -> void:
	var e := str(emoji).strip_edges()
	var biome := ""
	for t in CampaignRuntime.supply_trades(e):
		var b := str(t.get("biome", ""))
		if b == "Village":
			biome = b
			break
		if biome == "":
			biome = b
	if biome != "":
		var abm = get_node_or_null("/root/ActiveBiomeManager")
		if abm != null and abm.has_method("get_slot_for_biome") \
				and int(abm.get_slot_for_biome(biome)) >= 0 and abm.has_method("set_active_biome"):
			abm.set_active_biome(biome)
	if not overlays.has("quests"):
		return
	var overlay = overlays["quests"]
	if not (overlay_stack and overlay_stack.has_overlay(overlay)):
		toggle_overlay("quests")
	if overlay.has_method("show_supply_focused"):
		overlay.show_supply_focused(e)


## ClickLadder rung 3: close whatever menu is open and walk toward the
## task. An explicit biome wins; otherwise UIProgression.objective_target()
## names it. Empty biome still closes — standing on the field IS the scoot
## when the next verb is already here.
func scoot_toward(biome: String = "") -> void:
	var target := str(biome).strip_edges()
	if target == "":
		target = str(UIProgression.objective_target().get("biome", "")).strip_edges()
	if target != "":
		var abm = get_node_or_null("/root/ActiveBiomeManager")
		# Only stand in a country that's already on the rail. Woodlot is in
		# BIOME_ORDER, so set_active_biome would dump a player into an empty
		# field before Captain has discovered it — the loom-then-lumber-yard
		# stall. Close the catalog anyway; the spotlight names the tool.
		var on_rail := true
		if abm != null and abm.has_method("get_slot_for_biome"):
			on_rail = int(abm.get_slot_for_biome(target)) >= 0
		if on_rail and abm != null and abm.has_method("set_active_biome"):
			var previous: String = abm.get_active_biome()
			abm.set_active_biome(target)
			if target != previous and abm.get_active_biome() == target:
				var shell = InstrumentLocator.resolve_player_shell(self)
				var input = shell.instrument_input if shell != null else null
				if input != null:
					input.confirm_biome_switch(previous, target, abm.get_slot_key(abm.get_slot_for_biome(target)))
	close_all_overlays()


func toggle_overlay(_name: String) -> void:
	# Toggle an overlay open/closed.

	# Behavior:
	# - If this overlay is already open → close it
	# - If another overlay is open → close it, then open this one
	# - If no overlay is open → open this one

	# This gives "radio button" behavior for ZXCVBN keys.
	if not overlays.has(_name):
		# Overlays may not be created yet (early input) or were torn down
		# by reset(). Silently no-op rather than spam the log.
		return

	var overlay = overlays[_name]

	# Check if this specific overlay is already open
	if overlay_stack and overlay_stack.has_overlay(overlay):
		# Same key pressed twice → close it
		overlay_stack.pop_overlay(overlay)
		overlay_changed.emit(_name, false)
		return

	# Close any other registered overlay that's currently open (radio button behavior)
	if overlay_stack:
		for other_name in overlays.keys():
			var other_overlay = overlays[other_name]
			if overlay_stack.has_overlay(other_overlay):
				overlay_stack.pop_overlay(other_overlay)
				overlay_changed.emit(other_name, false)

	# Open the requested overlay
	open_overlay(_name)


func is_overlay_active() -> bool:
	# Check if any overlay is currently on the stack.
	if overlay_stack:
		return not overlay_stack.is_empty()
	return false


func get_active_overlay():
	# Get the top overlay from the stack, or null.
	if overlay_stack:
		return overlay_stack.get_top()
	return null


func get_overlay(_name: String):
	# Get a registered overlay by _name, or null.
	return overlays.get(_name, null)


func has_overlay(_name: String) -> bool:
	# Check whether an overlay _name is registered.
	return overlays.has(_name)


func get_registered_overlays() -> Array:
	# Get list of all registered overlay names.
	return overlays.keys()
