extends "res://tests/smoke_test_base.gd"

## FieldWaterfall: the depth map, the vine geometry, the drawn-frame choice and the per-tick
## entry, on scripted histories. Headless: it reads arrays, counts, colours, uniforms and the
## report, never pixels. Run by tests/test_field_waterfall.py.

const STEP := 0.02

var _ran := false
var W   # the FieldWaterfall script


func _process(_delta: float) -> bool:
	# First-frame run: the camera must be inside an active tree for a real global transform.
	if _ran:
		return false
	_ran = true
	W = load("res://Core/Visualization/FieldWaterfall.gd")
	_tiers()
	var h1 := _h1()
	_vines(h1)
	_strikes(h1)
	_point()
	_packed_rows()
	_twin_rows()
	_many_forced_keeps()
	var times := _long_sessions()
	_no_shimmer()
	_seams()
	_twin_seams()
	_time_passing()
	_thinned_blocks()
	_walk_bound()
	_coarsening()
	_past_face_twins()
	_struck_vine()
	_thinned_seam_over_a_cut()
	_head_over_a_jump()
	_dark_through_thinning()
	_cap_drop()
	_refill_on_entry()
	_refill_merges_its_last_block()
	_head_over_a_release()
	_in_a_scene(h1)
	print(JSON.stringify(times))
	print("PASS" if failed == 0 else "FAIL")
	_finish("field waterfall")
	return false


func _near(a: float, b: float, tol := 1e-6) -> bool:
	return absf(a - b) <= tol


func _tiers() -> void:
	var tiers: Array = FieldHistory.THIN_TIERS
	_check(tiers.size() == 4, "the shader's four tiers are the record's four")
	_check(W.depth_of_age(0.0) == 0.0 and W.depth_of_age(-5.0) == 0.0, "age zero and before is depth zero")
	for edge in [10.0, 120.0, 1200.0]:
		_check(_near(W.depth_of_age(edge - 1e-7), W.depth_of_age(edge + 1e-7), 1e-6),
				"depth is continuous at %s s" % edge)
	_check(_near(W.depth_of_age(7200.0), 11.34), "two hours is 11.34 units deep",
			str(W.depth_of_age(7200.0)))
	var rising := true
	var last := -1.0
	for age in [0.0, 0.01, 5.0, 10.0, 60.0, 120.0, 600.0, 1200.0, 3000.0, 50000.0]:
		var depth: float = W.depth_of_age(age)
		rising = rising and depth > last
		last = depth
	_check(rising, "depth rises with age")
	var probes := [2.0, 30.0, 500.0, 5000.0]
	for k in range(4):
		var spacing := float(tiers[k][1])
		var at: float = probes[k]
		_check(_near(W.depth_of_age(at + spacing) - W.depth_of_age(at), W.SAMPLE_DEPTH),
				"tier %d: kept frames are SAMPLE_DEPTH apart" % k)
		_check(_near(W.tier_spacing(at), spacing), "tier %d: spacing" % k)
	for needle in ["world_vertex_coords", "uniform vec4 tier_end", "uniform vec4 tier_rate",
			"for (int i = 0; i < 4; i++)"]:
		_check(W.SHADER_CODE.contains(needle), "the shader has '%s'" % needle)
	_check(W.LIT_DIM != W.DARK_INK and W.LIT_BRIGHT != W.DARK_INK and W.LIT_DIM != W.LIT_BRIGHT,
			"the inks are distinct")


func _row(t: float, reg: int, p0: float) -> Dictionary:
	return {"lx": t + reg, "ly": sin(t), "lz": 0.0, "p0": p0, "x": 0.0, "y": 0.6, "z": 0.0,
			"north": "N%d" % reg, "south": "S%d" % reg, "lit": true}


## The key of the row the probe calls `reg` (its poles are N<reg> and S<reg>).
func _k(reg) -> String:
	return W.row_key("N%s" % reg, "S%s" % reg)


## 0.00 to 3.00 every 0.02, the run cut before 2.50. "0" is dark between 1.00 and 2.02, "1" is
## always there, "2" only from 0.50 to 1.50.
func _h1() -> FieldHistory:
	var history := FieldHistory.new()
	for i in range(151):
		var t := i * STEP
		if i == 125:
			history.cut()
		var rows := {"1": _row(t, 1, 0.9)}
		if i <= 50 or i >= 101:
			rows["0"] = _row(t, 0, 0.2)
		if i >= 25 and i <= 75:
			rows["2"] = _row(t, 2, 0.5)
		history.record("G", t, rows)
		if i == 25:
			history.add_strike(t, "N0", "G", 0)
		if i == 130:
			history.add_strike(t, "S1", "G", 1)
	history.drawn_graph = "G"
	return history


func _has_dark(report: Dictionary, reg: String, kind: String, t0: float, t1: float) -> bool:
	for d in report.dark:
		if d.reg == reg and d.kind == kind and _near(d.t0, t0) and _near(d.t1, t1):
			return true
	return false


func _spans(report: Dictionary, kind: String, reg: String) -> Array:
	var out: Array = []
	for s in report.spans:
		if s.kind == kind and s.reg == reg:
			out.append(s)
	return out


func _identities(report: Dictionary, label: String) -> void:
	var run_samples := 0
	var lit_segments := 0
	var points := 0
	for s in report.spans:
		if s.kind == "lit":
			run_samples += int(s.vertex_count) / 2
	for reg in report.registers:
		lit_segments += int(report.registers[reg].lit_segments)
		points += int(report.registers[reg].points)
	var quads: int = report.dark.size() + points + report.strikes.size()
	_check(report.vertices == 2 * run_samples + 4 * quads, "%s: the vertex identity" % label)
	_check(report.indices == 6 * (lit_segments + quads), "%s: the index identity" % label)


func _vines(history: FieldHistory) -> void:
	var frames: Array = history.frames["G"]
	_check(frames.size() == 151, "H1 recorded every frame", str(frames.size()))
	var built: Dictionary = W.build(frames, history.marks, "G", 3.0)
	var report: Dictionary = built.report
	var arrays: Array = built.arrays
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var c: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	_check(v.size() == report.vertices and arrays[Mesh.ARRAY_INDEX].size() == report.indices,
			"the report counts the arrays")

	_check(report.dark.size() == 5, "five dark stretches", str(report.dark))
	_check(_has_dark(report, _k(0), "gap", 1.00, 2.02), "0 is dark while unattended")
	_check(_has_dark(report, _k(0), "gap", 2.48, 2.50), "a cut darkens 0")
	_check(_has_dark(report, _k(1), "gap", 2.48, 2.50), "a cut darkens 1")
	_check(_has_dark(report, _k(2), "lead", 0.00, 0.50), "2 leads in dark")
	_check(_has_dark(report, _k(2), "tail", 1.50, 3.00), "2 trails off dark")

	var ends := {"lead": 0.50, "tail": 1.50}
	for s in _spans(report, "dark", _k(2)):
		var kind: String = "lead" if _near(s.t0, 0.0) else "tail"
		var at: float = ends[kind]
		var want := Vector3(at + 2.0, sin(at), 0.0)
		var straight := true
		for i in range(s.first_vertex, s.first_vertex + 4):
			straight = straight and v[i].is_equal_approx(want)
		_check(straight, "the %s runs straight along time at the recorded place" % kind)
	var last2: Dictionary = report.last[_k(2)]
	_check(_near(last2.t, 3.0) and not last2.lit_at_newest
			and Vector3(last2.pos[0], last2.pos[1], last2.pos[2]).is_equal_approx(
					Vector3(3.5, sin(1.5), 0.0)), "2's last point is its tail's end", str(last2))
	_check(report.last[_k(0)].lit_at_newest, "0 is lit at the newest frame")

	var runs := {"0": [[0.0, 1.0], [2.02, 2.48], [2.50, 3.0]], "1": [[0.0, 2.48], [2.50, 3.0]],
			"2": [[0.50, 1.50]]}
	for reg in runs:
		var lit := _spans(report, "lit", _k(reg))
		var edges_true: bool = lit.size() == runs[reg].size()
		var close := true
		for j in range(lit.size()):
			var s: Dictionary = lit[j]
			edges_true = edges_true and j < runs[reg].size() and _near(s.t0, runs[reg][j][0]) \
					and _near(s.t1, runs[reg][j][1])
			for i in range(s.first_vertex + 2, s.first_vertex + s.vertex_count, 2):
				close = close and uv[i].x - uv[i - 2].x <= W.DRAW_EVERY * STEP + 1e-5
		_check(edges_true, "%s: its lit runs are the recorded ones" % reg, str(lit))
		_check(close, "%s: samples in a run are at most DRAW_EVERY frames apart" % reg)
	_identities(report, "H1")

	var dark_ok := true
	var lit_not_dark := true
	var half_ok := true
	var placed_ok := true
	var dark_stays_dark := true
	var p0 := {_k(0): 0.2, _k(1): 0.9, _k(2): 0.5}
	var reg_of := {_k(0): 0, _k(1): 1, _k(2): 2}
	var w_dark := Vector2(0, W.W_DARK).y
	for s in report.spans:
		for i in range(s.first_vertex, s.first_vertex + s.vertex_count):
			if s.kind == "dark":
				dark_ok = dark_ok and c[i] == W.DARK_INK and absf(uv[i].y) == w_dark and uv2[i].x == 0.0
				continue
			if s.kind == "strike":
				continue
			lit_not_dark = lit_not_dark and c[i] != W.DARK_INK
			var t: float = uv[i].x + report.t_base
			var reg: int = reg_of[s.reg]
			half_ok = half_ok and _near(absf(uv[i].y),
					W.W_MIN + (W.W_MAX - W.W_MIN) * float(p0[s.reg]))
			var frame_t: float = frames[roundi(t / STEP)].t
			placed_ok = placed_ok and _near(t, frame_t, 1e-5) \
					and v[i].is_equal_approx(Vector3(frame_t + reg, sin(frame_t), 0.0))
			if s.reg == _k(0) and ((t > 1.0 + 1e-5 and t < 2.02 - 1e-5) or (t > 2.48 + 1e-5 and t < 2.50 - 1e-5)):
				dark_stays_dark = false
			if s.reg == _k(2) and (t < 0.50 - 1e-5 or t > 1.50 + 1e-5):
				dark_stays_dark = false
	_check(dark_ok, "dark strands are DARK_INK at W_DARK")
	_check(lit_not_dark, "no lit vertex is DARK_INK")
	_check(dark_stays_dark, "nothing lit inside a dark stretch")
	_check(half_ok, "half-width follows the north population")
	_check(placed_ok, "each lit vertex sits on its recorded place")

	for reg in ["0", "1", "2"]:
		var covered: Array = []
		for s in report.spans:
			if s.reg == _k(reg) and s.kind != "strike":
				covered.append([s.t0, s.t1])
		covered.sort_custom(func(a, b): return a[0] < b[0])
		var reach := 0.0
		var holed: bool = covered.is_empty() or covered[0][0] > 1e-6
		for pair in covered:
			holed = holed or pair[0] > reach + 1e-6
			reach = maxf(reach, pair[1])
		_check(not holed and reach >= 3.0 - 1e-6, "%s is never without a line" % reg, str(covered))


