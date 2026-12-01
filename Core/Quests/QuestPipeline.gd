class_name QuestPipeline
extends RefCounted

## QuestPipeline — the ONE construction path for quests, from every source.
##
## Conceptual flow (stages fill in across the rebuild phases):
##   generate(source) → parameterize(faction,biome) → type-select(complexity) →
##   build SOFT predicates → voice(faction) → reward-plan → present → track → grant/chain
##
## Phase 0 is ADAPTER-FIRST: the market and story sources feed their existing raw output through
## here, which normalizes everything to the canonical `Quest` schema. No behavior change yet —
## later phases insert the voice / type-select / predicate stages between generation and present.
##
## Every source builds quests HERE (not ad-hoc at the call site) so they are structurally
## identical and flow through the same completion path + UI.


## MARKET source: project a live MarketContract into a canonical delivery quest.
##
## DELIVER/market contracts reward RESOURCES tied to the OFFERING faction's Hamiltonian
## couplings — so the market can hand back resources the player's own biome can't POP
## (its whole purpose: access to scarce vocabulary like 🔨). Icon-teaching is NOT the
## market's job — that lives in the physics-driven STORY quests (familiarity → icon).
## The resource plan is pre-rolled here so the offer advertises exactly what completion
## grants (generate_reward consumes a pre-rolled reward_resources verbatim).
static func from_market_contract(contract, biome) -> Dictionary:
	if contract == null:
		return {}
	var raw: Dictionary = {}
	if contract is Dictionary:
		raw = (contract as Dictionary).duplicate(true)
	elif contract.has_method("to_quest_offer_dict"):
		raw = contract.to_quest_offer_dict()
	if raw.is_empty():
		return {}
	raw["type"] = QuestTypes.Type.DELIVERY
	raw["time_limit"] = -1.0   # no clocks: a contract waits for you (puzzle, not timer)
	raw["reward_multiplier"] = 1.0
	# No icon reward — market quests pay in resources, derived from the faction's
	# coupling-cloud (can include resources the player has no mass in yet).
	raw.erase("reward_north")
	raw.erase("reward_south")
	raw.erase("reward_icon_north")
	raw.erase("reward_icon_south")
	var faction_dict := FactionDatabase.get_faction_by_name(str(raw.get("faction", "")))
	var planned := QuestRewards.plan_resource_rewards(raw, faction_dict)
	if not planned.is_empty():
		raw["reward_resources"] = planned
		# Reputation pays: bake the ROLL-TIME trust bonus onto the offer so the
		# board can show the number this roll actually used (preview == claim —
		# trust earned after accepting never retro-boosts a rolled contract).
		var rep := QuestRewards.standing_reward_bonus(str(raw.get("faction", "")))
		if rep > 0.0:
			raw["standing_reward_bonus"] = rep
	var quest := Quest.normalize(raw, Quest.SOURCE_MARKET)
	QuestVoice.apply(quest)  # faction-voiced body/full_text (replaces the bland projection line)
	return quest


## SUPPLY source: a trade from the campaign `resources` table
## (CampaignRuntime.trades_for_biome) as a canonical market DELIVERY quest.
## Deliver `give` to the faction, receive EXACTLY get×emoji — no lattice
## pricing, no RNG (QuestManager.complete_quest settles supply_trade quests on
## their own branch). The id is stable per (emoji, biome) so a re-rolled board
## re-proposes the SAME contract and never duplicates an accepted one.
const SUPPLY_ID_BASE: int = 900000000

static func supply_offer_id(emoji: String, biome_name: String, give_key: String = "") -> int:
	# give_key distinguishes two trades for the same emoji on one board (the
	# 🌾-priced trade and the 🐇-priced rescue). "" keeps the old ids stable.
	var tag := "supply|%s|%s" % [emoji, biome_name]
	if give_key != "":
		tag += "|" + give_key
	return SUPPLY_ID_BASE + absi(tag.hash()) % 1000000


