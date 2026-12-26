extends SceneTree

## load_ledger_probe.gd — every load entry keeps what the save carries.
##
## Takes a save (the version 12 fixture has two generated insides charted, six held probes
## and a ledger), gives it identity slots and a balance value a new farm does not have,
## loads it through one load entry and saves the loaded farm again. SOURCE is the fields of
## the save that was loaded, each LOAD line those of the re-saved one: a farm that writes
## its empty state over the state it is being loaded from shows up as a difference.
## FIXTURE (and SETTLED, mode "game") report the quest ledger's factions.
##
##   godot --headless --script tests/load_ledger_probe.gd -- <mode> <fixture>
##
## mode "game"     boots AppRoot first: slot (the title's Continue lane), path, shelf
## mode "headless" no AppRoot: path on no farm, path over a farm, slot
##
## tests/test_load_ledger.py runs it.

var gsm
var app_root
var source


func _state_fields(s) -> Dictionary:
	var probes: Array = []
	for p in s.plots:
		if bool(p.get("is_planted", false)):
			probes.append("%s|%d|%s|%s|%s" % [str(p.get("biome_name", "")), int(p.get("register_id", -1)),
				str(p.get("north_emoji", "")), str(p.get("south_emoji", "")),
				JSON.stringify(p.get("strikes", []))])
	probes.sort()
	var charted: Array = []
	var nodes: Dictionary = s.world_tree.get("nodes", {})
	for id in nodes:
		if bool(nodes[id].get("charted", false)):
			charted.append("%s|%s|%d|%s" % [id, str(nodes[id].get("parent", "")),
				int(nodes[id].get("register", -1)), str(bool(nodes[id].get("authored", false)))])
	charted.sort()
	var standings: Dictionary = {}
	for f in s.faction_standings:
		var row: Dictionary = {}
		for channel in s.faction_standings[f]:
			row[channel] = snappedf(float(s.faction_standings[f][channel]), 0.0001)
		standings[f] = row
	# The list is sized to the identity biome's qubits, so trailing empty ones are padding.
	var slots: Array = []
	for i in s.active_icon_slots:
		slots.append(int(i))
	while not slots.is_empty() and slots[-1] == -1:
		slots.pop_back()
	return {
		"incorporated_icons": s.incorporated_icons,
		"known_icons": s.known_icons,
		"active_icon_slots": slots,
		"faction_standings": standings,
		"probes": probes,
		"charted": charted,
		"balance_workbench_config": JSON.parse_string(JSON.stringify(s.balance_workbench_config)),
		"quest_factions": _quest_factions(s.quest_state),
	}


## Every "faction" value in the quest ledger: those inside the retired `chain_unlocks`
## key (chained true) or those outside it.
func _quest_factions(node, chained: bool = false, inside: bool = false, out: Array = []) -> Array:
	if node is Dictionary:
		for k in node:
			if str(k) == "faction" and node[k] is String:
				if inside == chained:
					out.append(node[k])
			else:
				_quest_factions(node[k], chained, inside or str(k) == "chain_unlocks", out)
	elif node is Array:
		for v in node:
			_quest_factions(v, chained, inside, out)
	out.sort()
	return out


## "id|faction" for every quest the ledger holds, whichever list it is in.
func _quest_rows(s) -> Array:
	var rows: Array = []
	for q in s.quest_state.get("active", {}).values() + s.quest_state.get("completed", []) \
			+ s.quest_state.get("failed", []):
		rows.append("%d|%s" % [int(q.get("id", -1)), str(q.get("faction", ""))])
	rows.sort()
	return rows


func _emit_quests(tag: String, s) -> void:
	print("%s %s" % [tag, JSON.stringify({"factions": _quest_factions(s.quest_state), "rows": _quest_rows(s),
		"chained": _quest_factions(s.quest_state, true)})])


func _settle() -> void:
	for _i in range(3000):
		if gsm.active_farm != null and is_instance_valid(gsm.active_farm) and gsm.active_farm.is_boot_finalized():
			break
		await process_frame
	for _f in range(10):
		await process_frame


