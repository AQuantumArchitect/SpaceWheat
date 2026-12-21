extends SceneTree

const HADAMARD_RECEIPT := "gate_inject:hadamard"

var farm
var shell
var instrument_input
var computer
var targets: Array[Vector2i] = []
var presses: Array[Dictionary] = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix.is_empty() or not user_dir.begins_with(prefix + "/"):
		printerr("Batch gate probe requires an isolated user directory")
		quit(2)
		return

	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	var pending = root.get_node("GameStateManager").pending_boot
	pending.requested = true
	pending.slot = -1
	pending.scenario_id = "demos_normal"
	for _frame in range(3000):
		if app.game_root and app.game_root._started and app.game_root.farm:
			break
		await process_frame
	if not app.game_root or not app.game_root._started or not app.game_root.farm:
		printerr("Batch gate probe failed to boot")
		quit(2)
		return

	farm = app.game_root.farm
	preload("res://tests/chart_opening.gd").charge(farm)
	shell = app.get_player_shell()
	instrument_input = shell.current_farm_ui.instrument_input
	instrument_input.action_performed.connect(func(_action, result): presses.append(result))
	root.get_node("ActiveBiomeManager").set_active_biome("StarterForest")
	instrument_input._select_frame_hat("druid")
	_press(KEY_1, false)
	await process_frame
	var row: int = farm.get_biome_row("StarterForest")
	computer = farm.grid.get_biome("StarterForest").quantum_computer
	targets.assign([Vector2i(2, row), Vector2i(0, row), Vector2i(1, row)])
	instrument_input._set_selection_for_grid_pos(targets[0])
	instrument_input.set_checked_plots(targets)

	_sample("single", KEY_E, "🔥", 3, "single")
	_sample("shift", KEY_E, "🔥", 3)
	_sample("partial", KEY_E, "🔥", 1)
	_sample("refused", KEY_E, "🔥", 0)
	_sample("spin_down", KEY_Q, "🏜", 3)
	_sample("spin_up", KEY_R, "⛰", 3)
	instrument_input.set_multi_select_mode(true)
	_sample("multi", KEY_E, "🔥", 3, "multi")
	quit()


func _sample(case_name: String, key: int, currency: String, balance: int, route: String = "shift") -> void:
	farm.economy.set_resource(currency, balance, "probe")
	var before: Dictionary = shell.quest_manager.get_state_projection_snapshot()["gate_counters"]
	var epoch := int(computer.state_epoch)
	presses.clear()
	shell.hint_ledger.clear()
	match route:
		"shift":
			_press(key, true)
		"single":
			for pos in targets:
				instrument_input._set_selection_for_grid_pos(pos)
				_press(key, false)
		"multi":
			shell._route_action_key("E")

	var after: Dictionary = shell.quest_manager.get_state_projection_snapshot()["gate_counters"]
	var result: Dictionary = presses.back() if not presses.is_empty() else {}
	var gates: Array = []
	var applied := 0
	for press in presses:
		applied += int(press.get("applied_count", 0))
		for plot_result in press.get("results", []):
			if plot_result.get("success", false):
				gates.append(plot_result["gate"])
	print("BATCH_GATE_COST ", JSON.stringify({
		"case": case_name,
		"spent": balance - farm.economy.get_resource(currency),
		"writes": int(computer.state_epoch) - epoch,
		"receipts": after.get(HADAMARD_RECEIPT, 0) - before.get(HADAMARD_RECEIPT, 0),
		"ledger_changed": after != before,
		"success": result.get("success", false),
		"applied_count": applied,
		"order": result.get("order", []),
		"error": result.get("error", ""),
		"gates": gates,
		"toasts": shell.hint_ledger.filter(func(hint): return hint.importance >= 2).map(func(hint): return hint.text),
	}))


func _press(key: int, shifted: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.shift_pressed = shifted
	event.pressed = true
	root.push_input(event)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event)
