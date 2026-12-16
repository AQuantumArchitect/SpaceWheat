extends "res://tests/smoke_test_base.gd"

## deals_page_probe.gd: the Deals page on the C board, built headless.
##
## One page of glyph lines: sections are `faction/<issuer>@tag` scopes, each offer and each
## held deal is a line of the language. Prints one `DEALS_LINE <sentence>` per line the page
## holds (GlyphPage.all_text(): scope + line, the whole sentence), so tests/test_deals_page.py
## can feed every one through the reference parser in tests/test_glyph_language.py.
##
##   godot --headless --script tests/deals_page_probe.gd


class StubQM:
	extends Node
	var rows: Array = []
	var story_offers: Dictionary = {}
	func commitment_quests() -> Array:
		return rows
	func hands_held() -> int:
		var n := 0
		for q in rows:
			n += Deal.hands_needed(q)
		return n


func _init() -> void:
	call_deferred("_run")


func _offer(id: int, faction: String, res: String, qty: int, pay: Dictionary) -> Dictionary:
	var q := Quest.make(Quest.SOURCE_MARKET, {
		"id": id, "status": Quest.STATUS_OFFERED, "type": QuestTypes.Type.DELIVERY,
		"faction": faction, "biome": "Village", "biome_name": "Village",
		"resource": res, "quantity": qty, "reward_resources": pay, "market_offer_id": id,
		"time_limit": -1.0,
	})
	Deal.stamp(q, true, {res: qty}, pay)
	return q


func _run() -> void:
	var board := QuestBoard.new()
	root.add_child(board)
	var stub := StubQM.new()
	root.add_child(stub)
	board.quest_manager = stub

	# a held two-piece trade with one piece delivered, and a held single-piece contract
	var held_trade := QuestPipeline.supply_offer({"emoji": "🍞", "biome": "Village", "faction": "Hearth Keepers",
			"get": 4, "give": {"🌾": 3, "🧺": 1}})
	held_trade["status"] = "active"
	held_trade["pieces_done"] = ["🌾"]
	Deal.mirror(held_trade)
	var held_one := _offer(31, "Millwright's Union", "🌾", 5, {"🍞": 2})
	held_one["status"] = "active"
	stub.rows = [held_trade, held_one]

	# offers: a live one, a live one that moved, a locked one, a table trade, a 2-piece trade
	var live := _offer(41, "Millwright's Union", "🌾", 6, {"🍞": 3})
	var moved := _offer(42, "Hearth Keepers", "🌾", 9, {"👥": 2})
	moved["quote_p"] = 0.9
	var locked := _offer(43, "Hearth Keepers", "🧺", 2, {"🍞": 1})
	locked["locked"] = true
	locked["lock_seconds_left"] = 42.0
	locked["live_ask"] = 3
	var trade := QuestPipeline.supply_offer({"emoji": "🧺", "biome": "Village", "faction": "Hearth Keepers",
			"get": 2, "give": {"🌾": 3}})
	var trade2 := QuestPipeline.supply_offer({"emoji": "👥", "biome": "Village", "faction": "Millwright's Union",
			"get": 1, "give": {"🌾": 3, "🧺": 1}})
	board._offer_pool = [live, moved, locked, trade, trade2]
	board.set_frame(QuestBoard.FRAME_DEALS)
	# make the "moved" offer news: it was last looked at when its marginal was .2 and its ask 5: a certainty breaking is news
	board._shown[42] = {"p": 0.2, "ask": 5}
	board._render_all()
	await process_frame
	board._render_all()

	var page = board._deals_page
	_check(page != null, "the deals page exists")
	if page != null:
		for line in page.all_text():
			print("DEALS_LINE " + line)
		_check(page.row_count() == 7, "two held + five offers = seven lines (got %d)" % page.row_count())
		var held_rows := 0
		for i in range(page.row_count()):
			if page.row_mark(i) == "lit":
				held_rows += 1
		_check(held_rows == 2, "the two held deals are lit")
		# every row is clickable: a click on any token selects its row, never accepts
		var rows: Array = board._deal_rows()
		_check(rows.size() == 7, "the page's rows are the board's rows")

	# the board opens on the deals page, from any other frame, and the tabs are two
	board.set_frame(QuestBoard.FRAME_MANIFOLD)
	board._on_activated()
	_check(board.frame_id == QuestBoard.FRAME_DEALS, "the board opens on the Deals page")
	_check(board.frame_ids == [QuestBoard.FRAME_MANIFOLD, QuestBoard.FRAME_DEALS], "C has two tabs: Manifold and Deals")
	print("DEALS_OPEN " + JSON.stringify({"frame": board.frame_id, "frames": board.frame_ids}))
	_finish("Deals page probe")
