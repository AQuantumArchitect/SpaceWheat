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
	var FFL = load("res://Core/Visualization/FieldForceLayout.gd")
	var f = Field.new()
	# The graph's centre of mass is the pivot origin, so the pivot needs no offset and a
	# rotation spins the cloud about its own centre.
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	f._pivot = pivot
	f._cam = cam
	f._set_orbit_anchor(Vector3.ZERO)
	_check(pivot.position.is_equal_approx(f.PIVOT_BASE), "the pivot sits at its base")
	_check(cam.position.is_equal_approx(f.CAM_BASE), "the camera is unshifted (framing unchanged)")
	var world_before: Vector3 = pivot.transform.origin
	pivot.rotate_object_local(Vector3.UP, 0.7)
	pivot.rotate_object_local(Vector3.RIGHT, 0.4)
	_check(pivot.transform.origin.is_equal_approx(world_before), "orbit leaves the pivot in place")

	# n >= 1: the force step leaves the centre of mass on the pivot origin.
	for n in [1, 2, 4, 7]:
		var nodes: Array = []
		var pos := {}
		for i in range(n):
			nodes.append({"id": i, "size": 0.8, "centre": 0.5, "ties": {}, "news": 0.0, "phase": 0.0})
			pos[i] = FFL.seed_position("OrbitBiome", i, f.R)
		FFL.settle(nodes, pos, f.R, "OrbitBiome")
		var c := Vector3.ZERO
		for i in range(n):
			c += pos[i]
		_check((c / float(n)).length() < 1e-4, "n=%d rendered centroid sits on the pivot" % n)
	f.free(); pivot.free(); cam.free()
	_finish("orbit centroid")
