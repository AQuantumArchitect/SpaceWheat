extends RefCounted

## ChargeGlyph — one predicate and its live reading, as one line of the glyph
## language (docs/GLYPH_LANGUAGE.md §12 to §16; docs/design/ARC_CHARGE_STRUCTURE.md §3).
##
## `line(pred, reading)` is pure and static: no scene tree, no autoloads, no state,
## no RNG. The reading is plain values, so the same inputs write the same line.
## `read(pred, qm, farm)` gathers a reading from the live game; it only looks, it
## never measures or changes anything.
##
## What a line says:
##   quantum   a bra with a threshold under its biome scope
##             `spacewheat/Village@4ed9  ⟨💨| ≥ [.12]  now [.08]  🚦`
##   ledger    a count line under a `ledger/` scope
##             `ledger/StarterForest@a1b2  🍓×3 ≥ 🍓×8  🚦`
##   a word    `icon_incorporated` names the word it asks for
##             `spacewheat/StarterForest@c3d4  |🦅 🐇⟩⟨✨|  🚦`
##   the light 🚦✅ met, 🚦❌ not met, 🚦 dark. Dark is never zero: a register nobody
##             has measured, or a cache with no value yet, writes `now 💨?` or `×?`.
##
## Every glyph line this module writes parses with the reference parser in
## tests/test_glyph_language.py (the block forms, `parse_form`). Where that grammar
## has no clause for a quantity, the quantity is a count in hundredths (the
## language's resolution, `GlyphLanguage.fmt_number`): `🗝×2` is 0.02. Five types
## have no honest glyph form and are written as their prose gloss (PROSE_TYPES);
## nothing is forced.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const PredicateGloss := preload("res://Core/Quests/PredicateGloss.gd")

const FORM_GLYPH := "glyph"
const FORM_PROSE := "prose"
const BERRY := "🍓"
const ATOM := "🌱"
const WORLD := "🌐"
const SIGNATURE := "✨"
const GAP := "📏"
const PURITY := "⚪"
const COHERENCE := "🟰"
const TIE := "🪢"
const LOOP := "➰"
const BRIDGE := "➿"
const FUSE := "∇"
const ATTEND := "❔"
const COMMIT := "📌"

## The five predicate types with no honest glyph form. Each is a receipt that
## something happened, or where you stand, or the branch choice itself: none is a
## reading of a register or a count. Written as PredicateGloss.summary.
const PROSE_TYPES := [
	"active_biome_is",       # where you stand is not a reading
	"story_flag_any",        # it is the branch charge itself
	"spinor_read",           # a receipt
	"wilson_survived_flip",  # a receipt
	"winding_changed_uncut", # a receipt
]

