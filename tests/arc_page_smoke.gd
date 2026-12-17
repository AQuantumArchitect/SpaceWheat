extends "res://tests/smoke_test_base.gd"

## The Arc page (X -> Y): one page of glyph lines grouped by arc, built from the compiled
## arcs data. Prints `ARC_PAGE <json>` for tests/test_arc_page.py, and checks what needs the
## engine: the sections, the held-and-lit rows, the prose body of a held charge (issue 195),
## the first_breath line naming its word, and that every line parses (all_text).


const ArcPage = preload("res://Core/Story/ArcPage.gd")


class QMStub:
	extends Node
	var story_offers: Dictionary = {}
	var active_quests: Dictionary = {}
	var completed_quests: Array = []

	func get_story_offers() -> Array:
		return story_offers.values()

	func charge_quests() -> Array:
		# the real manager holds only signed quests; an unsigned live lesson is not held
		return active_quests.values().filter(func(q): return bool(q.get("signed", true)))

	func evaluate_predicate_score(_p) -> float:
		return 0.0


class FarmStub:
	extends Node
	var story_flags_fired: Dictionary = {}
	var quest_manager: Node = null
	var terminal_pool = null
	var grid = null
	var faction_density = null


const BREATH := {
	"id": 7, "category": "ARC", "source_flag": "first_breath", "faction": "The Demos",
	"display_name": "First Breath", "status": "story",
	"body": "First Breath — track one loop, and keep what it traced.",
	"state_predicates": [
		{"type": "icon_incorporated", "biome": "StarterForest", "north": "🦅", "south": "🐇"},
		{"type": "berry_consumed_count_gte", "biome": "StarterForest", "value": 1},
	],
}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var qm := QMStub.new()
	root.add_child(qm)
	var farm := FarmStub.new()
	farm.quest_manager = qm
	root.add_child(farm)
	var gsm = root.get_node("/root/GameStateManager")
	var prev = gsm.active_farm
	gsm.active_farm = farm

	# 1. an offered charge: its arc is a section, the position is n/N, the line names the word
	qm.story_offers = {7: BREATH.duplicate(true)}
	var page := ArcPage.build(qm, farm)
	_check(page["sections"].size() == 1, "one arc on offer is one section")
	var sec: Dictionary = page["sections"][0]
	var arc := CampaignRuntime.arc_of("first_breath")
	_check(str(sec["arc"]) == str(arc["arc"]), "the section is the compiled arc of the beat", str(sec["arc"]))
	_check(str(sec["note"]) == "%d/%d" % [int(arc["step"]) + 1, CampaignRuntime.arc(str(arc["arc"]))["steps"].size()],
			"the note is the step position n/N", str(sec["note"]))
	_check(sec["chapter"] == "first_taste" and sec["header"].contains("First Breath › Raptor"),
			"the local header includes its chapter", sec["header"])
	var it: Dictionary = page["charges"][0]
	_check(not bool(it["held"]), "an offer is not held")
	var line := str(it["row_line"]["sentence"])
	_check(line.contains("🦅") and line.contains("🐇"), "the first_breath row names the word it asks for", line)
	print("ARC_PAGE ", JSON.stringify({"section_header": sec["header"], "row": line}))

	# 2. the overlay: the page prints only parseable lines, and shows the body of the selection
	var overlay := ControlsOverlay.new()
	root.add_child(overlay)
	await process_frame
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame
	var pg = overlay._arc_page_node
	_check(pg != null, "the Arc tab builds a GlyphPage")
	var texts: Array = pg.all_text()
	for sec2 in ArcPage.build(qm, farm)["sections"]:
		print("ARC_PAGE_LINE ", sec2["header"])
	_check(texts.size() >= 1, "the page has lines")
	for t in texts:
		print("ARC_PAGE_LINE ", t)
	var body_lbl = overlay._body_box.find_child("ArcBody", true, false)
	_check(body_lbl != null and str(body_lbl.text).contains("track one loop"), "an offered charge shows its prose body")

	# 3. held: accepted (same dict), lit, and the body is still shown (issue 195)
	var held: Dictionary = BREATH.duplicate(true)
	held["status"] = "active"
	qm.story_offers.clear()
	qm.active_quests = {7: held}
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame
	overlay._select_item_in_tab(0)
	await process_frame
	var page2 := ArcPage.build(qm, farm)
	_check(bool(page2["charges"][0]["held"]), "an accepted charge is held")
	_check(overlay._selected_arc_kind() == "held", "a held charge that is not ready is a held row")
	var body2 = overlay._body_box.find_child("ArcBody", true, false)
	_check(body2 != null and str(body2.text).contains("track one loop"),
			"a held charge shows its prose body, as an offered one does")
	var asks := 0
	for n in overlay._arc_detail_box.get_children():
		if n.has_meta("ask_line"):
			asks += 1
	_check(asks == 2, "every predicate the charge asks is a line under the page", str(asks))
	_check(overlay._arc_page_node.dim_of(0) == false, "a held row is lit")

	# 3b. a door ahead (the live lesson, not signed): dark lines, after the lit arcs, no accept
	qm.story_offers = {7: BREATH.duplicate(true)}
	qm.active_quests = {1: {
		"id": 1, "category": "TUTORIAL", "tutorial_teaches": "core_loop", "status": "active", "signed": false,
		"body": "The Demos sleeps.", "display_name": "Core Loop",
		"state_predicates": [{"type": "gate_sequence_contains", "gate": "measure", "count": 1}]}}
	var page3 := ArcPage.build(qm, farm)
	var dark_rows: Array = []
	for it3 in page3["charges"]:
		if bool(it3.get("dark", false)):
			dark_rows.append(it3)
	_check(dark_rows.size() == 1, "the live lesson is a door ahead on the page", str(page3["charges"].size()))
	if dark_rows.size() == 1:
		_check(dark_rows[0]["arc"] == "a0_roads" and dark_rows[0]["chapter"] == "tutorial",
				"dark lessons keep their authored place")
		var dl := str(dark_rows[0]["row_line"]["sentence"])
		print("ARC_PAGE_LINE ", dl)
		_check(dl.contains("  ?") and dl.ends_with("🚦"), "a door ahead is a dark form: ? and a bare light", dl)
		_check(int(dark_rows[0]["row"]) == page3["charges"].size() - 1, "doors ahead come after the offered and held arcs")
	for sec3 in page3["sections"]:
		print("ARC_PAGE_LINE ", sec3["header"])

	# Signed lesson, then parallel locals. Headers must never shift a key.
	qm.story_offers.clear()
	qm.completed_quests = [{"tutorial_teaches": "core_loop"}]
	qm.active_quests = {12: {"id": 12, "category": "TUTORIAL", "signed": true,
			"tutorial_teaches": "contracts", "tutorial_step": 1, "status": "active"}}
	var tutorial := ArcPage.structure(qm)
	_check(tutorial["sections"].size() == 1 and tutorial["sections"][0]["arc"] == "a0_roads"
			and tutorial["sections"][0]["step"] == 1, "held lesson has a local step")
	var current := CampaignRuntime.arcs_open(CampaignRuntime.state_from(qm, farm))
	_check(current.size() == 1 and current[0]["lessons"] == ["contracts"], "runtime follows the lesson ledger")
	qm.active_quests = {3: {"id": 3, "category": "ARC", "source_flag": "find_the_milk",
			"display_name": "Find the Milk", "status": "ready"}}
	qm.story_offers = {9: {"id": 9, "category": "ARC", "source_flag": "spiral_breaks",
			"display_name": "The Spiral Breaks", "status": "story"}}
	var parallel := ArcPage.build(qm, farm)
	_check(parallel["sections"].size() == 2 and parallel["charges"].size() == 2,
			"two sibling locals, two charges")
	_check(ArcPage.row_of(qm, qm.story_offers[9]) == 0 and ArcPage.row_of(qm, qm.active_quests[3]) == 1,
			"Guide keys follow authored order across offered and held charges")
	_check(parallel["charges"][1]["ready"] and parallel["charges"][1]["held"]
			and parallel["sections"][1]["note"] == "2/3", "ready milk charge keeps its own progress")
	for sibling in parallel["sections"]:
		_check(sibling["chapter_arc"] == "chapter_first_taste", "siblings share the parent chapter")
		print("ARC_PAGE_LINE ", sibling["header"])

	# 4. tabs: one Arc tab, no Charge tab
	var names: Array = []
	for e in ControlsOverlay.TAB_ROW:
		names.append(str(e["name"]))
	_check("Charge" not in names and "Arc" in names, "the tab row has Arc and no Charge", str(names))

	gsm.active_farm = prev
	_finish("Arc page smoke")
