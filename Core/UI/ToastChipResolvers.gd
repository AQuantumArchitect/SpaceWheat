class_name ToastChipResolvers
extends Object

## While a toast owns F (it advertises a home: "[F] opens the Arc"), the chip
## on the hat that carries Fast-Forward names that job instead of Fast-Fwd, so
## the chip says what F fires. Otherwise the chip is plain Fast-Fwd. The toast
## decides ownership (HintToast.owns_f); this only reads it through the shell.


static func resolve_f(_ctx) -> Dictionary:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return {}
	var shells := (ml as SceneTree).get_nodes_in_group("player_shell")
	if shells.is_empty():
		return {}
	var shell = shells[0]
	if shell == null or not shell.has_method("toast_f_chip_label"):
		return {}
	var label := str(shell.toast_f_chip_label()).strip_edges()
	if label == "":
		return {}
	return {"label": label, "emoji": "📋"}
