extends "res://tests/smoke_test_base.gd"

## One answer to "which hats does the player have": ToolConfig (keyboard,
## cycle) and UIProgression (mouse tabs) agree, a locked hat's number key does
## nothing, and firing its beat reveals it at once. No farm = fail open.

const UIProgressionScript = preload("res://UI/Core/UIProgression.gd")
const ToolConfigScript = preload("res://Core/GameState/ToolConfig.gd")


class FarmStub:
	extends Node
	var story_flags_fired: Dictionary = {}
	var terminal_pool = null


class ShellStub:
	extends Node
	var hints: Array = []
	func show_hint(line: String, _secs = 2, _a = "", _route = "") -> void:
		hints.append(line)


func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Hat availability smoke ===")
	var gsm = root.get_node_or_null("/root/GameStateManager")
	if gsm == null:
		_fail("GameStateManager autoload available")
		_finish("Hat availability smoke")
		return
	var prev_farm = gsm.active_farm
	var prev_frame: String = ToolConfigScript.current_frame

	gsm.active_farm = null
	_check(ToolConfigScript.available_frame_ids().size() == ToolConfigScript.FRAME_IDS.size(),
		"no farm: every hat available (fail open)")

	var farm := FarmStub.new()
	root.add_child(farm)
	gsm.active_farm = farm
	farm.story_flags_fired = {"_x": true}  # a live farm, nothing fired
	ToolConfigScript.current_frame = ToolConfigScript.DEFAULT_FRAME

	var open_hats := ToolConfigScript.available_frame_ids()
	open_hats.sort()
	var demos := ToolConfigScript.FRAME_DEMOS
	_check(open_hats == [ToolConfigScript.hat_for_action("fast_forward"), ToolConfigScript.FRAME_CAPTAIN, demos],
		"new game: only the Ace, Captain and The Demos are available", str(open_hats))
	_check(ToolConfigScript.select_frame(demos), "The Demos can be selected immediately")
	for key in ["Q", "E", "R", "F"]:
		_check(ToolConfigScript.get_action(demos, key).is_empty(), "The Demos is read-only: " + key)
	ToolConfigScript.select_frame(ToolConfigScript.FRAME_CAPTAIN)
	for fid in ToolConfigScript.FRAME_IDS:
		_check(ToolConfigScript.is_frame_available(fid) == UIProgressionScript.is_hat_visible(fid),
			"keyboard and tabs agree on %s" % fid)
	for fid in [ToolConfigScript.FRAME_DRUID, ToolConfigScript.FRAME_ICON]:
		_check(not ToolConfigScript.select_frame(fid), "locked %s: select refused" % fid)
		_check(ToolConfigScript.get_current_frame() == ToolConfigScript.FRAME_CAPTAIN,
			"locked %s: frame unchanged" % fid)

	farm.story_flags_fired["druid_opens"] = true
	_check(ToolConfigScript.is_frame_available(ToolConfigScript.FRAME_DRUID), "druid_opens reveals the Druid")
	_check(UIProgressionScript.is_hat_visible(ToolConfigScript.FRAME_DRUID), "…and its tab")
	_check(ToolConfigScript.select_frame(ToolConfigScript.FRAME_DRUID), "…and its key works")
	_check(not ToolConfigScript.is_frame_available(ToolConfigScript.FRAME_ICON), "Icon stays hidden")

	farm.story_flags_fired["village_stirs"] = true
	_check(ToolConfigScript.is_frame_available(ToolConfigScript.FRAME_ICON), "village_stirs reveals the Icon")

	# #254: a locked hat's key refuses the switch but speaks (mouse-path voice).
	farm.story_flags_fired = {"_x": true}
	ToolConfigScript.current_frame = ToolConfigScript.FRAME_CAPTAIN
	var shell := ShellStub.new()
	shell.add_to_group("player_shell")
	root.add_child(shell)
	var qii = load("res://UI/Core/QuantumInstrumentInput.gd").new()
	root.add_child(qii)
	UIProgressionScript._last_redirect_ms = -UIProgressionScript.REDIRECT_COOLDOWN_MS
	qii._unhandled_key_input(_key(KEY_5))
	_check(ToolConfigScript.get_current_frame() == ToolConfigScript.FRAME_CAPTAIN, "locked 5: frame unchanged")
	_check(shell.hints.size() == 1 and "Icon hat unlocks" in str(shell.hints[0]) and "🔒" in str(shell.hints[0]),
		"locked 5: lock toast names the Icon hat", str(shell.hints))
	print("  toast on fresh-start 5: %s" % str(shell.hints))
	qii._unhandled_key_input(_key(KEY_5))
	_check(shell.hints.size() == 1, "key repeat inside the cooldown does not respam")
	UIProgressionScript._last_redirect_ms = -UIProgressionScript.REDIRECT_COOLDOWN_MS
	shell.hints.clear()
	qii._unhandled_key_input(_key(KEY_8))
	_check(shell.hints.is_empty(), "Ace key (8) shows no lock toast")
	farm.story_flags_fired["village_stirs"] = true
	qii._unhandled_key_input(_key(KEY_5))
	_check(ToolConfigScript.get_current_frame() == ToolConfigScript.FRAME_ICON, "unlocked: 5 selects the Icon frame")
	_check(shell.hints.is_empty(), "unlocked: no lock toast")
	qii._unhandled_key_input(_key(KEY_5))
	_check(ToolConfigScript.get_current_frame() == ToolConfigScript.FRAME_CAPTAIN, "re-press falls back to the Captain")
	_check(shell.hints.is_empty(), "re-press: no lock toast")

	ToolConfigScript.current_frame = prev_frame
	gsm.active_farm = prev_farm
	_finish("Hat availability smoke")
