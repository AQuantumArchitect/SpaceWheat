extends SceneTree

## chart_held_probe.gd — a charted icon stays attended (stage 2c).
##
## Boots the real game headless (AppRoot, demos_normal), charts the Forest and the Village,
## then charts an inside of an incorporated pair under the Forest, and reports one tagged
## JSON line per fact:
##
##   HELD        every charted non-root place has a bound, held, plot-attached probe on the
##               register of its parent that it hangs from; the root has none
##   GATHER      a bank on a held probe is paid, and the probe stays bound, held and attached
##   GATHER_EMPTY Gather on a held probe with nothing banked is a no-op named held_by_chart
##   REAP_HELD   Reap with nothing but held probes attended refuses (nothing attended)
##   REAP        Reap pays the held bank, releases the player's probe, keeps every held one,
##               and its season set holds the graph the player attended, not the graphs
##               attended only by the chart
##   DORMANT     the world is not dormant after that Reap
##   TWICE       charting a node whose hanging register is already attended marks that
##               terminal (the same one), binds no second
##   LOAD        save -> load: the held probes are bound and held again, a player's probe is not
##   CULL        closing an inside lets its held probe go, paying its bank first
##
##   godot --headless --script tests/chart_held_probe.gd
##
## tests/test_chart_held_probe.py runs it.

var farm
var gsm
const SAVE_PATH := "user://chart_held_probe_save.tres"


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _init() -> void:
	call_deferred("_run")


func _has_physics(p0: String, p1: String) -> bool:
	var reg = get_root().get_node("/root/IconRegistry")
	var Proc = load("res://Core/Environment/ProceduralIconBiome.gd")
	return Proc.has_physics(reg.get_icon_physics_by_pair(p0, p1))


## The probe of the parent graph a node hangs from ("" parent => null).
func _held_of(node_id: String):
	var tree = farm.world_tree
	var parent_id: String = tree.parent(node_id)
	if parent_id == "":
		return null
	return farm.terminal_pool.get_terminal_for_register(tree.register_of(node_id), str(tree.nodes[parent_id].name))


func _held_row(node_id: String) -> Dictionary:
	var tree = farm.world_tree
	var t = _held_of(node_id)
	var plot = farm.grid.get_plot(t.grid_position) if t != null and t.grid_position != GridSentinel.INVALID_POSITION else null
	return {
		"name": str(tree.nodes[node_id].name),
		"bound": t != null and bool(t.is_bound),
		"held": t != null and bool(t.held_by_chart),
		"attached": plot != null and plot.terminal == t,
	}


func _wallet(e: String) -> int:
	return int(farm.economy.get_resource_units(e))


func _bound_count() -> int:
	return int(farm.terminal_pool.get_bound_count())