func _strikes(history: FieldHistory) -> void:
	var frames: Array = history.frames["G"]
	var built: Dictionary = W.build(frames, history.marks, "G", 3.0)
	var report: Dictionary = built.report
	var c: PackedColorArray = built.arrays[Mesh.ARRAY_COLOR]
	_check(report.strikes.size() == 2 and report.strikes_unplaced == 0, "both strikes are placed",
			str(report.strikes))
	var want := [["0", 0.50, "north", W.NORTH_INK], ["1", 2.60, "south", W.SOUTH_INK]]
	for j in range(mini(2, report.strikes.size())):
		var s: Dictionary = report.strikes[j]
		_check(s.reg == _k(want[j][0]) and _near(s.t, want[j][1]) and s.pole == want[j][2]
				and _near(s.depth, W.depth_of_age(3.0 - want[j][1])), "strike %d" % j, str(s))
		var span: Array = _spans(report, "strike", _k(want[j][0]))
		var inked := span.size() == 1 and int(span[0].vertex_count) == 4
		if inked:
			for i in range(span[0].first_vertex, span[0].first_vertex + 4):
				inked = inked and c[i] == want[j][3]
		_check(inked, "strike %d: a diamond in the pole's ink" % j)

	var elsewhere: Array = history.marks.duplicate(true)
	elsewhere.append({"t": 1.0, "label": "N1", "graph": "H", "reg": 1})
	_check(W.build(frames, elsewhere, "G", 3.0).report.vertices == report.vertices,
			"a strike on another graph adds nothing")
	# Dark at the strike and at the next reading: counted, not drawn. Held only by the next
	# reading: drawn there when the label is its pole, else not (nothing says it is the same
	# row). A label that names neither pole, on a register read at the strike: the plain ink.
	var told := FieldHistory.new()
	for i in range(151):
		var rows := {"1": _row(i * STEP, 1, 0.9)}
		if i >= 25 and i <= 75:
			rows["2"] = _row(i * STEP, 2, 0.5)
		told.record("G", i * STEP, rows)
		if i == 24:
			told.add_strike(i * STEP, "N2", "G", 2)
			told.add_strike(i * STEP, "?", "G", 2)
		if i == 30:
			told.add_strike(i * STEP, "?", "G", 2)
		if i == 100:
			told.add_strike(i * STEP, "N2", "G", 2)
	var other: Dictionary = W.build(told.frames["G"], told.marks, "G", 3.0).report
	_check(other.strikes_unplaced == 2 and other.strikes.size() == 2
			and other.strikes[0].pole == "north" and other.strikes[0].reg == _k(2)
			and other.strikes[1].pole == "other" and _near(other.strikes[1].t, 0.60),
			"unplaced, next-reading and unnamed strikes", str(other))


func _point() -> void:
	var frames: Array = []
	for i in range(3):
		var rows := {"1": _row(i * STEP, 1, 0.5)}
		if i == 1:
			rows["0"] = _row(i * STEP, 0, 0.5)
		frames.append({"t": i * STEP, "join": i > 0, "rows": rows})
	var report: Dictionary = W.build(frames, [], "G", 2 * STEP).report
	var points := _spans(report, "point", _k(0))
	_check(points.size() == 1 and int(points[0].vertex_count) == 4, "one sample is one diamond")
	_check(int(report.registers[_k(0)].lit_segments) == 0, "a lone sample has no lit segment")
	_check(_has_dark(report, _k(0), "lead", 0.0, STEP) and _has_dark(report, _k(0), "tail", STEP, 2 * STEP),
			"dark leads to the point and trails from it", str(report.dark))
	_identities(report, "point")


## A, B, C at x = 0, 5, 10. At 1.04 B is culled and C packs from register 2 to 1; at 1.54
## register 0 is relabelled from A to D (x = 15). Both times are off the draw grid.
func _packed_rows() -> void:
	var places := {"A": 0.0, "B": 5.0, "C": 10.0, "D": 15.0}
	var row := func(name: String) -> Dictionary:
		return {"lx": places[name], "ly": 0.0, "lz": 0.0, "p0": 0.5, "x": 0.0, "y": 0.6, "z": 0.0,
				"north": "N" + name, "south": "S" + name, "lit": true}
	var history := FieldHistory.new()
	for i in range(101):
		var rows := {"0": row.call("A"), "1": row.call("B"), "2": row.call("C")}
		if i >= 52:
			rows = {"0": row.call("A" if i < 77 else "D"), "1": row.call("C")}
		history.record("G", i * STEP, rows)
		# The last frame at these strikes is the one before the Cull, where register 1 is still B.
		if i == 51:
			history.add_strike(1.03, "NC", "G", 1)
			history.add_strike(1.03, "SB", "G", 1)
	var built: Dictionary = W.build(history.frames["G"], history.marks, "G", 2.0)
	var report: Dictionary = built.report
	var v: PackedVector3Array = built.arrays[Mesh.ARRAY_VERTEX]
	var own := true
	for s in report.spans:
		for i in range(s.first_vertex, s.first_vertex + s.vertex_count):
			own = own and v[i].x == places[s.reg.substr(1, 1)]
	_check(own, "no segment, strand or strike joins two different pairs", str(report.spans))
	var lit_c := _spans(report, "lit", _k("C"))
	_check(lit_c.size() == 1 and _near(lit_c[0].t0, 0.0) and _near(lit_c[0].t1, 2.0)
			and int(report.registers[_k("C")].dark_segments) == 0,
			"a row the Cull moved keeps one lit vine", str(lit_c))
	_check(report.dark.size() == 3 and _has_dark(report, _k("B"), "tail", 1.02, 2.0)
			and _has_dark(report, _k("A"), "tail", 1.52, 2.0)
			and _has_dark(report, _k("D"), "lead", 0.0, 1.54),
			"the culled and relabelled rows end in dark, the new one leads from it", str(report.dark))
	_check(report.strikes.size() == 2 and report.strikes[0].reg == _k("C")
			and report.strikes[1].reg == _k("B") and report.strikes_unplaced == 0,
			"a strike follows its outcome, not the register id", str(report.strikes))
	_identities(report, "packed rows")

	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	history.drawn_graph = "G"
	wf.update(history, 2.0, pivot, cam, [_head("C", Vector3(10, 1, 0), true),
			_head("D", Vector3(15, 1, 0), true)])
	var c := _logged(wf, _k("C"))
	var d := _logged(wf, _k("D"))
	_check(c.get("lit") == true and c.get("from", [-1])[0] == 10.0
			and d.get("lit") == true and d.get("from", [-1])[0] == 15.0,
			"each head bridges from its own pair's last point", str(wf.head_log))
	wf.free(); pivot.free(); cam.free()


