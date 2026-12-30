class_name MenuSelectionRow
extends "res://UI/Widgets/SelectionButtonRow.gd"

## MenuSelectionRow — the bottom row's page controls, in the same SelectionButtonRow chrome
## as the other action bar rows: Farm, ‹, ›, System. The arrows step the worn hat's pages
## (the comma and period keys); each is captioned with the page it would land on.


## Button id → {menu entry} or {"step": -1 | 1}.
var _entry_by_id: Dictionary = {}

var overlay_manager: Node = null
var _rebuild_queued := false


func _ready() -> void:
	compact = true  # emoji chips; a small caption box under each names it
	alignment = BoxContainer.ALIGNMENT_END
	super._ready()
	_rebuild_buttons()

	if not button_selected.is_connected(_on_button_selected):
		button_selected.connect(_on_button_selected)


func set_overlay_manager(mgr: Node) -> void:
	overlay_manager = mgr
	if overlay_manager and overlay_manager.has_signal("overlay_changed"):
		overlay_manager.overlay_changed.connect(_on_overlay_changed)
	if overlay_manager and overlay_manager.has_signal("page_changed"):
		overlay_manager.page_changed.connect(_queue_rebuild)
	_queue_rebuild()


func _on_overlay_changed(_overlay_name: String, _is_open: bool) -> void:
	_queue_rebuild()


## Coalesced, and after the page has settled on its frame.
func _queue_rebuild() -> void:
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild_now.call_deferred()


func _rebuild_now() -> void:
	_rebuild_queued = false
	_rebuild_buttons()


const UIProgression = preload("res://UI/Core/UIProgression.gd")


## Captions and visibility follow story progress.
func refresh_progression() -> void:
	_rebuild_buttons()


func _rebuild_buttons() -> void:
	_entry_by_id.clear()
	var specs: Array[Dictionary] = []

	_add_menu_chip(specs, "play")
	for direction in [-1, 1]:
		var id := specs.size()
		var caption := _step_caption(direction)
		_entry_by_id[id] = {"step": direction}
		specs.append({"id": id, "text": "‹" if direction < 0 else "›", "enabled": true,
				"tooltip": "%s [%s]" % [caption,
						MenuRegistry.STEP_PREV_KEY if direction < 0 else MenuRegistry.STEP_NEXT_KEY],
				"caption": caption})
	_add_menu_chip(specs, "system")

	build_buttons(specs)
	for i in range(buttons.size()):
		if _entry_by_id[i].has("step"):
			var chip: Control = buttons[i].container
			var hit: float = OverlayChrome.touch_hit(self) if is_inside_tree() else 44.0
			chip.custom_minimum_size = chip.custom_minimum_size.max(Vector2(hit, hit))
			buttons[i].label.add_theme_font_size_override("font_size", 24)
	var open := ""
	if overlay_manager != null and overlay_manager.has_method("get_active_overlay"):
		open = _registry_name(overlay_manager.get_active_overlay())
	for id in _entry_by_id:
		if str(_entry_by_id[id].get("overlay_name", "")) == open and open != "":
			set_selected(id)


func _registry_name(overlay) -> String:
	if overlay == null or not ("overlays" in overlay_manager):
		return ""
	var reg = overlay_manager.overlays.find_key(overlay)
	return "" if reg == null else str(reg)


func _add_menu_chip(specs: Array[Dictionary], menu_id: String) -> void:
	for entry in MenuRegistry.TOP_LEVEL_MENUS:
		if str(entry.get("id", "")) != menu_id or not UIProgression.is_menu_visible(menu_id):
			continue
		var id := specs.size()
		var display := str(entry.get("display_name", ""))
		var key := str(entry.get("key_label", ""))
		specs.append({"id": id, "text": str(entry.get("button_emoji", "")), "enabled": true,
				"tooltip": display if key == "" else "%s [%s]" % [display, key],
				"caption": str(entry.get("caption", display))})
		_entry_by_id[id] = entry


## The page an arrow would land on, with what is waiting on it.
func _step_caption(direction: int) -> String:
	var fallback := "Prev" if direction < 0 else "Next"
	if overlay_manager == null or not overlay_manager.has_method("page_beside") \
			or overlay_manager.page_id() == "":
		return fallback
	var page: String = overlay_manager.page_beside(direction)
	if page == MenuRegistry.FARM:
		return "Farm"
	var badge: String = overlay_manager.page_badge(page)
	var label := MenuRegistry.page_label(page)
	return label if badge == "" else "%s %s" % [label, badge]


## The visible glyph node a key names: the step keys are the arrows, the system menu's key
## its chip. The Label, not the icon TextureRect (these specs set only "text"). null for any
## other key. Used by ObjectiveSpotlight to pulse "press me next".
func get_button_pulse_target(key_label: String) -> Control:
	for btn_id in _entry_by_id:
		var entry: Dictionary = _entry_by_id[btn_id]
		var key := str(entry.get("key_label", ""))
		if entry.has("step"):
			key = MenuRegistry.STEP_NEXT_KEY if int(entry.step) > 0 else MenuRegistry.STEP_PREV_KEY
		if key != "" and key == key_label:
			if btn_id < 0 or btn_id >= buttons.size():
				return null
			return buttons[btn_id].get("label", null)
	return null


func _on_button_selected(button_id: int) -> void:
	if not overlay_manager or not _entry_by_id.has(button_id):
		return
	var entry: Dictionary = _entry_by_id[button_id]
	if entry.has("step"):
		overlay_manager.step_page(int(entry.step))
		return
	# "play": close all registered overlays → FarmView becomes top.
	if str(entry.get("menu_group", "")) == "play":
		overlay_manager.close_all_overlays()
		return
	overlay_manager.toggle_overlay(str(entry.get("overlay_name", "")))
