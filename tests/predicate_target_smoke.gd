extends "res://tests/smoke_test_base.gd"

## Pin the gloss↔target coupling in PredicateGloss: the prose summary() speaks
## and the machine key target() returns live in ONE table, and this smoke is
## the compiler for that claim — for every hat/gate-kind TARGETS entry, the
## summary prose must name the digit target() resolves; menu kinds must name
## their surface letter. A prose edit that drops the key, or a TARGETS entry
## pointing at a frame the prose doesn't teach, fails here instead of shipping
## a spotlight that pulses one key while the text says another.
##
## Run: godot --headless --path . --script tests/predicate_target_smoke.gd

const PredicateGloss := preload("res://Core/Quests/PredicateGloss.gd")

## One representative predicate per TARGETS type (authored field shapes).
const SAMPLES := {
	"berry_consumed_count_gte": {"type": "berry_consumed_count_gte", "biome": "Village", "value": 3},
	"berry_total_phase_gte":    {"type": "berry_total_phase_gte", "biome": "Village", "value": 12.5},
	"signature_size_gte":       {"type": "signature_size_gte", "value": 3},
	"signature_growth_gte":     {"type": "signature_growth_gte", "value": 1},
	"atom_count_gte":           {"type": "atom_count_gte", "biome": "Village", "value": 12},
	"atom_in_biome":            {"type": "atom_in_biome", "biome": "Village", "atom": "💧"},
	"atom_diversity_gte":       {"type": "atom_diversity_gte", "value": 18},
	"frozen_loops_gte":         {"type": "frozen_loops_gte", "count": 1},
	"biome_frozen_loops_gte":   {"type": "biome_frozen_loops_gte", "biome": "Village", "count": 2},
	"standing_gte":             {"type": "standing_gte", "faction": "Hearth Keepers", "channel": "trust", "value": 0.15},
	"biome_spectral_gap_gte":   {"type": "biome_spectral_gap_gte", "biome": "BloodLedger", "value": 0.6},
	"biome_spectral_gap_lte":   {"type": "biome_spectral_gap_lte", "biome": "Village", "value": 0.55},
	"gate_sequence_contains":   {"type": "gate_sequence_contains", "gate": "hadamard", "count": 3},
	"biome_evolving":           {"type": "biome_evolving", "biome": "BloodLedger"},
	"active_biome_is":          {"type": "active_biome_is", "biome": "Village"},
	"biome_explored":           {"type": "biome_explored", "biome": "Village"},
	"icon_incorporated":        {"type": "icon_incorporated", "biome": "StarterForest", "north": "🦅", "south": "🐇"},
	"home_biome_has_emoji":     {"type": "home_biome_has_emoji", "emoji": "🍼"},
	# What Turns (gauge/holonomy):
	"biome_betti_gte":          {"type": "biome_betti_gte", "biome": "StarterForest", "count": 1},
	"biome_loop_closed_upstairs": {"type": "biome_loop_closed_upstairs", "biome": "StarterForest"},
	"biome_linking_valid":      {"type": "biome_linking_valid", "biome": "StarterForest"},
	"wilson_survived_flip":     {"type": "wilson_survived_flip"},
	"spinor_read":              {"type": "spinor_read", "value": -1},
	"winding_changed_uncut":    {"type": "winding_changed_uncut"},
	"soul_purity_gte":          {"type": "soul_purity_gte", "value": 0.55},
}


const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Predicate gloss↔target coupling smoke ===")

	_check(SAMPLES.keys().size() == PredicateGloss.TARGETS.keys().size()
			and SAMPLES.keys().all(func(k): return PredicateGloss.TARGETS.has(k)),
			"every TARGETS type has a sample here (extend SAMPLES with the table)")

	for t in PredicateGloss.TARGETS:
		var pred: Dictionary = SAMPLES.get(t, {})
		var spec: Dictionary = PredicateGloss.TARGETS[t]
		var kind := str(spec.get("kind", ""))
		var tgt := PredicateGloss.target(pred)
		var prose := PredicateGloss.summary(pred, null)
		_check(prose != str(t) and prose != "", "%s is said in words, not by its id" % t, prose)
		match kind:
			"hat", "gate":
				var key := str(tgt.get("key", ""))
				_check(key != "", "%s resolves a hat digit" % t, str(tgt))
				_check(prose.contains("(%s)" % key),
						"%s prose names its digit (%s)" % [t, key], "prose: %s" % prose)
			"page":
				# Deals is on every hat: one step key. The Microscope is the Druid's
				# alone, so under another hat the Druid's key comes first.
				var page := str(spec.get("page", ""))
				var want := MenuRegistry.STEP_NEXT_KEY if page in MenuRegistry.SHARED_PAGES \
						else ToolConfig.hat_key("druid")
				_check(str(tgt.get("key", "")) == want,
						"%s resolves the key toward %s" % [t, page], str(tgt))
				_check(prose.contains(str(MenuRegistry.PAGES[page]["label"])),
						"%s prose names its page" % t, "prose: %s" % prose)
			"biome":
				_check(str(tgt.get("key", "")) == "" and str(tgt.get("biome", "")) != "",
						"%s carries the biome with no key (honest focus-only target)" % t, str(tgt))

	# Structured passthrough: the fork's gate carries its biome AND atom.
	var fork := PredicateGloss.target(SAMPLES["atom_in_biome"])
	_check(fork.get("biome", "") == "Village" and fork.get("atom", "") == "💧",
			"atom_in_biome target carries biome + atom", str(fork))

	# Grow lives on the Captain: the plant ask points there, not at Icon.
	var home := PredicateGloss.target(SAMPLES["home_biome_has_emoji"])
	_check(str(home.get("key", "")) == ToolConfig.hat_key(ToolConfig.hat_for_action("inject_icon")),
			"a plant-at-home ask points at the hat that carries Grow", str(home))
	var inc := PredicateGloss.summary(SAMPLES["icon_incorporated"], null)
	_check(inc.contains("🦅/🐇"), "an incorporate ask names its word", inc)

	# Entangling gates route to the Operator hat, not Druid.
	var cnot := PredicateGloss.target({"type": "gate_sequence_contains", "gate": "cnot", "count": 1})
	var druid := PredicateGloss.target(SAMPLES["gate_sequence_contains"])
	_check(cnot.get("key", "") != druid.get("key", ""),
			"cnot and hadamard resolve different hats", "%s vs %s" % [cnot, druid])

	# What Turns compass verbs must spotlight the Operator hat — not stay {}.
	var flip := PredicateGloss.target({"type": "gate_sequence_contains", "gate": "gauge_flip", "count": 3})
	_check(str(flip.get("key", "")) != "",
			"gauge_flip resolves a hat digit (Lesson II spotlight)", str(flip))
	_check(str(flip.get("key", "")) == str(cnot.get("key", "")),
			"gauge_flip and cnot share the Operator hat", "%s vs %s" % [flip, cnot])

	# No-table types stay honestly dark.
	_check(PredicateGloss.target({"type": "story_flag_set", "id": "x"}).is_empty(),
			"types outside TARGETS return {} (no guessing)")

	_finish("predicate target smoke")