## Two registers hold N/S (x = 0 and 5), one P/Q (x = 9). The first twin is unattended from
## 1.00 to 1.50; at 2.54 (off the draw grid) it is culled and the others pack down.
func _twin_rows() -> void:
	var stamped := func(names: Array) -> Array:
		var pairs: Array = names.map(func(n): return {"north": n[0], "south": n[1]})
		FieldHistory.stamp_twins(pairs)
		return pairs
	var three: Array = stamped.call(["NS", "NS", "PQ"])
	var two: Array = stamped.call(["NS", "PQ"])
	_check(three.map(func(p): return [p.twin, p.twins]) == [[0, 2], [1, 2], [0, 1]]
			and two[0].twins == 1, "twins are counted in register order", str(three))
	var row := func(pair: Dictionary, x: float) -> Dictionary:
		var out := {"lx": x, "ly": 0.0, "lz": 0.0, "p0": 0.5, "x": 0.0, "y": 0.6, "z": 0.0,
				"lit": true}
		out.merge(pair)
		return out
	var history := FieldHistory.new()
	for i in range(101):
		history.record("G", i * STEP, {"0": row.call(three[0], 0.0), "1": row.call(three[1], 5.0),
				"2": row.call(three[2], 9.0)})
	var steady: Dictionary = W.build(history.frames["G"], [], "G", 2.0)
	var v: PackedVector3Array = steady.arrays[Mesh.ARRAY_VERTEX]
	var first: String = W.row_key("N", "S", 0, 2)
	var second: String = W.row_key("N", "S", 1, 2)
	_check(steady.report.dark.is_empty() and steady.report.registers.size() == 3
			and steady.report.last.size() == 3, "twins are two rows, neither ever dark",
			str(steady.report.dark))
	for pair in [[first, 0.0], [second, 5.0]]:
		var lit := _spans(steady.report, "lit", pair[0])
		var own: bool = lit.size() == 1 and _near(lit[0].t0, 0.0) and _near(lit[0].t1, 2.0)
		if own:
			for i in range(lit[0].first_vertex, lit[0].first_vertex + lit[0].vertex_count):
				own = own and v[i].x == pair[1]
		_check(own, "%s is one unbroken vine at its own place" % pair[0], str(lit))
	_identities(steady.report, "twins")

	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	history.drawn_graph = "G"
	var heads: Array = [three[0].merged({"pos": Vector3(0, 1, 0), "lit": true}),
			three[1].merged({"pos": Vector3(5, 1, 0), "lit": true})]
	wf.update(history, 2.0, pivot, cam, heads)
	var a := _logged(wf, first)
	var b := _logged(wf, second)
	_check(a.get("lit") == true and a.get("from", [-1])[0] == 0.0
			and b.get("lit") == true and b.get("from", [-1])[0] == 5.0,
			"each twin's head bridges from its own place", str(wf.head_log))
	wf.free(); pivot.free(); cam.free()

	history = FieldHistory.new()
	for i in range(151):
		var rows := {"1": row.call(three[1], 5.0), "2": row.call(three[2], 9.0)}
		if i < 50 or i > 75:
			rows["0"] = row.call(three[0], 0.0)
		if i >= 127:
			rows = {"0": row.call(two[0], 5.0), "1": row.call(two[1], 9.0)}
		history.record("G", i * STEP, rows)
	var built: Dictionary = W.build(history.frames["G"], [], "G", 3.0)
	var report: Dictionary = built.report
	v = built.arrays[Mesh.ARRAY_VERTEX]
	var places := {first: 0.0, second: 5.0, W.row_key("N", "S"): 5.0, W.row_key("P", "Q"): 9.0}
	var true_places := true
	for s in report.spans:
		for i in range(s.first_vertex, s.first_vertex + s.vertex_count):
			true_places = true_places and v[i].x == places[s.reg]
	_check(true_places, "no segment or strand joins two twins", str(report.spans))
	_check(int(report.registers[second].dark_segments) == 1
			and _has_dark(report, second, "tail", 2.52, 3.0)
			and _spans(report, "lit", second).size() == 1,
			"a twin keeps its own vine while the other is unattended", str(report.dark))
	_check(_has_dark(report, first, "gap", 0.98, 1.52) and _has_dark(report, first, "tail", 2.52, 3.0)
			and _has_dark(report, W.row_key("N", "S"), "lead", 0.0, 2.54),
			"a Cull among twins ends their vines and leads a new one from dark", str(report.dark))
	_identities(report, "twins culled")


## More forced keeps than the cap (a brief dark every third frame, 600 times) and then long
## unbroken runs: the grid keeps its stride and the long runs keep their samples.
func _many_forced_keeps() -> void:
	var frames: Array = []
	for i in range(6000):
		var frame := _frame(i * 20.0)
		if i < 1800 and i % 3 == 1:
			frame.rows.erase("0")
		frames.append(frame)
	var report: Dictionary = W.build(frames, [], "G", 6000 * 20.0).report
	_check(report.every == W.DRAW_EVERY, "forced keeps do not coarsen the grid", str(report.every))
	var widest := 0.0
	var samples := 0
	var forced := 0
	var v: Array = W.pick_frames(frames, 6000 * 20.0, report.every)
	for k in range(1, v.size()):
		if v[k] < 1800:
			forced += 1
		else:
			widest = maxf(widest, frames[v[k]].t - frames[v[k - 1]].t)
			samples += 1
	_check(forced == 1799 and report.drawn == v.size() and report.drawn > W.MAX_DRAW_FRAMES,
			"every forced keep is drawn, past the cap", "%d %d" % [forced, report.drawn])
	_check(samples >= 4200 / W.DRAW_EVERY and widest <= W.DRAW_EVERY * 20.0 + 1e-6,
			"the long runs still draw grid samples", "%d %f" % [samples, widest])


func _frame(t: float) -> Dictionary:
	var rows := {}
	for reg in range(6):
		rows[str(reg)] = _row(t, reg, 0.5)
	return {"t": t, "join": t > 0.0, "rows": rows}


## Two hours: 20 s frames to 6000, then 2 s, 0.2 s and 0.02 s up to 7200.
func _two_hours() -> Array:
	var frames: Array = []
	for i in range(301):
		frames.append(_frame(i * 20.0))
	for k in range(1, 541):
		frames.append(_frame(6000.0 + k * 2.0))
	for k in range(1, 551):
		frames.append(_frame(7080.0 + k * 0.2))
	for k in range(1, 501):
		frames.append(_frame(7190.0 + k * 0.02))
	return frames


## The record at its cap: 2410 frames at 20 s behind the 1590 young ones.
func _at_the_cap() -> Array:
	var frames: Array = []
	for i in range(2410):
		frames.append(_frame(i * 20.0))
	for k in range(1, 541):
		frames.append(_frame(48200.0 + k * 2.0))
	for k in range(1, 551):
		frames.append(_frame(49280.0 + k * 0.2))
	for k in range(1, 501):
		frames.append(_frame(49390.0 + k * 0.02))
	return frames


func _build_us(frames: Array, now: float) -> int:
	var times: Array = []
	for i in range(5):
		var began := Time.get_ticks_usec()
		W.build(frames, [], "G", now)
		times.append(Time.get_ticks_usec() - began)
	times.sort()
	return times[2]


func _oldest_is_drawn(report: Dictionary) -> bool:
	if report.oldest_t != 0.0:
		return false
	for reg in range(6):
		var lit := _spans(report, "lit", _k(reg))
		if lit.is_empty() or lit[0].t0 != 0.0:
			return false
	return true


