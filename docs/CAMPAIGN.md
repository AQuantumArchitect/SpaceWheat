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
- An **offered** beat (one with `offer`) appears on the Arc page in the arc of its
  place and signs itself; it completes when its **`objective`** holds and pays
  itself. A beat with a `branch_group` (the five village paths) is one branch of a
  choice: it waits on the Arc for the player's **Accept**, then pays itself.
- A beat with no `offer` is a milestone. It completes the moment it opens and its
  objective holds.
- **`on_open`** effects apply when the beat opens: `standing` grants, `unlock`
  (`hats`, `menus`, `viz`), `regime_changes`, `physics_changes`.
- `offer.teaches: [north, south]` is the word the beat teaches when it pays.
- **`beat`** is read when the beat opens, so it sets the scene and poses the
  ask; it must not describe the deed as already done. The optional **`done`**
  is read when the beat pays (compiled to `arc_quest.done_beat`; the Story
  tab logs it as `<id>:done` and a 📜 toast carries its first sentence). Write
  the payoff there.
- A **door** is a beat named in a `world_tree` row's `door` list (a beat carries no
  chart key). While it is open, the Captain can chart that row's biome
  deliberately for the row's `price` (5📜, the Carrion Throne's paperwork).
  A door beat's hint that names a price ("Need 5📜") must match the row's
  price; the validator checks it.
- **`world_tree`** is the world as one tree of graphs, the only place a node's
  parent, hanging icon, seat, door and price are written. `path` is the icon
  pairs from the top (the first row is the root); a row hangs from the register
  of its parent graph that holds the last pair; `seat` is when that pair is
  written into the parent ('boot' or a beat id). Readers go through
  `tools/campaign/spec.py` (`tree_rows`, `parent_row`, `door_charts`,
  `start_biomes`, `door_price`). `build.py` compiles it into
  `campaign_runtime.json`; the runtime reads the tree (`CampaignRuntime.tree_rows`)
  and no other chart table.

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
    That is the rescue: an empty wallet is never a dead end. While the Deals
    page is still locked no trade can be taken, so a verb whose staple you are
    short of is lent free (`StapleRescue.stranded`).
  - Ordinary market contracts and charting an
    incorporated word's inside and culling it (the Cull pays out its flux and
    mass) are also legitimate sources. The validator
    leaves them out on purpose, so a campaign that passes is playable even
    without them.
- `low_water`: the objective banner switches to the supply walk before a spend
  would take you below it.

## Arcs (the grouping layer)

*Design history: [design/ARC_CHARGE_STRUCTURE.md](design/ARC_CHARGE_STRUCTURE.md).
The Arc page (`Core/Story/ArcPage.gd`) reads the compiled arcs.*

An **arc** is an ordered list of **steps**; a step is a list of 1 to 6
**charges** open together; a charge is `{"beat": id}`, `{"arc": id}` (a nested
arc), `{"lesson": id}` or `{"branch": group}`. Arcs nest as places nest, at most
3 deep. An offered beat or a lesson takes one slot of its own arc's step, a
milestone none, and a nested arc none: its charges are counted on its own place.

Each campaign carries an `arcs` list next to `acts`, and the table lives there,
in `campaign.json`:

```json
{ "id": "mill", "title": "Apprentice to the Mill", "at": ["👥/🌾", "💰/⚙"],
  "steps": [ [ {"lesson": "contracts"} ], [ {"beat": "village_stirs"} ],
             [ {"beat": "mill_wakes"} ], [ {"beat": "mill_master"} ] ] }
```

`at` is the arc's place: the `path` of a `world_tree` row. A lesson's place is
its arc's place (`build.py` writes it as the compiled step's `biome`). An arc's
act is not authored: it is the least act of the beats it holds (a lesson counts
as 0). Every beat and lesson also carries `hat`, the frame id of the hat that
moves it.

**Editing.** Regroup by editing `arcs` in `campaign.json` (never the compiled
files), then `python3 tools/campaign/build.py` and `validate.py`. Rules:

- Every offered beat and every lesson is in exactly one arc, a milestone in at
  most one. One campaign per arc.
