class_name MenuRegistry
extends RefCounted

## MenuRegistry - Shared source of truth for top-level menu metadata.

const TOP_LEVEL_MENUS := [
	{
		"id": "play",
		"overlay_name": "play",
		"keycode": -1,
		"key_label": "",
		"display_name": "Farm",
		"caption": "Farm",
		"description": "Return to gameplay",
		"menu_group": "play",
		"button_emoji": "🌾",
		"touch_button": false,
	},
	{
		"id": "controls",
		"overlay_name": "controls",
		"binding": "playthrough",
		"display_name": "Playthrough",
		"caption": "Story",
		"description": "Self, story, balance, guide — this run",
		"menu_group": "shell",
		"button_emoji": "📖",
		"touch_button": false,
	},
	{
		"id": "system",
		"overlay_name": "escape_menu",
		"binding": "system",
		"display_name": "System",
		"caption": "System",
		"description": "Now, save, scenarios, verbs, dev",
		"menu_group": "shell",
		"button_emoji": "⏸",
		"touch_button": false,
	},
	{
		"id": "quests",
		"overlay_name": "quests",
		"binding": "board",
		"display_name": "Quest Board",
		"caption": "Board",
		"description": "View and manage quests",
		"menu_group": "game",
		"button_emoji": "📋",
		"touch_button": true,
	},
	{
		"id": "atlas",
		"overlay_name": "atlas",
		"binding": "atlas",
		"display_name": "Knowledge Atlas",
		"caption": "Atlas",
		"description": "atoms · icons · signature · affinity",
		"menu_group": "game",
		"button_emoji": "🧪",
		"touch_button": true,
	},
	{
		"id": "biome_detail",
		"overlay_name": "biome_detail",
		"binding": "microscope",
		"display_name": "Biome Inspector",
		"caption": "Biome",
		"description": "Whole-biome view",
		"menu_group": "game",
		"button_emoji": "🌍",
		"touch_button": true,
	},
	{
		"id": "inspector",
		"overlay_name": "inspector",
		"binding": "inspector",
		"display_name": "Biome Network",
		"caption": "Network",
		"description": "Network of biomes",
		"menu_group": "game",
		"button_emoji": "🕸",
		"touch_button": true,
	},
	{
		"id": "map_meta",
		"overlay_name": "map_meta",
		"binding": "map",
		"display_name": "Biome Map",
		"caption": "Map",
		"description": "Biome x neighborhood relationships",
		"menu_group": "game",
		"button_emoji": "🗺",
		"touch_button": true,
	},
	{
		# ZXCVBNM is full; the neighborhood graph takes the adjacent "[" key.
		"id": "neighborhood_graph",
		"overlay_name": "neighborhood_graph",
		"binding": "neighborhood_graph",
		"display_name": "Neighborhood Graph",
		"caption": "Graph",
		"description": "Cluster graph of the active biome's reservoir",
		"menu_group": "game",
		"button_emoji": "🕸",
		"touch_button": true,
	},
]

const DEBUG_MENUS := [
	{
		"id": "logger",
		"overlay_name": "logger",
		"keycode": -1,
		"key_label": "",
		"display_name": "Logger Config",
		"description": "Debug overlay, intentionally unbound",
		"menu_group": "debug",
		"button_emoji": "🪵",
		"touch_button": false,
	},
]


static func get_top_level_menus() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in TOP_LEVEL_MENUS:
		entries.append(_with_binding(entry))
	return entries


static func get_menu_for_keycode(keycode: int) -> Dictionary:
	for entry in TOP_LEVEL_MENUS:
		var id := str(entry.get("binding", ""))
		if not id.is_empty() and InputBindingRegistry.keycode(id) == keycode:
			return _with_binding(entry)
	return {}


static func get_touch_button_menus() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in TOP_LEVEL_MENUS:
		if bool(entry.get("touch_button", false)):
			result.append(_with_binding(entry))
	return result


static func get_debug_menus() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in DEBUG_MENUS:
		entries.append(entry)
	return entries


static func _with_binding(entry: Dictionary) -> Dictionary:
	var id := str(entry.get("binding", ""))
	if id.is_empty():
		return entry
	return entry.merged({
		"keycode": InputBindingRegistry.keycode(id),
		"key_label": InputBindingRegistry.key_label(id),
	})
