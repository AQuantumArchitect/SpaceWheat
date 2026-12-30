class_name FieldHistory
extends RefCounted

## What the field showed, against the farm's session clock: per graph, the readings of the
## attended registers, and the strikes. Memory only, never saved; a load starts an empty one.
## It holds no clock, biome or simulation ref: the farm passes its clock in and the renderer
## supplies the samples. A register with no row at a time was not attended: it is dark there.
## Nothing interpolates between frames.

## What was recorded between `t0` and `t1` changed: frames were dropped (`thinned`: by age or by
## the cap, the front still moving) or a strike came or went. New frames are not announced; `revision` counts.
signal span_changed(graph: String, t0: float, t1: float, thinned: bool)

## [max age in sim-s, min spacing in sim-s], youngest first.
const THIN_TIERS := [
	[10.0, PhysicsConfig.PHRAME_SIM_DT],
	[120.0, 0.2],
	[1200.0, 2.0],
	[INF, 20.0],
]
const MAX_FRAMES_PER_GRAPH := 4000
const MAX_STRIKE_MARKS := 256
const PLAY_RATES := [1.0, 8.0, 64.0]   # a second tap in the same direction steps up
const EPS := 0.000001

var frames: Dictionary = {}    # graph name -> Array of {t: float, join: bool, rows: Dictionary}
var marks: Array = []          # strike marks only: {t, label, graph, reg, row once it is read}
var drawn_graph: String = ""   # the graph the renderer draws; written only by QuantumField3D
var playhead_s: float = -1.0   # -1 = live (no past is shown)
var rate: float = 0.0          # signed playhead sim-s per sim-s of wall; 0 = held
var revision: int = 0
var _rate_index: int = 0
var _cut: bool = true
var _last_graph: String = ""
var _thinned: Dictionary = {}   # graph name -> the age cutoff each thinning tier has reached
var _capped: Dictionary = {}    # graph name -> the oldest stamp the cap has left
var _unread: Array = []        # strike marks waiting for the next reading of their graph


func is_past() -> bool:
	return playhead_s >= 0.0


func due(graph: String, t: float) -> bool:
	if is_past() or graph == "":
		return false
	if _cut or graph != _last_graph:
		return true
	var list: Array = frames.get(graph, [])
	return list.is_empty() or t - float(list.back().t) >= PhysicsConfig.PHRAME_SIM_DT - EPS


## Registers of one graph may hold the same pair of poles. Stamps each of `pairs` ({north,
## south}, EVERY register of the graph in register order, attended or not) with `twin`, its
## place among those holding its pair, and `twins`, how many hold it.
static func stamp_twins(pairs: Array) -> void:
	var held := {}
	for p in pairs:
		var pair := [str(p.north), str(p.south)]
		p.twin = int(held.get(pair, 0))
		held[pair] = p.twin + 1
	for p in pairs:
		p.twins = held[[str(p.north), str(p.south)]]


## `rows`: register id (String) -> the reading of one attended register. `join` says the run
## since the graph's previous frame is unbroken, so that frame holds until this one.
func record(graph: String, t: float, rows: Dictionary) -> void:
	if not due(graph, t):
		return
	if not frames.has(graph):
		frames[graph] = []
	var list: Array = frames[graph]
	var join := not _cut and graph == _last_graph and not list.is_empty()
	# No time has passed since this graph's last frame (you looked away and back while the
	# clock stood): the new reading takes its place.
	if not list.is_empty() and t - float(list.back().t) < EPS:
		join = bool(list.pop_back().join)
	list.append({"t": t, "join": join, "rows": _freeze(rows)})
	_cut = false
	_last_graph = graph
	_read_strikes(graph, list.back())
	_thin(graph, t)
	revision += 1


## The clock jumped: nothing was sampled inside the jump, so the next frame starts a new run.
func cut() -> void:
	_cut = true


## The mark keeps the reading of the row it struck, so thinning, a Cull or a gather after it
## never moves it: what the register held at the newest reading, when the outcome is a pole of
## it, else what the graph's next reading holds there with that pole, else (the outcome names
## neither) what was held. A register read at neither has no place.
func add_strike(t: float, label: String, graph: String, reg: int) -> void:
	var mark := {"t": t, "label": label, "graph": graph, "reg": reg}
	var list: Array = frames.get(graph, [])
	var held: Dictionary = {} if list.is_empty() else list.back().rows.get(str(reg), {})
	if not held.is_empty():
		mark["row"] = held
		mark["frame_t"] = float(list.back().t)
	if not _has_pole(held, label):
		_unread.append(mark)
	marks.append(mark)
	span_changed.emit(graph, t, t, false)
	if marks.size() > MAX_STRIKE_MARKS:
		var gone: Dictionary = marks.pop_front()
		span_changed.emit(str(gone.graph), float(gone.t), float(gone.t), false)
	revision += 1


func _read_strikes(graph: String, frame: Dictionary) -> void:
	for i in range(_unread.size() - 1, -1, -1):
		var mark: Dictionary = _unread[i]
		if mark.graph != graph:
			continue
		_unread.remove_at(i)
		var row: Dictionary = frame.rows.get(str(mark.reg), {})
		if _has_pole(row, mark.label):
			mark["row"] = row
			mark["frame_t"] = float(frame.t)
			span_changed.emit(graph, mark.t, mark.t, false)


static func _has_pole(row: Dictionary, label: String) -> bool:
	return not row.is_empty() and (label == str(row.north) or label == str(row.south))


