extends "res://tests/smoke_test_base.gd"

## N's Map frame lists the charted places of the world tree. With more than six charted, the
## paging keys the other overlays page with (InputBindingRegistry.MENU_PAGE_*) reach the rest,
## GHJKL; address the page being shown, and the hint names those keys from the table.


class FakeTree:
	extends RefCounted
	var names: Array = []
	func charted_names() -> Array:
		return names


class FakeFarm:
	extends Node
	var world_tree = null


func _init() -> void:
	call_deferred("_run")


func _key(board, keycode: int) -> bool:
	return board._on_unhandled_key(keycode, null)


func _run() -> void:
	print("\n=== Map frame paging smoke ===")
	var farm := FakeFarm.new()
	farm.name = "Farm"
	farm.world_tree = FakeTree.new()
	var names: Array = []
	for i in range(14):
		names.append("Place%02d" % i)
	farm.world_tree.names = names
	root.add_child(farm)
	var board := InspectorOverlay.new()
	root.add_child(board)
	await process_frame
	board.activate()
	await process_frame
	board.set_frame("map")
	await process_frame
	_check(board._map_charted_biomes.size() == 14, "the Map lists all fourteen charted places",
		"got %d" % board._map_charted_biomes.size())
	var keys: String = InputBindingRegistry.menu_page_key_label(InputBindingRegistry.MENU_PAGE_PREV_KEYCODES) \
		+ "/" + InputBindingRegistry.menu_page_key_label(InputBindingRegistry.MENU_PAGE_NEXT_KEYCODES)
	_check(keys.length() == 3, "the paging keys read from the binding tables", keys)
	_check(board._hint_label.text.find(keys + " pages") >= 0, "the hint names the paging keys", board._hint_label.text)
	_check(board._hint_label.text.findn("tab") < 0, "the hint offers no tab to click (the Map has none)",
		board._hint_label.text)
	var reached := {}
	var guard := 0
	while guard < 6:
		guard += 1
		for slot in range(board.NETWORK_HOMEROW.size()):
			var kc: int = board.NETWORK_KEYCODES.keys()[slot]
			_key(board, kc)
			reached[board._map_charted_biomes[board._map_biome_idx]] = true
		var before: int = board._map_biome_idx
		var next_kc: int = -1
		for kc in InputBindingRegistry.MENU_PAGE_NEXT_KEYCODES:
			if InputBindingRegistry.menu_page_key_label([kc]) != "":
				next_kc = kc
				break
		_key(board, next_kc)
		if board._map_biome_idx == before:
			break
	_check(reached.size() == 14, "every charted place is reachable with the row keys and the page key",
		"reached %d of 14" % reached.size())
	# the page key steps back, and the rows drawn are the page's
	var prev_kc: int = -1
	for kc in InputBindingRegistry.MENU_PAGE_PREV_KEYCODES:
		if InputBindingRegistry.menu_page_key_label([kc]) != "":
			prev_kc = kc
			break
	_key(board, prev_kc)
	_check(board._map_page_start() == 6, "the page key steps back a page", "got %d" % board._map_page_start())
	await process_frame
	var drawn := 0
	for child in board._body_box.get_children():
		if child is HBoxContainer and not child.is_queued_for_deletion():
			drawn += 1
	_check(drawn == 6, "six rows are drawn on a full page", "got %d" % drawn)
	# a short last page offers only its own rows
	board._map_biome_idx = 12
	board._rebuild_body()
	await process_frame
	var kc_l: int = board.NETWORK_KEYCODES.keys()[5]
	_key(board, kc_l)
	_check(board._map_biome_idx == 12, "a key past the last place on a short page is taken and moves nothing",
		"got %d" % board._map_biome_idx)
	board.queue_free()
	farm.queue_free()
	_finish()
