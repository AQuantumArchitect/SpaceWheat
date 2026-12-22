extends SceneTree

## world_tree_probe.gd — the world as one saved tree (WorldTree, save version 12).
##
## Boots the real game headless (AppRoot, demos_normal) and reports, one tagged
## JSON line each:
##
##   CHILD_ID {...}   child_id is stable, prefixed, and differs by register (the
##                    real class, not a copy of its hash)
##   FRESH {...}      a fresh boot's tree: the authored rows, no generated node,
##                    the root charted, you stand in the root
##   FLOW {...}       inject -> gate -> incorporate -> chart -> up, through the
##                    real instrument: a failed injection mints no node, the
##                    incorporation gate refuses an injected-only icon, entering
##                    charges the depth-scaled cost, Up is free and closes nothing
##   DEPTH {...}      a generated inside at depth 1 under the root and one at depth 2
##                    under it; the depth cap and the refusals of can_chart
##   LOAD_<name> {...} after save to a file -> unload -> load from the file: the
##                    same assertion function for an authored place and for each
##                    generated one (built, charted, same signature, same rho)
##   TREE_SAME {...}  to_dict() before the save and after the load, byte for byte
##   V11_LOAD {...}   a version 11 save (no tree, seeds on the biome states): the generated
##                    worlds are recovered with the same ids, an orphan is dropped and named
##   POSITION {...}   a saved probe follows its biome when the rows are reordered
##   REINDEX {...}    removing a lower register keeps every node id, moves its register
##   REINDEX_ALIAS {...} the same pair put back on the register a node left is a new node
##   PRICE_ROUTE {...} price(), is_kept(), cull_refusal(), route(), ring()
##   CAP_AND_CLOSE {...} the max_charted cap refuses a seventh chart with a line naming Cull;
##                    close_inside un-charts, unbuilds and keeps the node
##
##   godot --headless --script tests/world_tree_probe.gd
##
## tests/test_world_tree.py runs it.

const SAVE_PATH := "user://world_tree_probe.tres"

var farm
var inst
var gsm
var abm
var batcher


func _init() -> void:
	call_deferred("_run")


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _rho(qc) -> Array:
	var r = qc.get_density_matrix()
	var out: Array = []
	for i in range(r.n):
		for j in range(r.n):
			var e = r.get_element(i, j)
			out.append(e.re)
			out.append(e.im)
	return out


func _diff(a: Array, b: Array) -> float:
	if a.size() != b.size():
		return INF
	var d := 0.0
	for i in range(a.size()):
		d = maxf(d, absf(float(a[i]) - float(b[i])))
	return d


## The one assertion a place passes after a load, authored or generated: it is
## built, the tree holds it charted, it carries the same physics and the same rho.
func _loaded_report(name: String, rho_before: Array, sig_before: String) -> Dictionary:
	var out := {"name": name, "built": farm.grid.has_biome(name)}
	var id: String = farm.world_tree.node_for_biome(name)
	out["in_tree"] = id != ""
	out["charted"] = farm.world_tree.is_charted(id) if id != "" else false
	if out["built"]:
		var biome = farm.grid.get_biome(name)
		out["same_signature"] = str(biome.quantum_computer.physics_signature) == sig_before
		out["rho_diff"] = _diff(rho_before, _rho(biome.quantum_computer))
		out["in_batcher"] = batcher.biomes.has(biome)
	return out


func _pairs_with_physics(count: int, avoid: Array) -> Array:
	var reg = get_root().get_node("/root/IconRegistry")
	var Proc = load("res://Core/Environment/ProceduralIconBiome.gd")
	var out: Array = []
	for r in reg.get_all():
		var p0 := str(r.get("pole_0", ""))
		var p1 := str(r.get("pole_1", ""))
		if p0 == "" or p1 == "" or p0 == p1 or bool(r.get("anonymous", false)):
			continue
		if p0 in avoid or p1 in avoid:
			continue
		if not Proc.has_physics(reg.get_icon_physics_by_pair(p0, p1)):
			continue
		out.append([p0, p1])
		avoid.append(p0)
		avoid.append(p1)
		if out.size() >= count:
			break
	return out


