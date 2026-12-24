class_name FieldWaterfall
extends MeshInstance3D

## The record extruded behind the graph: one vine per row along one fixed time axis, a
## second reader of FieldHistory's `frames` and `marks`. A vine is the node's path through the
## force layout, half-width from its north population, brightness from its purity, a diamond
## where it was struck (coloured by the pole), and a thin dark strand wherever it was not
## attended or not recorded. Vertices are the recorded pivot-local positions; the shader adds
## the time offset and the ribbon width in world space, so orbiting turns the graph and never
## time. `build` is pure; `update` is the per-tick entry.
##
## A row is its pair of poles, not its register id: a Cull packs the register list and a
## seating relabels a register, so vines, heads and strikes are all joined by `row_key`.
## Registers holding one pair are told apart by their order among themselves. When their number
## changes the record does not say which is which, so every one of them starts a new vine.
##
## Vertex attributes: VERTEX = recorded position, UV.x = t - t_base, UV.y = half-width along
## the camera's right, UV2.x = half-height along its up (diamonds only), COLOR = ink.

const SAMPLE_DEPTH := 0.006        # world units between kept frames, in every tier
const DRAW_EVERY := 5              # draw one kept frame in five, on a t-aligned grid per tier
const MAX_DRAW_FRAMES := 1024      # cap on grid-picked frames per graph (DRAW_EVERY doubles past it)
const REBUILD_FRAMES := 12         # live: rebuild the vine mesh at most every N rendered frames
const W_MIN := 0.012               # half-width of a lit vine at p0 = 0
const W_MAX := 0.06                # half-width of a lit vine at p0 = 1
const W_DARK := 0.008              # half-width of a dark strand (never read from p0)
const MARK_HALF := 0.07            # strike diamond half-size
const LIT_DIM := Color(0.45, 0.50, 0.62, 0.85)    # lit ink at purity 0
const LIT_BRIGHT := Color(0.96, 0.86, 0.52, 0.95) # lit ink at purity 1
const DARK_INK := Color(0.10, 0.11, 0.15, 0.70)   # unattended / unrecorded: dark, never absent
const NORTH_INK := Color(0.28, 0.94, 0.88)        # strike that fell north
const SOUTH_INK := Color(0.62, 0.52, 1.0)         # strike that fell south
const STRIKE_INK := Color(1.0, 0.58, 0.32)        # strike whose label matches neither pole
const FADE_FAR := 14.0             # depth at which old vines reach MIN_ALPHA
const FADE_NEAR := 1.0             # vines in front of the playhead slice fade out over this depth
const MIN_ALPHA := 0.25            # dark and old stay visible
const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, world_vertex_coords, shadows_disabled;

uniform vec3 time_axis;
uniform vec3 side_axis;      // camera right, world
uniform vec3 up_axis;        // camera up, world
uniform float now_rel;       // session clock - t_base
uniform float camera_depth;
uniform vec4 tier_end;       // max age of tiers 0..3 (1e30 for the last)
uniform vec4 tier_rate;      // world units per sim-second in tiers 0..3
uniform float fade_far;
uniform float fade_near;
uniform float min_alpha;
varying float v_depth;

float depth_of_age(float age) {
	float d = 0.0;
	float start = 0.0;
	for (int i = 0; i < 4; i++) {
		d += (clamp(age, start, tier_end[i]) - start) * tier_rate[i];
		start = tier_end[i];
	}
	return d;
}

void vertex() {
	v_depth = depth_of_age(max(now_rel - UV.x, 0.0)) - camera_depth;
	VERTEX += time_axis * v_depth + side_axis * UV.y + up_axis * UV2.x;
}

