class_name QuestStateProjectionService
extends RefCounted


## Ring size for ORDERED reads (gate_order braid words). Counts live in
## gate_counters below and never evict; the ring only needs to be deep enough
## that a braid word survives normal play between its first and last letter.
const MAX_ACTION_HISTORY: int = 256

## Completion threshold: evaluate_all() must reach this to mark a quest ready.
const COMPLETION_THRESHOLD: float = QuestMath.COMPLETION_BAR

var _last_observables: Dictionary = {}
var _action_history: Array = []
## gate_order words seen by evaluate (receipt key → lowercased gates); not saved,
## rebuilt on the first evaluation after a load.
var _gate_words: Dictionary = {}
var _last_biome = null  # Retained for on-demand predict_population calls

## Per-biome coherence high-watermark — the witness for coherence_fell (What Fades:
## the first quests that ask the player to LOSE something need proof there was
## something to lose). Session-scoped; resets on load, which only delays the witness.
## Peaks on max(coherence_pure, max single-qubit equator). Leftover mixed
## GildedRot drowns l1/dim coherence_pure at ~0.18 even after Superpose of a
## fresh 🌉 (purity 0.21 caps the full-ρ scale); the reduced 🌉 is still |+⟩.
var _coherence_watermark: Dictionary = {}
var _last_qubit_coherence: float = 0.0

## Per-biome winding-attack witness (What Turns IV, "The Number That Lied"):
## the set of max_mutual_winding values observed while no banked record was
## lost. Two distinct values in one uncut window = the integer moved under
## smooth moves alone — proof it was never an invariant. A record loss
## (eviction, clear) restarts the window: a change across a cut proves nothing.
var _winding_witness: Dictionary = {}

## Campaign facts that outlive the session action buffer. Written when
## the ritual succeeds; save/load must not un-teach a completed compare.
var lesson_receipts: Dictionary = {}

## The durable gate ledger: action_name -> lifetime count. Where the ring
## above answers "in what ORDER?", this answers "how many, EVER?" — and it is
## the table gate_sequence_contains reads, so a counted gate can never be
## evicted by later play or forgotten by save/load (both stall modes shipped:
## a reap done 65 keypresses before its quest, and a reap done before a save).
## Persisted through QuestManager.to_save_dict alongside lesson_receipts.
var gate_counters: Dictionary = {}


