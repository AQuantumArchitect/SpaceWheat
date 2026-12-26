class_name FactionRegistry
extends RefCounted

## FactionRegistry: Data-driven faction management
##
## JSON-backed faction loading with indexed lookups.
## Provides O(1) lookup by emoji, name, and tag via pre-built indexes.
##
## Usage (preferred — shared cache):
##   var registry = FactionRegistry.get_shared()
##   var factions = registry.get_all()
##   var verdant = registry.get_by_name("Verdant Pulse")
##
## Tests/tools may still `FactionRegistry.new()` for isolation. Production code
## should use `get_shared()` so a single JSON parse serves the whole session.

const JSON_PATH = "res://Core/Factions/data/factions.json"
const GlyphLanguage = preload("res://Core/Story/GlyphLanguage.gd")

# Process-wide shared instance. Engine code should access via `get_shared()`.
static var _shared = null


## Return the process-wide shared registry, building it on first access.
## Use this from engine/UI code so factions.json is parsed once per session.
static func get_shared() -> FactionRegistry:
	if _shared == null:
		_shared = load("res://Core/Factions/FactionRegistry.gd").new()
	return _shared


## Drop the shared instance (forces a fresh load on next `get_shared()`).
## For tests and save-slot transitions where factions.json has changed on disk.
static func reset_shared() -> void:
	_shared = null

# Faction storage
var _factions: Array = []

# Pre-built indexes for O(1) lookup
var _emoji_index: Dictionary = {}   # emoji -> [Faction]
var _name_index: Dictionary = {}    # name -> Faction
var _tag_index: Dictionary = {}     # tag -> [Faction]
var _ring_index: Dictionary = {}    # ring -> [Faction]

var _loaded: bool = false


## ========================================
## Initialization
## ========================================

func _init():
	load_factions()


## Load all factions from JSON
func load_factions() -> bool:
	_factions.clear()
	_emoji_index.clear()
	_name_index.clear()
	_tag_index.clear()
	_ring_index.clear()

	# One JSON-load authority (slop knot #7).
	var res: Dictionary = preload("res://Core/Config/JsonFileLoader.gd").load_json(
		JSON_PATH, {"context": "FactionRegistry", "root": "array"})
	if not res.ok:
		return false
	var data = res.data

	# Load each faction
	for faction_data in data:
		var faction = Faction.from_dict(faction_data)
		_factions.append(faction)

	_build_indexes()
	_loaded = true

	return true


## Build lookup indexes for O(1) access
func _build_indexes() -> void:
	for faction in _factions:
		# Name index
		_name_index[faction.name] = faction

		# Ring index
		if not _ring_index.has(faction.ring):
			_ring_index[faction.ring] = []
		_ring_index[faction.ring].append(faction)

		# Emoji index
		for emoji in faction.cloud:
			if not _emoji_index.has(emoji):
				_emoji_index[emoji] = []
			_emoji_index[emoji].append(faction)

		# Tag index
		for tag in faction.tags:
			if not _tag_index.has(tag):
				_tag_index[tag] = []
			_tag_index[tag].append(faction)


## ========================================
## Query API
## ========================================

## Get all factions
func get_all() -> Array:
	return _factions


## A faction as the player reads it: its English name, a space, then its naming
## pair in single quotes, south pole then north pole: Debt Wardens '⛓💸'.
## Each pole is written canonical (no variation selector); the stored pair is not
## changed.
## Display only. Keys, saves, scope strings and lookups keep the bare name.
## `short` gives the quoted pair alone ('⛓💸'), for a label with no room for the
## name: a faction is its icon.
## `between` stands between the two poles: nothing, or the word joiner (U+2060,
## layout only) for a label that wraps and must hold the pair on one line.
## A name that is not a registered faction with a naming pair (a narrator's
## phrase, a blank) comes back unchanged.
static func display_name(faction_name: String, short: bool = false, between: String = "") -> String:
	var f = get_shared().get_by_name(faction_name)
	if f == null or f.name_icon_north == "" or f.name_icon_south == "":
		return faction_name
	var pair := "'%s%s%s'" % [GlyphLanguage.canonical(f.name_icon_south), between,
			GlyphLanguage.canonical(f.name_icon_north)]
	return pair if short else "%s %s" % [faction_name, pair]


## Get faction by exact name
func get_by_name(faction_name: String) -> Faction:
	return _name_index.get(faction_name, null)


## Find all factions that speak a given emoji (O(1) lookup)
func get_factions_for_emoji(emoji: String) -> Array:
	return _emoji_index.get(emoji, [])


## Get all unique emojis across all factions
func get_all_emojis() -> Array:
	return _emoji_index.keys()


## Get emoji contestation map (which factions share each emoji)
func get_emoji_contestation() -> Dictionary:
	var result: Dictionary = {}
	for emoji in _emoji_index:
		result[emoji] = []
		for faction in _emoji_index[emoji]:
			result[emoji].append(faction.name)
	return result


## ========================================
## Debug Utilities
## ========================================

## Print summary of all factions
func debug_print_all() -> void:
	print("\n========== FACTION REGISTRY ==========")
	print("Loaded: %d factions" % _factions.size())
	print("Unique emojis: %d" % _emoji_index.size())

	print("\nBy ring:")
	for ring in _ring_index:
		print("  %s: %d factions" % [ring, _ring_index[ring].size()])

	print("\nMost contested emojis:")
	var contestation = get_emoji_contestation()
	var sorted_emojis = contestation.keys()
	sorted_emojis.sort_custom(func(a, b): return contestation[a].size() > contestation[b].size())

	for i in range(min(10, sorted_emojis.size())):
		var emoji = sorted_emojis[i]
		print("  %s: %d factions" % [emoji, contestation[emoji].size()])

	print("=======================================\n")


## Validate all factions
func validate_all() -> bool:
	var all_valid = true
	for faction in _factions:
		if not faction.validate():
			all_valid = false
	return all_valid
