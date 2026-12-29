extends RefCounted
const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")

## ONE home for the player-facing one-line gloss of a quest/flag predicate.
## Used by QuestBoard (Deals) and the Arc page (ControlsOverlay) — these were
## two hand-maintained copies that drifted every time a predicate type landed
## (merged 2026-07-06). Numeric targets are the REAL fire threshold
## (QuestMath.fire_target, the scorer's widths and completion bar), printed
## rounded toward the side that completes. Pass the QuestManager for the live
## "now" readings.
##
## TARGETS (below) is the MACHINE side of the same knowledge: per predicate
## type, which surface/hat advances it. summary()'s prose and target()'s key
## live in one file so they cannot drift — an anti-drift smoke asserts every
## hat-kind prose names the key target() returns.


# Explicit preload, not the bare class_name identifier — bare autoload/class
# identifiers are compile bombs under --check-only harnesses (same law as the
# GameStateManager lookups elsewhere).
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")


## Per-predicate-type structured target: which literal key advances this
## predicate. kind "hat" resolves a ToolConfig frame to its key; "page" is
## a MenuRegistry page (the step key, or the hat that lists it); "gate" picks druid/operator from the gate name;
## "biome" has no key of its own (the work IS being in that biome). Types
## absent here have no honest single target — the spotlight stays dark for
## them rather than guessing (same law as the tutorial table).
const TARGETS := {
	"berry_consumed_count_gte": {"kind": "hat", "frame": "icon"},
	"berry_total_phase_gte":    {"kind": "hat", "frame": "icon"},
	"signature_size_gte":       {"kind": "hat", "frame": "icon"},
	"signature_growth_gte":     {"kind": "hat", "frame": "icon"},
	"atom_count_gte":           {"kind": "hat", "action": "inject_icon"},
	"atom_in_biome":            {"kind": "hat", "action": "inject_icon"},
	"atom_diversity_gte":       {"kind": "hat", "action": "inject_icon"},
	"frozen_loops_gte":         {"kind": "hat", "frame": "icon"},
	"biome_frozen_loops_gte":   {"kind": "hat", "frame": "icon"},
	"standing_gte":             {"kind": "page", "page": "quests/deals"},
	"biome_spectral_gap_gte":   {"kind": "page", "page": "biome_detail/supports"},
	"biome_spectral_gap_lte":   {"kind": "page", "page": "biome_detail/supports"},
	"gate_sequence_contains":   {"kind": "gate"},
	"biome_evolving":           {"kind": "biome"},
	"active_biome_is":          {"kind": "biome"},
	"biome_explored":           {"kind": "biome"},
	"icon_incorporated":        {"kind": "hat", "frame": "icon"},
	"home_biome_has_emoji":     {"kind": "hat", "action": "inject_icon"},
	# What Turns (gauge/holonomy): compass verbs live on Operator, the mirror
	# and the loop-walking on Icon.
	"biome_betti_gte":          {"kind": "hat", "frame": "icon"},
	"biome_loop_closed_upstairs": {"kind": "hat", "frame": "icon"},
	"biome_linking_valid":      {"kind": "hat", "frame": "icon"},
	"wilson_survived_flip":     {"kind": "hat", "frame": "operator"},
	"spinor_read":              {"kind": "hat", "frame": "icon"},
	"winding_changed_uncut":    {"kind": "hat", "frame": "icon"},
	"soul_purity_gte":          {"kind": "hat", "frame": "icon"},
}

## Gate dispatch name → the hat that fires it (single-qubit rotations are
## Druid's; entangling gates are Operator's).
const GATE_FRAMES := {
	"hadamard": "druid", "rx": "druid", "ry": "druid", "rz": "druid",
	"pauli_x": "druid", "pauli_y": "druid", "pauli_z": "druid",
	"s_gate": "druid", "t_gate": "druid", "sdg": "druid", "tdg": "druid",
	"cnot": "operator", "cz": "operator", "swap": "operator",
	"bell": "operator", "ghz": "operator", "cluster": "operator",
	"gauge_flip": "operator", "wilson_inspect": "operator",
	"gauge_fix": "operator", "gauge_scramble": "operator",
	"mark_reference": "icon", "interfere": "icon",
	# Farm verbs (measure, reap, pop, attend) are not listed: gate_frame() asks the
	# hat table which hat carries them, so a verb that moves hats moves here.
}


