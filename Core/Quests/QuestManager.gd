class_name QuestManager
extends Node
const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")

const QuestPlanting = preload("res://Core/Campaign/QuestPlanting.gd")

## Quest lifecycle management
## Handles offer → accept → complete/fail flow
## Integrates with FarmEconomy for resource checking

# Quest system dependency

# Logging
@onready var _verbose = get_node_or_null("/root/VerboseConfig")

# =============================================================================
# SIGNALS
# =============================================================================

signal quest_offered(quest_data: Dictionary)
signal quest_accepted(quest_id: int)
signal quest_ready_to_claim(quest_id: int)  # Non-delivery quest conditions met, awaiting player claim
signal quest_completed(quest_id: int, rewards: Dictionary)
signal quest_failed(quest_id: int, reason: String)
signal quest_expired(quest_id: int)
signal quest_piece_delivered(quest_id: int, emoji: String)  # one piece of a deal landed; the deal is still held
signal active_quests_changed()
signal icon_learned(north: String, south: String, faction: String)
signal story_flag_fired(flag_id: String, flag_data: Dictionary)

# =============================================================================
# STATE
# =============================================================================

var active_quests: Dictionary = {}  # quest_id -> quest_data (status: "active" or "ready")
var story_offers: Dictionary = {}  # quest_id -> quest_data (story arc offers pending acknowledgement)
var completed_quests: Array = []
var failed_quests: Array = []
var next_quest_id: int = 0
var _announced_offers: Dictionary = {}  # quest_id -> true; dedup for quest_offered emit

# References (set via dependency injection)
var economy: Node = null
var faction_manager: Node = null
var current_biome: Node = null  # For tracking non-delivery quest progress
var _state_projection: QuestStateProjectionService = QuestStateProjectionService.new()
var _story_flags: Array = []    # All flag definitions loaded from story_flags.json
var _unfired_flags: Array = []  # Subset not yet in farm.story_flags_fired
var _signature_baseline: int = -1  # Seeded signature size snapshot (-1 = not captured)
var _baseline_farm_id: int = 0     # Farm instance the baseline was captured from (restart ⇒ recapture)
var _tutorial_steps: Array = [] # Act-0 lessons (tutorial_arc.json), offered in tutorial_step order
var guidance_dismissed: Dictionary = {}  # flag_id -> true; player chose not to resume this teacher

# =============================================================================
# LIFECYCLE
# =============================================================================

func _ready() -> void:
	set_physics_process(true)  # Enable for quest tracking
	_load_story_flags()
	_load_tutorial_arc()

func _physics_process(delta: float) -> void:
	var t0 = Time.get_ticks_usec()
	# A held world is worth no time to anything that accumulates it (the lesson's
	# wait, a timed commitment's clock). The rest of this pass reads, it does not count.
	var farm = _get_active_farm()
	if farm != null and farm.has_method("world_held") and farm.world_held():
		delta = 0.0
	# Story flags don't require a biome — evaluate unconditionally.
	_evaluate_story_flags()
	_tick_wayfinding_lesson(delta)
	# Neither does retirement: an act boundary is a campaign fact, not a physics
	# reading. This MUST stay above the current_biome guard below — otherwise a
	# fresh load (whose current_biome is briefly null) never sweeps, which is
	# exactly the state a stale Act-0 step is loaded back into.
	_sweep_retired_quests()
	# Non-delivery quest progress tracking requires a live biome reference.
	# A save/load frees the old farm's biomes: a stale (freed) current_biome is
	# not == null, and touching it aborts this whole frame BEFORE the quest
	# readiness loop — claims then never flip READY (act-4 marathon).
	if current_biome == null or not is_instance_valid(current_biome):
		return
	if _state_projection:
		_state_projection.observe_biome(current_biome, delta)

	# Leftover teaching accepted before FLAG fire (The Dark State NOW after
	# Chart). Handshake on Accept already ran false. Sweep now so mill
	# Claims instead of remashing Superpose (H²=I). Never the_gray until
	# the fade door is resolved (watching_keeps already passed through).
	var handshake_ids: Array = []
	for quest in active_quests.values():
		if quest.get("status") == "ready":
			continue
		if _handshake_auto_claims(quest):
			var hid := int(quest.get("id", -1))
			if hid >= 0:
				handshake_ids.append(hid)
	for hid in handshake_ids:
		mark_quest_ready(hid, "handshake")

	for quest in active_quests.values():
		# Skip quests already ready to claim
		if quest.get("status") == "ready":
			continue
		var qpreds = quest.get("state_predicates", [])
		if qpreds is Array and not qpreds.is_empty():
			# state_predicates are the AUTHORITATIVE (physics-driven) completion path:
			# a quest carrying them is scored purely on its physics observables, and
			# type-specific tracking is SKIPPED (the `continue` below) so it can't
			# trivially auto-complete — e.g. a default SHAPE_ACHIEVE checks purity>0.7,
			# which is always true in the closed system (purity≡1). This is what makes
			# "physics-driven story quests" (familiarity with a set of emojis/icons)
			# first-class, distinct from DELIVER/market contracts that reward resources.
			var pred_score := _evaluate_quest_state_predicates(qpreds)
			quest["predicate_score"] = pred_score
			quest["progress"] = pred_score
			if pred_score >= QuestStateProjectionService.COMPLETION_THRESHOLD:
				var quest_id = int(quest.get("id", -1))
				if quest_id >= 0:
					mark_quest_ready(quest_id, "state_predicates")
			# Predicates are the AUTHORITATIVE completion when present — never
			# fall through to the type trackers, whose field defaults (e.g.
			# observable "purity", ≡1 in the enclave) would self-complete a
			# predicate-only quest instantly.
			continue

		var quest_type = quest.get("type", QuestTypes.Type.DELIVERY)

		# DELIVERY progress is inventory/ask — the gold bar on the chip and
		# the Commitments row. requires_tracking() is false (no physics poll)
		# but gathering wheat must still fill the bar.
		if quest_type == QuestTypes.Type.DELIVERY:
			_update_delivery_quest(quest)
			continue

		# Only track quest types that need continuous monitoring
		if not QuestTypes.requires_tracking(quest_type):
			continue

		match quest_type:
			QuestTypes.Type.SHAPE_ACHIEVE:
				_update_shape_achieve_quest(quest, delta)
			QuestTypes.Type.SHAPE_MAINTAIN:
				_update_shape_maintain_quest(quest, delta)
			QuestTypes.Type.EVOLUTION:
				_update_evolution_quest(quest, delta)
			QuestTypes.Type.ENTANGLEMENT:
				_update_entanglement_quest(quest, delta)
			# Quantum mechanics quest types
			QuestTypes.Type.ACHIEVE_EIGENSTATE:
				_update_achieve_eigenstate_quest(quest, delta)
			QuestTypes.Type.MAINTAIN_COHERENCE:
				_update_maintain_coherence_quest(quest, delta)
			QuestTypes.Type.INDUCE_BELL_STATE:
				_update_induce_bell_state_quest(quest, delta)
			QuestTypes.Type.PREVENT_DECOHERENCE:
				_update_prevent_decoherence_quest(quest, delta)
			QuestTypes.Type.COLLAPSE_DELIBERATELY:
				_update_collapse_deliberately_quest(quest, delta)
	var t1 = Time.get_ticks_usec()
	if Engine.get_physics_frames() % 60 == 0:
		if _verbose:
			_verbose.trace("quest", "⏱️", "QuestManager Physics Trace: Total %d us" % [t1 - t0])

func connect_to_economy(econ: Node) -> void:
	# Inject economy dependency
	economy = econ

func connect_to_biome(biome: Node) -> void:
	# Inject biome dependency for quest tracking
	current_biome = biome


func connect_to_farm(farm: Node) -> void:
	_refresh_unfired_flags(farm)
	# Onboarding: headed games show the welcome splash, and DISMISSING it begins the tutorial
	# (so tutorial_seen fires from a human action, not at boot). Headless (rig/tests) has no
	# splash to dismiss, so begin immediately — preserving existing headless behavior.
	if RuntimeEnv.is_headless():
		maybe_start_tutorial(farm)
	_heal_tutorial_lane(farm)
	var story_engine = get_node_or_null("/root/StoryEngine")
	if story_engine != null and story_engine.has_method("connect_to_farm_and_quests"):
		story_engine.connect_to_farm_and_quests(farm, self)
	_pay_ready_charges()


## A save made with a ready charge comes back paid. It is claimed here, not in
## the restore: the reward and the `done` beat need the loaded farm's wallet and
## a started story engine, and both come after the restore. A path load binds the
## farm once before its story engine is restarted; that call pays nothing.
func _pay_ready_charges() -> void:
	var story_engine = get_node_or_null("/root/StoryEngine")
	if economy == null or (story_engine != null and story_engine.get("graph") == null):
		return
	for qid in active_quests.keys():
		var q: Dictionary = active_quests.get(qid, {})
		if str(q.get("status", "")) == "ready" and _pays_itself(q):
			claim_quest(int(qid))


# =============================================================================
# STORY FLAGS
# =============================================================================

## Live standing channel value — PredicateGloss shows "have/target" on standing
## gates so completed contracts visibly move the number (the access-0.2 wall
## read as an unpayable toll to the fleet).
func standing_channel_now(faction: String, channel: String) -> float:
	var farm = _get_active_farm()
	if farm == null or not ("faction_standings" in farm) or farm.faction_standings == null:
		return 0.0
	var standing = farm.faction_standings.get(faction)
	if standing == null or not standing.has_method("to_dict"):
		return 0.0
	return float(standing.to_dict().get(channel, 0.0))


## Live Tr(ρ²) of the player's own faction-alignment state — PredicateGloss shows
## "have/target" so the one gate in the campaign that asks for a META-state still
## has a moving number under it. Without this it read as the only ask in six acts
## with no visible dial (main-road finding, #515).
func soul_purity_now() -> float:
	var farm = _get_active_farm()
	if farm == null or not ("faction_density" in farm) or farm.faction_density == null \
			or not farm.faction_density.has_method("get_purity"):
		return 0.0
	return float(farm.faction_density.get_purity())


## Berries consumed so far in a biome — PredicateGloss shows live "N/M" so a
## fresh incorporation visibly moves the number (fleet #5: "progress display
## not updating" + the cumulative ladder read as shifting requirements).
func berry_consumed_in(biome_name: String) -> int:
	var farm = _get_active_farm()
	if farm == null or farm.grid == null:
		return 0
	var biome = farm.grid.get_biome(biome_name)
	if biome == null or biome.get("quantum_computer") == null or biome.quantum_computer.berry_register == null:
		return 0
	return int(biome.quantum_computer.berry_register.get_consumed_count())


## Live atom count in a biome — gloss shows "N/M" for the act-4/5 buildout
## (marathon #3: nobody organically injects icons; the Arc tab must teach it).
func atom_count_in(biome_name: String) -> int:
	var farm = _get_active_farm()
	if farm == null or farm.grid == null:
		return 0
	var biome = farm.grid.get_biome(biome_name)
	if biome == null or biome.get("quantum_computer") == null or biome.quantum_computer.register_map == null:
		return 0
	return int(biome.quantum_computer.register_map.coordinates.size())


## Live H spectral gap for a biome (-1.0 = not loaded / unmeasurable) —
## PredicateGloss shows "gap now → target" on the finale predicates, the same
## live-N/M shape atom_count_in gives the buildout gates. Cached read.
func spectral_gap_in(biome_name: String) -> float:
	var farm = _get_active_farm()
	if farm == null or farm.grid == null:
		return -1.0
	var biome = farm.grid.get_biome(biome_name)
	if biome == null or not biome.has_method("spectral_gap_now"):
		return -1.0
	return float(biome.spectral_gap_now())


## The un-fired gap predicate targeting this biome, if any:
## {"op": "lte"|"gte", "value": float, "fire_target": float} or {} — the
## B overlay's campaign-marker row reads the LIVE story data through this
## instead of hardcoding thresholds into a physics instrument.
func gap_target_for(biome_name: String) -> Dictionary:
	for flag in _unfired_flags:
		if not (flag is Dictionary):
			continue
		var pred_sets: Array = [flag.get("predicates", [])]
		var arc = flag.get("arc_quest")
		if arc is Dictionary:
			pred_sets.append(arc.get("state_predicates", []))
		for preds in pred_sets:
			for pred in preds:
				if not (pred is Dictionary):
					continue
				var t := str(pred.get("type", ""))
				if not t.begins_with("biome_spectral_gap_"):
					continue
				if str(pred.get("biome", "")) != biome_name:
					continue
				return {
					"op": "lte" if t.ends_with("_lte") else "gte",
					"value": float(pred.get("value", 0.0)),
					"fire_target": predicate_fire_target(pred),
				}
	return {}


## Live distinct-atom count across all loaded biomes (mirrors the
## atom_diversity_gte evaluator).
func atom_diversity_now() -> int:
	var farm = _get_active_farm()
	if farm == null or farm.grid == null:
		return 0
	var seen: Dictionary = {}
	for bname in farm.grid.get_biome_names():
		var b = farm.grid.get_biome(str(bname))
		if b == null or b.get("quantum_computer") == null or b.quantum_computer.register_map == null:
			continue
		for atom in b.quantum_computer.register_map.coordinates.keys():
			seen[str(atom)] = true
	return seen.size()


## Live signature size — PredicateGloss shows "N/M" on signature gates. The
## soft-gate score is a sigmoid, so the Arc bar reads ~9% at 12/15 known icons:
## honest math, but a sensor at the text seat read it as "1-2 of 15" and walled
## (hub leg L4a). The count is farm.known_icons — grown by claimed teachings
## AND Icon-hat incorporation, same organ the evaluator reads at :607.
func signature_size_now() -> int:
	var farm = _get_active_farm()
	if farm == null or not ("known_icons" in farm) or farm.known_icons == null:
		return 0
	return int(farm.known_icons.size())


## Player-facing display name for a story flag id (PredicateGloss speaks beats,
## not internal ids).
func flag_display_name(flag_id: String) -> String:
	for f in _story_flags:
		if f is Dictionary and str(f.get("id", "")) == flag_id:
			return str(f.get("display_name", flag_id))
	return flag_id


func _load_story_flags() -> void:
	var path := "res://Core/Quests/data/story_flags.json"
	# One JSON-load authority (slop knot #7); a missing file keeps the old
	# warning, malformed files are loud via the loader.
	var res: Dictionary = preload("res://Core/Config/JsonFileLoader.gd").load_json(
		path, {"context": "QuestManager", "required": false})
	if res.missing:
		push_warning("QuestManager: story_flags.json not found at %s" % path)
		return
	if not res.ok:
		return
	if res.data is Array:
		_story_flags = res.data
	else:
		push_warning("QuestManager: story_flags.json root is not an Array")


func _refresh_unfired_flags(farm) -> void:
	if farm == null or not ("story_flags_fired" in farm):
		_unfired_flags = _story_flags.duplicate()
		return
	_unfired_flags = []
	for flag in _story_flags:
		if not farm.story_flags_fired.has(str(flag.get("id", ""))):
			_unfired_flags.append(flag)


## Act at which an un-satisfied Act-0 tutorial step stops being a commitment
## (owner ruling 2026-08-10). Two acts of grace, then it retires itself.
const TUTORIAL_RETIRE_ACT := 2


