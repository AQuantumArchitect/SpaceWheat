class_name TimeBar
extends Control

## The full-width strip under the resource bar: a slider over the farm's session clock,
## [0, now]. The clock-speed chips (ClockSpeedRow, left) and the MULTI toggle (right) sit on
## the strip with their own hitboxes; only the track between them takes a scrub. A drag puts
## the playhead where the pointer is and holds it; letting go at the right end is the present.
##
## It draws what the record says and no more: the drawn graph's recorded runs, dark where
## nothing was recorded, the story and strike marks, the present (gold) and, in the past, the
## playhead (white). It holds no state of its own about time; FieldHistory does.

const TRACK_COLOR := Color(0.11, 0.13, 0.18)
const GOLD := UIStyleFactory.COLOR_ACCENT_GOLD
const LIGHT := Color(0.44, 0.92, 0.86)
const STORY := Color(0.81, 0.68, 1.0)
const STRIKE := Color(1.0, 0.58, 0.32)
const CHIP_CLEARANCE := 28.0
const END_INSET := 8.0        # the track line stops this short of the track rect
const SNAP_PX := 6.0
const TEXT_SIZE := 14
const LIVE_REDRAW_MS := 100   # while live only the clock moves: ten redraws a second

var _track := Rect2()
var _history: FieldHistory = null
var _state: Array = []
var _drawn_at_ms := 0
var _drag := false
var _finger := -1


func _ready() -> void:
	name = "TimeBar"
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_default_cursor_shape = Control.CURSOR_HSIZE
	resized.connect(queue_redraw)


func _process(_delta: float) -> void:
	var shell = get_parent()
	if not is_visible_in_tree() or shell == null or not ("farm" in shell) \
			or not is_instance_valid(shell.farm) or not ("time_history" in shell.farm):
		_history = null
		_drag = false
		_finger = -1
		return
	var bars = shell.action_bar_manager
	if not bars or not bars.clock_speed_row or not bars.multi_select_row:
		return
	var left: float = bars.clock_speed_row.get_combined_minimum_size().x + CHIP_CLEARANCE
	var right: float = bars.multi_select_row.get_combined_minimum_size().x + CHIP_CLEARANCE
	_track = Rect2(left, 0, maxf(0.0, size.x - left - right), size.y)
	_history = shell.farm.time_history
	var state := [_history.get_instance_id(), _track, _history.playhead_s, _history.rate,
			_history.drawn_graph, _history.marks.size(), shell.world_held()]
	var now_ms := Time.get_ticks_msec()
	if state != _state or now_ms - _drawn_at_ms >= LIVE_REDRAW_MS:
		_state = state
		_drawn_at_ms = now_ms
		queue_redraw()


func _has_point(point: Vector2) -> bool:
	if _history == null or not _track.has_point(point):
		return false
	var shell = get_parent()
	if float(shell.farm.session_clock_s) <= 0.0:
		return false
	var stack = shell.overlay_stack
	return stack == null or stack.is_empty()


func _gui_input(event: InputEvent) -> void:
	if _history == null:
		return
	if event is InputEventScreenTouch:
		if _finger != -1 and event.index != _finger:
			return
		_finger = event.index if event.pressed else -1
	elif event is InputEventScreenDrag:
		if event.index != _finger:
			return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
	elif not (event is InputEventMouseMotion and _drag):
		return
	accept_event()
	_scrub(event.position.x)


func _scrub(x: float) -> void:
	var farm = get_parent().farm
	if not is_instance_valid(farm) or farm.time_history != _history:
		return
	var start := _track.position.x + END_INSET
	var end := _track.end.x - END_INSET
	if x >= end - 2.0 or end <= start:
		if _drag or _finger != -1:
			farm.transport_hold()
		else:
			farm.transport_now()
		return
	var clock: float = farm.session_clock_s
	var seconds := clock * clampf(inverse_lerp(start, end, x), 0.0, 1.0)
	var mark := _nearest_mark(seconds, _seconds_for(SNAP_PX))
	if not mark.is_empty() and float(mark.t) < clock:
		seconds = float(mark.t)
	farm.transport_hold()
	farm.transport_seek(seconds)


## The farm's mark nearest `t`, within `window_s`, among those this graph's bar shows.
func _nearest_mark(t: float, window_s: float) -> Dictionary:
	var best := {}
	var best_d := window_s
	for mark in _shown_marks():
		var d := absf(float(mark.t) - t)
		if d <= best_d:
			best = mark
			best_d = d
	return best


