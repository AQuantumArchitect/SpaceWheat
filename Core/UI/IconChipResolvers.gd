class_name IconChipResolvers
extends Object

## Chip-text resolvers for the Icon archetype frame. Pure projections from
## ChipContext (sim-side state) to action_info patches. No state stored here.



static func resolve_r(ctx: ChipContext) -> Dictionary:
	# Four-state contextual chip for Icon-hat R:
	#   nothing focused / empty plot → static "Add Icon" (default action_info; submenu opens picker)
	#   full + untracked             → blank (R has no work; F is for tracking)
	#   full + tracked + unripe      → "Not ready" (visible feedback for engaged player)
	#   full + tracked + ripe        → "Incorporate" (harvest the learned icon)
	# lantern_teaching: Track-first is not the lamp. Name [0] Druid.
	var Prog = load("res://UI/Core/UIProgression.gd")
	if Prog != null:
		var teach := str(Prog.teaching_wrong_hat_refusal())
		if teach != "":
			return {"action": "", "label": InputBindingRegistry.render("[{key:hat_druid}] Druid"), "disabled": true, "reason": teach}
		var plant_full := str(Prog.plant_full_refusal())
		if plant_full != "":
			return {"action": "", "label": InputBindingRegistry.render("[{key:action_q}] unseats"), "disabled": true, "reason": plant_full}
	if ctx == null or not ctx.has_focused_qubit():
		return {}
	var register_early = ctx.get_berry_register()
	if register_early != null:
		var qid_early: int = ctx.qubit_index
		if register_early.is_tracked(qid_early) and register_early.is_ripe(qid_early):
			return {"action": "incorporate_icon", "label": "Incorporate", "disabled": false}
	# Village G gathered-empty at nq cap: unbound / blank axis is Add Icon,
	# not Track first. Track first is for a full bound loop.
	if not bool(ctx.register_bound):
		return {}
	var ax: Dictionary = ctx.focused_axis() if ctx.has_method("focused_axis") else {}
	if str(ax.get("north", "")) == "" or str(ax.get("south", "")) == "":
		return {}
	var register = ctx.get_berry_register()
	if register == null:
		return {}
	var qid: int = ctx.qubit_index
	if not register.is_tracked(qid):
		# A blank chip reads as broken (fleet ×2) — name the prerequisite instead.
		# `reason` is the refusal toast _perform_action speaks when the key is
		# pressed anyway (anti-gating law: three relay legs farmed act 1
		# perfectly and never found incorporation — the silent R was the wall).
		return {"action": "", "label": InputBindingRegistry.render("Track first ({key:track})"), "disabled": true,
				"reason": InputBindingRegistry.render("nothing to incorporate here — track this loop ({key:track}) until it ripens, or pick an empty plot ({key:plot_0} {key:plot_1} {key:plot_2} {key:plot_3} {key:plot_4} {key:plot_5}) and press {key:plant} to plant a new icon (costs 🌱)")}
	if register.is_ripe(qid):
		return {"action": "incorporate_icon", "label": "Incorporate", "disabled": false}
	# Live ripeness percent: "Not ready" with no meter made every ripening
	# question unanswerable (fleets #4–#7) — a moving number says "keep
	# waiting"; a crawling one says "slow loop, speed the clock (=)".
	var threshold: float = maxf(0.0001, float(register.get_ripe_threshold(qid)))
	var pct: int = clampi(int(round(absf(float(register.get_phase(qid))) / threshold * 100.0)), 0, 99)
	return {"action": "", "label": "Ripening %d%%" % pct, "disabled": true,
			"reason": InputBindingRegistry.render("the loop is still ripening (%d%%) — {key:incorporate} incorporates when it reaches 100%%; {key:clock_faster} speeds the clock" % pct)}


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
			"hint": InputBindingRegistry.render("This plot is tracking a loop. {key:track} stops it and the loop is lost — {key:incorporate} incorporates once ripe.")}