static func supply_offer(trade: Dictionary) -> Dictionary:
	var emoji := str(trade.get("emoji", ""))
	var biome_name := str(trade.get("biome", ""))
	var faction := str(trade.get("faction", ""))
	var get_n := int(trade.get("get", 0))
	var give := CampaignRuntime.trade_give(trade)
	if emoji == "" or biome_name == "" or get_n <= 0 or give.is_empty():
		return {}
	# The board's single-ask row grammar reads resource × quantity; a
	# multi-give trade keeps the full ask in `give` (completion removes all).
	var ask: String = str(give.keys()[0])
	var first := CampaignRuntime.trade_in(emoji, biome_name)
	var give_key := "" if CampaignRuntime.trade_give(first) == give else ask
	var q := Quest.make(Quest.SOURCE_MARKET, {
		"id": supply_offer_id(emoji, biome_name, give_key),
		"status": Quest.STATUS_OFFERED,
		"type": QuestTypes.Type.DELIVERY,
		"faction": faction,
		"biome": biome_name,
		"biome_name": biome_name,
		"resource": ask,
		"quantity": int(give[ask]),
		"give": give,
		"time_limit": -1.0,   # a trade never expires
		"supply_trade": true,
		"supply_emoji": emoji,
		"reward_resources": {emoji: get_n},
		"offered_at": Time.get_ticks_msec(),
	})
	QuestVoice.apply(q)
	var deal := CampaignRuntime.trade_words(trade)
	q["body"] = "%s · trade %s" % [str(q.get("body", "")), deal]
	q["full_text"] = "%s — trade at a fixed table price: %s, while you're short in %s" % [
		str(q.get("full_text", "")), deal, biome_name]
	return q


## Same fixed supply identity whether the Market or the guide is reading it.
static func lesson_offer(lesson: Dictionary) -> Dictionary:
	var authored = lesson.get("lesson_offer")
	if str(lesson.get("category", "")) != "TUTORIAL" or not (authored is Dictionary):
		return {}
	var trade: Dictionary = authored.duplicate()
	trade["biome"] = str(lesson.get("biome", ""))
	var offer := supply_offer(trade)
	if not offer.is_empty():
		offer["lesson_offer"] = true
		offer["lesson_quest_id"] = int(lesson.get("id", -1))
		offer["lesson_title"] = str(lesson.get("display_name", "Lesson contract"))
	return offer


## STORY source: build a canonical story/arc quest from a story_flags.json arc_quest def.
## (Relocated from QuestManager.offer_story_quest — same fields, now canonical.)
static func from_story_def(quest_def: Dictionary, source_flag: String, quest_id: int) -> Dictionary:
	var q := Quest.make(Quest.SOURCE_STORY, {
		"id": quest_id,
		"category": "ARC",
		"source_flag": source_flag,
		"status": Quest.STATUS_STORY,
		"offered_at": Time.get_ticks_msec(),
	})
	# Merge the authored arc_quest fields verbatim.
	for k in quest_def:
		q[str(k)] = quest_def[k]
	# Authored types are legacy STRINGS; the board coerces non-int types to
	# DELIVERY, which made ready arc rows immortal ("deliver needs ×1 — you
	# hold 0" forever). Normalize exactly like the tutorial path does.
	if q.get("type") is String:
		q["type"] = QuestTypes.Type.get(str(q["type"]), QuestTypes.Type.DELIVERY)
	return q


## Build a canonical, voiced QUANTUM quest (non-delivery, untimed) of `type_id` with its
## type-specific fields (observable/target/comparison, delta/direction, target_coherence, …).
## These teach the player to READ and STEER the quantum state — the heart of the game. The
## existing _update_*_quest trackers complete them via soft_gate once accepted.
static func quantum_quest(type_id: int, faction: String, biome_name: String, fields: Dictionary, quest_id: int) -> Dictionary:
	var q := Quest.make(Quest.SOURCE_MARKET, {
		"id": quest_id,
		"status": Quest.STATUS_OFFERED,
		"type": type_id,
		"faction": faction,
		"biome": biome_name,
		"biome_name": biome_name,
		"time_limit": -1.0,   # untimed — steer at your own pace
		"quantity": 1,
	})
	for k in fields:
		q[str(k)] = fields[k]
	QuestVoice.apply(q)
	return q


