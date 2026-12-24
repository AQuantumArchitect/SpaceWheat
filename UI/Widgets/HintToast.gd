class_name HintToast
extends PanelContainer

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")

## HintToast — small corner pop-up for ephemeral player-facing dialogue.
## Universal grammar: E pauses decay (halts decoherence). F FOLLOWS a live
## toast into its named menu (ClickLadder home) and the card stays put so
## its text rides through the overlay. F dismisses only when there is no
## home, or the home is already open. Multiple toasts stack vertically;
## the topmost is the active target for E/F. Importance 1=blue, 2=teal, 3=gold.
##
## Mouse grammar (2026-09-09): ClickLadder. Notifications are a TRACKER + a
## LINK — body clicks climb home → scoot. DETAIL is refused: the how and the
## story body live in the menu the tap opens (Arc / Story / board / Atlas).
## ✕ is a separate dismiss action inside the card.
## Hovering pauses decay; leaving restarts a fresh hold. Gold (importance ≥ 3)
## toasts PERSIST until explicitly dismissed — story beats were fading before
## a playtester could read them, and the keyboard dismissal (E/F) is dead
## exactly when bursts happen (the Ace hat owns both keys during reap).
##
## A routeless toast with no detail still flattens on the first body click.

const FADE_IN_SEC := 0.18
const HOLD_SEC := 4.5
const FADE_OUT_SEC := 0.6
const FLATTEN_SEC := 0.15

## Importance at or above which a toast never auto-fades: it waits for a
## click, an F (when the hat leaves F free), or stack-overflow eviction.
const PERSIST_IMPORTANCE := 3

const COLOR_PANEL := UIStyleFactory.COLOR_TOAST_PANEL
const COLOR_TEXT := Color(0.92, 0.95, 1.0, 1.0)
const COLOR_PATH := Color(0.7, 0.85, 0.95, 0.7)

## Border color keyed by importance: 1=blue, 2=teal, 3=gold.
const BORDER_COLORS := {
	1: Color(0.55, 0.85, 1.0, 0.85),
	2: Color(0.3, 0.95, 0.75, 0.9),
	3: Color(1.0, 0.82, 0.2, 0.95),
}

var _label: RichTextLabel = null
var _path_label: Label = null
var _tween: Tween = null
var _style: StyleBoxFlat = null
var _paused: bool = false
var _persistent: bool = false
var _hovering: bool = false
var _raw_bbcode: String = ""
var _detail: String = ""
var _expanded: bool = false
var _bump_count: int = 1
var _on_tap: Callable = Callable()
var _on_scoot: Callable = Callable()
var _home_kind := ClickableText.Kind.LINK
var _ladder: ClickLadder = ClickLadder.new()
## Route/path key this toast climbs toward. Arriving at that home flattens it.
var home_key: String = ""
## The surface (SurfaceGraph.current()) this toast was raised on. A toast that
## names keys was true only there: when the player moves, its follow cue is
## re-rendered for the new surface and a key path in its own text collapses
## it — the line at the top is the one live voice for keys.
var _surface_at_raise: String = ""
var _surface_poll: float = 0.0
const SURFACE_POLL_SEC := 0.25
const KEY_CHORD := "\\[[A-Z;'=]{1,3}\\]|\\bESC\\b|SHIFT \\["
var _key_rx: RegEx = null


func _init() -> void:
	# A stable name so click-driving harnesses (mouse_seat clickables) can
	# address a toast as "HintToast" instead of an anonymous @PanelContainer@.
	name = "HintToast"
	custom_minimum_size = Vector2(UIStyleFactory.TOAST_WIDTH, 0)
	modulate = Color(1, 1, 1, 0)

	# ONE recipe, shared with ActFilament's objective banner — the two sit in
	# the same bottom-right column, so their form has to move together.
	_style = UIStyleFactory.create_toast_style(BORDER_COLORS[1])
	add_theme_stylebox_override("panel", _style)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hbox)

	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.add_theme_color_override("default_color", COLOR_TEXT)
	_label.add_theme_font_size_override("normal_font_size", 13)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_label)

	_path_label = Label.new()
	_path_label.add_theme_font_size_override("font_size", 11)
	_path_label.add_theme_color_override("font_color", COLOR_PATH)
	_path_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_path_label.visible = false
	_path_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_path_label)

	var close := Label.new()
	close.name = "Dismiss"
	close.text = "✕"
	close.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	close.add_theme_font_size_override("font_size", 11)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.custom_minimum_size = Vector2(22, 22)
	hbox.add_child(close)

	ClickableText.attach(self, ClickableText.Kind.ACTION, _tap_body, true)
	ClickableText.attach(close, ClickableText.Kind.ACTION,
		func(_position: Vector2) -> void: flatten(), true)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_check_mouse_left.call_deferred)
	close.mouse_entered.connect(_on_mouse_entered)
	close.mouse_exited.connect(_check_mouse_left.call_deferred)


