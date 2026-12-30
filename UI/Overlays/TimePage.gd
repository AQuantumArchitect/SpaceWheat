class_name TimePage
extends "res://UI/Core/OverlayBase.gd"

## The Ace's time page: the story and strike marks as rows, newest first. It is a second
## view of the list the time bar draws (Farm.time_marks) and keeps no list of its own. The
## field, with its waterfall, shows behind it (the page table's `see_through`). A row whose
## moment the record does not hold is dark.
## G H J K L ; pick a row, A/D page, R puts the playhead on the row, F returns to now.

const GlyphLine = preload("res://UI/Widgets/GlyphLine.gd")

const PAGE_ROWS := 6
const EMPTY_LINE := "no marks yet"
const DARK_SIGN := "?"  # unmeasured, as the time bar says it
const DARK_ROW := Color(0.38, 0.40, 0.48)

var farm: Node = null
var _page: int = 0
var _cursor: int = 0   # index into the marks, newest first
var _seen: Array = []  # what the last render showed, to redraw when the record grows
var _rows_box: VBoxContainer = null
var _page_line: Label = null


func _init() -> void:
	overlay_name = "time"
	panel_title = "⏳ Time"
	reads_live_state = false  # it reads the record, so the past does not veil it


func _build_content(container: Control) -> void:
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 6)
	container.add_child(_rows_box)
	_page_line = Label.new()
	_page_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_line.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	container.add_child(_page_line)


func _on_activated() -> void:
	_page = 0
	_cursor = 0
	_render()


func _process(_delta: float) -> void:
	if is_active and _record_state() != _seen:
		_render()


func _record_state() -> Array:
	if farm == null or not is_instance_valid(farm):
		return []
	var marks: Array = farm.time_marks()
	var newest := float(marks.back().t) if not marks.is_empty() else -1.0
	var dark: Array = marks.map(is_dark)
	return [marks.size(), newest, farm.is_past(), dark]


## The marks, newest first.
func rows() -> Array:
	if farm == null or not is_instance_valid(farm):
		return []
	var out: Array = farm.time_marks().duplicate()
	out.reverse()
	return out


## A strike is its own measurement. A story mark is measured when the record of the graph
## on screen holds a reading at its moment.
func is_dark(mark: Dictionary) -> bool:
	if str(mark.get("kind", "")) == "strike":
		return false
	var history: FieldHistory = farm.time_history
	return history.rows_at(history.drawn_graph, float(mark.get("t", 0.0))).is_empty()


static func row_line(mark: Dictionary) -> String:
	var seconds := int(float(mark.get("t", 0.0)))
	return "%d:%02d  %s" % [seconds / 60, seconds % 60, str(mark.get("label", ""))]


func _render() -> void:
	if _rows_box == null:
		return
	_seen = _record_state()
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	var marks := rows()
	_cursor = clampi(_cursor, 0, maxi(marks.size() - 1, 0))
	var pages := maxi(1, ceili(marks.size() / float(PAGE_ROWS)))
	_page = clampi(_page, 0, pages - 1)
	var first := _page * PAGE_ROWS
	for i in range(first, mini(first + PAGE_ROWS, marks.size())):
		var line := GlyphLine.new()
		var dark := is_dark(marks[i])
		line.set_line("%s %s%s" % ["▸" if i == _cursor else " ", row_line(marks[i]),
				"  " + DARK_SIGN if dark else ""])
		if dark:
			line.modulate = DARK_ROW
		else:
			line.modulate = Color.WHITE if i == _cursor else Color(0.7, 0.75, 0.82)
		ClickWire.attach(line, _select.bind(i))
		_rows_box.add_child(line)
	if marks.is_empty():
		var none := GlyphLine.new()
		none.set_line(EMPTY_LINE)
		_rows_box.add_child(none)
	_page_line.text = "page %d/%d · A/D" % [_page + 1, pages] if pages > 1 else ""
	_declare_actions(marks)


func _declare_actions(marks: Array) -> void:
	var past := farm != null and is_instance_valid(farm) and bool(farm.is_past())
	set_action_info("Q", {"label": "—"})
	set_action_info("E", {"label": "—"})
	set_action_info("R", {"label": "—"} if marks.is_empty()
			else {"label": "Go there", "emoji": "⏳", "hint": "Put the playhead on this mark"})
	set_action_info("F", {"label": "Now", "emoji": "▶", "hint": "Return to the present"} if past
			else {"label": "—"})
	action_labels_changed.emit()


func _select(index: int) -> void:
	_cursor = index
	_render()


func _on_unhandled_key(keycode: int, _event: InputEvent) -> bool:
	var marks := rows()
	if keycode == KEY_A or keycode == KEY_D:
		var pages := maxi(1, ceili(marks.size() / float(PAGE_ROWS)))
		_page = posmod(_page + (1 if keycode == KEY_D else -1), pages)
		_cursor = _page * PAGE_ROWS
		_render()
		return true
	var slot := InputBindingRegistry.plot_index_for_keycode(keycode, PAGE_ROWS)
	if slot >= 0:
		if _page * PAGE_ROWS + slot < marks.size():
			_select(_page * PAGE_ROWS + slot)
		return true
	return false


func _on_action_r() -> void:
	var marks := rows()
	if _cursor < marks.size():
		farm.transport_seek(float(marks[_cursor].t))
		_render()


func _on_action_f() -> void:
	farm.transport_now()
	_render()
