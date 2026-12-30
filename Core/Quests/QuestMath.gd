class_name QuestMath
extends RefCounted

## Differentiable math primitives for quest and story-flag evaluation.
##
## Replaces hard threshold comparisons (x >= t → bool) with smooth surfaces
## (x near t → float in [0,1]).  All functions are C∞ everywhere.
##
## Design note on widths:
##   Physics observables [0,1] — use width ≈ 0.05 (5% transition zone).
##   Integer counts           — use width ≈ 1.5  (smooth over ~3 units).
##   Accumulated phase/time   — use width ≈ 0.1  (10% of a unit).
##   Spectral gap (0–0.3)    — use width ≈ 0.02 (tighter, smaller range).


## The score a predicate (or the smooth_and of several) must reach to complete
## a quest or fire a flag.
const COMPLETION_BAR := 0.85

## Per-type soft_gate widths, the one table: both scorers (QuestManager's flag
## arms and QuestStateProjectionService) and the gloss read it through width_of.
## Types not listed use DEFAULT_SOFT_WIDTH.
const DEFAULT_SOFT_WIDTH := 0.05
const SOFT_WIDTH := {
	"berry_consumed_count_gte": 1.5,
	"berry_total_phase_gte": 0.1,
	"signature_size_gte": 2.0,
	"atom_count_gte": 1.5,
	"atom_diversity_gte": 2.0,
	"soul_purity_gte": 0.1,
	"bridge_built_gte": 0.75,
	"bridge_braids_gte": 1.0,
	"bridge_fused_gte": 0.75,
	"biome_frozen_loops_gte": 0.75,
	"biome_loops_linked": 0.5,
	"biome_betti_gte": 0.75,
	"frozen_loops_gte": 0.75,
	"loops_linked": 0.5,
	"winding_gte": 0.75,
	"dynamics_at_most": 0.08,
	"dynamics_at_least": 0.08,
	"mutual_information_at_least": 0.1,
	"eigenvalue_gap_gte": 0.02,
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

## Types scored by count_gate: they complete exactly AT the authored number
## ("≥ 3" means 3, not 3 + width·atanh), so displays quote that number.
# The bridge and loop counts used the centred soft_gate, so "fuse 1 bridge"
# scored 0.5 after the one fusion a bridge allows — The Fusion could never
# fire (dx3, 2026-11-11).
const COUNT_GATE_TYPES: Array[String] = [
	"berry_consumed_count_gte", "signature_size_gte", "atom_count_gte", "atom_diversity_gte",
	"bridge_built_gte", "bridge_braids_gte", "bridge_fused_gte",
	"biome_frozen_loops_gte", "biome_betti_gte", "standing_gte",
]

## Types whose authored number is floored at 1 by the scorer.
const AT_LEAST_ONE_TYPES: Array[String] = [
	"bridge_built_gte", "bridge_braids_gte", "bridge_fused_gte",
	"biome_frozen_loops_gte", "biome_betti_gte", "frozen_loops_gte",
	"biome_loops_linked", "loops_linked", "winding_gte",
]

## loops_linked also asks for this many banked loops (scored at the
## frozen_loops_gte width).
const LINKED_LOOPS := 2.0


## Types whose scorer reads a predicate's own `width`. A `width` written on any
## other type is not read: that type is scored at its width in the table.
const WIDTH_OVERRIDE_TYPES: Array[String] = [
	"standing_gte", "signature_size_gte", "signature_growth_gte",
	"biome_spectral_gap_gte", "biome_spectral_gap_lte",
]


## The width the scorer uses for `pred`: its type's, or its own `width` where the
## type reads one.
static func width_of(pred: Dictionary) -> float:
	var t := str(pred.get("type", ""))
	var by_type := float(SOFT_WIDTH.get(t, DEFAULT_SOFT_WIDTH))
	return float(pred.get("width", by_type)) if t in WIDTH_OVERRIDE_TYPES else by_type


## A bar as printed: rounded to `places` toward the side that completes (up for
## "at least", down for "at most"), so reaching the printed number is enough.
static func toward_completion(x: float, falling: bool = false, places: int = 2) -> float:
	var step := pow(10.0, places)
	var units: float = floor(x * step + 0.000001) if falling else ceil(x * step - 0.000001)
	return units / step


## The authored number the scorer centres its gate on (`value`, or `count`).
static func center_of(pred: Dictionary) -> float:
	var t := str(pred.get("type", ""))
	var fallback := 1.0 if t in AT_LEAST_ONE_TYPES else 0.0
	var authored := float(pred.get("value", pred.get("count", fallback)))
	if t == "frozen_loops_gte":
		authored = float(pred.get("count", 1))
	return maxf(1.0, authored) if t in AT_LEAST_ONE_TYPES else authored


## True for "at most" types, scored on soft_gate_inv.
static func is_falling(type_name: String) -> bool:
	return type_name.ends_with("_lte") or type_name.ends_with("_at_most")


## The x at which a rising gate reaches the completion bar.
static func rising_bar(center: float, width: float) -> float:
	return fire_value(center, width, COMPLETION_BAR)


## The x at which a falling gate (soft_gate_inv) reaches the completion bar.
static func falling_bar(center: float, width: float) -> float:
	return 2.0 * center - rising_bar(center, width)


## The value the player must actually reach for `pred` alone to complete.
static func fire_target(pred: Dictionary) -> float:
	var t := str(pred.get("type", ""))
	var center := center_of(pred)
	if t in COUNT_GATE_TYPES:
		return center
	if is_falling(t):
		return falling_bar(center, width_of(pred))
	return rising_bar(center, width_of(pred))


static func soft_gate(x: float, center: float, width: float = 0.05) -> float:
	## Smooth rising step: 0→1 as x crosses center, over a zone of ±width.
	## At x = center: exactly 0.5.  Mathematically: σ(tanh).
	return 0.5 * (1.0 + tanh((x - center) / maxf(width, 1e-6)))


static func soft_gate_inv(x: float, center: float, width: float = 0.05) -> float:
	## Smooth falling step: 1→0 as x crosses center (for "at most" predicates).
	return 1.0 - soft_gate(x, center, width)


static func fire_value(center: float, width: float = 0.05, fire_threshold: float = 0.85) -> float:
	## The x at which soft_gate(x, center, width) first reaches `fire_threshold` — i.e. the
	## REAL target a "≥ center" predicate must hit to actually fire, since soft_gate is only
	## 0.5 AT center. Inverse of soft_gate: x = center + width·atanh(2·fire − 1).
	## (atanh hand-rolled — not guaranteed in GDScript's global scope.)
	var f := clampf(fire_threshold, 0.5, 0.999)
	var y := 2.0 * f - 1.0
	return center + maxf(width, 1e-6) * 0.5 * log((1.0 + y) / (1.0 - y))


static func count_gate(x: float, center: float, width: float = 1.5, fire_threshold: float = 0.85) -> float:
	## Soft gate for INTEGER COUNTS ("≥ N berries"). Plain soft_gate is only 0.5
	## at the authored N, so "≥ 3" silently demanded ~4.3 — every count display
	## lied by the soft-gate offset (fleet #3: nine testers stalled on it). This
	## shifts the center down so the gate reaches fire_threshold exactly AT the
	## authored count: still smooth partial progress, but N means N.
	var offset := fire_value(0.0, width, fire_threshold)
	return soft_gate(x, center - offset, width)


static func smooth_and(scores: Array) -> float:
	## Geometric mean of scores: ALL must be high for result to be high.
	## Penalises weakest link without zeroing out on any single low score.
	if scores.is_empty():
		return 0.0
	var prod := 1.0
	for s in scores:
		prod *= clampf(float(s), 0.0, 1.0)
	return pow(prod, 1.0 / scores.size())


static func smooth_accumulate(elapsed: float, gate: float, delta: float,
		drain_rate: float = 1.0) -> float:
	## Continuous timer: accumulates proportionally to gate (how on-target the
	## state is), drains at drain_rate × (1 − gate) when off-target.
	## drain_rate = 1.0 → symmetric: time above = time below to cancel out.
	## drain_rate = 2.0 → aggressive: drops below cost twice as much.
	var net := delta * gate - delta * (1.0 - gate) * drain_rate
	return maxf(0.0, elapsed + net)