func show_text(bbcode: String, importance: int = 1, path: String = "", on_tap: Callable = Callable(), detail: String = "", on_scoot: Callable = Callable(), home_name: String = "the Arc", home_kind: ClickableText.Kind = ClickableText.Kind.LINK) -> void:
	_raw_bbcode = bbcode
	_detail = ""  # HUD toasts never reprint the menu. Callers that pass
	              # detail are ignored — tap opens the home instead.
	_expanded = false
	_persistent = importance >= PERSIST_IMPORTANCE
	_on_tap = on_tap
	_on_scoot = on_scoot
	_ladder = ClickLadder.new()
	_home_kind = home_kind
	_ladder.has_detail = false
	_ladder.has_home = _on_tap.is_valid()
	_ladder.has_scoot = _on_scoot.is_valid()
	_ladder.home_name = home_name if home_name != "" else "the Arc"
	_ladder.home_key = ClickLadder.key_for_home(_ladder.home_name)
	_refresh_body()
	if _style:
		_style.border_color = BORDER_COLORS.get(importance, BORDER_COLORS[1])
		_style.set_border_width_all(2 if importance >= 3 else 1)
	if _path_label:
		if MenuRegistry.is_page(path):
			_path_label.text = "%s %s" % [MenuRegistry.page_glyph(path), MenuRegistry.page_label(path)]
			_path_label.visible = true
		else:
			_path_label.visible = false
	_surface_at_raise = _surface_now()
	_run_lifecycle()


static func _surface_now() -> String:
	var sg = load("res://Core/Campaign/SurfaceGraph.gd")
	return str(sg.current()) if sg != null else ""


func _names_keys(text: String) -> bool:
	if _key_rx == null:
		_key_rx = RegEx.new()
		_key_rx.compile(KEY_CHORD)
	return _key_rx.search(text) != null


func _process(delta: float) -> void:
	_surface_poll += delta
	if _surface_poll < SURFACE_POLL_SEC:
		return
	_surface_poll = 0.0
	var now := _surface_now()
	if now == _surface_at_raise or _surface_at_raise == "":
		return
	_surface_at_raise = now
	if _names_keys(_raw_bbcode):
		flatten()
		return
	if not _expanded:
		_refresh_body()


func _follow_cue() -> String:
	# Keyboard F is the toast-follow key (PlayerShell intercepts it) when
	# the field is up. While a menu is open, name the home's own key —
	# Market F is "—" (wave 16 literalist).
	if not (_ladder.has_home and _ladder.rung != ClickLadder.Rung.HOME):
		return ""
	if _overlay_is_open():
		# A menu is open: its keys are the menu's, not ours. The toast is
		# still a tap target.
		return "tap to open %s" % _ladder.home_name
	# Only the hat whose F is Fast-Forward lends F to the toast.
	if not owns_f():
		return ""
	return "[F] opens %s" % _ladder.home_name


func _farm():
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	var shells := (ml as SceneTree).get_nodes_in_group("player_shell")
	if shells.is_empty() or not ("farm" in shells[0]):
		return null
	var farm = shells[0].farm
	return farm if farm != null and is_instance_valid(farm) else null


## Time stopped or started: what F does changed, so the cue is written again.
func refresh_cue() -> void:
	_refresh_body()


func _overlay_is_open() -> bool:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return false
	var shells := (ml as SceneTree).get_nodes_in_group("player_shell")
	if shells.is_empty():
		return false
	var shell = shells[0]
	if shell == null or not ("overlay_stack" in shell) or shell.overlay_stack == null:
		return false
	return shell.overlay_stack.has_method("is_empty") and not bool(shell.overlay_stack.is_empty())


func is_expanded() -> bool:
	return _expanded


func expand() -> void:
	if _expanded or _detail == "":
		return
	_expanded = true
	_persistent = true
	_refresh_body()
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null
	modulate.a = 1.0


func _refresh_body() -> void:
	if _label == null:
		return
	var kind := ClickableText.Kind.ACTION
	match _ladder.next_action():
		"home":
			kind = _home_kind
		"scoot":
			kind = ClickableText.Kind.LINK
	ClickableText.set_kind(self, kind)
	var cue := _follow_cue()
	if cue == "":
		cue = _ladder.prompt()
	if cue != "" and kind == ClickableText.Kind.LINK:
		cue = ClickableText.link_text(cue)
	var body := _raw_bbcode
	if _bump_count > 1:
		body += "  [color=#aac]×%d[/color]" % _bump_count
	if _expanded and _detail != "":
		body += "\n\n" + _detail
	if cue != "":
		body += "\n" + cue
	_label.text = body


## True when this toast never auto-fades (gold story beats). The spawner's
## overflow eviction prefers non-persistent victims.
func is_persistent() -> bool:
	return _persistent