void fragment() {
	float far_fade = 1.0 - clamp(v_depth / fade_far, 0.0, 1.0);
	float near_fade = clamp(1.0 + v_depth / fade_near, 0.0, 1.0);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * max(min_alpha, far_fade) * near_fade;
}
"""

var time_axis := Vector3.FORWARD   # set once by the field
var camera_depth := 0.0
var report: Dictionary = {}        # the last build's report
var head_log: Array = []           # last _draw_heads: [{key, kind, from, to, lit}]
var builds := 0
var build_us_last := 0
var build_us_max := 0
var _mat: ShaderMaterial
var _vines: ArrayMesh
var _heads: MeshInstance3D         # child, ImmediateMesh, same material
var _ink: Dictionary = {}          # row key -> {hw, color} of the row's last lit sample
var _built_graph := ""
var _built_revision := -1
var _t_base := 0.0                 # session clock at the last build; UV.x = t - _t_base
var _frames_since_build := 0


func _init() -> void:
	_vines = ArrayMesh.new()
	mesh = _vines
	_mat = ShaderMaterial.new()
	_mat.shader = Shader.new()
	_mat.shader.code = SHADER_CODE
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader moves vertices far from the mesh's box along the axis.
	extra_cull_margin = 64.0
	_heads = MeshInstance3D.new()
	_heads.mesh = ImmediateMesh.new()
	_heads.material_override = _mat
	_heads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_heads.extra_cull_margin = 64.0
	add_child(_heads)
	var ends := Vector4.ZERO
	var rates := Vector4.ZERO
	var table := tier_table()
	for i in range(mini(table.size(), 4)):
		ends[i] = minf(float(table[i][0]), 1.0e30)
		rates[i] = float(table[i][1])
	_mat.set_shader_parameter("tier_end", ends)
	_mat.set_shader_parameter("tier_rate", rates)


## [[end_age, world units per sim-s], ...] youngest first: the one source of the depth map.
## Each tier's kept frames are SAMPLE_DEPTH apart.
static func tier_table() -> Array:
	var table: Array = []
	for tier in FieldHistory.THIN_TIERS:
		table.append([float(tier[0]), SAMPLE_DEPTH / float(tier[1])])
	return table


## How far back a moment `age` sim-s old lies. The CPU twin of the shader's map.
static func depth_of_age(age: float) -> float:
	var depth := 0.0
	var start := 0.0
	for tier in tier_table():
		var end: float = tier[0]
		depth += (clampf(age, start, end) - start) * float(tier[1])
		start = end
	return depth


static func tier_spacing(age: float) -> float:
	for tier in FieldHistory.THIN_TIERS:
		if float(tier[0]) >= age:
			return float(tier[1])
	return float(FieldHistory.THIN_TIERS.back()[1])


## The one name of a row: what its vine, its head and its report entries are keyed by.
## `twin` of `twins` as `FieldHistory.stamp_twins` counts them; a pair held once is just itself.
static func row_key(north: String, south: String, twin := 0, twins := 1) -> String:
	var pair := "%s/%s" % [north, south]
	return pair if twins == 1 else "%s#%d/%d" % [pair, twin, twins]


## The key of a recorded row or of a head.
static func _key_of(row: Dictionary) -> String:
	return row_key(str(row.north), str(row.south), int(row.get("twin", 0)),
			int(row.get("twins", 1)))


## The drawn frame indices, oldest first: both ends of the record and of every run, every frame
## where a row turns dark or lit or changes register, and one per cell of a grid of `every` tier
## spacings laid on absolute time, so the drawn set does not shimmer as the clock advances.
## `tally.grid` counts the picks the grid alone asked for, the only ones `every` can thin.
static func pick_frames(frames: Array, now: float, every: int,
		tally: Dictionary = {}) -> PackedInt32Array:
	tally.grid = 0
	var out := PackedInt32Array()
	var n := frames.size()
	var last_t := 0.0
	var held_before := false   # this frame holds the rows the one before it held
	for i in range(n):
		var frame: Dictionary = frames[i]
		var t := float(frame.t)
		var held_after := i + 1 < n and _same_rows(frame.rows, frames[i + 1].rows)
		var keep := i == 0 or i == n - 1 or not bool(frame.join) or not bool(frames[i + 1].join) \
				or not held_before or not held_after
		held_before = held_after
		if not keep:
			# EPS: the clock is a sum of steps, and a stamp on a cell edge must not flicker.
			var cell := float(every) * tier_spacing(now - t)
			keep = floori((t + FieldHistory.EPS) / cell) != floori((last_t + FieldHistory.EPS) / cell)
			if keep:
				tally.grid += 1
		if keep:
			out.append(i)
			last_t = t
	return out


## The same rows in the same registers.
static func _same_rows(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for reg in a:
		if not b.has(reg) or a[reg].north != b[reg].north or a[reg].south != b[reg].south \
				or a[reg].get("twin", 0) != b[reg].get("twin", 0) \
				or a[reg].get("twins", 1) != b[reg].get("twins", 1):
			return false
	return true


## The mesh being built. Members, so that an append is in place.
class Buffers:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var i := PackedInt32Array()


## The graph's whole record as triangles, and what was drawn:
## {arrays: Mesh.ARRAY_MAX slots, report, ink: row key -> the last lit sample's {hw, color}}.
## Every `reg` and `registers`/`last` key in the report is a `row_key`.
## Pure: reads no node, camera or clock.
static func build(frames: Array, marks: Array, graph: String, now: float) -> Dictionary:
	var every := DRAW_EVERY
	var tally := {}
	var picked := pick_frames(frames, now, every, tally)
	# Only the grid's own picks can be thinned; the forced keeps are never dropped.
	while int(tally.grid) > MAX_DRAW_FRAMES:
		every *= 2
		picked = pick_frames(frames, now, every, tally)

	var mesh_data := Buffers.new()
	var out := {
		"graph": graph, "now": now, "t_base": now,
		"frames": frames.size(), "drawn": picked.size(), "every": every,
		"vertices": 0, "indices": 0, "depth_total": 0.0, "oldest_t": now,
		"registers": {}, "dark": [], "strikes": [], "strikes_unplaced": 0,
		"spans": [], "last": {},
	}
	var ink := {}
	if not frames.is_empty():
		out.oldest_t = float(frames[0].t)
		out.depth_total = depth_of_age(now - float(frames[0].t))
		var vines := {}   # row key -> [[index into picked, row]], in order of first appearance
		for k in range(picked.size()):
			for row in frames[picked[k]].rows.values():
				var key := _key_of(row)
				if not vines.has(key):
					vines[key] = []
				vines[key].append([k, row])
		for key in vines:
			_build_vine(mesh_data, out, ink, frames, picked, key, vines[key], now)
		_build_strikes(mesh_data, out, frames, marks, graph, now)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = mesh_data.v
	arrays[Mesh.ARRAY_COLOR] = mesh_data.c
	arrays[Mesh.ARRAY_TEX_UV] = mesh_data.uv
	arrays[Mesh.ARRAY_TEX_UV2] = mesh_data.uv2
	arrays[Mesh.ARRAY_INDEX] = mesh_data.i
	out.vertices = mesh_data.v.size()
	out.indices = mesh_data.i.size()
	return {"arrays": arrays, "report": out, "ink": ink}


## One row over the drawn frames that hold it (`held`). Every frame where a row's presence,
## register or run changes is drawn, so two neighbouring drawn frames that both hold it, the
## later one joined, held it throughout.
static func _build_vine(mesh_data: Buffers, out: Dictionary, ink: Dictionary, frames: Array,
		picked: PackedInt32Array, key: String, held: Array, now: float) -> void:
	var tally := {"samples": 0, "lit_segments": 0, "dark_segments": 0, "points": 0}
	out.registers[key] = tally
	var run: Array = []        # [{t, pos, hw, color}] of the open lit run
	var last: Dictionary = {}  # the latest lit sample
	var previous := -2         # index into picked of the sample before
	for entry in held:
		var k: int = entry[0]
		var i := picked[k]
		var frame: Dictionary = frames[i]
		var sample := _sample(float(frame.t), entry[1])
		if not (previous == k - 1 and bool(frame.join)):
			_flush_run(mesh_data, out, tally, run, key, now)
			run = []
			if not last.is_empty():
				_dark(mesh_data, out, tally, key, "gap", last.t, last.pos, sample.t, sample.pos, now)
			elif i > 0:
				_dark(mesh_data, out, tally, key, "lead", float(frames[0].t), sample.pos,
						sample.t, sample.pos, now)
		run.append(sample)
		tally.samples += 1
		last = sample
		previous = k
	_flush_run(mesh_data, out, tally, run, key, now)

	var newest := float(frames.back().t)
	var lit_at_newest := previous == picked.size() - 1   # the newest frame is always drawn
	if not lit_at_newest:
		_dark(mesh_data, out, tally, key, "tail", last.t, last.pos, newest, last.pos, now)
	var at: Vector3 = last.pos
	out.last[key] = {"t": last.t if lit_at_newest else newest, "pos": _xyz(at),
			"lit_at_newest": lit_at_newest}
	ink[key] = {"hw": last.hw, "color": last.color}


static func _sample(t: float, row: Dictionary) -> Dictionary:
	var purity := clampf(Vector3(row.x, row.y, row.z).length(), 0.0, 1.0)
	return {
		"t": t,
		"pos": Vector3(row.lx, row.ly, row.lz),
		"hw": W_MIN + (W_MAX - W_MIN) * clampf(float(row.p0), 0.0, 1.0),
		"color": LIT_DIM.lerp(LIT_BRIGHT, purity),
	}


static func _flush_run(mesh_data: Buffers, out: Dictionary, tally: Dictionary, run: Array,
		key: String, now: float) -> void:
	if run.is_empty():
		return
	var first: int = mesh_data.v.size()
	if run.size() == 1:
		var only: Dictionary = run[0]
		_diamond(mesh_data, only.pos, only.t - now, only.hw, only.color)
		tally.points += 1
		_span(out, "point", key, first, mesh_data, only.t, only.t)
		return
	for j in range(run.size()):
		var sample: Dictionary = run[j]
		_vertex(mesh_data, sample.pos, sample.t - now, sample.hw, 0.0, sample.color)
		_vertex(mesh_data, sample.pos, sample.t - now, -sample.hw, 0.0, sample.color)
		if j > 0:
			_quad_indices(mesh_data, first + 2 * (j - 1))
			tally.lit_segments += 1
	_span(out, "lit", key, first, mesh_data, run[0].t, run.back().t)


static func _dark(mesh_data: Buffers, out: Dictionary, tally: Dictionary, key: String,
		kind: String, t0: float, from: Vector3, t1: float, to: Vector3, now: float) -> void:
	var first: int = mesh_data.v.size()
	_vertex(mesh_data, from, t0 - now, W_DARK, 0.0, DARK_INK)
	_vertex(mesh_data, from, t0 - now, -W_DARK, 0.0, DARK_INK)
	_vertex(mesh_data, to, t1 - now, W_DARK, 0.0, DARK_INK)
	_vertex(mesh_data, to, t1 - now, -W_DARK, 0.0, DARK_INK)
	_quad_indices(mesh_data, first)
	tally.dark_segments += 1
	out.dark.append({"reg": key, "kind": kind, "t0": t0, "t1": t1})
	_span(out, "dark", key, first, mesh_data, t0, t1)


## A diamond where each strike of this graph fell, on the struck row's recorded place (see
## `_struck_row`).
static func _build_strikes(mesh_data: Buffers, out: Dictionary, frames: Array, marks: Array,
		graph: String, now: float) -> void:
	var eps := FieldHistory.EPS
	for mark in marks:
		var t := float(mark.t)
		if str(mark.graph) != graph or t < float(frames[0].t) - eps or t > now + eps:
			continue
		var lo := 0
		var hi := frames.size()
		while lo < hi:
			var mid := (lo + hi) >> 1
			if float(frames[mid].t) <= t + eps:
				lo = mid + 1
			else:
				hi = mid
		var row := _struck_row(frames, lo, str(mark.reg), str(mark.label))
		if row.is_empty():
			out.strikes_unplaced += 1
			continue
		var pole := "other"
		var color := STRIKE_INK
		if str(mark.label) == str(row.north):
			pole = "north"
			color = NORTH_INK
		elif str(mark.label) == str(row.south):
			pole = "south"
			color = SOUTH_INK
		var key := _key_of(row)
		var first: int = mesh_data.v.size()
		_diamond(mesh_data, Vector3(row.lx, row.ly, row.lz), t - now, MARK_HALF, color)
		out.strikes.append({"reg": key, "t": t, "pole": pole, "depth": depth_of_age(now - t)})
		_span(out, "strike", key, first, mesh_data, t, t)


## The row a strike fell on, from the latest frame at the strike (`after` - 1) and the one
## after it. The mark names a register id, which a Cull or a seating may have handed to another
## row, so the outcome emoji decides: the row that has it as a pole. A label that is no pole of
## either frame is drawn only on what the register held at the strike, never on a later row.
static func _struck_row(frames: Array, after: int, reg: String, label: String) -> Dictionary:
	for i in [after - 1, after]:
		if i < 0 or i >= frames.size():
			continue
		var rows: Dictionary = frames[i].rows
		if rows.has(reg) and (label == str(rows[reg].north) or label == str(rows[reg].south)):
			return rows[reg]
		for row in rows.values():
			if label == str(row.north) or label == str(row.south):
				return row
	if after > 0 and frames[after - 1].rows.has(reg):
		return frames[after - 1].rows[reg]
	return {}


static func _vertex(mesh_data: Buffers, pos: Vector3, rel_t: float, side: float, up: float,
		color: Color) -> void:
	mesh_data.v.append(pos)
	mesh_data.uv.append(Vector2(rel_t, side))
	mesh_data.uv2.append(Vector2(up, 0.0))
	mesh_data.c.append(color)


## Two triangles over the four vertices from `first`: a pair at one time, then a pair at the next.
static func _quad_indices(mesh_data: Buffers, first: int) -> void:
	for offset in [0, 1, 2, 2, 1, 3]:
		mesh_data.i.append(first + offset)


static func _diamond(mesh_data: Buffers, pos: Vector3, rel_t: float, half: float,
		color: Color) -> void:
	var first: int = mesh_data.v.size()
	_vertex(mesh_data, pos, rel_t, half, 0.0, color)
	_vertex(mesh_data, pos, rel_t, 0.0, half, color)
	_vertex(mesh_data, pos, rel_t, -half, 0.0, color)
	_vertex(mesh_data, pos, rel_t, 0.0, -half, color)
	for offset in [0, 1, 2, 0, 2, 3]:
		mesh_data.i.append(first + offset)


static func _span(out: Dictionary, kind: String, key: String, first: int, mesh_data: Buffers,
		t0: float, t1: float) -> void:
	out.spans.append({"kind": kind, "reg": key, "first_vertex": first,
			"vertex_count": mesh_data.v.size() - first, "t0": t0, "t1": t1})


static func _xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


## Once per rendered frame. `heads` is [{north, south, twin, twins, pos, lit}], one per live
## node of the drawn graph, its twins stamped by `FieldHistory.stamp_twins`.
## An orbit only moves `transform`; in the past only the depth moves.
func update(history: FieldHistory, now: float, pivot: Node3D, cam: Camera3D, heads: Array) -> void:
	transform = pivot.transform
	var graph := history.drawn_graph
	camera_depth = depth_of_age(now - history.playhead_s) if history.is_past() else 0.0
	_frames_since_build += 1
	if graph != _built_graph or (history.revision != _built_revision
			and (_frames_since_build >= REBUILD_FRAMES or history.is_past())):
		_rebuild(history, graph, now)
	_set_uniforms(now, cam)
	_draw_heads(heads, now)


func reset() -> void:
	_vines.clear_surfaces()
	(_heads.mesh as ImmediateMesh).clear_surfaces()
	report = {}
	head_log = []
	_ink = {}
	_built_graph = ""
	_built_revision = -1
	camera_depth = 0.0
	builds = 0
	build_us_last = 0
	build_us_max = 0
	_frames_since_build = 0


func _rebuild(history: FieldHistory, graph: String, now: float) -> void:
	var began := Time.get_ticks_usec()
	var built := build(history.frames.get(graph, []), history.marks, graph, now)
	_vines.clear_surfaces()
	report = built.report
	_ink = built.ink
	if int(report.vertices) > 0:
		_vines.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, built.arrays)
	_t_base = now
	_built_graph = graph
	_built_revision = history.revision
	_frames_since_build = 0
	builds += 1
	build_us_last = Time.get_ticks_usec() - began
	build_us_max = maxi(build_us_max, build_us_last)


func _set_uniforms(now: float, cam: Camera3D) -> void:
	var view := cam.global_transform.basis
	_mat.set_shader_parameter("time_axis", time_axis)
	_mat.set_shader_parameter("side_axis", view.x)
	_mat.set_shader_parameter("up_axis", view.y)
	_mat.set_shader_parameter("now_rel", now - _t_base)
	_mat.set_shader_parameter("camera_depth", camera_depth)
	_mat.set_shader_parameter("fade_far", FADE_FAR)
	_mat.set_shader_parameter("fade_near", FADE_NEAR)
	_mat.set_shader_parameter("min_alpha", MIN_ALPHA)


## Every live node has a line to its orb: a bridge from its last drawn point, or, when the record
## never held it, a dark strand down the whole record at the orb.
func _draw_heads(heads: Array, now: float) -> void:
	var lines := _head_lines(heads)
	var out := _heads.mesh as ImmediateMesh
	out.clear_surfaces()
	head_log = []
	if lines.is_empty():
		return
	out.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for line in lines:
		var ends := [[line.from, float(line.t0) - _t_base], [line.to, now - _t_base]]
		for corner in [[0, 1.0], [0, -1.0], [1, 1.0], [1, 1.0], [0, -1.0], [1, -1.0]]:
			var end: Array = ends[corner[0]]
			out.surface_set_color(line.color)
			out.surface_set_uv(Vector2(end[1], float(line.hw) * float(corner[1])))
			out.surface_set_uv2(Vector2.ZERO)
			out.surface_add_vertex(end[0])
		head_log.append({"key": line.key, "kind": line.kind, "from": _xyz(line.from),
				"to": _xyz(line.to), "lit": line.lit})
	out.surface_end()


## [{key, kind, from, to, t0, lit, hw, color}] for the heads, against the last build.
func _head_lines(heads: Array) -> Array:
	var lines: Array = []
	if int(report.get("frames", 0)) == 0:
		return lines
	for head in heads:
		var key := _key_of(head)
		var to: Vector3 = head.pos
		var line := {"key": key, "kind": "unrecorded", "from": to, "to": to,
				"t0": float(report.oldest_t), "lit": false, "hw": W_DARK, "color": DARK_INK}
		if report.last.has(key):
			var last: Dictionary = report.last[key]
			line.kind = "bridge"
			line.from = Vector3(last.pos[0], last.pos[1], last.pos[2])
			line.t0 = float(last.t)
			if bool(last.lit_at_newest) and bool(head.lit):
				line.lit = true
				line.hw = float(_ink[key].hw)
				line.color = _ink[key].color
		lines.append(line)
	return lines
