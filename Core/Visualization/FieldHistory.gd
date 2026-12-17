extends RefCounted
## One cursor per farm. Time is always in stride-one simulation seconds.
## Only the renderer supplies samples. No biome, terminal or simulation refs.

const STEP := PhysicsConfig.PHRAME_SIM_DT
const EPS := 0.000001
const MAX_FRAMES := 300
const MAX_MARKS := 128
const MAX_POINTS := 64
const MAX_RATE := 256

var now_s := 0.0
var cursor_s := 0.0
var rate := 0
var graph := ""
var frames: Array[Dictionary] = []
var marks: Array[Dictionary] = []
var points: Array[Dictionary] = []
var revision := 0
var paused_skip := false
var _cut := true


func historical() -> bool:
	return cursor_s < now_s


func advance(seconds: float, skipped := false) -> void:
	if historical() or not is_finite(seconds) or seconds <= 0.0:
		return
	paused_skip = false
	now_s += seconds
	cursor_s = now_s
	_cut = _cut or skipped


func seek(seconds: float) -> void:
	rate = 0
	cursor_s = clampf(seconds, 0.0, now_s) if is_finite(seconds) else now_s
	if now_s - cursor_s < EPS:
		cursor_s = now_s


func play(direction: int) -> void:
	if direction < 0 and not historical():
		# Enter read-only mode immediately, even between two input events.
		seek(now_s - minf(STEP, now_s))
	if (direction < 0 and cursor_s <= 0.0) or (direction > 0 and not historical()):
		rate = 0
		return
	rate = direction * (mini(absi(rate) * 4, MAX_RATE) if signi(rate) == direction else 1)


func tick(delta: float) -> void:
	if rate == 0:
		return
	cursor_s += PhysicsConfig.sim_dt(delta) * rate
	if (rate < 0 and cursor_s <= EPS) or (rate > 0 and cursor_s >= now_s - EPS):
		seek(0.0 if rate < 0 else now_s)


func cut() -> void:
	_cut = true


func show_graph(name: String) -> void:
	if graph == name:
		return
	graph = name
	frames.clear()
	_cut = true
	revision += 1


func due(name: String) -> bool:
	return not historical() and (_cut or graph != name or frames.is_empty()
		or now_s - float(frames.back().t) >= STEP - EPS)


static func _freeze(readings: Dictionary) -> Dictionary:
	var copy := readings.duplicate(true)
	for r in copy.values():
		r.make_read_only()
	copy.make_read_only()
	return copy


func record(name: String, readings: Dictionary) -> void:
	if not due(name) or name.is_empty():
		return
	show_graph(name)
	var join := false
	if not frames.is_empty():
		var elapsed := now_s - float(frames.back().t)
		if elapsed < EPS:
			frames.pop_back()
		else:
			join = not _cut and elapsed <= STEP + EPS
	frames.append({"t": now_s, "readings": _freeze(readings), "join": join})
	if frames.size() > MAX_FRAMES:
		frames.pop_front()
		frames[0]["join"] = false
	_cut = false
	revision += 1


func add_mark(kind: String, label: String, name := "", reg := -1, at := -1.0) -> void:
	marks.append({"t": now_s if at < 0.0 else at, "kind": kind, "label": label,
		"graph": name, "reg": reg})
	if marks.size() > MAX_MARKS:
		marks.pop_front()
	revision += 1


## JSON-safe. An event between draws cannot claim the previous display as
## its reading, particularly after collapse or a synchronous skip.
func snapshot() -> Dictionary:
	var readings := {}
	if not _cut and not frames.is_empty() and absf(float(frames.back().t) - now_s) < EPS:
		readings = frames.back().readings.duplicate(true)
	return {"t": now_s, "graph": graph, "readings": readings}


func restore_point(point: Dictionary) -> void:
	var t := float(point.get("t", -1.0))
	if not is_finite(t) or t < 0.0 or t > now_s + EPS:
		return
	var name := str(point.get("graph", ""))
	var readings = point.get("readings")
	if name.is_empty() or not readings is Dictionary or readings.size() > 6 or readings.is_empty():
		return
	for key in readings:
		var r = readings[key]
		if not key is String or not key.is_valid_int() or int(key) < 0 or int(key) >= 6:
			return
		if not r is Dictionary or r.size() != 6:
			return
		for k in ["x", "y", "z", "p0"]:
			if not (r.get(k) is float or r.get(k) is int) or not is_finite(float(r[k])) or absf(float(r[k])) > 1.00001:
				return
		if float(r.p0) < 0.0 or not r.get("north") is String or not r.get("south") is String:
			return
	points.append({"t": t, "graph": name, "readings": _freeze(readings)})
	if points.size() > MAX_POINTS:
		points.pop_front()
	revision += 1


## Sample-and-hold only inside contiguous runs. A lone checkpoint has no
## duration. The time bar snaps to its exact stamp.
func at_cursor() -> Dictionary:
	for i in range(frames.size() - 1, -1, -1):
		var frame := frames[i]
		if float(frame.t) > cursor_s + EPS:
			continue
		if absf(cursor_s - float(frame.t)) < EPS or (i + 1 < frames.size() and frames[i + 1].join):
			return frame.readings
		break
	for point in points:
		if point.graph == graph and absf(cursor_s - float(point.t)) < EPS:
			return point.readings
	return {}


func nearby_mark() -> Dictionary:
	var latest := {}
	for i in range(marks.size() - 1, -1, -1):
		var mark := marks[i]
		if mark.graph != "" and mark.graph != graph:
			continue
		if cursor_s < float(mark.t) - EPS or cursor_s - float(mark.t) >= 0.24:
			continue
		# A strike can open a story beat in the same tick. Keep the outcome
		# visible even when the story listener ran last.
		if latest.is_empty() or float(mark.t) > float(latest.t) + EPS:
			latest = mark
		if mark.kind == "strike" and absf(float(latest.t) - float(mark.t)) < EPS:
			return mark
	return latest
