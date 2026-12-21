extends SceneTree

## chart_prices_probe.gd — what a Chart costs, row by row and by depth (stage 2b.1).
##
## Boots the real game headless (AppRoot, demos_normal) and reports tagged JSON lines:
##
##   ROWS {...}      every authored row: WorldTree.price equals the campaign row's price
##   DEPTH {...}     generated insides at depth 1, 2, 3 under 🦅/🐇 (the Forest), one under
##                   💰/⚙ (the Village) and one under 👥/🍞 (the Woodlot, charted first):
##                   price equals the entry formula at the depth counted from the nearest
##                   authored graph
##   REFUSE {...}    depth 4 refuses with the depth-cap message; an unincorporated pair
##                   refuses with the incorporate message; the same refusals through
##                   Farm.can_chart; a priced Chart that cannot pay spends nothing
##
##   godot --headless --script tests/chart_prices_probe.gd
##
## tests/test_chart_prices.py runs it.

var farm
var gsm


func _init() -> void:
	call_deferred("_run")


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("CHART_PRICES_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app_root = load("res://scenes/AppRoot.gd").new()
	app_root.name = "AppRoot"
	get_root().add_child(app_root)
	gsm = get_root().get_node_or_null("GameStateManager")
	if gsm and gsm.pending_boot:
		gsm.pending_boot.requested = true
		gsm.pending_boot.slot = -1
		gsm.pending_boot.scenario_id = "demos_normal"
	var booted := false
	for _i in range(3000):
		var gr = app_root.game_root if "game_root" in app_root else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null:
			booted = true
			break
		await process_frame
	if not booted:
		printerr("CHART_PRICES_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	for _f in range(10):
		await process_frame
	var tree = farm.world_tree

	# --- Every authored row: the tree's price is the campaign row's price ---
	var rows: Array = []
	for row in CampaignRuntime.tree_rows():
		var id: String = tree.node_for_biome(str(row.name))
		var want: Dictionary = {}
		for k in row.get("price", {}):
			want[str(k)] = int(row.price[k])
		rows.append({"name": str(row.name), "price": tree.price(id), "want": want})
	_emit("ROWS", {"rows": rows})

	# --- Generated insides by depth, under three authored graphs ---
	var forest: String = tree.node_for_biome("StarterForest")
	var village: String = tree.node_for_biome("Village")
	var woodlot: String = tree.node_for_biome("Woodlot")
	# Chart the Woodlot the real way so a generated inside can hang under it.
	var qm = app_root.get_player_shell().quest_manager
	CampaignFixture.start_at_beat(farm, qm, "woodlot_door")
	qm._fire_story_flag(qm._story_flag_by_id("woodlot_door"), farm)
	await process_frame
	farm.economy.add_resource("📜", 5, "probe")
	var wood_chart: Dictionary = farm.chart(woodlot)
	var depths: Array = []
	var under: Array = [["StarterForest", forest, "🦅", "🐇"], ["Village", village, "💰", "⚙"], ["Woodlot", woodlot, "👥", "🍞"]]
	var chain_souths := ["🌱", "💧", "🔥"]
	var d_nodes: Array = []
	for u in under:
		var g1: String = tree.mint_generated(str(u[1]), 0, str(u[2]), chain_souths[0])
		depths.append(_depth_row(tree, str(u[0]), g1))
		if u[0] == "StarterForest":
			var parent := g1
			d_nodes.append(g1)
			for i in range(1, 4):
				var g: String = tree.mint_generated(parent, 0, "🌙", chain_souths[i % chain_souths.size()] if i < 3 else "🌟")
				d_nodes.append(g)
				depths.append(_depth_row(tree, "StarterForest/chain", g))
				parent = g
	_emit("DEPTH", {"rows": depths, "woodlot_charted": bool(wood_chart.get("success", false))})

	# --- Refusals as data, and through the farm ---
	var g1id: String = d_nodes[0]
	var g2id: String = d_nodes[1]
	var g3id: String = d_nodes[2]
	var g4id: String = d_nodes[3]
	var unincorp: Dictionary = tree.can_chart(g1id, farm)
	var unincorp_farm: Dictionary = farm.can_chart(g1id)
	# Incorporate the chain's pairs and chart down to depth 3 so depth 4's parent is charted.
	for id in [g1id, g2id, g3id, g4id]:
		var seed: Dictionary = tree.nodes[id].seed
		farm.incorporated_icons.append({"north": str(seed.pole_0), "south": str(seed.pole_1)})
	for id in [g1id, g2id, g3id]:
		tree.nodes[id]["charted"] = true
	var at_cap: Dictionary = tree.can_chart(g3id, farm)
	var past_cap: Dictionary = tree.can_chart(g4id, farm)
	var past_cap_farm: Dictionary = farm.can_chart(g4id)
	for id in [g1id, g2id, g3id]:
		tree.nodes[id]["charted"] = false
	# A Chart that cannot pay changes nothing.
	var short_ids: Array = []
	var wallet_before: Dictionary = farm.economy.get_resources_snapshot() if farm.economy.has_method("get_resources_snapshot") else {}
	var path_before: Array = tree.path.duplicate()
	var fresh: String = tree.mint_generated(forest, 1, "🧿", "🪬")
	farm.incorporated_icons.append({"north": "🧿", "south": "🪬"})
	var south_have := int(farm.economy.get_resource_units("🪬"))
	var poor: Dictionary = farm.chart(fresh)
	_emit("REFUSE", {
		"unincorporated": str(unincorp.get("error", "")), "unincorporated_message": str(unincorp.get("message", "")),
		"unincorporated_farm": str(unincorp_farm.get("error", "")),
		"at_cap_ok": bool(at_cap.get("ok", false)), "at_cap_depth": tree.depth(g3id),
		"past_cap": str(past_cap.get("error", "")), "past_cap_message": str(past_cap.get("message", "")),
		"past_cap_depth": tree.depth(g4id), "past_cap_farm": str(past_cap_farm.get("error", "")),
		"poor_success": bool(poor.get("success", true)), "poor_short": bool(poor.get("short", false)),
		"poor_path_same": tree.path == path_before, "poor_still_uncharted": not tree.is_charted(fresh),
		"poor_wallet_same": int(farm.economy.get_resource_units("🪬")) == south_have,
		"poor_grid_has_it": farm.grid.has_biome(str(tree.nodes[fresh].name)),
	})
	quit(0)


func _depth_row(tree, label: String, id: String) -> Dictionary:
	var n: Dictionary = tree.nodes[id]
	var depth := int(tree.depth(id))
	return {
		"label": label, "depth": depth, "south": str(n.seed.pole_1),
		"price": tree.price(id),
		"want": EconomyConstants.get_icon_entry_cost(str(n.seed.pole_1), depth),
		"injection": EconomyConstants.get_icon_injection_cost(str(n.seed.pole_1)),
		"parent_depth": int(tree.depth(str(n.parent))),
	}
