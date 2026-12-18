extends "res://tests/smoke_test_base.gd"


func _init() -> void:
	call_deferred("_run")


func _beat(farm: Node, id: String) -> void:
	farm.story_flags_fired[id] = true
	farm.story_log.append({"id": id, "display_name": id})
	farm.stamp_story_checkpoint(id, {"display_name": id})


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix.is_empty() or not user_dir.begins_with(prefix + "/") or not SaveStore.list_story_checkpoints().is_empty():
		printerr("Story probe requires an isolated empty user directory")
		quit(2)
		return

	var gsm = root.get_node("GameStateManager")
	var boot = root.get_node("BootManager")
	var farm = await boot.boot_session({"slot": -1, "scenario_id": "demos_normal", "headless": true})
	_check(farm != null, "fresh boot")
	if not farm:
		_finish()
		return
	var coordinator = gsm.save_load
	var manual: int = gsm.last_active_slot
	var throttle: int = coordinator._last_autosave_ms
	farm.sim_time_s = 12.5
	farm.time_history.record("garden", {"0": {"x": 0.0, "y": 0.0, "z": 1.0, "p0": 1.0, "north": "n", "south": "s"}})
	_beat(farm, "first")
	coordinator.bind_story_checkpoints(farm)
	_beat(farm, "second")
	SaveStore._story_slots.clear()
	var rows := SaveStore.list_story_checkpoints()
	_check(rows.size() == 2, "same-tick checkpoints persist across a cold read")
	if rows.size() != 2:
		_finish()
		return
	_check(rows[0].beat_id == "second" and rows[0].sequence == 2, "one write per signal, newest first")
	var path: String = rows[1].path
	var first := SaveStore.load_state_by_path(path)
	_check(first and first.story_flags_fired.has("first") and not first.story_flags_fired.has("second"),
		"first snapshot predates second beat")
	_check(first and first.session_sim_seconds == 12.5 and first.story_log.back().sim_time_s == 12.5,
		"checkpoint and log agree on exact time")
	_check(first and not first.fractal_atlas.is_empty() and not first.biome_states.is_empty(), "full game snapshot")
	_check(gsm.last_active_slot == manual and coordinator._last_autosave_ms == throttle, "manual target and throttle untouched")
	var ok: bool = await coordinator.load_and_apply_path(path)
	farm = gsm.active_farm
	_check(ok and farm and farm.sim_time_s == 12.5, "path restore with clock")
	if not ok or not farm:
		_finish()
		return
	_check(farm.time_history.points.size() == 1, "one display sample restored")
	_check(not gsm.capture_state_from_game().has_meta("story_checkpoint"), "fresh capture has no checkpoint label")
	farm.sim_time_s = 25.25
	_beat(farm, "first")
	rows = SaveStore.list_story_checkpoints()
	_check(rows.size() == 2 and rows[0].path == path and rows[0].sim_time_s == 25.25,
		"path-loaded farm replaces repeated beat in place")
	farm.stamp_story_checkpoint("late", {})
	farm.story_log.append({"id": "late"})
	await process_frame
	rows = SaveStore.list_story_checkpoints()
	var late := SaveStore.load_state_by_path(rows[0].path)
	_check(rows.size() == 3 and rows[0].beat_id == "late" and late.story_log.back().sim_time_s == 25.25,
		"deferred stamp included when StoryEngine runs second")
	gsm.phase = load("res://Core/GameState/SessionLifecycle.gd").SessionPhase.BOOTING
	_beat(farm, "ignored")
	gsm.phase = load("res://Core/GameState/SessionLifecycle.gd").SessionPhase.RUNNING
	_check(SaveStore.list_story_checkpoints().size() == 3, "boot events ignored")

	var other := GameState.new()
	other.scenario_id = "other"
	_check(SaveStore.save_story_checkpoint(other, "first", "Other") == OK and
		SaveStore.list_story_checkpoints().size() == 4, "scenario separates matching beat IDs")
	var limit := SaveStore.STORY_CHECKPOINT_LIMIT
	for i in range(limit + 2):
		other.save_timestamp = 1000 + i
		_check(SaveStore.save_story_checkpoint(other, "../beat/%d" % i, "Beat") == OK, "write %d" % i)
	SaveStore._story_slots.clear()
	rows = SaveStore.list_story_checkpoints()
	_check(rows.size() == limit and rows.back().beat_id == "../beat/2" and rows.front().beat_id == "../beat/%d" % (limit + 1),
		"only the most recent distinct beats survive rotation")
	var files := DirAccess.get_files_at(SaveStore.STORY_CHECKPOINT_DIR)
	_check(files.size() == limit and DirAccess.get_directories_at(SaveStore.STORY_CHECKPOINT_DIR).is_empty(),
		"no dated files, extra metadata, or beat subdirectories")
	for i in range(SaveStore.NUM_SAVE_SLOTS):
		_check(not SaveStore.save_exists(i), "manual slot %d untouched" % i)
	for i in range(SaveStore.NUM_AUTO_SLOTS):
		_check(not SaveStore.auto_save_exists(i), "autosave %d untouched" % i)
	_check(not FileAccess.file_exists(SaveStore.get_save_artifact_index_path()), "manual artifact index untouched")
	_finish("Story checkpoints")
