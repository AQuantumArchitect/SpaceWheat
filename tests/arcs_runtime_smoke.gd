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
	_check(str(fb.get("arc", "")) == "first_breath" and int(fb.get("step", -1)) == 0,
			"arc_of a seeded beat is its own one-step arc", str(fb))
	_check(CampaignRuntime.arc_of("no_such_beat").is_empty(), "arc_of an unknown beat is empty")
	var a := CampaignRuntime.arc("first_breath")
	_check(int(a.get("peak", -1)) == 1 and a.get("steps", []).size() == 1, "arc() gives steps and peak", str(a))
	_check(int(CampaignRuntime.arc("first_harvest").get("peak", -1)) == 0, "a milestone arc takes no slot")
	_check(CampaignRuntime.arc("nope").is_empty(), "arc() of an unknown id is empty")

	# Real data: nothing fired -> nothing open; a fired, unresolved offer -> open, width 1.
	_check(CampaignRuntime.arcs_open({}).is_empty(), "no state: no arc open")
	var st := {"fired": {"first_breath": true}, "resolved": {}}
	var open: Array = CampaignRuntime.arcs_open(st)
	_check(open.size() == 1 and str(open[0]["arc"]) == "first_breath" and int(open[0]["width"]) == 1
			and int(open[0]["step"]) == 0, "a fired unresolved offer is the one open arc", str(open))
	st["resolved"] = {"first_breath": true}
	_check(CampaignRuntime.arcs_open(st).is_empty(), "resolved: the arc is complete and drops out")
	_check(CampaignRuntime.open_step("first_breath", st) == -1, "open_step is -1 for a complete arc")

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
