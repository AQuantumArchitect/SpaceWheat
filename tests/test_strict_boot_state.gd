#!/usr/bin/env -S godot --headless -s
extends SceneTree

## The boot takes its places from the world tree. A new game boots the root and the
## places charted at boot, and the old unlocked_biomes list on it is not read. A version
## 11 save names its charted places in that list: a name the world has no row for is not
## a boot failure (it is closed with its payout once the state is applied), and where the
## save stood is only honoured when that place is charted.


func _init() -> void:
	call_deferred("_run")


func _state(unlocked: Array, active: String, version: int = 11):
	var state = root.get_node("/root/GameStateManager").save_load.new_game()
	state.save_version = version
	state.unlocked_biomes.assign(unlocked)
	state.active_biome_name = active
	return state


func _boot(boot_manager: Node, state) -> Dictionary:
	var gsm = root.get_node("/root/GameStateManager")
	var farm = gsm.session_lifecycle.create_farm()
	await gsm.session_lifecycle.await_farm_ready(farm)
	var result: Dictionary = boot_manager.boot_initial_biomes(farm, state)
	var names: Array = farm.grid.get_biome_names().duplicate()
	names.sort()
	var standing := ""
	if farm.world_tree != null:
		standing = str(farm.world_tree.nodes[farm.world_tree.current()].get("name", ""))
	var unplaced: Array = farm.world_tree.unplaced.duplicate() if farm.world_tree != null else []
	farm.queue_free()
	await process_frame
	return {"result": result, "names": names, "standing": standing, "unplaced": unplaced}


func _run() -> void:
	var boot_manager = root.get_node_or_null("/root/BootManager")
	if boot_manager == null:
		printerr("BootManager autoload missing")
		quit(2)
		return
	var boot_set: Array = ["StarterForest", "TheDemos", "Village"]

	var empty = await _boot(boot_manager, _state([], ""))
	if not bool(empty.result.get("success", false)) or empty.names != boot_set or empty.standing != "TheDemos":
		printerr("an empty state must boot the root and the boot places standing in the root: %s" % str(empty))
		quit(3)
		return

	var v12 = await _boot(boot_manager, _state(["Woodlot"], "Woodlot", GameState.CURRENT_SAVE_VERSION))
	if v12.names != boot_set or v12.standing != "TheDemos":
		printerr("a version 12 state's unlocked_biomes is not read: %s" % str(v12))
		quit(7)
		return

	var unknown = await _boot(boot_manager, _state(["NoSuchBiome"], "NoSuchBiome"))
	if not bool(unknown.result.get("success", false)) or unknown.names != boot_set or unknown.unplaced != ["NoSuchBiome"]:
		printerr("a name with no row must be kept aside, not fail the boot: %s" % str(unknown))
		quit(4)
		return

	var uncharted = await _boot(boot_manager, _state(["StarterForest"], "Woodlot"))
	if uncharted.standing != "TheDemos":
		printerr("a state standing in an uncharted place stands in the root: %s" % str(uncharted))
		quit(5)
		return

	var village = await _boot(boot_manager, _state(["Village"], "Village"))
	if village.standing != "Village":
		printerr("a state standing in a charted place stands there: %s" % str(village))
		quit(6)
		return

	print("strict boot state ok")
	quit(0)