## Same message fired again while this toast is live: fold it in instead of
## stacking a duplicate. Restarts the hold and appends a ×N tally.
func matches(bbcode: String) -> bool:
	return bbcode == _raw_bbcode


func bump() -> void:
	_bump_count += 1
	_refresh_body()
	if not _paused and not _hovering:
		_run_lifecycle()


## E pressed — halt decoherence; toast stops fading.
func pause_decay() -> void:
	if _paused:
		return
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null
	modulate.a = 1.0
	_paused = true


## True only when F would open this toast's named menu. Refusal toasts
## ("F attends first") have no home. Only the hat that carries Play (Ace F) lends
## its F to a toast; the Captain's F always Attends (wave 12 earnest: any live
## toast ate F and the first plot never woke).
func owns_f() -> bool:
	# Wave 16: Market F is "—" and OverlayBase ate F before follow
	# (`[F] opens Self` vs `nothing on F here`). While a menu is up, F is
	# that menu's verb — the toast names the home's own key instead.
	if _overlay_is_open():
		return false
	# Wave 20 (distractible, Act 4): in the Icon hat the chip read "[F] Track"
	# while a route toast took F and opened the Story memoir. Only the chip of
	# the hat that carries Play relabels for a toast, so another hat's real F
	# verb wins over the toast.
	# In the past F is the transport and a toast's home is a live page. On a held
	# world the F of the hat that carries Play is the free Play.
	var frame := str(ToolConfig.get_current_frame())
	var farm = _farm()
	if farm != null and (farm.is_past() \
			or (frame == ToolConfig.hat_for_action("play_forward") and farm.world_held())):
		return false
	if frame != ToolConfig.hat_for_action("play_forward") and frame != ToolConfig.FRAME_NULL and str(ToolConfig.get_action(frame, "F").get("action", "")) != "":
		return false
	return _ladder.has_home and _ladder.rung != ClickLadder.Rung.HOME


## The Fast-Fwd chip must match the intercept (wave 13: [F] opens the Arc vs
## [F] Fast-Fwd). Do not change what F fires — PlayerShell already follows.
func f_chip_label() -> String:
	if not owns_f():
		return ""
	var n := str(_ladder.home_name).strip_edges()
	if n.to_lower().begins_with("the "):
		n = n.substr(4)
	if n == "":
		return "Arc"
	return n[0].to_upper() + n.substr(1)


## Keyboard F — open this toast's home and KEEP the card. The literalist
## walks the menu with the side text still in view. Does not accept, fill,
## or apply a gate; it only opens the advertised surface. Dismisses when
## there is no home left to open.
func follow() -> void:
	if owns_f():
		_ladder.commit("home")
		if _on_tap.is_valid():
			_on_tap.call()
		_persistent = true
		_refresh_body()
		return
	flatten()


## F pressed with nothing to follow, or the ✕ — collapse and dismiss now.
func flatten() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 0.0, FLATTEN_SEC)
	_tween.tween_callback(queue_free)


func _tap_body(_position: Vector2) -> void:
	# ClickLadder: home → scoot. A routeless toast flattens. DETAIL is
	# never a rung on a notification.
	var action := _ladder.next_action()
	_ladder.commit(action)
	match action:
		"expand":
			expand()
		"home":
			if _on_tap.is_valid():
				_on_tap.call()
			if not _ladder.has_scoot:
				flatten()
			else:
				_persistent = true
				_refresh_body()
		"scoot":
			if _on_scoot.is_valid():
				_on_scoot.call()
			flatten()
		_:
			flatten()


func _on_mouse_entered() -> void:
	if _hovering:
		return
	# Hover = read-in-peace: kill the decay without engaging the keyboard-E
	# pause latch (that latch has its own un-pause grammar).
	_hovering = true
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null
	modulate.a = 1.0


func _check_mouse_left() -> void:
	if not is_inside_tree():
		return
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == self or (hovered != null and is_ancestor_of(hovered)):
		return
	_on_mouse_exited()


func _on_mouse_exited() -> void:
	_hovering = false
	# Leaving restarts a FULL fresh hold — generous and simple. The keyboard
	# pause latch outranks it; persistent toasts just stay.
	if not _paused:
		_run_lifecycle()


func _run_lifecycle() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	if _persistent:
		# Gold story beats wait to be read: fade in and stand until a click,
		# an F, or stack-overflow eviction. No interval, no fade-out.
		_tween = create_tween()
		_tween.tween_property(self, "modulate:a", 1.0, FADE_IN_SEC)
		return
	# Reading-time hold: ~15 chars/sec over the parsed (bbcode-stripped) text,
	# floored at the classic 4.5s, capped at 12s. E still pauses indefinitely.
	var chars: int = _label.get_parsed_text().length() if _label else 0
	var hold: float = clampf(float(chars) / 15.0, HOLD_SEC, 12.0)
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, FADE_IN_SEC)
	_tween.tween_interval(hold)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_OUT_SEC)
	_tween.tween_callback(queue_free)
