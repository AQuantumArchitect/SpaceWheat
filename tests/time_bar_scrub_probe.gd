extends "res://tests/smoke_test_base.gd"

## time_bar_scrub_probe.gd — the bar is a slider over the record, and a live page opened in
## the past is veiled (stage 3, step 5).
##
## Boots the real UI and renderer headless, runs 6 sim-s with one attended and one
## unattended plot, drags the bar with synthesized mouse events, then opens pages.
##
##   godot --headless --script tests/time_bar_scrub_probe.gd
##
## tests/test_time_bar_scrub.py runs it.

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const GranularityController = preload("res://Core/Utilities/GranularityController.gd")

## The record the drags need: long against the attend time (the quarter must fall after it),
## short against the deadline at the shared clock's 0.2 sim-s per wall second.
const RUN_SIM_S := 6.0

var farm
var shell
var field
var bar
var qii


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


# ── input ────────────────────────────────────────────────────────────────────

func _mouse(at: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.pressed = pressed
	ev.position = at
	ev.global_position = at
	root.push_input(ev, true)


func _motion(at: Vector2, held: bool) -> void:
	var ev := InputEventMouseMotion.new()
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	ev.position = at
	ev.global_position = at
	root.push_input(ev, true)


func _click(at: Vector2) -> void:
	_motion(at, false)
	_mouse(at, true)
	await _frames(2)
	_mouse(at, false)
	await _frames(3)


func _drag(from: Vector2, to: Vector2) -> void:
	_motion(from, false)
	_mouse(from, true)
	await _frames(2)
	_motion(from.lerp(to, 0.5), true)
	_motion(to, true)
	await _frames(2)
	_mouse(to, false)
	await _frames(3)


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


func _letter(label: String) -> int:
	return OS.find_keycode_from_string(label)


# ── reads ────────────────────────────────────────────────────────────────────

func _track_ends() -> Array:
	var origin: Vector2 = bar.global_position
	var y: float = bar.size.y * 0.5
	return [origin + Vector2(bar._track.position.x + bar.END_INSET, y),
			origin + Vector2(bar._track.end.x - bar.END_INSET, y)]


## Screen point over the clock's `fraction`.
func _at(fraction: float) -> Vector2:
	var ends := _track_ends()
	return (ends[0] as Vector2).lerp(ends[1], fraction)


func _live_view() -> String:
	var out := []
	for b in field._bubbles:
		out.append([int(b.reg), b.pos, float((b.reading as Dictionary).get("p0", -1.0)),
				b.mesh.position, b.mesh.is_visible_in_tree()])
	return var_to_str(out)


func _face_of(reg: int) -> Dictionary:
	for entry in field.past_face():
		if int(entry.reg) == reg:
			return entry
	return {}


func _past_lines() -> int:
	var n := 0
	for e in shell.hint_ledger:
		if "the past is held" in str(e.text):
			n += 1
	return n


func _veil_up() -> bool:
	var veil = shell.get_node_or_null("OverlayLayer/PastVeil")
	return veil != null and veil.visible


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	if prefix == "" or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(prefix):
		printerr("TIME_BAR_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	await process_frame
	await app.start_game({"slot": -1, "scenario_id": "demos_normal", "headless": false})
	field = app.game_root.get_node_or_null("QuantumField3D") if app.game_root != null else null
	if field == null or app.game_root.farm == null:
		_check(false, "the renderer mounted")
		_finish("Time bar probe")
		return
	farm = app.game_root.farm
	shell = app.get_player_shell()
	await _frames(20)
	bar = shell.time_bar
	qii = shell.find_child("QuantumInstrumentInput", true, false)
	var inst = InstrumentLocator.resolve_quantum_instrument(shell)
	for e in ["👥", "🍞", "🌱", "💰"]:
		farm.economy.add_resource(e, 200, "probe")

	# One attended plot of the root, one nobody holds.
	var here: String = farm.world_tree.root_name()
	root.get_node("ActiveBiomeManager").set_active_biome(here)
	await _frames(5)
	var row := int(farm.get_biome_row(here))
	var free: Array = []
	for r in range(farm.grid.get_biome(here).quantum_computer.register_map.num_qubits):
		if farm.terminal_pool.get_terminal_for_register(r, here) == null:
			free.append(r)
	_check(free.size() >= 2, "the root has two plots nobody holds", str(free))
	if free.size() < 2:
		_finish("Time bar probe")
		return
	var lit_reg: int = free[0]
	var dark_reg: int = free[1]
	var att: Dictionary = inst.action_attend(here, Vector2i(lit_reg, row))
	_check(bool(att.get("success", false)), "one plot is attended", str(att))
	var attended_at: float = farm.session_clock_s
	shell._set_global_paused(false)

	var until: float = farm.session_clock_s + RUN_SIM_S
	var deadline := Time.get_ticks_msec() + 90000
	while farm.session_clock_s < until and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(farm.session_clock_s >= until, "the record ran", str(farm.session_clock_s))

	# ── the track ────────────────────────────────────────────────────────────
	_check(bar.mouse_filter == Control.MOUSE_FILTER_PASS and bar._track.size.x > 100.0,
			"the bar has a track", str(bar._track))
	var track_on_screen := Rect2(bar.global_position + bar._track.position, bar._track.size)
	var bars = shell.action_bar_manager
	var overlapped: PackedStringArray = []
	for chip_row in [bars.clock_speed_row, bars.multi_select_row]:
		for chip in chip_row.buttons:
			var box: Control = chip.get("container")
			if box and box.get_global_rect().intersects(track_on_screen):
				overlapped.append(str(box.get_global_rect()))
	_check(overlapped.is_empty(), "the track lies between the chips", "%s %s" % [str(track_on_screen), str(overlapped)])
	var middle: Vector2 = bar._track.get_center()
	_check(bar._has_point(middle), "the track claims a pointer")
	var clock_now: float = farm.session_clock_s
	farm.session_clock_s = 0.0
	_check(not bar._has_point(middle), "no scrub while the clock is 0")
	farm.session_clock_s = clock_now

	# ── drag to a quarter ────────────────────────────────────────────────────
	shell._set_global_paused(true)
	await _frames(30)
	var live_before := _live_view()
	await _frames(10)
	_check(_live_view() == live_before, "the held live view is still")
	var clock: float = farm.session_clock_s
	var width: float = (_track_ends()[1] as Vector2).x - (_track_ends()[0] as Vector2).x
	var pixel_s: float = clock / width
	var target := clock * 0.25
	for mark in farm.time_marks():
		if absf(float(mark.t) - clock * 0.25) <= bar.SNAP_PX * pixel_s:
			target = float(mark.t)
	_check(attended_at < target, "the target is after the attend", "%f %f" % [attended_at, target])

	await _drag(_at(0.6), _at(0.25))
	var head: float = farm.time_history.playhead_s
	_check(farm.is_past() and farm.time_history.rate == 0.0 and shell.paused,
			"the drag holds the past", "%s %f" % [str(farm.is_past()), head])
	_check(absf(head - target) <= pixel_s + 0.001, "the playhead is within a pixel of the pointer",
			"head %f target %f pixel %f" % [head, target, pixel_s])
	var rows: Dictionary = farm.time_history.rows_at(farm.time_history.drawn_graph, head)
	_check(farm.time_history.drawn_graph == here and not rows.is_empty(), "the record has the quarter", str(rows.keys()))
	var mismatched: PackedStringArray = []
	for entry in field.past_face():
		if entry.row != rows.get(str(entry.reg), {}):
			mismatched.append(str(entry.reg))
	_check(field.past_face().size() == field._bubbles.size() and mismatched.is_empty(),
			"the painted rows are the recorded rows", str(mismatched))
	_check(not (_face_of(lit_reg).get("row", {}) as Dictionary).is_empty(), "the attended plot is painted")
	_check((_face_of(dark_reg).get("row", {"x": 1}) as Dictionary).is_empty(), "the unattended plot is dark")
	_check(field._bubbles.all(func(b): return not b.mesh.is_visible_in_tree()), "no live bubble shows in the past")
	var ws: Dictionary = field.rig_waterfall_state()
	var depth := FieldWaterfall.depth_of_age(farm.session_clock_s - farm.time_history.playhead_s)
	_check(depth > 0.0 and absf(float(ws.get("camera_depth", -1.0)) - depth) < 1e-9,
			"the view is as deep down the vines as the playhead is old",
			"%s %f" % [str(ws.get("camera_depth")), depth])

	# ── the right end is the present, exactly as it was ──────────────────────
	await _drag(_at(0.25), _track_ends()[1] + Vector2(6, 0))
	_check(not farm.is_past() and shell.paused, "the right end is live and the pause is the player's still")
	_check(field.past_face().is_empty() and _live_view() == live_before,
			"the right end restores the live view exactly")
	_check(bool(field.rig_waterfall_state().get("locked", false)), "and the vines end on the orbs")

	# A running world stays running through a scrub.
	shell._set_global_paused(false)
	await _frames(3)
	await _drag(_at(0.5), _at(0.4))
	_check(farm.is_past() and not shell.paused, "a scrub does not write the pause")
	await _drag(_at(0.4), _track_ends()[1] + Vector2(6, 0))
	_check(not farm.is_past() and not shell.paused, "and leaving it leaves the world running")

	# A press near a mark snaps to it.
	shell._set_global_paused(true)
	await _frames(3)
	var mark_t: float = farm.session_clock_s * 0.7
	farm.time_history.add_strike(mark_t, "👥", here, lit_reg)
	width = (_track_ends()[1] as Vector2).x - (_track_ends()[0] as Vector2).x
	await _click(_at(0.7) + Vector2(4, 0))
	_check(farm.time_history.playhead_s == mark_t, "a press 4 px from a mark lands on it",
			"%f %f" % [farm.time_history.playhead_s, mark_t])

	# ── a speed chip in the past ─────────────────────────────────────────────
	var chips: Array = bars.clock_speed_row.buttons
	_check(_chip_text(chips[0]).contains("−"), "the slower chip reads −", _chip_text(chips[0]))
	_check(_chip_text(chips[2]).contains("+"), "the faster chip reads +", _chip_text(chips[2]))
	var biome = farm.grid.get_biome(here)
	var stride := str(GranularityController.get_current_stride([biome]))
	shell.hint_ledger.clear()
	await _click((chips[2].get("container") as Control).get_global_rect().get_center())
	_check(_past_lines() == 1 and str(GranularityController.get_current_stride([biome])) == stride,
			"a speed chip in the past refuses and the stride stands",
			"%d %s" % [_past_lines(), str(GranularityController.get_current_stride([biome]))])
	farm.transport_now()
	await _frames(3)

	await _check_veil(here)
	_finish("Time bar probe")


func _chip_text(chip: Dictionary) -> String:
	var out := ""
	for label in (chip.get("container") as Control).find_children("*", "", true, false):
		if "text" in label:
			out += str(label.text)
	return out


func _check_veil(_here: String) -> void:
	ToolConfig.reset_frame_modes()
	var ace: String = ToolConfig.hat_for_action("play_back")
	qii._select_frame_hat(ace)
	await _frames(3)
	await _key(_letter(ToolConfig.verb_key(ace, "play_back")))
	farm.transport_hold()
	_check(farm.is_past(), "Ace Back enters the past")

	await _open_page("quests/deals")
	var board = shell.overlay_manager.get_overlay("quests")
	_check(shell.overlay_stack.get_top() == board and _veil_up(), "the board opens veiled")
	var veil = shell.get_node_or_null("OverlayLayer/PastVeil")
	if veil == null:
		return
	_check(veil.get_child(0).text == ToolConfig.PAST_PAGE_LINE, "the veil says the line", veil.get_child(0).text)
	_check_line_names_no_key(veil.get_child(0).text)
	var seen := func() -> String:
		return var_to_str([board.frame_id, board.get_visible_data(), shell.quest_manager.active_quests.keys()])
	var before: String = seen.call()
	var frame_before: String = board.frame_id
	await _key(KEY_G)   # pick the first row
	await _key(KEY_R)   # accept it
	shell._route_action_key("R")
	shell._route_action_key("Q")
	_check(seen.call() == before and shell.overlay_stack.get_top() == board,
			"no key or chip reaches a veiled page", board.frame_id)
	await _key(KEY_ESCAPE)
	_check(shell.overlay_stack.is_empty() and not _veil_up(), "Escape closes the veiled page")
	await _open_page("quests/deals")
	await _key(KEY_PERIOD)
	_check(shell.overlay_manager.page_id() != "quests/deals" and farm.is_past(), "a step leaves a veiled page",
			shell.overlay_manager.page_id())
	await _key(KEY_ESCAPE)
	await _check_veil_tap()
	_check(bar._history != null, "the bar is up")
	await _open_page("quests/deals")
	_check(not bar._has_point(bar._track.get_center()), "the bar takes no pointer while a page is open")
	farm.transport_now()
	await _frames(3)
	_check(not _veil_up(), "back at now the veil lifts off the open page")
	var acted := {"quests": var_to_str(shell.quest_manager.active_quests.keys())}
	await _key(KEY_G)
	await _key(KEY_E)
	_check(seen.call() != before or var_to_str(shell.quest_manager.active_quests.keys()) != acted.quests,
			"and the same keys act on it", board.frame_id)
	farm.transport_back()
	farm.transport_hold()
	await _frames(3)
	_check(_veil_up(), "the past entered under an open page veils it")
	await _key(KEY_ESCAPE)

	await _check_veil_f()

	await _key(KEY_ESCAPE)
	var menu = shell.overlay_manager.get_overlay("escape_menu")
	_check(farm.is_past() and shell.overlay_stack.get_top() == menu and not _veil_up(),
			"the system menu opens unveiled in the past")
	await _key(KEY_Y)
	var data: Dictionary = menu.get_visible_data()
	_check(int(data.tab) == menu.Tab.KEEP and not (data.save_slots as Array).is_empty()
			and not (data.auto_slots as Array).is_empty(), "its Save tab lists rows", str(data.tab))
	await _key(KEY_ESCAPE)


## The line is shown on every page under every hat, so it spells no key of any hat.
func _check_line_names_no_key(line: String) -> void:
	var named: PackedStringArray = []
	for hat in ToolConfig.FRAME_IDS:
		for key in ["Q", "E", "R", "F"]:
			if line.contains(" %s " % key) or line.contains("%%"):
				named.append(key)
	_check(named.is_empty(), "the veil line names no key", line)


## A tap on the veil closes the page and the tap does nothing else: on the board and on
## the pages with no F verb alike.
func _check_veil_tap() -> void:
	var tried := 0
	var quests_before := var_to_str(shell.quest_manager.active_quests.keys())
	for page in ["quests/deals", "atlas/lexicon", "map_meta/vectors"]:
		tried += 1
		await _open_page(page)
		_check(_veil_up(), "%s opens veiled for the tap" % page)
		await _click(shell.get_viewport_rect().get_center())
		_check(shell.overlay_stack.is_empty() and not _veil_up() and farm.is_past(),
				"a tap on the veil closes %s and the past stands" % page)
		if not shell.overlay_stack.is_empty():
			await _key(KEY_ESCAPE)
	_check(tried == 3, "three veiled pages were tapped", str(tried))
	_check(var_to_str(shell.quest_manager.active_quests.keys()) == quests_before, "and no tap accepted anything")


## F on a veiled page: the key and the chip do one thing. A page with no F verb of its own
## closes (F is the shell's close key); a page that binds F keeps it, and the veil drops it.
func _open_page(page: String) -> void:
	shell.overlay_manager.show_page(page)
	await _frames(3)


func _check_veil_f() -> void:
	var presses := {
		"key": func() -> void: await _key(KEY_F),
		"chip": func() -> void: shell._route_action_key("F"),
	}
	var pages := 0
	for id in ["atlas/lexicon", "map_meta/vectors"]:
		pages += 1
		for how in presses:
			await _open_page(id)
			_check(_veil_up(), "%s opens veiled" % id)
			await presses[how].call()
			await _frames(3)
			_check(shell.overlay_stack.is_empty() and farm.is_past(),
					"F by %s closes veiled %s and the past stands" % [how, id])
			if not shell.overlay_stack.is_empty():
				await _key(KEY_ESCAPE)
	_check(pages == 2, "two pages without an F verb were tried", str(pages))

	var board = shell.overlay_manager.get_overlay("quests")
	for how in presses:
		await _open_page("quests/deals")
		await presses[how].call()
		await _frames(3)
		_check(shell.overlay_stack.get_top() == board and _veil_up() and farm.is_past(),
				"F by %s does nothing on the veiled board, which binds F" % how)
		await _key(KEY_ESCAPE)
