class_name AceChipResolvers
extends Object

## The Ace's F. In the past, or on a paused world, it is Play (the table's row, free).
## At the present with the world running it is the paid Fast-Fwd. While a toast owns F
## (it advertises a home: "[F] opens the Arc"), the chip names that job instead; the
## action stays Fast-Fwd, so a pointer click does what it says on the key's row (the
## shell takes a key F for the toast first). The toast decides ownership
## (HintToast.owns_f); this only reads it through the shell.

const FAST_FORWARD_ACTION := "fast_forward"
const FAST_FORWARD_LABEL := "Fast-Fwd"
const FAST_FORWARD_EMOJI := "⏩"


static func resolve_f(ctx) -> Dictionary:
	var farm = ctx.farm if ctx != null else null
	if farm == null or not farm.has_method("world_held") or farm.world_held():
		return {}
	var label := _toast_label()
	if label != "":
		return {"action": FAST_FORWARD_ACTION, "label": label, "emoji": "📋"}
	return {"action": FAST_FORWARD_ACTION, "label": FAST_FORWARD_LABEL, "emoji": FAST_FORWARD_EMOJI}


static func _toast_label() -> String:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return ""
	var shells := (ml as SceneTree).get_nodes_in_group("player_shell")
	if shells.is_empty():
		return ""
	var shell = shells[0]
	if shell == null or not shell.has_method("toast_f_chip_label"):
		return ""
	return str(shell.toast_f_chip_label()).strip_edges()
