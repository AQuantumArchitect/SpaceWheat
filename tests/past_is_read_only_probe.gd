extends "res://tests/smoke_test_base.gd"

## past_is_read_only_probe.gd — while the playhead is back, only the transport acts.
##
## Boots the real game headless, attends, strikes and marks two plots, fingerprints the
## world, enters the past, then calls every instrument entry with every hat, mode and
## chord. The fingerprint must not move and each non-transport call must say the past
## line exactly once.
##
##   godot --headless --script tests/past_is_read_only_probe.gd
##
## tests/test_past_is_read_only.py runs it.

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const GranularityController = preload("res://Core/Utilities/GranularityController.gd")
const AceChipResolvers = preload("res://Core/UI/AceChipResolvers.gd")
const QuestTypes = preload("res://Core/Quests/QuestTypes.gd")


class _Ctx:
	var farm
	func _init(f) -> void:
		farm = f

## Saved fields that say where the player is looking, or when the capture was taken,
## not what the world holds.
const VIEW_FIELDS := ["save_timestamp", "atom_map_snapshot_time", "last_saved_at", "timestamp", "active_biome",
	"current_biome", "selected_plot", "checked_plots", "active_frame", "frame_modes",
	"cursor", "selection", "current_frame", "frame_mode_indices", "revealed_plots",
	"highlight_uses", "selected_plot_positions"]

var farm
var shell
var qii


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _lines() -> int:
	var n := 0
	for e in shell.hint_ledger:
		if "the past is held" in str(e.text):
			n += 1
	return n


## Call `act` and count the past lines it spoke.
func _spoken(act: Callable) -> int:
	shell.hint_ledger.clear()
	act.call()
	return _lines()


func _fingerprint() -> String:
	var state = GameStateSerializer.new().capture_state_from_farm(farm, null, "demos_normal")
	var out := {}
	for p in state.get_property_list():
		if (int(p.usage) & PROPERTY_USAGE_STORAGE) != 0 and not VIEW_FIELDS.has(str(p.name)):
			out[str(p.name)] = var_to_str(state.get(p.name))
	for name in farm.grid.get_biome_names():
		var biome = farm.grid.get_biome(str(name))
		out["stride " + str(name)] = str(GranularityController.get_current_stride([biome]))
		out["dt " + str(name)] = str(biome.quantum_computer.get("max_evolution_dt")) if biome.quantum_computer else ""
	out["flags"] = var_to_str(farm.story_flags_fired)
	out["node"] = farm.world_tree.current()
	out["charted"] = var_to_str(farm.world_tree.charted_names())
	out["clock"] = str(farm.session_clock_s)
	var qm = shell.quest_manager
	out["quests"] = var_to_str(qm.active_quests.keys()) if qm != null else ""
	out["held " + "trackers"] = _held_readings()
	var keys := out.keys()
	keys.sort()
	var text := PackedStringArray()
	for k in keys:
		text.append("%s=%s" % [k, out[k]])
	return "\n".join(text)


# ── the wall-frame movers: composting, a timed commitment, a biome's clock ──

const TIMED_QUEST := 990001


## Give each wall-frame mover something to move.
func _stage_held_movers(here: String) -> void:
	for n in farm.grid.get_biome_names():
		var biome = farm.grid.get_biome(str(n))
		biome.time_tracker.time_elapsed = 1.0
		# Its own frame tick too, as enable_simulation gives a biome the batcher
		# has not claimed.
		biome.set_process(true)
	farm.economy.add_resource("🍂", 100, "probe")
	farm._cached_mushroom_count = 4
	farm._mushroom_count_dirty = false
	farm.set_meta("composting_accumulator", 1.99)
	shell.quest_manager.current_biome = farm.grid.get_biome(here)
	shell.quest_manager.active_quests[TIMED_QUEST] = {"id": TIMED_QUEST, "status": "active",
			"type": QuestTypes.Type.PREVENT_DECOHERENCE, "min_purity": 0.0, "duration": 100000.0,
			"elapsed": 0.0}


func _held_readings() -> String:
	var clocks := []
	for n in farm.grid.get_biome_names():
		clocks.append(farm.grid.get_biome(str(n)).time_tracker.time_elapsed)
	var quest: Dictionary = shell.quest_manager.active_quests.get(TIMED_QUEST, {})
	return var_to_str([farm.economy.get_resource("🍄"), farm.economy.get_resource("🍂"),
			farm.get_meta("composting_accumulator", 0.0), quest.get("elapsed", -1.0), clocks])


