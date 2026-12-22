# The Campaign — how the story is built, ordered and tested

*Owner of record: Luke. Restructured 2026-10-17 (campaign spec + validator).*

The story lives in ONE file: **`Core/Campaign/campaign.json`**. Everything the
game reads about the story is generated from it:

| Generated file | Read by |
|---|---|
| `Core/Quests/data/story_flags.json` | QuestManager (flags), StoryEngine (beats, offers), hive tools |
| `Core/Quests/data/tutorial_arc.json` | QuestManager (the Act-0 lesson chain) |
| `Core/Quests/data/campaign_runtime.json` | `CampaignRuntime.gd`: act/chapter titles, hat/menu/overlay unlocks, Captain chart targets and cost, the resource table |

Never hand-edit the generated files. Edit the spec, then:

```
python3 tools/campaign/build.py       # regenerate
python3 tools/campaign/validate.py    # prove every campaign can be played through
python3 -m pytest tests/test_campaign_spec.py -q
```

CI runs `build.py --check` and `validate.py` on every push.

## The model

**Campaign › Act › Chapter › Beat.** Three campaigns:

- **The Demos** — the main story, Acts 0–6, ends at `island_free`. The demo
  build's own win is earlier: `milk_at_home` (Act 1, `"win": true`) fires when
  an icon carrying 🍼 is planted in a Demos home biome (StarterForest or the
  Village). It opens the ending ceremony in its "you've won the demo" form,
  play goes on, and every later reap's 🍼 is covered from home.
- **What Fades** (Lanternfall) and **The Loom** — post-game campaigns. Both open
  after `island_free`, and neither feeds the main story. Both are **in
  development** (`"status": "in_development"` in the spec): their headers say so
  in game, and the ending ceremony warns the player before they walk through.
  Nothing is gated.

A **beat** is one story step:

- It **opens** when every beat in `requires` is complete. Choice beats, such as
  the five village paths, also carry a `trigger`: the world condition that picks
  that path.
- An **offered** beat (one with `offer`) appears on the Arc tab and waits for the
  player to **Accept** it; it completes when its **`objective`** holds and is
  claimed. Accepting stays manual so alternative routes can be added later.
- A beat with no `offer` is a milestone. It completes the moment it opens and its
  objective holds.
- **`on_open`** effects apply when the beat opens: `standing` grants, `unlock`
  (`hats`, `menus`, `viz`), `regime_changes`, `physics_changes`.
- `offer.teaches: [north, south]` is the word the claim teaches.
- **`beat`** is read when the beat opens, so it sets the scene and poses the
  ask; it must not describe the deed as already done. The optional **`done`**
  is read when the player claims (compiled to `arc_quest.done_beat`; the Story
  tab logs it as `<id>:done` and a 📜 toast carries its first sentence). Write
  the payoff there.
