extends VBoxContainer

## GlyphPage — a scope header line and up to six GlyphLines per page, with paging, a
## selected row, and signals when a row or a token is activated. Every menu that lists
## things shows them through this (docs/GLYPH_LANGUAGE.md §12 to §16).
##
## Sections: `{scope: String, lines: Array}`; a line is a sentence String
## (GlyphLine.tokens_from_text splits it) or a token Array (GlyphLine's token form, so a
## token can carry an `activate` Callable). Each section is paged on its own, in the
## order given, so a page always shows ONE scope header and at most six lines. Six is
## the ring of keys a hand has (QuestBoard's MAX_VISIBLE_ITEMS).
##
## Rows are numbered across the whole page set (0 .. row_count()-1), the way QuestBoard
## keeps `_selected_index` absolute while the page decides which slice is on screen.
##
## Optional, for a menu whose rows have keys and states (QuestBoard's deals page):
##   set_row_keys(["G","H",...])   a `[G]` chip in front of each visible slot, in order
##   section["marks"]              one String per line: "lit" (held, drawn warm), "locked"
##                                 (a frozen quote, drawn cool) or "" (a plain offer)

signal row_activated(row: int)
signal token_activated(row: int, token: int)
signal selection_changed(row: int)
signal page_changed(page: int)

const GlyphLineScript := preload("res://UI/Widgets/GlyphLine.gd")
const MAX_VISIBLE_ITEMS := 6
const COLOR_SELECTED := Color(1.0, 0.9, 0.3, 0.16)
const COLOR_SELECTED_EDGE := Color(1.0, 0.9, 0.3, 0.7)
const COLOR_LIT := Color(0.45, 0.95, 0.55, 0.10)
const COLOR_LOCKED := Color(0.45, 0.8, 1.0, 0.12)
const COLOR_KEY := Color(0.95, 0.85, 0.45)

var _sections: Array = []     # [{scope, lines: Array}]
var _pages: Array = []        # [{section, first, count}] over _rows
var _rows: Array = []         # flat [{section, line}] in section order
var _page := 0
var _selected := 0            # absolute row index
var _header: Control = null
var _line_nodes: Array = []   # the GlyphLine of each visible slot
var _row_boxes: Array = []    # what the page lays out per slot: the line, or [key chip][line]
var _row_keys: Array = []
var _footer: Label = null


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_constant_override("separation", 4)
	_header = GlyphLineScript.new()
	_header.name = "Scope"
	add_child(_header)
	_footer = Label.new()
	_footer.name = "Footer"
	_footer.add_theme_color_override("font_color", Color(0.5, 0.6, 0.7))
	add_child(_footer)
	sort_children.connect(queue_redraw)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


# --- content ---------------------------------------------------------------------

## sections: [{scope: String, lines: Array[String or token Array]}]
func set_sections(sections: Array) -> void:
	_sections = sections.duplicate()
	_rows.clear()
	_pages.clear()
	for si in range(_sections.size()):
		var lines: Array = _sections[si].get("lines", [])
		var first := _rows.size()
		for li in range(lines.size()):
			_rows.append({"section": si, "line": lines[li]})
		var i := 0
		while i < lines.size():
			_pages.append({"section": si, "first": first + i, "count": mini(MAX_VISIBLE_ITEMS, lines.size() - i)})
			i += MAX_VISIBLE_ITEMS
	_page = clampi(_page, 0, page_count() - 1)
	_selected = clampi(_selected, 0, maxi(_rows.size() - 1, 0))
	_page = _page_of_row(_selected) if not _rows.is_empty() else 0
	_rebuild()


func row_count() -> int:
	return _rows.size()


## Key chips for the visible slots, in order (`["G", "H", ...]`); [] for none.
func set_row_keys(keys: Array) -> void:
	_row_keys = keys.duplicate()
	_rebuild()


## First absolute row on the page being shown, and how many rows it holds.
func page_first_row() -> int:
	return int(_pages[_page]["first"]) if not _pages.is_empty() else 0


func page_row_count() -> int:
	return int(_pages[_page]["count"]) if not _pages.is_empty() else 0


## The mark of a row ("lit", "locked" or "").
func row_mark(row: int) -> String:
	if row < 0 or row >= _rows.size():
		return ""
	var sec: Dictionary = _sections[int(_rows[row]["section"])]
	var marks = sec.get("marks", [])
	var first := 0
	for r in range(row + 1):
		if int(_rows[r]["section"]) == int(_rows[row]["section"]):
			first = r
			break
	var i := row - first
	return str(marks[i]) if marks is Array and i < (marks as Array).size() else ""


## Every line's sentence across all pages, each with its section's scope in front
## (`scope  clauses`), so each entry is a whole sentence of the language. A section
## with no scope contributes its lines as they are.
func all_text() -> Array[String]:
	var out: Array[String] = []
	for r in _rows:
		var scope := str(_sections[int(r["section"])].get("scope", ""))
		var line := _line_text(r["line"])
		out.append(line if scope == "" else (line if line.begins_with(scope) else scope + "  " + line))
	return out


## The line text of row `row` as GlyphLine.text() would say it (no scope prefix).
func row_text(row: int) -> String:
	if row < 0 or row >= _rows.size():
		return ""
	return _line_text(_rows[row]["line"])


