extends SceneTree

## verb_machinery_probe.gd — the 1b machinery on the tables alone (no boot).
##
##   godot --headless --script tests/verb_machinery_probe.gd
## tests/test_verb_unlocks.py and tests/test_chord_rule.py run it and read the
## VM lines. Every line is one JSON object with a "check" key.

const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")
const VerbGrammar = preload("res://UI/Core/VerbGrammar.gd")
const PlaneRegistry = preload("res://Core/GameState/PlaneRegistry.gd")
const CampaignRuntime = preload("res://Core/Campaign/CampaignRuntime.gd")


func _emit(check: String, data: Dictionary) -> void:
	data["check"] = check
	print("VM " + JSON.stringify(data))


func _init() -> void:
	# Every verb the table carries (plain, Shift, Ctrl+Shift), at every live
	# tutorial step and after the tutorial (999): what the compiled table says.
	var seen := {}
	for hat in ToolConfig.FRAME_IDS:
		var def: Dictionary = ToolConfig.get_frame(hat)
		for mode in def.get("modes", []):
			ToolConfig.set_frame_mode(hat, def["modes"].find(mode))
			for key in ["Q", "E", "R", "F"]:
				for chord in ToolConfig.CHORDS:
					var verb: Dictionary = ToolConfig.chord_verb(hat, key, chord)
					if verb.is_empty() or seen.has(verb["action"]):
						continue
					var live := {}
					var live_door := {}
					var live_spring := {}
					for step in [0, 1, 2, 3, 4, 5, 6, 999]:
						live[str(step)] = UIProgression.verb_unlocked(str(verb["action"]), step, {})
						live_door[str(step)] = UIProgression.verb_unlocked(str(verb["action"]), step, {"woodlot_door": true})
						live_spring[str(step)] = UIProgression.verb_unlocked(str(verb["action"]), step, {"spring_door": true})
					seen[verb["action"]] = true
					_emit("unlock", {"hat": hat, "mode": mode, "key": key, "chord": chord,
						"action": verb["action"], "live": live,
						"live_woodlot_door": live_door, "live_spring_door": live_spring})
		ToolConfig.reset_frame_modes()
	# A flag gate, on a synthetic row (the shipped table gates by step until the
	# story stage): flags are any-of, and a row that also names a step needs both.
	var table: Dictionary = CampaignRuntime.data()["verb_unlocks"]
	table["_probe_flag"] = {"flags": ["flag_a", "flag_b"]}
	table["_probe_both"] = {"step": 3, "flags": ["flag_a"]}
	_emit("flag_gate", {
		"flag_only": [UIProgression.verb_unlocked("_probe_flag", 999, {}),
			UIProgression.verb_unlocked("_probe_flag", 999, {"flag_b": true})],
		"both": [UIProgression.verb_unlocked("_probe_both", 999, {}),
			UIProgression.verb_unlocked("_probe_both", 2, {"flag_a": true}),
			UIProgression.verb_unlocked("_probe_both", 3, {"flag_a": true})],
	})
	table.erase("_probe_flag")
	table.erase("_probe_both")

	# Hats and planes read from the table.
	var planes := {}
	for hat in ToolConfig.FRAME_IDS:
		planes[hat] = PlaneRegistry.plane_id_from_frame(hat)
	_emit("planes", {"planes": planes, "none": PlaneRegistry.plane_id_from_frame("")})
	_emit("lookups", {
		"default": ToolConfig.default_frame(),
		"current": ToolConfig.get_current_frame(),
		"carrier_pause": ToolConfig.hat_for_action("pause"),
		"carrier_ff": ToolConfig.hat_for_action("fast_forward"),
		"carrier_attend": ToolConfig.hat_for_action("attend"),
		"carrier_reap": ToolConfig.hat_for_action("reap"),
		"slot_reap": ToolConfig.verb_slot("reap"),
		"slot_nothing": ToolConfig.verb_slot("no_such_verb"),
	})

	# The chord rule: for every key of every hat and mode, each chord's verb is
	# exactly the entry's own field for it, and the chip projection agrees.
	var rows := []
	for hat in ToolConfig.FRAME_IDS:
		var def: Dictionary = ToolConfig.get_frame(hat)
		for mode in def.get("modes", []):
			ToolConfig.set_frame_mode(hat, def["modes"].find(mode))
			for key in ["Q", "E", "R", "F"]:
				var entry: Dictionary = ToolConfig.get_action(hat, key)
				for chord in ToolConfig.CHORDS:
					var field := "action"
					if chord == ToolConfig.CHORD_SHIFT:
						field = "shift_action"
					elif chord == ToolConfig.CHORD_CTRL_SHIFT:
						field = "ctrl_shift_action"
					var want := str(entry.get(field, ""))
					var got: Dictionary = ToolConfig.chord_verb(hat, key, chord)
					var chip: Dictionary = VerbGrammar.project_chip(entry, chord)
					rows.append({"hat": hat, "mode": mode, "key": key, "chord": chord, "want": want,
						"verb": str(got.get("action", "")), "chip": str(chip.get("action", ""))})
		ToolConfig.reset_frame_modes()
	_emit("chords", {"rows": rows})
	quit()
