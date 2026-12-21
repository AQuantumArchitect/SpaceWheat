extends SceneTree

## chart_one_path_probe.gd — an authored place and a generated inside open through the
## same Farm.chart (stage 2b.1).
##
## Boots the real game headless (AppRoot, demos_normal) and reports one tagged JSON line
## per case, CASE_authored (the Woodlot, its door fired) and CASE_generated (an inside of
## 🦅/🐇 under the Forest), each with the same fields:
##
##   paid_once        the wallet fell by exactly the price, once
##   assigned         the inside's plots are in the grid's plot-biome assignments
##   h_nonzero        its operators were built (a non-empty Hamiltonian)
##   batched          the biome evolution batcher holds it
##   standing         you stand in it (tree path, active biome)
##   up_free          Up changed no wallet entry and stood back in the parent
##   again_free       Chart again: a free step in, nothing paid
##   broke            a Chart that cannot pay left the path, the grid and the wallet as they were
##
##   godot --headless --script tests/chart_one_path_probe.gd
##
## tests/test_chart_one_path.py runs it.

var farm
var gsm


func _init() -> void:
	call_deferred("_run")


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _units(keys: Array) -> Dictionary:
	var out := {}
	for k in keys:
		out[str(k)] = int(farm.economy.get_resource_units(str(k)))
	return out


func _h_nonzero(biome) -> bool:
	var H = biome.quantum_computer.hamiltonian if biome != null and biome.quantum_computer != null else null
	if H == null:
		return false
	for i in range(H.n):
		for j in range(H.n):
			if H.get_element(i, j).abs() > 1e-12:
				return true
	return false


func _assigned(name: String) -> int:
	var n := 0
	var a: Dictionary = farm.grid.get_plot_biome_assignments()
	for pos in a:
		if str(a[pos]) == name:
			n += 1
	return n


func _case(label: String, node_id: String, poor_node: String) -> Dictionary:
	var tree = farm.world_tree
	var abm = get_root().get_node("/root/ActiveBiomeManager")
	var name := str(tree.nodes[node_id].name)
	var price: Dictionary = tree.price(node_id)
	var keys: Array = price.keys()
	# --- A Chart that cannot pay changes nothing ---
	var wallet0 := _units(keys)
	var path0: Array = tree.path.duplicate()
	var grid_biomes0: Array = farm.grid.biomes.keys()
	for k in keys:
		var have := int(farm.economy.get_resource_units(str(k)))
		if have > 0:
			farm.economy.remove_resource(str(k), have, "probe")
	var wallet_poor := _units(keys)
	var broke: Dictionary = farm.chart(node_id)
	var broke_report := {
		"refused": not bool(broke.get("success", true)),
		"path_same": tree.path == path0,
		"grid_same": farm.grid.biomes.keys() == grid_biomes0 and not farm.grid.has_biome(name),
		"wallet_same": _units(keys) == wallet_poor,
		"uncharted": not tree.is_charted(node_id),
	}
	# --- Pay, once ---
	for k in keys:
		farm.economy.add_resource(str(k), int(price[k]) + 7, "probe")
	var before := _units(keys)
	var all_before := _units(["📜", "🌱", "⚡", "💧", "🔥", "🌟", "🍞"])
	var r: Dictionary = farm.chart(node_id)
	var after := _units(keys)
	var spent := {}
	for k in keys:
		spent[str(k)] = int(before[str(k)]) - int(after[str(k)])
	var biome = farm.grid.get_biome(name) if farm.grid.has_biome(name) else null
	var out := {
		"label": label, "name": name, "success": bool(r.get("success", false)), "entered": bool(r.get("entered", true)),
		"price": price, "spent": spent,
		"paid_once": spent == price,
		"assigned": _assigned(name) > 0,
		"h_nonzero": _h_nonzero(biome),
		"batched": biome != null and farm.biome_evolution_batcher.biomes.has(biome),
		"standing": tree.current() == node_id and str(abm.get_active_biome()) == name,
		"charted": tree.is_charted(node_id),
		"broke": broke_report,
	}
	# --- Up is free, and stands in the parent ---
	var wallet_in := _units(["📜", "🌱", "⚡", "💧", "🔥", "🌟", "🍞"])
	var up: Dictionary = farm.go_up()
	var wallet_up := _units(["📜", "🌱", "⚡", "💧", "🔥", "🌟", "🍞"])
	out["up_free"] = bool(up.get("success", false)) and wallet_in == wallet_up \
		and tree.current() == tree.parent(node_id) and str(abm.get_active_biome()) == str(tree.nodes[tree.parent(node_id)].name)
	# --- Chart again is a free step in ---
	var again: Dictionary = farm.chart(node_id)
	var wallet_again := _units(["📜", "🌱", "⚡", "💧", "🔥", "🌟", "🍞"])
	out["again_free"] = bool(again.get("success", false)) and bool(again.get("entered", false)) \
		and wallet_again == wallet_up and tree.current() == node_id
	farm.go_up()
	return out


func _has_physics(p0: String, p1: String) -> bool:
	var reg = get_root().get_node("/root/IconRegistry")
	var Proc = load("res://Core/Environment/ProceduralIconBiome.gd")
	return Proc.has_physics(reg.get_icon_physics_by_pair(p0, p1))


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("CHART_ONE_PATH_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
		printerr("CHART_ONE_PATH_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	for _f in range(10):
		await process_frame
	var tree = farm.world_tree

	# The authored place: the Woodlot, its door fired.
	var qm = app_root.get_player_shell().quest_manager
	var started: Dictionary = CampaignFixture.start_at_beat(farm, qm, "woodlot_door")
	# start_at_beat replays the ancestors; the door beat itself fires the way the story fires it.
	qm._fire_story_flag(qm._story_flag_by_id("woodlot_door"), farm)
	await process_frame
	_emit("START", {"ok": bool(started.get("ok", false)), "fired": started.get("fired", []),
		"fired_door": farm.story_flags_fired.has("woodlot_door"),
		"door_open": farm.door_is_open(tree.node_for_biome("Woodlot")), "notes": started.get("notes", [])})
	var woodlot: String = tree.node_for_biome("Woodlot")
	var authored: Dictionary = _case("authored", woodlot, woodlot)
	for _f in range(5):
		await process_frame
	_emit("CASE_authored", authored)

	# The generated inside: a pair with physics, under the Forest, incorporated.
	var forest: String = tree.node_for_biome("StarterForest")
	var gen := ""
	for entry in tree.ring(forest):
		var cand: String = str(entry.get("node_id", ""))
		if cand == "" or tree.is_authored(cand) or tree.is_charted(cand):
			continue
		var cp := str(entry.get("pair", "")).split("/")
		if cp.size() != 2:
			continue
		if _has_physics(str(cp[0]), str(cp[1])):
			gen = cand
			farm.incorporated_icons.append({"north": str(cp[0]), "south": str(cp[1])})
			break
	if gen == "":
		printerr("CHART_ONE_PATH_PROBE the forest has no uncharted register with physics")
		quit(1)
		return
	_emit("GEN", {"register": tree.register_of(gen), "node_at": tree.node_at(forest, tree.register_of(gen)) == gen})
	var generated: Dictionary = _case("generated", gen, gen)
	for _f in range(5):
		await process_frame
	_emit("CASE_generated", generated)
	quit(0)
