class_name ActionPreviewRow
extends HBoxContainer

## Physical keyboard layout UI - Middle row with the Q/E/R/F action quartet
## Displays what each primary action chip will do based on selected tool or overlay
## Buttons use BtnBtmMidl.svg (identical styling to 1234 tool buttons)
## Uses BtnBtmMidl.svg from Assets/UI/Chrome for sci-fi aesthetic

const LindbladHandler = preload("res://Core/Instrumentation/Handlers/LindbladHandler.gd")
const GlyphLine = preload("res://UI/Widgets/GlyphLine.gd")
const VerbGlyph = preload("res://Core/Story/VerbGlyph.gd")

const ACTION_KEYS = ["Q", "E", "R", "F"]
## The hat's reading takes this share of the dock beside the four chips (one each). A line
## wider than its share is drawn smaller, to fit: nothing of it is cut off.
const READING_STRETCH := 1.4

# Action buttons - now stores container references with .texture and .label children
var action_buttons: Dictionary = {}  # "Q", "E", "R", "F" -> {container, texture, label, disabled}
var current_tool: int = 3
var current_submenu: String = ""
var current_projection: Dictionary = {}
## One glyph line: what the worn hat cares about (Core/UI/HatReadings.gd).
var _reading_slot: Control = null
var _reading_line = null

# Styling - colors applied via modulate on the TextureRect (matches ToolSelectionRow)
var button_color: Color = Color(1.0, 1.0, 1.0)  # Normal state (texture's natural color)
var hover_color: Color = Color(1.2, 1.2, 1.2)  # Slightly brighter on hover
var disabled_color: Color = Color(0.3, 0.3, 0.3)  # Dark for disabled
var enabled_color: Color = Color(0.5, 1.0, 0.5)  # Green tint for available actions
var destructive_color: Color = Color(1.0, 0.55, 0.1)  # Amber — irreversible action (QF confirm required)
var pressed_color: Color = Color(0.6, 0.6, 0.6)  # Darker when pressed
# "This is what a click fires right now" cue (player-reported gap: the click loop was hard to
# track). A modulate tint alone is nearly invisible here — it multiplies onto the chip's own
# near-black translucent background (bg_color ~0.08 alpha 0.6), so enabled_color's green washes
# out to almost nothing. A border draws at full color regardless of how dark the fill under it
# is, so it stays legible where the tint didn't.
var would_fire_border_color: Color = Color(0.55, 1.0, 0.6, 0.95)
const WOULD_FIRE_BORDER_WIDTH: int = 3

# Layout manager for scaling
var layout_manager
var scale_factor: float = 1.0

# Signals
## `held`: the chip was kept down for the pointer's hold time (PlotTile.LONG_PRESS_TIME).
signal action_pressed(action_key: String, shift: bool, held: bool)
## A chip held down counts frame time, from _process, not wall time: a release is the
## tap unless the frames after the press added up to the hold time (a slow frame
## between press and release is not a hold). The press frame itself adds nothing.
var _chip_down: bool = false
var _chip_held_time: float = 0.0
var _chip_press_frame: int = -1


## Chip lanes (tidy pass 2026-08-25). A QERF chip is three things side by
## side — verb glyph, label, glyph line — and every one of them used to be
## anchored across the WHOLE chip, so they drew on top of each other. One lane
## each, and the label takes what is left between them.
## The right lane is a GlyphLine (docs/GLYPH_LANGUAGE.md §13, §14): the verb as an
## operator `|result⟩⟨ask|`, then its cost as counts with the number above the
## emoji. Its width is whatever the line needs, so the lane is measured, not fixed.
const ICON_LANE_LEFT := 8.0
const ICON_LANE_RIGHT := 36.0
const ICON_LANE_PAD := 6.0
const GLYPH_LANE_PAD := 6.0
## A chip is two lines: key and name on the first, the operator and its cost counts
## (number above emoji) on the second, centred. The chip is as wide as the wider line,
## so it never spreads wider than its name. 58px holds the 21px name line and the
## ~34px glyph line; the row (13% of the viewport, 93px at 720p) is taller than that.
const CHIP_HEIGHT := 58.0
const GLYPH_BOTTOM_PAD := 3.0
const GLYPH_FONT_PX := 15.0
## The glyph line reads dimmer when its verb needs a plot and none is selected.
const UNAVAILABLE_GLYPH_ALPHA := 0.45
## Where the label starts once a verb glyph is showing — clear of the icon lane.
const LABEL_LANE_LEFT := ICON_LANE_RIGHT + 8.0


