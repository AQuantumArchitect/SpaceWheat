extends "res://tests/smoke_test_base.gd"

## past_doors_probe.gd — the ways into and views of the past that are not the instrument
## input's verbs: the playthrough page, the Balance page, the banner's detail, the pause
## chip, a slot load's renderer hook, and the recorded face after a Cull.
##
##   godot --headless --script tests/past_doors_probe.gd
##
## tests/test_past_doors.py runs it.

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const ActFilamentScript = preload("res://UI/Widgets/ActFilament.gd")
const BRANCH := "village_path_commons"
const ROW_KEYS := [KEY_G, KEY_H, KEY_J, KEY_K, KEY_L, KEY_SEMICOLON]

var app
var gsm
var farm
var shell
var field


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _key(code: int) -> void:
	var press := InputEventKey.new()
	press.keycode = code
	press.physical_keycode = code
	press.pressed = true
	Input.parse_input_event(press)
	await _frames(2)
	var release := press.duplicate()
	release.pressed = false
	Input.parse_input_event(release)
	await _frames(4)


func _bind() -> void:
	farm = gsm.active_farm
	shell = app.get_player_shell()
	field = app.game_root.get_node_or_null("QuantumField3D")


func _veil_up() -> bool:
	var veil = shell.get_node_or_null("OverlayLayer/PastVeil")
	return veil != null and veil.visible


func _enter_past() -> void:
	farm.transport_back()
	farm.transport_hold()
	await _frames(3)


func _chip() -> Array:
	var box: Control = shell.action_bar_manager.clock_speed_row.buttons[1].get("container")
	var text := ""
	for label in box.find_children("*", "", true, false):
		if "text" in label:
			text += str(label.text)
	var tip := box.tooltip_text
	for child in box.find_children("*", "Control", true, false):
		if tip == "":
			tip = child.tooltip_text
	return [text, tip]