## Structured target for a predicate: {"key": String, "biome": String,
## "atom": String}, or {} when this type has no honest single target.
static func target(pred: Dictionary) -> Dictionary:
	var t := str(pred.get("type", ""))
	if not TARGETS.has(t):
		return {}
	var spec: Dictionary = TARGETS[t]
	var biome := str(pred.get("biome", ""))
	var atom := str(pred.get("atom", pred.get("emoji", "")))
	match str(spec.get("kind", "")):
		"hat":
			# A spec may name the verb instead of the hat: the hat table says where it lives.
			var frame_name := str(spec.get("frame", ""))
			if spec.has("action"):
				frame_name = ToolConfig.hat_for_action(str(spec.get("action", "")))
			var hk := ToolConfig.hat_key(frame_name)
			return {} if hk == "" else {"key": hk, "biome": biome, "atom": atom}
		"page":
			return {"key": _page_first_key(str(spec.get("page", ""))), "biome": biome, "atom": atom}
		"gate":
			var frame := gate_frame(str(pred.get("gate", "")).strip_edges().to_lower())
			if frame == "":
				return {}
			var ghk := ToolConfig.hat_key(frame)
			return {} if ghk == "" else {"key": ghk, "biome": biome, "atom": atom}
		"biome":
			return {} if biome == "" else {"key": "", "biome": biome, "atom": atom}
	return {}


## The next key toward `page`: a page only other hats list needs its hat first.
static func _page_first_key(page: String) -> String:
	if page not in MenuRegistry.SHARED_PAGES:
		var worn := str(ToolConfig.get_current_frame())
		if page not in MenuRegistry.HAT_PAGES.get(worn, []):
			for hat in MenuRegistry.HAT_PAGES:
				if page in MenuRegistry.HAT_PAGES[hat]:
					return ToolConfig.hat_key(hat)
	return MenuRegistry.STEP_NEXT_KEY


## The hat a gate or farm verb is performed on: the gate table above, else the hat
## table's own answer (a verb that moves hats moves here, with no edit).
static func gate_frame(gate: String) -> String:
	# "plant" is the quest word for Grow (inject_icon); the hat table says where Grow lives.
	if gate == "plant":
		gate = "inject_icon"
	return str(GATE_FRAMES.get(gate, ToolConfig.hat_for_action(gate)))


## "<Hat> hat (<key>)" for the hat that carries `action`, from the hat table.
static func _home_of(action: String) -> String:
	return verb_home(ToolConfig.hat_for_action(action))


## "<Hat> hat (<key>) <mode>" for the hat and mode that carry Grow and Cull.
static func _grow_home() -> String:
	var slot := ToolConfig.verb_slot("inject_icon")
	return "%s %s" % [verb_home(str(slot.get("hat", ""))), str(slot.get("mode", ""))]


## The Q/E/R/F key `action` sits on (plain, Shift or hold-Shift slot), from the hat table.
static func _key_of(action: String) -> String:
	return str(ToolConfig.verb_slot(action).get("key", ""))


## "<Hat> hat (<key>)" — the prose name summary() interpolates, derived from the
## SAME frame resolution target() uses so the two can't disagree.
static func verb_home(frame: String) -> String:
	var digit := ToolConfig.hat_key(frame)
	var word := frame.capitalize()
	return "%s hat (%s)" % [word, digit] if digit != "" else "%s hat" % word