func _ready():
	set_process(false)  # on only while a chip is held down
	# Escape ActionBarLayer's z and sit above all overlays (max ~53).
	z_as_relative = false
	z_index = 60

	add_theme_constant_override("separation", 6)

	# IGNORE, not PASS: a PASS full-width strip CLAIMS picks and deadens
	# everything drawn beneath its band (see SelectionButtonRow). The QERF
	# chips are STOP children and receive clicks directly.
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The row is re-anchored by ActionBarManager on every layout pass — the
	# dressing tray below draws from `size`, so it must repaint on resize
	# (ResourcePanel idiom).
	resized.connect(queue_redraw)

	_create_reading_line()

	# Create Q, E, R, F action buttons (matches 1234 button style)
	for action_key in ACTION_KEYS:
		var btn_data = _create_action_button(action_key)
		add_child(btn_data.container)
		action_buttons[action_key] = btn_data

	render_projection({
		"context": "tool",
		"tool": current_tool,
		"submenu_name": "",
		"actions": {}
	})
	print("🛠️  ActionPreviewRow initialized with BtnBtmMidl textures (matches 1234 buttons)")


## 0 = on the farm (F is its normal verb), 1 = top surface (next F returns to
## the farm), 2 = nested surfaces (F steps back one layer).
var flatten_mode: int = 0


func set_flatten_mode(mode: int) -> void:
	if mode == flatten_mode:
		return
	flatten_mode = mode
	if action_buttons.has("F"):
		_apply_button_projection("F", current_projection.get("actions", {}).get("F", {}))


func render_projection(projection: Dictionary) -> void:
	# Render a fully projected Q/E/R/F action state.
	current_projection = projection.duplicate(true)
	current_tool = int(current_projection.get("tool", current_tool))
	current_submenu = str(current_projection.get("submenu_name", ""))

	var actions: Dictionary = current_projection.get("actions", {})
	for action_key in ACTION_KEYS:
		var action_info: Dictionary = actions.get(action_key, {})
		_apply_button_projection(action_key, action_info)
	_set_reading(str(current_projection.get("reading", "")))


func _create_reading_line() -> void:
	_reading_slot = Control.new()
	_reading_slot.name = "HatReading"
	_reading_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reading_slot.clip_contents = true
	_reading_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reading_slot.size_flags_stretch_ratio = READING_STRETCH
	_reading_line = GlyphLine.new()
	_reading_line.name = "Line"
	_reading_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reading_line.font_size_override = int(GLYPH_FONT_PX)
	_reading_slot.add_child(_reading_line)
	_reading_slot.resized.connect(_fit_reading)
	add_child(_reading_slot)


func _set_reading(line: String) -> void:
	if _reading_line == null:
		return
	_reading_slot.visible = line != ""
	if _reading_line.text() != line:
		_reading_line.set_line(line)
	_fit_reading()


func _fit_reading() -> void:
	var want: Vector2 = _reading_line.get_combined_minimum_size()
	_reading_slot.custom_minimum_size.y = want.y
	_reading_line.size = want
	var k := minf(1.0, _reading_slot.size.x / want.x) if want.x > 0.0 and _reading_slot.size.x > 0.0 else 1.0
	_reading_line.scale = Vector2(k, k)
	_reading_line.position = (_reading_slot.size - want * k) * 0.5


func set_layout_manager(mgr) -> void:
	# Set layout manager for responsive scaling
	layout_manager = mgr
	if layout_manager:
		scale_factor = layout_manager.scale_factor


# ============================================================================
# PRIVATE METHODS
# ============================================================================

func get_button_pulse_target(action_key: String) -> Control:
	# ObjectiveSpotlight / Arc accept-hint: pulse the literal R (or Q/E/F)
	# chip, same contract MenuSelectionRow already offers for X/C.
	if not action_buttons.has(action_key):
		return null
	var btn = action_buttons[action_key]
	if btn.get("disabled", false):
		return null
	var label = btn.get("label", null)
	if label != null and is_instance_valid(label):
		return label
	var container = btn.get("container", null)
	return container if (container != null and is_instance_valid(container)) else null