## Whether the record has run on unbroken since the frame stamped `t`, which held `rows`: no
## jump since, and no change in the set of rows (an attend or a release).
func unbroken_since(graph: String, t: float, rows: Dictionary) -> bool:
	if _cut:
		return false
	var list: Array = frames.get(graph, [])
	var i := list.size() - 1
	while i >= 0 and float(list[i].t) > t - EPS:
		if float(list[i].t) > t + EPS and not bool(list[i].join):
			return false
		if not same_rows(list[i].rows, rows):
			return false
		i -= 1
	return true


## The same rows in the same registers.
static func same_rows(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for reg in a:
		if not b.has(reg) or a[reg].north != b[reg].north or a[reg].south != b[reg].south \
				or a[reg].get("twin", 0) != b[reg].get("twin", 0) \
				or a[reg].get("twins", 1) != b[reg].get("twins", 1):
			return false
	return true


## An edge of an attended stretch: the record's ends, both sides of a jump, and every frame
## whose set of rows differs from the frame before it or after it.
static func is_edge(list: Array, i: int) -> bool:
	if i == 0 or i == list.size() - 1:
		return true
	var frame: Dictionary = list[i]
	var next: Dictionary = list[i + 1]
	return not bool(frame.join) or not bool(next.join) \
			or not same_rows(list[i - 1].rows, frame.rows) or not same_rows(frame.rows, next.rows)


## The rows the graph showed at `t`, or {} (dark): a frame holds only up to a frame that
## joins it, and a lone frame only at its own stamp.
func rows_at(graph: String, t: float) -> Dictionary:
	var list: Array = frames.get(graph, [])
	var lo := 0
	var hi := list.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if float(list[mid].t) <= t + EPS:
			lo = mid + 1
		else:
			hi = mid
	if lo == 0:
		return {}
	var frame: Dictionary = list[lo - 1]
	if absf(float(frame.t) - t) < EPS or (lo < list.size() and bool(list[lo].join)):
		return frame.rows
	return {}


func enter_past(now: float) -> void:
	playhead_s = now
	rate = 0.0
	_rate_index = 0


## At or past `now` is live again.
func seek(t: float, now: float) -> void:
	rate = 0.0
	_rate_index = 0
	playhead_s = -1.0 if t >= now - EPS else clampf(t, 0.0, now)


func play(direction: int) -> void:
	if signi(int(rate)) == signi(direction):
		_rate_index = mini(_rate_index + 1, PLAY_RATES.size() - 1)
	else:
		_rate_index = 0
	rate = signi(direction) * float(PLAY_RATES[_rate_index])


func hold() -> void:
	rate = 0.0
	_rate_index = 0


func toggle() -> void:
	if rate != 0.0:
		hold()
	else:
		play(1)


## Move a playing playhead. The start holds it; reaching `now` goes live.
func tick(sim_delta: float, now: float) -> void:
	if not is_past() or rate == 0.0:
		return
	var at := playhead_s + sim_delta * rate
	if at <= 0.0:
		playhead_s = 0.0
		hold()
	elif at >= now - EPS:
		seek(now, now)
	else:
		playhead_s = at


## Keep one frame per age tier's spacing, and every edge of an attended stretch and every frame
## a strike mark read, whatever their spacing: dark stays dark, and a short visit keeps its vine
## and its strike. The cap alone drops those, oldest first. A dropped frame's `join` is ANDed into
## the next one kept, so thinning never bridges a gap. Only the frames that have grown past a tier's age
## since the last call are looked at (the rest were thinned then), so a long record costs no
## more than a short one. The youngest tier's spacing is `due`'s.
func _thin(graph: String, now: float) -> void:
	var list: Array = frames[graph]
	if not _thinned.has(graph):
		var none: Array = []
		none.resize(THIN_TIERS.size() - 1)
		none.fill(-INF)
		_thinned[graph] = none
	var done: Array = _thinned[graph]
	var struck := {}      # stamps the strike marks of this graph read
	for mark in marks:
		if mark.graph == graph and mark.has("frame_t"):
			struck[float(mark.frame_t)] = true
	for tier in range(THIN_TIERS.size() - 1):
		var older_than := now - float(THIN_TIERS[tier][0]) - EPS
		var spacing := float(THIN_TIERS[tier + 1][1]) - EPS
		var i := maxi(_first_from(list, float(done[tier])), 1)
		var from := INF
		var to := -INF
		while i < list.size() and float(list[i].t) < older_than:
			if float(list[i].t) - float(list[i - 1].t) >= spacing \
					or struck.has(float(list[i].t)) or is_edge(list, i):
				i += 1
				continue
			if i + 1 < list.size():
				list[i + 1].join = bool(list[i + 1].join) and bool(list[i].join)
			from = minf(from, float(list[i].t))
			list.remove_at(i)
			# up to the frame that took over its `join`
			to = float(list[mini(i, list.size() - 1)].t)
		done[tier] = older_than
		if from <= to:
			span_changed.emit(graph, from, to, true)
	while list.size() > MAX_FRAMES_PER_GRAPH:
		var gone: Dictionary = list.pop_front()
		list[0].join = false
		_capped[graph] = float(list[0].t)
		span_changed.emit(graph, float(gone.t), float(list[0].t), true)


## Whether an age tier's thinning, or the cap, still stands inside (t0, t1]: more is about to go.
func thinning_inside(graph: String, t0: float, t1: float) -> bool:
	for front in _thinned.get(graph, []) + [_capped.get(graph, -INF)]:
		if float(front) > t0 and float(front) <= t1:
			return true
	return false


## Index of the first frame at or after `t` (the list is in time order).
static func _first_from(list: Array, t: float) -> int:
	var lo := 0
	var hi := list.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if float(list[mid].t) < t:
			lo = mid + 1
		else:
			hi = mid
	return lo


static func _freeze(rows: Dictionary) -> Dictionary:
	var copy := rows.duplicate(true)
	for row in copy.values():
		row.make_read_only()
	copy.make_read_only()
	return copy
