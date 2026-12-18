extends Control

## GlyphLine — one sentence of the glyph language, drawn from a token list
## (docs/GLYPH_LANGUAGE.md §12 to §16). The one text widget every menu line uses.
##
## Why it draws its own punctuation: ⟨ ⟩ ⊗ ⌢ › ≥ ≤ and ▲ ▼ are tofu in the web build
## (the default font has no glyph for them, there is no OS fallback, and no font may
## be added). So those marks are STROKES (draw_line, draw_polyline, draw_arc) or
## polygons, never a font lookup. Emoji are drawn from the EmojiRegistry textures
## (the bundled Twemoji set), falling back to the bundled Twemoji font. Everything
## else (digits, `[` `]` `.` `~` `?`, names) is ASCII/Latin-1, which the default
## font has.
##
## A token is a Dictionary with a `kind`:
##   scope    {text}               `spacewheat/Village@4ed9` (⊗ inside it is a stroke)
##   text     {text}               plain run: digits, brackets of a population, spaces, words
##   emoji    {emoji}              one glyph
##   count    {emoji, n}           a number then its emoji, inline on one baseline, tight; n is
##                                 the text of the number ("3", "3~" forecast, "?" dark):
##                                 `3🍓`, `3~🍓`, `?🍓`
##   bracket  {sym}                one of ⟨ ⟩ | ⊗ ⌢ › ≥ ≤, drawn as strokes
##   light    {state}              🚦 lamp: "green" (🚦✅), "red" (🚦❌), "dark" (🚦)
##   arrow    {dir}                "up" ▲ or "down" ▼
##   sub      {n}                  the ₁ ₂ of a between line (`[.82]☀₁`): subscript digits are
##                                 tofu on the web too, so n is "1", drawn small and low
## Any token may carry `activate: Callable` (no arguments). It is then a ClickableText
## target: mouse and keyboard focus both work (Enter or Space on the focused token).
##
## text() is the plain sentence the tokens stand for, which is exactly the
## GlyphLanguage string they were made from. tokens_from_text(line) goes the other way.

signal token_activated(index: int)

const KIND_SCOPE := "scope"
const KIND_TEXT := "text"
const KIND_EMOJI := "emoji"
const KIND_COUNT := "count"
const KIND_BRACKET := "bracket"
const KIND_LIGHT := "light"
const KIND_ARROW := "arrow"
const KIND_SUB := "sub"
const SUBSCRIPTS := "₀₁₂₃₄₅₆₇₈₉"

## Drawn as strokes, never from a font.
const STROKE_SYMBOLS := ["⟨", "⟩", "|", "⊗", "⌢", "›", "≥", "≤"]
const ARROW_UP := "▲"
const ARROW_DOWN := "▼"
const LIGHT_TEXT := "🚦"
const LIGHT_GREEN_TEXT := "🚦✅"
const LIGHT_RED_TEXT := "🚦❌"

const COLOR_TEXT := Color(0.9, 0.95, 1.0)
const COLOR_SCOPE := Color(0.5, 0.6, 0.7)
const COLOR_MARK := Color(0.72, 0.82, 0.92)
const COLOR_NUMBER := Color(0.85, 0.9, 0.75)
const COLOR_GREEN := Color(0.4, 0.9, 0.5)
const COLOR_RED := Color(0.95, 0.35, 0.3)
const COLOR_UNLIT := Color(0.35, 0.4, 0.45)

const _SCOPE_START := "^(spacewheat|faction|ledger)/[^@\\s]+(?: [^@\\s]+)*@[0-9a-f]{4}"

## 0 follows the theme font size; set a number to override it.
@export var font_size_override: int = 0:
	set(value):
		font_size_override = value
		_relayout()

var tokens: Array = []

var _cells: Array = []        # [{token_index, kind, x, w, ...}] in draw order
var _content_size := Vector2.ZERO
var _row_h := 0.0
var _hits: Array[Control] = []
var _spans: Array = []       # [x0, x1] of each token, for its hit target


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS


# --- the tokens ----------------------------------------------------------------

func set_tokens(new_tokens: Array) -> void:
	tokens = new_tokens.duplicate()
	_relayout()


