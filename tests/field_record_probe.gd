extends "res://tests/smoke_test_base.gd"

## field_record_probe.gd — the renderer is what records (stage 3, step 3).
##
## Boots the real UI and renderer on the headless display driver (the rig's headless lane mounts
## no renderer, so it records nothing) and checks farm.time_history: the drawn graph gets one
## row per attended register, a skip leaves dark, another graph keeps the first one's frames,
## and a strike is marked on the drawn graph.
##
##   godot --headless --script tests/field_record_probe.gd
##
## tests/test_field_history.py runs it.

var farm
var field


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


## Wait until the drawn graph is `name` and its record has moved past `after`.
func _recorded(graph_name: String, after: float) -> Array:
	for _i in range(600):
		await process_frame
		var list: Array = farm.time_history.frames.get(graph_name, [])
		if farm.time_history.drawn_graph == graph_name and not list.is_empty() and float(list.back().t) > after:
			return list
	return []


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix == "" or not user_dir.begins_with(prefix):
		printerr("FIELD_RECORD_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	await process_frame
	await app.start_game({"slot": -1, "scenario_id": "demos_normal", "headless": false})
	field = app.game_root.get_node_or_null("QuantumField3D") if app.game_root != null else null
	if field == null or app.game_root.farm == null:
		_check(false, "the renderer mounted")
		_finish("Field record probe")
		return
	farm = app.game_root.farm
	var shell = app.get_player_shell()
	var biomes = root.get_node("ActiveBiomeManager")
	var inst = farm.instrument
	var root_name: String = farm.world_tree.root_name()
	preload("res://tests/chart_opening.gd").charge(farm)
	farm.economy.add_resource("👥", 10, "probe")
	await _frames(5)
	biomes.set_active_biome(root_name)

	# A plot of the root nobody holds yet.
	var reg := -1
	for r in range(farm.grid.get_biome(root_name).quantum_computer.register_map.num_qubits):
		if farm.terminal_pool.get_terminal_for_register(r, root_name) == null:
			reg = r
			break
	var pos := Vector2i(reg, int(farm.get_biome_row(root_name)))
	var att: Dictionary = inst.action_attend(root_name, pos)
	_check(bool(att.get("success", false)), "a plot is attended", str(att))
	var held: Array = []
	for r in range(farm.grid.get_biome(root_name).quantum_computer.register_map.num_qubits):
		if farm.terminal_pool.get_terminal_for_register(r, root_name) != null:
			held.append(str(r))

	var list: Array = await _recorded(root_name, farm.session_clock_s + 3 * PhysicsConfig.PHRAME_SIM_DT)
	_check(list.size() > 2, "the drawn graph is recorded", "%s %d" % [farm.time_history.drawn_graph, list.size()])
	if list.is_empty():
		_finish("Field record probe")
		return
	var history: FieldHistory = farm.time_history
	var frame: Dictionary = list.back()
	var keys: Array = frame.rows.keys()
	keys.sort()
	_check(keys == held and str(reg) in keys, "a row for each attended register and no other",
		"%s want %s" % [str(keys), str(held)])
	var row: Dictionary = frame.rows.get(str(reg), {})
	_check(["lx", "ly", "lz", "p0", "x", "y", "z", "north", "south", "lit"].all(func(k): return row.has(k))
		and row.lit == true and row.north != "", "a row is the reading", str(row))
	_check(bool(frame.join) and history.rows_at(root_name, float(frame.t)).is_read_only(), "a run of frames")

	# A skip: nothing sampled inside it.
	shell._set_global_paused(true)
	await _frames(3)
	var reached: float = history.frames[root_name].back().t
	farm.time_skip_phrames(50)
	list = await _recorded(root_name, reached)
	_check(not list.is_empty() and not bool(list.back().join), "a skip starts a new run")
	var after: float = list.back().t if not list.is_empty() else reached
	_check(after - reached > 0.5 and history.rows_at(root_name, (reached + after) * 0.5).is_empty(),
		"nothing is invented inside the skip", "%.3f %.3f" % [reached, after])

	# A strike, on the drawn graph.
	var struck: Dictionary = inst.action_measure(pos)
	_check(bool(struck.get("success", false)) and history.marks.size() == 1
		and history.marks[0].graph == history.drawn_graph and history.marks[0].reg == reg,
		"a strike is marked on the drawn graph", "%s %s" % [str(struck), str(history.marks)])

	# Another graph and back: the first one's frames stay, and the absence is dark.
	shell._set_global_paused(false)
	list = await _recorded(root_name, after + 3 * PhysicsConfig.PHRAME_SIM_DT)
	var kept: Array = list.map(func(f): return f.t)
	var left_at: float = farm.session_clock_s
	biomes.set_active_biome("Village")
	var village: Array = await _recorded("Village", left_at + 5 * PhysicsConfig.PHRAME_SIM_DT)
	_check(not village.is_empty() and not bool(village[0].join), "the other graph is recorded on its own")
	_check(history.frames[root_name].size() >= kept.size(), "leaving a graph keeps its frames")

	# A second register takes an attended one's pair without being attended: it still counts.
	# The Village has registers to spare.
	var there := -1
	for r in range(farm.grid.get_biome("Village").quantum_computer.register_map.num_qubits):
		if farm.terminal_pool.get_terminal_for_register(r, "Village") == null:
			there = r
			break
	att = inst.action_attend("Village", Vector2i(there, int(farm.get_biome_row("Village"))))
	village = await _recorded("Village", farm.session_clock_s + 3 * PhysicsConfig.PHRAME_SIM_DT)
	var mine: Dictionary = {}
	var other: Dictionary = {}
	for b in field._bubbles:
		if int(b.reg) == there:
			mine = b
		elif farm.terminal_pool.get_terminal_for_register(int(b.reg), "Village") == null:
			other = b
	var alone: Dictionary = village.back().rows.get(str(there), {}) if not village.is_empty() else {}
	_check(alone.get("twin") == 0 and alone.get("twins") == 1 and not mine.is_empty() and not other.is_empty(),
		"a pair held once is not a twin", "%s %s" % [str(att), str(alone)])
	if not mine.is_empty() and not other.is_empty():
		var was := [other.north_e, other.south_e]
		other.north_e = mine.north_e
		other.south_e = mine.south_e
		village = await _recorded("Village", float(village.back().t))
		var twinned: Dictionary = village.back().rows.get(str(there), {}) if not village.is_empty() else {}
		_check(twinned.get("twins") == 2 and twinned.get("twin") == (1 if int(other.reg) < there else 0)
			and not village.back().rows.has(str(other.reg)), "an unattended twin is counted", str(twinned))
		other.north_e = was[0]
		other.south_e = was[1]
	var back_at: float = farm.session_clock_s
	biomes.set_active_biome(root_name)
	list = await _recorded(root_name, back_at)
	var first_back: Dictionary = {}
	for f in list:
		if float(f.t) >= back_at - PhysicsConfig.PHRAME_SIM_DT * 0.5:
			first_back = f
			break
	_check(not first_back.is_empty() and not bool(first_back.join)
		and history.rows_at(root_name, (left_at + back_at) * 0.5).is_empty(),
		"back on the graph, the time away is dark", str(first_back.get("t")))
	_finish("Field record probe")
