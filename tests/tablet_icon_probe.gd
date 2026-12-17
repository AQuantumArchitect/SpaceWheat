extends SceneTree

const Names = preload("res://UI/Core/IconNames.gd")
const Layout = preload("res://UI/Managers/UILayoutManager.gd")
const Line = preload("res://UI/Widgets/GlyphLine.gd")
const Page = preload("res://UI/Widgets/GlyphPage.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	assert(Names.signature_id("TheDemos") == "👥|🌾")
	assert(Names.faction_label("The Demos") == 'The Demos "🌾👥"')
	assert(Names.english("⚖️", "💰") == "Commerce")
	assert(Names.english("💰", "⚖") == "Levy")
	assert(Names.english("👥", "🍞") == "Labor")
	assert(Names.label("👥", "🌾", true) == "👥🌾?  Subsistence")
	assert(Names.label("🌾", "👥", true) == "🌾👥?")
	assert(Names.label("🐺", "🐑") == "🐺🐑  Predation")
	assert(Names.label("🐑", "🐺") == "🐑🐺")
	for id in Names.SIGNATURES.values():
		var pair := str(id).split("|")
		assert(Names.english(pair[0], pair[1]) != "", str(id))

	var layout := Layout.new()
	layout.viewport_size = Vector2(1280, 960)
	var box := VBoxContainer.new()
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 11)
	box.add_child(label)
	var line := Line.new()
	line.font_size_override = 11
	line.set_line("|4🍞⟩⟨3🌾 1🧺|")
	box.add_child(line)
	var page := Page.new()
	page.set_sections([{"lines": [line.text()]}])
	box.add_child(page)
	var original := line.get_minimum_size()
	for screen in [Vector2(800, 600), Vector2(1024, 768)]:
		layout.tablet_ratio = Layout.tablet_scale(layout.viewport_size, screen)
		layout.apply_text_scale(box)
		layout.apply_text_scale(box)
		var scale_factor: float = screen.x / layout.viewport_size.x
		assert(line.font_px() == label.get_theme_font_size("font_size"))
		assert(line.font_px() * scale_factor >= 16)
		assert(line.get_minimum_size().x > original.x)
		assert(line.text() == "|4🍞⟩⟨3🌾 1🧺|")
		assert(page.get_node("RowBox0").custom_minimum_size.y * scale_factor >= 44)
		assert(layout.get_touch_min_size() * scale_factor >= 44)
	layout.tablet_ratio = 0.0
	layout.apply_text_scale(box)
	assert(line.get_minimum_size() == original)
	assert(label.get_theme_font_size("font_size") == 11)
	box.free()
	layout.free()
	print("TABLET_OK")
	quit()