## Every predicate type the campaign's charges use (33 in beats, plus the two the
## lessons add), the form each is written in, and the unit when it is not 1.
const FORMS := {
	"berry_consumed_count_gte":    {"form": "glyph", "kind": "ledger", "says": "🍓×have ≥ 🍓×need"},
	"gate_sequence_contains":      {"form": "glyph", "kind": "ledger", "says": "verb×have ≥ verb×need under ledger/gates"},
	"biome_evolving":              {"form": "glyph", "kind": "scope", "says": "the biome scope, lit once it is loaded"},
	"biome_state_gte":             {"form": "glyph", "kind": "quantum", "says": "⟨atom| ≥ [fire target]  now [reading]"},
	"biome_state_lte":             {"form": "glyph", "kind": "quantum", "says": "⟨atom| ≤ [fire target]  now [reading]"},
	"biome_attractor_emoji_gte":   {"form": "glyph", "kind": "quantum", "says": "⟨emoji| ≥ [.4~]  now [.1~] (a forecast)"},
	"atom_in_biome":               {"form": "glyph", "kind": "quantum", "says": "[p]|atom⟩ once seated, atom? while it is not"},
	"icon_incorporated":           {"form": "glyph", "kind": "quantum", "says": "|north south⟩⟨✨|, the word it asks for"},
	"standing_gte":                {"form": "glyph", "kind": "ledger", "unit": "hundredths", "says": "channel×have ≥ channel×need"},
	"signature_size_gte":          {"form": "glyph", "kind": "ledger", "says": "✨×have ≥ ✨×need"},
	"berry_total_phase_gte":       {"form": "glyph", "kind": "ledger", "unit": "hundredths of a radian", "says": "➰×have ≥ ➰×need"},
	"coherence_fell":              {"form": "glyph", "kind": "ledger", "unit": "hundredths", "says": "🟰×peak ≥ 🟰×from  🟰×now ≤ 🟰×to"},
	"coherence_at_least":          {"form": "glyph", "kind": "ledger", "unit": "hundredths", "says": "🟰×now ≥ 🟰×need"},
	"atom_diversity_gte":          {"form": "glyph", "kind": "ledger", "says": "🌐×have ≥ 🌐×need (distinct poles, all biomes)"},
	"purity_at_most":              {"form": "glyph", "kind": "ledger", "unit": "hundredths", "says": "⚪×now ≤ ⚪×limit"},
	"gate_order":                  {"form": "glyph", "kind": "ledger", "says": "each gate of the word: verb×have ≥ verb×owed (the order is in the gloss)"},
	"mutual_information_at_least": {"form": "glyph", "kind": "ledger", "unit": "hundredths of a bit", "says": "🪢×now ≥ 🪢×need, ? until the MI cache fills"},
	"bridge_braids_gte":           {"form": "glyph", "kind": "ledger", "says": "➿×have ≥ ➿×need"},
	"home_biome_has_emoji":        {"form": "glyph", "kind": "ledger", "says": "emoji×seats ≥ emoji×1 under ledger/home"},
	"atom_count_gte":              {"form": "glyph", "kind": "ledger", "says": "🌱×have ≥ 🌱×need"},
	"soul_purity_gte":             {"form": "glyph", "kind": "ledger", "unit": "hundredths", "says": "⚪×now ≥ ⚪×need under ledger/soul"},
	"biome_spectral_gap_gte":      {"form": "glyph", "kind": "ledger", "unit": "hundredths", "says": "📏×gap ≥ 📏×need"},
	"biome_spectral_gap_lte":      {"form": "glyph", "kind": "ledger", "unit": "hundredths", "says": "📏×gap ≤ 📏×limit"},
	"biome_frozen_loops_gte":      {"form": "glyph", "kind": "ledger", "says": "➰×banked ≥ ➰×need"},
	"biome_loops_linked":          {"form": "glyph", "kind": "ledger", "says": "🪢×winding ≥ 🪢×need"},
	"bridge_fused_gte":            {"form": "glyph", "kind": "ledger", "says": "∇×have ≥ ∇×need"},
	"biome_loop_closed_upstairs":  {"form": "glyph", "kind": "ledger", "says": "➰×closed lifts ≥ ➰×1"},
	"biome_linking_valid":         {"form": "glyph", "kind": "ledger", "says": "🪢×closed lifts ≥ 🪢×2"},
	"contracts_kept_gte":          {"form": "glyph", "kind": "ledger", "says": "📌×kept ≥ 📌×need"},
	"biome_explored":              {"form": "glyph", "kind": "ledger", "says": "❔×attended ≥ ❔×plots"},
	"active_biome_is":             {"form": "prose", "why": "where you stand is not a reading"},
	"story_flag_any":              {"form": "prose", "why": "it is the branch charge itself"},
	"spinor_read":                 {"form": "prose", "why": "a receipt that something happened"},
	"wilson_survived_flip":        {"form": "prose", "why": "a receipt that something happened"},
	"winding_changed_uncut":       {"form": "prose", "why": "a receipt that something happened"},
}

## Channel of a standing, as one glyph (ledger counts need an emoji).
const CHANNEL_GLYPH := {
	"trust": "🤝", "debt": "🧾", "attention": "👁", "access": "🗝",
	"legitimacy": "👑", "entanglement": "🪢",
}

## A gate as its verb (docs/GLYPH_LANGUAGE.md §7), where the verb is an emoji the
## counts grammar takes. A gate with no verb is written under its own name, with
## 📌 (a thing done and kept) as the thing counted.
const GATE_GLYPH := {
	"measure": "❗", "batch_strike": "❗", "attend": "❔", "pop": "📌", "batch_gather": "📌",
	"reap": "→", "inject_icon": "✨", "plant": "✨", "hadamard": "⤵",
	"bell": "∇", "cnot": "∇", "cz": "∇", "swap": "↩",
}


