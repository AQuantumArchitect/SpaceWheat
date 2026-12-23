extends "res://tests/smoke_test_base.gd"

## story_shelf_probe.gd — one full save per story beat per run, outside the autosave ring,
## listed on the Save page, and the bar's marks read from the log (stage 3, step 6).
##
## Boots the real game headless (AppRoot, demos_normal), fires story flags through
## QuestManager's own firing path, loads a shelf row through the Save page with real keys,
## then starts a second run and resets.
##
##   godot --headless --script tests/story_shelf_probe.gd
##
## tests/test_story_shelf.py runs it.

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const SCENARIO := "demos_normal"
const BEATS := 30

var app_root
var farm
var gsm
var shell
var qm
var flags: Array = []
var fired_at_start: Dictionary = {}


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
	qm = shell.quest_manager
	return true


func _hooks(method: String) -> int:
	var n := 0
	for c in qm.story_flag_fired.get_connections():
		var cb: Callable = c.callable
		if cb.get_object() == gsm.save_load and cb.get_method() == method:
			n += 1
	return n


func _fire(flag: Dictionary) -> void:
	qm._fire_story_flag(flag, farm)


func _shelf() -> Array:
	return SaveStore.list_story_shelf(SCENARIO, farm.run_id)


func _path_of(flag_id: String) -> String:
	return SaveStore.story_path(SCENARIO, farm.run_id, flag_id)


func _state(path: String) -> GameState:
	return SaveStore.load_state_by_path(path)


