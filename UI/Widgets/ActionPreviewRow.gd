class_name ActionPreviewRow
extends HBoxContainer

## Physical keyboard layout UI - Middle row with the Q/E/R/F action quartet
## Displays what each primary action chip will do based on selected tool or overlay
## Buttons use BtnBtmMidl.svg (identical styling to 1234 tool buttons)
## Uses BtnBtmMidl.svg from Assets/UI/Chrome for sci-fi aesthetic

const LindbladHandler = preload("res://Core/Instrumentation/Handlers/LindbladHandler.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")

const ACTION_KEYS = InputBindingRegistry.ACTION_KEYS

# Action buttons - now stores container references with .texture and .label children
var action_buttons: Dictionary = {}  # "Q", "E", "R", "F" -> {container, texture, label, disabled}
var current_tool: int = 3
var current_submenu: String = ""
var current_projection: Dictionary = {}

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
signal action_pressed(action_key: String, shift: bool)


## Chip lanes (tidy pass 2026-08-25). A QERF chip is three things side by
## side — verb glyph, label, cost badge — and every one of them used to be
## anchored across the WHOLE chip, so they drew on top of each other: the icon
## covered the "[R]", and the 40px cost glyph overflowed a 24px-tall badge lane
## and hung below the dock's own casing. One lane each, and the label takes
## what is left between them.
const ICON_LANE_LEFT := 8.0
const ICON_LANE_RIGHT := 36.0
const ICON_LANE_PAD := 6.0
const COST_LANE_WIDTH := 74.0
const COST_GLYPH_PX := 26.0
## Where the label starts once a verb glyph is showing — clear of the icon lane.
const LABEL_LANE_LEFT := ICON_LANE_RIGHT + 8.0


func _ready():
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
		actions[key] = {"label": btn.label.text, "disabled": btn.disabled}
	return {"current_tool": current_tool, "submenu": current_submenu, "actions": actions}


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
	var chip_h = 42 * scale_factor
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

	# Container for action costs (left side, glyph + amount)
	var cost_container = HBoxContainer.new()
	cost_container.name = "CostContainer"
	cost_container.layout_mode = 1  # Anchors-based positioning
	cost_container.size_flags_horizontal = Control.SIZE_SHRINK_END
	cost_container.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cost_container.custom_minimum_size = Vector2(COST_LANE_WIDTH * scale_factor, 24 * scale_factor)
	cost_container.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	cost_container.offset_left = -(COST_LANE_WIDTH + 6.0) * scale_factor
	cost_container.offset_right = -6 * scale_factor
	cost_container.offset_top = ICON_LANE_PAD * scale_factor
	cost_container.offset_bottom = -ICON_LANE_PAD * scale_factor
	cost_container.add_theme_constant_override("separation", int(2 * scale_factor))
	cost_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_container.visible = false
	cost_container.z_index = 5
	cost_container.z_as_relative = true
	container.add_child(cost_container)

	# Label for button text (centered over texture)
	var label = Label.new()
	label.name = "ButtonLabel"
	label.text = "[%s]" % InputBindingRegistry.key_label("action_" + action_key.to_lower())
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	# BETWEEN the two lanes, not across the whole chip. A full-rect centred
	# label drew its text straight under the verb icon on the left and the cost
	# badge on the right — "[R] Strike" rendered as "] Strike" with the glyph
	# sitting on the key.
	label.offset_left = LABEL_LANE_LEFT * scale_factor
	label.offset_right = -(COST_LANE_WIDTH + 16.0) * scale_factor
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
		"cost_container": cost_container,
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

	var key_text := InputBindingRegistry.key_label("action_" + action_key.to_lower())
	var label_text = str(action_info.get("label", "-"))
	var emoji = str(action_info.get("emoji", ""))
	var icon_path = str(action_info.get("icon", ""))
	var shift_hint = str(action_info.get("shift_label", ""))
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
		shift_hint = ""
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
		btn_data.label.text = "[%s] %s%s%s" % [
				key_text, label_text, " (%s)" % shift_hint if shift_hint != "" else "", hint_suffix]
		# Same lane the chip was built with — this runtime path overrides the
		# construction-time offsets, so it has to read the same constants or the
		# source describes a layout the game never draws.
		btn_data.label.offset_left = LABEL_LANE_LEFT * scale_factor
		btn_data.base_label_offset = LABEL_LANE_LEFT * scale_factor
	else:
		var prefix = ("%s " % emoji) if emoji != "" else ""
		var suffix = " (%s)" % shift_hint if shift_hint != "" else ""
		btn_data.label.text = "[%s] %s%s%s%s" % [key_text, prefix, label_text, suffix, hint_suffix]

	btn_data.disabled = is_disabled
	btn_data.available = is_available
	btn_data.container.mouse_default_cursor_shape = \
		Control.CURSOR_ARROW if is_disabled else Control.CURSOR_POINTING_HAND
	btn_data.would_fire = bool(action_info.get("would_fire", false))
	btn_data.texture.modulate = _resolve_button_color(btn_data)
	_apply_would_fire_border(btn_data)

	var cost = action_info.get("cost", {})
	var has_cost = _set_cost_display(btn_data, cost if cost is Dictionary else {})
	_adjust_label_for_cost(btn_data, has_cost)


