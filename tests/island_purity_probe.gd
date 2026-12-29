extends SceneTree

## island_purity_probe.gd — what the player can make Tr(ρ²) of the faction state read.
##
## `island_stops_asking` asks for 0.55 (soul_purity_gte, read from Farm.faction_density).
## This probe loads a story-shelf snapshot (or a campaign fixture), then tries the game's
## own verbs and prints the reading after each. It changes no number; it asserts nothing.
## The findings are written in docs/history/2026-12-28-island-stops-asking-reach.md.
##
##   godot --headless --script tests/island_purity_probe.gd -- snapshot <save.tres>
##   godot --headless --script tests/island_purity_probe.gd -- fixture <beat_id>
##
## ROW lines are {route, step, t_s, purity, offdiag2, known, note}. t_s is the session
## clock. offdiag2 is the part of the purity that comes from off-diagonal entries (the
## only part the 300 s decay can move). Set SW_PROBE_USER_DIR_PREFIX to isolate user://.

const BEAT := "island_stops_asking"
const HOLD_CHUNKS := 2
const CHUNK_S := 10.0      # sim seconds
const RIPE_CAP_S := 300.0  # sim seconds
const RELEARN_ROUNDS := 14

var gsm
var app_root
var farm
var inst


func _init() -> void:
	_run.call_deferred()


func _offdiag2() -> float:
	var s: Dictionary = farm.faction_density.serialize()
	var n: int = s.names.size()
	var sum := 0.0
	for i in range(n):
		for j in range(n):
			if i == j:
				continue
			var k := 2 * (i * n + j)
			sum += float(s.data[k]) * float(s.data[k]) + float(s.data[k + 1]) * float(s.data[k + 1])
	return sum


func _row(route: String, step: String, note: String = "") -> void:
	print("ROW %s" % JSON.stringify({"route": route, "step": step,
		# null (dark) on a tree with no session clock.
		"t_s": snappedf(float(farm.session_clock_s), 0.1) if "session_clock_s" in farm else null,
		"purity": snappedf(float(farm.faction_density.get_purity()), 0.0001),
		"offdiag2": _offdiag2(), "known": farm.get_known_icons().size(), "note": note}))


## The paid skip. Naming a biome steps only that one through the same engine call, so a
## ripening wait does not pay for every other place.
func _skip(sim_s: float, only: String = "") -> void:
	var steps := int(round(sim_s / PhysicsConfig.PHRAME_SIM_DT))
	if only == "":
		farm.time_skip_phrames(steps, PhysicsConfig.PHRAME_DT)
	else:
		farm.biome_evolution_batcher.run_time_skip_cycles(steps, PhysicsConfig.PHRAME_DT, [only])


func _registers() -> Array:
	var out: Array = []
	for biome_name in farm.grid.get_biome_names():
		var biome = farm.grid.get_biome(biome_name)
		var qc = biome.quantum_computer if biome else null
		if qc == null or qc.register_map == null:
			continue
		for q in range(qc.register_map.num_qubits):
			var pair: Dictionary = qc.get_emoji_pair_for_qubit(q)
			var north := str(pair.get("north", ""))
			var south := str(pair.get("south", ""))
			if north != "" and south != "":
				out.append({"biome": biome_name, "qid": q, "north": north, "south": south})
	return out


func _knows(north: String, south: String) -> bool:
	for k in farm.get_known_icons():
		if str(k.get("north", "")) == north and str(k.get("south", "")) == south:
			return true
	return false


## A word the player may hold: its north is in no other known pair (Farm.discover_icon).
func _joinable(reg: Dictionary) -> bool:
	for k in farm.get_known_icons():
		if str(k.get("north", "")) == reg.north and str(k.get("south", "")) == reg.south:
			continue
		if str(k.get("north", "")) == reg.north or str(k.get("south", "")) == reg.north:
			return false
	return true


func _grid_pos(reg: Dictionary) -> Vector2i:
	for y in range(farm.grid.grid_height):
		var pos := Vector2i(int(reg.qid), y)
		var plot = farm.grid.get_plot(pos)
		if plot != null and str(farm.grid.get_biome_for_plot(pos).get_biome_type()) == str(reg.biome):
			return pos
	return Vector2i(-1, -1)