- An arc sits on an authored place; a nested arc sits on its parent's place or
  directly under it; a door beat sits on its door's place.
- A `hat` is a frame id, one of the hats the objective needs; `demos` only where
  it needs none. It is open by then: the compiled unlock table has it at that
  beat, or from the hand-offs of the lessons before that lesson.
- Every place on an arc's path is a boot place, or its door beat is, or comes
  before, each beat of the arc.
- Lessons are taught one at a time: no two share a `tutorial_step`, and an arc
  holds its own in that order, one to an arc step.
- A lesson's count gates (the gate ledger's counts, kept contracts) count from
  the moment the lesson is offered (a `baseline` saved with the quest); state
  gates read the world as it is.
- An arc's peak is its own widest step (at most 6). At every open point at most
  6 charges are open on one place.
- Arc order may be stricter than `requires`, never looser. A `requires` edge
  that points at a later step is an error, and so is one inside a step unless
  either end is a charge of a nested arc (places side by side are not one
  moment).
- `build.py` folds the step order into each offered beat's `requires` (a step
  waits for the one before; milestones never wait), adding only waits that
  `requires` does not already imply, so the runtime needs no new rule.
- `validate.py` warns for every beat the step order holds back in play: one whose
  folded `requires` carry more than its author wrote (`spec.arc_order_waits`).
  Charges that share a step never wait for each other; each opens on its own
  `requires`.
- `validate.py` also warns above 3 innermost arcs on offer at once, and prints
  (as information) every point where more than 6 offered charges would be open
  at once, plus any beat that opens more than 6.

Compiled into `campaign_runtime.json`: `arcs` (at, act, steps, peak, depth, member
beats, parent), `beat_arcs` (beat id to its innermost arc and step) and
`lesson_arcs` (the same for lessons). `CampaignRuntime.arc_of(beat)`,
`lesson_arc(teaches)`, `arc(id)` and `arcs_open(state)` read them; the open step
is derived from fired flags and the quest ledger, so no save field exists.

## What the validator proves

`tools/campaign/validate.py` replays each campaign beat by beat with a supply
model built from the repo's own data: the scenario start, biome, faction and
icon registries, plus the spec's teachings, plants, charts, grants and unlocks.
It fails when any of these is true:

- a beat requires an unknown or later-act beat, or there is a cycle
- a post-game beat doesn't wait on the main ending
- an objective needs a hat that isn't unlocked yet
- an objective names a biome that isn't loaded, or a story biome has no chart beat
- the world tree is not one tree: two roots, a row whose hanging pair is not a
  register of its parent when its door opens, a parent charted after its child,
  a graph with more than six registers, a row that is not a biome, or a beat
  that names a biome with no row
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

The Demos' arcs, on their places (each line is an arc; indented arcs are its
nested charges; the steps are in `campaign.json`):

```
The Demos 👥🌾
  First Fruits 👥🌾
  The Milk Runs Out 👥🌾
  New Voices 👥🌾
  The Forest Listens 👥🌾›🦅🐇
    First Breath 👥🌾›🦅🐇
    The Druid's Loop 👥🌾›🦅🐇
  The Village 👥🌾›💰⚙
    Apprentice to the Mill 👥🌾›💰⚙
    The Village Chooses 👥🌾›💰⚙
    The Island Wakes 👥🌾›💰⚙
    Timber Country 👥🌾›💰⚙›👥🍞
    Spring Country 👥🌾›💰⚙›🔥❄
  The Blood Ledger 👥🌾›🦅🩸
```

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

The threads of Acts 2 and 3 are arcs of the tree above, each a run of steps:
Timber Country and Spring Country (the two countries, both in the Village),
The Druid's Loop (The Forest Listens, in the Forest) and Apprentice to the
Mill (The Mill Wakes is its last two steps). `two_tables` sits in the Village's
own step, beside the countries.

### What Fades — post-game, opens after `island_free`, ending: `the_door_stays_open`

