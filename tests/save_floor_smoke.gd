extends "res://tests/smoke_test_base.gd"

## Reject obsolete saves, round-trip a fresh save, and check scenario isolation.

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Save floor smoke ===")

	SaveStore.ensure_save_dir()
	var fixture := "res://tests/fixtures/pre_beta_save_v3.tres"
	var slot0 := SaveStore.get_save_path(0)
	var src := FileAccess.open(fixture, FileAccess.READ)
	_check(src != null, "fixture readable")
	if src == null:
		_finish()
		return
	var dst := FileAccess.open(slot0, FileAccess.WRITE)
	dst.store_buffer(src.get_buffer(src.get_length()))
	dst.close()
	src.close()

	_check(SaveStore.peek_save_version(slot0) == 3, "April save declares v3")
	_check(not SaveStore.is_save_compatible(slot0), "v3 is below the compatibility floor")
	_check(SaveStore.load_state(0) == null, "load_state refuses the pre-beta save")
	var info := SaveStore.get_save_info(0)
	_check(bool(info.get("exists", false)), "slot still reads as existing (file kept)")
	_check(info.get("compatible", true) == false, "slot info marked incompatible")
	_check(str(info.get("summary", "")).find("incompatible") >= 0, "slot summary says incompatible")

	# v9 was the last save format before the plot action key changed.
	var legacy := FileAccess.open(slot0, FileAccess.WRITE)
	legacy.store_string("save_version = 9\n")
	legacy.close()
	_check(not SaveStore.is_save_compatible(slot0), "v9 is below the compatibility floor")
	_check(SaveStore.load_state(0) == null, "load_state refuses the previous version")
	_check(SaveStore.load_state_by_path(slot0) == null, "path loader refuses the previous version")
	_check(not SaveStore.get_save_info(0).get("compatible", true), "v9 slot marked incompatible")

	# v10 was the last save format before a deal became one operator (ask/pay/pieces_done):
	# a clean break, refused through the same old-save path.
	var prev := FileAccess.open(slot0, FileAccess.WRITE)
	prev.store_string("save_version = 10
")
	prev.close()
	_check(not SaveStore.is_save_compatible(slot0), "v10 is below the compatibility floor")
	_check(SaveStore.load_state(0) == null, "load_state refuses a v10 save")
	_check(SaveStore.load_state_by_path(slot0) == null, "path loader refuses a v10 save")
	var info10 := SaveStore.get_save_info(0)
	_check(bool(info10.get("exists", false)) and info10.get("compatible", true) == false, "v10 slot kept on disk, marked incompatible")
	_check(str(info10.get("summary", "")).find("incompatible") >= 0, "v10 slot summary says incompatible")

	var fresh = SaveStore.load_scenario("demos_normal")
	_check(fresh != null, "demos_normal scenario loads")
	if fresh != null:
		_check(fresh.save_version == GameState.CURRENT_SAVE_VERSION,
			"fresh state carries the current save version (v%d)" % GameState.CURRENT_SAVE_VERSION)
		_check(SaveStore.save_state(fresh, 0) == OK, "fresh save overwrites slot 0")
		_check(SaveStore.peek_save_version(slot0) == GameState.CURRENT_SAVE_VERSION,
			"written save declares v%d" % GameState.CURRENT_SAVE_VERSION)
		_check(SaveStore.load_state(0) != null, "current-version save loads")

	_check_scenario_isolation()

	# Clean up so other smokes see an empty dir.
	var dir = DirAccess.open(SaveStore.SAVE_DIR)
	if dir and dir.file_exists(slot0.get_file()):
		dir.remove(slot0.get_file())

	_finish()


func _check_scenario_isolation() -> void:
	var cached := ResourceLoader.load("res://Scenarios/demos_normal.tres") as GameState
	_check(cached != null, "packed scenario can be loaded into the resource cache")
	if cached == null:
		return
	var expected_icons := cached.known_icons.duplicate(true)
	var expected_quests := cached.quest_state.duplicate(true)
	cached.quest_state["cache_probe"] = true

	var first := SaveStore.load_scenario("demos_normal")
	_check(first != null, "first scenario copy loads")
	if first == null:
		return
	_check(first.quest_state == expected_quests, "scenario load bypasses the cached template")
	first.known_icons[0]["north"] = "changed"
	first.known_icons.append({"north": "☀️", "south": "🌙"})
	first.quest_state["session_probe"] = true

	var second := SaveStore.load_scenario("demos_normal")
	_check(second != null, "second scenario copy loads")
	if second == null:
		return
	_check(second.known_icons == expected_icons, "second scenario has pristine known icons")
	_check(second.quest_state == expected_quests, "second scenario has pristine quest state")

