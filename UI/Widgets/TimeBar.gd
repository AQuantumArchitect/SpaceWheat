class_name TimeBar
extends Control

## The middle of the strip is the scrubber. ClockSpeedRow and MULTI keep
## their own hitboxes on either side, including after a tablet resize.
const GOLD := UIStyleFactory.COLOR_ACCENT_GOLD
const LIGHT := Color(0.44, 0.92, 0.86)
const STORY := Color(0.81, 0.68, 1.0)
const STRIKE := Color(1.0, 0.58, 0.32)
const History = preload("res://Core/Visualization/FieldHistory.gd")

var _track := Rect2()
var _history: History
var _last_cursor := -1.0
var _revision := -1
var _rate := 0
var _held := false
var _text_size := 16
var _drag := false
var _finger := -1


func _ready() -> void:
	name = "TimeBar"
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_default_cursor_shape = Control.CURSOR_HSIZE
	resized.connect(queue_redraw)


func apply_tablet_metrics(floor_px: int, _hit: float) -> void:
	_text_size = maxi(16, floor_px)
	queue_redraw()


func _process(_delta: float) -> void:
	var shell = get_parent()
	if not is_visible_in_tree() or not "farm" in shell or not is_instance_valid(shell.farm) \
			or not "time_history" in shell.farm:
		_history = null
		_drag = false
		_finger = -1
		return
	var bars = shell.action_bar_manager
	if not bars or not bars.clock_speed_row or not bars.multi_select_row:
		return
	var left: float = bars.clock_speed_row.get_combined_minimum_size().x + 28.0
	var right: float = bars.multi_select_row.get_combined_minimum_size().x + 28.0
	var track := Rect2(left, 0, maxf(0.0, size.x - left - right), size.y)
	var history: History = shell.farm.time_history
	if history != _history or track != _track or history.cursor_s != _last_cursor \
			or history.revision != _revision or history.rate != _rate or _held != shell.paused:
		_history = history
		_track = track
		_last_cursor = history.cursor_s
		_revision = history.revision
		_rate = history.rate
		_held = shell.paused
		bars.clock_speed_row.set_review(history.historical(), _rate != 0)
		queue_redraw()


func _has_point(point: Vector2) -> bool:
	if _history == null or _history.now_s <= 0.0 or not _track.has_point(point):
		return false
	var stack = get_parent().overlay_stack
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
	var end := _track.end.x - 8.0
	var start := _track.position.x + 8.0
	if x >= end - 2.0 or end <= start:
		if _drag or _finger != -1:
			farm.transport_pause()
		else:
			farm.transport_now()
		return
	var seconds := _history.now_s * clampf(inverse_lerp(start, end, x), 0.0, 1.0)
	var nearest := 6.0
	for point in _history.points + _history.marks:
		if point.graph != "" and point.graph != _history.graph:
			continue
		var distance := absf(_x(point.t) - x)
		if distance < nearest and point.t < _history.now_s:
			nearest = distance
			seconds = point.t
	farm.transport_seek(seconds)


func _x(t: float) -> float:
	var fraction := t / _history.now_s if _history.now_s > 0.0 else 1.0
	return _track.position.x + 8.0 + fraction * (_track.size.x - 16.0)


func _draw() -> void:
	UIStyleFactory.draw_casing(self, Rect2(Vector2.ZERO, size),
		UIStyleFactory.CasingTone.STEEL, 2, true,
		UIStyleFactory.CasingEdge.TOP | UIStyleFactory.CasingEdge.BOTTOM)
	if _history == null or _track.size.x < 24.0:
		return
	var y := roundf(size.y * 0.70)
	var end := _track.end.x - 8.0
	draw_line(Vector2(_track.position.x + 8.0, y), Vector2(end, y), Color(0.11, 0.13, 0.18), 6.0)
	# Runs with at least one visible register. No fabricated ticks in gaps.
	var previous := -1.0
	for frame in _history.frames:
		if frame.readings.is_empty():
			previous = -1.0
			continue
		var x := _x(frame.t)
		var start := previous if previous >= 0.0 and frame.join else x - 1.0
		draw_line(Vector2(start, y), Vector2(x, y), LIGHT, 3.0)
		previous = x
	for point in _history.points:
		if point.graph == _history.graph and not point.readings.is_empty():
			draw_circle(Vector2(_x(point.t), y), 3.0, LIGHT)
	for mark in _history.marks:
		if mark.graph != "" and mark.graph != _history.graph:
			continue
		var x := _x(mark.t)
		var story: bool = mark.kind == "story"
		draw_line(Vector2(x, y - 7.0), Vector2(x, y + 6.0), STORY if story else STRIKE, 2.0)
	draw_circle(Vector2(end, y), 4.0, GOLD)
	var past := _history.historical()
	var head := _x(_history.cursor_s)
	draw_circle(Vector2(head, y), 6.0, Color(0.07, 0.08, 0.12))
	draw_circle(Vector2(head, y), 4.5, Color.WHITE if past else GOLD)
	var mode := "PAUSED" if _held else "LIVE"
	if past:
		mode = "HISTORY  %s" % ("HOLD" if _rate == 0 else "%+d×" % _rate)
	var label := "%s   %.2f s" % [mode, _history.cursor_s]
	if past and _history.at_cursor().is_empty():
		label += "   ?"
	var font := get_theme_default_font()
	var baseline := Vector2(_track.position.x + 6.0, y - 10.0)
	draw_string(font, baseline, label, HORIZONTAL_ALIGNMENT_LEFT, _track.size.x - 8.0, _text_size, LIGHT if past else GOLD)
	var mark := _history.nearby_mark()
	if not mark.is_empty():
		var width := _track.size.x - font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, _text_size).x - 24.0
		if width > 4.0 * _text_size:
			var strike: bool = mark.kind == "strike"
			var title := "Strike" if strike else str(mark.label)
			draw_string(font, Vector2(end - width, baseline.y), title, HORIZONTAL_ALIGNMENT_RIGHT,
				width - _text_size - 4.0 if strike else width, _text_size, STRIKE if strike else STORY)
			if strike:
				var tex := EmojiRegistry.shared().get_texture(str(mark.label))
				if tex:
					draw_texture_rect(tex, Rect2(end - _text_size, baseline.y - _text_size, _text_size, _text_size), false)
