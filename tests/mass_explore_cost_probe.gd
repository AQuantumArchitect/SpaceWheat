extends SceneTree
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")

const BIOME := "StarterForest"
const BREAD := "🍞"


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
	for _frame in range(3000):
		if app.game_root and app.game_root._started and app.game_root.farm:
			break
		await process_frame
	var shell = app.get_player_shell()
	var input = get_first_node_in_group("quantum_instrument_input")
	if not app.game_root or not app.game_root.farm or not shell or not input:
		printerr("Explore probe could not start the game")
		quit(1)
		return

	var farm = app.game_root.farm
	var controller = shell.ui_context_controller
	var explore_result := {}
	input._instrument.action_performed.connect(func(action: String, result: Dictionary):
		if action == "explore":
			explore_result.clear()
			explore_result.merge(result)
	)
	root.get_node("ActiveBiomeManager").set_active_biome(BIOME)
	ToolConfig.select_frame(ToolConfig.FRAME_ACE)
	ToolConfig.set_frame_mode(ToolConfig.FRAME_ACE, 0)
	farm.economy.set_resource(BREAD, 100, "explore cost probe")
	var positions: Array = farm.grid.get_plot_positions_for_biome(BIOME)
	positions.sort_custom(func(a, b): return a.x < b.x)

	var pos: Vector2i = positions[0]
	input._set_selection_for_grid_pos(pos)
	var before := _bread(farm)
	var single_chip := _f_chip(controller)
	input._dispatch_action_key("F")
	_trace("single", {
		"chip": single_chip, "spent": before - _bread(farm),
		"revealed": farm.is_plot_revealed(pos),
	})

	var targets := positions.slice(1, 4)
	var chips: Array = []
	for target in targets:
		input._set_selection_for_grid_pos(target)
		chips.append(_f_chip(controller))
	input._instrument.checked_plots.assign(targets)
	before = _bread(farm)
	input._dispatch_action_key("F", true)
	_trace("mass", {
		"chips": chips, "spent": before - _bread(farm),
		"revealed": targets.filter(func(p): return farm.is_plot_revealed(p)).size(),
	})

	# A lit terminal can be held in fog after load. Shift+F re-seats it for free.
	input._set_selection_for_grid_pos(pos)
	input._instrument.checked_plots.assign([pos])
	farm.unreveal_plot(pos)
	before = _bread(farm)
	var fog_chip := _f_chip(controller)
	var quote := ActionCostRuntime.get_target_action_cost(farm, "explore", input.build_chip_context().cost_target)
	input._dispatch_action_key("F", true)
	_trace("heal", {
		"chip": fog_chip, "explore_quote": quote, "spent": before - _bread(farm),
		"healed": explore_result.get("healed", false),
		"revealed": farm.is_plot_revealed(pos),
	})

	# Plain F resolves to Attend on a dark held register and also spends nothing.
	farm.terminal_pool.get_terminal_for_register(pos.x, BIOME).darken()
	farm.unreveal_plot(pos)
	var attend_chip := _f_chip(controller)
	before = _bread(farm)
	input._dispatch_action_key("F")
	_trace("attend", {
		"chip": attend_chip, "spent": before - _bread(farm),
		"relit": explore_result.get("relit", false),
		"revealed": farm.is_plot_revealed(pos),
	})
	quit()


func _bread(farm) -> int:
	return int(farm.economy.get_resource(BREAD))


func _f_chip(controller) -> Dictionary:
	var chip: Dictionary = controller._build_frame_actions(ToolConfig.FRAME_ACE)["F"]
	return {"action": chip.action, "cost": chip.cost, "shift_action": chip.shift_action}


func _trace(phase: String, row: Dictionary) -> void:
	print("EXPLORE_TRACE ", JSON.stringify({"phase": phase, "row": row}))