func observe_biome(biome, delta: float = 0.0) -> Dictionary:
	if biome == null:
		return _last_observables
	_last_biome = biome
	var obs = FactionStateMatcher.extract_observables(null, biome)
	var biome_name = ""
	if biome and biome.has_method("get_biome_type"):
		biome_name = str(biome.get_biome_type())
	# Predicates read the PURE-STATE coherence scale (reachable [0,1]); the
	# legacy alignment scale caps at ~1/dim² and made every coherence_at_least
	# ≥ 0.3 unreachable (tutorial superposition, pond_breathes, the_crossing).
	# Fade watermark also reads the brightest reduced qubit: Superpose of a
	# fresh 🌉 in leftover mixed GildedRot cannot lift full-ρ coherence_pure
	# past ~0.18, but that qubit's equator is ~1.
	_last_qubit_coherence = _max_qubit_equator(biome)
	if biome_name != "":
		var peak := float(obs.coherence_pure)
		if _last_qubit_coherence > peak:
			peak = _last_qubit_coherence
		var mark := float(_coherence_watermark.get(biome_name, 0.0))
		if peak > mark:
			_coherence_watermark[biome_name] = peak
	_last_observables = {
		"biome": biome_name,
		"purity": float(obs.purity),
		"entropy": float(obs.entropy),
		"coherence": float(obs.coherence_pure),
		"distribution_shape": str(obs.distribution_shape),
		"scale": str(obs.scale),
		"dynamics": str(obs.dynamics),
		"delta": float(delta),
		"time_msec": Time.get_ticks_msec()
	}
	# Physics projection observables (new read-ports from BiomeBase)
	if biome.has_method("get_attractor_state"):
		_last_observables["attractor"] = biome.get_attractor_state()
	if biome.has_method("predict_purity"):
		_last_observables["predict_purity_5"]  = biome.predict_purity(5)
		_last_observables["predict_purity_10"] = biome.predict_purity(10)
	# Entanglement observable: max pairwise mutual information (bits; Bell pair = 2.0).
	# Cache-only scan — the GDScript MI fallback re-eigensolves per pair, too hot for a
	# per-frame observer. No native cache → observable absent (predicate scores 0).
	var qc = biome.get("quantum_computer")
	if qc != null and qc.has_method("has_cached_mi") and qc.has_cached_mi():
		var n: int = qc.register_map.num_qubits
		var best_mi := 0.0
		var best_pair := Vector2i(-1, -1)
		for i in range(n):
			for j in range(i + 1, n):
				var mi: float = qc.get_cached_mutual_information(i, j)
				if mi > best_mi:
					best_mi = mi
					best_pair = Vector2i(i, j)
		_last_observables["max_mutual_information"] = best_mi
		_last_observables["max_mi_pair"] = best_pair
	# Knot observables: frozen Berry loop records + the strongest pair invariant
	# (mutual winding — KnotRegister). The record is capped at FROZEN_LOOP_CAP,
	# so the pair scan is trivially cheap at observe rate.
	if qc != null and "berry_register" in qc and qc.berry_register != null:
		var loops: Array = qc.berry_register.frozen_loops()
		_last_observables["frozen_loops"] = loops.size()
		var w_now: int = KnotRegister.max_mutual_winding(loops) if loops.size() >= 2 else 0
		_last_observables["max_mutual_winding"] = w_now
		if biome_name != "":
			var wit: Dictionary = _winding_witness.get(biome_name, {"seen": {}, "loops": 0})
			if loops.size() < int(wit.get("loops", 0)):
				wit["seen"] = {}  # a record was lost — the attack window restarts
			wit["loops"] = loops.size()
			if loops.size() >= 2:
				wit["seen"][w_now] = true
			_winding_witness[biome_name] = wit
			_last_observables["winding_values_seen"] = (wit["seen"] as Dictionary).size()
	return _last_observables


func record_action(action_name: String, payload: Dictionary = {}) -> void:
	# A refused action never happened. Instruments report every attempt (the
	# reap path records unconditionally and Shift+F bypasses the validator), so
	# the filter lives here: an explicit success:false must not satisfy a quest
	# predicate — a broke player mashing Shift+F was getting "Need 1🍼" toasts
	# while silently completing the reap step. Payloads that carry no success
	# key (accept/offer/travel bookkeeping) still count, as before.
	if payload.has("success") and not bool(payload.get("success", false)):
		return
	var row = {
		"action": action_name,
		"time_msec": Time.get_ticks_msec(),
		"payload": payload.duplicate(true)
	}
	_action_history.append(row)
	if _action_history.size() > MAX_ACTION_HISTORY:
		_action_history.pop_front()
	gate_counters[action_name] = int(gate_counters.get(action_name, 0)) + 1
	# Gate words advance their saved receipt one action at a time, so a word
	# begun before a save resumes after it (lm, 2026-11-11: braid_order
	# reloaded at step 1 and the CNOT pressed after the load never counted).
	var low_action := str(action_name).to_lower()
	for wkey in _gate_words:
		var w: PackedStringArray = _gate_words[wkey]
		var st := int(lesson_receipts.get(wkey, 0))
		if st < w.size() and low_action.find(w[st]) >= 0:
			lesson_receipts[wkey] = st + 1
	# lantern_wakes: a Village plant must not light the coast. Stamp the
	# biome onto a durable key so gate_sequence_contains can ask for it.
	var biome := str(payload.get("biome", payload.get("biome_name", ""))).strip_edges()
	if action_name == "inject_icon" and biome != "":
		var bkey := action_name + "|" + biome
		gate_counters[bkey] = int(gate_counters.get(bkey, 0)) + 1
	_stamp_lesson_receipt(action_name, payload)


