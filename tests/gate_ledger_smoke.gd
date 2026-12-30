extends "res://tests/smoke_test_base.gd"

## Pins the 2026-08-17 durable gate ledger (the reap-stall fix) at unit level:
## - gate_sequence_contains reads lifetime counters, so a counted gate can
##   never be evicted by later play (the old 64-row ring forgot a reap done
##   ~64 keypresses before its quest existed),
## - an explicit success:false action never records (a broke player mashing
##   Shift+F got "Need 1🍼" refusals while silently completing the step),
## - the counters serialize/restore (the ring was never saved — a load wiped
##   the reap the quest was about to credit),
## - gate_order still reads the ORDERED ring (counts can't spell braid words).
## Plus the contract-purity filter against the REAL QuestManager:
## commitment_quests() excludes auto-advancing tutorial steps and keeps
## market/ARC/manual-delivery commitments, in insertion order.


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Gate ledger smoke ===")

	var svc := QuestStateProjectionService.new()
	var reap_pred := {"type": "gate_sequence_contains", "gate": "reap", "count": 1}

	# Success records; explicit failure does not; no success key counts.
	svc.record_action("reap", {"success": true, "rite_credits": 2})
	_check(int(svc.gate_counters.get("reap", 0)) == 1, "a successful gate counts once")
	svc.record_action("reap", {"success": false})
	_check(int(svc.gate_counters.get("reap", 0)) == 1, "a refused gate never counts")
	svc.record_action("accept_quest", {"quest_id": 7})
	_check(int(svc.gate_counters.get("accept_quest", 0)) == 1,
		"bookkeeping payloads without a success key still count")
	_check(svc.evaluate_predicate(reap_pred) >= 1.0, "reap predicate satisfied at one gate")

	# Eviction immunity: bury the reap under 300 later actions — far past the
	# ring — and the predicate must not forget it.
	for i in range(300):
		svc.record_action("probe_cycle", {})
	_check(svc.evaluate_predicate(reap_pred) >= 1.0,
		"300 later actions cannot evict a counted gate")
	_check(svc.get_snapshot()["recent_actions"].size() <= 256,
		"the ordered ring stays bounded")

	# Substring semantics preserved: "bell" matches "gate_inject:bell".
	svc.record_action("gate_inject:bell", {"success": true})
	var bell_pred := {"type": "gate_sequence_contains", "gate": "bell", "count": 1}
	_check(svc.evaluate_predicate(bell_pred) >= 1.0,
		"substring match still credits namespaced gates")

	# Save/load roundtrip: counters survive; a fresh service restored from the
	# serialized dict satisfies the same predicates with an empty ring.
	var saved: Dictionary = svc.serialize_gate_counters()
	var svc2 := QuestStateProjectionService.new()
	_check(svc2.evaluate_predicate(reap_pred) == 0.0, "a fresh service starts at zero")
	svc2.restore_gate_counters(saved)
	_check(svc2.evaluate_predicate(reap_pred) >= 1.0,
		"restored counters satisfy the predicate with an empty ring (the load-wipe stall is dead)")
	svc2.restore_gate_counters({})
	_check(svc2.evaluate_predicate(reap_pred) == 0.0,
		"a pre-ledger save restores empty, not stale")

	# gate_order still spells from the ORDERED ring, not the counters.
	var svc3 := QuestStateProjectionService.new()
	svc3.record_action("cnot", {"success": true})
	svc3.record_action("hadamard", {"success": true})
	var word := {"type": "gate_order", "gates": ["hadamard", "cnot"]}
	_check(svc3.evaluate_predicate(word) < 1.0,
		"gate_order needs the order, not just the counts")
	svc3.record_action("cnot", {"success": true})
	_check(svc3.evaluate_predicate(word) >= 1.0, "gate_order completes in order")

	# --- contract purity against the REAL QuestManager rule ---
	var qm := QuestManager.new()
	root.add_child(qm)
	await process_frame
	var auto_step := {"id": 1, "category": "TUTORIAL",
		"state_predicates": [{"type": "gate_sequence_contains", "gate": "measure", "count": 1}]}
	var manual_delivery := {"id": 2, "category": "TUTORIAL", "type": 1,
		"resource": "🌾", "quantity": 2, "state_predicates": []}
	var market := {"id": 3, "category": "", "resource": "🪵", "quantity": 4}
	var arc := {"id": 4, "category": "ARC",
		"state_predicates": [{"type": "coherence_at_least", "value": 0.3}]}
	_check(qm.signs_itself(auto_step), "a lesson signs itself")
	_check(qm.signs_itself(manual_delivery), "a lesson with nothing to fill still signs itself")
	_check(qm.pays_itself(auto_step), "a lesson pays itself when its bar fills")
	_check(not qm.pays_itself(manual_delivery), "a charge with nothing to fill has nothing to pay on")
	_check(qm.signs_itself(arc), "ARC quests sign themselves")
	_check(qm.pays_itself(arc), "ARC quests pay themselves")
	var deal := arc.duplicate(true)
	deal["market_offer_id"] = 7
	_check(not qm.signs_itself(deal), "a market quest never signs itself")
	_check(not qm.pays_itself(deal), "a market quest never pays itself")
	var branch := arc.duplicate(true)
	branch["source_flag"] = "village_path_commons"
	_check(str(qm._story_flag_by_id("village_path_commons").get("branch_group", "")) != "",
		"village_path_commons is a branch beat")
	_check(not qm.signs_itself(branch), "a branch beat waits for Accept")
	_check(qm.pays_itself(branch), "a branch beat pays itself once taken")
	# The quests the game really builds: every one carries market_offer_id, -1 for none.
	var built := QuestPipeline.from_story_def({"state_predicates": arc["state_predicates"]}, "", 5)
	_check(built.has("market_offer_id"), "a built quest carries the market field")
	_check(qm.signs_itself(built) and qm.pays_itself(built), "a built story quest signs and pays itself")
	var lesson := QuestPipeline.from_tutorial_def({"state_predicates": auto_step["state_predicates"]}, 6)
	_check(qm.signs_itself(lesson) and qm.pays_itself(lesson), "a built lesson signs and pays itself")
	qm.active_quests = {1: auto_step, 2: manual_delivery, 3: market, 4: arc}
	var commitments: Array = qm.commitment_quests()
	var ids: Array = []
	for q in commitments:
		ids.append(int(q.get("id", -1)))
	_check(ids == [3], "Commitments = market contracts only; story charges are held on the Arc", str(ids))

	# --- the real offer path: a beat is taken as it is offered, a branch beat waits ---
	qm.active_quests = {}
	qm.story_offers = {}
	for fid in ["first_breath", "village_path_commons"]:
		var authored: Dictionary = qm._story_flag_by_id(fid).get("arc_quest", {})
		qm.offer_story_quest(authored.duplicate(true), fid)
	_check(qm.active_quests.values().map(func(q): return q.get("source_flag")) == ["first_breath"],
		"an offered story beat signs itself")
	_check(qm.story_offers.values().map(func(q): return q.get("source_flag")) == ["village_path_commons"],
		"an offered branch beat waits for Accept")
	qm.guidance_dismissed = {"first_breath": true, "village_path_commons": true}
	_check(not qm.is_guidance_dismissed("first_breath"), "a dismissal of a beat that signs itself no longer counts")
	_check(qm.is_guidance_dismissed("village_path_commons"), "a dismissal of a branch offer still counts")

	# --- a restore alone pays nothing: the wallet and the story engine are not wired yet ---
	# (the paid-on-load half runs through real loads in ready_charge_load_probe.gd)
	qm.story_offers = {}
	qm.completed_quests = []
	var ready_id := int(qm.active_quests.keys()[0])
	qm.active_quests[ready_id]["status"] = "ready"
	var ready_save: Dictionary = qm.to_save_dict().duplicate(true)
	qm.active_quests = {}
	qm.restore_from_save_dict(ready_save)
	_check(str(qm.active_quests.get(ready_id, {}).get("status", "")) == "ready",
		"the restore leaves a ready charge ready, not completed with its reward dropped")
	_check(not qm.has_completed_flag("first_breath"), "the restore does not record it as done")
	qm.queue_free()

	_finish("Gate ledger smoke")
