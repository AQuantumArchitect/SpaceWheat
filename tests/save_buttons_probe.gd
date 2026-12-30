extends "res://tests/smoke_test_base.gd"

## save_buttons_probe.gd — a save button never writes over another run's save unasked.
##
## Boots the real game headless (AppRoot, demos_normal) and presses the three save buttons
## of the system menu (save & resume, save & quit, save & restart) with the manual slots
## full, with one empty, and from runs that own a slot. Quit and restart are caught by a
## stand-in lifecycle so the probe lives to read the files.
##
##   godot --headless --script tests/save_buttons_probe.gd
##
## tests/test_save_buttons.py runs it.

const SCENARIO := "demos_normal"
const BUTTONS := ["save & resume", "save & quit", "save & restart"]


var app_root
var farm
var gsm
var shell
var menu
var spy   # tests/save_buttons_spy.gd, loaded after boot (it needs the autoloads)


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _key(code: int) -> void:
	var press := InputEventKey.new()
	press.keycode = code
	press.physical_keycode = code
	press.pressed = true
	Input.parse_input_event(press)
	await _frames(2)
	var release := press.duplicate()
	release.pressed = false
	Input.parse_input_event(release)
	await _frames(4)


func _await_boot(old_farm = null) -> bool:
	for _i in range(3000):
		var gr = app_root.game_root
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null and gr.farm != old_farm \
				and gsm.phase == gsm.SessionPhase.RUNNING:
			break
		await process_frame
	if not app_root.game_root or not app_root.game_root._started:
		return false
	farm = app_root.game_root.farm
	shell = app_root.get_player_shell()
	await _frames(10)
	shell._set_global_paused(true)
	menu = shell.overlay_manager.get_overlay("escape_menu")
	return true


func _slots() -> Array:
	return range(SaveStore.NUM_SAVE_SLOTS).map(func(s): return FileAccess.get_file_as_bytes(SaveStore.get_save_path(s)))


## Which slots differ from `before`.
func _changed(before: Array) -> Array:
	var now := _slots()
	return range(SaveStore.NUM_SAVE_SLOTS).filter(func(s): return now[s] != before[s])


## Three saves of other runs, one per slot.
func _fill_slots() -> void:
	for slot in range(SaveStore.NUM_SAVE_SLOTS):
		var state: GameState = gsm.capture_state_from_game()
		state.run_id = "another_run_%d" % slot
		state.shelf_title = "another run %d" % (slot + 1)
		_check(SaveStore.save_state(state, slot) == OK, "another run's save is in slot %d" % (slot + 1))


func _open() -> bool:
	return shell.overlay_stack.get_top() == menu


func _close_menu() -> void:
	for _i in range(4):
		if not _open():
			return
		await _key(KEY_ESCAPE)


## Press one save button. No key arms the restart confirm, so it is armed by call.
func _press(button: String) -> void:
	await _close_menu()
	await _key(KEY_ESCAPE)
	match button:
		"save & resume":
			await _key(KEY_R)
		"save & quit":
			await _key(KEY_Q)
			_check(str(menu._confirm_verb_labels().get("Q", "")) == button, "the quit confirm is armed")
			await _key(KEY_Q)
		"save & restart":
			menu._request_confirm(menu.PendingAction.RESTART)
			_check(str(menu._confirm_verb_labels().get("Q", "")) == button, "the restart confirm is armed")
			await _key(KEY_Q)


func _on_save_page() -> bool:
	return _open() and int(menu.get_visible_data().tab) == menu.Tab.KEEP \
			and menu._pending_action == menu.PendingAction.NONE \
			and menu.find_child("MenuNoSlotLine", true, false) != null


