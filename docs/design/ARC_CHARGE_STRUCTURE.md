# Arc and Charge structure

*2026-12-25: stage 7 changed three rules below. A nested arc takes no slot in its parent (peak is an arc's own widest step, with 6 open charges per place), an arc's act is derived, and a step may wait on a nested arc beside it. The live rules are in [CAMPAIGN.md](../CAMPAIGN.md).*

*Dated 2026-12-10. Part built (2026-12-12): Arc and Charge are one page, X then Y (`Core/Story/ArcPage.gd`, `Core/Story/ChargeGlyph.gd`). There is no Charge room and no `[U]` on X. Section 3 below is the proposal: where it names `ρ.coh`, `H.gap` or a hundredths count, the pinned forms in GLYPH_LANGUAGE.md §15 ("Pinned ledger forms") replace it, and readings with no pinned form are shown as prose. Live docs: [CAMPAIGN.md](../CAMPAIGN.md),
[GLYPH_LANGUAGE.md](../GLYPH_LANGUAGE.md).*

Issue #94 promised this note in November. #95, #96, #97, #195 and #201 wait on it. The
owner's brief (playtest note, 9 Dec 2026):

> "We need a serious pass on the organization of ARC and Charge. I want it to be fractal
> depth up to 6 wide per step, so 1 arc can take up your whole charge allotment. The story
> beats need to get reworked into proper arcs with multi-step charges (some linear and many
> parallel)."

Earlier, 3 Dec: one Arc per purpose with several charges in it (#201); the Charge page's
text is attached to the arc and lost on the charge, so keep one text source (#195); every
key hint comes from data. Facts were checked against `origin/main` at `06f907d6`. "Not
verified" marks the rest.

## 1. Today, verified

Arc and Charge are two UI rooms, not data. One beat with an `offer` is one quest. Accepting
it moves the quest from `story_offers` to `active_quests`. `QuestManager.is_charge_hold`
decides the room: a signed lesson, a `category == "ARC"` quest, or any quest with a
`source_flag`. The Arc room lists offers. The Charge room lists `charge_quests()`.

Counts, re-derived from `Core/Campaign/campaign.json` with a read-only script:

| Thing | Demos | What Fades | The Loom | Total |
|---|---|---|---|---|
| Acts / chapters | 7 / 16 | 4 / 4 | 4 / 4 | 15 / 24 (3 campaigns) |
| Beats | 44 | 15 | 12 | 71 |
| Beats with an `offer` | 37 | 15 | 12 | 64 |
| Milestones (no `offer`) | 7 | 0 | 0 | 7 |

Six Act-0 lessons are not beats: they are `steps` of the `tutorial` chapter, compiled into
`tutorial_arc.json`, and `QuestManager` welds them into a chain (`chain_unlocks`). The milestones are
`first_harvest`, `loom_opens`, `druid_opens`, `milk_runs_out`, `milk_at_home`, `two_tables`,
`island_lives`.

**Parallel and linear are implicit in `requires`.** A beat requiring one beat is linear.
19 beats have several children (widest: `village_identity`, 10). 14 beats join 2 or 3
parents. `branch_group` appears once: `village_door`, 5 members. Lessons are linear by
`chain_unlocks`. The widest set of beats at one depth is 8 (depth 13, Demos): `five_doors`,
`eagle_overhead`, `serfs_ledger`, `island_stops_asking`, three `village_path_*` doors and
`ledger_opens`. A beat has at most 3 predicates.

**Caps today.** The Charge room holds any number and pages 6 rows (`MAX_VISIBLE_ITEMS`,
keys `G H J K L ;`). `QuestBoard.HANDS_MAX = 6` counts market holds only. The Arc room
shows 6 rows (`IntroVoice.doors_ahead(6)`). A child opens once its parent's door is claimed
or dismissed (`_flag_door_is_resolved`); step order below reuses this.

**Text lives on the beat and is shown twice, unequally.** `IntroVoice.quest_postcard` gives
title, `body` and an ask line. The Arc row prints all three when selected. The Charge row
(`_make_charge_row`) prints the title and ask line, not the `body`. That is the lost text of
#195. Of 64 offer hints, 45 spell a key in brackets by hand. The `lumber_flows` hint says
`Arc [X] [I]`, while the keymap in the same file puts Arc on `Y`.

## 2. The rule

An **arc** is an ordered list of **steps**. A **step** holds 1 to 6 **charges** that are
open together. A **charge** is a beat or another arc. That is the fractal.

| Charge kind | Meaning | Charge slots |
|---|---|---|
| `beat`, offered | one `offer`: accepted, worked, claimed | 1 |
| `beat`, milestone | no `offer`; completes when open and its objective holds | 0 |
| `lesson` | an Act-0 lesson (a beat in all but storage; section 8) | 1 |
| `arc` | a nested arc | 0 itself; its open step takes slots |
| `branch` | a `branch_group`, satisfied by any member | 1 |

The Charge allotment is **6 slots**. A slot is one held offered beat.

- **A step opens** when the previous step is closed and each charge has its outside
  `requires`. Step 1 needs only outside `requires`.
- **A step closes** when every charge is complete: offered beats claimed or dismissed (the
  door rule), milestones fired, nested arcs complete.
- **An arc is complete** when its last step closes. It has no state of its own. It is
  derived from fired flags and the quest ledger, so nothing new is saved.
- **An arc is on offer** in the Arc room when its first step is open: every offered beat in
  it has opened. The Arc room lists arcs, never a loose charge.
- **Accepting an arc** accepts every offered charge of its open step at once (a nested
  arc's open step too, recursively). They land on Charge together. When a step closes, the
  next step's charges land without a second Accept.
- **Milestones never wait for a step.** They fire on their own `requires`, as today.
- **Dismiss** still resolves the door. On an arc row, `Q` dismisses the open step's offers.

**Slots and overflow, one rule.** An arc's *peak* is the most slots it can need at once. A
beat is 1, a milestone 0, a step sums its charges, an arc takes the maximum over its steps.
**Accepting an arc reserves its peak. Accept is refused when `reserved + peak > 6`**, and
the refusal names the numbers ("Charge holds 4 of 6; this arc needs 3"). Why:

- A later step never overflows, so nothing is refused or queued mid-arc.
- One number, no per-arc case. A 6-wide step fills the allotment, as asked.
- The cost: a peak-6 arc blocks other Accepts until done (section 9).

**Nesting.** A nested arc's peak folds into its parent's. Validator limits: width 6 per
step, peak 6, depth 3 (`a › b › c`). Depth 3 is my default, so a header stays one line.

**Branches.** A `branch` charge names a `branch_group` and is satisfied by any member. It
reserves 1 slot. A second member taken later is a new Accept, checked by the same rule.
This matches `StoryAtlas.act_complete` (any-one-of); `CAMPAIGN.md` says the five paths can
be taken in any order. Which is meant is not verified.

`requires` stays the authority on opening. Arc order may be stricter than `requires`, never
looser. Every regroup PR lists each place it is stricter.


## 3. In the glyph language

A charge is a **bra with a threshold and a live reading**, lit by verify:

```
spacewheat/Village@4ed9  ⟨💨| ≥ [.12]  now [.08]  🚦
```

The threshold is `predicate_fire_target`, the number the prose gloss shows (the authored
JSON value sits at 0.5 of a soft gate; fire is at 0.85). Charges of one step are **clauses
of one line**, two spaces apart. Steps nest with `›`, which §4 reads as conditioning
("given step 1, step 2"):

```
spacewheat/Village@4ed9  ⟨💨| ≥ [.12]  now [.08]  🚦   ›   ⟨⚙| ≥ [.4~]  now [.1~]  🚦
```

A nested arc is a parenthesised sub-line. That form is a proposal: `GlyphLanguage.gd`
writes no `›` lines yet. An unmet clause stays unlit; a dark register stays `?`. Marks (§6):
`x` measured, `x~` forecast, `?` dark; one `~` input makes a result `~`.

**`ledger/` scope (a proposal, not in the pinned grammar).** Ledger counts are not
registers: `berry_*`, `standing_gte`, `contracts_kept_gte`, bridge and gate counts have no
qubit to read. Proposal: `ledger/<name>` is a scope like `faction/`, with counts written
`glyph×n`, e.g. `ledger/StarterForest  3🍓 ≥ 8🍓  🚦`. Its tag would hash its declared
fields, and `tests/test_glyph_language.py` would need a grammar line. Biome-wide scalars
(coherence, purity, the H gap) are not registers either; proposed prefixes, letters like
`T` and `∇` in §7: `ρ.coh`, `ρ.purity`, `H.gap`.

### Every predicate type used in `campaign.json`
Uses in beat `objective` and `trigger` lists (99), then in the six lessons. 35 types: 33 in
beats, plus `contracts_kept_gte` and `biome_explored` in lessons only. The mark is what the
evaluator reads. `····` stands for a tag the renderer computes.

| Type | Beats | Lessons | Glyph form | Mark |
|---|---|---|---|---|
| `berry_consumed_count_gte` | 17 | | `ledger/Forest  3🍓 ≥ 8🍓` | x, ledger |
| `gate_sequence_contains` | 11 | 8 | `ledger/gates  1❗` (`📌` gather, `T` hadamard, `∇` bell, `→` reap, `✨` inject) | x, ledger |
| `biome_evolving` | 9 | | scope line alone, lit once loaded: `spacewheat/Woodlot@····  🚦` | x |
| `biome_state_gte` | 8 | | `spacewheat/Village@4ed9  ⟨💨\| ≥ [.12]` | x (`viz_cache`) |
| `atom_in_biome` | 7 | | `spacewheat/Village@····  ⟨🪵\|` lit when in scope; else `🪵?` | x |
| `standing_gte` | 6 | | `ledger/Millwright's Union  🗝 ≥ [.02]` (channel emoji, §8) | x, ledger |
| `signature_size_gte` | 4 | | `ledger/signature  14✨ ≥ 16✨` | x, ledger |
| `berry_total_phase_gte` | 3 | | `ledger/Forest  ➰ ≥ 1.4 rad` | x, ledger |
| `icon_incorporated` | 2 | | `✨ 🦅🐇` in `spacewheat/StarterForest@····` (§9) | x, ledger |
| `active_biome_is` | 2 | 1 | none honest: where you stand is not a reading; scope line only | x, observer |
| `coherence_fell` | 2 | | `ρ.coh [.3] › [.15]` (had it, lost it; high-water mark) | x, history |
| `coherence_at_least` | 2 | | `ρ.coh ≥ [.35]` | x |
| `atom_diversity_gte` | 2 | | `ledger/world  13 ≥ 15` (distinct poles, all biomes) | x |
| `purity_at_most` | 2 | | `ρ.purity ≤ [.85]` | x |
| `gate_order` | 2 | | `ledger/gates  T ⋯ ∇` (`⋯` = in this order; `›` stays conditioning) | x, history |
| `mutual_information_at_least` | 2 | | `⌢ ≥ 1 bit` over any pair; `?` until the MI cache fills | x or `?` |
| `bridge_braids_gte` | 2 | | `ledger/bridges  3➿` | x, ledger |
| `home_biome_has_emoji` | 1 | | `⟨🍼\|` in any home scope | x |
| `biome_attractor_emoji_gte` | 1 | | `spacewheat/Village@4ed9  ⟨⚙\| ≥ [.4~]` | `~` forecast |
| `atom_count_gte` | 1 | | `spacewheat/Village@····  13 ≥ 14` | x |
| `story_flag_any` | 1 | | none honest: it is the branch charge itself | n/a |
| `soul_purity_gte` | 1 | | `faction/Demos@····  ρ.purity ≥ [.5]` (the enclave's open system) | x |
| `biome_spectral_gap_gte`, `_lte` | 1, 1 | | `H.gap ≥ [.6]`, `H.gap ≤ [.2]` (reads H, state-independent) | x |
| `biome_state_lte` | 1 | | `⟨📯\| ≤ [.25]` | x |
| `biome_frozen_loops_gte` | 1 | | `spacewheat/Forest@····  2➰` | x |
| `biome_loops_linked` | 1 | | `➰➿➰  winding ≥ 2` (half credit below two loops) | x |
| `spinor_read`, `wilson_survived_flip`, `winding_changed_uncut` | 1, 1, 1 | | none honest: each is a receipt that something happened | x, receipt |
| `bridge_fused_gte` | 1 | | `ledger/bridges  1∇` | x, ledger |
| `biome_loop_closed_upstairs` | 1 | | `➰ closed (lift)`; half credit for a near end | x |
| `biome_linking_valid` | 1 | | `➰➿➰ valid` | x |
| `contracts_kept_gte` | | 1 | `ledger/Millwright's Union  1📌` (a kept delivery is a commit) | x, ledger |
| `biome_explored` | | 1 | `spacewheat/StarterForest@····  0` dark plots left | x |

With no honest form, the Charge room shows the prose gloss and no glyph line.
`coherence_*`, `purity_at_most` and `active_biome_is` name no biome: they read the one you
stand in, so their scope is "here", not a tag. Gate names with no §7 verb (`strike_known`,
`milk_short`, `spark`, `drain`, `settle`, `gauge_flip`, `orbit`, `batch_*`) are written as
the name. §9's "(15)" for `gate_sequence_contains measure` is stale: 1 in beats, 1 in lessons.

## 4. Data shape

An `arcs` list per campaign in `campaign.json`, next to `acts`. Not per chapter: an arc
crosses chapters (`first_breath` and `new_voices` sit in different chapters). Beat ids do
not change. Small real arc, then a wider one, then the fractal that nests both (Act 1):

```json
{ "id": "a1_wheel", "title": "The Wheel and the Mill", "act": 1,
  "steps": [ [ {"beat": "arc_handover"} ], [ {"beat": "village_stirs"} ] ] },
{ "id": "a1_breath", "title": "First Breath", "act": 1,
  "steps": [ [ {"beat": "first_breath"}, {"beat": "milk_runs_out"} ],
             [ {"beat": "spiral_breaks"}, {"beat": "find_the_milk"}, {"beat": "new_voices"} ],
             [ {"beat": "milk_at_home"} ] ] },
{ "id": "act1_village", "title": "The Village", "act": 1,
  "steps": [ [ {"arc": "a1_wheel"} ], [ {"arc": "a1_breath"} ] ] }
```

Other forms: `{"lesson": "core_loop"}`, `{"branch": "village_door"}`. The Arc room lists only top-level arcs.

| Stage | What it does |
|---|---|
| `spec.py` | adds `iter_arcs`, `arcs_by_id`, `arc_of(beat_id)`, `peak`, `depth`. `iter_beats` is unchanged |
| `build.py` | each flag gains `arc` and `step`. **Step order folds into each flag's `story_flag_set` predicates** (every charge of step k+1 gains the charges of step k), so `_evaluate_story_flags` needs no change. `campaign_runtime.json` gains `arcs` (id, title, act, steps, peak). Lessons in `tutorial_arc.json` gain `arc` and `step` |
| `validate.py` | the checks below |
| Runtime | `CampaignRuntime.arcs()`. `QuestManager` gains `accept_arc`, `charge_reserved`, `charge_groups`. `IntroVoice.doors_ahead` lists arcs. `Guide.ranked_beats` ranks inside an arc by step and position |

`validate.py` must check:

1. Every offered beat is in exactly one arc. A milestone is in at most one.
2. Arc ids are unique; every nested arc exists and has one parent; no arc cycle.
3. Width 1 to 6 per step, peak at most 6, depth at most 3. One campaign and act per arc.
4. No `requires` edge from a charge to one in its own step or a later one. A `branch`
   names a real `branch_group` whose members are all in that step.
5. **Playable.** The existing supply replay runs on a copy of the spec whose `requires`
   include the step edges, so its cycle, act-order, verb, vocabulary and supply checks cover
   arcs. It also warns when more than 3 arcs are on offer at one point.
6. No bracketed key literal (`[Y]`) in any `hint`, `body` or `done`.

## 5. The two rooms

**Arc room.** Arcs on offer, 6 rows per page as today. A row shows the title, the act and
`step 1 of 3` with each step's width as dots (`● ●● ●●●`). Selected, it shows the open
step's charges. `R` accepts the arc (the only Accept); a refusal says why.

**Charge room.** Rows group under their arc: header `First Breath  2/4`, then its held
charges. `2/4` is claimed over all offered charges, nested arcs flattened. Headers take no
key letter. Charge rows keep `G H J K L ;` and page 6.

**One text source (#195).** Explanatory text lives on the beat: `offer.body`, `offer.hint`,
`done`. The arc has a title and one sentence of purpose, nothing about its charges. Both
rooms render a charge through one function, and the Charge row now prints `body` too.
Test: for every charge, the Charge page text equals the Arc text, from one field.

**One line per predicate.** Each predicate renders once: the prose gloss
(`PredicateGloss.summary` and `.live`, already shared by C and the Arc tab) with the glyph
line beside it (a new pure renderer; name not fixed). No glyph line where section 3 says none.

**Key hints from data.** Hints and bodies carry tokens such as `{key:surface/arc}` or
`{key:hat/captain}`. `build.py` resolves them against `guide.keymap`, which already holds
hats and surfaces; `validate.py` fails on a literal. PR 219 (#200, open) goes the same way.
Step 4 builds on it and must not duplicate its guard. Not verified: how much of it is
arc-neutral. **`E` on a charge** shows plain steps and the upcoming Guide steps for that
charge, from `guide.walks` (a comment on #94; it applies to every phase).

**Guide, when several charges land at once.**

- `attend_charge` fires once, off one `charge_attended` flag. Keep that. Its text names the
  count: "3 charges landed on Charge [U]".
- `_charge_index(q)` is the row of `q` in `charge_quests()`, which sorts by act distance,
  then ready-first, then id, so a row jumps when another turns ready. With grouping it must
  return the row in group order: arc as accepted, step, authored position. Ready-first
  becomes a badge, not a re-sort, so the key the Guide names is the key there when pressed.
- `ranked_beats` ranks by `act * 10`, critical path, then pool order. Ties are common in a
  wide step. Add step and authored position as the tiebreak. The live beat stays one quest.

## 6. A worked regroup (Acts 0 and 1, plus the #201 pair)

A proposal for review. No data changes. Today, from `campaign.json`:

| Beat or lesson | Requires |
|---|---|
| lessons `core_loop`, `contracts`, `wayfinding`, `superposition`, `entanglement`, `reap_season` | welded chain; `druid_opens` fired by lesson 3, `loom_opens` by lesson 4 |
| `first_harvest`, `loom_opens`, `druid_opens` (milestones) | none |
| `arc_handover` > `village_stirs` > `first_breath` | `first_harvest` and `loom_opens`; then one parent each |
| `spiral_breaks`, `new_voices`; `milk_runs_out` (milestone) | `first_breath`; `first_breath`; `first_harvest` |
| `find_the_milk` > `milk_at_home` (milestone, the demo's win) | `milk_runs_out` and `first_breath`; then `find_the_milk` |
| `woodlot_door`, `spring_door` (the #201 pair, Act 2) | `new_voices` |

Proposed:

| Arc | Steps (slots) | Peak | Notes |
|---|---|---|---|
| `a0_farm` The Farm | 1: `core_loop` (1) > 2: `contracts`, `wayfinding`, `druid_opens` (2) | 2 | the only free pair in Act 0 |
| `a0_loom` The Loom | 1: `superposition`, `loom_opens` (1) > 2: `entanglement` (1) > 3: `reap_season`, `first_harvest` (1) | 1 | linear: each lesson hands the next its hat or its 🍼 |
| `a1_wheel` The Wheel and the Mill | 1: `arc_handover` (1) > 2: `village_stirs` (1) | 1 | `arc_handover` teaches Accept |
| `a1_breath` First Breath | 1: `first_breath`, `milk_runs_out` (1) > 2: `spiral_breaks`, `find_the_milk`, `new_voices` (3) > 3: `milk_at_home` (0) | 3 | the step-2 beats are open together today |
| `act1_village` The Village | 1: arc `a1_wheel` > 2: arc `a1_breath` | 3 | the fractal wrapper |
| `a2_charts` Chart Both Countries (#201) | 1: `woodlot_door`, `spring_door` (2) | 2 | one arc, both charts, one Accept |

Stricter than `requires`: only `a0_farm` step 2 (`contracts` and `wayfinding` become
parallel; it edits `chain_unlocks` and moves the rows the drive presses, section 8, so
keeping Act 0 linear in the first PR is acceptable). `milk_at_home` fires on its own. `a2_charts` adds nothing: `woodlot_contact` and `spring_contact` stay in their
own arcs and open on their own door. I did not merge the two countries into one wider arc:
step 2 would wait for both charts, which `requires` does not ask. The owner must choose that.

## 7. Order of work

Each step is a separate PR with its own tests, in order.

1. **Land the Act 0 drive fix (#272, PR 281)** so beatability is measurable. Done when
   `honest_opening.py` reaches `REQUIRED` (through `new_voices`) and `test_title_boot_path.py`
   passes with its `known_failures.txt` entry removed. PR 281 was open and conflicting.
2. **The `arcs` layer, every beat a one-charge, one-step arc** (`spec.py`, `build.py`,
   `validate.py`, `campaign_runtime.json`). Generate the list mechanically (one arc per
   offered beat, id = beat id). Nothing in play moves. Tests in `test_campaign_spec.py`:
   each offered beat in one arc; arcs fit the allotment; the validator catches a 7-wide
   step; compiled flags differ only by `arc` and `step`. `build.py --check` and
   `validate.py` pass.
3. **Runtime.** `accept_arc`, `charge_reserved`, `charge_groups`, the cap and its refusal;
   `Guide` ranking and `_charge_index` in group order. Inert with one-charge arcs. Tests: a
   GDScript smoke for reserve, refuse, release; a Guide case for several charges at once.
4. **The two rooms.** Group by arc, `2/4` headers, one text source (#195), the glyph line
   beside the gloss, key tokens (after PR 219). Tests: #195 text equality; a headless drive
   that opens `U`, presses `E`, reads the detail; a projection test per glyph form.
5. **Regroup act by act**, each PR with `build.py`, `validate.py` and the `honest_opening`
   drive: (a) Acts 0 and 1, section 6 (#94); (b) Act 2 with the #201 merge and the grouping
   rule in `CAMPAIGN.md`, then Act 3 (#95); (c) Acts 4 to 6 (#96); (d) What Fades and The
   Loom (#97). Each lists a before and after table and every test that pins an arc id.
   (d) landed first, 2026-12-21: [history note](../history/2026-12-21-postgame-arcs-and-playtest-read.md).
   (b) landed next, 2026-12-21, with the grouping rule in `CAMPAIGN.md` and a
   validator warning for steps whose charges open at different times:
   [history note](../history/2026-12-21-demos-acts-2-3-arcs-and-playtest-read.md).
   The tree's nesting (stage 7) replaces both groupings: the Act 2 and 3 threads are
   arcs of the Demos tree. (d)'s post-game groups are back on the tree (2026-12-28): the same
   ids, titles and beat order, with a nested arc wherever a beat happens on another place
   than its group. The table is in [CAMPAIGN](../CAMPAIGN.md).

**Saves.** Version 11, a clean break (the owner ruled old saves may break). Arc state is
derived, so v11 adds no field; the bump lands with 5(a). `test_save_format_freeze.py` needs
`CURRENT_SAVE_VERSION = 11` (`GameState.gd`, now 10), `MIN_COMPATIBLE_SAVE_VERSION = 11`
(`SaveStore.gd`, now 10), `COMPATIBILITY_FLOOR = 11`, and a `FROZEN_SCHEMAS[11]` entry equal
to v10's field list. The v10 migrations and the tutorial re-sync in
`QuestManager.restore_from_save_dict` can then go.

## 8. Risks and what is not known

- **The compiled pipeline.** Each new field needs a writer in `build.py`; CI runs
  `build.py --check`, so a hand edit fails.
- **The drive finds rows by text.** `honest_opening.py` finds the row whose text holds a
  snippet and presses its key. Arc rows carry arc titles, so every snippet needs rewriting
  in step 4. Rechecked 11 Dec at `e9cb2e75`: `accept_on_arc` still presses `x`, `i` (the
  Guide tab key) while the keymap puts Arc on `Y` (`X` then `Y`); not verified why it works. PR 281 rewrites the drive, so step 4 waits on it.
- **Later acts have no honest drive.** `REQUIRED` ends at `new_voices`; `CAMPAIGN.md` says
  the drive reaches Act 3 (not verified). From Act 2 on, a regroup is checked by
  `validate.py` and the `start_at_beat` fixtures, which cannot reproduce gate-ledger history
  or physics readings. "Beatable" is unproven for Acts 2 to 6 and both post-game campaigns.
- **Lessons are not beats.** The `lesson` charge kind is a bridge; not scoped further.
- **Stale xfails.** The brief said `test_arc_grammar_and_knot_honesty.py` holds nine
  xfails. It holds none and has no `known_failures.txt` entry. Nine known failures sit in
  `test_mill_plant_honesty.py`. Run the floor before step 2 to tell old breaks from new.
- **Open work on the same files:** `ControlsOverlay.gd` (PRs 219, 246), `QuestBoard.gd`
  (219, 236), `Guide.gd` (131, 137, 219), `campaign.json` (131, 219, 246). Campaign PRs merge
  one at a time, rebased after each.
- **The cap changes play.** The widest open set today is 8 beats; the Act 4 and 5 regroup
  must split it. Branch semantics differ between the docs and `StoryAtlas`.
- **Not verified:** the pytest floor on this tree (docs-only PR; CI runs it); runtime
  behaviour beyond reading code; depth 3 and "3 arcs at once" are defaults.

## 9. Open for the owner

Only real choices, each with the default taken.
| Choice | Default taken | Alternatives |
|---|---|---|
| What the 6 counts | 6 held offered charges, one pool apart from market `HANDS_MAX`; milestones and nested arcs take none | share one 6 with market hands; or 6 per arc |
| Overflow | **Accept reserves the arc's peak and is refused if that passes 6**, with the numbers in the refusal | page extra charges; queue them on the arc |
| Arcs offered at once | all open arcs, 6 rows per page; the validator warns above 3 at one point | cap at 3 or 2 to force a choice |
