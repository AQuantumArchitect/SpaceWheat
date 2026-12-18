extends SceneTree


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	if prefix.is_empty() or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(prefix):
		printerr("Fast-forward probe requires an isolated user directory")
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
	if not app.game_root or not app.game_root._started:
		printerr("Fast-forward probe failed to boot")
		quit(2)
		return

	var farm = app.game_root.farm
	var shell = app.get_player_shell()
	var input = shell.current_farm_ui.instrument_input
	var instrument = InstrumentLocator.resolve_quantum_instrument(shell)
	var economy = farm.economy
	input._select_frame_hat("ace")
	root.get_node("ActiveBiomeManager").set_active_biome("StarterForest")
	await process_frame
	input._select_plot(0, "G")
	var skips: Array = []
	var presses: Array = []
	instrument.action_performed.connect(func(action, result):
		if action == "time_skip":
			skips.append(result))
	input.action_performed.connect(func(action, result):
		if action == "fast_forward":
			presses.append(result))

	economy.set_resource("🍞", 3, "probe")
	input.invoke_action("E")
	var free_chip: Dictionary = shell.ui_context_controller._build_frame_actions("ace")["F"]
	var free: bool = not input.forward_will_skip()
	input.invoke_action("F")
	var resumed := _sample(economy, skips, presses)
	resumed["free"] = free
	resumed["chip"] = free_chip
	resumed["paused"] = shell.paused
	var chip: Dictionary = shell.ui_context_controller._build_frame_actions("ace")["F"]
	var paid: bool = input.forward_will_skip()
	input.invoke_action("F")
	var single := _sample(economy, skips, presses)

	var berry = farm.grid.get_biome("StarterForest").quantum_computer.berry_register
	berry.start_tracking(0)
	berry.set_ripe_threshold(0, 1e9)
	input.invoke_action("F")
	var tracked := _sample(economy, skips, presses)

	economy.set_resource("🍞", 0, "probe")
	input.invoke_action("E")
	input.invoke_action("F")
	var empty_resume := _sample(economy, skips, presses)
	empty_resume["paused"] = shell.paused
	input.invoke_action("F")
	var refused := _sample(economy, skips, presses)
	var toast = shell._topmost_toast()
	refused["route"] = toast.home_key if toast else ""

	# This is the direct instrument entry point used by the rig listener.
	instrument.time_skip(120)
	var direct := _sample(economy, skips, presses)
	var restored_costs := await _restore_older_graph(farm)
	print("FAST_FORWARD_COST ", JSON.stringify({
		"resumed": resumed, "paid": paid, "chip": chip, "single": single, "tracked": tracked, "refused": refused, "direct": direct,
		"restored_costs": restored_costs, "empty_resume": empty_resume,
	}))
	quit()


func _restore_older_graph(farm) -> Dictionary:
	var serializer := GameStateSerializer.new()
	var state := serializer.capture_state_from_farm(farm, null, "demos_normal")
	var older_graph: Array[String] = []
	for line in state.farm_variable_graph_jsonl:
		var row = JSON.parse_string(line)
		if row is Dictionary and str(row.get("path", "")).begins_with("action_costs.fast_forward."):
			continue
		older_graph.append(line)
	older_graph.append('{"op":"set","path":"action_costs.attend.🍞","value":2}')
	state.farm_variable_graph_jsonl = older_graph
	var older_config: Dictionary = farm.economy.get_economy_overrides().duplicate(true)
	older_config["action_costs"].erase("fast_forward")
	farm.economy.apply_economy_overrides(older_config)
	await serializer.apply_state_to_farm(state, farm)
	return {
		"fast_forward": ActionCostRuntime.get_action_cost(farm, "fast_forward"),
		"attend": ActionCostRuntime.get_action_cost(farm, "attend"),
	}


func _sample(economy, skips: Array, presses: Array) -> Dictionary:
	var result := {
		"bread": economy.get_resource("🍞"),
		"chunks": skips.size(),
		"presses": presses.duplicate(),
	}
	skips.clear()
	presses.clear()
	return result
