extends SceneTree

## hat_reading_smoke.gd — the bottom strip's one glyph line, in a booted farm: one plot
## attended, one not, every hat worn in turn. Prints one HAT_READING row per state, read off
## the real ActionPreviewRow after the hat switch; tests/test_hat_readings.py reads them.

const ToolConfig := preload("res://Core/GameState/ToolConfig.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	if prefix.is_empty() or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(prefix):
		printerr("hat reading smoke requires an isolated user directory")
		quit(2)
		return
	root.size = Vector2i(1280, 720)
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
		printerr("hat reading smoke failed to boot")
		quit(2)
		return

	var farm = app.game_root.farm
	preload("res://tests/chart_opening.gd").charge(farm)
	var shell = app.get_player_shell()
	var input = shell.current_farm_ui.instrument_input
	var row = shell.action_bar_manager.get_action_row()
	farm.economy.set_resource("🍞", 9, "probe")
	root.get_node("ActiveBiomeManager").set_active_biome("StarterForest")
	await process_frame

	await _sample(input, row, farm, "nothing_focused")

	# Plot 0 attended, plot 1 not.
	input._select_frame_hat("captain")
	input._select_plot(0, "G")
	input.invoke_action("F")
	await process_frame
	await _sample(input, row, farm, "attended")
	input._select_frame_hat("captain")
	input._select_plot(1, "H")
	await process_frame
	await _sample(input, row, farm, "unattended")

	# Marks on both, for the hat that reads its marks.
	var y := int(farm.get_biome_row("StarterForest"))
	input.set_checked_plots([Vector2i(0, y), Vector2i(1, y)])
	await process_frame
	await _sample(input, row, farm, "marked")

	quit(0)


func _sample(input, row, farm, state: String) -> void:
	for hat in ToolConfig.FRAME_IDS:
		input._select_frame_hat(hat)
		await process_frame
		var slot: Control = row.get_node("HatReading")
		var line: Control = slot.get_node("Line")
		var chips_right := 0.0
		for k in row.action_buttons:
			chips_right = maxf(chips_right, row.action_buttons[k].container.get_global_rect().end.x)
		print("HAT_READING ", JSON.stringify({"state": state, "hat": hat,
			"reading": row.get_snapshot()["reading"],
			"attended": [input._is_attended(Vector2i(0, int(farm.get_biome_row("StarterForest")))),
				input._is_attended(Vector2i(1, int(farm.get_biome_row("StarterForest"))))],
			"slot_w": slot.size.x, "drawn_w": line.size.x * line.scale.x, "scale": line.scale.x,
			"row_right": row.get_global_rect().end.x, "chips_right": chips_right,
			"viewport_w": root.size.x}))