func get_snapshot() -> Dictionary:
	# Return structured snapshot of current action button state.
	var actions: Dictionary = {}
	for key in ACTION_KEYS:
		if not action_buttons.has(key):
			continue
		var btn = action_buttons[key]
		actions[key] = {"label": btn.label.text, "disabled": btn.disabled, "glyph": str(btn.get("glyph_text", ""))}
	return {"current_tool": current_tool, "submenu": current_submenu, "actions": actions,
			"reading": str(_reading_line.text()) if _reading_line != null else ""}


func debug_layout() -> String:
	# Return detailed layout debug information for F3 display
	var debug_text = ""
	debug_text += "ActionPreviewRow (Q/E/R/F toolbar):\n"
	debug_text += "  Position: (%.0f, %.0f)\n" % [position.x, position.y]
	debug_text += "  Actual size: %.0f × %.0f\n" % [size.x, size.y]
	debug_text += "  Custom min size: %s\n" % custom_minimum_size
	debug_text += "  Size flags H: %d (3=EXPAND_FILL)\n" % size_flags_horizontal
	debug_text += "  Size flags V: %d\n" % size_flags_vertical
	debug_text += "  Buttons: %d total (BtnBtmMidl style)\n" % action_buttons.size()

	var button_widths = []
	for action_key in ACTION_KEYS:
		if action_buttons.has(action_key):
			var btn_data = action_buttons[action_key]
			button_widths.append("%.0f" % btn_data.container.size.x)
	debug_text += "  Button widths: [%s] (should be equal for stretch)\n" % ", ".join(button_widths)

	return debug_text


func _draw() -> void:
	# Quiet tray behind the QERF chips (dressing pass). ROW level only — the
	# 3px green would-fire border stays the only border a chip ever wears.
	# _draw paints beneath child chips and adds no node, so the hard-won row
	# IGNORE above and the STOP chips' picking are untouched, and the row's
	# rect never changes → get_free_band() reads identical values (#520).
	# A DOCKED PANEL at the bottom of the chassis: left, right and bottom all
	# meet the bezel, so the only drawn edge is the top one facing the field.
	# Before this the dock's rounded bottom corners crossed the whole molding
	# band and buried the corner rivets under themselves — overlap by accident,
	# which is what the docking pass replaced with overlap by rule.
	UIStyleFactory.draw_casing(self, Rect2(Vector2.ZERO, size),
		UIStyleFactory.CasingTone.STEEL, 2, true, UIStyleFactory.CasingEdge.TOP)


