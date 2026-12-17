extends Object
const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const ToolConfig := preload("res://Core/GameState/ToolConfig.gd")

## Contextual patches for the Captain frame's chips.
##
## F is Attend. On an UNATTENDED plot the chip is Attend as the table declares
## it. On an ATTENDED plot the verb has nothing left to do there (attending an
## attended plot is a free no-op), so the chip keeps its label, and says in its
## hint where the plot's next steps are: strike on the hat that carries Strike,
## gather on this one. The keys come from the table, never from this file.
##
## Chart previews the same ordered seat used by the atlas.

static func resolve_f(ctx) -> Dictionary:
	if ctx == null or not ctx.has_focused_qubit() or not ctx.register_bound:
		return {}
	var strike_hat := ToolConfig.hat_for_action("measure")
	var gather_hat := ToolConfig.hat_for_action("pop")
	return {
		"hint": "Already attended — wear the %s (%s) and press %s to strike it, or press %s to gather its bank." % [
			ToolConfig.get_frame_name_label(strike_hat), ToolConfig.hat_key(strike_hat),
			ToolConfig.verb_key(strike_hat, "measure"), ToolConfig.verb_key(gather_hat, "pop")],
	}


static func resolve_r(ctx) -> Dictionary:
	if ctx == null or not ctx.has_focused_qubit():
		return chart_patch(null)
	return chart_patch(ctx.farm, ctx.qubit_index, ctx.focused_axis())


static func chart_patch(farm, seat: int = -1, axis: Dictionary = {}) -> Dictionary:
	var target := ""
	if farm != null and seat >= 0:
		var router = farm.get_node_or_null("/root/ActiveBiomeManager")
		if router:
			target = preload("res://Core/Instrumentation/ChartRoutes.gd").target(
				router.get_active_biome(), seat, axis.get("north", ""), axis.get("south", ""))
	return {"label": "Chart " + target if target != "" else "Chart", "cost": {},
		"hint": "Follow this word for free. E goes up one layer. T returns home."}
