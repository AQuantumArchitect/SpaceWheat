extends MeshInstance3D
## One line batch for the shown graph. The camera supplies the depth axis
## after each orbit. The live force layout supplies the face, even in review.
const History = preload("res://Core/Visualization/FieldHistory.gd")
const DEPTH := 5.0
const SPAN := 2.0
const SOUTH := Color(0.62, 0.52, 1.0)
const NORTH := Color(0.28, 0.94, 0.88)
const STRIKE := Color(1.0, 0.58, 0.32)
const STORY := Color(0.81, 0.68, 1.0)

var _lines := ImmediateMesh.new()
var _revision := -1
var _stamp := -1
var _basis := Basis.IDENTITY
var _drawing := false
var _positions := PackedVector3Array()


func _init() -> void:
	mesh = _lines
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.vertex_color_use_as_albedo = true
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material_override = ink
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func reset() -> void:
	_lines.clear_surfaces()
	_revision = -1


func _line(a: Vector3, b: Vector3, color: Color) -> void:
	if not _drawing:
		_lines.surface_begin(Mesh.PRIMITIVE_LINES)
		_drawing = true
	_lines.surface_set_color(color)
	_lines.surface_add_vertex(a)
	_lines.surface_add_vertex(b)


static func vector(r: Dictionary) -> Vector3:
	return Vector3(r.x, r.y, r.z)


func project(history: History, bubbles: Array, pivot: Node3D, camera: Camera3D, radius: float) -> void:
	transform = pivot.transform
	var axes := pivot.basis.inverse() * camera.basis
	var stamp := floori((history.cursor_s + History.EPS) / History.STEP)
	# A large live skip can leave several frames of pending force steps.
	var moved := _positions.size() != bubbles.size()
	_positions.resize(bubbles.size())
	for i in range(bubbles.size()):
		var pos: Vector3 = bubbles[i].pos
		moved = moved or pos != _positions[i]
		_positions[i] = pos
	if not moved and _revision == history.revision and _stamp == stamp and axes == _basis:
		return
	_revision = history.revision
	_stamp = stamp
	_basis = axes
	_lines.clear_surfaces()
	_drawing = false
	var depth := -axes.z * DEPTH / SPAN
	var face := {}
	for b in bubbles:
		face[str(b.reg)] = b.pos
	var newer := {}
	var connected := false
	for i in range(history.frames.size() - 1, -1, -1):
		var frame := history.frames[i]
		var age := history.cursor_s - float(frame.t)
		if age < -History.EPS:
			continue
		if age > SPAN:
			break
		var current := {}
		for key in frame.readings:
			if not face.has(key):
				continue
			var r: Dictionary = frame.readings[key]
			var tip: Vector3 = face[key] + depth * age + vector(r) * radius
			var color := SOUTH.lerp(NORTH, float(r.p0))
			color.a = 0.85 - 0.70 * age / SPAN
			if connected and newer.has(key):
				_line(newer[key], tip, color)
			else:
				_line(tip - axes.x * 0.024, tip + axes.x * 0.024, color)
			current[key] = tip
		newer = current
		connected = frame.join
	for mark in history.marks:
		var age := history.cursor_s - float(mark.t)
		if age < -History.EPS or age > SPAN or (mark.graph != "" and mark.graph != history.graph):
			continue
		var story: bool = mark.kind == "story"
		for key in face:
			if not story and int(key) != mark.reg:
				continue
			var centre: Vector3 = face[key] + depth * age
			var dx := axes.x * (0.045 if story else 0.09)
			var dy := axes.y * (0.045 if story else 0.09)
			_line(centre - dx, centre + dx, STORY if story else STRIKE)
			_line(centre - dy, centre + dy, STORY if story else STRIKE)
	if _drawing:
		_lines.surface_end()


## Draw the historical face in the reticle. Never substitute a live state,
## pair, badge or trajectory when a register was dark at the cursor.
func paint_face(canvas: Control, history: History, bubbles: Array, camera: Camera3D,
		radius: float, selected: int) -> void:
	var data := history.at_cursor()
	var font := canvas.get_theme_default_font()
	for b in bubbles:
		var centre: Vector3 = global_transform * b.pos
		if camera.is_position_behind(centre):
			continue
		var screen := camera.unproject_position(centre)
		var edge := camera.unproject_position(centre + camera.global_transform.basis.x * radius)
		var rad := maxf(12.0, screen.distance_to(edge))
		var r: Dictionary = data.get(str(b.reg), {})
		var color := Color(0.48, 0.52, 0.60)
		if not r.is_empty():
			color = SOUTH.lerp(NORTH, float(r.p0))
		canvas.draw_circle(screen, rad, Color(0.07, 0.09, 0.14, 0.72))
		canvas.draw_arc(screen, rad, 0, TAU, 40, color, 1.8, true)
		if int(b.grid_pos.x) == selected:
			canvas.draw_arc(screen, rad + 5.0, 0, TAU, 40, Color.GOLD, 2.0, true)
		if r.is_empty():
			canvas.draw_string(font, screen + Vector2(-5, 6), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, color)
			continue
		var tip := camera.unproject_position(centre + global_transform.basis * vector(r) * radius)
		canvas.draw_line(screen, tip, color, 2.0, true)
		canvas.draw_circle(tip, 3.5, Color.WHITE)
		for north in [true, false]:
			var tex := EmojiRegistry.shared().get_texture(r.north if north else r.south)
			if tex:
				var pos := screen + Vector2(0, (-1 if north else 1) * (rad + 13.0))
				canvas.draw_texture_rect(tex, Rect2(pos - Vector2.ONE * 10.0, Vector2.ONE * 20.0), false)
		if int(b.grid_pos.x) == selected:
			canvas.draw_string(font, screen + Vector2(rad + 8.0, 6.0), "%.0f%% N" % (float(r.p0) * 100.0),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
