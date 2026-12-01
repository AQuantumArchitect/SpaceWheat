extends RefCounted
## Presentation-only names, glyphs and image resources for the Demos island.
## An entry here does not establish whether the player can see or visit a biome.

const BIOMES := {
	"TheDemos": ["The Demos", "🌾", Color("#bd915b")],
	"Village": ["Village", "👥", Color("#d09560")],
	"StarterForest": ["Starter Forest", "🌲", Color("#73aa8f")],
	"Woodlot": ["Woodlot", "🪵", Color("#ab8862")],
	"FreshwaterSpring": ["Freshwater Spring", "💧", Color("#69a9c2")],
	"BloodLedger": ["Blood Ledger", "🩸", Color("#c3787a")],
}
const IMAGE_DIRECTORY := "res://Assets/DemosUI/"


static func name_for(biome_id: String) -> String:
	return str(BIOMES[biome_id][0]) if BIOMES.has(biome_id) else biome_id.capitalize()


static func glyph_for(biome_id: String, fallback: String) -> String:
	if BIOMES.has(biome_id):
		return str(BIOMES[biome_id][1])
	return fallback if not fallback.is_empty() else "◈"


static func accent_for(biome_id: String) -> Color:
	return BIOMES[biome_id][2] if BIOMES.has(biome_id) else Color("#8b9caa")


static func texture_for(biome_id: String) -> Texture2D:
	if not BIOMES.has(biome_id) and biome_id != "island_free":
		return null
	var path := IMAGE_DIRECTORY + biome_id + ".webp"
	return load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null