static func summary(pred: Dictionary, qm = null) -> String:
	var t := str(pred.get("type", "?"))
	# The number the quest needs: the scorer's own widths and completion bar.
	var tgt: float = QuestMath.fire_target(pred)
	var itgt: int = int(ceil(tgt - 0.000001))
	match t:
		"signature_size_gte":
			# Live N/M — the soft-gate bar is a sigmoid, so near the target it
			# reads single-digit percent while the count is nearly there (hub
			# leg L4a walled reading 9% as "1-2 of 15" when it held 12).
			var sig_have := int(qm.signature_size_now()) if (qm and qm.has_method("signature_size_now")) else -1
			var sig_str := ("%d/%d" % [sig_have, itgt]) if sig_have >= 0 else str(itgt)
			return "know %s icons — finish teachings on the Arc; %s R incorporates" % [sig_str, verb_home("icon")]
		"berry_consumed_count_gte":
			# Nine fleet testers stalled on "berries[X] ≥ 3" — the gloss must teach
			# the loop, not just name the count. Live N/M: the ladder is cumulative,
			# and every incorporation must visibly move the number.
			var b := str(pred.get("biome", ""))
			var have := int(qm.berry_consumed_in(b)) if (qm and qm.has_method("berry_consumed_in")) else -1
			var count_str := ("%d/%d" % [have, itgt]) if have >= 0 else str(itgt)
			# "F again STOPS" is load-bearing: F is a toggle, and runners who
			# poll ripeness with F destroy their own loop (fleet #4, hub L4f —
			# two fleets lost to the same reflex despite the stop-toast).
			return "berries %s in %s — %s: F tracks (F again STOPS the loop), time ripens, R incorporates" % [count_str, b, verb_home("icon")]
		"berry_total_phase_gte":
			return "phase[%s] ≥ %s — %s: F tracks, wide orbits build phase" % [str(pred.get("biome", "")), _bar(tgt), verb_home("icon")]
		"standing_gte":
			# Live have/target — a standing gate without the current value reads
			# as an unpayable toll (the access-0.2 wall cost the fleet ~5 legs).
			# Completed contracts move it; the player must SEE it move.
			var sg_faction := str(pred.get("faction", ""))
			var sg_channel := str(pred.get("channel", "trust"))
			var have_str := ""
			if qm and qm.has_method("standing_channel_now"):
				have_str = "%.2f/" % qm.standing_channel_now(sg_faction, sg_channel)
			return "standing %s.%s %s%s — their contracts, on Deals, raise it" % [FactionRegistry.display_name(sg_faction), sg_channel, have_str, _bar(tgt)]
		"biome_state_gte":
			return "%s.%s ≥ %s" % [str(pred.get("biome", "")), str(pred.get("atom", "")), _bar(tgt)]
		"biome_state_lte":
			return "%s.%s ≤ %s" % [str(pred.get("biome", "")), str(pred.get("atom", "")), _bar(tgt, true)]
		"soul_purity_gte":
			# The campaign's ONE meta-state gate. Banner-first sentence must fit
			# OBJECTIVE_MAX_CHARS (70) and name the hat key in (N) form so
			# predicate_target_smoke can pin the spotlight. The lever is real —
			# Farm._pump_for_icon pumps the owning faction on each incorporation;
			# τ=300s decay pulls it back.
			var sp_have := ""
			if qm and qm.has_method("soul_purity_now"):
				sp_have = "%.2f/" % qm.soul_purity_now()
			return "you · Tr(ρ²) %s%s — Icon (%s): F track, R take. Fades ~5 min." % [sp_have, _bar(tgt), ToolConfig.hat_key("icon")]
		"biome_evolving":
			# A biome you haven't found yet reads as an impossible ask (marathon
			# #4: "requires BloodLedger to be active" with no verb) — teach
			# discovery when it isn't loaded.
			var evb := str(pred.get("biome", ""))
			var loaded := bool(qm.atom_count_in(evb) > 0) if (qm and qm.has_method("atom_count_in")) else true
			if loaded:
				return "%s evolving" % evb
			# A place is charted from the graph that holds it: its price is the tree's row.
			var price := ""
			for row in CampaignRuntime.tree_rows():
				if row is Dictionary and str(row.get("name", "")) == evb:
					var row_price = row.get("price", {})
					if row_price is Dictionary and not row_price.is_empty():
						var parts: Array[String] = []
						for emoji in row_price:
							parts.append(GlyphLanguage.count(str(emoji), int(row_price[emoji])))
						price = "".join(parts)
			var chart_how := "%s: %s Chart on the register it hangs from, in the graph that holds it" % [_home_of("chart"), _key_of("chart")]
			if price == "":
				return "%s awake — %s" % [evb, chart_how]
			return "%s awake — %s, then %s" % [evb, price, chart_how]
		"biome_explored":
			return "attend every plot in %s — %s: select a bubble, tap it again (or %s)" % [str(pred.get("biome", "?")), _home_of("attend"), _key_of("attend")]
		"icon_incorporated":
			var ib := str(pred.get("biome", ""))
			return "incorporate %s/%s%s — %s: %s tracks, %s incorporates" % [
					str(pred.get("north", "")), str(pred.get("south", "")), (" in " + ib) if ib != "" else "",
					verb_home("icon"), _key_of("toggle_berry_track"), _key_of("incorporate_icon")]
		"home_biome_has_emoji":
			return "plant %s in a home land — %s: %s Grow plants it" % [
					str(pred.get("emoji", "")), _grow_home(), _key_of("inject_icon")]
		"active_biome_is":
			# The wayfinding gate: arrival is the whole ask. The objective banner's
			# travel line already names the orb + key while you're elsewhere; this
			# gloss names the same door so the two never disagree on the verb.
			# A place is entered through a register of the graph above it (Chart)
			# and left by Up; the rail and its keys only list charted siblings.
			return "stand in %s — %s: %s Chart on its register to go in, %s Up to go out; the left rail lists charted siblings" % [
				str(pred.get("biome", "?")), _home_of("chart"), _key_of("chart"), _key_of("ascend")]
		"story_flag_set":
			# Speak the beat's display name, not the internal id ("flag
			# 'village_identity' set" read as a dead end to playtesters).
			var fid := str(pred.get("id", ""))
			var disp := fid
			if qm and qm.has_method("flag_display_name"):
				disp = str(qm.flag_display_name(fid))
			return "after the beat '%s'" % disp
		"story_flag_any":
			# The branch-choice predicate: ANY one of the named beats satisfies
			# it — spell the alternatives so the choice reads as a choice.
			var names: Array[String] = []
			for aid in pred.get("ids", []):
				var adisp := str(aid)
				if qm and qm.has_method("flag_display_name"):
					adisp = str(qm.flag_display_name(str(aid)))
				names.append("'%s'" % adisp)
			return "choose one door — any of: %s" % ", ".join(names)
		"signature_growth_gte":
			return "learn %d new icon%s — %s: F tracks, R incorporates" % [maxi(1, itgt), "s" if itgt > 1 else "", verb_home("icon")]
		"atom_count_gte":
			# The act-4/5 buildout gate — teach the verb (marathon #3: five legs
			# never planted an icon because nothing said to).
			var acb := str(pred.get("biome", ""))
			var ac_have := int(qm.atom_count_in(acb)) if (qm and qm.has_method("atom_count_in")) else -1
			var ac_str := ("%d/%d" % [ac_have, itgt]) if ac_have >= 0 else str(itgt)
			return "settle %s atoms in %s — %s: %s Grow plants a word you know" % [ac_str, acb, _grow_home(), _key_of("inject_icon")]
		"atom_diversity_gte":
			var ad_have := int(qm.atom_diversity_now()) if (qm and qm.has_method("atom_diversity_now")) else -1
			var ad_str := ("%d/%d" % [ad_have, itgt]) if ad_have >= 0 else str(itgt)
			return "%s kinds of atom across your lands — grow new icons (%s: %s Grow); chart new places (%s: %s Chart)" % [ad_str, _grow_home(), _key_of("inject_icon"), _home_of("chart"), _key_of("chart")]
		"atom_in_biome":
			# The Act-5 fork's actual gate — for months this glossed as bare set
			# notation ("Village ∋ 💧") with no verb, leaving the game's one
			# real narrative choice undiscoverable. Teach the plant verb AND
			# the full-ring escape hatch (Village runs zero-slack).
			return "seat %s in %s — %s: %s Grow plants it; ring full? %s Cull one first" % [
					str(pred.get("atom", "")), str(pred.get("biome", "")), _grow_home(), _key_of("inject_icon"), _key_of("cull")]
		"biome_attractor_emoji_gte":
			return "%s attractor[%s] ≥ %s" % [str(pred.get("biome", "")), str(pred.get("emoji", "")), _bar(tgt)]
		"biome_eigenvalue_gap_gte":
			return "%s gap ≥ %s" % [str(pred.get("biome", "")), _bar(tgt)]
		"biome_spectral_gap_gte":
			# Live now→target, same shape as atom_count_gte's N/M — the gap
			# gates the ENDING and read as a black box with no current value.
			var gg_biome := str(pred.get("biome", ""))
			var gg_now: float = qm.spectral_gap_in(gg_biome) if (qm and qm.has_method("spectral_gap_in")) else -1.0
			var gg_live := ("gap %.2f → need ≥ %s" % [gg_now, _bar(tgt)]) if gg_now >= 0.0 else ("gap ≥ %s" % _bar(tgt))
			return "%s rigid: %s — the Microscope page reads it" % [gg_biome, gg_live]
		"biome_spectral_gap_lte":
			var gl_biome := str(pred.get("biome", ""))
			var gl_now: float = qm.spectral_gap_in(gl_biome) if (qm and qm.has_method("spectral_gap_in")) else -1.0
			var gl_live := ("gap %.2f → need ≤ %s" % [gl_now, _bar(tgt, true)]) if gl_now >= 0.0 else ("gap ≤ %s" % _bar(tgt, true))
			return "%s plural: %s — unseat a heavy word (%s Q), seat a stranger one (R); the Microscope page reads it" % [
					gl_biome, gl_live, verb_home("icon")]
		"biome_energy_variance_gte":
			return "%s restless ≥ %s" % [str(pred.get("biome", "")), _bar(tgt)]
		"biome_energy_variance_lte":
			return "%s settled ≤ %s" % [str(pred.get("biome", "")), _bar(tgt, true)]
		"biome_purity_trending":
			return "%s purity↑" % str(pred.get("biome", ""))
		"coherence_at_least":
			return "coherence ≥ %s" % _bar(tgt)
		"purity_at_least":
			return "purity ≥ %s" % _bar(tgt)
		"entropy_at_most":
			return "entropy ≤ %s" % _bar(tgt, true)
		"mutual_information_at_least":
			return "entanglement (MI) ≥ %s" % _bar(tgt)
		"gate_sequence_contains":
			var gname := str(pred.get("gate", "?")).strip_edges().to_lower()
			var gcount := int(pred.get("count", 1))
			# Farm verbs speak as taps, not as gate names. The "(key)" form is
			# load-bearing: predicate_target_smoke pins hat-kind prose to the
			# same key target() returns.
			match gname:
				"measure":
					return "Strike ×%d — %s: select a live bubble, tap it again (or %s); strike again when it has spread" % [gcount, _home_of("measure"), _key_of("measure")]
				"reap":
					return "Reap the season ×%d — %s: %s" % [gcount, _home_of("reap"), ToolConfig.verb_phrase("reap")]
				"pop":
					return "Gather ×%d — %s: select a struck bubble, hold it or right-click it (or %s)" % [gcount, _home_of("pop"), _key_of("pop")]
				"attend":
					return "Attend ×%d — %s: select a sleeping plot, tap it again (or %s)" % [gcount, _home_of("attend"), _key_of("attend")]
				"orbit":
					return "Look around — click and drag the empty dark to turn the 3D graph"
				"batch_strike":
					return "Mass Strike — Shift-select the bubbles, then Shift+R (the forest collapses)"
				"batch_gather":
					return "Mass Gather — with them still selected, Shift+Q pulls what they banked"
				"plant", "inject_icon":
					return "Plant ×%d — %s: empty plot, R (need 5🌱 from Forest + 13 of the south pole)" % [gcount, verb_home("icon")]
				"hadamard":
					return "Superpose ×%d — %s: tap E" % [gcount, verb_home("druid")]
			var gframe := gate_frame(gname)
			var ghome := (" — %s: gate a focused plot" % verb_home(gframe)) if gframe != "" else ""
			return "%s ×%d%s" % [gate_glyph(str(pred.get("gate", "?"))), gcount, ghome]
		"gate_order":
			# The braid word, spelled as the player will drill it: "H → CNOT".
			var word: Array = pred.get("gates", [])
			var pretty: Array[String] = []
			for g in word:
				pretty.append(gate_glyph(str(g)))
			return "in order: %s" % " → ".join(pretty)
		"dynamics_at_most":
			return "stillness — motion ≤ %s" % _bar(tgt, true)
		"dynamics_at_least":
			return "breathing — motion ≥ %s" % _bar(tgt)
		"purity_at_most":
			return "let it gray — Tr(ρ²) ≤ %s" % _bar(tgt, true)
		"coherence_fell":
			var width := QuestMath.width_of(pred)
			return "watch it fade — coherence %s → ≤ %s" % [
					_bar(QuestMath.rising_bar(float(pred.get("from", 0.3)), width)),
					_bar(QuestMath.falling_bar(float(pred.get("to", 0.15)), width), true)]
		"attractor_emoji_gte":
			return "deep state[%s] ≥ %s" % [str(pred.get("emoji", "")), _bar(tgt)]
		"eigenvalue_gap_gte":
			return "compass gap ≥ %s" % _bar(tgt)
		"frozen_loops_gte":
			return "close %d berry loop%s — %s: F tracks" % [itgt, "s" if itgt != 1 else "", verb_home("icon")]
		"loops_linked":
			return "🪢 link %d loops — winding ≥ %d" % [int(ceil(QuestMath.rising_bar(
					QuestMath.LINKED_LOOPS, QuestMath.SOFT_WIDTH["frozen_loops_gte"]))), itgt]
		"winding_gte":
			return "🪢 mutual winding ≥ %d" % itgt
		"biome_frozen_loops_gte":
			return "bank %d loop%s in %s — %s: F tracks" % [itgt, "s" if itgt != 1 else "", str(pred.get("biome", "?")), verb_home("icon")]
		"biome_loops_linked":
			return "🪢 link loops in %s — winding ≥ %d" % [str(pred.get("biome", "?")), itgt]
		"bridge_built_gte":
			return "🌉 raise %d span%s" % [int(pred.get("value", 1)), "s" if int(pred.get("value", 1)) != 1 else ""]
		"bridge_braids_gte":
			return "🪢 braid the span ×%d" % int(pred.get("value", 1))
		"bridge_fused_gte":
			return "⚛ fuse %d bridge%s" % [int(pred.get("value", 1)), "s" if int(pred.get("value", 1)) != 1 else ""]
		"biome_betti_gte":
			return "🧭 %s needs %d loop%s in its coupling graph (β₁) — %s R adds icons; cycles make places invariants live" % [
				str(pred.get("biome", "?")), int(pred.get("count", 1)),
				"s" if int(pred.get("count", 1)) != 1 else "", verb_home("icon")]
		"biome_loop_closed_upstairs":
			return "close a lift upstairs in %s — walk the SAME loop again (%s: F tracks) until the loose ends meet (Ω ≡ 0 mod 4π)" % [
				str(pred.get("biome", "?")), verb_home("icon")]
		"biome_linking_valid":
			return "🪢 two closed lifts in %s — %s: walk two qubits each to upstairs closure; only then is linking a legal question" % [
				str(pred.get("biome", "?")), verb_home("icon")]
		"wilson_survived_flip":
			return "read the loops, then turn — %s 🧭: E reads the loop card, R flips a plot, the Wilson products hold" % verb_home("operator")
		"spinor_read":
			return "🪞 read a sign product of %+d — %s 🪞: R holds a reference home, E compares a ripe traveler against it" % [
				int(pred.get("value", -1)), verb_home("icon")]
		"winding_changed_uncut":
			return "🪢 make the winding change without cutting — %s: re-walk the partner with its axis swung, bank it, watch the integer move" % verb_home("icon")
		_:
			return t


