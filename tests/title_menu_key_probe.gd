extends SceneTree
## The title screen opens the system menu by the game's own key for it.
##
## Boots AppRoot to its title (no run is started) and presses keys at it, reporting whether
## the system menu is open after each.
##
##   godot --headless --script tests/title_menu_key_probe.gd
##
## tests/test_title_menu_key.py runs it.


func _press(keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	root.push_input(ev)
	for _i in range(5):
		await process_frame


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	# A headless boot starts a run by itself; the boot guard holds the title up.
	app._booting = true
	root.add_child(app)
	for _i in range(20):
		await process_frame
	var menus = load("res://UI/Core/MenuRegistry.gd")
	var key := {}
	for entry in menus.get_top_level_menus():
		if str(entry.id) == "system":
			key = entry
	var escape_menu = app.player_shell.overlay_manager.escape_menu
	var out := {"label": str(key.get("key_label", "")), "hint": str(app._title_hint.text)}
	await _press(KEY_X)
	out["after_x"] = bool(escape_menu.is_active)
	await _press(int(key.get("keycode", -1)))
	out["after_key"] = bool(escape_menu.is_active)
	await _press(int(key.get("keycode", -1)))
	out["after_key_again"] = bool(escape_menu.is_active)
	out["run_started"] = app.game_root != null
	print("TITLE ", JSON.stringify(out))
	quit(0)
