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
	# Forest H is Raptor, already a home word on U. Incorporation can
	# record the ritual, but must leave the sixth seat free.
	var home = farm.grid.get_biome(DEMOS).quantum_computer.register_map
	var original := _pairs(home)
	var first: Dictionary = forest_qc.register_map.axis(1)
	_check(original.size() == 5 and original[2] == _pair(first), "Raptor is already on U")
	_check(ProbeActions.word_known(farm, first.north, first.south), "Raptor is already in the vocabulary")
	var first_pair := _pair(first)
	shell.instrument_input.set_active_selection(1, FOREST)
	var refusal: Dictionary = shell.instrument_input._execute_incorporate_icon()
	_check(refusal.get("error") == "not_ripe", "untracked loop is refused")
	_check(_find_toast(shell, first) == null, "refusal does not post an incorporation toast")

	_seed_ripe(forest_qc.berry_register, 1)
	var learned: Dictionary = shell.instrument_input._execute_incorporate_icon()
	_check(learned.get("success", false) and not learned.seated_in_demos and not learned.learned_only
		and learned.demos_biome == DEMOS and _pairs(home) == original,
		"Raptor reuses its home route and leaves P free", str(learned))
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
	var second_pair := _pair(forest_qc.register_map.axis(0))
	_check(not _shows_word(field, second_pair), "second word starts outside the Demos field", second_pair)
	_seed_ripe(forest_qc.berry_register, 0)
	instrument.current_biome = FOREST
	var second: Dictionary = instrument.action_incorporate(0)
	_check(second.get("new_icon", false) and second.get("seated_in_demos", false),
		"engine seats another distinct forest word", str(second))
	await _frames(2)
	_check(biomes.get_active_biome() == DEMOS and field.rig_field_status().get("rendering") == DEMOS,
		"the already-open field stays in The Demos")
	_check(_shows_word(field, second_pair), "the already-open field shows the new word on its next update", second_pair)

	var full := original + [second_pair]
	_check(_pairs(home) == full and field.rig_field_status().get("registers") == 6,
		"the new word fills P and preserves the five authored words")

	# At capacity a fresh word and a previously taught word both stay
	# in the vocabulary without displacing any route or the player's word.
	for q in [2, 3]:
		var axis: Dictionary = forest_qc.register_map.axis(q)
		if q == 3:
			_check(farm.discover_icon(axis.north, axis.south), "teach a word before incorporating it")
		_seed_ripe(forest_qc.berry_register, q)
		instrument.current_biome = FOREST
		var result: Dictionary = instrument.action_incorporate(q)
		_check(result.success and result.new_icon == (q == 2) and result.already_known == (q == 3)
			and result.learned_only and not result.seated_in_demos and result.demos_biome == "",
			"full home learns without promising a seat", str(result))
		_check(ProbeActions.word_known(farm, axis.north, axis.south), "the learned word pays the vocabulary bonus")
		await _frames(2)
		_check(_pairs(home) == full and field.rig_field_status().get("registers") == 6
			and _shows_word(field, second_pair) and not _shows_word(field, _pair(axis)),
			"no overwrite in the register map or the open field")
	_finish("Incorporation and The Demos")


func _frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _pairs(registers) -> Array:
	var pairs := []
	for q in range(registers.num_qubits):
		pairs.append(_pair(registers.axis(q)))
	return pairs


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