## Compact math-formula line for a predicate — the literalist counterpart to
## summary(): where summary() hand-authors player-voice prose per type, formula()
## reads the raw config (type, target, width, count-gate-vs-soft-gate) straight
## off the predicate dict + QuestMath's width table and count-gate list, so it
## can never drift from the physics summary() paraphrases. No per-type authoring —
## one generic template covers every predicate type in FLAG_PREDICATE_TYPES.
## d1-02: rendered on Arc E-inspect (ControlsOverlay) beside summary().
## Where the end condition stands right now, as a short "now …" reading
## for the selected Charge row (owner call 2026-11-11: open-ended beats
## should show the status of their end condition; Stay Yourself sat at 0%
## with no number to watch). "" when this type has no cheap live reading —
## the row's % badge still moves.
static func live(pred: Dictionary, qm = null) -> String:
	if qm == null:
		return ""
	var farm = qm._get_active_farm() if qm.has_method("_get_active_farm") else null
	var obs: Dictionary = {}
	var sp = qm.get("_state_projection")
	if sp != null and "_last_observables" in sp and sp._last_observables is Dictionary:
		obs = sp._last_observables
	var t := str(pred.get("type", ""))
	# (An if, not a match arm: a summary() test splits this file on the last
	# soul-purity arm.)
	if t == "soul_purity_gte" and qm.has_method("soul_purity_now"):
		return "now Tr(ρ²) %.2f, needs %s (fully mixed is ~%.2f)" % [float(qm.soul_purity_now()), _bar(QuestMath.fire_target(pred)), _soul_floor(farm)]
	match t:
		"biome_state_gte", "biome_state_lte":
			var m := _marginal(farm, str(pred.get("biome", "")), str(pred.get("atom", "")))
			if m >= 0.0:
				return "now %s %d%%, needs %s %d%%" % [str(pred.get("atom", "")), int(round(m * 100.0)),
						"≥" if t == "biome_state_gte" else "≤", int(_bar(QuestMath.fire_target(pred) * 100.0, t == "biome_state_lte", 0))]
		"purity_at_most", "purity_at_least":
			if obs.has("purity"):
				return "now Tr(ρ²) %.2f in %s" % [float(obs.get("purity", 0.0)), str(obs.get("biome", "here"))]
		"coherence_at_least", "coherence_fell":
			if obs.has("coherence"):
				return "now coherence %.2f in %s" % [float(obs.get("coherence", 0.0)), str(obs.get("biome", "here"))]
		"mutual_information_at_least":
			var mi := float(obs.get("max_mutual_information", -1.0))
			if mi >= 0.0:
				return "now %.2f bits" % mi
		"bridge_built_gte", "bridge_braids_gte", "bridge_fused_gte":
			if farm != null and "bridge_register" in farm and farm.bridge_register != null:
				var field: String = {"bridge_built_gte": "built_total", "bridge_braids_gte": "braids_total",
						"bridge_fused_gte": "fused_total"}[t]
				return "now %d of %d" % [int(farm.bridge_register.get(field)), int(pred.get("value", 1))]
		"biome_frozen_loops_gte", "biome_loops_linked", "biome_loop_closed_upstairs", "biome_linking_valid":
			var br = _berry_register(farm, str(pred.get("biome", "")))
			if br != null:
				var frozen: Array = br.frozen_loops()
				if t == "biome_frozen_loops_gte":
					return "now %d banked of %d" % [frozen.size(), int(pred.get("count", 1))]
				if t == "biome_loops_linked":
					var w := absi(KnotRegister.max_mutual_winding(frozen)) if frozen.size() >= 2 else 0
					return "now %d loop%s banked, winding %d" % [frozen.size(), "" if frozen.size() == 1 else "s", w]
				var closed := KnotRegister.closed_lift_curves(frozen).size()
				return "now %d closed lift%s of %d" % [closed, "" if closed == 1 else "s",
						1 if t == "biome_loop_closed_upstairs" else 2]
		"winding_changed_uncut":
			if obs.has("winding_values_seen"):
				return "now %d winding value%s seen (2 needed)" % [int(obs.get("winding_values_seen", 0)),
						"" if int(obs.get("winding_values_seen", 0)) == 1 else "s"]
	return ""


