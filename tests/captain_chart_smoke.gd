extends "res://tests/smoke_test_base.gd"

## Captain [7] R = Chart: the one way in. Boots a real farm (a fresh boot: the root alone)
## and drives the real Farm.can_chart / Farm.chart on the world tree:
##   - no door open        → the door is closed: nothing opens, nothing is spent
##   - woodlot_door open, 📜 < 5 → refused, names the place and the need, spends 0
##   - woodlot_door open, 📜 ≥ 5 → Chart opens Woodlot, spends 5📜, stands you in it
##   (the price is the tree row's 📜, Carrion Throne paperwork, since #103 — not 🦅)
##   - chip/label reads "Chart Woodlot" while the cursor's Chart opens it
##   - charting again is a free step in
##   - two doors open → the first in story-flag file order is the banner's target
##   - a resolved door is closed again
## Run: godot --headless --script tests/captain_chart_smoke.gd

const ToolConfigScript = preload("res://Core/GameState/ToolConfig.gd")
const CaptainChips = preload("res://Core/UI/CaptainChipResolvers.gd")


class QMStub:
	extends Node
	var flags: Array = []
	var resolved: Dictionary = {}

	func get_all_story_flags() -> Array:
		return flags

	func flag_door_is_resolved(flag_id: String) -> bool:
		return bool(resolved.get(flag_id, false))

	func flag_is_live(_flag_id: String) -> bool:
		return true


func _init() -> void:
	call_deferred("_run")


func _scrolls(farm) -> int:
	return int(floor(float(farm.economy.get_resource("📜"))))


func _set_scrolls(farm, n: int) -> void:
	var have := _scrolls(farm)
	if have < n:
		farm.economy.add_resource("📜", n - have, "chart_smoke")
	elif have > n:
		farm.economy.remove_resource("📜", have - n, "chart_smoke")