## Hand over a line straight from GlyphLanguage.
func set_line(line: String) -> void:
	set_tokens(tokens_from_text(line))


## The plain sentence the tokens stand for.
func text() -> String:
	var out := ""
	for t in tokens:
		out += token_text(t)
	return out


static func token_text(t: Dictionary) -> String:
	match str(t.get("kind", KIND_TEXT)):
		KIND_EMOJI:
			return str(t.get("emoji", ""))
		KIND_COUNT:
			return "%s%s" % [str(t.get("n", "?")), str(t.get("emoji", ""))]
		KIND_BRACKET:
			return str(t.get("sym", ""))
		KIND_LIGHT:
			match str(t.get("state", "dark")):
				"green":
					return LIGHT_GREEN_TEXT
				"red":
					return LIGHT_RED_TEXT
			return LIGHT_TEXT
		KIND_ARROW:
			return ARROW_UP if str(t.get("dir", "up")) == "up" else ARROW_DOWN
		KIND_SUB:
			var sub := ""
			for d in str(t.get("n", "")):
				sub += SUBSCRIPTS.substr(int(d), 1)
			return sub
	return str(t.get("text", ""))


## Strings the widget asks the FONT to draw (everything else is a stroke, a polygon or
## a texture). The tofu check reads this: each must be covered by the default font.
func font_runs() -> Array[String]:
	var out: Array[String] = []
	for c in _cells:
		if c["draw"] == "text":
			out.append(c["text"])
		elif c["draw"] == "count_number":
			out.append(c["number"])
		elif c["draw"] == "sub":
			out.append(c["number"])
	return out


## Emoji the widget draws (textures first; the bundled Twemoji font as a fallback).
func emoji_runs() -> Array[String]:
	var out: Array[String] = []
	for c in _cells:
		if c["draw"] == "emoji" or c["draw"] == "count_emoji":
			out.append(c["emoji"])
	return out


## Split one sentence into tokens (the inverse of text()). Pure.
##   a leading `spacewheat/…@xxxx`, `faction/…@xxxx` or `ledger/…@xxxx` is a scope token
##   ⟨ ⟩ | ⊗ ⌢ › ≥ ≤ are bracket tokens        ▲ ▼ are arrows
##   🚦 (with an optional ✅ or ❌) is a light      n🍓 (`3🍓`, `3~🍓`, `?🍓`) is a count; other emoji are emoji
##   a count starts at the beginning of the line, after a space or after a stroke symbol,
##   so a population's digits (`[.76]🌾`) never read as one
##   everything else (spaces, [.76], ~, ?) is a text run
static func tokens_from_text(line: String) -> Array:
	var out: Array = []
	var rest := line
	var re := RegEx.new()
	re.compile(_SCOPE_START)
	var m := re.search(rest)
	if m != null and m.get_start() == 0:
		out.append({"kind": KIND_SCOPE, "text": m.get_string()})
		rest = rest.substr(m.get_string().length())
	var run := ""
	var i := 0
	var n := rest.length()
	while i < n:
		var ch := rest.substr(i, 1)
		var cp := rest.unicode_at(i)
		if ch in STROKE_SYMBOLS:
			run = _flush(out, run)
			out.append({"kind": KIND_BRACKET, "sym": ch})
			i += 1
		elif ch == ARROW_UP or ch == ARROW_DOWN:
			run = _flush(out, run)
			out.append({"kind": KIND_ARROW, "dir": "up" if ch == ARROW_UP else "down"})
			i += 1
		elif SUBSCRIPTS.contains(ch):
			run = _flush(out, run)
			var digits := ""
			while i < n and SUBSCRIPTS.contains(rest.substr(i, 1)):
				digits += str(SUBSCRIPTS.find(rest.substr(i, 1)))
				i += 1
			out.append({"kind": KIND_SUB, "n": digits})
		elif ch == LIGHT_TEXT:
			run = _flush(out, run)
			var state := "dark"
			i += 1
			if i < n and rest.substr(i, 1) == "✅":
				state = "green"
				i += 1
			elif i < n and rest.substr(i, 1) == "❌":
				state = "red"
				i += 1
			out.append({"kind": KIND_LIGHT, "state": state})
		elif _count_at(rest, i) > 0:
			run = _flush(out, run)
			var num_end := _count_at(rest, i)
			var gend := _cluster_end(rest, num_end)
			out.append({"kind": KIND_COUNT, "emoji": rest.substr(num_end, gend - num_end), "n": rest.substr(i, num_end - i)})
			i = gend
		elif _is_emoji_start(cp):
			run = _flush(out, run)
			var end := _cluster_end(rest, i)
			out.append({"kind": KIND_EMOJI, "emoji": rest.substr(i, end - i)})
			i = end
		else:
			run += ch
			i += 1
	_flush(out, run)
	return out