## A target as printed: rounded to `places` toward the side that completes (up
## for "at least", down for "at most"), so reaching the named number is enough.
static func _bar(x: float, falling: bool = false, places: int = 2) -> String:
	var step := pow(10.0, places)
	var units: float = floor(x * step + 0.000001) if falling else ceil(x * step - 0.000001)
	return "%.*f" % [places, units / step]


static func _soul_floor(farm) -> float:
	var n := 0
	if farm != null and "faction_density" in farm and farm.faction_density != null \
			and farm.faction_density.has_method("get_size"):
		n = int(farm.faction_density.get_size())
	return 1.0 / float(n) if n > 0 else 0.0


static func _marginal(farm, biome_name: String, atom: String) -> float:
	if farm == null or farm.grid == null:
		return -1.0
	var b = farm.grid.get_biome(biome_name)
	if b == null or b.get("quantum_computer") == null or b.quantum_computer.register_map == null:
		return -1.0
	var reg = b.quantum_computer.register_map
	if not reg.coordinates.has(atom) or not ("viz_cache" in b) or b.viz_cache == null:
		return -1.0
	var coord: Dictionary = reg.coordinates[atom]
	var qubit := int(coord.get("qubit", -1))
	if qubit < 0:
		return -1.0
	var snap: Dictionary = b.viz_cache.get_snapshot(qubit)
	return float(snap.get("p1" if int(coord.get("pole", 0)) == 1 else "p0", 0.0))


