extends SceneTree
## The field draws a mark on a plot the chart holds, and on no other.
##
## Boots the real UI and renderer (as incorporation_demos_smoke does), charts the Forest and the
## Village, shows each, and reports for every bubble whether the chart holds its probe and
## whether the mark is shown. Then a player's own probe on an unheld plot, which must stay unmarked.
##
##   godot --headless --script tests/chart_held_mark_probe.gd
##
## tests/test_chart_held_probe.py runs it.


func _bubbles(field) -> Dictionary:
	var held := 0
	var marked_held := 0
	var marked_other := 0
	var glyphs: Array = []
	var classes: Array = []
	for bubble in field.rig_bubble_state():
		if bool(bubble.get("held_by_chart", false)):
			held += 1
			if bool(bubble.get("held_mark_shown", false)):
				marked_held += 1
				var g := str(bubble.get("held_mark_glyph", ""))
				var c := str(bubble.get("held_mark_class", ""))
				if g not in glyphs:
					glyphs.append(g)
				if c not in classes:
					classes.append(c)
		elif bool(bubble.get("held_mark_shown", false)):
			marked_other += 1
	return {"held": held, "marked_held": marked_held, "marked_other": marked_other,
			"glyphs": glyphs, "classes": classes}


func _show(biomes, field, biome_name: String) -> void:
	biomes.set_active_biome(biome_name)
	for _i in range(120):
		await process_frame
		if str(field.rig_field_status().get("rendering", "")) == biome_name:
			break
	for _i in range(10):
		await process_frame


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	await process_frame
	await app.start_game({"slot": -1, "scenario_id": "demos_normal", "headless": false})
	var field = app.game_root.get_node_or_null("QuantumField3D") if app.game_root != null else null
	if field == null or app.game_root.farm == null:
		print("MARK ", JSON.stringify({"field": false}))
		quit(0)
		return
	var farm = app.game_root.farm
	var biomes = root.get_node("ActiveBiomeManager")
	preload("res://tests/chart_opening.gd").charge(farm)
	for _i in range(5):
		await process_frame
	var out := {"field": true, "root": str(farm.world_tree.root_name()),
			"glyph_has_picture": EmojiRegistry.shared().has_texture(
			preload("res://Core/Story/GlyphLanguage.gd").VERBS["commit"])}
	for biome_name in [str(farm.world_tree.root_name()), "Village", "StarterForest"]:
		await _show(biomes, field, biome_name)
		out[biome_name] = _bubbles(field)
	# A player's own probe on a plot the chart does not hold: lit and attended, never marked.
	var inst = farm.instrument
	var pool = farm.terminal_pool
	var vbiome = farm.grid.get_biome("Village")
	var plain_reg := -1
	for r in range(vbiome.quantum_computer.register_map.num_qubits):
		if pool.get_terminal_for_register(r, "Village") == null:
			plain_reg = r
			break
	var att: Dictionary = {}
	if plain_reg >= 0:
		att = inst.action_attend("Village", Vector2i(plain_reg, int(farm.get_biome_row("Village"))))
	await _show(biomes, field, "Village")
	var plain_attended := 0
	var plain_marked := 0
	for bubble in field.rig_bubble_state():
		if int(bubble.get("register_id", -1)) == plain_reg and not bool(bubble.get("held_by_chart", false)) \
				and bool(bubble.get("attended", false)):
			plain_attended += 1
			if bool(bubble.get("held_mark_shown", false)):
				plain_marked += 1
	out["plain"] = {"register": plain_reg, "success": bool(att.get("success", false)),
			"attended": plain_attended, "marked": plain_marked}
	print("MARK ", JSON.stringify(out))
	quit(0)
