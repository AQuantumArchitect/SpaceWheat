extends RefCounted

## Headless acceptance uses the same title and key dispatch as a fresh player.
## It follows the visible objective through the final claim and checks the autosave.
## Run in an isolated user-data directory with --headless -- --playtest-demos.

const DEADLINE_MS := 30 * 60 * 1000
const KEY_CODES := {
	"ESC": KEY_ESCAPE, "↑": KEY_UP, "↓": KEY_DOWN, "←": KEY_LEFT, "→": KEY_RIGHT,
	"=": KEY_EQUAL, "-": KEY_MINUS, ";": KEY_SEMICOLON, "'": KEY_APOSTROPHE,
}


func run(app: AppRoot) -> void:
	var tree := app.get_tree()
	var has_save := SaveStore.newest_auto_slot() >= 0
	for slot in range(SaveStore.NUM_SAVE_SLOTS):
		has_save = has_save or SaveStore.save_exists(slot)
	if has_save:
		printerr("DEMOS ACCEPTANCE: use a fresh user-data directory")
		tree.quit(2)
		return
	var key_pattern := RegEx.new()
	key_pattern.compile("(?i)((?:(?:ctrl|shift)\\s*\\+?\\s*)*)\\[([^\\]\\s]{1,8})\\]")
	var started := Time.get_ticks_msec()
	var presses := 0
	var last_line := ""
	var welcome_dismissed := false
	var seen := {}
	await _key(tree, KEY_ENTER)
	while Time.get_ticks_msec() - started < DEADLINE_MS:
		await tree.create_timer(0.25).timeout
		if not app.player_shell.is_farm_attached():
			continue
		var manager = app.player_shell.overlay_manager
		if not welcome_dismissed:
			welcome_dismissed = true
			if manager._overlay_is_open("welcome"):
				await _key(tree, KEY_SPACE)
		var farm = InstrumentLocator.resolve_active_farm(app)
		if farm == null:
			continue
		for flag in farm.story_flags_fired:
			if not seen.has(flag):
				seen[flag] = true
				print("DEMOS ACCEPTANCE flag %s at press %d" % [flag, presses])
		var quests = InstrumentLocator.resolve_quest_manager(app, farm)
		if quests != null and quests.has_completed_flag("island_free"):
			await tree.process_frame  # Deferred completion autosave.
			if not _completion_saved(farm):
				printerr("DEMOS ACCEPTANCE: Stay Many was claimed without a complete autosave")
				tree.quit(1)
				return
			print("DEMOS ACCEPTANCE PASS claimed island_free and autosaved in %d presses after %.1f seconds" % [
				presses, float(Time.get_ticks_msec() - started) / 1000.0])
			tree.quit(0)
			return

		var chrome := tree.get_first_node_in_group("objective_chrome")
		if chrome == null:
			continue
		var label := chrome.get_node_or_null("BannerLines/ObjectiveLabel") as Label
		if label == null or not label.is_visible_in_tree():
			continue
		var line := label.text
		if line != last_line:
			print("DEMOS ACCEPTANCE objective %s" % line)
			last_line = line
		for match_row in key_pattern.search_all(line):
			var name := match_row.get_string(2).to_upper()
			var code: Key = KEY_CODES.get(name, OS.find_keycode_from_string(name))
			if code == KEY_NONE or code == KEY_UNKNOWN:
				printerr("DEMOS ACCEPTANCE: unknown key [%s] in %s" % [name, line])
				tree.quit(1)
				return
			var mods := match_row.get_string(1).to_lower()
			await _key(tree, code, "shift" in mods, "ctrl" in mods)
			presses += 1

	printerr("DEMOS ACCEPTANCE STOP after %d presses at %s" % [presses, last_line])
	tree.quit(1)


func _completion_saved(farm) -> bool:
	if not farm.story_log.any(func(beat): return beat.get("id") == "island_free:done"):
		return false
	for slot in SaveStore.NUM_AUTO_SLOTS:
		if not SaveStore.auto_save_exists(slot):
			continue
		var state := SaveStore.load_state_by_path(SaveStore.get_auto_save_path(slot))
		if state != null \
				and state.story_log.any(func(beat): return beat.get("id") == "island_free:done") \
				and state.quest_state.get("completed", []).any(
					func(quest): return quest.get("source_flag") == "island_free"
				):
			return true
	return false


func _key(tree: SceneTree, code: Key, shift: bool = false, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.pressed = true
	tree.root.push_input(event, true)
	await tree.process_frame
	event = event.duplicate() as InputEventKey
	event.pressed = false
	tree.root.push_input(event, true)
	for _frame in range(12):
		await tree.process_frame
