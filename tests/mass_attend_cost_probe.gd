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
		printerr("Attend probe could not start the game")
		quit(1)
		return

	var farm = app.game_root.farm
	preload("res://tests/chart_opening.gd").charge(farm)
	var controller = shell.ui_context_controller
	var attend_result := {}
	input._instrument.action_performed.connect(func(action: String, result: Dictionary):
		if action == "attend":
			attend_result.clear()
			attend_result.merge(result)
	)
	root.get_node("ActiveBiomeManager").set_active_biome(BIOME)
	ToolConfig.select_frame(ToolConfig.FRAME_CAPTAIN)
	ToolConfig.set_frame_mode(ToolConfig.FRAME_CAPTAIN, 0)
	farm.economy.set_resource(BREAD, 100, "attend cost probe")
	var positions: Array = farm.grid.get_plot_positions_for_biome(BIOME)
	positions.sort_custom(func(a, b): return a.x < b.x)

	var pos: Vector2i = positions[0]
	input._set_selection_for_grid_pos(pos)
	var before := _bread(farm)
	var single_chip := _f_chip(controller)
	input._dispatch_action_key(ToolConfig.verb_key(ToolConfig.FRAME_CAPTAIN, "attend"))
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
	var mass := _mass_press(farm, controller, input, "attend", BREAD)
	mass.chips = chips
	mass.revealed = targets.filter(func(p): return farm.is_plot_revealed(p)).size()
	_trace("mass", mass)

	# An attended terminal can be held in fog after load. Shift+F re-seats it for free.
	input._set_selection_for_grid_pos(pos)
	input._instrument.checked_plots.assign([pos])
	farm.unreveal_plot(pos)
	var fog_chip := _f_chip(controller)
	var quote := ActionCostRuntime.get_target_action_cost(farm, "attend", input.build_chip_context().cost_target)
	var heal := _mass_press(farm, controller, input, "attend", BREAD)
	_trace("heal", {
		"chip": fog_chip, "attend_quote": quote, "spent": heal.spent, "mass_cost": heal.cost,
		"healed": attend_result.get("healed", false),
		"revealed": farm.is_plot_revealed(pos),
	})

	# Put the cursor on the exception. Three other plots can strike and gather.
	farm.economy.set_resource("👥", 30, "strike probe")
	farm.economy.set_resource("🧺", 30, "gather probe")
	var dark: Vector2i = positions[4]
	input._set_selection_for_grid_pos(dark)
	input.set_checked_plots([dark] + targets)
	var strike := _mass_press(farm, controller, input, "measure", "👥")
	strike.dark = farm.grid.get_plot(dark).terminal == null
	strike.banked = targets.filter(func(p): return farm.grid.get_plot(p).terminal.has_banked()).size()
	_trace("strike", strike)

	input._set_selection_for_grid_pos(pos)
	input.set_checked_plots([pos] + targets)
	var empty_bank: bool = not farm.grid.get_plot(pos).terminal.has_banked()
	var gather := _mass_press(farm, controller, input, "pop", "🧺")
	gather.empty_bank = empty_bank
	gather.released = positions.slice(0, 4).filter(func(p): return farm.grid.get_plot(p).terminal == null).size()
	_trace("gather", gather)

	# No marks. Shift+F must find the actual unattended registers of this biome.
	input.clear_all_checks()
	var fallback := _mass_press(farm, controller, input, "attend", BREAD)
	fallback.attended = positions.filter(func(p): return farm.grid.get_plot(p).terminal != null).size()
	_trace("fallback", fallback)
	_trace("unmarked", _mass_press(farm, controller, input, "measure", "👥"))
	input.set_checked_plots(positions.slice(0, 5))
	farm.economy.set_resource("👥", 4, "below the batch price but above rescue stock")
	var walk := Guide._mass({"type": "gate_sequence_contains", "gate": "batch_strike"},
		{}, "batch_strike", "strike", "strike")
	farm.economy.set_resource("👥", 5, "exact batch price")
	# A plain key under latched MULTI fires what the bar promises.
	input.set_multi_select_mode(true)
	var full := _mass_press(farm, controller, input, "measure", "👥", false)
	input.set_multi_select_mode(false)
	full.guide = walk.get("text", "")
	full.walk = walk.get("why", "")
	_trace("full", full)

	input.set_checked_plots(targets)
	for balance in [3, 1]:
		farm.economy.set_resource("🔥", balance, "Superpose probe")
		_trace("druid_%d" % balance, _mass_press(farm, controller, input, "hadamard", "🔥"))
	farm.economy.set_resource("🏜", 3, "spin probe")
	farm.economy.set_resource("⛰", 3, "spin probe")
	_trace("spin_down", _mass_press(farm, controller, input, "rotate_down", "🏜"))
	_trace("spin_up", _mass_press(farm, controller, input, "rotate_up", "⛰"))

	quit()


## Press a mass verb the way a player does: wear the hat the table says carries it, then
## press the key the table puts it on (Shift, or the plain key under a latched MULTI bar).
func _mass_press(farm, controller, input, verb: String, currency: String, shift := true) -> Dictionary:
	var hat := ToolConfig.hat_for_action(verb)
	if ToolConfig.get_current_frame() != hat:
		input._select_frame_hat(hat)
		ToolConfig.set_frame_mode(hat, 0)
	var key := ToolConfig.verb_key(hat, verb, ToolConfig.CHORD_SHIFT)
	controller._multi_live = true
	controller._chord_live = ToolConfig.CHORD_SHIFT
	var chip: Dictionary = controller._build_frame_actions(hat)[key]
	var balance: int = farm.economy.get_resource(currency)
	input._dispatch_action_key(key, shift)
	controller._multi_live = false
	controller._chord_live = ToolConfig.CHORD_PLAIN
	return {"hat": hat, "key": key, "action": chip.action, "cost": chip.cost, "available": chip.available,
		"spent": balance - farm.economy.get_resource(currency)}


func _bread(farm) -> int:
	return int(farm.economy.get_resource(BREAD))


func _f_chip(controller) -> Dictionary:
	var chip: Dictionary = controller._build_frame_actions(ToolConfig.FRAME_CAPTAIN)[ToolConfig.verb_key(ToolConfig.FRAME_CAPTAIN, "attend")]
	return {"action": chip.action, "cost": chip.cost}


func _trace(phase: String, row: Dictionary) -> void:
	print("ATTEND_TRACE ", JSON.stringify({"phase": phase, "row": row}))
