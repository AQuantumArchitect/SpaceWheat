extends "res://tests/smoke_test_base.gd"

## field_history_smoke.gd — the record of the field (stage 3, step 3): frozen rows, dark where
## nobody attended or nothing was sampled, thinning that never bridges a gap, the playhead.
## No farm, biome or saved game needed. tests/test_field_history.py runs it.

const History = preload("res://Core/Visualization/FieldHistory.gd")
const STEP := PhysicsConfig.PHRAME_SIM_DT


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_rows()
	_test_runs()
	_test_thinning()
	_test_playhead()
	_finish("Field history")


func _rows(p0: float, key := "0") -> Dictionary:
	return {key: {"p0": p0, "x": 0.0, "y": 1.0, "z": 0.0, "north": "N", "south": "S"}}


func _test_rows() -> void:
	var h = History.new()
	_check(not h.is_past() and h.rows_at("a", 0.0).is_empty(), "a new record is live and dark")
	var live := _rows(1.0)
	h.record("a", 0.0, live)
	live["0"].p0 = 0.25
	_check(not h.due("a", STEP * 0.5), "no second frame inside one step")
	h.record("a", STEP * 0.5, live)
	h.record("a", STEP, live)
	_check(h.frames["a"].size() == 2, "one frame per step", str(h.frames["a"].size()))
	_check(h.rows_at("a", STEP * 0.5)["0"].p0 == 1.0, "frozen copy, held, not interpolated")
	_check(h.rows_at("a", STEP)["0"].p0 == 0.25, "the next stamp reads the next frame")
	_check(h.rows_at("a", 0.0).is_read_only() and h.rows_at("a", 0.0)["0"].is_read_only(), "rows are read-only")
	_check(not h.rows_at("a", 0.0).has("1"), "a register with no row is dark")
	h.record("a", STEP * 2, {})
	_check(h.rows_at("a", STEP * 2).is_empty(), "unattended is dark")
	_check(h.rows_at("a", STEP * 3).is_empty(), "past the last frame is dark")
	_check(h.rows_at("b", 0.0).is_empty(), "a graph nobody drew is dark")
	h.playhead_s = STEP
	_check(not h.due("a", STEP * 9), "nothing is recorded from the past")
	h.record("a", STEP * 9, live)
	_check(h.frames["a"].size() == 3, "the record is untouched in the past")


func _test_runs() -> void:
	var h = History.new()
	h.record("a", 0.0, _rows(1.0))
	h.record("a", STEP, _rows(0.9))
	h.cut()
	h.record("a", 1.0, _rows(0.8))
	_check(not h.frames["a"].back().join, "the frame after a jump does not join")
	_check(h.frames["a"].size() == 3 and h.rows_at("a", 0.5).is_empty(), "a jump leaves a dark gap, no invented rows")
	_check(h.rows_at("a", 0.0)["0"].p0 == 1.0, "the run before the gap still reads")
	h.record("a", 1.0 + STEP, _rows(0.7))
	h.record("b", 1.0 + STEP * 2, _rows(0.1))
	_check(h.frames["a"].size() == 4, "switching graph keeps the other's frames")
	h.record("a", 2.0, _rows(0.6))
	_check(not h.frames["a"].back().join and h.rows_at("a", 1.5).is_empty(), "back on a graph, the absence is dark")
	_check(h.rows_at("a", 1.0)["0"].p0 == 0.8 and h.rows_at("b", 1.0 + STEP * 2)["0"].p0 == 0.1, "A, B, A all read")
	# The clock stood while you looked away: the newer reading takes the stamp, the run holds.
	h.record("a", 2.0 + STEP, _rows(0.5))
	h.record("b", 2.0 + STEP, _rows(0.2))
	h.record("a", 2.0 + STEP, _rows(0.4))
	_check(h.rows_at("a", 2.0 + STEP)["0"].p0 == 0.4 and h.frames["a"].back().join
		and h.frames["a"].size() == 6, "a standing clock keeps one frame per stamp", str(h.frames["a"].size()))
	for i in range(History.MAX_STRIKE_MARKS + 3):
		h.add_strike(float(i), str(i), "a", 0)
	_check(h.marks.size() == History.MAX_STRIKE_MARKS and h.marks[0].label == "3", "strike marks are capped, oldest out",
		str(h.marks.size()))


