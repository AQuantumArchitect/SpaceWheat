extends "res://tests/smoke_test_base.gd"

# Run via test_save_navigation_v12.py. Both loads must build a fresh Farm.
const Routes := preload("res://Core/Instrumentation/ChartRoutes.gd")
const CLOCK := 86423.625


func _init() -> void:
	call_deferred("_run")


func _check_ready_density(farm: Node, _state: GameState, bname: String, expected: PackedFloat64Array) -> void:
	var biome = farm.grid.get_biome(bname)
	_check(biome and biome.quantum_computer.density_matrix._to_packed() == expected,
		"all generated density elements at farm_ready before lookahead priming")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if prefix.is_empty() or not user_dir.begins_with(prefix + "/") or SaveStore.save_exists(0):
		printerr("Save probe requires an isolated empty user directory")
		quit(2)
		return

	var gsm = root.get_node("GameStateManager")
	var router = root.get_node("ActiveBiomeManager")
	var legacy := ResourceLoader.load("res://tests/fixtures/v11_struck_dark.tres",
		"", ResourceLoader.CACHE_MODE_IGNORE) as GameState
	var home := FractalAtlas.authored_world_id(Routes.ROOT)
	var forest := FractalAtlas.authored_world_id("StarterForest")
	var first := FractalAtlas.child_id(forest, 5, "🦅", "🐇")
	var second := FractalAtlas.child_id(first, 0, "🦅", "🐇")
	var outer := FractalAtlas.synthetic_biome_name(first)
	var inner := FractalAtlas.synthetic_biome_name(second)
	var seed := ProceduralIconBiome.build_seed("Raptor", "🦅", "🐇")
	var materialized := ProceduralIconBiome.materialize(seed, inner, root)
	_check(materialized.success, "generated fixture materializes")
	if not materialized.success:
		_finish()
		return
	var saved := GameStateSerializer.new()._capture_single_biome_state(materialized.biome, inner)
	materialized.biome.free()
	saved.erase("fractal_seed")
	# A generated child before its parent, no stored seed on the child, a
	# stale unloaded FX_ name, and an authored biome absent from boot order.
	legacy.biome_states[inner] = saved
	legacy.biome_states[outer] = {"fractal_seed": seed}
	legacy.unlocked_biomes.erase("Village")
	legacy.unlocked_biomes.append_array([inner, outer, "FX_unloaded"])
	legacy.active_biome_name = inner
	legacy.known_icons = [{"north": "🌾", "south": "👥"}, {"north": "🦅", "south": "🐇"}]
	legacy.incorporated_icons = [legacy.known_icons[1]]
	legacy.active_icon_slots = [1]
	legacy.game_time = 99.0
	legacy.reap_count = 4
	var path := "user://legacy_navigation.tres"
	_check(SaveStore.save_state_to_path(legacy, path) == OK, "wrote v11 fixture")
	_check(SaveStore.peek_save_version(path) == 11, "v11 marker")
	var ok: bool = await gsm.save_load.load_and_apply_path(path)
	_check(ok and gsm.active_farm != null, "v11 path boot")
	if not ok or not gsm.active_farm:
		_finish()
		return
	var farm = gsm.active_farm
	var atlas = farm.instrument._fractal().atlas
	var expected := [home, forest, first, second]
	_check(atlas.active_path == expected, "v11 reconstructs all ancestors", str(atlas.active_path))
	_check(router.get_active_biome() == inner, "v11 restores active generated world")
	_check("FX_unloaded" not in router.get_biome_order(), "stale FX_ removed")
	_check(farm.grid.has_biome("Village") and farm.get_biome_row("Village") == 1,
		"dynamic authored world restored on its original row")
	var home_qc = farm.grid.get_biome(Routes.ROOT).quantum_computer
	_check(home_qc.register_map.num_qubits == Routes.home().size(), "new home seats retained")
	_check(home_qc.density_matrix.n == home_qc.register_map.dim(), "home density matches seats")
	_check(farm.get_incorporated_icons() == legacy.incorporated_icons, "v11 incorporation retained")
	_check(farm.active_icon_slots[0] == 1, "v11 slot retained")
	_check(farm.grid.has_biome(inner), "generated child rebuilt from axis zero")
	if not farm.grid.has_biome(inner):
		_finish()
		return
	var clock: String = "session_sim_seconds" if "session_sim_seconds" in farm else "sim_time_s"
	_check(farm.get(clock) == 0.0, "v11 starts at zero independently of game_time")
	farm.set(clock, CLOCK)
	var qc = farm.grid.get_biome(inner).quantum_computer
	qc.set_register_infra_field(0, "theta_frozen", true)
	qc.initialize_basis(1)
	var expected_rho: PackedFloat64Array = qc.density_matrix._to_packed().duplicate()
	var companion = farm.grid.get_biome(outer).quantum_computer
	companion.initialize_uniform_superposition()
	# Give basis vector zero a phase of i. This keeps a pure state with
	# exactly representable real and imaginary entries in both triangles.
	var dim: int = companion.density_matrix.n
	for j in range(1, dim):
		companion.density_matrix.set_element(0, j, Complex.new(0.0, 1.0 / dim))
		companion.density_matrix.set_element(j, 0, Complex.new(0.0, -1.0 / dim))
	companion.mark_state_written()
	var dense_rho: PackedFloat64Array = companion.density_matrix._to_packed().duplicate()
	var state: GameState = gsm.capture_state_from_game()
	var codec := GameStateSerializer.new()
	var captured = codec._decode_complex_matrix(state.biome_states[inner].density_matrix)
	_check(captured._to_packed() == expected_rho, "all generated density elements at capture")
	_check(state.session_sim_seconds == CLOCK and state.game_time == 99.0, "independent clocks")
	_check(state.active_biome_name == inner, "generated name persisted")
	_check(state.fractal_atlas.active_path == expected, "full atlas path captured")
	_check(state.biome_states[inner].physics_signature != "", "generated physics fingerprint")
	_check(SaveStore.save_state_to_path(state, SaveStore.get_save_path(0)) == OK, "wrote slot")
	_check(SaveStore.peek_save_version(SaveStore.get_save_path(0)) == 12, "v12 marker")
	var disk := SaveStore.load_state(0)
	var decoded = codec._decode_complex_matrix(disk.biome_states[inner].density_matrix)
	_check(decoded._to_packed() == expected_rho, "all generated density elements on disk")
	var decoded_outer = codec._decode_complex_matrix(disk.biome_states[outer].density_matrix)
	_check(decoded_outer._to_packed() == dense_rho, "dense complex generated state on disk")
	await gsm.session_lifecycle.shutdown_session()
	gsm.farm_ready.connect(_check_ready_density.bind(inner, expected_rho), CONNECT_ONE_SHOT)
	var boot = root.get_node("BootManager")
	var restored = await boot.boot_session({"slot": 0, "headless": true})
	_check(restored != null and restored.grid.has_biome(inner), "v12 slot boot with active FX_")
	if not restored or not restored.grid.has_biome(inner):
		_finish()
		return
	var after: GameState = gsm.capture_state_from_game()
	_check(restored.get(clock) == CLOCK and after.session_sim_seconds == CLOCK, "simulation clock")
	_check(after.reap_count == 4 and after.game_time == 99.0, "unrelated progress")
	_check(after.plots[0].get("strikes", []) == legacy.plots[0].strikes, "strike bank")
	_check(after.known_icons == legacy.known_icons, "signature")
	_check(after.incorporated_icons == legacy.incorporated_icons, "incorporation")
	_check(after.active_icon_slots == state.active_icon_slots, "identity slots")
	_check(after.active_biome_name == inner and router.get_active_biome() == inner, "active FX_")
	for key in ["nodes", "root_id", "active_path", "world_to_biome"]:
		_check(after.fractal_atlas[key] == state.fractal_atlas[key], "atlas " + key)
	var loaded = restored.grid.get_biome(inner).quantum_computer
	_check(loaded.get_register_infra_field(0, "theta_frozen"), "generated register infrastructure")
	_check(is_equal_approx(loaded.density_matrix.get_element(1, 1).re, 1.0), "generated density")
	_check(loaded.density_matrix._to_packed() == expected_rho,
		"all generated density elements after boot", "population(1)=%s" % loaded.density_matrix.get_diagonal_real(1))
	var loaded_outer = restored.grid.get_biome(outer).quantum_computer
	_check(loaded_outer.density_matrix._to_packed() == dense_rho, "full dense generated state after boot")
	for key in ["register_axes", "physics_signature", "fractal_seed"]:
		_check(after.biome_states[inner][key] == state.biome_states[inner][key], "generated " + key)
	var worlds = restored.instrument._fractal()
	for ancestor in [outer, "StarterForest", Routes.ROOT]:
		var up: Dictionary = worlds.ascend()
		_check(up.get("success", false) and router.get_active_biome() == ancestor, "Up to " + ancestor)
	_finish("Save navigation v12")
