class_name VerbGrammar
extends Object

## One grammar for the QERF dock, MULTI, and Reap.
##
## QERF is one bar. MULTI (or Shift held) swaps that bar to the batch verbs
## so the chips name what a click fires; holding Shift on a key that carries a hold
## verb swaps its chip to the hold verb (Reap). Toasts, chips and tests read this file.

const BalanceService = preload("res://Core/GameMechanics/BalanceService.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")

const REAP_LABEL := "Reap"


## The chord that runs Reap, spelled from the hat table ("hold Shift+<key>").
static func reap_chord() -> String:
	return ToolConfig.verb_phrase("reap")


static func reap_walk() -> String:
	return "▸ %s %s" % [reap_chord(), REAP_LABEL]


static func is_multi_live(qii, window_focused: bool = true) -> bool:
	if qii != null and "multi_select_mode" in qii and bool(qii.multi_select_mode):
		return true
	return window_focused and Input.is_key_pressed(KEY_SHIFT)


## The chord the chips show right now (ToolConfig.CHORD_*): Shift while
## multi-select is live (Shift held, or Multi latched on the pointer), else the plain
## keys. A key held down shows its hold verb on its own chip while it is down
## (QuantumInstrumentInput.hold_armed_key). One rule for every key; the verb on each
## chip comes from the entry's own chord fields.
static func live_chord(multi_live: bool) -> String:
	return ToolConfig.chord_of(multi_live)


## The chip for `action_info` under `chord`: the entry's plain verb, its Shift
## (batch) verb or its hold-Shift verb, or {} where the entry has none for the
## chord. The chord fields themselves are stripped from the projected chip.
static func project_chip(action_info: Dictionary, chord: String = ToolConfig.CHORD_PLAIN) -> Dictionary:
	if action_info.is_empty():
		return action_info
	var out: Dictionary = action_info.duplicate(true)
	var shift_action := str(out.get("shift_action", "")).strip_edges()
	var shift_label := str(out.get("shift_label", "")).strip_edges()
	var hold_action := str(out.get("shift_hold_action", "")).strip_edges()
	var hold_label := str(out.get("shift_hold_label", "")).strip_edges()
	for field in ["shift_action", "shift_label", "shift_hold_action", "shift_hold_label"]:
		out.erase(field)
	if chord == ToolConfig.CHORD_SHIFT_HOLD:
		if hold_action == "":
			return {}
		out["action"] = hold_action
		out["label"] = hold_label if hold_label != "" else str(out.get("label", hold_action))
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