## Load the Act-0 lessons. Their order is the `tutorial_step` number (_next_lesson).
func _load_tutorial_arc() -> void:
	var path := "res://Core/Quests/data/tutorial_arc.json"
	# One JSON-load authority (slop knot #7); a missing file keeps the old
	# warning, malformed files are loud via the loader.
	var res: Dictionary = preload("res://Core/Config/JsonFileLoader.gd").load_json(
		path, {"context": "QuestManager", "required": false})
	if res.missing:
		push_warning("QuestManager: tutorial_arc.json not found at %s" % path)
		return
	if not res.ok:
		_tutorial_steps = []
		return
	var parsed = res.data
	var steps: Array = []
	if parsed is Dictionary and parsed.get("steps", null) is Array:
		steps = parsed["steps"]
	elif parsed is Array:
		steps = parsed
	_tutorial_steps = steps


## The lesson to teach next: the lowest `tutorial_step` whose lesson is in no completed,
## live or offered TUTORIAL quest. {} when there is none.
func _next_lesson() -> Dictionary:
	var taken := {}
	for pool in [completed_quests, active_quests.values(), story_offers.values()]:
		for q in pool:
			if q is Dictionary and str(q.get("category", "")) == "TUTORIAL":
				taken[str(q.get("tutorial_teaches", ""))] = true
	var next: Dictionary = {}
	for step in _tutorial_steps:
		if not (step is Dictionary) or taken.has(str(step.get("tutorial_teaches", ""))):
			continue
		if next.is_empty() or int(step.get("tutorial_step", 0)) < int(next.get("tutorial_step", 0)):
			next = step
	return next


func _offer_next_lesson() -> void:
	var step := _next_lesson()
	if not step.is_empty():
		offer_tutorial_quest(step)


## Load heal (2026-11-09 soft-lock): offers are session state, so a save made
## while a SIGNED lesson waited on the Arc for Accept [R] (The Loom,
## the Millwright contract) came back with no live lesson and no offer —
## tutorial_seen blocks maybe_start_tutorial, so the lane was dead for the
## rest of the run. Offer the next lesson when the lane holds nothing live
## or offered. No-op on a fresh game or a mid-lesson save.
func _heal_tutorial_lane(farm) -> void:
	if farm == null or _tutorial_steps.is_empty() or not ("story_flags_fired" in farm):
		return
	if not farm.story_flags_fired.has("tutorial_seen"):
		return
	for q in active_quests.values():
		if q is Dictionary and str(q.get("category", "")) == "TUTORIAL":
			return
	for q in story_offers.values():
		if q is Dictionary and str(q.get("category", "")) == "TUTORIAL":
			return
	_offer_next_lesson()


## Offer the first Act-0 quest on a fresh game. Gated by a persisted marker in story_flags_fired
## ("tutorial_seen") so it never re-offers on a loaded save. Completing a lesson offers the next
## one (_offer_next_lesson). New games start with this empty; the marker survives save/load.
func maybe_start_tutorial(farm) -> void:
	if farm == null or _tutorial_steps.is_empty():
		return
	if not ("story_flags_fired" in farm):
		return
	if farm.story_flags_fired.has("tutorial_seen"):
		return
	farm.story_flags_fired["tutorial_seen"] = Engine.get_physics_frames()
	offer_tutorial_quest(_tutorial_steps[0])


## Story-flag firing threshold. Firing is governed by the SAME soft continuous geometry the
## Arc tab displays: a flag fires when smooth_and over its predicates' soft_gate scores reaches
## this value. (Replaces the old hard per-predicate firing path — soft continuous geometry is
## always >>> hard rules. A consequence: wide-width predicates fire at high confidence, a touch
## past their nominal threshold; this constant is the single dial for earlier/later firing.)
const FLAG_FIRE_THRESHOLD: float = 0.85


## Wayfinding (issue #83): attend every bubble by hand, look around, then Mass
## Strike (Shift+R) and Mass Gather (Shift+Q). The look-around is optional: a
## player who never drags (keyboard, no pointer) is credited after
## ORBIT_GRACE_SEC with the field attended. COSMETIC only (anti-gating law).
const ORBIT_GRACE_SEC: float = 25.0
var _orbit_wait: float = 0.0


## What a count gate has counted: the gate ledger's hits, or the market contracts kept
## for a faction. A lesson's predicate carries the `baseline` it had when the lesson
## was offered, and counts from there; any other predicate counts everything. null
## when the predicate is a state (a place charted, a flag set), not a count.
func count_since_offer(pred: Dictionary):
	match str(pred.get("type", "")):
		"gate_sequence_contains":
			return _state_projection.gate_hits(pred)
		"contracts_kept_gte":
			var kept := 0
			for cq in completed_quests:
				if cq is Dictionary and is_market_hold(cq) and str(cq.get("category", "")) != "TUTORIAL" \
						and str(cq.get("faction", "")) == str(pred.get("faction", "")):
					kept += 1
			return maxi(0, kept - int(pred.get("baseline", 0)))
	return null


## A lesson's count gates count from its offer: stamp each with what the ledgers
## hold now. The stamp is part of the quest, so it is saved with it; a quest saved
## without one counts from zero.
func _stamp_baselines(preds: Array) -> Array:
	var out: Array = preds.duplicate(true)
	for pred in out:
		if pred is Dictionary:
			var now = count_since_offer(pred)
			if now != null:
				pred["baseline"] = now
	return out


## The baselines `preds` carry, carried over to `fresh` (the same asks, re-read from
## the current lesson).
static func _keep_baselines(preds: Array, fresh: Array) -> void:
	var held := {}
	for pred in preds:
		if pred is Dictionary and pred.has("baseline"):
			held[_count_key(pred)] = pred["baseline"]
	for pred in fresh:
		if pred is Dictionary and held.has(_count_key(pred)):
			pred["baseline"] = held[_count_key(pred)]


static func _count_key(pred: Dictionary) -> String:
	return "|".join(PackedStringArray([str(pred.get("type", "")), str(pred.get("gate", "")),
			str(pred.get("biome", "")), str(pred.get("faction", ""))]))


func _wayfinding_def(quest: Dictionary) -> Dictionary:
	if str(quest.get("category", "")) != "TUTORIAL":
		return {}
	for step in _tutorial_steps:
		if step is Dictionary and str(step.get("tutorial_teaches", "")) == str(quest.get("tutorial_teaches", "-")) \
				and str(step.get("tutorial_teaches", "")) == "wayfinding":
			return step
	return {}


func _tick_wayfinding_lesson(delta: float) -> void:
	if _state_projection == null or _tutorial_steps.is_empty():
		return
	var farm = _get_active_farm()
	if farm == null or farm.grid == null or not farm.has_method("is_boot_finalized") or not farm.is_boot_finalized():
		return
	for q in active_quests.values():
		if not (q is Dictionary):
			continue
		var def := _wayfinding_def(q)
		if def.is_empty():
			continue
		for pred in q.get("state_predicates", []):
			if str(pred.get("gate", "")) == "orbit" and count_since_offer(pred) > 0:
				return
		var biome := str(def.get("biome", ""))
		var explored := evaluate_predicate_score({"type": "biome_explored", "biome": biome}) >= 1.0
		if not explored:
			_orbit_wait = 0.0
			return
		_orbit_wait += delta
		if _orbit_wait < ORBIT_GRACE_SEC:
			return
		_state_projection.record_action("orbit", {"auto": true})
		return


func _evaluate_story_flags() -> void:
	if _unfired_flags.is_empty():
		return
	var farm = _get_active_farm()
	if farm == null:
		return
	# BOOT RACE GUARD: the farm registers as active BEFORE its boot completes
	# (SessionLifecycle sets active_farm, then awaits farm_ready). Evaluating in
	# that window reads pre-seed state — e.g. the signature baseline snapshots 0,
	# then seeding lands and first_breath fires with zero player input.
	if not (farm.has_method("is_boot_finalized") and farm.is_boot_finalized()):
		return
	for flag in _unfired_flags.duplicate():
		var predicates = flag.get("predicates", [])
		if _evaluate_flag_predicates(predicates, farm) >= FLAG_FIRE_THRESHOLD:
			_fire_story_flag(flag, farm)


func _evaluate_flag_predicates(predicates: Array, farm) -> float:
	## Returns a continuous confidence score in [0, 1].
	## Empty list → 0.0 so that flags with no predicates never auto-fire.
	if predicates.is_empty():
		return 0.0
	var scores: Array = []
	for pred in predicates:
		if not (pred is Dictionary):
			return 0.0
		scores.append(_check_flag_predicate(pred, farm))
	return QuestMath.smooth_and(scores)


## Predicate types handled by _check_flag_predicate (state-outcome vocabulary). Quest completion
## (below) accepts these PLUS the QuestStateProjectionService observable/action vocabulary, so the
## tutorial + arc + market quests all draw from one unified predicate language.
const FLAG_PREDICATE_TYPES := [
	"act_at_least",
	"story_flag_set", "story_flag_any", "biome_evolving", "biome_explored", "icon_incorporated", "home_biome_has_emoji", "berry_consumed_count_gte", "berry_total_phase_gte",
	"standing_gte", "contracts_kept_gte", "biome_state_gte", "biome_state_lte", "signature_size_gte", "signature_growth_gte", "atom_count_gte", "atom_in_biome",
	"atom_diversity_gte", "biome_attractor_emoji_gte",
	"soul_purity_gte",
	"bridge_built_gte", "bridge_braids_gte", "bridge_fused_gte",
	"biome_frozen_loops_gte", "biome_loops_linked",
	# What Turns (gauge/holonomy — docs/design/GAUGE_CAMPAIGN.md):
	#   biome_betti_gte           — β₁ of the coupling graph: places invariants can live
	#   biome_loop_closed_upstairs — a stitched Berry walk whose S³ lift genuinely closes
	#   biome_linking_valid       — two closed lifts on distinct qubits: linking is a legal question
	"biome_betti_gte", "biome_loop_closed_upstairs", "biome_linking_valid",
	# Closed-native chaos↔stability vocabulary:
	#   biome_spectral_gap_*  — H's own gap E₁−E₀ (composition-intrinsic, state-independent,
	#                           conserved): large = one dominant attractor (STABLE identity),
	#                           small = near-degenerate competing modes (CHAOTIC). The finale rides this.
	#   biome_energy_variance_* — Var(H)=⟨H²⟩−⟨H⟩² (state-relative restlessness; 0 in an eigenstate,
	#                           rises when the state is disturbed). Available; not on the spine.
	"biome_spectral_gap_gte", "biome_spectral_gap_lte",
	"biome_energy_variance_gte", "biome_energy_variance_lte",
	# biome_eigenvalue_gap_gte / biome_purity_trending are OPEN-SYSTEM ONLY (degenerate in the
	# closed system: ρ is pure → eigenvalue gap ≡ 1, purity ≡ 1). Kept for the open DLC; the
	# closed campaign must NOT gate on them — use biome_spectral_gap_* for chaos↔stability.
	"biome_eigenvalue_gap_gte", "biome_purity_trending",
]

## Per-type soft_gate widths — SINGLE SOURCE, read by both _check_flag_predicate below and
## predicate_fire_target. Types not listed use QuestMath.soft_gate's default 0.05.
const PREDICATE_SOFT_WIDTH := {
	"berry_consumed_count_gte": 1.5,
	"berry_total_phase_gte": 0.1,
	"signature_size_gte": 2.0,
	"atom_count_gte": 1.5,
	"atom_diversity_gte": 2.0,
	"biome_eigenvalue_gap_gte": 0.02,
	# H-gap scale is O(0.1–0.3) (rig: StarterForest 0.21, Village 0.25); width is the
	# chaos↔stability transition band. Starting estimate — co-tuned with thresholds on the rig.
	"biome_spectral_gap_gte": 0.03,
	"biome_spectral_gap_lte": 0.03,
	# Var(H) scale depends on the biome's H (self-energies ~0.2–0.5, rabi ~0.3–0.6); width is
	# the disturbance band. Starting estimate — co-tuned with thresholds on the rig.
	"biome_energy_variance_gte": 0.1,
	"biome_energy_variance_lte": 0.1,
}


## Unified per-predicate score for QUEST completion: flag-vocabulary predicates (state outcomes)
## resolve via _check_flag_predicate; everything else via the state-projection service (observables
## + recorded action history). Soft continuous geometry throughout.
func _quest_predicate_score(pred: Dictionary, farm) -> float:
	var t := str(pred.get("type", ""))
	if t in FLAG_PREDICATE_TYPES or (farm != null and QuestPlanting.is_gate(pred)):
		return _check_flag_predicate(pred, farm) if farm != null else 0.0
	if _state_projection:
		return _state_projection.evaluate_predicate(pred)
	return 0.0


## Retire every live entry whose retire_predicates now score true.
##
## Retirement is a THIRD terminal beside complete and fail: the entry stops being
## relevant without being either won or lost, so no rewards land and no standing
## penalty is docked. Outgrowing an Act-0 tutorial step is not a broken promise.
##
## Both pools are swept. active_quests is the one that actually reaches act 8 —
## offer_tutorial_quest signs every Act-0 lesson, so a step whose
## predicate the player never satisfies sits in the ledger forever, survives
## save/load, and (via UIProgression._objective_rank, where any TUTORIAL entry
## outranks every arc quest) hijacks the objective banner and the spotlight for
## the rest of the run. story_offers is swept for symmetry — it is session-only,
## but one rule is better than two.
func _sweep_retired_quests() -> void:
	for quest_id in active_quests.keys():
		var quest = active_quests[quest_id]
		if _should_retire(quest):
			retire_quest(int(quest_id), "outgrown")

	var dropped_offers := false
	for offer_id in story_offers.keys():
		if _should_retire(story_offers[offer_id]):
			story_offers.erase(offer_id)
			dropped_offers = true
	if dropped_offers:
		active_quests_changed.emit()


func _should_retire(quest) -> bool:
	if not (quest is Dictionary):
		return false
	var preds := _retire_predicates_for(quest)
	if preds.is_empty():
		return false
	return _evaluate_quest_state_predicates(preds) >= QuestStateProjectionService.COMPLETION_THRESHOLD


## Authored retire_predicates win; a TUTORIAL step that authors none falls back to
## the owner's standing rule (2026-08-10): a step you walked past stops being a
## commitment once you are two acts clear of it.
##
## Resolved HERE, at evaluation time, rather than stamped onto the step dicts in
## _load_tutorial_arc(). The stamp only ever reached quests built by that loader,
## so every quest RESTORED FROM A SAVE written before the rule existed carried an
## empty retire_predicates and could never retire — and since any TUTORIAL entry
## outranks every arc quest in UIProgression._objective_rank, one stale Act-0 step
## hijacked the objective banner for the rest of that save's life. Caught by a
## literalist leg dropped at the Act-4 fork: the banner was still steering it back
## to the tutorial's biome instead of at the campaign's central choice.
func _retire_predicates_for(quest: Dictionary) -> Array:
	var authored = quest.get("retire_predicates", [])
	if authored is Array and not (authored as Array).is_empty():
		return authored as Array
	if str(quest.get("category", "")) == "TUTORIAL":
		return [{"type": "act_at_least", "value": TUTORIAL_RETIRE_ACT}]
	return []


## Retire a quest: it leaves the ledger because it stopped being relevant, not
## because it was completed or failed. Deliberately NOT fail_quest with a flag —
## fail_quest applies QuestRewards._standing_deltas_for_quest(quest, false), and
## docking the player debt for walking past a tutorial step they didn't need is
## precisely the kind of silent hindrance this codebase forbids.
func retire_quest(quest_id: int, reason: String = "outgrown") -> void:
	if not active_quests.has(quest_id):
		return
	var quest = active_quests[quest_id]
	quest["status"] = "retired"
	quest["retired_at"] = Time.get_ticks_msec()
	quest["retire_reason"] = reason

	active_quests.erase(quest_id)
	active_quests_changed.emit()