func _adjust_label_for_cost(btn_data: Dictionary, has_cost: bool,
		cost_width: int = int(COST_LANE_WIDTH + 16.0)) -> void:
	var base_offset = btn_data.get("base_label_offset", 0)
	if btn_data.has("label"):
		btn_data.label.offset_left = base_offset
		if has_cost:
			btn_data.label.offset_right = -cost_width * scale_factor
		else:
			btn_data.label.offset_right = 0

func _set_cost_display(btn_data: Dictionary, cost: Dictionary) -> bool:
	if not btn_data.has("cost_container"):
		return false

	var container: HBoxContainer = btn_data.cost_container
	for child in container.get_children():
		child.queue_free()

	if cost.is_empty():
		container.visible = false
		return false

	_build_cost_entries(container, cost)
	container.visible = true
	return true

func _build_cost_entries(container: HBoxContainer, cost: Dictionary) -> void:
	var keys = cost.keys()
	keys.sort()
	if keys.has(LindbladHandler.DRAIN_GEAR_EMOJI):
		keys.erase(LindbladHandler.DRAIN_GEAR_EMOJI)
		keys.append(LindbladHandler.DRAIN_GEAR_EMOJI)

	for emoji in keys:
		var amount = cost[emoji]
		if amount == 0:
			continue
		var entry = HBoxContainer.new()
		entry.add_theme_constant_override("separation", int(2 * scale_factor))
		entry.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var amount_label = Label.new()
		# Costs are integer resources; a float payload (e.g. {🌱: 5.0} from the
		# icon-injection submenu) must not render as "5.0" on the badge (#266).
		# Signed: a bare "1🍼" read ambiguous (cost or reward?) — "−1🍼" is honest,
		# what the wallet actually loses (d1-03, literalist care pass).
		var amount_f := float(amount)
		var amount_str := str(int(round(amount_f))) if is_equal_approx(amount_f, round(amount_f)) else String.num(amount_f, 1)
		amount_label.text = "−%s" % amount_str
		amount_label.add_theme_font_size_override("font_size", int(15 * scale_factor))
		amount_label.add_theme_color_override("font_color", Color(0.95, 0.9, 0.7))
		amount_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		amount_label.add_theme_constant_override("shadow_offset_x", 1)
		amount_label.add_theme_constant_override("shadow_offset_y", 1)
		amount_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		entry.add_child(amount_label)

		var display = EmojiDisplay.new()
		display.emoji = emoji
		display.font_size = int(16 * scale_factor)
		display.custom_minimum_size = Vector2(COST_GLYPH_PX * scale_factor, COST_GLYPH_PX * scale_factor)
		display.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		display.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		display.mouse_filter = Control.MOUSE_FILTER_IGNORE
		entry.add_child(display)

		container.add_child(entry)

func _on_action_button_input(event: InputEvent, action_key: String) -> void:
	var btn_data = action_buttons.get(action_key)
	if not btn_data:
		return
	if btn_data.disabled:
		# A locked-hat chip click used to be a total no-op: zero toast, zero
		# press flash, indistinguishable from a click that never landed
		# (mouse-only campaign wave 4, lost-lamb). The progressive-disclosure
		# lock is the one disabled-reason a chip's own text names (a "🔒"
		# glyph _build_frame_actions mixes into the label) -- other disabled
		# reasons (submenu unavailability, an overlay's own non-binding) get
		# no lock glyph and stay silent here, unchanged, since a "not yet
		# unlocked" toast would misdescribe them. Read-only, no dispatch, so
		# it's safe regardless of context.
		var label_node: Label = btn_data.get("label")
		if ClickWire.is_release(event) \
				and label_node != null and label_node.text.contains("🔒"):
			UIProgression.redirect_locked()
		return

	var is_press := ClickWire.is_press(event)
	if is_press or ClickWire.is_release(event):
		if is_press:
			btn_data.texture.modulate = pressed_color
		else:
			_update_single_button_color(action_key)
			# Mirror the keyboard path's event.is_shift_pressed() (QII._on_unhandled_key):
			# a mouse click carries the SAME live modifier state, but nothing ever read
			# it here -- every chip dispatch hardcoded shift=false, so Shift+F's "Reap
			# Season" (the chip's own tooltip names it) had no mouse path at all, a real
			# ceiling since tutorial step 2 requires exactly one reap gate. Mouse-only
			# campaign wave 5, earnest.
			action_pressed.emit(action_key, event is InputEventMouseButton and event.shift_pressed)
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
