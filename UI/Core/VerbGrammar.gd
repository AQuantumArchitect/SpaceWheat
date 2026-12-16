class_name VerbGrammar
extends Object

## One grammar for the QERF dock, MULTI, and Reap.
##
## QERF is one bar. MULTI (or Shift held) swaps that bar to the batch verbs
## so the chips name what a click fires; Ctrl+Shift swaps it to the chord verbs
## (Reap). Toasts, chips and tests read this file.

const BalanceService = preload("res://Core/GameMechanics/BalanceService.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")

const REAP_LABEL := "Reap"


## The chord that runs Reap, spelled from the hat table ("Ctrl+Shift+<key>").
static func reap_chord() -> String:
	var key := ToolConfig.verb_key(ToolConfig.hat_for_action("reap"), "reap", ToolConfig.CHORD_CTRL_SHIFT)
	return "Ctrl+Shift+%s" % key


static func reap_walk() -> String:
	return "▸ %s %s" % [reap_chord(), REAP_LABEL]


static func is_multi_live(qii, window_focused: bool = true) -> bool:
	if qii != null and "multi_select_mode" in qii and bool(qii.multi_select_mode):
		return true
	return window_focused and Input.is_key_pressed(KEY_SHIFT)


## Is Ctrl (or Meta) held right now? The pointer's twin of the keyboard chord: a
## chip click carries the modifiers held at the click.
static func is_ctrl_live(window_focused: bool = true) -> bool:
	return window_focused and (Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META))


## The chord the chips show right now (ToolConfig.CHORD_*): Ctrl+Shift while
## multi-select is live (Shift held, or Multi latched on the pointer) and Ctrl is
## held, Shift while multi-select is live alone, else the plain keys. The click
## routes the same way (PlayerShell._route_action_key), so a chip shown is a chip
## fired. One rule for every key; the verb on each chip comes from the entry's own
## chord fields.
static func live_chord(multi_live: bool, window_focused: bool = true) -> String:
	return ToolConfig.chord_of(multi_live, is_ctrl_live(window_focused))


## The chip for `action_info` under `chord`: the entry's plain verb, its Shift
## (batch) verb or its Ctrl+Shift verb, or {} where the entry has none for the
## chord. The chord fields themselves are stripped from the projected chip.
static func project_chip(action_info: Dictionary, chord: String = ToolConfig.CHORD_PLAIN) -> Dictionary:
	if action_info.is_empty():
		return action_info
	var out: Dictionary = action_info.duplicate(true)
	var shift_action := str(out.get("shift_action", "")).strip_edges()
	var shift_label := str(out.get("shift_label", "")).strip_edges()
	var ctrl_shift_action := str(out.get("ctrl_shift_action", "")).strip_edges()
	var ctrl_shift_label := str(out.get("ctrl_shift_label", "")).strip_edges()
	for field in ["shift_action", "shift_label", "ctrl_shift_action", "ctrl_shift_label"]:
		out.erase(field)
	if chord == ToolConfig.CHORD_CTRL_SHIFT:
		if ctrl_shift_action == "":
			return {}
		out["action"] = ctrl_shift_action
		out["label"] = ctrl_shift_label if ctrl_shift_label != "" else str(out.get("label", ctrl_shift_action))
		out.erase("submenu")
		out.erase("chip_resolver")
		return out
	if chord != ToolConfig.CHORD_SHIFT:
		return out
	if shift_action == "":
		return {}
	out["action"] = shift_action
	out["label"] = shift_label if shift_label != "" else "Mass %s" % str(out.get("label", shift_action))
	return out


static func reap_cost(farm) -> Dictionary:
	var n := 0
	if farm != null and farm.has_method("get_reap_count"):
		n = int(farm.get_reap_count())
	elif farm != null and "reap_count" in farm:
		n = int(farm.reap_count)
	return BalanceService.get_reap_cost(farm, n)
