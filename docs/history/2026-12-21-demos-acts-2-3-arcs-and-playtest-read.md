# Demos Acts 2 and 3 as arcs, and a playtest read of both

*Dated 2026-12-21, issue #95 (step 5(b) of
[ARC_CHARGE_STRUCTURE](../design/ARC_CHARGE_STRUCTURE.md)). A record of the
moment. The live arc lists and the grouping rule are in [CAMPAIGN](../CAMPAIGN.md).*

No human has reached Act 2. Before regrouping, the 18 beats of the five chapters
(Timber Country, Spring Country, Two Tables, The Forest Listens, The Mill Wakes)
were read against the code: spec, evaluator, the keys that make each predicate
true. **Nothing here was run in the engine.** Godot was not available in the
session. Every verdict below is a code read, and "not verified" marks what the
read could not settle.

## The regroup

Before: every beat was its own one-step, one-charge arc with the beat's id (18
arcs). After: Act 2 is one top-level arc with a nested arc per country; Act 3
is two top-level arcs, one per chapter. `>` is the next step.

| Act | Arc | Steps | Peak |
|---|---|---|---|
| 2 | `act2_two_countries` Two Countries | step 1: arcs `a2_timber` and `a2_spring`; step 2: two_tables (milestone) | 2 |
| | ↳ `a2_timber` Timber Country | woodlot_door > woodlot_contact > lumber_flows > woodlot_wakes > timber_rhythm | 1 |
| | ↳ `a2_spring` Spring Country | spring_door > spring_contact > spring_connects > spring_wakes > pond_depths > pond_breathes | 1 |
| 3 | `a3_forest` The Forest Listens | forest_evolving > forest_listener > forest_communion > loop_remembers | 1 |
| 3 | `a3_mill` The Mill Wakes | mill_wakes > mill_master | 1 |

- **Stricter than `requires`: nowhere.** Every step edge inside a thread is
  already a `requires` edge. Folding the step order adds no wait.
  `story_flags.json` is byte for byte what it was, and so is the order in which
  beats open.
- **Why Act 3 has no wrapper.** A step opens only when every charge in it has
  its outside `requires` (design section 2). The two Act 2 countries open
  together, on `new_voices`. The forest opens on `lumber_flows` and
  `spring_connects`; the mill opens on `timber_rhythm` and `spiral_breaks`. In
  one wrapping step, once Accept takes a whole arc, `forest_evolving` would wait
  for `timber_rhythm`, and `mill_wakes` for `spring_connects`. That wait is
  stricter than `requires`, and the fold does not model it, so the first draft
  of this regroup hid it. Act 3 is two top-level arcs instead.
- **A check for it.** `spec.step_open_waits` lists every step whose charges open
  at different times, and `validate.py` warns on each. It finds two arcs from
  the post-game regroup (#97): `loom_span` (`the_span` would wait for
  `loop_came_home`, `turned_compass` for `the_knot`) and `loom_holds`
  (`braid_alphabet` and `fence_remembers` would wait for the other thread's
  parents). That note says "stricter than `requires`: nowhere", which holds for
  the fold but not for Accept by arc. They are left as they are and flagged
  here; `test_demos_regroup_adds_no_open_together_wait` pins the pair, so a fix
  must update it.
- **The #201 pair.** `woodlot_door` and `spring_door` are the first steps of the
  two nested arcs in one step of `act2_two_countries`. Once `accept_arc` exists
  (design step 3), one Accept of Two Countries takes both doors. The design
  note's other option, one arc whose step 2 waits for both charts, would be
  stricter than `requires`, and it is the owner's call; it is not taken.
- **`two_tables`.** The milestone needs both contacts. No step can hold it there
  without making one country wait for the other, so it sits in step 2 of the act
  arc, after both countries. Milestones never wait for a step, so it still fires
  the moment both contacts are claimed (`test_two_tables_joins_the_countries_without_waiting_for_them`).
- **No single-charge arc.** Act 2 and Act 3 have no ending, and every arc here
  has at least two charges.
- **Beat ids and text did not change.** Arc titles are the act and chapter
  titles. The beats' own `display_name` ("Timber Country — The Door") is
  unchanged, and the Arc page groups them under "Timber Country".
