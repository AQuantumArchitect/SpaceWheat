extends SceneTree

## mass_attend_cost_probe.gd - what does Attend (F) cost one plot, and what
## does Shift+F (mass attend) cost the same plots? Boots the real game headless
## (AppRoot path), then prints one line per case:
##
##   MASS_COST {"case", "single_delta", "mass_targets", "mass_delta"}
##
## Deltas are bread SPENT (positive). The stated price is one Attend per plot,
## so mass_delta must equal single_delta * mass_targets. Cases:
##   fresh  never-attended plots (StarterForest columns 0..3)
##   held   plots whose terminal is bound but whose bubble is back in fog
##          (Farm.unreveal_plot): action_attend re-seats them with no second
##          cost, for the single tap and the mass walk alike.
##
##   godot --headless --script tests/mass_attend_cost_probe.gd
##
## Set SW_PROBE_USER_DIR_PREFIX to refuse to boot unless user:// resolves under it.

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	print("MASS_COST_PROBE user_dir=%s" % user_dir)
	if prefix != "" and not user_dir.begins_with(prefix):
		printerr("MASS_COST_PROBE refusing to boot: user:// is not under SW_PROBE_USER_DIR_PREFIX")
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
	var booted := false
	for _i in range(3000):
		var gr = app_root.game_root if "game_root" in app_root else null
		if gr and is_instance_valid(gr) and gr._started and gr.farm != null:
			booted = true
			break
		await process_frame
	if not booted:
		printerr("MASS_COST_PROBE boot did not yield a farm")
		quit(1)
		return
	var farm = app_root.game_root.farm
	preload("res://tests/chart_opening.gd").charge(farm)
	var shell = app_root.get_player_shell()
	var qii = shell.find_child("QuantumInstrumentInput", true, false)
	var inst = InstrumentLocator.resolve_quantum_instrument(shell)
	if qii == null or inst == null:
		printerr("MASS_COST_PROBE no input node / instrument")
		quit(1)
		return
	farm.economy.add_resource("🍞", 1000, "probe")
	for _f in range(10): await process_frame
	var here := "StarterForest"
	var row: int = farm.get_biome_row(here)
	inst.current_biome = here

	# fresh: one single Attend on column 0, then Mass Attend on columns 1..3.
	inst.current_plot_idx = 0
	var b0 := int(farm.economy.get_resource("🍞"))
	qii._run_action("attend", "x", "Attend")
	var b1 := int(farm.economy.get_resource("🍞"))
	inst.current_plot_idx = 1
	inst.set_checked_plots([Vector2i(1, row), Vector2i(2, row), Vector2i(3, row)])
	qii._dispatch_action_key("F", true)
	for _f in range(3): await process_frame
	var b2 := int(farm.economy.get_resource("🍞"))
	var bound := 0
	for c in range(1, 4):
		var pl = farm.grid.get_plot(Vector2i(c, row))
		if pl != null and pl.terminal != null:
			bound += 1
	print("MASS_COST " + JSON.stringify({"case": "fresh", "single_delta": b0 - b1, "mass_targets": bound, "mass_delta": b1 - b2}))

	# held: fog columns 0..3 again (terminals stay bound), single on 0, mass on 1..3.
	for c in range(4):
		farm.unreveal_plot(Vector2i(c, row))
	inst.current_plot_idx = 0
	b0 = int(farm.economy.get_resource("🍞"))
	qii._run_action("attend", "x", "Attend")
	b1 = int(farm.economy.get_resource("🍞"))
	inst.current_plot_idx = 1
	inst.set_checked_plots([Vector2i(1, row), Vector2i(2, row), Vector2i(3, row)])
	qii._dispatch_action_key("F", true)
	for _f in range(3): await process_frame
	b2 = int(farm.economy.get_resource("🍞"))
	print("MASS_COST " + JSON.stringify({"case": "held", "single_delta": b0 - b1, "mass_targets": 3, "mass_delta": b1 - b2}))
	quit(0)


func _press(keycode: int, settle: int = 3, shift: bool = false) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = keycode
		ev.physical_keycode = keycode
		ev.pressed = pressed
		ev.shift_pressed = shift
		get_root().push_input(ev, true)
		await process_frame
	for _i in range(settle):
		await process_frame