## smooth_and over a quest's state_predicates using the unified vocabulary. Empty → 0.0.
func _evaluate_quest_state_predicates(predicates: Array) -> float:
	if predicates.is_empty():
		return 0.0
	var farm = _get_active_farm()
	var scores: Array = []
	for pred in predicates:
		if not (pred is Dictionary):
			return 0.0
		scores.append(_quest_predicate_score(pred, farm))
	return QuestMath.smooth_and(scores)


## Integer-count predicate types — evaluated with QuestMath.count_gate so they fire
## exactly AT the authored count ("≥ 3" means 3, not 3 + width·atanh). Displays and
## physics must quote the same number.
# Integer counts fire AT the authored N. The bridge and loop counts used the
# centred soft_gate, so "fuse 1 bridge" scored 0.5 after the one fusion a
# bridge allows — The Fusion could never fire (dx3, 2026-11-11).
const COUNT_GATE_TYPES: Array[String] = [
	"berry_consumed_count_gte", "signature_size_gte", "atom_count_gte", "atom_diversity_gte",
	"bridge_built_gte", "bridge_braids_gte", "bridge_fused_gte",
]


## NAMED-biome resolver shared by the gauge/holonomy predicate arms: the biome
## from pred.biome, or null unless it carries a live quantum_computer.
func _pred_biome_qc(farm, pred: Dictionary):
	if farm == null or farm.grid == null:
		return null
	var b = farm.grid.get_biome(str(pred.get("biome", "")))
	if b == null or b.get("quantum_computer") == null:
		return null
	return b


## Public: the value the player must actually reach for `pred` to fire. soft_gate is only
## 0.5 at the stated `value`; it crosses FLAG_FIRE_THRESHOLD near value + width·atanh(2·t−1).
## Count gates fire at the authored value itself.
func predicate_fire_target(pred: Dictionary) -> float:
	var t := str(pred.get("type", ""))
	var w: float = _pred_width(pred, t)
	var center := float(pred.get("value", 0.0))
	if t in COUNT_GATE_TYPES:
		return center
	var target := QuestMath.fire_value(center, w, FLAG_FIRE_THRESHOLD)
	if t.ends_with("_lte"):
		# "at most" predicates fire BELOW center — mirror the soft_gate offset.
		return 2.0 * center - target
	return target


## Soft-gate width for a predicate: a per-instance `width` override (campaign-pacing knob)
## falling back to the per-type default in PREDICATE_SOFT_WIDTH, then to QuestMath's 0.05.
## Lets a single beat fire crisply (e.g. first_breath at the first incorporation) without
## moving the global width that other flags of the same type rely on.
func _pred_width(pred: Dictionary, t: String) -> float:
	return float(pred.get("width", PREDICATE_SOFT_WIDTH.get(t, 0.05)))


## Public: the width _pred_width would use for `pred` — PredicateGloss.formula reads this
## to print the actual soft-gate width alongside the target, instead of duplicating the
## per-instance-override → per-type-default → QuestMath-default fallback chain.
func predicate_width(pred: Dictionary) -> float:
	return _pred_width(pred, str(pred.get("type", "")))


## Public: true if `pred`'s type fires on QuestMath.count_gate (integer counts, exact-at-N)
## rather than plain soft_gate. PredicateGloss.formula uses this to label the formula.
func predicate_is_count_gate(pred: Dictionary) -> bool:
	return str(pred.get("type", "")) in COUNT_GATE_TYPES


func _signature_baseline_size(farm) -> int:
	# Lazily snapshot the seeded signature size the first time a farm is evaluated.
	# Evaluation is gated on farm.is_boot_finalized(), so the snapshot always sees
	# the scenario's seeded signature — never the pre-seed empty array.
	# Re-captured per farm INSTANCE: a restart builds a new farm, and carrying the
	# old run's baseline over would demand N re-incorporations before first_breath.
	var farm_id: int = farm.get_instance_id() if farm else 0
	if _signature_baseline < 0 or farm_id != _baseline_farm_id:
		_signature_baseline = farm.known_icons.size() if farm and "known_icons" in farm else 0
		_baseline_farm_id = farm_id
	return _signature_baseline


func _check_flag_predicate(pred: Dictionary, farm) -> float:
	## Returns a continuous confidence score in [0, 1] for each predicate type.
	## Structural predicates (flag set, biome exists) return 1.0 or 0.0 exactly.
	## Physics predicates use soft_gate so partial progress is visible.
	var kind := str(pred.get("type", ""))
	match kind:
		"act_at_least":
			# "am I this far into the campaign yet" — the general form of the
			# owner's ruling that Act-0 tutorial steps retire at act >= 2.
			# Structural (1.0/0.0, like story_flag_set): an act boundary is a
			# threshold you are on one side of, not a quantity to soft-gate.
			# StoryAtlas.current_act is THE act authority — deliberately the
			# contiguous-prefix reading, not max-fired-act, which once inflated
			# the Arc header.
			if farm == null:
				return 0.0
			return 1.0 if StoryAtlas.current_act(farm.story_flags_fired, get_all_story_flags()) >= int(pred.get("value", 0)) else 0.0
		"story_flag_set":
			# Fired is not enough when the parent still holds an unsigned
			# door. Parallel-dev leftover: first_harvest → village_stirs →
			# new_voices → woodlot_door all scored true in ONE evaluate pass
			# (Village is evolving at boot, the mill tutorial already paid
			# access 0.02), so a player who had just learned the loom got
			# mill + plant + lumber-yard offered at once and never found reap.
			return 1.0 if _story_flag_parent_resolved(str(pred.get("id", "")), farm) else 0.0
		"story_flag_any":
			# OR over a set of flags — the branch-choice predicate. Lets a
			# quest stay ACTIVE ("choose one door") until ANY alternative
			# fires, instead of instant-completing on an already-true gate
			# (five_doors' old state_predicates were satisfied the moment the
			# flag fired, so its fork guidance was claimed away untaught).
			for fid in pred.get("ids", []):
				if farm.story_flags_fired.has(str(fid)):
					return 1.0
			return 0.0
		"biome_evolving":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			return 1.0 if (biome != null and biome.get("quantum_computer") != null) else 0.0
		"icon_incorporated":
			# This word is on the deliberate incorporation ledger. Structural
			# 1/0. Ordered pair identity: the reversed pole order counts only
			# when it is not a word of its own (ProbeActions.same_word).
			var ina := str(pred.get("north", ""))
			var inb := str(pred.get("south", ""))
			for ic in farm.incorporated_icons:
				if ProbeActions.same_word(ic, ina, inb):
					return 1.0
			return 0.0
		"gate_sequence_contains":
			if QuestPlanting.is_gate(pred):
				if QuestPlanting.resolve(farm, pred).get("complete", false):
					return 1.0
				# A named objective is satisfied by its word in the signature.
				if pred.has("north"):
					return 0.0
			return _state_projection.evaluate_predicate(pred) if _state_projection else 0.0
		"home_biome_has_emoji":
			# A planted icon carrying this emoji stands in one of the player
			# faction's home biomes (governs). The milk win
			# (#123) rides it. Structural 1/0, read from the live registers.
			return 1.0 if StapleRescue.home_biome_with(farm, str(pred.get("emoji", ""))) != "" else 0.0
		"biome_explored":
			# Every plot of the biome is out of the fog (structural 1/0). Plots
			# already revealed stay revealed, so this only ever turns true.
			if farm.grid == null or not farm.grid.has_method("get_plot_biome_assignments"):
				return 0.0
			var want := str(pred.get("biome", ""))
			var seen := 0
			var a: Dictionary = farm.grid.get_plot_biome_assignments()
			# Only plots with a live register can be attended (the same set
			# Mass Attend and the guide walk see).
			var live := 0
			var wb = farm.grid.get_biome(want)
			if wb != null and wb.get("quantum_computer") != null and wb.quantum_computer.register_map != null:
				live = int(wb.quantum_computer.register_map.num_qubits)
			for pos in a:
				if str(a[pos]) != want or int(pos.x) >= live:
					continue
				if not farm.is_plot_revealed(pos):
					return 0.0
				seen += 1
			return 1.0 if seen > 0 else 0.0
		"berry_consumed_count_gte":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var count := float(biome.quantum_computer.berry_register.get_consumed_count())
			return QuestMath.count_gate(count, float(pred.get("value", 0)), PREDICATE_SOFT_WIDTH["berry_consumed_count_gte"], FLAG_FIRE_THRESHOLD)
		"berry_total_phase_gte":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var phase: float = biome.quantum_computer.berry_register.get_consumed_phase()
			return QuestMath.soft_gate(phase, float(pred.get("value", 0.0)), PREDICATE_SOFT_WIDTH["berry_total_phase_gte"])
		"contracts_kept_gte":
			# Market contracts kept (delivered) for a faction — the board loop
			# itself, counted, so a lesson can ask the player to run it.
			return 1.0 if count_since_offer(pred) >= int(pred.get("value", 1)) else 0.0
		"standing_gte":
			var standing = farm.faction_standings.get(str(pred.get("faction", "")))
			if standing == null:
				return 0.0
			var channel: String = str(pred.get("channel", "trust"))
			var current := float(standing.to_dict().get(channel, 0.0))
			# Per-predicate width matters here more than anywhere: standing accrues
			# in fixed contract-sized steps (+0.02 access per delivery), so the
			# default 0.05 width silently prices a 0.2 gate at ~2 extra deliveries.
			# Authors declare "width" to pin a gate to a delivery count.
			# N means N: plain soft_gate is 0.5 AT the authored value, so the
			# mill tutorial's access 0.02 left village_stirs stuck at ~84%
			# (smooth_and of 1,1,1,0.5) and Arc empty after the Wheel.
			var width := _pred_width(pred, "standing_gte")
			var center := float(pred.get("value", 0.0))
			return QuestMath.count_gate(current, center, width, FLAG_FIRE_THRESHOLD)
		"biome_state_gte":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var atom := str(pred.get("atom", ""))
			var reg = biome.quantum_computer.register_map
			if reg == null or not reg.coordinates.has(atom):
				return 0.0
			var coord: Dictionary = reg.coordinates[atom]
			var qubit := int(coord.get("qubit", -1))
			var pole := int(coord.get("pole", 0))
			if qubit < 0:
				return 0.0
			var snap: Dictionary = biome.viz_cache.get_snapshot(qubit)
			var marginal: float = float(snap.get("p1" if pole == 1 else "p0", 0.0))
			return QuestMath.soft_gate(marginal, float(pred.get("value", 0.0)))
		"biome_state_lte":
			# "At most" twin of biome_state_gte — score rises as the atom's marginal falls
			# BELOW value (e.g. draining 📜 below the ledger's autocatalytic threshold).
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var atom := str(pred.get("atom", ""))
			var reg = biome.quantum_computer.register_map
			if reg == null or not reg.coordinates.has(atom):
				return 0.0
			var coord: Dictionary = reg.coordinates[atom]
			var qubit := int(coord.get("qubit", -1))
			var pole := int(coord.get("pole", 0))
			if qubit < 0:
				return 0.0
			var snap: Dictionary = biome.viz_cache.get_snapshot(qubit)
			var marginal: float = float(snap.get("p1" if pole == 1 else "p0", 0.0))
			return QuestMath.soft_gate_inv(marginal, float(pred.get("value", 0.0)))
		"soul_purity_gte":
			# The player's OWN concept state: purity of the faction-alignment ρ — the
			# enclave's one open system (τ=300s decay pulls it toward the mixed state
			# unless choices keep renewing it; see Core/Documentation/glossary/enclave.md). Starts
			# maximally mixed (~1/n), so this can only fire through deliberate living.
			# Width 0.1: identity resolves gradually — the Arc tab should feel it coming.
			if not ("faction_density" in farm) or farm.faction_density == null \
					or not farm.faction_density.has_method("get_purity"):
				return 0.0
			return QuestMath.soft_gate(float(farm.faction_density.get_purity()),
					float(pred.get("value", 0.5)), 0.1)
		"bridge_built_gte":
			# What Connects: lifetime Majorana spans raised (farm-wide BridgeRegister).
			if not ("bridge_register" in farm) or farm.bridge_register == null:
				return 0.0
			return QuestMath.count_gate(float(farm.bridge_register.built_total),
					maxf(1.0, float(pred.get("value", 1))), 0.75)
		"bridge_braids_gte":
			# Lifetime braid operations — the Clifford alphabet, drilled.
			if not ("bridge_register" in farm) or farm.bridge_register == null:
				return 0.0
			return QuestMath.count_gate(float(farm.bridge_register.braids_total),
					maxf(1.0, float(pred.get("value", 1))), 1.0)
		"bridge_fused_gte":
			# Lifetime fusions — bridges read, collapsed, and spent.
			if not ("bridge_register" in farm) or farm.bridge_register == null:
				return 0.0
			return QuestMath.count_gate(float(farm.bridge_register.fused_total),
					maxf(1.0, float(pred.get("value", 1))), 0.75)
		"biome_frozen_loops_gte":
			# Closed Berry walks banked in the NAMED biome's record (a loop record
			# freezes when a tracked walk returns to its seed vertex having
			# enclosed real solid angle — What Connects, Machine 2).
			if farm.grid == null:
				return 0.0
			var loop_biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if loop_biome == null or loop_biome.get("quantum_computer") == null \
					or loop_biome.quantum_computer.berry_register == null:
				return 0.0
			return QuestMath.count_gate(float(loop_biome.quantum_computer.berry_register.frozen_loop_count()),
					maxf(1.0, float(pred.get("count", 1))), 0.75)
		"biome_loops_linked":
			# Two frozen loops in the NAMED biome whose mutual winding is nonzero —
			# the knot invariant (KnotRegister). Below two loops, halfway credit
			# per banked loop so the Arc tab shows the road.
			if farm.grid == null:
				return 0.0
			var knot_biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if knot_biome == null or knot_biome.get("quantum_computer") == null \
					or knot_biome.quantum_computer.berry_register == null:
				return 0.0
			var frozen: Array = knot_biome.quantum_computer.berry_register.frozen_loops()
			if frozen.size() < 2:
				return QuestMath.soft_gate(float(frozen.size()), 2.0, 0.75) * 0.5
			var winding := float(absi(KnotRegister.max_mutual_winding(frozen)))
			return QuestMath.soft_gate(winding, maxf(1.0, float(pred.get("value", 1))), 0.5)
		"biome_betti_gte":
			# Independent cycles in the NAMED biome's coupling graph — the count
			# of places gauge-invariant information can live (β₁ = E − V + C).
			var gauge_biome = _pred_biome_qc(farm, pred)
			if gauge_biome == null:
				return 0.0
			var gf = gauge_biome.quantum_computer.get_gauge_field()
			if gf == null:
				return 0.0
			return QuestMath.count_gate(float(gf.betti_1()), maxf(1.0, float(pred.get("count", 1))), 0.75)
		"biome_loop_closed_upstairs":
			# A stitched Berry walk in the NAMED biome whose S³ lift genuinely
			# closes (Ω ≡ 0 mod 4π — walk the loop again; the loose ends meet).
			# Partial credit below closure: how near the best lift's ends are.
			var up_biome = _pred_biome_qc(farm, pred)
			if up_biome == null or up_biome.quantum_computer.berry_register == null:
				return 0.0
			var up_records: Array = up_biome.quantum_computer.berry_register.frozen_loops()
			if up_records.is_empty():
				return 0.0
			if not KnotRegister.closed_lift_curves(up_records).is_empty():
				return 1.0
			var best_defect: float = PI
			for rec in up_records:
				best_defect = minf(best_defect, float(rec.get("fiber_defect", PI)))
			return 0.5 * clampf(1.0 - best_defect / PI, 0.0, 1.0)
		"biome_linking_valid":
			# Two genuinely-closed lifts on DISTINCT qubits in the NAMED biome —
			# the precondition under which gauss_linking stops refusing. Halfway
			# credit per closed curve so the Arc tab shows the road.
			var lk_biome = _pred_biome_qc(farm, pred)
			if lk_biome == null or lk_biome.quantum_computer.berry_register == null:
				return 0.0
			var closed: Array = KnotRegister.closed_lift_curves(
					lk_biome.quantum_computer.berry_register.frozen_loops())
			if closed.size() >= 2:
				var report: Dictionary = KnotRegister.linking_report(
						closed[0].get("points"), closed[1].get("points"))
				return 1.0 if report.get("valid", false) else 0.5
			return 0.5 * clampf(float(closed.size()) / 2.0, 0.0, 1.0)
		"biome_spectral_gap_gte":
			# "stable / strong attractor" — score rises as H's gap E₁−E₀ climbs above value.
			# Composition-intrinsic (set by which icons make up H), state-independent, conserved:
			# a wide gap = one dominant configuration the biome rigidly holds = a settled identity.
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			# Cached read (invalidated on H mutation) — the evaluators run every
			# flag tick and were paying a dim³ eigensolve each. Width honors a
			# per-flag override via _pred_width, same as the count gates —
			# PREDICATE_SOFT_WIDTH-direct made the Arc tab's printed fire point
			# (predicate_width-aware) disagree with the actual evaluator.
			var g_gte: float = float(biome.spectral_gap_now()) if biome.has_method("spectral_gap_now") \
					else float(biome.quantum_computer.get_hamiltonian_spectral_gap())
			if g_gte < 0.0:
				return 0.0  # unmeasurable (solver failure sentinel) is never satisfaction
			return QuestMath.soft_gate(g_gte, float(pred.get("value", 0.0)), _pred_width(pred, "biome_spectral_gap_gte"))
		"biome_spectral_gap_lte":
			# "chaotic / near-degenerate" — score rises as H's gap falls below value (competing
			# modes, no single rest configuration). The empire's restlessness is this, by composition.
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var g_lte: float = float(biome.spectral_gap_now()) if biome.has_method("spectral_gap_now") \
					else float(biome.quantum_computer.get_hamiltonian_spectral_gap())
			if g_lte < 0.0:
				return 0.0  # a broken solver must not read as "chaotic" and hand out the ending
			return QuestMath.soft_gate_inv(g_lte, float(pred.get("value", 0.0)), _pred_width(pred, "biome_spectral_gap_lte"))
		"biome_energy_variance_gte":
			# "restless / chaotic" — score rises as Var(H) = ⟨H²⟩−⟨H⟩² climbs above value.
			# Var(H) is the closed-native chaos measure (a broad energy superposition swings
			# the marginals wildly); conserved under evolution, set by the biome's composition.
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var v_gte: float = float(biome.quantum_computer.get_energy_variance())
			return QuestMath.soft_gate(v_gte, float(pred.get("value", 0.0)), PREDICATE_SOFT_WIDTH["biome_energy_variance_gte"])
		"biome_energy_variance_lte":
			# "settled / stable" — score rises as Var(H) falls below value (the state nears an
			# H-eigenstate: eternal stillness). The closed-native "stable attractor" goal.
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var v_lte: float = float(biome.quantum_computer.get_energy_variance())
			return QuestMath.soft_gate_inv(v_lte, float(pred.get("value", 0.0)), PREDICATE_SOFT_WIDTH["biome_energy_variance_lte"])
		"signature_size_gte":
			return QuestMath.count_gate(float(farm.known_icons.size()), float(pred.get("value", 0)), _pred_width(pred, "signature_size_gte"), FLAG_FIRE_THRESHOLD)
		"signature_growth_gte":
			# Growth of the signature PAST the seeded boot baseline — i.e. how many icons
			# the player has actually incorporated THIS run. The scenario's starting
			# signature (e.g. The Demos) is the baseline, so this reads 0 at boot and only
			# crosses on a real incorporation. This is what makes first_breath fire from a
			# human action instead of from the seeded start (#5).
			return QuestMath.soft_gate(float(maxi(0, farm.known_icons.size() - _signature_baseline_size(farm))), float(pred.get("value", 0)), _pred_width(pred, "signature_growth_gte"))
		"atom_count_gte":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			var count := float(biome.quantum_computer.register_map.coordinates.size())
			return QuestMath.count_gate(count, float(pred.get("value", 0)), PREDICATE_SOFT_WIDTH["atom_count_gte"], FLAG_FIRE_THRESHOLD)
		"atom_in_biome":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or biome.get("quantum_computer") == null:
				return 0.0
			return 1.0 if biome.quantum_computer.register_map.coordinates.has(str(pred.get("atom", ""))) else 0.0
		"atom_diversity_gte":
			# Distinct atom emojis across ALL loaded biomes — rewards spreading a varied
			# ecology over the island's biome slots, not over-stuffing one biome (which the
			# per-biome plot cap forbids anyway). Union of every biome's register coordinates.
			if farm.grid == null:
				return 0.0
			var seen: Dictionary = {}
			for bname in farm.grid.get_biome_names():
				var b = farm.grid.get_biome(str(bname))
				if b == null or b.get("quantum_computer") == null or b.quantum_computer.register_map == null:
					continue
				for atom in b.quantum_computer.register_map.coordinates.keys():
					seen[str(atom)] = true
			return QuestMath.count_gate(float(seen.size()), float(pred.get("value", 0)), PREDICATE_SOFT_WIDTH["atom_diversity_gte"], FLAG_FIRE_THRESHOLD)
		"biome_attractor_emoji_gte":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or not biome.has_method("get_attractor_state"):
				return 0.0
			var attractor: Dictionary = biome.get_attractor_state()
			return QuestMath.soft_gate(attractor.get(str(pred.get("emoji", "")), 0.0),
					float(pred.get("value", 0.5)))
		"biome_eigenvalue_gap_gte":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or not biome.has_method("get_attractor_state"):
				return 0.0
			var attractor: Dictionary = biome.get_attractor_state()
			return QuestMath.soft_gate(attractor.get("eigenvalue_gap", 0.0),
					float(pred.get("value", 0.15)), PREDICATE_SOFT_WIDTH["biome_eigenvalue_gap_gte"])
		"biome_purity_trending":
			if farm.grid == null:
				return 0.0
			var biome = farm.grid.get_biome(str(pred.get("biome", "")))
			if biome == null or not biome.has_method("predict_purity"):
				return 0.0
			var steps := int(pred.get("steps", 5))
			# Score proportional to how strongly purity is trending upward.
			# Requires a ~1% positive trend to score 0.5; flat = ~0.4.
			var trend: float = biome.predict_purity(steps) - biome.get_purity()
			return QuestMath.soft_gate(trend, 0.01, 0.02)
		_:
			# Not every flag-vocabulary type has an arm here: gate_sequence_contains /
			# gate_order (and future observable/history types) are OWNED by the
			# state-projection service. Returning 0.0 silently zeroed them — a flag
			# gating on "a spark in the gate sequence" could never fire even though
			# the history recorded it. Delegate; the service's own default is 0.0.
			if _state_projection:
				return _state_projection.evaluate_predicate(pred)
			return 0.0


