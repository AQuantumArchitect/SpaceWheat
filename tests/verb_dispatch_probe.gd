extends SceneTree

## verb_dispatch_probe.gd — the 1b machinery on the real game (headless boot).
##
##   RIG_UNLOCK_ALL=1 godot --headless --audio-driver Dummy --script tests/verb_dispatch_probe.gd
## One VD line per check; tests/test_chord_rule.py, tests/test_pause_verbs.py and
## tests/test_pointer_any_hat.py read them.
##   chords   Ctrl+Shift and Shift on the keys of the Captain and the Ace, by dispatch
##   pause    E holds pause on the hat that carries Pause; no other hat's E or F
##            touches the flag; Fast-Fwd resumes
##   pointer  every hat in turn: a tap selects, the next taps attend then strike,
##            a hold gathers, with no hat switch

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")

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
		shell.play_on()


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
	var ace: String = ToolConfig.hat_for_action("fast_forward")
	var live_cells: Array = cells.filter(func(c): return qii._get_qubit_for_position(c, null) >= 0)

	# --- chords: each key of the two farm hats, by dispatch. The Captain (the hat
	# that carries Reap) reaps on Ctrl+Shift+Q and nothing else on Ctrl+Shift; Shift+F
	# with nothing marked sweeps the unattended plots; Shift+Q gathers the marked
	# plots. The Ace (the hat that carries Fast-Fwd) strikes the marked plots on
	# Shift+R, and its other keys carry no chord verb.
	var captain: String = ToolConfig.hat_for_action("reap")
	var chord_rows := {}
	ToolConfig.select_frame(captain)
	qii._focus_plot(0, here)
	for key in ["Q", "E", "R", "F"]:
		performed.clear()
		qii._dispatch_action_key(key, true, true)
		await _frames(2)
		chord_rows["captain ctrl+shift+" + key] = performed.duplicate()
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
		chord_rows["ace ctrl+shift+" + key] = performed.duplicate()
	performed.clear()
	qii._dispatch_action_key("R", true, true)
	await _frames(2)
	chord_rows["ace ctrl+shift+R"] = performed.duplicate()
	for key in ["Q", "E", "F"]:
		performed.clear()
		qii._dispatch_action_key(key, true, false)
		await _frames(2)
		chord_rows["ace shift+" + key] = performed.duplicate()
	inst.set_checked_plots(live_cells.slice(0, 2))
	performed.clear()
	qii._dispatch_action_key("R", true, false)
	await _frames(3)
	chord_rows["ace shift+R"] = performed.duplicate()
	ToolConfig.select_frame(captain)
	performed.clear()
	qii._dispatch_action_key("Q", true, false)
	await _frames(3)
	chord_rows["captain shift+Q"] = performed.duplicate()
	inst.set_checked_plots([])
	_emit("chords", {"captain": captain, "ace": ace, "rows": chord_rows,
		"registers": live_cells.size(), "marked": mini(2, live_cells.size())})

	# --- pause: only the pause verb and the verbs that play time on touch the flag.
	shell.play_on()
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
	qii._dispatch_action_key("F")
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
				shell.play_on()
			for key in ["E", "F"]:
				qii._dispatch_action_key(key)
				other["%s %s start=%s" % [hat, key, str(start)]] = shell.paused == start
	shell.play_on()
	rows["other_hats_leave_it"] = other
	# The raw key no longer pauses by itself. A real E and a real F key event go
	# through the entry the player's keyboard uses (the viewport's input: PlayerShell._input,
	# then the instrument's _unhandled_key_input). On every hat that does not carry the
	# pause verb the flag is left as found, from both start states; on the hat that does
	# (ToolConfig.hat_for_action("pause")) E holds and F resumes.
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
	rows["raw_carrier_E_stays_paused"] = shell.paused
	await _press(KEY_E)
	await _press(KEY_F)
	rows["raw_carrier_F_resumes"] = shell.paused
	shell.play_on()
	ToolConfig.select_frame(ToolConfig.default_frame())
	_emit("pause", rows)

	# The sweep may have bound several other plots. Test one plot's lifecycle
	# independently of the count still attended elsewhere.
	# Demos refuses every pointer action.
	var pointer := {}
	for hat in ToolConfig.FRAME_IDS:
		ToolConfig.select_frame(hat)
		var pos: Vector2i = live_cells[0]
		# leave the plot as found: nothing attended
		inst.action_pop(pos)
		var attended_before: int = farm.terminal_pool.get_attended_count()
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
			"attended_before": attended_before, "attended_after": farm.terminal_pool.get_attended_count(),
			"tap1_ok": bool(t1.get("success", false)),
		}
	_emit("pointer", {"hats": pointer})

	ToolConfig.select_frame(ace)
	farm.transport_now()
	var now: float = farm.sim_time_s
	var bread: int = farm.economy.get_resource("🍞")
	qii.invoke_action("Q")
	var back: int = farm.time_history.rate
	qii.invoke_action("Q")
	var faster: int = farm.time_history.rate
	qii.invoke_action("E")
	var held: bool = farm.is_historical() and farm.time_history.rate == 0 and shell.paused
	performed.clear()
	qii.invoke_action("R")
	qii.invoke_action("F")
	var replay: int = farm.time_history.rate
	qii.invoke_action("F")
	_emit("history", {"back": back, "faster": faster, "held": held, "replay": replay,
		"accelerated": farm.time_history.rate, "verbs": performed,
		"unchanged": farm.sim_time_s == now and farm.economy.get_resource("🍞") == bread})
	quit(0)
