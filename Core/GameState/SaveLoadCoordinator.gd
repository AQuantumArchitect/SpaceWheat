class_name SaveLoadCoordinator
extends RefCounted

## SaveLoadCoordinator — orchestrates save/load above SaveStore.
##
## SaveStore handles filesystem IO; this layer handles the boot-aware policy:
##   - mid-session loads tear down via SessionLifecycle and re-boot via BootManager
##   - pre-session loads use the lighter headless path
##   - peek/save/find_best_slot are pure orchestration over SaveStore
##
## Held as a RefCounted member of GameStateManager (constructor-injected with
## a back-reference to GSM for state access).


var _gsm: Node = null
var _verbose = null

# Autosave throttle: flag fires can cluster (one action can fire several
# story beats); one ring write per minute is plenty for ≤5-min recovery.
const AUTOSAVE_MIN_INTERVAL_MS := 60_000
var _last_autosave_ms: int = -AUTOSAVE_MIN_INTERVAL_MS


func _init(gsm: Node = null, verbose = null) -> void:
	_gsm = gsm
	_verbose = verbose
	if _gsm and _gsm.has_signal("farm_ready"):
		_gsm.farm_ready.connect(bind_story_checkpoints)


## Both session boot and path loads emit farm_ready after restoring the clock.
func bind_story_checkpoints(farm: Node, state: GameState = null) -> void:
	if not farm or not farm.has_signal("story_checkpoint"):
		return
	var callback := _on_story_checkpoint.bind(farm.get_instance_id())
	if farm.story_checkpoint.is_connected(callback):
		return
	farm.story_checkpoint.connect(callback)
	if state and farm.has_method("restore_history_snapshot"):
		var checkpoint = state.get_meta("story_checkpoint", {})
		if checkpoint is Dictionary and checkpoint.get("point") is Dictionary:
			farm.restore_history_snapshot(checkpoint.point)


func _can_checkpoint(farm_id: int) -> bool:
	var farm = _gsm.active_farm
	return _gsm.phase == SessionLifecycle.SessionPhase.RUNNING \
		and is_instance_valid(farm) and farm.get_instance_id() == farm_id \
		and farm.is_boot_finalized() and not farm.is_historical()


func _on_story_checkpoint(beat_id: String, flag: Dictionary, stamp: float, farm_id: int) -> void:
	if beat_id.strip_edges().is_empty() or not is_finite(stamp) or stamp < 0.0 or not _can_checkpoint(farm_id):
		return
	var farm = _gsm.active_farm
	var title := str(flag.get("display_name", beat_id))
	var point: Dictionary = farm.history_snapshot()
	# Capture distinct beats even when they fire in the same tick. On a
	# remount Farm may run ahead of StoryEngine and defer its log stamp.
	for i in range(farm.story_log.size() - 1, -1, -1):
		var entry = farm.story_log[i]
		if entry is Dictionary and entry.get("id") == beat_id and entry.get("sim_time_s") == stamp:
			_write_story_checkpoint(beat_id, title, stamp, point, farm_id)
			return
	_write_story_checkpoint.call_deferred(beat_id, title, stamp, point, farm_id)


func _write_story_checkpoint(beat_id: String, title: String, stamp: float, point: Dictionary, farm_id: int) -> void:
	# Never apply a deferred event to the next session's farm.
	if not _can_checkpoint(farm_id):
		return
	var state: GameState = _gsm.capture_state_from_game()
	state.session_sim_seconds = stamp
	var result := SaveStore.save_story_checkpoint(state, beat_id, title, point)
	if result != OK:
		push_error("SaveLoadCoordinator: checkpoint failed for %s (%s)" % [beat_id, error_string(result)])


## Write the current game into the autosave ring (oldest of 3 slots).
## Cheap to call from anywhere — throttled, boot-gated, never touches
## last_active_slot so continue/restart targeting stays on manual slots.
func autosave(reason: String = "") -> bool:
	if not _gsm.active_farm:
		return false
	var farm = _gsm.active_farm
	if farm.has_method("is_boot_finalized") and not farm.is_boot_finalized():
		return false
	if _gsm.phase != SessionLifecycle.SessionPhase.RUNNING:
		return false
	var now := Time.get_ticks_msec()
	if now - _last_autosave_ms < AUTOSAVE_MIN_INTERVAL_MS:
		return false
	_last_autosave_ms = now
	var idx := SaveStore.pick_next_auto_slot()
	var state = _gsm.capture_state_from_game()
	var result = SaveStore.save_state_to_path(state, SaveStore.get_auto_save_path(idx))
	if result == OK:
		if _verbose:
			_verbose.info("save", "🔁", "Autosave → ring slot %d%s" % [idx, (" (%s)" % reason) if reason != "" else ""])
		return true
	push_error("SaveLoadCoordinator: autosave failed (ring slot %d)" % idx)
	return false