func _long_sessions() -> Dictionary:
	var two := _two_hours()
	_check(two.size() == 1891, "two hours is 1891 kept frames", str(two.size()))
	var report: Dictionary = W.build(two, [], "G", 7200.0).report
	_check(_oldest_is_drawn(report), "the drawn past reaches the oldest frame")
	_check(_near(report.depth_total, W.depth_of_age(7200.0)), "two hours: the whole depth")
	_check(report.drawn <= ceili(two.size() / float(W.DRAW_EVERY)) + 8 and report.every == W.DRAW_EVERY,
			"two hours: about one frame in five is drawn", str(report.drawn))
	_check(report.vertices <= W.MAX_DRAW_FRAMES * 12, "two hours: inside the vertex ceiling")
	_identities(report, "two hours")

	var cap := _at_the_cap()
	_check(cap.size() == FieldHistory.MAX_FRAMES_PER_GRAPH, "the cap fixture is at the cap")
	var full: Dictionary = W.build(cap, [], "G", 49400.0).report
	_check(_oldest_is_drawn(full), "at the cap the oldest frame is still drawn")
	_check(_near(full.depth_total, W.depth_of_age(49400.0)) and _near(full.depth_total, 24.0, 0.1),
			"at the cap: about 24 units", str(full.depth_total))
	_check(full.drawn <= W.MAX_DRAW_FRAMES + 8, "at the cap: inside the drawn cap", str(full.drawn))
	_check(full.vertices <= W.MAX_DRAW_FRAMES * 12, "at the cap: inside the vertex ceiling")
	_identities(full, "at the cap")

	# Past the drawn cap the grid coarsens; frames that must be kept are never dropped, and a
	# record made only of them still finishes.
	var long: Array = []
	for i in range(6000):
		long.append(_frame(i * 20.0))
	var coarse: Dictionary = W.build(long, [], "G", 6000 * 20.0).report
	_check(coarse.every == 2 * W.DRAW_EVERY and coarse.drawn <= W.MAX_DRAW_FRAMES,
			"past the cap the grid coarsens", "%d %d" % [coarse.every, coarse.drawn])
	var broken: Array = []
	for i in range(W.MAX_DRAW_FRAMES + 100):
		var frame := _frame(i * STEP)
		frame.join = false
		broken.append(frame)
	var every_run: Dictionary = W.build(broken, [], "G", broken.size() * STEP).report
	_check(every_run.drawn == broken.size() and every_run.every == W.DRAW_EVERY,
			"every run's frame is kept, cap or not", "%d %d" % [every_run.drawn, every_run.every])
	return {"build_us_2h": _build_us(two, 7200.0), "build_us_cap": _build_us(cap, 49400.0)}


func _picked_times(frames: Array, now: float) -> Array:
	var out: Array = []
	for i in W.pick_frames(frames, now, W.DRAW_EVERY):
		var t: float = frames[i].t
		# Older than 10.2 s in both builds, and a coarse cell clear of the two tier crossings.
		if t <= 7189.8 and not (t >= 5900.0 and t <= 6100.0) and not (t >= 7070.0 and t <= 7090.0):
			out.append(t)
	return out


func _no_shimmer() -> void:
	var frames := _two_hours()
	var before := _picked_times(frames, 7200.0)
	for k in range(1, 11):
		frames.append(_frame(7200.0 + k * STEP))
	var after := _picked_times(frames, 7200.2)
	_check(before.size() > 100, "the shimmer check looks at real picks", str(before.size()))
	_check(before == after, "the drawn set holds still as the clock advances",
			"%d %d" % [before.size(), after.size()])


func _head(reg: String, pos: Vector3, lit: bool) -> Dictionary:
	return {"north": "N" + reg, "south": "S" + reg, "pos": pos, "lit": lit}


func _logged(wf, key: String) -> Dictionary:
	for h in wf.head_log:
		if h.key == key:
			return h
	return {}


func _in_a_scene(history: FieldHistory) -> void:
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	pivot.position = Vector3(0.3, -0.2, 0.1)
	pivot.rotate_object_local(Vector3.UP, 0.4)
	cam.position = Vector3(0, 1.5, 7.1)
	cam.look_at(Vector3(0, -0.45, 0), Vector3.UP)
	wf.time_axis = (Vector3(0, -0.45, 0) - Vector3(0, 1.5, 7.1)).normalized()
	var param := func(name: String): return wf.get_child(0).material_override.get_shader_parameter(name)

	# The camera's depth, and the lock at the present.
	history.enter_past(3.0)
	var deeper := true
	var exact := true
	var previous := 0.0
	for t in [2.9, 2.0, 1.0, 0.0]:
		history.seek(t, 3.0)
		wf.update(history, 3.0, pivot, cam, [])
		exact = exact and wf.camera_depth == W.depth_of_age(3.0 - t) \
				and _near(param.call("camera_depth"), wf.camera_depth) \
				and W.depth_of_age(3.0 - history.playhead_s) - wf.camera_depth == 0.0
		deeper = deeper and wf.camera_depth > previous
		previous = wf.camera_depth
	_check(exact, "the past: the depth is the playhead's age")
	_check(deeper, "further back is further down the vines")
	_check(wf.builds == 1, "moving the playhead rebuilds nothing", str(wf.builds))
	history.seek(3.0, 3.0)
	wf.update(history, 3.0, pivot, cam, [])
	_check(wf.camera_depth == 0.0 and wf.transform == pivot.transform and not history.is_past(),
			"live locks the vines to the present face")
	_check(wf.surface_count() == 1, "one block, one surface")
	_check(param.call("time_axis") == wf.time_axis
			and param.call("side_axis") == cam.global_transform.basis.x
			and param.call("up_axis") == cam.global_transform.basis.y
			and param.call("now_rel") == 0.0, "the shader gets the axis and the camera's frame")

	# An orbit turns the graph, never time.
	var builds: int = wf.builds
	var axis: Vector3 = wf.time_axis
	pivot.rotate_object_local(Vector3.UP, 0.7)
	wf.update(history, 3.0, pivot, cam, [])
	_check(wf.builds == builds and wf.transform == pivot.transform and wf.time_axis == axis,
			"an orbit moves the vines' cross-section alone")

	# Heads.
	var at0 := Vector3(1, 2, 3)
	var at1 := Vector3(-1, 0, 2)
	var at9 := Vector3(0.5, 0.5, -0.5)
	var heads := [_head("0", at0, true), _head("1", at1, false), _head("9", at9, false)]
	wf.update(history, 3.0, pivot, cam, heads)
	var lines: ImmediateMesh = wf.get_child(0).mesh
	_check(wf.head_log.size() == 3 and lines.get_surface_count() == 1, "three heads, one surface",
			str(wf.head_log))
	var h0 := _logged(wf, _k(0))
	var h1 := _logged(wf, _k(1))
	var h9 := _logged(wf, _k(9))
	_check(h0.get("kind") == "bridge" and h0.get("lit") == true and h0.to == [at0.x, at0.y, at0.z]
			and h0.from == wf.report.last[_k(0)].pos, "a lit bridge from the last point to the orb")
	_check(h1.get("kind") == "bridge" and h1.get("lit") == false, "an unlit orb trails a dark bridge")
	_check(h9.get("kind") == "unrecorded" and h9.get("lit") == false
			and h9.from == [at9.x, at9.y, at9.z] and h9.to == h9.from,
			"a never-recorded register is a strand at its orb")
	if lines.get_surface_count() == 1:
		var arrays := lines.surface_get_arrays(0)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var c: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		_check(v.size() == 18, "a quad each", str(v.size()))
		var inked := func(from: int, ink: Color) -> bool:
			for i in range(from, from + 6):
				if absf(c[i].r - ink.r) > 0.01 or absf(c[i].g - ink.g) > 0.01 \
						or absf(c[i].b - ink.b) > 0.01:
					return false
			return true
		var purity_ink: Color = W.LIT_DIM.lerp(W.LIT_BRIGHT, 0.6)
		_check(inked.call(0, purity_ink), "the lit bridge wears the last sample's ink")
		_check(_near(absf(uv[0].y), W.W_MIN + (W.W_MAX - W.W_MIN) * 0.2, 1e-4),
				"and its half-width", str(uv[0].y))
		_check(inked.call(6, W.DARK_INK) and inked.call(12, W.DARK_INK), "the others are dark")
		var t9: Array = []
		for i in range(12, 18):
			t9.append(uv[i].x)
		_check(_near(t9.min(), wf.report.oldest_t - wf.report.t_base, 1e-5)
				and _near(t9.max(), 3.0 - wf.report.t_base, 1e-5),
				"the unrecorded strand spans the whole record", str(t9))

	history.enter_past(3.0)
	history.seek(1.0, 3.0)
	builds = wf.builds
	wf.update(history, 3.0, pivot, cam, heads)
	_check(wf.head_log.size() == 3 and lines.get_surface_count() == 1 and wf.builds == builds,
			"in the past the same heads are drawn over the same vines")
	wf.update(history, 3.0, pivot, cam, [])
	_check(wf.head_log.is_empty() and lines.get_surface_count() == 0, "no heads, no surface")

	# A new frame rebuilds on the twelfth tick after the last build, not before; a new graph at once.
	history.seek(3.0, 3.0)
	wf.reset()
	wf.update(history, 3.0, pivot, cam, [])
	var same_set: Dictionary = history.frames["G"].back().rows.duplicate(true)
	same_set["0"].p0 = 0.2
	history.record("G", 3.02, same_set)
	for i in range(W.REBUILD_FRAMES - 1):
		wf.update(history, 3.02, pivot, cam, [])
	_check(wf.builds == 1 and _near(param.call("now_rel"), 0.02, 1e-5),
			"a live rebuild waits, and the clock moves the old mesh", str(wf.builds))
	wf.update(history, 3.02, pivot, cam, [])
	_check(wf.builds == 2 and wf.report.frames == 152, "then it rebuilds")
	history.drawn_graph = "nothing recorded"
	wf.update(history, 3.02, pivot, cam, heads)
	_check(wf.builds == 2 and wf.surface_count() == 0 and lines.get_surface_count() == 0,
			"a graph with no record draws nothing")
	wf.reset()
	_check(wf.report.is_empty() and wf.builds == 0 and wf.camera_depth == 0.0, "reset empties it")
	wf.free(); pivot.free(); cam.free()