func _run() -> void:
	print("\n=== Captain chart smoke ===")
	var gsm = root.get_node_or_null("/root/GameStateManager")
	var boot_manager = root.get_node_or_null("/root/BootManager")
	if gsm == null or boot_manager == null:
		_fail("autoloads available")
		_finish("Captain chart smoke")
		return

	# Story flags in file order; a stub QM stands in for the shell-owned one.
	var qm := QMStub.new()
	qm.name = "QuestManager"
	var flags_res: Dictionary = preload("res://Core/Config/JsonFileLoader.gd").load_json(
			"res://Core/Quests/data/story_flags.json", {"context": "chart_smoke"})
	qm.flags = flags_res.get("data", []) if flags_res.get("data") is Array else []
	root.add_child(qm)
	_check(qm.flags.size() > 0, "story_flags.json loaded (%d flags)" % qm.flags.size())
	_check(CampaignRuntime.door_for("woodlot_door") == "Woodlot", "the tree's rows say woodlot_door opens Woodlot")

	var state = gsm.save_load.new_game()
	# A new game: a fresh boot charts the root alone; the player charts the Forest and the Village.
	gsm.current_state = state
	gsm.current_scenario_id = "new_game_easy"

	gsm.active_farm = gsm.session_lifecycle.create_farm()
	var farm = gsm.active_farm
	await gsm.session_lifecycle.await_farm_ready(farm)
	var biome_boot = boot_manager.boot_initial_biomes(farm, state)
	if not biome_boot.get("success", false):
		_fail("biome boot: %s" % str(biome_boot))
		_finish("Captain chart smoke")
		return
	if farm.has_method("finalize_initial_biome_boot"):
		farm.finalize_initial_biome_boot()
	await gsm.apply_state_to_game(state)
	var frames := 0
	while frames < 30 and (farm.grid == null or farm.economy == null):
		await process_frame
		frames += 1
	_check(farm.economy != null, "farm economy ready")
	_check(farm.world_tree != null, "the farm owns a world tree")

	# apply_state_to_game may restore flags/biomes from the fresh state — reset.
	farm.story_flags_fired.clear()
	var tree = farm.world_tree
	var village: String = tree.node_for_biome("Village")
	var forest: String = tree.node_for_biome("StarterForest")
	_check(tree.charted_names() == ["TheDemos"], "a fresh boot charts the root alone: %s" % str(tree.charted_names()))
	# The root holds three registers; the Guide's walk to the uncharted Forest
	# names the plot key for its register, then Chart (Chart takes the register
	# under the cursor).
	var root_biome = farm.grid.get_biome("TheDemos")
	_check(root_biome != null and root_biome.quantum_computer.register_map.num_qubits == 3,
			"a fresh boot's root holds three registers")
	var plot_keys: Array = InputBindingRegistry.get_plot_keys()
	for place in ["StarterForest", "Village"]:
		var line: Dictionary = Guide._travel(place, {})
		var node: String = tree.node_for_biome(place)
		var route: Array = tree.route(tree.current(), node)
		var want_key: String = str(plot_keys[int(route[0].get("index", -1))]).to_upper()
		var keys: Array = line.get("keys", [])
		_check(keys.size() == 2 and str(keys[0]) == want_key and str(keys[1]) == Guide._verb("chart"),
				"the walk to %s presses its register's plot key %s, then Chart: %s" % [place, want_key, str(line)])
	var scrolls_before := _scrolls(farm)
	var free_forest: Dictionary = farm.chart(forest)
	_check(bool(free_forest.get("success", false)) and free_forest.get("paid", {"x": 1}).is_empty(),
			"Chart on the Forest costs nothing: %s" % str(free_forest))
	_check(tree.current() == forest and farm.grid.has_biome("StarterForest"), "the free Chart stands you in the Forest")
	var free_village: Dictionary = farm.chart(village)
	_check(bool(free_village.get("success", false)) and free_village.get("paid", {"x": 1}).is_empty(),
			"Chart on the Village costs nothing: %s" % str(free_village))
	_check(tree.current() == village and tree.is_charted(village), "the free Chart stands you in the Village")
	_check(_scrolls(farm) == scrolls_before, "the two free charts spent nothing")
	var woodlot: String = tree.node_for_biome("Woodlot")
	var spring: String = tree.node_for_biome("FreshwaterSpring")
	var lantern: String = tree.node_for_biome("Lanternfall")
	_check(woodlot != "" and spring != "" and lantern != "", "the three door places are rows of the tree")
	_check(tree.parent(woodlot) == village, "Woodlot hangs from the Village")
	_check(int(tree.price(woodlot).get("📜", 0)) == 5 and tree.price(woodlot).size() == 1, "Woodlot's row prices it 5📜")

	# --- 1. No open door: nothing opens, nothing is spent -----------------
	_check(farm.open_doors().is_empty(), "no fired door → no open door")
	_check(farm.open_door_name() == "", "no door name to point at")
	_set_scrolls(farm, 8)
	var closed: Dictionary = farm.can_chart(woodlot)
	_check(not bool(closed.get("ok", true)) and str(closed.get("error", "")) == "door_closed", "closed door refuses: %s" % str(closed))
	var r0: Dictionary = farm.chart(woodlot)
	_check(not bool(r0.get("success", true)), "chart on a closed door fails")
	_check(_scrolls(farm) == 8 and not tree.is_charted(woodlot), "a closed door spends nothing and opens nothing")
	_check(CaptainChips.chart_patch(farm).is_empty(), "no open door: the controls patch has nothing to name")

	# --- 2. woodlot_door open, 📜 short: refuse, spend nothing --------------
	farm.story_flags_fired["woodlot_door"] = 0
	_check(farm.open_door_name() == "Woodlot", "woodlot_door open → the door names Woodlot")
	_set_scrolls(farm, 2)
	var gate: Dictionary = farm.can_chart(woodlot)
	_check(not bool(gate.get("ok", true)), "chart gate refuses at 2📜")
	_check(bool(gate.get("short", false)), "refusal is a price shortfall")
	var msg := str(gate.get("message", ""))
	_check("Chart Woodlot" in msg and "5📜" in msg, "refusal names the place and the need: %s" % msg)
	var r2: Dictionary = farm.chart(woodlot)
	_check(not bool(r2.get("success", true)) and bool(r2.get("blocked", false)), "short chart is blocked")
	_check(_scrolls(farm) == 2, "short chart spent nothing")
	_check(not tree.is_charted(woodlot) and not farm.world_tree.charted_names().has("Woodlot"), "Woodlot not opened on refusal")

	# --- 3. woodlot_door open, 📜 ≥ 5: Chart opens Woodlot ------------------
	_set_scrolls(farm, 8)
	var r_info: Dictionary = ChipResolverRegistry.resolve(
			ToolConfigScript.get_action("captain", "R"), ChipContext.new(null, -1, false, farm))
	_check(str(r_info.get("action", "")) == "chart", "the Captain's R dispatches chart")
	var patch: Dictionary = CaptainChips.chart_patch(farm)
	_check(str(patch.get("label", "")) == "Chart Woodlot", "chip reads Chart Woodlot (%s)" % str(patch.get("label", "")))
	_check(int((patch.get("cost", {}) as Dictionary).get("📜", 0)) == 5, "chip advertises 5📜")
	var eagles_before := int(farm.economy.get_resource("🦅"))
	var r3: Dictionary = farm.chart(woodlot)
	_check(bool(r3.get("success", false)), "chart succeeds: %s" % str(r3.get("message", "")))
	_check(str(r3.get("biome_name", "")) == "Woodlot" and not bool(r3.get("entered", true)), "chart opened Woodlot (not a free step)")
	_check(_scrolls(farm) == 3, "chart spent 5📜 (8→%d)" % _scrolls(farm))
	_check(int(farm.economy.get_resource("🦅")) == eagles_before, "chart spent no 🦅")
	_check(tree.is_charted(woodlot), "Woodlot is charted on the tree")
	_check(farm.world_tree.charted_names().has("Woodlot"), "Woodlot is charted in the tree")
	_check(tree.current() == woodlot, "chart stood the player in Woodlot")
	_check(farm.open_doors().is_empty(), "the opened door no longer points anywhere")

	# --- 4. charting again is a free step in -----------------------------------
	_check(bool(farm.go_up().get("success", false)) and tree.current() == village, "Up steps back to the Village")
	var before := _scrolls(farm)
	var again: Dictionary = farm.chart(woodlot)
	_check(bool(again.get("success", false)) and bool(again.get("entered", false)), "charting a charted place steps in")
	_check(_scrolls(farm) == before, "a free step costs nothing")

	# --- 5. two doors open: first in story-flag file order -----------------------
	_check(bool(farm.go_up().get("success", false)), "Up again")
	farm.story_flags_fired["lantern_door"] = 0
	farm.story_flags_fired["spring_door"] = 0
	_check(farm.open_door_name() == "FreshwaterSpring",
		"spring_door precedes lantern_door in file order (%s)" % farm.open_door_name())
	_check(CaptainChips.chart_patch(farm).get("label", "") == "Chart FreshwaterSpring",
		"controls/caption patch names the same place")

	# --- 6. resolved doors close again ---------------------------------------------
	qm.resolved["spring_door"] = true
	_check(farm.open_door_name() == "Lanternfall", "resolved spring_door → next open door")
	qm.resolved["lantern_door"] = true
	_check(farm.open_doors().is_empty(), "all doors resolved → nothing to chart")

	_finish("Captain chart smoke")
