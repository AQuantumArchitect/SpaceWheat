extends "res://tests/smoke_test_base.gd"

## A lesson's count gates count from its offer: what was done before it does not
## pay it, the baseline is saved with the quest, and a quest saved without one
## counts from zero. State gates are unchanged. Runs the REAL QuestManager.

const ChargeGlyph := preload("res://Core/Story/ChargeGlyph.gd")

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


func _farm() -> Node:
	var farm := FarmStub.new()
	root.add_child(farm)
	return farm


func _def(qm: Node, teaches: String) -> Dictionary:
	for step in qm._tutorial_steps:
		if str(step.get("tutorial_teaches", "")) == teaches:
			return step
	return {}


func _live(qm: Node, teaches: String) -> Dictionary:
	for q in qm.active_quests.values():
		if str(q.get("tutorial_teaches", "")) == teaches:
			return q
	return {}


func _score(qm: Node, q: Dictionary) -> float:
	return qm._evaluate_quest_state_predicates(q.get("state_predicates", []))


func _do(qm: Node, gate: String, times: int = 1) -> void:
	for i in range(times):
		qm.record_quantum_action(gate, {"success": true})


## A kept market contract, as the history holds one.
func _kept(faction: String) -> Dictionary:
	return {"category": "FACTION", "faction": faction, "market_offer_id": 1, "status": "completed"}


func _run() -> void:
	print("\n=== Lesson baseline smoke ===")
	_gsm = root.get_node("GameStateManager")
	var prev = _gsm.active_farm

	# core_loop: the strike and gather of the lesson before do not pay it.
	var qm = _manager(_farm())
	_do(qm, "measure", 3)
	_do(qm, "pop", 2)
	qm.offer_tutorial_quest(_def(qm, "core_loop"))
	var q := _live(qm, "core_loop")
	_check(_score(qm, q) < 0.5, "work done before the offer does not count", str(_score(qm, q)))
	_check(qm.count_since_offer(q["state_predicates"][0]) == 0, "the count starts at zero")
	_check(not _def(qm, "core_loop")["state_predicates"][0].has("baseline"),
		"the authored lesson is not stamped")
	_do(qm, "measure")
	_check(qm.count_since_offer(q["state_predicates"][0]) == 1, "a strike after the offer counts")
	_check(_score(qm, q) < 0.85, "half the loop is not the loop", str(_score(qm, q)))

	# The baseline rides the save, through the restore's lesson re-read.
	var saved: Dictionary = qm.to_save_dict().duplicate(true)
	var qm2 = _manager(_farm())
	qm2.restore_from_save_dict(saved)
	var q2 := _live(qm2, "core_loop")
	_check(int(q2["state_predicates"][0].get("baseline", -1)) == 3
			and int(q2["state_predicates"][1].get("baseline", -1)) == 2,
		"the baseline is restored with the quest", str(q2.get("state_predicates")))
	_check(_score(qm2, q2) < 0.85, "and still holds after the load", str(_score(qm2, q2)))
	_do(qm2, "pop")
	_check(_score(qm2, q2) >= 0.85, "one strike and one gather after the offer pay it",
		str(_score(qm2, q2)))

	# A quest saved without a baseline counts as it did.
	for pred in saved["active"].values()[0]["state_predicates"]:
		pred.erase("baseline")
	var qm3 = _manager(_farm())
	qm3.restore_from_save_dict(saved)
	var q3 := _live(qm3, "core_loop")
	_check(_score(qm3, q3) >= 0.85, "an old save's lesson counts from zero", str(_score(qm3, q3)))

	# The same rule for the kept-contract count.
	var qm4 = _manager(_farm())
	qm4.completed_quests.append(_kept("Millwright's Union"))
	qm4.offer_tutorial_quest(_def(qm4, "contracts"))
	var c := _live(qm4, "contracts")
	_check(_score(qm4, c) < 0.85, "a contract kept before the offer does not count")
	qm4.completed_quests.append(_kept("Millwright's Union"))
	_check(_score(qm4, c) >= 0.85, "a contract kept after it does", str(_score(qm4, c)))
	var beat := {"type": "contracts_kept_gte", "faction": "Millwright's Union", "value": 2}
	_check(qm4.count_since_offer(beat) == 2, "a beat's ask still counts every contract")
	_check(qm4.count_since_offer({"type": "active_biome_is", "biome": "Village"}) == null,
		"a state gate has no count")

	# The page reads the same count as the gate.
	var rd: Dictionary = ChargeGlyph.read(c["state_predicates"][0], qm4, null)
	_check(int(rd.get("have", -1)) == 1, "the page shows the count since the offer", str(rd.get("have")))

	_gsm.active_farm = prev
	_finish("Lesson baseline smoke")
