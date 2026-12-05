extends SceneTree

const UIProgression = preload("res://UI/Core/UIProgression.gd")


func _init() -> void:
	call_deferred("_run")


func _fail(message: String) -> void:
	printerr(message)
	quit(1)


func _run() -> void:
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	var gsm = root.get_node("GameStateManager")
	gsm.pending_boot.requested = true
	gsm.pending_boot.slot = -1
	gsm.pending_boot.scenario_id = "demos_normal"
	for _i in range(3000):
		var ready_shell = app.get_player_shell()
		if (app.game_root and app.game_root._started and ready_shell
				and ready_shell.instrument_input and ready_shell.instrument_input.farm):
			break
		await process_frame
	var shell = app.get_player_shell()
	if shell == null or shell.instrument_input == null or shell.instrument_input.farm == null:
		_fail("boot did not yield the instrument")
		return
	var input = shell.instrument_input
	var farm = input.farm
	var manager = shell.overlay_manager
	var board = manager.get_overlay("quests")
	root.get_node("ActiveBiomeManager").set_active_biome("Village")
	farm.economy.set_resource("🌱", 0, "shortfall probe")
	farm.economy.set_resource("🌊", 0, "shortfall probe")
	var cost := {"🌱": 5, "🌊": 13}
	var wave := QuestPipeline.supply_offer(CampaignRuntime.trade_in("🌊", "Village"))

	# Seed a live lookalike payout. A catalog listing or a bubbles stall
	# alone must not be reported as a wave trade.
	board._sync_market_pool()
	var bubbles := wave.duplicate(true)
	bubbles["id"] = 2000000000
	bubbles["supply_trade"] = false
	bubbles["reward_resources"] = {"🫧": 3}
	board._offer_pool = [bubbles]
	input._current_submenu = {"actions": {"Q": {
		"label": "💧/🌊", "enabled": false, "can_afford": false,
		"cost_display": "−🌱×5 · −🌊×13", "cost": cost,
	}}}
	input._handle_submenu_action("Q")
	var toast = shell._topmost_toast()
	if (toast == null or toast.home_key != "" or "market" in toast._raw_bbcode
			or "gather 🌱 in " not in toast._raw_bbcode):
		_fail("an unavailable wave must only leave gathering advice for seedlings")
		return

	UIProgression.note_plant_south("🌊")
	input._handle_submenu_action("Q")
	toast = shell._topmost_toast()
	var payout: String = board._offer_reward_text(wave)
	if (toast.home_key == "" or payout != "pays 🌊×3"
			or "Village market · Hearth Keepers %s for 10🍞" % payout not in toast._raw_bbcode
			or "buy" in toast._raw_bbcode or "🫧" in toast._raw_bbcode):
		_fail("the refusal must name the live stall's ask and exact payout")
		return
	var held_count: int = shell.quest_manager.active_quests.size()
	toast._tap_body(Vector2.ZERO)
	if (not board.visible or board.frame_id != "market"
			or board._selected_market_row().get("data", {}).get("id") != wave.id
			or shell.quest_manager.active_quests.size() != held_count):
		_fail("the toast must select the wave stall without accepting it")
		return

	UIProgression.note_plant_south("")
	var closed: Dictionary = input._short_resource_sources(cost)
	if closed["route"] != "" or "market" in closed["text"]:
		_fail("a wave stall that closed must drop out of refusal advice")
		return
	manager.open_event_home(toast.home_key)
	if not board._pick_cleared:
		_fail("an expired link must leave the Market unselected")
		return

	farm.economy.set_resource("🫧", 0, "shortfall probe")
	var other: Dictionary = input._short_resource_sources({"🫧": 4})
	manager.open_event_home(other["route"])
	if ("pays 🫧×3 for 10🍞" not in other["text"]
			or board._selected_market_row().get("data", {}).get("id") != bubbles.id):
		_fail("an ordinary stall must also link by its exact payout and ID")
		return
	print("MARKET_SHORTFALL_OK")
	quit()