- **What a player sees.** On the Arc page, charges group under the innermost
  arc's title with its step (`3/5`). Accept is still one beat at a time. A
  wrapper's title (Two Countries) appears nowhere yet.
- **Tests that pin arc ids:** `tests/test_campaign_arcs.py` (`REGROUPED_ARCS`,
  which now covers Demos Acts 2 and 3 with the post-game arcs, and the tests
  after it). The Demos one-charge pin covers the 26 beats still ungrouped. The
  validator's synthetic tests took Act 2 beats out of their arcs by assuming
  arc id equals beat id; they now use `_release`, which takes beats out of
  whichever arc holds them, so later regroups (#94, #96) do not break them.

## Playtest read: what is broken or unreachable

On read, no beat is unreachable. Every predicate type has an evaluator, every
chart, atom, faction and parameter exists, and the keys in every hint match the
keymap (Captain 7, Druid 0, Icon 5, board C, Deals Y, Arc X then Y, track F,
incorporate R). `validate.py` was run in this session: 0 errors, and no warning
names a beat in these acts. One beat is not settled: `mill_wakes`, below. The
other problems are beats that are met before they are asked, and hints that do
not say where a thing comes from.

### Two Countries (Act 2)

| Beat | Verdict | Why |
|---|---|---|
| `timber_rhythm` | **Pre-satisfied (likely)** | Every Millwright supply trade pays +0.02 access (`QuestManager._settle_piece`, the supply-trade branch). `woodlot_wakes` needs 13🪓, and the spec's resource table lists no plot for 🪓, only the Village Millwright trade (10🍞 → 3🪓, five trades). That is +0.10 on top of the 0.22 of `lumber_flows`, and claiming `woodlot_wakes` adds +0.02, so access is near 0.34 against the 0.30 gate when the beat opens. "Keep Millwright deliveries" then asks for nothing. `validate.py` does not count supply trades, so it does not see this. Not verified: a bot note from November says Strike then Gather pays 🪓 in the Woodlot; a player who gathers 🪓 there buys fewer trades and may still have work to do |
| `pond_breathes` | **Pre-satisfied** | It asks for coherence ≥ 0.35 in the Spring. The Spring rests near 0.85 (the spec's own note on `pond_depths`), and `pond_depths` fires at about 0.55, still above the bar. Accepting it while standing in the Spring makes it ready with no key pressed |
| `pond_depths` | Risk | `coherence_fell` reads the Spring's high-water mark (`from`) and its coherence now (`to`), from the biome you stand in (`QuestStateProjectionService.gd`). A bot note from November (`🍄/🧪/hive/notes/overnight-2026-11-09.md`) says the Spring's Hamiltonian keeps coherence between 0.5 and 0.9 with both qubits near a pole, so it passes on a brief dip and stays ready only because a ready quest is not re-checked. "Until the churn settles" is misleading: it does not settle. Not verified in the engine |
| `lumber_flows` | Risk | The gate is 0.22, two deliveries past the contact claim. Eleven +0.02 steps sum to 0.21999999999999997 in doubles, and `QuestMath.count_gate` reaches its 0.85 fire mark exactly at the authored value, so it scores just under and wants a third delivery. Reproduced with Python doubles, not in Godot |
| `woodlot_contact`, `spring_contact` | Risk: may be pre-satisfied | Claiming an untyped beat pays +0.02 access like a delivery, and Act 1's 🔨 trades are Millwright trades. A player who traded for 🔨 in Act 1 can start above the 0.16 gate. Hearth Keeper trust gains +0.05 per Hearth delivery (five tutorial steps and every staple trade), so 0.45 can also be met early. Neither hint says the Millwright and Hearth Keeper rows are on the **Village** board, and the Woodlot board never lists Millwright rows; the Guide does send you to the Village |
| `woodlot_wakes`, `spring_wakes` | OK on read, with a grind | 🪵 and 💧 cost 5🌱 + 13🪓 or 13🌊 (`EconomyConstants.get_icon_injection_cost`). 🪓 and 🌊 have no plot; each comes only from a Village trade shown while a quest asks for it (`QuestBoard._rescue_open`): five trades, about 50🍞. Neither hint says where the south pole comes from. Not verified: a free Village seat |
| others | OK on read | `woodlot_door`, `spring_door`, `spring_connects`, `two_tables`. `two_tables` fires once both contacts are claimed |

`pond_depths` and `pond_breathes` are off the path to the ending (nothing
requires `pond_breathes`), which may be why no bot run has flagged them since
the November predicate rewrite.

### What the Land Remembers (Act 3)

Berry counts are lifetime counts, and the phase bank is a sum of unsigned
phases: `BerryPhaseRegister.consume` adds `absf(accumulated)`, and Incorporate
takes only a ripe berry, at least 2π (`BERRY_DEFAULT_RIPE_THRESHOLD = TAU`). So
n forest berries bank at least 2πn.

| Beat | Verdict | Why |
|---|---|---|
| `loop_remembers` | **Pre-satisfied** | It asks for 18.85 rad (3 × 2π) of forest phase. Five forest berries are needed to claim `forest_communion`, which banks at least 31.4 rad, so it is done the moment it opens. "Incorporate late" asks for nothing. A bot recap from September saw the same ("phase already paid", `🍄/🧪/hive/waves/20260922T-w50-recap.md`) |
| `forest_communion` | Pre-satisfied (phase half) | The phase bar is authored at 12.566 rad (2 × 2π) and fires a little above it, so three forest berries (at least 18.85 rad) clear it. The count of 5 already covers that; only the count is real work. "Scribble cancels" is untrue: the bank never subtracts |
| `mill_wakes` | Not verified | 💨 is absent from the Village until planted, and the Mill word is taught at `village_stirs`. Whether ⚙ can be held at 0.4 is not settled: the Village is closed, so `biome_attractor_emoji_gte` reads the ⚙ population now, not a forecast; bot runs disagree (one cleared it, one stalled at 0%), and a wall here is recorded in [GUIDANCE_FROM_THE_SPEC](../design/GUIDANCE_FROM_THE_SPEC.md). "👥 deepens ⚙" is not backed by code: a delivery settles on the contract's own emoji. The 💨 bar shows a target near 0.14 (authored `width: 0.02`) while the evaluator uses its fixed 0.05 and needs about 0.16 |
| `forest_evolving`, `forest_listener` | OK on read, risk | 3 and 4 forest words; the spine has 2 by `spiral_breaks`, so "one more" and "Four" are right. Any extra forest berry taken in Acts 1 and 2 makes them ready on accept |
| `mill_master` | OK on read, nit | 8 Village words. Its phase bar (50.27 rad) sits just above 8 × 2π (50.2655), and it fires a little higher still, so eight berries picked at exactly 2π score about 0.5 and fall short by about a tenth of a radian. Any overshoot past ripeness covers it, so "let it swing wide" is the honest part of the hint. Not verified in the engine |

The honest drive stops at `forest_listener` offered (`CAMPAIGN.md`). Nothing
past it has been driven by keyboard.

### Common causes (for follow-up issues)

1. **Lifetime counters with no baseline at accept** (berry counts, the phase
   bank). Asking for "one more" or a phase walk says nothing once the total is
   already there.
2. **The phase bank is unsigned and every berry is at least 2π.** A phase gate
   well below 2π × the count gate of the same or an earlier beat is redundant
   (`forest_communion`, `loop_remembers`). One set exactly at 2π × the count
   (`mill_master`) asks only for a sliver of overshoot, which no hint explains.
3. **Standing from supply trades** is paid but not modelled by `validate.py`, so
   a ladder rung can be passed by the trades that the next beat's planting
   forces (`timber_rhythm`).
4. **Count gates fire exactly at the authored value**, so a float sum a hair
   under it misses (`lumber_flows`).
5. **Location-blind and resting-state scalars**: `coherence_*` read the biome
   you stand in, and the Spring rests above `pond_breathes`' bar.
6. **Hints that leave out the source**: which board sells 🪓 and 🌊, and which
   board lists Millwright and Hearth Keeper rows.

None of these is changed here. #95 is the regroup, and these need evaluator,
validator and authoring work with their own tests.
