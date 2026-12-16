extends "res://tests/smoke_test_base.gd"

const UIProgression = preload("res://UI/Core/UIProgression.gd")
const QuestStateProjection = preload("res://Core/Quests/QuestStateProjectionService.gd")


class FarmStub extends Node:
	var grid = null
	var story_flags_fired: Dictionary = {}
	var terminal_pool = null
	var faction_density = null


class GridStub extends RefCounted:
	var berry := BerryPhaseRegister.new()

	func get_biome(biome_name: String) -> Variant:
		if biome_name != "StarterForest":
			return null
		return {"quantum_computer": {"berry_register": berry}}


class QuestManagerStub extends QuestManager:
	var flags: Array = []

	func get_all_story_flags() -> Array:
		return flags

	func get_story_offers() -> Array:
		return story_offers.values()


class ShellStub extends Node:
	var quantum_instrument := {"current_plot_idx": 0}


var fixtures: Node


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cases := {
		"berry_fast_forward": _berry_fast_forward,
		"closed_lifts": _closed_lifts,
		"arc_priority": _arc_priority,
		"accepted_arc": _accepted_arc,
		"knot_accept": _knot_accept,
		"arc_keyboard": _arc_keyboard,
		"toast_layout": _toast_layout,
	}
	for test_case in cases:
		fixtures = Node.new()
		root.add_child(fixtures)
		var passed_before := passed
		var failed_before := failed
		await cases[test_case].call()
		print("%s: %d passed, %d failed" % [test_case, passed - passed_before, failed - failed_before])
		root.get_node("GameStateManager").active_farm = null
		fixtures.queue_free()
		await process_frame
	_finish("Arc grammar and knot honesty")


func _mount_farm() -> FarmStub:
	var farm := FarmStub.new()
	farm.grid = GridStub.new()
	fixtures.add_child(farm)
	root.get_node("GameStateManager").active_farm = farm
	return farm


func _mount_shell() -> PlayerShell:
	var shell: PlayerShell = load("res://UI/PlayerShell.tscn").instantiate()
	fixtures.add_child(shell)
	return shell