static func _berry_register(farm, biome_name: String):
	if farm == null or farm.grid == null:
		return null
	var b = farm.grid.get_biome(biome_name)
	if b == null or b.get("quantum_computer") == null:
		return null
	return b.quantum_computer.berry_register


static func formula(pred: Dictionary) -> String:
	var t := str(pred.get("type", "?"))
	# Structural gate-ledger counts author `count`, not `value`. Reading
	# value (default 0) printed "gate_sequence_contains.reap ≥ 0 ·
	# soft_gate(x, 0, 0.05), fires ~0.043" on the Arc face — engine dialect
	# for "do this once".
	if t == "gate_sequence_contains":
		var n := int(pred.get("count", 1))
		return "%s ×%d  ·  structural count, fires at %d" % [_formula_subject(pred, t), n, n]
	if t == "gate_order":
		return "in-order subsequence  ·  structural fraction"
	var center: float = float(pred.get("value", pred.get("count", 0.0)))
	var is_count: bool = t in QuestMath.COUNT_GATE_TYPES
	var width: float = QuestMath.width_of(pred)
	var falling := QuestMath.is_falling(t)
	var op := "≤" if falling else "≥"
	var subject := _formula_subject(pred, t)
	var gate_kind := "count_gate" if is_count else "soft_gate"
	if is_count:
		# Fires exactly AT the authored number — no width-shifted target to report.
		return "%s %s %s  ·  %s, width %s" % [subject, op, _num(QuestMath.center_of(pred)), gate_kind, _num(width)]
	return "%s %s %s  ·  %s(x, %s, w=%s), fires ~%s" % [subject, op, _num(center), gate_kind, _num(center), _num(width),
			_num(float(_bar(QuestMath.fire_target(pred), falling, 3)))]


