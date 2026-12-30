extends "res://tests/smoke_test_base.gd"

## The number the gloss names for a soft bar is the number the quest needs: for
## every predicate kind PredicateGloss names a target for, a reading equal to
## the named number scores at the completion bar, and a reading one printed step
## short of it does not. The score is the real scorer's
## (QuestManager.evaluate_predicate_score) on a stub farm.
##
## Run: godot --headless --path . --script tests/gloss_bar_smoke.gd

const PredicateGloss := preload("res://Core/Quests/PredicateGloss.gd")
const ChargeGlyph := preload("res://Core/Story/ChargeGlyph.gd")

const ATOM := "💨"


class Reading:
	var x := 0.0
	var linked_loops := 2
	var winding := 0
	var qubits := 0


class StubBiome:
	var r: Reading
	var quantum_computer
	var berry_register
	var viz_cache
	func spectral_gap_now() -> float:
		return r.x
	func get_attractor_state() -> Dictionary:
		return {ATOM: r.x, "eigenvalue_gap": r.x}


class StubQC:
	var r: Reading
	var berry_register
	var register_map := StubRegisterMap.new()
	func get_energy_variance() -> float:
		return r.x
	func get_gauge_field():
		var g := StubGauge.new()
		g.r = r
		return g


class StubGauge:
	var r: Reading
	func betti_1() -> int:
		return int(r.x)


class StubRegisterMap:
	var coordinates := {}
	var num_qubits := 0
	var axes := {}


class StubBerry:
	var r: Reading
	func get_consumed_count() -> int:
		return int(r.x)
	func get_consumed_phase() -> float:
		return r.x
	func frozen_loop_count() -> int:
		return int(r.x)
	## Loops whose strongest mutual winding is r.winding: one circle walked that
	## many times around the other's axis.
	func frozen_loops() -> Array:
		return [{"points": _circle(maxi(1, r.winding))}, {"points": _circle(1)}]
	func _circle(turns: int) -> PackedFloat64Array:
		var out := PackedFloat64Array()
		var n := 32 * turns
		for i in range(n + 1):
			var a := TAU * turns * float(i) / float(n)
			out.append_array(PackedFloat64Array([0.6 * cos(a), 0.6 * sin(a), 0.8, 0.0]))
		return out


class StubViz:
	var r: Reading
	func get_snapshot(_q: int) -> Dictionary:
		return {"p0": r.x, "p1": r.x}


class StubGrid:
	var biome: StubBiome
	func get_biome(_name: String):
		return biome
	func get_biome_names() -> Array:
		return ["Village"]


class StubDensity:
	var r: Reading
	func get_purity() -> float:
		return r.x


class StubStanding:
	var r: Reading
	func to_dict() -> Dictionary:
		return {"access": r.x}


class StubBridges:
	var r: Reading
	var built_total: int:
		get: return int(r.x)
	var braids_total: int:
		get: return int(r.x)
	var fused_total: int:
		get: return int(r.x)


class StubFarm:
	var grid := StubGrid.new()
	var faction_density := StubDensity.new()
	var faction_standings := {}
	var bridge_register := StubBridges.new()
	var known_icons := []


class Manager extends "res://Core/Quests/QuestManager.gd":
	var stub: StubFarm
	func _get_active_farm():
		return stub


var r := Reading.new()
var qm: Manager
var farm := StubFarm.new()
## The atom the stub biome seats for a biome_state reading.
var _atom := ATOM


func _init() -> void:
	call_deferred("_run")


func _set_reading(t: String, x: float) -> void:
	r.x = x
	var obs := {"purity": x, "coherence": x, "entropy": x, "max_mutual_information": x,
			"dynamics": x, "attractor": {ATOM: x, "eigenvalue_gap": x},
			"frozen_loops": int(x) if t == "frozen_loops_gte" else r.linked_loops,
			"max_mutual_winding": r.winding, "biome": "Village"}
	if t == "winding_gte":
		obs["max_mutual_winding"] = int(x)
	qm._state_projection._last_observables = obs
	qm._state_projection._coherence_watermark = {"Village": 1.0}
	var atoms := {}
	for i in range(int(x) if t.begins_with("atom_") else 0):
		atoms["a%d" % i] = {}
	if t.begins_with("biome_state"):
		atoms[_atom] = {"qubit": 0, "pole": 0}
	farm.grid.biome.quantum_computer.register_map.coordinates = atoms
	farm.known_icons = []
	farm.known_icons.resize(int(x) if t.begins_with("signature") else 0)
	qm._signature_baseline = 0
	qm._baseline_farm_id = farm.get_instance_id()