## Public: all loaded story flags (for Arc tab and tooling).
func get_all_story_flags() -> Array:
	return _story_flags


## Public: score a single predicate against the active farm. Score is in [0,1];
## ≥ FLAG_FIRE_THRESHOLD on combined `smooth_and` over a flag's predicates is
## what triggers a fire. Used by C-surface Arc tab to show progress.
func evaluate_predicate_score(pred: Dictionary) -> float:
	var farm = _get_active_farm()
	if farm == null or not (pred is Dictionary):
		return 0.0
	return _check_flag_predicate(pred, farm)


## Public: combined `smooth_and` score for a whole flag's predicates.
func evaluate_flag_score(flag: Dictionary) -> float:
	var farm = _get_active_farm()
	if farm == null:
		return 0.0
	var preds = flag.get("predicates", [])
	if not (preds is Array):
		return 0.0
	return _evaluate_flag_predicates(preds, farm)


func _fire_story_flag(flag: Dictionary, farm) -> void:
	var flag_id := str(flag.get("id", ""))
	if flag_id == "" or farm.story_flags_fired.has(flag_id):
		return

	# Record the fired frame — all downstream (beat, grants, quest, density) handled by StoryEngine.
	farm.story_flags_fired[flag_id] = Engine.get_physics_frames()

	# Remove from unfired list before emitting so predicate evaluation sees the flag as fired.
	_unfired_flags.erase(flag)

	story_flag_fired.emit(flag_id, flag)

	# A door beat seats its word in the graph that holds the place it opens.
	if farm.has_method("seat_due_doors"):
		farm.seat_due_doors()

	if _verbose:
		_verbose.info("quest", "📖", "Story flag fired: %s (act %d)" % [flag_id, int(flag.get("act", 0))])


## Non-expiring offer injected by StoryEngine when a story flag fires.
## All fields from quest_def are merged in; caller owns enrichment (attractor snap, etc.).
func offer_story_quest(quest_def: Dictionary, source_flag: String) -> int:
	if quest_def.is_empty():
		return -1
	var quest_id := next_quest_id
	next_quest_id += 1
	var q := QuestPipeline.from_story_def(quest_def, source_flag, quest_id)
	story_offers[quest_id] = q
	if not _announced_offers.has(quest_id):
		_announced_offers[quest_id] = true
		quest_offered.emit(q)
	# A story charge is taken as it is offered; only a branch beat waits.
	if _signs_itself(q):
		accept_quest(q)
	return quest_id


## Offer a tutorial-chain quest (Act-0 onboarding). Parallel to offer_story_quest; routes through
## the pipeline's tutorial source. Used by _offer_next_lesson.
func offer_tutorial_quest(quest_def: Dictionary) -> int:
	if quest_def.is_empty():
		return -1
	var quest_id := next_quest_id
	next_quest_id += 1
	var q := QuestPipeline.from_tutorial_def(quest_def, quest_id)
	q["state_predicates"] = _stamp_baselines(q.get("state_predicates", []))
	story_offers[quest_id] = q
	if not _announced_offers.has(quest_id):
		_announced_offers[quest_id] = true
		quest_offered.emit(q)
	# A lesson is a charge like any story beat: it signs itself.
	if _signs_itself(q):
		accept_quest(q)
	return quest_id


## Story charges (lessons, arc quests, story beats) sign themselves. A market
## deal waits for the player, and so does a beat that is one branch of a choice:
## the difference is data on the beat (`branch_group`).
func _signs_itself(quest: Dictionary) -> bool:
	return _is_story_charge(quest) \
			and str(_story_flag_by_id(str(quest.get("source_flag", ""))).get("branch_group", "")) == ""


## Story charges pay themselves when their predicates fill the bar. A branch
## beat pays itself too once taken: claiming was never the choice.
func _pays_itself(quest: Dictionary) -> bool:
	if not _is_story_charge(quest):
		return false
	var preds = quest.get("state_predicates", [])
	return preds is Array and not preds.is_empty()


func _is_story_charge(quest: Dictionary) -> bool:
	if int(quest.get("market_offer_id", -1)) >= 0:
		return false
	var cat := str(quest.get("category", ""))
	return cat == "TUTORIAL" or cat == "ARC" or str(quest.get("source", "")) == Quest.SOURCE_STORY


func signs_itself(quest: Dictionary) -> bool:
	return _signs_itself(quest)


## Public face of self-payment. PlayerEventBridge keeps "ready to claim" advice
## off charges that claim themselves; commitment_quests() excludes them.
func pays_itself(quest: Dictionary) -> bool:
	return _pays_itself(quest)


## Ready toasts and the C board stay quiet for anything that claims itself:
## the 1D lane's predicate steps, and handshake arcs (Accept is the beat).
func silent_auto_claims(quest: Dictionary) -> bool:
	return _pays_itself(quest) or _handshake_auto_claims(quest)


## Pair-less story/arc with no delivery ask whose predicates are empty or
## already true. Parallel-dev leftover: the Wheel asked for the same reap
## first_harvest had just spent, then sat READY on C. Accept is the handshake.
func _handshake_auto_claims(quest: Dictionary) -> bool:
	var src := str(quest.get("source", ""))
	var cat := str(quest.get("category", ""))
	if src != Quest.SOURCE_STORY and cat != "ARC":
		return false
	if str(quest.get("resource", "")).strip_edges() != "":
		return false
	if str(quest.get("reward_north", "")).strip_edges() != "" \
			or str(quest.get("reward_south", "")).strip_edges() != "":
		return false
	# Watch It Fade is work you complete by losing. Leftover mixed GildedRot
	# scored the preds on Accept and handshake-claimed "nothing more on this
	# door" before Superpose / wait / berry. Never handshake the_gray while
	# the door is still the mill. After watching_keeps, leftover teaching
	# remashes Fast-Fwd for a session watermark. Handshake. Humans do not
	# mash hundreds of F.
	var src_flag := str(quest.get("source_flag", "")).strip_edges()
	if src_flag == "the_gray":
		return flag_door_is_resolved("the_gray")
	# Accept is the whole beat only when the beat asks for nothing. A beat
	# with an objective is the player's work: its predicates mark it ready
	# (the ordinary sweep) and the player claims it on Charge. This used to
	# also handshake any beat whose source_flag had fired — and every story
	# beat's source_flag is its own trigger, already fired when offered — so
	# ~15 beats from Act 1 to the ending (planting, charting, the standing
	# gates, the fork, island_free) claimed themselves on Accept.
	var preds = quest.get("state_predicates", [])
	return not (preds is Array) or preds.is_empty()


## Leftover teaching that still asks for a field season. FLAG fire on the
## parent Chart must not skip berry / fade / an unscored reap.
func _leftover_still_field_work(quest: Dictionary) -> bool:
	var preds = quest.get("state_predicates", [])
	if not (preds is Array):
		return false
	for p in preds:
		if not (p is Dictionary):
			continue
		var t := str(p.get("type", "")).strip_edges()
		if t == "berry_consumed_count_gte" or t == "berry_total_phase_gte":
			return true
		if t == "coherence_fell":
			return true
		if t == "gate_order":
			return true
		if t == "gate_sequence_contains":
			var g := str(p.get("gate", "")).strip_edges().to_lower()
			if g == "reap" and evaluate_predicate_score(p) < 0.85:
				return true
	return false


## The quests that belong on the C board's Commitments tab (and the HUD
## ContractChip): the market contracts the player holds to FILL. Story charges
## are held on the Arc and pay themselves. Insertion order is preserved.
func commitment_quests() -> Array:
	var out: Array = []
	for q in active_quests.values():
		if q is Dictionary and not _pays_itself(q) and is_market_hold(q):
			out.append(q)
	return out


