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
## Packed mode (`packed = true`): the six rows of a page are the next six rows of the whole
## list, whatever sections they fall in, so row r is always on page r / 6 and a key chord
## ("page twice, then the third row") can be worked out from the index alone. Each section
## that has a row on the page draws its own header line above its rows (a header is not a
## row: it takes no key and cannot be selected). A section is
## `{header: String, note: String, indent: int, lines: Array, dim: Array}`: `header` is a scope
## string, `note` a plain run after it (`1/3`), `indent` a count of `›` before it (a nested
## arc), `dim[i]` true draws line i faded (offered, not held). Each line then carries its own
## scope, and `all_text()` does not prefix one.

signal row_activated(row: int)
signal token_activated(row: int, token: int)
signal selection_changed(row: int)
signal page_changed(page: int)

const GlyphLineScript := preload("res://UI/Widgets/GlyphLine.gd")
const MAX_VISIBLE_ITEMS := 6
const COLOR_SELECTED := Color(1.0, 0.9, 0.3, 0.16)
const COLOR_SELECTED_EDGE := Color(1.0, 0.9, 0.3, 0.7)

var _sections: Array = []     # [{scope, lines: Array}]
var _pages: Array = []        # [{section, first, count}] over _rows
var _rows: Array = []         # flat [{section, line}] in section order
var _page := 0
var _selected := 0            # absolute row index
var _header: Control = null
var _line_nodes: Array = []      # the GlyphLine of each visible row
var _row_ctrls: Array = []       # what is added to the page for each visible row (a row box in packed mode)
var _section_nodes: Array = []   # packed mode: the header lines on this page
var _row_keys: Array = []        # packed mode: the key label of the nth row of a page ("G")
var _cursor_visible := true
var _footer: Label = null

## Packed mode, see the class comment. Set before set_sections.
var packed := false


## Packed mode: the key that picks the nth row of a page, drawn `[G]` left of the row.
func set_row_keys(keys: Array) -> void:
	_row_keys = keys.duplicate()


## Packed mode: the "page n/N" line is the owner's to draw (the Arc tab has a tappable pager).
func set_footer_visible(v: bool) -> void:
	_footer.visible = v


## Hide or show the selection highlight (a menu that has just acted shows no cursor).
func set_cursor_visible(v: bool) -> void:
	_cursor_visible = v
	queue_redraw()


## The absolute row at the top of the visible page, and how many rows it shows.
func first_row_of_page() -> int:
	return int(_pages[_page]["first"]) if not _pages.is_empty() else 0


func rows_on_page() -> int:
	return int(_pages[_page]["count"]) if not _pages.is_empty() else 0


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
	if packed:
		for si in range(_sections.size()):
			for li in range(_sections[si].get("lines", []).size()):
				_rows.append({"section": si, "line": _sections[si]["lines"][li], "index": li})
		var at := 0
		while at < _rows.size():
			_pages.append({"section": int(_rows[at]["section"]), "first": at, "count": mini(MAX_VISIBLE_ITEMS, _rows.size() - at)})
			at += MAX_VISIBLE_ITEMS
		_page = clampi(_page, 0, page_count() - 1)
		_selected = clampi(_selected, 0, maxi(_rows.size() - 1, 0))
		_page = _page_of_row(_selected) if not _rows.is_empty() else 0
		_rebuild()
		return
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


## Every line's sentence across all pages, each with its section's scope in front
## (`scope  clauses`), so each entry is a whole sentence of the language. A section
## with no scope contributes its lines as they are.
func all_text() -> Array[String]:
	var out: Array[String] = []
	for r in _rows:
		var scope := "" if packed else str(_sections[int(r["section"])].get("scope", ""))
		var line := _line_text(r["line"])
		out.append(line if scope == "" else (line if line.begins_with(scope) else scope + "  " + line))
	return out


## Packed mode: is row `row` drawn faded (an offer, not yet held)?
func dim_of(row: int) -> bool:
	if row < 0 or row >= _rows.size():
		return false
	var dim: Array = _sections[int(_rows[row]["section"])].get("dim", [])
	var li := int(_rows[row].get("index", 0))
	return li < dim.size() and bool(dim[li])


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
	if packed:
		return _section_nodes[0].text() if not _section_nodes.is_empty() else ""
	return _header.text()


## Packed mode: the header lines on the visible page, top to bottom.
func section_headers() -> Array[String]:
	var out: Array[String] = []
	for n in _section_nodes:
		out.append(n.text())
	return out


