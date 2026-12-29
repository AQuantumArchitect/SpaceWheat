extends SceneTree

## cull_steps_probe.gd — after a Cull the graph keeps stepping (close12 Q.1).
##
## Boots the real game headless (AppRoot, demos_normal), and for several places grows a
## register, waits until the batcher has a lookahead packet in flight (the engine still holds
## the graph's old shape and cannot take the new one until that packet is off it), culls the
## register and then steps the graph synchronously in the same frame, by the time skip. One
## tagged JSON line per case: the engine's dimension, the register count and the number of
## steps the graph really took.
##
##   godot --headless --script tests/cull_steps_probe.gd
##
## tests/test_cull_steps.py runs it.

const STEPS := 20

var farm
var gsm


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _fund() -> void:
	for e in ["📜", "🧺", "👥", "🍞", "🌱", "⚡", "💧", "🔥", "🌟", "🍼", "💰", "🌾", "🐇", "🦅", "🐺", "💀",
			"🦌", "🌲", "🪵", "🪓", "❄", "⚙", "💨", "🔨", "🌊", "🏭", "🏰", "🩸", "🌉", "🪔", "🌙", "☀", "🍂", "🌿"]:
		farm.economy.add_resource(e, 500, "probe")


func _engine_dim(name: String) -> int:
	return int(farm.biome_evolution_batcher._biome_engine_dims.get(name, -1))


func _qubits(name: String) -> int:
	return int(farm.grid.get_biome(name).quantum_computer.register_map.num_qubits)


func _count(name: String) -> int:
	return int(farm.biome_evolution_batcher.biome_evolution_counts.get(name, 0))


## A plot is attended here, so the batcher buffers ahead for the world.
func _attend(name: String) -> void:
	var row: int = int(farm.get_biome_row(name))
	farm.instrument.action_attend(name, Vector2i(0, row))


## Run the world until the engine holds the graph's shape and a packet is off computing.
func _until_in_flight(name: String) -> bool:
	for _i in range(1200):
		var batcher = farm.biome_evolution_batcher
		if _engine_dim(name) == (1 << _qubits(name)) and not batcher._active_packet_request.is_empty():
			return true
		await physics_frame
	return false


## The first pair the Grow menu offers in this graph, grown on a new register.
func _grow(name: String) -> bool:
	var inst = farm.instrument
	var icons: Array = inst._collect_injectable_icons(farm, farm.grid.get_biome(name))
	if icons.is_empty():
		return false
	inst.current_plot_idx = _qubits(name)
	return bool(inst.action_inject_icon_pair(name, icons[0]).get("success", false))


## Cull `register` of `name` with a packet in flight and step at once.
func _case(label: String, name: String, register: int, paused: bool) -> void:
	_fund()
	var in_flight: bool = await _until_in_flight(name)
	var shell = InstrumentLocator.resolve_player_shell(farm)
	if paused:
		shell.toggle_paused()
	var before := _qubits(name)
	var res: Dictionary = farm.instrument.action_cull(name, Vector2i(register, int(farm.get_biome_row(name))))
	var counted := _count(name)
	farm.time_skip_phrames(STEPS)
	_emit("CASE", {"label": label, "place": name, "paused": paused, "in_flight": in_flight,
		"culled": bool(res.get("success", false)), "error": str(res.get("error", "")),
		"qubits_before": before, "qubits_after": _qubits(name), "engine_dim": _engine_dim(name),
		"qc_dim": 1 << _qubits(name), "stepped": _count(name) - counted, "asked": STEPS})
	if paused:
		shell.toggle_paused()
	await process_frame


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("CULL_STEPS_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app_root = load("res://scenes/AppRoot.gd").new()
	app_root.name = "AppRoot"
	get_root().add_child(app_root)
	gsm = get_root().get_node_or_null("GameStateManager")
	if gsm and gsm.pending_boot:
		gsm.pending_boot.requested = true
		gsm.pending_boot.slot = -1
		gsm.pending_boot.scenario_id = "demos_normal"
	var booted := false
	for _i in range(3000):
		var gr = app_root.game_root if "game_root" in app_root else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null:
			booted = true
			break
		await process_frame
	if not booted:
		printerr("CULL_STEPS_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	for _f in range(10):
		await process_frame
	var tree = farm.world_tree
	_fund()
	preload("res://tests/chart_opening.gd").charge(farm)
	await process_frame

	# Three places, each given a register of its own to cull, running and paused.
	var places := [tree.root_name(), "Village", "StarterForest"]
	for name in places:
		farm.stand_in(tree.node_for_biome(name))
		_attend(name)
		for paused in [false, true]:
			_fund()
			if not _grow(name):
				_emit("CASE", {"label": "grow refused", "place": name, "culled": false})
				continue
			await _case("grown register", name, _qubits(name) - 1, paused)

	# A register with a charted inside: the Cull closes the inside and takes the register.
	var forest: String = tree.node_for_biome("StarterForest")
	farm.stand_in(forest)
	for entry in tree.ring(forest):
		var id := str(entry.get("node_id", ""))
		var pair := str(entry.get("pair", "")).split("/")
		if id == "" or tree.is_authored(id) or tree.is_charted(id) or pair.size() != 2:
			continue
		farm.incorporated_icons.append({"north": str(pair[0]), "south": str(pair[1])})
		for k in tree.price(id):
			farm.economy.add_resource(str(k), int(tree.price(id)[k]) + 7, "probe")
		if not bool(farm.chart(id).get("success", false)):
			continue
		farm.stand_in(forest)
		await process_frame
		_attend("StarterForest")
		await _case("register with a charted inside", "StarterForest", int(entry.get("register", -1)), false)
		break
	quit(0)


func _init() -> void:
	call_deferred("_run")