static func _flush(out: Array, run: String) -> String:
	if run != "":
		out.append({"kind": KIND_TEXT, "text": run})
	return ""


## If a count (`3🍓`, `3~🍓`, `?🍓`) starts at index i of s, the index where its
## number ends (where the emoji starts); else 0. A count follows the start of the
## line, a space or a stroke symbol (never a `.` or `[`, so `[.76]🌾` is a population
## and an emoji), and its number is `digits` `~`? or a lone `?`, glued to an emoji
## that is not the light (🚦 takes ✅ ❌, not a number).
static func _count_at(s: String, i: int) -> int:
	var n := s.length()
	if i > 0:
		var prev := s.substr(i - 1, 1)
		if prev != " " and not (prev in STROKE_SYMBOLS):
			return 0
	var j := i
	if j < n and s.substr(j, 1) == "?":
		j += 1
	else:
		while j < n and s.substr(j, 1) >= "0" and s.substr(j, 1) <= "9":
			j += 1
		if j == i:
			return 0
		if j < n and s.substr(j, 1) == "~":
			j += 1
	if j >= n or s.substr(j, 1) == LIGHT_TEXT or not _is_emoji_start(s.unicode_at(j)):
		return 0
	return j


## Codepoints that start an emoji glyph. Arrows, ∇ Δ and the like stay text.
static func _is_emoji_start(cp: int) -> bool:
	if cp >= 0x1F000:
		return true
	if cp >= 0x2600 and cp <= 0x27BF:   # sun, gear, ✨ ❗ ⚠ ➰ ➿ ✊ …
		return true
	if cp >= 0x2B00 and cp <= 0x2BFF:   # ⭐ ⬛
		return true
	return cp == 0x2934 or cp == 0x2935 or cp == 0x21A9 or cp == 0x3030 or cp == 0x231A \
		or cp == 0x231B or cp == 0x23F0 or cp == 0x23F3 or cp == 0x2122 or cp == 0x24C2


## End index (exclusive) of the glyph cluster that starts at i: variation selectors,
## skin tones, keycap marks, ZWJ sequences and flag pairs stay whole.
static func _cluster_end(s: String, start: int) -> int:
	var n := s.length()
	var i := start
	var first := s.unicode_at(i)
	i += 1
	if first >= 0x1F1E6 and first <= 0x1F1FF and i < n:
		var nxt := s.unicode_at(i)
		if nxt >= 0x1F1E6 and nxt <= 0x1F1FF:
			return i + 1
	while i < n:
		var c := s.unicode_at(i)
		if c == 0xFE0F or c == 0xFE0E or c == 0x20E3 or (c >= 0x1F3FB and c <= 0x1F3FF):
			i += 1
		elif c == 0x200D and i + 1 < n:
			i += 2
		else:
			break
	return i


# --- layout --------------------------------------------------------------------

func _font() -> Font:
	return get_theme_default_font()


var _font_floor := 0


func apply_tablet_metrics(floor_px: int, _hit: float) -> void:
	if _font_floor != floor_px:
		_font_floor = floor_px
		_relayout()


func font_px() -> int:
	var base := font_size_override if font_size_override > 0 else get_theme_default_font_size()
	return maxi(base, maxi(8, _font_floor))


func _emoji_px() -> float:
	return roundf(font_px() * 1.25)


