extends "res://tests/smoke_test_base.gd"

## The save store's fixes, run for real: a saved density matrix decodes into buffers of its
## own, a save newer than this build is refused, and the version peek reads the header of a
## large file.

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix == "" or not user_dir.begins_with(prefix):
		printerr("SAVE_STORE_FIXES_PROBE refusing to run: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	SaveStore.ensure_save_dir()
	_check_codec_round_trip()
	_check_newer_save_refused()
	_check_peek_on_large_file()
	_finish("Save store fixes probe")


func _check_codec_round_trip() -> void:
	var serializer := GameStateSerializer.new()
	var live := ComplexMatrix.new(4)
	for i in range(4):
		live.set_element(i, i, Complex.new(0.25, 0.0))
	# Dense packing is the case that hands out the live store: fill past the sparse cut.
	for i in range(4):
		for j in range(4):
			if i != j:
				live.set_element(i, j, Complex.new(0.01, 0.0))
	var encoded: Dictionary = serializer._encode_complex_matrix(live)
	_check(str(encoded.get("format", "")) == "dense", "the matrix under test packs dense")
	live.set_element(0, 0, Complex.new(0.9, 0.0))
	_check(is_equal_approx(encoded["data"][0], 0.25), "a capture does not follow the live matrix",
		str(encoded["data"][0]))

	var state := GameState.new()
	state.save_version = GameState.CURRENT_SAVE_VERSION
	state.biome_states = {"Probe": {"density_matrix": encoded}}
	var path := SaveStore.SAVE_DIR + "codec_probe.tres"
	_check(SaveStore.save_state_to_path(state, path) == OK, "the capture saves")
	var loaded := SaveStore.load_state_by_path(path)
	_check(loaded != null, "the capture loads")
	if loaded == null:
		return
	var saved: Dictionary = loaded.biome_states["Probe"]["density_matrix"]
	var first = serializer._decode_complex_matrix(saved)
	var second = serializer._decode_complex_matrix(saved)
	_check(is_equal_approx(first.get_diagonal_real(0), 0.25), "the loaded matrix holds what was captured")
	first.set_element(0, 0, Complex.new(0.75, 0.0))
	_check(is_equal_approx(second.get_diagonal_real(0), 0.25), "writing one decode leaves the other alone",
		str(second.get_diagonal_real(0)))
	_check(is_equal_approx(saved["data"][0], 0.25), "writing a decode leaves the loaded save alone",
		str(saved["data"][0]))


func _check_newer_save_refused() -> void:
	var state := GameState.new()
	state.save_version = GameState.CURRENT_SAVE_VERSION + 1
	var slot0 := SaveStore.get_save_path(0)
	_check(SaveStore.save_state_to_path(state, slot0) == OK, "a newer-version file is written")
	_check(SaveStore.peek_save_version(slot0) == GameState.CURRENT_SAVE_VERSION + 1,
		"the newer version is read", str(SaveStore.peek_save_version(slot0)))
	_check(not SaveStore.is_save_compatible(slot0), "a newer save is not compatible")
	_check(SaveStore.load_state(0) == null, "load_state refuses a newer save")
	_check(SaveStore.load_state_by_path(slot0) == null, "the path loader refuses a newer save")


func _check_peek_on_large_file() -> void:
	var path := SaveStore.SAVE_DIR + "large_probe.tres"
	var head := "[gd_resource type=\"Resource\" format=3]\n\n[resource]\nsave_version = %d\n" % GameState.CURRENT_SAVE_VERSION
	# A body past 64 KiB, with a four-byte character lying across the 65536th byte.
	var pad := 65534 - head.to_utf8_buffer().size() - "body = \"".to_utf8_buffer().size()
	var text := head + "body = \"" + "x".repeat(pad) + "🌾".repeat(1200) + "\"\n"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	var bytes := FileAccess.get_file_as_bytes(path)
	_check(bytes.size() > 70000, "the file is over 70 KB", str(bytes.size()))
	_check(bytes[65535] >= 0x80 and bytes[65536] >= 0x80, "a character straddles byte 65536")
	_check(SaveStore.peek_save_version(path) == GameState.CURRENT_SAVE_VERSION,
		"the version is found", str(SaveStore.peek_save_version(path)))
