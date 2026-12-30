extends SceneTree

## seating_probe.gd — the words the tree's doors promise take their seats in the root (2b.1).
##
## Boots the real game headless (AppRoot, demos_normal) and reports tagged JSON lines:
##
##   BOOT      the root's registers at boot (a new game)
##   BEAT      the registers after the ledger_opens beat fires and the seats are due
##   GROW      a word seated into a free register starts in |0> (turned by the one dawn kick every planted register gets); the old registers' marginals
##             do not move
##   FULL      with the root full, the next seated word relabels the LAST register that is
##             neither kept nor holds a charted inside; the registers before it do not move
##   V11       a version 11 save whose root holds one register loads with the seats added:
##             the old register's marginal is unchanged to 1e-12, each new register is |0>
##
##   godot --headless --script tests/seating_probe.gd
##
## tests/test_seating.py runs it.

var farm
var gsm
var app_root


func _init() -> void:
	call_deferred("_run")


func _emit(tag: String, d: Dictionary) -> void:
	print("%s %s" % [tag, JSON.stringify(d)])


func _axes(biome_name: String) -> Array:
	var rm = farm.grid.get_biome(biome_name).quantum_computer.register_map
	var out: Array = []
	for q in range(int(rm.num_qubits)):
		var ax: Dictionary = rm.axis(q)
		out.append(str(ax.get("north", "")) + "/" + str(ax.get("south", "")))
	return out


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("SEATING_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	app_root = load("res://scenes/AppRoot.gd").new()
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
		printerr("SEATING_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	for _f in range(10):
		await process_frame
	var tree = farm.world_tree
	var root_name: String = tree.root_name()

	_emit("BOOT", {"root": root_name, "axes": _axes(root_name),
		"seat_rows": CampaignRuntime.tree_rows().filter(func(r): return str(r.get("seat", "")) == "boot").size()})

	# --- A beat fires: its word takes the next seat ---
	var before: Array = _axes(root_name)
	farm.story_flags_fired["ledger_opens"] = 0
	farm.seat_due_doors()
	var ledger_pair := ""
	for row in CampaignRuntime.tree_rows():
		if str(row.get("seat", "")) == "ledger_opens":
			ledger_pair = str(row.path.back())
	_emit("BEAT", {"before": before, "after": _axes(root_name), "pair": ledger_pair,
		"qubits": int(farm.grid.get_biome(root_name).quantum_computer.register_map.num_qubits)})
	var after_once: Array = _axes(root_name)
	farm.seat_due_doors()
	var idempotent: bool = _axes(root_name) == after_once

	# --- A word seated into a free register starts in |0>, the old registers untouched ---
	var qc0 = farm.grid.get_biome(root_name).quantum_computer
	var old_marg: Array = []
	for q in range(int(qc0.register_map.num_qubits)):
		var m: ComplexMatrix = qc0.get_marginal_density_matrix(null, q)
		old_marg.append([m.get_element(0, 0).re, m.get_element(0, 1).re, m.get_element(0, 1).im, m.get_element(1, 1).re])
	var grown: Dictionary = farm.instrument.seat_icon(root_name, "🌟", "🪐")
	var qc1 = farm.grid.get_biome(root_name).quantum_computer
	var drift := 0.0
	for q in range(old_marg.size()):
		var m2: ComplexMatrix = qc1.get_marginal_density_matrix(null, q)
		var now := [m2.get_element(0, 0).re, m2.get_element(0, 1).re, m2.get_element(0, 1).im, m2.get_element(1, 1).re]
		for k in range(4):
			drift = maxf(drift, absf(float(now[k]) - float(old_marg[q][k])))
	var nm: ComplexMatrix = qc1.get_marginal_density_matrix(null, int(grown.get("qubit_index", -1)))
	_emit("GROW", {"success": bool(grown.get("success", false)), "qubit": int(grown.get("qubit_index", -1)),
		"registers": int(qc1.register_map.num_qubits), "old_drift": drift,
		"dawn_kick": float(qc1.DAWN_KICK_RAD), "new_p0": nm.get_element(0, 0).re, "new_p1": nm.get_element(1, 1).re, "new_coh": nm.get_element(0, 1).abs()})
	var full_axes: Array = _axes(root_name)

	# --- The root is full: the next word takes the last free register ---
	var cfg: Dictionary = farm.economy.get_economy_overrides().duplicate(true)
	cfg["economy_variables"]["max_biome_qubits"] = full_axes.size()
	farm.economy.apply_economy_overrides(cfg)
	var root_id: String = tree.node_for_biome(root_name)
	var target: int = tree.seat_target(root_id)
	var axes_before: Array = _axes(root_name)
	var kept: Array = []
	for q in range(axes_before.size()):
		kept.append(tree.is_kept(root_id, q) or tree.has_inside(root_id, q))
	var seated: Dictionary = farm.instrument.seat_icon(root_name, "🧿", "🪬")
	var axes_after: Array = _axes(root_name)
	_emit("FULL", {"capacity": full_axes.size(), "target": target, "kept": kept, "before": axes_before,
		"after": axes_after, "success": bool(seated.get("success", false)),
		"qubit": int(seated.get("qubit_index", -1)), "idempotent_beat": idempotent})

	# --- A version 11 save: a root with one register gains its seats, in |0> ---
	var fixture: String = ProjectSettings.globalize_path("res://tests/fixtures/v11_struck_dark.tres")
	var saved = ResourceLoader.load(fixture, "", ResourceLoader.CACHE_MODE_IGNORE)
	var old_axes: Array = saved.biome_states[root_name].get("register_axes", [])
	var old_rho: Dictionary = saved.biome_states[root_name].get("density_matrix", {})
	var loaded: bool = await gsm.save_load.load_and_apply_path(fixture)
	farm = gsm.active_farm
	var qc = farm.grid.get_biome(root_name).quantum_computer
	var n := int(qc.register_map.num_qubits)
	var marg0: ComplexMatrix = qc.get_marginal_density_matrix(null, 0)
	var Ser = load("res://Core/GameState/GameStateSerializer.gd").new()
	var rho_old = Ser._decode_complex_matrix(old_rho)
	var err := 0.0
	for i in range(2):
		for j in range(2):
			var a = marg0.get_element(i, j)
			var b = rho_old.get_element(i, j)
			err = maxf(err, absf(a.re - b.re) + absf(a.im - b.im))
	var new_pop: Array = []
	for q in range(1, n):
		var m: ComplexMatrix = qc.get_marginal_density_matrix(null, q)
		new_pop.append({"p0": m.get_element(0, 0).re, "p1": m.get_element(1, 1).re,
			"coh": m.get_element(0, 1).abs()})
	_emit("V11", {"loaded": loaded, "saved_registers": old_axes.size(), "saved_dim": int(old_rho.get("dim", 0)),
		"axes": _axes(root_name), "registers": n, "old_marginal_err": err, "new": new_pop, "dawn_kick": float(qc.DAWN_KICK_RAD)})
	quit(0)
