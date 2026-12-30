---
term: width
short_def: The transition-zone size of a soft gate — how far past center it takes to fire.
related: [soft_gate]
since: 2026-07-17
status: canonical
---

**Width** is the second parameter of every [soft gate](soft_gate.md): it sets how wide
the `0 → 1` transition zone is around `center`. A narrow width makes the gate feel
almost like a hard threshold (score swings from near-0 to near-1 over a small range of
`x`); a wide width spreads partial credit over a broad range, so the progress bar moves
visibly long before the gate fires.

Defaults are per predicate-type (`QuestMath.SOFT_WIDTH`, read through
`QuestMath.width_of` by the scorers and the gloss alike), chosen by the
scale of what's being measured — the design rule
(`Core/Quests/QuestMath.gd` header comment):

- physics observables in `[0, 1]` (coherence, purity) → width ≈ **0.05**
- integer counts (berries, atoms, signature size) → width ≈ **1.5–2.0**
- accumulated phase/time → width ≈ **0.1**
- spectral gap (range `0–0.3`) → width ≈ **0.02–0.03**

The types in `QuestMath.WIDTH_OVERRIDE_TYPES` (standing, signature size and growth,
spectral gap) also read a predicate's own `"width"` field in JSON, so a single beat can
fire crisply without moving the shared default other flags of the same type rely on
(`QuestMath.width_of`). A `width` written on any other type is not read.

Width directly sets the gap between a soft gate's authored `value` and its real firing
point: `fire_value = center + width · atanh(2·0.85 − 1)`. A wider width means a bigger
gap, which is why the gloss prints the firing point (`QuestMath.fire_target`), rounded
toward the side that completes, and not the authored `value`.