static func is_prose(type: String) -> bool:
	return type in PROSE_TYPES or not FORMS.has(type)


## The 35 types the table covers.
static func types() -> Array:
	return FORMS.keys()


# --- the line ----------------------------------------------------------------------

## One predicate and its reading → {form, type, sentence, scope, glyphs, met}.
## `sentence` is the whole line (scope included) for a glyph form, and the prose
## gloss for a prose form.
##
## reading (every key optional; a missing or non-number value is dark):
##   met      true / false / null     the light
##   target   the number the predicate fires at (fire target; need)
##   have     the live count or reading (now)
##   pairs    [[north, south], …]     the biome's poles, for its scope tag
##   loaded   bool                    the biome has a register file
##   seated   bool, p                 atom_in_biome: the word is a register, and its marginal
##   peak     coherence_fell: the high-water mark
##   gates    {gate: have}            gate_order
##   prose    String                  the gloss for a prose form
static func line(pred: Dictionary, reading: Dictionary = {}) -> Dictionary:
	var t := str(pred.get("type", ""))
	var met = reading.get("met", null)
	if is_prose(t):
		var prose := str(reading.get("prose", ""))
		if prose == "":
			prose = PredicateGloss.summary(pred, null)
		return {"form": FORM_PROSE, "type": t, "sentence": prose, "scope": "", "glyphs": [], "met": met}
	var biome := str(pred.get("biome", ""))
	var have = reading.get("have", null)
	var target = reading.get("target", pred.get("value", null))
	match t:
		"berry_consumed_count_gte":
			return _ledger(t, biome, [BERRY], [_cmp(BERRY, have, ">=", target)], met)
		"gate_sequence_contains":
			var gate := str(pred.get("gate", "")).strip_edges().to_lower()
			var g := str(GATE_GLYPH.get(gate, ""))
			var need = pred.get("count", 1)
			if g == "":
				return _ledger(t, "gate " + gate, [COMMIT], [_cmp(COMMIT, have, ">=", need)], met)
			return _ledger(t, "gates", [g], [_cmp(g, have, ">=", need)], met)
		"gate_order":
			var word: Array = pred.get("gates", [])
			var owed := {}
			for gn in word:
				var key := str(gn).strip_edges().to_lower()
				owed[key] = int(owed.get(key, 0)) + 1
			var have_by: Dictionary = reading.get("gates", {})
			var fields: Array = []
			var clauses: Array = []
			for key in owed:
				var gg := str(GATE_GLYPH.get(key, COMMIT))
				if gg not in fields:
					fields.append(gg)
				clauses.append(_cmp(gg, have_by.get(key, null), ">=", owed[key]))
			return _ledger(t, "gates", fields, clauses, met)
		"biome_evolving":
			return _scoped(t, biome, reading, [], [], met)
		"biome_state_gte", "biome_state_lte":
			var atom := str(pred.get("atom", ""))
			var op := ">=" if t == "biome_state_gte" else "<="
			var kind := "measured" if _num(have) else "dark"
			var th := GlyphLanguage.threshold(atom, op, _f(target), have, kind)
			return _scoped(t, biome, reading, [th], [atom], met)
		"biome_attractor_emoji_gte":
			var emo := str(pred.get("emoji", ""))
			var kind2 := "forecast"
			var th2 := GlyphLanguage.threshold(emo, ">=", _f(target), have, kind2)
			return _scoped(t, biome, reading, [th2], [emo], met)
		"atom_in_biome":
			var word := str(pred.get("atom", ""))
			if bool(reading.get("seated", false)) and _num(reading.get("p", null)):
				return _scoped(t, biome, reading,
						[GlyphLanguage.corner_population([word], float(reading.get("p")))], [word], met)
			return _scoped(t, biome, reading, [GlyphLanguage.dark(word)], [word], met)
		"icon_incorporated":
			var north := str(pred.get("north", ""))
			var south := str(pred.get("south", ""))
			return _scoped(t, biome, reading, [GlyphLanguage.operator([north, south], SIGNATURE)],
					[north, south, SIGNATURE], met)
		"standing_gte":
			var ch := str(pred.get("channel", "trust"))
			var cg := str(CHANNEL_GLYPH.get(ch, "🤝"))
			return _ledger(t, str(pred.get("faction", "")), [cg],
					[_cmp(cg, _hund(have), ">=", _hund(target))], met)
		"signature_size_gte":
			return _ledger(t, "signature", [SIGNATURE], [_cmp(SIGNATURE, have, ">=", target)], met)
		"berry_total_phase_gte":
			return _ledger(t, biome + " phase", [LOOP],
					[_cmp(LOOP, _hund(have), ">=", _hund(target))], met)
		"coherence_fell":
			var from = pred.get("from", 0.3)
			var to = pred.get("to", 0.15)
			return _ledger(t, "coherence", [COHERENCE], [
				_cmp(COHERENCE, _hund(reading.get("peak", null)), ">=", _hund(from)),
				_cmp(COHERENCE, _hund(have), "<=", _hund(to))], met)
		"coherence_at_least":
			return _ledger(t, "coherence", [COHERENCE],
					[_cmp(COHERENCE, _hund(have), ">=", _hund(target))], met)
		"purity_at_most":
			return _ledger(t, "purity", [PURITY],
					[_cmp(PURITY, _hund(have), "<=", _hund(target))], met)
		"mutual_information_at_least":
			return _ledger(t, "MI", [TIE],
					[_cmp(TIE, _hund(have), ">=", _hund(target))], met)
		"atom_diversity_gte":
			return _ledger(t, "world", [WORLD], [_cmp(WORLD, have, ">=", target)], met)
		"atom_count_gte":
			return _ledger(t, biome, [ATOM], [_cmp(ATOM, have, ">=", target)], met)
		"soul_purity_gte":
			return _ledger(t, "soul", [PURITY],
					[_cmp(PURITY, _hund(have), ">=", _hund(target))], met)
		"biome_spectral_gap_gte":
			return _ledger(t, biome + " gap", [GAP],
					[_cmp(GAP, _hund(have), ">=", _hund(target))], met)
		"biome_spectral_gap_lte":
			return _ledger(t, biome + " gap", [GAP],
					[_cmp(GAP, _hund(have), "<=", _hund(target))], met)
		"bridge_braids_gte":
			return _ledger(t, "bridges", [BRIDGE],
					[_cmp(BRIDGE, have, ">=", pred.get("value", 1))], met)
		"bridge_fused_gte":
			return _ledger(t, "bridges", [FUSE],
					[_cmp(FUSE, have, ">=", pred.get("value", 1))], met)
		"biome_frozen_loops_gte":
			return _ledger(t, biome + " loops", [LOOP],
					[_cmp(LOOP, have, ">=", pred.get("count", 1))], met)
		"biome_loops_linked":
			return _ledger(t, biome + " linked", [TIE],
					[_cmp(TIE, have, ">=", pred.get("value", 1))], met)
		"biome_loop_closed_upstairs":
			return _ledger(t, biome + " lift", [LOOP], [_cmp(LOOP, have, ">=", 1)], met)
		"biome_linking_valid":
			return _ledger(t, biome + " linking", [TIE], [_cmp(TIE, have, ">=", 2)], met)
		"contracts_kept_gte":
			return _ledger(t, str(pred.get("faction", "")), [COMMIT],
					[_cmp(COMMIT, have, ">=", pred.get("value", 1))], met)
		"biome_explored":
			return _ledger(t, biome + " explored", [ATTEND], [_cmp(ATTEND, have, ">=", target)], met)
		"home_biome_has_emoji":
			var he := str(pred.get("emoji", ""))
			return _ledger(t, "home", [he], [_cmp(he, have, ">=", 1)], met)
	return {"form": FORM_PROSE, "type": t, "sentence": PredicateGloss.summary(pred, null),
			"scope": "", "glyphs": [], "met": met}


