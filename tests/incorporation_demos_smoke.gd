extends "res://tests/smoke_test_base.gd"

## Seed only loop ripeness, then exercise the real incorporation, toast and field.

const FOREST := "StarterForest"
const DEMOS := "TheDemos"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var user_dir_prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if user_dir_prefix.is_empty() or not user_dir.begins_with(user_dir_prefix + "/"):
		_fail("run this probe with an isolated user:// directory")
		_finish("Incorporation and The Demos")
		return

	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	await process_frame
	# Mount the game's actual UI and renderer on Godot's headless display driver.
	await app.start_game({"slot": -1, "scenario_id": "demos_normal", "headless": false})
	if app.game_root == null or not app.game_root._started or app.game_root.farm == null:
		_fail("boot produced a live farm")
		_finish("Incorporation and The Demos")
		return

	var farm = app.game_root.farm
	var shell = app.get_player_shell()
	var instrument = InstrumentLocator.resolve_quantum_instrument(shell)
	var field: QuantumField3D = app.game_root.get_node_or_null("QuantumField3D")
	if field == null:
		_fail("boot mounted the 3D field")
		_finish("Incorporation and The Demos")
		return
	var biomes = root.get_node("ActiveBiomeManager")
	var forest_qc = farm.grid.get_biome(FOREST).quantum_computer
	await _frames(4)

	biomes.set_active_biome(FOREST)
	await _frames(2)
	var first: Dictionary = forest_qc.register_map.axis(0)
	var first_pair := _pair(first)
	shell.instrument_input.set_active_selection(0, FOREST)
	var refusal: Dictionary = shell.instrument_input._execute_incorporate_icon()
	_check(refusal.get("error") == "not_ripe", "untracked loop is refused")
	_check(_find_toast(shell, first) == null, "refusal does not post an incorporation toast")

	_seed_ripe(forest_qc.berry_register, 0)
	var learned: Dictionary = shell.instrument_input._execute_incorporate_icon()
	_check(learned.get("new_icon", false) and learned.get("seated_in_demos", false),
		"Icon action seats the first new forest word", str(learned))
	await _frames(3)
	var toast := _find_toast(shell, first)
	_check(toast != null, "successful incorporation posts a toast naming the word", first_pair)
	if toast != null:
		_check(toast.home_key == "biome:" + DEMOS, "toast carries the Demos biome route")
		_check(toast._ladder.next_action() == "home", "first tap is the ClickLadder HOME rung")
		_check(toast._label.get_parsed_text().contains("The Demos"), "toast names The Demos")
		_check(biomes.get_active_biome() == FOREST, "receipt waits for the player's tap")
		var body := toast.get_global_rect().position + Vector2(12, 12)
		for pressed in [true, false]:
			var tap := InputEventMouseButton.new()
			tap.button_index = MOUSE_BUTTON_LEFT
			tap.pressed = pressed
			tap.position = body
			tap.global_position = body
			root.push_input(tap, true)
	await _frames(2)
	_check(biomes.get_active_biome() == DEMOS and field.rig_field_status().get("rendering") == DEMOS,
		"toast tap opens the actual Demos field", str(field.rig_field_status()))
	_check(instrument.current_biome == DEMOS, "toast tap moves the instrument focus to The Demos")
	_check(_shows_word(field, first_pair), "the Demos field shows the first word", first_pair)

	# Independently exercise a composition change while the Demos is already drawn.
	# Keep the field in its current country while the engine acts on a forest register.
	if biomes.get_active_biome() != DEMOS:
		biomes.set_active_biome(DEMOS)
		await _frames(2)
	var second_pair := _pair(forest_qc.register_map.axis(1))
	_check(not _shows_word(field, second_pair), "second word starts outside the Demos field", second_pair)
	_seed_ripe(forest_qc.berry_register, 1)
	instrument.current_biome = FOREST
	var second: Dictionary = instrument.action_incorporate(1)
	_check(second.get("new_icon", false) and second.get("seated_in_demos", false),
		"engine seats another distinct forest word", str(second))
	await _frames(2)
	_check(biomes.get_active_biome() == DEMOS and field.rig_field_status().get("rendering") == DEMOS,
		"the already-open field stays in The Demos")
	_check(_shows_word(field, second_pair), "the already-open field shows the new word on its next update", second_pair)

	# Use a four-register home to exercise replacement without extra evolution.
	var config: Dictionary = farm.economy.get_economy_overrides().duplicate(true)
	config["economy_variables"]["max_biome_qubits"] = 4
	farm.economy.apply_economy_overrides(config)
	var filler: Dictionary = forest_qc.register_map.axis(2)
	var fill: Dictionary = instrument.seat_icon_in_demos(filler["north"], filler["south"])
	await _frames(2)
	_check(fill.get("success", false) and field.rig_field_status().get("registers") == 4,
		"the Demos field shows all four seats at capacity")
	var taught: Dictionary = forest_qc.register_map.axis(3)
	_check(farm.discover_icon(taught["north"], taught["south"]) and not _shows_word(field, _pair(taught)),
		"the taught word is in the signature before it has a seat")
	_seed_ripe(forest_qc.berry_register, 3)
	instrument.current_biome = FOREST
	var relearned: Dictionary = instrument.action_incorporate(3)
	_check(relearned.get("already_known", false) and relearned.get("seated_in_demos", false),
		"incorporating a taught word gives it a seat", str(relearned))
	await _frames(2)
	_check(field.rig_field_status().get("registers") == 4 and _shows_word(field, _pair(taught))
		and not _shows_word(field, _pair(filler)), "the open field updates the replaced seat at capacity")
	_finish("Incorporation and The Demos")


func _frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _pair(axis: Dictionary) -> String:
	return str(axis["north"]) + str(axis["south"])


func _seed_ripe(berry: BerryPhaseRegister, register_id: int) -> void:
	berry.restore_tracked([{"qid": register_id, "accumulated": TAU}])


func _find_toast(shell, axis: Dictionary) -> HintToast:
	var stack: Node = shell.find_child("HintToastStack", true, false)
	if stack == null:
		return null
	for toast in stack.get_children():
		if toast is HintToast and toast._raw_bbcode.contains(str(axis["north"])) \
				and toast._raw_bbcode.contains(str(axis["south"])):
			return toast
	return null


func _shows_word(field: QuantumField3D, pair: String) -> bool:
	for bubble in field.rig_bubble_state():
		if bubble["biome"] == DEMOS and bubble["axis"] == pair and bubble["visible"]:
			return true
	return false