func _create_action_button(action_key: String) -> Dictionary:
	# Create an action button with texture background, icon glyph, and text label.
	# Matches the styling of ToolSelectionRow buttons (BtnBtmMidl.svg).

	# Returns a Dictionary with:
	# - container: The root Control node
	# - texture: The TextureRect for button background
	# - icon: The TextureRect for action icon glyph
	# - label: The Label for button text
	# - disabled: bool tracking disabled state
	# Container to hold texture, icon, and label
	var container = Control.new()
	container.name = "ActionBtn_%s" % action_key
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	container.size_flags_stretch_ratio = 1.0
	var chip_h = CHIP_HEIGHT * scale_factor
	if layout_manager and layout_manager.has_method("ensure_min_hit"):
		chip_h = layout_manager.ensure_min_hit(chip_h)
	container.custom_minimum_size = Vector2(0, chip_h)
	container.mouse_filter = Control.MOUSE_FILTER_STOP
	# Hand cursor = "this chip fires" (feel pass); _apply_button_projection
	# hands the arrow back while the chip is disabled.
	container.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	# Flat chip background (Apple-minimal pass — glossy SVG chrome removed).
	# Kept under the legacy "texture" key: state tints modulate the chip node.
	var texture_rect = Panel.new()
	texture_rect.name = "BtnChip"
	var chip_style := StyleBoxFlat.new()
	chip_style.bg_color = UIStyleFactory.COLOR_CHIP_BG
	chip_style.set_corner_radius_all(7)
	chip_style.set_border_width_all(0)
	chip_style.border_color = would_fire_border_color
	texture_rect.add_theme_stylebox_override("panel", chip_style)
	texture_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(texture_rect)

	# TextureRect for action icon glyph (left side)
	var icon_rect = TextureRect.new()
	icon_rect.name = "ActionIcon"
	icon_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	icon_rect.offset_left = ICON_LANE_LEFT * scale_factor
	icon_rect.offset_right = ICON_LANE_RIGHT * scale_factor
	# Keeps the glyph off the chip's top and bottom edges — at full height a
	# wide SVG scaled to the chip's height and hung over the dock's own casing.
	icon_rect.offset_top = ICON_LANE_PAD * scale_factor
	icon_rect.offset_bottom = -ICON_LANE_PAD * scale_factor
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.visible = false  # Hidden by default, shown when icon is set
	container.add_child(icon_rect)

	# The glyph line: the verb as an operator and its cost as counts (number above emoji).
	var glyph_line = GlyphLine.new()
	glyph_line.name = "ChipGlyph"
	glyph_line.font_size_override = int(GLYPH_FONT_PX * scale_factor)
	glyph_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph_line.anchor_left = 0.5
	glyph_line.anchor_right = 0.5
	glyph_line.anchor_top = 1.0
	glyph_line.anchor_bottom = 1.0
	glyph_line.grow_horizontal = Control.GROW_DIRECTION_BOTH
	glyph_line.grow_vertical = Control.GROW_DIRECTION_BEGIN
	glyph_line.visible = false
	glyph_line.z_index = 5
	glyph_line.z_as_relative = true
	container.add_child(glyph_line)

	# Label for button text (centered over texture)
	var label = Label.new()
	label.name = "ButtonLabel"
	label.text = "[%s]" % action_key
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	# BETWEEN the two lanes, not across the whole chip. A full-rect centred
	# label drew its text straight under the verb icon on the left and the cost
	# badge on the right — "[R] Strike" rendered as "] Strike" with the glyph
	# sitting on the key.
	label.offset_left = LABEL_LANE_LEFT * scale_factor
	label.offset_right = 0.0
	label.add_theme_font_size_override("font_size", int(15 * scale_factor))
	label.add_theme_color_override("font_color", Color(0.94, 0.94, 0.94))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	container.add_child(label)

	# Connect input events
	container.gui_input.connect(_on_action_button_input.bind(action_key))
	container.mouse_entered.connect(_on_action_button_hover.bind(action_key, true))
	container.mouse_exited.connect(_on_action_button_hover.bind(action_key, false))

	return {
		"container": container,
		"texture": texture_rect,
		"chip_style": chip_style,
		"icon": icon_rect,
		"label": label,
		"glyph": glyph_line,
		"base_label_offset": 0,
		"disabled": false
	}

func _apply_button_projection(action_key: String, action_info: Dictionary) -> void:
	if not action_buttons.has(action_key):
		return

	var btn_data = action_buttons[action_key]
	btn_data.icon.visible = false
	btn_data.base_label_offset = 0
	btn_data.label.offset_left = 0

	var label_text = str(action_info.get("label", "-"))
	var emoji = str(action_info.get("emoji", ""))
	var icon_path = str(action_info.get("icon", ""))
	# Producer-computed consequence annotation (IconInjectionSubmenu's
	# "+2 new atoms · gap 0.61→0.54 ▼" etc.) — this is the only place it's
	# ever rendered; the projection carries it through but no widget read it.
	# Chips are verbs. Hint/surprisal essays belong on inspect and Guide —
	# the first moment after Act 0 used to dump "Cash out — pull the realized
	# reward off a collapsed…" over the Q chip while the Wheel was the ask.
	var hint_suffix := ""
	var is_disabled = bool(action_info.get("disabled", false))
	var is_available = bool(action_info.get("available", false))
	var has_icon = false
	if action_key == "F" and flatten_mode > 0:
		# F flattens out of the open surface; it is never the farm verb here.
		label_text = "Farm" if flatten_mode == 1 else "Back"
		emoji = "🌾" if flatten_mode == 1 else "↩"
		icon_path = ""
		is_disabled = false
		is_available = true
		action_info = {}

	if icon_path != "":
		if ResourceLoader.exists(icon_path):
			var icon_tex = load(icon_path)
			if icon_tex:
				btn_data.icon.texture = icon_tex
				btn_data.icon.visible = true
				has_icon = true

	if has_icon:
		btn_data.label.text = "[%s] %s%s" % [action_key, label_text, hint_suffix]
		# Same lane the chip was built with — this runtime path overrides the
		# construction-time offsets, so it has to read the same constants or the
		# source describes a layout the game never draws.
		btn_data.label.offset_left = LABEL_LANE_LEFT * scale_factor
		btn_data.base_label_offset = LABEL_LANE_LEFT * scale_factor
	else:
		var prefix = ("%s " % emoji) if emoji != "" else ""
		btn_data.label.text = "[%s] %s%s%s" % [action_key, prefix, label_text, hint_suffix]

	btn_data.disabled = is_disabled
	btn_data.available = is_available
	btn_data.container.mouse_default_cursor_shape = \
		Control.CURSOR_ARROW if is_disabled else Control.CURSOR_POINTING_HAND
	btn_data.would_fire = bool(action_info.get("would_fire", false))
	btn_data.texture.modulate = _resolve_button_color(btn_data)
	_apply_would_fire_border(btn_data)

	var has_glyph := _set_glyph_display(btn_data, action_info,
			str(current_projection.get("context", "")) == "frame")
	_adjust_label_for_cost(btn_data, has_glyph)