static func _num(v) -> bool:
	return (v is int or v is float) and not (is_nan(float(v)) or is_inf(float(v)))


static func _f(v) -> float:
	return float(v) if _num(v) else 0.0


## A count of hundredths, or null when it is not a number (dark).
static func _hund(v):
	if not _num(v):
		return null
	return int(round(maxf(float(v), 0.0) * 100.0))


## `g×have ≥ g×need`; a value that is not a number is written `g×?`.
static func _cmp(glyph: String, have, op: String, need) -> String:
	var h = int(round(float(have))) if _num(have) else null
	var n = int(ceil(float(need) - 1e-9)) if _num(need) else null
	return GlyphLanguage.compare(GlyphLanguage.count(glyph, h), op, GlyphLanguage.count(glyph, n))


static func _ledger(t: String, name: String, fields: Array, clauses: Array, met) -> Dictionary:
	var scope := GlyphLanguage.ledger_scope(name, fields)
	var parts: Array = [scope]
	parts.append_array(clauses)
	parts.append(GlyphLanguage.light(met))
	return {"form": FORM_GLYPH, "type": t, "scope": scope, "glyphs": fields,
			"sentence": GlyphLanguage.CLAUSE_SEP.join(PackedStringArray(parts)), "met": met}


static func _scoped(t: String, biome: String, reading: Dictionary, clauses: Array, glyphs: Array, met) -> Dictionary:
	var scope := GlyphLanguage.biome_scope(biome, reading.get("pairs", []))
	var parts: Array = [scope]
	parts.append_array(clauses)
	parts.append(GlyphLanguage.light(met))
	return {"form": FORM_GLYPH, "type": t, "scope": scope, "glyphs": glyphs,
			"sentence": GlyphLanguage.CLAUSE_SEP.join(PackedStringArray(parts)), "met": met}