## Physics-derived suggestion: in the CLOSED system, coherence is the canonical steerable
## observable (purity≡1, entropy≡0 are degenerate). Offer a SHAPE_ACHIEVE coherence quest only
## when there's headroom to raise it (don't ask for what's already true). Deterministic — no RNG.
## Returns {} if coherence is already high. Caller supplies the live coherence reading.
static func suggest_quantum_quest(biome_name: String, faction: String, coherence: float, quest_id: int) -> Dictionary:
	if coherence >= 0.65:
		return {}
	var target := clampf(coherence + 0.15, 0.2, 0.85)
	return quantum_quest(QuestTypes.Type.SHAPE_ACHIEVE, faction, biome_name, {
		"observable": "coherence",
		"target": target,
		"comparison": ">",
		"tutorial_hint": "Raise coherence past %.2f — superpose the biome's qubits (Hadamard, then let H evolve)." % target,
	}, quest_id)


## WET-COUNTRY signature ask (What Fades): ward a biome against the Bath.
## PREVENT_DECOHERENCE — keep purity above min_purity for `duration` seconds;
## the tracker banks survival time and drains it at 2x on a purity crash.
## Offered only where the ground is open (the Bath is real) and only when
## there is purity worth defending. Deterministic — no RNG.
static func suggest_ward_quest(biome_name: String, faction: String, purity: float, quest_id: int) -> Dictionary:
	if purity < 0.55:
		return {}
	var min_purity := clampf(purity - 0.15, 0.4, 0.8)
	return quantum_quest(QuestTypes.Type.PREVENT_DECOHERENCE, faction, biome_name, {
		"min_purity": min_purity,
		"duration": 60.0,
		"tutorial_hint": "Ward %s: hold purity above %.2f for a minute while the Bath gnaws. Watching keeps — repeated strikes pin the state (Zeno), and Spark's jolt (4) re-purifies." % [biome_name, min_purity],
	}, quest_id)


## Rung-1 sibling, the AMPLITUDE ask — the flavor material/direct factions prefer
## (QUEST_SYSTEM_PLAN stage 3 "type-select", chosen by the caller from
## FactionStateMatcher.calculate_operator_weights). Push a specific atom's
## population: SHAPE_ACHIEVE on the per-atom "population:<emoji>" observable
## (get_biome_observables). The caller picks an atom the faction speaks and
## supplies its current marginal; {} when there's no headroom to ask for.
static func suggest_amplitude_quest(biome_name: String, faction: String, atom: String, marginal: float, quest_id: int) -> Dictionary:
	if atom == "" or marginal < 0.0 or marginal >= 0.55:
		return {}
	var target := clampf(marginal + 0.15, 0.2, 0.7)
	return quantum_quest(QuestTypes.Type.SHAPE_ACHIEVE, faction, biome_name, {
		"observable": "population:%s" % atom,
		"target": target,
		"comparison": ">",
		"tutorial_hint": "Grow %s past %.2f — rotate its axis toward that pole and let H carry it there." % [atom, target],
	}, quest_id)


## Rung-1 sibling, the RATIO ask — the flavor subtle/relational factions prefer
## (weights.ratio from calculate_operator_weights). Hold one atom's population
## above another's: SHAPE_ACHIEVE on the derived "balance:A/B" observable
## (= p_A/(p_A+p_B); resolved by the tracker from the per-atom populations).
## The caller picks the most CONTESTED pair the faction speaks (balance nearest
## 0.5) and orients A = the current leader — the ask is to commit the tie.
## {} when the pair is already decided or inputs are missing.
static func suggest_ratio_quest(biome_name: String, faction: String, atom_a: String, atom_b: String, balance: float, quest_id: int) -> Dictionary:
	if atom_a == "" or atom_b == "" or atom_a == atom_b or balance < 0.0 or balance >= 0.62:
		return {}
	var target := clampf(balance + 0.15, 0.55, 0.85)
	return quantum_quest(QuestTypes.Type.SHAPE_ACHIEVE, faction, biome_name, {
		"observable": "balance:%s/%s" % [atom_a, atom_b],
		"target": target,
		"comparison": ">",
		"tutorial_hint": "The pair is contested. Keep %s above %s — push their balance past %.2f (measure %s down, or drive %s up)." % [atom_a, atom_b, target, atom_b, atom_a],
	}, quest_id)


