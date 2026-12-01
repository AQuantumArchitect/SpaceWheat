extends Control
## Native cards for the renderer's existing travel destinations. This node receives
## their names and keys from the field and sends presses back to its normal dive path.

const Art = preload("res://UI/Core/DemosArt.gd")
const ARRIVAL_HEIGHT := 72.0
const CARD_MAX_HEIGHT := 66.0
const CARD_MIN_HEIGHT := 33.0
const GAP := 6.0
const INSET := 18.0
const INK := Color("#151c26")
const PAPER := Color("#f6f0e6")
const SPOTLIGHT := Color("#f4d794")

signal destination_pressed(biome_id: String)

var _arrival: Button
var _cards: Dictionary = {}
var _spotlight := ""
var _scrim: GradientTexture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()


func set_locations(active: String, destinations: Array) -> void:
	clear()
	_arrival = _make_card(active, "", "", true)
	_arrival.name = "CurrentBiome"
	for entry in destinations:
		var id := str(entry.name)
		var card := _make_card(id, str(entry.key), str(entry.get("glyph", "")))
		card.name = "Travel_" + id.validate_node_name()
		card.pressed.connect(func(): destination_pressed.emit(id))
		_cards[id] = card
	_apply_spotlight()


func clear() -> void:
	for node in get_children():
		remove_child(node)
		node.queue_free()
	_cards.clear()
	_arrival = null
	hide()


func layout_in_band(band: Vector2) -> void:
	var count := _cards.size()
	var available := band.y - band.x - ARRIVAL_HEIGHT - GAP * float(count + 2)
	var card_height := minf(CARD_MAX_HEIGHT, available / float(maxi(count, 1)))
	visible = is_instance_valid(_arrival) and size.x >= 540.0 and card_height >= CARD_MIN_HEIGHT
	if not visible:
		return
	var width := clampf(size.x * 0.18, 144.0, 220.0)
	var top := band.x + GAP
	_arrival.position = Vector2(INSET, top)
	_arrival.size = Vector2(clampf(size.x * 0.245, width, 302.0), ARRIVAL_HEIGHT)
	top += ARRIVAL_HEIGHT + GAP * 2.0
	for card in _cards.values():
		card.position = Vector2(INSET, top)
		card.size = Vector2(width, card_height)
		top += card_height + GAP


func target_rect(biome_id: String) -> Rect2:
	var card = _cards.get(biome_id)
	if not is_visible_in_tree() or not is_instance_valid(card):
		return Rect2()
	return card.get_rect()


func spotlight(biome_id: String) -> void:
	if _spotlight == biome_id:
		return
	_spotlight = biome_id
	_apply_spotlight()


func _apply_spotlight() -> void:
	for id in _cards:
		var card: Button = _cards[id]
		var color := SPOTLIGHT if id == _spotlight else Art.accent_for(id).darkened(0.28)
		card.add_theme_stylebox_override("normal", _frame(color, 2 if id == _spotlight else 1))


func _make_card(id: String, key: String, fallback_glyph: String, arrival: bool = false) -> Button:
	var card := Button.new()
	var title := Art.name_for(id)
	card.tooltip_text = title if arrival else "Visit %s" % title
	if not key.is_empty():
		card.tooltip_text += " [%s]" % key
	card.accessibility_name = card.tooltip_text
	card.focus_mode = Control.FOCUS_NONE if arrival else Control.FOCUS_ALL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE if arrival else Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_ARROW if arrival else Control.CURSOR_POINTING_HAND
	card.clip_contents = true
	var accent := Art.accent_for(id)
	card.add_theme_stylebox_override("normal", _frame(accent, 1))
	card.add_theme_stylebox_override("hover", _frame(accent.lightened(0.28), 2))
	card.add_theme_stylebox_override("pressed", _frame(accent.lightened(0.4), 2))
	var focus := _frame(PAPER, 2)
	focus.draw_center = false
	card.add_theme_stylebox_override("focus", focus)
	add_child(card)

	var texture := Art.texture_for(id)
	if texture:
		var image := TextureRect.new()
		image.texture = texture
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		image.modulate = Color(1.0, 1.0, 1.0, 0.94)
		card.add_child(image)
		image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		image.offset_left = 2.0
		image.offset_right = -2.0
		image.offset_top = 2.0
		image.offset_bottom = -2.0

		var shade := TextureRect.new()
		shade.texture = _shadow()
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.add_child(shade)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12.0
	row.offset_right = -12.0
	if not texture:
		var glyph := EmojiDisplay.new()
		glyph.emoji = Art.glyph_for(id, fallback_glyph)
		glyph.font_size = 18
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glyph.custom_minimum_size = Vector2(20.0, 20.0)
		glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(glyph)

	var name_label := Label.new()
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.text = title
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", 20 if arrival else 15)
	name_label.add_theme_color_override("font_color", PAPER)
	name_label.add_theme_color_override("font_outline_color", INK)
	name_label.add_theme_constant_override("outline_size", 5)
	row.add_child(name_label)
	if not key.is_empty():
		var shortcut := Label.new()
		shortcut.text = "[%s]" % key
		shortcut.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shortcut.add_theme_font_size_override("font_size", 14)
		shortcut.add_theme_color_override("font_color", PAPER)
		shortcut.add_theme_color_override("font_outline_color", INK)
		shortcut.add_theme_constant_override("outline_size", 5)
		row.add_child(shortcut)
	return card


func _frame(accent: Color, border: int) -> StyleBoxFlat:
	var frame := StyleBoxFlat.new()
	frame.bg_color = INK
	frame.border_color = accent
	frame.set_border_width_all(border)
	frame.set_corner_radius_all(5)
	return frame


func _shadow() -> GradientTexture2D:
	if _scrim != null:
		return _scrim
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.06, 0.08, 0.11, 0.87),
		Color(0.06, 0.08, 0.11, 0.58),
		Color(0.06, 0.08, 0.11, 0.10),
	])
	_scrim = GradientTexture2D.new()
	_scrim.gradient = gradient
	_scrim.width = 128
	_scrim.height = 2
	return _scrim