func _small_px() -> int:
	return maxi(int(roundf(font_px() * 0.6)), 8)


func _stroke_w() -> float:
	return maxf(1.0, font_px() / 12.0)


func _symbol_width(sym: String) -> float:
	var fs := float(font_px())
	match sym:
		"⟨", "⟩":
			return fs * 0.45
		"|":
			return fs * 0.3
		"⊗", "⌢":
			return fs * 0.95
		"›":
			return fs * 0.5
		"≥", "≤":
			return fs * 0.75
	return fs * 0.5


func _relayout() -> void:
	_build_cells()
	update_minimum_size()
	_place_hits()
	queue_redraw()


func _get_minimum_size() -> Vector2:
	return _content_size


## One cell per thing drawn. A text/scope token containing a stroke symbol (⊗ in a
## product scope) is split so the symbol is still a stroke.
func _build_cells() -> void:
	_cells.clear()
	_spans.clear()
	var font := _font()
	var fs := font_px()
	var small := _small_px()
	var pad_x := 2.0
	var x := pad_x
	var text_h := float(font.get_height(fs))
	_row_h = maxf(text_h, _emoji_px() + 2.0)
	for ti in range(tokens.size()):
		var t: Dictionary = tokens[ti]
		var kind := str(t.get("kind", KIND_TEXT))
		var x0 := x
		match kind:
			KIND_TEXT, KIND_SCOPE:
				var color := COLOR_SCOPE if kind == KIND_SCOPE else COLOR_TEXT
				for piece in _split_strokes(str(t.get("text", ""))):
					if piece in STROKE_SYMBOLS:
						var w := _symbol_width(piece)
						_cells.append({"token": ti, "draw": "stroke", "sym": piece, "x": x, "w": w, "color": COLOR_SCOPE if kind == KIND_SCOPE else COLOR_MARK})
						x += w
					elif piece != "":
						var w := font.get_string_size(piece, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
						_cells.append({"token": ti, "draw": "text", "text": piece, "x": x, "w": w, "color": color})
						x += w
			KIND_EMOJI:
				var w := _emoji_px() + 2.0
				_cells.append({"token": ti, "draw": "emoji", "emoji": str(t.get("emoji", "")), "x": x, "w": w})
				x += w
			KIND_COUNT:
				var num := str(t.get("n", "?"))
				var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var ew := _emoji_px() + 2.0
				_cells.append({"token": ti, "draw": "count_number", "number": num, "x": x, "w": nw})
				_cells.append({"token": ti, "draw": "count_emoji", "emoji": str(t.get("emoji", "")), "x": x + nw, "w": ew})
				x += nw + ew
			KIND_BRACKET:
				var sym := str(t.get("sym", ""))
				var w := _symbol_width(sym)
				_cells.append({"token": ti, "draw": "stroke", "sym": sym, "x": x, "w": w, "color": COLOR_MARK})
				x += w
			KIND_LIGHT:
				var w := _row_h * 0.55 + 4.0
				_cells.append({"token": ti, "draw": "light", "state": str(t.get("state", "dark")), "x": x, "w": w})
				x += w
			KIND_SUB:
				var num := str(t.get("n", ""))
				var w := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x + 1.0
				_cells.append({"token": ti, "draw": "sub", "number": num, "x": x, "w": w})
				x += w
			KIND_ARROW:
				var w := fs * 0.7
				_cells.append({"token": ti, "draw": "arrow", "dir": str(t.get("dir", "up")), "x": x, "w": w})
				x += w
		_spans.append([x0, x])
	_content_size = Vector2(x + pad_x, _row_h + 2.0)


func _split_strokes(s: String) -> Array:
	var out: Array = []
	var run := ""
	for i in range(s.length()):
		var ch := s.substr(i, 1)
		if ch in STROKE_SYMBOLS:
			if run != "":
				out.append(run)
				run = ""
			out.append(ch)
		else:
			run += ch
	if run != "":
		out.append(run)
	return out


# --- drawing ---------------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_relayout()
	elif what == NOTIFICATION_RESIZED:
		_size_hits()
		queue_redraw()


func _draw() -> void:
	var font := _font()
	var fs := font_px()
	var small := _small_px()
	var row_top := maxf(0.0, (size.y - _content_size.y) * 0.5)
	var cy := row_top + _row_h * 0.5
	var baseline := cy + (font.get_ascent(fs) - font.get_descent(fs)) * 0.5
	for c in _cells:
		var x: float = c["x"]
		var w: float = c["w"]
		match str(c["draw"]):
			"text":
				draw_string(font, Vector2(x, baseline), str(c["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c["color"])
			"stroke":
				_draw_symbol(str(c["sym"]), x, w, cy, c["color"])
			"emoji", "count_emoji":
				_draw_emoji(str(c["emoji"]), Vector2(x + w * 0.5, cy), fs, font)
			"count_number":
				draw_string(font, Vector2(x, baseline), str(c["number"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COLOR_NUMBER)
			"sub":
				draw_string(font, Vector2(x, baseline + font_px() * 0.22), str(c["number"]), HORIZONTAL_ALIGNMENT_LEFT, -1, small, COLOR_TEXT)
			"light":
				_draw_light(str(c["state"]), x, w, cy)
			"arrow":
				_draw_arrow(str(c["dir"]), x, w, cy)


func _draw_emoji(glyph: String, center: Vector2, fs: int, font: Font) -> void:
	var px := _emoji_px()
	var tex: Texture2D = null
	var reg = EmojiRegistry.shared()
	if reg != null:
		tex = reg.get_texture(glyph)
	if tex != null:
		draw_texture_rect(tex, Rect2(center - Vector2(px, px) * 0.5, Vector2(px, px)), false)
	else:
		var gw := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(center.x - gw * 0.5, center.y + (font.get_ascent(fs) - font.get_descent(fs)) * 0.5), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COLOR_TEXT)


## The punctuation of the language, as strokes. x..x+w is the cell, cy its vertical middle.
func _draw_symbol(sym: String, x: float, w: float, cy: float, color: Color) -> void:
	var fs := float(font_px())
	var half := fs * 0.5          # half the stroke height of a bracket
	var sw := _stroke_w()
	var top := cy - half
	var bot := cy + half
	match sym:
		"⟨":
			draw_polyline(PackedVector2Array([Vector2(x + w * 0.8, top), Vector2(x + w * 0.2, cy), Vector2(x + w * 0.8, bot)]), color, sw, true)
		"⟩":
			draw_polyline(PackedVector2Array([Vector2(x + w * 0.2, top), Vector2(x + w * 0.8, cy), Vector2(x + w * 0.2, bot)]), color, sw, true)
		"|":
			draw_line(Vector2(x + w * 0.5, top), Vector2(x + w * 0.5, bot), color, sw, true)
		"⊗":
			var r := fs * 0.36
			var c := Vector2(x + w * 0.5, cy)
			draw_arc(c, r, 0.0, TAU, 24, color, sw, true)
			var d := r * 0.7
			draw_line(c + Vector2(-d, -d), c + Vector2(d, d), color, sw, true)
			draw_line(c + Vector2(-d, d), c + Vector2(d, -d), color, sw, true)
		"⌢":
			var r2 := w * 0.45
			draw_arc(Vector2(x + w * 0.5, cy + r2 * 0.4), r2, PI + 0.35, TAU - 0.35, 16, color, sw, true)
		"›":
			var h := fs * 0.28
			draw_polyline(PackedVector2Array([Vector2(x + w * 0.3, cy - h), Vector2(x + w * 0.7, cy), Vector2(x + w * 0.3, cy + h)]), color, sw, true)
		"≥":
			var h2 := fs * 0.22
			draw_polyline(PackedVector2Array([Vector2(x + w * 0.15, cy - h2 - 2.0), Vector2(x + w * 0.85, cy - 2.0 + 0.0), Vector2(x + w * 0.15, cy + h2 - 2.0)]), color, sw, true)
			draw_line(Vector2(x + w * 0.15, cy + h2 + 2.0), Vector2(x + w * 0.85, cy + h2 + 2.0), color, sw, true)
		"≤":
			var h3 := fs * 0.22
			draw_polyline(PackedVector2Array([Vector2(x + w * 0.85, cy - h3 - 2.0), Vector2(x + w * 0.15, cy - 2.0), Vector2(x + w * 0.85, cy + h3 - 2.0)]), color, sw, true)
			draw_line(Vector2(x + w * 0.15, cy + h3 + 2.0), Vector2(x + w * 0.85, cy + h3 + 2.0), color, sw, true)


## 🚦 as a small three-lamp housing; the lit lamp says the state.
func _draw_light(state: String, x: float, w: float, cy: float) -> void:
	var h := _row_h * 0.9
	var rect := Rect2(x + 2.0, cy - h * 0.5, w - 4.0, h)
	draw_rect(rect, Color(0.12, 0.14, 0.17), true)
	draw_rect(rect, COLOR_UNLIT, false, 1.0)
	var r := minf(rect.size.x * 0.32, h / 7.0)
	var lamp_x := rect.position.x + rect.size.x * 0.5
	var lamps := [COLOR_RED, Color(0.9, 0.75, 0.25), COLOR_GREEN]
	var lit := 0 if state == "red" else (2 if state == "green" else -1)
	for i in range(3):
		var c := Vector2(lamp_x, rect.position.y + h * (0.2 + 0.3 * i))
		draw_circle(c, r, lamps[i] if i == lit else COLOR_UNLIT.darkened(0.35))


func _draw_arrow(dir: String, x: float, w: float, cy: float) -> void:
	var fs := float(font_px())
	var hw := w * 0.4
	var hh := fs * 0.3
	var cx := x + w * 0.5
	var pts: PackedVector2Array
	var color: Color
	if dir == "up":
		pts = PackedVector2Array([Vector2(cx, cy - hh), Vector2(cx + hw, cy + hh), Vector2(cx - hw, cy + hh)])
		color = COLOR_GREEN
	else:
		pts = PackedVector2Array([Vector2(cx - hw, cy - hh), Vector2(cx + hw, cy - hh), Vector2(cx, cy + hh)])
		color = COLOR_RED
	draw_colored_polygon(pts, color)


# --- activation (ClickableText targets) --------------------------------------------

func _place_hits() -> void:
	for h in _hits:
		if is_instance_valid(h):
			remove_child(h)
			h.queue_free()
	_hits.clear()
	for ti in range(tokens.size()):
		var t: Dictionary = tokens[ti]
		var act = t.get("activate", null)
		if not (act is Callable) or not (act as Callable).is_valid():
			continue
		var hit := Control.new()
		hit.name = "Token%d" % ti
		hit.set_meta("token_index", ti)
		add_child(hit)
		ClickableText.attach(hit, ClickableText.Kind.LINK, func(_pos: Vector2) -> void:
			activate_token(ti)
		)
		hit.focus_mode = Control.FOCUS_ALL
		hit.gui_input.connect(func(event: InputEvent) -> void:
			if event.is_action_pressed("ui_accept"):
				hit.accept_event()
				activate_token(ti)
		)
		_hits.append(hit)
	_size_hits()


func _size_hits() -> void:
	var h := maxf(size.y, _content_size.y)
	for hit in _hits:
		if not is_instance_valid(hit):
			continue
		var ti: int = int(hit.get_meta("token_index"))
		var x0: float = float(_spans[ti][0]) if ti < _spans.size() else 0.0
		var x1: float = float(_spans[ti][1]) if ti < _spans.size() else x0
		hit.position = Vector2(x0, 0.0)
		hit.size = Vector2(maxf(x1 - x0, 1.0), h)


## The hit control of token i, or null when it has no `activate`.
func hit_for(i: int) -> Control:
	for hit in _hits:
		if is_instance_valid(hit) and int(hit.get_meta("token_index")) == i:
			return hit
	return null


## Fire token i's callable and the signal. What a click or Enter on its target does.
func activate_token(i: int) -> void:
	if i < 0 or i >= tokens.size():
		return
	var act = tokens[i].get("activate", null)
	if act is Callable and (act as Callable).is_valid():
		(act as Callable).call()
		token_activated.emit(i)
