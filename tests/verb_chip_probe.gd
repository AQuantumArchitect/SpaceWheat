extends SceneTree

## verb_chip_probe.gd — every ToolConfig chip, drawn by the real ActionPreviewRow in a booted
## biome, headless. Prints one VERB_CHIP row per (frame, mode, key) with the chip's label, its
## glyph text, the cost the projection carries, the price ActionCostRuntime quotes for the
## same target, and the glyph line's minimum width; plus the wallet and a real charge.
## tests/test_verb_chips.py reads the rows. Nothing is shown on a screen.

const VerbGlyph := preload("res://Core/Story/VerbGlyph.gd")
const GlyphLine := preload("res://UI/Widgets/GlyphLine.gd")
const ToolConfig := preload("res://Core/GameState/ToolConfig.gd")

var _out: Array = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var prefix := OS.get_environment("SW_PROBE_USER_DIR_PREFIX").replace("\\", "/").to_lower()
	if prefix.is_empty() or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(prefix):
		printerr("verb chip probe requires an isolated user directory")
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	var app = load("res://scenes/AppRoot.gd").new()
	app.name = "AppRoot"
	root.add_child(app)
	var pending = root.get_node("GameStateManager").pending_boot
	pending.requested = true
	pending.slot = -1
	pending.scenario_id = "demos_normal"
	for _frame in range(3000):
		if app.game_root and app.game_root._started and app.game_root.farm:
			break
		await process_frame
	if not app.game_root or not app.game_root._started:
		printerr("verb chip probe failed to boot")
		quit(2)
		return

	var farm = app.game_root.farm
	var shell = app.get_player_shell()
	var input = shell.current_farm_ui.instrument_input
	var controller = shell.ui_context_controller
	var row = shell.action_bar_manager.get_action_row()
	var economy = farm.economy
	economy.set_resource("🍞", 9, "probe")
	economy.set_resource("👥", 9, "probe")
	economy.set_resource("🧺", 9, "probe")
	root.get_node("ActiveBiomeManager").set_active_biome("StarterForest")
	await process_frame

	# NULL start: nothing selected.
	var null_ctx = input.build_chip_context()
	print("VERB_CHIP_NULL ", JSON.stringify({"focused": null_ctx.has_focused_qubit(), "qid": null_ctx.qubit_index}))
	await _sample_all(controller, row, farm, "null")

	# Focus plot 0.
	input._select_frame_hat("captain")
	input._select_plot(0, "G")
	await process_frame
	var ctx = input.build_chip_context()
	print("VERB_CHIP_FOCUS ", JSON.stringify({"focused": ctx.has_focused_qubit(), "axis": ctx.focused_axis()}))
	await _sample_all(controller, row, farm, "plot")

	# The Captain before and after attending: the F chip stays Attend (attending an attended plot
	# is a free no-op), its hint says where the plot goes next. The Ace's F plays forward.
	input._select_frame_hat("captain")
	ToolConfig.set_frame_mode("captain", 0)
	var cap_f_before: Dictionary = await _chip(controller, row, "captain", "F")
	var bread_before: int = economy.get_resource("🍞")
	input.invoke_action("F")
	var bread_after: int = economy.get_resource("🍞")
	print("VERB_CHIP_CHARGE ", JSON.stringify({"verb": "attend", "shown": cap_f_before["cost"],
		"spent": {"🍞": bread_before - bread_after}}))
	var cap_f_after: Dictionary = await _chip(controller, row, "captain", "F")
	var ace_f: Dictionary = await _chip(controller, row, "ace", "F", 0)
	var icon_f: Dictionary = await _chip(controller, row, "icon", "F", 0)
	print("VERB_CHIP_F ", JSON.stringify({"captain_before": cap_f_before, "captain_after": cap_f_after,
		"ace": ace_f, "icon": icon_f}))

	# A real strike: the chip's cost is what the wallet loses.
	input._select_frame_hat("ace")
	ToolConfig.set_frame_mode("ace", 0)
	var strike: Dictionary = await _chip(controller, row, "ace", "R")
	var people_before: int = economy.get_resource("👥")
	input.invoke_action("R")
	var people_after: int = economy.get_resource("👥")
	print("VERB_CHIP_CHARGE ", JSON.stringify({"verb": "measure", "shown": strike["cost"],
		"spent": {"👥": people_before - people_after}}))

	# Dynamic prices in a live state: an open plot, where the spark and the channels are priced
	# from the plot's own poles. The chip's cost is what a real press spends.
	var qc = farm.grid.get_biome("StarterForest").quantum_computer
	qc.regime_override = "open"
	for e in ["🐺", "🦌", "🧺", "📜"]:
		economy.set_resource(e, 400, "probe")
	var dynamic: Array = []
	for spec in [["spark", 0, "R", "spark_north"], ["spark", 0, "Q", "spark_south"],
			["merchant", 0, "Q", "drain"], ["merchant", 0, "R", "pump"]]:
		input._select_frame_hat(spec[0])
		ToolConfig.set_frame_mode(spec[0], spec[1])
		await process_frame
		var chip: Dictionary = await _chip(controller, row, spec[0], spec[2], spec[1])
		var before := {}
		for e in ["🐺", "🦌", "🧺", "📜"]:
			before[e] = economy.get_resource(e)
		input.invoke_action(spec[2])
		await process_frame
		var spent := {}
		for e in before:
			var d: int = before[e] - economy.get_resource(e)
			if d != 0:
				spent[e] = d
		dynamic.append({"verb": spec[3], "action": chip["action"], "glyph": chip["glyph"], "shown": chip["cost"],
			"quoted": chip["quoted"], "spent": spent, "disabled": chip["disabled"]})
	print("VERB_CHIP_DYNAMIC ", JSON.stringify(dynamic))
	qc.regime_override = ""
	input._select_frame_hat("captain")
	ToolConfig.set_frame_mode("captain", 0)

	# Gather after a strike: the bank is what Q's operator names.
	var gather: Dictionary = await _chip(controller, row, "captain", "Q")
	print("VERB_CHIP_GATHER ", JSON.stringify({"glyph": gather["glyph"], "label": gather["label"]}))

	# The wallet.
	var panel = shell.current_farm_ui.resource_panel
	var wallet: Array = []
	for emoji in panel.resource_displays:
		var d = panel.resource_displays[emoji]
		wallet.append({"emoji": emoji, "units": d["units"], "text": d["glyph"].text(),
			"visible": d["container"].visible, "min": [d["glyph"].get_combined_minimum_size().x,
			d["glyph"].get_combined_minimum_size().y], "free_h": d["container"].custom_minimum_size.y})
	var wg = panel.resource_displays.values()[0]["glyph"]
	var wf = wg.get_theme_default_font()
	print("VERB_CHIP_FONT ", JSON.stringify({"h14": wf.get_height(14), "h8": wf.get_height(8), "dfs": wg.get_theme_default_font_size(), "px": wg.font_px(), "row": wg._row_h}))
	print("VERB_CHIP_WALLET ", JSON.stringify({"entries": wallet, "snapshot": panel.get_snapshot()["resources"],
		"band": panel._band_height()}))
	# Geometry at 1280x720: what the row actually has, and what its neighbours occupy.
	await process_frame
	var abm = shell.action_bar_manager
	var rects := {}
	for pair in [["row", row], ["tools", abm.tool_selection_row], ["modes", abm.mode_selection_row],
			["menu", abm.menu_selection_row], ["wallet", panel]]:
		var c: Control = pair[1]
		if c != null and is_instance_valid(c) and c.visible:
			var r := c.get_global_rect()
			rects[pair[0]] = [r.position.x, r.position.y, r.size.x, r.size.y]
	# The drawn extent of the rows above QERF: their visible leaf controls, not their padded rect.
	var drawn := {}
	for pair in [["tools", abm.tool_selection_row], ["modes", abm.mode_selection_row]]:
		var bottom_y := -1.0
		var stack: Array = [pair[1]]
		while not stack.is_empty():
			var n = stack.pop_back()
			if n is Control and n != pair[1] and n.visible and n.get_child_count() == 0:
				bottom_y = maxf(bottom_y, n.get_global_rect().end.y)
			for ch in n.get_children():
				stack.append(ch)
		drawn[pair[0]] = bottom_y
	var chips: Array = []
	for k in ["Q", "E", "R", "F"]:
		var r2: Rect2 = row.action_buttons[k].container.get_global_rect()
		chips.append([r2.position.x, r2.position.y, r2.size.x, r2.size.y])
	var wallet_boxes: Array = []
	for emoji in panel.resource_displays:
		var d2 = panel.resource_displays[emoji]
		if d2["container"].visible:
			var gr: Rect2 = d2["glyph"].get_global_rect()
			wallet_boxes.append([gr.position.x, gr.position.y, gr.size.x, gr.size.y])
	print("VERB_CHIP_GEOM ", JSON.stringify({"rects": rects, "chips": chips, "free_band": abm.get_free_band(),
		"viewport": [root.size.x, root.size.y], "drawn_bottom": drawn, "row_h": row.size.y,
		"wallet_boxes": wallet_boxes, "wallet_min_h": panel.resource_displays.values()[0]["glyph"].get_combined_minimum_size().y,
		"scale": row.scale_factor}))
	# Exercise time controls last so the skip cannot change the wallet or
	# the plot used by the operator checks above.
	var time_hat := ToolConfig.hat_for_action("fast_forward")
	input._select_frame_hat(time_hat)
	ToolConfig.set_frame_mode(time_hat, 0)
	farm.transport_now()
	var presses := []
	for key in ["F", "F", "E", "F"]:
		var chip: Dictionary = await _chip(controller, row, time_hat, key)
		var bread: int = economy.get_resource("🍞")
		input.invoke_action(key)
		presses.append({"action": chip.action, "cost": chip.cost, "glyph": chip.glyph,
			"quoted": chip.quoted, "spent": bread - economy.get_resource("🍞")})
	print("VERB_CHIP_TIME ", JSON.stringify(presses))
	for line in _out:
		print("VERB_CHIP ", JSON.stringify(line))
	quit()