func _adjust_label_for_cost(btn_data: Dictionary, has_cost: bool) -> void:
	var base_offset = btn_data.get("base_label_offset", 0)
	if btn_data.has("label"):
		btn_data.label.offset_left = base_offset
		btn_data.label.offset_right = 0
		# The name takes the first line; the glyph line owns the strip under it.
		btn_data.label.offset_bottom = -(glyph_lane_height(btn_data) + GLYPH_BOTTOM_PAD * scale_factor) if has_cost else 0


func glyph_lane_height(btn_data: Dictionary) -> float:
	var line = btn_data.get("glyph", null)
	if line == null or not line.visible:
		return 0.0
	return line.get_combined_minimum_size().y


## The width the chip's glyph line needs (0 when it shows nothing).
func glyph_lane_width(btn_data: Dictionary) -> float:
	var line = btn_data.get("glyph", null)
	if line == null or not line.visible:
		return 0.0
	return line.get_combined_minimum_size().x


## The glyph line of a chip: the operator and the cost, from the one cost the projection
## carries (the number the economy charges). Only a frame chip is a verb with an
## operator; a submenu or overlay chip shows its cost alone. Returns true when it shows.
func _set_glyph_display(btn_data: Dictionary, action_info: Dictionary, is_frame_chip: bool) -> bool:
	var line = btn_data.get("glyph", null)
	if line == null:
		return false
	var cost = action_info.get("cost", {})
	if not (cost is Dictionary):
		cost = {}
	var action := str(action_info.get("action", "")) if is_frame_chip else ""
	var poles = action_info.get("poles", [])
	var bank = action_info.get("bank", {})
	var tokens := glyph_tokens(action, poles if poles is Array else [], cost,
			bank if bank is Dictionary else {})
	btn_data["glyph_text"] = _tokens_text(tokens)
	line.modulate.a = 1.0
	if tokens.is_empty():
		line.visible = false
		line.set_tokens([])
		return false
	line.set_tokens(tokens)
	line.visible = true
	line.modulate.a = UNAVAILABLE_GLYPH_ALPHA 			if (is_frame_chip and VerbGlyph.is_unavailable(action, poles if poles is Array else [])) else 1.0
	var w := glyph_lane_width(btn_data)
	line.offset_left = -w * 0.5
	line.offset_right = w * 0.5
	line.offset_bottom = -GLYPH_BOTTOM_PAD * scale_factor
	line.offset_top = -(GLYPH_BOTTOM_PAD * scale_factor + line.get_combined_minimum_size().y)
	return true


func _tokens_text(tokens: Array) -> String:
	var out := ""
	for t in tokens:
		out += GlyphLine.token_text(t)
	return out