func new_game(scenario_id: String = SaveStore.DEFAULT_SCENARIO_ID) -> GameState:
	if _verbose:
		_verbose.info("quest", "🎮", "Starting new game with scenario: " + scenario_id)
	_gsm.current_scenario_id = scenario_id

	_gsm.current_state = SaveStore.load_scenario(scenario_id)
	if not _gsm.current_state:
		push_error("SaveLoadCoordinator: scenario '%s' could not be loaded" % scenario_id)
		return null
	if _gsm.current_state and _gsm.current_state.scenario_id == "":
		_gsm.current_state.scenario_id = scenario_id
	_gsm.current_state = _gsm._hydrate_state_defaults(_gsm.current_state)

	_gsm.current_state.save_timestamp = Time.get_unix_time_from_system()
	_gsm.current_state.game_time = 0.0
	return _gsm.current_state


func save_game(slot: int) -> bool:
	if not _gsm.active_farm:
		push_error("SaveLoadCoordinator: no active game to save")
		return false
	var state = _gsm.capture_state_from_game()
	var result = SaveStore.save_state(state, slot)
	if result == OK:
		_gsm.last_active_slot = slot
		if _verbose:
			_verbose.info("save", "💾", "Game saved to slot " + str(slot + 1) + ": " + SaveStore.get_save_path(slot))
		return true
	push_error("SaveLoadCoordinator: failed to save to slot " + str(slot))
	return false


func save_game_to_path(path: String) -> bool:
	if not _gsm.active_farm:
		push_error("SaveLoadCoordinator: no active game to save")
		return false
	if path.strip_edges() == "":
		push_error("SaveLoadCoordinator: invalid save path")
		return false
	var state = _gsm.capture_state_from_game()
	var result = SaveStore.save_state_to_path(state, path)
	if result == OK:
		if _verbose:
			_verbose.info("save", "💾", "Game saved to path: " + path)
		return true
	push_error("SaveLoadCoordinator: failed to save to path: " + path)
	return false


func peek_save_slot(slot: int) -> Dictionary:
	var info := SaveStore.get_save_info(slot)
	if info.get("exists", false):
		info["summary"] = str(info.get("display_name", "saved"))
	return info


func load_game_state(slot: int) -> GameState:
	var state = SaveStore.load_state(slot)
	if state:
		state = _gsm._hydrate_state_defaults(state)
		if _verbose:
			_verbose.info("save", "📂", "Loaded save from slot " + str(slot + 1))
		return state
	if _verbose:
		_verbose.info("save", "⚠", "No save file in slot " + str(slot + 1))
	return null


func load_game_state_by_path(save_path: String) -> GameState:
	var state = SaveStore.load_state_by_path(save_path)
	if state:
		state = _gsm._hydrate_state_defaults(state)
		if _verbose:
			_verbose.info("save", "📂", "Loaded save path: " + save_path)
		return state
	if _verbose:
		_verbose.info("save", "⚠", "No save found for path: " + save_path)
	return null


func load_and_apply(slot: int) -> bool:
	# SINGLE boot authority. Whenever an AppRoot exists (the real game, mid-session OR at
	# the title), loading routes through restart_into() → AppRoot.start_game → GameRoot →
	# boot_session + boot_runtime — the exact path menu-new and menu-continue use.
	# restart_into() runs shutdown_session first (a no-op pre-session), so one branch
	# covers both. Previously the mid-session branch invoked the low-level BootManager core
	# boot DIRECTLY (no GameRoot, no boot_runtime, no AppRoot guard) — a second, partial boot
	# pipeline that diverged from the canonical one and left the UI unbound. That was the
	# long-standing "save/load duplicated the boot sequence" bug.
	var tree = Engine.get_main_loop()
	var app_roots = tree.get_nodes_in_group("app_root") if tree else []
	if not app_roots.is_empty():
		var peek := peek_save_slot(slot)
		if peek.is_empty() or not bool(peek.get("exists", false)):
			# There is nothing in that slot. restart_into() would cheerfully boot a
			# FRESH scenario and this used to return true regardless — a load that
			# silently became a new game, with EscapeMenu closing on it as though it
			# had worked (it only stays open `if not ok`). Say no instead.
			# The headless branch below already refuses this way; the two lanes now
			# agree. Found 2026-08-12: load_game(slot=3) — one past NUM_SAVE_SLOTS —
			# answered {"loaded": true} while landing in a fresh demos_normal boot.
			return false
		_gsm.phase = SessionLifecycle.SessionPhase.BOOTING
		_gsm.current_scenario_id = str(peek.get("scenario", _gsm.current_scenario_id))
		_gsm.last_active_slot = slot
		await _gsm.session_lifecycle.restart_into(slot)
		_gsm.phase = SessionLifecycle.SessionPhase.RUNNING
		return true

	# Headless / test path (no AppRoot): direct apply, no GameRoot to route through.
	_gsm.phase = SessionLifecycle.SessionPhase.BOOTING
	var state = load_game_state(slot)
	if not state:
		_gsm.phase = SessionLifecycle.SessionPhase.IDLE
		return false
	await _attach_state_to_fresh_farm(state)
	_gsm.last_active_slot = slot
	_gsm.phase = SessionLifecycle.SessionPhase.RUNNING
	return true


