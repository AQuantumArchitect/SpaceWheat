extends "res://tests/smoke_test_base.gd"

const Planting = preload("res://Core/Campaign/QuestPlanting.gd")
const CampaignGuide = preload("res://Core/Campaign/Guide.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")


class BiomeFixture:
	var quantum_computer := {"register_map": RegisterMap.new()}

	func seat(word: Dictionary) -> void:
		var register: RegisterMap = quantum_computer.register_map
		register.register_axis(register.num_qubits, word["north"], word["south"])


class GridFixture:
	var biomes: Dictionary = {}

	func get_biome(name: String):
		return biomes.get(name)

	func get_biome_names() -> Array:
		return biomes.keys()

	func get_plot_biome_assignments() -> Dictionary:
		var assignments := {}
		var row := 0
		for biome in biomes:
			assignments[Vector2i(5, row)] = biome
			row += 1
		return assignments


class WalletFixture:
	func get_resource(_resource: String) -> float:
		return 100.0


class PickerFixture:
	var current_biome := "Village"
	var current_submenu_name := "icon_injection"
	var current_submenu_data: Dictionary


class ShellFixture:
	extends Node
	var quest_manager: QuestManager
	var quantum_instrument: PickerFixture


class FarmFixture:
	extends Node
	var grid := GridFixture.new()
	var economy := WalletFixture.new()
	var known_icons: Array = []
	# The world tree is the one map of places: the fresh tree charts the root alone, so the run charts the Village before it stands there.
	var world_tree := WorldTree.from_campaign(CampaignRuntime.tree_rows())

	func get_known_icons() -> Array:
		return known_icons


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var farm := FarmFixture.new()
	root.add_child(farm)
	var gsm := root.get_node("GameStateManager")
	gsm.active_farm = farm
	var rail := root.get_node("ActiveBiomeManager")
	var shell := ShellFixture.new()
	var qm := QuestManager.new()
	shell.quest_manager = qm
	root.add_child(shell)
	shell.add_child(qm)
	shell.add_to_group("player_shell")
	var flags: Array = JSON.parse_string(FileAccess.get_file_as_string("res://Core/Quests/data/story_flags.json"))
	var voices: Dictionary = {}
	for flag in flags:
		if flag["id"] == "new_voices":
			voices = flag["arc_quest"]["state_predicates"][0]
			break
	qm.active_quests = {1: {"id": 1, "category": "ARC", "status": "active",
		"source_flag": "new_voices", "state_predicates": [voices]}}
	var word := {"north": "💨", "south": "🔨"}
	farm.known_icons = [word]
	for names in [["TheDemos", "Village"], ["Village", "TheDemos"]]:
		var holding: String = names[0]
		var missing: String = names[1]
		farm.grid.biomes = {"TheDemos": BiomeFixture.new(), "Village": BiomeFixture.new()}
		farm.grid.biomes[holding].seat(word)
		# Sharing a pole is not the same thing as seating the word.
		farm.grid.biomes[missing].seat({"north": word["north"], "south": "🌾"})
		rail.active_biome = holding
		farm.world_tree.mark_charted(farm.world_tree.node_for_biome("Village"))
		# The fixture farm is no Farm: it stands the tree by its path, as the rail above is set by hand.
		farm.world_tree.path = farm.world_tree.path_to(farm.world_tree.node_for_biome(holding))
		var text := UIProgression.objective_text()
		# The banner walks the tree's route to the place that lacks the word: the first press of
		# that route (Up out of the Village, Chart in from the Demos) is the key it names.
		var tree: WorldTree = farm.world_tree
		var route: Array = tree.route(tree.current(), tree.node_for_biome(missing))
		_check(not route.is_empty(), "the tree has a route from %s to %s" % [holding, missing])
		var first := str(route[0].get("verb", "")) if not route.is_empty() else ""
		var want_key := UIProgression._verb_key_of("ascend" if first == "ascend" else "chart")
		_check(UIProgression.objective_target_key() == want_key,
				"New Voices directs the player to %s from %s by %s [%s]" % [missing, holding, first, want_key])
		_check(text.contains("[%s]" % want_key), "the banner names that key: %s" % text)
		_check(qm._quest_predicate_score(voices, farm) == 0.0, "planting is still needed")
		farm.grid.biomes[missing].seat(word)
		_check(qm._quest_predicate_score(voices, farm) == 1.0, "New Voices is complete on a saturated island")
		_check(UIProgression.objective_target_key() == "",
				"all-present state gives no planting key")

	var seated := {"north": "🌾", "south": "👥"}
	farm.known_icons = [seated, word]
	farm.grid.biomes = {"TheDemos": BiomeFixture.new(), "Village": BiomeFixture.new()}
	farm.grid.biomes["TheDemos"].seat(seated)
	farm.grid.biomes["TheDemos"].seat(word)
	farm.grid.biomes["Village"].seat(seated)
	rail.active_biome = "Village"
	var picker := PickerFixture.new()
	picker.current_submenu_data = {"actions": {
		"Q": {"icon": seated, "label": "🌾/👥"},
		"E": {"icon": word, "label": "💨/🔨"},
	}}
	shell.quantum_instrument = picker
	_check(UIProgression.objective_target_key() == "E", "picker skips the already-seated option")
	picker.current_biome = "TheDemos"
	_check(UIProgression.objective_target_key() == "ESC", "picker closes when bound to the wrong biome")
	shell.quantum_instrument = null

	var gate_count := 0
	var plant_walk_count := 0
	for flag in flags:
		var offer = flag.get("arc_quest")
		var predicates: Array = flag.get("predicates", []).duplicate()
		if offer is Dictionary:
			predicates.append_array(offer.get("state_predicates", []))
		for pred in predicates:
			var kind: String = pred["type"]
			var gate := Planting.is_gate(pred)
			var fresh := kind in ["atom_count_gte", "atom_diversity_gte"]
			if not gate and not fresh and kind not in ["atom_in_biome", "home_biome_has_emoji", "biome_state_gte"]:
				continue
			var biome := str(pred.get("biome", "Village"))
			var atom := str(pred.get("atom", pred.get("emoji", word["north"])))
			var candidate := {"north": str(pred.get("north", atom)), "south": str(pred.get("south", "👥"))}
			if candidate["north"] == candidate["south"]:
				candidate["south"] = "🌾"
			farm.known_icons = [candidate]
			farm.grid.biomes = {biome: BiomeFixture.new()}
			if kind == "home_biome_has_emoji":
				farm.grid.biomes["StarterForest"] = BiomeFixture.new()
			var name: String = flag["id"]
			gate_count += int(gate)
			plant_walk_count += 1
			_check(Planting.resolve(farm, pred, biome, fresh).get("biome", "") == biome,
					"%s offers the missing word in the eligible biome" % name)
			if gate and pred.has("north"):
				qm._state_projection.record_action("inject_icon", {"success": true, "biome": biome})
				_check(qm._quest_predicate_score(pred, farm) == 0.0,
						"%s requires its own word despite a planting receipt" % name)
			for target in farm.grid.biomes.values():
				target.seat(candidate)
			if pred.has("biome") and biome != "TheDemos":
				farm.grid.biomes["TheDemos"] = BiomeFixture.new()
			_check(not Planting.resolve(farm, pred, biome, fresh).has("biome"),
					"%s cannot direct planting a seated word" % name)
			if gate:
				_check(qm._quest_predicate_score(pred, farm) == 1.0,
						"%s can be completed without a duplicate plant" % name)
	_check(gate_count >= 2 and plant_walk_count > gate_count, "swept gate and composition planting objectives")

	gsm.active_farm = null
	shell.free()
	farm.free()
	_finish("quest planting")