func _press(shell: PlayerShell, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	shell._input(event)


func _arc_keyboard() -> void:
	var shell := _mount_shell()
	await process_frame
	_press(shell, KEY_X)
	var overlay = shell.overlay_stack.get_top()
	_check(overlay is ControlsOverlay, "X opens Playthrough")
	if overlay is ControlsOverlay:
		_press(shell, KEY_Y)
		_check(overlay.get_snapshot()["frame_id"] == "arc", "Y selects Arc")


func _berry_fast_forward() -> void:
	var farm := _mount_farm()
	var shell := ShellStub.new()
	fixtures.add_child(shell)
	shell.add_to_group("player_shell")
	root.get_node("ActiveBiomeManager").set_active_biome("StarterForest")
	_check(not UIProgression.fast_fwd_key_keeps_fast_fwd(), "untracked plot has no Fast-Fwd override")
	_check(UIProgression.attend_key_would_attend(), "Ace F would otherwise Attend the unbound plot")
	farm.grid.berry.start_tracking(0)
	_check(UIProgression.fast_fwd_key_keeps_fast_fwd(), "tracking the focused plot preserves Fast-Fwd")
	_check(not UIProgression.attend_key_would_attend(), "tracking the focused plot suppresses Attend")


func _loop_points(turns: int, z: float) -> PackedFloat64Array:
	var points := PackedFloat64Array()
	var radius := sqrt(1.0 - z * z)
	for i in range(121):
		var fraction := float(i) / 120.0
		var angle := TAU * turns * fraction
		var omega := angle * (1.0 - z)
		points.append_array(PackedFloat64Array([radius * cos(angle), radius * sin(angle), z, omega]))
	return points


func _closed_lifts() -> void:
	var farm := _mount_farm()
	var qm := QuestManager.new()
	fixtures.add_child(qm)
	qm.set_physics_process(false)
	var loops: Array = farm.grid.berry.frozen_loops()
	var winding_quest: Dictionary = _arc_quest(qm, "the_knot")
	var closure_quest: Dictionary = _arc_quest(qm, "close_it_upstairs")
	if winding_quest.is_empty() or closure_quest.is_empty():
		return
	var open_a := _loop_points(3, 2.0 / 3.0)
	var open_b := _loop_points(1, 0.0)
	_check(not KnotRegister.is_closed_upstairs(open_a) and not KnotRegister.is_closed_upstairs(open_b),
		"fixture has two open lifts")
	loops.assign([{"qubit": 0, "points": open_a}, {"qubit": 1, "points": open_b}])
	var threshold: float = QuestStateProjection.COMPLETION_THRESHOLD
	_check(_objective_score(qm, winding_quest) >= threshold, "Wind Twice scores diagnostic winding")
	_check(_objective_score(qm, closure_quest) < threshold, "Walk It Twice refuses open lifts")
	loops[0] = {"qubit": 0, "points": _loop_points(2, 0.0)}
	_check(_objective_score(qm, closure_quest) < threshold, "one closed lift is insufficient")
	loops[1] = {"qubit": 1, "points": _loop_points(3, 1.0 / 3.0)}
	_check(_objective_score(qm, closure_quest) >= threshold, "Walk It Twice accepts two closed lifts")


func _objective_score(qm: QuestManager, quest: Dictionary) -> float:
	var scores: Array[float] = []
	for predicate in quest["state_predicates"]:
		scores.append(qm.evaluate_predicate_score(predicate))
	return QuestMath.smooth_and(scores)


func _arc_quest(qm: QuestManager, flag_id: String) -> Dictionary:
	for flag in qm.get_all_story_flags():
		if flag["id"] == flag_id:
			var offer: Dictionary = flag.get("arc_quest", {})
			_check(not offer.is_empty(), "%s has a campaign offer" % flag_id)
			return offer
	_fail("campaign flag missing: %s" % flag_id)
	return {}


func _arc_priority() -> void:
	var qm := QuestManagerStub.new()
	fixtures.add_child(qm)
	qm.set_physics_process(false)
	qm.flags = [
		{"id": "earlier_optional", "act": 1},
		{"id": "later_gate", "act": 3},
		{"id": "island_free", "act": 6,
			"predicates": [{"type": "story_flag_set", "id": "later_gate"}]},
	]
	qm.story_offers = {1: _offer(1, "earlier_optional"), 2: _offer(2, "later_gate")}
	_check(IntroVoice.live_door(qm).get("id") == "later_gate", "later campaign gate leads")
	qm.story_offers.erase(2)
	_check(IntroVoice.live_door(qm).get("id") == "earlier_optional", "optional offer remains available")


func _toast_layout() -> void:
	var shell := _mount_shell()
	await process_frame
	shell.show_hint("A visible hint", 2)
	await process_frame
	await process_frame
	var toast := shell.find_child("HintToastStack", true, false) as Control
	_check(toast != null and toast.get_child_count() == 1, "hint produced a toast")
	if toast == null or toast.get_child_count() != 1:
		return
	var rect: Rect2 = toast.get_child(0).get_global_rect()
	var viewport := shell.get_viewport_rect()
	_check(rect.has_area() and viewport.encloses(rect), "toast is fully inside the viewport", str(rect))
	_check(rect.end.y < viewport.end.y - 2 * shell.layout_manager.get_action_row_height(),
		"toast clears the action rows")


func _offer(id: int, flag_id: String) -> Dictionary:
	return {"id": id, "category": "ARC", "status": "story", "source_flag": flag_id}


func _accepted_arc() -> void:
	var qm := QuestManagerStub.new()
	fixtures.add_child(qm)
	qm.set_physics_process(false)
	var offer := _offer(1, "the_knot")
	offer["state_predicates"] = [{"type": "biome_loops_linked", "biome": "StarterForest", "value": 2}]
	qm.story_offers[1] = offer
	var rows := IntroVoice.doors_ahead(6, qm)
	_check(rows.size() == 1 and rows[0].get("kind") == "arc_quest", "unsigned teaching has an Arc row")
	_check(qm.accept_quest(offer), "signing accepts the Arc offer")
	_check(IntroVoice.live_door(qm).get("lane") == "NOW", "accepted teaching is live work")
	_check(IntroVoice.doors_ahead(6, qm).is_empty(), "accepted teaching leaves Arc")
	_check(qm.charge_quests().has(offer), "accepted teaching appears on Charge")


func _knot_accept() -> void:
	var qm := QuestManager.new()
	fixtures.add_child(qm)
	qm.set_physics_process(false)
	var offer := _arc_quest(qm, "the_knot")
	if offer.is_empty():
		return
	qm.offer_story_quest(offer.duplicate(true), "the_knot")
	var offers := qm.get_story_offers()
	_check(offers.size() == 1, "Wind Twice is available to accept")
	if offers.size() != 1:
		return
	_check(qm.accept_quest(offers[0]), "Wind Twice can be accepted")
	_check(not qm.has_completed_flag("the_knot"), "accept does not complete Wind Twice")
	_check(qm.charge_quests().size() == 1, "Wind Twice becomes held work")
