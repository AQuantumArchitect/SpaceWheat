class_name PlayerProgress
extends Node

## PlayerProgress — owns persistent player state for GameStateManager.
##
## Held as a child Node on the GameStateManager autoload. Custodian of:
##   - discover_icon flow + faction-unlock detection
##   - the first 🍼: discovering it puts the run on the story shelf
##
## Signals emoji_discovered / icon_discovered / factions_unlocked live on GSM
## (forwarded) so existing listeners don't break.


const MILK_EMOJI := "🍼"
## The shelf's name for the first 🍼: the beat that asks for the milk, in the story log's
## ":done" form, so its row never writes over the one the beat left when it opened.
const MILK_SHELF_ID := "find_the_milk:done"
const MILK_SHELF_TITLE := "First 🍼"

var _gsm: Node = null
var _verbose = null


func _init(gsm: Node = null, verbose = null) -> void:
	_gsm = gsm
	_verbose = verbose
	name = "PlayerProgress"


func discover_icon(north: String, south: String) -> bool:
	# Player learns a icon (plantable qubit axis). Forwards to the active
	# Farm (canonical icon owner) and emits unlock signals via GSM.
	# Returns true iff the pair was newly added to the signature.
	var old_emojis = get_signature_emojis()

	var farm = _gsm.get_active_farm()
	var added = false
	if farm and farm.has_method("discover_icon"):
		added = farm.discover_icon(north, south)
	elif _gsm.current_state:
		for icon in _gsm.current_state.known_icons:
			if icon.get("north") == north and icon.get("south") == south:
				return false
		_gsm.current_state.known_icons.append({"north": north, "south": south})
		added = true

	if not added:
		return false

	if _verbose:
		var icon_count = get_signature_icons().size()
		_verbose.info("quest", "📖", "Discovered icon: %s/%s (signature: %d icons)" % [north, south, icon_count])

	var new_emojis = get_signature_emojis()
	for emoji in [north, south]:
		if emoji not in old_emojis:
			var newly_accessible = check_newly_accessible_factions(emoji, old_emojis, new_emojis)
			if newly_accessible.size() > 0:
				if _verbose:
					_verbose.info("quest", "🔓", "Unlocked %d new faction(s)!" % newly_accessible.size())
					for faction in newly_accessible:
						var cloud = faction.get("cloud", [])
						_verbose.info("quest", "-", "%s %s" % ["".join(cloud.slice(0, 3)), faction.get("name", "?")])

	if MILK_EMOJI in new_emojis and MILK_EMOJI not in old_emojis:
		shelve_first_milk()

	return true


func discorporate_icon(north: String, south: String) -> bool:
	# Player forgets (discorporates) a known icon. Inverse of discover_icon;
	# forwards to the active Farm (canonical owner). Returns true iff removed.
	var farm = _gsm.get_active_farm()
	var removed = false
	if farm and farm.has_method("discorporate_icon"):
		removed = farm.discorporate_icon(north, south)
	elif _gsm.current_state:
		var ki: Array = _gsm.current_state.known_icons
		if ki.size() > 1:
			for i in range(ki.size()):
				if ki[i].get("north") == north and ki[i].get("south") == south:
					ki.remove_at(i)
					removed = true
					break
	if not removed:
		return false
	if _verbose:
		_verbose.info("quest", "📖", "Discorporated icon: %s/%s (signature: %d icons)" % [north, south, get_signature_icons().size()])
	if _gsm.has_signal("icon_forgotten"):
		_gsm.emit_signal("icon_forgotten", north, south)
	return true


## A save the game makes on its own goes to the shelf, never to a slot the player saves
## to by hand. The shelf write is deferred, so it holds the whole of the act that brought
## the word.
func shelve_first_milk() -> void:
	var farm = _gsm.active_farm
	if farm == null:
		return
	_gsm.save_load.shelve_story_beat(MILK_SHELF_ID, {"display_name": MILK_SHELF_TITLE},
			farm.get_instance_id())


func check_newly_accessible_factions(_new_emoji: String, old_emojis: Array, new_emojis: Array) -> Array:
	var newly_accessible = []
	for faction in FactionDatabase.get_all():
		var faction_cloud = FactionDatabase.get_faction_cloud(faction)
		var old_overlap = FactionDatabase.get_cloud_overlap(faction_cloud.all, old_emojis)
		var new_overlap = FactionDatabase.get_cloud_overlap(faction_cloud.all, new_emojis)
		if old_overlap.is_empty() and not new_overlap.is_empty():
			newly_accessible.append(faction)
	return newly_accessible


func get_accessible_factions() -> Array:
	var accessible = []
	var known_emojis = get_signature_emojis()
	for faction in FactionDatabase.get_all():
		var faction_cloud = FactionDatabase.get_faction_cloud(faction)
		var overlap = FactionDatabase.get_cloud_overlap(faction_cloud.all, known_emojis)
		if not overlap.is_empty():
			accessible.append(faction)
	return accessible


func get_signature_icons() -> Array:
	var farm = _gsm.get_active_farm()
	if farm and farm.has_method("get_known_icons"):
		return farm.get_known_icons()
	if _gsm.current_state:
		return _gsm.current_state.known_icons.duplicate(true)
	return []


func get_signature_emojis() -> Array:
	var farm = _gsm.get_active_farm()
	if farm and farm.has_method("get_known_icons"):
		return GameState.derive_known_emojis_from_icons(farm.get_known_icons())
	if _gsm.current_state:
		return GameState.derive_known_emojis_from_icons(_gsm.current_state.known_icons)
	return []
