extends Node


## ActiveBiomeManager - Singleton tracking which biome you stand in.
## Note: No class_name needed - accessed via autoload singleton "ActiveBiomeManager"
##
## All biomes continue to evolve in the background; this only says which one is
## displayed. Where you stand is the world tree's: Farm.stand_in is the only
## thing that moves you, and it calls _apply_active here.
##
## Keyboard (per UI/Core/KEYBOARD_GRAMMAR.md):
##   TYUIOP = the parent ring (the places that sit beside the one you stand in)
##   GHJKL; = the ring you stand in (its plots)
##   WASD   = crawl pad (W out / S in / A,D step across)
##
## Signals emitted for UI updates (background, tabs, plot display, quantum graph)

signal active_biome_changed(new_biome: String, old_biome: String)
signal biome_transition_requested(from_biome: String, to_biome: String, direction: int)

## Current active biome: empty until Farm.stand_in puts you somewhere.
var active_biome: String = ""

## Whether a transition is currently in progress (prevents rapid switching)
var _transitioning: bool = false


func _ready() -> void:
	add_to_group("active_biome_manager")


func get_active_biome() -> String:
	# Get the currently active biome name
	return active_biome


## Stand in a biome: the public name every caller uses. Where you stand is
## Farm.stand_in's to change (it refuses a place that is not charted); this
## forwards to it. With no farm there is no tree to refuse against, so the
## bare mirror applies directly.
func set_active_biome(biome_name: String, direction: int = 0) -> Dictionary:
	var farm = InstrumentLocator.resolve_active_farm_main_loop()
	if farm != null and "world_tree" in farm and farm.world_tree != null:
		var node_id: String = farm.world_tree.node_for_biome(biome_name)
		if node_id == "":
			push_warning("ActiveBiomeManager: '%s' is not part of the world tree" % biome_name)
			return {"success": false, "error": "unknown_world", "message": "No place called %s in the world" % biome_name}
		return farm.stand_in(node_id)
	return {"success": _apply_active(biome_name, direction), "biome_name": biome_name}


## The body of a move, called by Farm.stand_in and by nothing else (and by
## set_active_biome when there is no farm at all).
##
## Args:
## biome_name: Name of biome to switch to
## direction: -1 = slide left/up, 0 = instant, 1 = slide right/down
func _apply_active(biome_name: String, direction: int = 0) -> bool:
	if biome_name == active_biome:
		return true

	if _transitioning:
		return false  # Ignore if already transitioning

	var old_biome = active_biome
	active_biome = biome_name

	# Emit transition request (for animated transitions)
	if direction != 0:
		biome_transition_requested.emit(old_biome, biome_name, direction)

	# Emit change notification (for immediate updates)
	active_biome_changed.emit(biome_name, old_biome)
	return true


func set_transitioning(value: bool) -> void:
	# Called by BiomeBackground when transition starts/ends
	_transitioning = value


func reset() -> void:
	# Reset to initial state (for dev restart).
	active_biome = ""
	_transitioning = false
