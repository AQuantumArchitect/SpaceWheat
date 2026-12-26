extends "res://tests/smoke_test_base.gd"

## Pins the 2026-08-17 Arc-tab honesty fixes ("X i g does nothing"):
## - verb chips derive from the SELECTED row's kind (Accept/Dismiss only on
##   offer rows; blank + speaking refusal on story-flag rows),
## - re-selecting the already-selected row flashes instead of dead-returning,
## - accept on a flag row refuses without touching quest state.
## Plus the ready-to-claim toast law: an auto-advancing tutorial step logs at
## importance 1 (no gold "C then U" advice for an action that auto-claims).


class ArcQMStub:
	extends Node
	var story_offers: Dictionary = {}
	var active_quests: Dictionary = {}
	var accepted: Array = []
	var claimed: Array = []

	func get_story_offers() -> Array:
		return story_offers.values()

	func charge_quests() -> Array:
		return active_quests.values()

	func complete_or_claim(qid: int) -> bool:
		claimed.append(qid)
		active_quests.erase(qid)
		return true

	func get_all_story_flags() -> Array:
		return [{
			"id": "smoke_flag",
			"display_name": "Smoke Flag",
			"act": 0,
			"campaign": "demos",
			"predicates": [{"type": "gate_sequence_contains", "gate": "reap", "count": 1}],
			"arc_quest": {"body": "a door", "hint": "open it"},
		}]

	func evaluate_predicate_score(_p) -> float:
		return 0.2

	func evaluate_flag_score(_f) -> float:
		return 0.2

	func accept_quest(q) -> bool:
		accepted.append(q)
		return true

	func pays_itself(quest: Dictionary) -> bool:
		if str(quest.get("category", "")) != "TUTORIAL":
			return false
		var preds = quest.get("state_predicates", [])
		return preds is Array and not preds.is_empty()


## Records where the page sends the player for a held charge.
class OverlayManagerStub:
	extends Node
	var went: Array = []

	func scoot_toward(biome: String) -> void:
		went.append(biome)


class SpyOverlay:
	extends ControlsOverlay
	var om: Node = null

	func _arc_overlay_manager():
		return om


class FarmStub:
	extends Node
	var story_flags_fired: Dictionary = {}
	var quest_manager: Node = null
	# MusicManager polls the active farm every frame; a stub without this
	# property spams script errors from its fallback probe. Same story for
	# grid (Self-tab build + per-frame consumers probe it).
	var terminal_pool = null
	var grid = null
	var faction_density = null


