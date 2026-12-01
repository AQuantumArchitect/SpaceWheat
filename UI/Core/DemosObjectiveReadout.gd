extends RefCounted
## Compact live measurements for the currently guided Demos quest.

const CampaignRuntime = preload("res://Core/Campaign/CampaignRuntime.gd")
const CHARTED_COUNTRIES := {
	"Woodlot": "Woodlot", "FreshwaterSpring": "Freshwater Spring", "BloodLedger": "Blood Ledger",
}


static func lines(qm, farm, travel, beat: String) -> Array[String]:
	var out: Array[String] = []
	if qm == null or farm == null or beat.is_empty():
		return out
	var quest := _visible_quest(qm, beat)
	if quest.is_empty():
		return out
	var chart := _chart_line(farm, travel, quest, beat)
	if not chart.is_empty():
		out.append(chart)
	var demos := false
	for flag in qm.get_all_story_flags():
		if flag.get("id", "") == beat:
			demos = flag.get("campaign", "") == "demos"
			break
	if not demos:
		return out
	for pred in quest.get("state_predicates", []):
		if pred is Dictionary:
			var reading := _reading(qm, farm, pred)
			if not reading.is_empty():
				out.append(reading)
	return out


static func _visible_quest(qm, beat: String) -> Dictionary:
	for pool in [qm.active_quests.values(), qm.get_story_offers()]:
		for q in pool:
			if q is Dictionary and str(q.get("source_flag", "")) == beat:
				return q
	return {}


static func _chart_line(farm, travel, quest: Dictionary, beat: String) -> String:
	var biome := str(CampaignRuntime.charts().get(beat, ""))
	if biome.is_empty():
		for pred in quest.get("state_predicates", []):
			var destination := str(pred.get("biome", ""))
			if CHARTED_COUNTRIES.has(destination):
				biome = destination
				break
	if not CHARTED_COUNTRIES.has(biome) or travel == null:
		return ""
	var title := str(CHARTED_COUNTRIES[biome])
	var slot: int = travel.get_slot_for_biome(biome)
	if slot >= 0:
		if str(travel.get_active_biome()) == biome:
			return "At %s" % title
		return "%s · Ready to visit (%s)" % [title, travel.get_slot_key(slot)]
	if str(farm.chart_target_biome()) != biome:
		return ""
	var terms: Array[String] = []
	var covered := true
	var price := CampaignRuntime.chart_cost()
	for glyph in price:
		var cost := int(price[glyph])
		var held := int(farm.economy.get_resource(glyph)) if farm.economy != null else 0
		terms.append("%s %d/%d" % [glyph, held, cost])
		covered = covered and held >= cost
	var status := "Ready to chart" if covered else "Chart supplies"
	if covered and not travel.has_open_biome_slot():
		status = "Make room to chart"
	return "%s · %s · %s" % [title, status, "  ".join(terms)]


static func _reading(qm, farm, pred: Dictionary) -> String:
	var key := str(pred.get("type", ""))
	var biome := str(pred.get("biome", ""))
	var target: float = qm.predicate_fire_target(pred)
	match key:
		"biome_spectral_gap_gte", "biome_spectral_gap_lte":
			var label := str(CHARTED_COUNTRIES.get(biome, biome)) + " gap"
			var cmp := "≤" if key.ends_with("_lte") else "≥"
			return _measurement(label, qm.spectral_gap_in(biome), cmp, target)
		"atom_diversity_gte":
			return "Island diversity · %d / %d kinds" % [qm.atom_diversity_now(), int(ceil(target))]
		"signature_size_gte":
			return "Signature · %d / %d icons" % [qm.signature_size_now(), int(ceil(target))]
		"atom_count_gte":
			var label := str(CHARTED_COUNTRIES.get(biome, biome))
			var count := str(qm.atom_count_in(biome)) if farm.grid != null and farm.grid.get_biome(biome) != null else "unobserved"
			return "%s · %s / %d kinds" % [label, count, int(ceil(target))]
		"atom_in_biome":
			var label := str(CHARTED_COUNTRIES.get(biome, biome))
			var atom := str(pred.get("atom", ""))
			var seated: bool = qm.evaluate_predicate_score(pred) >= 1.0
			return "%s · %s %s" % [label, atom, "seated" if seated else "to plant"]
		"standing_gte":
			var faction := str(pred.get("faction", ""))
			var channel := str(pred.get("channel", "trust"))
			return _measurement("%s %s" % [faction, channel], qm.standing_channel_now(faction, channel), "≥", target)
		"berry_consumed_count_gte":
			var count: int = qm.berry_consumed_in(biome)
			return "%s words incorporated · %d / %d" % [biome, count, int(ceil(target))]
		"biome_state_gte":
			var atom := str(pred.get("atom", ""))
			return _measurement("%s %s" % [biome, atom], _marginal(farm, biome, atom), "≥", target)
		"biome_attractor_emoji_gte":
			var glyph := str(pred.get("emoji", ""))
			var site = farm.grid.get_biome(biome) if farm.grid != null else null
			var value := -1.0 if site == null else float(site.get_attractor_state().get(glyph, -1.0))
			return _measurement("%s %s attractor" % [biome, glyph], value, "≥", target)
	return ""


static func _marginal(farm, biome: String, atom: String) -> float:
	var site = farm.grid.get_biome(biome) if farm.grid != null else null
	if site == null or site.quantum_computer == null or site.viz_cache == null \
			or site.quantum_computer.register_map == null:
		return -1.0
	var coordinates: Dictionary = site.quantum_computer.register_map.coordinates.get(atom, {})
	if coordinates.is_empty():
		return -1.0
	var observation: Dictionary = site.viz_cache.get_snapshot(int(coordinates["qubit"]))
	var pole := "p1" if int(coordinates["pole"]) == 1 else "p0"
	return float(observation.get(pole, -1.0))


static func _measurement(label: String, value: float, comparison: String, target: float) -> String:
	var measured := "%.3f" % value if is_finite(value) and value >= 0.0 else "unobserved"
	return "%s · %s   %s %.3f" % [label, measured, comparison, target]