| Act | Chapter | Beats |
|---|---|---|
| 1 Lantern Country | Five Lights | lantern_door, chain_ends, lantern_teaching, lantern_wakes, chain_flipped |
| 2 The Wet Country | What Fades | the_crossing, the_gray, watching_keeps |
| 3 Open Water | Verbs of the Open | the_verbs_come_home, the_first_contract, the_basin, the_chain_tested, hiding_in_the_light |
| 4 The Door | The Door Stays Open | the_rite, the_door_stays_open |

Its arcs, on their places (`>` is the next step, a space between names is one
step, indented arcs are nested in the arc above):

- `fades_five_lights` Five Lights, in Lanternfall: lantern_door > chain_ends >
  lantern_teaching > lantern_wakes > chain_flipped.
- `fades_wet_country` What Fades, in the Gilded Rot: the_crossing > the_gray >
  `fades_watching`.
  - `fades_watching` Watching Keeps, in the Zeno Latch: watching_keeps.
- `fades_open_water` Verbs of the Open, in Lanternfall, one step: `fades_verbs`
  and `fades_basin`.
  - `fades_verbs` The Verbs Come Home, in Lanternfall: the_verbs_come_home >
    the_first_contract.
  - `fades_basin` The Basin and the Chain, in Lanternfall: the_chain_tested >
    `fades_light`.
    - `fades_light` Hiding in the Light, in the Nulling Chamber:
      hiding_in_the_light.
- `fades_deep` The Basin, in the Shrine of Ashes: the_basin. It is three places
  under Lanternfall, so it cannot nest in `fades_basin`; `the_chain_tested`
  still waits on it through `requires`.
- `fades_door` The Door Stays Open, in Lanternfall: `fades_rite` >
  the_door_stays_open.
  - `fades_rite` The Rite, in the Gilded Rot: the_rite.

### The Loom — post-game, opens after `island_free`, ending: `close_it_upstairs`

| Act | Chapter | Beats |
|---|---|---|
| 1 Braids | Words You Were Never Given | braid_order, braid_word, second_loop, the_knot, loop_came_home |
| 2 Bridges & Compass | The Span | the_span, turned_compass |
| 3 What Holds | What Holds | braid_alphabet, the_fusion, fence_remembers, the_number_lied |
| 4 Upstairs | Close It Upstairs | close_it_upstairs |

The whole of The Loom happens in the Forest:

- `loom_braids` Words You Were Never Given, one step: `loom_braid` and
  `loom_loops`.
  - `loom_braid` The Braid Cares About Order: braid_order > braid_word.
  - `loom_loops` The Second Loop: second_loop > the_knot loop_came_home.
- `loom_span` The Span and the Compass, one step: the_span turned_compass.
- `loom_holds` What Holds, one step: `loom_alphabet` and `loom_fence`.
  - `loom_alphabet` The Braid Alphabet: braid_alphabet > the_fusion.
  - `loom_fence` The Fence Remembers: fence_remembers > the_number_lied.
- `loom_upstairs` Close It Upstairs: close_it_upstairs.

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
3. **Honest drive** (`🍄/🧪/honest_opening.py`): fresh boot,
   `RIG_UNLOCK_ALL=0`, no resource injection, keys and screen reads only, time
   passing only on the session clock. It plays Act 0 to `island_free` and banks
   one story-shelf snapshot per act.
   - `python 🍄/🧪/honest_opening.py --through island_free` is the one
     end-to-end run, with no resume.
   - `tests/test_honest_opening.py` plays the opening;
     `tests/test_honest_campaign.py` plays the rest act by act from the shelf.
     Skip both with `SW_SKIP_LONG=1`.
   - Not on its road: the milk arc, four of the five village paths, and
     `island_stops_asking` (its purity bar is 0.55; the drive's runs read
     below 0.08, and the only route shown to reach it is forgetting a word and
     relearning it:
     `docs/history/2026-12-28-island-stops-asking-reach.md`).

**Dev jump:** Escape menu (Z) → Dev → "start at beat…" → campaign → act →
beat. It starts a fresh `demos_normal` game at that beat. The rig verb is
`start_at_beat {id}`.
