extends "res://tests/smoke_test_base.gd"

## Pinch-to-zoom on QuantumField3D (#177): two-finger span changes camera distance
## within clamps; a single finger leaves it alone.

func _init() -> void:
	call_deferred("_run")


func _touch(pressed: bool, pos: Vector2, idx: int) -> InputEventScreenTouch:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.pressed = pressed
	ev.position = pos
	return ev


func _drag(pos: Vector2, idx: int) -> InputEventScreenDrag:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = pos
	return ev


func _run() -> void:
	var field = load("res://Core/Visualization/QuantumField3D.gd").new()
	root.add_child(field)
	await process_frame
	field.size = Vector2(1080, 2400)
	var base: float = field._cam.position.length()

	# one finger: no zoom
	field._input(_touch(true, Vector2(500, 500), 0))
	field._input(_drag(Vector2(600, 700), 0))
	_check(is_equal_approx(field._cam.position.length(), base), "single finger leaves distance alone")
	_check(not field.is_pinching(), "single finger is not a pinch")

	# second finger down, then spread: zoom in
	field._input(_touch(true, Vector2(700, 500), 1))
	_check(field.is_pinching(), "second finger starts a pinch")
	field._input(_drag(Vector2(400, 500), 0))   # span 200 -> 300
	var d1: float = field._cam.position.length()
	_check(d1 < base, "spreading zooms in (camera closer)")

	# huge spread clamps at the minimum
	field._input(_drag(Vector2(-4000, 500), 0))
	_check(absf(field._cam.position.length() - base * field.CAM_DIST_MIN) < 0.01, "zoom-in clamps at CAM_DIST_MIN")

	# pinch together clamps at the maximum
	field._input(_drag(Vector2(690, 500), 0))   # span 4700 -> 10 (spans <= 1px are ignored)
	_check(absf(field._cam.position.length() - base * field.CAM_DIST_MAX) < 0.01, "zoom-out clamps at CAM_DIST_MAX")

	# lifting every finger clears the pinch
	field._input(_touch(false, Vector2(700, 500), 1))
	field._input(_touch(false, Vector2(700, 500), 0))
	_check(not field.is_pinching(), "all fingers up ends the pinch")
	_finish("pinch zoom")
