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
##   godot --headless --script tests/island_purity_probe.gd -- words <save.tres|beat_id>
##   godot --headless --script tests/island_purity_probe.gd -- reach <save.tres|beat_id>
##
## `words` measures the routes that are about WHICH words are learned: one faction's words
## (the offer's hint), any words picked greedily, the words story deals teach, and one
## faction's words pumped without the new-north rule. It learns through Farm.discover_icon
## without ripening anything or asking where the word can be found, so it is more than a
## player could collect. It takes some fifteen minutes.
##
## `reach` asks the narrower question for the unowned words: which of them the places and
## their insides can offer, and what they read.
##
## ROW lines are {route, step, t_s, purity, offdiag2, known, note}. t_s is the session
## clock. offdiag2 is the part of the purity that comes from off-diagonal entries (the
## only part the 300 s decay can move). Set SW_PROBE_USER_DIR_PREFIX to isolate user://.

const BEAT := "island_stops_asking"
const HOLD_CHUNKS := 2
const CHUNK_S := 10.0      # sim seconds
const RIPE_CAP_S := 300.0  # sim seconds
const RELEARN_ROUNDS := 14
const EXHAUSTIVE_WORDS := 8   # above this a faction's words are searched greedily
const GREEDY_STEPS := 30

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


## The reading after learning `pair` from the held (state, signature), or -1.0 if the
## game refuses it. Leaves the farm holding the result when it was accepted.
func _learn_from(state: Dictionary, known: Array, pair: Array) -> float:
	farm.faction_density.deserialize(state)
	farm.known_icons = known.duplicate(true)
	if not farm.discover_icon(pair[0], pair[1]):
		return -1.0
	return float(farm.faction_density.get_purity())


## Every orientation a register could hold the word in: the reverse too, when it is not a
## word of its own.
func _orientations(lex, rec: Dictionary) -> Array:
	var n := str(rec.get("pole_0", ""))
	var s := str(rec.get("pole_1", ""))
	if n == "" or s == "" or n == s:
		return []
	var out: Array = [[n, s]]
	if not lex.has_inverse_word(n, s):
		out.append([s, n])
	return out


## Highest reading over every set of one faction's words the signature rule allows, one
## order per set, learned from `state` with an empty signature (the most permissive one).
func _best_of(words: Array, state: Dictionary, known: Array, seen: Dictionary, chosen: Array, best: Dictionary) -> void:
	for pair in words:
		var key: Array = chosen.duplicate()
		key.append(pair[0] + pair[1])
		key.sort()
		var k := "|".join(key)
		if seen.has(k):
			continue
		var p := _learn_from(state, known, pair)
		if p < 0.0:
			continue
		seen[k] = true
		if p > float(best.p):
			best.p = p
			best.words = key
		_best_of(words, farm.faction_density.serialize(), farm.known_icons.duplicate(true), seen, key, best)


## Take the candidate that leaves the reading highest, again and again, from `state` and
## the signature `sig` (empty unless given), past any dip. Reports the highest reading met and the words held there.
## A search, not a proof: a better order or set may exist.
func _greedy(cands: Array, state: Dictionary, route: String, start: String, sig: Array = []) -> Dictionary:
	var known: Array = sig.duplicate(true)
	var picked: Array = []
	var best := {"p": 0.0, "words": []}
	while picked.size() < GREEDY_STEPS:
		var top := -1.0
		var pick: Array = []
		for pair in cands:
			var p := _learn_from(state, known, pair)
			if p > top:
				top = p
				pick = pair
		if pick.is_empty():
			break
		_learn_from(state, known, pick)
		state = farm.faction_density.serialize()
		known = farm.known_icons.duplicate(true)
		picked.append(pick[0] + pick[1])
		_row(route, "%d %s%s" % [picked.size(), pick[0], pick[1]], "from %s" % start)
		if top > float(best.p):
			best = {"p": snappedf(top, 0.0001), "words": picked.duplicate()}
	return best


