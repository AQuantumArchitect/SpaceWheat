extends "res://tests/smoke_test_base.gd"

## ClickLadder — one meaning for a click on information chips.
## HUD popups skip DETAIL (tracker + link: home then scoot). DETAIL remains
## for unique copy that has no menu home. Action chips stay immediate.


class StubOM:
	extends Node
	var homes: Array = []
	var scoots: Array = []
	func open_controls_on_arc() -> void:
		homes.append("arc")
	func open_board_on_commitments(quest_id: int = -1, view: String = "active") -> void:
		homes.append(["board", quest_id, view])
	func scoot_toward(biome: String = "") -> void:
		scoots.append(biome)
	func toggle_overlay(_name: String) -> void:
		pass


class HeldStub:
	extends Node
	var rows: Array = []
	func commitment_quests() -> Array:
		return rows


class FieldInputStub:
	extends Node
	var presses := 0

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			presses += 1


func _init() -> void:
	call_deferred("_run")


func _tap() -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	return ev


func _run() -> void:
	print("\n=== ClickLadder smoke ===")
	_check_ladder_unit()
	await _check_clickable_text()
	await _check_v_surface_clickable_text()
	await _check_banner()
	_check_market_stalls()
	await _check_session_chrome_reset()
	_finish("ClickLadder smoke")


func _check_ladder_unit() -> void:
	var ladder := ClickLadder.new()
	_check(ladder.next_action() == "expand", "face with detail expands")
	ladder.commit("expand")
	_check(ladder.prompt() == ClickLadder.home_prompt("the Arc"),
		"after expand, prompt names the home")
	_check(ladder.next_action() == "home", "second click is home")
	ladder.commit("home")
	_check(ladder.next_action() == "scoot", "third click is scoot")
	ladder.commit("scoot")
	_check(ladder.next_action() == "flatten", "after scoot the ladder is done")

	var no_detail := ClickLadder.new()
	no_detail.has_detail = false
	_check(no_detail.next_action() == "home", "no-detail face skips expand")
	_check(no_detail.prompt() == ClickLadder.tap_home("the Arc"),
		"no-detail face invites the home, not tap-again")
	no_detail.commit("home")
	no_detail.has_scoot = false
	_check(no_detail.next_action() == "flatten", "home without scoot flattens")

	var board := ClickLadder.new()
	board.has_detail = false
	board.home_name = "the board"
	_check(board.prompt() == "[C] opens the board",
		"board home names the C key for keyboard players")
	_check(ClickLadder.tap_home("the Arc") == "tap to open the Arc",
		"Arc (unmapped) keeps the tap line")
	_check(ClickLadder.tap_home("the board") == "[C] opens the board",
		"tap_home('the board') resolves to C")


func _check_banner() -> void:
	var om := StubOM.new()
	root.add_child(om)
	var banner := ActFilament.new()
	root.add_child(banner)
	banner.setup(null, null, om)
	await process_frame
	banner._gui_input(_tap())
	_check(om.homes.is_empty(), "field-ask banner is a label — tap does not open Arc")
	_check(om.scoots.is_empty(), "banner does not scoot")
	banner.queue_free()
	om.queue_free()


func _check_market_stalls() -> void:
	var board := QuestBoard.new()
	root.add_child(board)
	var stub := HeldStub.new()
	stub.rows = [
		{"id": 1, "faction": "Mill", "resource": "🌾", "quantity": 2, "status": "active"},
		{"id": 2, "faction": "Mill", "resource": "🍞", "quantity": 1, "status": "ready"},
	]
	root.add_child(stub)
	board.quest_manager = stub
	board._offer_pool = []
	for i in range(10):
		board._offer_pool.append({
			"id": 100 + i, "faction": "Test", "resource": "🪵", "quantity": 10 - i,
			"reward_resources": {"🍞": 1.0},
		})
	board.set_frame(QuestBoard.FRAME_DEALS)
	board._render_all()
	# Restated for Deals: the held deals ride the same page (lit) beside the 10 offers.
	var rows: Array = board._deal_rows()
	var held_n := 0
	var offer_n := 0
	for row in rows:
		if row.get("kind") == "held":
			held_n += 1
		elif row.get("kind") == "offer":
			offer_n += 1
	_check(offer_n == 10, "deals lists the full offer pool")
	_check(held_n == 2, "the held deals are lines on the same page")
	_check(rows.size() == 12, "two held + ten offers = twelve lines")
	stub.rows = stub.rows + stub.rows + stub.rows
	var more := 0
	for row in board._deal_rows():
		if row.get("kind") == "offer":
			more += 1
	_check(more == 10, "full hands leave offers available to inspect")
	board.queue_free()
	stub.queue_free()


