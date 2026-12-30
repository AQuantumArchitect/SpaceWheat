extends "res://tests/smoke_test_base.gd"

## first_milk_save_probe.gd — the first 🍼 writes the story shelf, never a slot the
## player saves to by hand.
##
## Boots the real game headless (AppRoot, demos_normal), writes a save into each of the
## three manual slots, seats Birth (🍼/✨) in the home country without teaching it, ripens
## it and incorporates it through the Icon verb (QuantumInstrument.action_incorporate).
## Every manual-slot file must be byte-for-byte what it was, and the run's shelf must hold
## the world with the word in it.
##
##   godot --headless --script tests/first_milk_save_probe.gd
##
## tests/test_first_milk_save.py runs it.

const SCENARIO := "demos_normal"
const NORTH := "🍼"
const SOUTH := "✨"
const SHELF_ID := "find_the_milk:done"

var app_root
var farm
var gsm
var shell


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _await_boot() -> bool:
	for _i in range(3000):
		var gr = app_root.game_root
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null \
				and gsm.phase == gsm.SessionPhase.RUNNING:
			break
		await process_frame
	if not app_root.game_root or not app_root.game_root._started:
		return false
	farm = app_root.game_root.farm
	shell = app_root.get_player_shell()
	await _frames(10)
	return true


## Every file in the save folder that belongs to a manual slot (the slot, its marked
## copies and sidecars, and the index of them), as {name: bytes}.
func _manual_files() -> Dictionary:
	var out := {}
	for file in DirAccess.get_files_at(SaveStore.SAVE_DIR):
		if file.begins_with("save_slot_") or file == SaveStore.SAVE_ARTIFACT_INDEX_FILE \
				or file.begins_with("milk_"):
			out[file] = FileAccess.get_file_as_bytes(SaveStore.SAVE_DIR + file)
	return out


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix == "" or not user_dir.begins_with(prefix):
		printerr("FIRST_MILK_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	app_root = load("res://scenes/AppRoot.gd").new()
	app_root.name = "AppRoot"
	root.add_child(app_root)
	gsm = root.get_node("GameStateManager")
	gsm.pending_boot.requested = true
	gsm.pending_boot.slot = -1
	gsm.pending_boot.scenario_id = SCENARIO
	if not await _await_boot():
		printerr("FIRST_MILK_PROBE boot did not yield a farm")
		quit(1)
		return
	shell._set_global_paused(true)

	for slot in range(SaveStore.NUM_SAVE_SLOTS):
		var state: GameState = gsm.capture_state_from_game()
		state.shelf_title = "the player's slot %d" % (slot + 1)
		_check(SaveStore.save_state(state, slot) == OK, "a save is in slot %d" % (slot + 1))
	var before := _manual_files()
	var last_slot: int = gsm.last_active_slot

	var home: String = farm.world_tree.root_name()
	var instrument = shell.instrument_input.quantum_instrument \
			if "quantum_instrument" in shell.instrument_input else null
	if instrument == null:
		instrument = InstrumentLocator.resolve_quantum_instrument(shell)
	var seated: Dictionary = instrument.seat_icon(home, NORTH, SOUTH)
	_check(seated.get("success", false), "Birth is seated at home", str(seated))
	var held := func() -> bool: return farm.known_icons.any(
			func(p): return p.get("north", "") == NORTH and p.get("south", "") == SOUTH)
	_check(not held.call(), "and is not yet a word the player holds")
	var reg := int(seated.get("qubit_index", -1))
	var berry = farm.grid.get_biome(home).quantum_computer.berry_register
	berry.start_tracking(reg)
	berry.set_ripe_threshold(reg, 0.0)
	instrument.current_biome = home
	var learned: Dictionary = instrument.action_incorporate(reg)
	_check(learned.get("success", false) and held.call(), "the Icon verb takes the word", str(learned))
	await _frames(10)

	var after := _manual_files()
	_check(after.keys() == before.keys(), "no manual-slot file appears or goes",
			"%s -> %s" % [before.keys(), after.keys()])
	var changed: Array = before.keys().filter(func(k): return after.get(k) != before[k])
	_check(changed.is_empty(), "every manual slot is byte for byte unchanged", str(changed))
	_check(gsm.last_active_slot == last_slot, "the run's slot is not moved", str(gsm.last_active_slot))

	var rows: Array = SaveStore.list_story_shelf(SCENARIO, farm.run_id).filter(
			func(r): return r.beat_id == SHELF_ID)
	_check(rows.size() == 1, "the shelf holds the first 🍼", str(SaveStore.list_story_shelf(SCENARIO, farm.run_id)))
	if rows.size() == 1:
		var kept: GameState = SaveStore.load_state_by_path(rows[0].path)
		_check(kept != null and kept.incorporated_icons.any(
				func(p): return p.get("north", "") == NORTH and p.get("south", "") == SOUTH),
				"and the world it holds has the word incorporated")
	_finish("First milk save probe")
