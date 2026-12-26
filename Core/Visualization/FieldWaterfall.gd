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
## The drawn frames are cut into blocks of BLOCK_FRAMES (`Cut`). A full block is sealed: built
## once, kept, and left alone as time passes (UV.x counts from a time base fixed per graph; only
## a uniform moves). Only the open tail after the last sealed block is rebuilt on new frames. A
## sealed block is rebuilt when FieldHistory says its span changed, at most one a frame.
##
## A block that is dropped is a stale block: on entering a graph the record behind the tail is
## cut into unbuilt blocks and filled under the same budget, so entry costs a tail and a block.
## Until the record behind it is built, a row's lead starts where the unbuilt record ends.
## Nothing older than the record's oldest frame is drawn: the shader discards it.
##
## Vertex attributes: VERTEX = recorded position, UV.x = t - t_base, UV.y = half-width along
## the camera's right, UV2.x = half-height along its up (diamonds only), COLOR = ink.

const SAMPLE_DEPTH := 0.006        # world units between kept frames, in every tier
const DRAW_EVERY := 5              # draw one kept frame in five, on a t-aligned grid per tier
const MAX_DRAW_FRAMES := 1024      # cap on grid-picked frames per graph (DRAW_EVERY doubles past it)
const REBUILD_FRAMES := 12         # live: rebuild the open tail at most every N rendered frames
const BLOCK_FRAMES := 64           # drawn frames in a sealed block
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
uniform float oldest_rel;    // the record's oldest stamp - t_base
varying float v_depth;
varying float v_time;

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
	v_time = UV.x;
	v_depth = depth_of_age(max(now_rel - UV.x, 0.0)) - camera_depth;
	VERTEX += time_axis * v_depth + side_axis * UV.y + up_axis * UV2.x;
}