# --- the live reading --------------------------------------------------------------

## What the live game says about one predicate. qm: the QuestManager; farm: the
## active Farm (either may be null: everything is then dark). Only looks.
static func read(pred: Dictionary, qm, farm) -> Dictionary:
	var t := str(pred.get("type", ""))
	var rd := {"met": null}
	if t in PROSE_TYPES or not FORMS.has(t):
		rd["prose"] = PredicateGloss.summary(pred, qm)
		rd["met"] = _score_met(pred, qm)
		return rd
	var biome_name := str(pred.get("biome", ""))
	var biome = _biome(farm, biome_name)
	rd["target"] = _target(pred, qm)
	rd["loaded"] = biome != null
	rd["pairs"] = _pairs(biome)
	var obs: Dictionary = _observables(qm)
	var have = null
	match t:
		"berry_consumed_count_gte":
			if biome != null and biome.quantum_computer.berry_register != null:
				have = int(biome.quantum_computer.berry_register.get_consumed_count())
		"gate_sequence_contains":
			if qm != null and qm.has_method("gate_count"):
				have = int(qm.gate_count(str(pred.get("gate", ""))))
		"gate_order":
			var by := {}
			if qm != null and qm.has_method("gate_count"):
				for gn in pred.get("gates", []):
					by[str(gn).strip_edges().to_lower()] = int(qm.gate_count(str(gn)))
			rd["gates"] = by
		"biome_state_gte", "biome_state_lte":
			have = _marginal(biome, str(pred.get("atom", "")))
		"biome_attractor_emoji_gte":
			if biome != null and biome.has_method("get_attractor_state"):
				var att: Dictionary = biome.get_attractor_state()
				if att.has(str(pred.get("emoji", ""))):
					have = float(att[str(pred.get("emoji", ""))])
		"atom_in_biome":
			if biome != null and biome.quantum_computer.register_map != null:
				var atom := str(pred.get("atom", ""))
				rd["seated"] = biome.quantum_computer.register_map.coordinates.has(atom)
				if rd["seated"]:
					rd["p"] = _marginal(biome, atom)
		"standing_gte":
			if farm != null and "faction_standings" in farm and farm.faction_standings != null \
					and farm.faction_standings.get(str(pred.get("faction", ""))) != null and qm != null:
				have = float(qm.standing_channel_now(str(pred.get("faction", "")), str(pred.get("channel", "trust"))))
		"signature_size_gte":
			if farm != null and "known_icons" in farm and farm.known_icons != null:
				have = int(farm.known_icons.size())
		"berry_total_phase_gte":
			if biome != null and biome.quantum_computer.berry_register != null:
				have = float(biome.quantum_computer.berry_register.get_consumed_phase())
		"coherence_fell", "coherence_at_least":
			if obs.has("coherence"):
				have = float(obs["coherence"])
			if t == "coherence_fell":
				var wm = _watermark(qm)
				if wm.has(str(obs.get("biome", ""))):
					rd["peak"] = float(wm[str(obs.get("biome", ""))])
		"purity_at_most":
			if obs.has("purity"):
				have = float(obs["purity"])
		"mutual_information_at_least":
			if obs.has("max_mutual_information"):
				have = float(obs["max_mutual_information"])
		"atom_diversity_gte":
			if farm != null and farm.grid != null and qm != null:
				have = int(qm.atom_diversity_now())
		"atom_count_gte":
			if biome != null and biome.quantum_computer.register_map != null:
				have = int(biome.quantum_computer.register_map.coordinates.size())
		"soul_purity_gte":
			if farm != null and "faction_density" in farm and farm.faction_density != null and qm != null:
				have = float(qm.soul_purity_now())
		"biome_spectral_gap_gte", "biome_spectral_gap_lte":
			if biome != null and biome.has_method("spectral_gap_now"):
				var gp := float(biome.spectral_gap_now())
				have = gp if gp >= 0.0 else null
		"bridge_braids_gte", "bridge_fused_gte":
			if farm != null and "bridge_register" in farm and farm.bridge_register != null:
				have = int(farm.bridge_register.braids_total if t == "bridge_braids_gte" else farm.bridge_register.fused_total)
		"biome_frozen_loops_gte", "biome_loops_linked", "biome_loop_closed_upstairs", "biome_linking_valid":
			var br = biome.quantum_computer.berry_register if biome != null else null
			if br != null:
				var frozen: Array = br.frozen_loops()
				match t:
					"biome_frozen_loops_gte":
						have = frozen.size()
					"biome_loops_linked":
						have = absi(KnotRegister.max_mutual_winding(frozen)) if frozen.size() >= 2 else 0
					_:
						have = KnotRegister.closed_lift_curves(frozen).size()
		"contracts_kept_gte":
			if qm != null:
				var kept := 0
				for cq in qm.completed_quests:
					if cq is Dictionary and qm.is_market_hold(cq) and str(cq.get("category", "")) != "TUTORIAL" \
							and str(cq.get("faction", "")) == str(pred.get("faction", "")):
						kept += 1
				have = kept
		"biome_explored":
			var seen := _explored(farm, biome, biome_name)
			if not seen.is_empty():
				have = int(seen["seen"])
				rd["target"] = int(seen["live"])
		"home_biome_has_emoji":
			if farm != null:
				have = 1 if StapleRescue.home_biome_with(farm, str(pred.get("emoji", ""))) != "" else 0
	if have != null:
		rd["have"] = have
	rd["met"] = _score_met(pred, qm) if _structural(t) or have != null else null
	if t == "atom_in_biome" and not bool(rd.get("loaded", false)):
		rd["met"] = null
	return rd


