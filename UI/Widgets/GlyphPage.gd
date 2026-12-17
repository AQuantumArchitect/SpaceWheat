extends VBoxContainer

## GlyphPage — scope header lines and up to six GlyphLines per page, with paging, a
## selected row, and signals when a row or a token is activated. Every menu that lists
## things shows them through this (docs/GLYPH_LANGUAGE.md §12 to §16).
##
## Sections: `{scope|header: String, lines: Array}`; a line is a sentence String
## (GlyphLine.tokens_from_text splits it) or a token Array (GlyphLine's token form, so a
## token can carry an `activate` Callable). Six rows to a page is the ring of keys a hand
## has (QuestBoard's MAX_VISIBLE_ITEMS). Rows are numbered across the whole page set
## (0 .. row_count()-1), the way QuestBoard keeps `_selected_index` absolute while the
## page decides which slice is on screen.
##
## ONE paging mechanism, two ways to cut the rows into pages (`packed`, set before
## set_sections):
##   packed = false  a page is one section's slice, so a page always shows ONE scope header
##                   and at most six of its lines (the Deals page: one issuer to a page).
##   packed = true   a page is the next six rows of the whole list, whatever sections they
##                   fall in, so row r is always on page r / 6 and a key chord ("page twice,
##                   then the third row") can be worked out from the index alone (the Arc
##                   page). Each section that has a row on the page draws its own header
##                   above its rows.
## Either way a page is drawn the same: for each section with a row on it, a header line
## (a header is not a row: it takes no key and cannot be selected), then its rows.
##
## A section: `header` or `scope` (the header's glyph sentence; a section with neither draws
## no header line), `note` (a plain run after it, `1/3`), `indent` (a count of `›` before
## it, a nested arc), `lines`, and optional per-line arrays that run parallel to `lines`:
##   marks[i]     "lit" (held, drawn warm), "locked" (a frozen quote, drawn cool) or ""
##   dim[i]       true draws line i faded (offered, not held)
##   captions[i]  a muted word set right of line i
## `scope` is also the prefix of each line in all_text() (a whole sentence of the language);
## a section named by `header` carries its scope in each line instead.
##
## set_row_keys(["G","H",...]) puts a `[G]` chip in front of each visible slot, in order.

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

var _sections: Array = []     # [{scope|header, lines: Array, ...}]
var _pages: Array = []        # [{section, first, count}] over _rows
var _rows: Array = []         # flat [{section, line, index}] in section order
var _page := 0
var _selected := 0            # absolute row index
var _line_nodes: Array = []      # the GlyphLine of each visible row
var _row_ctrls: Array = []       # the box laid out for each visible row: [key chip][line][caption]
var _section_nodes: Array = []   # the header lines on this page
var _row_keys: Array = []        # the key label of the nth row of a page ("G")
var _cursor_visible := true
var _footer: Label = null

## How pages are cut, see the class comment. Set before set_sections.
var packed := false
var _row_min := 0.0


func apply_tablet_metrics(floor_px: int, hit: float) -> void:
	var target := hit if floor_px > 0 else 0.0
	if _row_min == target:
		return
	_row_min = target
	for box in _row_ctrls:
		box.custom_minimum_size.y = target


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_constant_override("separation", 4)
	_footer = Label.new()
	_footer.name = "Footer"
	_footer.add_theme_color_override("font_color", Color(0.5, 0.6, 0.7))
	add_child(_footer)
	sort_children.connect(queue_redraw)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


## Key chips for the visible slots, in order (`["G", "H", ...]`); [] for none.
func set_row_keys(keys: Array) -> void:
	_row_keys = keys.duplicate()
	_rebuild()


## The "page n/N" line is the owner's to draw when the owner has a tappable pager.
func set_footer_visible(v: bool) -> void:
	_footer.visible = v


## Hide or show the selection highlight (a menu that has just acted shows no cursor).
func set_cursor_visible(v: bool) -> void:
	_cursor_visible = v
	queue_redraw()


# --- content ---------------------------------------------------------------------

func set_sections(sections: Array) -> void:
	_sections = sections.duplicate()
	_rows.clear()
	_pages.clear()
	for si in range(_sections.size()):
		var lines: Array = _sections[si].get("lines", [])
		var first := _rows.size()
		for li in range(lines.size()):
			_rows.append({"section": si, "line": lines[li], "index": li})
		if packed:
			continue
		var i := 0
		while i < lines.size():
			_pages.append({"section": si, "first": first + i, "count": mini(MAX_VISIBLE_ITEMS, lines.size() - i)})
			i += MAX_VISIBLE_ITEMS
	if packed:
		var at := 0
		while at < _rows.size():
			_pages.append({"section": int(_rows[at]["section"]), "first": at, "count": mini(MAX_VISIBLE_ITEMS, _rows.size() - at)})
			at += MAX_VISIBLE_ITEMS
	_page = clampi(_page, 0, page_count() - 1)
	_selected = clampi(_selected, 0, maxi(_rows.size() - 1, 0))
	_page = _page_of_row(_selected) if not _rows.is_empty() else 0
	_rebuild()