## A row at x = its register: a segment between two places would join two rows.
func _lane(t: float, reg: int) -> Dictionary:
	var row := _row(t, reg, 0.5)
	row.lx = float(reg)
	row.ly = t
	return row


## 16 s of record, long enough for several blocks. "0" is dark over more than a whole block,
## "1" always there, "2" flickers on an uneven beat (runs of one, runs that start and end on
## seams), "3" only late.
func _seamed(count: int) -> FieldHistory:
	var history := FieldHistory.new()
	for i in range(count):
		var t := i * STEP
		var rows := {"1": _lane(t, 1)}
		if i < 100 or i > 700:
			rows["0"] = _lane(t, 0)
		if (i * 7) % 23 < 9:
			rows["2"] = _lane(t, 2)
		if i > 600:
			rows["3"] = _lane(t, 3)
		# Assigned directly: no thinning, so what is drawn can be worked out by hand.
		if not history.frames.has("G"):
			history.frames["G"] = []
		history.frames["G"].append({"t": t, "join": i > 0 and i != 640, "rows": rows})
	history.drawn_graph = "G"
	history.revision = count
	return history


## What the drawn frames say is lit, linked, alone and dark, worked out with no blocks.
func _oracle(frames: Array, picked: Array) -> Dictionary:
	var out := {"lit": {}, "dark": [], "points": {}}
	var last := {}
	for j in range(picked.size()):
		var frame: Dictionary = frames[picked[j]]
		for row in frame.rows.values():
			var key: String = W.key_of(row)
			var t := float(frame.t)
			var from_before: bool = bool(frame.join) and j > 0 \
					and _holds(frames[picked[j - 1]], key)
			var into_next: bool = j + 1 < picked.size() and bool(frames[picked[j + 1]].join) \
					and _holds(frames[picked[j + 1]], key)
			if from_before:
				out.lit["%s %.2f %.2f" % [key, last[key], t]] = true
			else:
				if last.has(key):
					out.dark.append("%s gap %.2f %.2f" % [key, last[key], t])
				elif t > float(frames[0].t):
					out.dark.append("%s lead %.2f %.2f" % [key, float(frames[0].t), t])
				if not into_next:
					out.points["%s %.2f" % [key, t]] = true
			last[key] = t
	for key in last:
		if not _holds(frames.back(), key):
			out.dark.append("%s tail %.2f %.2f" % [key, last[key], float(frames.back().t)])
	out.dark.sort()
	return out


func _holds(frame: Dictionary, key: String) -> bool:
	for row in frame.rows.values():
		if W.key_of(row) == key:
			return true
	return false


## The lit segments and points the triangles really draw.
func _drawn(built: Dictionary) -> Dictionary:
	var out := {"lit": {}, "dark": [], "points": {}, "one_place": true}
	var report: Dictionary = built.report
	var v: PackedVector3Array = built.arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = built.arrays[Mesh.ARRAY_TEX_UV]
	for span in report.spans:
		for i in range(span.first_vertex, span.first_vertex + span.vertex_count):
			out.one_place = out.one_place and v[i].x == v[span.first_vertex].x
		if span.kind == "lit":
			for i in range(span.first_vertex + 2, span.first_vertex + span.vertex_count, 2):
				out.lit["%s %.2f %.2f" % [span.reg, uv[i - 2].x + report.t_base,
						uv[i].x + report.t_base]] = true
		elif span.kind == "point":
			out.points["%s %.2f" % [span.reg, span.t0]] = true
	for d in report.dark:
		out.dark.append("%s %s %.2f %.2f" % [d.reg, d.kind, d.t0, d.t1])
	out.dark.sort()
	return out


func _against_oracle(history: FieldHistory, label: String, blocks := 2) -> Dictionary:
	var frames: Array = history.frames["G"]
	var now := float(frames.back().t)
	var built: Dictionary = W.build(frames, [], "G", now)
	var picked: Array = Array(W.pick_frames(frames, now, built.report.every))
	var want := _oracle(frames, picked)
	var got := _drawn(built)
	_check(built.report.sealed >= blocks and built.report.drawn == picked.size(),
			"%s: several blocks, every drawn frame once" % label,
			"%d %d" % [built.report.sealed, built.report.drawn])
	_check(got.lit == want.lit, "%s: a vine is continuous across a seam, and no further" % label,
			"%d %d" % [got.lit.size(), want.lit.size()])
	_check(got.dark == want.dark, "%s: dark stays dark across a seam" % label,
			str(got.dark.size()) + " " + str(want.dark.size()))
	_check(got.points == want.points, "%s: a seam makes no point of a running vine" % label,
			str(got.points.keys()) + " " + str(want.points.keys()))
	_check(got.one_place, "%s: no link joins two different rows" % label)
	_identities(built.report, label)
	var samples := {}
	for i in picked:
		for row in frames[i].rows.values():
			samples[W.key_of(row)] = int(samples.get(W.key_of(row), 0)) + 1
	var same := true
	for key in samples:
		same = same and int(built.report.registers[key].samples) == samples[key]
	_check(same, "%s: each sample is counted once" % label)
	return built


func _seams() -> void:
	var history := _seamed(801)
	var built := _against_oracle(history, "seams")
	var whole_blocks := 0
	for d in built.report.dark:
		if d.reg == _k(0) and d.kind == "gap":
			whole_blocks = int((d.t1 - d.t0) / (W.BLOCK_FRAMES * STEP))
	_check(whole_blocks >= 1, "one dark stretch outlasts a whole block", str(whole_blocks))
	# Strikes land in the block whose span holds them, seams included, each once.
	var frames: Array = history.frames["G"]
	var marks: Array = []
	for block in built.cut.sealed:
		marks.append({"t": float(block.end.t), "label": "N1", "graph": "G", "reg": 1,
				"row": _lane(float(block.end.t), 1)})
	marks.append({"t": 0.0, "label": "N1", "graph": "G", "reg": 1, "row": _lane(0.0, 1)})
	marks.append({"t": 16.0, "label": "N1", "graph": "G", "reg": 1, "row": _lane(16.0, 1)})
	var struck: Dictionary = W.build(frames, marks, "G", 16.0).report
	_check(struck.strikes.size() == marks.size() and struck.strikes_unplaced == 0,
			"a strike on a seam is drawn once", "%d %d" % [struck.strikes.size(), marks.size()])
	# Fed a few frames at a time, the blocks draw the same record.
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	var growing := FieldHistory.new()
	growing.drawn_graph = "G"
	growing.frames["G"] = []
	for i in range(801):
		growing.frames["G"].append(frames[i])
		if i % 7 == 0 or i == 800:
			growing.revision += 1
			for k in range(W.REBUILD_FRAMES):
				wf.update(growing, float(frames[i].t), pivot, cam, [])
	var live: Dictionary = wf.report
	_check(live.sealed == built.report.sealed and live.drawn == built.report.drawn
			and live.dark.size() == built.report.dark.size()
			and live.vertices == built.report.vertices and live.indices == built.report.indices,
			"built a few frames at a time, it is the same drawing",
			"%d/%d %d/%d" % [live.vertices, built.report.vertices, live.sealed, built.report.sealed])
	_check(wf.surface_count() == live.blocks and live.blocks == live.sealed + 1,
			"one surface a block", "%d %d" % [wf.surface_count(), live.blocks])
	wf.free(); pivot.free(); cam.free()


## Two registers hold one pair, over several blocks: they stay apart at every seam.
func _twin_seams() -> void:
	var history := FieldHistory.new()
	history.frames["G"] = []
	for i in range(801):
		var rows := {}
		for reg in [0, 1]:
			if reg == 1 or i < 300 or i > 500:
				var row := _lane(i * STEP, reg)
				row.north = "N"
				row.south = "S"
				row["twin"] = reg
				row["twins"] = 2
				rows[str(reg)] = row
		history.frames["G"].append({"t": i * STEP, "join": i > 0, "rows": rows})
	_against_oracle(history, "twin seams", 1)


func _mesh_of(block: Dictionary) -> Array:
	var mesh: ArrayMesh = block.instance.mesh
	return mesh.surface_get_arrays(0) if mesh.get_surface_count() > 0 else []


