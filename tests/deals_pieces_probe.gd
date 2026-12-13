@tool
extends SceneTree

## deals_pieces_probe.gd: the pieces of a deal and the hands they hold.
##
## A deal is |pay><ask| with one PIECE per ask emoji. R delivers the next piece the wallet
## covers; the pay lands with the last piece; each undelivered piece holds one hand
## (QuestManager.HANDS_MAX = 6); an accept that needs more hands than are free is refused
## whole, with the numbers. Real QuestPipeline / QuestManager, fake lattice / economy / farm.
## One `DEAL_PIECES {json}` line per case.
##
##   godot --headless --script tests/deals_pieces_probe.gd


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
	_partial_delivery()
	_not_affordable()
	_refusal_names_the_numbers()
	_refusal_is_whole()
	_abandon_per_piece()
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


func _trade(give: Dictionary, biome: String = "Village") -> Dictionary:
	return QuestPipeline.supply_offer({"emoji": "🍞", "biome": biome, "faction": "Hearth Keepers", "get": 4, "give": give})


func _emit(label: String, d: Dictionary) -> void:
	d["case"] = label
	print("DEAL_PIECES " + JSON.stringify(d))


## |🍞×4⟩⟨🌾×3 🧺×1|: the wallet covers one piece, R delivers it, the hand frees, the pay waits.
func _partial_delivery() -> void:
	var r := _rig({"🌾": 3})
	var qm = r["qm"]
	var econ = r["econ"]
	var offer := _trade({"🌾": 3, "🧺": 1})
	var id := int(offer["id"])
	var out := {"need_on_offer": Deal.hands_needed(offer)}
	out["accepted"] = qm.accept_quest(offer)
	out["hands_after_accept"] = qm.hands_held()
	out["first_press"] = qm.complete_quest(id)
	var held: Dictionary = qm.active_quests.get(id, {})
	out["pieces_done_1"] = held.get("pieces_done", [])
	out["hands_after_piece"] = qm.hands_held()
	out["still_active"] = qm.active_quests.has(id)
	out["pay_granted_early"] = econ.get_resource("🍞") > 0
	out["mirror_after_piece"] = [held.get("resource"), held.get("quantity")]
	out["second_press_short"] = qm.complete_quest(id)
	out["error_short"] = qm.last_complete_error
	econ.resources["🧺"] = 1
	out["second_press"] = qm.complete_quest(id)
	out["done"] = not qm.active_quests.has(id)
	out["hands_end"] = qm.hands_held()
	out["pay"] = econ.get_resource("🍞")
	out["completed_n"] = qm.completed_quests.size()
	out["ops"] = econ.ops
	_emit("partial_delivery", out)


func _not_affordable() -> void:
	var r := _rig({})
	var qm = r["qm"]
	var offer := _trade({"🌾": 3, "🧺": 1})
	qm.accept_quest(offer)
	var ok: bool = qm.complete_quest(int(offer["id"]))
	_emit("not_affordable", {"ok": ok, "error": qm.last_complete_error, "hands": qm.hands_held()})


## Five hands held; a two-piece deal needs two and only one is free.
func _refusal_names_the_numbers() -> void:
	var r := _rig({})
	var qm = r["qm"]
	for i in range(5):
		qm.accept_quest(_trade({"🌾": 1}, "Held%d" % i))
	var big := _trade({"🌾": 3, "🧺": 1}, "Big")
	var ok: bool = qm.accept_quest(big)
	_emit("refusal", {"held": qm.hands_held(), "accepted": ok, "message": qm.last_accept_error,
			"active": qm.active_quests.has(int(big["id"])), "free": qm.hands_free()})


## The one-piece deal that fits is taken; refusing the two-piece one changed nothing.
func _refusal_is_whole() -> void:
	var r := _rig({})
	var qm = r["qm"]
	for i in range(5):
		qm.accept_quest(_trade({"🌾": 1}, "Held%d" % i))
	var before: int = qm.active_quests.size()
	qm.accept_quest(_trade({"🌾": 3, "🧺": 1}, "Big"))
	var small := _trade({"🌾": 2}, "Small")
	var ok: bool = qm.accept_quest(small)
	_emit("refusal_is_whole", {"active_before": before, "active_after_refusal": before,
			"small_accepted": ok, "held": qm.hands_held(), "free": qm.hands_free()})


## Abandoning costs what it costs today per undelivered piece only.
func _abandon_per_piece() -> void:
	var r := _rig({"🌾": 3})
	var qm = r["qm"]
	var offer := _trade({"🌾": 3, "🧺": 1})
	qm.accept_quest(offer)
	qm.complete_quest(int(offer["id"]))
	qm.fail_quest(int(offer["id"]), "player_action")
	var one := _rig({})
	var q1 = one["qm"]
	var single := _trade({"🌾": 1}, "Single")
	q1.accept_quest(single)
	q1.fail_quest(int(single["id"]), "player_action")
	_emit("abandon_per_piece", {"standing_partial": r["farm"].standing, "standing_single": one["farm"].standing,
			"failed_n": qm.failed_quests.size()})
