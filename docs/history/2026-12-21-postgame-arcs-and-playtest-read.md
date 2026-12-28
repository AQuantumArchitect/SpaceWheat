# Post-game arcs, and a playtest read of What Fades and The Loom

*Dated 2026-12-21, issue #97 (step 5(d) of
[ARC_CHARGE_STRUCTURE](../design/ARC_CHARGE_STRUCTURE.md)). A record of the
moment. The live arc lists are in [CAMPAIGN](../CAMPAIGN.md).*

No human has reached either post-game campaign. Before regrouping, the 27 beats
were read against the code: spec, evaluator, the keys that make each predicate
true. **Nothing here was run in the engine.** Godot was not available in the
session, and no honest drive goes past Act 3 of the Demos. Every verdict below is
a code read, and "not verified" marks what the read could not settle.

## The regroup

Before: every beat was its own one-step, one-charge arc with the beat's id (27
arcs). After: one top-level arc per act. Threads that run in parallel inside an
act are nested arcs side by side in one step. `>` is the next step.

| Campaign | Act | Arc | Steps | Peak |
|---|---|---|---|---|
| What Fades | 1 | `fades_five_lights` Five Lights | lantern_door > chain_ends > lantern_teaching > lantern_wakes > chain_flipped | 1 |
| What Fades | 2 | `fades_wet_country` What Fades | the_crossing > the_gray > watching_keeps | 1 |
| What Fades | 3 | `fades_open_water` Verbs of the Open | one step: arcs `fades_verbs` and `fades_basin` | 2 |
| | | ↳ `fades_verbs` The Verbs Come Home | the_verbs_come_home > the_first_contract | 1 |
| | | ↳ `fades_basin` The Basin and the Chain | the_basin > the_chain_tested > hiding_in_the_light | 1 |
| What Fades | 4 | `fades_door` The Door Stays Open | the_rite > the_door_stays_open | 1 |
| The Loom | 1 | `loom_braids` Words You Were Never Given | one step: arcs `loom_braid` and `loom_loops` | 3 |
| | | ↳ `loom_braid` The Braid Cares About Order | braid_order > braid_word | 1 |
| | | ↳ `loom_loops` The Second Loop | second_loop > the_knot, loop_came_home | 2 |
| The Loom | 2 | `loom_span` The Span and the Compass | the_span, turned_compass | 2 |
| The Loom | 3 | `loom_holds` What Holds | one step: arcs `loom_alphabet` and `loom_fence` | 2 |
| | | ↳ `loom_alphabet` The Braid Alphabet | braid_alphabet > the_fusion | 1 |
| | | ↳ `loom_fence` The Fence Remembers | fence_remembers > the_number_lied | 1 |
| The Loom | 4 | `loom_upstairs` Close It Upstairs | close_it_upstairs | 1 |

- **Stricter than `requires`: nowhere.** Every step edge is already a `requires`
  edge, so folding the step order adds no wait. `story_flags.json` is byte for byte
  what it was, and so is the order in which beats open.
- **The single-charge arc.** Only `loom_upstairs` has one charge. It is The Loom's
  ending and the only beat in its act.
- **Beat ids and text did not change.** Arc titles are the chapter titles, or for
  nested arcs the thread's first lesson.
- **What a player sees.** On the Arc page, charges group under the arc's title and
  nested arcs are indented with `›`. Accept is still one beat at a time
  (`accept_arc` is step 3 of the design and is not built). The page shows only the
  innermost arc's title, so a wrapper's title (e.g. "Verbs of the Open") appears
  nowhere yet.
- **Tests that pin arc ids:** `tests/test_campaign_arcs.py`
  (`POSTGAME_ARCS` and the post-game tests after it). The Demos one-charge pin now
  covers the Demos only (44 beats).
- **A tooling fix that came with it.** `tools/campaign/fixture_order.py` planned
  ancestors from the raw spec, while `CampaignFixture.gd` walks the compiled
  (folded) flags. The first regroup with a stricter step would have split the two.
  It now plans from `spec.fold_arc_order`.

## Playtest read: what is broken or unreachable

On read, all 27 beats are wired: every predicate type has an evaluator, every gate
name is recorded by some player action, and every chart, atom, faction and
parameter exists. `validate.py` was run and reports nothing on either campaign.
The problems are in what the predicates measure.

### The Loom