## The button went through: a write, then its own act (resume, quit or restart).
func _check_went(button: String, quits: int, restarts: int, what: String) -> void:
	_check(spy.quits - quits == (1 if button == "save & quit" else 0)
			and spy.restarts - restarts == (1 if button == "save & restart" else 0),
			"%s: %s does its act" % [what, button], "quit %d restart %d" % [spy.quits, spy.restarts])
	if button == "save & resume":
		_check(not _open(), "%s: %s resumes" % [what, button])


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix == "" or not user_dir.begins_with(prefix):
		printerr("SAVE_BUTTONS_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
		printerr("SAVE_BUTTONS_PROBE boot did not yield a farm")
		quit(1)
		return
	var lifecycle = gsm.session_lifecycle
	spy = load("res://tests/save_buttons_spy.gd").new()
	_check(gsm.last_active_slot == -1 and gsm.session_load_slot == -1, "a fresh run owns no slot")

	# --- Three full slots, a fresh run: nothing is written, the Save page opens ---
	_fill_slots()
	gsm.session_lifecycle = spy
	for button in BUTTONS:
		var before := _slots()
		await _press(button)
		_check(_changed(before).is_empty(), "full: %s writes no slot" % button, str(_changed(before)))
		_check(_on_save_page(), "full: %s opens the Save page with its line" % button)
		_check(spy.quits == 0 and spy.restarts == 0, "full: %s neither quits nor restarts" % button)
		_check(gsm.last_active_slot == -1, "full: %s gives the run no slot" % button, str(gsm.last_active_slot))

	# The plain buttons still do their act, and write nothing.
	var plain := _slots()
	await _close_menu()
	await _key(KEY_ESCAPE)
	await _key(KEY_F)
	_check(not _open() and _changed(plain).is_empty(), "full: plain continue resumes and writes nothing")
	await _key(KEY_ESCAPE)
	await _key(KEY_Q)
	await _key(KEY_F)
	_check(spy.quits == 1 and _changed(plain).is_empty(), "full: plain quit quits and writes nothing")

	# The player picks the slot on the Save page; from then on it is the run's.
	await _press("save & resume")
	await _key(KEY_J)
	await _key(KEY_R)
	await _key(KEY_F)
	_check(_changed(plain) == [2], "the picked slot alone is written", str(_changed(plain)))
	_check(gsm.last_active_slot == 2, "and is the run's slot", str(gsm.last_active_slot))
	_check(menu.find_child("MenuNoSlotLine", true, false) == null, "and the line is gone")

	# --- One empty slot: the write lands there ---
	for button in BUTTONS:
		_fill_slots()
		DirAccess.remove_absolute(SaveStore.get_save_path(1))
		gsm.last_active_slot = -1
		var before := _slots()
		var quits: int = spy.quits
		var restarts: int = spy.restarts
		await _press(button)
		_check(_changed(before) == [1], "one empty: %s writes it alone" % button, str(_changed(before)))
		_check(gsm.last_active_slot == 1, "one empty: %s makes it the run's slot" % button, str(gsm.last_active_slot))
		_check_went(button, quits, restarts, "one empty")

	# --- A run that loaded slot 2 (index 1) writes it ---
	gsm.session_lifecycle = lifecycle
	_fill_slots()
	gsm.last_active_slot = -1
	await _close_menu()
	var old_farm = farm
	await _key(KEY_ESCAPE)
	await _key(KEY_Y)
	await _key(KEY_H)
	await _key(KEY_Q)
	await _key(KEY_F)
	_check(await _await_boot(old_farm), "slot 2 loads from the Save page")
	_check(gsm.last_active_slot == 1, "a loaded run owns its slot", str(gsm.last_active_slot))
	gsm.session_lifecycle = spy
	for button in BUTTONS:
		# Slot 3 is the newest save on disk: the run's own slot still wins.
		var newer: GameState = SaveStore.load_state(2)
		newer.save_timestamp = Time.get_unix_time_from_system() + 100.0
		SaveStore.save_state(newer, 2)
		# Marked, so a write shows even when the run has not moved since the last one.
		var marked: GameState = SaveStore.load_state(1)
		marked.shelf_title = "before %s" % button
		SaveStore.save_state(marked, 1)
		var before := _slots()
		var quits: int = spy.quits
		var restarts: int = spy.restarts
		await _press(button)
		_check(_changed(before) == [1], "loaded: %s writes slot 2 alone" % button, str(_changed(before)))
		_check_went(button, quits, restarts, "loaded")

	# --- A boot straight into a slot owns it too (restart into a save) ---
	gsm.session_lifecycle = lifecycle
	await _close_menu()
	gsm.last_active_slot = -1
	old_farm = farm
	await lifecycle.restart_into(2)
	_check(await _await_boot(old_farm), "restart into slot 3 boots")
	_check(gsm.last_active_slot == 2, "a run booted from a slot owns it", str(gsm.last_active_slot))

	# --- A load by path: the same run keeps its slot, another run's state has none ---
	_fill_slots()
	var mine: GameState = gsm.capture_state_from_game()
	_check(SaveStore.save_state_to_path(mine, SaveStore.get_auto_save_path(0)) == OK, "this run's autosave")
	var theirs: GameState = gsm.capture_state_from_game()
	theirs.run_id = "a_third_run"
	_check(SaveStore.save_state_to_path(theirs, SaveStore.get_auto_save_path(1)) == OK, "another run's autosave")
	_check(await gsm.save_load.load_and_apply_path(SaveStore.get_auto_save_path(0)), "this run's autosave loads")
	_check(gsm.last_active_slot == 2, "the same run keeps its slot", str(gsm.last_active_slot))
	_check(await gsm.save_load.load_and_apply_path(SaveStore.get_auto_save_path(1)), "another run's autosave loads")
	await _frames(10)
	shell._set_global_paused(true)
	_check(gsm.last_active_slot == -1, "another run's state has no slot", str(gsm.last_active_slot))
	gsm.session_lifecycle = spy
	var before := _slots()
	await _press("save & resume")
	_check(_changed(before).is_empty(), "path load: save & resume writes no slot", str(_changed(before)))
	_check(_on_save_page(), "path load: save & resume opens the Save page")

	gsm.session_lifecycle = lifecycle
	spy.free()
	_finish("Save buttons probe")