## Held work splits by where it came from (UI/Core/SurfaceRooms.gd): a market
## hold is a contract taken on a board (C → Commitments); a charge hold is a
## story charge, lessons included (X → Charge).
func is_charge_hold(q: Dictionary) -> bool:
	if str(q.get("category", "")) == "TUTORIAL":
		return true
	return str(q.get("category", "")) == "ARC" or str(q.get("source", "")) == "story" \
			or str(q.get("source_flag", "")) != ""


func is_market_hold(q: Dictionary) -> bool:
	return not is_charge_hold(q)


## Signed story beats, the newest act first (the one the story is on now),
## ready ones ahead of the rest within an act. X → Charge lists these.
func charge_quests() -> Array:
	var out: Array = []
	for q in active_quests.values():
		if q is Dictionary and is_charge_hold(q):
			out.append(q)
	var now_act := _furthest_fired_story_act()
	out.sort_custom(func(a, b):
		var aa := absi(_story_act_of(a) - now_act)
		var bb := absi(_story_act_of(b) - now_act)
		if aa != bb:
			return aa < bb
		var ar := str(a.get("status", "")) == "ready"
		var br := str(b.get("status", "")) == "ready"
		if ar != br:
			return ar
		return int(a.get("id", 0)) < int(b.get("id", 0)))
	return out


func _story_act_of(q: Dictionary) -> int:
	var fid := str(q.get("source_flag", ""))
	for f in _story_flags:
		if f is Dictionary and str(f.get("id", "")) == fid:
			return int(f.get("act", 0))
	return 0


## Fired flag ids: every flag the last refresh did not leave unfired.
func _fired_flags() -> Dictionary:
	var unfired := {}
	for f in _unfired_flags:
		if f is Dictionary:
			unfired[str(f.get("id", ""))] = true
	var out := {}
	for f in _story_flags:
		if f is Dictionary and not unfired.has(str(f.get("id", ""))):
			out[str(f.get("id", ""))] = true
	return out


## The highest act among story flags that have fired.
func _furthest_fired_story_act() -> int:
	var best := 0
	var fired: Dictionary = _fired_flags()
	for f in _story_flags:
		if f is Dictionary and fired.has(str(f.get("id", ""))):
			best = maxi(best, int(f.get("act", 0)))
	return best


## True if any story or active quest has source_flag == flag_id (for save/load restore check).
func has_quest_for_flag(flag_id: String) -> bool:
	for q in story_offers.values():
		if q.get("source_flag") == flag_id:
			return true
	for q in active_quests.values():
		if q.get("source_flag") == flag_id:
			return true
	return false


func _get_gsm():
	return get_node_or_null("/root/GameStateManager")


func _get_active_farm():
	var gsm = _get_gsm()
	if gsm and gsm.has_method("get_active_farm"):
		return gsm.get_active_farm()
	return null


func _get_signature_emojis() -> Array:
	# Get player-known emojis (farm-owned preferred).
	var gsm = _get_gsm()
	if gsm and gsm.player_progress:
		return gsm.player_progress.get_signature_emojis()
	return []


func _discover_icon(north: String, south: String) -> bool:
	# Grant an icon to the player (farm-owned preferred).

	# Returns true if signature was newly discovered, false if already known.
	var gsm = _get_gsm()
	var active_farm = gsm.get_active_farm() if gsm and gsm.has_method("get_active_farm") else null
	if active_farm and active_farm.has_method("discover_icon"):
		return active_farm.discover_icon(north, south)
	elif gsm and gsm.player_progress:
		return gsm.player_progress.discover_icon(north, south)
	return false


func _grant_resource_rewards(reward, faction_name: String) -> Dictionary:
	# Grant resource rewards to economy and return granted payload.
	var granted: Dictionary = {}
	if reward == null:
		return granted
	var rewards = reward.resource_rewards
	if not (rewards is Dictionary) or rewards.is_empty():
		return granted
	if economy == null:
		push_warning("QuestManager: economy not connected, cannot grant resource rewards")
		return granted

	var source = "quest_reward:%s" % faction_name.replace(" ", "_").to_lower()
	for emoji in rewards.keys():
		var amount = int(rewards.get(emoji, 0))
		if amount <= 0:
			continue
		economy.add_resource(emoji, amount, source)
		granted[emoji] = amount

	return granted


func _grant_icon_rewards(reward, faction_name: String) -> void:
	# Grant icon rewards and emit discovery signals.
	if reward == null:
		return

	# Paired signature is preferred (north/south axis)
	for pair in reward.learned_pairs:
		var north = pair.get("north", "")
		var south = pair.get("south", "")
		if north == "" or south == "":
			continue
		var was_new = _discover_icon(north, south)
		if was_new:
			icon_learned.emit(north, south, faction_name)
			# The Millwright's lesson word takes a seat in the home country (the root) too.
			var seat_farm = _get_active_farm()
			if faction_name == "Millwright's Union" and seat_farm != null \
					and seat_farm.get("instrument") != null \
					and seat_farm.get("world_tree") != null \
					and seat_farm.instrument.has_method("seat_icon"):
				seat_farm.instrument.seat_icon(seat_farm.world_tree.root_name(), str(north), str(south))
			if _verbose:
				_verbose.info("quest", "📖", "%s taught you: %s/%s axis" % [faction_name, north, south])
		else:
			if _verbose:
				_verbose.debug("quest", "📖", "%s tried to teach %s/%s but you already know it" % [faction_name, north, south])


func _build_reward_payload(reward, granted_resources: Dictionary) -> Dictionary:
	# Convert reward object to plain dictionary for UI/signals.
	var payload: Dictionary = {
		"resource_rewards": granted_resources.duplicate(true),
		"learned_emojis": [],
		"learned_pairs": [],
		"bonus_multiplier": 1.0,
		"money_amount": 0
	}
	if reward == null:
		return payload
	payload["learned_emojis"] = reward.learned_emojis.duplicate()
	payload["learned_pairs"] = reward.learned_pairs.duplicate(true)
	payload["bonus_multiplier"] = reward.bonus_multiplier
	payload["money_amount"] = reward.money_amount
	return payload


func offer_all_faction_quests(biome) -> Array:
	# Generate quests for the current biome.

	# Quests come from the canonical MarketLattice: it reads the current mythos
	# substrate (faction density, principal mode, biome admitted factions,
	# player economy) and proposes bids that QuestManager wraps into the lifecycle.

	var quests: Array = []

	var now_ms: int = Time.get_ticks_msec()
	var player_icons := _get_signature_emojis()
	var seen_pairs: Dictionary = {}
	for quest in _offer_from_market_lattice(biome):
		if not _is_valid_offer_with_icons(quest, player_icons):
			continue
		var pk: String = "%s|%s" % [quest.get("reward_north", ""), quest.get("reward_south", "")]
		if pk != "|" and seen_pairs.has(pk):
			continue
		seen_pairs[pk] = true
		quest["id"] = next_quest_id
		next_quest_id += 1
		quest["offered_at"] = now_ms
		quests.append(quest)
		if not _announced_offers.has(quest["id"]):
			_announced_offers[quest["id"]] = true
			quest_offered.emit(quest)

	# One physics-derived quantum quest alongside the deliveries — a curriculum
	# ladder, closed-safe and deterministic. The companion faction is the offer
	# pool's MOST RESONANT voice (highest alignment with this biome's state), and
	# rung 1's flavor is personality-typed (QUEST_SYSTEM_PLAN stage 3): the
	# faction's operator taste (calculate_operator_weights over its 12 axial bits)
	# picks amplitude (push a population — material/direct factions) vs coherence
	# (superpose — mystical ones), the other flavor as fallback.
	#   rung 1 (amplitude | coherence): learn to steer marginals / to superpose.
	#   rung 2 (entanglement): once rung 1 is mastered (returns {}), ask for
	#   correlation — max pairwise MI via the standard SHAPE_ACHIEVE tracker.
	# Never two at once: quest volume stays constant as the player climbs.
	var resonance := _compute_faction_resonance(quests, biome)
	if not quests.is_empty():
		var obs := get_biome_observables(biome)
		var coh := float(obs.get("coherence", 0.0))
		var fac := _most_resonant_faction(quests, resonance)
		var bn := str(quests[0].get("biome_name", quests[0].get("biome", "")))
		var weights := _operator_weights_for(fac)
		# Rung-1 flavors in the faction's taste order (amplitude = grow a
		# population, coherence = superpose, ratio = commit a contested pair,
		# multi = hold two threads at once); unknown factions keep the original
		# coherence-first curriculum.
		var flavor_order: Array = ["coherence", "amplitude", "ratio", "multi"]
		if not weights.is_empty():
			flavor_order = ["amplitude", "coherence", "ratio", "multi"]
			flavor_order.sort_custom(func(x, y): return float(weights.get(x, 0.0)) > float(weights.get(y, 0.0)))
		var qq := {}
		# Wet country leads with its signature ask: WARD the biome against the
		# Bath (PREVENT_DECOHERENCE). Only where the ground is open — on closed
		# ground purity ≡ 1 and a ward would be a lie.
		var ward_qc = biome.get("quantum_computer")
		if ward_qc != null and ward_qc.has_method("is_open_here") and ward_qc.is_open_here():
			qq = QuestPipeline.suggest_ward_quest(bn, fac, float(obs.get("purity", 1.0)), next_quest_id)
		for flavor in flavor_order:
			if not qq.is_empty():
				break
			match str(flavor):
				"amplitude":
					qq = _suggest_amplitude_for(biome, bn, fac)
				"coherence":
					qq = QuestPipeline.suggest_quantum_quest(bn, fac, coh, next_quest_id)
				"ratio":
					qq = _suggest_ratio_for(biome, bn, fac)
				"multi":
					qq = _suggest_multi_for(biome, bn, fac, coh)
		if qq.is_empty():
			var max_mi := float(obs.get("max_mutual_information", -1.0))
			var nq: int = 0
			var qc = biome.get("quantum_computer")
			if qc != null and qc.register_map != null:
				nq = qc.register_map.num_qubits
			qq = QuestPipeline.suggest_entanglement_quest(bn, fac, max_mi, nq, next_quest_id)
		if not qq.is_empty():
			next_quest_id += 1
			qq["offered_at"] = now_ms
			quests.append(qq)
			if not _announced_offers.has(qq["id"]):
				_announced_offers[qq["id"]] = true
				quest_offered.emit(qq)

	_stamp_faction_resonance(quests, resonance)
	return quests


## QUEST_SYSTEM_PLAN pipeline stage 2 — "parameterize(faction, biome)" — wired at
## last: every offer carries the faction's live RESONANCE with the biome, i.e.
## FactionStateMatcher.compute_alignment of the faction's 12 axial bits against
## the biome's quantum observables (purity/entropy/coherence/shape/scale/dynamics).
## In the enclave purity and entropy are pinned (1, 0) — canon, not accident:
## order-loving factions are at home everywhere inside the walls; entropy-loving
## ones stay restless until Act 2 opens the webway. Rewards remain canonical
## (earnest-economy principle); resonance shapes voice + companion selection only.
## Returns {faction_name: {alignment, prefs}} for the offer pool's factions.
func _compute_faction_resonance(quests: Array, biome) -> Dictionary:
	var cache: Dictionary = {}
	if quests.is_empty() or biome == null:
		return cache
	var obs = FactionStateMatcher.extract_observables(null, biome)
	var registry = FactionRegistry.get_shared()
	if registry == null:
		return cache
	for quest in quests:
		if not (quest is Dictionary):
			continue
		var fname := str(quest.get("faction", ""))
		if fname == "" or cache.has(fname):
			continue
		var entry := {"alignment": -1.0, "prefs": "", "axiom_rows": []}
		var fac = registry.get_by_name(fname)
		if fac != null and fac.has_method("get_axial_bits"):
			var bits := Array(fac.get_axial_bits())
			entry["alignment"] = FactionStateMatcher.compute_alignment(bits, obs)
			entry["prefs"] = FactionStateMatcher.describe_preferences(bits)
			# The scalar's own terms (explain_alignment): stamped beside it so
			# the board can say WHICH axiom sings and which grates — same
			# moment-in-time truth as the alignment number itself.
			entry["axiom_rows"] = FactionStateMatcher.explain_alignment(bits, obs)
		cache[fname] = entry
	return cache


## Stamp computed resonance onto every offer whose faction is in the cache.
func _stamp_faction_resonance(quests: Array, resonance: Dictionary) -> void:
	for quest in quests:
		if not (quest is Dictionary):
			continue
		var e: Dictionary = resonance.get(str(quest.get("faction", "")), {})
		if not e.is_empty() and float(e.get("alignment", -1.0)) >= 0.0:
			quest["faction_alignment"] = float(e["alignment"])
			quest["faction_preferences"] = str(e["prefs"])
			quest["faction_axiom_rows"] = e.get("axiom_rows", [])


## The offer pool's most biome-resonant faction — it gets to voice the quantum
## companion quest. Falls back to the first offer's faction when resonance is
## unknown (no registry, no bits).
func _most_resonant_faction(quests: Array, resonance: Dictionary) -> String:
	var fac := str(quests[0].get("faction", "")) if not quests.is_empty() else ""
	var best := -1.0
	for q in quests:
		if not (q is Dictionary):
			continue
		var f := str(q.get("faction", ""))
		var a := float(resonance.get(f, {}).get("alignment", -1.0))
		if a > best:
			best = a
			fac = f
	return fac


## The faction's operator taste (QUEST_SYSTEM_PLAN stage 3): Born-rule weights
## over quest structures (amplitude/coherence/ratio/multi) from its 12 axial
## bits. Unknown faction → {} (caller treats as no preference).
func _operator_weights_for(faction_name: String) -> Dictionary:
	var registry = FactionRegistry.get_shared()
	var fac = registry.get_by_name(faction_name) if registry != null else null
	if fac == null or not fac.has_method("get_axial_bits"):
		return {}
	return FactionStateMatcher.calculate_operator_weights(Array(fac.get_axial_bits()))


## Amplitude-ask assembly: among the atoms this faction speaks (its cloud) that
## live in the biome's register, pick the one with the most headroom (lowest
## population) and build the quest. {} when the faction speaks nothing here or
## everything it speaks is already high — the ladder then falls to coherence.
func _suggest_amplitude_for(biome, biome_name: String, faction_name: String) -> Dictionary:
	var qc = biome.get("quantum_computer")
	if qc == null or qc.register_map == null or not qc.has_method("get_population"):
		return {}
	var registry = FactionRegistry.get_shared()
	var fac = registry.get_by_name(faction_name) if registry != null else null
	if fac == null or not ("cloud" in fac) or not (fac.cloud is Array):
		return {}
	var best_atom := ""
	var best_m := 1.0
	for e in fac.cloud:
		var atom := str(e)
		if not qc.register_map.coordinates.has(atom):
			continue
		var m := float(qc.get_population(atom))
		if m < best_m:
			best_m = m
			best_atom = atom
	return QuestPipeline.suggest_amplitude_quest(biome_name, faction_name, best_atom, best_m, next_quest_id)