func _score(pred: Dictionary, x: float) -> float:
	_atom = str(pred.get("atom", ATOM))
	_set_reading(str(pred["type"]), x)
	return qm.evaluate_predicate_score(pred)


func _named(text: String, pattern: String) -> float:
	var re := RegEx.new()
	re.compile(pattern)
	var m := re.search(text)
	if m == null:
		_check(false, "the gloss names a number", "%s !~ %s" % [text, pattern])
		return -1.0
	return float(m.get_string(1))


## One kind, one bar: `pattern` captures the named number, `step` is one
## printed step, `falling` marks "at most".
func _bar_case(pred: Dictionary, pattern: String, step: float = 0.01, falling: bool = false) -> void:
	var t := str(pred["type"])
	var text := PredicateGloss.summary(pred, qm)
	var named := _named(text, pattern)
	if named < 0.0:
		return
	var short := named + step if falling else named - step
	var at := _score(pred, named)
	var under := _score(pred, short)
	_check(at >= QuestMath.COMPLETION_BAR, "%s: the named %s completes" % [t, str(named)],
			"score %f — %s" % [at, text])
	_check(under < QuestMath.COMPLETION_BAR, "%s: %s does not" % [t, str(short)],
			"score %f — %s" % [under, text])
	_seen[t] = true


var _seen := {}


