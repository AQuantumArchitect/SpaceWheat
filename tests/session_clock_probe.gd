extends "res://tests/smoke_test_base.gd"

## session_clock_probe.gd — one session clock, saved (stage 3, step 2).
##
## Boots the real game headless (AppRoot, demos_normal) and checks Farm.session_clock_s:
## it starts at 0, moves by one stride-one phrame per physics tick the world runs, holds while
## paused, dormant or outside RUNNING, moves by the phrames of a skip or the cycles of a reap,
## never once per biome, and comes back exact from a save.
##
##   godot --headless --script tests/session_clock_probe.gd
##
## tests/test_session_clock.py runs it.

const SAVE_PATH := "user://saves/session_clock_probe.tres"
const TICKS := 20

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
var farm
var gsm
var shell
var step: float = PhysicsConfig.sim_dt(PhysicsConfig.PHRAME_DT)


func _init() -> void:
	call_deferred("_run")


## The clock across exactly `ticks` physics ticks. physics_frame is emitted before the
## nodes' _physics_process, so both reads sit on the same side of a tick.
func _moved_over(ticks: int) -> float:
	await physics_frame
	var before: float = farm.session_clock_s
	for _i in range(ticks):
		await physics_frame
	return farm.session_clock_s - before


func _skip(phrames: int) -> float:
	var before: float = farm.session_clock_s
	farm.time_skip_phrames(phrames)
	return farm.session_clock_s - before


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix == "" or not user_dir.begins_with(prefix):
		printerr("SESSION_CLOCK_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var app_root = load("res://scenes/AppRoot.gd").new()
	app_root.name = "AppRoot"
	root.add_child(app_root)
	gsm = root.get_node("GameStateManager")
	gsm.pending_boot.requested = true
	gsm.pending_boot.slot = -1
	gsm.pending_boot.scenario_id = "demos_normal"
	for _i in range(3000):
		var gr = app_root.game_root
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null:
			break
		await process_frame
	if not app_root.game_root or not app_root.game_root._started:
		printerr("SESSION_CLOCK_PROBE boot did not yield a farm")
		quit(1)
		return
	farm = app_root.game_root.farm
	shell = app_root.get_player_shell()
	for _f in range(10):
		await process_frame

	_check(farm.session_clock_s == 0.0, "a new farm is at 0", str(farm.session_clock_s))
	_check(step > 0.0 and is_equal_approx(step, PhysicsConfig.PHRAME_SIM_DT), "one tick is one stride-one phrame")

	# Nothing attended: dormant.
	_check(farm.biome_evolution_batcher.is_attention_dormant(), "a fresh world is dormant")
	var moved: float = await _moved_over(TICKS)
	_check(moved == 0.0, "a dormant world does not move the clock", str(moved))
	# A skip is not gated by attention: it runs the batcher, and the clock follows the batcher.
	var dormant_before: float = farm.session_clock_s
	var ran: Dictionary = farm.time_skip_phrames(5)
	_check(int(ran.get("evolved_steps", 0)) > 0 and is_equal_approx(farm.session_clock_s - dormant_before, 5 * step),
		"a skip that runs a dormant world is counted", str(ran))
	farm.session_clock_s = 0.0

	# One graph (the root), one plot attended.
	var inst = farm.instrument
	var root_name: String = farm.world_tree.root_name()
	_check(farm.biome_evolution_batcher.biomes.size() == 1, "the first measure has one biome",
		str(farm.biome_evolution_batcher.biomes.size()))
	var att: Dictionary = inst.action_attend(root_name, Vector2i(0, int(farm.get_biome_row(root_name))))
	_check(bool(att.get("success", false)), "a plot is attended", str(att))
	var emitted: Array = []
	farm.session_clock_advanced.connect(func(c): emitted.append(c))
	moved = await _moved_over(TICKS)
	_check(is_equal_approx(moved, TICKS * step), "N ticks move it N phrames", "%.6f" % moved)
	_check(emitted.size() >= TICKS and emitted.back() == farm.session_clock_s,
		"every advance is emitted with the clock", str(emitted.size()))

	# A strike leaves one mark: when, what, and the graph and register it struck.
	var history: FieldHistory = farm.time_history
	_check(history.marks.is_empty(), "no strike yet")
	farm.economy.add_resource("👥", 10, "probe")
	shell._set_global_paused(true)
	var at: float = farm.session_clock_s
	var struck: Dictionary = inst.action_measure(Vector2i(0, int(farm.get_biome_row(root_name))))
	_check(bool(struck.get("success", false)) and history.marks.size() == 1, "one strike, one mark",
		"%s %s" % [str(struck), str(history.marks)])
	if history.marks.size() == 1:
		var mark: Dictionary = history.marks[0]
		_check(mark.t == at and at > 0.0 and mark.graph == root_name and mark.reg == 0
			and mark.label == struck.get("outcome"), "the mark says when, where and what", str(mark))
	shell._set_global_paused(false)

	# Paused.
	shell._set_global_paused(true)
	moved = await _moved_over(TICKS)
	_check(moved == 0.0, "a paused world does not move the clock", str(moved))

	# A skip of N is N ticks (the live ticks are paused away).
	moved = _skip(TICKS)
	_check(is_equal_approx(moved, TICKS * step), "a skip of N moves it as N ticks do", "%.6f" % moved)

	# Outside RUNNING.
	shell._set_global_paused(false)
	var phase: int = gsm.phase
	gsm.phase = gsm.SessionPhase.IDLE
	moved = await _moved_over(TICKS)
	_check(moved == 0.0, "outside RUNNING the clock holds", str(moved))
	gsm.phase = phase
	moved = await _moved_over(TICKS)
	_check(is_equal_approx(moved, TICKS * step), "back in RUNNING it moves again", "%.6f" % moved)
	shell._set_global_paused(true)

	# Four graphs: the clock does not count biomes.
	for e in ["📜", "🧺", "👥", "🍞", "🌱", "💰", "🌾", "🐇", "🦅", "⚙", "🔥", "💧"]:
		farm.economy.add_resource(e, 500, "probe")
	preload("res://tests/chart_opening.gd").charge(farm)
	var qm = shell.quest_manager
	var door: Dictionary = {}
	for f in qm.get_all_story_flags():
		if str(f.get("id", "")) == "woodlot_door":
			door = f
	var log_before: int = farm.story_log.size()
	qm._fire_story_flag(door, farm)
	var entry: Dictionary = farm.story_log[log_before] if farm.story_log.size() > log_before else {}
	_check(str(entry.get("id", "")) == "woodlot_door" and entry.get("clock_s") == farm.session_clock_s
		and farm.session_clock_s > 0.0 and not entry.has("fired_at"),
		"a story entry carries the session clock", str(entry))
	var chart: Dictionary = farm.chart(farm.world_tree.node_for_biome("Woodlot"))
	_check(bool(chart.get("success", false)), "the fourth place charts", str(chart))
	for _f in range(5):
		await process_frame
	_check(farm.biome_evolution_batcher.biomes.size() == 4, "the second measure has four biomes",
		str(farm.biome_evolution_batcher.biomes.size()))
	moved = _skip(TICKS)
	_check(is_equal_approx(moved, TICKS * step), "a skip over four biomes moves it the same", "%.6f" % moved)
	shell._set_global_paused(false)
	moved = await _moved_over(TICKS)
	_check(is_equal_approx(moved, TICKS * step), "ticks over four biomes move it the same", "%.6f" % moved)
	shell._set_global_paused(true)
	var hundred := _skip(100)
	var twice := _skip(50) + _skip(50)
	_check(is_equal_approx(hundred, twice) and is_equal_approx(hundred, 100 * step),
		"one skip of 100 is two of 50", "%.6f %.6f" % [hundred, twice])

	# A skip that evolves nothing.
	for b in farm.biome_evolution_batcher.biomes:
		b.evolution_paused = true
	var before: float = farm.session_clock_s
	var none: Dictionary = farm.time_skip_phrames(TICKS)
	_check(int(none.get("evolved_steps", -1)) == 0 and farm.session_clock_s == before,
		"a skip with no eligible biome leaves it", str(none))
	for b in farm.biome_evolution_batcher.biomes:
		b.evolution_paused = false

	# Ace Fast-Fwd: paid, then refused on an empty wallet. Both with the world
	# running: on a paused world the same key is the free Play.
	var input = shell.current_farm_ui.instrument_input
	var ace: String = ToolConfig.hat_for_action("play_forward")
	var forward_key: String = ToolConfig.verb_key(ace, "play_forward")
	input._select_frame_hat(ace)
	root.get_node("ActiveBiomeManager").set_active_biome("StarterForest")
	await process_frame
	shell._set_global_paused(false)
	farm.economy.set_resource("🍞", 1, "probe")
	before = farm.session_clock_s
	input.invoke_action(forward_key)
	_check(farm.session_clock_s > before and farm.economy.get_resource("🍞") == 0,
		"a paid Fast-Fwd moves it", "%.6f" % (farm.session_clock_s - before))
	shell.hint_ledger.clear()
	before = farm.session_clock_s
	input.invoke_action(forward_key)
	var said := str(shell.hint_ledger.map(func(e): return str(e.text)))
	_check("needs 1🍞 (have 0)" in said and not "odds spin" in said,
		"a Fast-Fwd with no bread is refused", said)
	_check(farm.session_clock_s == before, "a refused Fast-Fwd leaves it", "%.6f" % (farm.session_clock_s - before))
	shell._set_global_paused(true)

	# A reap runs its cycles on the clock.
	farm.set_reap_count(1)
	var cycles := int(BalanceService.get_tuning_value(farm, "reap_evolution_cycles"))
	before = farm.session_clock_s
	var reap: Dictionary = inst.action_reap()
	_check(bool(reap.get("success", false)) and cycles > 0
		and is_equal_approx(farm.session_clock_s - before, cycles * PhysicsConfig.PHRAME_SIM_DT),
		"a reap moves it by its cycles", "%.6f %s" % [farm.session_clock_s - before, str(reap.get("message", ""))])

	# 10 000 phrames of mixed ticks and skips: never down, never wrapped.
	var start: float = farm.session_clock_s
	var want: float = start
	var last: float = start
	var down := 0
	var phrames := 0
	var ticked := 0
	var i := 0
	while phrames + ticked < 10000:
		var n: int = mini(1 + (i % 29), 10000 - phrames - ticked)
		farm.time_skip_phrames(n)
		phrames += n
		if farm.session_clock_s < last:
			down += 1
		last = farm.session_clock_s
		if i % 100 == 0 and phrames + ticked < 10000:
			farm.advance_session_clock(step)  # a tick's worth, through the one writer
			ticked += 1
			last = farm.session_clock_s
		i += 1
	want += (phrames + ticked) * step
	_check(down == 0, "the clock never goes down", str(down))
	_check(is_equal_approx(farm.session_clock_s, want) and farm.session_clock_s > 200.0,
		"10 000 phrames are all counted", "%.6f want %.6f" % [farm.session_clock_s, want])
	before = farm.session_clock_s
	farm.advance_session_clock(-1.0)
	farm.advance_session_clock(0.0)
	farm.advance_session_clock(NAN)
	farm.advance_session_clock(INF)
	_check(farm.session_clock_s == before, "nothing but a positive finite time moves it")

	await _check_save(before)
	_finish("Session clock probe")


func _check_save(clock: float) -> void:
	var serializer := GameStateSerializer.new()
	var state = gsm.capture_state_from_game()
	var id: String = farm.run_id
	_check(id != "" and state.run_id == id and state.session_clock_s == clock, "a capture stamps the run id",
		"%s %.6f" % [id, state.session_clock_s])
	_check(gsm.capture_state_from_game().run_id == id, "the run id is stamped once")
	SaveStore.ensure_save_dir()
	_check(SaveStore.save_state_to_path(state, SAVE_PATH) == OK, "the capture saves")
	var head := FileAccess.get_file_as_string(SAVE_PATH).split("[resource]\n")[1].split("\n")
	var first_keys: Array = []
	for line in head.slice(0, 8):
		first_keys.append(str(line).get_slice(" = ", 0))
	_check("session_clock_s" in first_keys and "run_id" in first_keys and not "game_time" in first_keys,
		"clock and run id sit in the header", str(first_keys))
	_check(SaveStore.save_state(state, 0) == OK and SaveStore.get_save_info(0).get("clock_s") == clock,
		"the slot's info carries the clock", str(SaveStore.get_save_info(0).get("clock_s")))

	await _apply(serializer, SaveStore.load_state_by_path(SAVE_PATH))
	_check(farm.session_clock_s == clock and farm.run_id == id, "save then load is exact",
		"%.9f %.9f %s" % [farm.session_clock_s, clock, farm.run_id])

	await _apply(serializer, SaveStore.load_state_by_path("res://tests/fixtures/v12_tree_c.tres"))
	_check(farm.session_clock_s == 123.46 and farm.run_id == "fixture_run", "the version 12 fixture loads",
		"%.9f %s" % [farm.session_clock_s, farm.run_id])

	await _apply(serializer, SaveStore.load_state_by_path("res://tests/fixtures/v11_legacy_measured.tres"))
	_check(farm.session_clock_s == 0.0 and farm.run_id == "", "a version 11 save loads at 0 with no run id",
		"%.6f '%s'" % [farm.session_clock_s, farm.run_id])
	var again = gsm.capture_state_from_game()
	_check(again.run_id != "" and again.run_id != id and farm.run_id == again.run_id,
		"its next capture stamps a run id", again.run_id)


func _apply(serializer: GameStateSerializer, state) -> void:
	_check(state != null, "the save loads")
	if state == null:
		return
	farm.session_clock_s = 77.0
	farm.run_id = "stale"
	var old: FieldHistory = farm.time_history
	old.add_strike(77.0, "x", "stale", 0)
	await serializer.apply_state_to_farm(state, farm)
	_check(farm.time_history != old and farm.time_history.marks.is_empty()
		and not farm.time_history.is_past(), "a load starts an empty record")