## Types whose truth is a structure, not a reading: the light is lit or red even
## with no number to show.
static func _structural(t: String) -> bool:
	return t in ["biome_evolving", "icon_incorporated", "atom_in_biome", "home_biome_has_emoji"]


static func _score_met(pred: Dictionary, qm):
	if qm == null or not qm.has_method("evaluate_predicate_score"):
		return null
	return float(qm.evaluate_predicate_score(pred)) >= 0.85


static func _target(pred: Dictionary, qm):
	var v = pred.get("value", null)
	if pred.has("count") and not pred.has("value"):
		v = pred.get("count")
	if qm != null and qm.has_method("predicate_fire_target") and pred.has("value") and _num(pred.get("value")):
		return float(qm.predicate_fire_target(pred))
	return v


static func _biome(farm, name: String):
	if farm == null or name == "" or not ("grid" in farm) or farm.grid == null:
		return null
	var b = farm.grid.get_biome(name)
	if b == null or b.get("quantum_computer") == null:
		return null
	return b


static func _pairs(biome) -> Array:
	var out: Array = []
	if biome == null or biome.quantum_computer.register_map == null:
		return out
	var rm = biome.quantum_computer.register_map
	for q in range(int(rm.num_qubits)):
		var axis: Dictionary = rm.axes.get(q, {})
		out.append([str(axis.get("north", "")), str(axis.get("south", ""))])
	return out


