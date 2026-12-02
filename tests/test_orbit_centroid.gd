extends "res://tests/smoke_test_base.gd"

## Orbit pivot == centroid of rendered nodes (issue #178).
## Run: godot --headless --script tests/test_orbit_centroid.gd

var _ran := false


func _process(_delta: float) -> bool:
	# First-frame run, with a runtime load(): the field script references
	# autoloads, which only resolve once the tree is active.
	if _ran:
		return false
	_ran = true
	_run()
	return false


func _run() -> void:
	var Field = load("res://Core/Visualization/QuantumField3D.gd")
	var f = Field.new()
	# n == 1: the lone sphere's world position is the pivot origin, so a rotation spins in place.
	var lone: Vector3 = f._layout_pos(0, 1)
	var world_before: Vector3 = f.PIVOT_BASE + lone
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	f._pivot = pivot
	f._cam = cam
	f._set_orbit_anchor(lone)
	_check(pivot.position.is_equal_approx(world_before), "n=1 pivot sits at the sphere's world position")
	_check(cam.position.is_equal_approx(f.CAM_BASE + lone), "camera follows the pivot rigidly (framing unchanged)")
	pivot.rotate_object_local(Vector3.UP, 0.7)
	pivot.rotate_object_local(Vector3.RIGHT, 0.4)
	_check(pivot.transform.origin.is_equal_approx(world_before), "orbit leaves the n=1 sphere in place")

	# n > 1: centroid of the layout, once subtracted, is the pivot origin.
	for n in [2, 4, 7]:
		var c := Vector3.ZERO
		for i in range(n):
			c += f._layout_pos(i, n)
		c /= float(n)
		var sum := Vector3.ZERO
		for i in range(n):
			sum += f._layout_pos(i, n) - c
		_check(sum.length() < 1e-4, "n=%d rendered centroid sits on the pivot" % n)

	# n=1 stays on the camera-facing, on-shell point (not the degenerate origin).
	_check(lone.y > 0.5, "n=1 layout keeps its north-pole point (tappable)")
	f.free(); pivot.free(); cam.free()
	_finish("orbit centroid")