## Ratio-ask assembly: among the atoms this faction speaks that live in the
## biome's register, find the most CONTESTED pair (populations nearest even)
## and ask to commit it — atom A oriented as the current leader. {} when the
## faction speaks fewer than two atoms here or every pair is already decided
## (suggest_ratio_quest declines balances ≥ 0.62).
func _suggest_ratio_for(biome, biome_name: String, faction_name: String) -> Dictionary:
	var qc = biome.get("quantum_computer")
	if qc == null or qc.register_map == null or not qc.has_method("get_population"):
		return {}
	var registry = FactionRegistry.get_shared()
	var fac = registry.get_by_name(faction_name) if registry != null else null
	if fac == null or not ("cloud" in fac) or not (fac.cloud is Array):
		return {}
	var present: Array = []
	for e in fac.cloud:
		var atom := str(e)
		if qc.register_map.coordinates.has(atom):
			present.append(atom)
	if present.size() < 2:
		return {}
	var best_a := ""
	var best_b := ""
	var best_bal := -1.0
	var best_dist := 1.0
	for i in range(present.size()):
		for j in range(i + 1, present.size()):
			var pa := float(qc.get_population(present[i]))
			var pb := float(qc.get_population(present[j]))
			if pa + pb <= 1e-9:
				continue
			var bal := pa / (pa + pb)
			var dist := absf(bal - 0.5)
			if dist < best_dist:
				best_dist = dist
				best_a = present[i] if bal >= 0.5 else present[j]
				best_b = present[j] if bal >= 0.5 else present[i]
				best_bal = maxf(bal, 1.0 - bal)
	return QuestPipeline.suggest_ratio_quest(biome_name, faction_name, best_a, best_b, best_bal, next_quest_id)


## Multi-ask assembly (prismatic factions): same headroom pick as the amplitude
## ask, composed with the biome's live coherence into a two-thread quest.
func _suggest_multi_for(biome, biome_name: String, faction_name: String, coherence: float) -> Dictionary:
	var qc = biome.get("quantum_computer")
	if qc == null or qc.register_map == null or not qc.has_method("get_population"):
		return {}
	var registry = FactionRegistry.get_shared()
	var fac = registry.get_by_name(faction_name) if registry != null else null
	if fac == null or not ("cloud" in fac) or not (fac.cloud is Array):
		return {}
	var best_atom := ""
	var best_m := 1.0
	for e in fac.cloud:
		var atom := str(e)
		if not qc.register_map.coordinates.has(atom):
			continue
		var m := float(qc.get_population(atom))
		if m < best_m:
			best_m = m
			best_atom = atom
	return QuestPipeline.suggest_multi_quest(biome_name, faction_name, coherence, best_atom, best_m, next_quest_id)


func record_quantum_action(action_name: String, payload: Dictionary = {}) -> void:
	if not _state_projection:
		return
	_state_projection.record_action(action_name, payload)
	# Ace Fast-Fwd is a player wait: the Bath drinks during skip. Witness
	# coherence so watermark / coherence_fell see the skip, not only later ticks.
	if action_name == "time_skip" \
			and current_biome != null and is_instance_valid(current_biome):
		var dt := float(payload.get("delta", 0.0)) * float(payload.get("phrames", 0))
		_state_projection.observe_biome(current_biome, dt)


func get_state_projection_snapshot() -> Dictionary:
	if not _state_projection:
		return {}
	return _state_projection.get_snapshot()


func _is_valid_offer_with_icons(quest: Dictionary, player_icons: Array) -> bool:
	# Reject broken offers using pre-fetched player signature (avoids GSM walk).
	if quest.is_empty():
		return false
	var quest_type = quest.get("type", QuestTypes.Type.DELIVERY)
	if quest_type == QuestTypes.Type.DELIVERY:
		var resource = quest.get("resource", "")
		var quantity = quest.get("quantity", 0)
		if resource == "" or quantity <= 0:
			return false

	var north = quest.get("reward_north", "")
	var south = quest.get("reward_south", "")
	var has_icon_axis = (north != "" and south != "")
	var has_no_icon = (north == "" and south == "")
	if not has_icon_axis and not has_no_icon:
		return false
	if has_icon_axis and (north in player_icons or south in player_icons):
		return false
	return true


func get_biome_observables(biome) -> Dictionary:
	# Get current biome quantum observables for UI display
	var obs = FactionStateMatcher.extract_observables(null, biome)

	# Entanglement observable: max pairwise MI in bits (Bell = 2.0). Native cache
	# only — the GDScript fallback re-eigensolves per pair, too hot for trackers
	# that poll every physics frame. −1.0 = unknown (no cache), which the
	# _is_known_observable_value guard (>= 0) filters, so SHAPE quests on this
	# observable idle honestly instead of reading "zero entanglement".
	var max_mi := -1.0
	var qc = biome.get("quantum_computer")
	if qc != null and qc.has_method("get_cached_max_mutual_information"):
		max_mi = float(qc.get_cached_max_mutual_information())

	var out := {
		"purity": obs.purity,
		"entropy": obs.entropy,
		"coherence": obs.coherence,
		"max_mutual_information": max_mi,
		"distribution_shape": obs.distribution_shape,
		"scale": obs.scale,
		"dynamics": obs.dynamics,
		"description": FactionStateMatcher.describe_observables(obs),
	}
	# Per-atom population observables ("population:🌾") — the amplitude quest
	# family (SHAPE_ACHIEVE) reads these; cheap diagonal sums at tracker rate.
	if qc != null and qc.register_map != null and qc.has_method("get_population"):
		for atom in qc.register_map.coordinates.keys():
			out["population:%s" % str(atom)] = float(qc.get_population(str(atom)))
	return out


func _get_global_icon_map() -> Dictionary:
	var gsm = _get_gsm()
	var active_farm = gsm.get_active_farm() if gsm and gsm.has_method("get_active_farm") else null
	if active_farm and "biome_evolution_batcher" in active_farm:
		var batcher = active_farm.biome_evolution_batcher
		if batcher:
			var icon_map = batcher.get_global_icon_map()
			if icon_map is Dictionary:
				return icon_map
	return {}


## Hands. Six is one number: six faces of a block, six keys of the ring, six hands. Each
## undelivered piece of a held deal takes one (a delivered piece frees its hand at once).
## Enforced where deals are accepted (accept_quest), not by the board.
const HANDS_MAX: int = 6

## Why the LAST accept_quest refused, in numbers. Read by QuestBoard for its toast.
var last_accept_error: String = ""


func hands_held() -> int:
	var n := 0
	for q in commitment_quests():
		if q is Dictionary:
			n += Deal.hands_needed(q)
	return n


func hands_free() -> int:
	return maxi(0, HANDS_MAX - hands_held())


func accept_quest(quest_data: Dictionary) -> bool:
	# Accept an offered quest

	# Args:
	# quest_data: Quest with "id" field

	# Returns:
	# true if accepted, false if invalid
	if not quest_data.has("id"):
		push_error("Cannot accept quest: missing ID")
		return false

	var quest_id = quest_data["id"]

	last_accept_error = ""
	if active_quests.has(quest_id):
		push_warning("Quest %d already active" % quest_id)
		last_accept_error = "already accepted"
		return false
	# Hands: each undelivered piece of a deal holds one. A deal whose pieces exceed
	# the free hands is refused whole, with the numbers.
	if Deal.is_deal(quest_data):
		var need := Deal.hands_needed(quest_data)
		var held := hands_held()
		if need > HANDS_MAX - held:
			last_accept_error = "needs %d hand%s, %d free (holding %d of %d)" % [
				need, "" if need == 1 else "s", maxi(0, HANDS_MAX - held), held, HANDS_MAX]
			return false
	if story_offers.has(quest_id):
		story_offers.erase(quest_id)

	# Update status
	quest_data["status"] = "active"
	quest_data["accepted_at"] = Time.get_ticks_msec()
	# A live market offer is held now: the dict carries the quote it was
	# accepted at (the locked one, if locked), the lattice stops requoting it,
	# and its lock slot frees.
	quest_data.erase("locked")
	quest_data.erase("lock_seconds_left")
	quest_data.erase("live_ask")
	quest_data.erase("quote_moved")
	if quest_data.has("market_offer_id"):
		var lat = _get_farm_market_lattice()
		if lat != null and lat.has_method("mark_held"):
			lat.mark_held(int(quest_data["market_offer_id"]))

	# Store
	active_quests[quest_id] = quest_data

	quest_accepted.emit(quest_id)
	active_quests_changed.emit()
	# Handshake arcs (Wheel, and any pair-less already-true leftover):
	# Accept IS the beat. Do not park a ready stall on C for work the
	# player has already done.
	if _handshake_auto_claims(quest_data):
		mark_quest_ready(quest_id, "handshake")
	return true

# =============================================================================
# QUEST COMPLETION
# =============================================================================

func _finalize_quest_completion(quest_id: int, quest: Dictionary, reward, granted_resources: Dictionary) -> void:
	# Stamp completion fields, move quest to completed list, emit signals.
	quest["status"] = "completed"
	quest["completed_at"] = Time.get_ticks_msec()
	quest["reward"] = reward
	quest["reward_payload"] = _build_reward_payload(reward, granted_resources)
	active_quests.erase(quest_id)
	completed_quests.append(quest)
	quest_completed.emit(quest_id, _build_reward_payload(reward, granted_resources))
	active_quests_changed.emit()
	# Break #2 — hand the story spine off FROM the tutorial before offering the next lesson, so
	# the hat/menu the next lesson teaches is already surfaced (load-bearing: superposition fires
	# loom_opens → the Operator hat, before the entanglement lesson needs it).
	_fire_tutorial_unlock_flags(quest)
	if str(quest.get("category", "")) == "TUTORIAL":
		_offer_next_lesson()
	_process_chain_branch(quest)


## Break #2 — tutorial ↔ story-spine handoff. A completed tutorial step FIRES the spine flags it
## hands off to (its authored `unlock_flags`), so the spine advances FROM the tutorial instead of
## racing it on a separate clock. The load-bearing case: superposition fires `loom_opens`, which
## unlocks the Operator hat (campaign spec: loom_opens on_open.unlock) that the entanglement lesson then
## tells the player to use — without this, a player with progressive-disclosure enforcement ON
## hits a locked hat the tutorial is pointing them at. Idempotent: _fire_story_flag no-ops a flag
## the spine already fired from the tutorial's own mechanics (first_breath from signature growth,
## forest_evolving from forest berries).
func _fire_tutorial_unlock_flags(quest: Dictionary) -> void:
	var flags = quest.get("unlock_flags", [])
	if not (flags is Array) or flags.is_empty():
		return
	var farm = _get_active_farm()
	if farm == null or not ("story_flags_fired" in farm):
		return
	for fid in flags:
		var flag := _story_flag_by_id(str(fid))
		if not flag.is_empty():
			_fire_story_flag(flag, farm)


## The raw story-flag definition for `flag_id` (the SAME dict instance held in _unfired_flags, so
## _fire_story_flag's by-reference erase stays correct). Empty dict when the id is unknown.
func _story_flag_by_id(flag_id: String) -> Dictionary:
	for f in _story_flags:
		if f is Dictionary and str(f.get("id", "")) == flag_id:
			return f
	return {}


## Faction-siding branch: pick the branch whose condition scores HIGHEST (soft continuous
## geometry — the player's standing/state picks the path), and offer its unlock. chain_branch is
## [{when: <predicate>, unlock: <quest spec>}]. Only branches if the best score clears 0.5.
func _process_chain_branch(quest: Dictionary) -> void:
	var branches = quest.get("chain_branch", [])
	if not (branches is Array) or branches.is_empty():
		return
	var farm = _get_active_farm()
	var best_score := -1.0
	var best_unlock = null
	for br in branches:
		if not (br is Dictionary):
			continue
		var cond = br.get("when", {})
		var score := _quest_predicate_score(cond, farm) if cond is Dictionary else 0.0
		if score > best_score:
			best_score = score
			best_unlock = br.get("unlock", null)
	if best_unlock is Dictionary and not best_unlock.is_empty() and best_score >= 0.5:
		_offer_chain_spec(best_unlock, quest)


## Offer a chain/branch spec, routing by its "source" (tutorial default, story explicit).
func _offer_chain_spec(spec: Dictionary, parent_quest: Dictionary) -> void:
	var src := str(spec.get("source", Quest.SOURCE_TUTORIAL))
	if src == Quest.SOURCE_STORY:
		offer_story_quest(spec, str(parent_quest.get("source_flag", "")))
	else:
		offer_tutorial_quest(spec)


## Why the LAST complete_quest refused — read by QuestBoard so the settlement
## toast names the reason (marathon P1: "market could not settle" with ample
## resources gave players nothing to act on).
var last_complete_error: String = ""


## Deliver the next piece of a deal the wallet can afford (R on a held deal). A deal with
## one ask emoji is today's delivery exactly: one press settles it. A deal with several
## ask emoji lands one piece per press and stays held (each undelivered piece holds one
## hand); the pay is granted when the LAST piece lands, in the totals the deal states.
## Returns true when a piece landed (the deal may still be held: check active_quests).
func complete_quest(quest_id: int) -> bool:
	last_complete_error = ""
	if not active_quests.has(quest_id):
		push_error("Cannot complete quest %d: not active" % quest_id)
		last_complete_error = "this commitment isn't active"
		return false

	var quest = active_quests[quest_id]
	var ask := Deal.ask_of(quest)
	var left := Deal.pieces_left(quest)
	if left.is_empty():
		push_warning("Cannot complete quest %d: invalid delivery target" % quest_id)
		last_complete_error = "it has no delivery ask"
		return false

	if economy == null:
		push_warning("QuestManager: economy not connected, cannot complete quest")
		last_complete_error = "no economy"
		return false

	# The next piece, in ask order, that the wallet covers. When none is covered the
	# refusal names the first one: the rule (asked qty) and the shortfall (held qty).
	var piece := ""
	for e in left:
		if float(economy.get_resource(e)) >= float(ask[e]):
			piece = str(e)
			break
	if piece == "":
		var first := str(left[0])
		push_warning("Cannot complete quest %d: insufficient resources" % quest_id)
		last_complete_error = "deliver needs %s — you hold %d" % [GlyphLanguage.count(str(first), int(ask[first])), int(economy.get_resource(first))]
		return false
	return _settle_piece(quest_id, quest, piece, int(ask[piece]))


