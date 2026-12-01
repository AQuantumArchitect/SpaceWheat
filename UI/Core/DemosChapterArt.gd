extends RefCounted
## Chapter artwork reads the compiled campaign and the player's existing story record.

const Runtime = preload("res://Core/Campaign/CampaignRuntime.gd")
const Art = preload("res://UI/Core/DemosArt.gd")
const CAMPAIGN := "demos"
const PLATES := {
	"tutorial": "TheDemos",
	"first_fruits": "FirstFruits",
	"the_wheel": "TheDemos",
	"the_mill": "Millwright",
	"first_taste": "StarterForest",
	"new_voices": "Village",
	"timber": "Woodlot",
	"spring": "FreshwaterSpring",
	"two_tables": "TwoTables",
	"forest": "StarterForest",
	"mill": "Millwright",
	"island": "Village",
	"dark_teachers": "DarkTeachers",
	"village_paths": "FiveKeys",
	"the_ledger": "BloodLedger",
	"empire": "BloodLedger",
}


static func manifest() -> Dictionary:
	return PLATES.duplicate()


static func current(qm, farm, selected: String = "") -> Dictionary:
	if qm == null or farm == null or selected == "tutorial":
		return _chapter("tutorial", false)
	var known := {}
	for flag in qm.get_all_story_flags():
		var id := str(flag.get("id", ""))
		if flag.get("campaign", "") == CAMPAIGN and farm.story_flags_fired.has(id):
			known[id] = str(flag.get("chapter", ""))
	var claimed: bool = qm.has_completed_flag("island_free")
	if known.has(selected):
		return _chapter(str(known[selected]), claimed)
	# The log orders what the player witnessed. A parallel story offer or a
	# later act in the compiled table cannot reveal an unopened chapter.
	for idx in range(farm.story_log.size() - 1, -1, -1):
		var beat = farm.story_log[idx]
		if beat is Dictionary:
			var id := str(beat.get("id", "")).trim_suffix(":done")
			if known.has(id):
				return _chapter(str(known[id]), claimed)
	# Older saves may only carry flags. Use the last authored chapter they saw.
	var chapter_id := "tutorial"
	for act in Runtime.campaign(CAMPAIGN).get("acts", []):
		for row in act.get("chapters", []):
			if str(row.get("id", "")) in known.values():
				chapter_id = str(row["id"])
	return _chapter(chapter_id, claimed)


static func texture(plate: String) -> Texture2D:
	var path := Art.IMAGE_DIRECTORY + plate + ".webp"
	return load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null


static func _chapter(id: String, claimed: bool) -> Dictionary:
	for act in Runtime.campaign(CAMPAIGN).get("acts", []):
		for row in act.get("chapters", []):
			if str(row.get("id", "")) == id:
				var plate := "island_free" if id == "empire" and claimed else str(PLATES.get(id, ""))
				return {"chapter_id": id, "title": str(row["title"]), "act": str(act["title"]), "plate": plate}
	return {}
