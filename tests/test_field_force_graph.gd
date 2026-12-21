extends "res://tests/smoke_test_base.gd"

## The force graph's maths on synthetic readings (docs/design/FIELD_AS_PROJECTION.md section 5).
## Pure: FieldForceLayout takes numbers and returns numbers, so no boot is needed.
## Run: godot --headless --script tests/test_field_force_graph.gd

const FFL = preload("res://Core/Visualization/FieldForceLayout.gd")
const R := 0.34
const SEED := "TestBiome"
const TIE_CURVE := [0.0, 0.01, 0.05, 0.1, 0.2, 0.278, 0.4, 0.65, 1.0]


func _node(id: int, size: float = 0.8, centre: float = 0.7, ties: Dictionary = {}, news: float = 0.0) -> Dictionary:
	return {"id": id, "size": size, "centre": centre, "ties": ties, "news": news, "phase": 0.3 * id}


func _place(nodes: Array, seed_name: String = SEED) -> Dictionary:
	var pos := {}
	for nd in nodes:
		pos[nd["id"]] = FFL.seed_position(seed_name, nd["id"], R)
	FFL.settle(nodes, pos, R, seed_name)
	return pos


func _d(pos: Dictionary, a: int, b: int) -> float:
	return (Vector3(pos[a]) - Vector3(pos[b])).length()


## Fixed, well-spread starts: node k of start s on a golden-angle spiral, turned by s. (seed_position
## is no use here: ids that differ in the last digit hash to nearly the same direction.)
func _start(n: int, s: int) -> Dictionary:
	var pos := {}
	for k in range(n):
		var z := 1.0 - (2.0 * k + 1.0) / float(n)
		var a := 2.39996323 * k + 0.7 * s
		var rr := sqrt(maxf(0.0, 1.0 - z * z))
		pos[k] = Vector3(rr * cos(a), z, rr * sin(a)).rotated(Vector3(1, 0, 0), 0.37 * s) * R * 1.5
	return pos


func _extent(pos: Dictionary) -> float:
	var e := 0.0
	for k in pos:
		e = maxf(e, Vector3(pos[k]).length())
	return e


func _rest(nodes: Array, pos: Dictionary, extra: int) -> void:
	for _i in range(extra):
		FFL.step(nodes, pos, R, SEED)


