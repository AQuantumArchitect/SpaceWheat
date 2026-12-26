extends SceneTree

## grow_cull_probe.gd — Grow and Cull on the Captain (stage 2, step 2d).
##
## Boots the real game headless (AppRoot, demos_normal), charts the opening, and reports one
## tagged JSON line per fact:
##
##   GROW    Grow (Captain R) in the root, in an authored inside and in a generated inside at
##           depth 2 costs the Add Icon cost of that pair (EconomyConstants.get_icon_injection_cost)
##   CULL    Cull of a charted generated node at depth 1 with a charted depth-2 child closes both:
##           both biomes gone from the grid and the batcher, the liquidation credited is the sum of
##           what each inside pays, the Trim price is paid once, the held probes let go
##   ROWS    a probe in a place charted after the culled ones moves up with its row: the plot, the
##           assignment and the bank follow it, and a save and load put it back on its biome's row
##   STORES  the rest of what is keyed by a grid position (an entangled pair's records, the bell-gate record,
##           a persistent gate, the selection) is set before the Cull, read after it, and read after a save and load
##   REFUSE  the refusals as data: the root, a node on the path, every kept register, the last icon
##
##   godot --headless --script tests/grow_cull_probe.gd
##
## tests/test_grow_cull.py runs it.

var farm
var gsm


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _has_physics(p0: String, p1: String) -> bool:
	var reg = get_root().get_node("/root/IconRegistry")
	var Proc = load("res://Core/Environment/ProceduralIconBiome.gd")
	return Proc.has_physics(reg.get_icon_physics_by_pair(p0, p1))


const WATCH := ["📜", "🧺", "👥", "🍞", "🌱", "⚡", "💧", "🔥", "🌟", "🍼", "💰", "🌾", "🐇", "🦅", "🐺", "💀",
		"🦌", "🌲", "🪵", "🪓", "❄", "⚙", "💨", "🔨", "🌊", "🏭", "🏰", "🩸", "🌉", "🪔", "🌙", "☀", "🍂", "🌿"]


func _fund() -> void:
	for e in WATCH:
		farm.economy.add_resource(e, 500, "probe")


func _wallet() -> Dictionary:
	var w := {}
	for e in WATCH:
		w[e] = int(farm.economy.get_resource_units(e))
	return w


func _delta(before: Dictionary) -> Dictionary:
	var d := {}
	for e in WATCH:
		var diff: int = int(farm.economy.get_resource_units(e)) - int(before[e])
		if diff != 0:
			d[e] = diff
	return d


## An uncharted register of a charted graph, with a pair that has physics, made incorporated.
func _next_generated(graph_id: String) -> String:
	var tree = farm.world_tree
	for entry in tree.ring(graph_id):
		var cand: String = str(entry.get("node_id", ""))
		if cand == "" or tree.is_authored(cand) or tree.is_charted(cand):
			continue
		var cp := str(entry.get("pair", "")).split("/")
		if cp.size() == 2 and _has_physics(str(cp[0]), str(cp[1])):
			farm.incorporated_icons.append({"north": str(cp[0]), "south": str(cp[1])})
			return cand
	return ""


func _chart(node_id: String) -> Dictionary:
	var price: Dictionary = farm.world_tree.price(node_id)
	for k in price:
		farm.economy.add_resource(str(k), int(price[k]) + 7, "probe")
	return farm.chart(node_id)


## Grow in the graph you stand in; the cost taken is compared with Add Icon's for that pair.
func _grow(name: String, where: String) -> Dictionary:
	var inst = farm.instrument
	var biome = farm.grid.get_biome(name)
	var before := _wallet()
	var icons: Array = inst._collect_injectable_icons(farm, biome)
	var icon: Dictionary = {}
	for cand in icons:
		icon = cand
		break
	if icon.is_empty():
		return {"where": where, "error": "no known icon"}
	var south := str(icon.get("south", ""))
	var want: Dictionary = EconomyConstants.get_icon_injection_cost(south)
	var qubits0: int = int(biome.quantum_computer.register_map.num_qubits)
	var res: Dictionary = inst.action_inject_icon_pair(name, icon)
	var paid := {}
	for k in _delta(before):
		paid[k] = -int(_delta(before)[k])
	return {"where": where, "biome": name, "depth": int(farm.world_tree.nodes[farm.world_tree.node_for_biome(name)].get("depth", -1)),
		"success": bool(res.get("success", false)), "error": str(res.get("error", "")),
		"pair": "%s/%s" % [icon.get("north", ""), south], "want": want, "paid": paid,
		"qubits_before": qubits0, "qubits_after": int(biome.quantum_computer.register_map.num_qubits)}