func _deal_words() -> Array:
	var out: Array = []
	var stack: Array = [JSON.parse_string(FileAccess.get_file_as_string("res://Core/Quests/data/story_flags.json"))]
	while not stack.is_empty():
		var node = stack.pop_front()
		if node is Dictionary:
			if str(node.get("reward_north", "")) != "":
				out.append([str(node.reward_north), str(node.get("reward_south", ""))])
			stack = node.values() + stack
		elif node is Array:
			stack = node + stack
	return out


func _words_routes() -> void:
	var lex = farm._ensure_icon_atlas()
	var held: Dictionary = farm.faction_density.serialize()
	var held_known: Array = farm.known_icons.duplicate(true)

	# A. The words story deals teach, in the campaign's order, on the signature as held.
	for start in ["as held", "uniform, no words"]:
		farm.faction_density.deserialize(held if start == "as held" else {})
		farm.known_icons = held_known.duplicate(true) if start == "as held" else []
		_row("deal_words", start)
		for pair in _deal_words():
			var took: bool = farm.discover_icon(pair[0], pair[1])
			_row("deal_words", "%s%s" % [pair[0], pair[1]], "%s; from %s" % [
				"learned" if took else "refused (known, or its north is taken)", start])

	# B. One faction's words, all of them, under the rule; and C. the same words pumped
	# without the rule, which no verb can do.
	var names: Array = farm.faction_density.get_faction_names()
	var overall := {"p": 0.0, "faction": "", "words": [], "start": ""}
	var free := {"p": 0.0, "faction": ""}
	var most_words := 0
	for fname in names:
		var records: Array = lex.get_icons_for_faction(str(fname))
		if records.is_empty():
			continue
		most_words = maxi(most_words, records.size())
		var words: Array = []
		for rec in records:
			words.append_array(_orientations(lex, rec))
		var best := {"p": 0.0, "words": []}
		var exhaustive: bool = records.size() <= EXHAUSTIVE_WORDS
		for start in ["as held", "uniform"]:
			var state: Dictionary = held if start == "as held" else {}
			var before := float(best.p)
			if exhaustive:
				_best_of(words, state, [], {}, [], best)
			else:
				var found := _greedy(words, state, "faction_greedy", "%s, %s" % [fname, start])
				if float(found.p) > before:
					best = found
			if float(best.p) > before and float(best.p) > float(overall.p):
				overall = {"p": best.p, "faction": fname, "words": best.words, "start": start}
		farm.faction_density.deserialize({})
		var trail: Array = []
		for rec in records:
			farm._pump_for_icon(str(rec.pole_0), str(rec.pole_1))
			trail.append(snappedf(float(farm.faction_density.get_purity()), 0.001))
		if float(trail.back()) > float(free.p):
			free = {"p": trail.back(), "faction": fname}
		print("FACTION %s" % JSON.stringify({"faction": fname, "words": records.size(), "exhaustive": exhaustive,
			"best_under_rule": snappedf(float(best.p), 0.0001), "set": best.words,
			"pumped_without_rule": trail}))
	# The owner's +0.1 alone, without the +0.02 every learn also pays the factions that
	# share an emoji. No verb does this either.
	farm.faction_density.deserialize({})
	var owner_only: Array = []
	for _k in range(most_words):
		farm.faction_density.pump(str(names[0]), HamiltonianConfig.ICON_PUMP_OWNER_RATE)
		owner_only.append(snappedf(float(farm.faction_density.get_purity()), 0.001))
	print("OWNER_PUMP_ONLY %s" % JSON.stringify(owner_only))
	print("ONE_FACTION %s" % JSON.stringify({"best_under_rule": overall, "without_rule": free,
		"most_words_owned": most_words}))

	# D. Any words at all.
	var all: Array = []
	for rec in lex.get_all():
		all.append_array(_orientations(lex, rec))
	for start in ["as held", "uniform"]:
		var found := _greedy(all, held if start == "as held" else {}, "any_words_greedy", start)
		print("GREEDY %s" % JSON.stringify({"start": start, "purity": found.p, "words": found.words}))