void fragment() {
	if (v_time < oldest_rel - 0.001) {
		discard;
	}
	float far_fade = 1.0 - clamp(v_depth / fade_far, 0.0, 1.0);
	float near_fade = clamp(1.0 + v_depth / fade_near, 0.0, 1.0);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * max(min_alpha, far_fade) * near_fade;
}
"""

var time_axis := Vector3.FORWARD   # set once by the field
var camera_depth := 0.0
var head_log: Array = []           # last _draw_heads: [{key, kind, from, to, lit, grid_pos}]
var builds := 0                    # block meshes built, sealed and tail
var build_us_last := 0
var build_us_max := 0
## The last build's report, summed over the blocks. Assembled when read.
var report: Dictionary:
	get:
		return {} if _cut == null else _cut.report()
var _mat: ShaderMaterial
var _heads: MeshInstance3D         # child, ImmediateMesh, same material
var _cut: Cut = null               # the drawn graph's blocks
var _history: FieldHistory = null  # the record `_cut` was taken from
var _built_revision := -1
var _frames_since_build := 0


func _init() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = Shader.new()
	_mat.shader.code = SHADER_CODE
	_heads = _instance(ImmediateMesh.new())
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


## A child that draws one mesh of the record.
func _instance(drawn: Mesh) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = drawn
	out.material_override = _mat
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader moves vertices far from the mesh's box along the axis.
	out.extra_cull_margin = 64.0
	add_child(out)
	return out


## The key of a recorded row or of a head.
static func key_of(row: Dictionary) -> String:
	return row_key(str(row.north), str(row.south), int(row.get("twin", 0)),
			int(row.get("twins", 1)))


## The drawn frame indices in [start, stop), oldest first: both ends of the record and of every
## run, every frame where a row turns dark or lit or changes register, and one per cell of a grid
## of `every` tier spacings laid on absolute time, so the drawn set does not shimmer as the clock
## advances. A walk resumed at `start` is given `last_t`, the last frame drawn before it.
## `tally.grid` counts the picks the grid alone asked for, the only ones `every` can thin, and
## `tally.gridded` says which picks those are.
static func pick_frames(frames: Array, now: float, every: int, tally: Dictionary = {},
		start := 0, last_t := 0.0, stop := -1) -> PackedInt32Array:
	var gridded := PackedByteArray()
	var grid_picks := 0
	var walked_rows := 0
	var out := PackedInt32Array()
	var n := frames.size()
	var end := n if stop < 0 else stop
	# this frame holds the rows the one before it held
	var held_before := start > 0 and start < end \
			and FieldHistory.same_rows(frames[start - 1].rows, frames[start].rows)
	for i in range(start, end):
		var frame: Dictionary = frames[i]
		var t := float(frame.t)
		walked_rows += frame.rows.size()
		var held_after := i + 1 < n and FieldHistory.same_rows(frame.rows, frames[i + 1].rows)
		var keep := i == 0 or i == n - 1 or not bool(frame.join) or not bool(frames[i + 1].join) \
				or not held_before or not held_after
		held_before = held_after
		var by_grid := false
		if not keep:
			# EPS: the clock is a sum of steps, and a stamp on a cell edge must not flicker.
			var cell := float(every) * tier_spacing(now - t)
			keep = floori((t + FieldHistory.EPS) / cell) != floori((last_t + FieldHistory.EPS) / cell)
			by_grid = keep
		if keep:
			out.append(i)
			gridded.append(1 if by_grid else 0)
			grid_picks += 1 if by_grid else 0
			last_t = t
	tally.grid = grid_picks
	tally.gridded = gridded
	tally.walked_frames = maxi(end - start, 0)
	tally.walked_rows = walked_rows
	return out


## The mesh being built. Members, so that an append is in place.
class Buffers:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var i := PackedInt32Array()

	func arrays() -> Array:
		var out: Array = []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = v
		out[Mesh.ARRAY_COLOR] = c
		out[Mesh.ARRAY_TEX_UV] = uv
		out[Mesh.ARRAY_TEX_UV2] = uv2
		out[Mesh.ARRAY_INDEX] = i
		return out


## One graph's record as blocks: the sealed ones and the open tail. No node, camera or clock
## is read. A block is {buffers, part, carry, end, drawn, grid, every, stale, instance}, plus
## `unbuilt` (span known, not yet drawn) or `blind` (built while an older one was unbuilt):
## `end` is its last drawn frame (the seam, kept even when the record later thins it away),
## `carry` the latest lit sample of every row up to there, `part` its share of the report.
## Its span is (the block before's end, its own end]. A link between two drawn frames belongs
## to the later one's block, which repeats the earlier sample's vertices at the seam.
class Cut:
	var graph := ""
	var t_base := 0.0              # fixed for the graph; UV.x = t - t_base
	var every := DRAW_EVERY
	var sealed: Array = []
	var tail: Dictionary = {}
	var tail_dirty := false        # a rebuilt block handed the tail something new
	var dropped: Array = []        # mesh instances of blocks that are gone
	var coarsened := 0             # times the draw cap doubled `every` under sealed blocks
	var walked_frames := 0         # record frames the last tail build walked
	var walked_rows := 0           # and the register rows in them
	var now := 0.0                 # the clock at the last tail build
	var oldest_t := 0.0
	var frame_count := 0

	func _init(graph_name: String, base: float) -> void:
		graph = graph_name
		t_base = base
		now = base
		oldest_t = base

	## Build the open tail from the record as it is, sealing every block that has filled. When
	## `budgeted`, a first build cuts all but the newest frames into unbuilt blocks, by count of
	## record frames so nothing is walked, and `rebuild_stale` fills them one at a time.
	func sync(frames: Array, marks: Array, at: float, budgeted := false) -> int:
		var fresh := sealed.is_empty() and tail.is_empty()
		var built := 0
		now = at
		tail_dirty = false
		frame_count = frames.size()
		if frames.is_empty():
			clear()
			oldest_t = at
			return 0
		trim(float(frames[0].t))
		if fresh and budgeted:
			var chunk := BLOCK_FRAMES * every
			var cut_at := 0
			while frames.size() - cut_at > chunk + 2:
				sealed.append(_unbuilt(frames[cut_at + chunk - 1]))
				cut_at += chunk
		var lo := _lo(sealed.size())
		var start := FieldHistory._first_from(frames, lo + FieldHistory.EPS)
		var tally := {}
		var picked := FieldWaterfall.pick_frames(frames, at, every, tally, start, maxf(lo, 0.0))
		walked_frames = tally.walked_frames
		walked_rows = tally.walked_rows
		var from := 0
		# A block is sealed only on frames that can no longer change: its own, and the next one
		# drawn (which decides how its last sample is drawn) with a frame recorded after it.
		while picked.size() - from > BLOCK_FRAMES and picked[from + BLOCK_FRAMES] <= frames.size() - 3:
			var block := _build(frames, marks, sealed.size(), picked.slice(from, from + BLOCK_FRAMES),
					frames[picked[from + BLOCK_FRAMES - 1]], frames[picked[from + BLOCK_FRAMES]], false)
			block.grid = _count(tally.gridded, from, from + BLOCK_FRAMES)
			sealed.append(block)
			from += BLOCK_FRAMES
			built += 1
		var open := _build(frames, marks, sealed.size(), picked.slice(from), {}, {}, true)
		open.grid = _count(tally.gridded, from, picked.size())
		open.instance = tail.get("instance")
		open.lit = _by_key(frames.back())
		open.newest = float(frames.back().t)
		open.newest_rows = frames.back().rows
		tail = open
		built += 1
		# Only the grid's own picks can be thinned; the forced keeps are never dropped.
		var grid := int(tail.grid)
		var level := true
		for block in sealed:
			grid += int(block.grid)
			level = level and int(block.every) == every
		if grid > MAX_DRAW_FRAMES and level:
			every *= 2
			if fresh and not budgeted:
				clear()
			else:
				coarsened += 1
				for block in sealed:
					block.stale = "now"
					if block.get("unbuilt", false):
						block.every = every
			return built + sync(frames, marks, at, budgeted)
		return built

	## The record now begins at `oldest`: a block wholly older is dropped.
	func trim(oldest: float) -> void:
		oldest_t = oldest
		while not sealed.is_empty() and float(sealed[0].end.t) < oldest - FieldHistory.EPS:
			_drop(0)
			if not sealed.is_empty():
				sealed[0].stale = "now"

	## A block whose span is known and not yet drawn. It hands on the rows of its last frame.
	func _unbuilt(seam: Dictionary) -> Dictionary:
		var carry := {}
		var rows := _by_key(seam)
		for key in rows:
			carry[key] = FieldWaterfall._sample(float(seam.t), rows[key])
		return {"buffers": Buffers.new(), "part": _empty_part(), "carry": carry, "end": seam,
				"drawn": 0, "grid": 0, "every": every, "stale": "now", "uploaded": true,
				"instance": null, "unbuilt": true}

	static func _empty_part() -> Dictionary:
		return {"registers": {}, "dark": [], "strikes": [], "strikes_unplaced": 0, "spans": []}

	func unbuilt_count() -> int:
		return sealed.filter(func(block): return block.get("unbuilt", false)).size()

	## The stamp of the newest frame the tail was built from.
	func newest() -> float:
		return float(tail.get("newest", now))

	## The rows of that frame.
	func newest_rows() -> Dictionary:
		return tail.get("newest_rows", {})

	## The record changed between `t0` and `t1`: a sealed block whose span it touches is stale.
	## The tail is rebuilt from the record anyway.
	func changed(t0: float, t1: float, thinned: bool) -> void:
		for k in range(sealed.size()):
			if t1 > _lo(k) + FieldHistory.EPS and t0 <= float(sealed[k].end.t) + FieldHistory.EPS:
				if sealed[k].stale != "now":
					sealed[k].stale = "thin" if thinned else "now"

	## Rebuild the one stale block nearest `playhead`. A thinned block waits until the thinning
	## has moved past its span, so it is rebuilt once and not once per dropped frame.
	func rebuild_stale(history: FieldHistory, playhead: float) -> bool:
		var best := -1
		var best_away := INF
		for k in range(sealed.size()):
			var block: Dictionary = sealed[k]
			if block.stale == "":
				continue
			var lo := _lo(k)
			var hi := float(block.end.t)
			if block.stale == "thin" and history.thinning_inside(graph, lo, hi):
				continue
			var away := maxf(maxf(lo - playhead, playhead - hi), 0.0)
			if away < best_away:
				best = k
				best_away = away
		if best < 0:
			return false
		var waiting := unbuilt_count()
		var frames: Array = history.frames.get(graph, [])
		var seam: Dictionary = sealed[best].end
		var tally := {}
		var picked := _repick(frames, best, seam, tally)
		# A block thinned small is taken together with a neighbour that fits beside it, so the
		# blocks stay few: the newer one when it is clean, else the older one.
		var newer := best + 1
		if newer < sealed.size() and sealed[newer].stale == "":
			var whole := {}
			var both := _repick(frames, best, sealed[newer].end, whole)
			if both.size() <= BLOCK_FRAMES:
				seam = sealed[newer].end
				_drop(best)
				picked = both
				tally = whole
		if best > 0 and picked.size() < BLOCK_FRAMES and not sealed[best - 1].get("unbuilt", false) \
				and not (sealed[best - 1].stale == "thin"
				and history.thinning_inside(graph, _lo(best - 1), float(sealed[best - 1].end.t))):
			var whole := {}
			var both := _repick(frames, best - 1, seam, whole)
			if both.size() <= BLOCK_FRAMES:
				_drop(best - 1)
				best -= 1
				picked = both
				tally = whole
		seam = picked.back()
		var after := FieldHistory._first_from(frames, float(seam.t) + FieldHistory.EPS)
		var next: Dictionary = frames[after] if after < frames.size() else {}
		var grid := int(tally.grid)
		var was: Dictionary = sealed[best]
		var block := _build(frames, history.marks, best, picked, seam, next, false)
		block.grid = grid
		block.instance = was.get("instance")
		sealed[best] = block
		# The record is whole again: what was drawn without its older part is drawn again.
		# Counted, not read off `was`: a merge may have dropped the unbuilt block itself.
		if waiting > 0 and unbuilt_count() == 0:
			for other in sealed:
				if other.get("blind", false):
					other.stale = "now"
			if tail.get("blind", false):
				tail_dirty = true
		# Later blocks and the tail draw their dark from what this one hands on.
		if not _same_carry(was.carry, block.carry):
			if best + 1 < sealed.size():
				sealed[best + 1].stale = "now"
			tail_dirty = true
		return true

	func clear() -> void:
		while not sealed.is_empty():
			_drop(0)
		if tail.get("instance") != null:
			dropped.append(tail.instance)
		tail = {}

	func _drop(k: int) -> void:
		if sealed[k].get("instance") != null:
			dropped.append(sealed[k].instance)
		sealed.remove_at(k)

	## Where block `k`'s span begins (the tail's is k = sealed.size()).
	func _lo(k: int) -> float:
		return -1.0 if k == 0 else float(sealed[k - 1].end.t)

	## The drawn frames of a sealed block, taken again from the record, the seam last. A seam
	## the record has thinned away no longer hears of a break before it: the break is on the
	## frame after it, and the link into the seam is dark, as a fresh build would leave it.
	func _repick(frames: Array, k: int, seam: Dictionary, tally: Dictionary) -> Array:
		var lo := _lo(k)
		var start := FieldHistory._first_from(frames, lo + FieldHistory.EPS)
		var stop := FieldHistory._first_from(frames, float(seam.t) - FieldHistory.EPS)
		var out: Array = []
		for i in FieldWaterfall.pick_frames(frames, now, every, tally, start, maxf(lo, 0.0), stop):
			out.append(frames[i])
		if stop < frames.size() and float(frames[stop].t) > float(seam.t) + FieldHistory.EPS \
				and not bool(frames[stop].join):
			seam = {"t": seam.t, "join": false, "rows": seam.rows}
		out.append(seam)
		return out

	static func _count(flags: PackedByteArray, from: int, to: int) -> int:
		var n := 0
		for i in range(from, to):
			n += flags[i]
		return n

	static func _same_carry(a: Dictionary, b: Dictionary) -> bool:
		if a.size() != b.size():
			return false
		for key in a:
			if not b.has(key) or a[key].t != b[key].t:
				return false
		return true

	## The drawn frames `picked` (indices into the record, or the frames themselves) as block
	## `k`. `seam` is its last frame and `next` the one drawn after it, both {} for the tail.
	func _build(frames: Array, marks: Array, k: int, picked: Variant, seam: Dictionary,
			next: Dictionary, open: bool) -> Dictionary:
		var drawn: Array = []
		if picked is Array:
			drawn = picked
		else:
			for i in picked:
				drawn.append(frames[i])
		var mesh_data := Buffers.new()
		var part := _empty_part()
		var carry: Dictionary = {} if k == 0 else (sealed[k - 1].carry as Dictionary).duplicate()
		var before: Dictionary = {} if k == 0 else sealed[k - 1].end
		var held: Array = []      # per drawn frame: row key -> row
		for frame in drawn:
			held.append(_by_key(frame))
		var held_before := _by_key(before)
		var vines := {}           # row key -> [index into drawn], in order of first appearance
		for j in range(drawn.size()):
			for key in held[j]:
				if not vines.has(key):
					vines[key] = []
				vines[key].append(j)
		var held_next := _by_key(next)
		# Older record not yet built is not dark: a row's lead starts where it ends.
		var from_t := oldest_t
		for j in range(k - 1, -1, -1):
			if sealed[j].get("unbuilt", false):
				from_t = float(sealed[j].end.t)
				break
		var blind := false
		for key in vines:
			blind = blind or (from_t > oldest_t and not carry.has(key))
			FieldWaterfall._build_vine(mesh_data, part, carry, key, vines[key], drawn, held,
					held_before.has(key), held_next.has(key) and bool(next.get("join", false)),
					from_t, t_base)
		if open:
			var newest := float(frames.back().t)
			var lit := _by_key(frames.back())
			for key in carry:
				if not lit.has(key):
					var last: Dictionary = carry[key]
					FieldWaterfall._dark(mesh_data, part, FieldWaterfall._tally(part, key), key,
							"tail", last.t, last.pos, newest, last.pos, t_base)
		FieldWaterfall._build_strikes(mesh_data, part, frames, marks, graph,
				_lo(k), now if open else float(seam.t), t_base)
		return {"buffers": mesh_data, "part": part, "carry": carry, "end": seam,
				"drawn": drawn.size(), "grid": 0, "every": every, "stale": "", "uploaded": false,
				"instance": null, "blind": blind}

	static func _by_key(frame: Dictionary) -> Dictionary:
		var out := {}
		for row in frame.get("rows", {}).values():
			out[FieldWaterfall.key_of(row)] = row
		return out

	func blocks() -> Array:
		return sealed if tail.get("buffers") == null else sealed + [tail]

	## The row's latest lit sample, or {} when the record never held it.
	func last(key: String) -> Dictionary:
		return tail.get("carry", {}).get(key, {})

	func report() -> Dictionary:
		var out := {
			"graph": graph, "now": now, "t_base": t_base,
			"frames": frame_count, "drawn": 0, "every": every,
			"vertices": 0, "indices": 0, "blocks": 0, "sealed": sealed.size(), "stale": 0,
			"coarsened": coarsened, "walked_frames": walked_frames, "walked_rows": walked_rows,
			"unbuilt": unbuilt_count(),
			"depth_total": FieldWaterfall.depth_of_age(now - oldest_t), "oldest_t": oldest_t,
			"registers": {}, "dark": [], "strikes": [], "strikes_unplaced": 0,
			"spans": [], "last": {},
		}
		for block in blocks():
			var first: int = out.vertices
			var mesh_data: Buffers = block.buffers
			out.drawn += int(block.drawn)
			out.stale += 0 if block.stale == "" else 1
			out.vertices += mesh_data.v.size()
			out.indices += mesh_data.i.size()
			out.blocks += 0 if mesh_data.v.is_empty() else 1
			var part: Dictionary = block.part
			for key in part.registers:
				var into: Dictionary = FieldWaterfall._tally(out, key)
				for field in into:
					into[field] += part.registers[key][field]
			out.dark.append_array(part.dark)
			out.strikes_unplaced += int(part.strikes_unplaced)
			for strike in part.strikes:
				var seen: Dictionary = (strike as Dictionary).duplicate()
				seen["depth"] = FieldWaterfall.depth_of_age(now - float(seen.t))
				out.strikes.append(seen)
			for span in part.spans:
				var moved: Dictionary = (span as Dictionary).duplicate()
				moved.first_vertex += first
				out.spans.append(moved)
		for key in tail.get("carry", {}):
			var sample: Dictionary = tail.carry[key]
			var lit: bool = tail.lit.has(key)
			out.last[key] = {"t": sample.t if lit else float(tail.newest),
					"pos": FieldWaterfall._xyz(sample.pos), "lit_at_newest": lit}
		return out

	## Every block's triangles as one mesh's arrays, in the order the report's spans count.
	func arrays() -> Array:
		var all := Buffers.new()
		for block in blocks():
			var mesh_data: Buffers = block.buffers
			var first := all.v.size()
			all.v.append_array(mesh_data.v)
			all.c.append_array(mesh_data.c)
			all.uv.append_array(mesh_data.uv)
			all.uv2.append_array(mesh_data.uv2)
			for index in mesh_data.i:
				all.i.append(first + index)
		return all.arrays()


## The graph's whole record, cut into blocks and drawn: {arrays, report, cut}.
## Every `reg` and `registers`/`last` key in the report is a `key_of`.
## Pure: reads no node, camera or clock.
static func build(frames: Array, marks: Array, graph: String, now: float) -> Dictionary:
	var cut := Cut.new(graph, now)
	cut.sync(frames, marks, now)
	return {"arrays": cut.arrays(), "report": cut.report(), "cut": cut}


static func _tally(part: Dictionary, key: String) -> Dictionary:
	if not part.registers.has(key):
		part.registers[key] = {"samples": 0, "lit_segments": 0, "dark_segments": 0, "points": 0}
	return part.registers[key]


## One row over the drawn frames of a block that hold it (`at`). Every frame where a row's
## presence, register or run changes is drawn, so two neighbouring drawn frames that both hold
## it, the later one joined, held it throughout. `from_before` says the block before's last
## frame holds it, `into_next` that the run goes on into the next block's first.
static func _build_vine(mesh_data: Buffers, part: Dictionary, carry: Dictionary, key: String,
		at: Array, drawn: Array, held: Array, from_before: bool, into_next: bool,
		oldest_t: float, base: float) -> void:
	var tally := _tally(part, key)
	var run: Array = []        # [{t, pos, hw, color}] of the open lit run
	var previous := -2         # index into drawn of the sample before
	for j in at:
		var frame: Dictionary = drawn[j]
		var sample := _sample(float(frame.t), held[j][key])
		var last: Dictionary = carry.get(key, {})
		var linked: bool = bool(frame.join) and (from_before if j == 0 else previous == j - 1)
		if not linked:
			_flush_run(mesh_data, part, tally, run, key, false, base)
			run = []
			if not last.is_empty():
				_dark(mesh_data, part, tally, key, "gap", last.t, last.pos, sample.t, sample.pos, base)
			elif sample.t > oldest_t + FieldHistory.EPS:
				_dark(mesh_data, part, tally, key, "lead", oldest_t, sample.pos,
						sample.t, sample.pos, base)
		elif j == 0:
			run.append(last)   # the seam: the block before drew up to here
		run.append(sample)
		tally.samples += 1
		carry[key] = sample
		previous = j
	_flush_run(mesh_data, part, tally, run, key, into_next and previous == drawn.size() - 1, base)


static func _sample(t: float, row: Dictionary) -> Dictionary:
	var purity := clampf(Vector3(row.x, row.y, row.z).length(), 0.0, 1.0)
	return {
		"t": t,
		"pos": Vector3(row.lx, row.ly, row.lz),
		"hw": W_MIN + (W_MAX - W_MIN) * clampf(float(row.p0), 0.0, 1.0),
		"color": LIT_DIM.lerp(LIT_BRIGHT, purity),
	}


## A run of one is a point, unless the next block takes it up.
static func _flush_run(mesh_data: Buffers, out: Dictionary, tally: Dictionary, run: Array,
		key: String, goes_on: bool, base: float) -> void:
	if run.is_empty() or (run.size() == 1 and goes_on):
		return
	var first: int = mesh_data.v.size()
	if run.size() == 1:
		var only: Dictionary = run[0]
		_diamond(mesh_data, only.pos, only.t - base, only.hw, only.color)
		tally.points += 1
		_span(out, "point", key, first, mesh_data, only.t, only.t)
		return
	for j in range(run.size()):
		var sample: Dictionary = run[j]
		_vertex(mesh_data, sample.pos, sample.t - base, sample.hw, 0.0, sample.color)
		_vertex(mesh_data, sample.pos, sample.t - base, -sample.hw, 0.0, sample.color)
		if j > 0:
			_quad_indices(mesh_data, first + 2 * (j - 1))
			tally.lit_segments += 1
	_span(out, "lit", key, first, mesh_data, run[0].t, run.back().t)


static func _dark(mesh_data: Buffers, out: Dictionary, tally: Dictionary, key: String,
		kind: String, t0: float, from: Vector3, t1: float, to: Vector3, base: float) -> void:
	var first: int = mesh_data.v.size()
	_vertex(mesh_data, from, t0 - base, W_DARK, 0.0, DARK_INK)
	_vertex(mesh_data, from, t0 - base, -W_DARK, 0.0, DARK_INK)
	_vertex(mesh_data, to, t1 - base, W_DARK, 0.0, DARK_INK)
	_vertex(mesh_data, to, t1 - base, -W_DARK, 0.0, DARK_INK)
	_quad_indices(mesh_data, first)
	tally.dark_segments += 1
	out.dark.append({"reg": key, "kind": kind, "t0": t0, "t1": t1})
	_span(out, "dark", key, first, mesh_data, t0, t1)


## A diamond where each strike of this graph fell in (lo, hi], on the place of the row the
## mark read (`FieldHistory.add_strike`).
static func _build_strikes(mesh_data: Buffers, out: Dictionary, frames: Array, marks: Array,
		graph: String, lo_t: float, hi_t: float, base: float) -> void:
	var eps := FieldHistory.EPS
	for mark in marks:
		var t := float(mark.t)
		if str(mark.graph) != graph or t < float(frames[0].t) - eps or t <= lo_t + eps \
				or t > hi_t + eps:
			continue
		if not mark.has("row"):
			out.strikes_unplaced += 1
			continue
		var row: Dictionary = mark.row
		var pole := "other"
		var color := STRIKE_INK
		if str(mark.label) == str(row.north):
			pole = "north"
			color = NORTH_INK
		elif str(mark.label) == str(row.south):
			pole = "south"
			color = SOUTH_INK
		var key := key_of(row)
		var first: int = mesh_data.v.size()
		_diamond(mesh_data, Vector3(row.lx, row.ly, row.lz), t - base, MARK_HALF, color)
		out.strikes.append({"reg": key, "t": t, "pole": pole})
		_span(out, "strike", key, first, mesh_data, t, t)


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


## Once per rendered frame. `heads` is [{north, south, twin, twins, pos, lit, grid_pos}], one per
## live node of the drawn graph (one a register), its twins stamped by `FieldHistory.stamp_twins`.
## An orbit only moves `transform`; in the past only the depth moves. New frames rebuild the
## open tail; a frame that does not is free to rebuild one stale sealed block.
func update(history: FieldHistory, now: float, pivot: Node3D, cam: Camera3D, heads: Array) -> void:
	if history != _history:
		reset()
		_history = history
		history.span_changed.connect(_on_span_changed)
	transform = pivot.transform
	camera_depth = depth_of_age(now - history.playhead_s) if history.is_past() else 0.0
	var graph := history.drawn_graph
	_frames_since_build += 1
	var began := Time.get_ticks_usec()
	var built := 0
	var switched := _cut == null or _cut.graph != graph
	if switched:
		_drop_cut()
		_cut = Cut.new(graph, now)
	var frames: Array = history.frames.get(graph, [])
	if not switched and not frames.is_empty():
		_cut.trim(float(frames[0].t))
		_free_dropped()
	# A break in the record (a jump, an attend, a release) does not wait for the throttle.
	var broke := not switched and history.revision != _built_revision \
			and not history.unbroken_since(graph, _cut.newest(), _cut.newest_rows())
	if switched or broke or ((history.revision != _built_revision or _cut.tail_dirty)
			and (_frames_since_build >= REBUILD_FRAMES or history.is_past())):
		built = _cut.sync(frames, history.marks, now, switched)
		_built_revision = history.revision
		_frames_since_build = 0
	elif _cut.rebuild_stale(history, history.playhead_s if history.is_past() else now):
		built = 1
	if built > 0:
		_upload()
		builds += built
		build_us_last = Time.get_ticks_usec() - began
		build_us_max = maxi(build_us_max, build_us_last)
	_set_uniforms(now, cam)
	_draw_heads(heads, now)


func reset() -> void:
	if _history != null and _history.span_changed.is_connected(_on_span_changed):
		_history.span_changed.disconnect(_on_span_changed)
	_history = null
	_drop_cut()
	(_heads.mesh as ImmediateMesh).clear_surfaces()
	head_log = []
	_built_revision = -1
	camera_depth = 0.0
	builds = 0
	build_us_last = 0
	build_us_max = 0
	_frames_since_build = 0


## Mesh surfaces of the record on screen: one per block that drew anything.
func surface_count() -> int:
	var n := 0
	for child in get_children():
		if child != _heads and not child.is_queued_for_deletion():
			n += (child as MeshInstance3D).mesh.get_surface_count()
	return n


func _on_span_changed(graph: String, t0: float, t1: float, thinned: bool) -> void:
	if _cut != null and _cut.graph == graph:
		_cut.changed(t0, t1, thinned)


func _drop_cut() -> void:
	if _cut == null:
		return
	_cut.clear()
	_free_dropped()
	_cut = null


func _free_dropped() -> void:
	for instance in _cut.dropped:
		remove_child(instance)
		instance.queue_free()
	_cut.dropped.clear()


## Give every block that was just built its own mesh. The others are not touched.
func _upload() -> void:
	_free_dropped()
	for block in _cut.blocks():
		if block.uploaded:
			continue
		if block.instance == null:
			block.instance = _instance(ArrayMesh.new())
		var drawn: ArrayMesh = block.instance.mesh
		drawn.clear_surfaces()
		if not (block.buffers as Buffers).v.is_empty():
			drawn.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, block.buffers.arrays())
		block.uploaded = true


func _set_uniforms(now: float, cam: Camera3D) -> void:
	var view := cam.global_transform.basis
	_mat.set_shader_parameter("time_axis", time_axis)
	_mat.set_shader_parameter("side_axis", view.x)
	_mat.set_shader_parameter("up_axis", view.y)
	_mat.set_shader_parameter("now_rel", now - _cut.t_base)
	_mat.set_shader_parameter("camera_depth", camera_depth)
	_mat.set_shader_parameter("fade_far", FADE_FAR)
	_mat.set_shader_parameter("fade_near", FADE_NEAR)
	_mat.set_shader_parameter("min_alpha", MIN_ALPHA)
	_mat.set_shader_parameter("oldest_rel", _cut.oldest_t - _cut.t_base)


## Every live node has a line to its orb: a bridge from its last drawn point, or, when the record
## never held it, a dark strand down the whole record at the orb. A bridge is lit only while the
## record has run unbroken since the tail was built (`FieldHistory.unbroken_since`).
func _draw_heads(heads: Array, now: float) -> void:
	var lines := _head_lines(heads)
	var out := _heads.mesh as ImmediateMesh
	out.clear_surfaces()
	head_log = []
	if lines.is_empty():
		return
	out.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for line in lines:
		var ends := [[line.from, float(line.t0) - _cut.t_base], [line.to, now - _cut.t_base]]
		for corner in [[0, 1.0], [0, -1.0], [1, 1.0], [1, 1.0], [0, -1.0], [1, -1.0]]:
			var end: Array = ends[corner[0]]
			out.surface_set_color(line.color)
			out.surface_set_uv(Vector2(end[1], float(line.hw) * float(corner[1])))
			out.surface_set_uv2(Vector2.ZERO)
			out.surface_add_vertex(end[0])
		head_log.append({"key": line.key, "kind": line.kind, "from": _xyz(line.from),
				"to": _xyz(line.to), "lit": line.lit, "grid_pos": line.grid_pos})
	out.surface_end()


## [{key, kind, from, to, t0, lit, hw, color, grid_pos}] for the heads, against the last build.
func _head_lines(heads: Array) -> Array:
	var lines: Array = []
	if _cut == null or _cut.frame_count == 0:
		return lines
	for head in heads:
		var key := key_of(head)
		var to: Vector3 = head.pos
		var line := {"key": key, "kind": "unrecorded", "from": to, "to": to,
				"t0": _cut.oldest_t, "lit": false, "hw": W_DARK, "color": DARK_INK,
				"grid_pos": head.get("grid_pos", Vector2i(-1, -1))}
		var sample := _cut.last(key)
		if not sample.is_empty():
			var at_newest: bool = _cut.tail.lit.has(key)
			line.kind = "bridge"
			line.from = sample.pos
			line.t0 = float(sample.t) if at_newest else _cut.newest()
			if at_newest and bool(head.lit) \
					and _history.unbroken_since(_cut.graph, _cut.newest(), _cut.newest_rows()):
				line.lit = true
				line.hw = float(sample.hw)
				line.color = sample.color
		lines.append(line)
	return lines
