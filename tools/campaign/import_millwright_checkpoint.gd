extends SceneTree

## Validate the closed handoff and materialize it in a fresh scratch slot.
## The template is a same-stage save from this host's uninterrupted control.
## Usage: godot --headless --script tools/campaign/import_millwright_checkpoint.gd --
##        <checkpoint JSON> <verified bundle SHA-256> <native control .tres> <new .tres>

const BIOMES := ["TheDemos", "Village", "StarterForest"]
const OFFER_ID := 900085403
const TOLERANCE := 1e-7


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 4 or not args[3].ends_with(".tres") or FileAccess.file_exists(args[3]):
		_fail("expected a distinct output .tres and complete arguments")
		return
	var candidate = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not candidate is Dictionary:
		_fail("invalid checkpoint document")
		return
	var sha := RegEx.create_from_string("^[0-9a-f]{64}$")
	if candidate.get("schema") != "spacewheat-closed-demos/1" or sha.search(args[1]) == null \
			or candidate.get("bundle_sha256") != args[1]:
		_fail("unsupported schema or wrong gameplay bundle")
		return
	if candidate.get("shared_register_groups") != []:
		_fail("shared register groups are unsupported")
		return
	var state := ResourceLoader.load(args[2], "", ResourceLoader.CACHE_MODE_IGNORE) as GameState
	if state == null or state.scenario_id != "demos_normal" or state.active_biome_name != "TheDemos" \
			or Array(state.unlocked_biomes) != BIOMES or state.reap_count != 0:
		_fail("invalid native control save")
		return
	if not _lesson_matches(candidate, state):
		_fail("wrong stage or duplicate or missing Millwright obligation")
		return
	if candidate.get("known_icons") != [["🌾", "👥"]]:
		_fail("wrong tutorial vocabulary")
		return

	var wallet = candidate.get("wallet")
	if not wallet is Dictionary or wallet.is_empty():
		_fail("missing wallet")
		return
	var credits := {}
	for glyph in wallet:
		var amount = wallet[glyph]
		if glyph == "" or not amount is float or not is_finite(amount) \
				or amount < 0 or amount > 9007199254740991 or floor(amount) != amount:
			_fail("invalid wallet balance")
			return
		credits[glyph] = int(amount)
	if candidate.get("lesson") == "contracts" and int(credits.get("🌾", 0)) < 2:
		_fail("held obligation cannot be paid")
		return

	var biomes = candidate.get("biomes")
	if not biomes is Array or biomes.size() != BIOMES.size():
		_fail("wrong biome roster")
		return
	var densities := {}
	for i in range(BIOMES.size()):
		var name: String = BIOMES[i]
		var biome = biomes[i]
		if not biome is Dictionary or biome.get("name") != name:
			_fail("wrong biome order")
			return
		var expected: Array = []
		var axes: Array = state.biome_states.get(name, {}).get("register_axes", []).duplicate()
		axes.sort_custom(func(a, b): return int(a.qubit) < int(b.qubit))
		for axis in axes:
			expected.append([axis.north, axis.south])
		if biome.get("registers") != expected or expected.is_empty() or expected.size() > 5:
			_fail("wrong ordered register axes in " + name)
			return
		var dim := 1 << expected.size()
		var packed := _read_density(biome.get("rho"), dim)
		if packed.is_empty():
			_fail("invalid density state in " + name)
			return
		densities[name] = {"format": "dense", "dim": dim, "data": packed}

	# The entire packet and stage have validated. Only the isolated save is written.
	state.all_emoji_credits = credits
	for name in BIOMES:
		state.biome_states[name]["density_matrix"] = densities[name]
	if ResourceSaver.save(state, args[3]) != OK:
		_fail("could not write sandbox checkpoint")
		return
	print("UNREAL TO GODOT IMPORT PASS " + str(candidate["lesson"]))
	quit(0)


func _lesson_matches(packet: Dictionary, state: GameState) -> bool:
	var active: Dictionary = state.quest_state.get("active", {})
	var completed: Array = state.quest_state.get("completed", [])
	var finished := completed.filter(func(q): return int(q.get("id", -1)) == OFFER_ID)
	var kept := active.values().filter(func(q): return int(q.get("id", -1)) == OFFER_ID)
	if packet.get("lesson") == "wayfinding":
		return packet.get("held") == [] and int(packet.get("settled", -1)) == OFFER_ID \
			and kept.is_empty() and finished.size() == 1 \
			and completed.any(func(q): return q.get("tutorial_teaches") == "contracts")
	if packet.get("lesson") != "contracts" or packet.has("settled"):
		return false
	var held = packet.get("held")
	if not held is Array or held.size() != 1 or not held[0] is Dictionary:
		return false
	var offer: Dictionary = held[0]
	return offer.get("id") == OFFER_ID and offer.get("faction") == "Millwright's Union" \
		and _terms(offer.get("give"), "🌾", 2) and _terms(offer.get("get"), "🍞", 3) \
		and kept.size() == 1 and finished.is_empty() \
		and active.values().any(func(q): return q.get("tutorial_teaches") == "contracts")


func _terms(terms, glyph: String, amount: int) -> bool:
	return terms is Dictionary and terms.size() == 1 and terms.get(glyph) == amount


func _read_density(values, dim: int) -> PackedFloat64Array:
	if not values is Array or values.size() != 2 * dim * dim:
		return []
	for v in values:
		if not v is float or not is_finite(v):
			return []
	var packed := PackedFloat64Array(values)
	var matrix := ComplexMatrix.new(dim)
	matrix._from_packed(packed, dim)
	var trace = matrix.trace()
	if not matrix.is_hermitian(TOLERANCE) or absf(trace.re - 1.0) > TOLERANCE or absf(trace.im) > TOLERANCE:
		return []
	var spectrum = matrix.eigensystem().get("eigenvalues", [])
	if spectrum.size() != dim:
		return []
	for value in spectrum:
		if value < -TOLERANCE:
			return []
	return packed


func _fail(reason: String) -> void:
	printerr("Demos checkpoint: " + reason)
	quit(1)