func _test_thinning() -> void:
	var h = History.new()
	var n := int(2000.0 / STEP)
	var rows := _rows(1.0)
	# One jump early on: its gap must survive every thinning.
	var jump_at := int(50.0 / STEP) + 3
	var t := 0.0
	var before_gap := 0.0
	var after_gap := 0.0
	for i in range(n):
		t += STEP
		if i == jump_at:
			before_gap = t - STEP
			h.cut()
			t += 5.0
			after_gap = t
		h.record("a", t, rows)
	var list: Array = h.frames["a"]
	var spacing_ok := true
	var young := 0
	var young_ok := true
	for i in range(1, list.size()):
		var age := t - float(list[i].t)
		var gap := float(list[i].t) - float(list[i - 1].t)
		var want := 0.0
		for tier in History.THIN_TIERS:
			if age <= float(tier[0]):
				want = float(tier[1])
				break
		if gap < want - History.EPS and not History.is_edge(list, i):
			spacing_ok = false
		if age < 10.0 - STEP:
			young += 1
			young_ok = young_ok and absf(gap - STEP) < History.EPS
	_check(spacing_ok, "every age tier keeps at least its spacing, edges of a stretch apart")
	_check(young_ok and young >= int(10.0 / STEP) - 3, "the newest 10 s are one frame per step", str(young))
	_check(list.size() < 2000 and list.size() > 1000, "thinned", str(list.size()))
	_check(h.rows_at("a", (before_gap + after_gap) * 0.5).is_empty()
		and h.rows_at("a", after_gap - 0.5).is_empty(), "thinning never bridges a gap")
	var unjoined := 0
	for f in list:
		if not f.join:
			unjoined += 1
	_check(list.any(func(f): return absf(float(f.t) - before_gap) < History.EPS)
		and list.any(func(f): return absf(float(f.t) - after_gap) < History.EPS),
		"both sides of the jump are kept at any age")
	_check(unjoined == 2, "only the first frame and the frame after the gap do not join", str(unjoined))

	var capped = History.new()
	var at := 0.0
	for i in range(History.MAX_FRAMES_PER_GRAPH + 50):
		at += 25.0
		capped.record("a", at, rows)
	_check(capped.frames["a"].size() == History.MAX_FRAMES_PER_GRAPH and not capped.frames["a"][0].join
		and capped.frames["a"].back().t == at, "the per-graph cap holds, oldest out", str(capped.frames["a"].size()))


func _test_playhead() -> void:
	var h = History.new()
	h.enter_past(10.0)
	_check(h.is_past() and h.rate == 0.0, "entering the past holds")
	h.tick(1.0, 10.0)
	_check(h.playhead_s == 10.0, "a held playhead does not move")
	var rates: Array = []
	for _i in range(4):
		h.play(-1)
		rates.append(h.rate)
	_check(rates == [-1.0, -8.0, -64.0, -64.0], "the same direction steps up to the last rate", str(rates))
	h.play(1)
	_check(h.rate == float(History.PLAY_RATES[0]), "the other direction restarts", str(h.rate))
	h.toggle()
	_check(h.rate == 0.0, "toggle holds a moving playhead")
	h.toggle()
	_check(h.rate == 1.0, "toggle plays a held one")
	h.seek(4.0, 10.0)
	_check(h.playhead_s == 4.0 and h.rate == 0.0, "seek holds at the time")
	h.play(-1)
	h.tick(1.5, 10.0)
	_check(is_equal_approx(h.playhead_s, 2.5), "tick moves by the rate", str(h.playhead_s))
	h.tick(100.0, 10.0)
	_check(h.playhead_s == 0.0 and h.rate == 0.0 and h.is_past(), "the start holds")
	h.play(1)
	h.play(1)
	h.tick(100.0, 10.0)
	_check(not h.is_past() and h.playhead_s == -1.0 and h.rate == 0.0, "reaching now goes live")
	h.enter_past(10.0)
	h.seek(10.0, 10.0)
	_check(not h.is_past(), "seeking to now is live")
