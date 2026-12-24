## PlayerShell - Player-level UI layer
## Handles:
## - Overlay/menu system (Z/X/C/V/B/N/M ring, ESC stack unwinds)
## - Player inventory/resource panel
## - Keyboard help, settings
## - Farm loading/switching (when implemented)
##
## This layer STAYS when farm changes

class_name PlayerShell
extends Control

# Access autoload safely (avoids compile-time errors)
@onready var _verbose = get_node_or_null("/root/VerboseConfig")

# QuantumHUDPanel REMOVED - content merged into InspectorOverlay (N key)
const CampaignRuntime = preload("res://Core/Campaign/CampaignRuntime.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const MenuSelectionRowClass = preload("res://UI/Widgets/MenuSelectionRow.gd")
const FpsDisplay = preload("res://UI/HUD/FpsDisplay.gd")
const ChromeFrameClass = preload("res://UI/Widgets/ChromeFrame.gd")
const TimeBarClass = preload("res://UI/Widgets/TimeBar.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")

var current_farm_ui = null  # FarmUI instance (from scene)
var overlay_manager = null
var touch_back_button: Button = null  # touch-only Back/Farm (#155)
var quest_manager: QuestManager = null
var farm: Node = null
var farm_ui_container: Control = null
var action_bar_manager = null  # ActionBarManager - manages bottom toolbars
var ui_context_controller: UIContextController = null
var layout_manager: Node = null  # UILayoutManager
var logger_config_panel = null  # Logger configuration UI
var snapshot_service = null  # Snapshot/diagnostics node (set by BootManager)
var quantum_instrument = null  # Unified action interface (set by BootManager)
var instrument_input = null  # Projection of current_farm_ui.instrument_input for diagnostics/tests
## cursor_layer (0=surface 1=frame 2=biome 3=plot) is owned by QII (the instrument),
## co-located with current_plot_idx. PlayerShell forwards the raw ring keys and
## paints from QII's cursor_layer_changed signal — it no longer holds the state.
var advanced_mode_enabled: bool = false
# quantum_hud_panel REMOVED - content merged into InspectorOverlay (N key)
var menu_row: MenuSelectionRowClass = null  # Bottom-stack ZXCVBNM ring (owned by ActionBarManager)
var fps_display: Control = null  # Top-left FPS projection display
var chrome_frame: Control = null  # Decorative viewport frame + vignette (dressing pass)
var time_bar: Control = null  # the record's slider (UI/Widgets/TimeBar.gd)
var _notification_column: VBoxContainer
var _critical_supply_label: Label
var _warning_economy: FarmEconomy
var _hint_toast_stack: VBoxContainer = null  # Bottom-right stack of ephemeral hint toasts
var _quest_biome_connected: bool = false
var _overlay_open_frame: Dictionary = {}  # overlay_name -> Engine frame opened

## Unified Overlay Stack Management (replaces modal_stack)
var overlay_stack: OverlayStackManager = null
## Permanent bottom-of-stack sentinel. Makes gameplay a navigable surface-ring position.
var play_base: PlayBaseOverlay = null  # stack sentinel — NOT the farm container (UI/FarmView.gd)

## The player's own pause — written by the pause and play verbs, the time-flow chip
## (toggle_paused), the gold banner's detail card, and overlays/menus that hold the world
## while they are up. The past never writes it, so leaving the past restores it. Whether
## time flows is world_held() (this, or a playhead back in the record); paused_changed
## carries that fact.
var paused: bool = false
signal paused_changed(is_held: bool)


## Is time held: the player's pause, or the playhead back in the record.
func world_held() -> bool:
	if farm != null and is_instance_valid(farm) and farm.has_method("world_held"):
		return bool(farm.world_held())
	return paused


## The farm's playhead moved onto or off the record (RuntimeMount connects it).
func _on_transport_changed(_past: bool) -> void:
	paused_changed.emit(world_held())


func _past() -> bool:
	return farm != null and is_instance_valid(farm) and farm.has_method("is_past") and farm.is_past()


# ── the veil: a live page opened in the past ─────────────────────────────────
var _past_veil: ColorRect = null
var _past_veil_line: Label = null


func _page_veiled() -> bool:
	return _past_veil != null and _past_veil.visible


## One rule: while the playhead is back, a top page that reads the live world (data on the
## page, `reads_live_state`) is covered, and hears only the keys that close it; a tap on
## the veil closes it too. It writes nothing.
func _refresh_past_veil() -> void:
	var top: Control = overlay_stack.get_top() if overlay_stack else null
	var veil := _past() and top != null and top != play_base \
			and (not ("reads_live_state" in top) or bool(top.reads_live_state))
	if not veil:
		if _past_veil != null:
			_past_veil.visible = false
		if overlay_stack:
			overlay_stack.veil_keys = []
		return
	var layer: Node = get_node_or_null("OverlayLayer")
	if layer == null:
		return
	if _past_veil == null:
		_past_veil = ColorRect.new()
		_past_veil.name = "PastVeil"
		_past_veil.color = Color(0.02, 0.03, 0.06, 0.92)
		_past_veil.mouse_filter = Control.MOUSE_FILTER_STOP
		_past_veil.gui_input.connect(_on_past_veil_input)
		_past_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_past_veil_line = Label.new()
		_past_veil_line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_past_veil_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_past_veil_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_past_veil_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_past_veil.add_child(_past_veil_line)
		layer.add_child(_past_veil)
	_past_veil_line.text = ToolConfig.PAST_PAGE_LINE
	_past_veil.z_index = top.z_index + 1
	_past_veil.visible = true
	# Above the pages in tree order (that is what picks), under the notification column.
	layer.move_child(_past_veil, -1)
	_raise_notification_column()
	var keys: Array = [KEY_ESCAPE]
	for menu in MenuRegistry.get_top_level_menus():
		var page := str(menu.get("overlay_name", ""))
		if page != "" and overlay_manager != null and overlay_manager.has_overlay(page) \
				and overlay_manager.get_overlay(page) == top:
			keys.append(int(menu.get("keycode", 0)))
	overlay_stack.veil_keys = keys


## The pointer's way out of a veiled page: a tap (the release, so nothing beneath gets
## the other half) does what Escape does.
func _on_past_veil_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_past_veil.accept_event()
		_close_all_menus()


## The hold changed what Ace F and the banner say.
func _refresh_context_on_hold(_is_held: bool) -> void:
	if _hint_toast_stack:
		for child in _hint_toast_stack.get_children():
			if child is HintToast:
				child.refresh_cue()
	if ui_context_controller:
		ui_context_controller.refresh()

# Debounce for the menu-swallow honesty toast (see the bleed-through guard).
var _last_swallow_toast_ms: int = -10000


## Public pause toggle for pointer chrome (the time-flow chip) — the mouse's E/F.
## In the past it holds or plays the playhead.
func toggle_paused() -> void:
	if _past():
		farm.transport_toggle()
		return
	_set_global_paused(not paused)


## The time-flow chip's face: what a press of it does (toggle_paused), in words. The hat
## and keys are the table's.
func pause_chip_face() -> Dictionary:
	if _past():
		if farm.time_history.rate != 0.0:
			return {"text": "⏸", "tooltip": "Hold the playhead %s." % _hat_and_key("pause")}
		return {"text": "▶", "tooltip": "Play the playhead forward %s — the world stays held until you are back at now."
				% _hat_and_key("pause")}
	if paused:
		return {"text": "▶", "tooltip": "Let time run again %s — the world is frozen."
				% _hat_and_key("play_forward")}
	return {"text": "⏸", "tooltip": "Freeze time %s — look as long as you like; nothing ripens and nothing decays while it holds."
			% _hat_and_key("pause")}


func _hat_and_key(verb: String) -> String:
	var hat := ToolConfig.hat_for_action(verb)
	return "[%s] %s, [%s]" % [UIProgression._hat_key_carrying(verb),
			ToolConfig.get_frame_name_label(hat), ToolConfig.verb_key(hat, verb)]

## Farm-attached state. False at title (PlayerShell exists but no Farm yet);
## true once BootManager finishes wiring the runtime. Toggled by AppRoot via
## set_farm_attached(). Farm-bound chrome (action bars, biome tab bar, FPS,
## quantum mode indicator, touch buttons, the FarmUIContainer itself) is only
## visible when this is true. Shell-level overlays (X, Z) stay reachable
## either way.
var _farm_attached: bool = false


func _input(event: InputEvent) -> void:
	# Layer 1: High-priority input routing (overlays + shell actions).

	# Time is not a raw-key side effect: the pause and play verbs (the hat table's
	# transport rows) own the pause flag, through pause_verb() and
	# _set_global_paused(). Overlays and menus write it by their own calls
	# (toggle_objective_more, EscapeMenu, EndingOverlay).
	if not event is InputEventKey or not event.pressed or event.echo:
		return

	if event.keycode == KEY_ESCAPE and (overlay_stack == null or overlay_stack.is_empty()):
		var open_banner = _objective_banner()
		if open_banner != null and open_banner.is_expanded():
			toggle_objective_more()
			_mark_input_handled()
			return

	# Live toast owns F only when it advertises a home ([F] opens …).
	# Refusal / mark toasts have no home, and the Captain's F is always Attend.
	# Shift+F is a chord (Mass Attend on the Captain) — never intercept. Confirm/submenu still own E/F.
	if event.keycode == KEY_F and not event.is_shift_pressed():
		if _toast_owns_f():
			var top_toast := _topmost_toast()
			top_toast.follow()
			_mark_input_handled()
			return

	var stack_size = overlay_stack.size() if overlay_stack else 0
	_verbose.debug("input", "⌨️", "PlayerShell._input() KEY: %s, overlay_stack: %d" % [event.keycode, stack_size])

	# LAYER 1: Overlay input (highest priority) - uses unified OverlayStackManager
	if overlay_stack and not overlay_stack.is_empty():
		var top_overlay = overlay_stack.get_top()
		_verbose.debug("input", "→", "Routing to overlay: %s" % top_overlay.name)
		# A veiled page hears no key, so F on it takes the chip's path first
		# (_route_action_key): it closes a page with no F verb of its own.
		if _page_veiled() and event.keycode == KEY_F and not event.is_shift_pressed() \
				and not event.ctrl_pressed and _flatten_surface():
			_mark_input_handled()
			return

		var consumed = overlay_stack.route_input(event)
		_verbose.debug("input", "→", "Overlay consumed: %s" % consumed)
		if consumed:
			_mark_input_handled()
			return

		# F flattens out of an open surface that did not claim F itself.
		if event.keycode == KEY_F and not event.is_shift_pressed() and not event.ctrl_pressed \
				and _flatten_surface():
			_mark_input_handled()
			return

		# Bleed-through guard (one input authority). When a real menu is open above
		# the farm base, that menu owns the gameplay action keys. If its surface did
		# not claim the key, swallow it here so it can NOT fall through to the
		# main-game dispatcher and fire a phantom strike / plot-select / hat-switch.
		# Transparent magnifier overlays (B / BiomeInspector) are the explicit
		# exception: they pass QERF through to the plot beneath by design. ESC and
		# ring navigation (ZXCVBNM / WSAD) are never gameplay-action keys, so
		# back-out and surface-switching keep working while a menu is up.
		if menu_owns_gameplay_keys() and _is_gameplay_action_key(event.keycode):
			_verbose.debug("input", "🚧", "Swallowed gameplay key %d — menu open, not a menu action" % event.keycode)
			# Honest swallow (fleet: "pressed 5, nothing changed" — the guard
			# ate it silently). Debounced so key-mash doesn't stack toasts.
			var now := Time.get_ticks_msec()
			if now - _last_swallow_toast_ms > 4000:
				_last_swallow_toast_ms = now
				show_hint("Menu open — Esc to act on the field.", 2)
			_mark_input_handled()
			return

	# Anchor surface and biome picks only after an overlay has had its turn.
	# QII anchors plot picks itself. Entering the ring here would select
	# plot 0 before the requested key reached the instrument.
	if event is InputEventKey and instrument_input:
		var kc = event.keycode
		if kc in [KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B, KEY_N, KEY_M]:
			instrument_input.set_cursor_layer(0)
		# The hat row is not anchored here. QII._select_frame_hat owns the
		# layer write (keep_plot_selection) so a locked or redirected hat cannot
		# paint a plot-ring leave before the Operator chips exist.
		# braid_order: the Operator key after a Druid Hadamard killed the seat
		# when this early set_cursor_layer ran first.
		elif kc in [KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_P]:
			# keep_plot_selection: the biome-switch handler re-maps the SAME
			# slot letter into the new biome; clearing here forced it to G.
			instrument_input.set_cursor_layer(2, true)

	# LAYER 2: Shell actions
	if _handle_shell_action(event):
		_mark_input_handled()
		return

	# LAYER 3: Fall through to Farm._unhandled_input()


## Does the top toast take F? Not under a confirm or submenu; the toast's own
## owns_f() says the rest (a menu, another hat's verb, a held or past world).
func _toast_owns_f() -> bool:
	var modal_owns_ef: bool = instrument_input != null \
			and instrument_input.has_method("owns_ef_keys") \
			and bool(instrument_input.owns_ef_keys())
	var top_toast := _topmost_toast()
	return top_toast != null and not modal_owns_ef \
			and top_toast.has_method("owns_f") and bool(top_toast.owns_f())


## The pause verb (the hat table's `pause`): toggles time. The gold banner's
## "[E] more about this" rides it: with the detail open the verb closes it and
## plays on; on the bare field with detail to read it opens the detail (which
## pauses); else it flips the flag. Pointer chip and key reach it the same way
## (QuantumInstrumentInput._execute_action("pause")).
func pause_verb() -> void:
	var banner = _objective_banner()
	var field_bare: bool = overlay_stack == null or overlay_stack.is_empty()
	if banner != null and field_bare and banner.is_expanded():
		toggle_objective_more()
	elif paused:
		_set_global_paused(false)
	elif banner != null and field_bare and banner.has_more():
		toggle_objective_more()
	else:
		_set_global_paused(true)


## "E or F plays on": the keys of the verbs that end a pause, read from the hat
## table (pause toggles, play resumes), for the paused-world hints.
func _plays_on_words() -> String:
	var keys: Array = []
	for verb in ["pause", "play_forward"]:
		var k := ToolConfig.verb_key(ToolConfig.hat_for_action(verb), verb)
		if k != "" and not keys.has(k):
			keys.append(k)
	return "%s plays on" % " or ".join(keys) if not keys.is_empty() else "time is held"


## E with no verb on this hat, while a toast is live, holds that toast's decay
## instead of acting. Shared by the key (_handle_shell_action) and the E chip
## (_route_action_key) so the chip cannot add a "nothing on E" the key never says.
func _toast_claims_e() -> bool:
	var top_toast := _topmost_toast()
	var modal_owns_ef: bool = instrument_input != null and instrument_input.has_method("owns_ef_keys") and bool(instrument_input.owns_ef_keys())
	return top_toast != null and not modal_owns_ef \
			and ToolConfig.get_action(ToolConfig.get_current_frame(), "E").is_empty()


func _mark_input_handled() -> void:
	# During restart PlayerShell can receive input while not in tree.
	if not is_inside_tree():
		return
	var vp := get_viewport()
	if vp:
		vp.set_input_as_handled()


## Spawn an ephemeral corner-toast. importance: 1=blue, 2=teal, 3=gold.
## Importance < 2 is logged only; no toast is shown.
const MAX_LIVE_TOASTS := 5

## Every show_hint call, newest last, before any filter (importance, home,
## fold). Read by the rig's `hint_ledger` verb: the key/click parity check
## (tests/test_key_click_refusal_parity.py) compares what each input path
## said. Bounded; costs one small dict per toast.
const HINT_LEDGER_MAX := 64
var hint_ledger: Array = []

func show_hint(bbcode_text: String, importance: int = 1, path: String = "", route: String = "", detail: String = "") -> void:
	hint_ledger.append({"text": bbcode_text, "importance": importance})
	if hint_ledger.size() > HINT_LEDGER_MAX:
		hint_ledger.pop_front()
	if importance < 2:
		return
	if not _hint_toast_stack or not is_inside_tree():
		return
	var home_key := str(route).strip_edges()
	if home_key == "":
		home_key = str(path).strip_edges()
	# Never gold-toast "go here" when the player is already here. Accepting
	# the Wheel on Arc used to mint a second mill-teaching card that said
	# waiting on the Arc.
	if home_key != "" and _home_already_open(home_key):
		return
	# Dedupe: the same message re-fired while its toast is live folds into a
	# ×N tally instead of stacking (unthrottled producers burst under load).
	var top := _topmost_toast()
	if top != null and top.matches(bbcode_text):
		top.bump()
		return
	# Cap: bursts must not overflow the corner region. Gold (persistent)
	# toasts wait to be READ — evict the oldest non-persistent one first,
	# and only take a persistent victim when the whole stack is gold (a
	# bounded stack still outranks immortality).
	while _hint_toast_stack.get_child_count() >= MAX_LIVE_TOASTS:
		var victim: Node = pick_toast_eviction_victim(_hint_toast_stack)
		_hint_toast_stack.remove_child(victim)
		victim.queue_free()
	var toast := HintToast.new()
	_hint_toast_stack.add_child(toast)
	toast.home_key = home_key
	var home := _route_to_callable(home_key)
	var scoot := Callable()
	var cancels_confirm := home_key == "cancel_confirm"
	if home_key != "" and not cancels_confirm \
			and not home_key.begins_with("biome:") \
			and overlay_manager != null and overlay_manager.has_method("scoot_toward"):
		scoot = Callable(overlay_manager, "scoot_toward")
	var home_name := _home_name_for(home_key)
	# Notifications never carry menu copy. The tap opens the home; detail is
	# ignored even if a caller still passes one.
	var home_kind := ClickableText.Kind.ACTION if cancels_confirm else ClickableText.Kind.LINK
	toast.show_text(bbcode_text, importance, path, home, "", scoot, home_name, home_kind)
	_sync_toast_stack_mouse()
	_raise_notification_column()


## Live toasts own their column: STOP so gaps between cards absorb taps
## instead of falling through to the menu behind. Empty stack stays IGNORE.
func _sync_toast_stack_mouse() -> void:
	if _hint_toast_stack == null or not is_instance_valid(_hint_toast_stack):
		return
	var live := false
	for c in _hint_toast_stack.get_children():
		if is_instance_valid(c) and not c.is_queued_for_deletion():
			live = true
			break
	_hint_toast_stack.mouse_filter = (
		Control.MOUSE_FILTER_STOP if live else Control.MOUSE_FILTER_IGNORE
	)


## GUI picking is tree order, not z_index. Keep the toast column (and the
## banner under it) as the last OverlayLayer children so they beat any
## full-rect menu behind them.
func raise_notification_column() -> void:
	_raise_notification_column()


func _raise_notification_column() -> void:
	var layer := get_node_or_null("OverlayLayer")
	if layer == null:
		return
	var banner := layer.get_node_or_null("ActFilament")
	if banner != null:
		layer.move_child(banner, layer.get_child_count() - 1)
	if _notification_column != null and _notification_column.get_parent() == layer:
		layer.move_child(_notification_column, layer.get_child_count() - 1)


func _bind_critical_supply(economy: FarmEconomy) -> void:
	if economy != _warning_economy:
		if is_instance_valid(_warning_economy):
			_warning_economy.resource_changed.disconnect(_refresh_critical_supply)
		_warning_economy = economy
		if _warning_economy != null:
			_warning_economy.resource_changed.connect(_refresh_critical_supply)
	_refresh_critical_supply()


## Player-facing names of the farm verbs a staple feeds (keys: STAPLE_FOR_VERB).
const _VERB_NAMES := {"pop": "Gather", "measure": "Strike", "attend": "Attend", "fast_forward": "Fast-Fwd",
		"play_forward": "Play", "play_back": "Back"}


## What running short of `emoji` blocks, in player words. Staples read off
## QuantumInstrumentInput.STAPLE_FOR_VERB; every other resource reads off the
## campaign table's `spent_by` ("plant 💨/🔨" -> "Plant 💨/🔨").
static func _blocked_by(emoji: String) -> String:
	var verbs := PackedStringArray()
	for verb in QuantumInstrumentInput.STAPLE_FOR_VERB:
		if str(QuantumInstrumentInput.STAPLE_FOR_VERB[verb]) == emoji:
			verbs.append(str(_VERB_NAMES.get(verb, verb)))
	if not verbs.is_empty():
		return " and ".join(verbs)
	var by := str(CampaignRuntime.resource(emoji).get("spent_by", "")).strip_edges()
	return by.substr(0, 1).to_upper() + by.substr(1)


## One line per resource: "🧺 0/3 blocks Gather" (held / low-water mark).
func _refresh_critical_supply(_emoji: String = "", _amount: int = 0) -> void:
	if _critical_supply_label == null:
		return
	var lines := PackedStringArray()
	if _farm_attached and is_instance_valid(_warning_economy):
		for emoji in CampaignRuntime.resources():
			var held := int(_warning_economy.get_resource(emoji))
			var mark := CampaignRuntime.low_water(emoji)
			if held < mark:
				lines.append("%s %d/%d blocks %s" % [emoji, held, mark, _blocked_by(emoji)])
	_critical_supply_label.text = "Critically low:\n" + "\n".join(lines)
	_critical_supply_label.get_parent().visible = not lines.is_empty()


## Resolve a route id (a plain string — Core's PlayerEventLog must never hold
## Callables) into the toast's tap action. Unknown or unresolvable routes
## return an invalid Callable and the toast degrades to plain click-dismiss,
## so a route landing before its door exists is safe by construction.
## "commitments:<qid>" carries the quest id → the door selects that row.
func _route_to_callable(route: String) -> Callable:
	if route == "":
		return Callable()
	if route == "cancel_confirm":
		if instrument_input != null and instrument_input.has_method("cancel_pending_confirm"):
			return Callable(instrument_input, "cancel_pending_confirm")
		return Callable()
	if overlay_manager != null and overlay_manager.has_method("open_event_home"):
		return Callable(overlay_manager, "open_event_home").bind(route)
	# Fallback for partial boots / tests that stub only the named doors.
	if route == "arc":
		if overlay_manager != null and overlay_manager.has_method("open_controls_on_arc"):
			return Callable(overlay_manager, "open_controls_on_arc")
		return Callable()
	if route == "commitments_history":
		if overlay_manager != null and overlay_manager.has_method("open_board_on_commitments"):
			return Callable(overlay_manager, "open_board_on_commitments").bind(-1, "history")
		return Callable()
	if route.begins_with("commitments"):
		if overlay_manager != null and overlay_manager.has_method("open_board_on_commitments"):
			var qid := -1
			var parts := route.split(":")
			if parts.size() == 2 and parts[1].is_valid_int():
				qid = int(parts[1])
			return Callable(overlay_manager, "open_board_on_commitments").bind(qid, "active")
		return Callable()
	return Callable()


static func _home_name_for(key: String) -> String:
	var k := key.strip_edges()
	var ku := k.to_upper()
	if k.begins_with("biome:"):
		return k.substr(6).capitalize()
	if ku.begins_with("SUPPLY:"):
		return "the Village market"
	if ku.begins_with("COMMITMENTS") or ku == "Q" or ku == "C" or ku == "QUESTS" or ku == "BOARD":
		return "the board"
	if ku == "V" or ku == "ATLAS":
		return "the Atlas"
	if ku == "STORY" or ku == "XO":
		return "Story"
	if ku == "SELF" or ku == "XT":
		return "Self"
	if ku == "GUIDE" or ku == "XI":
		return "the Guide"
	if ku == "N" or ku == "INSPECTOR":
		return "the network"
	if ku == "M" or ku == "MAP":
		return "the map"
	if ku == "B" or ku == "BIOME":
		return "the inspector"
	return "the Arc"


func flatten_toasts_for_home(key: String) -> void:
	if _hint_toast_stack == null:
		return
	var want := _normalize_home_key(key)
	if want == "":
		return
	for child in _hint_toast_stack.get_children():
		if not (child is HintToast):
			continue
		var toast := child as HintToast
		if _normalize_home_key(toast.home_key) == want:
			toast.flatten()


func _home_already_open(key: String) -> bool:
	if overlay_manager != null and overlay_manager.has_method("is_event_home_open"):
		return bool(overlay_manager.is_event_home_open(key))
	return false


static func _normalize_home_key(key: String) -> String:
	var k := str(key).strip_edges().to_lower()
	if k.begins_with("commitments") or k in ["q", "c", "quests", "board"]:
		return "board"
	if k in ["arc", "xy"]:
		return "arc"
	if k in ["story", "xo"]:
		return "story"
	if k in ["self", "xt"]:
		return "self"
	if k in ["guide", "xi"]:
		return "guide"
	return k


## Overflow policy, one static home (smoke-testable without a shell): the
## oldest NON-persistent toast dies first; the oldest of all only when every
## live toast is persistent.
static func pick_toast_eviction_victim(stack: Node) -> Node:
	for child in stack.get_children():
		if child is HintToast and not (child as HintToast).is_persistent():
			return child
	return stack.get_child(0)


## F chip text while a toast owns F. Empty = leave the chip as the table has it.
func toast_f_chip_label() -> String:
	var t := _topmost_toast()
	if _toast_owns_f() and t.has_method("f_chip_label"):
		return str(t.f_chip_label())
	return ""


## Drop live toasts whose home is `key` (the ⚠ confirm prompt's
## "cancel_confirm"). Once the confirm fired or was cancelled the prompt is
## stale — three sensors saw "Cull Biome — press F to confirm" linger after
## the cull was done.
func dismiss_toasts_with_home(key: String) -> void:
	if not _hint_toast_stack:
		return
	for child in _hint_toast_stack.get_children():
		if "home_key" in child and str(child.home_key) == key:
			_hint_toast_stack.remove_child(child)
			child.queue_free()


func _topmost_toast() -> HintToast:
	if not _hint_toast_stack:
		return null
	var n: int = _hint_toast_stack.get_child_count()
	if n == 0:
		return null
	var node = _hint_toast_stack.get_child(n - 1)
	return node if node is HintToast else null


func _objective_banner():
	var layer := get_node_or_null("OverlayLayer")
	return layer.get_node_or_null("ActFilament") if layer != null else null


## The gold banner's "[E] more about this": E (or a tap on the small line)
## pauses and opens the detail; again closes it and plays on. Info only — it
## never accepts or completes anything (only R accepts).
func toggle_objective_more() -> void:
	var banner = _objective_banner()
	if banner == null:
		return
	if banner.is_expanded():
		_set_global_paused(false)  # resuming collapses the card
		banner.collapse_more()
	elif banner.expand_more():
		_set_global_paused(true)


func _set_global_paused(value: bool) -> void:
	# Set the global sim-pause flag. Idempotent. Read by Farm._physics_process.
	if not value:
		var banner = _objective_banner()
		if banner != null:
			banner.collapse_more()
	if paused == value:
		return
	paused = value
	paused_changed.emit(world_held())
	_verbose.info("input", "⏸" if value else "▶", "Sim %s" % ("paused" if value else "resumed"))
	# State change is player-visible in text too (fleet: "unclear if paused"). In the
	# past time does not flow whatever this bit says, so nothing is claimed.
	if not _past():
		show_hint(("⏸ time paused — %s" % _plays_on_words()) if value else "▶ time flows", 2)


func _handle_shell_action(event: InputEvent) -> bool:
	# Handle shell-level actions (overlay toggles, menu)

	# All menus are mutually exclusive - opening one closes others.

	# Shell menus (Z, X, ESC): system-level panels
	# Game overlays (C, V, B, N, M): game content overlays
	# TAB: current-tool mode-cycle alias (only when no menu active)
	var keycode = event.keycode

	# E still pauses a toast's decay when the hat has no E verb. F is
	# intercepted earlier in _input so overlays cannot swallow it.
	if keycode == KEY_E and _toast_claims_e():
		_topmost_toast().pause_decay()
		return true

	# ESC unwinds ONE level, innermost first:
	#   open overlay/menu → close it
	#   else a gameplay modal (submenu → pending confirm → plot selection) → unwind it
	#   else (nothing left) → open the system (escape) menu
	if keycode == KEY_ESCAPE:
		if _any_menu_open():
			_close_all_menus()
			return true
		if instrument_input and instrument_input.has_method("try_escape_unwind") \
				and instrument_input.try_escape_unwind():
			return true
		_open_escape_menu()
		return true

	var menu_entry = MenuRegistry.get_menu_for_keycode(keycode)
	if not menu_entry.is_empty():
		# Progressive disclosure (phase-2 funnel): a locked menu's key redirects
		# instead of acting. Z/X never lock. C ("quests") gates on tutorial step
		# 2 (UIProgression.menu_unlock_step(), from the campaign spec) layered on its always-unlocked
		# menu unlock entry; the 5 fully-gated surfaces (atlas V,
		# biome_detail B, inspector N, map_meta M, neighborhood_graph [) gate on
		# a story flag instead.
		if not UIProgression.is_menu_active(str(menu_entry.get("id", ""))):
			UIProgression.redirect_locked()
			return true
		var overlay_name = str(menu_entry.get("overlay_name", ""))
		var menu_group = str(menu_entry.get("menu_group", ""))
		if menu_group == "game":
			_toggle_farm_overlay(overlay_name)
		else:
			_toggle_shell_menu(overlay_name)
		return true

	# , / . are reserved per KEYBOARD_GRAMMAR.md "Selection layer (4 rings)" —
	# the cylinder's outer ring (ZXCVBNM) is reachable via WASD spin to
	# cursor_layer=0 + A/D, so ,/. would only duplicate that gesture.
	# Intentionally unhandled.

	# - / = (and Shift variants) — simulation stride/speed + resolution. Owned by
	# QII._unhandled_key_input → GranularityController; PlayerShell must NOT claim
	# them here or it shadows the real handler (the keys would go dead). Fall through.

	# [ / ] are reserved per KEYBOARD_GRAMMAR.md — WASD already crawls the
	# whole hat row / TYUIOP / GHJKL; selection block, so a separate cycle
	# pair next to TYUIOP would gain no functionality. Intentionally
	# unhandled here.

	# TAB only works when no menu is active
	if _any_menu_open():
		return false

	if keycode == KEY_TAB:
		_cycle_frame_hat(1)
		return true

	# WASD is handled by the early-pierce block in _input() — not here.

	return false


## Pin the crawl ring to the surface layer (0). Used when a menu opens. No-op if
## the instrument isn't wired yet (pre-boot).
func _pin_cursor_surface() -> void:
	if instrument_input and instrument_input.has_method("set_cursor_layer"):
		instrument_input.set_cursor_layer(0)


## Route a tapped/clicked action key (Q/E/R/F) to the same handler as the keyboard path.
## Connected to ActionPreviewRow.action_pressed for touch/mouse parity.
func _route_action_key(action_key: String, shift: bool = false, held: bool = false) -> void:
	if action_key == "F" and not shift and _flatten_surface():
		return
	# A veiled page takes no verb, and none falls through it.
	if _page_veiled():
		return
	# Overlay first — mirrors the keyboard fallthrough order.
	if overlay_stack and not overlay_stack.is_empty():
		var top = overlay_stack.get_top()
		if top and top.has_method("handle_action") and top.handle_action(action_key):
			return
	# Then the key's shell layer: an E with no verb holds the live toast.
	if action_key == "E" and _toast_claims_e():
		_topmost_toast().pause_decay()
		return
	# No overlay — route to instrument actions (gameplay Q/E/R/F).
	if instrument_input and instrument_input.has_method("invoke_action"):
		shift = shift or instrument_input.multi_select_mode
		# The pointer's hold: a chip held past the hold time under Shift fires the
		# key's hold verb, as holding the key does.
		instrument_input.invoke_action(action_key, shift, shift and held)


## Cursor-layer paint hook. The amber active-ring border died with the WASD
## crawl (2026-07-08) — the only remaining render-side effect is the plot
## grid's ring state (selected-plot lifecycle visuals).
func _paint_cursor_layer(layer: int) -> void:
	var pgd = current_farm_ui.plot_grid_display if current_farm_ui and "plot_grid_display" in current_farm_ui else null
	if pgd and pgd.has_method("set_active_ring"):
		pgd.set_active_ring(layer == 3)


func _cycle_frame_hat(delta: int) -> void:
	# Used by TAB and by step_active_layer when WASD cursor is on the frame layer.
	if instrument_input and instrument_input.has_method("cycle_frame_hat"):
		instrument_input.cycle_frame_hat(delta)


# =============================================================================
# MENU MANAGEMENT (unified for all menus)
# =============================================================================

## F while a surface is open: close the topmost one (one level per press).
## Returns false on the farm, where F keeps its normal verb.
func _flatten_surface() -> bool:
	if not _any_menu_open() or overlay_manager == null or _top_overlay_owns_f():
		return false
	overlay_manager.close_overlay()
	return true


## True when the top overlay binds F to a verb of its own (a non-empty,
## non-"—" F label): price lock, confirm, play, back... Its verb wins.
func _top_overlay_owns_f() -> bool:
	var top = overlay_stack.get_top() if overlay_stack else null
	if top == null or not top.has_method("get_action_labels"):
		return false
	var f := str(top.get_action_labels().get("F", "")).strip_edges()
	return f != "" and f != "—"


## Relabel the F chip: "🌾 Farm" when the next F lands on the farm, "Back"
## while more surfaces sit between here and the farm.
func _refresh_flatten_label() -> void:
	_refresh_touch_back_button()
	var apr = action_bar_manager.get_action_row() if action_bar_manager else null
	if apr == null or not apr.has_method("set_flatten_mode"):
		return
	apr.set_flatten_mode(_flatten_mode())


## Touch only: a persistent, finger-sized Back / "🌾 Farm" button that works even
## when the top overlay owns F (#155). Hidden on the farm and with a keyboard.
func _build_touch_back_button() -> void:
	if not RuntimeEnv.is_touch():
		return
	touch_back_button = Button.new()
	touch_back_button.name = "TouchBackButton"
	touch_back_button.focus_mode = Control.FOCUS_NONE
	touch_back_button.mouse_filter = Control.MOUSE_FILTER_STOP
	touch_back_button.z_index = 100
	touch_back_button.custom_minimum_size = Vector2(160, 64)
	touch_back_button.add_theme_font_size_override("font_size", 24)
	touch_back_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	touch_back_button.offset_left = 12
	touch_back_button.offset_top = 12
	touch_back_button.offset_right = 172
	touch_back_button.offset_bottom = 76
	touch_back_button.pressed.connect(_on_touch_back_pressed)
	touch_back_button.visible = false
	add_child(touch_back_button)


## One level per tap, through the same close path as F flatten.
func _on_touch_back_pressed() -> void:
	if _any_menu_open() and overlay_manager != null:
		overlay_manager.close_overlay()


func _refresh_touch_back_button() -> void:
	if touch_back_button == null:
		return
	var mode := _touch_back_mode()
	touch_back_button.visible = mode != 0
	touch_back_button.text = "🌾 Farm" if mode == 1 else "↩ Back"


## 0 = F is not flattening (farm on top, or the overlay owns F); 1 = one open
## surface (F returns to the farm); 2 = nested surfaces (F steps back).
## FarmView is overlay_stack index 0, so open surfaces = size() - 1.
func _flatten_mode() -> int:
	if _top_overlay_owns_f():
		return 0
	return _touch_back_mode()


## Like _flatten_mode() but ignores overlay F verbs: the touch button always
## closes one level. 0 = farm on top, 1 = last surface, 2 = nested.
func _touch_back_mode() -> int:
	if not _any_menu_open():
		return 0
	return 1 if overlay_stack.size() - 1 == 1 else 2


## True while a menu above the farm owns the gameplay keys: one is open and it is not
## a transparent lens. The one reading of "an overlay is open" for key rules (the
## bleed-through guard, and a held key's hold, which a menu opening ends).
func menu_owns_gameplay_keys() -> bool:
	return _any_menu_open() and not _overlay_is_transparent(overlay_stack.get_top())


func _any_menu_open() -> bool:
	# Check if any menu (shell or farm) is currently open.
	# size() > 1 because FarmView is the permanent bottom (index 0) — it
	# doesn't count as "a menu open."
	if overlay_stack and overlay_stack.size() > 1:
		return true
	return false


## Keys that drive the live farm loop. While a (non-transparent) menu is open
## these must never leak past the menu into the main-game dispatcher.
## QERF = item axis · GHJKL; = plot select · TYUIOP = biome select ·
## 4-0 and ` = hats · 1/2/3 = sub-mode. ZXCVBNM/WSAD/ESC are deliberately absent
## (ring navigation + back-out stay live with a menu up).
const _GAMEPLAY_ACTION_KEYS: Array = [
	KEY_Q, KEY_E, KEY_R, KEY_F,
	KEY_G, KEY_H, KEY_J, KEY_K, KEY_L, KEY_SEMICOLON,
	KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_P,
	KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0, KEY_QUOTELEFT,
	KEY_1, KEY_2, KEY_3,
]


func _is_gameplay_action_key(kc: int) -> bool:
	return kc in _GAMEPLAY_ACTION_KEYS


func _overlay_is_transparent(ov) -> bool:
	# A magnifier-only surface (e.g. BiomeInspector / B) declares itself transparent
	# so its keys pass through to the gameplay beneath instead of being swallowed.
	return ov != null and "is_transparent_overlay" in ov and ov.is_transparent_overlay


func _close_all_menus() -> void:
	# Close all open menus (shell and farm).
	if overlay_manager:
		overlay_manager.close_all_overlays()


func _open_escape_menu() -> void:
	# Open escape menu (closes other menus first).
	_close_all_menus()
	if overlay_manager:
		overlay_manager.open_overlay("escape_menu")
	_pin_cursor_surface()


func _toggle_shell_menu(menu_name: String) -> void:
	# Toggle a shell menu (Z=escape_menu/system, X=controls/playthrough).

	# Shell menus close all other menus when opening.
	if not overlay_manager:
		return

	match menu_name:
		"escape_menu":
			overlay_manager.toggle_overlay("escape_menu")

		"controls":
			overlay_manager.toggle_overlay("controls")

	_pin_cursor_surface()


func _toggle_farm_overlay(overlay_name: String) -> void:
	# Toggle a farm overlay (C, V, B, N keys).

	# Farm overlays close all other menus when opening.
	if not overlay_manager:
		return

	# Pre-boot: there is no farm to inspect. Refuse rather than opening an
	# overlay that would render against null data.
	if not _farm_attached:
		return

	var overlay = overlay_manager.get_overlay(overlay_name) if overlay_manager.has_overlay(overlay_name) else null
	if overlay and overlay_stack and overlay_stack.has_overlay(overlay):
		var opened_frame = int(_overlay_open_frame.get(overlay_name, -999999))
		var frame_delta = Engine.get_process_frames() - opened_frame
		# Guard against duplicate key/touch events causing open-then-instant-close flash.
		if frame_delta <= 1:
			_verbose.debug("ui", "⏱️", "Ignoring rapid re-toggle for '%s' (frame delta=%d)" % [overlay_name, frame_delta])
			return

	overlay_manager.toggle_overlay(overlay_name)
	if overlay and overlay_stack and overlay_stack.has_overlay(overlay):
		_overlay_open_frame[overlay_name] = Engine.get_process_frames()
	else:
		_overlay_open_frame.erase(overlay_name)
	_pin_cursor_surface()


func _cycle_menu_overlay(delta: int) -> void:
	# Cycle the surface ring: A/D on cursor_layer 0 (ZXCVBNM).
	# Includes "play" (FarmView) at index 0 — the full ring now wraps.
	if not overlay_manager or not overlay_stack:
		return

	var menus = MenuRegistry.get_top_level_menus()
	if menus.is_empty():
		return

	# PlayBase at top → play (index 0). Otherwise find the open registered overlay.
	var current_idx := 0
	var top = overlay_stack.get_top()
	if top and top != play_base:
		for i in range(menus.size()):
			var entry_name = str(menus[i].get("overlay_name", ""))
			if entry_name == "" or not overlay_manager.has_overlay(entry_name):
				continue
			if overlay_manager.get_overlay(entry_name) == top:
				current_idx = i
				break

	var n = menus.size()
	var next_idx = (current_idx + delta + n) % n
	var next_entry = menus[next_idx]
	var next_group = str(next_entry.get("menu_group", ""))
	var next_name  = str(next_entry.get("overlay_name", ""))

	match next_group:
		"play":
			overlay_manager.close_all_overlays()
		"game":
			_toggle_farm_overlay(next_name)
		_:
			_toggle_shell_menu(next_name)


func _ready() -> void:
	# Initialize player shell UI - children defined in scene
	_verbose.info("boot", "🎪", "PlayerShell initializing...")
	advanced_mode_enabled = _resolve_advanced_mode()

	# Add to group so overlay buttons can find us
	add_to_group("player_shell")

	# CRITICAL: Ensure PlayerShell fills its parent (FarmView). set_anchors_preset()
	# alone keeps current offsets to preserve the (still (0,0)) visual rect under the
	# new anchors, which bakes in offsets equal to -parent_size and cancels the anchor
	# scaling back to zero -- only "_and_offsets_" actually zeroes the offsets.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# CRITICAL: PlayerShell itself must not claim clicks -- only its named HUD
	# widgets (each with their own explicit STOP filter) should. Godot's Control
	# default is MOUSE_FILTER_STOP; a full-rect PlayerShell left at that default
	# becomes the pick target for every point NO child widget claims (empty HUD
	# space over a 3D plot bubble, for instance) -- the click never reaches
	# GameRoot/QuantumField3D beneath, even though AppRoot.start_game() sibling-
	# orders GameRoot below PlayerShell specifically so the HUD's OWN widgets can
	# win clicks over the field. Same pattern as SelectionButtonRow's own filter
	# ("the row is a full-width invisible strip... must be transparent"), just at
	# the shell's own root. Mouse-only campaign, 2026-08-05.
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Process input even when game is paused (for ESC menu, etc.)
	process_mode = Node.PROCESS_MODE_ALWAYS

	# Create unified overlay stack manager (before any overlays)
	overlay_stack = OverlayStackManager.new()
	add_child(overlay_stack)
	_verbose.info("ui", "✅", "OverlayStackManager created")
	# Surfing menus with E leaves the sim paused long after the overlay is
	# gone — the sweep runner burned ~25 presses on physics gates that
	# couldn't tick. When the last overlay closes onto a paused field, say
	# so once (the pause-time hint expired minutes ago).
	overlay_stack.stack_changed.connect(_refresh_flatten_label)
	overlay_stack.stack_changed.connect(_refresh_past_veil)
	paused_changed.connect(func(_held): _refresh_past_veil())
	overlay_stack.overlay_pushed.connect(func(ov):
		if ov and ov.has_signal("action_labels_changed"):
			ov.action_labels_changed.connect(_refresh_flatten_label))
	overlay_stack.overlay_popped.connect(func(_ov):
		if paused and overlay_stack.is_empty():
			show_hint("⏸ time paused — %s" % _plays_on_words(), 2))

	# Push the play sentinel as the permanent bottom of the stack. Makes
	# gameplay a navigable surface-ring position. Never popped; never
	# registered with overlay_manager (so toggle_overlay radio logic ignores it).
	play_base = PlayBaseOverlay.new()
	play_base.name = "PlayBase"  # anonymous stack bases make forensics unreadable
	add_child(play_base)
	overlay_stack.push_base(play_base)
	_verbose.info("ui", "🌾", "PlayBase pushed as permanent stack base")

	# Get reference to containers from scene
	farm_ui_container = get_node("FarmUIContainer")
	var overlay_layer = get_node("OverlayLayer")
	var action_bar_layer = get_node("ActionBarLayer")

	# CRITICAL: FarmUIContainer must pass input through to PlotGridDisplay/QuantumForceGraph
	farm_ui_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_verbose.info("ui", "✅", "FarmUIContainer mouse_filter set to IGNORE for plot/bubble input")

	# CRITICAL: ActionBarLayer needs explicit size for ActionBarManager to work
	# It has full anchors (0,0,1,1) which will maintain this size, but during _ready()
	# the anchors haven't taken effect yet. Set size to viewport size (what anchors will do).
	# Use set_deferred to avoid warning about opposite anchors.
	var viewport_size = get_viewport_rect().size
	action_bar_layer.set_deferred("size", viewport_size)
	_verbose.info("ui", "✅", "ActionBarLayer sized for action bar creation: %.0f × %.0f" % [viewport_size.x, viewport_size.y])

	# Create and initialize UILayoutManager
	layout_manager = UILayoutManager.new()
	add_child(layout_manager)

	# Create quest manager (before overlays, since overlays need it)
	quest_manager = QuestManager.new()
	add_child(quest_manager)
	_verbose.info("ui", "✅", "Quest manager created")

	# Subscribe to PlayerEventLog so importance-2+ entries spawn toasts.
	var player_event_log = get_node_or_null("/root/PlayerEventLog")
	if player_event_log and not player_event_log.event_added.is_connected(_on_player_event_added):
		player_event_log.event_added.connect(_on_player_event_added)

	# ═══════════════════════════════════════════════════════════════
	# CREATE ACTION BARS DIRECTLY IN ActionBarLayer
	# ═══════════════════════════════════════════════════════════════
	action_bar_manager = ActionBarManager.new()
	action_bar_manager.set_layout_manager(layout_manager)
	action_bar_manager.create_action_bars(action_bar_layer)

	# Wire action chip taps → same handlers as keyboard Q/E/R/F.
	var apr = action_bar_manager.get_action_row()
	if apr and apr.has_signal("action_pressed"):
		apr.action_pressed.connect(_route_action_key)

	# (Mouse biome switches live on the field's portal rail now: QuantumField3D
	# emits biome_confirmed and FarmView routes it to the same confirm+repoint
	# tail as keyboard TYUIOP — the biome tab bar died 2026-08-24.)
	_verbose.info("ui", "✅", "Action bars created")
	_build_touch_back_button()
	# ═══════════════════════════════════════════════════════════════

	# Create overlay manager and add to overlay layer
	overlay_manager = OverlayManager.new()
	overlay_manager.name = "OverlayManager"
	overlay_layer.add_child(overlay_manager)

	# Setup overlay manager with proper dependencies
	overlay_manager.setup(layout_manager, quest_manager)

	# Connect overlay stack and overlay manager bidirectionally
	if overlay_stack:
		overlay_manager.set_overlay_stack(overlay_stack)

	# Initialize overlays (ZXCVBNM top-level menus; ESC opens/closes system menu)
	overlay_manager.create_overlays(overlay_layer)

	# Create logger config panel (debug tool, currently unbound from top-level keys)
	logger_config_panel = LoggerConfigPanel.new()
	overlay_layer.add_child(logger_config_panel)
	overlay_manager.register_overlay("logger", logger_config_panel)
	_verbose.info("ui", "✅", "Logger config panel created (unbound debug overlay)")

	# Create UI context controller after all bars/overlays are present.
	ui_context_controller = UIContextController.new()
	add_child(ui_context_controller)
	ui_context_controller.setup(action_bar_manager, overlay_stack, overlay_manager)
	paused_changed.connect(_refresh_context_on_hold)

	# QuantumHUDPanel REMOVED - content merged into InspectorOverlay (N key)

	# MenuSelectionRow now lives at the bottom of the cylinder stack — owned
	# by ActionBarManager alongside the other 3 selection rings. Wire its
	# overlay_manager here so it can dispatch overlay toggles on click.
	if action_bar_manager and action_bar_manager.has_method("get_menu_row"):
		var menu_widget = action_bar_manager.get_menu_row()
		if menu_widget and menu_widget.has_method("set_overlay_manager"):
			menu_widget.set_overlay_manager(overlay_manager)
		menu_row = menu_widget

	# Create FPS display (top-left projection display)
	fps_display = FpsDisplay.new()
	fps_display.name = "FpsDisplay"
	overlay_layer.add_child(fps_display)
	_verbose.info("ui", "✅", "FPS display created")

	# Hint-toast stack (bottom-RIGHT since the 2026-08-25 second pass). It
	# stacks UPWARD from just above the objective banner — "the toasts are
	# above it," the owner's own words — and the pair moved together off
	# bottom-LEFT, where the column sat on top of the field's portal rail (the
	# labelled biome orbs own the empty left side). The band is tall enough for
	# MAX_LIVE_TOASTS multi-line toasts now that gold ones persist until
	# dismissed (the old 140px band overflowed at four); ALIGNMENT_END keeps
	# the resting look bottom-anchored and unchanged.
	# The stack is IGNORE while empty so the field stays clickable. The
	# moment a toast is live it becomes STOP — Godot GUI picking ignores
	# z_index, and a full-rect overlay behind this column was winning taps
	# through the gaps / the 440px empty band. Content-sized, grows up.
	_hint_toast_stack = VBoxContainer.new()
	_hint_toast_stack.name = "HintToastStack"
	_hint_toast_stack.alignment = BoxContainer.ALIGNMENT_END
	_hint_toast_stack.add_theme_constant_override("separation", 6)
	_hint_toast_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notification_column = VBoxContainer.new()
	_notification_column.name = "NotificationColumn"
	_notification_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notification_column.add_theme_constant_override("separation", 6)
	_notification_column.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_notification_column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_notification_column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# Mirrors RuntimeMount's ActFilament placement exactly (same formula, two
	# call sites — RuntimeMount doesn't exist yet when PlayerShell._ready
	# runs, so this can't just read the banner's rect) so the stack's bottom
	# edge lands just above the banner's top edge, not overlapping it.
	var toast_bottom_reserved: float = 2.0 * layout_manager.get_action_row_height() + 16.0 \
		if layout_manager and layout_manager.has_method("get_action_row_height") else 158.0
	var act_filament_top: float = -toast_bottom_reserved - ActFilament.BANNER_HEIGHT - ActFilament.HINT_EXTRA
	# Right-aligned to the same 20px margin the banner uses, and the same width
	# — the banner IS a toast now (UIStyleFactory.create_toast_style), so the
	# column reads as one stack of cards rather than two shapes side by side.
	_notification_column.offset_right = -20
	_notification_column.offset_left = -20 - ActFilament.BANNER_WIDTH
	_notification_column.offset_bottom = act_filament_top - 16.0
	# Absolute z: OverlayLayer is 30, QERF chips sit at global 60, menus at
	# ~41–48. Relative z=100 used to DRAW on top and still LOSE the pick to
	# a later full-rect overlay. Global 140 + last-child raise is both.
	_notification_column.z_as_relative = false
	_notification_column.z_index = 140
	overlay_layer.add_child(_notification_column)
	_notification_column.add_child(_hint_toast_stack)

	var warning := PanelContainer.new()
	warning.name = "CriticalSupplyWarning"
	warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	warning.add_theme_stylebox_override("panel", UIStyleFactory.create_toast_style(Color("#ff9966")))
	warning.hide()
	_critical_supply_label = Label.new()
	_critical_supply_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_critical_supply_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_critical_supply_label.add_theme_font_size_override("font_size", 13)
	warning.add_child(_critical_supply_label)
	_notification_column.add_child(warning)
	_hint_toast_stack.child_entered_tree.connect(func(_n): _sync_toast_stack_mouse())
	_hint_toast_stack.child_exiting_tree.connect(func(_n): call_deferred("_sync_toast_stack_mouse"))
	_raise_notification_column()

	# Decorative viewport frame + vignette (dressing pass) — child of the shell
	# itself with absolute z 55; IGNORE, so tree-order picking is moot.
	chrome_frame = ChromeFrameClass.new()
	add_child(chrome_frame)

	# The time bar, the slider over the record: it sits between the resource strip
	# and the first top chip band. Positioned in
	# _apply_top_strip_layout, same as everything else that derives from the
	# layout manager.
	time_bar = TimeBarClass.new()
	add_child(time_bar)

	_apply_top_strip_layout()
	if layout_manager and layout_manager.has_signal("layout_changed"):
		InstrumentLocator._safe_connect(layout_manager.layout_changed, _on_layout_changed)
	if layout_manager and layout_manager.has_signal("input_mode_changed"):
		InstrumentLocator._safe_connect(layout_manager.input_mode_changed, _push_field_text_scale)

	# Connect overlay signals
	_connect_overlay_signals()

	# Default to title-screen mode: only shell overlays (X, Z) reachable; all
	# farm-bound chrome hidden until AppRoot calls set_farm_attached(true)
	# after the boot pipeline finishes.
	set_farm_attached(false)

	_verbose.info("ui", "✅", "Overlay manager created")
	_verbose.info("boot", "✅", "PlayerShell ready (shell-only; awaiting farm)")


func warm_shell_surfaces(force_refresh: bool = false) -> void:
	# Prewarm shell-level overlays and caches before title-screen exposure.
	# Safe to call after _ready; no-op if overlay manager is missing.
	if overlay_manager and overlay_manager.has_method("warm_shell_surfaces"):
		overlay_manager.warm_shell_surfaces(force_refresh)


func set_farm_attached(attached: bool) -> void:
	# Toggle visibility of every farm-bound chrome element. Called by AppRoot:
	#   - false at construction and on return-to-title
	#   - true after BootManager.boot_ui completes
	# Shell overlays (escape_menu, controls_overlay) stay independent — they're
	# children of overlay_manager and toggled by their own keys.
	_farm_attached = attached
	_refresh_critical_supply()

	if farm_ui_container:
		farm_ui_container.visible = attached
	var action_bar_layer = get_node_or_null("ActionBarLayer")
	if action_bar_layer:
		action_bar_layer.visible = attached
	if menu_row:
		menu_row.visible = attached
	if fps_display:
		# Debug-only since 2026-08-25. In a player's build this widget rendered
		# one ▶ glyph inside a 302px trim box parked over the resource strip's
		# right end — the biggest single piece of the top-right clutter the
		# owner screenshotted, for a control the ⏸ chip on the TimeBar now
		# carries properly. Debug builds still get the FPS/PhHz readout.
		fps_display.visible = attached and RuntimeEnv.debug_readout_enabled()
	if chrome_frame:
		chrome_frame.visible = attached
	if time_bar:
		time_bar.visible = attached


func is_farm_attached() -> bool:
	return _farm_attached


func _resolve_advanced_mode() -> bool:
	var env_mode := RuntimeEnv.advanced_mode_tristate()
	if env_mode == 1:
		return true
	if env_mode == 0:
		return false
	var gsm = get_node_or_null("/root/GameStateManager")
	if gsm and "current_state" in gsm and gsm.current_state:
		if "advanced_mode_enabled" in gsm.current_state:
			return bool(gsm.current_state.advanced_mode_enabled)
	return OS.is_debug_build()


func _on_layout_changed(_layout: Dictionary) -> void:
	_apply_top_strip_layout()
	_push_field_text_scale()


## World-space Label3Ds are not Controls, so UILayoutManager.apply_text_scale never
## reaches them: hand the 2.2x typography multiplier to every 3D field (#256).
func _push_field_text_scale(_touch: bool = false) -> void:
	if layout_manager == null or not layout_manager.has_method("get_text_scale"):
		return
	var tree := get_tree()
	if tree == null:
		return
	for f in tree.get_nodes_in_group("quantum_field_3d"):
		if f.has_method("set_text_scale"):
			f.set_text_scale(layout_manager.get_text_scale())


func _apply_top_strip_layout() -> void:
	var top_offset = 54.0
	var side_inset = 200.0
	var indicator_size = Vector2(200, 40)
	var _menu_row_height = 55.0

	if layout_manager:
		if layout_manager.has_method("get_resource_bar_height") and layout_manager.has_method("get_top_strip_gap"):
			top_offset = layout_manager.get_resource_bar_height() + layout_manager.get_top_strip_gap()
		if layout_manager.has_method("get_top_strip_side_inset"):
			side_inset = layout_manager.get_top_strip_side_inset()
		if layout_manager.has_method("get_quantum_indicator_size"):
			indicator_size = layout_manager.get_quantum_indicator_size()
		if layout_manager.has_method("get_action_row_height"):
			_menu_row_height = layout_manager.get_action_row_height()

	if fps_display:
		# Debug builds only (see set_farm_attached), and a FLOATING CARD: it sits
		# on the field just under the timeline, not inside any region's box (a
		# boxed readout inside a boxed band was a box in a box) and not in the
		# bottom-left corner either, where it landed on the portal rail's lowest
		# orb label. This strip of field is genuinely empty — the menu card is
		# right-aligned.
		var fps_top: float = 20.0
		if layout_manager and layout_manager.has_method("get_resource_bar_height") \
				and layout_manager.has_method("get_time_bar_height"):
			fps_top = layout_manager.get_resource_bar_height() \
				+ layout_manager.get_time_bar_height() + 8.0
		fps_display.set_anchors_preset(Control.PRESET_TOP_LEFT)
		fps_display.offset_left = 20
		fps_display.offset_right = 330
		fps_display.offset_top = fps_top
		fps_display.offset_bottom = fps_top + 26.0

	if time_bar and layout_manager and layout_manager.has_method("get_resource_bar_height") \
			and layout_manager.has_method("get_time_bar_height"):
		var tb_top: float = layout_manager.get_resource_bar_height()
		var tb_height: float = layout_manager.get_time_bar_height()
		time_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
		time_bar.offset_top = tb_top
		time_bar.offset_bottom = tb_top + tb_height
		# Reaches the bezel's inner ring on both sides — a docked panel seats
		# INTO the chassis; a 20px inset would leave the channel that made the
		# old trim read as three different relationships at once.
		time_bar.offset_left = UIStyleFactory.BEZEL_INNER_INSET
		time_bar.offset_right = -UIStyleFactory.BEZEL_INNER_INSET


func _connect_overlay_signals() -> void:
	# Connect non-toolbar overlay signals that still matter at the shell layer.
	var quest_board = overlay_manager.get("quest_board")
	if quest_board:
		_verbose.info("ui", "✅", "Quest board signals connected")

func get_farm_ui():
	# Get the currently loaded FarmUI instance
	return current_farm_ui


func clear_farm_ui() -> void:
	# Remove any FarmUI / QuantumInstrumentInput / FarmSurface / SnapshotService
	# left over from the previous session so a fresh boot can re-attach cleanly.
	# PlayerShell itself stays alive (overlays, action bars, layout manager are
	# all preserved). Called by AppRoot.restart_from_pending_boot.
	if current_farm_ui and is_instance_valid(current_farm_ui):
		current_farm_ui.queue_free()
	current_farm_ui = null
	_bind_critical_supply(null)
	instrument_input = null
	farm = null
	if farm_ui_container:
		for child in farm_ui_container.get_children():
			child.queue_free()
	for child_name in ["QuantumInstrumentInput", "FarmSurface", "SnapshotService"]:
		var node = get_node_or_null(child_name)
		if node and is_instance_valid(node):
			node.queue_free()
	snapshot_service = null
	quantum_instrument = null
	_reset_session_chrome()


## Session-scoped HUD that RuntimeMount re-creates each boot. Without this,
## a restart stacked a second ContractChip / ActFilament on the old ones
## (Godot renamed them ContractChip2) — the rainbow of emojis and the gold
## banner kept showing the previous run after reset.bat / full reset.
func _reset_session_chrome() -> void:
	if _hint_toast_stack:
		for child in _hint_toast_stack.get_children():
			child.queue_free()
	var overlay_layer := get_node_or_null("OverlayLayer")
	if overlay_layer:
		for child_name in ["ContractChip", "ActFilament", "FloatingRewardLayer"]:
			var node = overlay_layer.get_node_or_null(child_name)
			if node and is_instance_valid(node):
				node.queue_free()
		# Duplicates from a prior missed teardown (ContractChip2, …).
		for child in overlay_layer.get_children():
			var n := str(child.name)
			if n.begins_with("ContractChip") or n.begins_with("ActFilament") \
					or n.begins_with("FloatingRewardLayer"):
				child.queue_free()
	var spotlight := get_node_or_null("ObjectiveSpotlight")
	if spotlight and is_instance_valid(spotlight):
		spotlight.queue_free()
	if overlay_manager and overlay_manager.has_method("reset"):
		overlay_manager.reset()
	_refresh_ui_progression()


func load_farm_ui(farm_ui: Control) -> void:
	# Load an already-instantiated FarmUI into the farm container.

	# Called by BootManager.boot() in Stage 3C to add the FarmUI.
	# Action bars are already created in _ready(), so no reparenting needed.
	# Defensive: clear any leftover FarmUI before mounting the new one.
	if current_farm_ui and is_instance_valid(current_farm_ui):
		clear_farm_ui()
	current_farm_ui = farm_ui

	# Add to container
	if farm_ui_container:
		farm_ui_container.add_child(farm_ui)
		_verbose.info("ui", "✔", "FarmUI mounted in container")
		if layout_manager and farm_ui.has_method("inject_layout_manager"):
			farm_ui.inject_layout_manager(layout_manager)

	# Note: farm_setup_complete fires before instrument_input is created.
	# The actual connection is done by BootManager calling connect_to_quantum_input() later.
	# We don't connect here anymore to avoid the "instrument_input not ready" warning.
	if not farm_ui.has_signal("farm_setup_complete"):
		push_error("FarmUI missing farm_setup_complete signal!")
	else:
		_verbose.info("ui", "⏳", "Waiting for BootManager to create QuantumInstrumentInput...")

func connect_to_quantum_input() -> void:
	# Connect to QuantumInstrumentInput after it's created.

	# Called by BootManager after instrument_input is created and injected into farm_ui.
	# Wires the Musical Spindle input system to the UI components.
	var farm_ui = current_farm_ui
	if not farm_ui or not farm_ui.instrument_input:
		push_warning("connect_to_quantum_input called but instrument_input not ready!")
		return

	var local_instrument_input = farm_ui.instrument_input
	self.instrument_input = local_instrument_input

	# Cylinder outer-ring step: when WASD A/D fires on cursor_layer=0
	# (the ZXCVBNM surface ring), QII emits surface_ring_step_requested
	# and we route it to the existing menu-overlay cycle.
	if local_instrument_input.has_signal("surface_ring_step_requested"):
		if not local_instrument_input.surface_ring_step_requested.is_connected(_cycle_menu_overlay):
			local_instrument_input.surface_ring_step_requested.connect(_cycle_menu_overlay)

	# QII owns cursor_layer; repaint the active ring whenever it changes.
	if local_instrument_input.has_signal("cursor_layer_changed"):
		if not local_instrument_input.cursor_layer_changed.is_connected(_paint_cursor_layer):
			local_instrument_input.cursor_layer_changed.connect(_paint_cursor_layer)

	# Initial paint for the instrument's starting layer (signal only fires on change).
	_paint_cursor_layer(local_instrument_input.cursor_layer)

	_bind_critical_supply(farm_ui.farm.economy if farm_ui.farm else null)

	# Connect quest_manager to economy (CRITICAL for quest completion!)
	if quest_manager and farm_ui.farm and farm_ui.farm.economy:
		quest_manager.connect_to_economy(farm_ui.farm.economy)
		_verbose.info("ui", "✅", "QuestManager connected to economy")
		_connect_quest_manager_to_biomes(farm_ui)
	# Wire farm reference for story-flag predicate evaluation
	if quest_manager and farm_ui.farm and quest_manager.has_method("connect_to_farm"):
		quest_manager.connect_to_farm(farm_ui.farm)

	# Progressive disclosure: hat/menu rows re-derive visibility from story flags
	# now (farm just attached) and on every future flag fire.
	if quest_manager and quest_manager.has_signal("story_flag_fired") \
			and not quest_manager.story_flag_fired.is_connected(_on_progression_flag_fired):
		quest_manager.story_flag_fired.connect(_on_progression_flag_fired)
	# ...and from every tutorial-step transition. The C chip's gate is a STEP
	# condition (menu_unlock_step()), not a flag — with only the flag signal
	# wired, the chip stayed hidden after its step unlocked until some
	# unrelated flag happened to fire (while the banner said "press C").
	# active_quests_changed covers accept/ready/claim/complete/expiry;
	# quest_offered covers the offered-but-unaccepted contracts-step window.
	if quest_manager:
		for prog_sig in ["active_quests_changed", "quest_offered"]:
			if quest_manager.has_signal(prog_sig):
				var prog_callable := Callable(self, "_queue_progression_refresh")
				if not quest_manager.is_connected(prog_sig, prog_callable):
					var argc: int = 1 if prog_sig == "quest_offered" else 0
					quest_manager.connect(prog_sig,
						prog_callable.unbind(argc) if argc > 0 else prog_callable)
	_refresh_ui_progression()

	if ui_context_controller:
		ui_context_controller.bind_quantum_input(instrument_input)
		ui_context_controller.bind_farm_ui(farm_ui)
		_verbose.info("ui", "✔", "UIContextController bound to QuantumInstrumentInput")


func _on_progression_flag_fired(_flag_id: String, _flag_data: Dictionary) -> void:
	_refresh_ui_progression()


## Coalesce per-quest signal bursts (market refresh offers each quest
## individually) into one row rebuild per frame. The rebuild itself is cheap
## and idempotent; the debounce just keeps bursts from doing it N times.
var _progression_refresh_queued: bool = false


func _queue_progression_refresh() -> void:
	if _progression_refresh_queued:
		return
	_progression_refresh_queued = true
	call_deferred("_run_queued_progression_refresh")


func _run_queued_progression_refresh() -> void:
	_progression_refresh_queued = false
	_refresh_ui_progression()


## Rebuild the hat + menu button rows against current story progress.
## Visual-only disclosure: keys for hidden chrome keep working.
func _refresh_ui_progression() -> void:
	if action_bar_manager:
		var tool_row = action_bar_manager.get("tool_selection_row")
		if tool_row and tool_row.has_method("refresh_progression"):
			tool_row.refresh_progression()
		var m_row = action_bar_manager.get("menu_selection_row")
		if m_row and m_row.has_method("refresh_progression"):
			m_row.refresh_progression()


func _connect_quest_manager_to_biomes(farm_ui: Control) -> void:
	if _quest_biome_connected:
		return
	if not quest_manager or not farm_ui or not farm_ui.farm:
		return

	var local_instrument_input = farm_ui.instrument_input
	if not local_instrument_input:
		push_warning("_connect_quest_manager_to_biomes called before QuantumInstrumentInput ready")
		return

	var farm_ref = farm_ui.farm
	var abm = get_node_or_null("/root/ActiveBiomeManager")

	if abm and abm.has_signal("active_biome_changed"):
		# Unbound on purpose: a .bind(farm) callable carried the farm of the
		# FIRST wiring, and after a save/load freed it Godot refused every call
		# ("Cannot convert argument 3 from Object to Object") before the body
		# ran — so after any load, travel never reached QuestManager and every
		# active_biome_is gate (Past the Hedge, Still the Pond) froze until the
		# next load (distractible ds1, 2026-11-09). The body resolves the live farm.
		_quest_farm_fallback = weakref(farm_ref)
		var biome_callable = Callable(self, "_handle_active_biome_change")
		InstrumentLocator._safe_connect(abm.active_biome_changed, biome_callable)
		var active_biome = abm.get_active_biome() if abm.has_method("get_active_biome") else ""
		if active_biome != "":
			biome_callable.call(active_biome, "")

	_quest_biome_connected = true


var _quest_farm_fallback: WeakRef = null


func _handle_active_biome_change(biome_name: String, _old_biome: String) -> void:
	var farm_ref: Node = null
	if _quest_farm_fallback != null:
		var fb = _quest_farm_fallback.get_ref()
		if fb != null and is_instance_valid(fb):
			farm_ref = fb
	# The farm bound at wiring time goes STALE after a save/load rebuilds the farm
	# (act-4 marathon: on a resumed run every claim stayed "active" forever —
	# current_biome kept pointing into the dead farm, so QuestManager's readiness
	# poll never ran). Resolve the LIVE farm at call time; the bound ref is only
	# the fallback for early-boot frames before the locator resolves.
	var farm: Node = InstrumentLocator.resolve_active_farm(self)
	if farm == null and farm_ref != null and is_instance_valid(farm_ref):
		farm = farm_ref
	if not quest_manager or not farm or not farm.grid or not farm.grid.has_biomes() or biome_name == "":
		return

	var biome = farm.grid.get_biome(biome_name)
	if biome:
		quest_manager.connect_to_biome(biome)


# =============================================================================
# PLAYER EVENT TOAST — PlayerEventLog → HintToast for importance ≥ 2
# (Signal translation lives in PlayerEventBridge autoload.)
# =============================================================================

func _on_player_event_added(entry: Dictionary) -> void:
	var imp: int = int(entry.get("importance", 1))
	if imp < 2:
		return
	show_hint(str(entry.get("message", "")), imp, str(entry.get("path", "")),
			str(entry.get("route", "")), str(entry.get("detail", "")))