## Track the register, let it ripen on the world clock, incorporate: the Icon hat's F, R.
func _ripen_and_incorporate(reg: Dictionary) -> Dictionary:
	var qc = farm.grid.get_biome(reg.biome).quantum_computer
	if not qc.berry_register.is_tracked(reg.qid):
		qc.berry_register.start_tracking(reg.qid)
	var waited := 0.0
	while not qc.berry_register.is_ripe(reg.qid) and waited < RIPE_CAP_S:
		_skip(10.0, str(reg.biome))
		waited += 10.0
	if not qc.berry_register.is_ripe(reg.qid):
		return {"ok": false, "why": "not ripe after %d s" % int(waited)}
	inst.select_biome(reg.biome)
	var res: Dictionary = inst.action_incorporate(reg.qid)
	return {"ok": bool(res.get("success", false)), "why": "ripened in %d s %s" % [int(waited),
		str(res.get("message", ""))]}


## Where the beat stands: fired (opened), its quest's status and score, and done. Frames let
## the quest manager score it as it does in play.
func _beat() -> String:
	var qm = InstrumentLocator.resolve_quest_manager(farm, farm)
	if qm == null:
		return "beat DARK"
	for _f in range(10):
		await process_frame
	var status := "no quest"
	var score = null
	for q in qm.active_quests.values():
		if str(q.get("source_flag", "")) == BEAT:
			status = str(q.get("status", ""))
			score = snappedf(float(q.get("predicate_score", 0.0)), 0.001)
	return "beat fired=%s done=%s quest=%s score=%s" % [str(farm.story_flags_fired.has(BEAT)),
		str(qm.has_completed_flag(BEAT)), status, str(score)]


## Forget then learn again, without the ripening: the Atlas Q verb and the pump of learning.
func _relearn(north: String, south: String) -> void:
	farm.discorporate_icon(north, south)
	farm.discover_icon(north, south)


func _boot() -> void:
	app_root = load("res://scenes/AppRoot.gd").new()
	app_root.name = "AppRoot"
	get_root().add_child(app_root)
	if gsm.pending_boot:
		gsm.pending_boot.requested = true
		gsm.pending_boot.slot = -1
		gsm.pending_boot.scenario_id = "demos_normal"
	for _i in range(3000):
		var gr = app_root.game_root if "game_root" in app_root else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null:
			break
		await process_frame


