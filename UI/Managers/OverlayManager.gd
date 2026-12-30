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
const OverlayBaseClass = preload("res://UI/Core/OverlayBase.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")

# Overlay instances
var quest_board: QuestBoard  # New modal 4-slot quest board (primary interface)
var escape_menu: EscapeMenu
var biome_inspector: BiomeInspectorOverlay  # Biome inspection overlay
var map_meta_overlay: MapMetaOverlay  # Biome × faction map overlay

# Unified overlay registry
var overlays: Dictionary = {}  # _name → OverlayBase instance
var _pending_pair_scope: Array = []  # [biome_a_name, biome_b_name] from the Network page to Deals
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
## The page on screen, its badge or the worn hat changed (the menu row's captions).
signal page_changed()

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
	var active_manager = get_node_or_null("/root/ActiveBiomeManager")
	if active_manager and active_manager.has_method("get_active_biome"):
		current_biome_name = active_manager.get_active_biome()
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
	_verbose.info("ui", "📋", "Quest Board created")
	_setup_visibility_processing(quest_board)

	# SimStatsOverlay merged into InspectorOverlay — perf stats live there.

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
	_verbose.info("ui", "🎮", "Escape menu created")
	_setup_visibility_processing(escape_menu)

	# Create Biome Inspector Overlay (now extends Control with internal CanvasLayer)
	biome_inspector = BiomeInspectorOverlay.new()
	# z_index managed by OverlayStackManager via overlay_tier property
	parent.add_child(biome_inspector)
	biome_inspector.overlay_closed.connect(_on_biome_inspector_closed)
	_verbose.info("ui", "🌍", "Biome inspector overlay created")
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

	# Atom Atlas (atoms / icons / signature / affinity)
	atlas_overlay = _spawn_registered_overlay(
		parent, QubitAtlasOverlay.new(), "atlas", {"z_index": 11})

	# Register existing overlays that already implement OverlayBase methods
	if quest_board:
		register_overlay("quests", quest_board)

	# BiomeInspectorOverlay already implements OverlayBase methods
	if biome_inspector:
		register_overlay("biome_detail", biome_inspector)

	# Biome × faction relationships
	map_meta_overlay = _spawn_registered_overlay(
		parent, MapMetaOverlay.new(), "map_meta")

	# Neighborhood Graph — GraphEdit cluster view of the active biome's reservoir.
	_spawn_registered_overlay(
		parent, NeighborhoodGraphOverlay.new(), "neighborhood_graph")

	# The Ace's time page: the story and strike marks as rows.
	_spawn_registered_overlay(parent, TimePage.new(), "time", {"z_index": 11})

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
	if overlay and overlay.has_signal("overlay_closed"):
		var close_callable = Callable(self, "_on_registered_overlay_closed").bind(_name)
		if not overlay.overlay_closed.is_connected(close_callable):
			overlay.overlay_closed.connect(close_callable)
	if MenuRegistry.is_page_overlay(_name) and overlay.has_method("install_menu_navigation"):
		overlay.install_menu_navigation(step_page, close_all_overlays)
	# A render re-declares the action chips; a page's badge is re-read with it.
	if overlay and overlay.has_signal("action_labels_changed"):
		var labels_callable = Callable(self, "_refresh_page_title").bind(overlay)
		if not overlay.action_labels_changed.is_connected(labels_callable):
			overlay.action_labels_changed.connect(labels_callable)
	if overlay and overlay.has_signal("frame_changed"):
		var frame_callable = Callable(self, "_on_page_frame_changed").bind(overlay)
		if not overlay.frame_changed.is_connected(frame_callable):
			overlay.frame_changed.connect(frame_callable)
	_verbose.info("ui", "📋", "Registered overlay: %s" % _name)


func unregister_overlay(_name: String) -> void:
	# Unregister an overlay.
	if overlays.has(_name):
		overlays.erase(_name)
		_verbose.info("ui", "📋", "Unregistered overlay: %s" % _name)


## Write a pair scope without opening an overlay. The Network page calls this on row
## selection, so that when Deals opens the scope is already set.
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
		# Pair-mode scope (Network → Deals). Cleared after read so reopening Deals
		# without an explicit scope returns to single-biome mode.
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

	# The microscope and the time page read the farm
	if _name == "biome_detail" or _name == "time":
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
	_refresh_page_title(overlay)
	overlay_changed.emit(_name, true)
	_raise_toast_column()
	return true


