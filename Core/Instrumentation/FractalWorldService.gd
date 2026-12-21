class_name FractalWorldService
extends RefCounted
## FractalWorldService — enter/ascend for icon→world fractal (farm-bound). The
## nodes and where you stand live in farm.world_tree; this walks them.

var farm: Node = null


func bind_farm(f: Node) -> void:
	farm = f


func _tree():
	return farm.world_tree if farm != null and "world_tree" in farm else null


func on_inject(
	parent_biome_name: String,
	register_id: int,
	icon_name: String,
	pole_0: String,
	pole_1: String
) -> Dictionary:
	var tree = _tree()
	if tree == null:
		return {"success": false, "error": "no_tree"}
	var parent_wid: String = tree.node_for_biome(parent_biome_name)
	if parent_wid == "":
		return {"success": false, "error": "unknown_world",
			"message": WorldTree.REFUSALS["unknown_world"] % parent_biome_name}
	tree.on_register_written(parent_wid, register_id, WorldTree.pair_of(pole_0, pole_1))
	var cid: String = tree.mint_generated(parent_wid, register_id, pole_0, pole_1,
		{"from_icon": icon_name, "pole_0": pole_0, "pole_1": pole_1, "closed": true})
	return {
		"success": true,
		"child_id": cid,
		"parent_world_id": parent_wid,
		"register_id": register_id,
		"status": "charted" if tree.is_charted(cid) else "latent",
	}


func enter_icon(parent_biome_name: String, register_id: int) -> Dictionary:
	var tree = _tree()
	if farm == null or farm.grid == null or tree == null:
		return {"success": false, "error": "no_farm", "message": "Farm not bound"}
	var parent_wid: String = tree.node_for_biome(parent_biome_name)
	if parent_wid == "":
		return {"success": false, "error": "unknown_world",
			"message": WorldTree.REFUSALS["unknown_world"] % parent_biome_name}
	var child_id: String = tree.node_at(parent_wid, register_id)
	if child_id == "":
		return {"success": false, "error": "no_child", "message": "No fractal child for register %d" % register_id}
	var node: Dictionary = tree.nodes[child_id]
	if bool(node.get("authored", false)):
		return {"success": false, "error": "authored_inside",
			"message": "This icon opens a place of the campaign, not a generated world."}
	var seed: Dictionary = node.get("seed", {})
	var north: String = str(seed.get("pole_0", ""))
	var south: String = str(seed.get("pole_1", ""))

	# The gate: the incorporation ledger first (every inside is latent from the
	# moment its icon is injected, so a known_icons gate would be vacuously
	# true; incorporated_icons is the deliberate ritual ledger), then the
	# depth cap.
	var gate: Dictionary = tree.can_chart(child_id, farm)
	if not bool(gate.get("ok", false)):
		return {"success": false, "error": gate.get("error", "blocked"), "message": gate.get("message", "enter blocked")}

	# Cost: same base formula as icon injection (4 south-pole emoji + 10 🌱),
	# scaled by (depth + 1) — descending deeper costs proportionally more.
	# Ascending (ascend()) stays completely free — no charge there.
	var cost_context: Dictionary = {"south_emoji": south, "depth": int(node.get("depth", 0))}
	var cost_gate: Dictionary = ActionCostRuntime.preflight_action(farm, ActionIds.ENTER_ICON, cost_context)
	if not bool(cost_gate.get("ok", false)):
		return {
			"success": false,
			"error": "insufficient_funds",
			"message": cost_gate.get("message", "Not enough resources to enter this world."),
		}

	var biome = farm.build_inside(child_id)
	if biome == null:
		return {"success": false, "error": "build_failed", "message": "The world inside this icon did not build."}
	var biome_name: String = str(node.get("name", ""))
	tree.mark_charted(child_id)
	tree.stand_at(child_id)
	_activate_biome(biome_name)

	if not ActionCostRuntime.commit_action(farm, ActionIds.ENTER_ICON, cost_context, "enter_icon"):
		return {"success": false, "error": "cost_commit_failed", "message": "Entering world failed: unable to spend cost."}

	return {
		"success": true,
		"child_id": child_id,
		"biome_name": biome_name,
		"depth": int(node.get("depth", 0)),
		"active_path": tree.path.duplicate(),
		"poles": [north, south],
		"cost": cost_gate.get("cost", {}),
	}


func ascend() -> Dictionary:
	var tree = _tree()
	if farm == null or tree == null:
		return {"success": false, "error": "no_farm", "message": "Farm not bound"}
	var abm = _abm()
	var leaving: String = tree.node_for_biome(str(abm.get_active_biome())) if abm != null else tree.current()
	var parent_wid: String = tree.parent(leaving)
	if leaving == "" or tree.is_authored(leaving) or parent_wid == "":
		return {"success": false, "error": "at_root", "message": "Already at fractal root"}
	var parent_biome: String = str(tree.nodes[parent_wid].get("name", ""))
	if parent_biome == "":
		return {"success": false, "error": "no_parent_biome", "message": "Parent world has no biome name"}

	tree.stand_at(parent_wid)
	_maybe_unload(leaving)

	_activate_biome(parent_biome)
	return {
		"success": true,
		"parent_world_id": parent_wid,
		"biome_name": parent_biome,
		"left_world_id": leaving,
		"active_path": tree.path.duplicate(),
	}


func snapshot() -> Dictionary:
	var tree = _tree()
	if tree == null:
		return {}
	return tree.to_dict()


func _activate_biome(biome_name: String) -> void:
	var abm = _abm()
	if abm == null:
		return
	var order: Array = []
	if abm.has_method("get_biome_order"):
		for b in abm.get_biome_order():
			order.append(str(b))
	if biome_name not in order:
		order.append(biome_name)
	if abm.has_method("set_biome_order"):
		abm.set_biome_order(order)
	if abm.has_method("set_active_biome"):
		abm.set_active_biome(biome_name, 1)


## Leaving a generated world unloads it (today's behaviour until Chart keeps a
## charted inside); its node is no longer charted.
func _maybe_unload(world_id: String) -> void:
	var tree = _tree()
	if farm == null or farm.grid == null or tree == null:
		return
	if tree.is_authored(world_id) or world_id in tree.path:
		return
	var bname: String = str(tree.nodes.get(world_id, {}).get("name", ""))
	if bname == "" or not farm.grid.has_biome(bname):
		return
	var biome = farm.grid.get_biome(bname)
	if farm.biome_evolution_batcher != null and farm.biome_evolution_batcher.has_method("unregister_biome"):
		farm.biome_evolution_batcher.unregister_biome(biome)
	farm.grid.unregister_biome(bname)
	if is_instance_valid(biome):
		biome.queue_free()
	tree.close(world_id)
	if farm.has_method("refresh_grid_for_biomes"):
		farm.refresh_grid_for_biomes()


func _abm():
	if Engine.get_main_loop() and Engine.get_main_loop().root:
		return Engine.get_main_loop().root.get_node_or_null("/root/ActiveBiomeManager")
	return null
