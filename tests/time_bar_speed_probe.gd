extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	var state = root.get_node("GameStateManager")
	state.pending_boot.requested = true
	state.pending_boot.slot = -1
	state.pending_boot.scenario_id = "demos_normal"

	var shell = app.get_player_shell()
	var frames_left := 3000
	while not (app.game_root and app.game_root._started and shell.instrument_input):
		if frames_left == 0:
			printerr("Time bar probe did not reach gameplay")
			quit(1)
			return
		frames_left -= 1
		await process_frame

	preload("res://tests/chart_opening.gd").charge(app.game_root.farm)
	var input = shell.instrument_input
	var row = shell.action_bar_manager.get_clock_row()
	var readout: Label = row.get_node("SpeedReadout")
	var biome_manager = root.get_node("ActiveBiomeManager")
	var initial_biome: String = biome_manager.get_active_biome()
	var samples := {"initial": readout.text}
	row.speed_step_requested.emit(1)
	row.speed_step_requested.emit(1)
	samples["two_steps"] = readout.text
	for _step in range(3):
		input.step_time_controls(1)
	samples["at_32"] = readout.text
	input.step_time_controls(1)
	samples["above_32"] = readout.text
	for _step in range(7):
		input.step_time_controls(-1)
	samples["frozen"] = readout.text

	row.pause_toggle_requested.emit()
	samples["paused"] = readout.text
	biome_manager.set_active_biome("Village")
	samples["switched_while_paused"] = readout.text
	row.pause_toggle_requested.emit()
	samples["village"] = readout.text
	biome_manager.set_active_biome(initial_biome)
	samples["back_to_initial"] = readout.text
	samples["readout_index"] = readout.get_index()
	samples["ignores_pointer"] = readout.mouse_filter == Control.MOUSE_FILTER_IGNORE
	print("TIME_BAR_SPEED " + JSON.stringify(samples))
	quit()
