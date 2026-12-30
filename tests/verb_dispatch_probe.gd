extends SceneTree

## verb_dispatch_probe.gd — the 1b machinery on the real game (headless boot).
##
##   RIG_UNLOCK_ALL=1 godot --headless --audio-driver Dummy --script tests/verb_dispatch_probe.gd
## One VD line per check; tests/test_chord_rule.py, tests/test_pause_verbs.py and
## tests/test_pointer_any_hat.py read them.
##   chords   held Shift and Shift on the keys of the Captain and the Ace, by dispatch
##   pause    E toggles pause on the hat that carries Pause; no other hat's E or F
##            touches the flag; Play resumes
##   pointer  every hat in turn: a tap selects, the next taps attend then strike,
##            a hold gathers, with no hat switch

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")

var farm
var shell
var qii
var inst
var performed: Array = []


func _init() -> void:
	call_deferred("_run")


func _emit(check: String, data: Dictionary) -> void:
	data["check"] = check
	print("VD " + JSON.stringify(data))


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _set_paused(on: bool) -> void:
	if on:
		shell._set_global_paused(true)
	else:
		shell._set_global_paused(false)


## One key event, pushed through the viewport the way the keyboard is.
func _key_event(keycode: int, pressed: bool, shift: bool = false, ctrl: bool = false, echo: bool = false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	ev.echo = echo
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	get_root().push_input(ev)


## Frames until `seconds` of real time have passed since `from_msec` (the game counts
## a hold in real time, a frame at a time).
func _wait_past(from_msec: int, seconds: float) -> void:
	while float(Time.get_ticks_msec() - from_msec) / 1000.0 < seconds:
		await process_frame
	await _frames(2)


## Put a banked strike on each of `marks` (attend, strike), then wear the Captain with
## the marks checked: what a Gather has something to pay out of.
func _prime(marks: Array, captain: String, ace: String, here: String) -> void:
	ToolConfig.select_frame(captain)
	inst.set_checked_plots([])
	qii._focus_plot(0, here)
	qii._dispatch_action_key("F", true, false)
	await _frames(3)
	ToolConfig.select_frame(ace)
	inst.set_checked_plots(marks)
	qii._dispatch_action_key("R", true, false)
	await _frames(3)
	ToolConfig.select_frame(captain)
	inst.set_checked_plots(marks)
	performed.clear()


## A real key press and release, pushed through the viewport the way the keyboard is.
func _press(keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	get_root().push_input(ev)
	await _frames(2)
	var up := InputEventKey.new()
	up.keycode = keycode
	up.physical_keycode = keycode
	up.pressed = false
	get_root().push_input(up)
	await _frames(1)


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("VD refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app_root = load("res://scenes/AppRoot.gd").new()
	app_root.name = "AppRoot"
	get_root().add_child(app_root)
	var gsm = get_root().get_node_or_null("GameStateManager")
	if gsm and gsm.pending_boot:
		gsm.pending_boot.requested = true
		gsm.pending_boot.slot = -1
		gsm.pending_boot.scenario_id = "demos_normal"
	var booted := false
	for _i in range(3000):
		var gr = app_root.game_root if "game_root" in app_root else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null:
			booted = true
			break
		await process_frame
	if not booted:
		printerr("VD boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	shell = app_root.get_player_shell()
	qii = shell.find_child("QuantumInstrumentInput", true, false)
	inst = InstrumentLocator.resolve_quantum_instrument(shell)
	for e in ["🍞", "👥", "🧺", "🍼"]:
		farm.economy.add_resource(e, 5000, "probe")
	qii.action_performed.connect(func(a: String, _r: Dictionary): performed.append(a))
	await _frames(20)
	var here: String = str(qii._active_biome_mgr.get_active_biome())
	var cells: Array = farm.grid.get_plot_positions_for_biome(here)
	var ace: String = ToolConfig.hat_for_action("play_forward")
	var live_cells: Array = cells.filter(func(c): return qii._get_qubit_for_position(c, null) >= 0)

	# --- chords: each key of the two farm hats, by dispatch. The Captain (the hat
	# that carries Reap) reaps on a held Shift+Q and has no other hold verb; Shift+F
	# with nothing marked sweeps the unattended plots; Shift+Q gathers the marked
	# plots. The Ace (the hat that carries Play) strikes the marked plots on
	# Shift+R, and its other keys carry no chord verb.
	var captain: String = ToolConfig.hat_for_action("reap")
	var chord_rows := {}
	ToolConfig.select_frame(captain)
	qii._focus_plot(0, here)
	performed.clear()
	qii._dispatch_action_key("F", true, false)
	await _frames(3)
	chord_rows["captain shift+F"] = performed.duplicate()
	for key in ["E", "R"]:
		performed.clear()
		qii._dispatch_action_key(key, true, false)
		await _frames(2)
		chord_rows["captain shift+" + key] = performed.duplicate()
	ToolConfig.select_frame(ace)
	for key in ["Q", "E", "F"]:
		performed.clear()
		qii._dispatch_action_key(key, true, true)
		await _frames(2)
		chord_rows["ace hold+shift+" + key] = performed.duplicate()
	performed.clear()
	qii._dispatch_action_key("R", true, true)
	await _frames(2)
	chord_rows["ace hold+shift+R"] = performed.duplicate()
	for key in ["Q", "E", "F"]:
		performed.clear()
		qii._dispatch_action_key(key, true, false)
		await _frames(2)
		chord_rows["ace shift+" + key] = performed.duplicate()
	inst.set_checked_plots(live_cells.slice(0, 1))
	performed.clear()
	qii._dispatch_action_key("R", true, false)
	await _frames(3)
	chord_rows["ace shift+R"] = performed.duplicate()
	ToolConfig.select_frame(captain)
	performed.clear()
	qii._dispatch_action_key("Q", true, false)
	await _frames(3)
	chord_rows["captain shift+Q"] = performed.duplicate()
	# A hold on a key whose entry has no hold verb is its Shift verb (so Q reaps; E and R have none).
	inst.set_checked_plots([])
	for key in ["Q", "E", "R"]:
		performed.clear()
		qii._dispatch_action_key(key, true, true)
		await _frames(2)
		chord_rows["captain hold+shift+" + key] = performed.duplicate()
	inst.set_checked_plots([])
	_emit("chords", {"captain": captain, "ace": ace, "rows": chord_rows, "live_cells": live_cells.size()})

	# --- hold: real key events, in time. Shift+Q (the Captain's Gather) taps to Mass
	# Gather on release, and held past the hold time reaps once; echoes add nothing;
	# the plain key and Shift+F fire on press; Ctrl is not a chord key.
	var hold_rows := {}
	ToolConfig.select_frame(captain)
	var gather_key := KEY_Q
	var gather_key_label := InputBindingRegistry.get_label_for_keycode(gather_key)
	var attend_key := KEY_F
	var marks: Array = live_cells.slice(0, 1)
	# Shift+Q tap: nothing on press, Mass Gather once on release, never Reap.
	await _prime(marks, captain, ace, here)
	_key_event(gather_key, true, true)
	await _frames(2)
	hold_rows["tap_after_down"] = performed.duplicate()
	_key_event(gather_key, true, true, false, true)
	_key_event(gather_key, true, true, false, true)
	await _frames(1)
	hold_rows["tap_after_echo"] = performed.duplicate()
	_key_event(gather_key, false, false)
	await _frames(3)
	hold_rows["tap_after_up"] = performed.duplicate()
	# Ctrl+Shift+Q taps the same way.
	await _prime(marks, captain, ace, here)
	_key_event(gather_key, true, true, true)
	await _frames(2)
	_key_event(gather_key, false, false, true)
	await _frames(3)
	hold_rows["ctrl_tap"] = performed.duplicate()
	# Shift+Q held: Reap once at the threshold, while the key is still down.
	await _prime(marks, captain, ace, here)
	var down_at := Time.get_ticks_msec()
	_key_event(gather_key, true, true)
	await _frames(2)
	hold_rows["hold_before_threshold"] = performed.duplicate()
	hold_rows["hold_armed_key"] = qii.hold_armed_key()
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	hold_rows["hold_after_threshold"] = performed.duplicate()
	hold_rows["hold_armed_key_after_fire"] = qii.hold_armed_key()
	_key_event(gather_key, true, true, false, true)
	await _frames(2)
	hold_rows["hold_after_echo"] = performed.duplicate()
	_key_event(gather_key, false, false)
	await _frames(3)
	hold_rows["hold_after_up"] = performed.duplicate()
	hold_rows["threshold"] = PlotTile.LONG_PRESS_TIME
	# The plain key fires on press; Shift+F fires on press.
	await _prime(marks, captain, ace, here)
	inst.set_checked_plots([])
	qii._focus_plot(int(marks[0].x), here)
	performed.clear()
	_key_event(gather_key, true, false)
	await _frames(2)
	hold_rows["plain_q_on_press"] = performed.duplicate()
	_key_event(gather_key, false, false)
	await _frames(2)
	performed.clear()
	_key_event(attend_key, true, true)
	await _frames(3)
	hold_rows["shift_f_on_press"] = performed.duplicate()
	_key_event(attend_key, false, false)
	await _frames(2)
	# Ctrl+Shift+Q is the same as Shift+Q: Ctrl is not a chord key. A tap gathers the
	# marked plots on release, and a hold reaps, exactly as without Ctrl.
	await _prime(marks, captain, ace, here)
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, true, true)
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	_key_event(gather_key, false, false, true)
	await _frames(3)
	hold_rows["ctrl_hold"] = performed.duplicate()
	# A hold belongs to the key, hat, mode and chord it was armed with. Shift let go
	# before the threshold, the hat changed, or latched MULTI turned off: the hold
	# ends, nothing fires (not Reap, not the tap), and the chips are told.
	await _prime(marks, captain, ace, here)
	performed.clear()
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, true)
	await _frames(3)
	_key_event(KEY_SHIFT, false, false)
	await _frames(1)
	hold_rows["shift_up_armed"] = qii.hold_armed_key()
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	_key_event(gather_key, false, false)
	await _frames(3)
	hold_rows["shift_up_first"] = performed.duplicate()
	await _prime(marks, captain, ace, here)
	performed.clear()
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, true)
	await _frames(3)
	qii._select_frame_hat(ace)
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	hold_rows["hat_changed_armed"] = qii.hold_armed_key()
	_key_event(gather_key, false, false)
	await _frames(3)
	hold_rows["hat_changed_mid_hold"] = performed.duplicate()
	ToolConfig.select_frame(captain)
	await _prime(marks, captain, ace, here)
	performed.clear()
	qii.multi_select_mode = true
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, false)
	await _frames(3)
	qii.multi_select_mode = false
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	_key_event(gather_key, false, false)
	await _frames(3)
	hold_rows["multi_off_mid_hold"] = performed.duplicate()
	inst.set_checked_plots([])
	_emit("hold", hold_rows)

	# --- the hold rules. Clock: a hold fires from _process on frame time while the key
	# is down; a release before it fired is the tap, however much wall time passed.
	# Ground: a menu or submenu opening over the key ends the hold. Lock: a hold verb
	# the player has not unlocked is no hold, the entry fires its tap on press.
	var rules := {}
	rules["threshold"] = PlotTile.LONG_PRESS_TIME
	await _prime(marks, captain, ace, here)
	performed.clear()
	_key_event(gather_key, true, true)
	await _frames(2)
	OS.delay_msec(int((PlotTile.LONG_PRESS_TIME + 0.3) * 1000.0))  # a slow frame: wall time, no tick
	_key_event(gather_key, false, false)
	await _frames(3)
	rules["slow_gap_after_ticks"] = performed.duplicate()
	await _prime(marks, captain, ace, here)
	performed.clear()
	_key_event(gather_key, true, true)
	OS.delay_msec(int((PlotTile.LONG_PRESS_TIME + 0.3) * 1000.0))  # press and release in one slow frame
	_key_event(gather_key, false, false)
	await _frames(3)
	rules["slow_frame_press_and_release"] = performed.duplicate()
	# A key still down after enough ticked frame time fires the hold, once.
	await _prime(marks, captain, ace, here)
	performed.clear()
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, true)
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	await _frames(10)
	rules["held_over_ticks"] = performed.duplicate()
	_key_event(gather_key, false, false)
	await _frames(3)
	rules["held_over_ticks_after_up"] = performed.duplicate()
	# A menu opening while the key is down ends the hold: nothing at the threshold,
	# nothing on release (open or closed again).
	await _prime(marks, captain, ace, here)
	performed.clear()
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, true)
	await _frames(3)
	rules["overlay_armed_before"] = qii.hold_armed_key()
	shell.overlay_manager.open_overlay("quests")
	await _frames(3)
	rules["overlay_open"] = shell._any_menu_open()
	rules["overlay_armed_after_open"] = qii.hold_armed_key()
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	rules["overlay_at_threshold"] = performed.duplicate()
	_key_event(gather_key, false, false)
	await _frames(3)
	shell.overlay_manager.close_all_overlays()
	await _frames(3)
	rules["overlay_after_release_and_close"] = performed.duplicate()
	# The same for a submenu opened over the key.
	await _prime(marks, captain, ace, here)
	performed.clear()
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, true)
	await _frames(3)
	inst.current_submenu_name = "probe_submenu"
	await _frames(2)
	rules["submenu_armed_after_open"] = qii.hold_armed_key()
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	_key_event(gather_key, false, false)
	await _frames(3)
	inst.exit_submenu()
	rules["submenu_at_threshold_and_release"] = performed.duplicate()
	# The chip's pointer hold counts the same frame time: a release is `held` only when
	# the frames after the press added up to the hold time.
	var row = shell.action_bar_manager.get_action_row()
	var chip_key := gather_key_label
	ToolConfig.select_frame(captain)
	await _frames(5)
	var chip_helds: Array = []
	row.action_pressed.connect(func(_k: String, _s: bool, h: bool): chip_helds.append(h))
	var chip_ev := func(pressed: bool) -> InputEventMouseButton:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.shift_pressed = true
		return e
	row._on_action_button_input(chip_ev.call(true), chip_key)
	await _frames(2)
	OS.delay_msec(int((PlotTile.LONG_PRESS_TIME + 0.3) * 1000.0))
	row._on_action_button_input(chip_ev.call(false), chip_key)
	rules["chip_slow_gap_after_ticks"] = chip_helds.duplicate()
	chip_helds.clear()
	row._on_action_button_input(chip_ev.call(true), chip_key)
	OS.delay_msec(int((PlotTile.LONG_PRESS_TIME + 0.3) * 1000.0))
	row._on_action_button_input(chip_ev.call(false), chip_key)
	rules["chip_slow_frame_press_and_release"] = chip_helds.duplicate()
	chip_helds.clear()
	down_at = Time.get_ticks_msec()
	row._on_action_button_input(chip_ev.call(true), chip_key)
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	row._on_action_button_input(chip_ev.call(false), chip_key)
	rules["chip_held_over_ticks"] = chip_helds.duplicate()
	chip_helds.clear()
	# The lock: Reap not yet unlocked (a tutorial quest before its step, enforcement
	# on), so the entry has no hold: Shift+Q fires Mass Gather on press, held or not.
	var qm = shell.quest_manager
	# The boot's own first lesson signs itself; only the probe's lesson may name the step.
	for id in qm.active_quests.keys():
		if str(qm.active_quests[id].get("category", "")) == "TUTORIAL":
			qm.active_quests.erase(id)
	qm.active_quests["probe_tutorial"] = {"category": "TUTORIAL", "tutorial_step": 1}
	OS.set_environment("RIG_UNLOCK_ALL", "0")
	rules["reap_live_when_locked"] = UIProgression.is_verb_active("reap")
	await _prime(marks, captain, ace, here)
	UIProgression.reset_redirect_cooldown()
	performed.clear()
	_key_event(gather_key, true, true)
	await _frames(3)
	rules["locked_on_press"] = performed.duplicate()
	rules["locked_armed"] = qii.hold_armed_key()
	down_at = Time.get_ticks_msec()
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	_key_event(gather_key, false, false)
	await _frames(3)
	rules["locked_after_held_release"] = performed.duplicate()
	rules["locked_refused"] = UIProgression._last_redirect_ms != -UIProgression.REDIRECT_COOLDOWN_MS
	# The pointer's held chip on a locked hold verb is the Shift tap too.
	await _prime(marks, captain, ace, here)
	UIProgression.reset_redirect_cooldown()
	performed.clear()
	qii.invoke_action(gather_key_label, true, true)
	await _frames(3)
	rules["locked_chip_held"] = performed.duplicate()
	rules["locked_chip_refused"] = UIProgression._last_redirect_ms != -UIProgression.REDIRECT_COOLDOWN_MS
	# Unlocked again (the quest reaches the step Reap waits on): tap and hold as before.
	qm.active_quests["probe_tutorial"]["tutorial_step"] = 5
	rules["reap_live_when_unlocked"] = UIProgression.is_verb_active("reap")
	await _prime(marks, captain, ace, here)
	performed.clear()
	_key_event(gather_key, true, true)
	await _frames(2)
	rules["unlocked_down"] = performed.duplicate()
	_key_event(gather_key, false, false)
	await _frames(3)
	rules["unlocked_tap"] = performed.duplicate()
	await _prime(marks, captain, ace, here)
	performed.clear()
	down_at = Time.get_ticks_msec()
	_key_event(gather_key, true, true)
	await _wait_past(down_at, PlotTile.LONG_PRESS_TIME + 0.2)
	rules["unlocked_hold"] = performed.duplicate()
	_key_event(gather_key, false, false)
	await _frames(3)
	qm.active_quests.erase("probe_tutorial")
	OS.set_environment("RIG_UNLOCK_ALL", "1")
	inst.set_checked_plots([])
	_emit("hold_rules", rules)

	# --- pause: only the pause verb and the verbs that play time on touch the flag.
	shell._set_global_paused(false)
	var before: bool = shell.paused
	var rows := {"start_paused": before}
	ToolConfig.select_frame(ace)
	performed.clear()
	qii._dispatch_action_key("E")
	rows["ace_E_once"] = shell.paused
	qii._dispatch_action_key("E")
	rows["ace_E_twice"] = shell.paused
	qii._dispatch_action_key("E")
	rows["ace_E_thrice"] = shell.paused
	rows["bread_before_F"] = farm.economy.get_resource("🍞")
	qii._dispatch_action_key("F")
	rows["bread_after_F"] = farm.economy.get_resource("🍞")
	rows["ace_F_after_pause"] = shell.paused
	rows["ace_performed"] = performed.duplicate()
	# Every other hat: E and F leave the flag as they found it, both ways.
	var other := {}
	for hat in ToolConfig.FRAME_IDS:
		if hat == ace:
			continue
		ToolConfig.select_frame(hat)
		for start in [false, true]:
			if start:
				shell._set_global_paused(true)
			else:
				shell._set_global_paused(false)
			for key in ["E", "F"]:
				qii._dispatch_action_key(key)
				other["%s %s start=%s" % [hat, key, str(start)]] = shell.paused == start
	shell._set_global_paused(false)
	rows["other_hats_leave_it"] = other
	# The raw key no longer pauses by itself. A real E and a real F key event go
	# through the entry the player's keyboard uses (the viewport's input: PlayerShell._input,
	# then the instrument's _unhandled_key_input). On every hat that does not carry the
	# pause verb the flag is left as found, from both start states; on the hat that does
	# (ToolConfig.hat_for_action("pause")) E toggles it and F resumes.
	var carrier: String = ToolConfig.hat_for_action("pause")
	var raw := {}
	for hat in ToolConfig.FRAME_IDS:
		ToolConfig.select_frame(hat)
		for start in [false, true]:
			for keycode in [KEY_E, KEY_F]:
				_set_paused(start)
				await _frames(1)
				await _press(keycode)
				raw["%s %s start=%s" % [hat, OS.get_keycode_string(keycode), str(start)]] = shell.paused
	rows["raw_keys"] = raw
	rows["raw_carrier"] = carrier
	ToolConfig.select_frame(carrier)
	_set_paused(false)
	await _frames(1)
	await _press(KEY_E)
	rows["raw_carrier_E_pauses"] = shell.paused
	await _press(KEY_E)
	rows["raw_carrier_E_toggles_back"] = shell.paused
	await _press(KEY_E)
	await _press(KEY_F)
	rows["raw_carrier_F_resumes"] = shell.paused
	shell._set_global_paused(false)
	ToolConfig.select_frame(ToolConfig.default_frame())
	_emit("pause", rows)

	# --- pointer: whichever hat is worn, tap selects then attends then strikes, hold gathers.
	var pointer := {}
	for hat in ToolConfig.FRAME_IDS:
		ToolConfig.select_frame(hat)
		var pos: Vector2i = live_cells[0]
		# leave the field as found: nothing attended (Mass Attend lit every live plot above)
		for cell in live_cells:
			inst.action_pop(cell)
		qii._tap_armed_pos = GridSentinel.INVALID_POSITION
		qii._tap_last_verb = ""
		performed.clear()
		var t1: Dictionary = qii.handle_bubble_tap(pos)
		var t2: Dictionary = qii.handle_bubble_tap(pos)
		var t3: Dictionary = qii.handle_bubble_tap(pos)
		var h1: Dictionary = qii.handle_bubble_hold(pos)
		pointer[hat] = {
			"worn": ToolConfig.get_current_frame(),
			"tap1": str(t1.get("action", "")), "tap2_ok": bool(t2.get("success", false)),
			"tap3_ok": bool(t3.get("success", false)), "hold_ok": bool(h1.get("success", false)),
			"performed": performed.duplicate(),
			"attended_after": farm.terminal_pool.get_attended_count(),
		}
	_emit("pointer", {"hats": pointer})
	quit(0)