## Time passing and a new frame leave every sealed mesh as it was: only the uniform moves.
func _time_passing() -> void:
	var history := _seamed(801)
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	wf.update(history, 16.0, pivot, cam, [])
	_check(_filled(wf, history, 16.0, pivot, cam) >= 0, "the record behind the tail is filled")
	var before: Array = wf._cut.sealed.map(_mesh_of)
	var builds: int = wf.builds
	var base: float = wf.report.t_base
	history.frames["G"].append({"t": 16.02, "join": true, "rows": {"1": _lane(16.02, 1)}})
	history.revision += 1
	for i in range(W.REBUILD_FRAMES * 3):
		wf.update(history, 900.0, pivot, cam, [])
	_check(wf.builds == builds + 1, "a new frame rebuilds the tail alone", "%d %d" % [wf.builds, builds])
	_check(wf._cut.sealed.map(_mesh_of) == before and wf.report.t_base == base,
			"time passing rewrites no sealed vertex")
	_check(_near(wf.get_child(0).material_override.get_shader_parameter("now_rel"), 900.0 - base),
			"one uniform carries the clock over a fixed base")
	# A strike inside a sealed span rebuilds that block, one block for one mark.
	builds = wf.builds
	var mark_t := float(wf._cut.sealed[0].end.t) - 0.2
	history.add_strike(mark_t, "N1", "G", 1)
	for i in range(W.REBUILD_FRAMES * 3):
		var had: int = wf.builds
		wf.update(history, 900.0, pivot, cam, [])
		_check_one(wf.builds - had)
	_check(wf.report.strikes.size() == 1 and wf.report.stale == 0 and wf.builds == builds + 2,
			"a strike in a sealed span rebuilds its block and the tail",
			"%d %d" % [wf.builds, builds])
	wf.free(); pivot.free(); cam.free()


var _over_budget := 0


## Updates until every block is built and none is stale; the frames it took, -1 if it never did.
func _filled(wf, history: FieldHistory, now: float, pivot: Node3D, cam: Camera3D,
		heads: Array = []) -> int:
	for i in range(400):
		var report: Dictionary = wf.report
		if not report.is_empty() and report.unbuilt == 0 and report.stale == 0 \
				and not wf._cut.tail_dirty:
			return i
		var had: int = wf.builds
		wf.update(history, now, pivot, cam, heads)
		if i > 0:
			_check_one(wf.builds - had)
	return -1


func _check_one(built: int) -> void:
	if built > 1:
		_over_budget += 1


## The record thins as it ages: the blocks it touched are rebuilt, at most one a frame, and the
## vine stays whole.
func _thinned_blocks() -> void:
	var history := FieldHistory.new()
	history.drawn_graph = "G"
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	var told: Array = []
	history.span_changed.connect(func(g, t0, t1, thinned): told.append([g, t0, t1, thinned]))
	_over_budget = 0
	var t := 0.0
	var peak := 0
	for i in range(3000):
		t = i * STEP
		var rows := {"1": _lane(t, 1)}
		if i < 200 or i > 1000:
			rows["0"] = _lane(t, 0)
		history.record("G", t, rows)
		var revision := history.revision
		var had: int = wf.builds
		wf.update(history, t, pivot, cam, [])
		# a tail rebuild may seal blocks; a frame without one rebuilds at most one
		if wf._frames_since_build != 0 and revision == history.revision:
			_check_one(wf.builds - had)
		if i % 100 == 99:
			peak = maxi(peak, wf.report.blocks)
	for i in range(200):
		var had: int = wf.builds
		wf.update(history, t, pivot, cam, [])
		_check_one(wf.builds - had)
	_check(not told.is_empty() and told[0][0] == "G" and told[0][3] and told[0][1] <= told[0][2],
			"the record says which span it thinned", str(told.slice(0, 1)))
	_check(_over_budget == 0, "at most one stale block a frame", str(_over_budget))
	var report: Dictionary = wf.report
	# What is still stale is where the thinning front still stands.
	var waiting := true
	for k in range(wf._cut.sealed.size()):
		var block: Dictionary = wf._cut.sealed[k]
		if block.stale != "":
			waiting = waiting and block.stale == "thin" \
					and history.thinning_inside("G", wf._cut._lo(k), float(block.end.t))
	_check(waiting, "every block the thinning has passed is rebuilt")
	# Blocks thinned small are taken together, so their number follows what is drawn.
	_check(report.blocks <= report.drawn / (W.BLOCK_FRAMES / 2) + 3, "the blocks stay few",
			"%d for %d drawn, peak %d" % [report.blocks, report.drawn, peak])
	var reach := 0.0
	var whole := true
	var spans: Array = report.spans.filter(func(s): return s.reg == _k(1))
	spans.sort_custom(func(a, b): return a.t0 < b.t0)
	for s in spans:
		whole = whole and s.kind == "lit" and s.t0 <= reach + 1e-6
		reach = maxf(reach, s.t1)
	_check(whole and _near(reach, t, 0.25), "the thinned vine is still one vine",
			"%f %f %d" % [reach, t, spans.size()])
	var gaps: Array = report.dark.filter(func(d): return d.reg == _k(0))
	_check(gaps.size() == 1 and gaps[0].kind == "gap" and gaps[0].t0 < 4.0 and gaps[0].t1 > 19.9,
			"its dark stretch is still one dark stretch", str(gaps))
	_identities(report, "thinned")
	wf.free(); pivot.free(); cam.free()


## A tail rebuild walks the tail's frames and no more, however long the record is, on entry too.
func _walk_bound() -> void:
	var bound: int = (W.BLOCK_FRAMES + 1) * W.DRAW_EVERY + 3 + 1
	var walked := {}
	for count in [200, 4000]:
		var history := FieldHistory.new()
		history.drawn_graph = "G"
		history.frames["G"] = []
		for i in range(count):
			history.frames["G"].append(_frame(i * 20.0))
		var pivot := Node3D.new()
		var cam := Camera3D.new()
		var wf = W.new()
		root.add_child(pivot)
		root.add_child(cam)
		root.add_child(wf)
		wf.update(history, count * 20.0, pivot, cam, [])
		var first: int = wf.report.walked_frames
		history.frames["G"].append(_frame(count * 20.0))
		history.revision += 1
		for i in range(W.REBUILD_FRAMES):
			wf.update(history, (count + 1) * 20.0, pivot, cam, [])
		var report: Dictionary = wf.report
		walked[count] = [report.walked_frames, report.walked_rows]
		_check(first > 0 and first <= mini(count, bound) and report.frames == count + 1 and report.walked_frames > 0
				and report.walked_frames <= bound and report.walked_rows <= bound * 6,
				"%d frames: the tail walk is bounded" % count,
				"%d %d %d" % [first, report.walked_frames, report.walked_rows])
		wf.free(); pivot.free(); cam.free()
	print("WALKED ", JSON.stringify(walked), " bound ", bound)


## The past face paints a recorded row on the node with its key, both of two that hold one pair.
func _past_face_twins() -> void:
	var field = load("res://Core/Visualization/QuantumField3D.gd").new()
	field._live = Node3D.new()
	field._last_biome = "G"
	for reg in 3:
		field._bubbles.append({"reg": reg, "grid_pos": Vector2i(reg, 0), "pos": Vector3.ZERO,
				"north_e": "N" if reg < 2 else "P", "south_e": "S" if reg < 2 else "Q"})
	var rows := {}
	for reg in 3:
		var row := _lane(1.0, reg)
		row.north = "N" if reg < 2 else "P"
		row.south = "S" if reg < 2 else "Q"
		row["twin"] = reg if reg < 2 else 0
		row["twins"] = 2 if reg < 2 else 1
		rows[str(reg)] = row
	var history := FieldHistory.new()
	history.record("G", 1.0, rows)
	history.enter_past(2.0)
	history.seek(1.0, 2.0)
	field._show_past_face(history)
	var face: Array = field.past_face()
	var painted := face.size() == 3
	for entry in face:
		painted = painted and not entry.row.is_empty() and entry.grid_pos.x == entry.reg \
				and entry.at.x == float(entry.reg)
	_check(painted, "of two registers holding one pair both are painted, each with its own row",
			str(face.map(func(e): return [e.reg, e.grid_pos])))
	field._live.free()
	field.free()


