extends "res://tests/smoke_test_base.gd"

## A save written under the old lesson order, restored into the new one: the live
## lesson keeps its name, the next one is the lowest not yet done, and only the
## completed lessons hand anything off. Runs the REAL QuestManager.

class FarmStub extends Node:
	var story_flags_fired: Dictionary = {}


var _gsm: Node


func _init() -> void:
	call_deferred("_run")


func _manager(farm: Node) -> Node:
	_gsm.active_farm = farm
	var qm = load("res://Core/Quests/QuestManager.gd").new()
	root.add_child(qm)
	qm.set_physics_process(false)
	return qm


func _lesson(qm: Node, teaches: String) -> Dictionary:
	for step in qm._tutorial_steps:
		if str(step.get("tutorial_teaches", "")) == teaches:
			return step
	return {}


## A saved TUTORIAL quest under the OLD order: a welded chain and an old index.
func _saved(qm: Node, teaches: String, old_step: int, id: int, status: String) -> Dictionary:
	var q: Dictionary = _lesson(qm, teaches).duplicate(true)
	q.merge({"id": id, "category": "TUTORIAL", "status": status, "tutorial_step": old_step,
		"chain_unlocks": [{"tutorial_teaches": "stale"}]}, true)
	return q


func _offered(qm: Node) -> Array:
	var out: Array = []
	for q in qm.story_offers.values():
		out.append(str(q.get("tutorial_teaches", "")))
	return out


## The completion path a claim ends in (no reward to price here).
func _complete(qm: Node, id: int) -> void:
	qm._finalize_quest_completion(id, qm.active_quests[id], null, {})


func _run() -> void:
	print("\n=== Lessons restore smoke ===")
	_gsm = root.get_node("GameStateManager")
	var prev = _gsm.active_farm

	# (a) contracts live, core_loop done.
	var farm := FarmStub.new()
	root.add_child(farm)
	var qm = _manager(farm)
	qm.restore_from_save_dict({
		"active": {1: _saved(qm, "contracts", 1, 1, "active")},
		"completed": [_saved(qm, "core_loop", 0, 0, "completed")],
		"next_id": 5,
	})
	var live: Dictionary = qm.active_quests.get(1, {})
	_check(int(live.get("tutorial_step", -1)) == 4, "contracts takes its new step", str(live.get("tutorial_step")))
	_check(not live.has("chain_unlocks") and not qm.completed_quests[0].has("chain_unlocks"),
		"restored quests drop chain_unlocks")
	_check(not farm.story_flags_fired.has("druid_opens") and not farm.story_flags_fired.has("loom_opens"),
		"lessons not yet done hand off nothing", str(farm.story_flags_fired.keys()))
	_complete(qm, 1)
	_check(_active(qm) == ["wayfinding"] and _offered(qm).is_empty(),
		"after contracts, the lowest lesson not done, already signed", str(_active(qm)))
	_complete(qm, int(qm.active_quests.keys()[0]))
	_check(_active(qm) == ["superposition"], "then superposition (core_loop is done)", str(_active(qm)))
	_check(farm.story_flags_fired.has("druid_opens"), "completing wayfinding opens the Druid")
	qm.queue_free()

	# (b) a completed lesson whose hand-off never fired gets it on load.
	var farm2 := FarmStub.new()
	root.add_child(farm2)
	var qm2 = _manager(farm2)
	qm2.restore_from_save_dict({
		"active": {},
		"completed": [_saved(qm2, "wayfinding", 2, 0, "completed")],
		"next_id": 5,
	})
	_check(farm2.story_flags_fired.has("druid_opens"), "a done wayfinding fires druid_opens on load")
	_check(not farm2.story_flags_fired.has("loom_opens"), "and nothing of superposition's")

	# The load heal: a lane holding nothing offers the lowest lesson not done.
	farm2.story_flags_fired["tutorial_seen"] = 1
	qm2._heal_tutorial_lane(farm2)
	_check(_active(qm2) == ["core_loop"] and _offered(qm2).is_empty(),
		"the heal offers core_loop after wayfinding", str(_offered(qm2)) + str(_active(qm2)))

	# (c) a save written before quests carried `hat`: the lesson and the story charge
	# both take it from what the campaign authors now.
	var farm3 := FarmStub.new()
	root.add_child(farm3)
	var qm3 = _manager(farm3)
	var old_lesson := _saved(qm3, "contracts", 1, 1, "active")
	old_lesson.erase("hat")
	var flag: Dictionary = qm3._story_flag_by_id("first_breath")
	var old_arc: Dictionary = (flag.get("arc_quest", {}) as Dictionary).duplicate(true)
	old_arc.merge({"id": 2, "category": "ARC", "status": "active", "source_flag": "first_breath"}, true)
	old_arc.erase("hat")
	qm3.restore_from_save_dict({"active": {1: old_lesson, 2: old_arc}, "completed": [], "next_id": 5})
	var want_lesson := str(_lesson(qm3, "contracts").get("hat", ""))
	var want_arc := str((flag.get("arc_quest", {}) as Dictionary).get("hat", ""))
	_check(want_lesson != "" and str(qm3.active_quests.get(1, {}).get("hat", "")) == want_lesson,
		"a restored lesson takes its hat", str(qm3.active_quests.get(1, {}).get("hat")))
	_check(want_arc != "" and str(qm3.active_quests.get(2, {}).get("hat", "")) == want_arc,
		"a restored story charge takes its hat", str(qm3.active_quests.get(2, {}).get("hat")))
	qm3.queue_free()

	_gsm.active_farm = prev
	_finish("Lessons restore smoke")


func _active(qm: Node) -> Array:
	var out: Array = []
	for q in qm.active_quests.values():
		out.append(str(q.get("tutorial_teaches", "")))
	return out
