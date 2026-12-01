extends RefCounted

## Read the authored lesson trade and the existing quest ledger for the same
## identity on Arc, Market, Commitments, and Charge.
const MILL_SEAL = preload("res://Assets/UI/Industry/Mill.svg")


static func is_lesson(quest: Dictionary) -> bool:
	return str(quest.get("category", "")) == "TUTORIAL" \
			and quest.get("lesson_offer") is Dictionary


static func is_offer(quest: Dictionary) -> bool:
	var tag = quest.get("lesson_offer", false)
	return tag is bool and tag


static func next_step(lesson: Dictionary, quest_manager, on_charge: bool = false) -> String:
	match str(lesson.get("status", "")):
		"ready":
			return "Lesson ready · Claim [R]" if on_charge else "Lesson ready · Claim on Charge [U]"
		"active":
			var offer := QuestPipeline.lesson_offer(lesson)
			if not offer.is_empty() and quest_manager != null \
					and quest_manager.active_quests.has(offer["id"]):
				return "Contract held · Deliver on Board [C] → Commitments [U]"
			return "Lesson signed · Take the sealed offer on Board [C] → Market [Y]"
		_:
			return "Sign lesson [R] · %s" % CampaignRuntime.trade_words(lesson["lesson_offer"])


static func seal() -> TextureRect:
	var mark := TextureRect.new()
	mark.name = "MillwrightSeal"
	mark.texture = MILL_SEAL
	mark.custom_minimum_size = Vector2(18, 18)
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return mark


static func status_line(text: String) -> Label:
	var line := Label.new()
	line.name = "LessonStatus"
	line.text = text
	line.add_theme_font_size_override("font_size", 12)
	line.add_theme_color_override("font_color", UIStyleFactory.COLOR_ACCENT_GOLD)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line
