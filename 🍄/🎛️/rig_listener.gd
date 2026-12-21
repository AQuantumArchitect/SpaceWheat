#!/usr/bin/env -S godot --headless -s
extends SceneTree

## Live rig listener: persists a single game session and executes one queued turn at a time.
## Queue file:   user://rig/queue.jsonl (append-only)
## Result file:  user://rig/results.jsonl (append-only)
##
## Actions supported:
## - open_overlay: {_name: "quests"|"atlas"|"controls"}
## - offer_quests: {include_reward_resources?: bool, include_market_projection?: bool}
## - accept_offer: {offer_index: int}
## - complete_quest: {quest_id: int}
## - complete_or_claim: {quest_id: int}
## - claim_quest: {quest_id: int}
## - accept_quest: {quest_id: int}
## - resource_snapshot
## - add_resource: {emoji: String, amount: int}
## - set_resource: {emoji: String, amount: int}
## - resource_mutations: {limit?: int}
## - grid_snapshot
## - biome_positions: {biome: String}
## - active_quests
## - known_icons
## - story_flags — returns {flags_fired: {id→phrame}, story_log: [{id,act,arc_beat,...}]}
## - consume_berry: {biome?: String, count?: int, phase_each?: float} — rig-only: advance berry harvest counter
## - bridge_build: {a: {biome, north, south}, b: {biome, north, south}} — raise a Majorana span
## - bridge_braid: {id: int, end: "a"|"b"} — S at end a, √X at end b
## - bridge_fuse: {id: int, roll?: float} — Born-sample joint parity (deterministic with roll)
## - bridge_list — BridgeRegister.to_dict() snapshot
## - inject_icon: {biome: String, icon_index: int}
## - gate_inject: {gate: String, biome: String, positions: [[x,y],...]}
## - lindblad_pump: {biome: String, positions: [[x,y],...]}
## - lindblad_drain: {biome: String, positions: [[x,y],...]}
## - time_skip: {phrames: int, delta?: float}
## - set_stride: {biome: String, stride: int}
## - set_resolution: {biome: String, dt: float}
## - get_timescale: {biome: String}
## - set_timescale_objective: {objective: Dictionary}
## - get_timescale_objective
## - clear_timescale_objective
## - timescale_projection: {biome: String, top_k?: int}
## - recommend_timescale: {biome: String, top_k?: int}
## - auto_timescale: {biome: String, top_k?: int}
## - configure_economy: {overrides: {action_costs?, gate_costs?, quest_rewards?, production?}}
## - configure_seed_state: {known_icons, unlocked_biomes, unexplored_biomes, active_biome, policy_graph_path?, policy_graph_jsonl?}
## - probe_cycle: {biome: String}
## - discover_biome (biome unlock/expansion)
## - discovery_forecast — returns vocab-weighted probabilities for each unexplored biome
## - victory_lap
## - victory_lap_partial: {selected_biomes?: [String], max_registers?: int, milk_spend?: int, phase_window?: int}
## - batcher_metrics
## - balance_snapshot
## - balance_patch: {patch: {key: value, ...}, source?: String}
## - balance_reset
## - balance_export: {path?: String}
## - balance_load: {path: String}
## - farm_variable_graph
## - farm_variable_graph_apply: {lines: [String], source?: String}
## - farm_variable_graph_load: {path: String}
## - action_cost: {_name: String, context?: Dictionary}
## - action_preflight: {_name: String, context?: Dictionary}
## - save_game: {slot: int}
## - save_game_path: {path: String}
## - load_game: {slot: int}
## - load_game_path: {path: String}
## - install_checkpoint: {path: String, slot: int} — copies a checkpoint .tres onto a save
##   slot on disk (same GameState resource format SaveStore already writes/reads), so the
##   caller can then use the canonical load_game(slot), which is AppRoot/restart_into-aware
##   and correctly remounts QuantumField3D. load_game_path's own load_and_apply_path() does
##   NOT do that remount — it's a dev-only lightweight lane, not a player-reachable path.
## - save_info: {slot: int}
## - overlay_snapshot: {overlay: String} — returns structured dict from overlay.get_snapshot()
## - widget_snapshot: {widget: String} — returns structured dict from widget.get_snapshot()
## - hud_snapshot: {hud: String} — returns structured dict from hud.get_snapshot()
## - full_snapshot — aggregates all widget + HUD + overlay snapshots in one call
## - policy_snapshot
## - press_key: {keycode?: int, key?: String, shift?: bool, settle_frames?: int}
## - key_sequence: {keys: [{keycode?: int, key?: String, shift?: bool, settle_frames?: int}, ...]}
## - stop
##
## Future actions can be added to the match statement in _execute_command().