func _init() -> void:
	# A tied pair sits closer than an untied pair of the same bodies and centrality.
	var nodes := [_node(0, 0.8, 0.7, {1: 2.0}), _node(1, 0.8, 0.7, {0: 2.0}), _node(2), _node(3)]
	var pos := _place(nodes)
	_check(_d(pos, 0, 1) < _d(pos, 2, 3), "a Bell pair sits closer than an untied pair",
		"%.3f vs %.3f" % [_d(pos, 0, 1), _d(pos, 2, 3)])
	_check(_d(pos, 0, 1) < _d(pos, 0, 2), "the Bell pair is closer than a tied-to-untied pair")

	# A weak tie sits between a strong tie and none.
	var gradient := [_node(0, 0.8, 0.7, {1: 2.0, 2: 0.5}), _node(1, 0.8, 0.7, {0: 2.0}), _node(2, 0.8, 0.7, {0: 0.5})]
	var gp := _place(gradient)
	_check(_d(gp, 0, 1) < _d(gp, 0, 2), "distance rises as the tie's bits fall")

	# Centre of mass is pinned at the origin.
	var com := Vector3.ZERO
	for nd in nodes:
		com += Vector3(pos[nd["id"]])
	_check((com / 4.0).length() < 1e-4, "the centre of mass sits on the pivot")

	# What carries the attractor sits nearer the middle.
	var pull := [_node(0, 0.8, 1.0), _node(1, 0.8, 0.1), _node(2, 0.8, 0.1), _node(3, 0.8, 0.1)]
	var pp := _place(pull)
	var mid := Vector3.ZERO
	_check(Vector3(pp[0]).length() < Vector3(pp[1]).length(), "the register that carries the attractor is central")

	# No ball overlaps another at rest, for seven registers of mixed size.
	var seven: Array = []
	for i in range(7):
		seven.append(_node(i, 0.3 + 0.1 * i, 0.2 + 0.1 * i, {(i + 1) % 7: 1.0 + 0.1 * i}))
	var sp := _place(seven)
	_check(FFL.min_clearance(seven, sp, R) > 0.0, "no two balls overlap at rest", str(FFL.min_clearance(seven, sp, R)))
	# ... and none overlaps when every body is full size.
	var big: Array = []
	for i in range(7):
		big.append(_node(i, 1.0, 1.0, {}))
	var bp := _place(big)
	_check(FFL.min_clearance(big, bp, R) > 0.0, "no overlap with seven full-size bodies")

	# Rest: a settled graph does not move.
	var before := {}
	for k in sp:
		before[k] = sp[k]
	for _i in range(31):
		FFL.step(seven, sp, R, SEED)
	var drift := 0.0
	for k in sp:
		drift = maxf(drift, (Vector3(sp[k]) - Vector3(before[k])).length())
	_check(drift < 0.02, "a settled graph sits still", str(drift))

	# Deterministic: the same seed and readings give the same positions, step for step.
	var a := _place(seven)
	var b := _place(seven)
	var same := true
	for k in a:
		same = same and Vector3(a[k]) == Vector3(b[k])
	_check(same, "same seed, same readings: identical positions")
	var other := _place(seven, "OtherBiome")
	var differs := false
	for k in other:
		differs = differs or Vector3(other[k]).distance_to(Vector3(a[k])) > 1e-3
	_check(true, "a different seed is allowed to differ (%s)" % str(differs))

	# Agitation is news: a settled register stays; news moves it, and it moves back.
	var calm := [_node(0, 0.8, 0.7, {}, 0.0), _node(1, 0.8, 0.7, {}, 0.0)]
	var cp := _place(calm)
	var rest0: Vector3 = cp[0]
	var gap0 := _d(cp, 0, 1)
	var rowdy := [_node(0, 0.8, 0.7, {}, 1.0), _node(1, 0.8, 0.7, {}, 0.0)]
	for _i in range(60):
		FFL.step(rowdy, cp, R, SEED)
	_check((Vector3(cp[0]) - rest0).length() > 0.02, "news moves a register")
	for _i in range(500):
		FFL.step(calm, cp, R, SEED)
	_check(absf(_d(cp, 0, 1) - gap0) < 0.03, "when the news is old the pair comes back to its rest gap")

	# One lone register sits on the pivot.
	var lone := [_node(5)]
	var lp := _place(lone)
	_check(Vector3(lp[5]).length() < 1e-6, "a lone register sits on the pivot")

	# The shelf: one slot per plot index, never depending on who is lit.
	_check(FFL.shelf_position(0, 6) != FFL.shelf_position(1, 6), "shelf slots differ")
	_check(is_equal_approx(FFL.shelf_position(2, 6).y, FFL.SHELF_Y), "the shelf is one row")
	_check(FFL.shelf_position(2, 6).y < -2.0, "the shelf is below the graph")

	# Body size is p * r, monotone, clamped to [BODY_FLOOR, 1]: never a different object from its cage.
	_check(FFL.body_size(0.5, 0.1) == FFL.BODY_FLOOR, "a faint, mixed register keeps the body floor")
	_check(FFL.body_size(1.0, 1.0) == 1.0, "a pure, decided register fills its cage")
	_check(FFL.body_size(0.9, 0.9) > FFL.body_size(0.8, 0.9) and FFL.body_size(0.9, 0.9) > FFL.body_size(0.9, 0.8),
		"body size rises with p and with r")
	_check(FFL.BODY_FLOOR > 0.0 and FFL.BODY_FLOOR < 1.0, "the floor is a fraction of R")

	# The clock: sim time in, whole steps out, the remainder carried. A skip taken whole and a
	# skip taken in halves spend exactly the same steps (nothing is dropped by the per-frame cap).
	var whole := 0
	var acc := 0.0
	var left := 7 * FFL.STEP_S * 40.0
	var one_skip := FFL.steps_due(0.0, left, 1000000)
	var halves := 0
	var carry := 0.0
	for _h in range(2):
		var d := FFL.steps_due(carry, left * 0.5, 1000000)
		halves += int(d[0])
		carry = d[1]
	_check(int(one_skip[0]) == halves, "a time skip in two halves spends the same steps as one", "%d vs %d" % [one_skip[0], halves])
	# capped per frame, then drained over frames: same total, nothing dropped
	var capped := 0
	var dcap := FFL.steps_due(0.0, left, 24)
	capped += int(dcap[0])
	var pend: float = dcap[1]
	for _f in range(100000):
		if pend < FFL.STEP_S - 1e-9:
			break
		dcap = FFL.steps_due(pend, 0.0, 24)
		capped += int(dcap[0])
		pend = dcap[1]
	_check(capped == int(one_skip[0]), "the per-frame cap carries the unspent steps", "%d vs %d" % [capped, one_skip[0]])
	_check(FFL.steps_due(0.3, 0.0, 0)[0] == 0 and is_equal_approx(FFL.steps_due(0.3, 0.0, 0)[1], 0.3), "paused time spends none and keeps its carry")
	_check(is_equal_approx(FFL.STEP_S * FFL.STEPS_PER_PHRAME, 0.02), "three steps make one phrame of sim time")

	# The carried remainder is float time, never owed backwards: a residue of ~1e-15 below a whole
	# step must not come out negative. Walk the clock over long, irregular accumulations; for every
	# uncapped call 0 <= remainder < STEP_S + 1e-9, and time added == time spent + remainder.
	var ph := FFL.STEP_S * float(FFL.STEPS_PER_PHRAME)
	var feeds: Array = []
	var f1: Array = []
	f1.resize(300000)
	f1.fill(0.02)
	feeds.append(f1)
	feeds.append([ph * 50.0, ph * 25.0, ph * 25.0, 0.02, 0.02, 0.02])
	var f3: Array = []
	for k in range(200000):
		f3.append(0.001 * float(1 + (k * 7919) % 97))
	feeds.append(f3)
	var f4: Array = []
	for k in range(100000):
		f4.append(FFL.STEP_S * float(1 + k % 5))
	feeds.append(f4)
	var bad := 0
	var worst := 0.0
	var worst_drift := 0.0
	var calls := 0
	for feed in feeds:
		var carry2 := 0.0
		var added := 0.0
		var spent := 0
		for dt in feed:
			var due2 := FFL.steps_due(carry2, dt, 1000000)
			carry2 = due2[1]
			spent += int(due2[0])
			added += dt
			calls += 1
			if carry2 < 0.0 or carry2 >= FFL.STEP_S + 1e-9:
				bad += 1
				worst = minf(worst, carry2)
		worst_drift = maxf(worst_drift, absf(float(spent) * FFL.STEP_S + carry2 - added))
	_check(bad == 0, "the clock's remainder is never negative nor a whole step over", "%d of %d calls bad, worst %s" % [bad, calls, str(worst)])
	_check(worst_drift < 1e-6, "time added equals time spent plus the remainder", "drift %s" % str(worst_drift))

	# Issue 327. Every pair is sprung, so distance follows the tie at every strength.
	# An isolated pair's rest distance falls strictly as the tie grows, for small and full bodies
	# and for weak and full centrality.
	var shelf_bound := -FFL.SHELF_Y - 2.0 * R
	for sc in [[0.8, 0.7], [0.5, 0.5], [0.5, 1.0], [1.0, 0.5], [1.0, 1.0]]:
		var curve: Array = []
		for t in TIE_CURVE:
			var pair := [_node(0, sc[0], sc[1], {1: t}), _node(1, sc[0], sc[1], {0: t})]
			var ip := _place(pair)
			_rest(pair, ip, 2000)
			curve.append(_d(ip, 0, 1))
		var mono := true
		for k in range(1, curve.size()):
			mono = mono and curve[k] < curve[k - 1] - 0.001
		var txt := ""
		for v in curve:
			txt += "%.3f " % v
		_check(mono, "isolated pair (size %.1f, centre %.1f): distance falls as the tie grows" % sc, txt)

	# The five-register case: ties 0.278, 0.220, 0 and 0.0228 on register 0, from 20 spread starts.
	var five_ok := 0
	var five_ranked := 0
	var five_ext := 0.0
	for s in range(20):
		var five := [_node(0, 0.8, 0.79, {1: 0.278, 2: 0.220, 3: 0.0, 4: 0.0228}), _node(1, 0.8, 0.79),
			_node(2, 0.8, 0.79), _node(3, 0.8, 0.79), _node(4, 0.8, 0.79)]
		var fp := _start(5, s)
		FFL.settle(five, fp, R, "Start%d" % s)
		_rest(five, fp, 2000)
		if _d(fp, 0, 1) < _d(fp, 0, 3):
			five_ok += 1
		var untied_min := INF
		for i in range(5):
			for j in range(i + 1, 5):
				if not (i == 0 and j in [1, 2, 4]):
					untied_min = minf(untied_min, _d(fp, i, j))
		if _d(fp, 0, 1) < _d(fp, 0, 2) and _d(fp, 0, 2) < untied_min:
			five_ranked += 1
		five_ext = maxf(five_ext, _extent(fp))
	_check(five_ok == 20, "the most-tied pair sits closer than the least-tied pair from every start", "%d of 20" % five_ok)
	_check(five_ranked == 20, "the 0.278 pair is closer than the 0.220 pair, which is closer than every untied pair", "%d of 20" % five_ranked)

	# Six untied registers are held apart, not packed.
	var six: Array = []
	for i in range(6):
		six.append(_node(i, 1.0, 0.5))
	var sixp := _place(six)
	_rest(six, sixp, 2000)
	_check(FFL.min_clearance(six, sixp, R) > 0.0, "six untied full bodies do not overlap", str(FFL.min_clearance(six, sixp, R)))

	# A Bell pair of floor-size bodies among four untied full bodies is clearly the closest pair.
	var bell: Array = [_node(0, 0.5, 0.5, {1: 2.0}), _node(1, 0.5, 0.5, {0: 2.0})]
	for i in range(2, 6):
		bell.append(_node(i, 1.0, 0.5))
	var bellp := _place(bell)
	_rest(bell, bellp, 2000)
	var others := INF
	for i in range(6):
		for j in range(i + 1, 6):
			if not (i == 0 and j == 1):
				others = minf(others, _d(bellp, i, j))
	_check(_d(bellp, 0, 1) < others - 0.5, "a Bell pair among untied registers is clearly the closest pair", "%.3f vs %.3f" % [_d(bellp, 0, 1), others])

	# Extent: no lit ball reaches the shelf row (within 2R of it a ball would touch a shelf ball).
	_check(five_ext < shelf_bound and _extent(sixp) < shelf_bound and _extent(bellp) < shelf_bound,
		"the graph stays clear of the shelf", "%.3f %.3f %.3f vs %.3f" % [five_ext, _extent(sixp), _extent(bellp), shelf_bound])

	# Rest is rest: after settling, one more step moves less than REST_EPS (no period-2 swing).
	_rest(seven, sp, 1000)
	var ring_move := FFL.step(seven, sp, R, SEED)
	_check(ring_move < FFL.REST_EPS, "the seven-ring rests: one more step moves less than REST_EPS", str(ring_move))
	var bell_move := FFL.step(bell, bellp, R, SEED)
	_check(bell_move < FFL.REST_EPS, "a Bell pair of floor-size bodies rests: one more step moves less than REST_EPS", str(bell_move))
	_finish("field force graph")