func _fund() -> void:
	for e in ["📜", "🧺", "👥", "🍞", "🌱", "⚡", "💧", "🔥", "🌟", "🍼", "💰", "🌾", "🐇", "🦅"]:
		farm.economy.add_resource(e, 500, "probe")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("CHART_HELD_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
		printerr("CHART_HELD_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	for _f in range(10):
		await process_frame
	var tree = farm.world_tree
	var inst = farm.instrument
	var pool = farm.terminal_pool
	var batcher = farm.biome_evolution_batcher
	_fund()

	# The root alone: nothing is held (a fresh boot charts the root).
	_emit("FRESH", {"bound": _bound_count(), "held": pool.get_bound_terminals().filter(func(t): return t.held_by_chart).size()})

	preload("res://tests/chart_opening.gd").charge(farm)
	await process_frame
	var forest: String = tree.node_for_biome("StarterForest")
	var village: String = tree.node_for_biome("Village")
	var rows: Array = []
	for id in tree.charted_ids():
		if tree.parent(id) != "":
			rows.append(_held_row(id))
	_emit("HELD", {"rows": rows, "bound": _bound_count(),
		"held_total": pool.get_bound_terminals().filter(func(t): return t.held_by_chart).size(),
		"charted_non_root": rows.size()})

	# --- Gather pays a held probe's bank and leaves it on ---
	var ft = _held_of(forest)
	var res_emoji := "🌱"
	ft.strikes.append({"resource": res_emoji, "amount": 7, "probability": 0.5})
	var w0 := _wallet(res_emoji)
	var g: Dictionary = inst.action_pop(ft.grid_position)
	var row_after := _held_row(forest)
	_emit("GATHER", {"success": bool(g.get("success", false)), "released": bool(g.get("released", true)),
		"paid": _wallet(res_emoji) - w0, "banked_after": ft.strikes.size(),
		"bound": row_after["bound"], "held": row_after["held"], "attached": row_after["attached"]})
	var g2: Dictionary = inst.action_pop(ft.grid_position)
	var empty: Dictionary = ProbeActions.action_pop(ft, pool, farm.economy, farm)
	_emit("GATHER_EMPTY", {"noop": bool(empty.get("noop", false)), "already": str(empty.get("already", "")),
		"released": bool(empty.get("released", false)), "still_bound": ft.is_bound and ft.held_by_chart,
		"qi_success": bool(g2.get("success", false))})

	# --- Reap with nothing but held probes refuses ---
	farm.set_reap_count(1)
	var bound_before := _bound_count()
	var refused: Dictionary = ProbeActions.action_reap(farm, farm.economy)
	_emit("REAP_HELD", {"success": bool(refused.get("success", true)), "error": str(refused.get("error", "")),
		"bound_same": _bound_count() == bound_before})

	# --- Reap with one player probe in the Village ---
	var vname := str(tree.nodes[village].name)
	var vbiome = farm.grid.get_biome(vname)
	var vreg := -1
	for r in range(vbiome.quantum_computer.register_map.num_qubits):
		var ax: Dictionary = vbiome.quantum_computer.register_map.axis(r)
		var pair := str(ax.get("north", "")) + str(ax.get("south", ""))
		if "⚙" in pair or "🏭" in pair or pair == "":
			continue
		if pool.get_terminal_for_register(r, vname) == null:
			vreg = r
			break
	var vpos := Vector2i(vreg, int(farm.get_biome_row(vname)))
	var att: Dictionary = inst.action_attend(vname, vpos)
	var vterm = pool.get_terminal_for_register(vreg, vname)
	ft.strikes.append({"resource": "🌾", "amount": 5, "probability": 0.5})
	var bank0 := _wallet("🌾")
	var held_ids: Array = []
	for t in pool.get_bound_terminals():
		if t.held_by_chart:
			held_ids.append(str(t.terminal_id))
	var reaped: Dictionary = ProbeActions.action_reap(farm, farm.economy)
	var held_after: Array = []
	for t in pool.get_bound_terminals():
		if t.held_by_chart:
			held_after.append(str(t.terminal_id))
	held_ids.sort()
	held_after.sort()
	var plot_player = farm.grid.get_plot(vpos)
	_emit("REAP", {"attended": bool(att.get("success", false)) and vterm != null, "success": bool(reaped.get("success", false)),
		"active": reaped.get("active_biomes", []), "village": vname, "root": tree.root_name(),
		"player_probe_released": vterm == null or not vterm.is_bound,
		"player_plot_cleared": plot_player == null or plot_player.terminal == null,
		"held_same": held_ids == held_after and not held_ids.is_empty(),
		"held_bank_paid": _wallet("🌾") - bank0 >= 5, "bank_left": ft.strikes.size(),
		"released_count": int(reaped.get("probes_released", -1)),
		"bound_after": _bound_count(), "held_total": held_after.size()})
	_emit("DORMANT", {"dormant": bool(batcher.is_attention_dormant())})

	# --- A node whose hanging register is already attended: marked, not bound twice ---
	var gen := ""
	for entry in tree.ring(forest):
		var cand: String = str(entry.get("node_id", ""))
		if cand == "" or tree.is_authored(cand) or tree.is_charted(cand):
			continue
		var cp := str(entry.get("pair", "")).split("/")
		if cp.size() == 2 and _has_physics(str(cp[0]), str(cp[1])):
			gen = cand
			farm.incorporated_icons.append({"north": str(cp[0]), "south": str(cp[1])})
			break
	if gen == "":
		printerr("CHART_HELD_PROBE the forest has no uncharted register with physics")
		quit(1)
		return
	var fname := str(tree.nodes[forest].name)
	var greg: int = tree.register_of(gen)
	var _a: Dictionary = inst.action_attend(fname, Vector2i(greg, int(farm.get_biome_row(fname))))
	var mine = pool.get_terminal_for_register(greg, fname)
	var bound_pre := _bound_count()
	var price: Dictionary = tree.price(gen)
	for k in price:
		farm.economy.add_resource(str(k), int(price[k]) + 7, "probe")
	var ch: Dictionary = farm.chart(gen)
	await process_frame
	var theirs = pool.get_terminal_for_register(greg, fname)
	_emit("TWICE", {"charted": bool(ch.get("success", false)), "message": str(ch.get("message", "")), "was_player_probe": mine != null,
		"same_terminal": mine != null and theirs == mine, "held": theirs != null and bool(theirs.held_by_chart),
		"bound_pre": bound_pre, "bound_post": _bound_count()})
	var _up = farm.go_up()

	# --- Save and load keep the hold; a player's probe stays the player's ---
	var _again: Dictionary = inst.action_attend(vname, vpos)
	var state = gsm.capture_state_from_game()
	var saved_ok: int = ResourceSaver.save(state, SAVE_PATH)
	var from_file = SaveStore.load_state_by_path(SAVE_PATH)
	await gsm.apply_state_to_game(from_file)
	for _f in range(5):
		await process_frame
	farm = get_root().get_node("AppRoot").game_root.farm
	tree = farm.world_tree
	pool = farm.terminal_pool
	var after_rows: Array = []
	for id in tree.charted_ids():
		if tree.parent(id) != "":
			after_rows.append(_held_row(id))
	var player_after = pool.get_terminal_for_register(vreg, vname)
	_emit("LOAD", {"saved": saved_ok == OK and from_file != null, "rows": after_rows,
		"player_probe_loaded": player_after != null and player_after.is_bound,
		"player_probe_not_held": player_after != null and not player_after.held_by_chart})

	# --- Cull lets it go, and pays what the held probe had banked ---
	gen = tree.node_for_biome(str(tree.nodes[gen].name)) if tree.nodes.has(gen) else gen
	var tg0 = pool.get_terminal_for_register(greg, fname)
	var had_probe: bool = tg0 != null and bool(tg0.held_by_chart)
	if had_probe:
		tg0.bank_strike("🌾", 7, 0.5)
	var wallet0 := _wallet("🌾")
	var closed: Dictionary = farm.close_inside(gen)
	var tg = pool.get_terminal_for_register(greg, fname)
	_emit("CULL", {"closed": bool(closed.get("success", false)), "probe_gone": tg == null,
		"had_probe": had_probe, "bank_paid": _wallet("🌾") - wallet0 >= 7,
		"other_held": pool.get_bound_terminals().filter(func(t): return t.held_by_chart).size()})
	quit(0)
