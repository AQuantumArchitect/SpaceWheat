class_name FractalWorldService
extends RefCounted
## FractalWorldService — enter/ascend/export for icon→world fractal (farm-bound).

var atlas = null
var farm: Node = null


func _init() -> void:
	var Atlas = load("res://Core/Instrumentation/FractalAtlas.gd")
	if Atlas == null:
		push_error("FractalWorldService: failed to load FractalAtlas.gd")
		return
	atlas = Atlas.new()
	if atlas == null:
		push_error("FractalWorldService: FractalAtlas.new() returned null")


func bind_farm(f: Node) -> void:
	farm = f


const Routes := preload("res://Core/Instrumentation/ChartRoutes.gd")
const Proc := preload("res://Core/Environment/ProceduralIconBiome.gd")


func ensure_root_from_active() -> String:
	var router = _abm()
	if farm == null or atlas == null or router == null:
		return ""
	var current := str(router.get_active_biome())
	var wid := _address(current)
	if wid != "":
		_follow(wid)
	return wid


func _address(place: String) -> String:
	if place.begins_with("FX_"):
		return atlas.world_for_biome(place)
	var edge: Dictionary = Routes.parent_of(place)
	if edge.is_empty() or (Routes.ROOT not in _abm().get_biome_order() and not farm.grid.has_biome(edge.parent)):
		return atlas.ensure_authored_root(place)
	var parent := _address(edge.parent)
	var wid: String = atlas.ensure_authored_root(place)
	var node: Dictionary = atlas.nodes[wid]
	node.parent_id = parent
	node.poles = [edge.row.pole_0, edge.row.pole_1]
	for link in atlas.nodes[parent].qubits:
		if link.register_id == edge.seat:
			return wid
	atlas.nodes[parent].qubits.append({"register_id": edge.seat, "child_id": wid,
		"icon_name": _word(edge.row.pole_0, edge.row.pole_1),
		"pole_0": edge.row.pole_0, "pole_1": edge.row.pole_1})
	return wid


func _follow(wid: String) -> void:
	var path: Array = []
	while atlas.nodes.has(wid) and wid not in path:
		path.push_front(wid)
		var parent = atlas.nodes[wid].get("parent_id")
		if parent == null:
			break
		wid = str(parent)
	atlas.active_path = path
	if not path.is_empty():
		atlas.root_id = path.front()


func _word(north: String, south: String) -> String:
	var registry = farm.get_node_or_null("/root/IconRegistry")
	if registry:
		var entry: Dictionary = registry.find_icon_by_pair(north, south)
		if EmojiUtil.normalize(str(entry.get("pole_0", ""))) == north and EmojiUtil.normalize(str(entry.get("pole_1", ""))) == south:
			return str(entry.get("name", north + south))
	return north + south


func on_inject(
	parent_biome_name: String,
	register_id: int,
	icon_name: String,
	pole_0: String,
	pole_1: String
) -> Dictionary:
	if atlas == null:
		return {"success": false, "error": "no_atlas"}
	var parent_wid := _address(parent_biome_name)
	if parent_wid == "":
		return {"success": false, "error": "missing_parent"}
	pole_0 = EmojiUtil.normalize(pole_0)
	pole_1 = EmojiUtil.normalize(pole_1)
	var cid: String = atlas.ensure_latent_child(parent_wid, register_id, icon_name, pole_0, pole_1)
	export_all()
	return {
		"success": true,
		"child_id": cid,
		"parent_world_id": parent_wid,
		"register_id": register_id,
		"status": "latent",
	}