# PlayerShell.tscn is loaded at RUNTIME (in _bootstrap), not preloaded here: a
# parse-time preload would eagerly compile the whole UI tree (OverlayManager →
# BiomeInspectorOverlay) before the autoloads register, and BiomeInspectorOverlay
# references the `IconRegistry` autoload — yielding "Identifier not found" at compile
# time. Runtime load() defers compilation until after boot_session wires autoloads.
const QuantumInstrumentClass = preload("res://Core/Instrumentation/QuantumInstrument.gd")
const BiomeAlignmentCalc = preload("res://Core/Quantum/BiomeAlignmentCalculator.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const GateActionHandler = preload("res://Core/Instrumentation/Handlers/GateActionHandler.gd")
const CampaignFixture = preload("res://Core/Campaign/CampaignFixture.gd")
# PlayerInputMacroRunner removed — macro input not available in headless mode

signal action_executed(turn_id: int, action: String, result: Dictionary)
signal bridge_stopped()

var _queue_path = "user://rig/queue.jsonl"
var _result_path = "user://rig/results.jsonl"
var _bridge_sentinel_path = "user://rig/bridge_ready"
var _heartbeat_path = "user://rig/heartbeat"
var _heartbeat_interval_ms: int = 2000
var _next_heartbeat_at_ms: int = 0
var _last_command_completed_at_ms: int = 0  # Tracks last successful command for heartbeat liveness
var _polling_started_at_ms: int = 0  # Watchdog: detect hung _poll_queue coroutine
const _POLLING_WATCHDOG_MS: int = 120_000  # Force-reset _polling after 120s stuck

var _queue_offset: int = 0
var _shell = null
var _snapshot_service = null
var _instrument = null  # QuantumInstrument
var _farm = null
var _app_root = null  # headed real-boot root, kept for RIG_DRIVE_TITLE deferred start
var _pending_boot_request: Dictionary = {}
var _last_offers: Array = []
var _is_headless: bool = true
var _turn_log_enabled: bool = true
var _polling: bool = false  # Re-entrancy guard for async commands (e.g. victory_lap visual delays)
var _poll_interval_ms: int = 0
var _next_poll_at_ms: int = 0
var _result_writer: FileAccess = null

func _phrame_hz() -> float:
	return float(PhysicsConfig.PHRAME_HZ)


func _init() -> void:
	print("🎛️ Rig listener starting...")
	call_deferred("_bootstrap")


func _resolve_rig_path(env_name: String, default_path: String) -> String:
	var override_path := OS.get_environment(env_name).strip_edges()
	if override_path == "":
		return default_path
	return override_path


func _bootstrap() -> void:
	_queue_path = _resolve_rig_path("RIG_QUEUE_PATH", _queue_path)
	_result_path = _resolve_rig_path("RIG_RESULT_PATH", _result_path)
	_bridge_sentinel_path = _resolve_rig_path("RIG_BRIDGE_SENTINEL_PATH", _bridge_sentinel_path)
	_heartbeat_path = _resolve_rig_path("RIG_HEARTBEAT_PATH", _heartbeat_path)

	# Disk hygiene: results.jsonl is append-only for a session; a stale file left
	# over from a crashed multi-hour drive must not keep growing forever. Truncate
	# oversized leftovers at boot (RigClient re-syncs its offset from zero anyway).
	var stale := FileAccess.open(_result_path, FileAccess.READ)
	if stale:
		var stale_len := stale.get_length()
		stale.close()
		if stale_len > 10 * 1024 * 1024:
			var trunc := FileAccess.open(_result_path, FileAccess.WRITE)
			if trunc:
				trunc.close()
			print("🎛️ Rig results.jsonl was %d MB — truncated at boot" % (stale_len / (1024 * 1024)))

	var is_headless = RuntimeEnv.is_headless()
	_is_headless = is_headless
	var load_slot = int(OS.get_environment("RIG_LOAD_SLOT")) if OS.get_environment("RIG_LOAD_SLOT") != "" else -1
	var scenario_id = OS.get_environment("RIG_SCENARIO") if OS.get_environment("RIG_SCENARIO") != "" else SaveStore.DEFAULT_SCENARIO_ID
	var boot_request := {
		"slot": load_slot,
		"scenario_id": scenario_id,
		"headless": is_headless,
	}
	# ONE boot path for player and rig alike: bring up the real AppRoot and let it boot
	# AppRoot → GameRoot → the app-owned PlayerShell (headless or headed). The rig then
	# drives keys into the SAME shell a human would — no parallel hand-mounted shell.
	var AppRootClass = load("res://scenes/AppRoot.gd")
	var app_root = AppRootClass.new()
	app_root.name = "AppRoot"
	get_root().add_child(app_root)
	_app_root = app_root
	_pending_boot_request = boot_request

	if is_headless and OS.get_environment("RIG_MOUNT_FIELD") == "1":
		# Exercise the same field and input wiring with the dummy display driver.
		boot_request["headless"] = false
		root.size = root.content_scale_size
		await process_frame  # Wait for AppRoot to finish building its title layer.
		await app_root.start_game(boot_request)
		_shell = app_root.get_player_shell()
		_farm = app_root.game_root.farm
		await _wait_settle_frames(3)
	elif RuntimeEnv.drive_title():
		# Leave the title up; the rig drives the real player path (title → F opens the X
		# menu → start → welcome) via the `start_from_title` action. The shell already
		# exists from AppRoot._ready; _farm is resolved by start_from_title.
		await process_frame
		await process_frame
		_shell = app_root.get_player_shell()
		if not _shell:
			print("❌ Title boot did not yield shell; cannot start rig")
			return
	else:
		# Request a boot exactly like the player's "New game" menu does: set pending so
		# AppRoot._maybe_auto_start drives the real start_game with the rig's scenario
		# (auto-starts headless; the pending flag also triggers it headed). Then await
		# the shared shell + farm. AppRoot itself calls set_farm_attached(true).
		var gsm = get_root().get_node_or_null("GameStateManager")
		if gsm and gsm.pending_boot:
			gsm.pending_boot.requested = true
			gsm.pending_boot.slot = load_slot
			gsm.pending_boot.scenario_id = scenario_id
		if not await _await_real_boot(app_root):
			print("❌ Real boot did not yield farm/shell; cannot start rig")
			return
		_shell = app_root.get_player_shell()
		_farm = app_root.game_root.farm if (app_root.game_root and is_instance_valid(app_root.game_root)) else null
		if not _farm or not _shell:
			print("❌ Real boot did not yield farm/shell; cannot start rig")
			return

	_on_ready()


func _await_real_boot(app_root) -> bool:
	# Wait for AppRoot's auto-start to finish booting GameRoot → farm. Bounded so a
	# broken boot fails loudly instead of hanging the rig forever.
	var max_frames := 3000  # ~50s @ 60Hz; a healthy boot completes in well under 1s
	for _i in range(max_frames):
		var gr = app_root.game_root if (app_root and "game_root" in app_root) else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null:
			return true
		await process_frame
	return false


func _on_ready() -> void:
	_ensure_rig_dir()
	_prime_queue_cursor_to_end()
	_apply_rig_logger_profile()
	_snapshot_service = InstrumentLocator.resolve_snapshot_service(_shell)
	_instrument = InstrumentLocator.resolve_quantum_instrument(_shell)
	# Follow the boot authority: GSM emits farm_ready AFTER state application on
	# every lane (fresh boot, path load, slot load → restart_into). The one-shot
	# _farm binding above goes stale on the restart lane — restart_into finishes
	# asynchronously AFTER load_and_apply returns, so _rebind_after_load reads
	# active_farm too early and the rig keeps a freed farm (observed: pressure_debug
	# hard-errored on a freed _farm after a slot load; every _farm diagnostic died).
	var gsm_boot = get_root().get_node_or_null("GameStateManager")
	if gsm_boot and gsm_boot.has_signal("farm_ready"):
		gsm_boot.farm_ready.connect(_on_gsm_farm_ready)
	var turn_log_env = OS.get_environment("RIG_VERBOSE_TURN_LOG").to_lower()
	if turn_log_env == "":
		var profile = OS.get_environment("RIG_LOG_PROFILE").to_lower()
		_turn_log_enabled = (not _is_headless) or (profile in ["debug", "trace", "test"])
	else:
		_turn_log_enabled = (not _is_headless) or (turn_log_env in ["1", "true", "yes", "on"])
	var poll_ms_env = int(OS.get_environment("RIG_QUEUE_POLL_MS")) if OS.get_environment("RIG_QUEUE_POLL_MS") != "" else -1
	_poll_interval_ms = poll_ms_env if poll_ms_env >= 0 else (100 if _is_headless else 16)
	_next_poll_at_ms = 0
	print("🎛️ Rig ready (%dHz phrame clock). Waiting for turns in:" % int(_phrame_hz()), _queue_path)
	_write_bridge_ready_sentinel()
	physics_frame.connect(_on_physics_frame)


func _prime_queue_cursor_to_end() -> void:
	var queue_file_path = ProjectSettings.globalize_path(_queue_path)
	var file = FileAccess.open(queue_file_path, FileAccess.READ)
	if not file:
		_queue_offset = 0
		return
	_queue_offset = file.get_length()
	file.close()


func _turn_log(level: String, turn_id: int, action: String, details: String = "") -> void:
	if not _turn_log_enabled:
		return
	var tail = (" " + details) if details != "" else ""
	print("[RIG][%s] turn=%d action=%s%s" % [level, turn_id, action, tail])


func _ensure_runtime_unpaused_for_rig() -> bool:
	if not paused:
		return false
	paused = false
	print("[RIG][INFO] SceneTree was paused; unpausing for rig command processing")
	return true


func _on_physics_frame() -> void:
	var now = Time.get_ticks_msec()

	# Heartbeat: write timestamp + liveness flag so runner can distinguish
	# "busy processing a command" from "stuck/dead".
	if now >= _next_heartbeat_at_ms:
		_next_heartbeat_at_ms = now + _heartbeat_interval_ms
		_write_heartbeat(now)

	# Watchdog: if _poll_queue has been running for > _POLLING_WATCHDOG_MS,
	# the coroutine is likely hung. Force-reset so the queue can drain again.
	if _polling and _polling_started_at_ms > 0 and (now - _polling_started_at_ms) > _POLLING_WATCHDOG_MS:
		print("[RIG][WARN] Polling watchdog: _poll_queue stuck for %dms — force-resetting" % (now - _polling_started_at_ms))
		_polling = false
		_polling_started_at_ms = 0

	if _polling:
		return
	if _poll_interval_ms > 0 and now < _next_poll_at_ms:
		return
	_next_poll_at_ms = now + _poll_interval_ms
	_polling = true
	_polling_started_at_ms = now
	_ensure_runtime_unpaused_for_rig()
	await _poll_queue()
	_polling = false
	_polling_started_at_ms = 0


func _write_heartbeat(now_ms: int = -1) -> void:
	var hb_path = ProjectSettings.globalize_path(_heartbeat_path)
	var file = FileAccess.open(hb_path, FileAccess.WRITE)
	if file:
		var unix_time = Time.get_unix_time_from_system()
		if now_ms < 0:
			now_ms = Time.get_ticks_msec()
		# Line 1: unix timestamp
		# Line 2: command_idle_ms — how long since last command completed
		#   If this grows while _polling is true, the coroutine is hung.
		var cmd_idle_ms = now_ms - _last_command_completed_at_ms if _last_command_completed_at_ms > 0 else -1
		var polling_dur_ms = (now_ms - _polling_started_at_ms) if (_polling and _polling_started_at_ms > 0) else 0
		file.store_string("%.3f\n%d\n%d" % [unix_time, cmd_idle_ms, polling_dur_ms])
		file.close()


func _poll_queue() -> void:
	var queue_file_path = ProjectSettings.globalize_path(_queue_path)
	var file = FileAccess.open(queue_file_path, FileAccess.READ)
	if not file:
		return

	var queue_size = file.get_length()
	if _queue_offset > queue_size:
		print("[RIG][INFO] Queue rewind detected (bytes %d -> %d), resetting cursor" % [_queue_offset, queue_size])
		_queue_offset = 0

	file.seek(_queue_offset)
	while not file.eof_reached():
		var raw_line = file.get_line()
		_queue_offset = file.get_position()
		var raw = raw_line.strip_edges()
		if raw == "":
			continue
		await _handle_line(raw)
		if not _is_headless:
			break  # Visual: one action per physics tick
	file.close()


func _ensure_snapshot_service() -> bool:
	if not _snapshot_service:
		_snapshot_service = InstrumentLocator.resolve_snapshot_service(_shell)
	if not _instrument:
		_instrument = InstrumentLocator.resolve_quantum_instrument(_shell)
	return _snapshot_service != null


func _requires_snapshot_service(action: String) -> bool:
	return action in [
		"open_overlay",
		"resource_snapshot",
		"policy_snapshot",
		"grid_snapshot",
		"biome_positions",
		"active_quests",
		"known_icons",
		"batcher_metrics",
		"probability_map",
		"lindblad_snapshot",
		"overlay_snapshot",
		"widget_snapshot",
		"hud_snapshot",
		"full_snapshot",
	]


func _requires_quantum_instrument(action: String) -> bool:
	return action in [
		"reservoir_sweep",
		"offer_quests",
		"accept_offer",
		"accept_quest",
		"complete_quest",
		"complete_or_claim",
		"claim_quest",
		"add_resource",
		"set_resource",
		"resource_mutations",
		"story_flags",
		"consume_berry",
		"grant_standing",
		"bridge_build",
		"bridge_braid",
		"bridge_fuse",
		"bridge_list",
		"inject_icon",
		"gate_inject",
		"lindblad_pump",
		"lindblad_drain",
		"time_skip",
		"set_stride",
		"set_resolution",
		"get_timescale",
		"set_timescale_objective",
		"get_timescale_objective",
		"clear_timescale_objective",
		"timescale_projection",
		"recommend_timescale",
		"auto_timescale",
		"configure_economy",
		"configure_discovery",
		"balance_snapshot",
		"balance_patch",
		"balance_reset",
		"balance_export",
		"balance_load",
		"farm_variable_graph",
		"farm_variable_graph_apply",
		"farm_variable_graph_load",
		"action_cost",
		"action_preflight",
		"configure_seed_state",
		"probe_cycle",
		"discover_biome",
	"enter_icon",
	"ascend_fractal",
	"fractal_atlas",
		"victory_lap",
		"victory_lap_partial",
	]


func _handle_line(raw: String) -> void:
	var data = JSON.parse_string(raw)
	if data == null:
		_write_result({
			"ok": false,
			"error": "bad_json",
			"raw": raw
		})
		return
	if not (data is Dictionary):
		_write_result({
			"ok": false,
			"error": "bad_payload_type",
			"raw": raw
		})
		return

	var cmd: Dictionary = data
	var action = str(cmd.get("action", ""))
	var turn_id = int(cmd.get("turn", -1))
	var request_id = str(cmd.get("request_id", ""))
	_turn_log("BEGIN", turn_id, action)
	_ensure_runtime_unpaused_for_rig()
	var result = await _execute_command(cmd)
	result["turn"] = turn_id
	result["action"] = action
	if request_id != "":
		result["request_id"] = request_id
	_write_result(result)
	_last_command_completed_at_ms = Time.get_ticks_msec()
	var ok = bool(result.get("ok", false))
	if ok:
		_turn_log("END", turn_id, action, "ok=true dur=%sms" % [str(result.get("duration_ms", -1))])
	else:
		_turn_log("ERR", turn_id, action, "error=%s dur=%sms" % [str(result.get("error", "unknown")), str(result.get("duration_ms", -1))])
	action_executed.emit(turn_id, action, result)
	if bool(result.get("__stop__", false)):
		bridge_stopped.emit()
		quit()


func _execute_command(cmd: Dictionary) -> Dictionary:
	var action = cmd.get("action", "")
	var turn_id = cmd.get("turn", -1)
	var started = Time.get_ticks_msec()

	if _requires_snapshot_service(action) and not _ensure_snapshot_service():
		# Readiness race guard: allow one frame for shell wiring to settle.
		await process_frame
		if _ensure_snapshot_service():
			pass
		else:
			return {
				"ok": false,
				"turn": turn_id,
				"action": action,
				"error": "no_snapshot_service",
				"duration_ms": Time.get_ticks_msec() - started
			}
	if _requires_quantum_instrument(action):
		if not _ensure_snapshot_service():
			await process_frame
			_ensure_snapshot_service()
		if not _instrument:
			return {
				"ok": false,
				"turn": turn_id,
				"action": action,
				"error": "no_quantum_instrument",
				"duration_ms": Time.get_ticks_msec() - started
			}

	var result: Dictionary = {"ok": true, "turn": turn_id, "action": action}

	match action:
		"open_overlay":
			var _name = cmd.get("name", "")
			var opened = _snapshot_service.open_quest_board() if _name == "quests" \
				else _snapshot_service.open_icon_panel() if _name == "atlas" \
				else _snapshot_service.open_controls_panel() if _name == "controls" \
				else false
			result["opened"] = opened

		"entropy_snapshot":
			# Read-only balance probe: per-biome von Neumann entropy S, purity, the
			# Boltzmann temperature kT, the reap bank kT·S, and a sample surprisal
			# price (−kT·log p of the biome's most-populated atom). Drives the
			# webway-vs-decay measurement (no state mutation).
			var rows: Array = []
			if _farm and "grid" in _farm and _farm.grid and _farm.grid.has_biomes():
				for bkey in _farm.grid.get_biome_names():
					var biome = _farm.grid.get_biome(str(bkey))
					if not biome or not biome.quantum_computer:
						continue
					var qc = biome.quantum_computer
					var s_val: float = float(qc.get_entropy()) if qc.has_method("get_entropy") else 0.0
					var purity: float = float(qc.get_purity()) if qc.has_method("get_purity") else 0.0
					var kT: float = float(EnergyPricing.biome_temperature(biome, _farm))
					var pops: Dictionary = qc.get_all_populations() if qc.has_method("get_all_populations") else {}
					var pmax: float = 0.0
					for e in pops:
						pmax = maxf(pmax, float(pops[e]))
					var sample_price: float = EnergyPricing.surprisal_energy(pmax, kT) if pmax > 0.0 else 0.0
					var gated_n := 0
					var gated_rows: Array = []
					if biome.has_method("get_gated_lindblad_channels"):
						for ch in biome.get_gated_lindblad_channels():
							if not (ch is Dictionary):
								continue
							gated_n += 1
							var src := str(ch.get("source", ""))
							var tgt := str(ch.get("target", ""))
							var gate := str(ch.get("gate", ""))
							var p_gate: float = float(qc.get_population(gate)) if qc.has(gate) else 0.0
							var power := float(ch.get("power", 1.0))
							var rate := float(ch.get("rate", 0.0))
							var rate_scale: float = float(BalanceConfig.get_physics().get("lindblad_rate_scale", 1.0))
							var gate_val: float = pow(p_gate, power) if p_gate > 0.0 else 0.0
							var rate_eff: float = rate * rate_scale * gate_val
							var eff_dt: float = 0.0
							if _farm and _farm.has_method("_get_lindblad_effective_delta_for_biome"):
								eff_dt = float(_farm._get_lindblad_effective_delta_for_biome(biome, 0.1))
							gated_rows.append({
								"source": src, "target": tgt, "gate": gate,
								"rate": rate, "power": power,
								"has_s": bool(qc.has(src)),
								"has_t": bool(qc.has(tgt)),
								"has_g": bool(qc.has(gate)),
								"pole_s": int(qc.pole(src)) if qc.has(src) else -9,
								"pole_t": int(qc.pole(tgt)) if qc.has(tgt) else -9,
								"pole_g": int(qc.pole(gate)) if qc.has(gate) else -9,
								"q_s": int(qc.qubit(src)) if qc.has(src) else -9,
								"q_t": int(qc.qubit(tgt)) if qc.has(tgt) else -9,
								"p_gate": p_gate, "rate_scale": rate_scale,
								"rate_eff": rate_eff, "eff_dt": eff_dt,
								"skip_lindblad": bool(RuntimeEnv.time_skip_skip_lindblad()),
							})
					rows.append({
						"biome": str(bkey), "S": s_val, "purity": purity, "kT": kT,
						"bank_kTS": kT * s_val, "sample_price": sample_price, "atoms": pops.size(),
						"open": bool(qc.is_open_here()) if qc.has_method("is_open_here") else false,
						"regime": str(qc.regime_override),
						"gated_n": gated_n,
						"gated": gated_rows,
					})
			result["entropy_snapshot"] = rows

		"witness_graph":
			# Read-only: the Witness belief field as an umwelt graph_state v1
			# projection (Core/Witness) — what a small LLM navigates by.
			# compact (default true) targets <2KB: 3dp, coherence-gated x/y.
			var organ = get_root().get_node_or_null("WitnessOrgan")
			if organ and organ.has_method("graph_state"):
				result["witness"] = organ.graph_state(bool(cmd.get("compact", true)))
			else:
				result["ok"] = false
				result["error"] = "WitnessOrgan autoload missing"

		"witness_gauge":
			# Read-only: diff-stable gauge snapshot (sorted keys, 6dp) — the
			# verified-learning seam: an empty diff proves nothing was learned.
			var organ_g = get_root().get_node_or_null("WitnessOrgan")
			if organ_g and organ_g.has_method("gauge"):
				result["gauge"] = organ_g.gauge()
			else:
				result["ok"] = false
				result["error"] = "WitnessOrgan autoload missing"

		"witness_forecast":
			# Read-only: dream the BELIEF field forward under its own dynamics
			# (couplings + decay) — side-effect-free, never game lookahead.
			# cmd: {leaves: [[node, role], ...], horizon_s: float}. Empty
			# leaves → every role of every cluster.
			var organ_f = get_root().get_node_or_null("WitnessOrgan")
			if organ_f and organ_f.has_method("forecast"):
				var leaves = cmd.get("leaves", [])
				if not (leaves is Array) or leaves.is_empty():
					leaves = []
					for cname in organ_f.clusters:
						for role in organ_f.clusters[cname].roles:
							leaves.append([str(cname), str(role)])
				result["forecast"] = organ_f.forecast(leaves, float(cmd.get("horizon_s", 60.0)))
				result["horizon_s"] = float(cmd.get("horizon_s", 60.0))
			else:
				result["ok"] = false
				result["error"] = "WitnessOrgan autoload missing"

		"reap_probe":
			# Conservation probe: for each biome, bracket the REAL reap-bank
			# extraction with S before/after and confirm the entropy-bank payout
			# (credits) ≈ kT·ΔS. Exercises ProbeActions._collect_reap_rewards
			# directly (mutates live state — rig only). expected vs credits should
			# match within rounding; a near-pure biome pays ≈0 (dS≈0).
			var probe_rows: Array = []
			if _farm and "grid" in _farm and _farm.grid and _farm.grid.has_biomes():
				var f2c: float = float(BalanceService.get_tuning_value(_farm, "flux_to_credits"))
				for bkey in _farm.grid.get_biome_names():
					var biome = _farm.grid.get_biome(str(bkey))
					if not biome or not biome.quantum_computer:
						continue
					var qc = biome.quantum_computer
					if not qc.has_method("get_entropy"):
						continue
					var S0: float = float(qc.get_entropy())
					var kT: float = float(EnergyPricing.biome_temperature(biome, _farm))
					var rr: Dictionary = ProbeActions._collect_reap_rewards([biome], _farm.economy, _farm, f2c)
					var S1: float = float(qc.get_entropy())
					var dS: float = S0 - S1
					probe_rows.append({
						"biome": str(bkey), "S0": S0, "S1": S1, "dS": dS, "kT": kT,
						"expected": kT * dS, "credits": int(rr.get("total_icon_credits", 0)),
						"flux_credits": int(rr.get("total_flux_credits", 0))
					})
			result["reap_probe"] = probe_rows

		"reservoir_sweep":
			# Map the broad graph's reservoir REGIME across (H-coupling × L-rate)
			# scales — the edge-of-chaos dial. Per grid point: retune the global
			# physics knobs, rebuild every biome's operators at that regime, reset to
			# ground, evolve, then read learning/intelligence metrics:
			#   richness     = mean von-Neumann-style entropy  (dynamic range)
			#   integration  = mean pairwise mutual information (information sharing)
			#   order        = mean purity                      (1=frozen, low=lively)
			# One boot; the canonical regime is restored at the end. Offline tool.
			var h_scales: Array = cmd.get("h_scales", [0.5, 1.0, 2.0])
			var l_scales: Array = cmd.get("l_scales", [0.5, 1.0, 2.0])
			# Optional generator-switch overrides — probe any of the four physics quadrants
			# (coherent × dissipative). Default: leave the live config untouched.
			var sweep_coherent = cmd.get("coherent", null)
			var sweep_dissipative = cmd.get("dissipative", null)
			var diss_on: bool = (bool(sweep_dissipative) if sweep_dissipative != null else BalanceConfig.dissipative_enabled())
			# Dissipative OFF: no Lindblad operators are built, so lindblad_rate_scale is inert —
			# the L axis just repeats the same regime. Collapse it to a single point ⇒ a 1D scan
			# over hamiltonian_coupling_scale. Expect order≈1 (pure), richness tracking H.
			if not diss_on:
				l_scales = [1.0]
			var sweep_phrames: int = int(cmd.get("phrames", 600))
			var sweep_rows: Array = []
			if _farm and "grid" in _farm and _farm.grid and _farm.grid.has_biomes():
				var BalanceCfg = load("res://Core/GameMechanics/BalanceConfig.gd")
				var bnames: Array = []
				for bk in _farm.grid.get_biome_names():
					bnames.append(str(bk))
				for hs in h_scales:
					for ls in l_scales:
						var ov := {
							"hamiltonian_coupling_scale": float(hs),
							"lindblad_rate_scale": float(ls),
						}
						if sweep_coherent != null:
							ov["coherent_dynamics"] = bool(sweep_coherent)
						if sweep_dissipative != null:
							ov["dissipative_dynamics"] = bool(sweep_dissipative)
						BalanceCfg.set_physics_override(ov)
						_reservoir_rebuild_all(bnames)
						_perform_time_skip(sweep_phrames, -1.0)
						var per: Array = []
						var agg_s := 0.0
						var agg_p := 0.0
						var agg_mi := 0.0
						var cnt := 0
						for bn in bnames:
							var biome = _farm.grid.get_biome(bn)
							if not biome or not biome.quantum_computer:
								continue
							var qc = biome.quantum_computer
							var s_val := float(qc.get_entropy()) if qc.has_method("get_entropy") else 0.0
							var pur := float(qc.get_purity()) if qc.has_method("get_purity") else 0.0
							var mi := _mean_mutual_information(qc)
							per.append({"biome": bn, "S": s_val, "purity": pur, "mi": mi})
							agg_s += s_val
							agg_p += pur
							agg_mi += mi
							cnt += 1
						var inv := 1.0 / float(maxi(cnt, 1))
						sweep_rows.append({
							"h": float(hs), "l": float(ls),
							"richness": agg_s * inv, "integration": agg_mi * inv, "order": agg_p * inv,
							"biomes": per,
						})
				# Restore the canonical regime so the session isn't left retuned.
				BalanceCfg.clear_physics_override()
				_reservoir_rebuild_all(bnames)
			result["reservoir_sweep"] = sweep_rows

		"offer_quests":
			var offers: Array = []
			var offer_result = _instrument.quest_offer_all()
			if bool(offer_result.get("ok", false)):
				var offered = offer_result.get("offers", [])
				if offered is Array:
					offers = offered
			else:
				result["ok"] = false
				result["error"] = str(offer_result.get("error", "offer_failed"))
			_last_offers = offers
			var full = bool(cmd.get("full", false))
			var include_reward_resources = bool(cmd.get("include_reward_resources", true))
			var include_market_projection = bool(cmd.get("include_market_projection", true))
			result["offers"] = offers if full else _slim_offers(offers, include_reward_resources, include_market_projection)

		"accept_offer":
			var idx = int(cmd.get("offer_index", -1))
			if idx < 0 or idx >= _last_offers.size():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "invalid_offer_index"}
			else:
				var offer = _last_offers[idx]
				var accept_result = _instrument.quest_accept(offer)
				result["accepted"] = bool(accept_result.get("accepted", false))
				result["quest_id"] = offer.get("id", -1)

		"accept_quest":
			var quest_id = int(cmd.get("quest_id", -1))
			var accepted := false
			for offer in _last_offers:
				if offer is Dictionary and int(offer.get("id", -1)) == quest_id:
					var accept_result = _instrument.quest_accept(offer)
					accepted = bool(accept_result.get("accepted", false))
					break
			if not accepted:
				var accept_by_id_result = _instrument.quest_accept_by_id(quest_id)
				accepted = bool(accept_by_id_result.get("accepted", false))
			result["accepted"] = accepted

		"complete_quest":
			var quest_id = int(cmd.get("quest_id", -1))
			var complete_result = _instrument.quest_complete(quest_id)
			result["completed"] = bool(complete_result.get("completed", false))
			result["quest_id"] = int(complete_result.get("quest_id", quest_id))
			result["rewards"] = complete_result.get("rewards", {})

		"complete_or_claim":
			var quest_id = int(cmd.get("quest_id", -1))
			var coc_result = _instrument.quest_complete_or_claim(quest_id)
			result["completed_or_claimed"] = bool(coc_result.get("completed_or_claimed", false))

		"claim_quest":
			var quest_id = int(cmd.get("quest_id", -1))
			var claim_result = _instrument.quest_claim(quest_id)
			result["claimed"] = bool(claim_result.get("claimed", false))

		"resource_snapshot":
			# get_resource_snapshot() already returns {"resources": {emoji: count}, "ordered": [...]} --
			# assigning it wholesale to result["resources"] double-wraps the flat emoji map one level
			# too deep (result["resources"]["resources"]). Every probe consumer reads
			# result["resources"] expecting the flat map directly (`.get(emoji, 0)`); the double-nest
			# silently made every emoji lookup miss and read as 0. Found live via wave 12 of the
			# mouse-only campaign: a contract's ask resource showed 0 held via this verb while the
			# real economy (read through QuestBoard's own get_resource()) held 567 of it.
			var rs_snap: Dictionary = _instrument.get_resource_snapshot() if _instrument else {}
			result["resources"] = rs_snap.get("resources", {})
			result["ordered"] = rs_snap.get("ordered", [])

		"policy_snapshot":
			var include_offers = bool(cmd.get("include_offers", true))
			var include_grid = bool(cmd.get("include_grid", true))
			result["policy_snapshot"] = _get_policy_snapshot(include_offers, include_grid)

		"add_resource":
			var emoji = str(cmd.get("emoji", ""))
			var amount = int(cmd.get("amount", 0))
			if not _allow_rig_resource_injection():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "rig_resource_injection_disabled"}
			else:
				result["added"] = bool(_instrument.add_resource(emoji, amount, "rig_add").get("ok", false))

		"set_resource":
			var emoji = str(cmd.get("emoji", ""))
			var amount = int(cmd.get("amount", 0))
			if not _allow_rig_resource_injection():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "rig_resource_injection_disabled"}
			else:
				result["set"] = bool(_instrument.set_resource(emoji, amount, "rig_set").get("ok", false))

		"grant_standing":
			# Test-only: apply faction standing deltas directly through
			# Farm.apply_standing_deltas, bypassing the market/delivery grind.
			# Mirrors consume_berry — quest readiness (state_predicates) and
			# flag predicates both read farm.faction_standings live, so tests
			# that need a specific access/trust level don't have to replay N
			# kept contracts (2026-08-17 campaign reorder moved several arc
			# quests, e.g. village_stirs/spring_connects, onto standing gates).
			var gs_faction: String = str(cmd.get("faction", ""))
			var gs_deltas = cmd.get("deltas", {})
			if not _allow_rig_resource_injection():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "rig_resource_injection_disabled"}
			elif _farm == null or gs_faction == "" or not (gs_deltas is Dictionary) or gs_deltas.is_empty():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "bad_args"}
			else:
				_farm.apply_standing_deltas(gs_faction, gs_deltas)
				var gs_standing = _farm.get_or_create_standing(gs_faction)
				result["standing"] = gs_standing.to_dict()

		"resource_mutations":
			var limit = int(cmd.get("limit", 40))
			result["mutations"] = _instrument.get_recent_resource_mutations(limit)

		"grid_snapshot":
			result["grid"] = _instrument.get_grid_snapshot() if _instrument else {}

		"biome_positions":
			var biome_name = str(cmd.get("biome", ""))
			result["biome"] = biome_name
			result["positions"] = _instrument.get_biome_positions(biome_name) if _instrument else []

		"active_quests":
			var full = bool(cmd.get("full", false))
			var active = _instrument.get_active_quests() if _instrument else []
			if not (active is Array):
				active = []
			result["quests"] = active if full else _slim_active_quests(active)

		"story_offers":
			# Pending story arc-quest offers (separate from market offers).
			var sqm = _resolve_quest_manager()
			result["story_offers"] = sqm.get_story_offers() if sqm and sqm.has_method("get_story_offers") else []

		"quest_ledger":
			# Persistent quest ledger (save v6): actives + history + id counter —
			# lets probes assert the Commitments board and contract History
			# survive a save/load roundtrip (quest_state persistence).
			var ql_qm = _resolve_quest_manager()
			if ql_qm == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quest_manager"}
			else:
				result["active"] = _slim_active_quests(ql_qm.active_quests.values())
				result["completed"] = _slim_active_quests(ql_qm.completed_quests)
				result["failed"] = _slim_active_quests(ql_qm.failed_quests)
				result["next_quest_id"] = int(ql_qm.next_quest_id)

		"known_icons":
			var icons = _instrument.get_known_icons() if _instrument else []
			result["icons"] = icons if icons is Array else []

		"atom_diversity":
			# Distinct atom emojis across all loaded biomes + per-biome breakdown — used to
			# calibrate village_identity's atom_diversity_gte threshold empirically.
			if _farm == null or _farm.grid == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_grid"}
			else:
				var ad_seen: Dictionary = {}
				var ad_per: Dictionary = {}
				for ad_name in _farm.grid.get_biome_names():
					var ad_b = _farm.grid.get_biome(str(ad_name))
					if ad_b == null or not ("quantum_computer" in ad_b) or ad_b.quantum_computer == null or ad_b.quantum_computer.register_map == null:
						continue
					var ad_keys = ad_b.quantum_computer.register_map.coordinates.keys()
					ad_per[str(ad_name)] = ad_keys.size()
					for ad_atom in ad_keys:
						ad_seen[str(ad_atom)] = true
				result["distinct"] = ad_seen.size()
				result["atoms"] = ad_seen.keys()
				result["per_biome"] = ad_per

		"confirm_state":
			# Read QII._confirm_pending so a rig driver can see whether a destructive
			# verb (Cull/Trim/Break) armed its Q→F confirm chord, and the active biome.
			var ci = _shell.instrument_input if _shell and "instrument_input" in _shell else null
			result["pending"] = (ci._confirm_pending.duplicate() if ci != null and "_confirm_pending" in ci and ci._confirm_pending != null else {})
			var cf_abm = get_root().get_node_or_null("/root/ActiveBiomeManager")
			result["active_biome"] = str(cf_abm.get_active_biome()) if cf_abm and cf_abm.has_method("get_active_biome") else ""
			result["current_frame"] = str(ToolConfig.get_current_frame()) if ToolConfig else ""

		"story_chatter":
			# Read-only: the last N biome lines and faction lines, each carrying its
			# glyph-language sentence (docs/GLYPH_LANGUAGE.md). Rendering never measures.
			var sc_engine = get_root().get_node_or_null("/root/StoryEngine")
			var sc_n: int = int(cmd.get("n", 8))
			result["chatter"] = sc_engine.recent_chatter(sc_n) if sc_engine != null and sc_engine.has_method("recent_chatter") else []
			result["faction_lines"] = sc_engine.voices.recent(sc_n) if sc_engine != null and "voices" in sc_engine and sc_engine.voices != null else []

		"story_flags":
			var farm = _farm
			if farm == null:
				result["flags_fired"] = {}
				result["story_log"] = []
			else:
				result["flags_fired"] = farm.story_flags_fired.duplicate() if "story_flags_fired" in farm else {}
				result["story_log"] = farm.story_log.duplicate(true) if "story_log" in farm else []

		"toast":
			# Fire a hint toast through the real shell path (z-layering / visual QA).
			if _shell == null or not _shell.has_method("show_hint"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_shell"}
			else:
				_shell.show_hint(str(cmd.get("text", "rig test toast")), int(cmd.get("importance", 2)),
						"", str(cmd.get("route", "")))
				result["shown"] = true

		"bubble_state":
			if int(cmd.get("settle_frames", 0)) > 0:
				await _wait_settle_frames(int(cmd["settle_frames"]))
			# Read-only: per-plot bubble visibility (reveal-on-first-touch) + the farm's
			# persisted revealed set. Drives automated asserts for the attendance reveal.
			# Renderer-agnostic: the 2D force graph exposes quantum_nodes_by_grid_pos; the 3D
			# field exposes rig_bubble_state(). Exactly one renderer is live. Prefer the 2D
			# node if present (default), else fall through to the 3D field's rig surface.
			var bs_fg: Node = null
			var bs_field3d: Node = null
			var bs_field_paths: Array = []
			var bs_stack: Array = [get_root()]
			while not bs_stack.is_empty():
				var bs_n: Node = bs_stack.pop_back()
				for bs_ch in bs_n.get_children():
					bs_stack.push_back(bs_ch)
				if "quantum_nodes_by_grid_pos" in bs_n:
					bs_fg = bs_n
					break
				if bs_n.has_method("rig_bubble_state"):
					bs_field_paths.append(str(bs_n.get_path()))
					if bs_field3d == null:
						bs_field3d = bs_n
			if bs_fg == null and bs_field3d == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_force_graph"}
			else:
				var bs_bubbles: Array = []
				var bs_visible := 0
				if bs_fg != null:
					var bs_by_pos: Dictionary = bs_fg.quantum_nodes_by_grid_pos
					for bs_pos in bs_by_pos:
						var bs_node = bs_by_pos[bs_pos]
						if bs_node == null:
							continue
						var bs_vis: bool = bool(bs_node.visible)
						if bs_vis:
							bs_visible += 1
						bs_bubbles.append({
							"pos": [bs_pos.x, bs_pos.y], "visible": bs_vis, "attended": bs_node.terminal != null,
							"biome": str(bs_node.biome_name), "register_id": int(bs_node.register_id),
							"axis": "%s%s" % [str(bs_node.emoji_north), str(bs_node.emoji_south)],
							"screen_pos": [int(bs_node.position.x), int(bs_node.position.y)],
						})
				else:
					bs_bubbles = bs_field3d.rig_bubble_state()
					for bs_bb in bs_bubbles:
						if bool(bs_bb.get("visible", false)):
							bs_visible += 1
					# WHICH biome the field is drawing, vs which one the player is
					# standing in. bubble_count alone cannot tell "empty field" from
					# "field showing the wrong country" — #519 hid behind exactly that.
					if bs_field3d.has_method("rig_field_status"):
						var bs_fs: Dictionary = bs_field3d.rig_field_status()
						bs_fs["nodes"] = bs_field_paths
						result["field"] = bs_fs
				result["bubbles"] = bs_bubbles
				result["bubble_count"] = bs_bubbles.size()
				result["visible_count"] = bs_visible
				# Resolve the farm live — _farm goes stale across a load_game restart.
				var bs_gsm = get_root().get_node_or_null("GameStateManager")
				var bs_farm = bs_gsm.get_active_farm() if (bs_gsm and bs_gsm.has_method("get_active_farm")) else _farm
				var bs_revealed: Array = []
				if bs_farm != null and is_instance_valid(bs_farm) and "revealed_plots" in bs_farm:
					for bs_rp in bs_farm.revealed_plots:
						bs_revealed.append([bs_rp.x, bs_rp.y])
				result["revealed_plots"] = bs_revealed

		"tap":
			# {pos: [x,y]} resolves a plot's live center. {screen: [x,y]} uses
			# field-local coordinates. Optional touch=true exercises mouse emulation;
			# drag_to=[x,y] sends a mouse move before release. button="left"|"right"|
			# "middle" picks the mouse button (default left); hold_ms=N keeps the button
			# down N real milliseconds before release (a hold is 500 ms or more).
			var tap_screen := Vector2(-1, -1)
			if cmd.has("screen"):
				var ts: Array = cmd["screen"]
				if ts.size() == 2:
					tap_screen = Vector2(float(ts[0]), float(ts[1]))
			elif cmd.has("pos"):
				var tp: Array = cmd["pos"]
				# Renderer-agnostic grid_pos → screen: 2D reads the node's live position; the
				# 3D field unprojects its orb via rig_screen_pos_for_grid(). Either way the
				# synthetic press+release below injects a real tap the live renderer handles.
				var tap_fg: Node = null
				var tap_field3d: Node = null
				var tap_stack: Array = [get_root()]
				while not tap_stack.is_empty():
					var tap_n: Node = tap_stack.pop_back()
					for tap_ch in tap_n.get_children():
						tap_stack.push_back(tap_ch)
					if "quantum_nodes_by_grid_pos" in tap_n:
						tap_fg = tap_n
						break
					if tap_field3d == null and tap_n.has_method("rig_screen_pos_for_grid"):
						tap_field3d = tap_n
				if tp.size() == 2:
					var tap_key := Vector2i(int(tp[0]), int(tp[1]))
					if tap_fg != null:
						var tap_node = tap_fg.quantum_nodes_by_grid_pos.get(tap_key)
						if tap_node != null:
							tap_screen = tap_node.position
					elif tap_field3d != null:
						tap_screen = tap_field3d.rig_screen_pos_for_grid(tap_key)
			if tap_screen.x < 0.0:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_tap_target"}
			else:
				# Press + release in the SAME frame: rig frames can exceed the
				# 300ms tap window under load, which would misclassify a
				# frame-separated press/release as a hold.
				var tap_vp: Viewport = get_root()
				var tap_shift := bool(cmd.get("shift", false))
				var tap_button := MOUSE_BUTTON_LEFT
				match str(cmd.get("button", "left")):
					"right":
						tap_button = MOUSE_BUTTON_RIGHT
					"middle":
						tap_button = MOUSE_BUTTON_MIDDLE
				var tap_hold_ms := int(cmd.get("hold_ms", 0))
				var drag_to: Array = cmd.get("drag_to", [])
				var end := Vector2(float(drag_to[0]), float(drag_to[1])) if drag_to.size() == 2 else tap_screen
				if bool(cmd.get("touch", false)):
					for pressed in [true, false]:
						var finger := InputEventScreenTouch.new()
						finger.pressed = pressed
						finger.position = tap_vp.get_stretch_transform() * tap_screen
						Input.parse_input_event(finger)
					Input.flush_buffered_events()
				else:
					for tap_pressed in [true, false]:
						if not tap_pressed and end != tap_screen:
							var motion := InputEventMouseMotion.new()
							motion.button_mask = MOUSE_BUTTON_MASK_LEFT
							motion.position = end
							motion.global_position = end
							motion.relative = end - tap_screen
							tap_vp.push_input(motion, true)
						var tap_ev := InputEventMouseButton.new()
						tap_ev.button_index = tap_button
						tap_ev.pressed = tap_pressed
						tap_ev.position = tap_screen if tap_pressed else end
						tap_ev.global_position = tap_ev.position
						tap_ev.shift_pressed = tap_shift
						tap_vp.push_input(tap_ev, true)
						if tap_pressed and tap_hold_ms > 0:
							var hold_t0 := Time.get_ticks_msec()
							while Time.get_ticks_msec() - hold_t0 < tap_hold_ms:
								await process_frame
				await _wait_settle_frames(int(cmd.get("settle_frames", 8)))
				result["tapped"] = [int(tap_screen.x), int(tap_screen.y)]

		"scroll":
			# Synthetic mouse-wheel scroll at a screen point — injects a REAL
			# InputEventMouseButton (WHEEL_DOWN/WHEEL_UP) through the viewport, the
			# same event a ScrollContainer's default input handling reacts to.
			# {screen: [x,y], notches: N} — N>0 scrolls down, N<0 scrolls up.
			var scroll_screen := Vector2(-1, -1)
			if cmd.has("screen"):
				var ss: Array = cmd["screen"]
				if ss.size() == 2:
					scroll_screen = Vector2(float(ss[0]), float(ss[1]))
			if scroll_screen.x < 0.0:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_scroll_target"}
			else:
				var notches := int(cmd.get("notches", 3))
				var wheel_button := MOUSE_BUTTON_WHEEL_DOWN if notches >= 0 else MOUSE_BUTTON_WHEEL_UP
				var scroll_vp: Viewport = get_root()
				for _i in range(abs(notches)):
					for scroll_pressed in [true, false]:
						var scroll_ev := InputEventMouseButton.new()
						scroll_ev.button_index = wheel_button
						scroll_ev.pressed = scroll_pressed
						scroll_ev.position = scroll_screen
						scroll_ev.global_position = scroll_screen
						if scroll_vp:
							scroll_vp.push_input(scroll_ev, true)
				await _wait_settle_frames(int(cmd.get("settle_frames", 8)))
				result["scrolled"] = [int(scroll_screen.x), int(scroll_screen.y)]

		"ui_stack":
			# Read-only: the live overlay stack (names bottom→top) + per-entry
			# visibility. The degradation forensics view: ghosts show up as
			# invisible entries above the PlayBase sentinel.
			var us_shell = InstrumentLocator.resolve_player_shell(get_root())
			if us_shell == null or not ("overlay_stack" in us_shell) or us_shell.overlay_stack == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_overlay_stack"}
			else:
				var us_entries: Array = []
				for ov in us_shell.overlay_stack.overlay_stack:
					us_entries.append({
						"name": str(ov.name),
						"visible": bool(ov.is_visible_in_tree()) if ov is Control else false,
						"has_handle_action": ov.has_method("handle_action"),
					})
				result["stack"] = us_entries
				result["size"] = us_entries.size()

		"guide_step":
			# Read-only: what the guidance resolver says now (Core/Campaign/Guide.gd)
			# — the live beat, its next step, the keys and why. The banner shows
			# this text; probes and tests read the structure.
			var gs_guide = load("res://Core/Campaign/Guide.gd")
			var gs_step: Dictionary = gs_guide.next_step()
			var gs_beat: Dictionary = gs_guide.live_beat()
			result["step"] = gs_step
			result["live_beat"] = str(gs_beat.get("source_flag", ""))
			result["live_status"] = str(gs_beat.get("status", ""))
			result["tutorial_step"] = load("res://UI/Core/UIProgression.gd").current_tutorial_step()
			result["explain"] = gs_guide.explain()
			gs_guide.next_step()
			result["trace"] = gs_guide.trace.duplicate()
			# Where the player is on the UI graph, and every visible toast that
			# names keys but was raised on another surface (should be none:
			# HintToast collapses those when the player moves).
			var gs_sg = load("res://Core/Campaign/SurfaceGraph.gd")
			var gs_here := str(gs_sg.current())
			result["surface"] = gs_here
			var gs_stale: Array = []
			var gs_stack = get_root().find_child("HintToastStack", true, false)
			if gs_stack != null:
				for gs_t in gs_stack.get_children():
					if gs_t is CanvasItem and (gs_t as CanvasItem).visible and gs_t.has_method("_names_keys") \
							and "_raw_bbcode" in gs_t and bool(gs_t._names_keys(str(gs_t._raw_bbcode))) \
							and str(gs_t.get("_surface_at_raise")) != gs_here and not bool(gs_t.get("_flattened") if "_flattened" in gs_t else false):
						gs_stale.append(str(gs_t._raw_bbcode).left(120))
			result["stale_toasts"] = gs_stale
			# What Q/E/R/F actually do on the field right now (the chip resolver
			# the dispatcher consults), so a probe can check a line's verb names
			# against what its key will fire.
			var gs_chips := {}
			var gs_qiis := get_nodes_in_group("quantum_instrument_input")
			if not gs_qiis.is_empty() and gs_here.begins_with("field"):
				var gs_qii = gs_qiis[0]
				var gs_frame := str(ToolConfig.get_current_frame())
				var gs_ctx = gs_qii._build_chip_context() if gs_qii.has_method("_build_chip_context") else null
				for gs_k in ["Q", "E", "R", "F"]:
					var gs_a = ChipResolverRegistry.resolve(ToolConfig.get_action(gs_frame, gs_k), gs_ctx)
					gs_chips[gs_k] = {"action": str(gs_a.get("action", "")), "label": str(gs_a.get("label", ""))}
			result["chips"] = gs_chips
			result["hat"] = str(ToolConfig.get_current_frame())

		"overlay_text":
			# Read-only: every visible Label/RichTextLabel under a named node
			# (default: whole tree). The text-lie detector — asserts what the
			# player actually READS, not what state claims. Optional "under"
			# narrows to a node name (e.g. "ControlsOverlay").
			var ot_under := str(cmd.get("under", ""))
			var ot_root: Node = get_root()
			if ot_under != "":
				ot_root = _find_named(get_root(), ot_under)
			if ot_root == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "node_not_found", "under": ot_under}
			else:
				var ot_lines: Array = []
				_collect_visible_text(ot_root, ot_lines)
				result["lines"] = ot_lines
				result["count"] = ot_lines.size()

		"hover_probe":
			# Diagnostic: who would receive a click at screen point [x, y]?
			# Sends a mouse-motion there and reads the viewport's hovered
			# control — the ground truth of GUI picking (which ignores
			# z_index, so "drawn on top" and "gets the click" can disagree).
			var hp_pos := Vector2(float(cmd.get("x", 0)), float(cmd.get("y", 0)))
			var hp_vp = get_root()
			var hp_motion := InputEventMouseMotion.new()
			hp_motion.position = hp_pos
			hp_motion.global_position = hp_pos
			hp_vp.push_input(hp_motion, true)
			await process_frame
			var hp_hover: Control = hp_vp.gui_get_hovered_control()
			if hp_hover == null:
				result["hovered"] = ""
			else:
				result["hovered"] = str(hp_hover.name)
				result["hovered_path"] = str(hp_hover.get_path())
				result["hovered_filter"] = int(hp_hover.mouse_filter)

		"plot_glance":
			# PLAYER-PARITY read: what the bubble field shows a sighted player,
			# for text seats (headless has no bubbles — L1e walled blind on
			# focus). Per assigned plot: its ring key, revealed?, measured?,
			# focused?. NO registers, NO scores, NO fog-piercing — an
			# unrevealed plot shows only that it is unattended, exactly like
			# the empty space a headed player sees.
			var pg_gsm = get_root().get_node_or_null("GameStateManager")
			var pg_farm = pg_gsm.get_active_farm() if (pg_gsm and pg_gsm.has_method("get_active_farm")) else _farm
			var pg_grid = pg_farm.grid if pg_farm else null
			if pg_grid == null or not pg_grid.has_method("get_plot_biome_assignments"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_grid"}
			else:
				var pg_revealed: Dictionary = {}
				if "revealed_plots" in pg_farm:
					for pg_rp in pg_farm.revealed_plots:
						pg_revealed[pg_rp] = true
				# Focus comes from the DISPATCH authority itself: QII's
				# build_chip_context ("what a chip shows is exactly what its
				# key fires" — including the sticky last-selected law). Asking
				# anything else would let glance and dispatch disagree.
				var pg_qii: Node = null
				var pg_stack: Array = [get_root()]
				while not pg_stack.is_empty():
					var pg_n: Node = pg_stack.pop_back()
					for pg_ch in pg_n.get_children():
						pg_stack.push_back(pg_ch)
					if pg_n.has_method("build_chip_context"):
						pg_qii = pg_n
						break
				var pg_focus_col: int = -1
				var pg_focus_biome := ""
				if pg_qii:
					var pg_ctx = pg_qii.build_chip_context()
					if pg_ctx and pg_ctx.has_focused_qubit():
						pg_focus_col = int(pg_ctx.qubit_index)
						var pg_cb = pg_qii._get_current_biome()
						pg_focus_biome = BiomeBase.type_name(pg_cb) if pg_cb else ""
				var pg_keys := "GHJKL;"
				var pg_checked := {}
				if pg_qii and ("_instrument" in pg_qii) and pg_qii._instrument \
						and ("checked_plots" in pg_qii._instrument):
					for pg_cpos in pg_qii._instrument.checked_plots:
						pg_checked[pg_cpos] = true
				var pg_rows: Array = []
				var pg_assignments: Dictionary = pg_grid.get_plot_biome_assignments()
				var pg_positions: Array = pg_assignments.keys()
				pg_positions.sort()
				for pg_pos in pg_positions:
					var pg_plot = pg_grid.get_plot(pg_pos)
					var pg_col := int(pg_pos.x)
					var pg_bname := str(pg_assignments[pg_pos])
					var pg_is_revealed: bool = pg_revealed.has(pg_pos)
					var pg_row := {
						"key": pg_keys[pg_col] if pg_col < pg_keys.length() else "?",
						# The tile's grid position — what `tap {pos:[x,y]}` aims at.
						# Fog-safe: this is WHERE the tile sits, which a sighted
						# player reads straight off the rack; it says nothing about
						# what the plot holds. Without it a MOUSE-only driver can
						# only aim at bubbles that are already revealed, so it has
						# no way to click the very first plot — which is exactly
						# where a mouse-only literalist leg stalled.
						"pos": [int(pg_pos.x), int(pg_pos.y)],
						"biome": pg_bname,
						"revealed": pg_is_revealed,
						"attended": (pg_plot.terminal != null and bool(pg_plot.terminal.is_bound)) if pg_plot else false,
						"focused": pg_col == pg_focus_col and pg_bname == pg_focus_biome,
						"checked": pg_checked.has(pg_pos),
					}
					# A revealed bubble wears its word (🦅/🐇 on its face) — the
					# glyphs tell a player WHERE a resource lives. Fog-honest:
					# unrevealed plots stay wordless, same as headed empty space.
					var pg_biome = pg_grid.get_biome(pg_bname)
					if pg_is_revealed and pg_biome and pg_biome.viz_cache and pg_biome.viz_cache.has_metadata():
						var pg_axis: Dictionary = pg_biome.viz_cache.get_axis(pg_col)
						if pg_axis and not pg_axis.is_empty():
							pg_row["axis"] = "%s%s" % [str(pg_axis.get("north", "")), str(pg_axis.get("south", ""))]
							# The bubble also wears its STATE (size/tint = weight toward
							# the north glyph): north_pct says how a HOLD is going. L3c
							# held the lamp BLIND — lantern_teaching fired with zero
							# state feedback in text. Fog-honest: revealed plots only.
							var pg_bloch: Dictionary = pg_biome.viz_cache.get_bloch(pg_col)
							if not pg_bloch.is_empty():
								pg_row["north_pct"] = snappedf(float(pg_bloch.get("p0", 0.0)), 0.01)
					# A column past the biome's registers renders NO bubble headed
					# — that gap is the PLANT target (Icon hat R opens the picker
					# there). Text seats walled hunting it invisible (L2).
					var pg_nq: int = pg_biome.quantum_computer.register_map.num_qubits \
						if (pg_biome and pg_biome.quantum_computer and pg_biome.quantum_computer.register_map) else 0
					if pg_col >= pg_nq:
						pg_row["empty"] = true
					pg_rows.append(pg_row)
				result["plots"] = pg_rows

		"plot_register_map":
			# Diagnostic: per assigned plot, compare what the DISPLAY renders
			# (register = grid column, the plot_idx ≡ register_id law in
			# QuantumForceGraph._ensure_register_bubbles) with what the GATE
			# path would hit (GateActionHandler._resolve_biome_register).
			# Any row where display != gate is a druid wrong-target bug.
			var prm_grid = _farm.grid if _farm else null
			if prm_grid == null or not prm_grid.has_method("get_plot_biome_assignments"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_grid"}
			else:
				var prm_rows: Array = []
				var prm_assignments: Dictionary = prm_grid.get_plot_biome_assignments()
				var prm_keys: Array = prm_assignments.keys()
				prm_keys.sort()
				for prm_pos in prm_keys:
					var prm_bname := str(prm_assignments[prm_pos])
					var prm_biome = prm_grid.get_biome(prm_bname)
					var prm_nq: int = prm_biome.viz_cache.get_num_qubits() if prm_biome and prm_biome.viz_cache and prm_biome.viz_cache.has_metadata() else -1
					# Display law: bounded column — a slot beyond the biome's qubits
					# renders NO bubble (build_register_node returns null), which the
					# resolver mirrors as -1. agrees==true means bubble and gate can
					# never point at different qubits (both -1 = both refuse = agree).
					var prm_display_reg: int = int(prm_pos.x) if prm_nq > 0 and int(prm_pos.x) < prm_nq else -1
					var prm_axis: Dictionary = prm_biome.viz_cache.get_axis(prm_display_reg) if prm_nq > 0 and prm_display_reg < prm_nq else {}
					var prm_res: Dictionary = GateActionHandler._resolve_biome_register(_farm, prm_pos)
					var prm_gate_reg: int = int(prm_res.get("register_id", -1))
					var prm_gate_axis: Dictionary = prm_biome.viz_cache.get_axis(prm_gate_reg) if prm_nq > 0 and prm_gate_reg >= 0 and prm_gate_reg < prm_nq else {}
					var prm_plot = prm_grid.get_plot(prm_pos)
					prm_rows.append({
						"pos": [prm_pos.x, prm_pos.y],
						"biome": prm_bname,
						"num_qubits": prm_nq,
						"display_register": prm_display_reg,
						"display_axis": prm_axis,
						"gate_register": prm_gate_reg,
						"gate_axis": prm_gate_axis,
						"gate_biome": BiomeBase.type_name(prm_res.get("biome")) if prm_res.get("biome") else "",
						"plot_active": prm_plot.is_active() if prm_plot else false,
						"has_terminal": prm_plot.has_terminal() if prm_plot else false,
						"agrees": prm_gate_reg == prm_display_reg,
					})
				result["rows"] = prm_rows

		"dispatch_ledger":
			# Read-only: QII's dispatch forensics ring — one {frame, action,
			# success} entry per _run_action execution. The exactly-once probe
			# contract: N inputs → N entries; two same-action entries on one
			# frame = the double-fire signature. Pass clear=true to reset
			# between probe steps.
			var dl_qii = _shell.instrument_input if _shell and "instrument_input" in _shell else null
			if dl_qii == null or not ("dispatch_ledger" in dl_qii):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_instrument_input"}
			else:
				result["ledger"] = dl_qii.dispatch_ledger.duplicate(true)
				result["count"] = dl_qii.dispatch_ledger.size()
				if bool(cmd.get("clear", false)):
					dl_qii.dispatch_ledger.clear()

		"hint_ledger":
			# Read-only: every PlayerShell.show_hint call since the last clear,
			# {text, importance}, oldest first (importance < 2 is never drawn).
			# clear=true resets it. The key/click parity check reads this.
			if _shell == null or not ("hint_ledger" in _shell):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_shell"}
			else:
				result["entries"] = _shell.hint_ledger.duplicate(true)
				if bool(cmd.get("clear", false)):
					_shell.hint_ledger.clear()

		"parity_state":
			# Read-only: the UI state a key/click pair must start from — hat, mode,
			# biome, picked plot, pause, open menu. parity_reset puts it back.
			var ps_qii = _resolve_quantum_input()
			var ps_inst = ps_qii._instrument if ps_qii != null and ("_instrument" in ps_qii) else null
			var ps_abm = get_root().get_node_or_null("/root/ActiveBiomeManager")
			var ps_frame := str(ToolConfig.get_current_frame())
			result["frame"] = ps_frame
			result["mode"] = int(ToolConfig.get_frame_mode_index(ps_frame))
			result["biome"] = str(ps_abm.get_active_biome()) if ps_abm != null else ""
			result["plot_idx"] = int(ps_inst.current_plot_idx) if ps_inst != null else -1
			result["paused"] = bool(_shell.paused) if _shell != null and ("paused" in _shell) else false
			result["menu_open"] = bool(_shell._any_menu_open()) if _shell != null and _shell.has_method("_any_menu_open") else false
			# Farm-side progress a trigger can move (parity_reset cannot undo these).
			result["tutorial_step"] = load("res://UI/Core/UIProgression.gd").current_tutorial_step()
			var ps_gsm = get_root().get_node_or_null("GameStateManager")
			var ps_farm = ps_gsm.get_active_farm() if ps_gsm != null and ps_gsm.has_method("get_active_farm") else _farm
			result["flags_fired"] = ps_farm.story_flags_fired.size() if ps_farm != null and is_instance_valid(ps_farm) and "story_flags_fired" in ps_farm else 0

		"parity_reset":
			# Test support for the key/click parity check: put the UI back to a
			# parity_state snapshot {frame, mode, biome, plot_idx, paused}, then
			# forget everything said (toasts, ledgers, rate limits) so the next
			# trigger is heard alone. Never touches the farm itself — the caller
			# reloads a save when a trigger acted.
			var pr_qii = _resolve_quantum_input()
			var pr_inst = pr_qii._instrument if pr_qii != null and ("_instrument" in pr_qii) else null
			if pr_qii == null or pr_inst == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quantum_input"}
			else:
				if _shell.has_method("_close_all_menus"):
					_shell._close_all_menus()
				pr_qii._confirm_pending = {}
				pr_qii._close_submenu()
				pr_qii.set_multi_select_mode(false)
				pr_qii.clear_all_checks()
				var pr_abm = get_root().get_node_or_null("/root/ActiveBiomeManager")
				var pr_biome := str(cmd.get("biome", ""))
				if pr_abm != null and pr_biome != "" and str(pr_abm.get_active_biome()) != pr_biome:
					var pr_old := str(pr_abm.get_active_biome())
					pr_abm.set_active_biome(pr_biome)
					pr_qii._apply_biome_switch(pr_old, pr_biome, "rig")
				# "" is a real frame here (FRAME_NULL, no hat worn), so key on presence.
				var pr_frame := str(cmd.get("frame", ""))
				if cmd.has("frame") and str(ToolConfig.get_current_frame()) != pr_frame:
					pr_qii._select_frame_hat(pr_frame)
				var pr_mode := int(cmd.get("mode", -1))
				var pr_cur_frame := str(ToolConfig.get_current_frame())
				if pr_mode >= 0 and int(ToolConfig.get_frame_mode_index(pr_cur_frame)) != pr_mode:
					var pr_applied: int = ToolConfig.set_frame_mode(pr_cur_frame, pr_mode)
					if pr_applied >= 0:
						pr_qii._on_mode_changed(pr_cur_frame, pr_applied)
				var pr_plot := int(cmd.get("plot_idx", -1))
				var pr_here := str(pr_abm.get_active_biome()) if pr_abm != null else str(pr_inst.current_biome)
				if pr_plot >= 0:
					pr_qii._focus_plot(pr_plot, pr_here)
				else:
					pr_qii._tap_armed_pos = GridSentinel.INVALID_POSITION
					pr_inst.current_plot_idx = -1
					pr_qii.selection_changed.emit(-1, pr_here)
				if cmd.has("paused") and _shell.has_method("_set_global_paused"):
					_shell._set_global_paused(bool(cmd["paused"]))
				await _wait_settle_frames(int(cmd.get("settle_frames", 4)))
				# Last: silence. Everything above may have spoken.
				if _shell._hint_toast_stack != null:
					for pr_toast in _shell._hint_toast_stack.get_children():
						_shell._hint_toast_stack.remove_child(pr_toast)
						pr_toast.queue_free()
					_shell._sync_toast_stack_mouse()
				RefusalVoice.reset_rate_limit()
				load("res://UI/Core/UIProgression.gd").reset_redirect_cooldown()
				_shell._last_swallow_toast_ms = -10000
				_shell.hint_ledger.clear()
				pr_qii.dispatch_ledger.clear()

		"parity_targets":
			# Where a player clicks for each gameplay key right now, resolved fresh
			# from the live widgets (never cached): the QERF chips, the hat chips
			# (4-0), the mode chips (1/2/3), the biome rail orbs (TYUIOP), the plot
			# orbs/slots (GHJKL;) and the descend satellite (]). A key with no
			# entry has nothing on screen to click. {screen:[x,y]} for Controls
			# and rail/satellite meshes, {pos:[x,y]} for a plot (the tap verb
			# resolves its live centre). Mirrors mouse_seat's discovery, by data.
			var pt: Dictionary = {}
			var pt_abm_mgr = _shell.action_bar_manager if _shell != null and ("action_bar_manager" in _shell) else null
			var pt_center := func(c) -> Array:
				if c == null or not is_instance_valid(c) or not (c as Control).is_visible_in_tree():
					return []
				if (c as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE:
					return []
				var r: Rect2 = (c as Control).get_global_rect()
				if r.size.x <= 0.0 or r.size.y <= 0.0:
					return []
				return [int(r.position.x + r.size.x / 2.0), int(r.position.y + r.size.y / 2.0)]
			if pt_abm_mgr != null:
				var pt_row = pt_abm_mgr.get_action_row()
				if pt_row != null and "action_buttons" in pt_row:
					for pt_k in ["Q", "E", "R", "F"]:
						var pt_b = pt_row.action_buttons.get(pt_k)
						var pt_c: Array = pt_center.call(pt_b.container) if pt_b != null else []
						if not pt_c.is_empty():
							pt[pt_k] = {"screen": pt_c, "disabled": bool(pt_b.disabled),
									"label": str(pt_b.label.text)}
				var pt_tools = pt_abm_mgr.get_tool_row()
				if pt_tools != null and "_visible_frames" in pt_tools:
					for pt_i in range(pt_tools._visible_frames.size()):
						var pt_fr: String = pt_tools._visible_frames[pt_i]
						var pt_hat := ""
						for pt_hk in ToolConfig.HAT_KEY_TO_FRAME:
							if str(ToolConfig.HAT_KEY_TO_FRAME[pt_hk]) == pt_fr:
								pt_hat = str(pt_hk)
						if pt_hat != "" and pt_i < pt_tools.buttons.size():
							var pt_hc: Array = pt_center.call(pt_tools.buttons[pt_i].container)
							if not pt_hc.is_empty():
								pt[pt_hat] = {"screen": pt_hc, "label": pt_fr}
				var pt_modes = pt_abm_mgr.get_mode_row()
				if pt_modes != null and pt_modes.visible:
					for pt_m in range(pt_modes.buttons.size()):
						var pt_mc: Array = pt_center.call(pt_modes.buttons[pt_m].container)
						if not pt_mc.is_empty():
							pt[str(pt_m + 1)] = {"screen": pt_mc, "label": str(pt_modes.buttons[pt_m].get("tooltip", ""))}
			var pt_field: Node = null
			var pt_stack: Array = [get_root()]
			while not pt_stack.is_empty():
				var pt_n: Node = pt_stack.pop_back()
				for pt_ch in pt_n.get_children():
					pt_stack.push_back(pt_ch)
				if pt_n.has_method("rig_fractal_portals"):
					pt_field = pt_n
					break
			var pt_abm = get_root().get_node_or_null("/root/ActiveBiomeManager")
			if pt_field != null and pt_abm != null:
				var pt_orbs: Dictionary = {}
				for pt_p in pt_field.rig_portals():
					pt_orbs[str(pt_p.get("name", ""))] = pt_p
				var pt_letters: Array = ["T", "Y", "U", "I", "O", "P"]
				for pt_s in range(pt_letters.size()):
					var pt_bn := str(pt_abm.get_biome_for_slot(pt_s))
					if pt_bn != "" and pt_orbs.has(pt_bn):
						var pt_sp: Array = pt_orbs[pt_bn].get("screen_pos", [-1, -1])
						if int(pt_sp[0]) >= 0:
							pt[pt_letters[pt_s]] = {"screen": pt_sp, "label": pt_bn}
				var pt_status: Dictionary = pt_field.rig_field_status()
				var pt_plot_keys: Array = ["G", "H", "J", "K", "L", ";"]
				for pt_pl in pt_status.get("plots", []):
					var pt_x := int(pt_pl["pos"][0])
					if pt_x >= 0 and pt_x < pt_plot_keys.size() and float(pt_pl["screen_pos"][0]) >= 0.0:
						pt[pt_plot_keys[pt_x]] = {"pos": pt_pl["pos"], "label": str(pt_pl.get("key", ""))}
				var pt_here := str(pt_abm.get_active_biome())
				for pt_d in pt_field.rig_fractal_portals().get("descend", []):
					if str(pt_d.get("biome", "")) == pt_here:
						pt["]"] = {"screen": pt_d["screen_pos"], "label": "descend %d" % int(pt_d["register_id"])}
						break
			result["targets"] = pt

		"control_rect":
			# Mouse-probe helper: global rect + center of a named Control found
			# anywhere in the live tree. Prefers a visible match. Lets probes
			# tap real chips/buttons (tap screen=center) instead of hardcoding
			# screen coordinates that break on the next layout pass.
			#
			# Optional {"under": "AncestorName"} scopes the search to that
			# ancestor's subtree. Needed because every SelectionButtonRow
			# subclass (Tool/Biome/Menu) independently names its buttons
			# "SelectBtn_0".."SelectBtn_N" (SelectionButtonRow.gd:100) — an
			# unscoped search silently resolves to whichever row the DFS
			# happens to visit first, tapping the wrong button while
			# reporting success. That is exactly the "hit whatever it might"
			# failure mode a mouse-only rig driver must never reproduce.
			var cr_name := str(cmd.get("name", ""))
			var cr_under := str(cmd.get("under", ""))
			if cr_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_name"}
			else:
				var cr_root: Node = get_root()
				var cr_under_missing := false
				if cr_under != "":
					var cr_anchor_stack: Array = [get_root()]
					var cr_anchor: Node = null
					while not cr_anchor_stack.is_empty():
						var cr_an: Node = cr_anchor_stack.pop_back()
						for cr_ach in cr_an.get_children():
							cr_anchor_stack.push_back(cr_ach)
						if str(cr_an.name) == cr_under:
							cr_anchor = cr_an
							break
					if cr_anchor == null:
						cr_under_missing = true
					else:
						cr_root = cr_anchor
				if cr_under_missing:
					result = {"ok": false, "turn": turn_id, "action": action, "error": "under_not_found", "under": cr_under}
				else:
					var cr_match: Control = null
					var cr_stack: Array = [cr_root]
					while not cr_stack.is_empty():
						var cr_n: Node = cr_stack.pop_back()
						for cr_ch in cr_n.get_children():
							cr_stack.push_back(cr_ch)
						if cr_n is Control and str(cr_n.name) == cr_name:
							if (cr_n as Control).is_visible_in_tree():
								cr_match = cr_n
								break
							if cr_match == null:
								cr_match = cr_n  # invisible fallback; keep scanning for a visible one
					if cr_match == null:
						result = {"ok": false, "turn": turn_id, "action": action, "error": "control_not_found", "name": cr_name, "under": cr_under}
					else:
						var cr_rect: Rect2 = cr_match.get_global_rect()
						result["rect"] = [cr_rect.position.x, cr_rect.position.y, cr_rect.size.x, cr_rect.size.y]
						result["center"] = [int(cr_rect.position.x + cr_rect.size.x / 2.0), int(cr_rect.position.y + cr_rect.size.y / 2.0)]
						result["visible"] = cr_match.is_visible_in_tree()
						# Anchor/offset diagnostics: a zero-sized "rect" alone doesn't say WHY.
						# These caught a whole-app collapse (offsets baked to -window_size,
						# cancelling the anchor scaling back to zero) that "rect": [0,0,0,0]
						# on its own gave no way to root-cause. Cheap; kept permanently.
						result["local_size"] = [cr_match.size.x, cr_match.size.y]
						result["mouse_filter"] = int(cr_match.mouse_filter)
						result["anchors"] = [cr_match.anchor_left, cr_match.anchor_top, cr_match.anchor_right, cr_match.anchor_bottom]
						result["offsets"] = [cr_match.offset_left, cr_match.offset_top, cr_match.offset_right, cr_match.offset_bottom]

		"node_children":
			# Mouse-probe helper: direct children of a named node, with class +
			# visibility. Lets a probe discover the real, current child names
			# under a container (e.g. a SelectionButtonRow's "SelectBtn_N"
			# chips) instead of guessing indices/names ahead of a control_rect
			# call.
			var nc_name := str(cmd.get("name", ""))
			if nc_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_name"}
			else:
				var nc_stack: Array = [get_root()]
				var nc_match: Node = null
				while not nc_stack.is_empty():
					var nc_n: Node = nc_stack.pop_back()
					for nc_ch in nc_n.get_children():
						nc_stack.push_back(nc_ch)
					if str(nc_n.name) == nc_name:
						nc_match = nc_n
						break
				if nc_match == null:
					result = {"ok": false, "turn": turn_id, "action": action, "error": "node_not_found", "name": nc_name}
				else:
					var nc_children: Array = []
					for nc_ch2 in nc_match.get_children():
						nc_children.append({
							"name": str(nc_ch2.name),
							"class": nc_ch2.get_class(),
							"visible": nc_ch2.is_visible_in_tree() if nc_ch2 is CanvasItem else true,
						})
					result["children"] = nc_children

		"clickables":
			# Mouse-parity helper: every VISIBLE button-like Control currently on
			# screen, with the global-rect centre a tap should aim at.
			#
			# Parity-safe by construction: this reports what a sighted player can
			# see and click, nothing more. It exists because a mouse-only driver
			# otherwise has to GUESS node names ahead of control_rect — and a
			# guessed name that resolves to the wrong row is exactly the
			# "hit whatever it might" failure mode this campaign forbids.
			#
			# `label` carries the chip's own visible text where it has one, so a
			# persona can choose by what it reads rather than by node name.
			var ck_out: Array = []
			var ck_stack: Array = [get_root()]
			while not ck_stack.is_empty():
				var ck_n: Node = ck_stack.pop_back()
				for ck_ch in ck_n.get_children():
					ck_stack.push_back(ck_ch)
				if not (ck_n is Control):
					continue
				var ck_c: Control = ck_n
				if not ck_c.is_visible_in_tree():
					continue
				# MOUSE_FILTER_IGNORE cannot receive a click at all — listing it
				# would promise a tap that silently does nothing.
				if ck_c.mouse_filter == Control.MOUSE_FILTER_IGNORE:
					continue
				# Most of this game's chrome is NOT a Button: tabs, chips and rows
				# are Labels made clickable by ClickWire.attach(), which connects
				# gui_input. Filtering on `is BaseButton` alone reported ZERO
				# clickables on a screen full of them, so ask the real question —
				# is anything listening for a click here?
				if not (ck_c is BaseButton or ck_c.gui_input.get_connections().size() > 0):
					continue
				var ck_rect: Rect2 = ck_c.get_global_rect()
				if ck_rect.size.x <= 0.0 or ck_rect.size.y <= 0.0:
					continue
				var ck_label := ""
				if "text" in ck_c:
					ck_label = str(ck_c.get("text"))
				if ck_label == "" and "tooltip_text" in ck_c:
					ck_label = str(ck_c.tooltip_text)
				if ck_label == "":
					# A wired container (a row, a card) usually carries its words in
					# child Labels — report those so a persona can pick by what it
					# reads, the way a player does.
					var ck_kids: Array = []
					var ck_kstack: Array = [ck_c]
					while not ck_kstack.is_empty() and ck_kids.size() < 4:
						var ck_k: Node = ck_kstack.pop_back()
						for ck_kc in ck_k.get_children():
							ck_kstack.push_back(ck_kc)
						if ck_k != ck_c and ck_k is Label and (ck_k as Label).is_visible_in_tree():
							var ck_t := str((ck_k as Label).text).strip_edges()
							if ck_t != "":
								ck_kids.append(ck_t)
						elif ck_k != ck_c and ck_k is RichTextLabel \
								and (ck_k as RichTextLabel).is_visible_in_tree():
							# HintToast carries its message in a RichTextLabel;
							# without this branch a routed "tap here" toast listed
							# as an unlabeled panel, and blind seats couldn't
							# connect the screen text to the clickable (playtest
							# 2026-08-24: both seats' toast clicks hit the field).
							var ck_rt := str((ck_k as RichTextLabel).get_parsed_text()).strip_edges()
							if ck_rt != "":
								ck_kids.append(ck_rt)
					ck_label = " ".join(ck_kids)
				ck_out.append({
					"name": str(ck_c.name),
					"parent": str(ck_c.get_parent().name) if ck_c.get_parent() else "",
					"class": ck_c.get_class(),
					"label": ck_label,
					"disabled": bool(ck_c.disabled) if ck_c is BaseButton else false,
					"center": [int(ck_rect.position.x + ck_rect.size.x / 2.0),
						int(ck_rect.position.y + ck_rect.size.y / 2.0)],
					"rect": [int(ck_rect.position.x), int(ck_rect.position.y),
						int(ck_rect.size.x), int(ck_rect.size.y)],
				})
			result["clickables"] = ck_out
			result["count"] = ck_out.size()

		"ui_lint_dump":
			# Read-only input for tools/ui_lint.py: every VISIBLE Control with its
			# rect, drawn text, effective font size and whether a click can land on it.
			# `clickables` only lists the clickable ones; the lint also needs plain
			# labels (tiny text, tofu strings, overlaps), so this walks them all.
			# Same Control-walk as `clickables`; text/size read the way the node draws.
			var ul_out: Array = []
			var ul_stack: Array = [get_root()]
			while not ul_stack.is_empty():
				var ul_n: Node = ul_stack.pop_back()
				for ul_ch in ul_n.get_children():
					ul_stack.push_back(ul_ch)
				if not (ul_n is Control):
					continue
				var ul_c: Control = ul_n
				if not ul_c.is_visible_in_tree():
					continue
				var ul_rect: Rect2 = ul_c.get_global_rect()
				if ul_rect.size.x <= 0.0 or ul_rect.size.y <= 0.0:
					continue
				# What a player can actually see: intersect with every clipping ancestor
				# (ScrollContainer etc.), so scrolled-away rows are not "off-screen".
				var ul_vis: Rect2 = ul_rect
				var ul_anc: Node = ul_c.get_parent()
				while ul_anc != null and ul_vis.size.x > 0.0 and ul_vis.size.y > 0.0:
					if ul_anc is Control and (ul_anc as Control).clip_contents:
						ul_vis = ul_vis.intersection((ul_anc as Control).get_global_rect())
					ul_anc = ul_anc.get_parent()
				var ul_text := ""
				if ul_c is RichTextLabel:
					ul_text = str((ul_c as RichTextLabel).get_parsed_text())
				elif ul_c is Label or ul_c is BaseButton or ul_c is LineEdit:
					ul_text = str(ul_c.get("text"))
				var ul_size := 0
				if ul_text != "":
					ul_size = ul_c.get_theme_font_size("font_size") if not (ul_c is RichTextLabel) \
						else ul_c.get_theme_font_size("normal_font_size")
				var ul_ck: bool = ul_c.mouse_filter != Control.MOUSE_FILTER_IGNORE \
					and (ul_c is BaseButton or ul_c.gui_input.get_connections().size() > 0)
				ul_out.append({
					"path": str(ul_c.get_path()),
					"class": ul_c.get_class(),
					"rect": [ul_rect.position.x, ul_rect.position.y, ul_rect.size.x, ul_rect.size.y],
					"clipped_out": ul_vis.size.x <= 0.0 or ul_vis.size.y <= 0.0,
					"vis_rect": [ul_vis.position.x, ul_vis.position.y, maxf(ul_vis.size.x, 0.0), maxf(ul_vis.size.y, 0.0)],
					"text": ul_text,
					"font_size": ul_size,
					"interactive": ul_ck,
					"disabled": bool(ul_c.disabled) if ul_c is BaseButton else false,
				})
			var ul_vp := get_root().get_visible_rect().size
			result["viewport"] = [ul_vp.x, ul_vp.y]
			result["controls"] = ul_out
			result["count"] = ul_out.size()

		"biome_slots":
			# Read-only: the TYUIOP slot → biome mapping. grid_snapshot lists biomes in a
			# different (sorted) order, so a driver must use THIS to press the right biome key.
			# Each slot also carries `orb_center` — the live screen point of that biome's rail
			# orb (the 3D field's portal rail, the MOUSE path to a biome switch; the rail is
			# 3D meshes, so the Control-walking `clickables` verb cannot list it by design).
			# `portals` appends any non-slot orbs (fractal children). orb_center is absent for
			# the ACTIVE biome (its orb leaves the rail) and for a slot with no live orb.
			var bsl_abm = get_root().get_node_or_null("/root/ActiveBiomeManager")
			if bsl_abm == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_active_biome_manager"}
			else:
				var bsl_orbs: Dictionary = {}
				var bsl_extra: Array = []
				var bsl_stack: Array = [get_root()]
				while not bsl_stack.is_empty():
					var bsl_n: Node = bsl_stack.pop_back()
					for bsl_ch in bsl_n.get_children():
						bsl_stack.push_back(bsl_ch)
					if bsl_n.has_method("rig_portals"):
						for bsl_p in bsl_n.rig_portals():
							bsl_orbs[str(bsl_p.get("name", ""))] = bsl_p
						break
				var bsl_slots: Array = []
				var n_slots: int = InputBindingRegistry.get_biome_keys().size()
				for si in range(n_slots):
					var bn := str(bsl_abm.get_biome_for_slot(si)) if bsl_abm.has_method("get_biome_for_slot") else ""
					var sk := str(bsl_abm.get_slot_key(si)) if bsl_abm.has_method("get_slot_key") else ""
					if bn != "":
						var bsl_row := {"slot": si, "key": sk, "biome": bn}
						if bsl_orbs.has(bn):
							bsl_row["orb_center"] = bsl_orbs[bn].get("screen_pos", [-1, -1])
							bsl_row["orb_placeholder"] = bool(bsl_orbs[bn].get("placeholder", false))
						bsl_slots.append(bsl_row)
				for bsl_nm in bsl_orbs.keys():
					var bsl_in_slot := false
					for bsl_row2 in bsl_slots:
						if str(bsl_row2.get("biome", "")) == str(bsl_nm):
							bsl_in_slot = true
							break
					if not bsl_in_slot:
						bsl_extra.append(bsl_orbs[bsl_nm])
				result["slots"] = bsl_slots
				if not bsl_extra.is_empty():
					result["portals"] = bsl_extra
				result["active"] = str(bsl_abm.get_active_biome()) if bsl_abm.has_method("get_active_biome") else ""

		"board_visible":
			# Read-only: the live QuestBoard market's SORTED visible offers (the order the plot
			# keys G-; select), each tagged with reward_resources + affordability. Lets a smart
			# driving heuristic pick the keyboard index of an affordable, wanted-reward contract
			# instead of blindly accepting all (which jams the 5-slot commitment cap).
			var bv_om = _resolve_overlay_manager()
			var bv_board = bv_om.get_overlay("quests") if bv_om and bv_om.has_method("get_overlay") else null
			if bv_board == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quest_board"}
			else:
				var bv_pool: Array = bv_board._offer_pool if ("_offer_pool" in bv_board) else []
				var bv_inv: Dictionary = bv_board._get_inventory() if bv_board.has_method("_get_inventory") else {}
				var bv_mode: int = int(bv_board._market_sort_mode) if ("_market_sort_mode" in bv_board) else 0
				var bv_visible: Array = MarketView.sort_view(bv_pool, bv_inv, bv_mode)
				var bv_out: Array = []
				for vi in range(bv_visible.size()):
					var vo = bv_visible[vi]
					var vr := str(vo.get("resource", ""))
					var vq := int(vo.get("quantity", 0))
					bv_out.append({
						"index": vi,
						"faction": str(vo.get("faction", "")),
						"resource": vr,
						"quantity": vq,
						"reward_resources": vo.get("reward_resources", {}),
						"affordable": float(bv_inv.get(vr, 0.0)) >= float(vq),
						"supply_trade": bool(vo.get("supply_trade", false)),
					})
				result["visible"] = bv_out

		"board_state":
			# Read the LIVE QuestBoard overlay's market state to pinpoint why keyboard
			# accept returns nothing: frame, pool size, selection, status note.
			var bs_om = _resolve_overlay_manager()
			var bs_board = bs_om.get_overlay("quests") if bs_om and bs_om.has_method("get_overlay") else null
			if bs_board == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quest_board"}
			else:
				result["visible"] = bool(bs_board.visible)
				result["frame_id"] = str(bs_board.frame_id) if ("frame_id" in bs_board) else "?"
				result["offer_pool_size"] = (bs_board._offer_pool.size() if ("_offer_pool" in bs_board) else -1)
				result["selected_index"] = (int(bs_board._selected_index) if ("_selected_index" in bs_board) else -999)
				result["market_status_note"] = (str(bs_board._market_status_note) if ("_market_status_note" in bs_board) else "")
				# The board's OWN pool + commitments rows (the rig's board_market
				# action proposes its own separate pool — ids there do NOT match
				# what the player sees; probes must read THIS).
				if "_offer_pool" in bs_board:
					var bs_offers: Array = []
					for bo in bs_board._offer_pool:
						bs_offers.append({
							"id": bo.get("id", -1),
							"faction": str(bo.get("faction", "")),
							"resource": str(bo.get("resource", "")),
							"quantity": int(bo.get("quantity", 0)),
							"reward_resources": bo.get("reward_resources", {}),
							"supply_trade": bool(bo.get("supply_trade", false)),
							"supply_emoji": str(bo.get("supply_emoji", "")),
						})
					result["offers"] = bs_offers
				if bs_board.has_method("_deal_rows"):
					# The Deals page: held deals (lit) and offers, grouped under their issuer.
					# `page` and `slot` say which page of the page set a row is on and which
					# key ([G]..[;]) addresses it there.
					var bs_rows: Array = []
					var bs_all: Array = bs_board._deal_rows()
					for bi in range(bs_all.size()):
						var br: Dictionary = bs_all[bi].get("data", {})
						if str(bs_all[bi].get("kind", "")) != "held":
							continue
						bs_rows.append({
							"id": br.get("id", -1),
							"faction": str(br.get("faction", "")),
							"resource": str(br.get("resource", "")),
							"quantity": int(br.get("quantity", 0)),
							"ask": br.get("ask", {}),
							"pay": br.get("pay", {}),
							"pieces_done": br.get("pieces_done", []),
							"status": str(br.get("status", "")),
							"type": str(br.get("type", "")),
							"supply_trade": bool(br.get("supply_trade", false)),
							"supply_emoji": str(br.get("supply_emoji", "")),
							"row": bi,
							"page": int(bs_board.deal_page_of(bi)),
							"slot": int(bs_board.deal_slot_of(bi)),
						})
					result["commitments"] = bs_rows
					result["deal_page"] = int(bs_board.deal_page())
					result["deals_view"] = str(bs_board._deals_view) if ("_deals_view" in bs_board) else ""
				result["nb_name"] = (str(bs_board._nb_name) if ("_nb_name" in bs_board) else "")
				result["pair"] = [(str(bs_board._pair_a_name) if ("_pair_a_name" in bs_board) else ""), (str(bs_board._pair_b_name) if ("_pair_b_name" in bs_board) else "")]
				# The biome the board actually scoped to (the live current_biome it used).
				var bs_cb = bs_board.current_biome if ("current_biome" in bs_board) else null
				result["current_biome"] = (str(bs_cb.name) if bs_cb != null and "name" in bs_cb else "<null>")

		"nb_probe":
			var nbp_name: String = str(cmd.get("biome", "Village"))
			var nbp_farm = _farm
			if nbp_farm == null or not nbp_farm.has_method("get_market_lattice"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_farm_or_lattice"}
			else:
				var nbp_lattice = nbp_farm.get_market_lattice()
				var nbp_biome = nbp_farm.grid.get_biome(nbp_name) if nbp_farm.grid else null
				if nbp_lattice == null or nbp_biome == null:
					result = {"ok": false, "turn": turn_id, "action": action, "error": "no_lattice_or_biome", "biome": nbp_name}
				else:
					var nbp_qc = nbp_biome.quantum_computer if "quantum_computer" in nbp_biome else null
					result["biome"] = nbp_name
					result["has_qc"] = nbp_qc != null
					result["num_qubits"] = (nbp_qc.register_map.num_qubits if nbp_qc != null and nbp_qc.register_map != null else -1)
					result["best_neighborhood"] = str(nbp_lattice.best_neighborhood_name(nbp_biome))
					var nbp_abm = get_root().get_node_or_null("/root/ActiveBiomeManager")
					result["active"] = str(nbp_abm.get_active_biome()) if nbp_abm and nbp_abm.has_method("get_active_biome") else ""
					# Admitted factions (signature gate) + whether the target faction is among them.
					var nbp_admitted: Array = FactionBiomeMap.factions_for_biome_by_signature(nbp_biome)
					result["admitted_factions"] = nbp_admitted
					var nbp_target := str(cmd.get("faction", ""))
					if nbp_target != "":
						result["target_admitted"] = nbp_admitted.has(nbp_target)
						var nbp_reg = get_root().get_node_or_null("IconRegistry")
						var nbp_freg = nbp_farm.faction_density.get_registry() if "faction_density" in nbp_farm and nbp_farm.faction_density != null else null
						if nbp_freg != null and nbp_freg.has_method("get_by_name"):
							var tf = nbp_freg.get_by_name(nbp_target)
							var spoken: Array = []
							for em in ["🍞", "⚙", "🪵", "🔥", "❄", "🌱"]:
								if tf != null and tf.has_method("speaks") and tf.speaks(em):
									spoken.append(em)
							result["target_speaks"] = spoken

		"market_quote":
			# Read-only: the inputs of every board offer's live quote, so a probe can see
			# WHY an ask is what it is. Writes nothing (MarketLattice.quote never writes).
			# ask = round(min(cap, (-kT*log p_live + kT*|log p_live - log p_prior|) * standing)).
			var mq_om = _resolve_overlay_manager()
			var mq_board = mq_om.get_overlay("quests") if mq_om and mq_om.has_method("get_overlay") else null
			var mq_lat = _farm.get_market_lattice() if _farm != null and _farm.has_method("get_market_lattice") else null
			if mq_board == null or mq_lat == null or not ("_offer_pool" in mq_board):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_board_or_lattice"}
			else:
				var mq_rows: Array = []
				for mo in mq_board._offer_pool:
					if not (mo is Dictionary) or not mo.has("market_offer_id"):
						continue
					var mc = mq_lat.get_contract(int(mo["market_offer_id"]))
					if mc == null:
						continue
					var mq: Dictionary = mq_lat.quote(mc)
					var mq_biome = mq_lat._resolve_biome_by_name(mc.biome_name)
					var mq_qc = mq_biome.quantum_computer if mq_biome != null and "quantum_computer" in mq_biome else null
					var mq_prior: float = mq_lat._prior_marginal(mc)
					var mq_stand: float = PriceModel.standing_factor(mc.faction, _farm)
					mq_rows.append({
						"id": int(mc.id),
						"faction": str(mc.faction),
						"resource": str(mc.resource),
						"biome": str(mc.biome_name),
						"board_ask": int(mo.get("quantity", 0)),
						"quote_ok": bool(mq.get("ok", false)),
						"ask": int(mq.get("ask", 0)),
						"price": float(mq.get("price", 0.0)),
						"p_live": float(mq.get("p", -1.0)),
						"p_prior": mq_prior,
						"kT": float(mq.get("kT", 0.0)),
						"standing_factor": mq_stand,
						"ask_cap": int(mc.ask_cap),
						"cap_binding": bool(mc.ask_cap > 0 and float(mq.get("price", 0.0)) >= float(mc.ask_cap)),
						"locked": bool(mc.is_locked()),
					})
				result["offers"] = mq_rows
				var mq_vb = _farm.grid.get_biome("Village") if _farm.grid else null
				result["sim_s"] = float(mq_vb.time_tracker.time_elapsed) if mq_vb != null and "time_tracker" in mq_vb and mq_vb.time_tracker != null else -1.0
				result["stride"] = int(mq_vb.observation_stride) if mq_vb != null and "observation_stride" in mq_vb else -1
				result["frame_id"] = str(mq_board.frame_id) if ("frame_id" in mq_board) else "?"
				result["visible"] = bool(mq_board.visible)
				# The Village's own reading, whatever the pool holds: kT, normalised entropy, and the
				# marginal of every emoji on its registers (the inputs any Village quote reads).
				if mq_vb != null and "quantum_computer" in mq_vb and mq_vb.quantum_computer != null:
					var mq_vqc = mq_vb.quantum_computer
					var mq_marg: Dictionary = {}
					for mqi in range(mq_vqc.register_map.num_qubits):
						var mq_pair: Dictionary = mq_vqc.get_emoji_pair_for_qubit(mqi)
						var mq_pn: float = float(mq_vqc.get_marginal(mqi, 0))
						mq_marg[str(mq_pair.get("north", ""))] = mq_pn
						mq_marg[str(mq_pair.get("south", ""))] = 1.0 - mq_pn
					var mq_dim: int = maxi(mq_vqc.get_dimension(), 2)
					result["village"] = {
						"kT": float(EnergyPricing.biome_temperature(mq_vb, _farm)),
						"s_norm": float(mq_vqc.get_entropy()) / log(float(mq_dim)),
						"marginals": mq_marg,
					}

		"board_market":
			# Read-only: replicate QuestBoard._refresh_pool's KEYBOARD market scoping
			# (best tension pair → propose_pair_offers, else neighborhood-scoped) and run
			# each contract through QuestPipeline.from_market_contract, so we see EXACTLY
			# what the keyboard player's market shows — incl. reward_resources (🔨 etc.).
			var bm_name: String = str(cmd.get("biome", "Village"))
			var bm_farm = _farm
			if bm_farm == null or not bm_farm.has_method("get_market_lattice"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_farm_or_lattice"}
			else:
				var bm_lattice = bm_farm.get_market_lattice()
				var bm_biome = bm_farm.grid.get_biome(bm_name) if bm_farm.grid else null
				if bm_lattice == null or bm_biome == null:
					result = {"ok": false, "turn": turn_id, "action": action, "error": "no_lattice_or_biome"}
				else:
					var all_biomes: Dictionary = bm_farm.grid.get_all_biomes() if bm_farm.grid.has_method("get_all_biomes") else {}
					var best_pair: Dictionary = bm_lattice.best_live_tension_pair(all_biomes)
					var raw_contracts: Array = []
					var scope := ""
					if not best_pair.is_empty():
						var ba = all_biomes.get(str(best_pair.get("a", "")), null)
						var bb = all_biomes.get(str(best_pair.get("b", "")), null)
						if ba != null and bb != null:
							raw_contracts = bm_lattice.propose_pair_offers(ba, bb, 24)
							scope = "pair:%s×%s" % [best_pair.get("a", ""), best_pair.get("b", "")]
					if raw_contracts.is_empty():
						var nb := str(bm_lattice.best_neighborhood_name(bm_biome))
						if nb != "":
							raw_contracts = bm_lattice.propose_neighborhood_offers_scoped(bm_biome, nb, 24)
							scope = "neighborhood:%s" % nb
					var bm_offers: Array = []
					for rc in raw_contracts:
						var q: Dictionary = QuestPipeline.from_market_contract(rc, bm_biome)
						if q.is_empty():
							continue
						bm_offers.append({
							"faction": q.get("faction", ""),
							"resource": q.get("resource", ""),
							"quantity": q.get("quantity", 0),
							"reward_resources": q.get("reward_resources", {}),
						})
					result["scope"] = scope
					result["count"] = bm_offers.size()
					result["offers"] = bm_offers

		"flag_progress":
			# Read-only: per-predicate + combined smooth_and score for a named story flag,
			# exactly as the C-surface Arc tab shows it. The instrument for driving an arc
			# beat to its FLAG_FIRE_THRESHOLD (0.85) without forcing the flag.
			var fp_qm = _resolve_quest_manager()
			var fp_id: String = str(cmd.get("id", ""))
			if fp_qm == null or not fp_qm.has_method("get_all_story_flags"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quest_manager"}
			else:
				var fp_flag: Dictionary = {}
				for f in fp_qm.get_all_story_flags():
					if str(f.get("id", "")) == fp_id:
						fp_flag = f
						break
				if fp_flag.is_empty():
					result = {"ok": false, "turn": turn_id, "action": action, "error": "unknown_flag", "id": fp_id}
				else:
					var fp_preds: Array = fp_flag.get("predicates", [])
					var fp_scored: Array = []
					for p in fp_preds:
						fp_scored.append({"pred": p, "score": fp_qm.evaluate_predicate_score(p)})
					result["id"] = fp_id
					result["fired"] = (_farm != null and "story_flags_fired" in _farm and _farm.story_flags_fired.has(fp_id))
					result["combined"] = fp_qm.evaluate_flag_score(fp_flag)
					result["threshold"] = fp_qm.FLAG_FIRE_THRESHOLD
					result["predicates"] = fp_scored

		"predicate_score":
			# Read-only: score any predicate dict exactly as quests do, plus the
			# observer's last observables (referee tool: is this gate reachable?).
			var ps_qm = _resolve_quest_manager()
			var ps_pred = cmd.get("pred", {})
			if ps_qm == null or not (ps_pred is Dictionary):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quest_manager"}
			else:
				result["score"] = ps_qm.evaluate_predicate_score(ps_pred)
				var ps_sp = ps_qm.get("_state_projection")
				if ps_sp != null and "_last_observables" in ps_sp:
					result["observables"] = ps_sp._last_observables.duplicate(true)

		"fire_flag":
			# Test-only: force-fire a story flag by id through the REAL firing
			# path (_fire_story_flag → story_flag_fired → every listener:
			# story log, postcards, autosave, ending ceremony). Lets probes
			# verify flag CONSEQUENCES without driving a full campaign.
			var ff_qm = _resolve_quest_manager()
			var ff_id: String = str(cmd.get("id", ""))
			if ff_qm == null or not ff_qm.has_method("get_all_story_flags"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quest_manager"}
			elif _farm == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_farm"}
			else:
				var ff_flag: Dictionary = {}
				for f in ff_qm.get_all_story_flags():
					if str(f.get("id", "")) == ff_id:
						ff_flag = f
						break
				if ff_flag.is_empty():
					result = {"ok": false, "turn": turn_id, "action": action, "error": "unknown_flag", "id": ff_id}
				elif "story_flags_fired" in _farm and _farm.story_flags_fired.has(ff_id):
					result["fired"] = true
					result["already"] = true
				else:
					ff_qm._fire_story_flag(ff_flag, _farm)
					await _wait_settle_frames(int(cmd.get("settle_frames", 8)))
					result["fired"] = (_farm != null and "story_flags_fired" in _farm and _farm.story_flags_fired.has(ff_id))

		"start_at_beat":
			# Test/dev fixture: build the state a player holds when beat {id}
			# OPENS (Core/Campaign/CampaignFixture.gd — tutorial done, every
			# ancestor fired + its door claimed, charted biomes loaded), then
			# let QuestManager open the beat itself on its own evaluator.
			# {id, wait_frames?=240, force?=false, wallet?=true}. force fires
			# the beat only if its own trigger never comes true.
			var sb_qm = _resolve_quest_manager()
			var sb_id: String = str(cmd.get("id", ""))
			if sb_qm == null or _farm == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_farm_or_quest_manager"}
			else:
				var sb_rep: Dictionary = CampaignFixture.start_at_beat(_farm, sb_qm, sb_id,
						{"wallet": bool(cmd.get("wallet", true))})
				if not bool(sb_rep.get("ok", false)):
					result = {"ok": false, "turn": turn_id, "action": action,
							"error": str(sb_rep.get("error", "fixture_failed")), "report": sb_rep}
				else:
					var sb_wait: int = int(cmd.get("wait_frames", 240))
					var sb_waited := 0
					while sb_waited < sb_wait and not _farm.story_flags_fired.has(sb_id):
						await physics_frame
						sb_waited += 1
					var sb_flag: Dictionary = sb_qm._story_flag_by_id(sb_id)
					var sb_forced := false
					if not _farm.story_flags_fired.has(sb_id) and bool(cmd.get("force", false)):
						sb_qm._fire_story_flag(sb_flag, _farm)
						sb_forced = true
					await _wait_settle_frames(int(cmd.get("settle_frames", 8)))
					var sb_offer := false
					for sb_q in sb_qm.get_story_offers() + sb_qm.get_active_quests():
						if sb_q is Dictionary and str(sb_q.get("source_flag", "")) == sb_id:
							sb_offer = true
					result["id"] = sb_id
					result["report"] = sb_rep
					result["fired"] = _farm.story_flags_fired.has(sb_id)
					result["forced"] = sb_forced
					result["waited_frames"] = sb_waited
					result["offer_present"] = sb_offer
					result["has_arc"] = sb_flag.get("arc_quest") is Dictionary
					result["score"] = sb_qm.evaluate_flag_score(sb_flag) if not sb_flag.is_empty() else 0.0
					result["loaded_biomes"] = _farm.grid.get_biome_names() if _farm.grid and _farm.grid.has_method("get_biome_names") else []

		"ui_unlocks":
			# Read-only: which hats / menus / viz overlays UIProgression shows
			# right now (is_*_visible — the story-progress disclosure, not the
			# RIG_UNLOCK_ALL bypass), plus the live tutorial step.
			var uu_prog = load("res://UI/Core/UIProgression.gd")
			var uu_hats := {}
			for uu_frame in ToolConfig.FRAME_IDS:
				if str(uu_frame) != "":
					uu_hats[str(uu_frame)] = bool(uu_prog.is_hat_visible(str(uu_frame)))
			var uu_menus := {}
			var uu_menu_ids: Array = ["play", "system", "controls", "quests"]
			for uu_m in uu_prog.menu_unlock_flags():
				if not (uu_m in uu_menu_ids):
					uu_menu_ids.append(uu_m)
			for uu_menu in uu_menu_ids:
				uu_menus[str(uu_menu)] = bool(uu_prog.is_menu_visible(str(uu_menu)))
			var uu_viz := {}
			for uu_v in uu_prog.viz_unlock_flags():
				uu_viz[str(uu_v)] = bool(uu_prog.is_viz_visible(str(uu_v)))
			result["hats"] = uu_hats
			result["menus"] = uu_menus
			result["viz"] = uu_viz
			result["tutorial_step"] = int(uu_prog.current_tutorial_step())

		"hat_keys":
			# Read-only: the keys that wear a hat and press a verb, straight from
			# ToolConfig (the one table the game reads). {hat, verb} where verb is
			# the action id ("measure", "pop", ...). Reports hat_key, verb_key, mode
			# (name, index, the 1/2/3 key that selects it) and chord ("" | "shift" |
			# "shift+hold"), plus every press that reaches the verb in "presses".
			var hk_hat := str(cmd.get("hat", ""))
			var hk_verb := str(cmd.get("verb", ""))
			var hk_hat_key := ""
			for hk_k in ToolConfig.HAT_KEY_TO_FRAME:
				if str(ToolConfig.HAT_KEY_TO_FRAME[hk_k]) == hk_hat:
					hk_hat_key = str(hk_k)
			if hk_hat_key == "" or not ToolConfig.ARCHETYPE_FRAMES.has(hk_hat):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "unknown_hat", "hat": hk_hat}
			else:
				result["hat"] = hk_hat
				result["hat_key"] = hk_hat_key
				var hk_def: Dictionary = ToolConfig.get_frame(hk_hat)
				var hk_modes: Array = hk_def.get("modes", [])
				var hk_presses: Array = []
				for hk_mi in range(hk_modes.size()):
					var hk_acts: Dictionary = hk_def.get("actions", {}).get(str(hk_modes[hk_mi]), {})
					for hk_key in ["Q", "E", "R", "F"]:
						var hk_a: Dictionary = hk_acts.get(hk_key, {})
						for hk_slot in [["action", ""], ["shift_action", "shift"], ["shift_hold_action", "shift+hold"]]:
							if str(hk_a.get(hk_slot[0], "")) == hk_verb and hk_verb != "":
								hk_presses.append({"mode": str(hk_modes[hk_mi]), "mode_index": hk_mi,
									"mode_key": str(hk_mi + 1), "key": hk_key, "chord": hk_slot[1]})
				if hk_verb == "" or hk_presses.is_empty():
					result = {"ok": false, "turn": turn_id, "action": action, "error": "unknown_verb",
						"hat": hk_hat, "verb": hk_verb}
				else:
					# Prefer a plain press, then shift, then shift+hold.
					var hk_rank := {"": 0, "shift": 1, "shift+hold": 2}
					hk_presses.sort_custom(func(a, b): return int(hk_rank[a["chord"]]) < int(hk_rank[b["chord"]]))
					var hk_first: Dictionary = hk_presses[0]
					result["verb"] = hk_verb
					result["verb_key"] = hk_first["key"]
					result["mode"] = hk_first["mode"]
					result["mode_index"] = hk_first["mode_index"]
					result["mode_key"] = hk_first["mode_key"]
					result["chord"] = hk_first["chord"]
					result["presses"] = hk_presses

		"terminal_state":
			# Read-only: what each plot's terminal holds, straight from Terminal.gd
			# (bound, the banked strikes: attended is bound).
			# The save fixtures (tests/fixtures) are asserted through this read.
			var ts_gsm = get_root().get_node_or_null("GameStateManager")
			var ts_farm = ts_gsm.get_active_farm() if (ts_gsm and ts_gsm.has_method("get_active_farm")) else _farm
			var ts_grid = ts_farm.grid if ts_farm else null
			if ts_grid == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_grid"}
			else:
				var ts_rows: Array = []
				var ts_pos: Array = ts_grid.get_plot_biome_assignments().keys()
				ts_pos.sort()
				for ts_p in ts_pos:
					var ts_plot = ts_grid.get_plot(ts_p)
					var ts_t = ts_plot.terminal if ts_plot else null
					if ts_t == null:
						continue
					ts_rows.append({
						"pos": [int(ts_p.x), int(ts_p.y)],
						"biome": str(ts_grid.get_plot_biome_assignments()[ts_p]),
						"register": int(ts_t.bound_register_id),
						"bound": bool(ts_t.is_bound),
						"strikes": ts_t.strikes.duplicate(true),
						"north_emoji": str(ts_t.north_emoji),
						"south_emoji": str(ts_t.south_emoji),
					})
				result["terminals"] = ts_rows

		"hat_table":
			# Read-only: every hat with its key, its modes and the verbs each mode
			# offers (id, key, label, chord ids), from ToolConfig.
			var ht_hats: Array = []
			for ht_id in ToolConfig.FRAME_IDS:
				var ht_key := ""
				for ht_k in ToolConfig.HAT_KEY_TO_FRAME:
					if str(ToolConfig.HAT_KEY_TO_FRAME[ht_k]) == str(ht_id):
						ht_key = str(ht_k)
				var ht_def: Dictionary = ToolConfig.get_frame(str(ht_id))
				var ht_modes_out: Array = []
				var ht_modes: Array = ht_def.get("modes", [])
				for ht_mi in range(ht_modes.size()):
					var ht_acts: Dictionary = ht_def.get("actions", {}).get(str(ht_modes[ht_mi]), {})
					var ht_verbs: Array = []
					for ht_vk in ["Q", "E", "R", "F"]:
						if not ht_acts.has(ht_vk):
							continue
						var ht_a: Dictionary = ht_acts[ht_vk]
						ht_verbs.append({"key": ht_vk, "verb": str(ht_a.get("action", "")),
							"label": str(ht_a.get("label", "")),
							"shift_verb": str(ht_a.get("shift_action", "")),
							"shift_hold_verb": str(ht_a.get("shift_hold_action", ""))})
					ht_modes_out.append({"mode": str(ht_modes[ht_mi]), "mode_index": ht_mi,
						"mode_key": str(ht_mi + 1), "verbs": ht_verbs})
				ht_hats.append({"hat": str(ht_id), "hat_key": ht_key, "modes": ht_modes_out})
			result["hats"] = ht_hats

		"berry_track":
			# Start Berry-phase tracking on qubit(s) of a biome (test harness for the
			# incorporation loop, bypassing the Icon-hat keypress ritual).
			var bt_name: String = str(cmd.get("biome", "StarterForest"))
			var bt_biome = _farm.grid.get_biome(bt_name) if _farm and _farm.grid else null
			if bt_biome == null or not ("quantum_computer" in bt_biome) or bt_biome.quantum_computer == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_biome_or_qc"}
			else:
				var bt_qc = bt_biome.quantum_computer
				var bt_n: int = bt_qc.register_map.num_qubits if bt_qc.register_map else 0
				var bt_qubit = cmd.get("qubit", -1)
				var bt_started: Array = []
				if int(bt_qubit) >= 0:
					bt_qc.berry_register.start_tracking(int(bt_qubit))
					bt_started.append(int(bt_qubit))
				else:
					for qi in range(bt_n):
						bt_qc.berry_register.start_tracking(qi)
						bt_started.append(qi)
				result["tracked"] = bt_started

		"viz_bloch":
			# Diagnostic: read the viz cache's per-qubit z (population proxy) AND the live
			# qc's z, so a driver can verify the projection isn't stale after a discrete
			# mutation (gate) with no evolution tick. They should match.
			var vb_name: String = str(cmd.get("biome", "StarterForest"))
			var vb_biome = _farm.grid.get_biome(vb_name) if _farm and _farm.grid else null
			if vb_biome == null or not ("quantum_computer" in vb_biome) or vb_biome.quantum_computer == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_biome_or_qc"}
			else:
				var vb_qc = vb_biome.quantum_computer
				var vb_n: int = vb_qc.register_map.num_qubits if vb_qc.register_map else 0
				var live_packet: PackedFloat64Array = vb_qc.export_bloch_packet() if vb_qc.has_method("export_bloch_packet") else PackedFloat64Array()
				var per: Array = []
				for qi in range(vb_n):
					var cache_z: float = float(vb_biome.viz_cache.get_bloch(qi).get("z", 999.0)) if vb_biome.viz_cache else 999.0
					var live_z: float = live_packet[qi * 9 + 4] if live_packet.size() > qi * 9 + 4 else 999.0
					var live_x: float = live_packet[qi * 9 + 2] if live_packet.size() > qi * 9 + 4 else 999.0
					var live_y: float = live_packet[qi * 9 + 3] if live_packet.size() > qi * 9 + 4 else 999.0
					var live_r: float = live_packet[qi * 9 + 5] if live_packet.size() > qi * 9 + 5 else 999.0
					per.append({"qubit": qi, "cache_z": cache_z, "live_z": live_z, "live_x": live_x, "live_y": live_y, "live_r": live_r})
				result["qubits"] = per

		"berry_state":
			# Read per-qubit Berry-phase state (accumulated/ripe) + consumed totals.
			var bs_name: String = str(cmd.get("biome", "StarterForest"))
			var bs_biome = _farm.grid.get_biome(bs_name) if _farm and _farm.grid else null
			if bs_biome == null or not ("quantum_computer" in bs_biome) or bs_biome.quantum_computer == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_biome_or_qc"}
			else:
				var bs_qc = bs_biome.quantum_computer
				var bs_n: int = bs_qc.register_map.num_qubits if bs_qc.register_map else 0
				var br = bs_qc.berry_register
				var per: Array = []
				for qi in range(bs_n):
					per.append({
						"qubit": qi,
						"tracked": br.is_tracked(qi),
						"phase": br.get_phase(qi),
						"ripe": br.is_ripe(qi),
						"threshold": br.get_ripe_threshold(qi),
					})
				result["qubits"] = per
				result["consumed_count"] = br.get_consumed_count()
				result["consumed_phase"] = br.get_consumed_phase()

		"energy_variance":
			# Closed-native chaos↔stability readout: Var(H) = ⟨H²⟩−⟨H⟩² (restless vs settled),
			# alongside the OPEN-system relaxation quantities (ρ eigenvalue gap, purity) so a
			# probe can show they're degenerate in the closed system (gap≡1, purity≡1) while
			# Var(H) actually discriminates.
			var ev_name: String = str(cmd.get("biome", "StarterForest"))
			var ev_biome = _farm.grid.get_biome(ev_name) if _farm and _farm.grid else null
			if ev_biome == null or not ("quantum_computer" in ev_biome) or ev_biome.quantum_computer == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_biome_or_qc"}
			else:
				var ev_qc = ev_biome.quantum_computer
				result["var_h"] = ev_qc.get_energy_variance() if ev_qc.has_method("get_energy_variance") else -1.0
				result["h_gap"] = ev_qc.get_hamiltonian_spectral_gap() if ev_qc.has_method("get_hamiltonian_spectral_gap") else -1.0
				result["purity"] = ev_qc.get_purity() if ev_qc.has_method("get_purity") else -1.0
				var attr: Dictionary = ev_biome.get_attractor_state() if ev_biome.has_method("get_attractor_state") else {}
				result["eigenvalue_gap"] = attr.get("eigenvalue_gap", -1.0)
				result["attractor_emojis"] = attr.get("emojis", [])

		"realization_debug":
			# Pinpoint why a biome's H is empty: emojis basis, native_factions, per-faction
			# registry icons (with poles), and the final realized neighborhood icon list.
			var rd_name: String = str(cmd.get("biome", "StarterForest"))
			var rd_biome = _farm.grid.get_biome(rd_name) if _farm and _farm.grid else null
			if rd_biome == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_biome"}
			else:
				result["emojis"] = rd_biome.emojis if "emojis" in rd_biome else []
				var nf = rd_biome.get_native_factions() if rd_biome.has_method("get_native_factions") else []
				result["native_factions"] = nf
				var reg = get_root().get_node_or_null("IconRegistry")
				var per_fac: Dictionary = {}
				if reg:
					for fname in nf:
						var ics = reg.get_icons_for_faction(str(fname))
						var brief: Array = []
						for ic in ics:
							if ic is Dictionary:
								brief.append("%s/%s" % [str(ic.get("pole_0", "")), str(ic.get("pole_1", ""))])
						per_fac[str(fname)] = brief
				result["registry_icons_per_faction"] = per_fac
				# Also query the registry DIRECTLY for any explicitly-requested factions,
				# independent of what the runtime biome reports — separates "registry empty"
				# from "biome data not transferred to runtime".
				var probe_facs = cmd.get("probe_factions", [])
				var direct: Dictionary = {}
				if reg and probe_facs is Array:
					for fname in probe_facs:
						var ics2 = reg.get_icons_for_faction(str(fname))
						var brief2: Array = []
						for ic in ics2:
							if ic is Dictionary:
								brief2.append("%s/%s" % [str(ic.get("pole_0", "")), str(ic.get("pole_1", ""))])
						direct[str(fname)] = brief2
				result["registry_direct_query"] = direct
				# Compare the canonical BiomeRegistry record vs this runtime/grid biome:
				# if registry has native_factions/emojis but runtime doesn't, the build
				# pipeline drops them (fix = thread through); if registry is ALSO empty,
				# the loader is broken.
				var breg = get_root().get_node_or_null("BiomeRegistry")
				if breg == null:
					var BR = load("res://Core/Biomes/BiomeRegistry.gd")
					if BR and BR.has_method("get_shared"):
						breg = BR.get_shared()
				if breg and breg.has_method("get_by_name"):
					var canon = breg.get_by_name(rd_name)
					if canon:
						result["registry_biome_native_factions"] = canon.get_native_factions() if canon.has_method("get_native_factions") else (canon.native_factions if "native_factions" in canon else "n/a")
						result["registry_biome_emojis"] = canon.emojis if "emojis" in canon else "n/a"
						result["runtime_vs_registry_same_object"] = (canon == rd_biome)
					else:
						result["registry_biome_native_factions"] = "get_by_name->null"
				if rd_biome.has_method("get_neighborhood_icons"):
					var nbh = rd_biome.get_neighborhood_icons()
					var nbh_brief: Array = []
					for e in nbh:
						if e is Dictionary:
							nbh_brief.append("%s/%s" % [str(e.get("pole_0", "")), str(e.get("pole_1", ""))])
					result["realized_neighborhood_icons"] = nbh_brief
				# Decisive: for the CANONICAL biome's realized pairs, does the registry
				# return non-zero Hamiltonian physics (se0/se1/rabi)? Zero ⇒ physics never
				# reached H ⇒ the real H≡0 cause.
				var canon_for_phys = breg.get_by_name(rd_name) if (breg and breg.has_method("get_by_name")) else null
				if canon_for_phys and canon_for_phys.has_method("get_neighborhood_icons") and reg and reg.has_method("get_icon_physics_by_pair"):
					var phys_report: Array = []
					for e in canon_for_phys.get_neighborhood_icons():
						if not (e is Dictionary):
							continue
						var pp0 := str(e.get("pole_0", ""))
						var pp1 := str(e.get("pole_1", ""))
						var ph = reg.get_icon_physics_by_pair(pp0, pp1)
						phys_report.append("%s/%s se0=%.4f se1=%.4f rabi=%.4f hc=%d" % [
							pp0, pp1,
							float(ph.get("self_energy_0", 0.0)), float(ph.get("self_energy_1", 0.0)),
							float(ph.get("rabi_coupling", 0.0)),
							(ph.get("hamiltonian_couplings", {}) as Dictionary).size() if ph.get("hamiltonian_couplings", {}) is Dictionary else 0])
					result["canonical_realized_physics"] = phys_report

		"hamiltonian_stats":
			# Does this biome's H actually drive dynamics? Report total / off-diagonal /
			# diagonal-spread norms. Off-diagonal ~0 + tiny spread ⇒ no precession ⇒ the
			# Berry mechanic can never ripen (the real campaign blocker).
			var hs_name: String = str(cmd.get("biome", "StarterForest"))
			var hs_biome = _farm.grid.get_biome(hs_name) if _farm and _farm.grid else null
			var hs_qc = hs_biome.quantum_computer if (hs_biome and "quantum_computer" in hs_biome) else null
			var H = hs_qc.hamiltonian if hs_qc else null
			if H == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_hamiltonian"}
			else:
				var hs_n: int = int(H.n)
				var total_sq := 0.0
				var offdiag_sq := 0.0
				var dmin := INF
				var dmax := -INF
				for i in range(hs_n):
					for j in range(hs_n):
						var mag: float = H.get_element(i, j).abs()
						total_sq += mag * mag
						if i != j:
							offdiag_sq += mag * mag
						else:
							dmin = min(dmin, H.get_element(i, j).re)
							dmax = max(dmax, H.get_element(i, j).re)
				result["dim"] = hs_n
				result["frobenius"] = sqrt(total_sq)
				result["offdiagonal_norm"] = sqrt(offdiag_sq)
				result["diag_min"] = dmin if dmin != INF else 0.0
				result["diag_max"] = dmax if dmax != -INF else 0.0
				result["diag_spread"] = (dmax - dmin) if (dmax != -INF and dmin != INF) else 0.0
				# Per-qubit involvement: partition off-diagonal weight by which qubit
				# bits flip between |i> and |j>. A qubit with ~0 everywhere is inert:
				# no precession, no Berry winding, un-ripenable.
				var hs_nq: int = 0
				var probe_dim: int = hs_n
				while probe_dim > 1:
					probe_dim >>= 1
					hs_nq += 1
				var per_qubit: Array = []
				for q in range(hs_nq):
					per_qubit.append(0.0)
				for i in range(hs_n):
					for j in range(hs_n):
						if i == j:
							continue
						var mag2: float = H.get_element(i, j).abs()
						var diff: int = i ^ j
						for q in range(hs_nq):
							if diff & (1 << q):
								per_qubit[q] += mag2 * mag2
				var per_out: Array = []
				for q in range(hs_nq):
					per_out.append(sqrt(per_qubit[q]))
				result["offdiag_norm_per_bit"] = per_out


		"enter_icon":
			var ei_biome := str(cmd.get("biome", ""))
			var ei_reg := int(cmd.get("register_id", cmd.get("qubit", -1)))
			if _instrument.has_method("action_enter_icon"):
				result["enter_icon"] = _instrument.action_enter_icon(ei_biome, ei_reg)
			else:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_enter_icon"}

		"ascend_fractal":
			if _instrument.has_method("action_ascend_fractal"):
				result["ascend_fractal"] = _instrument.action_ascend_fractal()
			else:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_ascend_fractal"}

		"fractal_atlas":
			if _instrument.has_method("action_fractal_atlas"):
				result["fractal_atlas"] = _instrument.action_fractal_atlas()
			else:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_fractal_atlas"}

		"inject_icon":
			# Optional north/south pick a SPECIFIC icon pair (duplicates are legal:
			# re-injecting a pair already in the biome adds a degenerate instance).
			# Without them, the instrument auto-picks as before.
			var biome_name = str(cmd.get("biome", ""))
			var inj_north := str(cmd.get("north", ""))
			var inj_south := str(cmd.get("south", ""))
			if biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_biome"}
			elif inj_north != "" and inj_south != "":
				result["inject_result"] = _instrument.action_inject_icon_pair(
					biome_name, {"north": inj_north, "south": inj_south})
			else:
				result["inject_result"] = _instrument.action_inject_icon(biome_name)

		"consume_berry":
			var cb_biome_name: String = str(cmd.get("biome", "StarterForest"))
			var cb_count: int = max(1, int(cmd.get("count", 1)))
			var cb_phase: float = float(cmd.get("phase_each", PI))
			var cb_biome = _farm.grid.get_biome(cb_biome_name) if _farm and _farm.grid else null
			if cb_biome == null or not ("quantum_computer" in cb_biome) or cb_biome.quantum_computer == null:
				result["ok"] = false
				result["error"] = "no_biome_or_qc"
			else:
				var berry = cb_biome.quantum_computer.berry_register
				var qc = cb_biome.quantum_computer
				var qcount: int = qc.get_qubit_count() if qc.has_method("get_qubit_count") else 1
				for i in range(cb_count):
					var qid: int = i % max(1, qcount)
					berry.start_tracking(qid)
					berry.force_accumulated(qid, cb_phase)
					berry.consume(qid)
				result["consumed_count"] = berry.get_consumed_count()
				result["consumed_phase"] = berry.get_consumed_phase()

		"bridge_build":
			# {a: {biome, north, south}, b: {biome, north, south}} — raise a span.
			if _farm == null or not ("bridge_register" in _farm) or _farm.bridge_register == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_bridge_register"}
			else:
				result["bridge_result"] = _farm.bridge_register.build(
					cmd.get("a", {}) if cmd.get("a", {}) is Dictionary else {},
					cmd.get("b", {}) if cmd.get("b", {}) is Dictionary else {})

		"bridge_braid":
			# {id: int, end: "a"|"b"} — S at end a, √X at end b.
			if _farm == null or not ("bridge_register" in _farm) or _farm.bridge_register == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_bridge_register"}
			else:
				result["braid_result"] = _farm.bridge_register.braid(int(cmd.get("id", -1)), str(cmd.get("end", "a")))

		"bridge_fuse":
			# {id: int, roll?: float} — Born-sample the parity; deterministic when
			# the caller passes roll. Payout is the caller's business (rig-only).
			if _farm == null or not ("bridge_register" in _farm) or _farm.bridge_register == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_bridge_register"}
			else:
				var roll: float = float(cmd.get("roll", randf()))
				result["fuse_result"] = _farm.bridge_register.fuse(int(cmd.get("id", -1)), roll)

		"bridge_list":
			if _farm == null or not ("bridge_register" in _farm) or _farm.bridge_register == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_bridge_register"}
			else:
				result["bridges"] = _farm.bridge_register.to_dict()

		"gate_inject":
			var gate_name = str(cmd.get("gate", ""))
			var biome_name = str(cmd.get("biome", ""))
			var raw_positions = cmd.get("positions", [])
			if gate_name == "" or biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_gate_or_biome"}
			else:
				var positions: Array[Vector2i] = _parse_positions(raw_positions, biome_name)
				if positions.is_empty():
					result = {"ok": false, "turn": turn_id, "action": action, "error": "no_valid_positions"}
				else:
					result["gate_result"] = _instrument.gate_inject(gate_name, positions)

		"lindblad_pump":
			var biome_name = str(cmd.get("biome", ""))
			var raw_positions = cmd.get("positions", [])
			var positions: Array[Vector2i] = _parse_positions(raw_positions, biome_name)
			if positions.is_empty():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_valid_positions"}
			else:
				result["pump_result"] = _instrument.lindblad_pump(positions)

		"lindblad_drain":
			var biome_name = str(cmd.get("biome", ""))
			var raw_positions = cmd.get("positions", [])
			var positions: Array[Vector2i] = _parse_positions(raw_positions, biome_name)
			if positions.is_empty():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_valid_positions"}
			else:
				result["drain_result"] = _instrument.lindblad_drain(positions)

		"time_skip":
			var phrames = int(cmd.get("phrames", 0))
			var delta = float(cmd.get("delta", -1.0))
			var wait_for = cmd.get("wait_for_resource", {})
			var max_phrames = int(cmd.get("max_phrames", phrames))
			var poll_phrames = int(cmd.get("poll_phrames", phrames))
			if poll_phrames <= 0:
				poll_phrames = 1
			if phrames <= 0:
				phrames = poll_phrames
			max_phrames = max(phrames, max_phrames)
			if max_phrames <= 0:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "invalid_phrames"}
			else:
				var threshold = _parse_wait_threshold(wait_for)
				if threshold.is_empty():
					var skip_result = _perform_time_skip(phrames, delta)
					if bool(skip_result.get("ok", false)):
						skip_result["resources"] = _get_resource_map()
						result["time_skip"] = skip_result
					else:
						result = {"ok": false, "turn": turn_id, "action": action, "error": str(skip_result.get("error", "time_skip_failed"))}
				else:
					var waited = 0
					var polls = 0
					var met = false
					var final_resources: Dictionary = {}
					while waited < max_phrames:
						var chunk = min(poll_phrames, max_phrames - waited)
						if chunk <= 0:
							break
						var chunk_result = _perform_time_skip(chunk, delta)
						if not bool(chunk_result.get("ok", false)):
							result = {"ok": false, "turn": turn_id, "action": action, "error": str(chunk_result.get("error", "time_skip_failed"))}
							break
						waited += chunk
						polls += 1
						final_resources = _get_resource_map()
						if _resource_threshold_met(final_resources, threshold):
							met = true
							break
					if result.get("ok", true):
						result["time_skip"] = {
							"ok": true,
							"mode": "threshold",
							"phrames": waited,
							"max_phrames": max_phrames,
							"poll_phrames": poll_phrames,
							"polls": polls,
							"met": met,
							"threshold": threshold,
							"resources": final_resources,
						}

		"set_stride":
			var biome_name = str(cmd.get("biome", ""))
			var stride = int(cmd.get("stride", 1))
			if biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_biome"}
			else:
				result["stride_result"] = _instrument.set_biome_stride(biome_name, stride)

		"set_resolution":
			var biome_name = str(cmd.get("biome", ""))
			var dt = float(cmd.get("dt", 0.02))
			if biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_biome"}
			else:
				result["resolution_result"] = _instrument.set_biome_resolution(biome_name, dt)

		"get_timescale":
			var biome_name = str(cmd.get("biome", ""))
			if biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_biome"}
			else:
				result["timescale"] = _instrument.get_biome_timescale(biome_name)

		"set_timescale_objective":
			var objective = cmd.get("objective", {})
			if not (objective is Dictionary):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "invalid_objective"}
			else:
				result["timescale_objective"] = _instrument.set_timescale_objective(objective)

		"get_timescale_objective":
			result["timescale_objective"] = _instrument.get_timescale_objective()

		"clear_timescale_objective":
			result["timescale_objective"] = _instrument.clear_timescale_objective()

		"timescale_projection":
			var biome_name = str(cmd.get("biome", ""))
			var top_k = int(cmd.get("top_k", -1))
			if biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_biome"}
			else:
				result["timescale_projection"] = _instrument.get_timescale_projection(biome_name, top_k)

		"recommend_timescale":
			var biome_name = str(cmd.get("biome", ""))
			var top_k = int(cmd.get("top_k", -1))
			if biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_biome"}
			else:
				result["recommendation"] = _instrument.recommend_timescale(biome_name, top_k)

		"auto_timescale":
			var biome_name = str(cmd.get("biome", ""))
			var top_k = int(cmd.get("top_k", -1))
			if biome_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_biome"}
			else:
				result["auto_timescale"] = _instrument.auto_apply_timescale(biome_name, top_k)

		"configure_economy":
			var overrides = cmd.get("overrides", {})
			if not (overrides is Dictionary) or overrides.is_empty():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "empty_overrides"}
			else:
				result["configured"] = _instrument.configure_economy(overrides)

		"configure_discovery":
			var weights = cmd.get("weights", {})
			if weights is Dictionary and not weights.is_empty():
				BiomeDiscoveryForecastService.configure(weights)
				result["ok"] = true
				result["weights"] = weights
			else:
				result["ok"] = false
				result["error"] = "empty_weights"

		"configure_seed_state":
			result["seed_state"] = _instrument.configure_seed_state(cmd)

		"probe_cycle":
			var biome_name = str(cmd.get("biome", ""))
			var full_probe = bool(cmd.get("full", false))
			# Optional register targets a specific plot (plot_idx ≡ register_id) —
			# lets probes measure EACH instance of a duplicated axis.
			var probe_register := int(cmd.get("register", -1))
			var probe_data = _instrument.probe_cycle(biome_name, probe_register)
			result["probe"] = probe_data if full_probe else _slim_probe_result(probe_data)
			if _snapshot_service and _snapshot_service.has_method("show_probe_cycle_status"):
				_snapshot_service.show_probe_cycle_status(biome_name, probe_data)

		"discover_biome":
			if _instrument.has_method("action_discover_biome"):
				result["discover_biome"] = _instrument.action_discover_biome()
			# Attach discovery forecast to result
			if _farm and _farm.has_method("compute_discovery_forecast"):
				result["discovery_forecast"] = _farm.compute_discovery_forecast()

		"pressure_debug":
			# Trace _biomes_under_pressure piece by piece against the LIVE farm/qm.
			var pd_farm = _live_farm()
			var pdq = InstrumentLocator.resolve_quest_manager(pd_farm, pd_farm) if pd_farm != null else null
			result["qm_found"] = pdq != null
			if pdq != null and pd_farm != null:
				result["n_flags"] = pdq.get_all_story_flags().size() if pdq.has_method("get_all_story_flags") else -1
				result["fired"] = pd_farm.story_flags_fired.keys() if "story_flags_fired" in pd_farm else []
				var trace: Dictionary = {}
				for fl in pdq.get_all_story_flags():
					if not (fl is Dictionary):
						continue
					var fid := str(fl.get("id", ""))
					if fid not in ["chain_ends", "the_crossing", "ledger_opens", "spring_connects"]:
						continue
					var row := {"unfired": not pd_farm.story_flags_fired.has(fid), "preds": []}
					for pr in fl.get("predicates", []):
						if pr is Dictionary:
							row["preds"].append({"type": pr.get("type"), "id": pr.get("id", ""), "biome": pr.get("biome", "")})
					trace[fid] = row
				result["trace"] = trace
				result["pressured"] = BiomeDiscoveryForecastService._biomes_under_pressure(pd_farm)
				result["projection"] = pdq.get_state_projection_snapshot() if pdq.has_method("get_state_projection_snapshot") else {}

		"discovery_forecast":
			# Read-only discovery diagnostic: the forecast the KEY PATH would draw
			# from, plus farm-identity forensics across the three authorities that
			# can diverge after a load (rig _farm, GSM active_farm, and the shell's
			# QuantumInstrumentInput.farm — the farm real key presses act through).
			var df_farm = _live_farm()
			if df_farm and df_farm.has_method("compute_discovery_forecast"):
				result["forecast"] = df_farm.compute_discovery_forecast()
				result["pressured"] = BiomeDiscoveryForecastService._biomes_under_pressure(df_farm)
				result["farms"] = _discovery_farm_identities()
			else:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "forecast_unavailable"}

		"victory_lap":
			result["victory_lap"] = _instrument.victory_lap()

		"victory_lap_partial":
			var selected_biomes_raw = cmd.get("selected_biomes", [])
			var selected_biomes: Array[String] = []
			if selected_biomes_raw is Array:
				for biome_name in selected_biomes_raw:
					var b = str(biome_name)
					if b != "":
						selected_biomes.append(b)
			var max_registers = int(cmd.get("max_registers", 8))
			var milk_spend = int(cmd.get("milk_spend", 0))
			var phase_window = int(cmd.get("phase_window", 1))
			result["victory_lap_partial"] = _instrument.victory_lap_partial(
				selected_biomes,
				max_registers,
				milk_spend,
				phase_window
			)

		"batcher_metrics":
			result["metrics"] = _snapshot_service.get_batcher_metrics() if _snapshot_service else {}

		"probability_map":
			var biome_name = str(cmd.get("biome", ""))
			result["probability_map"] = _snapshot_service.get_probability_map(biome_name)

		"lindblad_snapshot":
			var biome_name = str(cmd.get("biome", ""))
			var include_populations = bool(cmd.get("include_populations", true))
			result["lindblad_snapshot"] = _snapshot_service.get_lindblad_snapshot(biome_name, include_populations)

		"balance_snapshot":
			result["balance"] = _instrument.get_balance_snapshot()

		"balance_patch":
			var patch = cmd.get("patch", {})
			if not (patch is Dictionary) or patch.is_empty():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "empty_patch"}
			else:
				var source = str(cmd.get("source", "rig_balance_patch"))
				result["balance"] = _instrument.patch_balance(patch, source)

		"balance_reset":
			result["balance"] = _instrument.reset_balance_to_default()

		"balance_export":
			var export_path = str(cmd.get("path", "user://saves/balance_profile_last.json"))
			result["balance"] = _instrument.export_balance_profile(export_path)

		"balance_load":
			var load_path = str(cmd.get("path", ""))
			result["balance"] = _instrument.load_balance_profile(load_path)

		"farm_variable_graph":
			result["farm_variable_graph"] = _instrument.get_farm_variable_graph()

		"farm_variable_graph_apply":
			var lines = cmd.get("lines", [])
			if not (lines is Array) or lines.is_empty():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "empty_graph_lines"}
			else:
				var source = str(cmd.get("source", "rig.farm_variable_graph_apply"))
				result["farm_variable_graph"] = _instrument.apply_farm_variable_graph(lines, source)

		"farm_variable_graph_load":
			var graph_path = str(cmd.get("path", ""))
			if graph_path == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_graph_path"}
			else:
				result["farm_variable_graph"] = _instrument.load_farm_variable_graph_file(graph_path)

		"action_cost":
			var action_name = str(cmd.get("name", cmd.get("action_name", "")))
			var context = cmd.get("context", {})
			if action_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_action_name"}
			elif not (context is Dictionary):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "invalid_context"}
			else:
				result["action_name"] = action_name
				result["context"] = context
				result["cost"] = _instrument.get_action_cost(action_name, context)

		"action_preflight":
			var action_name = str(cmd.get("name", cmd.get("action_name", "")))
			var context = cmd.get("context", {})
			if action_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_action_name"}
			elif not (context is Dictionary):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "invalid_context"}
			else:
				result["action_name"] = action_name
				result["context"] = context
				result["preflight"] = _instrument.preflight_action_cost(action_name, context)

		"save_game":
			var slot = int(cmd.get("slot", -1))
			var gsm = get_root().get_node_or_null("GameStateManager")
			if not gsm or not ("save_load" in gsm) or gsm.save_load == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_game_state_manager"}
			else:
				result["slot"] = slot
				result["saved"] = gsm.save_load.save_game(slot)
				result["save_path"] = gsm.get_save_path(slot) if gsm.has_method("get_save_path") else ""

		"save_game_path":
			var save_path = str(cmd.get("path", ""))
			var gsm = get_root().get_node_or_null("GameStateManager")
			if not gsm or not ("save_load" in gsm) or gsm.save_load == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_game_state_manager"}
			elif save_path == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_save_path"}
			else:
				result["path"] = save_path
				result["saved"] = gsm.save_load.save_game_to_path(save_path)

		"load_game":
			var slot = int(cmd.get("slot", -1))
			var gsm = get_root().get_node_or_null("GameStateManager")
			if not gsm:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_game_state_manager"}
			elif not ("save_load" in gsm) or gsm.save_load == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_save_load_coordinator"}
			else:
				result["slot"] = slot
				result["loaded"] = await gsm.save_load.load_and_apply(slot)
				_rebind_after_load(gsm)

		"load_game_path":
			var path = str(cmd.get("path", ""))
			var gsm = get_root().get_node_or_null("GameStateManager")
			if not gsm:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_game_state_manager"}
			elif path == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_path"}
			elif not ("save_load" in gsm) or gsm.save_load == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_save_load_coordinator"}
			else:
				result["path"] = path
				result["loaded"] = await gsm.save_load.load_and_apply_path(path)
				_rebind_after_load(gsm)

		"install_checkpoint":
			# Checkpoints are minted via save_game_path, which writes the exact same
			# GameState resource format as a save slot (SaveStore.save_state_to_path and
			# save_state both go through _atomic_save → ResourceSaver.save). So installing
			# one is a plain file copy onto the slot path — no new boot pipeline needed;
			# the caller loads it via the already-canonical load_game(slot) verb.
			var ckpt_path = str(cmd.get("path", ""))
			var install_slot = int(cmd.get("slot", -1))
			if ckpt_path == "" or install_slot < 0 or install_slot >= SaveStore.NUM_SAVE_SLOTS:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_or_invalid_path_or_slot"}
			elif not FileAccess.file_exists(ckpt_path):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "checkpoint_not_found", "path": ckpt_path}
			else:
				SaveStore.ensure_save_dir()
				var dest_path = SaveStore.get_save_path(install_slot)
				var dest_abs = ProjectSettings.globalize_path(dest_path)
				var copy_err = DirAccess.copy_absolute(ckpt_path, dest_abs)
				result["path"] = ckpt_path
				result["slot"] = install_slot
				result["dest"] = dest_path
				result["installed"] = (copy_err == OK)
				if copy_err != OK:
					result["error"] = "copy_failed"
					result["error_code"] = copy_err

		"save_info":
			var slot = int(cmd.get("slot", -1))
			var gsm = get_root().get_node_or_null("GameStateManager")
			if not gsm:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_game_state_manager"}
			else:
				result["slot"] = slot
				result["info"] = gsm.get_save_info(slot)

		"overlay_snapshot":
			var overlay_name = str(cmd.get("overlay", ""))
			if overlay_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_overlay_name"}
			else:
				var overlay_snapshot = _snapshot_service.get_overlay_snapshot(overlay_name) if _snapshot_service else {"ok": false, "error": "overlay_not_found", "overlay": overlay_name}
				result.merge(overlay_snapshot, true)

		"widget_snapshot":
			var widget_name = str(cmd.get("widget", ""))
			if widget_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_widget_name"}
			else:
				var widget_snapshot = _snapshot_service.get_widget_snapshot(widget_name) if _snapshot_service else {"ok": false, "error": "widget_not_found", "widget": widget_name}
				result.merge(widget_snapshot, true)

		"hud_snapshot":
			var hud_name = str(cmd.get("hud", ""))
			if hud_name == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_hud_name"}
			else:
				var hud_snapshot = _snapshot_service.get_hud_snapshot(hud_name) if _snapshot_service else {"ok": false, "error": "hud_not_found", "hud": hud_name}
				result.merge(hud_snapshot, true)

		"full_snapshot":
			result["snapshot"] = _snapshot_service.get_full_ui_snapshot() if _snapshot_service else {}

		"perf":
			# Engine performance monitors — fps + frame-time split so a driver can
			# localize a slowdown (script process vs physics vs rendering) per platform.
			result["fps"] = Performance.get_monitor(Performance.TIME_FPS)
			result["process_ms"] = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			result["physics_process_ms"] = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			result["static_memory_mb"] = Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)
			result["object_count"] = Performance.get_monitor(Performance.OBJECT_COUNT)
			result["node_count"] = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
			result["orphan_nodes"] = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
			result["draw_calls"] = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			result["video_mem_mb"] = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0)
			result["cpp_engine_loaded"] = ClassDB.class_exists("MultiBiomeLookaheadEngine")
			# Force-graph stage breakdown (it keeps its own rolling samples).
			var fg_stack: Array = [root]
			while not fg_stack.is_empty():
				var fg_n: Node = fg_stack.pop_back()
				for fg_ch in fg_n.get_children():
					fg_stack.push_back(fg_ch)
				if fg_n.has_method("get_perf_averages") and fg_n.has_method("get_stats"):
					result["force_graph_ms"] = fg_n.get_perf_averages()
					result["force_graph_stats"] = fg_n.get_stats()
					break

		"toggle_process":
			# Perf bisection: enable/disable _process on every node whose name contains
			# the given substring. Sample `perf` between toggles to localize a frame cost.
			var needle := str(cmd.get("node", ""))
			var enable := bool(cmd.get("enable", false))
			if needle == "":
				result = {"ok": false, "turn": turn_id, "action": action, "error": "missing_node"}
			else:
				var touched: Array = []
				var stack: Array = [root]
				while not stack.is_empty():
					var n: Node = stack.pop_back()
					for ch in n.get_children():
						stack.push_back(ch)
					if needle.to_lower() in str(n.name).to_lower():
						n.set_process(enable)
						touched.append(str(n.get_path()))
				result["touched"] = touched

		"multi_select":
			# {on: bool} — the MULTI chip's sticky checkbox mode, set through QII like the chip does.
			var ms_qi = _resolve_quantum_input()
			if ms_qi == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quantum_input"}
			else:
				ms_qi.set_multi_select_mode(bool(cmd.get("on", true)))
				result["multi_select_mode"] = bool(ms_qi.multi_select_mode)

		"instrument_state":
			# Diagnostic: read back the dispatch result (cursor ring + selection +
			# modal state) so a driver can verify input routing after key presses.
			var qi = _resolve_quantum_input()
			if qi == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quantum_input"}
			else:
				var inst = qi._instrument if ("_instrument" in qi) else null
				result["cursor_layer"] = int(qi.cursor_layer) if ("cursor_layer" in qi) else -1
				result["current_plot_idx"] = int(inst.current_plot_idx) if inst else -999
				result["current_biome"] = str(inst.current_biome) if inst else ""
				# What the 3D field's selection circle is on (-1 = no circle, -2 = no 3D field).
				result["field_sel_plot"] = -2
				var is_stack: Array = [get_root()]
				while not is_stack.is_empty():
					var is_n: Node = is_stack.pop_back()
					for is_ch in is_n.get_children():
						is_stack.push_back(is_ch)
					if is_n.has_method("rig_screen_pos_for_grid") and ("_sel_plot_idx" in is_n):
						result["field_sel_plot"] = int(is_n._sel_plot_idx)
						break
				result["in_submenu"] = (inst and inst.has_method("is_in_submenu") and inst.is_in_submenu())
				var cp = qi._confirm_pending if ("_confirm_pending" in qi) else {}
				result["confirm_pending"] = not cp.is_empty()
				result["confirm_label"] = str(cp.get("label", ""))
				var checks: Array = []
				if inst and ("checked_plots" in inst):
					for cpos in inst.checked_plots:
						checks.append([int(cpos.x), int(cpos.y)])
				result["checked_plots"] = checks
				result["multi_select_mode"] = bool(qi.multi_select_mode) if ("multi_select_mode" in qi) else false

		"quest_projection":
			# Diagnostic: the QuestStateProjectionService's view — last observables
			# (coherence, max MI, frozen loops...) + recent action history. This is
			# EXACTLY what quest state_predicates score against.
			var qp_qm = _resolve_quest_manager()
			if qp_qm == null or not qp_qm.has_method("get_state_projection_snapshot"):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_projection"}
			else:
				var qp_snap: Dictionary = qp_qm.get_state_projection_snapshot()
				var qp_obs = qp_snap.get("observables", {})
				var qp_clean: Dictionary = {}
				for ok_key in qp_obs:
					var v = qp_obs[ok_key]
					qp_clean[str(ok_key)] = v if (v is float or v is int or v is bool or v is String) else str(v)
				result["observables"] = qp_clean
				result["coherence_watermark"] = qp_snap.get("coherence_watermark", {})
				result["qubit_coherence"] = qp_snap.get("qubit_coherence", 0.0)
				var qp_hist: Array = []
				for row in qp_snap.get("recent_actions", []):
					qp_hist.append(str(row.get("action", "")))
				result["recent_actions"] = qp_hist
				# The durable ledger gate_sequence_contains actually scores against
				# (recent_actions above is the ORDERED ring, used only by gate_order).
				var qp_counters: Dictionary = {}
				var raw_counters = qp_snap.get("gate_counters", {})
				if raw_counters is Dictionary:
					for ck in raw_counters:
						qp_counters[str(ck)] = int(raw_counters[ck])
				result["gate_counters"] = qp_counters

		"quest_pred_scores":
			# Diagnostic: per-predicate soft scores for an active quest — the same
			# numbers the Arc tab shows for flags, but for quest state_predicates.
			var qps_qm = _resolve_quest_manager()
			var qps_id := int(cmd.get("quest_id", -1))
			if qps_qm == null or not qps_qm.active_quests.has(qps_id):
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_such_quest"}
			else:
				var qps_q: Dictionary = qps_qm.active_quests[qps_id]
				var qps_rows: Array = []
				for qps_pred in qps_q.get("state_predicates", []):
					qps_rows.append({
						"pred": str(qps_pred.get("type", "")),
						"score": qps_qm.evaluate_predicate_score(qps_pred) if qps_qm.has_method("evaluate_predicate_score") else -1.0,
					})
				result["scores"] = qps_rows
				result["progress"] = float(qps_q.get("progress", 0.0))

		"submenu_state":
			# Diagnostic: read the open submenu (e.g. icon_injection) so a driver can find
			# which Q/E/R slot (and page) holds a given icon before selecting it.
			var qis = _resolve_quantum_input()
			if qis == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_quantum_input"}
			else:
				var inst2 = qis._instrument if ("_instrument" in qis) else null
				result["in_submenu"] = (inst2 and inst2.has_method("is_in_submenu") and inst2.is_in_submenu())
				result["submenu_page"] = int(qis._submenu_page) if ("_submenu_page" in qis) else 0
				var sm = qis._current_submenu if ("_current_submenu" in qis) else {}
				var acts = sm.get("actions", {}) if sm is Dictionary else {}
				var slots: Dictionary = {}
				for slot_key in ["Q", "E", "R"]:
					if acts.has(slot_key):
						var a = acts[slot_key]
						# icon is a Dictionary for icon-injection slots but a String
						# (svg path) for gate slots — reading .get on a String
						# crashed this whole handler (bare result, no fields).
						var a_icon = a.get("icon", {}) if a is Dictionary else {}
						var ic: Dictionary = a_icon if a_icon is Dictionary else {}
						slots[slot_key] = {
							"label": str(a.get("label", "")) if a is Dictionary else "",
							"action": str(a.get("action", "")) if a is Dictionary else "",
							"north": str(ic.get("north", "")), "south": str(ic.get("south", ""))}
				result["slots"] = slots

		"press_key":
			# "ctrl+f" names a Ctrl press (Ctrl is not a chord key: it does what the plain
			# key does). "hold": true keeps the key down past the game's hold time.
			var pk_cmd: Dictionary = cmd.duplicate()
			var pk_ctrl := bool(cmd.get("ctrl", false))
			if str(pk_cmd.get("key", "")).to_lower().begins_with("ctrl+"):
				pk_ctrl = true
				pk_cmd["key"] = str(pk_cmd["key"]).substr(5)
			var keycode = _extract_keycode(pk_cmd)
			if keycode == KEY_UNKNOWN:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "unknown_key"}
			else:
				result["press_key"] = await _press_key(
					keycode,
					bool(cmd.get("shift", false)),
					int(cmd.get("settle_frames", 2)),
					pk_ctrl,
					bool(cmd.get("hold", false))
				)

		"key_sequence":
			var keys = cmd.get("keys", [])
			if not (keys is Array) or keys.is_empty():
				result = {"ok": false, "turn": turn_id, "action": action, "error": "empty_keys"}
			else:
				var steps: Array = []
				for item in keys:
					var key_cmd: Dictionary = item if item is Dictionary else {"key": str(item)}
					var keycode = _extract_keycode(key_cmd)
					if keycode == KEY_UNKNOWN:
						steps.append({"ok": false, "error": "unknown_key", "raw": item})
						result["ok"] = false
						result["error"] = "unknown_key"
						break
					steps.append(await _press_key(
						keycode,
						bool(key_cmd.get("shift", false)),
						int(key_cmd.get("settle_frames", 2))
					))
				result["key_sequence"] = {"count": steps.size(), "steps": steps}

		"set_window_size":
			# Resize the headed window so we can verify responsive layout at various
			# resolutions (the action bar / hat rows reflow on the window's resized signal).
			var ww := int(cmd.get("w", 1280))
			var wh := int(cmd.get("h", 720))
			DisplayServer.window_set_size(Vector2i(ww, wh))
			await process_frame
			await process_frame
			await process_frame
			var got := DisplayServer.window_get_size()
			result["window_size"] = {"w": got.x, "h": got.y}

		"presentation":
			# Capture-only (the rig never ships): hide the transient layers so a
			# screenshot shows the farm, not this moment's notifications.
			# {"toasts": false} hides the hint-toast stack; {"banner": false} the
			# objective banner. Omitted keys are left as they are.
			var pr_done := {}
			for pr_pair in [["toasts", "HintToastStack"], ["banner", "BannerLines"]]:
				if cmd.has(pr_pair[0]):
					var pr_node = get_root().find_child(str(pr_pair[1]), true, false)
					if pr_node is CanvasItem:
						(pr_node as CanvasItem).visible = bool(cmd.get(pr_pair[0]))
						pr_done[pr_pair[0]] = bool(cmd.get(pr_pair[0]))
			# {"hud": false} hides everything but the 3D field: the PlayerShell,
			# every CanvasItem sibling of the field, and every CanvasLayer.
			# {"hud": true} restores exactly what it hid.
			var pr_field = get_root().find_child("QuantumField3D", true, false)
			if cmd.has("hud"):
				if not bool(cmd.get("hud")):
					var pr_hidden: Array = []
					var pr_targets: Array = get_root().find_children("*", "CanvasLayer", true, false)
					var pr_shell = get_root().find_child("PlayerShell", true, false)
					if pr_shell != null:
						pr_targets.append(pr_shell)
					if pr_field != null and pr_field.get_parent() != null:
						for pr_sib in pr_field.get_parent().get_children():
							if pr_sib != pr_field:
								pr_targets.append(pr_sib)
					for pr_t in pr_targets:
						if (pr_t is CanvasItem or pr_t is CanvasLayer) and pr_t.visible \
								and not (pr_field != null and pr_t.is_ancestor_of(pr_field)):
							pr_t.visible = false
							pr_hidden.append(pr_t)
					set_meta("pr_hidden", pr_hidden)
					pr_done["hud"] = {"visible": false, "hidden": pr_hidden.size()}
				else:
					for pr_t in get_meta("pr_hidden", []):
						if is_instance_valid(pr_t):
							pr_t.visible = true
					set_meta("pr_hidden", [])
					pr_done["hud"] = {"visible": true}
			# {"zoom": k} moves the field's camera k× its distance from the pivot
			# (k < 1 is closer); {"zoom": 1} puts it back.
			if cmd.has("zoom") and pr_field != null and "_cam" in pr_field and pr_field._cam != null:
				if not pr_field.has_meta("pr_cam0"):
					pr_field.set_meta("pr_cam0", pr_field._cam.position)
				pr_field._cam.position = (pr_field.get_meta("pr_cam0") as Vector3) * float(cmd.get("zoom"))
				pr_done["zoom"] = float(cmd.get("zoom"))
			result["presentation"] = pr_done

		"screenshot":
			# Capture the rendered viewport to a PNG (headed mode only — headless has no
			# render target). Returns the globalized absolute path for the caller to read.
			var shot_path = str(cmd.get("path", "user://rig/shot.png"))
			await process_frame
			await process_frame
			var vp = get_root()
			var img = vp.get_texture().get_image() if (vp and vp.get_texture()) else null
			if img == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_render_target"}
			else:
				var err = img.save_png(shot_path)
				result["screenshot"] = {
					"path": shot_path,
					"abs": ProjectSettings.globalize_path(shot_path),
					"saved": err == OK, "w": img.get_width(), "h": img.get_height(),
				}

		"start_from_title":
			# RIG_DRIVE_TITLE companion: drive the real title→start path. Optionally press
			# `keys` first (e.g. ["F","F"] = open the X menu + start the default scenario,
			# exactly the player's "F twice"). Then ensure the game actually booted — if the
			# menu path didn't start it, call start_game directly (the same entrypoint the
			# EscapeMenu uses), so the welcome appears either way. Finally resolve farm+shell.
			if _app_root == null:
				result = {"ok": false, "turn": turn_id, "action": action, "error": "no_app_root"}
			else:
				var keys = cmd.get("keys", [])
				if keys is Array:
					for k in keys:
						var kc = _extract_keycode({"key": str(k)})
						if kc != KEY_UNKNOWN:
							await _press_key(kc, false, int(cmd.get("settle_frames", 8)))
				if not (_app_root.game_root and is_instance_valid(_app_root.game_root)):
					await _app_root.start_game(_pending_boot_request)
				_shell = _app_root.get_player_shell()
				_farm = _app_root.game_root.farm if (_app_root.game_root and is_instance_valid(_app_root.game_root)) else null
				# The real menu flow closes the EscapeMenu when it launches a game; the
				# direct-start fallback must match, or the lingering menu sits on the
				# overlay stack and eats every gameplay key (G/H/J → EscapeMenu, consumed).
				if _shell and "overlay_manager" in _shell and _shell.overlay_manager:
					var sft_om = _shell.overlay_manager
					if sft_om.has_method("_close_registered_overlay"):
						sft_om._close_registered_overlay("escape_menu")
				if _shell and _shell.has_method("set_farm_attached"):
					_shell.set_farm_attached(true)
				if _shell:
					_snapshot_service = InstrumentLocator.resolve_snapshot_service(_shell)
					_instrument = InstrumentLocator.resolve_quantum_instrument(_shell)
				result["start_from_title"] = {
					"farm": _farm != null, "shell": _shell != null,
					"game_root": _app_root.game_root != null,
				}

		"stop":
			result["stopped"] = true
			result["__stop__"] = true

		"ping":
			result["pong"] = true
			result["uptime_ms"] = Time.get_ticks_msec()

		_:
			result = {"ok": false, "turn": turn_id, "action": action, "error": "unknown_action"}

	result["duration_ms"] = Time.get_ticks_msec() - started
	return result