func load_and_apply_path(save_path: String) -> bool:
	if _gsm.active_farm:
		_gsm.phase = SessionLifecycle.SessionPhase.BOOTING
		var state_pre := load_game_state_by_path(save_path)
		if not state_pre:
			_gsm.phase = SessionLifecycle.SessionPhase.IDLE
			return false
		await _gsm.session_lifecycle.shutdown_session(true, false)
		await _attach_state_to_fresh_farm(state_pre)
		_gsm.phase = SessionLifecycle.SessionPhase.RUNNING
		return true

	_gsm.phase = SessionLifecycle.SessionPhase.BOOTING
	var state = load_game_state_by_path(save_path)
	if not state:
		_gsm.phase = SessionLifecycle.SessionPhase.IDLE
		return false
	await _attach_state_to_fresh_farm(state)
	_gsm.phase = SessionLifecycle.SessionPhase.RUNNING
	return true


func _attach_state_to_fresh_farm(state: GameState) -> void:
	# Pre-session / headless apply path: spin up a Farm, await full state
	# restore (bath await + ρ + viz_cache), THEN return so the caller's
	# `bool` reflects actual readiness instead of "we kicked off the work."
	# Mid-session loads with an existing farm go through boot_core above.
	if _verbose and state and state.known_icons is Array:
		_verbose.info("save", "📖", "Loaded save signature has %d known icon(s)" % state.known_icons.size())
	_gsm.active_farm = _gsm.session_lifecycle.create_farm()
	_gsm.current_state = state
	_gsm.current_scenario_id = state.scenario_id
	await _gsm.session_lifecycle.await_farm_ready(_gsm.active_farm)
	var tree = Engine.get_main_loop() if Engine.get_main_loop() is SceneTree else null
	var boot_mgr = tree.root.get_node_or_null("/root/BootManager") if tree and tree.root else null
	if boot_mgr and boot_mgr.has_method("boot_initial_biomes"):
		var biome_boot = await boot_mgr.boot_initial_biomes(_gsm.active_farm, state)
		if not bool(biome_boot.get("success", false)):
			push_warning("SaveLoadCoordinator: initial biome boot failed during load: %s" % biome_boot.get("message", "unknown error"))
		elif _gsm.active_farm and _gsm.active_farm.has_method("finalize_initial_biome_boot"):
			_gsm.active_farm.finalize_initial_biome_boot()
	await _gsm._apply_loaded_state_deferred(state)
	# Re-stage core systems: shutdown_session reset the story substrate and
	# this lane bypasses the full boot — without this, every path-loaded save
	# plays on with "Story substrate not ready" (marathon #2).
	if boot_mgr and boot_mgr.has_method("stage_core_systems_for"):
		boot_mgr.stage_core_systems_for(_gsm.active_farm)
		# Path loads reuse the shell and bypass RuntimeMount's story bind.
		var farm = _gsm.active_farm
		var qm = InstrumentLocator.resolve_quest_manager(farm, farm)
		if qm and qm.has_signal("story_flag_fired") and farm.has_method("stamp_story_checkpoint"):
			if not qm.story_flag_fired.is_connected(farm.stamp_story_checkpoint):
				qm.story_flag_fired.connect(farm.stamp_story_checkpoint)
	if _gsm.active_farm and _gsm.active_farm.has_method("set_known_icons") and state.known_icons is Array:
		_gsm.active_farm.set_known_icons(state.known_icons)
	if _gsm.active_farm and _gsm.active_farm.has_method("set_incorporated_icons") and state.incorporated_icons is Array:
		_gsm.active_farm.set_incorporated_icons(state.incorporated_icons)
	if _gsm.active_farm and "active_icon_slots" in _gsm.active_farm and state.active_icon_slots is Array:
		_gsm.active_farm.active_icon_slots = (state.active_icon_slots as Array).duplicate()
		if _gsm.active_farm.has_method("normalize_active_icon_slots"):
			_gsm.active_farm.normalize_active_icon_slots()
	# This lane builds a NEW Farm without rebuilding the view, so every UI holder is
	# still pointing at the farm the player just left. Re-point them here — at the one
	# place that swaps the farm — or the 3D field renders the old world forever (#519).
	rebind_view_to_farm(_gsm.active_farm)


## Hand the live view the farm that is actually being played.
## Static so any lane that replaces the Farm in place can call it; the slot-load lane
## does not need it (restart_into rebuilds GameRoot, view and all).
static func rebind_view_to_farm(farm: Node) -> void:
	if farm == null or not is_instance_valid(farm):
		return
	var tree = Engine.get_main_loop()
	if not (tree is SceneTree):
		return
	var fv = (tree as SceneTree).get_first_node_in_group("farm_view")
	if fv != null and fv.has_method("rebind_farm"):
		fv.rebind_farm(farm)


func find_best_save_slot() -> int:
	if _gsm.last_active_slot >= 0:
		return _gsm.last_active_slot
	var best_slot := -1
	var best_time := 0.0
	for s in range(SaveStore.NUM_SAVE_SLOTS):
		if not SaveStore.save_exists(s):
			continue
		var state = SaveStore.load_state(s)
		if state and state.save_timestamp > best_time:
			best_time = state.save_timestamp
			best_slot = s
	return best_slot