func enter_icon(parent_biome_name: String, register_id: int) -> Dictionary:
	if farm == null or farm.grid == null or atlas == null:
		return {"success": false, "error": "no_farm", "message": "Farm not bound"}
	var router = _abm()
	if router == null or not farm.grid.has_biome(parent_biome_name):
		return {"success": false, "error": "no_parent", "message": "This world is unavailable."}
	var parent = farm.grid.get_biome(parent_biome_name)
	var registers = parent.quantum_computer.register_map
	if register_id < 0 or register_id >= registers.num_qubits:
		return {"success": false, "error": "no_target", "message": "Pick an icon to chart."}
	var axis: Dictionary = registers.axis(register_id)
	var north := EmojiUtil.normalize(str(axis.get("north", "")))
	var south := EmojiUtil.normalize(str(axis.get("south", "")))
	if north.is_empty() or south.is_empty() or north == south:
		return {"success": false, "error": "empty", "message": "Grow a word in this seat first."}
	var parent_id := _address(parent_biome_name)
	if parent_id.is_empty():
		return {"success": false, "error": "missing_parent", "message": "This visit has no address."}
	var target := Routes.target(parent_biome_name, register_id, north, south)
	var child: String
	if target != "":
		var opened: Dictionary = farm.open_biome(target, false)
		if not opened.get("success", false):
			return opened
		child = _address(target)
	else:
		var word := _word(north, south)
		child = atlas.ensure_latent_child(parent_id, register_id, word, north, south)
		var gate: Dictionary = atlas.can_enter(child)
		if not gate.ok:
			return {"success": false, "error": gate.error, "message": gate.message}
		var node: Dictionary = atlas.nodes[child]
		target = node.biome_name
		if not farm.grid.has_biome(target):
			var mat: Dictionary = Proc.materialize(node.seed, target, farm)
			if not mat.get("success", false):
				return mat
			var biome = mat.biome
			farm.grid.register_biome(target, biome)
			biome.grid = farm.grid
			var order: Array = router.get_biome_order()
			if target not in order:
				order.append(target)
				router.set_biome_order(order)
			farm.refresh_grid_for_biomes()
			for pos in farm.grid_config.biome_assignments:
				if farm.grid_config.biome_assignments[pos] == target:
					farm.grid.assign_plot_to_biome(pos, target)
			biome.rebuild_quantum_operators()
			if farm.biome_evolution_batcher:
				farm.biome_evolution_batcher.register_biome(biome)
	if parent_biome_name == Routes.ROOT and register_id == 5:
		router.set_slot_assignment(5, target)
	return _visit(child, target)


func _visit(wid: String, place: String) -> Dictionary:
	var router = _abm()
	router.set_active_biome(place, 0)
	if router.get_active_biome() != place:
		return {"success": false, "error": "busy", "message": "Let the current crossing finish."}
	atlas.mark_live(wid)
	_follow(wid)
	var node: Dictionary = atlas.nodes[wid]
	return {"success": true, "child_id": wid, "biome_name": place, "cost": {},
		"depth": node.depth, "poles": node.poles, "active_path": atlas.active_path.duplicate()}


func ascend() -> Dictionary:
	var leaving := ensure_root_from_active()
	if leaving == "" or atlas.active_path.size() < 2:
		return {"success": false, "error": "at_root", "message": "Already home."}
	var parent: String = atlas.active_path[-2]
	var place: String = atlas.biome_for_world(parent)
	if not farm.grid.has_biome(place):
		var opened: Dictionary = farm.open_biome(place, false)
		if not opened.get("success", false):
			return opened
	var result := _visit(parent, place)
	result["parent_world_id"] = parent
	result["left_world_id"] = leaving
	return result


func snapshot() -> Dictionary:
	if atlas == null:
		return {}
	return atlas.to_dict()


func export_all() -> Dictionary:
	if atlas == null:
		return {"ok": false, "error": "no_atlas"}
	var results: Array = []
	var r1: Dictionary = atlas.export_json_path("user://fractal_atlas.json")
	results.append(r1)
	var vitals: String = OS.get_environment("BUTLER_VITALS")
	if vitals == "":
		vitals = OS.get_environment("YURT_VITALS")
	if vitals != "":
		results.append(atlas.export_json_path(vitals.path_join("fractal_atlas.json")))
	return {"ok": true, "exports": results, "atlas": atlas.to_dict()}


func _abm():
	if Engine.get_main_loop() and Engine.get_main_loop().root:
		return Engine.get_main_loop().root.get_node_or_null("/root/ActiveBiomeManager")
	return null