| Beat | Verdict | Why |
|---|---|---|
| `the_knot` | **Broken as authored** | `biome_loops_linked` scores `soft_gate(winding, 2, 0.5)` (`QuestManager.gd`, `"biome_loops_linked"`). That is 0.5 at winding 2, and it fires at 0.85 only from winding ≈ 2.43, so it needs 3. A frozen loop usually winds about once. The fix is `QuestMath.count_gate`, which every other count uses |
| `the_number_lied` | **Pre-satisfied** | `winding_changed_uncut` counts distinct winding values seen since two loops existed (`QuestStateProjectionService.gd`, `_winding_witness`). Only the biome you stand in is observed. If the player stood in the Starter Forest while its first two loops were unlinked (winding 0), then the knot's own value makes two, so it can complete on accept. Driving the knot through several windings makes this likelier. The witness is not saved and starts over on load |
| `fence_remembers` | Risk: pre-satisfied | Its receipt is stamped by any qualifying gauge flip, even before the beat opens. `inspected` is never reset, and "Wilson unchanged" holds trivially with no cycles |
| `loop_came_home` | Risk | Marking the stay-home plot also starts tracking it, so the reference walks too. Reading −1 depends on timing, which the hint does not explain |
| `braid_word` | Risk | SWAP·CNOT·SWAP on an existing Bell pair can drop MI to 0, and the hint does not say to superpose first. SWAP may sit on the second submenu page |
| `the_span` | Risk | The hint leaves out the two-biome anchoring step. The offer body is headed "The Braid Alphabet", the next beat's name |
| `braid_alphabet` | Risk: thin | It only needs 4 braids in total, one more than `the_span` |
| `close_it_upstairs` | Risk | The total Ω of consecutive laps must land within about 1 rad of 4πk. No guide walk exists for `biome_loops_linked`, `winding_changed_uncut`, `biome_loop_closed_upstairs` or `biome_linking_valid` (fallback not verified) |
| others | OK on read | `braid_order`, `second_loop`, `turned_compass`, `the_fusion` |

The ending does not need `braid_order`, `braid_word`, `the_span`, `braid_alphabet`
or `the_fusion`. `the_fusion` is a dead end.

### What Fades

| Beat | Verdict | Why |
|---|---|---|
| `watching_keeps` | **Lesson broken** | The Zeno Latch has no drain. `LindbladBuilder` builds a decay only when its target emoji is seated in the biome. The Zeno Latch seats only 🪔/📯, so every drain it lists is skipped unless the player seats a target (e.g. adds 🗑), and nothing asks them to. 📯 ≥ 0.35 comes from plain oscillation. The 6 `measure` gates are a lifetime count, which any player who finished the Demos will almost certainly have met. The hint ("strike 📯 again and again") does not raise 📯 |
| `hiding_in_the_light` | **Lesson broken** | Same cause: 🗑 is not seated in the Nulling Chamber by default, so 🔭's leak is not built and there is nothing to hide from |
| `the_chain_tested` | **Can stall in place** | Opening Lanternfall's regime adds no operators (the targets are unseated), so purity stays 1 there. `purity_at_most` reads the biome you stand in, so it completes only elsewhere, the opposite of its hint |
| `the_crossing`, `the_gray` | Risk | `coherence_*` and `purity_*` read the biome you stand in, not a named one. `the_crossing` can be met in the Village |
| `the_rite` | Risk: half pre-satisfied | `reap` ×2 is a lifetime count, almost certainly met during the Demos. Only the 3 Gilded berries are real work. Culling the Gilded Rot may reset them (not verified) |
| `chain_flipped` | Risk | Lanternfall is closed until `the_chain_tested`, so 📯 oscillates rather than disperses. The objective holds only at moments |
| `lantern_teaching` | Nit | Its `width: 0.02` is ignored. State checks use the fixed 0.05 |
| `chain_ends` | Not verified | Whether a fresh Lanternfall already sits at 🪔 ≥ 0.52 |
| others | OK on read | `lantern_door`, `lantern_wakes`, `the_verbs_come_home`, `the_first_contract`, `the_basin`, `the_door_stays_open` |

`the_verbs_come_home` and `the_first_contract` are off the path to the ending.

### Common causes (for follow-up issues)

1. **Lifetime gate counters.** `gate_sequence_contains` has no baseline at offer
   time, so any count already met in the Demos passes on accept.
2. **Location-blind scalars.** `coherence_*` and `purity_at_most` take no `biome`.
3. **Unseated drain targets.** The wet countries' dissipation is primed, not built,
   because the target emoji has no register unless the player seats one.
4. **Receipts stamped before the beat opens** (`spinor_read`, `wilson_survived_flip`,
   `winding_changed_uncut`).
5. **One count scored with `soft_gate`** instead of `count_gate`
   (`biome_loops_linked`).

None of these is changed here. #97 is the regroup, and these need physics and
evaluator work with their own tests.