func _check_session_chrome_reset() -> void:
	# Restart used to stack a second ContractChip on the old one. clear_farm_ui
	# must free the session chrome so RuntimeMount can mint a fresh banner.
	var shell_scene: PackedScene = load("res://UI/PlayerShell.tscn")
	if shell_scene == null:
		_check(false, "PlayerShell.tscn loads")
		return
	var shell = shell_scene.instantiate()
	root.add_child(shell)
	await process_frame
	var layer := shell.get_node_or_null("OverlayLayer")
	_check(layer != null, "PlayerShell has OverlayLayer")
	if layer == null:
		shell.queue_free()
		return
	var chip := ContractChip.new()
	chip.name = "ContractChip"
	layer.add_child(chip)
	var banner := ActFilament.new()
	banner.name = "ActFilament"
	layer.add_child(banner)
	await process_frame
	shell.clear_farm_ui()
	await process_frame
	_check(layer.get_node_or_null("ContractChip") == null,
		"clear_farm_ui frees the contract chip")
	_check(layer.get_node_or_null("ActFilament") == null,
		"clear_farm_ui frees the gold banner")
	shell.queue_free()


func _check_clickable_text() -> void:
	var visits: Array = []
	var toast := HintToast.new()
	root.add_child(toast)
	toast.show_text("Supply", 3, "", func() -> void: visits.append("home"),
		"", func() -> void: visits.append("scoot"))
	var action := Label.new()
	action.text = "Apply"
	root.add_child(action)
	ClickableText.attach(action, ClickableText.Kind.ACTION,
		func(_position: Vector2) -> void: visits.append("action"))
	var inline := RichTextLabel.new()
	inline.position = Vector2(320, 30)
	inline.size = Vector2(160, 30)
	root.add_child(inline)
	ClickableText.attach_inline(inline, func(destination: Variant) -> void: visits.append(destination))
	inline.text = ClickableText.inline_link("board", "Open board")
	await process_frame

	var targets := get_nodes_in_group(ClickableText.GROUP)
	_check(targets.has(toast) and targets.has(action), "attachment registers whole-control targets")
	for target: Control in targets:
		_check(target.mouse_filter == Control.MOUSE_FILTER_STOP, "target stops GUI propagation")
		_check(target.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "target has a hand cursor")
		_check(target.get_meta(ClickableText.STYLE_TAG, -1) in ClickableText.Kind.values(),
			"target carries a clickable style tag")
	_check(toast.get_meta(ClickableText.STYLE_TAG) == ClickableText.Kind.LINK, "routed toast is a link")
	var dismiss := toast.find_child("Dismiss", true, false)
	_check(dismiss.get_meta(ClickableText.STYLE_TAG) == ClickableText.Kind.ACTION, "close is a chip")
	_check(action.get_meta(ClickableText.STYLE_TAG) == ClickableText.Kind.ACTION, "verb is a chip")
	_check(toast._label.mouse_filter == Control.MOUSE_FILTER_IGNORE, "toast keeps the existing hitbox")
	_check("[u]" in toast._label.text, "toast advertises the route as an underlined link")

	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	toast.gui_input.emit(touch)
	toast.gui_input.emit(_tap())
	_check(visits == ["home"], "touch and emulated mouse trigger one home rung")
	await process_frame
	toast.gui_input.emit(touch)
	_check(visits == ["home", "scoot"], "next touch triggers the scoot rung")
	await process_frame
	var press := _tap()
	action.gui_input.emit(press)
	_check(visits.size() == 2, "action waits for pointer release")
	press.pressed = false
	action.gui_input.emit(press)
	_check(visits == ["home", "scoot", "action"], "action dispatches on release")
	_check(inline.get_parsed_text() == "Open board" and inline.meta_underlined,
		"inline URL keeps the visible word and the underline")
	var motion := InputEventMouseMotion.new()
	motion.position = inline.position + Vector2(5, 10)
	motion.global_position = motion.position
	root.push_input(motion, true)
	var click := _tap()
	click.position = motion.position
	click.global_position = motion.position
	root.push_input(click, true)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release, true)
	_check(visits == ["home", "scoot", "action", "board"], "inline URL dispatches its destination")
	var field := FieldInputStub.new()
	root.add_child(field)
	var outside := _tap()
	outside.position = Vector2(500, 400)
	outside.global_position = outside.position
	root.push_input(outside, true)
	_check(field.presses == 1, "click outside attached targets stays available to the field")
	field.queue_free()
	toast.queue_free()
	action.queue_free()
	inline.queue_free()


