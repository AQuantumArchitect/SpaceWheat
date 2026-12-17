extends "res://tests/smoke_test_base.gd"

## No saved games, active biomes or input events required.
const History = preload("res://Core/Visualization/FieldHistory.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_transport()
	_test_readings()
	_test_limits()
	_finish("Field history")


func _test_transport() -> void:
	var farm = load("res://Core/Farm.gd").new()
	farm.sim_time_s = 1.0
	_check(not farm.time_skip_phrames(10).success and farm.sim_time_s == 1.0, "refused skip leaves clock parked")
	farm.transport_back()
	_check(farm.is_historical() and farm.transport_held(), "Q holds before the next physics tick")
	farm.transport_back()
	_check(farm.time_history.rate == -4, "second Q accelerates")
	farm._process(0.25)
	farm.transport_pause()
	var at: float = farm.time_history.cursor_s
	farm._process(0.25)
	_check(farm.time_history.cursor_s == at and farm.is_historical(), "E holds the cursor in history")
	_check(not farm.time_skip_phrames(40).success, "skip refused while reviewing")
	_check(not farm.transport_forward(), "historical playback is free")
	_check(not farm.transport_forward() and farm.time_history.rate == 4, "second F accelerates for free")
	farm._process(100.0)
	_check(not farm.is_historical() and not farm.transport_held(), "overshoot locks at now")
	_check(farm.sim_time_s == 1.0 and farm.time_history.cursor_s == 1.0, "review never advanced the farm")
	farm.transport_pause()
	_check(farm.transport_held() and not farm.is_historical(), "paused live edge remains live")
	_check(not farm.transport_forward() and farm.transport_forward(), "only repeated live F requests payment")
	farm.transport_seek(0.1)
	farm.story_log = [{"id": "beat", "sim_time_s": 0.4}]
	farm.sim_time_s = 0.5
	_check(farm.time_history.marks.size() == 1, "restore keeps timestamped story marks")
	_check(not farm.is_historical() and not farm.transport_held(), "session restore releases the review hold")
	farm.free()


func _test_readings() -> void:
	var h := History.new()
	var reading := {"0": {"x": 0.0, "y": 1.0, "z": 0.0, "north": "N", "south": "S", "p0": 1.0}}
	h.record("a", reading)
	var point: Dictionary = JSON.parse_string(JSON.stringify(h.snapshot()))
	reading["0"].p0 = 0.25
	h.advance(History.STEP)
	h.record("a", reading)
	h.add_mark("strike", "S", "a", 0)
	h.add_mark("story", "beat")
	h.advance(History.STEP)
	h.record("a", {})
	h.advance(1.0, true)
	h.record("a", reading)
	var now := h.now_s
	h.seek(History.STEP * 0.5)
	_check(h.at_cursor()["0"].p0 == 1.0, "frozen copy, no numerical interpolation")
	_check(h.at_cursor()["0"].is_read_only(), "register projection is immutable")
	h.seek(History.STEP)
	_check(h.nearby_mark().label == "S", "strike outcome survives a reverse crossing")
	h.seek(History.STEP * 2)
	_check(h.at_cursor().is_empty(), "unattended is dark")
	h.seek(0.6)
	_check(h.at_cursor().is_empty(), "skip has no invented readings")
	h.advance(15.0)
	h.record("b", reading)
	_check(h.now_s == now and h.graph == "a", "review cannot record or advance")
	h.seek(now)
	h.record("b", {})
	_check(h.frames.size() == 1 and h.nearby_mark().is_empty(), "graph switch drops the old samples")
	h.restore_point(point)
	h.seek(0.0)
	_check(h.at_cursor().is_empty(), "a checkpoint belongs to its own graph")
	h.seek(now)
	h.record("a", {})
	h.seek(0.0)
	_check(h.at_cursor()["0"].p0 == 1.0, "JSON checkpoint restores a discrete reading")
	h.seek(0.001)
	_check(h.at_cursor().is_empty(), "checkpoint leaves adjacent time dark")


func _test_limits() -> void:
	var a := History.new()
	var b := History.new()
	a.advance(100 * PhysicsConfig.sim_dt(PhysicsConfig.PHRAME_DT), true)
	for i in range(2):
		b.advance(50 * PhysicsConfig.sim_dt(PhysicsConfig.PHRAME_DT), true)
	_check(is_equal_approx(a.now_s, b.now_s), "single and split skip clocks agree")
	for i in range(History.MAX_FRAMES * 3):
		a.advance(History.STEP)
		a.record("a", {})
		a.add_mark("story", str(i))
	_check(a.frames.size() == History.MAX_FRAMES and not a.frames[0].join, "bounded sample window")
	_check(a.marks.size() == History.MAX_MARKS, "bounded event window")
	a.play(-1)
	a.tick(10000.0)
	_check(a.cursor_s == 0.0 and a.rate == 0, "rewind stops at the beginning")
