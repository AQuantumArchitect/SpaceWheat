extends "res://tests/smoke_test_base.gd"

## The Arc page (X -> Y): one page of glyph lines grouped by arc, built from the compiled
## arcs data. Prints `ARC_PAGE <json>` for tests/test_arc_page.py, and checks what needs the
## engine: the sections, the held-and-lit rows, the prose body of a held charge (issue 195),
## the first_breath line naming its word, and that every line parses (all_text).


const ArcPage = preload("res://Core/Story/ArcPage.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const GlyphLanguage = preload("res://Core/Story/GlyphLanguage.gd")
const WorldTree = preload("res://Core/Instrumentation/WorldTree.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")


class QMStub:
	extends Node
	var story_offers: Dictionary = {}
	var active_quests: Dictionary = {}

	var unheld: Array = []

	func get_story_offers() -> Array:
		return story_offers.values()

	func charge_quests() -> Array:
		# every active charge is held; `unheld` names the ones this stub leaves out
		return active_quests.values().filter(func(q): return not unheld.has(int(q.get("id", -1))))

	func evaluate_predicate_score(_p) -> float:
		return 0.0


class FarmStub:
	extends Node
	var story_flags_fired: Dictionary = {}
	var quest_manager: Node = null
	var terminal_pool = null
	var grid = null
	var faction_density = null
	var world_tree = WorldTree.from_campaign(CampaignRuntime.tree_rows())

	func stand_in(name: String) -> void:
		world_tree.path = world_tree.path_to("world:campaign:" + name)


## The shell the banner reads its quest manager from (group "player_shell").
class ShellStub:
	extends Node
	var quest_manager: Node = null


const BREATH := {
	"id": 7, "category": "ARC", "source_flag": "first_breath", "faction": "The Demos",
	"display_name": "First Breath", "status": "story", "hat": "icon",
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
	var compiled := CampaignRuntime.arc(str(arc["arc"]))
	_check(str(sec["note"]) == GlyphLanguage.path(compiled["at"]) + "  " + "%d/%d" % [int(arc["step"]) + 1, compiled["steps"].size()],
			"the note is the arc's place as a path, then n/N", str(sec["note"]))
	_check(str(sec["arc"]) == "breath" and str(sec["note"]) == GlyphLanguage.path(["👥/🌾", "🦅/🐇"]) + "  1/2",
			"first_breath is the first of breath's two steps, on the Forest", str(sec["note"]))
	print("ARC_PAGE_NOTE ", str(sec["note"]).split("  ")[0])
	_check(int(sec["indent"]) == 1, "a place one below where you stand is one deep", str(sec["indent"]))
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

	var captions: Array = []
	for n2 in pg.find_children("*", "Label", true, false):
		captions.append(str(n2.text))
	_check(captions.has("First Breath  " + ToolConfig.get_frame_name_label("icon")),
			"the row says which hat moves it on", str(captions))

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
	_check(overlay._selected_arc_kind() == "held", "a held charge is a held row")
	var body2 = overlay._body_box.find_child("ArcBody", true, false)
	_check(body2 != null and str(body2.text).contains("track one loop"),
			"a held charge shows its prose body, as an offered one does")
	var asks := 0
	for n in overlay._arc_detail_box.get_children():
		if n.has_meta("ask_line"):
			asks += 1
	_check(asks == 2, "every predicate the charge asks is a line under the page", str(asks))
	_check(overlay._arc_page_node.dim_of(0) == false, "a held row is lit")

	# 3b. the live lesson is a held, lit charge: it signed itself
	qm.story_offers = {7: BREATH.duplicate(true)}
	qm.active_quests = {1: {
		"id": 1, "category": "TUTORIAL", "tutorial_teaches": "core_loop", "status": "active",
		"body": "The Demos sleeps.", "display_name": "Core Loop",
		"state_predicates": [{"type": "gate_sequence_contains", "gate": "measure", "count": 1}]}}
	var lit := ArcPage.build(qm, farm)
	var lit_lesson: Array = lit["charges"].filter(func(it): return int(it["q"].get("id", -1)) == 1)
	_check(lit_lesson.size() == 1 and bool(lit_lesson[0]["held"]) and not bool(lit_lesson[0].get("dark", false)),
			"the live lesson is a held, lit charge", str(lit_lesson.size()))

	# 3b'. a door ahead (a row IntroVoice.doors_ahead names that is not held): dark, last
	qm.unheld = [1]
	_check(IntroVoice.doors_ahead(6, qm).any(func(r): return int(r["data"].get("id", -1)) == 1),
			"doors_ahead names the live quest")
	var page3 := ArcPage.build(qm, farm)
	var dark_rows: Array = []
	for it3 in page3["charges"]:
		if bool(it3.get("dark", false)):
			dark_rows.append(it3)
	_check(dark_rows.size() == 1, "the unheld row is a door ahead on the page", str(page3["charges"].size()))
	if dark_rows.size() == 1:
		var dl := str(dark_rows[0]["row_line"]["sentence"])
		print("ARC_PAGE_LINE ", dl)
		_check(dl.contains("  ?") and dl.ends_with("🚦"), "a door ahead is a dark form: ? and a bare light", dl)
		_check(int(dark_rows[0]["row"]) == page3["charges"].size() - 1, "doors ahead come after the offered and held arcs")
		overlay._show_tab(ControlsOverlay.Tab.ARC)
		await process_frame
		overlay._select_item_in_tab(int(dark_rows[0]["row"]))
		await process_frame
		_check(overlay._selected_arc_kind() == "ahead"
				and str(overlay.get_action_info("R").get("label", "")) == "—", "a door ahead has no R verb")
	for sec3 in page3["sections"]:
		print("ARC_PAGE_LINE ", sec3["header"])

	# 3c. the page is the graph you stand in and the places directly under it; a lesson
	# is a charge like any other, on the place of its arc
	var lesson: Dictionary = qm.active_quests[1]
	qm.unheld = []
	var walking := {"id": 2, "category": "TUTORIAL", "tutorial_teaches": "wayfinding", "status": "active",
		"body": "Walk to the forest.", "display_name": "Wayfinding",
		"state_predicates": [{"type": "active_biome_is", "biome": "StarterForest"}]}
	qm.active_quests = {1: lesson, 2: walking}
	qm.story_offers = {7: BREATH.duplicate(true)}
	var shell := ShellStub.new()
	shell.quest_manager = qm
	shell.add_to_group("player_shell")
	root.add_child(shell)
	_check(int(UIProgression.waiting_arc_offer().get("id", -1)) == 7, "the banner sees the waiting offer")
	_check(ArcPage.row_of(qm, walking, farm) >= 0, "the Forest's lesson is on the page from the root")
	_check(ArcPage.row_of(qm, lesson, farm) >= 0, "the root's lesson is on the page from the root")
	farm.stand_in("Village")
	_check(ArcPage.row_of(qm, BREATH, farm) == -1, "from the Village the Forest's offer is not on the page")
	_check(ArcPage.row_of(qm, walking, farm) == -1, "from the Village the Forest's lesson is not on the page")
	_check(ArcPage.row_of(qm, lesson, farm) == -1, "a lesson on the root is above the Village, not on its page")
	_check(UIProgression._waiting_arc_row_key() == "", "no row letter is named for an offer that is off the page")
	farm.stand_in("StarterForest")
	var here := ArcPage.build(qm, farm)
	var at_row := ArcPage.row_of(qm, BREATH, farm)
	_check(at_row >= 0, "standing in the Forest, its offer is on the page")
	for sec4 in here["sections"]:
		if str(sec4["arc"]) == str(arc["arc"]):
			_check(int(sec4["indent"]) == 0, "the graph you stand in is not indented", str(sec4["indent"]))
	_check(ArcPage.row_of(qm, walking, farm) >= 0, "the Forest's lesson is on the page from the Forest")
	_check(UIProgression._waiting_arc_row_key() == ["G", "H", "J", "K", "L", ";", "'"][at_row],
			"the named row letter is the offer's row on the page", UIProgression._waiting_arc_row_key())
	shell.queue_free()
	farm.stand_in("TheDemos")

	# 3d. the arc holding a held lesson comes first, ahead of authored order
	var handover := {"id": 9, "category": "ARC", "source_flag": "arc_handover", "display_name": "The Wheel",
		"body": "Yours.", "status": "story", "state_predicates": []}
	var mill := {"id": 3, "category": "TUTORIAL", "tutorial_teaches": "contracts", "status": "active",
		"body": "Keep one.", "display_name": "A Kept Contract", "state_predicates": []}
	qm.story_offers = {9: handover}
	qm.active_quests = {}
	_check(str(ArcPage.structure(qm, farm)["sections"][0]["arc"]) == "season", "the offer's arc is season")
	qm.active_quests = {3: mill}
	var both: Array = ArcPage.structure(qm, farm)["sections"]
	_check(str(both[0]["arc"]) == "mill" and str(both[1]["arc"]) == "season",
			"the arc with the held lesson is first", str(both.map(func(s): return s["arc"])))

	# 4. tabs: one Arc tab, no Charge tab
	var names: Array = []
	for e in ControlsOverlay.TAB_ROW:
		names.append(str(e["name"]))
	_check("Charge" not in names and "Arc" in names, "the tab row has Arc and no Charge", str(names))

	gsm.active_farm = prev
	_finish("Arc page smoke")