## One finger lift as Godot delivers it with emulate_mouse_from_touch: the
## emulated left-button release and the raw ScreenTouch release, same frame,
## same spot. ClickWire's edge dedupe must let exactly one of them through.
func _release_pair(target: Control) -> void:
	if target.size.x < 1.0 or target.size.y < 1.0:
		# Headless layout can leave a fresh Label unsized; ClickableText only
		# fires for releases inside the target's own rect.
		target.size = Vector2(48, 20)
	var at := target.size * 0.5
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = false
	mouse.position = at
	var touch := InputEventScreenTouch.new()
	touch.pressed = false
	touch.position = at
	target.gui_input.emit(mouse)
	target.gui_input.emit(touch)


## #294: the V surface's frame tabs (shared Surface._build_frame_tab_row) are
## ClickableText LINKs and its Lexicon pager glyphs are ACTION chips.
func _check_v_surface_clickable_text() -> void:
	var atlas := QubitAtlasOverlay.new()
	root.add_child(atlas)
	await process_frame
	atlas.activate()
	await process_frame
	# At least three Lexicon pages, so a doubled step (+2) cannot hide behind
	# wrap-around. Undiscovered probe pairs render as plain "?" cards.
	var need: int = QubitAtlasOverlay.CARDS_PER_PAGE * 3 - atlas._get_display_items().size()
	for i in range(maxi(need, 0)):
		atlas._all_biome_icons.append({"north": "probe%d" % i, "south": "ebgrp%d" % i, "biome": "Probe"})
	atlas._rebuild_display()
	await process_frame

	var tab := atlas.find_child("AtlasTab_Y", true, false) as Control
	var prev := atlas.find_child("NavPagerPrev", true, false) as Control
	var next := atlas.find_child("NavPagerNext", true, false) as Control
	_check(tab != null and prev != null and next != null,
		"V surface shows its [Y] tab and both NavPager arrows")
	if tab == null or prev == null or next == null:
		atlas.queue_free()
		return
	var targets := get_nodes_in_group(ClickableText.GROUP)
	for target: Control in [tab, prev, next]:
		_check(targets.has(target), "%s is in the ClickableText group" % target.name)
		_check(target.mouse_filter == Control.MOUSE_FILTER_STOP, "%s stops GUI propagation" % target.name)
		_check(target.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND,
			"%s has a hand cursor" % target.name)
	_check(tab.get_meta(ClickableText.STYLE_TAG, -1) == ClickableText.Kind.LINK, "V frame tab is a link")
	_check(prev.get_meta(ClickableText.STYLE_TAG, -1) == ClickableText.Kind.ACTION
		and next.get_meta(ClickableText.STYLE_TAG, -1) == ClickableText.Kind.ACTION,
		"V page arrows are chips")

	var before: Dictionary = atlas.get_visible_data()
	var pages: int = int(before.get("page_count", 1))
	_check(pages >= 3, "V Lexicon has three or more pages for the step check")
	await process_frame
	_release_pair(next)
	var after: Dictionary = atlas.get_visible_data()
	_check(int(after.get("page_index", 0)) == int(before.get("page_index", 0)) % pages + 1,
		"one finger lift on the V page arrow steps exactly one page")

	await process_frame
	_release_pair(tab)
	_check(atlas.frame_id == QubitAtlasOverlay.FRAME_AFFINITY,
		"one finger lift on [Y] switches V to Affinity")

	# A frame switch is idempotent, so count dispatches through the same shared
	# builder with a recording on_frame to pin "exactly once" for tabs too.
	var hits: Array = []
	var probe_box := VBoxContainer.new()
	atlas.add_child(probe_box)
	var probe: Dictionary = atlas._build_frame_tab_row(probe_box, QubitAtlasOverlay.TAB_ROW,
		{"name_prefix": "ProbeTab_", "on_frame": func(frame: String) -> void: hits.append(frame)})
	var probe_tab: Label = probe["labels"]["U"]
	probe_tab.text = "[U] Alignment"
	_check(probe_tab.get_meta(ClickableText.STYLE_TAG, -1) == ClickableText.Kind.LINK,
		"shared tab builder makes LINK tabs")
	await process_frame
	_release_pair(probe_tab)
	_check(hits == [QubitAtlasOverlay.FRAME_ALIGNMENT],
		"one finger lift on a shared-builder tab dispatches on_frame once")
	atlas.queue_free()
	await process_frame