## "[key] Ace, [E]": the hat that carries `verb` and its key, from the table.
func _words(verb: String) -> String:
	var hat := ToolConfig.hat_for_action(verb)
	return "%s, [%s]" % [ToolConfig.get_frame_name_label(hat), ToolConfig.verb_key(hat, verb)]


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	if prefix == "" or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(prefix):
		printerr("PAST_DOORS_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	await process_frame
	gsm = root.get_node("GameStateManager")
	await app.start_game({"slot": -1, "scenario_id": "demos_normal", "headless": false})
	_bind()
	await _frames(30)
	var here: String = farm.world_tree.root_name()
	farm.instrument.action_attend(here, Vector2i(0, int(farm.get_biome_row(here))))
	shell._set_global_paused(false)
	var deadline := Time.get_ticks_msec() + 60000
	while farm.session_clock_s < 1.0 and Time.get_ticks_msec() < deadline:
		await process_frame

	await _check_chip()
	await _check_banner()
	await _check_playthrough_page()
	await _check_balance_page()
	await _check_cull_face()
	await _check_slot_load()   # last: a headless restart mounts no renderer
	_finish("Past doors probe")


func _check_chip() -> void:
	var live := _chip()
	_check(live[0].contains("⏸") and live[1].contains(_words("pause")), "live, the chip freezes time", str(live))
	shell._set_global_paused(true)
	await _frames(3)
	var held := _chip()
	_check(held[0].contains("▶") and held[1].contains(_words("play_forward")), "paused, the chip lets it run", str(held))
	shell._set_global_paused(false)
	farm.transport_seek(farm.session_clock_s * 0.2)   # far enough back to play without reaching now
	await _frames(3)
	var past := _chip()
	_check(past[0].contains("▶") and past[1].contains("Play the playhead") and past[1].contains(_words("pause")),
			"in the past, held, the chip plays the playhead", str(past))
	shell.toggle_paused()
	await _frames(1)
	var playing := _chip()
	_check(farm.time_history.rate > 0.0 and playing[0].contains("⏸") and playing[1].contains("Hold the playhead"),
			"pressed, the playhead plays and the chip holds it", str(playing))
	farm.transport_back()
	await _frames(1)
	shell.toggle_paused()
	await _frames(1)
	_check(farm.time_history.rate == 0.0 and _chip() == past, "pressed again it holds", str(_chip()))
	_check(not shell.paused, "none of it wrote the player's pause")
	farm.transport_now()
	await _frames(3)
	_check(_chip() == live, "back at now the chip is the live one", str(_chip()))


func _check_banner() -> void:
	var banner = shell.get_node_or_null("OverlayLayer/ActFilament")
	_check(banner != null, "the banner is up")
	if banner == null:
		return
	banner.force_refresh()
	_check(banner.has_more() and banner._more_label.visible, "live, the banner offers more")
	await _enter_past()
	banner.force_refresh()
	_check(not banner.has_more() and not banner._more_label.is_visible_in_tree(),
			"in the past it offers no more")
	shell.toggle_objective_more()
	await _frames(2)
	_check(not banner.is_expanded() and not shell.paused, "and a tap on it writes no pause")
	farm.transport_now()
	await _frames(3)
	banner.force_refresh()
	_check(banner.has_more() and banner._more_label.visible, "back at now it offers more again")


func _ledger() -> String:
	var qm = shell.quest_manager
	var statuses := []
	for id in qm.active_quests.keys():
		statuses.append([id, qm.active_quests[id].get("status", "")])
	return var_to_str([statuses, qm.story_offers.keys(), farm.economy.emoji_credits,
			farm.story_flags_fired.keys(), farm.story_log.size()])


func _check_playthrough_page() -> void:
	var qm = shell.quest_manager
	# A branch beat is the one story offer that waits for Accept.
	qm.offer_story_quest(qm._story_flag_by_id(BRANCH).get("arc_quest", {}).duplicate(true), BRANCH)
	_check(_offered(), "a branch offer stands", _ledger())
	await _key(KEY_PERIOD)
	var row := _offer_row(shell.overlay_manager.get_overlay("controls"))
	_check(row >= 0 and row < ROW_KEYS.size(), "the offer is a row on the page", str(row))
	await _key(KEY_ESCAPE)
	await _enter_past()
	var before := _ledger()
	await _key(KEY_PERIOD)   # one step from the farm is the Arc
	var page = shell.overlay_manager.get_overlay("controls")
	_check(shell.overlay_stack.get_top() == page and _veil_up(), "the playthrough page opens veiled")
	for code in [ROW_KEYS[row], KEY_R, KEY_Q]:
		await _key(code)
	shell._route_action_key("R")
	_check(_ledger() == before, "no claim, accept or dismiss in the past")
	await _key(KEY_COMMA)
	_check(shell.overlay_stack.is_empty() and farm.is_past(), "a step back to the farm closes it")
	farm.transport_now()
	await _frames(3)
	await _key(KEY_PERIOD)
	for code in [ROW_KEYS[row], KEY_R]:
		await _key(code)
	_check(not _offered() and qm.active_quests.values().any(
			func(q): return q.get("source_flag", "") == BRANCH), "the same keys accept the offer at now", _ledger())
	await _key(KEY_ESCAPE)


func _offered() -> bool:
	return shell.quest_manager.story_offers.values().any(func(q): return q.get("source_flag", "") == BRANCH)


func _offer_row(page) -> int:
	var rows: Array = page._arc_charges()
	for i in range(rows.size()):
		if str(rows[i].get("q", {}).get("source_flag", "")) == BRANCH:
			return i
	return -1


func _past_lines() -> int:
	var n := 0
	for e in shell.hint_ledger:
		if "the past is held" in str(e.text):
			n += 1
	return n


func _check_balance_page() -> void:
	await _enter_past()
	await _key(KEY_Z)
	await _key(KEY_I)
	var menu = shell.overlay_manager.get_overlay("escape_menu")
	_check(shell.overlay_stack.get_top() == menu and menu._current_tab == menu.Tab.BALANCE and not _veil_up(),
			"the Balance page opens unveiled in the past")
	menu._ensure_balance_settings_loaded()
	var idx := -1
	for i in range(menu._balance_settings.size()):
		if not (menu._balance_settings[i].get("value_path", []) as Array).is_empty():
			idx = i
			break
	_check(idx >= 0, "it has an economy row")
	menu._balance_setting_idx = idx
	var setting: Dictionary = menu._balance_settings[idx]
	var tuning := func() -> String:
		return var_to_str([BalanceService.get_snapshot(farm), menu._balance_setting_value(setting)])
	var before: String = tuning.call()
	for code in [KEY_Q, KEY_R, KEY_E]:
		shell.hint_ledger.clear()
		await _key(code)
		_check(tuning.call() == before and _past_lines() == 1,
				"%s writes no tuning in the past and says why" % OS.get_keycode_string(code), str(_past_lines()))
	farm.transport_now()
	await _frames(3)
	await _key(KEY_R)
	_check(tuning.call() != before, "the same key tunes at now")
	await _key(KEY_Q)
	await _key(KEY_ESCAPE)


## The shell outlives the game: a slot load must leave no hook into the freed renderer, and
## a pause or a visit to the past after it must raise no error (the test reads the log).
func _check_slot_load() -> void:
	shell._set_global_paused(true)
	await _frames(3)
	_check(field._time_scale == 0.0, "the renderer holds with the pause", str(field._time_scale))
	shell._set_global_paused(false)
	await _frames(3)
	_check(field._time_scale == 1.0, "and runs with it", str(field._time_scale))
	var hooks: int = shell.paused_changed.get_connections().size()
	for i in range(2):
		_check(gsm.save_load.save_game(0), "saved")
		_check(await gsm.save_load.load_and_apply(0), "loaded")
		await _frames(10)
		_bind()
		var dead: Array = shell.paused_changed.get_connections().filter(
				func(c): return not (c.callable as Callable).is_valid())
		_check(dead.is_empty(), "no dead hook on the shell", str(dead))
		shell._set_global_paused(true)
		await _enter_past()
		farm.transport_now()
		shell._set_global_paused(false)
		await _frames(3)
	_check(shell.paused_changed.get_connections().size() <= hooks, "a load adds no hook to the shell",
			"%d -> %d" % [hooks, shell.paused_changed.get_connections().size()])


## Attend every plot of a graph that holds a generated inside, strike its last register,
## cull the inside, then look back: every recorded row is painted as it was.
func _check_cull_face() -> void:
	_check(await gsm.save_load.load_and_apply_path("res://tests/fixtures/v12_tree_c.tres"), "the tree fixture loads")
	await _frames(5)
	_bind()
	for e in ["📜", "🧺", "👥", "🍞", "🌱", "💰", "🌾", "🐇", "🦅", "⚙", "🔥", "💧", "🍼"]:
		farm.economy.add_resource(e, 900, "probe")
	var tree = farm.world_tree
	var graph := "StarterForest"
	var forest = tree.node_for_biome(graph)
	var inside := ""
	for id in tree.charted_generated_ids():
		if tree.parent(id) == forest:
			inside = id
	_check(inside != "", "the fixture holds a generated inside in the Forest")
	if inside == "":
		return
	farm.stand_in(forest)
	var row := int(farm.get_biome_row(graph))
	var register_map = farm.grid.get_biome(graph).quantum_computer.register_map
	var n: int = register_map.num_qubits
	for c in range(n):
		farm.instrument.action_attend(graph, Vector2i(c, row))
	shell._set_global_paused(false)
	await _frames(90)
	var frame: Dictionary = farm.time_history.frames.get(graph, []).back()
	var recorded := {}
	for key in frame.rows:
		recorded[str(frame.rows[key].north) + str(frame.rows[key].south)] = frame.rows[key]
	_check(recorded.size() == n, "every register was recorded", str(recorded.keys()))
	farm.instrument.action_measure(Vector2i(n - 1, row))
	var culled: int = tree.register_of(inside)
	var axis = register_map.axis(culled)
	for k in EconomyConstants.get_icon_removal_cost(str(axis.north), str(axis.south)):
		farm.economy.add_resource(str(k), 900, "probe")
	_check(culled < n - 2, "two columns stand right of the culled one", "%d of %d" % [culled, n])
	var at_a := Vector2i(n - 2, row)
	var at_b := Vector2i(n - 1, row)
	farm.grid.get_plot(at_a).add_entanglement(farm.grid.get_plot(at_b).plot_id, 0.5)
	farm.grid.get_plot(at_b).add_entanglement(farm.grid.get_plot(at_a).plot_id, 0.5)
	farm.instrument.set_last_selected_position(at_a)
	farm.instrument.checked_plots = [at_b] as Array[Vector2i]
	farm.revealed_plots.erase(at_a)
	farm.reveal_plot(at_b)
	var cull: Dictionary = farm.instrument.action_cull(graph, Vector2i(culled, row))
	var left := Vector2i(1, 0)
	_check(farm.grid.get_plot(at_a - left).entangled_plots.has(farm.grid.get_plot(at_b - left).plot_id)
			and not farm.grid.get_plot(at_b).entangled_plots.has(farm.grid.get_plot(at_a).plot_id),
			"an entanglement record moves with its columns")
	_check(farm.instrument.last_selected_position == at_a - left
			and farm.instrument.checked_plots == ([at_b - left] as Array[Vector2i]),
			"the cursor and the check move with their registers",
			"%s %s" % [str(farm.instrument.last_selected_position), str(farm.instrument.checked_plots)])
	_check(farm.is_plot_revealed(at_b - left), "and so does the fog")
	_check(bool(cull.get("success", false)) and farm.grid.get_biome(graph).quantum_computer.register_map.num_qubits == n - 1,
			"the inside is culled", str(cull))
	await _frames(60)
	farm.transport_seek(float(frame.t))
	await _frames(3)
	var painted := {}
	for entry in field.past_face():
		if not (entry.row as Dictionary).is_empty():
			painted[str(entry.row.north) + str(entry.row.south)] = entry
	_check(painted.size() == recorded.size(), "every recorded row is painted after the cull",
			"%s of %s" % [str(painted.keys()), str(recorded.keys())])
	var live := {}
	var now_map = farm.grid.get_biome(graph).quantum_computer.register_map
	for r in range(now_map.num_qubits):
		var a = now_map.axis(r)
		live[r] = str(a.north) + str(a.south)
	var misplaced: PackedStringArray = []
	for word in painted:
		var entry: Dictionary = painted[word]
		var plot: Vector2i = entry.grid_pos
		var holds: bool = plot.x >= 0 and str(live.get(int(PlotRegisterResolver.resolve(farm, plot).register_id), "")) == word
		if entry.row != recorded.get(word, {}) or (live.values().has(word) and not holds):
			misplaced.append(word)
	_check(misplaced.is_empty(), "a row sits on the plot that holds its register now", str(misplaced))
	farm.transport_now()
	await _frames(3)
	_check_one_node_a_register(graph)


## A Cull packs the register list and the plots with it: every register is on one node, the node
## on the column of its register, and every probe stands on its register's plot.
func _check_one_node_a_register(graph: String) -> void:
	var by_reg := {}
	for b in field._bubbles:
		by_reg.get_or_add(b.reg, []).append(b.grid_pos)
	var doubled: Array = by_reg.keys().filter(func(reg): return by_reg[reg].size() != 1)
	var n: int = farm.grid.get_biome(graph).quantum_computer.register_map.num_qubits
	_check(doubled.is_empty() and by_reg.size() == n, "one register, one node after the cull",
			str(by_reg))
	var astray: Array = []
	for terminal in farm.terminal_pool.get_bound_terminals():
		if terminal.bound_biome_name == graph and terminal.grid_position.x != terminal.bound_register_id:
			astray.append([terminal.bound_register_id, terminal.grid_position])
	_check(astray.is_empty(), "every probe stands on its register's plot", str(astray))
