class_name ToolSelectionRow
extends "res://UI/Widgets/SelectionButtonRow.gd"

## Bottom-row archetype hat selector. One button per archetype frame, in
## ToolConfig order. The keyboard shortcut is the matching
## hat key. See `docs/design/ARCHETYPE_FRAMES.md`.
##
## SelectionButtonRow's button IDs are integers, so we use the hat-row index
## as the button id and translate to/from frame name via FRAME_ORDER.

const IconNames = preload("res://UI/Core/IconNames.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")

## Keep the displayed hats in the same order as the keyboard ring.
const FRAME_ORDER: Array = ToolConfig.FRAME_IDS

## Active archetype frame name. Empty string = no hat.
var current_frame: String = ToolConfig.DEFAULT_FRAME

signal frame_selected(frame_name: String)


const GlyphLine = preload("res://UI/Widgets/GlyphLine.gd")
var _plot_pair := GlyphLine.new()
var _plot_name := Label.new()
var _mode_space := Control.new()
var _last_reading := PackedStringArray()


func _ready():
	# Z-index: ActionBarLayer(50) + 5 = 55 total, below quest(100)
	z_index = 5
	compact = true  # icon chips; a small caption box under each names the hat
	super._ready()
	_build_readout()
	_rebuild_buttons()
	select_frame(ToolConfig.get_current_frame())


## Balance the right-hand mode dock. Neither spacer nor readout intercepts taps.
func _build_readout() -> void:
	var panel := PanelContainer.new()
	panel.name = "SelectedPlot"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size.x = 220
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.08, 0.88)
	style.set_corner_radius_all(6)
	style.content_margin_left = 6
	style.content_margin_right = 6
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	panel.add_child(box)
	_plot_pair.hide()
	_plot_name.hide()
	_plot_pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_plot_pair)
	_plot_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plot_name.add_theme_color_override("font_color", UIStyleFactory.COLOR_ACCENT_GOLD)
	_plot_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_plot_name.add_theme_font_size_override("font_size", 16)
	box.add_child(_plot_name)
	_mode_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mode_space.custom_minimum_size.x = 220
	add_child(_mode_space)
	# A probe can be released without moving the cursor (Gather or Reap).
	var refresh := Timer.new()
	refresh.wait_time = 0.1
	refresh.timeout.connect(_refresh_readout)
	add_child(refresh)
	refresh.start()


func _refresh_readout() -> void:
	var shell := InstrumentLocator.resolve_player_shell(self)
	var source = shell.get("instrument_input") if shell else null
	var ctx = source.build_chip_context() if source and source.has_method("build_chip_context") else null
	var axis: Dictionary = ctx.focused_axis() if ctx else {}
	var north := str(axis.get("north", ""))
	var south := str(axis.get("south", ""))
	var active := ctx != null and bool(ctx.register_bound)
	var reading := PackedStringArray([north, south, str(active)])
	if reading == _last_reading:
		return
	_last_reading = reading
	_plot_pair.visible = north != "" and south != ""
	if not _plot_pair.visible:
		_plot_name.hide()
		return
	_plot_pair.set_line(north + south + ("  Active" if active else "?  Dark"))
	_plot_name.text = IconNames.english(north, south)
	_plot_name.visible = not _plot_name.text.is_empty()
	_plot_pair.modulate.a = 1.0 if _plot_name.visible else 0.78


## Frames actually rendered this rebuild (progressive disclosure). Button id i
## maps to _visible_frames[i]; hat KEYS for hidden frames do nothing.
var _visible_frames: Array = []


## Re-derive visibility from story progress and rebuild. Called at build time
## and again whenever a story flag fires (PlayerShell wiring).
func refresh_progression() -> void:
	_rebuild_buttons()
	select_frame(ToolConfig.get_current_frame())


