extends "res://tests/smoke_test_base.gd"

## View work and per-tick scans run for what is drawn, not once per charted graph.
##   1. A biome's authored gated-channel parse is latched once its source has
##      answered (empty or not); only an authored-atom event clears it.
##   2. The objective widgets share one resolution of the live objective per poll.
##   3. A plot tile ticks only while it is drawn.
## Run: godot --headless --script tests/view_work_for_the_drawn_graph_smoke.gd

const UIProgression = preload("res://UI/Core/UIProgression.gd")
const GUIDE = preload("res://Core/Campaign/Guide.gd")

class StubQuests:
	extends Node
	var active_quests: Dictionary = {}

class StubShell:
	extends Node
	var quest_manager: Node = null

var _ran := false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	_run()
	return false


func _gated_spec(rate: float) -> Dictionary:
	return {"name": "ViewWorkProbe", "atom_components": {
		"🌱": {"gated_lindblad_source": [{"target": "🌿", "gate": "🌾", "rate": rate, "power": 2.0}]},
		"🌿": {},
	}}


func _run() -> void:
	print("\n=== View work for the drawn graph smoke ===")
	_check_gated_latch()
	_check_objective_snapshot()
	await _check_plot_tile_process()
	_finish("View work for the drawn graph smoke")


func _check_gated_latch() -> void:
	# A biome whose spec answered with no gated rows: parsed once, never again.
	var empty := DynamicBiome.new()
	empty.set_biome_type("ViewWorkProbe")
	empty.set_biome_def({"name": "ViewWorkProbe", "atom_components": {"🌱": {}}})
	for i in 50:
		empty.get_gated_lindblad_channels()
	_check(empty.atom_resolutions <= 1,
			"an answered empty parse is looked up once over 50 ticks (got %d)" % empty.atom_resolutions)

	# Before the name and spec are known the answer is not latched (Fill the Urn).
	var early := DynamicBiome.new()
	for i in 5:
		early.get_gated_lindblad_channels()
	_check(early.atom_resolutions == 5, "an unanswered parse is not latched (got %d)" % early.atom_resolutions)
	early.set_biome_type("ViewWorkProbe")
	early.set_biome_def(_gated_spec(0.3))
	var rows: Array = early.get_gated_lindblad_channels()
	_check(rows.size() == 1 and rows[0]["gate"] == "🌾" and is_equal_approx(float(rows[0]["rate"]), 0.3),
			"once the spec answers the rows are parsed")
	var n: int = early.atom_resolutions
	early.get_gated_lindblad_channels()
	_check(early.atom_resolutions == n, "and then latched")

	# An event that changes the authored atoms clears the latch.
	early.set_biome_def(_gated_spec(0.7))
	rows = early.get_gated_lindblad_channels()
	_check(rows.size() == 1 and is_equal_approx(float(rows[0]["rate"]), 0.7),
			"a new authored spec is picked up after it is set")
	empty.free()
	early.free()


func _check_objective_snapshot() -> void:
	var quests := StubQuests.new()
	var shell := StubShell.new()
	shell.quest_manager = quests
	shell.add_to_group("player_shell")
	root.add_child(quests)
	root.add_child(shell)
	UIProgression.invalidate_objective_snapshot()
	var before: int = GUIDE.steps_run
	for i in 20:
		UIProgression.objective_snapshot()
	_check(GUIDE.steps_run - before == 1,
			"20 reads inside one poll run the resolver once (ran %d)" % (GUIDE.steps_run - before))
	UIProgression.invalidate_objective_snapshot()
	UIProgression.objective_snapshot()
	_check(GUIDE.steps_run - before == 2, "an invalidated snapshot resolves again")
	# Direct callers stay fresh: the resolver itself is never cached.
	var mid: int = GUIDE.steps_run
	GUIDE.next_step()
	GUIDE.next_step()
	_check(GUIDE.steps_run - mid == 2, "Guide.next_step is not cached")

	# The two widgets, polled on their own clocks, share the resolution.
	var banner := ActFilament.new()
	var spot := ObjectiveSpotlight.new()
	root.add_child(banner)
	root.add_child(spot)
	banner.setup(null, null, null)
	spot.setup(null)
	var base: int = GUIDE.steps_run
	var t0 := Time.get_ticks_msec()
	for i in 8:  # both widgets poll every round, as their own clocks fire
		banner._process(0.5)
		spot._process(0.5)
		OS.delay_msec(260)
	var seconds: float = float(Time.get_ticks_msec() - t0) / 1000.0
	var ran: int = GUIDE.steps_run - base
	var allowed: int = int(ceil(seconds / UIProgression.OBJECTIVE_POLL_S)) + 1
	_check(ran >= 1 and ran <= allowed,
			"2 widgets polling for %.1f s resolve at most once per poll (ran %d, allowed %d)" % [seconds, ran, allowed])
	banner.free()
	spot.free()
	shell.remove_from_group("player_shell")
	shell.free()
	quests.free()
	UIProgression.invalidate_objective_snapshot()


func _check_plot_tile_process() -> void:
	var holder := Control.new()
	root.add_child(holder)
	var tile := PlotTile.new()
	holder.add_child(tile)
	await process_frame
	tile.set_plot_data({"is_planted": true, "bank_text": "3"}, Vector2i(0, 0), 0)
	_check(tile.is_processing(), "a planted drawn tile processes")
	tile.visible = false
	_check(not tile.is_processing(), "a planted tile that is not drawn does not process")
	tile.set_plot_data({"is_planted": true, "bank_text": "7"}, Vector2i(0, 0), 0)
	_check(not tile.is_processing(), "data arriving for a hidden tile does not turn it on")
	tile.visible = true
	_check(tile.is_processing(), "drawing it again turns it back on")
	_check(tile._visuals_dirty, "and it repaints from its current data")
	await process_frame
	_check(not tile._visuals_dirty, "the repaint ran on the first drawn frame")
	_check(tile.bank_label != null and tile.bank_label.text == "7",
			"it shows the bank as it is now, not as it was when it was hidden")
	holder.visible = false
	_check(not tile.is_processing(), "a tile under a hidden parent does not process")
	holder.free()
