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
## R is Chart: it opens the graph inside the icon under the cursor. The first
## time costs the place's price (WorldTree.price), every time after is a free
## step inside. Farm.can_chart is the one authority; the chip, the controls
## reference and the dispatcher all read it, so what the chip says is what R
## does.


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
	if ctx == null or ctx.farm == null or not is_instance_valid(ctx.farm) \
			or not ctx.farm.has_method("node_at_cursor") or not ctx.has_focused_qubit():
		return {}
	var node_id: String = ctx.farm.node_at_cursor(str(ctx.cost_target.get("target_biome", "")), ctx.qubit_index)
	return chart_patch(ctx.farm, node_id)


## {label, hint, cost} for Chart on a node, else {}. With no node given (the
## controls reference has no cursor) it names the first open door.
static func chart_patch(farm, node_id: String = "") -> Dictionary:
	if farm == null or not is_instance_valid(farm) or not farm.has_method("can_chart"):
		return {}
	if node_id == "":
		var doors: Array = farm.open_doors()
		if doors.is_empty():
			return {}
		node_id = str(doors[0])
	var gate: Dictionary = farm.can_chart(node_id)
	var label := chart_label(farm, node_id)
	var price: Dictionary = gate.get("price", {})
	var words := ""
	for emoji in price:
		words += GlyphLanguage.count(str(emoji), int(price[emoji]))
	var hint := ""
	if bool(gate.get("entered", false)):
		hint = "%s — already charted: a free step inside." % label
	elif bool(gate.get("ok", false)):
		hint = "%s — opens the graph inside this icon. Costs %s the first time." % [label, words if words != "" else "nothing"]
	else:
		hint = "%s — %s" % [label, str(gate.get("message", "not yet"))]
	return {"label": label, "hint": hint, "cost": price}


## "Chart Woodlot" for a place the campaign wrote, "Chart 🦅/🐇" for a generated inside.
static func chart_label(farm, node_id: String) -> String:
	var node: Dictionary = farm.world_tree.nodes.get(node_id, {}) if farm.world_tree != null else {}
	if node.is_empty():
		return "Chart"
	if bool(node.get("authored", false)):
		return "Chart %s" % str(node.get("name", ""))
	return "Chart %s" % str(node.get("pair", ""))