## Leaving a generated inside and dropping it, as a fresh session would never have
## built it: step Up twice, then unbuild each world and uncharted its node. (Closing
## an inside is a later step's verb; this is the probe's own way to the same state.)
func _drop_insides(ids: Array) -> void:
	inst.action_ascend()
	await process_frame
	inst.action_ascend()
	await process_frame
	var tree = farm.world_tree
	for id in ids:
		var bname: String = str(tree.nodes.get(id, {}).get("name", ""))
		if bname == "" or not farm.grid.has_biome(bname):
			continue
		var biome = farm.grid.get_biome(bname)
		if farm.biome_evolution_batcher != null and farm.biome_evolution_batcher.has_method("unregister_biome"):
			farm.biome_evolution_batcher.unregister_biome(biome)
		farm.grid.unregister_biome(bname)
		if is_instance_valid(biome):
			biome.queue_free()
		tree.close(id)
	if farm.has_method("refresh_grid_for_biomes"):
		farm.refresh_grid_for_biomes()


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("WORLD_TREE_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return

	# --- Pure: child_id, the real class ---
	var id_a: String = WorldTree.child_id("world:campaign:StarterForest", 0, "☀", "⚡")
	var id_a2: String = WorldTree.child_id("world:campaign:StarterForest", 0, "☀", "⚡")
	var id_b: String = WorldTree.child_id("world:campaign:StarterForest", 1, "☀", "⚡")
	_emit("CHILD_ID", {"stable": id_a == id_a2, "prefixed": id_a.begins_with("icon:"), "differs": id_a != id_b})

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
		printerr("WORLD_TREE_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	inst = farm.instrument
	batcher = farm.biome_evolution_batcher
	abm = get_root().get_node("/root/ActiveBiomeManager")
	for _f in range(10):
		await process_frame

	var tree = farm.world_tree
	var root_id: String = tree.root
	var outer_name := str(abm.get_active_biome())

	# --- Fresh boot ---
	var authored: Array = []
	var generated := 0
	for id in tree.nodes:
		if bool(tree.nodes[id].authored):
			authored.append(str(tree.nodes[id].name))
		else:
			generated += 1
	authored.sort()
	var rows: Array = []
	for row in CampaignRuntime.tree_rows():
		rows.append(str(row.name))
	rows.sort()
	_emit("FRESH", {
		"authored": authored, "rows": rows, "generated": generated,
		"root": tree.root_name(), "root_charted": tree.is_charted(root_id),
		"path": tree.path.map(func(i): return tree.nodes[i].name),
		"charted": tree.charted_names(),
		"schema": tree.to_dict().schema,
	})
	# The rest of the probe works from a world where the player has charted the free places
	# of the opening (the Forest and the Village), as the story does before any door opens.
	preload("res://tests/chart_opening.gd").charge(farm)

	# --- The old control flow, through the real instrument ---
	var biome = farm.grid.get_biome(outer_name)
	var real_qc = biome.quantum_computer
	inst.set_resource("🌱", 500)
	inst.set_resource("⚡", 500)
	inst.set_resource("❄️", 500)
	var nodes_before: int = tree.nodes.size()
	biome.quantum_computer = null
	var fail_result: Dictionary = inst.action_inject_icon_pair(outer_name, {"north": "🔥", "south": "❄️"})
	biome.quantum_computer = real_qc
	var nodes_after_fail: int = tree.nodes.size()
	var ok_result: Dictionary = inst.action_inject_icon_pair(outer_name, {"north": "☀", "south": "⚡"})
	var reg := int(ok_result.get("qubit_index", -1))
	var gated: Dictionary = inst.action_chart(outer_name, reg)
	real_qc.berry_register.start_tracking(reg)
	real_qc.berry_register.set_ripe_threshold(reg, 0.0)
	var inc: Dictionary = inst.action_incorporate(reg)
	var ledgered := false
	for pair in farm.incorporated_icons:
		if str(pair.get("north", "")) == "☀" and str(pair.get("south", "")) == "⚡":
			ledgered = true
	inst.set_resource("🌱", 500)
	inst.set_resource("⚡", 500)
	var wallet_before := int(farm.economy.get_resource_units("⚡"))
	var enter: Dictionary = inst.action_chart(outer_name, reg)
	var wallet_after_enter := int(farm.economy.get_resource_units("⚡"))
	var child1 := str(enter.get("node_id", ""))
	var entered_active: bool = str(abm.get_active_biome()) == str(enter.get("biome_name", "x"))
	var asc: Dictionary = inst.action_ascend()
	var wallet_after_ascend := int(farm.economy.get_resource_units("⚡"))
	_emit("FLOW", {
		"fail_success": bool(fail_result.get("success", true)),
		"fail_error": str(fail_result.get("error", "")),
		"fail_minted": nodes_after_fail - nodes_before,
		"ok_success": bool(ok_result.get("success", false)),
		"ok_has_child": ok_result.has("fractal_child_id") and str(ok_result.get("fractal_child_id", "")) != "",
		"ok_north": str(ok_result.get("north_emoji", "")), "ok_south": str(ok_result.get("south_emoji", "")),
		"ok_has_cost": ok_result.has("cost"),
		"register": reg,
		"gated_success": bool(gated.get("success", true)), "gated_error": str(gated.get("error", "")),
		"incorporated": bool(inc.get("success", false)), "ledgered": ledgered,
		"enter_success": bool(enter.get("success", false)),
		"enter_cost_nonempty": not (enter.get("cost", {}) as Dictionary).is_empty(),
		"charged": wallet_after_enter < wallet_before,
		"entered_active": entered_active,
		"node_depth": tree.depth(child1),
		"node_name_is_fx": str(tree.nodes.get(child1, {}).get("name", "")).begins_with("FX_"),
		"ascend_success": bool(asc.get("success", false)),
		"ascend_active": str(abm.get_active_biome()) == outer_name,
		"ascend_free": wallet_after_ascend == wallet_after_enter,
		"child_charted_after_up": tree.is_charted(child1),
	})

	# --- Depth 1 and depth 2, both charted ---
	var depth_pairs: Array = _pairs_with_physics(1, ["☀", "⚡", "🔥", "❄️"])
	if depth_pairs.is_empty():
		printerr("WORLD_TREE_PROBE no icon pair with physics for the depth-2 world")
		quit(1)
		return
	for e in ["🌱", "⚡"] + depth_pairs[0]:
		farm.economy.add_resource(e, 5000, "probe")
	var enter1: Dictionary = inst.action_chart(outer_name, reg)
	var inner1 := str(enter1.get("biome_name", ""))
	var id1 := str(enter1.get("node_id", ""))
	var p2: Array = depth_pairs[0]
	farm.incorporated_icons.append({"north": p2[0], "south": p2[1]})
	tree.mint_generated(id1, 0, p2[0], p2[1])
	var enter2: Dictionary = inst.action_chart(inner1, 0)
	var inner2 := str(enter2.get("biome_name", ""))
	var id2 := str(enter2.get("node_id", ""))
	_emit("DEPTH", {
		"enter1": bool(enter1.get("success", false)), "enter2": bool(enter2.get("success", false)),
		"depth1": tree.depth(id1), "depth2": tree.depth(id2),
		"parent2_is_1": tree.parent(id2) == id1, "parent1_is_root": tree.parent(id1) == root_id,
		"path": tree.path.size(), "path_ends_at_2": tree.current() == id2,
		"both_charted": tree.is_charted(id1) and tree.is_charted(id2),
	})

	# --- can_chart refusals, as data ---
	var unknown: Dictionary = tree.can_chart("icon:nothing", farm)
	var deeper_a: String = tree.mint_generated(id2, 0, "🌙", "🌟")
	var deeper_b: String = tree.mint_generated(deeper_a, 0, "🌙", "🌟")
	farm.incorporated_icons.append({"north": "🌙", "south": "🌟"})
	var at_cap: Dictionary = tree.can_chart(deeper_a, farm)  # depth 3 == the cap: allowed
	tree.nodes[deeper_a]["charted"] = true
	var past_cap: Dictionary = tree.can_chart(deeper_b, farm)  # depth 4: refused
	tree.nodes[deeper_a]["charted"] = false
	var ungated: String = tree.mint_generated(id1, 3, "🎲", "🎯")
	var not_inc: Dictionary = tree.can_chart(ungated, farm)
	var woodlot: String = WorldTree.authored_world_id("Woodlot")
	var under_woodlot: String = tree.mint_generated(woodlot, 0, "🌙", "🌟")
	var parent_unch: Dictionary = tree.can_chart(under_woodlot, farm)
	var authored_ok: Dictionary = tree.can_chart(WorldTree.authored_world_id("Village"), farm)
	_emit("REFUSALS", {
		"unknown": str(unknown.get("error", "")),
		"at_cap_ok": bool(at_cap.get("ok", false)), "at_cap_depth": tree.depth(deeper_a),
		"past_cap": str(past_cap.get("error", "")), "past_cap_depth": tree.depth(deeper_b),
		"not_incorporated": str(not_inc.get("error", "")),
		"parent_uncharted": str(parent_unch.get("error", "")),
		"authored_ok": bool(authored_ok.get("ok", false)),
		"messages_named": str(past_cap.get("message", "")).contains("depth_cap")
			and str(not_inc.get("message", "")).contains("incorporated"),
	})
	for stray in [deeper_a, ungated, under_woodlot]:
		tree.remove(stray)

	# --- Save to a file, unload the insides, load from the file ---
	var demos_qc = farm.grid.get_biome(outer_name).quantum_computer
	var forest_name := "StarterForest"
	var watched: Dictionary = {}
	for name in [outer_name, forest_name, inner1, inner2]:
		var b = farm.grid.get_biome(name)
		if b == null:
			continue
		watched[name] = {"rho": _rho(b.quantum_computer), "sig": str(b.quantum_computer.physics_signature)}
	var state = gsm.capture_state_from_game()
	var tree_before := JSON.stringify(tree.to_dict(), "", true)
	var saved_ok: int = ResourceSaver.save(state, SAVE_PATH)
	var from_file = SaveStore.load_state_by_path(SAVE_PATH)
	_emit("SAVED", {"ok": saved_ok == OK, "loaded": from_file != null,
		"version": from_file.save_version if from_file else -1,
		"world_tree_saved": from_file != null and not from_file.world_tree.is_empty(),
		"unlocked_written_empty": from_file != null and from_file.unlocked_biomes.size() == 0})
	await _drop_insides([id1, id2])
	for _f in range(5):
		await process_frame
	var gone: bool = not farm.grid.has_biome(inner1) and not farm.grid.has_biome(inner2)
	var tree_gone: bool = not tree.is_charted(id1) and not tree.is_charted(id2)
	await gsm.apply_state_to_game(from_file)
	tree = farm.world_tree
	var loaded: Dictionary = {"dropped": gone, "tree_dropped": tree_gone}
	_emit("LOAD_STATE", loaded)
	for name in watched:
		var rep := _loaded_report(name, watched[name]["rho"], watched[name]["sig"])
		rep["kind"] = "authored" if tree.is_authored(tree.node_for_biome(name)) else "generated"
		_emit("LOAD_" + str(name).replace(" ", "_"), rep)
	_emit("TREE_SAME", {"same": JSON.stringify(tree.to_dict(), "", true) == tree_before,
		"standing_in": tree.current() == id2})

	# --- A version 11 save: no tree, the generated worlds carry their seeds ---
	var seeds := {id1: tree.nodes[id1].seed.duplicate(true), id2: tree.nodes[id2].seed.duplicate(true)}
	var reg1: int = int(tree.nodes[id1].register)
	var reg2: int = int(tree.nodes[id2].register)
	var v11 = from_file.duplicate(true)
	v11.save_version = 11
	v11.world_tree = {}
	# A version 11 save names its charted places and where it stands; the tree is rebuilt from them.
	v11.unlocked_biomes.assign(["TheDemos", "StarterForest", "Village"])
	v11.active_biome_name = str(tree.nodes[id2].name)
	for id in seeds:
		v11.biome_states[str(tree.nodes[id].name)]["fractal_seed"] = seeds[id]
	var orphan := "FX_0000000000000000"
	v11.biome_states[orphan] = (v11.biome_states[inner1] as Dictionary).duplicate(true)
	v11.biome_states[orphan]["fractal_seed"] = {"from_icon": "x", "pole_0": "🎲", "pole_1": "🎯", "closed": true}
	await _drop_insides([id1, id2])
	for _f in range(5):
		await process_frame
	var v11_gone: bool = not farm.grid.has_biome(inner1) and not farm.grid.has_biome(inner2)
	await gsm.apply_state_to_game(v11)
	tree = farm.world_tree
	var v11_report: Dictionary = {"dropped": v11_gone, "orphan_in_tree": tree.node_for_biome(orphan) != "",
		"orphan_built": farm.grid.has_biome(orphan), "orphan_state_dropped": not v11.biome_states.has(orphan),
		"ids_same": tree.nodes.has(id1) and tree.nodes.has(id2),
		"registers_same": tree.nodes.has(id1) and tree.nodes.has(id2) and int(tree.nodes[id1].register) == reg1 and int(tree.nodes[id2].register) == reg2,
		"depths": [tree.depth(id1), tree.depth(id2)],
		"parents_same": tree.parent(id1) == root_id and tree.parent(id2) == id1,
		"seed_kept": tree.nodes.has(id1) and JSON.stringify(tree.nodes[id1].seed) == JSON.stringify(seeds[id1]),
		"standing_in": tree.current() == id2,
		"generated_nodes": tree.nodes.values().filter(func(n): return not bool(n.authored)).size()}
	_emit("V11_LOAD", v11_report)
	for name in [inner1, inner2]:
		var rep := _loaded_report(name, watched[name]["rho"], watched[name]["sig"])
		rep["kind"] = "generated"
		_emit("V11_" + str(name), rep)

	# --- Removing a lower register keeps every node id ---
	var parent_id: String = root_id
	var hi_a: String = tree.mint_generated(parent_id, 5, "🪐", "🌌")
	var hi_b: String = tree.mint_generated(parent_id, 6, "🪐", "🌠")
	var ids_before := [hi_a, hi_b, id1]
	var regs_before := [int(tree.nodes[hi_a].register), int(tree.nodes[hi_b].register), int(tree.nodes[id1].register)]
	tree.reindex_after_shrink(parent_id, 4)
	_emit("REINDEX", {
		"ids_kept": tree.nodes.has(hi_a) and tree.nodes.has(hi_b) and tree.nodes.has(id1),
		"registers_before": regs_before,
		"registers_after": [int(tree.nodes[hi_a].register), int(tree.nodes[hi_b].register), int(tree.nodes[id1].register)],
		"found_by_register": tree.node_at(parent_id, 4) == hi_a and tree.node_at(parent_id, 5) == hi_b,
		"same_hash_would_differ": WorldTree.child_id(parent_id, 4, "🪐", "🌌") != hi_a,
	})
	# The pair put back on the register hi_a left is a new node, not hi_a again.
	var again: String = tree.mint_generated(parent_id, 5, "🪐", "🌌")
	_emit("REINDEX_ALIAS", {
		"distinct": again != hi_a and again != hi_b,
		"hi_a_register": int(tree.nodes[hi_a].register),
		"again_register": int(tree.nodes[again].register),
		"again_keeps_pair": str(tree.nodes[again].pair) == str(tree.nodes[hi_a].pair),
		"again_is_same_node_twice": tree.mint_generated(parent_id, 5, "🪐", "🌌") == again,
		"node_at_4": tree.node_at(parent_id, 4) == hi_a,
	})
	tree.remove(again)
	tree.remove(hi_a)
	tree.remove(hi_b)

	# --- Price, kept, cull, route, ring ---
	var village := WorldTree.authored_world_id("Village")
	var forest := WorldTree.authored_world_id("StarterForest")
	var wood_price: Dictionary = tree.price(woodlot)
	var gen_price: Dictionary = tree.price(id2)
	var want_price: Dictionary = EconomyConstants.get_icon_entry_cost(str(tree.nodes[id2].seed.pole_1), tree.depth(id2))
	var ring_root: Array = tree.ring(root_id)
	var free_generated: String = tree.mint_generated(root_id, 7, "🧿", "🪬")
	_emit("PRICE_ROUTE", {
		"woodlot_price": wood_price, "demos_free": tree.price(root_id).is_empty(),
		"generated_price_is_formula": JSON.stringify(gen_price) == JSON.stringify(want_price),
		"cull_root": tree.cull_refusal(root_id) != "",
		"cull_on_path": tree.cull_refusal(id1) != "",
		"cull_kept": tree.cull_refusal(forest) != "",
		"cull_free_generated": tree.cull_refusal(free_generated) == "",
		"cull_unknown": tree.cull_refusal("icon:nothing") != "",
		"route_down": tree.route(root_id, village),
		"route_sibling": tree.route(village, forest),
		"route_up_and_over": tree.route(woodlot, forest),
		"route_self": tree.route(root_id, root_id),
		"charted_names": tree.charted_names(),
		"ring_root_registers": ring_root.size(),
		"ring_root_first": {"pair": ring_root[0].pair, "kept": ring_root[0].kept} if not ring_root.is_empty() else {},
		"seat_target_root": tree.seat_target(root_id),
		"is_kept_register0": tree.is_kept(root_id, 0),
		"has_inside_injected": tree.has_inside(root_id, reg) if reg >= 0 else false,
	})
	tree.remove(free_generated)

	# --- A plot restores onto the row its biome has now ---
	# Attend a plot in Village, save, then un-chart StarterForest in the saved tree so
	# every row after it moves up. The probe must follow its biome, not its old row.
	var moving_name := "Village"
	var forest_plots: Array = farm.grid.get_plot_positions_for_biome(moving_name)
	var attended: Dictionary = inst.action_attend(moving_name, forest_plots[0])
	var column: int = int(forest_plots[0].x)
	var old_row: int = farm.get_biome_row(moving_name)
	var attended_plot = farm.grid.get_plot(Vector2i(column, old_row))
	var bound_register: int = int(attended_plot.bound_register_id)
	var moved = gsm.capture_state_from_game()
	var forest_id: String = farm.world_tree.node_for_biome(forest_name)
	moved.world_tree["nodes"][forest_id]["charted"] = false
	await gsm.apply_state_to_game(moved)
	var new_row: int = farm.get_biome_row(moving_name)
	var followed = farm.grid.get_plot(Vector2i(column, new_row))
	var left_behind = farm.grid.get_plot(Vector2i(column, old_row))
	_emit("POSITION", {
		"attended": bool(attended.get("success", false)), "row_moved": new_row != old_row,
		"followed_biome": str(followed.bound_biome_name), "followed_register": int(followed.bound_register_id),
		"register_before": bound_register,
		"assignment_follows": farm.grid.get_plot_biome_assignment(Vector2i(column, new_row)) == moving_name,
		"left_behind_biome": str(left_behind.bound_biome_name), "left_behind_active": bool(left_behind.is_active()),
		"left_behind_held": left_behind.terminal != null and bool(left_behind.terminal.held_by_chart),
	})

	# --- The cap on charted insides, and Close ---
	# The cap is one number in data (world_tree.generated.max_charted); a seventh chart refuses
	# with a line that names Cull, and an inside already charted is never refused.
	var t2: WorldTree = farm.world_tree
	var cap_n: int = int(t2._generated_rules().get("max_charted", -1))
	var base_count: int = t2.charted_generated_count()
	var minted: Array = []
	var seat_i := 0
	while t2.charted_generated_count() < cap_n and seat_i < 40:
		var mid: String = t2.mint_generated(t2.root, 9000 + seat_i, "A%d" % seat_i, "B%d" % seat_i)
		t2.nodes[mid]["charted"] = true
		minted.append(mid)
		seat_i += 1
	var over: String = t2.mint_generated(t2.root, 9999, "OVER", "FLOW")
	var refused: Dictionary = t2.can_chart(over, farm)
	var already: Dictionary = t2.can_chart(minted[0], farm)
	t2.nodes[minted[0]]["charted"] = false
	var room_again: Dictionary = t2.can_chart(minted[0], farm)
	for stray in minted + [over]:
		t2.remove(stray)

	# Close: the inside and everything under it are un-charted, built places are taken out of
	# the grid, the nodes stay (the pairs keep their place), and Up/Chart can open them again.
	var close_id := ""
	var close_name := ""
	for cid in t2.charted_ids():
		if not t2.is_authored(cid) and t2.parent(cid) == t2.root:
			close_id = cid
			close_name = str(t2.nodes[cid].get("name", ""))
			break
	var had_built: bool = close_id != "" and farm.grid.get_biome(close_name) != null
	var subtree_before: int = t2.nodes.size()
	var closed: Dictionary = farm.close_inside(close_id) if close_id != "" else {}
	_emit("CAP_AND_CLOSE", {
		"cap": cap_n, "cap_is_six": cap_n == 6, "base_count": base_count,
		"minted_to_cap": minted.size() == cap_n - base_count and cap_n > base_count, "refused": str(refused.get("error", "")),
		"refusal_names_cull": str(refused.get("message", "")).contains("Cull"),
		"already_charted_ok": bool(already.get("ok", false)),
		"room_again": str(room_again.get("error", "")) != "too_many_charted",
		"had_close_target": close_id != "", "had_built": had_built,
		"close_success": bool(closed.get("success", false)),
		"close_unbuilt": close_id != "" and farm.grid.get_biome(close_name) == null,
		"close_uncharted": close_id != "" and not t2.is_charted(close_id),
		"close_kept_node": close_id != "" and t2.nodes.has(close_id) and t2.nodes.size() == subtree_before,
		"close_names_it": close_name in closed.get("closed", []),
		"close_unknown": str(farm.close_inside("icon:nothing").get("error", "")),
	})
	quit(0)
