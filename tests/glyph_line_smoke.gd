extends "res://tests/smoke_test_base.gd"

## glyph_line_smoke.gd — UI/Widgets/GlyphLine.gd and GlyphPage.gd, headless
## (docs/GLYPH_LANGUAGE.md §12 to §16).
##
## Builds a GlyphPage holding every form of the block language, as GlyphLanguage and
## GlyphReading write them, and checks:
##   - the text() of each line equals the GlyphLanguage string it was made from
##   - minimum sizes are non-zero (the line lays out in a container)
##   - activating a token fires its callable, by the API, by a mouse click, by Enter
##   - rows page six at a time, with the cursor dragged onto the new page
## Prints `GLYPHLINE_TEXT`, `GLYPHLINE_RUNS` and `GLYPHLINE_FORM` rows for
## tests/test_glyph_line.py, which feeds every line through the reference parser.
## Nothing is drawn to a screen: the widgets are built, never shown.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const GlyphReading := preload("res://Core/Story/GlyphReading.gd")
const GlyphLine := preload("res://UI/Widgets/GlyphLine.gd")
const GlyphPage := preload("res://UI/Widgets/GlyphPage.gd")

var fired: Array = []


func _init() -> void:
	print("\n=== Glyph line smoke ===")
	await process_frame
	var village := GlyphLanguage.biome_scope("Village", [["🔥", "❄"], ["👥", "🍞"], ["⚙", "💨"]])
	var product := GlyphLanguage.product_scope(["BioticFlux", "StarterForest"], [[["☀", "🌙"]], [["☀", "🌙"]]])
	var ledger := GlyphLanguage.ledger_scope("StarterForest", ["🍓"])

	# the block: three registers, eight corners, most probable first
	var regs := [["🌾", "🍄"], ["🐺", "🦌"], ["☀", "🌙"]]
	var joint := [0.41, 0.2, 0.1, 0.09, 0.08, 0.06, 0.04, 0.02]
	var corners := GlyphReading.block(regs, joint)
	var corner_clauses: Array = []
	for c in corners:
		corner_clauses.append(c["text"])
	var dark_block := GlyphReading.block([{"poles": ["👥", "🍞"], "lit": true}, {"poles": ["🌾", "🐑"], "lit": false}], [])

	var sections := [
		{"scope": village, "lines": [
			GlyphLanguage.ket(["🔥", "👥"]) + "  " + GlyphLanguage.population("🔥", .82) + " " + GlyphLanguage.population("👥", .61),
			"|🔥⌢👥⟩  [.82]🔥 [.61]👥  🌾🐑?  ⟨👥|",
			GlyphLanguage.threshold("💨", "≥", 0.12, 0.08, "measured") + "  " + GlyphLanguage.light(false),
			GlyphLanguage.threshold("⚙", "≥", 0.4, 0.1, "forecast") + "  " + GlyphLanguage.light(),
			GlyphLanguage.threshold("📯", "≤", 0.25, null, "dark") + "  " + GlyphLanguage.light(),
			GlyphLanguage.threshold("💨", "≥", 0.12, 0.2, "measured") + "  " + GlyphLanguage.light(true),
			GlyphLanguage.operator("👥", "👥") + "  " + GlyphLanguage.counts({"👥": 1}),
		]},
		{"scope": village, "lines": corner_clauses + [dark_block[0]["text"]]},
		{"scope": product, "lines": ["⚠ [.82]☀₁ [.31]☀₂"]},
		{"scope": ledger, "lines": [
			GlyphLanguage.compare(GlyphLanguage.count("🍓", 3), "≥", GlyphLanguage.count("🍓", 8)) + "  " + GlyphLanguage.light(),
			GlyphLanguage.compare(GlyphLanguage.count("🍓", null), "≥", GlyphLanguage.count("🍓", 8)) + "  " + GlyphLanguage.light(),
			GlyphLanguage.count("🍓", 3, true),
		]},
		{"scope": "", "lines": [
			GlyphLanguage.operator("🍞", "🌾"),
			GlyphLanguage.operator({"🍞": 4}, {"🌾": 3, "🧺": 1}),
			"3🌾 ▲ 4🍞 ▼",
		]},
	]

	var page = GlyphPage.new()
	root.add_child(page)
	page.set_sections(sections)
	await process_frame

	# --- every line's text() equals its GlyphLanguage string -----------------------
	var all: Array[String] = page.all_text()
	var expected: Array[String] = []
	for s in sections:
		for l in s["lines"]:
			var sc := str(s["scope"])
			expected.append(l if sc == "" else sc + "  " + str(l))
	_check(all == expected, "all_text() is every line, scope in front, in order")
	_check(page.row_count() == expected.size(), "row_count counts every line of every section")
	for row in range(page.row_count()):
		var sc := ""
		var si := 0
		var idx := row
		for s in sections:
			if idx < s["lines"].size():
				sc = str(s["scope"])
				break
			idx -= s["lines"].size()
			si += 1
		var line_str := str(sections[si]["lines"][idx])
		_check(page.row_text(row) == line_str, "row %d: text() is the GlyphLanguage string" % row)
		# the tokenizer is the inverse of text(): the split loses nothing
		var toks := GlyphLine.tokens_from_text(line_str)
		var back := ""
		for t in toks:
			back += GlyphLine.token_text(t)
		_check(back == line_str, "row %d: tokens_from_text then text() round-trips" % row, line_str)
		print("GLYPHLINE_TEXT " + JSON.stringify({"row": row, "scope": sc, "line": line_str}))

	# every kind of token appears in the sections above
	var kinds := {}
	for s in sections:
		for l in s["lines"]:
			for t in GlyphLine.tokens_from_text(str(s["scope"]) + "  " + str(l) if str(s["scope"]) != "" else str(l)):
				kinds[t["kind"]] = true
	for k in ["scope", "text", "emoji", "count", "bracket", "light", "arrow", "sub"]:
		_check(kinds.has(k), "the pages exercise a %s token" % k)
	for t in GlyphLine.tokens_from_text("|4🍞⟩⟨3🌾 1🧺|"):
		if t["kind"] == "count":
			_check(t["n"] in ["4", "3", "1"], "a count token carries its number")

	# --- sizes ---------------------------------------------------------------------
	var firsts: Array = []
	for slot in range(page.MAX_VISIBLE_ITEMS):
		var node = page.visible_line(slot)
		if node == null:
			continue
		var ms: Vector2 = node.get_combined_minimum_size()
		_check(ms.x > 0.0 and ms.y > 0.0, "page 1 row %d has a non-zero minimum size" % slot, str(ms))
		firsts.append(ms)
	_check(page.get_combined_minimum_size().y > 0.0, "the page has a minimum height")
	var plain = GlyphLine.new()
	plain.set_line("|🍞⟩⟨🌾|")
	var counted = GlyphLine.new()
	counted.set_line("|4🍞⟩⟨3🌾 1🧺|")
	_check(is_equal_approx(counted.get_combined_minimum_size().y, plain.get_combined_minimum_size().y), "a count is drawn inline, so it adds no height: the number sits before its emoji on the one baseline")
	_check(counted.get_combined_minimum_size().x > plain.get_combined_minimum_size().x, "a count is wider than a bare glyph: its number stands in front")
	# number then unit parses uniquely: counts, populations, darks, the old form
	var kinds_of := func(line: String) -> Array:
		var ks: Array = []
		for t in GlyphLine.tokens_from_text(line):
			ks.append(str(t["kind"]))
		return ks
	var cs: Array = GlyphLine.tokens_from_text("3🌾 1🧺")
	_check(cs.size() == 3 and cs[0]["kind"] == "count" and cs[0]["n"] == "3" and cs[0]["emoji"] == "🌾" and cs[2]["kind"] == "count" and cs[2]["n"] == "1", "`3🌾 1🧺` is two counts, never 31", str(cs))
	cs = GlyphLine.tokens_from_text("3~🌾 ?🌾")
	_check(cs[0]["kind"] == "count" and cs[0]["n"] == "3~" and cs[2]["kind"] == "count" and cs[2]["n"] == "?", "forecast `3~🌾` and dark `?🌾` are counts", str(cs))
	_check(not ("count" in kinds_of.call("spacewheat/Village@4ed9  [.76]🌾 [.31]☀₂")), "a population's digits are never a count")
	_check(not ("count" in kinds_of.call("🌾🍄? 🐺🦌?")) and not ("count" in kinds_of.call("now 💨?")), "a dark pole `🌾?` is not a count")
	_check(not ("count" in kinds_of.call("🍞×4")) and not ("count" in kinds_of.call("🍞×?")), "the old form emoji×n is no count")
	_check(GlyphLine.tokens_from_text("3🚦")[0]["kind"] == "text", "a number before the light is not a count")
	for line in ["|4🍞⟩⟨3🌾 1🧺|", "|👥⟩⟨👥|  1👥", "3~🍓 ≥ ?🍓", "ledger/StarterForest@6fc8  3🍓 ≥ 8🍓  🚦"]:
		var rt := GlyphLine.new()
		rt.set_line(line)
		_check(rt.text() == line, "a count line round-trips through the tokens", line)
	var small = GlyphLine.new()
	small.font_size_override = 12
	small.set_line("⟨💨| ≥ [.12]")
	var big = GlyphLine.new()
	big.font_size_override = 24
	big.set_line("⟨💨| ≥ [.12]")
	_check(big.get_combined_minimum_size().x > small.get_combined_minimum_size().x * 1.5, "sizes follow the font size")
	var empty = GlyphLine.new()
	_check(empty.text() == "" and empty.get_combined_minimum_size().x >= 0.0, "an empty line is empty text")

	# --- punctuation is strokes, not font text ---------------------------------------
	var runs_all: Array = []
	var emoji_all: Array = []
	for row in range(page.row_count()):
		var l = GlyphLine.new()
		l.set_line(page.all_text()[row])
		for r in l.font_runs():
			runs_all.append(r)
		for e in l.emoji_runs():
			emoji_all.append(e)
	var stroke_syms := ["⟨", "⟩", "⊗", "⌢", "›", "≥", "≤", "▲", "▼", "₁", "₂"]
	for r in runs_all:
		for sym in stroke_syms:
			_check(not (sym in r), "font run %s has no %s (it is a stroke)" % [JSON.stringify(r), sym])
	print("GLYPHLINE_RUNS " + JSON.stringify({"font": runs_all, "emoji": emoji_all}))
	var prod = GlyphLine.new()
	prod.set_line("spacewheat/BioticFlux⊗StarterForest@408a")
	_check(prod.text() == "spacewheat/BioticFlux⊗StarterForest@408a", "a product scope keeps its ⊗")
	var scopes: Array = []
	for r in prod.font_runs():
		scopes.append(r)
	_check(not ("⊗" in "".join(scopes)), "the ⊗ of a product scope is drawn as strokes")

	# --- activation: the API, a mouse click, the keyboard ----------------------------
	var line = GlyphLine.new()
	root.add_child(line)
	var toks := GlyphLine.tokens_from_text("|4🍞⟩⟨3🌾 1🧺|  🚦")
	var gold_idx := -1
	for i in range(toks.size()):
		if toks[i]["kind"] == "count" and toks[i]["emoji"] == "🍞":
			gold_idx = i
			toks[i]["activate"] = func() -> void: fired.append("bread")
		elif toks[i]["kind"] == "light":
			toks[i]["activate"] = func() -> void: fired.append("light")
	line.set_tokens(toks)
	await process_frame
	var seen: Array = []
	line.token_activated.connect(func(i: int) -> void: seen.append(i))
	_check(line.text() == "|4🍞⟩⟨3🌾 1🧺|  🚦", "tokens with callables still say the same sentence")
	line.activate_token(gold_idx)
	_check(fired == ["bread"] and seen == [gold_idx], "activate_token fires the callable and the signal")
	var hit = line.hit_for(gold_idx)
	_check(hit != null, "an activatable token has a target")
	_check(line.hit_for(gold_idx + 1) == null, "a token without activate has none")
	if hit != null:
		_check(hit.focus_mode == Control.FOCUS_ALL, "the target takes keyboard focus")
		_check(hit.is_in_group(ClickableText.GROUP), "the target is a ClickableText")
		_check(hit.size.x > 0.0 and hit.size.y > 0.0, "the target has a size")
		fired.clear()
		var down := InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = hit.size * 0.5
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		up.position = hit.size * 0.5
		hit.gui_input.emit(down)
		hit.gui_input.emit(up)
		_check(fired == ["bread"], "a mouse click on the token fires it")
		fired.clear()
		var key := InputEventAction.new()
		key.action = "ui_accept"
		key.pressed = true
		hit.gui_input.emit(key)
		_check(fired == ["bread"], "Enter on the focused token fires it")
	var gen_line = GlyphLine.new()
	gen_line.set_line("4🍞")
	_check(gen_line.hit_for(0) == null, "tokens_from_text alone makes nothing clickable")

	# --- the page: rows, paging, selection, signals -------------------------------------
	var rows_hit: Array = []
	var tok_hit: Array = []
	var pages_seen: Array = []
	page.row_activated.connect(func(r: int) -> void: rows_hit.append(r))
	page.token_activated.connect(func(r: int, t: int) -> void: tok_hit.append([r, t]))
	page.page_changed.connect(func(p: int) -> void: pages_seen.append(p))
	_check(page.page_count() == 7, "seven pages: sections of 7, 9, 1, 3 and 3 lines, paged by six each", str(page.page_count()))
	_check(page.page() == 0 and page.selected_row() == 0, "starts on page 1, row 1")
	_check(page.header_text() == village, "the header is the section's scope")
	page.move_selection(1)
	_check(page.selected_row() == 1, "move_selection steps the cursor")
	page.activate_selected()
	_check(rows_hit == [1], "activating the selected row signals it")
	page.step_page(1)
	_check(page.page() == 1 and page.selected_row() == 6, "next page drags the cursor onto its first row")
	_check(pages_seen == [1], "page_changed fires")
	page.select_row(0)
	_check(page.page() == 0, "selecting a row on another page pages to it")
	page.select_row(page.row_count() - 1)
	_check(page.page() == page.page_count() - 1 and page.header_text() == "", "the last row is on the last page, under no scope")
	page.select_row(0)
	# a token activated inside a row selects that row and signals both
	page.set_sections([{"scope": village, "lines": [
		GlyphLine.tokens_from_text("3🌾"),
		(func() -> Array:
			var tt := GlyphLine.tokens_from_text("4🍞")
			tt[0]["activate"] = func() -> void: fired.append("deal")
			return tt).call(),
	]}])
	await process_frame
	fired.clear()
	page.visible_line(1).activate_token(0)
	_check(fired == ["deal"] and tok_hit == [[1, 0]] and page.selected_row() == 1, "a token in a row fires, signals (row, token) and selects the row")
	var empty_page = GlyphPage.new()
	empty_page.set_sections([])
	_check(empty_page.page_count() == 1 and empty_page.all_text().is_empty() and empty_page.selected_row() == 0, "an empty page is safe")

	_finish("Glyph line smoke")
