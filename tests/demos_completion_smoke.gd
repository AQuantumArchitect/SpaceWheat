extends "res://tests/smoke_test_base.gd"


class TitleApp:
	extends "res://scenes/AppRoot.gd"

	func _maybe_auto_start() -> void:
		pass


func _init() -> void:
	call_deferred("_run")


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)
	await process_frame
	event = event.duplicate() as InputEventKey
	event.pressed = false
	root.push_input(event, true)
	await process_frame


func _wait_for_farm(app: AppRoot) -> void:
	for _attempt in range(200):
		if app.game_root != null and app.player_shell.is_farm_attached():
			return
		await create_timer(0.05).timeout


func _run() -> void:
	var app := TitleApp.new()
	root.add_child(app)
	for _frame in range(5):
		await process_frame
	await _press(KEY_ENTER)
	await _wait_for_farm(app)
	var gsm = root.get_node("GameStateManager")
	var farm = gsm.active_farm
	_check(farm != null and app.player_shell.is_farm_attached(), "The Demos boots from New Game")
	if farm == null:
		_finish("Demos completion")
		return

	var qm: QuestManager = InstrumentLocator.resolve_quest_manager(app, farm)
	var ending_flag := qm._story_flag_by_id("island_free")
	qm._fire_story_flag(ending_flag, farm)
	await process_frame
	await process_frame
	var layer: Control = app.player_shell.get_node("OverlayLayer")
	_check(not layer.has_node("EndingOverlay"), "Opening Stay Many does not play the ceremony")
	_check(not qm.has_completed_flag("island_free"), "The opened flag is not a completion")
	_check(SaveStore.newest_auto_slot() >= 0, "Opening Stay Many uses the ordinary autosave")
	_check(not gsm.save_load.autosave("fixture interval check"), "Ordinary autosave is still throttled")

	var ending_offer: Dictionary = {}
	for offer in qm.get_story_offers():
		if offer.get("source_flag") == "island_free":
			ending_offer = offer
			break
	if ending_offer.is_empty():
		_fail("Stay Many is offered from the compiled campaign")
		_finish("Demos completion")
		return
	var quest_id := int(ending_offer["id"])
	qm.accept_quest(ending_offer)
	_check(SaveStore.save_state(gsm.capture_state_from_game(), 0) == OK, "Manual save holds the unfinished offer")
	# Set readiness only to isolate the claim/ceremony boundary. The packaged
	# acceptance driver exercises the physical requirements separately.
	qm.mark_quest_ready(quest_id, "fixture")
	_check(not qm.has_completed_flag("island_free") and not layer.has_node("EndingOverlay"),
		"Readiness does not win the campaign")
	_check(qm.claim_quest(quest_id), "The native claim completes Stay Many")
	for _frame in range(3):
		await process_frame
	_check(qm.has_completed_flag("island_free"), "The ledger holds the completed claim")
	_check(farm.story_log.any(func(beat): return beat.get("id") == "island_free:done"),
		"The victory payoff is recorded")
	_check(gsm.save_load.find_demos_recovery_slot(-1) >= 0, "The claim bypasses the autosave interval")

	if not RuntimeEnv.is_headless():
		_check(layer.has_node("EndingOverlay"), "The headed ceremony starts on claim")
		if ResourceLoader.exists("res://Assets/DemosUI/island_free.webp", "Texture2D"):
			_check(layer.find_child("EndingIllustration", true, false) != null, "The illustration is mounted")
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://demos-claim-ceremony.png")
		for _advance in range(5):
			if not layer.has_node("EndingOverlay"):
				break
			await _press(KEY_SPACE)

	await gsm.session_lifecycle.shutdown_session(true, false)
	await app.return_to_title()
	for _frame in range(5):
		await process_frame
	await _press(KEY_X)
	await _press(KEY_T)
	await _press(KEY_F)
	await _wait_for_farm(app)
	var restored = InstrumentLocator.resolve_quest_manager(app)
	_check(restored != null and restored.has_completed_flag("island_free"), "Title Continue restores the completed autosave")
	_check(not layer.has_node("EndingOverlay"), "Continuing the completed save does not replay the ceremony")
	_finish("Demos completion")