## The section index of row `row` (-1 out of range), and the line's index inside it.
func section_of_row(row: int) -> int:
	return int(_rows[row]["section"]) if row >= 0 and row < _rows.size() else -1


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
	for n in _row_ctrls + _section_nodes:
		if is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	_line_nodes.clear()
	_row_ctrls.clear()
	_section_nodes.clear()
	if _pages.is_empty():
		_header.set_tokens([])
		_header.visible = not packed
		_footer.text = ""
		queue_redraw()
		return
	if packed:
		_rebuild_packed()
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
		add_child(node)
		move_child(node, 1 + slot)   # after the header, before the footer
		_line_nodes.append(node)
		_row_ctrls.append(node)
	_footer.text = "page %d/%d" % [_page + 1, page_count()] if page_count() > 1 else ""
	queue_redraw()


func _rebuild_packed() -> void:
	_header.set_tokens([])
	_header.visible = false
	var pg: Dictionary = _pages[_page]
	var at := get_child_count() - 1   # before the footer
	var last_section := -1
	for slot in range(int(pg["count"])):
		var row := int(pg["first"]) + slot
		var si := int(_rows[row]["section"])
		if si != last_section:
			last_section = si
			var sec: Dictionary = _sections[si]
			var head = GlyphLineScript.new()
			head.name = "Section%d" % si
			var toks: Array = []
			for _i in range(int(sec.get("indent", 0))):
				toks.append({"kind": GlyphLineScript.KIND_BRACKET, "sym": "›"})
				toks.append({"kind": GlyphLineScript.KIND_TEXT, "text": " "})
			toks.append_array(GlyphLineScript.tokens_from_text(str(sec.get("header", ""))))
			var note := str(sec.get("note", ""))
			if note != "":
				toks.append({"kind": GlyphLineScript.KIND_TEXT, "text": "  " + note})
			head.set_tokens(toks)
			add_child(head)
			move_child(head, at)
			at += 1
			_section_nodes.append(head)
		var line = _rows[row]["line"]
		var node = GlyphLineScript.new()
		node.name = "Row%d" % slot
		node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		node.set_tokens(GlyphLineScript.tokens_from_text(line) if line is String else line)
		var dim: Array = _sections[si].get("dim", [])
		var li := int(_rows[row]["index"])
		if li < dim.size() and bool(dim[li]):
			node.modulate = Color(1, 1, 1, 0.55)
		node.token_activated.connect(func(ti: int) -> void:
			select_row(row)
			token_activated.emit(row, ti)
		)
		var box := HBoxContainer.new()
		box.name = "RowBox%d" % slot
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 8)
		if slot < _row_keys.size():
			var key := Label.new()
			key.name = "Key"
			key.text = "[%s]" % str(_row_keys[slot])
			key.custom_minimum_size = Vector2(32, 0)
			key.add_theme_font_size_override("font_size", 13)
			key.add_theme_color_override("font_color", Color(0.72, 0.82, 0.92))
			key.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(key)
		box.add_child(node)
		var caps: Array = _sections[si].get("captions", [])
		if li < caps.size() and str(caps[li]) != "":
			var cap := Label.new()
			cap.name = "Caption"
			cap.text = str(caps[li])
			cap.add_theme_font_size_override("font_size", 12)
			cap.add_theme_color_override("font_color", Color(0.5, 0.6, 0.7))
			cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(cap)
		add_child(box)
		move_child(box, at)
		at += 1
		_line_nodes.append(node)
		_row_ctrls.append(box)
	_footer.text = "page %d/%d" % [_page + 1, page_count()] if page_count() > 1 else ""
	queue_redraw()


func _draw() -> void:
	if _pages.is_empty() or not _cursor_visible:
		return
	var slot := _selected - int(_pages[_page]["first"])
	if slot < 0 or slot >= _row_ctrls.size():
		return
	var node: Control = _row_ctrls[slot]
	var rect := Rect2(node.position, node.size).grow(2.0)
	draw_rect(rect, COLOR_SELECTED, true)
	draw_rect(rect, COLOR_SELECTED_EDGE if has_focus() else COLOR_SELECTED.lightened(0.4), false, 1.0)


# --- input -------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if ClickWire.is_release(event):
			var pos: Vector2 = event.position
			for slot in range(_row_ctrls.size()):
				var node: Control = _row_ctrls[slot]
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