static func _line_text(line) -> String:
	if line is String:
		return line
	var out := ""
	for t in line:
		out += GlyphLineScript.token_text(t)
	return out


# --- paging (QuestBoard's pattern: six rows, an absolute cursor, a clamped page) ------

func page_count() -> int:
	return maxi(1, _pages.size())


func page() -> int:
	return _page


func selected_row() -> int:
	return _selected


func visible_line(slot: int) -> Control:
	return _line_nodes[slot] if slot >= 0 and slot < _line_nodes.size() else null


func header_text() -> String:
	return _header.text()


## The page a row is on, and the first row of a page (a page is one section's slice).
func page_of(row: int) -> int:
	return _page_of_row(row)


func first_row_of_page(p: int) -> int:
	return int(_pages[clampi(p, 0, _pages.size() - 1)]["first"]) if not _pages.is_empty() else 0


func _page_of_row(row: int) -> int:
	for pi in range(_pages.size()):
		var pg: Dictionary = _pages[pi]
		if row >= int(pg["first"]) and row < int(pg["first"]) + int(pg["count"]):
			return pi
	return 0


## Step the page by ±1 and drag the cursor onto the new page, so the selected row is
## always one the player can see.
func step_page(delta: int) -> void:
	if _pages.is_empty():
		return
	var target := clampi(_page + delta, 0, page_count() - 1)
	if target == _page:
		return
	_page = target
	_selected = int(_pages[_page]["first"])
	_rebuild()
	page_changed.emit(_page)
	selection_changed.emit(_selected)


func select_row(row: int) -> void:
	if _rows.is_empty():
		return
	var r := clampi(row, 0, _rows.size() - 1)
	var new_page := _page_of_row(r)
	var moved_page := new_page != _page
	_selected = r
	_page = new_page
	if moved_page:
		_rebuild()
		page_changed.emit(_page)
	else:
		queue_redraw()
	selection_changed.emit(_selected)


func move_selection(delta: int) -> void:
	select_row(_selected + delta)


func activate_selected() -> void:
	if _rows.is_empty():
		return
	row_activated.emit(_selected)


# --- building the visible page ----------------------------------------------------

func _rebuild() -> void:
	for n in _row_boxes:
		if is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	_row_boxes.clear()
	_line_nodes.clear()
	if _pages.is_empty():
		_header.set_tokens([])
		_footer.text = ""
		queue_redraw()
		return
	var pg: Dictionary = _pages[_page]
	var section: Dictionary = _sections[int(pg["section"])]
	_header.set_tokens(GlyphLineScript.tokens_from_text(str(section.get("scope", ""))))
	for slot in range(int(pg["count"])):
		var row := int(pg["first"]) + slot
		var line = _rows[row]["line"]
		var node = GlyphLineScript.new()
		node.name = "Row%d" % slot
		node.set_tokens(GlyphLineScript.tokens_from_text(line) if line is String else line)
		node.token_activated.connect(func(ti: int) -> void:
			select_row(row)
			token_activated.emit(row, ti)
		)
		var box: Control = node
		if slot < _row_keys.size():
			var hb := HBoxContainer.new()
			hb.name = "RowBox%d" % slot
			hb.add_theme_constant_override("separation", 6)
			var chip := Label.new()
			chip.name = "Key%d" % slot
			chip.text = "[%s]" % str(_row_keys[slot])
			chip.add_theme_color_override("font_color", COLOR_KEY)
			chip.custom_minimum_size = Vector2(28, 0)
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hb.add_child(chip)
			hb.add_child(node)
			box = hb
		add_child(box)
		move_child(box, 1 + slot)   # after the header, before the footer
		_row_boxes.append(box)
		_line_nodes.append(node)
	_footer.text = "page %d/%d" % [_page + 1, page_count()] if page_count() > 1 else ""
	queue_redraw()


func _draw() -> void:
	if _pages.is_empty():
		return
	var first := int(_pages[_page]["first"])
	for s in range(_row_boxes.size()):
		var mark := row_mark(first + s)
		if mark == "":
			continue
		var b: Control = _row_boxes[s]
		draw_rect(Rect2(b.position, b.size).grow(2.0), COLOR_LIT if mark == "lit" else COLOR_LOCKED, true)
	var slot := _selected - first
	if slot < 0 or slot >= _row_boxes.size():
		return
	var node: Control = _row_boxes[slot]
	var rect := Rect2(node.position, node.size).grow(2.0)
	draw_rect(rect, COLOR_SELECTED, true)
	draw_rect(rect, COLOR_SELECTED_EDGE if has_focus() else COLOR_SELECTED.lightened(0.4), false, 1.0)


# --- input -------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if ClickWire.is_release(event):
			var pos: Vector2 = event.position
			for slot in range(_row_boxes.size()):
				var node: Control = _row_boxes[slot]
				if Rect2(node.position, node.size).has_point(pos):
					grab_focus()
					select_row(int(_pages[_page]["first"]) + slot)
					row_activated.emit(_selected)
					accept_event()
					return
		return
	if event.is_action_pressed("ui_down"):
		move_selection(1)
		accept_event()
	elif event.is_action_pressed("ui_up"):
		move_selection(-1)
		accept_event()
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("ui_page_down"):
		step_page(1)
		accept_event()
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_page_up"):
		step_page(-1)
		accept_event()
	elif event.is_action_pressed("ui_accept"):
		activate_selected()
		accept_event()