func _stamp_lesson_receipt(action_name: String, payload: Dictionary) -> void:
	if action_name == "interfere" and payload.get("success", false) \
			and not bool(payload.get("self_compare", false)):
		lesson_receipts["spinor_read"] = int(payload.get("spinor_product", 0))
	if action_name == "mark_reference" and payload.get("success", false):
		var ref = payload.get("reference", {})
		if ref is Dictionary and not ref.is_empty():
			lesson_receipts["mirror_reference"] = ref.duplicate(true)
	if action_name == "gauge_flip" and payload.get("success", false) \
			and bool(payload.get("wilson_unchanged", false)) \
			and bool(payload.get("read_since_topology_change", false)):
		lesson_receipts["wilson_survived_flip"] = true


func serialize_receipts() -> Dictionary:
	return lesson_receipts.duplicate(true)


func restore_receipts(data: Dictionary) -> void:
	lesson_receipts = data.duplicate(true) if data is Dictionary else {}


func serialize_gate_counters() -> Dictionary:
	return gate_counters.duplicate(true)


func restore_gate_counters(data: Dictionary) -> void:
	# Pre-ledger saves carry no counters: restore {} and the next gate of each
	# kind re-satisfies its predicate — strictly no worse than the old ring.
	gate_counters = {}
	if data is Dictionary:
		for key in data:
			gate_counters[str(key)] = int(data[key])


func get_snapshot() -> Dictionary:
	return {
		"observables": _last_observables.duplicate(true),
		"recent_actions": _action_history.duplicate(true),
		"gate_counters": gate_counters.duplicate(true),
		"coherence_watermark": _coherence_watermark.duplicate(true),
		"qubit_coherence": _last_qubit_coherence
	}


func _max_qubit_equator(biome) -> float:
	# 2|ρ01| of each reduced qubit. |+⟩ scores 1. Headless viz_cache can lag;
	# the QC partial trace is the witness.
	if biome == null:
		return 0.0
	var qc = biome.get("quantum_computer") if biome else null
	if qc == null or qc.register_map == null:
		return 0.0
	if not qc.has_method("get_marginal_density_matrix"):
		return 0.0
	var nq := int(qc.register_map.num_qubits)
	var best := 0.0
	for i in range(nq):
		var rho = qc.get_marginal_density_matrix(null, i)
		if rho == null or not rho.has_method("get_element"):
			continue
		var el = rho.get_element(0, 1)
		if el == null:
			continue
		var eq := 2.0 * sqrt(float(el.re) * float(el.re) + float(el.im) * float(el.im))
		if eq > best:
			best = eq
	return best


## The ledger's count for a gate_sequence_contains predicate: substring match on the
## gate name, or the one biome-stamped key when the predicate names a biome. A
## `baseline` on the predicate (a lesson's, taken when it was offered) is not counted.
func gate_hits(predicate: Dictionary) -> int:
	var pattern := str(predicate.get("gate", "")).strip_edges().to_lower()
	if pattern == "":
		return 0
	var want_biome := str(predicate.get("biome", "")).strip_edges()
	var bkey := pattern + "|" + want_biome.to_lower()
	var hits := 0
	for counted_name in gate_counters:
		var low := str(counted_name).to_lower()
		var counts := low == bkey if want_biome != "" \
				else low.find(pattern) >= 0 and low.find("|") < 0
		if counts:
			hits += int(gate_counters[counted_name])
	return maxi(0, hits - int(predicate.get("baseline", 0)))