## Story marks belong to the whole world; a strike is drawn only on its graph.
func _shown_marks() -> Array:
	var graph := _history.drawn_graph
	return get_parent().farm.time_marks().filter(func(m):
		return str(m.get("graph", "")) == "" or str(m.graph) == graph)


func _seconds_for(px: float) -> float:
	var width := _track.size.x - 2.0 * END_INSET
	return float(get_parent().farm.session_clock_s) * px / width if width > 0.0 else 0.0


func _x(t: float) -> float:
	var clock: float = get_parent().farm.session_clock_s
	var fraction := t / clock if clock > 0.0 else 1.0
	return _track.position.x + END_INSET + fraction * (_track.size.x - 2.0 * END_INSET)


## The recorded stretches of the drawn graph that show at least one register, as [from, to]
## session seconds. A lone frame is a stretch of no length; between stretches is dark.
func _lit_runs() -> Array:
	var runs: Array = []
	var from := -1.0
	var to := -1.0
	for frame in _history.frames.get(_history.drawn_graph, []):
		var t := float(frame.t)
		var lit: bool = not (frame.rows as Dictionary).is_empty()
		if from >= 0.0 and lit and bool(frame.join):
			to = t
			continue
		if from >= 0.0:
			# A frame holds up to the frame that joins it, even one that shows nothing.
			runs.append([from, t if bool(frame.join) else to])
			from = -1.0
		if lit:
			from = t
			to = t
	if from >= 0.0:
		runs.append([from, to])
	return runs


func _label_text() -> String:
	var mode := ""
	if _history.is_past() and _history.rate != 0.0:
		mode = "%s ×%d" % ["▶" if _history.rate > 0.0 else "◀", int(absf(_history.rate))]
	elif get_parent().world_held():
		mode = "HELD"
	if _history.is_past() and _history.rows_at(_history.drawn_graph, _history.playhead_s).is_empty():
		mode += "   ?"
	return mode


func _draw() -> void:
	# A docked panel between the chassis's two side rails: it carries a line top and bottom
	# only, and it boxes the transport chips too (ClockSpeedRow declines its own tray).
	UIStyleFactory.draw_casing(self, Rect2(Vector2.ZERO, size),
		UIStyleFactory.CasingTone.STEEL, 2, true,
		UIStyleFactory.CasingEdge.TOP | UIStyleFactory.CasingEdge.BOTTOM)
	if _history == null or _track.size.x < 24.0:
		return
	var farm = get_parent().farm
	if not is_instance_valid(farm):
		return
	var y := roundf(size.y * 0.70)
	var end := _track.end.x - END_INSET
	draw_line(Vector2(_track.position.x + END_INSET, y), Vector2(end, y), TRACK_COLOR, 6.0)
	for run in _lit_runs():
		var x0 := _x(run[0])
		draw_line(Vector2(x0, y), Vector2(maxf(_x(run[1]), x0 + 1.0), y), LIGHT, 3.0)
	for mark in _shown_marks():
		var x := _x(float(mark.t))
		draw_line(Vector2(x, y - 7.0), Vector2(x, y + 6.0), STORY if mark.kind == "story" else STRIKE, 2.0)
	draw_circle(Vector2(end, y), 4.0, GOLD)
	var past := _history.is_past()
	var at: float = _history.playhead_s if past else float(farm.session_clock_s)
	var head := _x(at)
	draw_circle(Vector2(head, y), 6.0, Color(0.07, 0.08, 0.12))
	draw_circle(Vector2(head, y), 4.5, Color.WHITE if past else GOLD)

	var font := get_theme_default_font()
	var label := _label_text()
	var baseline := Vector2(_track.position.x + 6.0, y - 8.0)
	if label != "":
		draw_string(font, baseline, label, HORIZONTAL_ALIGNMENT_LEFT, _track.size.x - 8.0,
			TEXT_SIZE, LIGHT if past else GOLD)
	var mark := _nearest_mark(at, _seconds_for(SNAP_PX))
	if mark.is_empty():
		return
	var width := _track.size.x - font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x - 24.0
	if width <= 4.0 * TEXT_SIZE:
		return
	var strike: bool = mark.kind == "strike"
	var title := "Strike" if strike else str(mark.label)
	draw_string(font, Vector2(end - width, baseline.y), title, HORIZONTAL_ALIGNMENT_RIGHT,
		width - TEXT_SIZE - 4.0 if strike else width, TEXT_SIZE, STRIKE if strike else STORY)
	if strike:
		var tex := EmojiRegistry.shared().get_texture(str(mark.label))
		if tex:
			draw_texture_rect(tex, Rect2(end - TEXT_SIZE, baseline.y - TEXT_SIZE, TEXT_SIZE, TEXT_SIZE), false)