## Over the draw cap the grid coarsens: the sealed blocks go stale and are rebuilt, one a frame.
func _coarsening() -> void:
	var history := FieldHistory.new()
	history.drawn_graph = "G"
	history.frames["G"] = []
	for i in range(4600):
		history.frames["G"].append(_frame(i * 20.0))
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	wf.update(history, 92000.0, pivot, cam, [])
	_check(_filled(wf, history, 92000.0, pivot, cam) >= 0, "the record behind the tail is filled")
	_check(wf.report.every == W.DRAW_EVERY and wf.report.coarsened == 0, "under the cap")
	var blocks: int = wf.report.blocks
	for i in range(4600, 5400):
		history.frames["G"].append(_frame(i * 20.0))
	history.revision += 1
	for i in range(W.REBUILD_FRAMES):
		wf.update(history, 108000.0, pivot, cam, [])
	var stale: int = wf.report.stale
	_check(wf.report.every == 2 * W.DRAW_EVERY and wf.report.coarsened == 1 and stale > 1,
			"over the cap the sealed blocks go stale", "%d %d" % [wf.report.every, stale])
	_over_budget = 0
	for i in range(100):
		var had: int = wf.builds
		wf.update(history, 108000.0, pivot, cam, [])
		_check_one(wf.builds - had)
	var report: Dictionary = wf.report
	_check(_over_budget == 0 and report.stale == 0 and report.coarsened == 1
			and report.drawn <= W.MAX_DRAW_FRAMES and report.blocks <= report.drawn / (W.BLOCK_FRAMES / 2) + 2,
			"and are rebuilt one a frame, coarser and no more of them",
			"%d %d %d was %d" % [report.stale, report.blocks, report.drawn, blocks])
	wf.free(); pivot.free(); cam.free()


## Attend, strike, gather, and let the record age until thinning has taken the frames near the
## strike: the diamond stays on the struck row's own place, never on a twin or a pair that
## shares a pole, whether the plot stayed attended or not.
func _struck_vine() -> void:
	for twins in [true, false]:
		for gathered in [false, true]:
			var history := FieldHistory.new()
			for i in range(16000):
				var t := i * 0.1
				var first := _lane(t, 0)
				first.ly = 0.0
				first.merge({"north": "A", "south": "B", "twin": 0, "twins": 2 if twins else 1}, true)
				var rows := {"0": first}
				if i >= 250 and (not gathered or i < 350):
					var second := _lane(t, 1)
					second.ly = 0.0
					second.merge({"north": "A", "south": "B" if twins else "C",
							"twin": 1 if twins else 0, "twins": 2 if twins else 1}, true)
					rows["1"] = second
				history.record("G", t, rows)
				if i == 300:
					history.add_strike(t, "A", "G", 1)
			var want: String = W.row_key("A", "B", 1, 2) if twins else W.row_key("A", "C")
			var built: Dictionary = W.build(history.frames["G"], history.marks, "G", 1599.9)
			var strikes: Array = built.report.strikes
			var spans := _spans(built.report, "strike", want)
			var at := Vector3.INF
			if spans.size() == 1:
				at = built.arrays[Mesh.ARRAY_VERTEX][spans[0].first_vertex]
			_check(strikes.size() == 1 and strikes[0].reg == want and at.x == 1.0,
					"an old strike stays on its own row (twins %s, gathered %s)" % [twins, gathered],
					"%s %s" % [str(strikes), str(at)])


## Jumps nobody recorded, all through a record that then ages: no lit link, in any block, may
## span one, whether the seam frame or the frames round it have been thinned away.
func _thinned_seam_over_a_cut() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var history := FieldHistory.new()
	history.drawn_graph = "G"
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	var jumps: Array = []
	var t := 0.0
	for i in range(40000):
		t += 0.04
		if rng.randf() < 0.004:
			var gap := rng.randf_range(0.5, 18.0)
			jumps.append([t, t + gap])
			t += gap
			history.cut()
		history.record("G", t, {"0": _lane(t, 0)})
		wf.update(history, t, pivot, cam, [])
	for i in range(300):
		wf.update(history, t, pivot, cam, [])
	var report: Dictionary = wf.report
	var uv: PackedVector2Array = wf._cut.arrays()[Mesh.ARRAY_TEX_UV]
	var over: Array = []
	var links := 0
	for span in report.spans:
		if span.kind != "lit":
			continue
		for i in range(span.first_vertex + 2, span.first_vertex + span.vertex_count, 2):
			var from: float = uv[i - 2].x + report.t_base
			var to: float = uv[i].x + report.t_base
			links += 1
			for jump in jumps:
				if jump[0] >= from - 0.03 and jump[1] <= to + 0.03:
					over.append([from, to, jump])
	_check(links > 100 and report.sealed > 1, "a long vine in several blocks",
			"%d %d" % [links, report.sealed])
	_check(over.is_empty(), "no lit link spans an unrecorded jump",
			"%d, first %s" % [over.size(), str(over.slice(0, 2))])
	wf.free(); pivot.free(); cam.free()


## A skip or a reap between two tail rebuilds: the head is never lit back over the jump, before
## the record samples again or after, and the next reading rebuilds at once.
func _head_over_a_jump() -> void:
	var history := FieldHistory.new()
	history.drawn_graph = "G"
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	var heads := [{"north": "N0", "south": "S0", "pos": Vector3.ZERO, "lit": true,
			"grid_pos": Vector2i.ZERO}]
	var t := 0.0
	for i in range(100):
		t = i * STEP
		history.record("G", t, {"0": _lane(t, 0)})
		wf.update(history, t, pivot, cam, heads)
	var before := t
	t += 60.0
	history.cut()
	wf.update(history, t, pivot, cam, heads)
	_check(wf.head_log.size() == 1 and not wf.head_log[0].lit, "no lit head over a jump not yet sampled",
			str(wf.head_log))
	var lit_over := 0
	var lit := 0
	for i in range(W.REBUILD_FRAMES * 2):
		history.record("G", t, {"0": _lane(t, 0)})
		wf.update(history, t, pivot, cam, heads)
		var line: Dictionary = wf._head_lines(heads)[0]
		lit += 1 if line.lit else 0
		lit_over += 1 if line.lit and float(line.t0) <= before + 1e-6 else 0
		if i == 0:
			# The gap starts at the last frame the record still has from before the jump.
			var gap: Array = wf.report.dark.filter(func(d): return d.kind == "gap")
			_check(gap.size() == 1 and gap[0].t0 <= before and _near(gap[0].t1, t),
					"the reading after a jump rebuilds at once", str(wf.report.dark))
		t += STEP
	_check(lit_over == 0 and lit == W.REBUILD_FRAMES * 2,
			"the head is lit again from the new run only", "%d %d" % [lit_over, lit])
	wf.free(); pivot.free(); cam.free()


## The lit stretches of a row, merged, as [t0, t1].
func _lit(report: Dictionary, key: String) -> Array:
	var spans: Array = report.spans.filter(func(s): return s.reg == key and s.kind == "lit")
	spans.sort_custom(func(a, b): return a.t0 < b.t0)
	var out: Array = []
	for s in spans:
		if not out.is_empty() and s.t0 <= out.back()[1] + 1e-6:
			out.back()[1] = maxf(out.back()[1], s.t1)
		else:
			out.append([float(s.t0), float(s.t1)])
	return out


## "1" is let go at 4 s and held again at 22 s. "0" is held from 5 s to 21 s, struck at 13 s and
## gathered. Read at 100 s and at 1600 s, when the record has thinned to one frame in 20 s.
func _dark_through_thinning() -> void:
	var history := FieldHistory.new()
	var i := 0
	for now in [100.0, 1600.0]:
		while i <= roundi(now * 10.0):
			var t := i * 0.1
			var rows := {}
			if i < 40 or i >= 220:
				rows["1"] = _lane(t, 1)
			if i >= 50 and i < 210:
				rows["0"] = _lane(t, 0)
			history.record("G", t, rows)
			if i == 130:
				history.add_strike(t, "N0", "G", 0)
			i += 1
		var report: Dictionary = W.build(history.frames["G"], history.marks, "G", now).report
		var vine := _lit(report, _k(0))
		_check(vine.size() == 1 and _near(vine[0][0], 5.0) and _near(vine[0][1], 20.9)
				and _has_dark(report, _k(0), "tail", 20.9, now),
				"at %d s the 16 s vine is all there" % now, str(vine))
		var at := history.rows_at("G", 13.0)
		_check(report.strikes.size() == 1 and report.strikes[0].reg == _k(0)
				and history.frames["G"].any(func(f): return _near(f.t, 13.0)) and at.has("0"),
				"at %d s the strike is on its vine, and its frame is kept" % now, str(report.strikes))
		_check(_has_dark(report, _k(1), "gap", 3.9, 22.0),
				"at %d s the 18 s unattended stretch is still dark" % now, str(report.dark))
		var over := _lit(report, _k(1)).filter(func(s): return s[0] < 22.0 - 1e-6 and s[1] > 3.9 + 1e-6)
		_check(over.is_empty(), "at %d s no lit link crosses it" % now, str(over))
	# A short visit between two absences keeps its vine: the edges of its run are never thinned.
	var visits := FieldHistory.new()
	var t := 0.0
	for n in range(3):
		visits.cut()
		t += 5.0
		for k in range(30):
			t += 0.1
			visits.record("G", t, {"0": _lane(t, 0)})
	for k in range(20000):
		t += 0.1
		visits.cut()
		if k % 200 == 0:
			visits.record("G", t, {"0": _lane(t, 0)})
	var old := _lit(W.build(visits.frames["G"], [], "G", t).report, _k(0))
	_check(old.size() == 3 and old.all(func(s): return _near(s[1] - s[0], 2.9)),
			"three 3 s visits are three 3 s vines half an hour on", str(old))