func evaluate_predicate(predicate: Dictionary) -> float:
	## Returns a continuous confidence score in [0, 1] rather than a binary bool.
	## 0.0 = condition clearly unmet; 1.0 = condition clearly met;
	## 0.5 = right at the threshold boundary.
	var predicate_type = str(predicate.get("type", ""))
	match predicate_type:
		"purity_at_least":
			var target := float(predicate.get("value", 0.0))
			return QuestMath.soft_gate(float(_last_observables.get("purity", 0.0)), target, QuestMath.width_of(predicate))
		"purity_at_most":
			# What Fades: the first predicate where LOW purity is the goal — let the
			# Bath in, watch Tr(ρ²) fall. Meaningless in the enclave (purity ≡ 1).
			var target := float(predicate.get("value", 1.0))
			return QuestMath.soft_gate_inv(float(_last_observables.get("purity", 1.0)), target, QuestMath.width_of(predicate))
		"coherence_fell":
			# The fading witness: proof the ACTIVE biome once held coherence at the
			# high-water mark ("from") AND stands below "to" now. Asking a player to
			# lose something only counts if they had it first.
			var from := float(predicate.get("from", 0.3))
			var to := float(predicate.get("to", 0.15))
			var bname := str(_last_observables.get("biome", ""))
			var had := QuestMath.soft_gate(float(_coherence_watermark.get(bname, 0.0)), from, QuestMath.width_of(predicate))
			var lost := QuestMath.soft_gate_inv(float(_last_observables.get("coherence", 1.0)), to, QuestMath.width_of(predicate))
			return QuestMath.smooth_and([had, lost])
		"coherence_at_least":
			var target := float(predicate.get("value", 0.0))
			return QuestMath.soft_gate(float(_last_observables.get("coherence", 0.0)), target, QuestMath.width_of(predicate))
		"active_biome_is":
			# Arrival gate (Act-0 wayfinding): structural 1/0 on the biome under the
			# player's feet. biome_evolving can't express this — every scenario biome
			# is loaded from boot — and no travel action reaches the history, so the
			# observer's own frame-stamped biome name is the one honest witness.
			var want := str(predicate.get("biome", "")).strip_edges()
			if want == "":
				return 0.0
			return 1.0 if str(_last_observables.get("biome", "")) == want else 0.0
		"entropy_at_most":
			var target := float(predicate.get("value", 1.0))
			return QuestMath.soft_gate_inv(float(_last_observables.get("entropy", 1.0)), target, QuestMath.width_of(predicate))
		"gate_sequence_contains":
			var pattern := str(predicate.get("gate", "")).strip_edges().to_lower()
			var min_count := maxf(1.0, float(predicate.get("count", 1)))
			if pattern == "":
				return 0.0
			# Read the DURABLE ledger, not the ring: gate counts survive both
			# eviction (a reap done 65 keypresses before its quest was being
			# forgotten) and save/load (the counters ride the save alongside
			# lesson_receipts). Substring match preserves the existing
			# "bell" ↔ "gate_inject:bell" semantics.
			# lantern_wakes: optional biome pins the plant to one country.
			var hits := float(gate_hits(predicate))
			# A STRUCTURAL count, not a soft gate — the tutorial math_notes promise
			# "fires the instant your action history records N" and gate_order below
			# already scores as a completed fraction. The old soft_gate(hits, min_count,
			# 1.5) scored exactly 0.5 AT the promised count, so a count-1 step (one
			# R-strike) silently needed ~3 strikes to cross the 0.85 fire line — the
			# tutorial's first objective never advanced for a player who did exactly
			# what it asked (caught by the 2026-08-04 rig re-verification, fresh-boot
			# reproduced). Partial progress below the count keeps the bar a teacher.
			return clampf(hits / min_count, 0.0, 1.0)
		"gate_order":
			# The braid teacher: ordered subsequence match over the action history.
			# {"type": "gate_order", "gates": ["hadamard", "cnot"]} scores the
			# fraction of the word spelled IN ORDER (each history row consumes at
			# most one step). Where gate_sequence_contains counts, this one reads —
			# non-commuting operations are words, not sets (docs/design/TOPOLOGY_CAMPAIGN.md,
			# Chapter 4). Progress bar = how much of the braid word is spelled.
			var word: Array = predicate.get("gates", [])
			if not (word is Array) or word.is_empty():
				return 0.0
			# The history is session-only, so a save between the Hadamard and the
			# CNOT lost the half already spelled (kp5: banked at 50%, reloaded at
			# 0). The furthest step reached is a lesson receipt, which saves.
			var word_parts := PackedStringArray()
			for g in word:
				word_parts.append(str(g).strip_edges().to_lower())
			var rkey := "gate_order:" + ",".join(word_parts)
			_gate_words[rkey] = word_parts
			var step := int(lesson_receipts.get(rkey, 0))
			var seen := 0
			for row in _action_history:
				if seen >= word.size():
					break
				var action_name := str(row.get("action", "")).to_lower()
				if action_name.find(str(word[seen]).strip_edges().to_lower()) >= 0:
					seen += 1
			if seen > step:
				step = seen
				lesson_receipts[rkey] = step
			return float(mini(step, word.size())) / float(word.size())
		"frozen_loops_gte":
			# The loop farmer: closed Berry walks banked in the active biome's
			# record (BerryPhaseRegister freezes a loop when the walk returns to
			# its seed vertex having enclosed real solid angle).
			var target := maxf(1.0, float(predicate.get("count", 1)))
			return QuestMath.soft_gate(float(_last_observables.get("frozen_loops", 0)), target, QuestMath.width_of(predicate))
		"loops_linked":
			# The knot witness: two frozen loops whose mutual winding is nonzero —
			# loop A turns about loop B's area axis. On the Bloch sphere nothing
			# links; the invariant lives one floor up (the Berry lift), and this
			# integer is its shadow (docs/design/ENGINE_FRONTIER.md, Machine 2).
			var w := float(absi(int(_last_observables.get("max_mutual_winding", 0))))
			var have := QuestMath.soft_gate(float(_last_observables.get("frozen_loops", 0)),
					QuestMath.LINKED_LOOPS, QuestMath.SOFT_WIDTH["frozen_loops_gte"])
			var linked := QuestMath.soft_gate(w, maxf(1.0, float(predicate.get("value", 1))), QuestMath.width_of(predicate))
			return QuestMath.smooth_and([have, linked])
		"winding_gte":
			# Graded knot: |mutual winding| of the strongest frozen pair — ±1 is
			# a simple link, ±2 doubly wound.
			var w := float(absi(int(_last_observables.get("max_mutual_winding", 0))))
			return QuestMath.soft_gate(w, maxf(1.0, float(predicate.get("value", 1))), QuestMath.width_of(predicate))
		"winding_changed_uncut":
			# What Turns IV: the winding took two different values while no
			# banked record was lost — the number moved under legal moves alone.
			# Integer-valued was never the same as invariant; here is the proof.
			if bool(lesson_receipts.get("winding_changed_uncut", false)):
				return 1.0
			var distinct := int(_last_observables.get("winding_values_seen", 0))
			if distinct >= 2:
				lesson_receipts["winding_changed_uncut"] = true
				return 1.0
			if distinct == 1:
				return 0.4  # one reading on the books — now make it move
			return 0.2 * clampf(float(_last_observables.get("frozen_loops", 0)) / 2.0, 0.0, 1.0)
		"wilson_survived_flip":
			# What Turns III: a gauge_flip whose payload certifies the player
			# READ the loop card first (read_since_topology_change) and every
			# Wilson product held (wilson_unchanged). Road below the summit:
			# a flip without the read, then a bare read, then nothing.
			var certified := false
			var any_flip := false
			var any_read := false
			for row in _action_history:
				var a := str(row.get("action", ""))
				if a == "wilson_inspect":
					any_read = true
				elif a == "gauge_flip":
					any_flip = true
					var p: Dictionary = row.get("payload", {})
					if bool(p.get("wilson_unchanged", false)) and bool(p.get("read_since_topology_change", false)):
						certified = true
			if certified or bool(lesson_receipts.get("wilson_survived_flip", false)):
				return 1.0
			if any_flip and any_read:
				return 0.6  # both moves made, wrong order — read, THEN turn
			if any_flip or any_read:
				return 0.3
			return 0.0
		"spinor_read":
			# What Turns I: an interfere reading whose spinor sign product
			# matches (−1 after a ripe loop: home downstairs, flipped upstairs).
			var want := int(predicate.get("value", -1))
			if int(lesson_receipts.get("spinor_read", 0)) == want:
				return 1.0
			var any_interfere := false
			var any_mark := false
			for row in _action_history:
				var a := str(row.get("action", ""))
				if a == "mark_reference":
					any_mark = true
				elif a == "interfere":
					any_interfere = true
					var p: Dictionary = row.get("payload", {})
					if int(p.get("spinor_product", 0)) == want and not bool(p.get("self_compare", false)):
						return 1.0
			if any_interfere:
				return 0.5  # the mirror is in use — now bring it a ripe traveler
			if any_mark:
				return 0.25
			return 0.0
		"dynamics_at_most":
			# Stillness teacher: the biome's evolution rate (BiomeDynamicsTracker,
			# 0 = still, 1 = storming). In the enclave purity and entropy are frozen,
			# so all motion this sees is coherence + population sloshing — which is
			# exactly the motion the player can quiet. Unknown (-1) scores 0: you
			# cannot claim stillness before the pond has been watched.
			var d := float(str(_last_observables.get("dynamics", "-1")))
			if d < 0.0:
				return 0.0
			return QuestMath.soft_gate_inv(d, float(predicate.get("value", 0.2)), QuestMath.width_of(predicate))
		"dynamics_at_least":
			# Breathing teacher: falling twin of dynamics_at_most.
			var d := float(str(_last_observables.get("dynamics", "-1")))
			if d < 0.0:
				return 0.0
			return QuestMath.soft_gate(d, float(predicate.get("value", 0.25)), QuestMath.width_of(predicate))
		"mutual_information_at_least":
			# Entanglement teacher: max pairwise MI in the active biome, in bits
			# (Bell pair = 2.0, product state = 0). Wider gate than the
			# defaults because the MI scale runs 0–2, not 0–1.
			# braid_order: missing cache is unknown, not a scored 0. Gate
			# inject refreshes MI onto the live ρ so a Bell can move the bar.
			var target := float(predicate.get("value", 0.5))
			var mi := float(_last_observables.get("max_mutual_information", -1.0))
			if mi < 0.0 and _last_biome != null and _last_biome.get("quantum_computer") != null:
				var qc = _last_biome.quantum_computer
				if qc.has_method("get_cached_max_mutual_information"):
					mi = float(qc.get_cached_max_mutual_information())
			if mi < 0.0:
				return 0.0
			return QuestMath.soft_gate(mi, target, QuestMath.width_of(predicate))
		"attractor_emoji_gte":
			var attractor: Dictionary = _last_observables.get("attractor", {})
			return QuestMath.soft_gate(attractor.get(str(predicate.get("emoji", "")), 0.0),
					float(predicate.get("value", 0.5)), QuestMath.width_of(predicate))
		"eigenvalue_gap_gte":
			var attractor: Dictionary = _last_observables.get("attractor", {})
			return QuestMath.soft_gate(attractor.get("eigenvalue_gap", 0.0),
					float(predicate.get("value", 0.10)), QuestMath.width_of(predicate))
		"predict_population_gte":
			if _last_biome == null or not _last_biome.has_method("predict_population"):
				return 0.0
			var steps := int(predicate.get("steps", 5))
			var value := float(predicate.get("value", 0.5))
			var pop: float = float(_last_biome.predict_population(str(predicate.get("emoji", "")), steps))
			return QuestMath.soft_gate(pop, value)
		"predict_purity_gte":
			var steps := int(predicate.get("steps", 5))
			var key := "predict_purity_%d" % steps
			var predicted: float
			if _last_observables.has(key):
				predicted = float(_last_observables[key])
			elif _last_biome and _last_biome.has_method("predict_purity"):
				predicted = _last_biome.predict_purity(steps)
			else:
				return 0.0
			return QuestMath.soft_gate(predicted, float(predicate.get("value", 0.5)))
		_:
			return 0.0


func evaluate_all(predicates: Array) -> float:
	## Returns the geometric mean of all predicate confidence scores.
	## Empty list → 0.0 (never fires).  All predicates must score well for
	## the result to be high.  Compare against COMPLETION_THRESHOLD (0.85).
	if predicates.is_empty():
		return 0.0
	var scores: Array = []
	for raw in predicates:
		if not (raw is Dictionary):
			return 0.0
		scores.append(evaluate_predicate(raw))
	return QuestMath.smooth_and(scores)
