extends SceneTree

## Read an isolated Demos save at the held or settled Millwright lesson.
## Usage: godot --headless --script tools/campaign/export_millwright_checkpoint.gd --
##        <saved .tres> <verified gameplay-bundle SHA-256> <output JSON>

const BIOMES := ["TheDemos", "Village", "StarterForest"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3:
		_fail("expected save path, bundle SHA-256 and output path")
		return
	var state := ResourceLoader.load(args[0], "", ResourceLoader.CACHE_MODE_IGNORE) as GameState
	if state == null or state.scenario_id != "demos_normal" or state.active_biome_name != "TheDemos":
		_fail("expected an isolated Demos save")
		return
	if Array(state.unlocked_biomes) != BIOMES or int(state.reap_count) != 0:
		_fail("checkpoint is outside the signed tutorial contract")
		return

	var held: Array = []
	var has_lesson := false
	for q in state.quest_state.get("active", {}).values():
		if str(q.get("tutorial_teaches", "")) == "contracts":
			has_lesson = true
		elif q.get("lesson_offer", false) and q.get("supply_trade", false):
			held.append({
				"id": int(q.get("id", -1)),
				"faction": str(q.get("faction", "")),
				"give": q.get("give", {}),
				"get": q.get("reward_resources", {}),
			})
		else:
			_fail("checkpoint carries another active commitment")
			return
	var completed: Array = state.quest_state.get("completed", [])
	var settlements := completed.filter(func(q): return int(q.get("id", -1)) == 900085403)
	var finished_lesson := completed.any(func(q): return q.get("tutorial_teaches") == "contracts")
	var settled := not has_lesson and held.is_empty() and settlements.size() == 1 and finished_lesson
	if not settled and (not has_lesson or held.size() != 1 or not settlements.is_empty()):
		_fail("expected exactly one held or settled fixed Millwright offer")
		return

	var biomes: Array = []
	var seen_pairs := {}
	for name in BIOMES:
		var saved: Dictionary = state.biome_states.get(name, {})
		var axes: Array = saved.get("register_axes", []).duplicate()
		axes.sort_custom(func(a, b): return int(a.qubit) < int(b.qubit))
		var poles: Array = []
		for axis in axes:
			var pair := [axis.north, axis.south]
			if seen_pairs.has(pair):
				_fail("shared register groups are unsupported in this checkpoint")
				return
			seen_pairs[pair] = true
			poles.append(pair)
		var matrix: Dictionary = saved.get("density_matrix", {}).duplicate()
		if matrix.get("format") == "csr":
			matrix["row_ptr"] = PackedInt32Array(matrix.get("row_ptr", []))
			matrix["col_idx"] = PackedInt32Array(matrix.get("col_idx", []))
			matrix["values_real"] = PackedFloat64Array(matrix.get("values_real", []))
			matrix["values_imag"] = PackedFloat64Array(matrix.get("values_imag", []))
		else:
			matrix["data"] = PackedFloat64Array(matrix.get("data", []))
		var dim := int(matrix.get("dim", 0))
		if dim < 1 or dim > 32 or dim != (1 << poles.size()):
			_fail("invalid density dimensions for %s" % name)
			return
		var rho := ComplexMatrix.new(dim)
		rho._from_packed_auto(matrix)
		biomes.append({"name": name, "registers": poles, "rho": Array(rho._to_packed())})

	var file := FileAccess.open(args[2], FileAccess.WRITE)
	if file == null:
		_fail("could not open checkpoint output path")
		return
	var words: Array = []
	for word in state.known_icons:
		words.append([word.north, word.south])
	var packet := {
		"schema": "spacewheat-closed-demos/1",
		"bundle_sha256": args[1],
		"lesson": "wayfinding" if settled else "contracts",
		"biomes": biomes,
		"wallet": state.all_emoji_credits,
		"known_icons": words,
		"held": held,
		"shared_register_groups": [],
	}
	if settled:
		packet["settled"] = 900085403
	file.store_string(JSON.stringify(packet, "", false, true) + "\n")
	file.close()
	quit(0)


func _fail(reason: String) -> void:
	printerr("Demos checkpoint: " + reason)
	quit(1)