func _ring_files() -> int:
	var n := 0
	for i in range(SaveStore.NUM_AUTO_SLOTS):
		if SaveStore.auto_save_exists(i):
			n += 1
	for i in range(SaveStore.NUM_SAVE_SLOTS):
		if SaveStore.save_exists(i):
			n += 1
	return n


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix == "" or not user_dir.begins_with(prefix):
		printerr("STORY_SHELF_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
		printerr("STORY_SHELF_PROBE boot did not yield a farm")
		quit(1)
		return
	shell._set_global_paused(true)
	fired_at_start = farm.story_flags_fired.duplicate()
	flags = qm.get_all_story_flags().filter(func(f): return not farm.story_flags_fired.has(str(f.get("id", ""))))
	_check(flags.size() > BEATS + 6, "the campaign has the beats the probe needs", str(flags.size()))

	# Mounted: one shelf hook and one autosave hook; binding again adds neither.
	_check(_hooks("shelve_story_beat") == 1 and _hooks("autosave_on_beat") == 1, "the boot binds each hook once",
			"%d %d" % [_hooks("shelve_story_beat"), _hooks("autosave_on_beat")])
	RuntimeMount.bind_farm_listeners(farm, shell, gsm)
	_check(_hooks("shelve_story_beat") == 1 and _hooks("autosave_on_beat") == 1, "binding twice keeps one each",
			"%d %d" % [_hooks("shelve_story_beat"), _hooks("autosave_on_beat")])
	# The ring writes on beats too: unhooked here so that what the shelf alone touches shows.
	qm.story_flag_fired.disconnect(gsm.save_load.autosave_on_beat)

	var ring_before := _ring_files()
	var throttle_before: int = gsm.save_load._last_autosave_ms
	var slot_before: int = gsm.last_active_slot

	# Two beats on one tick.
	farm.time_skip_phrames(50)
	var clock: float = farm.session_clock_s
	_check(clock > 0.0, "the clock has moved", str(clock))
	_fire(flags[0])
	_fire(flags[1])
	await _frames(3)
	var first := str(flags[0].id)
	var second := str(flags[1].id)
	_check(farm.run_id != "" and FileAccess.file_exists(_path_of(first)) and FileAccess.file_exists(_path_of(second)),
			"two beats on one tick write two files", str(_shelf()))
	for id in [first, second]:
		var state := _state(_path_of(id))
		_check(state != null and state.story_flags_fired.has(id) and state.shelf_beat_id == id,
				"%s's file holds its own flag" % id)
		if state == null:
			continue
		var logged: Array = state.story_log.filter(func(e): return e.id == id)
		_check(logged.size() == 1 and logged[0].clock_s == clock and state.session_clock_s == clock,
				"%s's file holds its log entry at the clock" % id, str(logged))

	# The same beat again in the same run: the same file, newer.
	farm.time_skip_phrames(10)
	farm.story_flags_fired.erase(first)
	_fire(flags[0])
	await _frames(3)
	_check(_shelf().filter(func(r): return r.beat_id == first).size() == 1
			and _state(_path_of(first)).session_clock_s == farm.session_clock_s
			and farm.session_clock_s > clock, "a refired beat overwrites its one file", str(_shelf()))

	# The past: the world is held, so the capture is the present.
	farm.time_skip_phrames(10)
	var present: float = farm.session_clock_s
	farm.transport_seek(present * 0.5)
	_check(farm.is_past(), "the playhead is back")
	_fire(flags[2])
	await _frames(3)
	var held := _state(_path_of(str(flags[2].id)))
	_check(held != null and held.session_clock_s == present, "a beat fired in the past is shelved at the present clock")
	farm.transport_now()

	# No eviction.
	for i in range(3, BEATS):
		farm.time_skip_phrames(2)
		_fire(flags[i])
		await _frames(2)
	# Predicates fire further beats of their own meanwhile: each has its file too.
	var shelved := _shelf().map(func(r): return r.beat_id)
	var missing: Array = farm.story_flags_fired.keys().filter(
			func(id): return not fired_at_start.has(id) and not shelved.has(id))
	_check(shelved.size() >= BEATS and missing.is_empty(), "thirty beats and more, each with its file",
			"%d files, missing %s" % [shelved.size(), missing])
	var rows := _shelf()
	var sorted := true
	var titled := true
	for i in range(rows.size()):
		if i > 0 and rows[i].clock_s < rows[i - 1].clock_s:
			sorted = false
		var match_flag: Array = flags.filter(func(f): return f.id == rows[i].beat_id)
		if match_flag.is_empty() or rows[i].title != str(match_flag[0].get("display_name", rows[i].beat_id)):
			titled = false
	_check(sorted and rows[0].clock_s < rows[-1].clock_s, "the shelf lists oldest first")
	_check(titled, "rows carry the beats' titles", str(rows.slice(0, 3)))
	_check(_ring_files() == ring_before and gsm.save_load._last_autosave_ms == throttle_before
			and gsm.last_active_slot == slot_before, "slots, ring, throttle and last slot are untouched",
			"%d %d" % [_ring_files(), gsm.last_active_slot])

	await _check_refusals()
	_check_header_peek()
	_check_escaping()
	_check_time_marks()
	await _check_page_and_load()
	await _check_second_run()
	_finish("Story shelf probe")


## Not shelved: outside RUNNING, before the boot is final, from another farm, or when the
## farm is gone by the time the deferred write runs.
func _shelve(id: String, farm_id: int = -1) -> void:
	gsm.save_load.shelve_story_beat(id, {}, farm.get_instance_id() if farm_id < 0 else farm_id)


func _check_refusals() -> void:
	var phase: int = gsm.phase
	gsm.phase = gsm.SessionPhase.BOOTING
	_shelve("boot_beat")
	gsm.phase = phase
	await _frames(3)
	_check(not FileAccess.file_exists(_path_of("boot_beat")), "a beat fired during boot is not shelved")

	farm._initial_biome_boot_finalized = false
	_shelve("early_beat")
	farm._initial_biome_boot_finalized = true
	await _frames(3)
	_check(not FileAccess.file_exists(_path_of("early_beat")), "a beat before the boot is final is not shelved")

	_shelve("stale_beat", farm.get_instance_id() + 1)
	await _frames(3)
	_check(not FileAccess.file_exists(_path_of("stale_beat")), "a beat bound to another farm is not shelved")

	_shelve("late_beat")
	gsm.active_farm = null
	await _frames(3)
	gsm.active_farm = farm
	_check(not FileAccess.file_exists(_path_of("late_beat")), "a farm gone before the write is not written")

	_shelve("live_beat")
	await _frames(3)
	_check(FileAccess.file_exists(_path_of("live_beat")), "the same call on the live farm is written")
	DirAccess.remove_absolute(_path_of("live_beat"))


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _check_header_peek() -> void:
	var path := SaveStore.SAVE_DIR + "peek_probe.tres"
	var head := "[gd_resource type=\"Resource\" format=3]\n\n[resource]\n"
	var filler := ""
	for i in range(SaveStore.PEEK_MAX_LINES):
		filler += "filler_%d = 1\n" % i
	_write(path, head + "shelf_title = \"early\"\n" + filler + "run_id = \"late\"\nbody = \"%s\"\n" % "x".repeat(72000))
	var got := SaveStore.peek_header(path, ["shelf_title", "run_id", "session_clock_s", "save_version"])
	_check(FileAccess.get_file_as_bytes(path).size() > 70000, "the peeked file is over 70 KB")
	_check(got.get("shelf_title") == "early", "a property in the header is read", str(got))
	_check(got.get("run_id") == "", "the peek stops after PEEK_MAX_LINES lines", str(got))
	_check(got.get("session_clock_s") == 0.0, "an absent property is its declared default", str(got))
	_check(got.get("save_version") == 0, "no save_version line reads as unstamped", str(got))
	_check(SaveStore.peek_save_version(SaveStore.SAVE_DIR + "nowhere.tres") == -1, "a file that does not open is -1")
	DirAccess.remove_absolute(path)


func _check_escaping() -> void:
	var run_dir: String = SaveStore.story_path(SCENARIO, farm.run_id, "x").get_base_dir()
	for hostile in ["../../escaped", "..\\..\\escaped", "a/b"]:
		var path := SaveStore.story_path(SCENARIO, farm.run_id, hostile)
		_check(path.get_base_dir() == run_dir, "%s stays in the run's folder" % hostile, path)
	var count := _shelf().size()
	var state: GameState = gsm.capture_state_from_game()
	_check(SaveStore.save_story(state, "../../escaped", "hostile") == OK and _shelf().size() == count + 1
			and not FileAccess.file_exists(SaveStore.SAVE_DIR + "escaped.tres"), "a hostile id writes in the shelf")
	DirAccess.remove_absolute(_path_of("../../escaped"))


## Farm.time_marks(): story entries with a clock whose flag fired (":done" entries are not
## marks, nor are entries with no clock), strikes beside them, oldest first.
func _check_time_marks() -> void:
	var log_before: Array = farm.story_log.duplicate(true)
	var strikes_before: Array = farm.time_history.marks.duplicate(true)
	var id := str(flags[0].id)
	var other := str(flags[1].id)
	farm.story_log = [
		{"id": other, "display_name": "second", "clock_s": 9.0},
		{"id": id + ":done", "display_name": "done beat", "clock_s": 5.0},
		{"id": id, "display_name": "first", "clock_s": 3.0},
		{"id": str(flags[2].id), "display_name": "old save's entry"},
	]
	farm.time_history.marks.clear()
	farm.time_history.add_strike(12.0, "S2", "g", 0)
	farm.time_history.add_strike(6.0, "S1", "g", 0)
	var marks: Array = farm.time_marks()
	_check(marks.map(func(m): return m.label) == ["first", "S1", "second", "S2"],
			"marks are sorted, with no ':done' and no clockless entry", str(marks))
	_check(marks.map(func(m): return m.kind) == ["story", "strike", "story", "strike"], "each mark has its kind", str(marks))
	farm.story_log = log_before
	farm.time_history.marks.assign(strikes_before)


func _open_save_tab():
	var menu = shell.overlay_manager.get_overlay("escape_menu")
	await _key(KEY_ESCAPE)
	await _key(KEY_Y)
	_check(shell.overlay_stack.get_top() == menu and int(menu.get_visible_data().tab) == menu.Tab.KEEP,
			"Escape, Y opens the Save tab")
	return menu


## Walk the selection to virtual row `target` with D.
func _walk_to(menu, target: int) -> void:
	for _i in range(200):
		if menu._keep_slot == target:
			return
		await _key(KEY_D)


func _check_page_and_load() -> void:
	# A :done entry in the run, so the loaded marks have one to leave out.
	farm.story_log.append({"id": str(flags[0].id) + ":done", "display_name": "done", "clock_s": farm.session_clock_s})
	var began := Time.get_ticks_usec()
	gsm.save_load._write_story_shelf(str(flags[5].id), str(flags[5].get("display_name", "")), farm.get_instance_id())
	var wrote := Time.get_ticks_usec()
	var listed_rows := _shelf().size()
	print("story shelf: one beat written in %.1f ms; %d rows listed in %.1f ms" % [
			(wrote - began) / 1000.0, listed_rows, (Time.get_ticks_usec() - wrote) / 1000.0])
	var rows := _shelf()
	var target_index := -1
	for i in range(rows.size()):
		if rows[i].beat_id == str(flags[5].id):
			target_index = i
	var expected := _state(rows[target_index].path)
	var run_id: String = farm.run_id

	var menu = await _open_save_tab()
	var listed: Array = menu.get_visible_data().story_slots
	_check(listed.size() == rows.size() and listed.map(func(r): return r.beat_id) == rows.map(func(r): return r.beat_id),
			"the Save page lists the shelf in clock order", "%d %d" % [listed.size(), rows.size()])
	_check(listed.size() > target_index and str(listed[target_index].detail).contains(rows[target_index].title),
			"a row shows its title")

	await _walk_to(menu, menu.FIRST_STORY_ROW + target_index)
	_check(bool(menu.get_visible_data().story_slots[target_index].selected), "D walks to the story row")
	var wanted := "▸ " + str(listed[target_index].detail)
	var shown: Array = menu.find_children("*", "Label", true, false).filter(
			func(l): return l.text == wanted and l.is_visible_in_tree())
	_check(shown.size() == 1, "the selected row is on the page", wanted)
	await _frames(3)
	var panel: Rect2 = menu._panel.get_global_rect()
	var screen: Rect2 = shell.get_viewport_rect()
	_check(screen.encloses(panel), "a full shelf page keeps the menu on screen", "%s in %s" % [panel, screen])
	await _key(KEY_E)
	_check(menu._keep_peeking and screen.encloses(menu._panel.get_global_rect()),
			"and so does its inspector", str(menu._panel.get_global_rect()))
	await _key(KEY_F)

	var ring_before := _ring_files()
	await _key(KEY_R)
	_check(_ring_files() == ring_before and menu._current_verb_labels().get("R") == ""
			and menu._pending_action == menu.PendingAction.NONE, "R on a story row saves nothing")

	var old_farm_id: int = farm.get_instance_id()
	farm.story_log.clear()   # the load must bring the log back
	await _key(KEY_Q)
	await _key(KEY_F)
	for _i in range(600):
		if gsm.active_farm != null and gsm.active_farm.get_instance_id() != old_farm_id \
				and gsm.phase == gsm.SessionPhase.RUNNING and not menu.is_active:
			break
		await process_frame
	await _frames(10)
	_check(gsm.active_farm != null and gsm.active_farm.get_instance_id() != old_farm_id, "Q, F loads the row")
	farm = gsm.active_farm
	_check(shell.overlay_stack.is_empty(), "the menu closes on a loaded row")
	_check(farm.story_flags_fired.keys() == expected.story_flags_fired.keys()
			and farm.session_clock_s == expected.session_clock_s and farm.run_id == run_id,
			"flags, clock and run id come back exactly",
			"%d/%d %s/%s %s" % [farm.story_flags_fired.size(), expected.story_flags_fired.size(),
				farm.session_clock_s, expected.session_clock_s, farm.run_id])
	var story_marks: Array = farm.time_marks().filter(func(m): return m.kind == "story")
	_check(story_marks.size() == farm.story_flags_fired.size()
			and farm.story_log.any(func(e): return str(e.id).ends_with(":done")),
			"one story mark per fired flag and none for ':done'",
			"%d marks, %d flags" % [story_marks.size(), farm.story_flags_fired.size()])

	# The loaded farm is wired: the hold reaches the shell and the instrument, and its beats shelve.
	var qii = shell.current_farm_ui.instrument_input
	_check(shell.farm == farm and qii.farm == farm, "shell and instrument follow the loaded farm")
	_check(farm.transport_changed.is_connected(shell._on_transport_changed)
			and farm.transport_changed.is_connected(qii._on_transport_changed), "both hear its transport")
	var heard: Array = []
	var listen := func(h): heard.append(h)
	shell.paused_changed.connect(listen)
	shell._set_global_paused(false)
	heard.clear()
	farm.transport_back()
	_check(heard == [true], "entering the past after a load says the world is held", str(heard))
	farm.transport_now()
	_check(heard == [true, false], "and now says it runs", str(heard))
	shell.paused_changed.disconnect(listen)
	shell._set_global_paused(true)
	_check(_hooks("shelve_story_beat") == 1 and _hooks("autosave_on_beat") == 1, "the load leaves one of each hook",
			"%d %d" % [_hooks("shelve_story_beat"), _hooks("autosave_on_beat")])
	var unshelved := func(f): return not farm.story_flags_fired.has(str(f.id)) \
			and not FileAccess.file_exists(_path_of(str(f.id)))
	var fresh: Array = flags.filter(unshelved)
	_fire(fresh[0])
	await _frames(3)
	_check(FileAccess.file_exists(_path_of(str(fresh[0].id))), "a beat on the loaded farm is shelved")


func _check_second_run() -> void:
	var first_run: String = farm.run_id
	var first_count := _shelf().size()
	var first_dir: String = SaveStore.story_path(SCENARIO, first_run, "x").get_base_dir()
	await gsm.session_lifecycle.request_fresh_restart(false, SCENARIO)
	if not await _await_boot():
		_fail("the second run boots")
		return
	shell._set_global_paused(true)
	qm.story_flag_fired.disconnect(gsm.save_load.autosave_on_beat)
	_check(farm.run_id == "" and SaveStore.list_story_shelf(SCENARIO, "").is_empty(), "a new run has no id and no shelf yet")
	_check(_hooks("shelve_story_beat") == 1, "the second boot leaves one shelf hook", str(_hooks("shelve_story_beat")))
	farm.time_skip_phrames(5)
	_fire(flags[0])
	await _frames(3)
	_check(farm.run_id != "" and farm.run_id != first_run, "the second run gets its own id", farm.run_id)
	_check(_shelf().size() == 1 and _shelf()[0].beat_id == str(flags[0].id), "it lists its own beat only", str(_shelf()))
	var menu = await _open_save_tab()
	_check(menu.get_visible_data().story_slots.size() == 1, "and so does its Save page")
	await _key(KEY_ESCAPE)
	_check(SaveStore.list_story_shelf(SCENARIO, first_run).size() == first_count, "the first run's shelf stays")

	SaveStore.wipe_play_state()
	_check(SaveStore.list_story_shelf(SCENARIO, first_run).is_empty() and _shelf().is_empty()
			and not DirAccess.dir_exists_absolute(first_dir), "a full reset removes both runs' shelves")
