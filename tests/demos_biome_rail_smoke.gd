extends SceneTree

const Art = preload("res://UI/Core/DemosArt.gd")
const Rail = preload("res://UI/Widgets/DemosBiomeRail.gd")

var _destination := ""
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var host := Control.new()
	root.add_child(host)
	host.size = Vector2(960.0, 540.0)
	var rail := Rail.new()
	host.add_child(rail)
	rail.destination_pressed.connect(func(biome_id): _destination = biome_id)
	await process_frame

	var destinations := [
		{"name": "StarterForest", "key": "U"},
		{"name": "ProbeIsland", "key": "P", "glyph": "🌱"},
	]
	rail.set_locations("TheDemos", destinations)
	rail.layout_in_band(Vector2(102.0, 465.0))
	await process_frame

	var forest := rail.get_node("Travel_StarterForest") as Button
	var fallback := rail.get_node("Travel_ProbeIsland") as Button
	var arrival := rail.get_node("CurrentBiome") as Button
	_check(forest.accessibility_name == "Visit Starter Forest [U]", "visible slot identity")
	_check(forest.focus_mode == Control.FOCUS_ALL, "travel button keyboard focus")
	_check(arrival.mouse_filter == Control.MOUSE_FILTER_IGNORE, "arrival image passes clicks through")
	_check(rail.target_rect("StarterForest").size == forest.size, "card hit geometry")
	_check(rail.target_rect("BloodLedger") == Rect2(), "catalog does not expose future destinations")
	_check(Art.texture_for("StarterForest") != null, "pack source includes forest art")
	_check(Art.texture_for("ProbeIsland") == null, "missing art returns no texture")
	var glyph := fallback.find_children("*", "Control", true, false).filter(
		func(child): return child is EmojiDisplay
	)
	_check(glyph.size() == 1 and glyph[0].emoji == "🌱", "missing art has native glyph")
	fallback.pressed.emit()
	_check(_destination == "ProbeIsland", "travel forwards the supplied biome ID")

	rail.layout_in_band(Vector2(102.0, 154.0))
	_check(rail.target_rect("StarterForest") == Rect2(), "compact layout releases the alternate rail")
	print("Demos biome rail: %d failed" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + description)