func _rebuild_buttons() -> void:
	_visible_frames = []
	for frame_name in FRAME_ORDER:
		if UIProgression.is_hat_visible(frame_name):
			_visible_frames.append(frame_name)
	var button_specs: Array[Dictionary] = []
	for i in range(_visible_frames.size()):
		var frame_name: String = _visible_frames[i]
		var def: Dictionary = ToolConfig.get_frame(frame_name)
		var label_name := str(def.get("name", frame_name))
		var emoji := str(def.get("emoji", ""))
		var icon_path := str(def.get("icon", ""))
		var hat_key: String = ToolConfig.hat_key(frame_name)
		var desc: String = str(def.get("description", ""))
		# Every hat is always selectable — openness is a place, so the Lindblad
		# verbs grey per-plot on sealed ground (ActionValidator), never the hat.
		# Icon-only chip: the name + key + description live in the tooltip.
		var label_text := "" if icon_path != "" else emoji
		var tip: String = "%s [%s]" % [label_name, hat_key]
		if desc != "":
			tip += " — %s" % desc
		button_specs.append({
			"id": i,
			"text": label_text,
			"icon_path": icon_path,
			"enabled": true,
			"tooltip": tip,
			# The banner says "Druid hat [0]"; the caption now carries the same
			# key (literalist, wave 32: hat chips showed no key).
			"caption": "[%s] %s" % [hat_key, label_name],
		})
	build_buttons(button_specs)
	move_child(_mode_space, -1)
	if not button_selected.is_connected(_on_button_selected):
		button_selected.connect(_on_button_selected)


func _on_button_selected(idx: int) -> void:
	var frame_name: String = _frame_for_index(idx)
	if frame_name == "":
		return
	select_frame(frame_name)
	frame_selected.emit(frame_name)


## Select a frame by name. Empty string (FRAME_NULL) = no button highlighted.
func select_frame(frame_name: String) -> void:
	if frame_name == ToolConfig.FRAME_NULL:
		current_frame = frame_name
		set_selected(-1)
		return
	if not ToolConfig.ARCHETYPE_FRAMES.has(frame_name):
		return
	current_frame = frame_name
	var idx := _visible_frames.find(frame_name)
	# A not-yet-surfaced hat selected by key: no button to highlight — clear.
	set_selected(idx if idx >= 0 else -1)


func _frame_for_index(idx: int) -> String:
	if idx < 0 or idx >= _visible_frames.size():
		return ""
	return _visible_frames[idx]


## Apply a dim/bright mask to the hat buttons based on topology scores.
##
## `passing_hats` is a Dictionary[frame_id → score float] containing only
## hats whose score ≥ HAT_INCLUSION_THRESHOLD. Hats absent from the dict are
## dimmed. If the dict is empty (no topology data), all buttons are reset to
## full brightness (no gating signal available).
##
## Display-only — selecting a dimmed hat still works. No gating.
func set_hat_dim_mask(passing_hats: Dictionary) -> void:
	const DIM := Color(0.35, 0.35, 0.35, 0.8)
	for i in range(_visible_frames.size()):
		var frame_name: String = _visible_frames[i]
		if i >= buttons.size():
			continue
		var btn_data = buttons[i]
		if not (btn_data is Dictionary) or btn_data.get("disabled", false):
			continue
		if frame_name == current_frame:
			continue  # never dim the currently-active hat
		var bright: bool = passing_hats.is_empty() or passing_hats.has(frame_name)
		var tex = btn_data.get("texture", null)
		if tex != null:
			tex.modulate = normal_color if bright else DIM


## The visible glyph node for hat_key (e.g. "8" = Ace) — the TextureRect
## icon, since hat chips render via icon_path (never the label, which stays
## empty whenever an icon is present). null if that hat isn't currently
## visible (progressive disclosure) or the key is unrecognized. Used by
## ObjectiveSpotlight to pulse "press me next" — reuses the SAME id-mapping
## select_frame()/_frame_for_index() already do, not a second lookup table.
func get_button_pulse_target(hat_key: String) -> Control:
	var frame_name: String = str(ToolConfig.HAT_KEY_TO_FRAME.get(hat_key, ""))
	if frame_name == "":
		return null
	var idx := _visible_frames.find(frame_name)
	if idx < 0 or idx >= buttons.size():
		return null
	return buttons[idx].get("icon", null)


func debug_layout() -> String:
	# Return detailed layout debug information for F3 display.
	var debug_text = ""
	debug_text += "ToolSelectionRow (archetype hat row):\n"
	debug_text += "  Position: (%.0f, %.0f)\n" % [position.x, position.y]
	debug_text += "  Actual size: %.0f × %.0f\n" % [size.x, size.y]
	debug_text += "  Custom min size: %s\n" % custom_minimum_size
	debug_text += "  Active frame: %s\n" % (current_frame if current_frame != "" else "none")
	debug_text += "  Buttons: %d total\n" % buttons.size()

	var button_widths = []
	for btn_data in buttons:
		button_widths.append("%.0f" % btn_data.container.size.x)
	debug_text += "  Button widths: [%s]\n" % ", ".join(button_widths)

	return debug_text