func _words(biome) -> Array:
	var rm = biome.quantum_computer.register_map
	var out: Array = []
	for q in range(int(rm.num_qubits)):
		var ax: Dictionary = rm.axis(q)
		out.append("%s/%s" % [ax.get("north", ""), ax.get("south", "")])
	return out


## Grow into one graph until it refuses, the cursor always on a register no probe is on.
func _fill(name: String, graph_id: String) -> Dictionary:
	_fund()
	farm.stand_in(graph_id)
	var inst = farm.instrument
	var biome = farm.grid.get_biome(name)
	for terminal in farm.terminal_pool.get_all_terminals():
		if terminal.is_bound and str(terminal.bound_biome_name) == name:
			terminal.unbind()
	var icon: Dictionary = inst._collect_injectable_icons(farm, biome)[0]
	var steps: Array = []
	var last: Dictionary = {}
	for i in range(12):
		var before := _words(biome)
		var wallet := _wallet()
		inst.current_plot_idx = i % before.size()
		last = inst.action_inject_icon_pair(name, icon)
		steps.append({"success": bool(last.get("success", false)), "before": before,
			"after": _words(biome), "paid_nothing": _delta(wallet).is_empty()})
		if not bool(last.get("success", false)):
			break
	return {"name": name, "cap": inst._get_max_biome_qubits(), "steps": steps,
		"error": str(last.get("error", ""))}


func _batcher_names() -> Array:
	var names: Array = []
	for b in farm.biome_evolution_batcher.biomes:
		if is_instance_valid(b):
			names.append(str(farm.biome_evolution_batcher._get_biome_name(b)))
	return names


func _held_count() -> int:
	return farm.terminal_pool.get_bound_terminals().filter(func(t): return t.held_by_chart).size()


