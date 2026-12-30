extends "res://tests/smoke_test_base.gd"

## The Deals page is ONE node kept across renders. _refresh_body used to free it with the rest
## of the body and re-add the doomed node in the same frame, so the rows were on the screen on
## alternate heartbeats only: deal_page() read 0 and a row key hit the wrong row in between.
## Over several heartbeats with the Deals frame open, the rows are on the screen at every poll
## and the page and the selected row do not change under the reader.


func _init() -> void:
	call_deferred("_run")


func _offers(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({
			"id": 1000 + i, "faction": "TestFaction", "resource": "🌾", "quantity": n - i,
			"tension": 0.0, "reward_resources": {"🍞": 1.0},
		})
	return out


func _rows_on_screen(board) -> int:
	var page = board._deals_page
	if page == null or not is_instance_valid(page) or not page.is_inside_tree():
		return 0
	if page.get_parent() != board._body_box:
		return 0
	return page.rows_on_page()


func _run() -> void:
	print("\n=== Deals page persistence smoke ===")
	var board := QuestBoard.new()
	root.add_child(board)
	await process_frame
	board.activate()
	await process_frame
	board.set_frame(QuestBoard.FRAME_DEALS)
	board._market_sort_mode = MarketView.SortMode.MAGNITUDE
	board._offer_pool = _offers(15)
	board._render_all()
	await process_frame
	var page_node = board._deals_page
	board._on_navigate(Vector2i(1, 0))
	await process_frame
	var want_page: int = board.deal_page()
	var want_row: int = board._selected_index
	_check(want_page == 1 and want_row == 6, "set up on the second page, first row",
		"page %d row %d" % [want_page, want_row])
	var blank := 0
	var moved := 0
	var swapped := 0
	for beat in range(6):
		var before: int = board.heartbeat_count
		# one heartbeat on the clock the game uses, then poll after the frame ends
		board._process(board.BOARD_HEARTBEAT_S)
		await process_frame
		if board.heartbeat_count != before + 1:
			_fail("heartbeat %d did not complete" % beat)
		if _rows_on_screen(board) == 0:
			blank += 1
		if board.deal_page() != want_page or board._selected_index != want_row:
			moved += 1
		if board._deals_page != page_node:
			swapped += 1
	_check(blank == 0, "the rows are on the screen at every poll", "%d blank of 6" % blank)
	_check(moved == 0, "deal_page and the selected row do not change under the reader",
		"%d of 6 polls differed" % moved)
	_check(swapped == 0, "one page node across renders", "%d swaps" % swapped)
	# a row key addresses the row drawn under it, a page key steps the section pages
	board._on_navigate(Vector2i(-1, 0))
	await process_frame
	_check(board.deal_page() == 0, "A steps the section page back", "got %d" % board.deal_page())
	board.queue_free()
	_finish()