func _announce_contract_scope(biome_a_name: String, biome_b_name: String) -> void:
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell and shell.has_method("show_hint"):
		shell.show_hint("[color=#cfe6ff]Deals scope:[/color] %s × %s" % [biome_a_name, biome_b_name])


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
	# and stay registered so ESC and the step keys keep working after a restart.
	close_all_overlays()
	if escape_menu:
		if escape_menu.has_method("deactivate"):
			escape_menu.deactivate()
		if escape_menu.has_method("invalidate_cached_save_slots"):
			escape_menu.invalidate_cached_save_slots()
	# Drop only farm-scoped refs; overlay refs and stack are kept alive.
	farm = null
	quest_manager = null


# ============================================================================
# PAGES
# ============================================================================
# Every page is opened here. A page id is MenuRegistry's "<overlay>/<frame>".

## Can this page open now: a page, its overlay here and unlocked, its frame mounted.
func can_show_page(page: String) -> bool:
	if not MenuRegistry.is_page(page):
		return false
	var reg := MenuRegistry.page_overlay(page)
	if not overlays.has(reg) or not UIProgression.is_menu_active(reg):
		return false
	var frame := MenuRegistry.page_frame(page)
	if frame == "":
		return true
	return overlays[reg] is Surface and frame in overlays[reg].frame_ids


## Open (never close) one page. A locked page raises the lock line; false = not shown.
func show_page(page: String) -> bool:
	var reg := MenuRegistry.page_overlay(page)
	if not can_show_page(page):
		if MenuRegistry.is_page(page) and overlays.has(reg) and not UIProgression.is_menu_active(reg):
			UIProgression.redirect_locked()
		return false
	var overlay = overlays[reg]
	_close_other_overlays(overlay)
	if not (overlay_stack and overlay_stack.has_overlay(overlay)) and not open_overlay(reg):
		return false
	overlay.show_page(MenuRegistry.page_frame(page))
	overlay.scroll_menu_to_top()
	_refresh_page_title(overlay)
	return true


## The farm and the worn hat's pages that can open now, in step order.
func step_list() -> Array[String]:
	var pages: Array[String] = [MenuRegistry.FARM]
	for page in MenuRegistry.pages_for_hat(ToolConfig.get_current_frame()).slice(1):
		if can_show_page(page):
			pages.append(page)
	return pages


## One page on (+1) or back (-1) through step_list(), wrapping; the farm closes what is
## open. A page the worn hat does not list counts as the farm. False when something that
## is not a page is on top: Escape stays apart.
func step_page(direction: int) -> bool:
	var here := page_id()
	if direction == 0 or here == "" or overlay_stack == null:
		return false
	var page := page_beside(direction)
	if page == MenuRegistry.FARM:
		close_all_overlays()
		return true
	return show_page(page)


## The page one step from the one on screen, the farm included.
func page_beside(direction: int) -> String:
	var pages := step_list()
	var at := maxi(0, pages.find(page_id()))
	return pages[posmod(at + signi(direction), pages.size())]


## The page on screen: the farm, a page id, or "" (the system menu, welcome or a debug
## panel is on top).
func page_id() -> String:
	if overlay_stack == null or overlay_stack.is_empty():
		return MenuRegistry.FARM
	var top = overlay_stack.get_top()
	var reg = overlays.find_key(top)
	if reg == null:
		return ""
	var page: String = "%s/%s" % [reg, top.frame_id] if top is Surface else str(reg)
	return page if MenuRegistry.is_page(page) else ""


func page_badge(page: String) -> String:
	var overlay = overlays.get(MenuRegistry.page_overlay(page))
	if overlay == null or not overlay.has_method("page_badge"):
		return ""
	return str(overlay.page_badge(MenuRegistry.page_frame(page)))


func _on_page_frame_changed(_new_frame: String, _prev_frame: String, overlay) -> void:
	_refresh_page_title(overlay)


## The worn hat changed under an open page: retitle it.
func refresh_page() -> void:
	_refresh_page_title(get_active_overlay())
	page_changed.emit()


