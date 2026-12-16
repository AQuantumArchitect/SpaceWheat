extends "res://tests/smoke_test_base.gd"

## charge_glyph_smoke.gd — Core/Story/ChargeGlyph.gd, headless.
##
## One sample predicate per type the campaign's charges use (all 35), each written
## three ways: met (🚦✅), unmet (🚦❌) and dark (the reading is missing, so the
## number is `?` and the light is bare 🚦). Prints `CHARGE_LINE <json>` rows for
## tests/test_charge_glyph.py, which feeds every glyph line through the reference
## parser in tests/test_glyph_language.py.

const ChargeGlyph := preload("res://Core/Story/ChargeGlyph.gd")
const PAIRS := [["🌬", "🏜"], ["💨", "🪵"], ["⚙", "🔧"]]


func _cases() -> Array:
	# [predicate, met reading, unmet reading]; the dark reading is {pairs} alone.
	return [
		[{"type": "berry_consumed_count_gte", "biome": "StarterForest", "value": 8}, {"have": 8, "met": true}, {"have": 3, "met": false}],
		[{"type": "gate_sequence_contains", "gate": "measure", "count": 1}, {"have": 2, "met": true}, {"have": 0, "met": false}],
		[{"type": "gate_sequence_contains", "gate": "spark", "count": 1}, {"have": 1, "met": true}, {"have": 0, "met": false}],
		[{"type": "gate_sequence_contains", "gate": "hadamard", "count": 1}, {"have": 1, "met": true}, {"have": 0, "met": false}],
		[{"type": "biome_evolving", "biome": "Woodlot"}, {"met": true, "pairs": PAIRS}, {"met": false}],
		[{"type": "biome_state_gte", "biome": "Village", "atom": "💨", "value": 0.12}, {"have": 0.2, "met": true, "target": 0.15, "pairs": PAIRS}, {"have": 0.08, "met": false, "target": 0.15, "pairs": PAIRS}],
		[{"type": "biome_state_lte", "biome": "Lanternfall", "atom": "📯", "value": 0.25}, {"have": 0.1, "met": true, "target": 0.25}, {"have": 0.6, "met": false, "target": 0.25}],
		[{"type": "biome_attractor_emoji_gte", "biome": "Village", "emoji": "⚙", "value": 0.4}, {"have": 0.5, "met": true}, {"have": 0.1, "met": false}],
		[{"type": "atom_in_biome", "biome": "Village", "atom": "🪵"}, {"seated": true, "p": 0.12, "met": true, "pairs": PAIRS}, {"seated": false, "met": false, "pairs": PAIRS}],
		[{"type": "icon_incorporated", "biome": "StarterForest", "north": "🦅", "south": "🐇"}, {"met": true, "pairs": PAIRS}, {"met": false, "pairs": PAIRS}],
		[{"type": "standing_gte", "faction": "Millwright's Union", "channel": "access", "value": 0.02}, {"have": 0.04, "met": true, "target": 0.02}, {"have": 0.0, "met": false, "target": 0.02}],
		[{"type": "signature_size_gte", "value": 16}, {"have": 16, "met": true}, {"have": 14, "met": false}],
		[{"type": "berry_total_phase_gte", "biome": "StarterForest", "value": 1.4}, {"have": 1.5, "met": true}, {"have": 0.3, "met": false}],
		[{"type": "coherence_fell", "from": 0.3, "to": 0.15}, {"have": 0.1, "peak": 0.4, "met": true}, {"have": 0.5, "peak": 0.4, "met": false}],
		[{"type": "coherence_at_least", "value": 0.35}, {"have": 0.4, "met": true}, {"have": 0.2, "met": false}],
		[{"type": "atom_diversity_gte", "value": 15}, {"have": 15, "met": true}, {"have": 13, "met": false}],
		[{"type": "purity_at_most", "value": 0.85}, {"have": 0.7, "met": true}, {"have": 0.95, "met": false}],
		[{"type": "gate_order", "gates": ["hadamard", "cnot"]}, {"gates": {"hadamard": 1, "cnot": 1}, "met": true}, {"gates": {"hadamard": 1, "cnot": 0}, "met": false}],
		[{"type": "gate_order", "gates": ["swap", "cnot", "swap"]}, {"gates": {"swap": 2, "cnot": 1}, "met": true}, {"gates": {"swap": 1, "cnot": 0}, "met": false}],
		[{"type": "mutual_information_at_least", "value": 1.0}, {"have": 1.2, "met": true}, {"have": 0.3, "met": false}],
		[{"type": "bridge_braids_gte", "value": 3}, {"have": 3, "met": true}, {"have": 1, "met": false}],
		[{"type": "home_biome_has_emoji", "emoji": "🍼"}, {"have": 1, "met": true}, {"have": 0, "met": false}],
		[{"type": "atom_count_gte", "biome": "Village", "value": 14}, {"have": 14, "met": true}, {"have": 13, "met": false}],
		[{"type": "soul_purity_gte", "value": 0.5}, {"have": 0.6, "met": true}, {"have": 0.2, "met": false}],
		[{"type": "biome_spectral_gap_gte", "biome": "BloodLedger", "value": 0.6}, {"have": 0.7, "met": true}, {"have": 0.2, "met": false}],
		[{"type": "biome_spectral_gap_lte", "biome": "Village", "value": 0.2}, {"have": 0.1, "met": true}, {"have": 0.5, "met": false}],
		[{"type": "biome_frozen_loops_gte", "biome": "StarterForest", "count": 2}, {"have": 2, "met": true}, {"have": 1, "met": false}],
		[{"type": "biome_loops_linked", "biome": "StarterForest", "value": 2}, {"have": 2, "met": true}, {"have": 0, "met": false}],
		[{"type": "bridge_fused_gte", "value": 1}, {"have": 1, "met": true}, {"have": 0, "met": false}],
		[{"type": "biome_loop_closed_upstairs", "biome": "StarterForest"}, {"have": 1, "met": true}, {"have": 0, "met": false}],
		[{"type": "biome_linking_valid", "biome": "StarterForest"}, {"have": 2, "met": true}, {"have": 1, "met": false}],
		[{"type": "contracts_kept_gte", "faction": "Millwright's Union", "value": 1}, {"have": 1, "met": true}, {"have": 0, "met": false}],
		[{"type": "biome_explored", "biome": "StarterForest"}, {"have": 6, "target": 6, "met": true}, {"have": 2, "target": 6, "met": false}],
		# the types with no pinned glyph form: the prose gloss, met or not
		[{"type": "active_biome_is", "biome": "StarterForest"}, {"met": true}, {"met": false}],
		[{"type": "story_flag_any", "ids": ["village_path_commons", "village_path_industrial"]}, {"met": true}, {"met": false}],
		[{"type": "spinor_read", "value": -1}, {"met": true}, {"met": false}],
		[{"type": "wilson_survived_flip"}, {"met": true}, {"met": false}],
		[{"type": "winding_changed_uncut"}, {"met": true}, {"met": false}],
	]