## Real time enough for physics ticks and frames at any host speed.
func _wait_wall() -> void:
	var until := Time.get_ticks_msec() + 1500
	var n := 0
	while Time.get_ticks_msec() < until or n < 30:
		await process_frame
		n += 1


## Held by the Ace's pause and by the past alike; running, each one moves.
func _check_held_world(here: String) -> void:
	shell._set_global_paused(true)
	await _frames(3)
	_stage_held_movers(here)
	var still := _held_readings()
	await _wait_wall()
	_check(_held_readings() == still, "under the pause nothing moves on wall frames",
			"%s -> %s" % [still, _held_readings()])
	shell._set_global_paused(false)
	await _frames(3)
	_enter_past()
	_stage_held_movers(here)
	still = _held_readings()
	await _wait_wall()
	_check(_held_readings() == still, "in the past nothing moves on wall frames",
			"%s -> %s" % [still, _held_readings()])
	farm.transport_now()
	await _wait_wall()
	var was: Array = str_to_var(still)
	var moved: Array = str_to_var(_held_readings())
	_check(moved[0] > was[0] and moved[1] < was[1], "running, the mushrooms compost", "%s -> %s" % [was, moved])
	_check(moved[3] > was[3], "running, the timed commitment counts", "%s -> %s" % [was[3], moved[3]])
	_check(moved[4] != was[4], "running, the biome clocks tick", "%s -> %s" % [was[4], moved[4]])
	shell.quest_manager.active_quests.erase(TIMED_QUEST)
	for n in farm.grid.get_biome_names():
		farm.grid.get_biome(str(n)).set_process(false)


func _first_difference(a: String, b: String) -> String:
	var la := a.split("\n")
	var lb := b.split("\n")
	for i in range(mini(la.size(), lb.size())):
		if la[i] != lb[i]:
			return "%s  ->  %s" % [la[i].left(200), lb[i].left(200)]
	return "line count %d -> %d" % [la.size(), lb.size()]


## A routed toast takes the Ace's F only while the world runs. On a paused world the
## key, the chip and the toast's own cue all say the free Play.
func _check_toast_f() -> void:
	ToolConfig.reset_frame_modes()
	qii = shell.current_farm_ui.instrument_input
	qii._select_frame_hat(ToolConfig.hat_for_action("play_forward"))
	shell._set_global_paused(false)
	await _frames(3)
	shell.show_hint("need people", 3, "", "supply:👥")
	await _frames(3)
	var toast = shell._topmost_toast()
	var chip: Dictionary = AceChipResolvers.resolve_f(_Ctx.new(farm))
	_check(toast != null and shell.toast_f_chip_label() != ""
		and chip.get("label", "") == shell.toast_f_chip_label()
		and "[F] opens" in toast._label.text,
		"running, the routed toast takes F", "%s %s" % [str(chip), shell.toast_f_chip_label()])
	shell._set_global_paused(true)
	await _frames(3)
	_check(is_instance_valid(toast) and not "[F] opens" in toast._label.text,
		"a toast raised before the pause takes its F cue back")
	shell.show_hint("still need people", 3, "", "supply:👥")
	await _frames(3)
	toast = shell._topmost_toast()
	chip = AceChipResolvers.resolve_f(_Ctx.new(farm))
	_check(toast != null and toast.home_key == "supply:👥" and shell.paused
		and shell.toast_f_chip_label() == "" and chip.is_empty()
		and not "[F] opens" in toast._label.text,
		"paused, a routed toast on top takes no F: chip and cue",
		"%s %s" % [str(chip), shell.toast_f_chip_label()])
	var press := InputEventKey.new()
	press.keycode = OS.find_keycode_from_string(
		ToolConfig.verb_key(ToolConfig.hat_for_action("play_forward"), "play_forward"))
	press.physical_keycode = press.keycode
	press.pressed = true
	Input.parse_input_event(press)
	await _frames(2)
	var release := press.duplicate()
	release.pressed = false
	Input.parse_input_event(release)
	await _frames(5)
	_check(not shell.paused and shell.overlay_stack.is_empty(), "and the F key is Play, opening nothing",
		"paused=%s menu=%s" % [str(shell.paused), str(not shell.overlay_stack.is_empty())])