- `chart: <Biome>` marks a **door**. While it is open, the Captain can chart that
  biome deliberately (not a random pull) for `chart_cost` (5📜, the Carrion
  Throne's paperwork; the random Add Biome charges the same). A chart beat's
  hint that names a price ("Need 5📜") must match `chart_cost`; the
  validator checks it.

An objective may carry `"lead": true`. While it is open the Guide walks it
before the beat's other objectives (`Guide._across`); `spiral_breaks` uses it to
send the player to the word they just incorporated before the second berry.

Each beat asks for **one thing**. A beat opens on its requires alone. The old
pattern, where a flag's predicates, its arc quest and the next flag's predicates
all re-checked the same condition, is gone.

### Parameters

Every threshold is a named parameter (`params.ladder`, `params.berry`,
`params.hub`), written `"$hub.signature"` in a predicate. Text can quote one as
`{$hub.signature}`, so a hint never states a stale number.

### Hints

A hint is the ask. Its first sentence must stand alone on the banner, so it is
capped at 70 characters (`validate.py` errors past it); later sentences carry
the keys. Thresholds the bar already shows stay out of offers and hints.

### Resources: plots, trades, rescue

The `resources` table lists every resource a story step spends. For each
resource it gives:

- `plots`: biomes whose registers yield it.
- `trades`: table-priced contracts on that biome's board. Unlike market
  offers, their price never moves and they can't be locked.
  - A trade is on the board only while the player is short (owner ruling
    2026-10-29, `QuestBoard._rescue_open`):
    - 👥 🍞 🧺 while you hold 2 or fewer;
    - 🌱 🔥 🔨 🪓 🌊 🪔 while a live quest asks for them;
    - anything else while below its `low_water`. That includes 📜, the chart
      price, so the Village board sells it from day one, before Captain is
      taught ([design note](design/CAPTAIN_LEDGER_BAILIFFS.md)).
  - The market is how south poles are earned: 🪓 at the Woodlot, 🌊 at the
    Spring, 🔨 and 🧺 in the Village.
  - Every resource also has a Village trade that a broke player can afford.
    That is the rescue: an empty wallet is never a dead end.
  - Ordinary market contracts and descending the fractal atlas (`]`) into an
    incorporated word's world are also legitimate sources. The validator
    leaves them out on purpose, so a campaign that passes is playable even
    without them.
- `low_water`: the objective banner switches to the supply walk before a spend
  would take you below it.

## Arcs (the grouping layer)

*Built: the data, the compiler and the validator, plus a read-only accessor.
The Arc page (`Core/Story/ArcPage.gd`) groups charges under their arc; Accept
is still one beat at a time. Design and the build order:
[design/ARC_CHARGE_STRUCTURE.md](design/ARC_CHARGE_STRUCTURE.md).*

An **arc** is an ordered list of **steps**; a step is a list of 1 to 6
**charges** open together; a charge is `{"beat": id}`, `{"arc": id}` (a nested
arc), `{"lesson": id}` or `{"branch": group}`. An offered beat takes one Charge
slot, a milestone none, a nested arc its peak. The allotment is 6 slots, steps
are at most 6 charges wide, arcs nest at most 3 deep.

Each campaign carries an `arcs` list next to `acts`:

```json
{ "id": "a1_wheel", "title": "The Wheel and the Mill", "act": 1,
  "steps": [ [ {"beat": "arc_handover"} ], [ {"beat": "village_stirs"} ] ] }
```

Demos Acts 2 and 3 (#95) and the two post-game campaigns (#97) are regrouped
(the arc lines under each table below). Every other Demos beat, milestones
included, is still its own one-step arc with the beat's id. No regroup changes
the opening order: the compiled flags and requires are identical to the spec
without arcs (`tests/test_campaign_arcs.py` pins it). Act 0's six lessons are
not beats and are in no arc yet.

**The grouping rule** the regroups follow:

- One top-level arc per act, titled after the act or its chapter.
- A thread (a chapter, or a run of beats inside one) is an arc. Its beats
  are its steps in `requires` order; beats that `requires` lets run together
  share a step.
- Threads that run in parallel inside an act are nested arcs side by side in
  one step of the act's arc, **if they open together**. Once `accept_arc` is
  built (design step 3), one Accept of the act's arc takes the open step of
  each thread at once. This is the #201 merge: both Act 2 doors open on
  `new_voices`, so they land together and neither country waits for the other.
- Threads that open at different times stay separate top-level arcs. A step
  opens only when every charge in it has its outside `requires`, so wrapping
  them would make the early one wait. Demos Act 3's forest and mill are two
  arcs for this reason.
- A milestone that joins threads (`two_tables`) sits in the step after them.
  Milestones never wait for a step, so it still fires on its own `requires`.
- Keep step order no stricter than `requires`, unless the owner asks for it.
- Single-charge arcs only for a big event, such as an ending alone in its act.

**Editing.** Regroup by editing `arcs` in `campaign.json` (never the compiled
files), then `python3 tools/campaign/build.py` and `validate.py`. Rules:

- Every offered beat is in exactly one arc, a milestone in at most one. One
  campaign and one act per arc.
- Arc order may be stricter than `requires`, never looser. `build.py` folds the
  step order into each offered beat's `requires` (a step waits for the one
  before; milestones never wait), so the runtime needs no new rule. A
  `requires` edge that points at the same step or a later one is an error.
- `validate.py` warns where the charges of one step open at different times
  (`spec.step_open_waits`). The game opens each beat on its own `requires`
  today, but once Accept takes a whole arc the early charge would wait for the
  others, so each warning is a place the arc is stricter than `requires`.
- `validate.py` also warns above 3 arcs on offer at once, and prints (as
  information) every point where more than 6 offered charges would be open at
  once, plus any beat that opens more than 6. That is the worklist for the
  regroup PRs.

Compiled into `campaign_runtime.json`: `arcs` (steps, peak, depth, member
beats, parent) and `beat_arcs` (beat id to its innermost arc and step).
`CampaignRuntime.arc_of(beat)`, `arc(id)` and `arcs_open(state)` read them; the
open step is derived from fired flags and the quest ledger, so no save field
exists.

## What the validator proves

`tools/campaign/validate.py` replays each campaign beat by beat with a supply
model built from the repo's own data: the scenario start, biome, faction and
icon registries, plus the spec's teachings, plants, charts, grants and unlocks.
It fails when any of these is true:

- a beat requires an unknown or later-act beat, or there is a cycle
- a post-game beat doesn't wait on the main ending
- an objective needs a hat that isn't unlocked yet
- an objective names a biome that isn't loaded, or a story biome has no chart beat
- a planted word isn't known, or its 🌱 or south-pole cost has no plot or trade
  by then
- berries are counted before Incorporate is taught (`first_breath`, Act 1)
- a signature, diversity or Village-ring gate is above what's reachable at that
  beat (with margin)
- a standing ladder needs more than `params.ladder.max_deliveries` kept
  deliveries beyond what the story already grants. It warns when a ladder asks
  for none.
- a resource has no Village rescue trade, or a trade asks for something no
  nearby plot yields

`tests/test_campaign_spec.py` also checks that the validator catches the classic
walls.

## Current structure

### The Demos — ending: `island_free`

| Act | Chapter | Beats |
|---|---|---|
| 0 The Loop | Six Lessons | 6 tutorial steps |
| 0 The Loop | First Fruits | first_harvest, loom_opens, druid_opens |
| 1 The Village | The Wheel Is Yours | arc_handover |
| 1 The Village | Apprentice to the Mill | village_stirs |
| 1 The Village | First Breath | first_breath (Incorporate), spiral_breaks, milk_runs_out, find_the_milk, milk_at_home (the demo's win) |
| 1 The Village | New Voices | new_voices |
| 2 Two Countries | Timber Country | woodlot_door, woodlot_contact, lumber_flows, woodlot_wakes, timber_rhythm |
| 2 Two Countries | Spring Country | spring_door, spring_contact, spring_connects, spring_wakes, pond_depths, pond_breathes |
| 2 Two Countries | Two Tables | two_tables |
| 3 What the Land Remembers | The Forest Listens | forest_evolving, forest_listener, forest_communion, loop_remembers |
| 3 What the Land Remembers | The Mill Wakes | mill_wakes, mill_master |
| 4 The Island & Its People | The Island Wakes | island_lives, village_identity, five_doors |
| 4 The Island & Its People | The Dark Teachers | eagle_overhead, serfs_ledger, island_stops_asking |
| 5 Five Keys | The Village Chooses | village_path_* (every seated key opens its path; take them in any order) |
| 5 Five Keys | The Blood Ledger | ledger_opens, edge_of_the_enclave |
| 6 The Empire | The Empire Imposes | empire_imposes, island_free |

Arcs (`>` is the next step, `( | )` nested arcs side by side in one step), Acts
2 and 3 only: `act2_two_countries` Two Countries: (`a2_timber` Timber Country
woodlot_door > woodlot_contact > lumber_flows > woodlot_wakes > timber_rhythm |
`a2_spring` Spring Country spring_door > spring_contact > spring_connects >
spring_wakes > pond_depths > pond_breathes) > two_tables (milestone).
Act 3 is two top-level arcs, because its threads open at different times:
`a3_forest` The Forest Listens: forest_evolving > forest_listener >
forest_communion > loop_remembers. `a3_mill` The Mill Wakes: mill_wakes >
mill_master.

### What Fades — post-game, opens after `island_free`, ending: `the_door_stays_open`

| Act | Chapter | Beats |
|---|---|---|
| 1 Lantern Country | Five Lights | lantern_door, chain_ends, lantern_teaching, lantern_wakes, chain_flipped |
| 2 The Wet Country | What Fades | the_crossing, the_gray, watching_keeps |
| 3 Open Water | Verbs of the Open | the_verbs_come_home, the_first_contract, the_basin, the_chain_tested, hiding_in_the_light |
| 4 The Door | The Door Stays Open | the_rite, the_door_stays_open |

Arcs (`>` is the next step, `( | )` nested arcs side by side in one step):
`fades_five_lights` Five Lights: lantern_door > chain_ends > lantern_teaching >
lantern_wakes > chain_flipped. `fades_wet_country` What Fades: the_crossing >
the_gray > watching_keeps. `fades_open_water` Verbs of the Open: (`fades_verbs`
the_verbs_come_home > the_first_contract | `fades_basin` the_basin >
the_chain_tested > hiding_in_the_light). `fades_door` The Door Stays Open:
the_rite > the_door_stays_open.

### The Loom — post-game, opens after `island_free`, ending: `close_it_upstairs`

| Act | Chapter | Beats |
|---|---|---|
| 1 Braids | Words You Were Never Given | braid_order, braid_word, second_loop, the_knot, loop_came_home |
| 2 Bridges & Compass | The Span | the_span, turned_compass |
| 3 What Holds | What Holds | braid_alphabet, the_fusion, fence_remembers, the_number_lied |
| 4 Upstairs | Close It Upstairs | close_it_upstairs |

Arcs: `loom_braids` Words You Were Never Given: (`loom_braid` braid_order >
braid_word | `loom_loops` second_loop > the_knot, loop_came_home). `loom_span`
The Span and the Compass: the_span, turned_compass. `loom_holds` What Holds:
(`loom_alphabet` braid_alphabet > the_fusion | `loom_fence` fence_remembers >
the_number_lied). `loom_upstairs` Close It Upstairs: close_it_upstairs (the
ending, the act's only beat).

## Testing and jumping to a beat

Three tiers, none of which tops up resources or forces unlocks:

1. **Static** (no Godot, CI): `python3 tools/campaign/validate.py` and
   `tests/test_campaign_spec.py`.
2. **Beat fixtures** (`Core/Campaign/CampaignFixture.gd`):
   `start_at_beat(beat_id)` builds the state a player has when that beat
   opens. It replays every ancestor through the real story engine: flags
   fire, grants apply, doors are accepted and claimed, teachings are learned,
   charted biomes are loaded, required plants are planted, and standing is
   raised to each gate. Then it lets the beat open on its own.
   - It can't reproduce gate-ledger history or physics readings; it reports
     them under `unreproduced`.
   - Plan for any beat: `python3 tools/campaign/fixture_order.py <beat_id>`.
   - Save a fixture as a `.tres`: `tools/campaign/mint_fixture_save.py`.
   - `tests/test_campaign_fixtures.py` opens one beat per chapter across all
     three campaigns.
3. **Honest drive** (`🍄/🧪/honest_opening.py`, run by
   `tests/test_honest_opening.py`): fresh boot, `RIG_UNLOCK_ALL=0`, no resource
   injection, keys and screen reads only. It plays from Act 0 into Act 3
   (`forest_listener` offered). Skip it with `SW_SKIP_LONG=1`.

**Dev jump:** Escape menu (Z) → Dev → "start at beat…" → campaign → act →
beat. It starts a fresh `demos_normal` game at that beat. The rig verb is
`start_at_beat {id}`.
