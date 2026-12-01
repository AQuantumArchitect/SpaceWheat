extends "res://tests/smoke_test_base.gd"

const ROW_KEYS := [KEY_G, KEY_H, KEY_J, KEY_K, KEY_L, KEY_SEMICOLON]


class TitleApp:
	extends "res://scenes/AppRoot.gd"

	func _maybe_auto_start() -> void:
		pass


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var chapter: String = args[0]
	var beat: String = args[1]
	var artwork = load("res://UI/Core/DemosChapterArt.gd")
	var manifest: Dictionary = artwork.manifest()
	var titles := _chapter_titles()
	_check(manifest.keys().size() == titles.size() and manifest.keys().all(
		func(id): return titles.has(id)), "The art catalog covers every compiled Demos chapter")

	var app := TitleApp.new()
	root.add_child(app)
	for _frame in range(5):
		await process_frame
	await _press(KEY_ENTER)
	for _attempt in range(150):
		if app.game_root != null and app.player_shell.is_farm_attached():
			break
		await create_timer(0.05).timeout
	if app.game_root == null or not app.player_shell.is_farm_attached():
		_fail("The Demos boots from the keyboard title")
		_finish("Demos chapter UI")
		return
	await _press(KEY_SPACE)
	var farm = app.game_root.farm
	var qm: QuestManager = InstrumentLocator.resolve_quest_manager(app, farm)
	if beat != "fresh":
		var report := CampaignFixture.start_at_beat(farm, qm, beat)
		_check(report.get("ok", false) and report.get("requires_resolved", false), "The compiled chapter fixture is available")
		for _attempt in range(70):
			if farm.story_flags_fired.has(beat):
				break
			await create_timer(0.05).timeout
		_check(farm.story_flags_fired.has(beat), "The authored beat opens through the quest evaluator")

	await _press(KEY_X)
	await _press(KEY_O)
	var overlay = app.player_shell.overlay_manager.controls_overlay
	var story_card := _card(overlay)
	var story_chapter := _latest_chapter(farm, qm)
	_assert_card(story_card, story_chapter, titles, manifest)
	if beat == "fresh":
		_check(story_chapter == "tutorial", "A fresh run keeps future chapters out of the Story card")
		_check(artwork.current(qm, farm, "island_free").get("chapter_id") == "tutorial",
			"An unopened finale selection cannot expose its illustration")
		_check(overlay.find_child("EndingIllustration", true, false) == null, "The victory art stays hidden before the claim")
	else:
		var flag := qm._story_flag_by_id(beat)
		if flag.get("arc_quest") is Dictionary:
			await _press(KEY_Y)
			var rows: Array = overlay._arc_rows()
			var index := rows.find_custom(
				func(row): return str(row.get("data", {}).get("source_flag", "")) == beat
			)
			_check(index >= 0, "The eligible beat has a native Arc row", str(rows.map(
				func(row): return str(row.get("data", {}).get("source_flag", "")))))
			if index >= 0:
				var page := int(float(index) / ROW_KEYS.size())
				for _turn in range(page):
					await _press(KEY_D)
				_check(overlay.current_page() == page, "The Arc pager reaches the eligible row")
				await _press(ROW_KEYS[index % ROW_KEYS.size()])
				_assert_card(_card(overlay), chapter, titles, manifest)
			for row in rows:
				var source := str(row.get("data", {}).get("source_flag", ""))
				if source.begins_with("village_path_"):
					_check(farm.story_flags_fired.has(source), "A Village branch appears only after its own offer opens")
		else:
			_check(story_chapter == chapter, "The auto milestone receives its own Story chapter card", story_chapter)

	if beat == "island_free":
		_check(not qm.has_completed_flag(beat), "The offer and the final claim are distinct")
		var offered_card := _card(overlay)
		_check(offered_card != null and offered_card.get_meta("plate", "") != "island_free",
			"The victory plate stays hidden until the claim")
		var offer: Dictionary = {}
		for quest in qm.get_story_offers():
			if quest.get("source_flag", "") == beat:
				offer = quest
				break
		if not offer.is_empty() and qm.accept_quest(offer):
			var quest_id := int(offer["id"])
			qm.mark_quest_ready(quest_id, "fixture")
			_check(qm.claim_quest(quest_id), "The ending claims through the native quest ledger")
			await _press(KEY_O)
			_assert_card(_card(overlay), chapter, titles, manifest, "island_free")
		else:
			_fail("The eligible ending is available for the claim fixture")
	if failed == 0:
		print("DEMOS CHAPTER UI PASS " + beat)
	_finish("Demos chapter UI")


func _chapter_titles() -> Dictionary:
	var titles := {}
	for act in CampaignRuntime.campaign("demos").get("acts", []):
		for chapter in act.get("chapters", []):
			titles[str(chapter["id"])] = str(chapter["title"])
	return titles


func _latest_chapter(farm, qm: QuestManager) -> String:
	for i in range(farm.story_log.size() - 1, -1, -1):
		var entry: Dictionary = farm.story_log[i]
		var flag := qm._story_flag_by_id(str(entry.get("id", "")).trim_suffix(":done"))
		if str(flag.get("campaign", "")) == "demos" and farm.story_flags_fired.has(str(flag.get("id", ""))):
			return str(flag.get("chapter", ""))
	return "tutorial"


func _card(overlay: Node) -> Control:
	# Arc rebuilds a selected row before the previous body is freed. Godot may
	# choose a generated node name until the next complete tab switch.
	for node in overlay.find_children("*", "PanelContainer", true, false):
		if node.has_meta("chapter_id") and node.is_visible_in_tree() and not node.is_queued_for_deletion():
			return node
	return null


func _assert_card(card: Control, chapter: String, titles: Dictionary, manifest: Dictionary, plate: String = "") -> void:
	_check(card != null and card.is_visible_in_tree(), "The native chapter card is visible", chapter)
	if card == null:
		return
	var title := card.find_child("ChapterTitle", true, false) as Label
	var image := card.find_child("ChapterTexture", true, false) as TextureRect
	_check(str(card.get_meta("chapter_id", "")) == chapter, "The card follows the earned or selected chapter", chapter)
	_check(title != null and str(titles[chapter]) in title.text, "The visible title comes from the compiler", chapter)
	var expected_plate := str(manifest[chapter]) if plate.is_empty() else plate
	_check(str(card.get_meta("plate", "")) == expected_plate, "The approved plate matches its chapter", chapter)
	_check(image != null and image.texture != null, "The chapter illustration loads in the real UI", chapter)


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
	await process_frame
