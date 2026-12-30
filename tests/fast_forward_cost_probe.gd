extends SceneTree

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")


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
	preload("res://tests/chart_opening.gd").charge(farm)
	var shell = app.get_player_shell()
	var input = shell.current_farm_ui.instrument_input
	var instrument = InstrumentLocator.resolve_quantum_instrument(shell)
	var economy = farm.economy
	input._select_frame_hat("ace")
	root.get_node("ActiveBiomeManager").set_active_biome("StarterForest")
	await process_frame
	input._select_plot(0, "G")
	var play_key: String = ToolConfig.verb_key(ToolConfig.hat_for_action("play_forward"), "play_forward")
	var back_key: String = ToolConfig.verb_key(ToolConfig.hat_for_action("play_back"), "play_back")
	input.invoke_action(play_key) # The first press: a live, running world, so this is Fast-Fwd.

	var chip: Dictionary = shell.ui_context_controller._build_frame_actions("ace")["F"]
	var skips: Array = []
	var presses: Array = []
	instrument.action_performed.connect(func(action, result):
		if action == "time_skip":
			skips.append(result))
	input.action_performed.connect(func(action, result):
		if action == "fast_forward":
			presses.append(result))

	economy.set_resource("🍞", 3, "probe")
	input.invoke_action(play_key)
	var single := _sample(economy, skips, presses)

	var berry = farm.grid.get_biome("StarterForest").quantum_computer.berry_register
	berry.start_tracking(0)
	berry.set_ripe_threshold(0, 1e9)
	input.invoke_action(play_key)
	var tracked := _sample(economy, skips, presses)

	economy.set_resource("🍞", 0, "probe")
	input.invoke_action(play_key)
	var refused := _sample(economy, skips, presses)
	var toast = shell._topmost_toast()
	refused["route"] = toast.home_key if toast else ""

	# This is the direct instrument entry point used by the rig listener.
	instrument.time_skip(120)
	var direct := _sample(economy, skips, presses)
	# Play on a paused world: it plays on, free, and skips nothing.
	economy.set_resource("🍞", 3, "probe")
	shell._set_global_paused(true)
	var clock_before: float = farm.session_clock_s
	input.invoke_action(play_key)
	var resumed := _sample(economy, skips, presses)
	resumed["paused"] = shell.paused
	resumed["clock_moved"] = farm.session_clock_s - clock_before

	# Play in the past: the playhead goes forward; nothing is paid and the clock stands.
	farm.time_skip_phrames(600)
	skips.clear()
	input.invoke_action(back_key)
	farm.transport_seek(farm.session_clock_s * 0.5)
	var head_before: float = farm.time_history.playhead_s
	clock_before = farm.session_clock_s
	input.invoke_action(play_key)
	for _frame in range(3):
		await process_frame
	var past := _sample(economy, skips, presses)
	past["was_past"] = farm.is_past()
	past["head_moved"] = farm.time_history.playhead_s - head_before
	past["clock_moved"] = farm.session_clock_s - clock_before
	farm.transport_now()

	var restored_costs := await _restore_older_graph(farm)
	print("FAST_FORWARD_COST ", JSON.stringify({
		"chip": chip, "single": single, "tracked": tracked, "refused": refused, "direct": direct,
		"restored_costs": restored_costs, "resumed": resumed, "past": past,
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