func row_count() -> int:
	return _rows.size()


## The absolute row at the top of page `p` (the page being shown when -1), and how many
## rows it holds.
func first_row_of_page(p: int = -1) -> int:
	if _pages.is_empty():
		return 0
	return int(_pages[_page if p < 0 else clampi(p, 0, _pages.size() - 1)]["first"])


func rows_on_page(p: int = -1) -> int:
	if _pages.is_empty():
		return 0
	return int(_pages[_page if p < 0 else clampi(p, 0, _pages.size() - 1)]["count"])


## The section index of row `row` (-1 out of range).
func section_of_row(row: int) -> int:
	return int(_rows[row]["section"]) if row >= 0 and row < _rows.size() else -1


## The mark of a row ("lit", "locked" or "").
func row_mark(row: int) -> String:
	if row < 0 or row >= _rows.size():
		return ""
	var marks = _sections[int(_rows[row]["section"])].get("marks", [])
	var i := int(_rows[row]["index"])
	return str(marks[i]) if marks is Array and i < (marks as Array).size() else ""


## Is row `row` drawn faded (an offer, not yet held)?
func dim_of(row: int) -> bool:
	if row < 0 or row >= _rows.size():
		return false
	var dim: Array = _sections[int(_rows[row]["section"])].get("dim", [])
	var li := int(_rows[row]["index"])
	return li < dim.size() and bool(dim[li])


## Every line's sentence across all pages, each with its section's `scope` in front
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


## The first header line on the visible page ("" when it has none).
func header_text() -> String:
	return _section_nodes[0].text() if not _section_nodes.is_empty() else ""


## The header lines on the visible page, top to bottom.
func section_headers() -> Array[String]:
	var out: Array[String] = []
	for n in _section_nodes:
		out.append(n.text())
	return out


## The page a row is on.
func page_of(row: int) -> int:
	return _page_of_row(row)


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

func _header_line(si: int) -> Control:
	var sec: Dictionary = _sections[si]
	var text := str(sec.get("header", sec.get("scope", "")))
	var note := str(sec.get("note", ""))
	var indent := int(sec.get("indent", 0))
	if text == "" and note == "" and indent == 0:
		return null
	var head = GlyphLineScript.new()
	head.name = "Section%d" % si
	var toks: Array = []
	for _i in range(indent):
		toks.append({"kind": GlyphLineScript.KIND_BRACKET, "sym": "›"})
		toks.append({"kind": GlyphLineScript.KIND_TEXT, "text": " "})
	toks.append_array(GlyphLineScript.tokens_from_text(text))
	if note != "":
		toks.append({"kind": GlyphLineScript.KIND_TEXT, "text": "  " + note})
	head.set_tokens(toks)
	return head


func _rebuild() -> void:
	for n in _row_ctrls + _section_nodes:
		if is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	_line_nodes.clear()
	_row_ctrls.clear()
	_section_nodes.clear()
	if _pages.is_empty():
		_footer.text = ""
		queue_redraw()
		return
	var pg: Dictionary = _pages[_page]
	var at := get_child_count() - 1   # before the footer
	var last_section := -1
	for slot in range(int(pg["count"])):
		var row := int(pg["first"]) + slot
		var si := int(_rows[row]["section"])
		if si != last_section:
			last_section = si
			var head := _header_line(si)
			if head != null:
				add_child(head)
				move_child(head, at)
				at += 1
				_section_nodes.append(head)
		var line = _rows[row]["line"]
		var li := int(_rows[row]["index"])
		var node = GlyphLineScript.new()
		node.name = "Row%d" % slot
		node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		node.set_tokens(GlyphLineScript.tokens_from_text(line) if line is String else line)
		if dim_of(row):
			node.modulate = Color(1, 1, 1, 0.55)
		node.token_activated.connect(func(ti: int) -> void:
			select_row(row)
			token_activated.emit(row, ti)
		)
		var box := HBoxContainer.new()
		box.name = "RowBox%d" % slot
		box.custom_minimum_size.y = _row_min
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 8)
		if slot < _row_keys.size():
			var key := Label.new()
			key.name = "Key%d" % slot
			key.text = "[%s]" % str(_row_keys[slot])
			key.custom_minimum_size = Vector2(32, 0)
			key.add_theme_font_size_override("font_size", 13)
			key.add_theme_color_override("font_color", COLOR_KEY)
			key.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(key)
		box.add_child(node)
		var caps: Array = _sections[si].get("captions", [])
		if li < caps.size() and str(caps[li]) != "":
			var cap := Label.new()
			cap.name = "Caption"
			cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	if _pages.is_empty():
		return
	var first := int(_pages[_page]["first"])
	for s in range(_row_ctrls.size()):
		var mark := row_mark(first + s)
		if mark == "":
			continue
		var b: Control = _row_ctrls[s]
		draw_rect(Rect2(b.position, b.size).grow(2.0), COLOR_LIT if mark == "lit" else COLOR_LOCKED, true)
	if not _cursor_visible:
		return
	var slot := _selected - first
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
