extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)
	await process_frame
	event = event.duplicate() as InputEventKey
	event.pressed = false
	root.push_input(event, true)
	for _n in range(12):
		await process_frame

func _run() -> void:
	var app := AppRoot.new()
	root.add_child(app)
	for _i in range(240):
		if app.player_shell != null and app.player_shell.is_farm_attached():
			break
		await create_timer(0.05).timeout
	var farm = InstrumentLocator.resolve_active_farm(app)
	if farm == null:
		quit(1)
		return
	await _key(KEY_ESCAPE)
	var pool = farm.terminal_pool
	var dark: Dictionary = {"p": null, "age_s": null, "glyph": null, "dark": true}
	if not pool.get_bound_terminals().is_empty():
		printerr("opening field already has a revealed terminal")
		quit(1)
		return
	await _key(KEY_G)
	await _key(KEY_F)
	var terminals: Array = pool.get_bound_terminals()
	if terminals.size() != 1:
		printerr("ordinary Explore did not reveal the opening register")
		quit(1)
		return
	var plot = terminals[0]
	var revealed := {"p": null, "age_s": null, "glyph": plot.current_emoji, "dark": true}
	var capture := {"at": -1}
	plot.state_changed.connect(func(t):
		if t.has_banked() and capture.at < 0:
			capture.at = Time.get_ticks_msec()
	)
	await _key(KEY_R)
	if not plot.has_banked() or capture.at < 0:
		printerr("ordinary Strike did not record the observation")
		quit(1)
		return
	await create_timer(5.0).timeout
	var measured := {
		"p": 1.0 if plot.strikes.back().resource == plot.south_emoji else 0.0,
		"age_s": floori(float(Time.get_ticks_msec() - capture.at) / 1000.0),
		"dark": false,
		"glyph": plot.current_emoji,
	}
	var qc = farm.grid.get_biome("TheDemos").quantum_computer
	var register: int = plot.bound_register_id
	var uid: int = qc.register_map.register_uid(register)
	var count: int = qc.register_map.num_qubits
	qc.allocate_axis(count, "💨", "🔨")
	var edited_uid: int = qc.register_map.register_uid(register)
	if uid < 0 or uid != edited_uid or qc.register_map.num_qubits != count + 1:
		printerr("opening edit changed the measured register's identity")
		quit(1)
		return
	var edited := measured.duplicate()
	edited["uid"] = edited_uid
	measured["uid"] = uid
	print("OPENING_OBSERVATIONS " + JSON.stringify({
		"biome": plot.bound_biome_name,
		"register": plot.bound_register_id,
		"north": plot.north_emoji,
		"south": plot.south_emoji,
		"observations": [dark, revealed, measured, edited],
	}))
	quit()
