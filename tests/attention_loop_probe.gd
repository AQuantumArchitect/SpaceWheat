extends SceneTree

## attention_loop_probe.gd — Ace's attention loop on the real game (#75).
##
## Boots a new game headless and walks it, one ATTN line per check:
##   boot     nothing attended: dormant, no evolution, no music, ρ unchanged
##            across 60 s of play time (600 physics ticks at 10 Hz)
##   attend  F attends a plot: evolution steps, music plays
##   pause    the pause button stops evolution, and with it the music; music
##            follows the evolution signal, not the button (a step reported
##            while paused would start it)
##   strike   R banks and leaves the plot attended: still evolving, music plays
##   strike_again  R again on the same attended plot: a second bank entry
##   gather   Q pays the bank and releases the probe, ρ bit-identical; nothing
##            attended afterwards, so dormant and silent
##   empty_bank  Q on an attended, never-struck plot: released, nothing charged
##   save_attended  save while attended with a bank, load: attended, bank kept
##   save     save while dormant, load: same ρ, still dormant
##   reap     Reap pays every bank, then no plot is attended
##
##   godot --headless --audio-driver Dummy --fixed-fps 10 --script tests/attention_loop_probe.gd
## tests/test_attention_loop.py runs it.

var farm
var inst
var shell


func _init() -> void:
	call_deferred("_run")