## THE settlement: one piece of one deal, and, when it is the last piece, the deal. What
## used to be two branches (a market contract's exercise, a supply trade's table price)
## is one flow keyed by the deal's own `pay_born` flag.
##   pay_born  the piece Born-samples its axis through the lattice (a market contract)
##   table     the piece is simply taken at its table price (a supply trade)
func _settle_piece(quest_id: int, quest: Dictionary, piece: String, qty: int) -> bool:
	var faction_name := str(quest.get("faction", "Unknown"))
	var born := Deal.pay_born(quest)
	var granted_resources: Dictionary = {}
	if born:
		# Resource reward: route through the live MarketLattice only. If the lattice is
		# unavailable, fail loudly and do not mutate the quest.
		var lat = _get_farm_market_lattice()
		if lat == null or not lat.has_method("synthesize_and_exercise"):
			push_error("QuestManager: market lattice required for quest completion")
			last_complete_error = "no market lattice"
			return false
		# Settle on the contract's own biome — its ρ and its regime — not on the
		# first biome that happens to hold the emoji.
		var settle_biome := str(quest.get("biome_name", quest.get("biome", "")))
		var exer: Dictionary = lat.synthesize_and_exercise(piece, faction_name, settle_biome)
		if not exer.get("ok", false):
			push_error("QuestManager: market lattice exercise failed for quest %d: %s" % [
				quest_id, str(exer.get("error", "unknown"))])
			last_complete_error = "%s can't price %s here (%s)" % [
				FactionRegistry.display_name(faction_name), piece, str(exer.get("error", "unknown"))]
			return false
		if not economy.remove_resource(piece, qty, "quest_completion"):
			var player_has = economy.get_resource(piece)
			push_error("Failed to deduct resources for quest %d: need %d %s, have %d" % [quest_id, qty, piece, player_has])
			return false
		granted_resources[str(exer.get("outcome", piece))] = int(exer.get("classical_reward", 0))
	else:
		if not economy.remove_resource(piece, qty, "supply_trade"):
			last_complete_error = "could not take %s" % GlyphLanguage.count(str(piece), int(qty))
			return false

	# The piece has landed: its hand is free at once.
	var done := Deal.done_of(quest)
	done.append(piece)
	quest["pieces_done"] = done
	Deal.mirror(quest)
	if not Deal.pieces_left(quest).is_empty():
		quest_piece_delivered.emit(quest_id, piece)
		active_quests_changed.emit()
		return true

	# The last piece: the deal pays, in the totals it states.
	var reward = null
	if born:
		# Vocabulary and standing always go through their own paths.
		var player_icons2 = _get_signature_emojis()
		reward = QuestRewards.generate_reward(quest, null, player_icons2)
		_grant_icon_rewards(reward, faction_name)
		# Grant the coupling-tied RESOURCE reward — the market's payout. This is how a
		# DELIVER contract hands back resources the player's biome can't POP (e.g. 🔨
		# from Millwright's Union).
		var plan_granted = _grant_resource_rewards(reward, faction_name)
		for plan_emoji in plan_granted:
			granted_resources[plan_emoji] = int(granted_resources.get(plan_emoji, 0)) + int(plan_granted[plan_emoji])
		_apply_standing_deltas(faction_name, reward.standing_deltas if reward else {})
	else:
		var source := "supply_trade:%s" % faction_name.replace(" ", "_").to_lower()
		var pay := Deal.pay_of(quest)
		for e in pay:
			var amt := int(pay[e])
			if amt <= 0:
				continue
			economy.add_resource(str(e), amt, source)
			granted_resources[str(e)] = amt
		_apply_standing_deltas(faction_name, QuestRewards._standing_deltas_for_quest(quest, true))
	_finalize_quest_completion(quest_id, quest, reward, granted_resources)
	return true


func complete_or_claim(quest_id: int) -> bool:
	# Complete delivery quests or claim ready non-delivery quests.
	if not active_quests.has(quest_id):
		return false
	var quest = active_quests[quest_id]
	# Predicate-driven quests (tutorial steps, physics story quests) complete by
	# CLAIM when their soft bar fills — regardless of nominal type. Tutorial defs
	# carry no type, so Quest.make defaults them to DELIVERY (0); routing them
	# into delivery completion could never succeed (no resource/quantity ask).
	# Mirrors the QuestBoard's own ready→claim path.
	var qpreds = quest.get("state_predicates", [])
	if qpreds is Array and not qpreds.is_empty():
		return claim_quest(quest_id) if quest.get("status", "") == "ready" else false
	var quest_type = quest.get("type", QuestTypes.Type.DELIVERY)
	if quest_type == QuestTypes.Type.DELIVERY:
		return complete_quest(quest_id)
	# Non-delivery: must be ready
	if quest.get("status", "") == "ready":
		return claim_quest(quest_id)
	return false

# =============================================================================
# QUEST FAILURE
# =============================================================================

func fail_quest(quest_id: int, reason: String = "player_action") -> void:
	# Fail an active quest

	# Args:
	# quest_id: Quest to fail
	# reason: Why it failed (timeout, player_action, resource_shortage)
	if not active_quests.has(quest_id):
		return

	var quest = active_quests[quest_id]
	quest["status"] = "failed"
	quest["failed_at"] = Time.get_ticks_msec()
	quest["failure_reason"] = reason

	# Move to failed list
	active_quests.erase(quest_id)
	failed_quests.append(quest)

	# Apply faction standing penalties for failure: once per undelivered piece (a
	# one-piece deal pays it once, as ever; delivered pieces keep what they paid).
	var fname: String = quest.get("faction", "")
	if fname != "":
		var failure_deltas: Dictionary = QuestRewards._standing_deltas_for_quest(quest, false)
		for _i in range(maxi(1, Deal.pieces_left(quest).size())):
			_apply_standing_deltas(fname, failure_deltas)

	quest_failed.emit(quest_id, reason)
	active_quests_changed.emit()


func _get_farm_market_lattice():
	var gsm = _get_gsm()
	var farm = gsm.get_active_farm() if gsm and gsm.has_method("get_active_farm") else null
	if farm == null:
		return null
	return farm.get_market_lattice() if farm.has_method("get_market_lattice") else null


func _apply_standing_deltas(faction_name: String, deltas: Dictionary) -> void:
	# Forward per-channel reputation deltas to the active Farm.
	# No-op if Farm or faction unavailable.
	if faction_name == "" or deltas == null or deltas.is_empty():
		return
	var gsm = _get_gsm()
	var farm = gsm.get_active_farm() if gsm and gsm.has_method("get_active_farm") else null
	if farm and farm.has_method("apply_standing_deltas"):
		farm.apply_standing_deltas(faction_name, deltas)


func _offer_from_market_lattice(biome) -> Array:
	# Delegate offer generation to the canonical MarketLattice substrate.
	# Returns pre-stamped quest dicts (sans id/offered_at — caller fills those).
	var gsm = _get_gsm()
	var farm = gsm.get_active_farm() if gsm and gsm.has_method("get_active_farm") else null
	if farm == null or not farm.has_method("get_market_lattice"):
		return []
	var lattice = farm.get_market_lattice()
	if lattice == null:
		return []
	# propose_offers returns MarketContract RefCounted objects; the pipeline projects each into
	# a canonical delivery quest (incl. the icon-pair vocab reward derivation).
	var contracts = lattice.propose_offers(biome, 196)
	var quests: Array = []
	for c in contracts:
		var quest := QuestPipeline.from_market_contract(c, biome)
		if not quest.is_empty():
			quests.append(quest)
	return quests

# =============================================================================
# QUEST READY/CLAIM (Non-delivery quests)
# =============================================================================

func mark_quest_ready(quest_id: int, completion_reason: String = "conditions_met") -> void:
	# Mark a non-delivery quest as ready to claim (conditions met)

	# The quest stays in active_quests but with status="ready".
	# Player must press Claim to receive rewards.
	if not active_quests.has(quest_id):
		return

	var quest = active_quests[quest_id]

	# Don't re-mark if already ready
	if quest.get("status") == "ready":
		return

	quest["status"] = "ready"
	quest["ready_at"] = Time.get_ticks_msec()
	quest["completion_reason"] = completion_reason

	quest_ready_to_claim.emit(quest_id)
	active_quests_changed.emit()

	# Story charges pay themselves when the bar fills; handshake arcs (Accept is
	# the beat) claim here too. A market deal is claimed by the player.
	if silent_auto_claims(quest):
		claim_quest(quest_id)


func claim_quest(quest_id: int) -> bool:
	# Claim rewards for a ready non-delivery quest

	# Returns:
	# true if claimed successfully
	if not active_quests.has(quest_id):
		push_error("Cannot claim quest %d: not active" % quest_id)
		return false

	var quest = active_quests[quest_id]

	# Must be in ready state
	if quest.get("status") != "ready":
		push_warning("Cannot claim quest %d: not ready (status=%s)" % [quest_id, quest.get("status", "?")])
		return false

	# Generate and grant rewards
	var player_icons = _get_signature_emojis()
	var reward = QuestRewards.generate_reward(quest, null, player_icons)
	var faction_name = quest.get("faction", "Unknown")
	var granted_resources = _grant_resource_rewards(reward, faction_name)
	_grant_icon_rewards(reward, faction_name)
	_apply_standing_deltas(faction_name, reward.standing_deltas if reward else {})

	_finalize_quest_completion(quest_id, quest, reward, granted_resources)
	return true


# =============================================================================
# QUEST TYPE TRACKING (non-delivery quests)
# =============================================================================

## Observable resolution for the SHAPE/EVOLUTION trackers. Flat keys read
## directly from the observables dict; the DERIVED "balance:A/B" family (the
## ratio-quest ask) is computed from the per-atom populations:
##   balance = p_A / (p_A + p_B)  — 0.5 = even contest, 1.0 = A holds the pair.
## Returns -1.0 (unknown) when either population is missing, so trackers idle
## honestly instead of reading a fabricated zero.
func _observable_value(obs: Dictionary, name: String) -> float:
	if name.begins_with("balance:"):
		var pair := name.trim_prefix("balance:").split("/")
		if pair.size() != 2:
			return -1.0
		var key_a := "population:%s" % pair[0]
		var key_b := "population:%s" % pair[1]
		if not obs.has(key_a) or not obs.has(key_b):
			return -1.0
		var pa := float(obs.get(key_a, 0.0))
		var pb := float(obs.get(key_b, 0.0))
		return pa / (pa + pb) if (pa + pb) > 1e-9 else 0.5
	return float(obs.get(name, 0.0))


func _update_delivery_quest(quest: Dictionary) -> void:
	var resource := str(quest.get("resource", "")).strip_edges()
	var qty: int = int(quest.get("quantity", 0))
	if resource == "" or qty <= 0:
		return
	var held := 0
	if economy != null and economy.has_method("get_resource"):
		held = int(economy.get_resource(resource))
	var now: float = clampf(float(held) / float(qty), 0.0, 1.0)
	if absf(now - float(quest.get("progress", 0.0))) < 0.001:
		return
	quest["progress"] = now
	active_quests_changed.emit()


func _update_shape_achieve_quest(quest: Dictionary, _delta: float) -> void:
	var observable_name = quest.get("observable", "purity")
	var target_value := float(quest.get("target", 0.7))
	var comparison = quest.get("comparison", ">")

	var obs = get_biome_observables(current_biome)
	var current_value := _observable_value(obs, str(observable_name))
	if not _is_known_observable_value(current_value):
		return

	var progress: float
	if comparison == "<":
		progress = QuestMath.soft_gate_inv(current_value, target_value)
	else:
		progress = QuestMath.soft_gate(current_value, target_value)
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "target_achieved")


func _update_shape_maintain_quest(quest: Dictionary, delta: float) -> void:
	var observable_name = quest.get("observable", "purity")
	var target_value := float(quest.get("target", 0.7))
	var comparison = quest.get("comparison", ">")
	var required_duration := float(quest.get("duration", 30.0))

	var obs = get_biome_observables(current_biome)
	var current_value := _observable_value(obs, str(observable_name))
	if not _is_known_observable_value(current_value):
		return

	var gate: float
	if comparison == "<":
		gate = QuestMath.soft_gate_inv(current_value, target_value)
	else:
		gate = QuestMath.soft_gate(current_value, target_value)

	# Accumulate when on-target; drain at equal rate when off-target.
	# Being "at the threshold" (gate=0.5) nets positive but slowly.
	quest["elapsed"] = QuestMath.smooth_accumulate(
			quest.get("elapsed", 0.0), gate, delta, 1.0)
	var progress: float = QuestMath.soft_gate(quest["elapsed"], required_duration * 0.9,
			required_duration * 0.05)
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "maintained_duration")


func _update_evolution_quest(quest: Dictionary, _delta: float) -> void:
	var observable_name = quest.get("observable", "purity")
	var required_delta := float(quest.get("delta", 0.2))
	var direction = quest.get("direction", "increase")

	var obs = get_biome_observables(current_biome)
	var current_value := _observable_value(obs, str(observable_name))
	if not _is_known_observable_value(current_value):
		return

	if quest.get("initial_value") == null:
		quest["initial_value"] = current_value
		return

	var actual_change := current_value - float(quest["initial_value"])
	var signed_change := actual_change if direction == "increase" else -actual_change
	var progress: float = QuestMath.soft_gate(signed_change, required_delta)
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "evolution_achieved")


func _update_entanglement_quest(quest: Dictionary, _delta: float) -> void:
	var target_coherence := float(quest.get("target_coherence", 0.6))

	var obs = get_biome_observables(current_biome)
	var current_coherence := float(obs.get("coherence", 0.0))
	if not _is_known_observable_value(current_coherence):
		return

	var progress: float = QuestMath.soft_gate(current_coherence, target_coherence)
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "entanglement_created")


func _update_achieve_eigenstate_quest(quest: Dictionary, _delta: float) -> void:
	var target_purity := float(quest.get("target_purity", 0.95))

	var obs = get_biome_observables(current_biome)
	var current_purity := float(obs.get("purity", 0.0))
	if not _is_known_observable_value(current_purity):
		return

	var purity_score := QuestMath.soft_gate(current_purity, target_purity)
	var attractor_score := 1.0
	var target_emoji: String = quest.get("target_emoji", "")
	if target_emoji != "" and current_biome and current_biome.has_method("get_attractor_state"):
		var attractor: Dictionary = current_biome.get_attractor_state()
		attractor_score = QuestMath.soft_gate(attractor.get(target_emoji, 0.0), 0.45, 0.05)
	var progress: float = QuestMath.smooth_and([purity_score, attractor_score])
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "eigenstate_achieved")


func _update_maintain_coherence_quest(quest: Dictionary, delta: float) -> void:
	var target_coherence := float(quest.get("target_coherence", 0.5))
	var required_duration := float(quest.get("duration", 30.0))

	var obs = get_biome_observables(current_biome)
	var current_coherence := float(obs.get("coherence", 0.0))
	if not _is_known_observable_value(current_coherence):
		return

	var gate := QuestMath.soft_gate(current_coherence, target_coherence)
	quest["elapsed"] = QuestMath.smooth_accumulate(
			quest.get("elapsed", 0.0), gate, delta, 1.0)
	var progress: float = QuestMath.soft_gate(quest["elapsed"], required_duration * 0.9,
			required_duration * 0.05)
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "coherence_maintained")


func _update_induce_bell_state_quest(quest: Dictionary, _delta: float) -> void:
	var target_pair = quest.get("target_pair", [])
	var threshold := float(quest.get("threshold", 0.7))

	if target_pair.size() < 2:
		return

	if not current_biome or not current_biome.quantum_computer:
		return

	var qc = current_biome.quantum_computer
	var coherence := 0.0
	if qc.has_method("get_coherence"):
		var coh = qc.get_coherence(target_pair[0], target_pair[1])
		coherence = coh.abs() if coh else 0.0

	var progress: float = QuestMath.soft_gate(coherence, threshold)
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "bell_state_achieved")


func _update_prevent_decoherence_quest(quest: Dictionary, delta: float) -> void:
	# Track PREVENT_DECOHERENCE: accumulate survival time above min_purity.
	# Dropping below does NOT instantly fail — instead the elapsed bank drains
	# at 2× speed, so a purity crash costs twice the time it took to earn.
	# This removes the cliff edge while preserving the urgency.
	var min_purity := float(quest.get("min_purity", 0.5))
	var required_duration := float(quest.get("duration", 60.0))

	var obs = get_biome_observables(current_biome)
	var current_purity := float(obs.get("purity", 0.0))

	var gate := QuestMath.soft_gate(current_purity, min_purity)
	quest["elapsed"] = QuestMath.smooth_accumulate(
			quest.get("elapsed", 0.0), gate, delta, 2.0)
	var progress: float = QuestMath.soft_gate(quest["elapsed"], required_duration * 0.9,
			required_duration * 0.05)
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "decoherence_prevented")


