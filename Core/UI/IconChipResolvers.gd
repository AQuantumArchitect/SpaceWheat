class_name IconChipResolvers
extends Object

const ToolConfig := preload("res://Core/GameState/ToolConfig.gd")

## Chip-text resolvers for the Icon archetype frame. Pure projections from
## ChipContext (sim-side state) to action_info patches. No state stored here.



static func resolve_r(ctx: ChipContext) -> Dictionary:
	# Icon-hat R is Incorporate, and only that. Three states:
	#   untracked (or nothing focused) -> disabled "Track first (F)", saying where Grow is
	#   tracked + unripe               -> disabled "Ripening N%"
	#   tracked + ripe                 -> "Incorporate" (harvest the learned icon)
	# Adding an icon is the Captain's Grow (CaptainChipResolvers.resolve_grow).
	# lantern_teaching: Track-first is not the lamp. Name the Druid.
	var Prog = load("res://UI/Core/UIProgression.gd")
	if Prog != null:
		var teach := str(Prog.teaching_wrong_hat_refusal())
		if teach != "":
			return {"action": "", "label": "[%s] %s" % [ToolConfig.hat_key(ToolConfig.FRAME_DRUID), ToolConfig.get_frame_name_label(ToolConfig.FRAME_DRUID)], "disabled": true, "reason": teach}
	var register = ctx.get_berry_register() if ctx != null and ctx.has_focused_qubit() else null
	if register == null or not register.is_tracked(ctx.qubit_index):
		# A blank chip reads as broken (fleet ×2) — name the prerequisite instead.
		# `reason` is the refusal toast _perform_action speaks when the key is
		# pressed anyway (anti-gating law: three relay legs farmed act 1
		# perfectly and never found incorporation — the silent R was the wall).
		var grow_hat := ToolConfig.hat_for_action("inject_icon")
		return {"action": "", "label": "Track first (%s)" % ToolConfig.verb_key(ToolConfig.hat_for_action("toggle_berry_track"), "toggle_berry_track"),
				"disabled": true,
				"reason": "nothing to incorporate here: track this loop (%s) until it ripens; to add an icon, %s [%s] shaping [%s] Grow" % [
					ToolConfig.verb_key(ToolConfig.hat_for_action("toggle_berry_track"), "toggle_berry_track"),
					ToolConfig.get_frame_name_label(grow_hat), ToolConfig.hat_key(grow_hat),
					ToolConfig.verb_key(grow_hat, "inject_icon")]}
	var qid: int = ctx.qubit_index
	if register.is_ripe(qid):
		return {"action": "incorporate_icon", "label": "Incorporate", "disabled": false}
	# Live ripeness percent: "Not ready" with no meter made every ripening
	# question unanswerable (fleets #4–#7) — a moving number says "keep
	# waiting"; a crawling one says "slow loop, speed the clock (=)".
	var threshold: float = maxf(0.0001, float(register.get_ripe_threshold(qid)))
	var pct: int = clampi(int(round(absf(float(register.get_phase(qid))) / threshold * 100.0)), 0, 99)
	return {"action": "", "label": "Ripening %d%%" % pct, "disabled": true,
			"reason": "the loop is still ripening (%d%%) — R incorporates when it reaches 100%%; time ripens it (= speeds the clock)" % pct}


## Icon F toggles tracking. On a tracked plot it STOPS the loop ("the loop
## is lost"), but the chip still read "Track" — keepers 10–12 and a
## distractible each killed a live loop on a re-check press. Name it.
static func resolve_f(ctx: ChipContext) -> Dictionary:
	if ctx == null or not ctx.has_focused_qubit():
		return {}
	var register = ctx.get_berry_register()
	if register == null or not register.is_tracked(ctx.qubit_index):
		return {}
	return {"label": "Stop track (loop is lost)", "emoji": "✋",
			"hint": "This plot is tracking a loop. F stops it and the loop is lost — R incorporates once ripe."}
