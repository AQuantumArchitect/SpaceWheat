extends SceneTree

## verb_glyph_smoke.gd — Core/Story/VerbGlyph.gd over every verb ToolConfig carries, headless,
## no boot. Prints one VERB_GLYPH row per verb for tests/test_verb_chips.py, which feeds each
## string through the reference parser of tests/test_glyph_language.py.

const VerbGlyph := preload("res://Core/Story/VerbGlyph.gd")


func _init() -> void:
	var poles := ["🌾", "🐺"]
	for verb in VerbGlyph.tool_config_verbs():
		var row := {
			"verb": verb,
			"has_entry": VerbGlyph.has_entry(verb),
			"operator": VerbGlyph.is_operator(verb),
			"plot": bool(VerbGlyph.entry(verb).get("plot", false)),
			"unavailable_null": VerbGlyph.is_unavailable(verb, []),
			"unavailable_plot": VerbGlyph.is_unavailable(verb, poles),
			"poles": VerbGlyph.operator_text(verb, poles),
			"null": VerbGlyph.operator_text(verb, []),
			"banked": VerbGlyph.operator_text(verb, poles, {"🐺": 3}),
			"line": VerbGlyph.chip_line(verb, poles, {"🍞": 1, "🧺": 2}),
			"line_null": VerbGlyph.chip_line(verb, [], {"🍞": 1}),
			"line_free": VerbGlyph.chip_line(verb, poles, {}),
		}
		print("VERB_GLYPH ", JSON.stringify(row))
	print("VERB_GLYPH_DONE")
	quit()
