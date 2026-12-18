class_name MenuSelectionRow
extends "res://UI/Widgets/SelectionButtonRow.gd"

## Farm entry to the hat pager. Keep the direct chips for the existing
## campaign guide, objective spotlight and touch shortcuts during migration.


## Button id → menu entry. Lets us look up the overlay name on selection.
var _entry_by_id: Dictionary = {}

var overlay_manager: Node = null


func _ready() -> void:
	compact = true  # emoji chips; a small caption box under each names the menu
	alignment = BoxContainer.ALIGNMENT_END
	super._ready()
	_rebuild_buttons()

	if not button_selected.is_connected(_on_button_selected):
		button_selected.connect(_on_button_selected)


func set_overlay_manager(mgr: Node) -> void:
	overlay_manager = mgr
	if overlay_manager and overlay_manager.has_signal("overlay_changed"):
		overlay_manager.overlay_changed.connect(_on_overlay_changed)


func _on_overlay_changed(overlay_name: String, is_open: bool) -> void:
	for btn_id in _entry_by_id:
		if str(_entry_by_id[btn_id].get("overlay_name", "")) == overlay_name:
			set_selected(btn_id if is_open else -1)
			return
	set_selected(-1)


const UIProgression = preload("res://UI/Core/UIProgression.gd")


## Re-derive menu visibility from story progress and rebuild the row.
func refresh_progression() -> void:
	_rebuild_buttons()


func _rebuild_buttons() -> void:
	_entry_by_id.clear()
	var specs: Array[Dictionary] = []
	var idx := 0

	# Emoji-only chips; the name + key live in the tooltip (Apple-minimal).
	# Keyless entries first (e.g. FarmView), then strict ZXCVBNM order, then the
	# bracket key ("[" Graph) that sits beside M for mouse / touch players.
	for entry in MenuRegistry.TOP_LEVEL_MENUS:
		if str(entry.get("key_label", "")) != "":
			continue
		if not UIProgression.is_menu_visible(str(entry.get("id", ""))):
			continue
		var emoji := str(entry.get("button_emoji", ""))
		var display := str(entry.get("display_name", ""))
		var caption := str(entry.get("caption", display))
		specs.append({"id": idx, "text": emoji if emoji != "" else display,
				"enabled": true, "tooltip": display, "caption": caption})
		_entry_by_id[idx] = entry
		idx += 1

	var key_order: Array = ["Z", "X", "C", "V", "B", "N", "M", "["]
	var by_key: Dictionary = {}
	for entry in MenuRegistry.TOP_LEVEL_MENUS:
		by_key[str(entry.get("key_label", ""))] = entry
	for key in key_order:
		if not by_key.has(key):
			continue
		var entry: Dictionary = by_key[key]
		if not UIProgression.is_menu_visible(str(entry.get("id", ""))):
			continue
		var emoji := str(entry.get("button_emoji", ""))
		var display := str(entry.get("display_name", ""))
		var caption := str(entry.get("caption", display))
		specs.append({"id": idx, "text": emoji if emoji != "" else key,
				"enabled": true, "tooltip": "%s [%s]" % [display, key],
				"caption": caption})
		_entry_by_id[idx] = entry
		idx += 1

	# Append so existing shortcut ids and ObjectiveSpotlight targets stay stable.
	for direction in [-1, 1]:
		var caption := "Prev" if direction < 0 else "Next"
		_entry_by_id[idx] = {"step": direction}
		specs.append({"id": idx, "text": "‹" if direction < 0 else "›",
				"tooltip": caption + " page", "caption": caption})
		idx += 1

	build_buttons(specs)
	for button in buttons:
		if _entry_by_id[button.id].has("step"):
			var chip: Control = button.container
			chip.custom_minimum_size = chip.custom_minimum_size.max(Vector2(44, 44))
			button.label.add_theme_font_size_override("font_size", 24)


## The visible glyph node for key_label (e.g. "X"/"C") — the Label, NOT the
## icon TextureRect: MenuSelectionRow's specs never set icon_path (only
## "text"), so icon_rect stays permanently hidden and the emoji is rendered
## through the label instead. null if that menu isn't currently visible
## (progressive disclosure) or the key is unrecognized. Used by
## ObjectiveSpotlight to pulse "press me next".
func get_button_pulse_target(key_label: String) -> Control:
	for btn_id in _entry_by_id:
		if str(_entry_by_id[btn_id].get("key_label", "")) == key_label:
			if btn_id < 0 or btn_id >= buttons.size():
				return null
			return buttons[btn_id].get("label", null)
	return null


func _on_button_selected(button_id: int) -> void:
	if not overlay_manager or not _entry_by_id.has(button_id):
		return
	var entry: Dictionary = _entry_by_id[button_id]
	if entry.has("step"):
		overlay_manager.step_menu_page(int(entry.step))
		return
	# "play" group: close all registered overlays → FarmView becomes top.
	if str(entry.get("menu_group", "")) == "play":
		if overlay_manager.has_method("close_all_overlays"):
			overlay_manager.close_all_overlays()
		return  # _on_overlay_changed fires for each closed overlay → clears selection
	var overlay_name := str(entry.get("overlay_name", ""))
	if overlay_name == "":
		return
	if overlay_manager.has_method("toggle_overlay"):
		overlay_manager.toggle_overlay(overlay_name)
	# Selection state is set reactively by _on_overlay_changed.
