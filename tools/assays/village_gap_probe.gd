extends SceneTree

## village_gap_probe.gd — measurement of the Village's spectral gap (island_free's
## first bar) at boot and at the island_free beat, with the game's own code.
##   godot --headless --audio-driver Dummy --fixed-fps 10 --script tools/assays/village_gap_probe.gd
## Prints one "GAP {json}" line per check.

const SpectralPreview := preload("res://Core/QuantumSubstrate/SpectralPreview.gd")

var farm
var qm


func _init() -> void:
	call_deferred("_run")


func _emit(check: String, data: Dictionary) -> void:
	data["check"] = check
	print("GAP " + JSON.stringify(data))


func _axes(biome) -> Array:
	var rm = biome.quantum_computer.register_map
	var out: Array = []
	for q in range(int(rm.num_qubits)):
		var ax: Dictionary = rm.axis(q)
		out.append(str(ax.get("north", "")) + "/" + str(ax.get("south", "")))
	return out


func _live_axes(biome) -> Array:
	var rm = biome.quantum_computer.register_map
	var out: Array = []
	for q in range(int(rm.num_qubits)):
		var ax: Dictionary = rm.axis(q)
		out.append({"north": str(ax.get("north", "")), "south": str(ax.get("south", ""))})
	return out


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix == "" or not user_dir.begins_with(prefix):
		printerr("GAP refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app_root = load("res://scenes/AppRoot.gd").new()
	app_root.name = "AppRoot"
	get_root().add_child(app_root)
	var gsm = get_root().get_node_or_null("GameStateManager")
	if gsm and gsm.pending_boot:
		gsm.pending_boot.requested = true
		gsm.pending_boot.slot = -1
		gsm.pending_boot.scenario_id = "demos_normal"
	if not await _wait_farm(app_root):
		printerr("GAP boot did not yield a farm")
		quit(1)
		return
	var shell = app_root.get_player_shell()
	qm = shell.quest_manager
	await _physics(10)

	# A fresh game charts only the root: the player charts the Village (Captain R, free).
	preload("res://tests/chart_opening.gd").charge(farm)
	await _physics(5)
	var v = farm.grid.get_biome("Village")
	_emit("boot", {"axes": _axes(v), "gap_live": v.spectral_gap_now(),
		"gap_preview": SpectralPreview.gap_for_axes(_live_axes(v)),
		"known": farm.get_known_icons().size()})

	var report: Dictionary = CampaignFixture.start_at_beat(farm, qm, "island_free")
	await _physics(20)
	v = farm.grid.get_biome("Village")
	var known: Array = []
	for ic in farm.get_known_icons():
		known.append(str(ic.get("north", "")) + "/" + str(ic.get("south", "")))
	_emit("island_free", {"fixture_ok": bool(report.get("ok", false)),
		"unreproduced": report.get("unreproduced", []),
		"axes": _axes(v), "gap_live": v.spectral_gap_now(),
		"gap_direct": v.quantum_computer.get_hamiltonian_spectral_gap(),
		"gap_preview": SpectralPreview.gap_for_axes(_live_axes(v)),
		"known": known})
	var quick: bool = OS.get_cmdline_user_args().has("quick")

	# With and without the mill (the 💨/🔨 register mill_wakes seats): the same Village
	# axes read through the game's own preview, once with the mill and once without.
	var live: Array = _live_axes(v)
	var with_mill: Array = []
	var without_mill: Array = []
	var has_mill := false
	for ax in live:
		if str(ax["north"]) == "💨" and str(ax["south"]) == "🔨":
			has_mill = true
		else:
			without_mill.append(ax)
		with_mill.append(ax)
	if not has_mill:
		with_mill.append({"north": "💨", "south": "🔨"})
	_emit("island_free_mill", {"live_has_mill": has_mill,
		"gap_with_mill": SpectralPreview.gap_for_axes(with_mill),
		"gap_without_mill": SpectralPreview.gap_for_axes(without_mill if has_mill else live),
		"register_count": live.size()})

	# Time: the gap reads H alone. Hold it for 600 physics frames, with the
	# Village attended, and re-read.
	var g0: float = v.spectral_gap_now()
	var vpos: Array = farm.grid.get_plot_positions_for_biome("Village")
	var shell_inst = InstrumentLocator.resolve_quantum_instrument(shell)
	var att: Dictionary = shell_inst.action_attend("Village", vpos[0]) if not vpos.is_empty() else {}
	await _physics(600)
	var g1: float = v.spectral_gap_now()
	v.quantum_computer.get_hamiltonian_spectral_gap()
	_emit("time", {"gap_t0": g0, "gap_after_600_frames_attended": g1,
		"gap_recomputed_cold": v.quantum_computer.get_hamiltonian_spectral_gap(),
		"attend_ok": bool(att.get("success", false))})
	if quick:
		quit(0)
		return

	# Pools of pairs (north/south) the player can hold by island_free.
	var story_pairs: Array = ["👥/🍞", "🔥/❄", "💰/⚙", "🌾/👥", "💨/🔨", "🪵/🪓", "💧/🌊", "🏭/⚙", "📜/🏰", "🦅/🐇", "🩸/🦅", "🌉/🪔"]
	var wide_extra: Array = ["⚜/👥", "⚖/💰", "🔥/💧", "🫧/🌿", "🐺/🦌", "💀/🌱", "☀/🌙", "🍂/🌿", "🔥/🍂", "🌱/🌲"]
	var wide_pairs: Array = story_pairs + wide_extra
	var lex = get_root().get_node_or_null("/root/IconRegistry")
	var flat: Array = []
	for pr in wide_pairs:
		var sp: PackedStringArray = str(pr).split("/")
		var rec: Dictionary = lex.find_icon_by_pair(sp[0], sp[1]) if lex != null else {}
		if rec.is_empty():
			flat.append(pr)
	_emit("pool_defs", {"story": story_pairs, "wide": wide_pairs, "pairs_with_no_lexicon_icon": flat})

	var locked: Array = ["👥/🍞", "🔥/❄", "💰/⚙"]

	# Order invariance: 40 random sets, 3 random orders each.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1216
	var worst := 0.0
	for t in range(40):
		var pick: Array = wide_pairs.duplicate()
		pick.shuffle()
		pick = pick.slice(0, 6)
		var base: float = _gap_of(pick)
		for k in range(3):
			var perm: Array = pick.duplicate()
			perm.shuffle()
			worst = maxf(worst, absf(_gap_of(perm) - base))
	_emit("order_invariance", {"sets": 40, "orders_each": 3, "max_abs_diff": worst})

	# (a) the five-register Village the main path leaves, and each fifth-door key as the sixth.
	var five: Array = ["👥/🍞", "🔥/❄", "💰/⚙", "🪵/🪓", "💧/🌊"]
	# Orientation: swapping north and south must not move the gap (dedupe check).
	for pr2 in [["🩸/🦅", "🦅/🩸"], ["📜/🏰", "🏰/📜"], ["🌉/🪔", "🪔/🌉"], ["🦅/🐇", "🐇/🦅"]]:
		_emit("orientation", {"a": pr2[0], "b": pr2[1], "gap_a": _gap_of(five + [pr2[0]]), "gap_b": _gap_of(five + [pr2[1]])})
	# mill_wakes needs 💨 as a register, so the main-path Village carries the mill as a sixth.
	_emit("a_main_path_with_mill", {"pairs": five + ["💨/🔨"], "gap": _gap_of(five + ["💨/🔨"])})
	_emit("a_main_path_five", {"pairs": five, "gap": _gap_of(five)})
	for pr in wide_pairs:
		if five.has(pr):
			continue
		_emit("a_five_plus_one", {"sixth": pr, "gap": _gap_of(five + [pr])})

	# Live check: seat the sixth through the game's own path, then relabel it through every candidate.
	var live_rows: Array = []
	var first: String = ""
	for pr in wide_pairs:
		if five.has(pr):
			continue
		var sp2: PackedStringArray = str(pr).split("/")
		if first == "":
			first = pr
			var ex: Dictionary = v.expand_quantum_system(sp2[0], sp2[1])
			live_rows.append({"sixth": pr, "ok": bool(ex.get("success", false)), "gap_live": v.spectral_gap_now()})
		else:
			var rl: Dictionary = v.relabel_axis(5, sp2[0], sp2[1])
			live_rows.append({"sixth": pr, "ok": bool(rl.get("success", false)), "gap_live": v.spectral_gap_now()})
	var live_max := 0.0
	for r in live_rows:
		var pv: float = _gap_of(five + [r["sixth"]])
		live_max = maxf(live_max, absf(pv - float(r["gap_live"])))
		_emit("live_sixth", {"sixth": r["sixth"], "ok": r["ok"], "gap_live": r["gap_live"], "gap_preview": pv})
	_emit("live_vs_preview_sixth", {"rows": live_rows.size(), "max_abs_diff": live_max})

	# Live check, three free seats: relabel registers 3,4,5 of the live Village to random triples.
	var tri_max := 0.0
	var tri_n := 0
	var free_pool: Array = []
	for pr in wide_pairs:
		if not locked.has(pr):
			free_pool.append(pr)
	for t in range(40):
		var tri: Array = free_pool.duplicate()
		tri.shuffle()
		tri = tri.slice(0, 3)
		var okall := true
		for i in range(3):
			var sp3: PackedStringArray = str(tri[i]).split("/")
			okall = okall and bool(v.relabel_axis(3 + i, sp3[0], sp3[1]).get("success", false))
		var gl: float = v.spectral_gap_now()
		var gp: float = _gap_of(locked + tri)
		tri_max = maxf(tri_max, absf(gl - gp))
		tri_n += 1
		if t < 6:
			_emit("live_triple", {"triple": tri, "ok": okall, "gap_live": gl, "gap_preview": gp})
	_emit("live_vs_preview_triples", {"rows": tri_n, "max_abs_diff": tri_max})

	# (b) nothing locked: every set of six distinct pairs.
	_enumerate("story_pool_free", story_pairs, [], 6, true)
	_enumerate("wide_pool_free", wide_pairs, [], 6, false)
	# (c) Labor, Hearth, Capital locked: the three free seats.
	_enumerate("story_pool_locked3", story_pairs, locked, 3, true)
	_enumerate("wide_pool_locked3", wide_pairs, locked, 3, true)
	# (c) with repeats allowed in the free seats (a pair may already be seated elsewhere).
	_enumerate_repeat("wide_pool_locked3_repeats", wide_pairs, locked, 3)
	quit(0)


func _gap_of(pairs: Array) -> float:
	var axes: Array = []
	for pr in pairs:
		var sp: PackedStringArray = str(pr).split("/")
		axes.append({"north": sp[0], "south": sp[1]})
	return SpectralPreview.gap_for_axes(axes)


func _summarise(tag: String, rows: Array, print_all: bool) -> void:
	rows.sort_custom(func(a, b): return a[0] < b[0])
	var n := rows.size()
	var under := 0
	var bad := 0
	var hist: Dictionary = {}
	for r in rows:
		var g: float = r[0]
		if g < 0.0:
			bad += 1
			continue
		if g <= 0.55:
			under += 1
		var bin: String = "%.2f" % (floor(g / 0.1) * 0.1)
		hist[bin] = int(hist.get(bin, 0)) + 1
	var lo: float = -1.0
	var hi: float = -1.0
	var vals: Array = []
	for r in rows:
		if r[0] >= 0.0:
			vals.append(r[0])
	if not vals.is_empty():
		lo = vals[0]
		hi = vals[vals.size() - 1]
	_emit("enum_" + tag, {"sets": n, "unmeasurable": bad, "at_or_under_0.55": under,
		"min_gap": lo, "max_gap": hi, "histogram_0.1_bins": hist,
		"median": vals[vals.size() / 2] if not vals.is_empty() else -1.0})
	var shown := 0
	for r in rows:
		if print_all or shown < 12 or shown >= n - 12:
			print("ROW " + tag + " " + ("%.6f" % r[0]) + " " + str(r[1]))
		shown += 1


func _enumerate(tag: String, pool: Array, fixed: Array, k: int, print_all: bool) -> void:
	var cand: Array = []
	for pr in pool:
		if not fixed.has(pr):
			cand.append(pr)
	var rows: Array = []
	var idx: Array = []
	for i in range(k):
		idx.append(i)
	var n := cand.size()
	while true:
		var pick: Array = []
		for i in idx:
			pick.append(cand[i])
		rows.append([_gap_of(fixed + pick), fixed + pick])
		var i := k - 1
		while i >= 0 and idx[i] == n - k + i:
			i -= 1
		if i < 0:
			break
		idx[i] += 1
		for j in range(i + 1, k):
			idx[j] = idx[j - 1] + 1
	_summarise(tag, rows, print_all)


func _enumerate_repeat(tag: String, pool: Array, fixed: Array, k: int) -> void:
	var rows: Array = []
	var n := pool.size()
	for a in range(n):
		for b in range(a, n):
			for c in range(b, n):
				var pick: Array = [pool[a], pool[b], pool[c]]
				rows.append([_gap_of(fixed + pick), fixed + pick])
	_summarise(tag, rows, false)


func _wait_farm(app_root) -> bool:
	for _i in range(3000):
		var gr = app_root.game_root if "game_root" in app_root else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null and is_instance_valid(gr.farm):
			farm = gr.farm
			return true
		await process_frame
	return false


func _physics(n: int) -> void:
	for _i in range(n):
		await process_frame
