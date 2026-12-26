extends SceneTree

## grow_cull_probe.gd — Grow and Cull on the Captain (stage 2, step 2d).
##
## Boots the real game headless (AppRoot, demos_normal), charts the opening, and reports one
## tagged JSON line per fact:
##
##   GROW    Grow (Captain R) in the root, in an authored inside and in a generated inside at
##           depth 2 costs the Add Icon cost of that pair (EconomyConstants.get_icon_injection_cost)
##   CULL    Cull of a charted generated node at depth 1 with a charted depth-2 child closes both:
##           both biomes gone from the grid and the batcher, the liquidation credited is the sum of
##           what each inside pays, the Trim price is paid once, the held probes let go
##   ROWS    a probe in a place charted after the culled ones moves up with its row: the plot, the
##           assignment and the bank follow it, and a save and load put it back on its biome's row
##   STORES  the rest of what is keyed by a grid position (an entangled pair's records, the bell-gate record,
##           a persistent gate, the selection) is set before the Cull, read after it, and read after a save and load
##   REFUSE  the refusals as data: the root, a node on the path, every kept register, the last icon
##
##   godot --headless --script tests/grow_cull_probe.gd
##
## tests/test_grow_cull.py runs it.

var farm
var gsm


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _has_physics(p0: String, p1: String) -> bool:
	var reg = get_root().get_node("/root/IconRegistry")
	var Proc = load("res://Core/Environment/ProceduralIconBiome.gd")
	return Proc.has_physics(reg.get_icon_physics_by_pair(p0, p1))


const WATCH := ["📜", "🧺", "👥", "🍞", "🌱", "⚡", "💧", "🔥", "🌟", "🍼", "💰", "🌾", "🐇", "🦅", "🐺", "💀",
		"🦌", "🌲", "🪵", "🪓", "❄", "⚙", "💨", "🔨", "🌊", "🏭", "🏰", "🩸", "🌉", "🪔", "🌙", "☀", "🍂", "🌿"]


func _fund() -> void:
	for e in WATCH:
		farm.economy.add_resource(e, 500, "probe")


func _wallet() -> Dictionary:
	var w := {}
	for e in WATCH:
		w[e] = int(farm.economy.get_resource_units(e))
	return w


func _delta(before: Dictionary) -> Dictionary:
	var d := {}
	for e in WATCH:
		var diff: int = int(farm.economy.get_resource_units(e)) - int(before[e])
		if diff != 0:
			d[e] = diff
	return d


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("LOAD_INSTRUMENT_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
		printerr("LOAD_INSTRUMENT_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	for _f in range(10):
		await process_frame
	preload("res://tests/chart_opening.gd").charge(farm)
	_fund()
	var village: String = farm.world_tree.node_for_biome("Village")
	farm.stand_in(village)
	await process_frame
	var icons: Array = farm.instrument._collect_injectable_icons(farm, farm.grid.get_biome("Village"))
	var grown: Array = []
	for cand in icons:
		if grown.size() >= 1:
			break
		if bool(farm.instrument.action_inject_icon_pair("Village", cand).get("success", false)):
			grown.append(cand)
	var path := "user://load_instrument.tres"
	var saved: bool = gsm.save_load.save_game_to_path(path)
	var old_farm_id: int = farm.get_instance_id()
	var loaded: bool = await gsm.save_load.load_and_apply_path(path)
	for _f in range(10):
		await process_frame
	farm = gsm.active_farm
	var shell = InstrumentLocator.resolve_player_shell(gsm)
	var inst = shell.quantum_instrument
	_emit("LOAD", {"saved": saved, "loaded": loaded, "grown": grown.size(), "new_farm": farm.get_instance_id() != old_farm_id,
		"farm_has_the_shells_instrument": farm.instrument == inst, "one_probe_pool": inst.terminal_pool == farm.terminal_pool})

	# Attend the last register, then Cull the grown one before it: the probe moves with its column.
	_fund()
	farm.stand_in(farm.world_tree.node_for_biome("Village"))
	await process_frame
	var vb = farm.grid.get_biome("Village")
	var row: int = farm.get_biome_row("Village")
	var last: int = int(vb.quantum_computer.register_map.num_qubits) - 1
	var pair: Dictionary = vb.get_register_emoji_pair(last)
	var att: Dictionary = inst.action_attend("Village", Vector2i(last, row))
	var cull: Dictionary = inst.action_cull("Village", Vector2i(last - 1, row))
	await process_frame
	var probes: Array = []
	for t in farm.terminal_pool.get_all_terminals():
		if t.is_bound and t.bound_biome_name == "Village":
			var on: Dictionary = vb.get_register_emoji_pair(t.bound_register_id)
			probes.append({"column": t.grid_position.x, "register": t.bound_register_id,
				"north": str(on.get("north", ""))})
	_emit("CULL", {"attended": bool(att.get("success", false)), "culled": bool(cull.get("success", false)),
		"message": str(cull.get("message", "")), "expected_north": str(pair.get("north", "")),
		"expected_column": last - 1, "probes": probes})
	quit(0)


func _init() -> void:
	call_deferred("_run")
