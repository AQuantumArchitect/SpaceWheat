extends "res://tests/smoke_test_base.gd"

## The arcs layer, read-only (CampaignRuntime.arc_of / arc / arcs_open): the
## compiled data answers, and a synthetic two-step arc with a nested arc shows
## the open step and the reserved width following the quest state.
## Run: godot --headless --script tests/arcs_runtime_smoke.gd


class LedgerStub:
	extends Node
	var completed_quests: Array = [{"tutorial_teaches": "core_loop"}]
	var active_quests: Dictionary = {1: {"tutorial_teaches": "wayfinding"}}
	var story_offers: Dictionary = {2: {"tutorial_teaches": "contracts"}}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Arcs runtime smoke ===")
	CampaignRuntime.reload()
	var fb := CampaignRuntime.arc_of("first_breath")
	_check(str(fb.get("arc", "")) == "breath" and int(fb.get("step", -1)) == 0,
			"arc_of a beat is its innermost arc and step", str(fb))
	_check(CampaignRuntime.arc_of("no_such_beat").is_empty(), "arc_of an unknown beat is empty")
	var a := CampaignRuntime.arc("breath")
	_check(int(a.get("peak", -1)) == 1 and a.get("steps", []).size() == 2, "arc() gives steps and peak", str(a))
	_check(int(CampaignRuntime.arc("milk").get("peak", -1)) == 1, "milk's widest step is one charge")
	_check(int(CampaignRuntime.arc("demos").get("peak", -1)) == 0, "nested arcs take no slot")
	_check(CampaignRuntime.arc("nope").is_empty(), "arc() of an unknown id is empty")
	var mill := CampaignRuntime.lesson_arc("contracts")
	_check(str(mill.get("arc", "")) == "mill" and int(mill.get("step", -1)) == 0,
			"lesson_arc names the arc and step", str(mill))
	_check(CampaignRuntime.lesson_arc("nope").is_empty() and CampaignRuntime.lesson_arc("").is_empty(),
			"lesson_arc of an unknown lesson is empty")

	# Real data: nothing fired -> nothing open; a fired, unresolved offer -> open under the top arc.
	_check(CampaignRuntime.arcs_open({}).is_empty(), "no state: no arc open")
	var early: Array = CampaignRuntime.arcs_open({"fired": {"first_breath": true}, "resolved": {}})
	_check(early.is_empty(), "a beat on a later step of the Forest is not live yet", str(early))
	# The Forest's first five steps done: breath is on the step that is open.
	var done := {}
	for k in ["lesson:wayfinding", "druid_opens", "lesson:superposition", "loom_opens", "lesson:entanglement"]:
		done[k] = true
	var st := {"fired": {"first_breath": true}, "resolved": done.duplicate()}
	var open: Array = CampaignRuntime.arcs_open(st)
	_check(open.size() == 1 and str(open[0]["arc"]) == "demos" and int(open[0]["step"]) == 0
			and open[0]["beats"] == ["first_breath"] and open[0]["lessons"] == []
			and open[0]["locals"] == {"breath": 0}
			and int(open[0]["width"]) == int(CampaignRuntime.arc("demos")["peak"]),
			"a fired unresolved offer is the one live charge", str(open))
	st["resolved"]["first_breath"] = true
	_check(CampaignRuntime.arcs_open(st).is_empty(), "resolved, nothing else fired: nothing live")
	_check(CampaignRuntime.open_step("breath", st) == 1, "breath moves to its second step")
	_check(CampaignRuntime.open_step("demos", st) == 0, "the top arc stays on its one step")
	open = CampaignRuntime.arcs_open({"fired": {"lesson:wayfinding": true}, "resolved": {}})
	_check(open.size() == 1 and open[0]["lessons"] == ["wayfinding"] and open[0]["locals"] == {"forest": 0},
			"a live lesson is a charge like a beat", str(open))

	# state_from reads the lesson ledgers: offered or held is fired, completed is resolved.
	var qm := LedgerStub.new()
	var from := CampaignRuntime.state_from(qm, null)
	_check(from["fired"].has("lesson:core_loop") and from["resolved"].has("lesson:core_loop"),
			"a completed lesson is fired and resolved", str(from))
	_check(from["fired"].has("lesson:wayfinding") and not from["resolved"].has("lesson:wayfinding"),
			"a held lesson is fired, not resolved", str(from))
	_check(from["fired"].has("lesson:contracts") and not from["resolved"].has("lesson:contracts"),
			"an offered lesson is fired, not resolved", str(from))
	qm.free()

	# Synthetic: outer = [[inner], [c]]; inner = [[a, b, lesson x], [d]]. Peak 2, nested.
	CampaignRuntime._data = {
		"arcs": [
			{"id": "inner", "parent": "outer", "peak": 2, "beats": ["a", "b", "d"],
				"steps": [[{"beat": "a"}, {"beat": "b"}, {"lesson": "x"}], [{"beat": "d"}]]},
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
	_check(CampaignRuntime.open_step("outer", s) == 0 and CampaignRuntime.open_step("inner", s) == 0,
			"an unresolved lesson charge holds its step")
	s["resolved"]["lesson:x"] = true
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