func _run() -> void:
	print("\n=== The gloss names the bar the scorer scores ===")
	qm = Manager.new()
	var biome := StubBiome.new()
	biome.r = r
	var qc := StubQC.new()
	qc.r = r
	var berry := StubBerry.new()
	berry.r = r
	qc.berry_register = berry
	var viz := StubViz.new()
	viz.r = r
	biome.quantum_computer = qc
	biome.viz_cache = viz
	farm.grid.biome = biome
	farm.faction_density.r = r
	farm.bridge_register.r = r
	var standing := StubStanding.new()
	standing.r = r
	farm.faction_standings = {"Hearth Keepers": standing}
	qm.stub = farm

	var num := "([0-9]+(?:\\.[0-9]+)?)"
	# A live reading may stand before the target ("0.12/0.64", "3/16").
	var have := "(?:-?[0-9.]+/)?"

	# soul purity: the campaign's beat says 0.55, the quest needs 0.637.
	var soul := {"type": "soul_purity_gte", "value": 0.55}
	_bar_case(soul, "Tr\\(ρ²\\) " + have + num)
	_check(PredicateGloss.summary(soul, qm).contains("/0.64"), "soul purity is named 0.64",
			PredicateGloss.summary(soul, qm))
	_check(PredicateGloss.formula(soul).contains("fires ~0.637"), "soul purity fires ~0.637",
			PredicateGloss.formula(soul))

	_bar_case({"type": "biome_state_gte", "biome": "Village", "atom": ATOM, "value": 0.12, "width": 0.02}, "≥ " + num)
	_bar_case({"type": "biome_state_lte", "biome": "Village", "atom": ATOM, "value": 0.25}, "≤ " + num, 0.01, true)
	_bar_case({"type": "biome_attractor_emoji_gte", "biome": "Village", "emoji": ATOM, "value": 0.4}, "≥ " + num)
	_bar_case({"type": "biome_eigenvalue_gap_gte", "biome": "Village", "value": 0.15}, "gap ≥ " + num)
	_bar_case({"type": "biome_spectral_gap_gte", "biome": "Village", "value": 0.6}, "need ≥ " + num)
	_bar_case({"type": "biome_spectral_gap_lte", "biome": "Village", "value": 0.2}, "need ≤ " + num, 0.01, true)
	_bar_case({"type": "biome_energy_variance_gte", "biome": "Village", "value": 0.5}, "≥ " + num)
	_bar_case({"type": "biome_energy_variance_lte", "biome": "Village", "value": 0.5}, "≤ " + num, 0.01, true)
	_bar_case({"type": "berry_total_phase_gte", "biome": "Village", "value": 1.4}, "≥ " + num)
	_bar_case({"type": "standing_gte", "faction": "Hearth Keepers", "channel": "access", "value": 0.02, "width": 0.01},
			"access " + have + num)

	_check(PredicateGloss.summary({"type": "standing_gte", "faction": "Hearth Keepers", "channel": "access",
			"value": 0.02, "width": 0.01}, null).contains("access 0.02 "), "a standing is named as authored")

	_bar_case({"type": "purity_at_least", "value": 0.5}, "≥ " + num)
	_bar_case({"type": "purity_at_most", "value": 0.85}, "≤ " + num, 0.01, true)
	_bar_case({"type": "coherence_at_least", "value": 0.35}, "≥ " + num)
	_bar_case({"type": "entropy_at_most", "value": 0.5}, "≤ " + num, 0.01, true)
	_bar_case({"type": "mutual_information_at_least", "value": 1.0}, "≥ " + num)
	_bar_case({"type": "dynamics_at_most", "value": 0.4}, "≤ " + num, 0.01, true)
	_bar_case({"type": "dynamics_at_least", "value": 0.25}, "≥ " + num)
	_bar_case({"type": "attractor_emoji_gte", "emoji": ATOM, "value": 0.4}, "≥ " + num)
	_bar_case({"type": "eigenvalue_gap_gte", "value": 0.1}, "≥ " + num)

	# Counts: the named whole number completes, one fewer does not.
	_bar_case({"type": "signature_size_gte", "value": 16}, "know " + have + num, 1.0)
	_bar_case({"type": "signature_growth_gte", "value": 1}, "learn " + have + num, 1.0)
	_bar_case({"type": "atom_count_gte", "biome": "Village", "value": 14}, "settle " + have + num, 1.0)
	_bar_case({"type": "atom_diversity_gte", "value": 15}, "^" + have + num + " kinds", 1.0)
	_bar_case({"type": "berry_consumed_count_gte", "biome": "Village", "value": 3}, "berries " + have + num, 1.0)
	_bar_case({"type": "bridge_built_gte", "value": 1}, "raise " + num, 1.0)
	_bar_case({"type": "bridge_braids_gte", "value": 3}, "×" + num, 1.0)
	_bar_case({"type": "bridge_fused_gte", "value": 1}, "fuse " + num, 1.0)
	_bar_case({"type": "biome_frozen_loops_gte", "biome": "Village", "count": 2}, "bank " + num, 1.0)
	_bar_case({"type": "biome_betti_gte", "biome": "Village", "count": 1}, "needs " + num, 1.0)
	_bar_case({"type": "frozen_loops_gte", "count": 1}, "close " + num, 1.0)
	_bar_case({"type": "winding_gte", "value": 1}, "winding ≥ " + num, 1.0)

	# Two bars in one predicate: each is named, and either one short holds it.
	var linked := {"type": "loops_linked", "value": 1}
	var lt := PredicateGloss.summary(linked, qm)
	var loops := int(_named(lt, "link " + num + " loops"))
	var turns := int(_named(lt, "winding ≥ " + num))
	for c in [[loops, turns, true], [loops - 1, turns, false], [loops, turns - 1, false]]:
		r.linked_loops = c[0]
		r.winding = c[1]
		var s := _score(linked, 0.0)
		_check((s >= QuestMath.COMPLETION_BAR) == c[2], "loops_linked: %d loops, winding %d" % [c[0], c[1]],
				"score %f — %s" % [s, lt])
	_seen["loops_linked"] = true

	var knot := {"type": "biome_loops_linked", "biome": "Village", "value": 2}
	var kt := PredicateGloss.summary(knot, qm)
	var need := int(_named(kt, "winding ≥ " + num))
	for c in [[need, true], [need - 1, false]]:
		r.winding = c[0]
		var s := _score(knot, 0.0)
		_check((s >= QuestMath.COMPLETION_BAR) == c[1], "biome_loops_linked: winding %d" % c[0],
				"score %f — %s" % [s, kt])
	_seen["biome_loops_linked"] = true

	# Both named numbers together complete it. With one leg exactly on its own
	# bar, the other one step short of its named number does not.
	var fade := {"type": "coherence_fell", "from": 0.3, "to": 0.55}
	var ft := PredicateGloss.summary(fade, qm)
	var held := _named(ft, "coherence " + num + " →")
	var fallen := _named(ft, "≤ " + num)
	var width := QuestMath.width_of(fade)
	for c in [[held, fallen, true],
			[held - 0.01, QuestMath.falling_bar(0.55, width), false],
			[QuestMath.rising_bar(0.3, width), fallen + 0.01, false]]:
		_set_reading("coherence_fell", c[1])
		qm._state_projection._coherence_watermark = {"Village": c[0]}
		var s := qm.evaluate_predicate_score(fade)
		_check((s >= QuestMath.COMPLETION_BAR) == c[2], "coherence_fell: held %.4f, now %.4f" % [c[0], c[1]],
				"score %f — %s" % [s, ft])
	_seen["coherence_fell"] = true

	_authored_bars()
	_glyph_rows()

	for t in QuestMath.SOFT_WIDTH:
		_check(_seen.has(t), "every kind with a width of its own has a case: %s" % t)

	qm.free()
	_finish("gloss bar smoke")