## Rung-1 sibling, the MULTI ask — the flavor prismatic factions prefer
## (weights.multi from calculate_operator_weights): TWO observables held at
## once, completed by state_predicates (geometric-mean smooth_and — neither
## thread alone is enough). Keep the biome shimmering while growing an atom:
## the first composed ask, teaching that objectives multiply, not add.
## {} when either thread lacks headroom.
static func suggest_multi_quest(biome_name: String, faction: String, coherence: float, atom: String, marginal: float, quest_id: int) -> Dictionary:
	if atom == "" or marginal < 0.0 or marginal >= 0.5 or coherence < 0.0 or coherence >= 0.55:
		return {}
	var coh_t := clampf(coherence + 0.1, 0.15, 0.6)
	var pop_t := clampf(marginal + 0.12, 0.15, 0.6)
	return quantum_quest(QuestTypes.Type.SHAPE_ACHIEVE, faction, biome_name, {
		"state_predicates": [
			{"type": "coherence_at_least", "value": coh_t},
			{"type": "biome_state_gte", "biome": biome_name, "atom": atom, "value": pop_t},
		],
		"tutorial_hint": "Two threads at once: keep the biome shimmering (coherence past %.2f) while growing %s past %.2f. The geometric mean judges — neither thread alone is enough." % [coh_t, atom, pop_t],
	}, quest_id)


## Physics-derived suggestion, rung two of the quantum curriculum: entanglement. Offered
## when coherence is already mastered (see the call site's ladder) and the biome has
## correlation headroom. Uses the standard SHAPE_ACHIEVE tracker on the
## max_mutual_information observable (bits; Bell pair = 2.0). Deterministic — no RNG.
## max_mi < 0 means the observable is unavailable (no native MI cache) → no offer.
static func suggest_entanglement_quest(biome_name: String, faction: String, max_mi: float, num_qubits: int, quest_id: int) -> Dictionary:
	if num_qubits < 2 or max_mi < 0.0 or max_mi >= 0.65:
		return {}
	var target := clampf(max_mi + 0.4, 0.5, 1.5)
	return quantum_quest(QuestTypes.Type.SHAPE_ACHIEVE, faction, biome_name, {
		"observable": "max_mutual_information",
		"target": target,
		"comparison": ">",
		"tutorial_hint": "Weave two qubits — a Bell or CNOT gate in the Operator frame — and push mutual information past %.2f. Watch the thread between the bubbles." % target,
	}, quest_id)


## TUTORIAL source: build a canonical Act-0 onboarding quest from an authored spec. Like
## from_story_def but tagged tutorial (category TUTORIAL). Authored body/hint are preserved.
static func from_tutorial_def(quest_def: Dictionary, quest_id: int) -> Dictionary:
	var q := Quest.make(Quest.SOURCE_TUTORIAL, {
		"id": quest_id,
		"category": "TUTORIAL",
		"status": Quest.STATUS_STORY,
		"offered_at": Time.get_ticks_msec(),
	})
	for k in quest_def:
		q[str(k)] = quest_def[k]
	# Tutorial defs author "type" as a STRING ("DELIVERY"); the engine speaks
	# QuestTypes.Type ints — normalize or completion routing never matches
	# (complete_or_claim compares against the enum; a string fails forever).
	if q.get("type") is String:
		q["type"] = QuestTypes.Type.get(str(q["type"]), QuestTypes.Type.DELIVERY)
	return q