func _update_collapse_deliberately_quest(quest: Dictionary, _delta: float) -> void:
	var target_emoji = quest.get("target_emoji", "")
	var target_probability := float(quest.get("target_probability", 0.8))

	if target_emoji.is_empty():
		return

	if not current_biome or not current_biome.quantum_computer:
		return

	var qc = current_biome.quantum_computer
	var probability := 0.0
	if qc.has_method("get_population"):
		probability = qc.get_population(target_emoji)

	var purity: float = float(qc.get_purity()) if qc.has_method("get_purity") else 0.0

	var prob_score := QuestMath.soft_gate(probability, target_probability)
	var purity_score := QuestMath.soft_gate(purity, 0.8)
	var progress: float = QuestMath.smooth_and([prob_score, purity_score])
	quest["progress"] = progress
	if progress >= 0.9:
		var quest_id = quest.get("id", -1)
		if quest_id >= 0:
			mark_quest_ready(quest_id, "state_collapsed")


# =============================================================================
# QUERY FUNCTIONS
# =============================================================================

func _is_known_observable_value(value: float) -> bool:
	return value >= 0.0

func get_active_quests() -> Array:
	# Get all active quests as array
	return active_quests.values()


func get_story_offers() -> Array:
	# Pending story arc offers. Spent leftover (door already resolved:
	# claimed, dismissed, or a child fired) is catalog noise — sweep it.
	# Unresolved leftover (Stay Many, Bring Light In) stays so children open.
	_sweep_spent_arc_offers()
	return story_offers.values()


func _arc_offer_is_spent(q: Dictionary) -> bool:
	var src := str(q.get("source_flag", ""))
	if src == "":
		return false
	# A gate nobody has claimed is still owed (what hangs off it was reached
	# some other way, e.g. a dismissal made before gates were protected).
	if _flag_is_on_the_road(src) and not has_completed_flag(src):
		return false
	return _flag_door_is_resolved(src)


func _sweep_spent_arc_offers() -> void:
	var drop: Array = []
	for qid in story_offers.keys():
		var q = story_offers[qid]
		if q is Dictionary and _arc_offer_is_spent(q):
			drop.append(qid)
	for qid in drop:
		story_offers.erase(qid)


func dismiss_story_offer(quest_id: int) -> bool:
	# Remove a pending story arc offer from the current board view.
	if not story_offers.has(quest_id):
		return false
	var q: Dictionary = story_offers[quest_id]
	var flag_id := str(q.get("source_flag", ""))
	if flag_id != "" and _flag_is_on_the_road(flag_id):
		# One stray Dismiss used to strand a run: later beats need what this
		# one teaches or opens. It stays on the Arc until it is taken.
		RefusalVoice.note("other beats hang off this one — it stays on the Arc until you take it")
		return false
	if flag_id != "":
		guidance_dismissed[flag_id] = true
	story_offers.erase(quest_id)
	return true


func has_completed_flag(flag_id: String) -> bool:
	for q in completed_quests:
		if q is Dictionary and str(q.get("source_flag", "")) == flag_id:
			return true
	return false


func is_guidance_dismissed(flag_id: String) -> bool:
	# A dismissal recorded for a beat on the road no longer counts (saves made
	# before the road was protected heal on load). Only a beat that waits for
	# a choice can be dismissed: any other signs itself.
	if _flag_is_on_the_road(flag_id):
		return false
	if str(_story_flag_by_id(flag_id).get("branch_group", "")) == "":
		return false
	return bool(guidance_dismissed.get(flag_id, false))


func _flag_is_on_the_road(flag_id: String) -> bool:
	return Guide.gate_flags(self).has(flag_id)


## True when flag_id may unlock its children. A parent with no arc_quest is
## done the moment it fires (First Harvest). A parent with a door (Wheel,
## mill teaching, plant, Woodlot) stays shut until that quest is claimed
## or dismissed — one path, not a cascade of four OPEN rows.
func flag_door_is_resolved(flag_id: String) -> bool:
	return _flag_door_is_resolved(flag_id)


func _flag_door_is_resolved(flag_id: String) -> bool:
	var flag := _story_flag_by_id(flag_id)
	if flag.is_empty():
		return true
	var aq = flag.get("arc_quest")
	if not (aq is Dictionary) or aq.is_empty():
		return true
	if has_completed_flag(flag_id) or is_guidance_dismissed(flag_id):
		return true
	# A beat whose child has already fired was passed through — true on any
	# save version (pre-v6 saves carry no completed_quests ledger at all, and
	# old story orders fired children under different parents).
	return _child_has_fired(flag_id)


var _children_by_flag: Dictionary = {}   # flag id -> Array of flag ids that require it


func _child_has_fired(flag_id: String) -> bool:
	var farm = _get_active_farm()
	if farm == null or not ("story_flags_fired" in farm):
		return false
	if _children_by_flag.is_empty():
		for f in _story_flags:
			if not (f is Dictionary):
				continue
			for p in f.get("predicates", []):
				if p is Dictionary and str(p.get("type", "")) == "story_flag_set":
					var pid := str(p.get("id", ""))
					if not _children_by_flag.has(pid):
						_children_by_flag[pid] = []
					_children_by_flag[pid].append(str(f.get("id", "")))
	for child in _children_by_flag.get(flag_id, []):
		if farm.story_flags_fired.has(str(child)):
			return true
	return false


## A fired beat is LIVE when its campaign is open: post-game campaigns open
## only after their `opens_after` beat (campaign spec). Saves from the old
## single-campaign order may hold post-game flags fired before the ending —
## those stay dormant (no offer, no chart) until the ending lands.
func flag_is_live(flag_id: String) -> bool:
	var flag := _story_flag_by_id(flag_id)
	if flag.is_empty():
		return false
	var c := CampaignRuntime.campaign(str(flag.get("campaign", "")))
	var gate := str(c.get("opens_after", ""))
	if gate == "" or gate == flag_id:
		return true
	var farm = _get_active_farm()
	return farm != null and "story_flags_fired" in farm and farm.story_flags_fired.has(gate)


func _story_flag_parent_resolved(flag_id: String, farm) -> bool:
	if farm == null or not farm.story_flags_fired.has(flag_id):
		return false
	return _flag_door_is_resolved(flag_id)


func get_quest_by_id(quest_id: int) -> Dictionary:
	# Get quest data by ID (active quests first, then pending story offers).
	if active_quests.has(quest_id):
		return active_quests.get(quest_id, {})
	if story_offers.has(quest_id):
		return story_offers.get(quest_id, {})
	return {}

# =============================================================================
# SAVE / LOAD (quest ledger persistence — save v6)
# =============================================================================

## Deep-copy a quest dict for serialization. The generated QuestReward OBJECT
## (stamped by _finalize_quest_completion) is RefCounted and does not survive
## ResourceSaver; its plain-dict projection (reward_payload) is what history
## rows read, so the object is dropped.
static func _quest_save_copy(q: Dictionary) -> Dictionary:
	var out := q.duplicate(true)
	out.erase("reward")
	return out


## Serializable snapshot of the quest ledger: active commitments, contract
## history, and the id counter. Commitments have no clock: nothing here expires.
## story_offers are deliberately absent: offers are session state, regenerated
## on load by StoryEngine._restore_arc_quests_after_load / the market board.
func to_save_dict() -> Dictionary:
	var active_out: Dictionary = {}
	for qid in active_quests:
		var q = active_quests[qid]
		if q is Dictionary:
			active_out[int(qid)] = _quest_save_copy(q)
	var completed_out: Array = []
	for q in completed_quests:
		if q is Dictionary:
			completed_out.append(_quest_save_copy(q))
	var failed_out: Array = []
	for q in failed_quests:
		if q is Dictionary:
			failed_out.append(_quest_save_copy(q))
	var receipts: Dictionary = {}
	if _state_projection and _state_projection.has_method("serialize_receipts"):
		receipts = _state_projection.serialize_receipts()
	var counters: Dictionary = {}
	if _state_projection and _state_projection.has_method("serialize_gate_counters"):
		counters = _state_projection.serialize_gate_counters()
	return {
		"active": active_out,
		"completed": completed_out,
		"failed": failed_out,
		"next_quest_id": next_quest_id,
		"lesson_receipts": receipts,
		"gate_counters": counters,
		"guidance_dismissed": guidance_dismissed.duplicate(true),
	}


## Restore the quest ledger from a save (v6+ quest_state section). Ordering
## contract (both load lanes — slot restart and path load — honor it):
## SessionLifecycle.reset_runtime_singletons CLEARS the session board first,
## then GameStateSerializer.apply_state_to_farm calls this, and only later
## does StoryEngine._restore_arc_quests_after_load re-offer arcs — its
## has_quest_for_flag guard then sees the restored actives, so an
## accepted-but-unclaimed teaching is never duplicated as a fresh offer.
## Empty dict (v4/v5 save, or a fresh game) = no-op: the board regenerates
## from persisted truth exactly as pre-v6 loads always did.
func restore_from_save_dict(data: Dictionary) -> void:
	if data == null or data.is_empty():
		return
	active_quests = {}
	var saved_active = data.get("active", {})
	if saved_active is Dictionary:
		for k in saved_active:
			var q = saved_active[k]
			if not (q is Dictionary):
				continue
			var qid: int = int(q.get("id", -1))
			if qid < 0 and str(k).is_valid_int():
				qid = int(str(k))
			if qid < 0:
				continue
			active_quests[qid] = q.duplicate(true)
			# Restored, not a new offer — never re-announce via quest_offered.
			_announced_offers[qid] = true
	var saved_completed = data.get("completed", [])
	completed_quests = saved_completed.duplicate(true) if saved_completed is Array else []
	var saved_failed = data.get("failed", [])
	failed_quests = saved_failed.duplicate(true) if saved_failed is Array else []
	# Tutorial re-sync (2026-08-17 reorder): a saved TUTORIAL quest embeds its
	# authored fields verbatim — tutorial_step index and predicates — from
	# whatever tutorial_arc.json shipped when the save was written.
	# UIProgression's verb/menu tables key on the CURRENT indices, so a stale
	# save can point the funnel at the wrong step, or at one that no longer
	# exists (vocabulary/vocab_escape moved to the act-3 chapter). Re-key each
	# restored step by its tutorial_teaches name against the loaded
	# _tutorial_steps; a step with no current counterpart RETIRES (the same
	# third terminal the act-2 sweep uses — never a fail). Saves written while
	# lessons were welded into a chain carry `chain_unlocks`; nothing reads it.
	for pool in [active_quests.values(), completed_quests, failed_quests]:
		for rq0 in pool:
			if rq0 is Dictionary:
				rq0.erase("chain_unlocks")
	var _stale_tutorial_ids: Array = []
	for rqid in active_quests:
		var rq: Dictionary = active_quests[rqid]
		if str(rq.get("category", "")) != "TUTORIAL":
			continue
		var teaches := str(rq.get("tutorial_teaches", ""))
		var cur: Dictionary = {}
		for step in _tutorial_steps:
			if step is Dictionary and str(step.get("tutorial_teaches", "")) == teaches:
				cur = step
				break
		if cur.is_empty():
			_stale_tutorial_ids.append(rqid)
			continue
		var saved_preds: Array = rq.get("state_predicates", [])
		for field in ["tutorial_step", "state_predicates",
				"body", "tutorial_hint", "math_note", "biome", "unlock_flags", "hat"]:
			if cur.has(field):
				var v = cur[field]
				rq[field] = v.duplicate(true) if (v is Dictionary or v is Array) else v
			elif rq.has(field):
				rq.erase(field)
		_keep_baselines(saved_preds, rq.get("state_predicates", []))
	for rqid in _stale_tutorial_ids:
		retire_quest(rqid, "step left the tutorial (campaign reorder)")
	# Reorder healing: a COMPLETED lesson's hand-offs (unlock_flags) have fired, so
	# fire any the save is missing; a lesson not yet done hands off nothing.
	# _fire_story_flag no-ops flags the save already carries.
	var done_lessons := {}
	for cq in completed_quests:
		if cq is Dictionary and str(cq.get("category", "")) == "TUTORIAL":
			done_lessons[str(cq.get("tutorial_teaches", ""))] = true
	for step in _tutorial_steps:
		if step is Dictionary and done_lessons.has(str(step.get("tutorial_teaches", ""))):
			_fire_tutorial_unlock_flags(step)
	# Reorder healing: an ARC quest restored from a save can outlive its author —
	# if the flag it came from no longer spawns an arc_quest (first_harvest's
	# duplicate reap quest was deleted), the banked copy is asking for something
	# the campaign no longer asks. Retire it (never a fail), same third terminal
	# the stale-tutorial sweep above uses.
	var _orphaned_arc_ids: Array = []
	for rqid in active_quests:
		var rq3: Dictionary = active_quests[rqid]
		if str(rq3.get("category", "")) != "ARC":
			continue
		var src := str(rq3.get("source_flag", ""))
		if src == "":
			continue
		var src_flag := _story_flag_by_id(src)
		if src_flag.is_empty():
			continue
		var cur_arc = src_flag.get("arc_quest")
		if cur_arc == null or not (cur_arc is Dictionary) or (cur_arc as Dictionary).is_empty():
			_orphaned_arc_ids.append(rqid)
	for rqid in _orphaned_arc_ids:
		retire_quest(rqid, "its flag no longer asks this (campaign reorder)")
	# Re-key a restored ARC quest's ask from its flag's CURRENT arc_quest, as the
	# tutorial re-sync above does for steps: an accepted door embeds its authored
	# predicates verbatim, so a gate the campaign later repaired (Still the
	# Pond read the retired dynamics channel, -1 forever) stayed unwinnable in
	# every save that had accepted it. A ready (latched) quest keeps its state.
	for rqid in active_quests:
		var rq4: Dictionary = active_quests[rqid]
		if str(rq4.get("category", "")) != "ARC" or str(rq4.get("status", "")) == "ready":
			continue
		var src4 := str(rq4.get("source_flag", ""))
		if src4 == "":
			continue
		var cur4 = _story_flag_by_id(src4).get("arc_quest")
		if not (cur4 is Dictionary) or (cur4 as Dictionary).is_empty():
			continue
		for field in ["state_predicates", "hint", "body", "math_note", "hat"]:
			if (cur4 as Dictionary).has(field):
				var v4 = cur4[field]
				rq4[field] = v4.duplicate(true) if (v4 is Dictionary or v4 is Array) else v4
	# Monotonic: never rewind below ids already handed out this session, or
	# fresh offers would collide with restored quest ids.
	next_quest_id = maxi(next_quest_id, int(data.get("next_quest_id", 0)))
	var saved_receipts = data.get("lesson_receipts", {})
	if _state_projection and saved_receipts is Dictionary:
		_state_projection.restore_receipts(saved_receipts)
	var saved_counters = data.get("gate_counters", {})
	if _state_projection and _state_projection.has_method("restore_gate_counters"):
		_state_projection.restore_gate_counters(saved_counters if saved_counters is Dictionary else {})
	var saved_dismissed = data.get("guidance_dismissed", {})
	guidance_dismissed = saved_dismissed.duplicate(true) if saved_dismissed is Dictionary else {}
	# Defensive dedup: if an arc offer for the same flag somehow landed before
	# this restore ran, the restored active quest is the truth — drop the shadow.
	for oid in story_offers.keys():
		var sf := str(story_offers[oid].get("source_flag", ""))
		if sf == "":
			continue
		for q in active_quests.values():
			if str(q.get("source_flag", "")) == sf:
				story_offers.erase(oid)
				break
	active_quests_changed.emit()


# =============================================================================
# DEBUG / TESTING
# =============================================================================

func clear_all_quests() -> void:
	# Clear all quest data (testing only)

	active_quests.clear()
	story_offers.clear()
	completed_quests.clear()
	failed_quests.clear()
	next_quest_id = 0
	_announced_offers.clear()
	active_quests_changed.emit()
