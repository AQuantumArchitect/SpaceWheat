extends "res://tests/smoke_test_base.gd"

## QuestBoard item paging — the six GHJKL; keys must be able to reach EVERY row
## of a longer list, not just the first six.
##
## Regression guard for the 2026-08-10 fix: the lists rendered exactly MAX_VISIBLE_ITEMS
## rows and then printed "... N more not shown".
## 2026-12-11 (Deals): the Market stall ring and the Commitments tab are ONE page of glyph
## lines (GlyphPage), six lines to a page, a page being one issuer's slice. Held deals and
## offers page together; the six keys address the page being shown.


class StubQuestManager:
	extends Node
	var rows: Array = []
	func commitment_quests() -> Array:
		return rows


func _init() -> void:
	call_deferred("_run")


func _make_commitments(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({
			"id": 2000 + i,
			"faction": "TestFaction",
			"resource": "🌾",
			"quantity": i + 1,
			"status": "active",
			"category": "DELIVERY",
		})
	return out


func _make_offers(n: int) -> Array:
	# Distinct descending quantities so MAGNITUDE sort is a stable identity map:
	# offer i lands at index i, and a page's contents are exactly predictable.
	var out: Array = []
	for i in range(n):
		out.append({
			"id": 1000 + i,
			"faction": "TestFaction",
			"resource": "🌾",
			"quantity": n - i,
			"tension": 0.0,
			"reward_resources": {"🍞": 1.0},
		})
	return out


func _visible_row_names(board) -> Array:
	var names: Array = []
	for child in board._body_box.get_children():
		if str(child.name).begins_with("BoardRow_"):
			names.append(str(child.name))
	return names


func _quantities_on_page(board) -> Array:
	# Quantities on the page being shown.
	var rows: Array = board._deal_rows()
	var start: int = board._page_first_row()
	var out: Array = []
	for i in range(board.MAX_VISIBLE_ITEMS):
		if start + i < rows.size():
			var data = rows[start + i].get("data", {})
			out.append(int(data.get("quantity", -1)) if data is Dictionary else -1)
	return out


func _run() -> void:
	print("\n=== QuestBoard item paging smoke ===")

	var board := QuestBoard.new()
	root.add_child(board)
	await process_frame
	board.activate()
	await process_frame

	board.set_frame(QuestBoard.FRAME_DEALS)
	board._market_sort_mode = MarketView.SortMode.MAGNITUDE
	board._offer_pool = _make_offers(15)
	board._render_all()
	await process_frame
	var page = board._deals_page

	# --- 15 offers are 15 lines over three pages of six, six, three --------
	_check(board._current_row_count() == 15, "all 15 offers are lines on the page",
		"got %d" % board._current_row_count())
	_check(page.page_count() == 3, "fifteen lines page six at a time",
		"got %d" % page.page_count())
	_check(board._page_first_row() == 0, "opens on the first page")
	var page0 := _quantities_on_page(board)
	_check(page0 == [15, 14, 13, 12, 11, 10], "page 0 holds the top 6 by magnitude",
		"got %s" % str(page0))
	_check(_visible_row_names(board).size() == 0, "no per-row board nodes remain (the page draws its own lines)")

	# --- D steps the page; the cursor is dragged onto it -------------------
	board._on_navigate(Vector2i(1, 0))
	await process_frame
	_check(board._page_first_row() == 6, "D turns to the second page",
		"got %d" % board._page_first_row())
	_check(board._selected_index == 6, "the cursor follows onto the new page",
		"got %d" % board._selected_index)
	board._on_navigate(Vector2i(-1, 0))
	await process_frame

	# --- G-; select ABSOLUTE rows on the current page ----------------------
	board._select(1)
	await process_frame
	_check(board._selected_index == 1, "G-; selects an absolute row",
		"got %d" % board._selected_index)
	var sel: Dictionary = board._get_selected_offer()
	_check(int(sel.get("quantity", -1)) == 14, "the selected offer is row 2",
		"got %s" % str(sel.get("quantity", -1)))

	# --- a list that shrinks under the cursor must not strand the page ----
	board._select(14)
	board._offer_pool = _make_offers(4)
	board._render_all()
	await process_frame
	_check(board._page_first_row() == 0, "a shrunk list clamps the page back into range",
		"got %d" % board._page_first_row())
	_check(board._selected_index <= 3, "a shrunk list clamps the cursor too",
		"got %d" % board._selected_index)

	# --- the snapshot reports the page's rows ------------------------------
	board._offer_pool = _make_offers(15)
	board._render_all()
	await process_frame
	var snap: Dictionary = board.get_snapshot()
	_check(int(snap.get("row_count", -1)) == 15, "snapshot reports 15 rows",
		"got %s" % str(snap.get("row_count")))
	_check(snap.get("slots", []).size() == 15, "snapshot exposes every row",
		"got %d" % snap.get("slots", []).size())

	# --- switching tabs resets the cursor ---------------------------------
	board._item_page = 2
	board.set_frame(QuestBoard.FRAME_MANIFOLD)
	await process_frame
	_check(board._item_page == 0, "changing tab resets to page 0", "got %d" % board._item_page)

	# --- show_commitments_focused: the HUD door lands selected + DISARMED ----
	# ContractChip's ready-glow route is navigation ONLY: the door must land on Deals,
	# select the quest's own row, drag the page to it, and leave nothing armed, so an arrival never turns the player's first click into a claim.
	var stub_qm := StubQuestManager.new()
	stub_qm.rows = _make_commitments(8)
	root.add_child(stub_qm)
	board.quest_manager = stub_qm
	board._offer_pool = []
	board.set_frame(QuestBoard.FRAME_DEALS)
	await process_frame
	board.show_commitments_focused(2006)   # 7th held deal: on the second page
	await process_frame
	_check(board.frame_id == QuestBoard.FRAME_DEALS, "door lands on the Deals page", "got %s" % board.frame_id)
	var picked: Dictionary = board._selected_held_quest()
	_check(int(picked.get("id", -1)) == 2006, "door selects the quest's own row",
		"got %d" % int(picked.get("id", -1)))
	_check(board._page_first_row() == 6, "door drags the page to the selected row",
		"got %d" % board._page_first_row())
	_check(board._abandon_arm_qid < 0, "door leaves any abandon DISARMED", "armed")
	_check(board._deals_view == "open", "door defaults to the open deals", "got %s" % board._deals_view)
	board.show_commitments_focused(-1, "history")
	await process_frame
	_check(board._deals_view == "history", "door honors the view param", "got %s" % board._deals_view)
	_check(board.frame_id == QuestBoard.FRAME_DEALS, "history door lands on the Deals page", "got %s" % board.frame_id)
	board.show_commitments_focused(-1, "nonsense")
	await process_frame
	_check(board._deals_view == "open", "an unknown view falls back to the open deals", "got %s" % board._deals_view)

	board.queue_free()
	stub_qm.queue_free()
	_finish()