func _write_result(payload: Dictionary) -> void:
	var line = JSON.stringify(payload)
	var file = _ensure_result_writer()
	if not file:
		return
	file.store_line(line)
	file.flush()


func _ensure_result_writer() -> FileAccess:
	if _result_writer:
		return _result_writer
	var result_file_path = ProjectSettings.globalize_path(_result_path)
	_result_writer = FileAccess.open(result_file_path, FileAccess.READ_WRITE)
	if not _result_writer:
		_result_writer = FileAccess.open(result_file_path, FileAccess.WRITE)
	if _result_writer:
		_result_writer.seek_end()
	return _result_writer


func _ensure_rig_dir() -> void:
	var rig_dir = ProjectSettings.globalize_path("user://rig")
	DirAccess.make_dir_recursive_absolute(rig_dir)


func _write_bridge_ready_sentinel() -> void:
	var path = ProjectSettings.globalize_path(_bridge_sentinel_path)
	var file = FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return
	file.store_line(str(OS.get_process_id()))
	file.close()


func _clear_bridge_ready_sentinel() -> void:
	var path = ProjectSettings.globalize_path(_bridge_sentinel_path)
	if not FileAccess.file_exists(path):
		return
	var sentinel_pid = -1
	var file = FileAccess.open(path, FileAccess.READ)
	if file:
		var raw = file.get_as_text().strip_edges()
		file.close()
		sentinel_pid = int(raw) if raw.is_valid_int() else -1
	if sentinel_pid == -1 or sentinel_pid == OS.get_process_id():
		DirAccess.remove_absolute(path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if _result_writer:
			_result_writer.flush()
			_result_writer.close()
			_result_writer = null
		_clear_bridge_ready_sentinel()


func _apply_rig_logger_profile() -> void:
	var verbose = get_root().get_node_or_null("VerboseConfig")
	if not verbose:
		return
	var profile = OS.get_environment("RIG_LOG_PROFILE").to_lower()
	if profile == "":
		profile = "quiet"
	var overrides_raw = OS.get_environment("RIG_LOG_CATEGORY_LEVELS")
	verbose.apply_runtime_profile(profile, overrides_raw)


func _slim_offers(
	offers: Array,
	include_reward_resources: bool = true,
	include_market_projection: bool = true
) -> Array:
	var slim: Array = []
	for offer in offers:
		var quest_type = int(offer.get("type", -1))
		var completion_action = "complete_quest" if quest_type == 0 else "complete_or_claim"
		var row = {
			"id": offer.get("id", -1),
			"faction": offer.get("faction", ""),
			"type": quest_type,
			"resource": offer.get("resource", ""),
			"quantity": offer.get("quantity", 0),
			"reward_icon_north": offer.get("reward_icon_north", ""),
			"reward_icon_south": offer.get("reward_icon_south", ""),
			"completion_action": completion_action,
			"biome": offer.get("biome", ""),
			"is_biome_native": bool(offer.get("is_biome_native", false)),
		}
		if include_market_projection and offer.has("market_projection"):
			row["market_projection"] = offer.get("market_projection", {})
		if include_reward_resources:
			row["reward_resources"] = offer.get("reward_resources", {})
		slim.append(row)
	return slim


func _slim_active_quests(quests: Array) -> Array:
	var slim: Array = []
	for quest in quests:
		if not (quest is Dictionary):
			continue
		slim.append({
			"id": quest.get("id", -1),
			"faction": quest.get("faction", ""),
			"type": int(quest.get("type", -1)),
			"status": quest.get("status", ""),
			"resource": quest.get("resource", ""),
			"quantity": quest.get("quantity", 0),
			"time_limit": quest.get("time_limit", -1),
			"reward_icon_north": quest.get("reward_icon_north", ""),
			"reward_icon_south": quest.get("reward_icon_south", ""),
			"offered_at": int(quest.get("offered_at", 0)),
			"accepted_at": int(quest.get("accepted_at", 0)),
			"source_flag": str(quest.get("source_flag", "")),
		})
	return slim


func _slim_probe_result(probe: Dictionary) -> Dictionary:
	if not (probe is Dictionary):
		return {"success": false, "error": "invalid_probe_payload"}
	if not bool(probe.get("success", false)):
		return {
			"success": false,
			"stage": str(probe.get("stage", "")),
			"error": str(probe.get("error", "")),
			"active_biome": str(probe.get("active_biome", ""))
		}
	var attend = probe.get("attend", {})
	var measure = probe.get("measure", {})
	var pop = probe.get("pop", {})
	return {
		"success": true,
		"active_biome": str(probe.get("active_biome", "")),
		"attend": {
			"success": bool(attend.get("success", false)),
			"register_id": int(attend.get("register_id", -1)),
			"biome_name": str(attend.get("biome_name", ""))
		},
		"measure": {
			"success": bool(measure.get("success", false)),
			"outcome": str(measure.get("outcome", "")),
			"probability": float(measure.get("probability", 0.0))
		},
		"pop": {
			"success": bool(pop.get("success", false)),
			"resource": str(pop.get("resource", "")),
			"amount": int(pop.get("amount", 0))
		}
	}


func _probe_cycle(biome_name: String) -> Dictionary:
	if not _farm or not ("terminal_pool" in _farm) or not _farm.terminal_pool:
		return {"success": false, "error": "no_terminal_pool"}
	if not _farm.grid or not _farm.grid.has_biomes():
		return {"success": false, "error": "no_biomes"}
	var biome = _farm.grid.get_biome(biome_name)
	if not biome:
		return {"success": false, "error": "unknown_biome"}

	# Keep visual runs "following" the active biome while rig probes.
	var active_biome_manager = get_root().get_node_or_null("ActiveBiomeManager")
	if active_biome_manager and active_biome_manager.has_method("set_active_biome"):
		active_biome_manager.set_active_biome(biome_name)
	var obs = get_root().get_node_or_null("ObservationFrame")
	if obs and obs.has_method("set_neutral_biome"):
		obs.set_neutral_biome(biome_name)

	var attend = ProbeActions.action_attend(_farm.terminal_pool, biome, _farm.economy)
	if not attend.get("success", false):
		var attend_fail = {"success": false, "stage": "attend", "details": attend}
		if _snapshot_service and _snapshot_service.has_method("show_probe_cycle_status"):
			_snapshot_service.show_probe_cycle_status(biome_name, attend_fail)
		return attend_fail
	var terminal = attend.get("terminal", null)
	var measure = ProbeActions.action_measure(terminal, biome, _farm.economy)
	if not measure.get("success", false):
		var measure_fail = {"success": false, "stage": "measure", "details": measure}
		if _snapshot_service and _snapshot_service.has_method("show_probe_cycle_status"):
			_snapshot_service.show_probe_cycle_status(biome_name, measure_fail)
		return measure_fail
	var pop = ProbeActions.action_pop(terminal, _farm.terminal_pool, _farm.economy, _farm)
	var out = {"success": true, "attend": attend, "measure": measure, "pop": pop, "active_biome": biome_name}
	if _snapshot_service and _snapshot_service.has_method("show_probe_cycle_status"):
		_snapshot_service.show_probe_cycle_status(biome_name, out)
	return out


func _configure_seed_state(cmd: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": true}
	var gsm = get_root().get_node_or_null("GameStateManager")
	if not gsm or not gsm.current_state:
		return {"ok": false, "error": "no_game_state"}

	var known_icons = _sanitize_known_icons(cmd.get("known_icons", []))
	if not known_icons.is_empty():
		if _farm and _farm.has_method("set_known_icons"):
			_farm.set_known_icons(known_icons)
		gsm.current_state.known_icons = known_icons.duplicate(true)
		out["known_icons"] = known_icons

	var unlocked_biomes = _sanitize_biomes(cmd.get("unlocked_biomes", []))
	if not unlocked_biomes.is_empty():
		gsm.current_state.unlocked_biomes = unlocked_biomes.duplicate()
		if unlocked_biomes.size() > 0 and str(gsm.current_state.active_biome_name) == "":
			gsm.current_state.active_biome_name = str(unlocked_biomes[0])
		out["unlocked_biomes"] = unlocked_biomes
		var default_pool: Array[String] = []
		var obs = get_root().get_node_or_null("ObservationFrame")
		if obs and obs.has_method("get_loadable_biomes"):
			default_pool = obs.get_loadable_biomes()
		else:
			default_pool = ["StarterForest", "Village", "BioticFlux", "StellarForges", "FungalNetworks", "VolcanicWorlds"]
		var pool: Array[String] = []
		for biome_name in default_pool:
			if biome_name not in unlocked_biomes:
				pool.append(biome_name)
		gsm.current_state.unexplored_biome_pool = pool
		var active_biome_manager = get_root().get_node_or_null("ActiveBiomeManager")
		if active_biome_manager and active_biome_manager.has_method("set_biome_order"):
			active_biome_manager.set_biome_order(unlocked_biomes)

	var unexplored_biomes = _sanitize_biomes(cmd.get("unexplored_biomes", []))
	if not unexplored_biomes.is_empty():
		gsm.current_state.unexplored_biome_pool = unexplored_biomes.duplicate()
		out["unexplored_biomes"] = unexplored_biomes

	var active_biome = str(cmd.get("active_biome", ""))
	if active_biome != "":
		gsm.current_state.active_biome_name = active_biome
		var obs2 = get_root().get_node_or_null("ObservationFrame")
		if obs2 and obs2.has_method("set_neutral_biome"):
			obs2.set_neutral_biome(active_biome)
		var active_biome_manager2 = get_root().get_node_or_null("ActiveBiomeManager")
		if active_biome_manager2 and active_biome_manager2.has_method("set_active_biome"):
			active_biome_manager2.set_active_biome(active_biome)
		out["active_biome"] = active_biome

	var policy_graph_path = str(cmd.get("policy_graph_path", ""))
	if policy_graph_path != "":
		gsm.current_state.policy_graph_path = policy_graph_path
		out["policy_graph_path"] = policy_graph_path

	var policy_graph_jsonl = cmd.get("policy_graph_jsonl", [])
	if policy_graph_jsonl is Array:
		var typed_lines: Array[String] = []
		for raw_line in policy_graph_jsonl:
			var line = str(raw_line).strip_edges()
			if line != "":
				typed_lines.append(line)
		gsm.current_state.policy_graph_jsonl = typed_lines
		if not typed_lines.is_empty():
			out["policy_graph_jsonl"] = typed_lines

	return out


## Delegate to QuantumInstrument static helpers to avoid duplicate implementations.
func _sanitize_biomes(raw) -> Array[String]:
	return QuantumInstrumentClass._sanitize_biomes(raw)


func _sanitize_known_icons(raw) -> Array:
	return QuantumInstrumentClass._sanitize_known_icons(raw)


func _perform_time_skip(phrames: int, delta: float) -> Dictionary:
	if _instrument and _instrument.has_method("time_skip"):
		return _instrument.time_skip(phrames, delta)
	return {"ok": false, "error": "no_quantum_instrument"}


## Rebuild every named biome's H+L operators from canonical (picking up the current
## BalanceConfig physics override) and reset it to ground. The reservoir-sweep retune
## primitive — reuses the instrument's canonical-rebuild path.
func _reservoir_rebuild_all(biome_names: Array) -> void:
	if _instrument == null or not _instrument.has_method("_rebuild_operators_after_shrink"):
		return
	for bn in biome_names:
		var biome = _farm.grid.get_biome(str(bn)) if (_farm and _farm.grid) else null
		if biome and biome.quantum_computer:
			_instrument._rebuild_operators_after_shrink(biome)
			if biome.quantum_computer.has_method("initialize_ground_state"):
				biome.quantum_computer.initialize_ground_state()


## Mean pairwise mutual information across a biome's qubits — the reservoir's
## "integration" (how much its parts share information). 0 for <2 qubits.
func _mean_mutual_information(qc) -> float:
	# Reads the native MI cache (populated by the lookahead each step) — the
	# GDScript per-pair recompute was deleted 2026-07-06.
	var nq := 0
	if "register_map" in qc and qc.register_map:
		nq = int(qc.register_map.num_qubits)
	if nq < 2 or not qc.has_cached_mi():
		return 0.0
	var total := 0.0
	var pairs := 0
	for i in range(nq):
		for j in range(i + 1, nq):
			total += float(qc.get_cached_mutual_information(i, j))
			pairs += 1
	return total / float(maxi(pairs, 1))


func _parse_wait_threshold(raw) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	for key in raw.keys():
		var emoji = str(key)
		if emoji == "":
			continue
		var amount = float(raw.get(key, 0.0))
		if amount > 0.0:
			out[emoji] = amount
	return out


func _get_resource_map() -> Dictionary:
	if not _instrument:
		return {}
	var snap = _instrument.get_resource_snapshot()
	if not (snap is Dictionary):
		return {}
	var resources = snap.get("resources", {})
	return resources if resources is Dictionary else {}


func _get_policy_snapshot(include_offers: bool = true, include_grid: bool = true) -> Dictionary:
	if not _instrument:
		return {}
	if _instrument.has_method("get_policy_snapshot"):
		var bundled = _instrument.get_policy_snapshot(include_offers, include_grid)
		if bundled is Dictionary:
			return bundled
	return {}


func _resource_threshold_met(resources: Dictionary, threshold: Dictionary) -> bool:
	if threshold.is_empty():
		return false
	for emoji in threshold.keys():
		var target = float(threshold.get(emoji, 0.0))
		if float(resources.get(emoji, 0.0)) < target:
			return false
	return true


func _resolve_quest_manager():
	if _shell and "quest_manager" in _shell:
		var shell_qm = _shell.quest_manager
		if shell_qm:
			return shell_qm
	var autoload_qm = get_root().get_node_or_null("/root/QuestManager")
	if autoload_qm:
		return autoload_qm
	var local_qm = get_root().get_node_or_null("QuestManager")
	if local_qm:
		return local_qm
	if _shell:
		var child_qm = _shell.get_node_or_null("QuestManager")
		if child_qm:
			return child_qm
	return null


func _resolve_quantum_input():
	if not _shell:
		return null
	for node in get_nodes_in_group("quantum_instrument_input"):
		if node and (_shell == node or _shell.is_ancestor_of(node)):
			return node
	return null


func _resolve_overlay_manager():
	if _shell and "overlay_manager" in _shell:
		return _shell.overlay_manager
	return null


func _find_named(node: Node, target: String) -> Node:
	if str(node.name) == target:
		return node
	for child in node.get_children():
		var hit := _find_named(child, target)
		if hit != null:
			return hit
	return null


func _collect_visible_text(node: Node, out: Array) -> void:
	# Only text a player can actually see: skip invisible subtrees entirely.
	if node is CanvasItem and not (node as CanvasItem).visible:
		return
	if node is Label:
		var t := str((node as Label).text).strip_edges()
		if t != "":
			out.append({"node": str(node.name), "text": t})
	elif node.has_method("set_tokens") and node.has_method("text"):   # a GlyphLine
		# A glyph line draws its tokens itself (no Label child): its sentence is what a
		# player reads, so a text seat reads it too.
		var gt := str(node.text()).strip_edges()
		if gt != "":
			out.append({"node": str(node.name), "text": gt})
	elif node is RichTextLabel:
		var rt := str((node as RichTextLabel).get_parsed_text()).strip_edges()
		if rt != "":
			out.append({"node": str(node.name), "text": rt})
	for child in node.get_children():
		_collect_visible_text(child, out)


func _extract_keycode(cmd: Dictionary) -> int:
	var explicit = int(cmd.get("keycode", KEY_UNKNOWN))
	if explicit != KEY_UNKNOWN and explicit > 0:
		return explicit
	return _keycode_from_name(str(cmd.get("key", "")))


func _keycode_from_name(key_name: String) -> int:
	var raw = key_name.strip_edges()
	if raw == "":
		return KEY_UNKNOWN
	var upper = raw.to_upper()
	match upper:
		"ESC", "ESCAPE":
			return KEY_ESCAPE
		"TAB":
			return KEY_TAB
		"SPACE":
			return KEY_SPACE
		";", "SEMICOLON":
			return KEY_SEMICOLON
		"'", "APOSTROPHE", "QUOTE":
			return KEY_APOSTROPHE
		"-", "MINUS":
			return KEY_MINUS
		"=", "EQUAL", "EQUALS", "PLUS":
			return KEY_EQUAL
		",", "COMMA":
			return KEY_COMMA
		".", "PERIOD", "DOT":
			return KEY_PERIOD
		"/", "SLASH":
			return KEY_SLASH
		"[", "BRACKETLEFT":
			return KEY_BRACKETLEFT
		"]", "BRACKETRIGHT":
			return KEY_BRACKETRIGHT
		_:
			return OS.find_keycode_from_string(upper)


func _route_rig_key_event(event: InputEventKey) -> void:
	# Inject through the engine's real dispatch (push_input) so the whole live tree sees
	# the event exactly as a hardware key would: PlayerShell._input → overlay stack →
	# Farm._unhandled_input → QuantumInstrumentInput._unhandled_key_input.
	#
	# This replaces hand-routing (_shell._input + _unhandled_key_input called directly and
	# gated on Viewport.is_input_handled()). That flag is only RESET inside push_input();
	# calling the handlers directly left it stuck `true` after the first consumed key, so
	# every later QII action (hat switch, measure, …) short-circuited before reaching QII.
	# push_input() resets it per event and dispatches in the correct order, in both headed
	# and headless modes (the synchronous push_input is not the async Input.parse_input_event
	# the earlier note warned about).
	var viewport: Viewport = root
	if viewport:
		viewport.push_input(event, true)
	elif _shell and _shell.has_method("_input"):
		_shell._input(event)


func _push_key_event(keycode: int, pressed: bool, shift: bool = false, ctrl: bool = false) -> bool:
	if keycode == KEY_UNKNOWN or keycode <= 0:
		return false
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = pressed
	event.echo = false
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	_route_rig_key_event(event)
	return true


func _wait_settle_frames(count: int = 2) -> void:
	for _i in range(max(1, count)):
		await process_frame


func _press_key(keycode: int, shift: bool = false, settle_frames: int = 2, ctrl: bool = false, hold: bool = false) -> Dictionary:
	if not _push_key_event(keycode, true, shift, ctrl):
		return {"ok": false, "error": "unknown_keycode", "keycode": keycode}
	await process_frame
	if hold:
		# Keep the key down past the game's own hold time (the pointer's hold-to-gather
		# time), counted on the game's clock, one frame at a time so the game sees it.
		var hold_from := Time.get_ticks_msec()
		var hold_for_msec := int((PlotTile.LONG_PRESS_TIME + 0.15) * 1000.0)
		while Time.get_ticks_msec() - hold_from < hold_for_msec:
			await process_frame
	_push_key_event(keycode, false, shift, ctrl)
	await _wait_settle_frames(settle_frames)
	return {
		"ok": true,
		"keycode": keycode,
		"shift": shift,
		"hold": hold,
		"settle_frames": max(1, settle_frames),
	}


func _close_player_overlays_via_input(max_presses: int = 4) -> void:
	if not _shell or not _shell.has_method("_any_menu_open"):
		return
	for _i in range(max_presses):
		if not _shell._any_menu_open():
			return
		await _press_key(KEY_ESCAPE, false, 2)


# Map tool group numbers to the current archetype-hat keycodes.
func _tool_group_keycode(group_num: int) -> int:
	match group_num:
		1:
			return KEY_0
		2:
			return KEY_4
		3:
			return KEY_8
		4:
			return KEY_7
	return KEY_UNKNOWN


func _ensure_tool_group_mode(group_num: int, mode_name: String = "") -> Dictionary:
	# ToolConfig group API replaced by frame API — tool group mode unavailable in headless.
	return {"ok": false, "error": "tool_group_mode_unavailable_headless", "group": group_num}


func _sort_vec2i(a: Vector2i, b: Vector2i) -> bool:
	return a.x < b.x if a.x != b.x else a.y < b.y


func _get_sorted_biome_positions(biome_name: String) -> Array[Vector2i]:
	var positions: Array[Vector2i] = []
	if _instrument and _instrument.has_method("get_biome_positions"):
		var raw = _instrument.get_biome_positions(biome_name)
		if raw is Array:
			for pos in raw:
				if pos is Vector2i:
					positions.append(pos)
	if positions.size() > 1:
		positions.sort_custom(_sort_vec2i)
	return positions


func _get_plot_for_position(pos: Vector2i):
	if not _farm or not ("grid" in _farm) or not _farm.grid or not _farm.grid.has_method("get_plot"):
		return null
	return _farm.grid.get_plot(pos)


func _find_plot_index_for_state(biome_name: String, desired_state: String) -> int:
	for pos in _get_sorted_biome_positions(biome_name):
		var plot = _get_plot_for_position(pos)
		if not plot:
			continue
		var terminal = plot.get("terminal")
		match desired_state:
			"banked":
				if terminal and terminal.has_method("has_banked") and terminal.has_banked():
					return int(pos.x)
			"measurable":
				if terminal and terminal.has_method("can_measure") and terminal.can_measure():
					return int(pos.x)
			"terminal":
				if terminal:
					return int(pos.x)
	return -1


func _select_biome_via_input(biome_name: String) -> Dictionary:
	if biome_name == "":
		return {"ok": false, "error": "missing_biome"}
	var active_biome_mgr = get_root().get_node_or_null("/root/ActiveBiomeManager")
	if not active_biome_mgr:
		return {"ok": false, "error": "no_active_biome_manager", "biome": biome_name}
	if str(active_biome_mgr.get_active_biome()) == biome_name:
		return {"ok": true, "biome": biome_name, "already_active": true}
	for slot_idx in range(int(active_biome_mgr.get_slot_count())):
		if str(active_biome_mgr.get_biome_for_slot(slot_idx)) != biome_name:
			continue
		var key_name = str(active_biome_mgr.get_slot_key(slot_idx))
		var keycode = _keycode_from_name(key_name)
		if keycode == KEY_UNKNOWN:
			return {"ok": false, "error": "unknown_biome_key", "biome": biome_name, "key": key_name}
		await _press_key(keycode, false, 2)
		return {"ok": str(active_biome_mgr.get_active_biome()) == biome_name, "biome": biome_name, "key": key_name}
	return {"ok": false, "error": "biome_not_on_slot_bar", "biome": biome_name}


func _select_plot_via_input(plot_idx: int) -> Dictionary:
	var plot_keys = InputBindingRegistry.get_plot_keys()
	if plot_idx < 0 or plot_idx >= plot_keys.size():
		return {"ok": false, "error": "plot_idx_out_of_range", "plot_idx": plot_idx}
	var key_label = str(plot_keys[plot_idx])
	var keycode = InputBindingRegistry.get_keycode_for_label(key_label)
	if keycode == KEY_UNKNOWN:
		return {"ok": false, "error": "unknown_plot_key", "plot_idx": plot_idx, "key": key_label}
	await _press_key(keycode, false, 2)
	return {"ok": true, "plot_idx": plot_idx, "key": key_label}


func _open_quest_board_via_input() -> Dictionary:
	await _close_player_overlays_via_input()
	var overlay_manager = _resolve_overlay_manager()
	var board = overlay_manager.get_overlay("quests") if overlay_manager and overlay_manager.has_method("get_overlay") else null
	if board and board.visible:
		return {"ok": true, "already_open": true}
	await _press_key(KEY_C, false, 2)
	board = overlay_manager.get_overlay("quests") if overlay_manager and overlay_manager.has_method("get_overlay") else null
	return {"ok": board != null and board.visible, "opened": board != null and board.visible}



## Sibling: ReelRunner._positions — intentionally divergent (arrays-only,
## singular `position`, fallback on any empty parse). Divergence is by design.
func _parse_positions(raw_positions, biome_name: String) -> Array[Vector2i]:
	# Parse positions from JSON array [[x,y],...] or fall back to biome positions.
	var positions: Array[Vector2i] = []
	if raw_positions is Array and not raw_positions.is_empty():
		for entry in raw_positions:
			if entry is Array and entry.size() >= 2:
				positions.append(Vector2i(int(entry[0]), int(entry[1])))
			elif entry is Dictionary:
				if entry.has("x") and entry.has("y"):
					positions.append(Vector2i(int(entry.get("x", 0)), int(entry.get("y", 0))))
			elif entry is String:
				var raw = str(entry).strip_edges()
				if raw.begins_with("(") and raw.ends_with(")"):
					raw = raw.substr(1, raw.length() - 2)
				var parts = raw.split(",", false)
				if parts.size() >= 2:
					var x_raw = parts[0].strip_edges()
					var y_raw = parts[1].strip_edges()
					if x_raw.is_valid_int() and y_raw.is_valid_int():
						positions.append(Vector2i(int(x_raw), int(y_raw)))
	elif biome_name != "" and _snapshot_service:
		var biome_positions = _instrument.get_biome_positions(biome_name) if _instrument else []
		for pos in biome_positions:
			positions.append(pos)
	return positions


func _allow_rig_resource_injection() -> bool:
	return RuntimeEnv.allow_resource_injection()


## A load swaps in a FRESH farm (SaveLoadCoordinator._attach_state_to_fresh_farm),
## so every cached reference here goes stale — story_flags/discovery_forecast/etc.
## would silently read the shut-down pre-load farm (empty flags, no pressure).
## Rebind everything the way boot did.
func _rebind_after_load(gsm) -> void:
	if gsm and "active_farm" in gsm and gsm.active_farm:
		_farm = gsm.active_farm
	if _shell:
		_instrument = InstrumentLocator.resolve_quantum_instrument(_shell)
		_snapshot_service = InstrumentLocator.resolve_snapshot_service(_shell)


## GSM farm_ready listener — the authoritative rebind. Fires after EVERY lane
## finishes state application, including restart_into's async completion that
## _rebind_after_load races (slot load: load_and_apply returns before the new
## farm exists, so the immediate rebind is a no-op and _farm stays freed).
func _on_gsm_farm_ready(farm: Node, _state) -> void:
	if farm != null and is_instance_valid(farm):
		_farm = farm
	if _shell == null or not is_instance_valid(_shell):
		_shell = InstrumentLocator.resolve_player_shell(get_root())
	if _shell:
		_instrument = InstrumentLocator.resolve_quantum_instrument(_shell)
		_snapshot_service = InstrumentLocator.resolve_snapshot_service(_shell)


## Live farm for diagnostics: never hand a freed ref to a typed locator param
## (freed Object into `scope: Node` is a hard script error, not a null).
func _live_farm():
	if _farm != null and is_instance_valid(_farm):
		return _farm
	var gsm = get_root().get_node_or_null("GameStateManager")
	var af = gsm.get_active_farm() if gsm and gsm.has_method("get_active_farm") else null
	if af != null and is_instance_valid(af):
		_farm = af
	return af


## Farm-identity forensics for the discovery diagnostics (read-only). After a
## load, three farm refs can silently diverge: the rig's _farm, GSM's
## active_farm, and the shell's QuantumInstrumentInput.farm (the one real key
## presses dispatch through). Discovery served off the wrong one is invisible
## without this readout.
func _discovery_farm_identities() -> Dictionary:
	var out: Dictionary = {}
	out["rig_farm"] = _farm_identity(_farm)
	var gsm = get_root().get_node_or_null("GameStateManager")
	var gsm_farm = gsm.active_farm if gsm and "active_farm" in gsm else null
	out["gsm_farm"] = _farm_identity(gsm_farm)
	var shell = InstrumentLocator.resolve_player_shell(get_root())
	var qii = shell.instrument_input if shell and "instrument_input" in shell else null
	var qii_farm = qii.farm if qii != null and is_instance_valid(qii) and "farm" in qii else null
	out["keypath_farm"] = _farm_identity(qii_farm)
	var shell_instrument = shell.quantum_instrument if shell and "quantum_instrument" in shell else null
	var si_farm = shell_instrument.farm if shell_instrument != null and is_instance_valid(shell_instrument) and "farm" in shell_instrument else null
	out["shell_instrument_farm"] = _farm_identity(si_farm)
	out["converged"] = (
		out["rig_farm"].get("id", -1) == out["gsm_farm"].get("id", -2)
		and out["gsm_farm"].get("id", -1) == out["keypath_farm"].get("id", -2)
		and out["gsm_farm"].get("id", -1) == out["shell_instrument_farm"].get("id", -2)
	)
	return out


func _farm_identity(f) -> Dictionary:
	if f == null:
		return {"id": -1, "valid": false, "in_tree": false, "fired": -1}
	if not is_instance_valid(f):
		return {"id": -1, "valid": false, "in_tree": false, "fired": -1, "note": "freed"}
	return {
		"id": f.get_instance_id(),
		"valid": true,
		"in_tree": f.is_inside_tree(),
		"fired": (f.story_flags_fired.size() if "story_flags_fired" in f else -1),
	}
