extends SceneTree

## Compare the rendered MULTI badge with the wallet after real input dispatch.
const BIOME := "StarterForest"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	var gsm = root.get_node("GameStateManager")
	gsm.pending_boot.requested = true
	gsm.pending_boot.slot = -1
	gsm.pending_boot.scenario_id = "demos_normal"
	for frame in range(3000):
		if app.game_root and app.game_root._started and app.game_root.farm:
			break
		await process_frame
	if not app.game_root or not app.game_root.farm:
		printerr("MULTI_COST boot did not yield a farm")
		quit(1)
		return

	var farm = app.game_root.farm
	var shell = app.get_player_shell()
	var input = shell.instrument_input
	var inst = shell.quantum_instrument
	var abm = root.get_node("ActiveBiomeManager")
	var slot := int(abm.get_slot_for_biome(BIOME))
	if slot < 0:
		printerr("MULTI_COST Starter Forest has no biome slot")
		quit(1)
		return
	_press(OS.find_keycode_from_string(abm.get_slot_key(slot)))
	_press(KEY_8)
	farm.economy.set_resource("🍞", 500)
	farm.economy.set_resource("👥", 500)
	inst.checked_plots.clear()
	input.multi_select_mode = true
	var prices := {}
	var badge := _badge(shell, "F", "🍞")
	var before := int(farm.economy.get_resource("🍞"))
	_press(KEY_F, true)
	prices.explore = {"badge": badge, "spent": before - int(farm.economy.get_resource("🍞"))}

	var plots := 0
	for pos in farm.grid.get_plot_positions_for_biome(BIOME):
		input.toggle_check(pos)
		var plot = farm.grid.get_plot(pos)
		if plot.terminal and plot.terminal.can_measure():
			plots += 1
	badge = _badge(shell, "R", "👥")
	before = int(farm.economy.get_resource("👥"))
	_press(KEY_R)
	prices.strike = {"badge": badge, "spent": before - int(farm.economy.get_resource("👥")), "targets": plots}

	_press(KEY_0)
	farm.economy.set_resource("🔥", 1)
	badge = _badge(shell, "E", "🔥")
	var row = shell.action_bar_manager.get_action_row()
	var available := bool(row.action_buttons.E.available)
	var refusal := {}
	input.action_performed.connect(func(action: String, result: Dictionary):
		if action == "hadamard" and result.get("error") == "insufficient_resources":
			refusal.merge(result, true))
	_press(KEY_E, true)
	var held_after_refusal := int(farm.economy.get_resource("🔥"))
	farm.economy.set_resource("🔥", 500)
	_badge(shell, "E", "🔥")
	var funded := bool(row.action_buttons.E.available)
	_press(KEY_E, true)
	prices.druid = {"badge": badge, "spent": 500 - int(farm.economy.get_resource("🔥")),
		"available": available, "funded": funded, "held_after_refusal": held_after_refusal,
		"refusal": refusal}
	var forest = farm.grid.get_biome(BIOME)
	var qc = forest.quantum_computer
	qc.regime_override = "open"
	farm.economy.set_resource("🧺", 500)
	for register in range(qc.register_map.num_qubits):
		var pair: Dictionary = qc.get_emoji_pair_for_qubit(register)
		farm.economy.set_resource(str(pair.north), 5000)
		farm.economy.set_resource(str(pair.south), 5000)
	qc.project_qubit(0, 0)
	qc.project_qubit(1, 1)
	_press(KEY_4)
	prices.spark = _measure_spend(shell, farm.economy, "R", KEY_R)
	_press(KEY_6)
	_press(KEY_3)
	prices.drain = _measure_spend(shell, farm.economy, "Q", KEY_Q)
	print("MULTI_COST " + JSON.stringify(prices))
	quit(0)


func _measure_spend(shell, economy, key: String, keycode: int) -> Dictionary:
	var badges := _badges(shell, key)
	var wallet: Dictionary = economy.get_all_resources()
	_press(keycode, true)
	var spent := {}
	for emoji in wallet:
		var delta := int(wallet[emoji]) - int(economy.get_resource(emoji))
		if delta > 0:
			spent[emoji] = "−%d" % delta
	return {"badges": badges, "spent": spent}


func _badge(shell, key: String, resource: String) -> String:
	return str(_badges(shell, key).get(resource, ""))


func _badges(shell, key: String) -> Dictionary:
	shell.ui_context_controller.refresh()
	var row = shell.action_bar_manager.get_action_row()
	var costs := {}
	for entry in row.action_buttons[key].cost_container.get_children():
		if not entry.is_queued_for_deletion():
			costs[entry.get_child(1).emoji] = str(entry.get_child(0).text)
	return costs


func _press(keycode: int, shift: bool = false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.shift_pressed = shift
		event.pressed = pressed
		root.push_input(event, true)
