extends "res://tests/smoke_test_base.gd"


class TitleApp:
	extends "res://scenes/AppRoot.gd"

	func _maybe_auto_start() -> void:
		pass  # Keep the title on screen in the headless test.


func _init() -> void:
	call_deferred("_run")


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await process_frame


func _run() -> void:
	var saved := SaveStore.load_scenario("demos_normal")
	if saved == null:
		_fail("The Demos scenario loads")
		_finish("Title Continue")
		return
	saved.story_flags_fired = {"loom_opens": 1}
	if SaveStore.save_state(saved, 0) != OK:
		_fail("An isolated slot can be written")
		_finish("Title Continue")
		return

	var app := TitleApp.new()
	root.add_child(app)
	for _frame in range(5):
		await process_frame
	await _press(KEY_X)
	var manager = app.player_shell.overlay_manager
	var system_open: bool = manager._overlay_is_open("escape_menu")
	_check(system_open, "Title X opens the System menu")
	_check(not manager._overlay_is_open("controls"), "Title X leaves Story closed")
	_check(app.game_root == null, "Opening the title menu leaves the game unstarted")
	if not system_open:
		_finish("Title Continue")
		return

	await _press(KEY_T)
	await _press(KEY_F)
	for _check_pass in range(200):
		if app.game_root != null and app.player_shell.is_farm_attached():
			break
		await create_timer(0.05).timeout
	_check(app.player_shell.is_farm_attached(), "Continue finishes booting")
	var gsm = root.get_node("GameStateManager")
	_check(gsm.active_farm != null and gsm.active_farm.story_flags_fired.has("loom_opens"),
		"Continue restored the marker from the saved slot")
	_finish("Title Continue")