## The footer's verbs are the chips' verbs, word for word, and no others.
func _check_footer(overlay, kind: String, how: String) -> void:
	var want: Dictionary = {}
	var names := {"ArcFooterAccept": "", "ArcFooterDismiss": "", "ArcFooterGo": ""}
	var r := "[%s] %s" % [overlay._verb_key("accept"), str(overlay.get_action_info("R").get("label", ""))]
	if kind == "offered":
		want = {"ArcFooterAccept": r, "ArcFooterDismiss": "[%s] %s" % [
			overlay._verb_key("dismiss"), str(overlay.get_action_info("Q").get("label", ""))]}
	else:
		want = {"ArcFooterGo": r}
	var got: Dictionary = {}
	for n in names:
		var found: Array = overlay._body_box.find_children(n, "Label", true, false)
		if found.size() == 1:
			got[n] = found[0].text
		elif found.size() > 1:
			got[n] = "%d copies" % found.size()
	_check(overlay._selected_arc_kind() == kind and got == want,
		"footer matches the chips (%s, %s row)" % [how, kind], str(got))


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Arc tab verbs smoke ===")

	var gsm = root.get_node_or_null("/root/GameStateManager")
	if gsm == null:
		_fail("GameStateManager autoload available")
		_finish("Arc tab verbs smoke")
		return

	var qm := ArcQMStub.new()
	root.add_child(qm)
	var farm := FarmStub.new()
	farm.quest_manager = qm
	root.add_child(farm)
	var prev_farm = gsm.active_farm
	gsm.active_farm = farm

	qm.story_offers = {3: {"id": 3, "category": "ARC", "faction": "Hearth Keepers",
		"body": "an offer", "state_predicates": []}}

	var overlay := ControlsOverlay.new()
	root.add_child(overlay)
	await process_frame
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame

	# One page: the open offer is a row; an unfired flag is not.
	var rows: Array = overlay._arc_charges()
	_check(rows.size() == 1, "stub yields the open offer only")
	_check(not bool(rows[0].get("held", true)), "the offer row is an offer, not held")
	_check(overlay._selected_arc_kind() == "offered", "the offer row is selected by default")
	_check(overlay._arc_selected_idx == 0, "row 0 is the default selection")
	_check(str(overlay.get_action_info("R").get("label", "")) == "Accept",
		"offer row declares R = Accept")
	_check(str(overlay.get_action_info("Q").get("label", "")) == "Dismiss",
		"offer row declares Q = Dismiss")
	_check(overlay._body_box.find_child("ArcFooterAccept", true, false) != null,
		"offer row renders the tappable Accept footer label")

	overlay._select_item_in_tab(0)
	await process_frame
	_check(str(overlay.get_action_info("R").get("label", "")) == "Accept",
		"re-declaration follows the selection on the offer row")
	_check(overlay._arc_inspect_open, "picking a row on purpose unfolds its detail")
	overlay._accept_selected_arc()
	_check(qm.accepted.size() == 1, "accept on the offer row commits it")
	_check(overlay._arc_selected_idx == -1, "nothing is selected after an accept (no mashed double R)")

	# Fresh overlay: picking never accepts; R is the only door that commits.
	overlay.queue_free()
	await process_frame
	qm.accepted.clear()
	overlay = ControlsOverlay.new()
	root.add_child(overlay)
	await process_frame
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame
	_check(overlay._arc_inspect_open == false, "fresh Arc tab is not already inspecting")
	overlay._select_item_in_tab(0)
	await process_frame
	_check(qm.accepted.is_empty(), "picking the default row does NOT accept")
	overlay._select_item_in_tab(0)
	await process_frame
	_check(qm.accepted.is_empty(), "picking it again still does NOT accept")
	overlay._accept_selected_arc()
	_check(qm.accepted.size() == 1, "Accept [R] is the only door that commits")

	# A held charge: no Claim, nothing to dismiss; it pays itself.
	qm.story_offers.clear()
	qm.active_quests = {22: {
		"id": 22, "category": "TUTORIAL", "tutorial_teaches": "core_loop",
		"status": "active", "body": "strike", "source_flag": "",
		"state_predicates": [{"type": "gate_sequence_contains", "gate": "measure", "count": 1}],
	}}
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame
	overlay._select_item_in_tab(0)
	await process_frame
	_check(overlay._selected_arc_kind() == "held", "a held charge is a held row")
	_check(str(overlay.get_action_info("R").get("label", "")) == "Go there", "held row declares R = go to the work")
	_check(str(overlay.get_action_info("Q").get("label", "")) == "—", "held row has no Dismiss")
	_check(overlay._body_box.find_child("ArcFooterAccept", true, false) == null,
		"held row renders no Accept footer")
	# The footer says what R does in the chip's own words, with the keymap's key.
	var go = overlay._body_box.find_child("ArcFooterGo", true, false)
	var want_go := "[%s] %s" % [overlay._verb_key("accept"), str(overlay.get_action_info("R").get("label", ""))]
	_check(go != null and go.text == want_go, "held footer says the chip's words",
		"<none>" if go == null else go.text)

	# The footer follows the selection: by key, by click and back again.
	overlay.queue_free()
	await process_frame
	var held_quest: Dictionary = qm.active_quests[22]
	qm.story_offers = {3: {"id": 3, "category": "ARC", "faction": "Hearth Keepers",
		"body": "an offer", "state_predicates": []}}
	overlay = ControlsOverlay.new()
	root.add_child(overlay)
	await process_frame
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame
	var kinds: Array = []
	for i in range(overlay._arc_charges().size()):
		kinds.append("held" if bool(overlay._arc_charges()[i].get("held", false)) else "offered")
	_check(kinds.size() == 2 and kinds.has("held") and kinds.has("offered"),
		"one held row and one offered row", str(kinds))
	for step in [["key", 0], ["key", 1], ["key", 0], ["click", 1], ["click", 0], ["page", 1]]:
		match str(step[0]):
			"key": overlay._select_item_in_tab(int(step[1]))
			"click": overlay._arc_page_node.row_activated.emit(int(step[1]))
			"page": overlay._arc_page_node.select_row(int(step[1]))
		await process_frame
		_check_footer(overlay, str(kinds[int(step[1])]), "%s %d" % [step[0], step[1]])
	# And back from the empty selection an accept leaves.
	overlay._select_item_in_tab(kinds.find("offered"))
	overlay._accept_selected_arc()
	await process_frame
	_check(overlay._arc_selected_idx == -1
		and overlay._body_box.find_child("ArcFooterAccept", true, false) == null
		and overlay._body_box.find_child("ArcFooterGo", true, false) == null,
		"no verb in the footer with nothing selected")
	overlay._select_item_in_tab(kinds.find("held"))
	await process_frame
	_check_footer(overlay, "held", "after an accept")
	qm.accepted.clear()
	qm.story_offers.clear()
	qm.active_quests = {22: held_quest}

	# R on the held row goes to the work, through the same door a key or a tap uses.
	overlay.queue_free()
	await process_frame
	var om := OverlayManagerStub.new()
	root.add_child(om)
	qm.active_quests[22]["biome"] = "Village"
	overlay = SpyOverlay.new()
	overlay.om = om
	root.add_child(overlay)
	await process_frame
	overlay.activate()
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame
	overlay._select_item_in_tab(0)
	await process_frame
	var accepted_before := qm.accepted.size()
	overlay.handle_action("R")
	_check(om.went == ["Village"], "R on a held row goes to the work", str(om.went))
	_check(qm.accepted.size() == accepted_before and qm.claimed.is_empty(), "going there accepts and claims nothing")

	qm.story_offers = {3: {"id": 3, "category": "ARC", "faction": "Hearth Keepers",
		"body": "an offer", "state_predicates": []}}
	qm.active_quests = {}
	overlay._show_tab(ControlsOverlay.Tab.ARC)
	await process_frame
	_check(overlay._arc_charges().size() == 1, "unfired flags are not rows")

	# --- ready-to-claim toast law (PlayerEventBridge) ---
	var bridge = root.get_node_or_null("/root/PlayerEventBridge")
	var event_log = root.get_node_or_null("/root/PlayerEventLog")
	if bridge != null and event_log != null:
		event_log.clear()
		bridge._quest_manager = qm
		# Auto-advancing tutorial step: importance-1 line, never the gold toast.
		qm.active_quests = {11: {"id": 11, "category": "TUTORIAL", "faction": "Hearth Keepers",
			"state_predicates": [{"type": "gate_sequence_contains", "gate": "reap", "count": 1}]}}
		bridge._on_quest_ready_to_claim(11)
		var gold_rows := 0
		for e in event_log.get_recent(5, 3):
			gold_rows += 1
		_check(gold_rows == 0, "auto-claiming tutorial step pushes no importance-3 toast")
		_check(event_log.get_recent(5, 1).size() > 0, "the step-complete beat still reaches the log")
		# A real contract keeps the gold ready-to-claim toast.
		event_log.clear()
		qm.active_quests = {12: {"id": 12, "category": "", "faction": "Millwright's Union",
			"resource": "🌾", "quantity": 2}}
		bridge._on_quest_ready_to_claim(12)
		_check(event_log.get_recent(5, 3).size() == 1, "a real contract keeps the gold ready toast")
		bridge._quest_manager = null
	else:
		_check(false, "PlayerEventBridge/PlayerEventLog autoloads available")

	gsm.active_farm = prev_farm
	_finish("Arc tab verbs smoke")