## "<hat> · <page> <badge>" on the page on screen, and the page's face over the field. Every
## door to a page passes here.
func _refresh_page_title(overlay) -> void:
	var page := page_id()
	if page == MenuRegistry.FARM or page == "" or overlays.get(MenuRegistry.page_overlay(page)) != overlay:
		return
	overlay.set_see_through(MenuRegistry.is_see_through(page))
	var title := MenuRegistry.page_label(page)
	var hat := ToolConfig.get_current_frame()
	if hat != "":
		title = "%s · %s" % [ToolConfig.get_frame_name_label(hat), title]
	var badge := page_badge(page)
	if badge != "":
		title = "%s %s" % [title, badge]
	if title == str(overlay.panel_title):
		return
	overlay.set_title(title)
	page_changed.emit()


## A route (a toast tap, a banner tap, a path chip) is a page id, or one of
## "commitments[:<qid>]" / "commitments_history" (Deals with a row or History selected),
## "supply:<emoji>" (Deals on the rescue trade) and "biome:<name>" (walk there).
func open_event_home(route: String, quest_id: int = -1) -> void:
	var k := str(route).strip_edges()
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
	show_page(k)


func is_event_home_open(route: String) -> bool:
	var k := str(route).strip_edges()
	if k.begins_with("supply:"):
		return false  # the walk can be needed while the board is open on another biome/tab
	var page := MenuRegistry.page_for_route(k)
	return page != "" and page_id() == page


func _flatten_toasts_for_home(key: String) -> void:
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell != null and shell.has_method("flatten_toasts_for_home"):
		shell.flatten_toasts_for_home(key)


func _raise_toast_column() -> void:
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell != null and shell.has_method("raise_notification_column"):
		shell.raise_notification_column()


## The commitments door: Deals with a held deal's row (or History) selected.
## ContractChip's ready-glow taps here; toast routes share it.
func open_board_on_commitments(quest_id: int = -1, view: String = "active") -> void:
	if not show_page(MenuRegistry.PAGE_DEALS):
		return
	var overlay = overlays["quests"]
	if overlay.has_method("show_commitments_focused"):
		overlay.show_commitments_focused(quest_id, view)


## The supply door (toast route "supply:<emoji>", owner ruling 2026-10-29):
## stand in the biome whose board carries the rescue trade for `emoji` (the
## Village), open Deals, and select that trade's row. Navigation ONLY — the row
## is left disarmed, so the player's own two taps (or R) accept.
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
		if abm != null and UIProgression._biome_charted(biome) and abm.has_method("set_active_biome"):
			abm.set_active_biome(biome)
	if not show_page(MenuRegistry.PAGE_DEALS):
		return
	var overlay = overlays["quests"]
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
		# Only stand in a country that is already charted: set_active_biome
		# would refuse an uncharted one anyway. Close the catalog regardless;
		# the spotlight names the tool.
		var on_rail := UIProgression._biome_charted(target)
		if on_rail and abm != null and abm.has_method("set_active_biome"):
			var previous: String = abm.get_active_biome()
			var rail_key := UIProgression._rail_key_for(target)
			abm.set_active_biome(target)
			if target != previous and abm.get_active_biome() == target:
				var shell = InstrumentLocator.resolve_player_shell(self)
				var input = shell.instrument_input if shell != null else null
				if input != null:
					input.confirm_biome_switch(previous, target, rail_key)
	close_all_overlays()


func toggle_overlay(_name: String) -> void:
	# Toggle an overlay open/closed.

	# Behavior:
	# - If this overlay is already open → close it
	# - If another overlay is open → close it, then open this one
	# - If no overlay is open → open this one

	# This gives "radio button" behavior across overlays.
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

	_close_other_overlays(overlay)
	open_overlay(_name)


## One page or menu at a time (radio buttons).
func _close_other_overlays(keep) -> void:
	if not overlay_stack:
		return
	for other_name in overlays.keys():
		var other_overlay = overlays[other_name]
		if other_overlay != keep and overlay_stack.has_overlay(other_overlay):
			overlay_stack.pop_overlay(other_overlay)
			overlay_changed.emit(other_name, false)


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