## At the cap the record drops its oldest frame at every reading: the block over it waits for the
## cap to pass, nothing older than the record is drawn, and a block the cap has taken is gone.
func _cap_drop() -> void:
	var history := FieldHistory.new()
	history.drawn_graph = "G"
	var t := 0.0
	for i in range(FieldHistory.MAX_FRAMES_PER_GRAPH):
		t += 20.0
		history.record("G", t, {"0": _lane(t, 0)})
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	wf.update(history, t, pivot, cam, [])
	_filled(wf, history, t, pivot, cam)
	var first_end := float(wf._cut.sealed[0].end.t)
	var told: Array = []
	history.span_changed.connect(func(_g, t0, t1, thinned): told.append([t0, t1, thinned]))
	var param := func(name: String): return wf.get_child(0).material_override.get_shader_parameter(name)
	var builds: int = wf.builds
	var older := 0
	var readings := 100
	for i in range(readings):
		t += 20.0
		history.record("G", t, {"0": _lane(t, 0)})
		wf.update(history, t, pivot, cam, [])
		var oldest := float(history.frames["G"][0].t)
		if not _near(param.call("oldest_rel"), oldest - wf._cut.t_base, 1e-3) \
				or not _near(wf.report.oldest_t, oldest):
			older += 1
	_check(wf.report.every == W.DRAW_EVERY and wf.report.coarsened == 0, "the fixture is under the draw cap")
	_check(told.size() == readings and told.all(func(s): return s[2]),
			"a cap drop is told like a thinning", str(told.slice(0, 2)))
	_check(older == 0 and W.SHADER_CODE.contains("v_time < oldest_rel")
			and W.SHADER_CODE.contains("discard"),
			"the shader is told the record's oldest frame at once", str(older))
	_check(wf.builds - builds <= readings / W.REBUILD_FRAMES + 3,
			"the block the cap is eating is not rebuilt at every drop", str(wf.builds - builds))
	for i in range(1200):
		t += 20.0
		history.record("G", t, {"0": _lane(t, 0)})
		wf.update(history, t, pivot, cam, [])
	_filled(wf, history, t, pivot, cam)
	var oldest := float(history.frames["G"][0].t)
	var report: Dictionary = wf.report
	_check(oldest > first_end and wf._cut.sealed.all(func(b): return float(b.end.t) >= oldest),
			"a block the cap has taken is dropped", "%f %f" % [oldest, first_end])
	var early: Array = report.spans.filter(func(s): return s.t0 < oldest - 1e-6)
	# The one block the cap stands inside may still hold older points; the shader discards them.
	var limit := float(wf._cut.sealed[0].end.t)
	_check(early.all(func(s): return s.t1 <= limit + 1e-6),
			"only the block the cap stands in reaches back past the record", str(early.size()))
	wf.free(); pivot.free(); cam.free()


## Entering a graph with a full record: a tail on the first frame, then a block a frame.
func _refill_on_entry() -> void:
	var history := FieldHistory.new()
	history.drawn_graph = "G"
	var made := _seamed(4000)
	history.frames["G"] = made.frames["G"]
	history.revision = 4000
	var now := float(history.frames["G"].back().t)
	var whole: Dictionary = W.build(history.frames["G"], [], "G", now).report
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	wf.update(history, now, pivot, cam, [])
	var entry: Dictionary = wf.report
	var chunk: int = W.BLOCK_FRAMES * W.DRAW_EVERY
	_check(entry.walked_rows <= (chunk + 2) * 4 and entry.walked_frames <= chunk + 2
			and entry.unbuilt >= 10,
			"the frame of entry walks a tail, not the record",
			"%d rows, %d unbuilt" % [entry.walked_rows, entry.unbuilt])
	var blocks: int = entry.sealed + 1
	_over_budget = 0
	var frames := _filled(wf, history, now, pivot, cam)
	var bound: int = 2 * blocks + W.REBUILD_FRAMES
	_check(frames >= 0 and frames <= bound and _over_budget == 0,
			"the whole record is drawn within %d frames, one block a frame" % bound,
			"%d frames, %d over" % [frames, _over_budget])
	print("REFILL ", JSON.stringify({"frames": frames, "blocks": blocks,
			"entry_rows": entry.walked_rows}))
	var report: Dictionary = wf.report
	var same := true
	for reg in 4:
		same = same and _lit(report, _k(reg)) == _lit(whole, _k(reg))
	_check(same, "filled, it lights what a whole build lights")
	var dark := func(r: Dictionary) -> Array:
		var out: Array = r.dark.map(func(d): return "%s %s %.2f %.2f" % [d.reg, d.kind, d.t0, d.t1])
		out.sort()
		return out
	_check(dark.call(report) == dark.call(whole), "and darkens what a whole build darkens",
			str([dark.call(report), dark.call(whole)]))
	wf.free(); pivot.free(); cam.free()


## A record old enough that its blocks merge as they are filled, entered from the past (so nothing
## thins it again): the block that was last unbuilt is merged into its newer neighbour, and the
## older dark it was waited for is drawn all the same.
func _refill_merges_its_last_block() -> void:
	var history := FieldHistory.new()
	for i in range(5001):
		var t := i * STEP
		var rows := {"0": _lane(t, 0)}
		if t >= 95.0:
			rows["1"] = _lane(t, 1)
		history.record("G", t, rows)
	history.drawn_graph = "G"
	var now := 1600.0
	history.enter_past(now)
	var whole: Dictionary = W.build(history.frames["G"], [], "G", now).report
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	wf.update(history, now, pivot, cam, [])
	var entry: Dictionary = wf.report
	_over_budget = 0
	var frames := _filled(wf, history, now, pivot, cam)
	for i in range(30):
		wf.update(history, now, pivot, cam, [])
	var report: Dictionary = wf.report
	_check(entry.unbuilt >= 1 and frames >= 0 and report.blocks <= entry.sealed,
			"the refill merged blocks", "%d unbuilt, %d blocks of %d, %d frames"
			% [entry.unbuilt, report.blocks, entry.sealed + 1, frames])
	var first_lit: float = -1.0
	for frame in history.frames["G"]:
		if frame.rows.has("1"):
			first_lit = float(frame.t)
			break
	# The dark strands of the row never held before 95 s, from the record's start to its first lit.
	var reached := func(r: Dictionary) -> float:
		var spans: Array = r.dark.filter(func(d): return d.reg == _k(1))
		spans.sort_custom(func(a, b): return a.t0 < b.t0)
		var up_to := float(history.frames["G"][0].t)
		for d in spans:
			if float(d.t0) <= up_to + 1e-6:
				up_to = maxf(up_to, float(d.t1))
		return up_to
	_check(_near(reached.call(whole), first_lit, 1e-3), "a whole build is dark up to the first lit",
			str([reached.call(whole), first_lit]))
	_check(_near(reached.call(report), first_lit, 1e-3), "and so is the refilled one",
			str([reached.call(report), first_lit]))
	wf.free(); pivot.free(); cam.free()


## A register is gathered and attended again inside one rebuild throttle: no frame may show its
## head lit back across the time it was not held.
func _head_over_a_release() -> void:
	var history := FieldHistory.new()
	history.drawn_graph = "G"
	var pivot := Node3D.new()
	var cam := Camera3D.new()
	var wf = W.new()
	root.add_child(pivot)
	root.add_child(cam)
	root.add_child(wf)
	var held := [{"north": "N0", "south": "S0", "pos": Vector3.ZERO, "lit": true,
			"grid_pos": Vector2i.ZERO}]
	var let_go := [held[0].merged({"lit": false}, true)]
	var dark_from := INF
	var dark_to := INF
	var across: Array = []
	var lit_after := 0
	for i in range(60):
		var t := i * STEP
		var gathered := i >= 30 and i < 34
		var rows := {} if gathered else {"0": _lane(t, 0)}
		if i == 30:
			dark_from = t - STEP
		if i == 34:
			dark_to = t
		history.record("G", t, rows)
		var heads: Array = let_go if gathered else held
		wf.update(history, t, pivot, cam, heads)
		var line: Dictionary = wf._head_lines(heads)[0]
		if line.lit and float(line.t0) < dark_to - 1e-6 and t > dark_from + 1e-6:
			across.append([float(line.t0), t])
		lit_after += 1 if line.lit and i >= 34 else 0
	_check(across.is_empty(), "no frame shows a lit head across the dark stretch", str(across))
	_check(lit_after == 26, "and the head is lit again from the new run", str(lit_after))
	wf.free(); pivot.free(); cam.free()