## The tokens of one chip: the operator (when the verb is one), two spaces, then the cost as a
## "-" and its counts. VerbGlyph.chip_line is the string they stand for, less the "-" mark that
## says the counts are spent (a bare count would read as a reward).
func glyph_tokens(action: String, poles: Array, cost: Dictionary, bank: Dictionary = {}) -> Array:
	var tokens: Array = GlyphLine.tokens_from_text(VerbGlyph.operator_text(action, poles, bank))
	var counts := VerbGlyph.cost_text(cost, LindbladHandler.DRAIN_GEAR_EMOJI)
	if counts != "":
		if not tokens.is_empty():
			tokens.append({"kind": GlyphLine.KIND_TEXT, "text": "  "})
		tokens.append({"kind": GlyphLine.KIND_TEXT, "text": "-"})
		tokens.append_array(GlyphLine.tokens_from_text(counts))
	return tokens


func _process(delta: float) -> void:
	if not _chip_down:
		set_process(false)
		return
	if Engine.get_process_frames() != _chip_press_frame:
		_chip_held_time += delta


func _on_action_button_input(event: InputEvent, action_key: String) -> void:
	var btn_data = action_buttons.get(action_key)
	if not btn_data:
		return
	if btn_data.disabled:
		# A disabled chip is still a key the player pressed. On the farm (hat
		# verbs or an open picker) its click goes to the SAME dispatch as the
		# key, and that authority says why: the 🔒 redirect naming the locked
		# verb, the resolver's "✗ reason", the picker's own note (#241 — the
		# click used to speak a generic "🔒 not yet" or nothing at all while
		# the key named the reason). No press flash: nothing fires. An
		# overlay's unbound chip stays silent; falling through there would act
		# on the farm behind the menu.
		if ClickWire.is_release(event) \
				and str(current_projection.get("context", "")) != "overlay":
			action_pressed.emit(action_key, event is InputEventMouseButton and event.shift_pressed, false)
		if ClickWire.is_press(event) or ClickWire.is_release(event):
			get_viewport().set_input_as_handled()
		return

	var is_press := ClickWire.is_press(event)
	if is_press or ClickWire.is_release(event):
		if is_press:
			btn_data.texture.modulate = pressed_color
			_chip_down = true
			_chip_held_time = 0.0
			_chip_press_frame = Engine.get_process_frames()
			set_process(true)
		else:
			_update_single_button_color(action_key)
			# Forward the mouse modifier through the same dispatch as keyboard input;
			# a chip kept down for the pointer's hold time is a hold.
			var held: bool = _chip_down and _chip_held_time >= PlotTile.LONG_PRESS_TIME
			_chip_down = false
			_chip_held_time = 0.0
			action_pressed.emit(action_key, event is InputEventMouseButton and event.shift_pressed, held)
		get_viewport().set_input_as_handled()


func _on_action_button_hover(action_key: String, is_hovering: bool) -> void:
	# Handle mouse hover on action button.
	var btn_data = action_buttons.get(action_key)
	if not btn_data or btn_data.disabled:
		return

	if is_hovering:
		# Brighten slightly on hover (unless already showing enabled color)
		var current_mod = btn_data.texture.modulate
		if current_mod != enabled_color:
			btn_data.texture.modulate = hover_color
	else:
		# Restore appropriate color
		_update_single_button_color(action_key)


func _update_single_button_color(action_key: String) -> void:
	# Update a single button's color based on its current state.
	var btn_data = action_buttons.get(action_key)
	if not btn_data:
		return

	if btn_data.disabled:
		btn_data.texture.modulate = disabled_color
	elif btn_data.get("available", false):
		btn_data.texture.modulate = enabled_color
	else:
		btn_data.texture.modulate = button_color
	_apply_would_fire_border(btn_data)


func _resolve_button_color(btn_data: Dictionary) -> Color:
	if btn_data.get("disabled", false):
		return disabled_color
	if btn_data.get("destructive", false):
		return destructive_color  # amber — even when available, warns before QF confirm
	if btn_data.get("available", false):
		return enabled_color
	return button_color


## See would_fire_border_color's doc comment: the border, not the modulate tint, is what
## actually reads as "this chip is what a click fires right now" against the chip's own
## near-black background.
func _apply_would_fire_border(btn_data: Dictionary) -> void:
	var style: StyleBoxFlat = btn_data.get("chip_style")
	if style == null:
		return
	var fires := bool(btn_data.get("would_fire", false)) and not bool(btn_data.get("disabled", false))
	style.set_border_width_all(WOULD_FIRE_BORDER_WIDTH if fires else 0)