## The MULTI latch does not survive into the past and cannot be set there, so the plain
## transport keys are the transport keys. A held Shift is a chord and stays refused.
func _check_multi_latch() -> void:
	qii = shell.current_farm_ui.instrument_input
	ToolConfig.reset_frame_modes()
	var ace: String = ToolConfig.hat_for_action("play_back")
	ToolConfig.select_frame(ace)
	var back := ToolConfig.verb_key(ace, "play_back")
	qii.set_multi_select_mode(true)
	_check(qii.multi_select_mode, "MULTI latches in the present")
	_enter_past()
	_check(not qii.multi_select_mode, "entering the past drops the MULTI latch")
	var checked: String = str(qii.get_checked_plots())
	var said := _spoken(func(): qii.toggle_multi_select_mode())
	_check(said == 1 and not qii.multi_select_mode and str(qii.get_checked_plots()) == checked,
			"MULTI cannot be latched in the past", "%d %s" % [said, str(qii.multi_select_mode)])
	said = _spoken(func(): qii.invoke_action(back))
	_check(said == 0 and farm.time_history.rate < 0.0, "the plain transport key plays back",
			"%d %f" % [said, farm.time_history.rate])
	said = _spoken(func(): qii.invoke_action(back, true))
	_check(said == 1, "a held Shift chord stays refused", str(said))
	farm.transport_now()
	ToolConfig.reset_frame_modes()
	await _frames(3)