## Where the position-keyed stores of a biome stand now, read at the two plots (a, b) it should be on.
func _stores_report(biome_name: String, a: Vector2i, b: Vector2i, gate_register: int) -> Dictionary:
	var plot_a = farm.grid.get_plot(a)
	var plot_b = farm.grid.get_plot(b)
	var biome = farm.grid.get_biome(biome_name)
	var pairs: Array = biome.get_pair_bell_gates()
	var bell_ok: bool = pairs.size() == 1 and pairs[0].size() == 2 and (pairs[0] as Array).has(a) and (pairs[0] as Array).has(b)
	# A persistent gate rides on a register, not a position: the probe on the plot carries it.
	var gate_ok := false
	var probe_here = farm.terminal_pool.get_terminal_at_grid_pos(a)
	if probe_here != null and int(probe_here.bound_register_id) == gate_register:
		for g in biome.quantum_computer.get_register_infra_field(gate_register, "persistent_gates", []):
			if str(g.get("type", "")) == "cnot":
				gate_ok = true
	var inst = farm.instrument
	return {"plots_entangled": plot_a != null and plot_b != null and farm.grid.are_plots_entangled(a, b),
		"records_on_both": plot_a != null and plot_b != null and plot_a.entangled_plots.has(plot_b.plot_id) and plot_b.entangled_plots.has(plot_a.plot_id),
		"bell_gate_on_new_row": bell_ok, "gate_on_the_probe": gate_ok,
		"last_selected_on_new_row": inst.last_selected_position == a,
		"checked_on_new_row": inst.checked_plots == ([b] as Array[Vector2i])}


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("GROW_CULL_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
		printerr("GROW_CULL_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	for _f in range(10):
		await process_frame
	var tree = farm.world_tree
	var inst = farm.instrument
	_fund()
	preload("res://tests/chart_opening.gd").charge(farm)
	await process_frame
	var root_id: String = tree.root
	var root_name: String = tree.root_name()
	var forest: String = tree.node_for_biome("StarterForest")
	var village: String = tree.node_for_biome("Village")

	# --- Grow: the root, an authored inside, a generated inside at depth 2 ---
	var grows: Array = []
	farm.stand_in(root_id)
	grows.append(_grow(root_name, "root"))
	farm.stand_in(village)
	grows.append(_grow("Village", "authored"))
	farm.stand_in(forest)
	var g1: String = _next_generated(forest)
	var c1: Dictionary = _chart(g1)
	await process_frame
	var g1_name: String = str(tree.nodes[g1].name)
	var g2: String = _next_generated(g1)
	var c2: Dictionary = _chart(g2)
	await process_frame
	var g2_name: String = str(tree.nodes[g2].name)
	grows.append(_grow(g2_name, "generated_depth_2"))
	_emit("GROW", {"rows": grows, "charted": [bool(c1.get("success", false)), bool(c2.get("success", false))],
		"g1_depth": int(tree.nodes[g1].get("depth", -1)), "g2_depth": int(tree.nodes[g2].get("depth", -1))})

	# --- Refusals as data (before the Cull: g1 and g2 are charted, we stand in g2) ---
	var refuse := {}
	refuse["root"] = {"code": tree.cull_code(root_id), "message": tree.cull_refusal(root_id)}
	refuse["on_path_g1"] = {"code": tree.cull_code(g1), "message": tree.cull_refusal(g1)}
	refuse["on_path_g2"] = {"code": tree.cull_code(g2), "message": tree.cull_refusal(g2)}
	var kept_rows: Array = []
	for id in tree.charted_ids():
		var gname := str(tree.nodes[id].name)
		var b = farm.grid.get_biome(gname)
		if b == null or b.quantum_computer == null:
			continue
		for r in range(int(b.quantum_computer.register_map.num_qubits)):
			var nid: String = tree.node_at(id, r)
			if nid != "" and tree.is_authored(nid):
				var gate: Dictionary = farm.can_cull(gname, r)
				kept_rows.append({"graph": gname, "register": r, "ok": bool(gate.get("ok", true)),
					"error": str(gate.get("error", "")), "message": str(gate.get("message", ""))})
	refuse["kept"] = kept_rows
	# the action refuses the same way and changes nothing
	var kept_action := {}
	if not kept_rows.is_empty():
		var kr: Dictionary = kept_rows[0]
		farm.stand_in(tree.node_for_biome(str(kr["graph"])))
		var w0 := _wallet()
		var n0: int = int(farm.grid.biomes.size())
		var ra: Dictionary = inst.action_cull(str(kr["graph"]), Vector2i(int(kr["register"]), int(farm.get_biome_row(str(kr["graph"])))))
		kept_action = {"success": bool(ra.get("success", false)), "error": str(ra.get("error", "")),
			"message": str(ra.get("message", "")), "wallet_same": _delta(w0).is_empty(),
			"biomes_same": int(farm.grid.biomes.size()) == n0}
	refuse["kept_action"] = kept_action
	# every path that can reach a cull, on EVERY kept register: the tree's code, the farm's gate,
	# the instrument's action, the macro dispatch the keyboard and the rig verb go through
	var kept_paths: Array = []
	for kr2 in kept_rows:
		if str(kr2["error"]) != "cull_kept":
			continue
		var kp_graph := str(kr2["graph"])
		var kp_reg: int = int(kr2["register"])
		var kp_row: int = int(farm.get_biome_row(kp_graph))
		var kp_node: String = tree.node_at(tree.node_for_biome(kp_graph), kp_reg)
		var w1 := _wallet()
		var n1: int = int(farm.grid.biomes.size())
		var via_action: Dictionary = inst.action_cull(kp_graph, Vector2i(kp_reg, kp_row))
		var via_macro: Dictionary = MacroActions.dispatch(inst, MacroActions.KIND_CULL, {"biome_name": kp_graph, "grid_pos": Vector2i(kp_reg, kp_row)})
		kept_paths.append({"graph": kp_graph, "register": kp_reg,
			"tree": tree.cull_code(kp_node), "farm": str(farm.can_cull(kp_graph, kp_reg).get("error", "")),
			"action": [bool(via_action.get("success", false)), str(via_action.get("error", ""))],
			"macro": [bool(via_macro.get("success", false)), str(via_macro.get("error", ""))],
			"still_there": tree.nodes.has(kp_node), "wallet_same": _delta(w1).is_empty(),
			"biomes_same": int(farm.grid.biomes.size()) == n1})
	refuse["kept_paths"] = kept_paths
	# the seed state refuses a name the tree has no row for, and applies nothing
	var charted0: int = tree.charted_ids().size()
	var seed_refusal: Dictionary = inst.configure_seed_state({"charted": ["Village", "PastoralCommons"], "active_biome": "Nowhere"})
	refuse["seed"] = {"ok": bool(seed_refusal.get("ok", true)), "error": str(seed_refusal.get("error", "")),
		"names": seed_refusal.get("not_in_tree", []), "charted_same": tree.charted_ids().size() == charted0}
	# the last icon: chart one more generated inside, Cull it down to a single icon through the
	# real action, and ask for that one
	var g3: String = _next_generated(forest)
	var c3: Dictionary = _chart(g3)
	await process_frame
	var g3_name: String = str(tree.nodes[g3].name)
	var g3_row: int = int(farm.get_biome_row(g3_name))
	var g3_biome = farm.grid.get_biome(g3_name)
	var culls: Array = []
	var guard := 0
	while int(g3_biome.quantum_computer.register_map.num_qubits) > 1 and guard < 12:
		guard += 1
		var top: int = int(g3_biome.quantum_computer.register_map.num_qubits) - 1
		var tax: Dictionary = g3_biome.quantum_computer.register_map.axis(top)
		var tcost: Dictionary = EconomyConstants.get_icon_removal_cost(str(tax.get("north", "")), str(tax.get("south", "")))
		for k in tcost:
			farm.economy.add_resource(str(k), int(tcost[k]) + 5, "probe")
		var cr: Dictionary = inst.action_cull(g3_name, Vector2i(top, g3_row))
		culls.append({"register": top, "success": bool(cr.get("success", false)), "error": str(cr.get("error", "")),
			"node": tree.node_at(g3, top)})
		if not bool(cr.get("success", false)):
			break
	var last_gate: Dictionary = farm.can_cull(g3_name, 0)
	var w_last := _wallet()
	var last_act: Dictionary = inst.action_cull(g3_name, Vector2i(0, g3_row))
	refuse["last"] = {"charted": bool(c3.get("success", false)), "culls": culls,
		"qubits": int(g3_biome.quantum_computer.register_map.num_qubits),
		"error": str(last_gate.get("error", "")), "message": str(last_gate.get("message", "")),
		"action_success": bool(last_act.get("success", false)), "action_error": str(last_act.get("error", "")),
		"action_message": str(last_act.get("message", "")),
		"wallet_same": _delta(w_last).is_empty(), "still_charted": tree.is_charted(g3)}
	farm.stand_in(g2)
	# no target: nothing focused in this graph
	var nt: Dictionary = farm.can_cull(g2_name, -1)
	refuse["no_target"] = {"error": str(nt.get("error", "")), "message": str(nt.get("message", ""))}
	_emit("REFUSE", refuse)

	# --- Cull g1 (depth 1, with g2 charted under it) from the Forest ---
	farm.stand_in(forest)
	await process_frame
	var forest_name := str(tree.nodes[forest].name)
	var reg1: int = tree.register_of(g1)
	var pair1 := str(tree.nodes[g1].get("pair", "")).split("/")
	var expect_cost: Dictionary = EconomyConstants.get_icon_removal_cost(str(pair1[0]), str(pair1[1]))
	var expect_icons := {}
	for nm in [g1_name, g2_name]:
		var bb = farm.grid.get_biome(nm)
		var mass_map = ProbeActions._resolve_mass_map_for_biome(bb)
		var by_emoji: Dictionary = mass_map.get("by_emoji", {})
		var total_mass := float(mass_map.get("total", 0.0))
		var base_yield := float(BalanceService.get_tuning_value(farm, "reap_base_yield")) * 0.5
		if total_mass > 0.0:
			for emoji in by_emoji:
				var m := float(by_emoji[emoji])
				if m <= 0.0:
					continue
				var credits := int((m / total_mass) * base_yield * maxf(ProbeActions._resolve_emoji_purity(bb, str(emoji)), 0.25))
				if credits > 0:
					expect_icons[emoji] = int(expect_icons.get(emoji, 0)) + credits
	# A probe in a place charted after g1 and g2: when they close, its row moves up. The bank is
	# seeded by hand (a strike is a coin flip; the subject here is where the probe stands).
	var late_row0: int = int(farm.get_biome_row(g3_name))
	var late_plot0: Vector2i = farm.grid.get_plot_positions_for_biome(g3_name)[0]
	var late_att: Dictionary = inst.action_attend(g3_name, late_plot0)
	var late_terminal = farm.terminal_pool.get_terminal_at_grid_pos(Vector2i(late_plot0.x, late_row0))
	if late_terminal != null:
		late_terminal.strikes.append({"resource": "🌾", "amount": 3, "probability": 1.0})
	var late_register: int = int(late_terminal.bound_register_id) if late_terminal != null else -1
	# Everything else keyed by position, in one more place charted after them: an entangled pair
	# (the plots' records and the biome's bell-gate record), a persistent gate, the selection.
	var g4: String = _next_generated(forest)
	_chart(g4)
	await process_frame
	var g4_name: String = str(tree.nodes[g4].name)
	var g4_biome = farm.grid.get_biome(g4_name)
	var g4_row0: int = int(farm.get_biome_row(g4_name))
	while int(g4_biome.quantum_computer.register_map.num_qubits) < 2:
		var gr := _grow(g4_name, "g4")
		if not bool(gr.get("success", false)):
			break
	var g4_a := Vector2i(0, g4_row0)
	var g4_b := Vector2i(1, g4_row0)
	inst.action_attend(g4_name, g4_a)
	inst.action_attend(g4_name, g4_b)
	var g4_reg_a: int = int(farm.terminal_pool.get_terminal_at_grid_pos(g4_a).bound_register_id)
	var g4_reg_b: int = int(farm.terminal_pool.get_terminal_at_grid_pos(g4_b).bound_register_id)
	var g4_entangled: bool = farm.grid.create_entanglement(g4_a, g4_b)
	g4_biome.quantum_computer.add_persistent_gate_to_register(g4_reg_a, "cnot", [] as Array[int])
	inst.set_last_selected_position(g4_a)
	inst.checked_plots = [g4_b] as Array[Vector2i]
	var stores_before := _stores_report(g4_name, g4_a, g4_b, g4_reg_a)
	stores_before["entangled"] = g4_entangled
	_emit("STORES_BEFORE", stores_before)
	# What the views keyed by position hear: they follow the rows only through these two signals.
	var heard_checks: Array = []
	var heard_moves: Array = []
	inst.plot_check_changed.connect(func(p, on): heard_checks.append([p.x, p.y, on]))
	inst.selected_position_moved.connect(func(p): heard_moves.append([p.x, p.y]))
	farm.stand_in(forest)
	await process_frame
	var held0 := _held_count()
	var in_grid0 := [farm.grid.has_biome(g1_name), farm.grid.has_biome(g2_name)]
	var in_batcher0 := [g1_name in _batcher_names(), g2_name in _batcher_names()]
	var before := _wallet()
	var res: Dictionary = inst.action_cull(forest_name, Vector2i(reg1, int(farm.get_biome_row(forest_name))))
	await process_frame
	var liq: Dictionary = res.get("liquidation", {})
	var expect_net := {}
	for e in WATCH:
		var n: int = -int(expect_cost.get(e, 0)) + int(liq.get("flux_totals", {}).get(e, 0)) + int(liq.get("icon_totals", {}).get(e, 0))
		if n != 0:
			expect_net[e] = n
	_emit("CULL", {"success": bool(res.get("success", false)), "error": str(res.get("error", "")),
		"closed": res.get("closed", []), "g1": g1_name, "g2": g2_name,
		"in_grid_before": in_grid0, "in_batcher_before": in_batcher0,
		"in_grid_after": [farm.grid.has_biome(g1_name), farm.grid.has_biome(g2_name)],
		"in_batcher_after": [g1_name in _batcher_names(), g2_name in _batcher_names()],
		"node_removed": not tree.nodes.has(g1), "child_removed": not tree.nodes.has(g2),
		"icon_totals": liq.get("icon_totals", {}), "expect_icons": expect_icons,
		"total_credits": int(liq.get("total_credits", 0)),
		"cost": expect_cost, "net": _delta(before), "expect_net": expect_net,
		"held_before": held0, "held_after": _held_count(), "stand": str(tree.nodes[tree.current()].name)})

	# --- The rows above the closed places moved up: the probes in g3 moved with them ---
	var late_row1: int = int(farm.get_biome_row(g3_name))
	var late_pos1 := Vector2i(late_plot0.x, late_row1)
	var late_plot1 = farm.grid.get_plot(late_pos1)
	var late_now = farm.terminal_pool.get_terminal_at_grid_pos(late_pos1)
	var behind = farm.terminal_pool.get_terminal_at_grid_pos(Vector2i(late_plot0.x, late_row0))
	var rows_report := {"attended": bool(late_att.get("success", false)), "row_before": late_row0, "row_after": late_row1,
		"row_moved": late_row1 != late_row0,
		"probe_on_new_row": late_now != null and late_now == late_terminal,
		"plot_holds_probe": late_plot1 != null and late_plot1.terminal == late_terminal,
		"plot_names_biome": late_plot1 != null and str(late_plot1.bound_biome_name) == g3_name,
		"bank_kept": late_now != null and late_now.strikes.size() == 1,
		"nothing_left_behind": behind == null or behind == late_now,
		"assignment_on_new_row": farm.grid.get_plot_biome_assignment(late_pos1) == g3_name,
		"no_assignment_on_old_row": farm.grid.get_plot_biome_assignment(Vector2i(late_plot0.x, late_row0)) != g3_name}
	# The other position-keyed stores followed their biome's row too
	var g4_row1: int = int(farm.get_biome_row(g4_name))
	var g4_a1 := Vector2i(0, g4_row1)
	var g4_b1 := Vector2i(1, g4_row1)
	var stores_cull := _stores_report(g4_name, g4_a1, g4_b1, g4_reg_a)
	stores_cull["row_moved"] = g4_row1 != g4_row0
	stores_cull["row_after"] = g4_row1
	stores_cull["entangled_before"] = g4_entangled
	stores_cull["views_told_the_check_left_the_old_row"] = heard_checks.has([g4_b.x, g4_b.y, false])
	stores_cull["views_told_the_check_is_on_the_new_row"] = heard_checks.has([g4_b1.x, g4_b1.y, true])
	stores_cull["views_told_the_selection_moved"] = heard_moves == [[g4_a1.x, g4_a1.y]]
	_emit("STORES_CULL", stores_cull)
	# Save, load, and the probe is where its biome is, with its bank
	var rows_state = gsm.capture_state_from_game()
	var saved_probes: Array = []
	for pd in rows_state.plots:
		if str(pd.get("biome_name", "")) == g3_name:
			saved_probes.append({"y": int(pd["position"].y), "strikes": pd.get("strikes", []).size()})
	var rows_path := "user://grow_cull_rows.tres"
	rows_report["save_ok"] = ResourceSaver.save(rows_state, rows_path) == OK
	rows_report["saved_probes"] = saved_probes
	var rows_loaded = SaveStore.load_state_by_path(rows_path)
	await gsm.apply_state_to_game(rows_loaded)
	for _f in range(5):
		await process_frame
	var after_row: int = int(farm.get_biome_row(g3_name))
	var after_terminal = farm.terminal_pool.get_terminal_for_register(late_register, g3_name)
	rows_report["load_probe_bound"] = after_terminal != null
	rows_report["load_probe_on_biome_row"] = after_terminal != null and after_terminal.grid_position == Vector2i(late_plot0.x, after_row)
	rows_report["load_bank_kept"] = after_terminal != null and after_terminal.strikes.size() == 1
	_emit("ROWS", rows_report)
	var after_g4_row: int = int(farm.get_biome_row(g4_name))
	var stores := _stores_report(g4_name, Vector2i(0, after_g4_row), Vector2i(1, after_g4_row), g4_reg_a)
	stores["row_after_load"] = after_g4_row
	stores["row_after"] = g4_row1
	_emit("STORES", stores)
	_emit("FILL", {"rows": [_fill(tree.root_name(), tree.root), _fill("Village", tree.node_for_biome("Village"))]})
	_emit("GAP", {"rows": _gaps_after_culls("Village", tree.node_for_biome("Village"))})
	quit(0)


## Cull one word at a time, reading the gap the predicates and the Microscope read beside H's own.
func _gaps_after_culls(name: String, graph_id: String) -> Array:
	farm.stand_in(graph_id)
	var inst = farm.instrument
	var biome = farm.grid.get_biome(name)
	var out: Array = []
	for column in range(int(biome.quantum_computer.register_map.num_qubits) - 1, -1, -1):
		_fund()
		biome.spectral_gap_now()
		var res: Dictionary = inst.action_cull(name, Vector2i(column, farm.get_biome_row(name)))
		if not bool(res.get("success", false)):
			continue
		out.append({"culled": column, "read": biome.spectral_gap_now(),
			"fresh": biome.quantum_computer.get_hamiltonian_spectral_gap()})
	return out


func _init() -> void:
	call_deferred("_run")
