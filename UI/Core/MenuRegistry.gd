class_name MenuRegistry
extends RefCounted

## MenuRegistry - the one table of pages and of which hat lists them.
## TOP_LEVEL_MENUS holds only the two things that are not pages: the farm and the system menu.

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

## A page id is "<overlay>/<frame>" for a page of a multi-frame Surface, or "<overlay>" for a
## single-page overlay. <overlay> is the OverlayManager REGISTRY name (the key of
## OverlayManager.overlays) and the key of the campaign's menu unlock table
## (UIProgression.is_menu_active). It is NOT the overlay's own `overlay_name` field, which
## differs for two overlays: QubitAtlasOverlay.overlay_name = "icon" (registry "atlas") and
## BiomeInspectorOverlay.overlay_name = "biome_inspector" (registry "biome_detail").
const FARM := "play"
const PAGE_ARC := "controls/arc"
const PAGE_DEALS := "quests/deals"
const PAGE_GUIDE := "controls/guide"
const PAGE_TIME := "time"

## Every page: id -> {label, glyph, transparent?, see_through?}. A transparent page is a lens
## for keys (field keys pass through it); a see-through page is one the field shows behind.
const PAGES := {
	"controls/arc": {"label": "Arc", "glyph": "📜"},
	"quests/deals": {"label": "Deals", "glyph": "🤝"},
	"controls/guide": {"label": "Guide", "glyph": "📖"},
	"controls/self": {"label": "Self", "glyph": "👤"},
	"controls/story": {"label": "Story", "glyph": "🗞"},
	"quests/manifold": {"label": "Manifold", "glyph": "🧮"},
	"atlas/lexicon": {"label": "Lexicon", "glyph": "🔤"},
	"atlas/affinity": {"label": "Affinity", "glyph": "🧲"},
	"atlas/alignment": {"label": "Alignment", "glyph": "🧭"},
	"atlas/coverage": {"label": "Coverage", "glyph": "🗺"},
	"atlas/hints": {"label": "Hints", "glyph": "💡"},
	"atlas/subspace": {"label": "Subspace", "glyph": "🔬"},
	"biome_detail/supports": {"label": "Microscope", "glyph": "🔍", "transparent": true},
	"inspector/network": {"label": "Network", "glyph": "🕸"},
	"inspector/bridges": {"label": "Bridges", "glyph": "🌉"},
	"inspector/map": {"label": "Selector", "glyph": "🎚"},
	"inspector/live": {"label": "Live", "glyph": "📈"},
	"inspector/whole": {"label": "Whole", "glyph": "⚪"},
	"inspector/matrix": {"label": "Matrix", "glyph": "▦"},
	"map_meta/vectors": {"label": "Vectors", "glyph": "➶"},
	"map_meta/eigen": {"label": "Eigenstate", "glyph": "λ"},
	"map_meta/drift": {"label": "Drift", "glyph": "〰"},
	"map_meta/bits": {"label": "Bits", "glyph": "⊡"},
	"map_meta/atlas": {"label": "Map atlas", "glyph": "🗺"},
	"map_meta/graph": {"label": "Map graph", "glyph": "🕸"},
	"neighborhood_graph": {"label": "Neighborhood graph", "glyph": "🕸"},
	"time": {"label": "Time", "glyph": "⏳", "see_through": true},
}

## The pages every hat lists, ahead of its own.
const SHARED_PAGES := [PAGE_ARC, PAGE_DEALS, PAGE_GUIDE]
## Hat id -> its own pages. A hat that names a shared page moves it to the front of the shared
## block (the Merchant's Deals). A new page is one row in PAGES and one entry here.
const HAT_PAGES := {
	"icon": ["controls/self", "atlas/lexicon", "atlas/affinity", "atlas/alignment", "atlas/coverage", "atlas/hints"],
	"merchant": [PAGE_DEALS],
	"druid": ["biome_detail/supports", "atlas/subspace", "inspector/whole", "inspector/matrix"],
	"operator": ["quests/manifold", "inspector/bridges"],
	"spark": ["inspector/bridges"],
	"ace": [PAGE_TIME],
	"captain": ["inspector/network", "inspector/map", "map_meta/atlas", "map_meta/graph", "neighborhood_graph"],
	"demos": ["map_meta/vectors", "map_meta/eigen", "map_meta/drift", "map_meta/bits", "controls/story", "inspector/live"],
}

## The keys that step through the worn hat's pages.
const STEP_NEXT_KEY := "."
const STEP_PREV_KEY := ","


## The farm, then the hat's list: the shared pages it names itself, the other shared pages,
## then its own.
static func pages_for_hat(hat: String) -> Array[String]:
	var own: Array = HAT_PAGES.get(hat, [])
	var pages: Array[String] = [FARM]
	for page in own:
		if page in SHARED_PAGES:
			pages.append(str(page))
	for page in SHARED_PAGES:
		if not (page in own):
			pages.append(str(page))
	for page in own:
		if not (page in SHARED_PAGES):
			pages.append(str(page))
	return pages


static func page_overlay(page: String) -> String:
	return page.get_slice("/", 0)


static func page_frame(page: String) -> String:
	return page.get_slice("/", 1) if page.contains("/") else ""


static func page_label(page: String) -> String:
	return str(PAGES.get(page, {}).get("label", ""))


static func page_glyph(page: String) -> String:
	return str(PAGES.get(page, {}).get("glyph", ""))


static func is_page(page: String) -> bool:
	return PAGES.has(page)


static func is_page_overlay(registry_name: String) -> bool:
	for page in PAGES:
		if page_overlay(page) == registry_name:
			return true
	return false


static func is_transparent(page: String) -> bool:
	return bool(PAGES.get(page, {}).get("transparent", false))


static func is_see_through(page: String) -> bool:
	return bool(PAGES.get(page, {}).get("see_through", false))


## A route is a page id, or a door that lands on one: "commitments[:<qid>]",
## "commitments_history" and "supply:<emoji>" are Deals. "" for anything else.
static func page_for_route(route: String) -> String:
	if is_page(route):
		return route
	if route.begins_with("commitments") or route.begins_with("supply:"):
		return PAGE_DEALS
	return ""


## -1, 0 or +1 for a key event: the step keys, unmodified, not a repeat.
static func page_step(event: InputEvent) -> int:
	if not event is InputEventKey or not event.pressed or event.echo:
		return 0
	if event.alt_pressed or event.ctrl_pressed or event.meta_pressed or event.shift_pressed:
		return 0
	if event.keycode == InputBindingRegistry.get_keycode_for_label(STEP_NEXT_KEY):
		return 1
	if event.keycode == InputBindingRegistry.get_keycode_for_label(STEP_PREV_KEY):
		return -1
	return 0


static func get_top_level_menus() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in TOP_LEVEL_MENUS:
		entries.append(entry)
	return entries


## The system menu's key as a hint spells it.
static func system_menu_key_label() -> String:
	for entry in TOP_LEVEL_MENUS:
		if str(entry.get("id", "")) == "system":
			return str(entry.get("key_label", ""))
	return ""


static func get_menu_for_keycode(keycode: int) -> Dictionary:
	for entry in TOP_LEVEL_MENUS:
		if int(entry.get("keycode", -1)) == keycode:
			return entry
	return {}


static func get_debug_menus() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in DEBUG_MENUS:
		entries.append(entry)
	return entries
