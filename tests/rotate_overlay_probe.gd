extends SceneTree
## rotate_overlay_probe.gd — portrait/landscape show/hide rule for the rotate overlay (#182).
const Overlay := preload("res://Core/Settings/RotateOverlay.gd")

func _init() -> void:
	call_deferred("_run")

func _emit(check: String, data: Dictionary) -> void:
	data["check"] = check
	print("ROT " + JSON.stringify(data))

func _run() -> void:
	_emit("rule", {
		"portrait_mobile": Overlay.should_show(Vector2(720, 1280), true),
		"landscape_mobile": Overlay.should_show(Vector2(1280, 720), true),
		"square_mobile": Overlay.should_show(Vector2(800, 800), true),
		"portrait_desktop": Overlay.should_show(Vector2(720, 1280), false),
	})
	# Live node: resize flips visibility.
	var o: CanvasLayer = Overlay.new()
	o.mobile_web = true
	root.add_child(o)
	o.mobile_web = true  # _ready recomputes from the platform; force it
	root.size = Vector2i(720, 1280)
	o.refresh()
	var portrait: bool = o.is_showing()
	root.size = Vector2i(1280, 720)
	o.refresh()
	_emit("live", {"portrait": portrait, "landscape": o.is_showing()})
	Overlay.try_lock_landscape()  # must be a harmless no-op off the web
	quit(0)
