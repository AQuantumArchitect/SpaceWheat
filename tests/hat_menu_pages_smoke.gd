extends "res://tests/smoke_test_base.gd"

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	for hat in MenuRegistry.HAT_PAGES:
		var pages := MenuRegistry.pages_for_hat(hat)
		_check(pages[0] == "play", "%s starts on Farm" % hat)
		_check(pages[1] == ("quests/deals" if hat == "merchant" else "controls/arc"),
				"%s has its first page" % hat)
		for page in MenuRegistry.SHARED_PAGES:
			_check(pages.count(page) == 1, "%s shares %s once" % [hat, page])

	# Real stack and active tabs, no farm (progression fails open). Leave
	# analysis panels unregistered to check skipping and reverse wrap.
	var manager := OverlayManager.new()
	var stack := OverlayStackManager.new()
	root.add_child(stack)
	root.add_child(manager)
	manager.set_overlay_stack(stack)
	var controls := ControlsOverlay.new()
	var board := QuestBoard.new()
	var system := OverlayBase.new()
	var row := MenuSelectionRow.new()
	root.add_child(controls)
	root.add_child(board)
	root.add_child(system)
	root.add_child(row)
	manager.register_overlay("controls", controls)
	manager.register_overlay("quests", board)
	manager.register_overlay("escape_menu", system)
	row.set_overlay_manager(manager)
	var initial_hat := ToolConfig.get_current_frame()
	ToolConfig.current_frame = "captain"
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_PERIOD
	_check(manager.handle_menu_page_key(key) and controls.is_on_tab("arc"), "period opens Arc")
	key.echo = true
	_check(not manager.handle_menu_page_key(key), "repeat ignored")
	key.echo = false
	key.ctrl_pressed = true
	_check(not manager.handle_menu_page_key(key), "modified key ignored")
	key.ctrl_pressed = false

	var header := controls.find_child("MenuPages", true, false)
	_check(header != null, "pager is in the modal")
	if header != null:
		var touch := InputEventScreenTouch.new()
		touch.pressed = false
		var next_button = header.get_child(-1)
		next_button.apply_tablet_metrics(26, 71.0)
		_check(next_button.custom_minimum_size.y >= 71.0, "44 rendered pixels on 800-wide tablet")
		next_button.gui_input.emit(touch)
		_check(stack.get_top() == board and board.frame_id == "deals", "touch advances to Deals")
		_check(stack.size() == 1, "single mounted information panel")
	key.keycode = KEY_COMMA
	_check(manager.handle_menu_page_key(key) and controls.is_on_tab("arc"), "comma returns to Arc")
	controls.show_tab_named("guide")
	manager.step_menu_page(1)
	_check(stack.is_empty(), "direct tab jump followed by wrap to Farm")
	row._on_button_selected(row.buttons.size() - 2)
	_check(controls.is_on_tab("guide") and stack.get_top() == controls, "Farm arrow wraps backwards")
	ToolConfig.current_frame = "icon"
	manager.step_menu_page(1)
	_check(controls.is_on_tab("self") and stack.size() == 1, "Guide to Self stays mounted")
	controls.show_tab_named("story")
	_check(controls._action_key_declared_live("Q") and controls._action_key_declared_live("R"),
			"legacy Story actions remain on other hats")
	manager.step_menu_page(1)
	_check(controls.is_on_tab("arc"), "out-of-hat tab re-enters at Arc")

	manager.close_all_overlays()
	ToolConfig.current_frame = "merchant"
	manager.step_menu_page(1)
	_check(stack.get_top() == board, "Merchant opens Deals first")
	manager.open_board_on_commitments(-1, "history")
	_check(board._deals_view == "history", "history door still works")
	manager.step_menu_page(1)
	manager.step_menu_page(-1)
	_check(stack.get_top() == board and board._deals_view == "open", "paging back lands on live Deals")

	ToolConfig.current_frame = "demos"
	manager.open_event_home("story")
	_check(controls.is_on_tab("story") and not controls._action_key_declared_live("Q")
			and not controls._action_key_declared_live("R"), "Demos Story is read only")
	manager.open_event_home("arc")
	_check(not controls._action_key_declared_live("R"), "Demos cannot claim or accept")
	manager.open_board_on_commitments()
	for verb in ["Q", "R", "F"]:
		_check(not board._action_key_declared_live(verb), "Demos cannot trade on %s" % verb)
	var dock := ActionPreviewRow.new()
	root.add_child(dock)
	dock.render_projection({"reading": "3 beats", "read_only": true})
	_check(dock.get_snapshot().reading.contains("3 beats"), "live Demos reading")
	_check(not dock.action_buttons.R.container.visible, "Demos has no farm action buttons")
	dock.render_projection({"reading": "X axis", "frame": "druid"})
	_check(dock.action_buttons.R.container.visible and dock.get_snapshot().reading == "X axis",
			"switching hats restores the dock")
	dock.queue_free()
	manager.toggle_overlay("escape_menu")
	_check(not manager.handle_menu_page_key(key) and stack.get_top() == system, "system stays separate")
	_check(system.find_child("MenuPages", true, false) == null, "no pager in system")
	manager.close_all_overlays()
	ToolConfig.current_frame = initial_hat
	for node in [row, controls, board, system, manager, stack]:
		node.queue_free()
	await process_frame
	_finish("Hat menu pages")
