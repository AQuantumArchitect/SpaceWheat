@tool
extends SceneTree

## deals_pinned_probe.gd: what a player pays and receives for today's single market
## contract and today's supply trade, written as a trace so tests/test_deals_pinned.py
## can hold it against the numbers main produced BEFORE the deals refactor.
##
## Real QuestPipeline / MarketContract / QuestManager; the lattice, economy and farm
## are fakes that only record what they are asked. One `DEAL_PIN {json}` line per case.
##
##   godot --headless --script tests/deals_pinned_probe.gd


class FakeEconomy extends Node:
	var resources: Dictionary = {}
	var ops: Array = []

	func get_resource(emoji: String):
		return resources.get(emoji, 0)

	func get_resource_units(emoji: String):
		return resources.get(emoji, 0)

	func remove_resource(emoji: String, amount, reason: String = "") -> bool:
		if get_resource(emoji) < amount:
			return false
		resources[emoji] = get_resource(emoji) - amount
		ops.append(["remove", emoji, int(amount), reason])
		return true

	func add_resource(emoji: String, amount, reason: String = "") -> void:
		resources[emoji] = get_resource(emoji) + amount
		ops.append(["add", emoji, int(amount), reason])


class FakeLattice extends RefCounted:
	var calls: Array = []
	var economy: FakeEconomy = null
	var marked_held: Array = []

	func _init(e: FakeEconomy = null) -> void:
		economy = e

	func synthesize_and_exercise(emoji: String, faction_name: String = "", biome_name: String = "") -> Dictionary:
		calls.append([emoji, faction_name, biome_name])
		if economy != null:
			economy.add_resource("🍞", 2, "contract_exercise")
		return {"ok": true, "outcome": "🍞", "classical_reward": 2}

	func mark_held(id: int) -> void:
		marked_held.append(id)


class FakeFarm extends RefCounted:
	var lattice = null
	var standing: Array = []

	func get_market_lattice():
		return lattice

	func apply_standing_deltas(faction_name: String, deltas: Dictionary, _announce: bool = true) -> void:
		var d := {}
		var keys: Array = deltas.keys()
		keys.sort()
		for k in keys:
			d[str(k)] = snappedf(float(deltas[k]), 0.0001)
		standing.append([faction_name, d])


class FakeGSM extends RefCounted:
	var farm: FakeFarm
	var player_progress = null

	func _init(f: FakeFarm) -> void:
		farm = f

	func get_active_farm():
		return farm


class TestQuestManager extends QuestManager:
	var fake_gsm: FakeGSM

	func _get_gsm():
		return fake_gsm


func _init() -> void:
	_market_case("market_deliver", 5)
	_market_case("market_short", 1)
	_market_abandon()
	_supply_case("supply_single", {"🌾": 3}, {"🌾": 3})
	_supply_case("supply_short", {"🌾": 3}, {"🌾": 1})
	_supply_case("supply_multi", {"🌾": 3, "🧺": 1}, {"🌾": 3, "🧺": 1})
	_supply_abandon({"🌾": 3})
	quit(0)


func _rig(wallet: Dictionary) -> Dictionary:
	var econ := FakeEconomy.new()
	for k in wallet:
		econ.resources[k] = wallet[k]
	var farm := FakeFarm.new()
	farm.lattice = FakeLattice.new(econ)
	var qm := TestQuestManager.new()
	qm.fake_gsm = FakeGSM.new(farm)
	qm.connect_to_economy(econ)
	return {"econ": econ, "farm": farm, "qm": qm}


func _market_offer() -> Dictionary:
	var c = MarketContract.make("🌾", "Hearth Keepers", "Village", 1, 17, 0.0, 99, "🍞", 3.0)
	c.set_meta("pair_a", "Village")
	c.set_meta("pair_b", "HearthKeepers")
	c.set_meta("tension", 0.2)
	c.set_meta("shared", true)
	var offer: Dictionary = QuestPipeline.from_market_contract(c, null)
	# The planner draws from the faction's cloud; pin the settlement on a fixed bundle.
	# (`pay` is the deal's own field; main has no such field, and ignores it.)
	offer["reward_resources"] = {"🍞": 4}
	offer["pay"] = {"🍞": 4}
	return offer


func _supply_offer(give: Dictionary) -> Dictionary:
	return QuestPipeline.supply_offer({"emoji": "🍞", "biome": "Village", "faction": "Hearth Keepers", "get": 4, "give": give})


func _held_names(qm) -> Array:
	return qm.active_quests.keys()


func _market_case(label: String, held_wallet: int) -> void:
	var r := _rig({"🌾": held_wallet})
	var qm = r["qm"]
	var offer := _market_offer()
	var accepted: bool = qm.accept_quest(offer)
	var id := int(offer["id"])
	var ok: bool = qm.complete_quest(id)
	print("DEAL_PIN " + JSON.stringify({
		"case": label,
		"offer": {"resource": offer.get("resource"), "quantity": int(offer.get("quantity", 0)),
				"faction": offer.get("faction"), "biome": offer.get("biome"), "reward_resources": offer.get("reward_resources")},
		"accepted": accepted, "completed": ok,
		"error": qm.last_complete_error,
		"ops": r["econ"].ops, "lattice_calls": r["farm"].lattice.calls,
		"standing": r["farm"].standing, "wallet": r["econ"].resources,
		"active": qm.active_quests.has(id), "completed_n": qm.completed_quests.size(),
	}))


func _market_abandon() -> void:
	var r := _rig({"🌾": 5})
	var qm = r["qm"]
	var offer := _market_offer()
	qm.accept_quest(offer)
	qm.fail_quest(int(offer["id"]), "player_action")
	print("DEAL_PIN " + JSON.stringify({"case": "market_abandon", "standing": r["farm"].standing,
			"ops": r["econ"].ops, "failed_n": qm.failed_quests.size()}))


func _supply_case(label: String, give: Dictionary, wallet: Dictionary) -> void:
	var r := _rig(wallet)
	var qm = r["qm"]
	var offer := _supply_offer(give)
	var accepted: bool = qm.accept_quest(offer)
	var id := int(offer["id"])
	var presses := 0
	var ok := false
	var guard := 0
	while qm.active_quests.has(id) and guard < 8:
		guard += 1
		var landed: bool = qm.complete_quest(id)
		if not landed:
			break
		ok = true
		presses += 1
	print("DEAL_PIN " + JSON.stringify({
		"case": label,
		"offer": {"quantity": int(offer.get("quantity", 0)), "resource": offer.get("resource"),
				"reward_resources": offer.get("reward_resources"), "faction": offer.get("faction")},
		"accepted": accepted, "completed": ok and not qm.active_quests.has(id),
		"presses": presses, "error": qm.last_complete_error,
		"ops": r["econ"].ops, "lattice_calls": r["farm"].lattice.calls,
		"standing": r["farm"].standing, "wallet": r["econ"].resources,
		"active": qm.active_quests.has(id), "completed_n": qm.completed_quests.size(),
	}))


func _supply_abandon(give: Dictionary) -> void:
	var r := _rig({"🌾": 3})
	var qm = r["qm"]
	var offer := _supply_offer(give)
	qm.accept_quest(offer)
	qm.fail_quest(int(offer["id"]), "player_action")
	print("DEAL_PIN " + JSON.stringify({"case": "supply_abandon", "standing": r["farm"].standing,
			"ops": r["econ"].ops, "failed_n": qm.failed_quests.size()}))
