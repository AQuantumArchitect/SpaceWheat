extends "res://tests/smoke_test_base.gd"

## The story suggests the path. A player can chart it first with an empty wallet.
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
	var observation_frame = root.get_node_or_null("/root/ObservationFrame")
	var boot_manager = root.get_node_or_null("/root/BootManager")
	if gsm == null or observation_frame == null or boot_manager == null:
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
	_check(str(CampaignRuntime.charts().get("woodlot_door", "")) == "Woodlot",
		"runtime charts woodlot_door → Woodlot")
	_check(CampaignRuntime.chart_cost().is_empty(), "Chart is free")

	var state = gsm.save_load.new_game()
	state.unlocked_biomes.clear()
	state.unlocked_biomes.append("StarterForest")
	state.active_biome_name = "StarterForest"
	gsm.current_state = state
	gsm.current_scenario_id = "new_game_easy"
	observation_frame.BIOME_ORDER.clear()
	observation_frame.BIOME_ORDER.append("StarterForest")
	if observation_frame.has_method("set_neutral_biome"):
		observation_frame.set_neutral_biome("StarterForest")
	var abm = root.get_node_or_null("/root/ActiveBiomeManager")
	if abm and abm.has_method("set_biome_order"):
		abm.set_biome_order(["StarterForest"])
		abm.set_active_biome("StarterForest")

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

	_set_scrolls(farm, 0)
	_check(farm.open_biome("Village", true).get("success", false), "enter Village")
	var village = farm.grid.get_biome("Village")
	var labor: Dictionary = village.quantum_computer.register_map.axis(0)
	var patch := CaptainChips.chart_patch(farm, 0, labor)
	_check(patch.label == "Chart Woodlot" and patch.cost.is_empty(), "preview shows the free route")
	var instrument = farm.instrument
	if not instrument:
		_fail("instrument is mounted")
		_finish("Captain chart smoke")
		return
	var missing = instrument.action_enter_icon("Village", 99)
	_check(not missing.success and abm.get_active_biome() == "Village", "a missing seat leaves the player here")
	var result = instrument.action_enter_icon("Village", 0)
	_check(result.success and abm.get_active_biome() == "Woodlot", "Labor opens Woodlot before its beat")
	_check(_scrolls(farm) == 0, "an empty wallet permits crossing")
	_check(instrument.action_ascend_fractal().success and abm.get_active_biome() == "Village", "return to Village")
	farm.story_flags_fired["woodlot_door"] = true
	farm.story_flags_fired["spring_door"] = true
	_check(farm.chart_target_biome() == "FreshwaterSpring", "the Guide skips an already visited door")
	_finish("Captain chart smoke")