## E. Unowned words the places can offer. Every authored place is built and every inside
## to the depth cap is materialized from the registers above it (nothing is charted, paid
## for or ripened). The greedy takes the orphaned_icons words found: first as if every
## inside were open, then after learning the seed words that open the insides of the ones
## it chose.
func _reach_route() -> void:
	var held: Dictionary = farm.faction_density.serialize()
	var held_known: Array = farm.known_icons.duplicate(true)
	var lex = farm._ensure_icon_atlas()
	var maker = load("res://Core/Environment/ProceduralIconBiome.gd")
	var unowned := {}
	for rec in lex.get_icons_for_faction("orphaned_icons"):
		for o in _orientations(lex, rec):
			unowned[o[0] + o[1]] = true
	for id in farm.world_tree.nodes.keys():
		if bool(farm.world_tree.nodes[id].get("authored", false)):
			farm.build_inside(id)

	# word -> {pair, depth, from}: `from` is the word whose inside offers it.
	var found := {}
	var level: Array = []
	var places := {}
	for reg in _registers():
		places[reg.biome] = true
		var k: String = reg.north + reg.south
		if not found.has(k):
			found[k] = {"pair": [reg.north, reg.south], "depth": 0, "from": str(reg.biome)}
			level.append(k)
	var depth_cap := int(farm.world_tree._generated_rules().get("depth_cap", 3))
	for d in range(1, depth_cap + 1):
		var next: Array = []
		for k in level:
			var pr: Array = found[k].pair
			if not _joinable({"north": pr[0], "south": pr[1]}):
				continue
			var mat: Dictionary = maker.materialize(
				{"from_icon": pr[0], "pole_0": pr[0], "pole_1": pr[1]}, "FX_probe_%d" % found.size(), null)
			if not bool(mat.get("success", false)):
				continue
			var qc = mat.quantum_computer
			for q in range(qc.register_map.num_qubits):
				var ax: Dictionary = qc.get_emoji_pair_for_qubit(q)
				var nk: String = str(ax.north) + str(ax.south)
				if not found.has(nk):
					found[nk] = {"pair": [str(ax.north), str(ax.south)], "depth": d, "from": k}
					next.append(nk)
		level = next

	var cands: Array = []
	for k in found:
		if unowned.has(k):
			cands.append(found[k].pair)
	var open_all := _greedy(cands, held, "reach_insides_open", "held", held_known)
	print("REACH_INSIDES_OPEN %s" % JSON.stringify({"places": places.size(), "words_offered": found.size(),
		"unowned_offered": cands.size(), "p": open_all.p, "words": open_all.words}))

	# The seed words, shallowest first, then the greedy again over what they open.
	var need := {}
	for w in open_all.words:
		var at: String = str(found[w].from)
		while found.has(at):
			need[at] = found[at].depth
			at = found[at].from
	var order: Array = need.keys()
	order.sort_custom(func(x, y): return need[x] < need[y])
	farm.faction_density.deserialize(held)
	farm.known_icons = held_known.duplicate(true)
	var seeds: Array = []
	for k in order:
		var pr: Array = found[k].pair
		if not _knows(pr[0], pr[1]) and farm.discover_icon(pr[0], pr[1]):
			seeds.append(k)
	var openable: Array = []
	for k in found:
		var from: String = found[k].from
		if unowned.has(k) and (int(found[k].depth) == 0 or _knows(found[from].pair[0], found[from].pair[1])):
			openable.append(found[k].pair)
	var after := _greedy(openable, farm.faction_density.serialize(), "reach_after_seeds",
		"after the seed words", farm.known_icons.duplicate(true))
	print("REACH_AFTER_SEEDS %s" % JSON.stringify({"p": after.p, "words": after.words,
		"seed_words": seeds, "unowned_openable": openable.size()}))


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
	if mode == "snapshot" or ((mode == "words" or mode == "reach") and args[1].ends_with(".tres")):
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
	if mode == "words" or mode == "reach":
		if mode == "words":
			_words_routes()
		else:
			_reach_route()
		quit(0)
		return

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
