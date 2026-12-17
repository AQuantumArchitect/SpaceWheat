extends "res://tests/smoke_test_base.gd"

## The arcs layer, read-only (CampaignRuntime.arc_of / arc / arcs_open): the
## compiled data answers, and a synthetic two-step arc with a nested arc shows
## the open step and the reserved width following the quest state.
## Run: godot --headless --script tests/arcs_runtime_smoke.gd


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Arcs runtime smoke ===")
	CampaignRuntime.reload()
	var fb := CampaignRuntime.arc_of("first_breath")
	_check(fb.get("arc") == "first_breath" and int(fb.get("step", -1)) == 0, "first breath has a local charge", str(fb))
	_check(CampaignRuntime.arc_of("no_such_beat").is_empty(), "arc_of an unknown beat is empty")
	var a := CampaignRuntime.arc("first_breath")
	_check(a["parent"] == "chapter_first_taste" and int(a["peak"]) == 1, "local arc has a chapter and peak")
	_check(int(CampaignRuntime.arc("a0_fruits").get("peak", -1)) == 0, "milestones take no slots")
	_check(CampaignRuntime.arc("nope").is_empty(), "arc() of an unknown id is empty")
	_check(CampaignRuntime.arcs_open({}).is_empty(), "no state: no arc open")
	var st := {"fired": {"first_breath": true}, "resolved": {}}
	var open := CampaignRuntime.arcs_open(st)
	_check(open.size() == 1 and open[0]["arc"] == "chapter_first_taste" and open[0]["width"] == 2
			and open[0]["step"] == 0 and open[0]["beats"] == ["first_breath"],
			"chapter holds its peak while the first local is live", str(open))
	st["resolved"]["first_breath"] = true
	_check(CampaignRuntime.arcs_open(st).is_empty(), "unfired siblings stay hidden")
	_check(CampaignRuntime.open_step("first_breath", st) == -1, "first local complete")
	st["fired"]["spiral_breaks"] = true
	open = CampaignRuntime.arcs_open(st)
	_check(open.size() == 1 and open[0]["beats"] == ["spiral_breaks"], "spiral never waits for milk")
	st["fired"]["milk_runs_out"] = true
	st["resolved"]["milk_runs_out"] = true
	st["fired"]["find_the_milk"] = true
	open = CampaignRuntime.arcs_open(st)
	_check(open.size() == 1 and open[0]["step"] == 1 and open[0]["locals"] == {"a1_glow": 0, "a1_milk": 1}
			and open[0]["beats"] == ["spiral_breaks", "find_the_milk"], "parallel locals keep their own steps", str(open))
	var paths := CampaignRuntime.arcs_open({"fired": {"village_path_watched": true, "village_path_commons": true}})
	_check(paths.size() == 1 and paths[0]["width"] == 5
			and paths[0]["beats"] == ["village_path_commons", "village_path_watched"],
			"only eligible Village paths appear, in authored order", str(paths))
	_check(CampaignRuntime.lesson_arc("reap_season") == {"arc": "a0_season", "step": 2},
			"lesson position is local to its arc")
	var lessons := {"fired": {"lesson:superposition": true}, "resolved": {
			"lesson:core_loop": true, "lesson:contracts": true, "lesson:wayfinding": true}}
	open = CampaignRuntime.arcs_open(lessons)
	_check(open.size() == 1 and open[0]["arc"] == "chapter_tutorial" and open[0]["step"] == 1
			and open[0]["lessons"] == ["superposition"] and open[0]["beats"].is_empty(),
			"lesson-only steps advance without firing story flags", str(open))

	# Synthetic: outer = [[inner], [c]]; inner = [[a, b], [d]]. Peak 2, nested.
	CampaignRuntime._data = {
		"arcs": [
			{"id": "inner", "parent": "outer", "peak": 2, "beats": ["a", "b", "d"],
				"steps": [[{"beat": "a"}, {"beat": "b"}], [{"beat": "d"}]]},
			{"id": "outer", "parent": "", "peak": 2, "beats": ["a", "b", "d", "c"],
				"steps": [[{"arc": "inner"}], [{"beat": "c"}]]},
		],
		"beat_arcs": {"a": {"arc": "inner", "step": 0}, "b": {"arc": "inner", "step": 0},
			"d": {"arc": "inner", "step": 1}, "c": {"arc": "outer", "step": 1}},
	}
	CampaignRuntime._loaded = true
	_check(str(CampaignRuntime.arc_of("d").get("arc", "")) == "inner" and int(CampaignRuntime.arc_of("d")["step"]) == 1,
			"arc_of is the innermost arc and its step")
	_check(CampaignRuntime.top_arcs().size() == 1, "only the top-level arc is listed")
	var s := {"fired": {"a": true, "b": true}, "resolved": {}}
	var o: Array = CampaignRuntime.arcs_open(s)
	_check(o.size() == 1 and str(o[0]["arc"]) == "outer" and int(o[0]["step"]) == 0 and int(o[0]["width"]) == 2
			and o[0]["beats"].size() == 2, "step 1 open: both charges, width = peak", str(o))
	s["resolved"] = {"a": true}
	_check(CampaignRuntime.open_step("outer", s) == 0, "one of two resolved: step 1 stays open")
	s["resolved"] = {"a": true, "b": true}
	s["fired"]["d"] = true
	o = CampaignRuntime.arcs_open(s)
	_check(o.size() == 1 and o[0]["beats"] == ["d"] and int(o[0]["width"]) == 2, "inner step 2 is open", str(o))
	s["resolved"]["d"] = true
	_check(CampaignRuntime.open_step("outer", s) == 1, "the nested arc complete: outer moves to step 2")
	_check(CampaignRuntime.arcs_open(s).is_empty(), "step 2's charge has not fired: not open yet")
	s["fired"]["c"] = true
	_check(CampaignRuntime.arcs_open(s).size() == 1, "c fired: outer open on step 2")
	s["resolved"]["c"] = true
	_check(CampaignRuntime.open_step("outer", s) == -1, "all resolved: complete")

	CampaignRuntime.reload()
	_finish("Arcs runtime smoke")