## The predicate of `type` that the compiled story asks in beat `id`.
func _authored(id: String, type: String) -> Dictionary:
	var flags = JSON.parse_string(FileAccess.get_file_as_string("res://Core/Quests/data/story_flags.json"))
	for f in flags:
		if f["id"] == id and f["arc_quest"] != null:
			for p in f["arc_quest"]["state_predicates"]:
				if p["type"] == type:
					return p
	_check(false, "beat %s asks a %s" % [id, type])
	return {}


## Two authored beats write a `width` the biome_state scorer does not read.
## Where they complete is pinned as a number, so a changed width shows.
func _authored_bars() -> void:
	for c in [["mill_wakes", 0.163, 0.164, "≥ 0.17"], ["lantern_teaching", 0.593, 0.594, "≥ 0.60"]]:
		var pred := _authored(c[0], "biome_state_gte")
		if pred.is_empty():
			continue
		var under := _score(pred, c[1])
		var over := _score(pred, c[2])
		_check(under < QuestMath.COMPLETION_BAR, "%s does not complete at %.3f" % [c[0], c[1]], "score %f" % under)
		_check(over >= QuestMath.COMPLETION_BAR, "%s completes at %.3f" % [c[0], c[2]], "score %f" % over)
		var text := PredicateGloss.summary(pred, qm)
		_check(text.ends_with(c[3]), "%s is named %s" % [c[0], c[3]], text)


func _row(pred: Dictionary) -> String:
	return str(ChargeGlyph.line(pred, ChargeGlyph.read(pred, qm, farm))["sentence"])


## The Arc page's charge row names the number its gloss names.
func _glyph_rows() -> void:
	var knot := _authored("the_knot", "biome_loops_linked")
	var named := int(_named(PredicateGloss.summary(knot, qm), "winding ≥ ([0-9]+)"))
	_check(named == 3, "the knot's gloss names winding 3", str(named))
	for c in [[named - 1, "🚦❌"], [named, "🚦✅"]]:
		r.winding = c[0]
		_set_reading("biome_loops_linked", 0.0)
		var row := _row(knot)
		_check(row.contains("≥ %d➿" % named) and row.ends_with(c[1]),
				"the knot's row at winding %d asks what the gloss asks" % c[0], row)

	for c in [[_authored("mill_wakes", "biome_state_gte"), "[.17]", "0.17"],
			[_authored("lantern_teaching", "biome_state_gte"), "[.6]", "0.60"],
			[{"type": "biome_state_lte", "biome": "Village", "atom": ATOM, "value": 0.25}, "[.2]", "0.20"],
			[_authored("mill_wakes", "biome_attractor_emoji_gte"), "[.45~]", "0.45"]]:
		var pred: Dictionary = c[0]
		_atom = str(pred.get("atom", ATOM))
		_set_reading(str(pred["type"]), 0.0)
		var row := _row(pred)
		var text := PredicateGloss.summary(pred, qm)
		_check(row.contains(c[1]) and text.ends_with(c[2]), "row and gloss name one bar: %s" % c[2],
				"%s / %s" % [row, text])
