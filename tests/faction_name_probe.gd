extends "res://tests/smoke_test_base.gd"

## Faction display name probe (tests/test_glyph_language.py).
## Prints one FACTION_NAME <json> row per registered faction: the written name
## FactionRegistry.display_name gives it, so the test can parse it with the
## reference parser and compare it to the data.

func _init() -> void:
	var reg = load("res://Core/Factions/FactionRegistry.gd").get_shared()
	for f in reg.get_all():
		print("FACTION_NAME ", JSON.stringify({
			"name": f.name,
			"written": load("res://Core/Factions/FactionRegistry.gd").display_name(f.name),
			"joined": load("res://Core/Factions/FactionRegistry.gd").display_name(f.name, false, "\u2060")}))
	var R = load("res://Core/Factions/FactionRegistry.gd")
	_check(R.display_name("the Bath") == "the Bath", "a non-faction phrase is returned unchanged")
	_check(R.display_name("") == "", "blank stays blank")
	_check(R.display_name("orphaned_icons") == "orphaned_icons", "the catalogue entry has no naming pair")
	_finish("Faction name probe")