func _emit(check: String, data: Dictionary) -> void:
	data["check"] = check
	print("ATTN " + JSON.stringify(data))


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("ATTN refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
		printerr("ATTN boot did not yield a farm")
		quit(1)
		return
	# The root alone: a charted place is held attended by the chart (stage 2c), so a world with
	# nothing attended is the fresh boot. The loop is walked on the root's own plots.
	var home: String = farm.world_tree.root_name()
	shell = app_root.get_player_shell()
	inst = InstrumentLocator.resolve_quantum_instrument(shell)
	for e in ["🍞", "👥", "🧺"]:
		farm.economy.add_resource(e, 5000, "probe")
	var music = get_root().get_node_or_null("/root/MusicManager")
	var batcher = farm.biome_evolution_batcher
	await _frames(20)

	# boot: nothing attended.
	var rho0: Dictionary = _rho()
	var steps0: int = batcher.evolution_step_total
	await _physics(600)
	_emit("boot", {"attended": farm.terminal_pool.get_attended_count(), "dormant": batcher.is_attention_dormant(),
		"running": batcher.is_evolution_running(), "music": music.is_music_playing(),
		"steps": batcher.evolution_step_total - steps0, "rho_same": _rho() == rho0})

	# attend: F attends a plot of the root.
	var positions: Array = farm.grid.get_plot_positions_for_biome(home)
	var pos_a: Vector2i = positions[0]
	var pos_b: Vector2i = positions[1]
	var ex: Dictionary = inst.action_attend(home, pos_a)
	var steps1: int = batcher.evolution_step_total
	await _physics(40)
	_emit("attend", {"ok": bool(ex.get("success", false)), "attended": farm.terminal_pool.get_attended_count(),
		"steps": batcher.evolution_step_total - steps1, "running": batcher.is_evolution_running(),
		"music": music.is_music_playing()})

	# pause: the pause button (the time-flow chip calls this).
	var heard: Array = []
	batcher.evolution_running.connect(func(r: bool): heard.append(r))
	shell.toggle_paused()
	await _physics(30)
	var steps2: int = batcher.evolution_step_total
	await _physics(30)
	var paused_steps: int = batcher.evolution_step_total - steps2
	var paused_running: bool = batcher.is_evolution_running()
	var paused_music: bool = music.is_music_playing()
	# Causality: music is wired to the evolution layer's signal (and the
	# batcher really said "stopped"); the Python side pins that MusicManager
	# never reads the pause flag, the lit count or terminal signals.
	var follows: bool = batcher.evolution_running.is_connected(music._on_evolution_running)

	_emit("pause", {"paused": bool(shell.paused), "steps": paused_steps, "running": paused_running,
		"music": paused_music, "music_follows_signal": follows, "heard": heard})
	shell.toggle_paused()
	await _physics(40)
	var resumed_music: bool = music.is_music_playing()

	# strike: R banks and leaves the plot attended; the world keeps evolving.
	var st: Dictionary = inst.action_measure(pos_a)
	await _physics(30)
	var steps3: int = batcher.evolution_step_total
	await _physics(60)
	var term = farm.grid.get_plot(pos_a).terminal
	_emit("strike", {"ok": bool(st.get("success", false)), "banked": term.banked_totals() if term else {},
		"term_attended": term != null and bool(term.is_bound), "attended": farm.terminal_pool.get_attended_count(),
		"dormant": batcher.is_attention_dormant(), "steps": batcher.evolution_step_total - steps3,
		"running": batcher.is_evolution_running(), "music": music.is_music_playing(), "resumed_music": resumed_music})

	# strike again: the plot is still attended, so R banks a second entry.
	var st2: Dictionary = inst.action_measure(pos_a)
	var term_again = farm.grid.get_plot(pos_a).terminal
	_emit("strike_again", {"ok": bool(st2.get("success", false)),
		"entries": term_again.strikes.size() if term_again else -1,
		"attended": farm.terminal_pool.get_attended_count()})

	# gather: Q pays the bank and releases the probe, rho untouched; nothing
	# attended afterwards, so the world is dormant.
	var wallet_before: Dictionary = _wallet()
	var banked_before: Dictionary = term_again.banked_totals() if term_again else {}
	var rho4: Dictionary = _rho()
	var q: Dictionary = inst.action_pop(pos_a)
	var rho_after: Dictionary = _rho()
	var wallet_after: Dictionary = _wallet()
	await _physics(30)
	var steps4: int = batcher.evolution_step_total
	await _physics(60)
	_emit("gather", {"ok": bool(q.get("success", false)), "noop": bool(q.get("noop", false)),
		"banked": banked_before, "paid": _gain(wallet_before, wallet_after),
		"rho_same": rho_after == rho4, "terminal": farm.grid.get_plot(pos_a).terminal != null,
		"attended": farm.terminal_pool.get_attended_count(), "dormant": batcher.is_attention_dormant(),
		"steps": batcher.evolution_step_total - steps4, "music": music.is_music_playing()})

	# empty bank: F attends plot B, Q at once: the probe is released, nothing is charged.
	inst.action_attend(home, pos_b)
	var wallet_b: Dictionary = _wallet()
	var rho5: Dictionary = _rho()
	var q2: Dictionary = inst.action_pop(pos_b)
	var rho5_after: Dictionary = _rho()
	_emit("empty_bank", {"ok": bool(q2.get("success", false)), "noop": bool(q2.get("noop", false)),
		"paid": _gain(wallet_b, _wallet()), "rho_same": rho5_after == rho5,
		"terminal": farm.grid.get_plot(pos_b).terminal != null,
		"attended": farm.terminal_pool.get_attended_count()})

	# save attended, with a bank, then load: still attended, bank kept.
	inst.action_attend(home, pos_b)
	inst.action_measure(pos_b)
	await _physics(30)
	var saved_a: bool = gsm.save_load.save_game(0)
	var loaded_a: bool = await gsm.save_load.load_and_apply(0)
	if not await _wait_farm(get_root().get_node("AppRoot")):
		printerr("ATTN load did not yield a farm")
		quit(1)
		return
	await _frames(20)
	var tb_a = farm.grid.get_plot(pos_b).terminal
	_emit("save_attended", {"saved": saved_a, "loaded": loaded_a,
		"attended": farm.terminal_pool.get_attended_count(),
		"dormant": farm.biome_evolution_batcher.is_attention_dormant(),
		"bank_kept": tb_a != null and tb_a.has_banked(), "attended_plot": tb_a != null and bool(tb_a.is_bound)})

	# save while dormant, then load: gather first so nothing is attended.
	inst = InstrumentLocator.resolve_quantum_instrument(get_root().get_node("AppRoot").get_player_shell())
	inst.action_pop(pos_b)
	await _physics(30)
	var rho6: Dictionary = _rho()
	var dormant_before: bool = farm.biome_evolution_batcher.is_attention_dormant()
	var saved: bool = gsm.save_load.save_game(0)
	var loaded: bool = await gsm.save_load.load_and_apply(0)
	if not await _wait_farm(get_root().get_node("AppRoot")):
		printerr("ATTN load did not yield a farm")
		quit(1)
		return
	await _frames(20)
	var b2 = farm.biome_evolution_batcher
	var steps7: int = b2.evolution_step_total
	await _physics(60)
	_emit("save", {"saved": saved, "loaded": loaded, "dormant_before": dormant_before,
		"dormant": b2.is_attention_dormant(), "attended": farm.terminal_pool.get_attended_count(),
		"steps": b2.evolution_step_total - steps7, "rho_same": _rho() == rho6,
		"rho_close": _max_diff(rho6, _rho()).values().all(func(d): return d >= 0.0 and d <= 1e-12),
		"music": music.is_music_playing()})

	# reap: every plot attended (the first season asks it), one struck; Reap pays
	# the bank and then lets every probe go, so nothing is attended afterwards.
	inst = InstrumentLocator.resolve_quantum_instrument(get_root().get_node("AppRoot").get_player_shell())
	for e in ["🍞", "👥", "🧺", "🍼"]:
		farm.economy.add_resource(e, 5000, "probe")
	var biomes_r: Dictionary = farm.grid.get_all_biomes()
	for bname in biomes_r:
		for gp in farm.grid.get_plot_positions_for_biome(str(bname)):
			inst.action_attend(str(bname), gp)
	var struck_pos: Vector2i = farm.grid.get_plot_positions_for_biome(home)[0]
	inst.action_measure(struck_pos)
	var attended_before_reap: int = farm.terminal_pool.get_attended_count()
	var banked_total := 0
	for t in farm.terminal_pool.get_bound_terminals():
		for n in t.banked_totals().values():
			banked_total += int(n)
	var wallet_r: Dictionary = _wallet()
	var rp: Dictionary = inst.action_reap()
	await _physics(30)
	var gain_r: Dictionary = _gain(wallet_r, _wallet())
	var steps8: int = farm.biome_evolution_batcher.evolution_step_total
	await _physics(60)
	var any_plot_bound := false
	for bname in biomes_r:
		for gp in farm.grid.get_plot_positions_for_biome(str(bname)):
			var pl = farm.grid.get_plot(gp)
			if pl != null and pl.terminal != null:
				any_plot_bound = true
	_emit("reap", {"ok": bool(rp.get("success", false)), "error": str(rp.get("error", "")),
		"attended_before": attended_before_reap, "banked_before": banked_total,
		"attended": farm.terminal_pool.get_attended_count(), "plot_bound": any_plot_bound,
		"dormant": farm.biome_evolution_batcher.is_attention_dormant(),
		"steps": farm.biome_evolution_batcher.evolution_step_total - steps8, "gain_keys": gain_r.keys().size()})
	quit(0)


func _wait_farm(app_root) -> bool:
	for _i in range(3000):
		var gr = app_root.game_root if "game_root" in app_root else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null and is_instance_valid(gr.farm):
			farm = gr.farm
			return true
		await process_frame
	return false


## Every biome's ρ as exact doubles (re, im per element): == is bit-identical.
func _rho() -> Dictionary:
	var out := {}
	var biomes: Dictionary = farm.grid.get_all_biomes()
	for name in biomes:
		var qc = biomes[name].quantum_computer
		if qc == null or qc.density_matrix == null:
			continue
		var m = qc.density_matrix
		var flat := PackedFloat64Array()
		for i in range(m.n):
			for j in range(m.n):
				var c = m.get_element(i, j)
				flat.append(c.re)
				flat.append(c.im)
		out[str(name)] = flat
	return out


func _max_diff(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {}
	for k in a:
		var x: PackedFloat64Array = a[k]
		var y: PackedFloat64Array = b.get(k, PackedFloat64Array())
		var m := 0.0
		if x.size() != y.size():
			m = -1.0
		else:
			for i in range(x.size()):
				m = maxf(m, absf(x[i] - y[i]))
		out[k] = m
	return out


func _wallet() -> Dictionary:
	# Every resource the wallet knows, not a fixed list: which emoji a plot
	# banks depends on the field (e.g. 🦌 in the Starter Forest).
	var out := {}
	var emojis: Array = ["🌱", "🌿", "🍂", "💀", "🍄", "🌾", "🐺", "🐇", "🍞", "👥", "🧺"]
	if farm.economy.has_method("get_all_resources"):
		for e in farm.economy.get_all_resources().keys():
			if not emojis.has(e):
				emojis.append(e)
	for e in emojis:
		out[e] = int(farm.economy.get_resource(e)) if farm.economy.has_method("get_resource") else 0
	return out


func _gain(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {}
	for e in b:
		var d := int(b[e]) - int(a.get(e, 0))
		if d != 0:
			out[e] = d
	return out


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _physics(n: int) -> void:
	for _i in range(n):
		await physics_frame
