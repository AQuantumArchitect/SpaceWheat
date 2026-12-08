extends "res://tests/smoke_test_base.gd"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	if args.size() != 1 or not user_dir.begins_with(args[0].replace("\\", "/").simplify_path() + "/"):
		_fail("user data directory must be inside the temporary test directory")
		_finish("Wipe play state probe")
		return

	var save_files := [
		"user://saves/save_slot_1.tres",
		"user://saves/nested/deeper/.old-save",
		"user://saves_backup_1/nested/save_slot_2.tres",
		"user://save_slot_0",
		"user://autosave_0.tres",
	]
	var kept_files := [
		"user://settings.cfg",
		"user://logs/reset-probe.log",
		"user://shader_cache/reset-probe.cache",
		"user://saves_backup_notes.txt",
		"user://save_slot_notes/keep.txt",
	]
	for path in save_files + kept_files:
		if not _seed_file(path):
			_fail("seed %s" % path)
			_finish("Wipe play state probe")
			return

	_check(SaveStore.wipe_play_state() == save_files.size(), "removed five save files")
	_check(DirAccess.dir_exists_absolute("user://saves"), "save directory recreated")
	_check(DirAccess.get_files_at("user://saves").is_empty(), "save directory has no files")
	_check(not DirAccess.dir_exists_absolute("user://saves/nested"), "nested save tree removed")
	_check(not DirAccess.dir_exists_absolute("user://saves_backup_1"), "backup tree removed")
	_check(not FileAccess.file_exists("user://save_slot_0"), "loose slot removed")
	_check(not FileAccess.file_exists("user://autosave_0.tres"), "loose autosave removed")
	for path in kept_files:
		_check(FileAccess.get_file_as_string(path) == "probe", "%s preserved" % path)
	_check(SaveStore.wipe_play_state() == 0, "repeated wipe removes nothing")
	_finish("Wipe play state probe")


func _seed_file(path: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("probe")
	file.close()
	return FileAccess.get_file_as_string(path) == "probe"