func _init() -> void:
	print("\n=== Charge glyph smoke ===")
	var covered := {}
	for c in _cases():
		var pred: Dictionary = c[0]
		covered[str(pred["type"])] = true
		var readings := {"met": c[1], "unmet": c[2], "dark": {"pairs": c[1].get("pairs", PAIRS) if c[1].has("pairs") else PAIRS}}
		for name in readings:
			var rd: Dictionary = readings[name]
			var out := ChargeGlyph.line(pred, rd)
			print("CHARGE_LINE " + JSON.stringify({"type": pred["type"], "case": name, "pred": pred,
					"form": out["form"], "sentence": out["sentence"], "scope": out["scope"],
					"met": out["met"], "glyphs": out["glyphs"]}))
	for t in ChargeGlyph.types():
		_check(covered.has(t), "type %s has a case" % t)
	_check(ChargeGlyph.types().size() == 35, "the table holds all 35 types", str(ChargeGlyph.types().size()))
	_check(ChargeGlyph.PROSE_TYPES.size() == 17, "the prose types")
	for t in ChargeGlyph.PROSE_TYPES:
		_check(ChargeGlyph.FORMS[t]["form"] == "prose", "%s is marked prose in the table" % t)
	# lead(): the first unmet glyph line, else the first glyph line
	var lines := [
		ChargeGlyph.line({"type": "icon_incorporated", "biome": "StarterForest", "north": "🦅", "south": "🐇"}, {"met": false}),
		ChargeGlyph.line({"type": "berry_consumed_count_gte", "biome": "StarterForest", "value": 1}, {"have": 0, "met": false}),
	]
	_check(str(ChargeGlyph.lead(lines)["sentence"]).contains("🦅") and str(ChargeGlyph.lead(lines)["sentence"]).contains("🐇"),
			"the lead line of first_breath names the word, 🦅 and 🐇")
	lines[0]["met"] = true
	_check(ChargeGlyph.lead(lines)["type"] == "berry_consumed_count_gte", "lead skips a met line for the next unmet one")
	_check(ChargeGlyph.lead([]).is_empty(), "a charge with no predicate has no lead")
	_finish("Charge glyph smoke")