## The marginal of an atom's pole in a biome, or null (dark) when nothing measures it.
static func _marginal(biome, atom: String):
	if biome == null or biome.quantum_computer.register_map == null or not ("viz_cache" in biome) \
			or biome.viz_cache == null:
		return null
	var reg = biome.quantum_computer.register_map
	if not reg.coordinates.has(atom):
		return null
	var coord: Dictionary = reg.coordinates[atom]
	var qubit := int(coord.get("qubit", -1))
	if qubit < 0:
		return null
	var snap: Dictionary = biome.viz_cache.get_snapshot(qubit)
	if snap.is_empty():
		return null
	return float(snap.get("p1" if int(coord.get("pole", 0)) == 1 else "p0", 0.0))


static func _observables(qm) -> Dictionary:
	if qm == null:
		return {}
	var sp = qm.get("_state_projection")
	if sp != null and "_last_observables" in sp and sp._last_observables is Dictionary:
		return sp._last_observables
	return {}


static func _watermark(qm) -> Dictionary:
	if qm == null:
		return {}
	var sp = qm.get("_state_projection")
	if sp != null and "_coherence_watermark" in sp and sp._coherence_watermark is Dictionary:
		return sp._coherence_watermark
	return {}


## Plots of a biome with a register, and how many of them are out of the fog.
static func _explored(farm, biome, biome_name: String) -> Dictionary:
	if farm == null or biome == null or farm.grid == null or not farm.grid.has_method("get_plot_biome_assignments") \
			or biome.quantum_computer.register_map == null:
		return {}
	var live := int(biome.quantum_computer.register_map.num_qubits)
	var seen := 0
	var total := 0
	var a: Dictionary = farm.grid.get_plot_biome_assignments()
	for pos in a:
		if str(a[pos]) != biome_name or int(pos.x) >= live:
			continue
		total += 1
		if farm.is_plot_revealed(pos):
			seen += 1
	return {"seen": seen, "live": total}


# --- many predicates, one charge ----------------------------------------------------

## The line of each predicate of a charge, live. [{form, type, sentence, …}]
static func lines_for(preds: Array, qm, farm) -> Array:
	var out: Array = []
	for p in preds:
		if p is Dictionary:
			out.append(line(p, read(p, qm, farm)))
	return out


## The line a charge row shows: the first predicate still asking something that has
## a glyph form, else the first glyph line, else the first line. A charge with no
## predicates has no line ({}).
static func lead(lines: Array) -> Dictionary:
	for l in lines:
		if l.get("form", "") == FORM_GLYPH and l.get("met", null) != true:
			return l
	for l in lines:
		if l.get("form", "") == FORM_GLYPH:
			return l
	return lines[0] if not lines.is_empty() else {}


## One faction's standing as a ledger line (the Self tab): the six channels, each as a
## count of its glyph in hundredths. A channel the standing does not carry is dark.
## `ledger/<faction>@tag  🤝×40  🗝×0  🧾×10 ...`; no light, nothing is being asked.
## `sig_known`/`sig_total` (when both are >= 0): the signature progress, written `✨×k ≤ ✨×N`.
static func standing_line(faction: String, standing, sig_known: int = -1, sig_total: int = -1) -> String:
	var fields: Array = []
	var clauses: Array = []
	for ch in ["trust", "access", "legitimacy", "attention", "entanglement", "debt"]:
		var g := str(CHANNEL_GLYPH.get(ch, "🤝"))
		fields.append(g)
		var v = null
		if standing != null and ch in standing:
			v = _hund(float(standing.get(ch)))
		clauses.append(GlyphLanguage.count(g, v))
	if sig_known >= 0 and sig_total >= 0:
		fields.append(SIGNATURE)
		clauses.append(GlyphLanguage.compare(GlyphLanguage.count(SIGNATURE, sig_known), "<=",
				GlyphLanguage.count(SIGNATURE, sig_total)))
	var parts: Array = [GlyphLanguage.ledger_scope(faction, fields)]
	parts.append_array(clauses)
	return GlyphLanguage.CLAUSE_SEP.join(PackedStringArray(parts))
