extends "res://tests/smoke_test_base.gd"

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	var gsm = root.get_node("GameStateManager")
	gsm.pending_boot.requested = true
	gsm.pending_boot.slot = -1
	gsm.pending_boot.scenario_id = "demos_normal"
	for _frame in range(3000):
		if is_instance_valid(app.game_root) and app.game_root._started and app.game_root.farm != null:
			break
		await process_frame
	if not is_instance_valid(app.game_root) or not app.game_root._started or app.game_root.farm == null:
		_fail("game booted")
		_finish("Charge detail")
		return

	var shell = app.get_player_shell()
	var overlay: ControlsOverlay = shell.overlay_manager.controls_overlay
	var qm: QuestManager = overlay._arc_quest_manager()
	var tutorial: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://Core/Quests/data/tutorial_arc.json"))
	var flags: Array = JSON.parse_string(FileAccess.get_file_as_string(
		"res://Core/Quests/data/story_flags.json"))

	overlay._quest_inspect_open = true
	for flag in flags:
		if flag.get("arc_quest") is Dictionary:
			var q := QuestPipeline.from_story_def(flag.arc_quest, flag.id, 1)
			_check_rows(overlay, q, flag.id, flag.arc_quest.hint)
	for step in tutorial.steps:
		if step.get("signed", false):
			var q := QuestPipeline.from_tutorial_def(step, 1)
			_check_rows(overlay, q, step.display_name, step.tutorial_hint)
	overlay._quest_inspect_open = false

	# Seed the compiled lesson at the offer boundary, then use player input.
	var lesson: Dictionary = tutorial.steps[1]
	var id := qm.offer_tutorial_quest(lesson)
	await _press(KEY_X)
	await _press(KEY_Y)
	var rows: Array = overlay._arc_rows()
	var slot := rows.find_custom(func(row): return int(row.get("data", {}).get("id", -1)) == id)
	if slot < 0:
		_fail("signed lesson appears on Arc")
		_finish("Charge detail")
		return
	if slot != overlay._arc_selected_idx:
		await _press([KEY_G, KEY_H, KEY_J, KEY_K, KEY_L, KEY_SEMICOLON][slot])
	if not overlay._quest_inspect_open:
		await _press(KEY_E)
	var arc_text := _detail_text(overlay._body_box)
	var expected: String = lesson.body + "\n" + lesson.tutorial_hint
	_check(arc_text == expected, "Arc displays the compiled lesson detail")
	_check(qm.story_offers.has(id), "Arc inspection leaves the offer unsigned")
	await _press(KEY_R)
	_check(qm.active_quests.has(id), "R signs the lesson")
	await _press(KEY_U)
	_check(overlay.is_on_tab("charge"), "U opens Charge")
	_check(_detail_text(overlay._body_box).is_empty(), "Charge opens with detail collapsed")

	# Druid uses E on the field. The overlay still owns inspection and pause.
	ToolConfig.select_frame(ToolConfig.FRAME_DRUID)
	_check(ToolConfig.get_current_frame() == ToolConfig.FRAME_DRUID, "Druid equipped")
	shell._set_global_paused(false)
	await _press(KEY_E)
	_check(shell.paused, "Charge E pauses")
	_check(_detail_text(overlay._body_box) == arc_text, "Charge E displays the same detail")
	_check(qm.active_quests.has(id), "Charge E leaves the lesson held")
	await _press(KEY_E)
	_check(_detail_text(overlay._body_box).is_empty(), "second E flattens the detail")
	await _press(KEY_E)
	await _press(KEY_F)
	_check(not shell.paused and overlay.is_on_tab("charge"), "F resumes on Charge")
	_check(_detail_text(overlay._body_box).is_empty(), "F flattens the detail")
	_finish("Charge detail")


func _check_rows(overlay: ControlsOverlay, q: Dictionary, title: String, hint: String) -> void:
	var arc := overlay._make_arc_row({"kind": "arc_quest", "data": q}, "G", true, 0)
	q["status"] = "ready"
	var charge := overlay._make_charge_row(q, "G", true, 0)
	var expected: String = str(q.body) + "\n" + hint
	_check(_detail_text(arc) == expected and _detail_text(charge) == expected, title)
	arc.queue_free()
	charge.queue_free()


func _detail_text(node: Node) -> String:
	var panel := node.find_child("QuestInspect", true, false)
	return "" if panel == null else (panel.get_child(0) as Label).text


func _press(keycode: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame
	await process_frame