func _settle() -> void:
	for _i in range(3000):
		if gsm.active_farm != null and is_instance_valid(gsm.active_farm) and gsm.active_farm.is_boot_finalized():
			break
		await process_frame
	for _f in range(10):
		await process_frame
	farm = gsm.active_farm
	inst = farm.instrument


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("ISLAND_PURITY_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0]
	for _f in range(5):
		await process_frame
	gsm = get_root().get_node("GameStateManager")
	await _boot()
	await _settle()
	if mode == "snapshot":
		if not await gsm.save_load.load_and_apply_path(args[1]):
			printerr("ISLAND_PURITY_PROBE snapshot did not load")
			quit(1)
			return
		await _settle()
	else:
		var fixture = load("res://Core/Campaign/CampaignFixture.gd")
		var qm = farm.get_node_or_null("/root/QuestManager")
		if qm == null:
			qm = InstrumentLocator.resolve_quest_manager(farm, farm)
		var rep: Dictionary = fixture.start_at_beat(farm, qm, args[1])
		print("FIXTURE %s" % JSON.stringify({"ok": rep.ok, "learned": rep.icons_learned, "notes": rep.notes}))

	print("WORDS %s" % JSON.stringify(farm.get_known_icons()))
	print("REGISTERS %s" % JSON.stringify(_registers()))
	_row("start", "as loaded", "incorporated=%d; %s" % [farm.get_incorporated_icons().size(), await _beat()])

	# 1. Attend every register, then hold the world.
	var attended := 0
	for reg in _registers():
		var pos := _grid_pos(reg)
		if pos.x >= 0 and bool(inst.action_attend(reg.biome, pos).get("success", false)):
			attended += 1
	_row("attend_hold", "attended", "%d plots attended" % attended)
	for i in range(HOLD_CHUNKS):
		_skip(CHUNK_S)
		_row("attend_hold", "held %d" % (i + 1))

	# 2. Strike (measure then pop) what is held, then hold again.
	var struck := 0
	for reg in _registers():
		var pos := _grid_pos(reg)
		if pos.x >= 0 and bool(inst.action_measure(pos).get("success", false)):
			inst.action_pop(pos)
			struck += 1
	_row("strike_hold", "struck", "%d plots struck" % struck)
	_skip(CHUNK_S)
	_row("strike_hold", "held")

	# 3. Pause, then the past: neither runs the world.
	var shell = InstrumentLocator.resolve_player_shell(farm)
	if shell == null or not shell.has_method("toggle_paused"):
		_row("pause", "DARK", "no player shell found")
	else:
		shell.toggle_paused()
		for _f in range(120):
			await physics_frame
		_row("pause", "120 physics frames held")
		shell.toggle_paused()
	if not farm.has_method("transport_back"):
		_row("past", "DARK", "this tree has no past to enter")
	else:
		farm.transport_back()
		for _f in range(120):
			await physics_frame
		_row("past", "120 physics frames in the past")
		farm.transport_forward()
		for _f in range(240):
			await physics_frame
		_row("past", "back toward now", "is_past=%s" % str(farm.is_past()))

	# 4. Incorporate every new word on a register, by ripening it.
	var tried := {}
	for reg in _registers():
		var key: String = reg.north + reg.south
		if tried.has(key) or _knows(reg.north, reg.south) or not _joinable(reg):
			continue
		tried[key] = true
		var res := _ripen_and_incorporate(reg)
		_row("incorporate", "%s%s in %s" % [reg.north, reg.south, reg.biome], str(res.why))

	# 5. Forget one word and incorporate it again, by real ripening. The word is the one
	# on a register whose relearning raises the reading most.
	var best: Dictionary = {}
	var best_p := -1.0
	var held_state: Dictionary = farm.faction_density.serialize()
	for reg in _registers():
		if not _joinable(reg):
			continue
		farm.faction_density.deserialize(held_state)
		var had := _knows(reg.north, reg.south)
		if not had:
			farm.discover_icon(reg.north, reg.south)
		for _i in range(30):
			_relearn(reg.north, reg.south)
		var p := float(farm.faction_density.get_purity())
		if not had:
			farm.discorporate_icon(reg.north, reg.south)
		print("LIMIT %s" % JSON.stringify({"word": reg.north + reg.south, "biome": reg.biome,
			"purity_after_30_relearns": snappedf(p, 0.0001)}))
		if p > best_p:
			best_p = p
			best = reg
	farm.faction_density.deserialize(held_state)
	if not best.is_empty():
		for i in range(RELEARN_ROUNDS):
			if _knows(best.north, best.south):
				gsm.player_progress.discorporate_icon(best.north, best.south)   # Atlas Q
			var res := _ripen_and_incorporate(best)                            # Icon F, R
			_row("forget_relearn", "%d %s%s" % [i + 1, best.north, best.south],
				"%s; %s" % [str(res.why), await _beat()])

		# 6. The same loop further, without waiting to ripen: where it levels off.
		for i in range(1, 31):
			_relearn(best.north, best.south)
			if i % 5 == 0:
				_row("relearn_limit", "%d more %s%s" % [i, best.north, best.south])

		# 7. Then hold: whether the 300 s decay takes any of it back.
		for i in range(HOLD_CHUNKS):
			_skip(CHUNK_S)
			_row("after_limit_hold", "held %d" % (i + 1))
	# Last, because it takes a register away: cull a neighbour of the root (one Cull).
	var root: String = farm.world_tree.root_name() if "world_tree" in farm else "TheDemos"   # a tree with no world tree (main)
	var culled := 0
	var refusal := ""
	for reg in _registers():
		if reg.biome == root:
			continue
		var pos := _grid_pos(reg)
		if pos.x < 0:
			continue
		if not inst.has_method("action_cull"):
			refusal = "DARK: this tree's instrument has no action_cull"
			break
		var cut: Dictionary = inst.action_cull(reg.biome, pos)
		if bool(cut.get("success", false)):
			culled += 1
			break
		refusal = str(cut.get("message", cut.get("error", "")))
	_row("cull", "culled %d" % culled, "" if culled > 0 else "last refusal: %s" % refusal)
	_skip(CHUNK_S)
	_row("cull", "held")
	quit(0)
