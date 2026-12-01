class_name IconInjectionSubmenu
extends RefCounted

# Explicit preload — bare class_name identifiers are compile bombs under
# --check-only harnesses.
const SpectralPreview = preload("res://Core/QuantumSubstrate/SpectralPreview.gd")

## Signature Injection Submenu
## Dynamic submenu for Icon frame Q action showing icon options sorted by biome affinity
## Supports F-cycling through multiple pages of options



static func generate_submenu(biome, farm, page: int = 0) -> Dictionary:
	# Generate dynamic submenu for icon injection.

	# Args:
	# biome: Current biome
	# farm: Farm instance (icon owner)
	# page: Page number for F-cycling (0 = first 3, 1 = next 3, etc.)

	# Returns:
	# Submenu with icon options sorted by affinity
	var options = _collect_options(biome, farm)

	if options.is_empty():
		return BaseSubmenu.empty_submenu(
			"icon_injection",
			"Inject Icon",
			"No icon available"
		)

	# Sort by affinity and apply costs
	options = _sort_by_affinity(options, biome)
	_annotate_new_atoms(options, biome)
	options = BaseSubmenu.apply_cost_to_options(options, farm.economy if farm else null)

	var pagination = BaseSubmenu.paginate(options, page)
	_annotate_gap_preview(pagination.page_options, biome)
	var actions = BaseSubmenu.build_actions(pagination.page_options, _build_icon_action)

	return BaseSubmenu.build_result(
		"icon_injection",
		_budget_title(biome, farm),
		pagination,
		actions
	)


## "Inject Icon — Village: 4/6 axes" — the slot budget the zero-slack race
## runs on (village_identity needs 12 DISTINCT atoms = exactly the 6-qubit
## cap; nothing surfaced how few seats remain or which plants waste one).
static func _budget_title(biome, farm) -> String:
	if biome == null or not biome.has_method("get_total_register_count"):
		return "Inject Icon"
	var used: int = biome.get_total_register_count()
	var cap: int = ActionCostRuntime.get_max_biome_qubits(farm)
	var bname: String = str(biome.get_biome_type()) if biome.has_method("get_biome_type") else ""
	return "Inject Icon — %s: %d/%d axes" % [bname, used, cap]


## What-if gap per VISIBLE candidate (≤3/page, cached by physics_signature —
## F-page-cycling re-enters here and hits the cache): "gap 0.61→0.54 ▼" is the
## number the ending literally gates on (island_free: Village gap ≤ 0.55),
## finally readable at the moment of composition instead of after it.
static func _annotate_gap_preview(page_options: Array, biome) -> void:
	if biome == null or not biome.has_method("spectral_gap_now"):
		return
	var cur: float = biome.spectral_gap_now()
	if cur < 0.0:
		return  # unmeasurable live gap — no honest baseline to compare against
	for option in page_options:
		var g: float = SpectralPreview.preview_gap_with(
				biome, str(option.get("north", "")), str(option.get("south", "")))
		if g < 0.0:
			continue
		var arrow := "▼" if g < cur - 0.005 else ("▲" if g > cur + 0.005 else "→")
		option["gap_after"] = g
		option["hint"] = "%s · simulated gap %.2f→%.2f %s" % [str(option.get("hint", "")), cur, g, arrow]


## Per candidate: how many of its poles are NEW atoms to this biome (0/1/2).
## atom_count_gte counts DISTINCT emojis, so a pair whose other pole already
## lives here advances the count by 1, not 2 — legal, sometimes optimal (the
## late door-key seat), but the number must be visible, never a refusal.
static func _annotate_new_atoms(options: Array, biome) -> void:
	var coords: Dictionary = {}
	if biome != null and biome.get("quantum_computer") != null \
			and biome.quantum_computer.register_map != null:
		coords = biome.quantum_computer.register_map.coordinates
	for option in options:
		var fresh := 0
		for pole in [str(option.get("north", "")), str(option.get("south", ""))]:
			if pole != "" and not coords.has(pole):
				fresh += 1
		option["new_atoms"] = fresh
		option["hint"] = "%s · +%d new atom%s" % [
				str(option.get("hint", "")), fresh, "" if fresh == 1 else "s"]


static func _collect_options(biome, farm) -> Array:
	# Collect icons that can be injected into biome.

	# An icon is injectable if:
	# - Player has learned it (in known_icons)
	# - NOT already in biome's quantum computer
	var options: Array = []

	if not farm:
		return options

	# Gather all known icons
	var icons: Array = _collect_injectable_icons(farm, biome)
	var seen: Dictionary = {}

	for icon in icons:
		var north = icon.get("north", "")
		var south = icon.get("south", "")

		if north == "" or south == "" or north == south:
			continue

		# Dedupe
		var key = "%s|%s" % [north, south]
		if seen.has(key):
			continue
		seen[key] = true

		# Build option with cost
		options.append({
			"north": north,
			"south": south,
			"label": "%s/%s" % [north, south],
			"cost": _get_injection_cost(farm, south),
			"enabled": true
		})

	return options


static func _sort_by_affinity(options: Array, biome) -> Array:
	# Sort icon options by descending affinity to biome.
	for option in options:
		var icon = {"north": option.get("north", ""), "south": option.get("south", "")}
		var affinity = BiomeAlignmentCalculator.calculate_affinity(icon, biome)
		option["affinity"] = affinity
		option["hint"] = "Affinity: %.2f" % affinity

	return BaseSubmenu.sort_by_field(options, "affinity", true)


static func _build_icon_action(option: Dictionary) -> Dictionary:
	# Build action data for an icon option.
	return {
		"action": "inject_icon",
		"icon": {
			"north": option.get("north", ""),
			"south": option.get("south", "")
		},
		"label": option.get("label", ""),
		"hint": option.get("hint", ""),
		"affinity": option.get("affinity", 0.0),
		"cost": option.get("cost", {}),
		"cost_display": option.get("cost_display", ""),
		"can_afford": option.get("can_afford", true),
		"enabled": option.get("enabled", true)
	}


static func _get_injection_cost(farm, south_emoji: String) -> Dictionary:
	# Get cost for injecting a icon.
	return ActionCostRuntime.get_action_cost(farm, "inject_icon", {"south_emoji": south_emoji})


static func _collect_known_icons(farm_ref) -> Array:
	if farm_ref and farm_ref.has_method("get_known_icons"):
		return farm_ref.get_known_icons()
	return []


static func _collect_injectable_icons(farm_ref, _biome = null) -> Array:
	# Known icons stay plantable even when already in the biome — duplicate
	# emojis are legal (degenerate instances), so the picker never hides an
	# icon just because its emojis are already present.
	var known = _collect_known_icons(farm_ref)
	var filtered: Array = []
	var seen: Dictionary = {}
	for icon in known:
		if not (icon is Dictionary):
			continue
		var north = str(icon.get("north", ""))
		var south = str(icon.get("south", ""))
		if north == "" or south == "" or north == south:
			continue
		var key = "%s|%s" % [north, south]
		if seen.has(key):
			continue
		seen[key] = true
		filtered.append({"north": north, "south": south})
	return filtered