func _report(entry: String, loaded: bool) -> void:
	await _settle()
	var out := "user://ledger_%s.tres" % entry
	var saved: bool = gsm.save_load.save_game_to_path(out)
	var d := {"entry": entry, "loaded": loaded, "saved": saved}
	if saved:
		var again = load(out) if not ResourceLoader.has_cached(out) else ResourceLoader.load(out, "", ResourceLoader.CACHE_MODE_IGNORE)
		d["after"] = _state_fields(again)
		d["farm_ledger"] = gsm.active_farm.get_incorporated_icons()
	print("LOAD %s" % JSON.stringify(d))


## The other farm-side writer: PlayerProgress learns and forgets a word through the farm.
## While the farm does not hold the state the state is left alone; once it does, it follows.
func _report_progress() -> void:
	var farm = gsm.active_farm
	var d := {}
	for held in [false, true]:
		if held:
			farm.hold_state(gsm.current_state)
		else:
			farm.release_state()
		var row := {"before": gsm.current_state.known_icons.duplicate(true)}
		row["learned"] = gsm.player_progress.discover_icon("🧲", "🧿")
		row["after_learn"] = gsm.current_state.known_icons.duplicate(true)
		row["farm_after_learn"] = farm.get_known_icons()
		row["forgot"] = gsm.player_progress.discorporate_icon("🧲", "🧿")
		row["after_forget"] = gsm.current_state.known_icons.duplicate(true)
		row["farm_after_forget"] = farm.get_known_icons()
		d["held" if held else "released"] = row
	print("PROGRESS %s" % JSON.stringify(d))


func _boot_game() -> void:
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


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("LOAD_LEDGER_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
		quit(2)
		return
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0]
	var SaveStore = load("res://Core/GameState/SaveStore.gd")
	for _f in range(5):
		await process_frame
	gsm = get_root().get_node("GameStateManager")

	source = SaveStore.load_state_by_path(args[1])
	_emit_quests("FIXTURE", source)
	if mode == "game":
		# The running game moves an old save on once (charges sign and pay, lessons are
		# offered). Take that step first, so every entry below starts from a save the
		# game has nothing left to add to and the fields compare exactly.
		await _boot_game()
		await _settle()
		var first_ledger: Array = source.incorporated_icons.duplicate(true)
		await gsm.save_load.load_and_apply_path(args[1])
		await _settle()
		gsm.save_load.save_game_to_path("user://ledger_settled.tres")
		source = SaveStore.load_state_by_path("user://ledger_settled.tres")
		_emit_quests("SETTLED", source)
		source.incorporated_icons = first_ledger
	# Values a new farm does not have by itself, so a writeback over them shows.
	source.active_icon_slots = [1, 0] if source.known_icons.size() > 1 else [-1, 0]
	source.balance_workbench_config = gsm._hydrate_state_defaults(source).balance_workbench_config.duplicate(true)
	source.balance_workbench_config["tuning"]["ledger_probe_knob"] = 7.0
	var src_path := "user://ledger_source.tres"
	SaveStore.save_state_to_path(source, src_path)
	print("SOURCE %s" % JSON.stringify(_state_fields(source)))

	if mode == "game":
		SaveStore.save_state(source, 0)
		await _report("slot", await gsm.save_load.load_and_apply(0))
		await _report("path", await gsm.save_load.load_and_apply_path(src_path))
		SaveStore.save_story(source, "ledger_probe", "Ledger probe")
		var rows: Array = SaveStore.list_story_shelf(source.scenario_id, source.run_id)
		# The run's own beats shelve here too: take the row this probe wrote.
		rows = rows.filter(func(r): return r.beat_id == "ledger_probe")
		await _report("shelf", rows.size() == 1 and await gsm.save_load.load_and_apply_path(str(rows[0].path)))
	else:
		await _report("headless_path", await gsm.save_load.load_and_apply_path(src_path))
		await _report("headless_path_over_farm", await gsm.save_load.load_and_apply_path(src_path))
		SaveStore.save_state(source, 0)
		await _report("headless_slot", await gsm.save_load.load_and_apply(0))
		_report_progress()
	quit(0)


func _init() -> void:
	call_deferred("_run")
