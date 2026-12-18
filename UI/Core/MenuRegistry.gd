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
		"keycode": KEY_X,
		"key_label": "X",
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
		"keycode": KEY_Z,
		"key_label": "Z",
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
		"keycode": KEY_C,
		"key_label": "C",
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
		"keycode": KEY_V,
		"key_label": "V",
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
		"keycode": KEY_B,
		"key_label": "B",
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
		"keycode": KEY_N,
		"key_label": "N",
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
		"keycode": KEY_M,
		"key_label": "M",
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
		"keycode": KEY_BRACKETLEFT,
		"key_label": "[",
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
		entries.append(entry)
	return entries


static func get_menu_for_keycode(keycode: int) -> Dictionary:
	for entry in TOP_LEVEL_MENUS:
		if int(entry.get("keycode", -1)) == keycode:
			return entry
	return {}


static func get_touch_button_menus() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in TOP_LEVEL_MENUS:
		if bool(entry.get("touch_button", false)):
			result.append(entry)
	return result


static func get_debug_menus() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in DEBUG_MENUS:
		entries.append(entry)
	return entries


# Page addresses are registry keys with an optional Surface frame. The graph
# has no frame. Keep these independent of the letter keys and their tab order.
const SHARED_PAGES := ["controls/arc", "quests/deals", "controls/guide"]
const HAT_PAGES := {
	"icon": ["controls/self", "atlas/lexicon", "atlas/affinity", "atlas/alignment", "atlas/coverage", "atlas/hints"],
	"merchant": [],
	"druid": ["biome_detail/supports", "atlas/subspace", "inspector/whole", "inspector/matrix"],
	"operator": ["quests/manifold", "inspector/bridges"],
	"spark": ["inspector/bridges"],
	# Existing readings until the time page is available.
	"ace": ["biome_detail/supports", "inspector/live"],
	"captain": ["inspector/network", "inspector/map", "map_meta/atlas", "map_meta/graph", "neighborhood_graph"],
	"demos": ["map_meta/vectors", "map_meta/eigen", "map_meta/drift", "map_meta/bits", "controls/story", "inspector/live"],
}

const PAGE_LABELS := {
	"biome_detail/supports": "Microscope",
	"inspector/map": "Selector",
	"map_meta/eigen": "Eigenstate",
	"map_meta/atlas": "Map atlas",
	"map_meta/graph": "Map graph",
}


static func pages_for_hat(hat: String) -> Array[String]:
	var pages: Array[String] = ["play"]
	pages.append_array(SHARED_PAGES)
	if hat == "merchant":
		pages.erase("quests/deals")
		pages.insert(1, "quests/deals")
	pages.append_array(HAT_PAGES.get(hat, []))
	return pages


static func page_label(page: String) -> String:
	return PAGE_LABELS.get(page, page.get_file().capitalize())


static func is_information_overlay(menu: String) -> bool:
	for entry in TOP_LEVEL_MENUS:
		if entry.overlay_name == menu:
			return entry.menu_group == "game" or menu == "controls"
	return false


static func page_step(event: InputEvent) -> int:
	if not event is InputEventKey or not event.pressed or event.echo:
		return 0
	if event.alt_pressed or event.ctrl_pressed or event.meta_pressed or event.shift_pressed:
		return 0
	match event.keycode:
		KEY_COMMA: return -1
		KEY_PERIOD: return 1
	return 0


static func read_only_hat() -> bool:
	const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
	return ToolConfig.get_current_frame() == ToolConfig.FRAME_DEMOS
