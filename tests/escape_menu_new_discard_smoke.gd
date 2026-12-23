extends "res://tests/smoke_test_base.gd"

## Escape menu New tab: Q with a live run arms NEW_DISCARD (issue #239).
## Q is the game's most-mashed verb, so it must never discard a run on its
## own: F confirms, Q/E/R back out. With no live run, Q starts at once.
## Mouse chips go through the same handlers as the keys.

## Records fresh-restart requests instead of tearing the app down.
class LifecycleSpy:
	extends "res://Core/GameState/SessionLifecycle.gd"
	var restarts: Array = []

	func request_fresh_restart(reset_progress: bool = true, scenario_id: String = "") -> void:
		restarts.append({"reset": reset_progress, "scenario": scenario_id})


class FarmStub:
	extends Node
	# What the menu reads off a live farm: the clock (status line) and the run (story shelf).
	var session_clock_s: float = 0.0
	var run_id: String = ""


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Escape menu New-tab discard confirm smoke ===")

	var gsm = root.get_node_or_null("/root/GameStateManager")
	if gsm == null:
		_fail("GameStateManager autoload available")
		_finish()
		return

	var prev_lifecycle = gsm.session_lifecycle
	var prev_farm = gsm.active_farm
	var prev_state = gsm.current_state
	var prev_baseline = gsm.session_baseline
	var spy := LifecycleSpy.new()
	gsm.session_lifecycle = spy
	gsm.session_baseline = {}

	var farm := FarmStub.new()
	root.add_child(farm)
	gsm.active_farm = farm
	gsm.current_state = GameState.new()

	var menu := EscapeMenu.new()
	root.add_child(menu)
	await process_frame
	menu.activate()
	await process_frame
	menu._show_tab(EscapeMenu.Tab.NEW)
	menu._new_item = 1  # Easy Farm — prove the selected scenario is what starts
	await process_frame

	# --- Q on New with a live run arms the confirm, does not restart ---
	menu._on_action_q()
	_check(menu._pending_action == EscapeMenu.PendingAction.NEW_DISCARD,
		"Q on New with a live run arms NEW_DISCARD")
	_check(spy.restarts.is_empty(), "Q alone does not restart")
	_check(menu._confirm_title(EscapeMenu.PendingAction.NEW_DISCARD) == "NEW GAME — DISCARD THIS RUN?",
		"banner reads NEW GAME — DISCARD THIS RUN?")
	print("  banner: %s" % menu._confirm_title_label.text if menu._confirm_title_label else "")
	print("  body:   %s" % menu._confirm_message.text.replace("\n", " / "))
	_check(menu._confirm_message.text.find("Easy Farm") >= 0, "confirm body names the scenario being started")
	var verbs: Dictionary = menu._confirm_verb_labels()
	_check(str(verbs.get("F", "")) == "new game — discard run", "F chip reads 'new game — discard run'")
	_check(str(verbs.get("Q", "x")) == "", "Q chip is blank — Q never confirms a discard")
	_check(str(verbs.get("E", "")) == "cancel" and str(verbs.get("R", "")) == "cancel", "E and R chips cancel")

	# --- Q backs out ---
	menu._on_action_q()
	_check(menu._pending_action == EscapeMenu.PendingAction.NONE, "second Q backs out of the confirm")
	_check(spy.restarts.is_empty(), "backing out with Q does not restart")

	# --- E and R back out ---
	for back_key in ["E", "R"]:
		menu._on_action_q()
		if back_key == "E":
			menu._on_action_e()
		else:
			menu._on_action_r()
		_check(menu._pending_action == EscapeMenu.PendingAction.NONE, "%s backs out of the confirm" % back_key)
	_check(spy.restarts.is_empty(), "backing out with E/R does not restart")
	_check(menu._current_tab == EscapeMenu.Tab.NEW, "backing out leaves the player on the New tab")

	# --- Mouse: chips follow the same path as keys ---
	await _click_chip(menu, "Q")
	_check(menu._pending_action == EscapeMenu.PendingAction.NEW_DISCARD, "clicking the Q chip arms NEW_DISCARD")
	_check(spy.restarts.is_empty(), "clicking the Q chip does not restart")
	await _click_chip(menu, "Q")
	_check(menu._pending_action == EscapeMenu.PendingAction.NONE, "clicking Q again backs out")
	await _click_chip(menu, "Q")
	await _click_chip(menu, "F")
	_check(spy.restarts.size() == 1 and str(spy.restarts[0].get("scenario", "")) == "new_game_easy",
		"clicking F confirms and starts the selected scenario", str(spy.restarts))
	spy.restarts.clear()

	# --- F (key) confirms ---
	menu.activate()
	await process_frame
	menu._show_tab(EscapeMenu.Tab.NEW)
	menu._new_item = 0
	menu._on_action_q()
	menu._on_action_f()
	_check(menu._pending_action == EscapeMenu.PendingAction.NONE, "F clears the confirm")
	_check(spy.restarts.size() == 1, "F restarts exactly once", str(spy.restarts))
	if spy.restarts.size() == 1:
		_check(str(spy.restarts[0].get("scenario", "")) == "demos_normal", "F starts the selected scenario")
		_check(spy.restarts[0].get("reset", true) == false, "F keeps signature progress (fresh run, not a full reset)")
	spy.restarts.clear()

	# --- Fresh boot: nothing to lose, Q starts straight away ---
	gsm.active_farm = null
	gsm.current_state = null
	menu.activate()
	await process_frame
	menu._show_tab(EscapeMenu.Tab.NEW)
	menu._new_item = 0
	menu._on_action_q()
	_check(menu._pending_action == EscapeMenu.PendingAction.NONE, "Q with no live run does not arm a confirm")
	_check(spy.restarts.size() == 1 and str(spy.restarts[0].get("scenario", "")) == "demos_normal",
		"Q with no live run starts the scenario at once", str(spy.restarts))

	gsm.session_lifecycle = prev_lifecycle
	gsm.active_farm = prev_farm
	gsm.current_state = prev_state
	gsm.session_baseline = prev_baseline
	menu.queue_free()
	farm.queue_free()
	spy.free()
	_finish()


## A real click: left-button RELEASE on the chip, through the same gui_input
## signal the chip is wired with. One per frame — ClickWire swallows a second
## edge in the same frame at the same spot as the touch-emulation duplicate.
func _click_chip(menu, key: String) -> void:
	await process_frame
	var cell: Control = menu._verb_chip_cells[key]["cell"]
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = false
	cell.gui_input.emit(ev)
