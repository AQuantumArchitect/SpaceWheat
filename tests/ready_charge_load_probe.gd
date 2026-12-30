extends "res://tests/smoke_test_base.gd"

## ready_charge_load_probe.gd — a save made with a ready story charge comes back paid, through
## both real load lanes: the reward in the loaded wallet, the words kept, the `done` beat logged.
##
##   godot --headless --script tests/ready_charge_load_probe.gd
##
## tests/test_ready_charge_load.py runs it.

const BOTTLE := "🍼"
const MILL := ["💨", "🔨"]

var app
var gsm


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _qm():
	return app.get_player_shell().quest_manager


func _knows_mill() -> bool:
	return gsm.active_farm.get_known_icons().any(
			func(i): return i.get("north", "") == MILL[0] and i.get("south", "") == MILL[1])


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	if prefix == "" or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(prefix):
		printerr("READY_CHARGE_LOAD_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	await process_frame
	gsm = root.get_node("GameStateManager")
	await app.start_game({"slot": -1, "scenario_id": "demos_normal", "headless": false})
	await _frames(30)

	var qm = _qm()
	for fid in ["first_breath", "village_stirs"]:
		qm.offer_story_quest(qm._story_flag_by_id(fid).get("arc_quest", {}).duplicate(true), fid)
	for step in qm._tutorial_steps:
		if str(step.get("tutorial_teaches", "")) == "entanglement":
			qm.offer_tutorial_quest(step)
	var staged := []
	for q in qm.active_quests.values():
		if str(q.get("source_flag", "")) in ["first_breath", "village_stirs"] \
				or str(q.get("tutorial_teaches", "")) == "entanglement":
			q["status"] = "ready"
			staged.append(int(q.get("id", -1)))
	_check(staged.size() == 3, "three ready charges stand", str(staged))
	_check(not _knows_mill(), "the mill word is not yet known")
	var bottles: int = gsm.active_farm.economy.get_resource(BOTTLE)
	_check(gsm.save_load.save_game(0), "saved with ready charges")
	var path: String = SaveStore.get_save_path(0)

	for lane in ["path", "slot"]:
		var old_farm = gsm.active_farm
		if lane == "path":
			_check(await gsm.save_load.load_and_apply_path(path), "path load succeeds")
		else:
			_check(await gsm.save_load.load_and_apply(0), "slot load succeeds")
		await _frames(30)
		qm = _qm()
		var farm = gsm.active_farm
		_check(farm != old_farm, "%s: a fresh farm is live" % lane)
		_check(staged.all(func(id): return not qm.active_quests.has(id)),
				"%s: no ready charge is left waiting" % lane)
		_check(qm.has_completed_flag("first_breath") and qm.has_completed_flag("village_stirs"),
				"%s: the story charges are completed" % lane)
		_check(farm.economy.get_resource(BOTTLE) == bottles + 1,
				"%s: the lesson's reward is in the loaded wallet" % lane,
				"saved %d, now %d" % [bottles, farm.economy.get_resource(BOTTLE)])
		_check(_knows_mill(), "%s: the taught word is kept" % lane, str(farm.get_known_icons()))
		var logged: int = farm.story_log.filter(func(e): return e.get("id", "") == "first_breath:done").size()
		_check(logged == 1, "%s: the done beat is logged once" % lane, str(logged))
	_finish("Ready charge load probe")
