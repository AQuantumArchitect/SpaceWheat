extends RefCounted
## Compact illustrated heading that leaves Arc's native rows and inputs in place.

const ChapterArt = preload("res://UI/Core/DemosChapterArt.gd")


static func build(chapter: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.name = "DemosChapterCard"
	card.set_meta("chapter_id", str(chapter.get("chapter_id", "")))
	card.set_meta("plate", str(chapter.get("plate", "")))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("#181d26")
	frame.border_color = Color("#645036")
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(6)
	frame.content_margin_left = 5
	frame.content_margin_top = 5
	frame.content_margin_right = 10
	frame.content_margin_bottom = 5
	card.add_theme_stylebox_override("panel", frame)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var image := TextureRect.new()
	image.name = "ChapterTexture"
	image.custom_minimum_size = Vector2(126, 50)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.texture = ChapterArt.texture(str(chapter.get("plate", "")))
	image.visible = image.texture != null
	row.add_child(image)

	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(words)
	var act := Label.new()
	act.text = str(chapter.get("act", ""))
	act.add_theme_font_size_override("font_size", 12)
	act.add_theme_color_override("font_color", Color("#b8a481"))
	words.add_child(act)
	var title := Label.new()
	title.name = "ChapterTitle"
	title.text = str(chapter.get("title", ""))
	title.add_theme_color_override("font_color", Color("#f8dfad"))
	title.add_theme_font_size_override("font_size", 18)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(title)
	return card