func _enter_past() -> void:
	farm.transport_back()
	farm.transport_hold()


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	if prefix == "" or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(prefix):
		printerr("PAST_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	var gsm = root.get_node("GameStateManager")
	gsm.pending_boot.requested = true
	gsm.pending_boot.slot = -1
	gsm.pending_boot.scenario_id = "demos_normal"
	for _i in range(3000):
		if app.game_root and app.game_root._started and app.game_root.farm != null:
			break
		await process_frame
	if not app.game_root or not app.game_root._started:
		printerr("PAST_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app.game_root.farm
	shell = app.get_player_shell()
	await _frames(20)
	qii = shell.find_child("QuantumInstrumentInput", true, false)
	var inst = InstrumentLocator.resolve_quantum_instrument(shell)
	for e in ["📜", "🧺", "👥", "🍞", "🌱", "💰", "🍼"]:
		farm.economy.add_resource(e, 500, "probe")

	var here: String = farm.world_tree.root_name()
	var row := int(farm.get_biome_row(here))
	var cells: Array = farm.grid.get_plot_positions_for_biome(here)
	var two: Array = []
	for pos in cells:
		if qii._get_qubit_for_position(pos, null) >= 0 and two.size() < 2:
			two.append(pos)
	_check(two.size() == 2, "the root has two live plots", str(cells))
	shell._set_global_paused(true)
	for pos in two:
		var att: Dictionary = inst.action_attend(here, pos)
		_check(bool(att.get("success", false)), "a plot is attended", str(att))
		var struck: Dictionary = inst.action_measure(pos)
		_check(bool(struck.get("success", false)), "a plot is struck", str(struck))
	shell._set_global_paused(false)
	inst.set_checked_plots(two)
	farm.time_skip_phrames(500)
	await _frames(5)
	qii._focus_plot(two[0].x, here)

	# Armed in the present, then let go when the playhead leaves it.
	var captain: String = ToolConfig.hat_for_action("cull")
	ToolConfig.select_frame(captain)
	ToolConfig.set_frame_mode(captain, ToolConfig.get_frame(captain)["modes"].find(str(ToolConfig.verb_slot("cull").mode)))
	qii._confirm_pending = {"action": "cull", "emoji": "", "label": "Cull"}
	_enter_past()
	_check(qii._confirm_pending.is_empty(), "a pending confirm is let go in the past")
	farm.transport_now()
	qii._dispatch_action_key(ToolConfig.verb_key(captain, "inject_icon"))
	_check(inst.is_in_submenu(), "the Grow picker opens in the present")
	_enter_past()
	_check(not inst.is_in_submenu(), "an open picker is closed in the past")
	farm.transport_now()
	ToolConfig.reset_frame_modes()
	shell._set_global_paused(false)
	await _frames(3)

	await _check_multi_latch()
	await _check_held_world(here)

	_enter_past()
	_check(farm.is_past() and farm.world_held() and not shell.paused, "the past holds the world, not the player's bit")
	var head: float = farm.time_history.playhead_s
	var before := _fingerprint()
	_check(before == _fingerprint(), "the fingerprint is stable")

	var wrong: PackedStringArray = []
	var called := 0
	for hat in ToolConfig.FRAME_IDS:
		var modes: Array = ToolConfig.get_frame(hat).get("modes", [])
		for m in range(modes.size()):
			ToolConfig.select_frame(hat)
			ToolConfig.set_frame_mode(hat, m)
			for key in ["Q", "E", "R", "F"]:
				for chord in ToolConfig.CHORDS:
					var verb := str(ToolConfig.chord_verb(hat, key, chord).get("action", ""))
					if ToolConfig.is_transport(verb):
						continue
					var shifted: bool = chord != ToolConfig.CHORD_PLAIN
					var held: bool = chord == ToolConfig.CHORD_SHIFT_HOLD
					var n := _spoken(func(): qii.invoke_action(key, shifted, held))
					called += 1
					if n != 1:
						wrong.append("invoke_action %s/%s %s %s: %d" % [hat, str(modes[m]), chord, key, n])
				if not ToolConfig.is_transport(str(ToolConfig.get_action(hat, key).get("action", ""))):
					var d := _spoken(func(): qii.dispatch_action(key))
					called += 1
					if d != 1:
						wrong.append("dispatch_action %s/%s %s: %d" % [hat, str(modes[m]), key, d])
	ToolConfig.reset_frame_modes()

	# invoke_verb: every verb the table names on any chord.
	var verbs := {}
	for hat in ToolConfig.FRAME_IDS:
		var def: Dictionary = ToolConfig.get_frame(hat)
		for mode in def.get("modes", []):
			for entry in def.get("actions", {}).get(str(mode), {}).values():
				for field in ["action", "shift_action", "shift_hold_action"]:
					var verb := str(entry.get(field, ""))
					if verb != "" and not ToolConfig.is_transport(verb):
						verbs[verb] = true
	verbs["fast_forward"] = true
	for verb in verbs:
		var n := _spoken(func(): qii.invoke_verb(verb))
		called += 1
		if n != 1:
			wrong.append("invoke_verb %s: %d" % [verb, n])

	for delta in [1, -1]:
		for entry in [["step_time_controls", func(): qii.step_time_controls(delta)],
				["step_resolution", func(): qii.step_resolution(delta)]]:
			var n := _spoken(entry[1])
			called += 1
			if n != 1:
				wrong.append("%s(%d): %d" % [entry[0], delta, n])
	for entry in [["apply_chain_gate", func(): qii.apply_chain_gate(two)],
			["chart_node", func(): qii.chart_node(here, 0)],
			["go_up", func(): qii.go_up()]]:
		var n := _spoken(entry[1])
		called += 1
		if n != 1:
			wrong.append("%s: %d" % [entry[0], n])
	_check(wrong.is_empty(), "every non-transport entry says the past line once", str(wrong))
	_check(called > 100, "the sweep covered the table", str(called))

	# The pointer: the first tap selects (silently), a tap that would act says the line.
	var acted := 0
	for pos in cells:
		var first := _spoken(func(): qii.handle_bubble_tap(pos))
		var second := _spoken(func(): qii.handle_bubble_tap(pos))
		var held_n := _spoken(func(): qii.handle_bubble_hold(pos))
		_check(first <= 1 and second <= 1 and held_n <= 1, "a tap or hold never says it twice",
			"%s %d %d %d" % [str(pos), first, second, held_n])
		if pos in two:
			_check(second == 1, "a tap that would act is refused", "%s %d" % [str(pos), second])
			_check(held_n == 1, "a hold that would gather is refused", "%s %d" % [str(pos), held_n])
			acted += 1
	_check(acted == 2, "both struck plots were tapped")

	var after := _fingerprint()
	_check(after == before, "the world did not move", _first_difference(before, after))
	_check(farm.time_history.playhead_s == head and farm.is_past(), "the playhead stayed")

	# The pointer's pause holds or plays the playhead; the player's bit stays.
	shell.toggle_paused()
	_check(farm.time_history.rate == 1.0 and not shell.paused, "the pause chip plays the playhead")
	shell.toggle_paused()
	_check(farm.time_history.rate == 0.0 and not shell.paused, "and holds it")
	_check(shell.toast_f_chip_label() == "", "no toast owns F in the past")

	# A load starts live, and says so to whoever follows the hold.
	var heard: Array = []
	shell.paused_changed.connect(func(h): heard.append(h))
	var serializer := GameStateSerializer.new()
	var state = serializer.capture_state_from_farm(farm, null, "demos_normal")
	await serializer.apply_state_to_farm(state, farm)
	_check(not farm.is_past() and not farm.world_held() and heard == [false],
		"a load lands live and announces it", str(heard))

	await _check_toast_f()

	_finish("Past probe")
