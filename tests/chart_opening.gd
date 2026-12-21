extends RefCounted

## A fresh game charts only the root: the player charts the Forest and the Village
## (Captain R, free). A test that wants a place of the opening under its feet calls
## this after boot: it charts each free place of the opening through Farm.chart (the
## player's own road), then stands back where it was.
## Extend or preload by path: preload("res://tests/chart_opening.gd").charge(farm)


static func charge(farm) -> Array:
	var charted: Array = []
	var tree = farm.world_tree
	var back: String = tree.current()
	for name in CampaignRuntime.opening_places():
		var id: String = tree.node_for_biome(str(name))
		if id == "" or tree.is_charted(id):
			continue
		var res: Dictionary = farm.chart(id)
		if bool(res.get("success", false)):
			charted.append(str(name))
		else:
			push_error("chart_opening: %s did not chart: %s" % [name, str(res.get("message", ""))])
	if back != "" and tree.current() != back:
		farm.stand_in(back)
	return charted