## Compact float formatting for formula() — GDScript's String % operator has no %g,
## so trim trailing zeros off a fixed 3-decimal render by hand (3.000 → 3, 0.437 → 0.437).
static func _num(x: float) -> String:
	var s := "%.3f" % x
	if not s.contains("."):
		return s
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
	return s


## The "x" side of the formula — the observable/count the predicate reads, named
## from whatever identifying fields the predicate dict carries (biome/atom/
## faction/channel/emoji), falling back to the bare type name. It is printed, so a
## faction is written with its pair.
static func _formula_subject(pred: Dictionary, t: String) -> String:
	var parts: Array[String] = [t]
	for key in ["biome", "atom", "faction", "channel", "emoji", "gate"]:
		if pred.has(key):
			var part := str(pred[key])
			parts.append(FactionRegistry.display_name(part) if key == "faction" else part)
	return ".".join(parts)


## Short display glyph for a gate dispatch name ("hadamard" → "H").
static func gate_glyph(gate_name: String) -> String:
	match gate_name.strip_edges().to_lower():
		"hadamard": return "H"
		"cnot": return "CNOT"
		"cz": return "CZ"
		"swap": return "SWAP"
		"bell": return "Bell"
		"ghz": return "GHZ"
		"cluster": return "Cluster"
		"measure": return "Strike"
		"reap": return "Reap"
		"pop": return "Gather"
		"attend": return "Attend"
		"pauli_x": return "X"
		"pauli_y": return "Y"
		"pauli_z": return "Z"
		"s_gate": return "S"
		"t_gate": return "T"
		"sdg": return "S†"
		"tdg": return "T†"
		"rx": return "Rx"
		"ry": return "Ry"
		"rz": return "Rz"
		_: return gate_name.to_upper()