func _sample_all(controller, row, farm, state: String) -> void:
	for frame in ToolConfig.FRAME_IDS:
		var def: Dictionary = ToolConfig.get_frame(frame)
		var modes: Array = def.get("modes", [])
		for mi in range(modes.size()):
			ToolConfig.set_frame_mode(frame, mi)
			for key in ["Q", "E", "R", "F"]:
				var c: Dictionary = await _chip(controller, row, frame, key, mi)
				c["state"] = state
				c["mode"] = str(modes[mi])
				_out.append(c)
	ToolConfig.reset_frame_modes()


func _chip(controller, row, frame: String, key: String, mode_idx: int = -1) -> Dictionary:
	if mode_idx >= 0:
		ToolConfig.set_frame_mode(frame, mode_idx)
	await process_frame
	var actions: Dictionary = controller._build_frame_actions(frame)
	row.render_projection({"context": "frame", "frame": frame, "submenu_name": "", "actions": actions})
	var info: Dictionary = actions.get(key, {})
	var btn: Dictionary = row.action_buttons[key]
	var action := str(info.get("action", ""))
	var chip_ctx = controller._build_chip_context()
	var quoted: Dictionary = {}
	if action != "":
		quoted = ActionCostRuntime.get_target_action_cost(controller._get_farm(), action, chip_ctx.cost_target)
	var font: Font = ThemeDB.fallback_font
	var label_w: float = font.get_string_size(btn.label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(15 * row.scale_factor)).x
	var glyph_w: float = row.glyph_lane_width(btn)
	return {
		"frame": frame, "key": key, "action": action, "label": btn.label.text,
		"glyph": str(btn.get("glyph_text", "")), "glyph_visible": btn.glyph.visible,
		"glyph_alpha": btn.glyph.modulate.a, "disabled": bool(btn.disabled),
		"cost": info.get("cost", {}), "quoted": quoted, "poles": info.get("poles", []),
		"glyph_w": glyph_w, "label_w": label_w, "scale": row.scale_factor,
		"has_icon": btn.icon.visible,
		"chip_w": btn.container.size.x, "chip_h": btn.container.size.y,
		"label_box_w": btn.label.size.x,
		"label_text_w": label_w,
		"label_lane_left": btn.label.offset_left,
		"glyph_h": row.glyph_lane_height(btn),
		"glyph_rect": [btn.glyph.position.x, btn.glyph.position.y, btn.glyph.size.x, btn.glyph.size.y],
		"label_rect": [btn.label.position.x, btn.label.position.y, btn.label.size.x, btn.label.size.y],
		"row_w": row.size.x,
		"counts": _count_tokens(btn.glyph),
	}


## The cost counts: the count tokens after the "-" that marks them spent (the operator's own
## counts, a Gather yield, are on its result side and are not a cost).
func _count_tokens(line) -> Array:
	var out: Array = []
	var spent := false
	for t in line.tokens:
		if str(t.get("kind", "")) == "text" and str(t.get("text", "")) == "-":
			spent = true
		elif spent and str(t.get("kind", "")) == "count":
			out.append([str(t.get("emoji", "")), str(t.get("n", ""))])
	return out
