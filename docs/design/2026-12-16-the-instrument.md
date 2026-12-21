# The instrument: one recursive graph, verbs by hat, real time

**Status:** design for planned work. It is not a spec of shipped behaviour. Written 16 Dec 2026
against `main` at `8a6047e5`. Every claim about existing code names a file and line in that
tree. It replaces the hats-as-scopes draft of 14 Dec, which was never merged: the owner has
since ruled out one stand per hat, six lenses on T Y U I O P, and a saved ledger.

## 1. The problems

- **Too much menu for the game.** A reading of the opening drive's code puts Act 0 at about
  62 menu presses against about 56 on the farm, across 31 overlay pages. These are estimates,
  not measurements; stage 0 makes the drive count them.
- **The verbs sit on the wrong hats.** The player is the Captain, but Attend, Gather and Reap
  live on the Ace (`Core/GameState/ToolConfig.gd:336`, `:348`, `:352`). The Captain holds only
  biome lifecycle: Cull, Compass, Add Biome (`ToolConfig.gd:296`, `:300`, `:305`).
- **Attention is held in three flags.** A terminal has `is_bound`, `is_measured` and `lit`
  (`Core/GameMechanics/Terminal.gd:42`, `:43`, `:76`). A strike darkens the plot
  (`Core/Actions/ProbeActions.gd:337`), and a dark plot keeps its probe and bank
  (`Terminal.gd:71-75`).
- **Time has no real control.** The time bar is a drawing: "Nothing here reads or writes sim
  time" (`UI/Widgets/TimeBar.gd:14-19`). The biome clock wraps (`fmod` at
  `Core/Environment/BiomeTimeTracker.gd:23`).
- **The world is stored twice.** Authored biomes are a flat list (`ALL_BIOMES`,
  `Core/GameState/ObservationFrame.gd:14`; `BIOME_ORDER`, `:30`) shown on a six-slot ring
  (`Core/GameState/ActiveBiomeManager.gd:34`). The worlds inside icons live in a separate tree,
  `FractalAtlas` (`Core/Instrumentation/FractalAtlas.gd:9-15`), which `GameState` does not save.
  On load the serializer rebuilds the generated biomes from their saved states
  (`Core/GameState/GameStateSerializer.gd:473`), not the tree.

The owner's order of work: the mechanics first, into a simpler instrument; then the story in
JSON, reorganised.

## 2. What the owner ruled, and what is a default

**Ruled.**
- No ledger. Snapshots are taken along the story; the time bar becomes prominent.
- The Ace is time: Q plays backward, E pauses, R strikes, F plays forward. A second tap in the
  same direction rewinds or fast-forwards.
- Attend and Gather belong to the Captain. Strike no longer unattends. Gather pays the bank and
  lets the plot go. Reap is the Captain's mega gather, a held Shift+Q (Q gathers one, Shift+Q the marked batch, holding Shift+Q the season), and makes everything dark.
- The Captain moves through layers. Chart drills into a node and makes it traversable. Entering
  an icon gives a biome, as descending does today. Each layer looks like today's farm view.
- The story takes the same recursive shape. The Membrane Story is retold in this form in a
  later document.
- The known-icon multiplier drops from ×6 to ×4.
- The past is looked at first. Acting in the past is the next plan.
- A faction is named by its private pair in single quotes, south pole then north pole, beside
  its English name.
- Hat order runs from most personal (Icon) to most abstract (Captain). The story is reordered
  around the hats.

**Said as "maybe", built as defaults the owner can overturn:** one main icon per biome that is
always attended; the campaign as a named subset of the infinite set of graphs; comma and period
stepping the information pages.

**Parked:** the unitary inventory, Breadwinner, rolling against resources.

## 3. Glossary

| Word | Meaning here |
|---|---|
| **graph** | A biome: icons up to the qubit cap (6 today) with ties between them. |
| **icon** | One qubit with two named poles, written north/south, as in `icons.json`. |
| **inside** | The graph behind an icon. Authored for the named biomes, generated from the pair otherwise. |
| **main icon** | The pair a graph was entered through. From outside, the graph *is* that icon. |
| **layer** | One graph as the Captain stands in it. Going up shows its parent. |
| **node** | An icon seen as a place in the tree: something you can chart, enter or cull. |
| **chart** | Pay once to open a node's inside and enter it. Entering it again is free. |
| **attended** | A plot is bound to a register and watched. The one attention state after stage 1a. |
| **bank** | What strikes on a plot have earned and not yet been gathered (`strikes`, `Terminal.gd:69`). Separate from attention. |
| **page** | One information view. Each hat has a list of pages; the farm is first for every hat. |
| **hat** | A verb set and a list of pages. Hats share the place and the selection. |

## 4. The model

1. **A graph is a biome.**
2. **Every icon has an inside, and the inside is a graph.** The named biomes are authored
   insides. Every other inside is generated from the pair, as descent does today
   (`Core/Instrumentation/FractalWorldService.gd:60`).
3. **The root is the inside of the player's own icon, 👥/🌾.** That is The Demos' first icon and
   today's home biome, `TheDemos` (`Core/Biomes/data/biomes.json:7978`;
   `ProbeActions.gd:538`). So every layer is a biome, and the farm view draws every layer the way
   it draws one now.
4. **A graph's main icon is the pair it was entered through.** It is a real register in the
   parent. Today the generator already bakes the opener's pair onto register 0 of the inside
   (`GameStateSerializer.gd:434-438`).
5. **The Captain's verbs are the same at every layer.** Attend and Gather act on the node under
   the cursor. Chart drills in. Up returns to the parent. Grow adds a node to the graph you
   stand in. Cull removes one and closes its inside.
6. **The campaign is a tree of named nodes** inside that infinite set: which icons have authored
   insides, where they hang, and which arcs sit on them.
7. **The story sits on the nodes.** An arc names where it is in the tree, and arcs nest as the
   tree nests. The spec's caps already match the world's: six charges wide, three deep. The
   atlas depth cap is 3 (`FractalAtlas.gd:6`).
8. **Hats share the place and the selection.**

Lines 3, 4, 5 (Grow and Cull) and 8 are readings, not rulings (section 10).

## 5. Before and after

### Verbs per hat

| Hat | Key | Today | After stage 1b (and 2, 3) |
|---|---|---|---|
| Captain | 7 | Q Cull Biome, E Compass, R Add Biome or Chart (`ToolConfig.gd:296-308`). No F. | **Tending:** Q Gather, E Up (Compass until stage 2), R Chart, F Attend. Shift+Q and Shift+F mass. Hold Shift+Q Reap. **Shaping** (second mode, from stage 2): Q Cull, E Up, R Grow, F Attend. |
| Ace | 8 | Q Gather, E Pause (no verb, `:340-343`), R Strike, F Fast-forward or attend a dark plot. Shift+F Mass Attend, Ctrl+Shift+F Reap (`:336-353`). | Q play backward (stage 3), E Pause, R Strike, F play forward or fast-forward. Shift+R mass strike. |
| Icon | 5 | Inject mode: Q Trim Icon, E Loops, R Add Icon (Incorporate on a tracked, ripe plot), F Track (`ToolConfig.gd:175-185`). Mirror mode: Release, Compare, Stay Home. | Track and Incorporate stay. Add and Trim become the Captain's Grow and Cull. |
| Others | 4, 6, 9, 0 | As today. | As today. |
| The Demos | none | Not a hat. | A hat with no verbs, on backquote (stage 5). |

Hats move to the new personal-to-abstract order in stage 5. Until then the keys stay as
`ToolConfig.gd:42-50` has them.

### Plot states

| Today | After stage 1a |
|---|---|
| Fog: unbound. | Unattended. |
| Lit: bound and attended. | Attended, bank empty or not. |
| Dark after a strike: bound, not lit, keeps probe and bank (`Terminal.gd:71-75`). | Gone. Strike leaves the plot attended. |
| Legacy measured snapshot (`is_measured`, `Terminal.gd:43`). | Gone. Old saves load it as a one-entry bank. |
| Gather on a lit plot with nothing banked: a no-op (`ProbeActions.gd:1100-1107`), greyed out (`UI/Core/ActionValidator.gd:271-287`). | Releases the plot and charges nothing. |
| Gather on a banked lit plot: pays, the probe stays (`ProbeActions.gd:921-928`). A dark plot is released. | Pays for 1🧺 and releases the plot. |
| (none) | Attended and held by a chart (stage 2c): Gather and Reap pay its bank and leave it attended. |

### The world store

| Today | After stage 2 |
|---|---|
| `ALL_BIOMES`, `unlocked_biomes`, `BIOME_ORDER`, with no parent (`ObservationFrame.gd:14-30`). | One tree. Every graph but the root has a parent graph and the icon it hangs from. |
| Six-slot ring, `_slot_assignment` (`ActiveBiomeManager.gd:34`), on T Y U I O P (`:13`). | T Y U I O P pick a node in the parent graph. G H J K L ; pick a node in the graph you stand in. Both read the tree. |
| `FractalAtlas` tree, not saved; generated biomes rebuilt on load (`GameStateSerializer.gd:473`). | Saved as part of the one tree, save version 12. |
| `]` Descend and Shift+`]` Ascend (`UI/Core/InputBindingRegistry.gd:115-116`). | Chart and Up on the Captain. |
| Leaving an inside may unload it (`FractalAtlas.gd:13`; `FractalWorldService.gd:190`). | A charted inside stays loaded and keeps evolving. Cull is the only unload. |
| Random Add Biome and Compass forecast (`ToolConfig.gd:300`, `:305`). | Retired. Chart acts on the node under the cursor. |
| Cull refusals in code: home, the seed pair (`SEED_BIOMES`, `ObservationFrame.gd:26`), Woodlot (`Core/Farm.gd:2016`, `:2024`, `:2030`). | In data: the root, the graph you stand in and those above it, and nodes the campaign keeps. |

## 6. Worked examples

Keys are as they will stand after stages 1b and 2, with today's hat digits (7 Captain, 8 Ace).
Numbers in the glyph lines are illustrative, not measured. Every line below except the two
marked *planned* passes the reference parser in `tests/test_glyph_language.py` (`classify`).

### The Captain's loop, on the Village

The Village's three runtime registers are `🔥/❄,👥/🍞,⚙/💨`, tag `4ed9`
(`docs/GLYPH_LANGUAGE.md:36`). Nothing is attended yet:

```
spacewheat/Village@4ed9  🔥❄? 👥🍞? ⚙💨?
```

1. `H` picks the 👥/🍞 node. `F` attends it (Captain). The register is now read:
   ```
   spacewheat/Village@4ed9  |👥⟩  [.66]👥  🔥❄? ⚙💨?
   ```
2. `8` puts on the Ace. The Strike chip is the projector family:
   ```
   |👥 🍞⟩⟨👥 🍞|
   ```
   `R` strikes. The Village is closed, so the register collapses. The plot stays attended and
   banks:
   ```
   spacewheat/Village@4ed9  |👥⟩  [1]👥  🔥❄? ⚙💨?
   ```
   R may strike again. A re-strike right after a collapse finds p near 1 and pays the floor
   (`ProbeActions.gd:330-333`).
3. `7` puts the Captain back on. The Gather chip pays the bank for 1🧺:
   ```
   |3👥⟩⟨👥|  1🧺
   ```
   `Q` gathers. The plot is released and the register goes dark again:
   ```
   spacewheat/Village@4ed9  🔥❄? 👥🍞? ⚙💨?
   ```

Six presses and two hat switches (H F 8 R 7 Q), against four and none today (H F R Q). The
pointer row (tap attends, tap strikes, hold gathers; `ToolConfig.gd:84-90`) stays shared by
every hat, so the mouse loop needs no switch.

### Charting into an icon and coming back up

This needs stage 2. Today the root, The Demos' home, has one icon, 👥/🌾
(`Core/Biomes/data/biomes.json:7993-7996`):

```
spacewheat/TheDemos@c9ec  👥🌾?
```

So the root has no 👥/🍞 node, and the Village cannot hang there as the tree stands. Where the
Village hangs is for the S1 table to decide: from 👥/🌾, from a node the table adds to the root,
or from a faction layer. This example assumes the S1 table gives the root a second icon,
👥/🍞, and hangs the Village from it. The root then reads:

```
spacewheat/TheDemos@4d1f  👥🌾? 👥🍞?
```

1. Standing in the Village, `J` picks the ⚙/💨 node and `R` charts it. ⚙/💨 must already be
   incorporated (Icon hat `F` Track, then `R` once ripe;
   `Core/Instrumentation/FractalWorldService.gd:100-113`). That gate stays (decision 4). The
   Captain pays once, at today's price for a generated inside. Chart binds a probe to ⚙/💨,
   held by the chart, builds the inside and enters it.
2. The parent now always reads the charted node:
   ```
   spacewheat/Village@4ed9  |⚙⟩  [.7]⚙  🔥❄? 👥🍞?
   ```
3. The inside is a generated graph, named by today's rule (`FractalAtlas.gd:25-35`, `:74-75`):
   for register 2 of the Village, `FX_9cad1c9c94b865a9`. Its first register is ⚙/💨. Say the
   generator adds 🪓/🪵 and 🧭/🌾 (an example; the tag hashes that list). All dark at first:
   ```
   spacewheat/FX_9cad1c9c94b865a9@2833  ⚙💨? 🪓🪵? 🧭🌾?
   ```
   Its path from the root, in the planned path form (*planned*), through the root's assumed
   👥/🍞 node:
   ```
   👥🍞›⚙💨
   ```
4. The farm view draws this layer as it draws any biome. `H` picks 🪓/🪵, `F` attends it:
   ```
   spacewheat/FX_9cad1c9c94b865a9@2833  |🪓⟩  [.58]🪓  ⚙💨? 🧭🌾?
   ```
5. `E` goes up, free. In the Village, ⚙/💨 is still attended; the inside keeps evolving:
   ```
   spacewheat/Village@4ed9  |⚙⟩  [.64]⚙  🔥❄? 👥🍞?
   ```
6. `J` then `R` enters again, free. From inside, `T Y U I O P` pick a node in the Village and
   move into its inside if it is charted.

### Looking at the past

After stage 3, with the Ace on: `Q` plays backward, `Q` again rewinds. The world is held, the
field shows the recorded readings, and unattended stretches are dark. `F` plays forward and
locks into the present, where a second `F` is fast-forward at 1🍞. In the past every verb but
transport refuses and says why.

### The two planned glyph forms

A faction's name (*planned*):

```
Debt Wardens '⛓💸'
```

- **The quoted faction name**: the English name, then the naming pair in single quotes, south
  then north. Debt is north 💸, south ⛓ (`Core/Factions/data/icons.json:549-551`); the pair is an
  example, and stage 6 picks each faction's. It is a display name, not a scope. Bare pole pairs
  elsewhere keep north first, and `faction/Name@tag` does not change.
- **The path of icon pairs**, joined by `›` from the root down. The glyph language already reads
  `›` as descent between single poles and says the game does not write `›` lines yet
  (`docs/GLYPH_LANGUAGE.md:72-75`). Nested arcs are already indented with `›`
  (`Core/Story/ArcPage.gd:190`, `UI/Widgets/GlyphPage.gd:291`); after stage 7a that indent means
  the same thing.

Today's reference parser refuses both. Stages 6 and 7a add them to the glyph language and the
parser.

## 7. The stages

One pull request per stage. Each retires what it replaces, with no switch keeping the old way.
The bar for each: the pytest floor, `tools/campaign/build.py --check`,
`tools/campaign/validate.py`, the honest opening drive, every printed glyph line parsed, and
Guide, tutorial text and key hints updated in the same PR. Unmeasured stays dark.

### Stage 0: groundwork

- **Lands:** open PRs 319 (force graph on the simulation clock) and 321 (market-timing drive);
  a read-only rig verb giving the key for a hat and verb; menu, farm and navigation press counts
  in the opening drive; a version 11 save fixture with struck-dark plots and a legacy measured
  terminal.
- **Retires:** hard-coded hat keys in rig scripts; unused scripts are deleted.
- **Proves:** the drive reports its press counts.

### Stage 1a: one attention state

- **Lands:** a plot is attended or not, and the bank is separate. Strike collapses, banks and
  leaves the plot attended. Gather pays for 1🧺 and releases; on an empty bank it releases and
  charges nothing. Reap pays every bank, runs its rite and releases every probe. The first-season
  rule stays. Old saves: a dark plot that held its probe loads attended; a legacy measured
  terminal loads as a one-entry bank.
- **Retires:** `lit`, `darken()` after a strike (`ProbeActions.gd:337`), the legacy
  `is_measured` snapshot, and `redarken_biome` (`Core/Campaign/campaign.json:313`).
- **Proves:** the two-state table and every transition; Gather with and without a bank; Reap
  leaves nothing attended; the version 11 fixture loads as described; the drive is green.

### Stage 1b: verbs on the right hats

- **Lands:** the verb table in section 5. One chord rule: Shift on a verb key reads that key's
  `shift_action`, and Shift held past the hold time reads its `shift_hold_action` (as built; first
  written as a Ctrl+Shift chord, which ran on F alone). Q, E and R read the same fields. The Captain is the default hat and the one a repeated hat press
  returns to. Per-verb unlocks (a tutorial step or a story flag) compiled from `campaign.json`;
  until stage 7, Chart and Cull keep today's flags and Reap its step. Verbs name their plane.
  Pause belongs to the Ace alone.
- **Retires:** `VERB_UNLOCK_STEP` (`UI/Core/UIProgression.gd:193`); re-press falling back to Ace
  (`QuantumInstrumentInput.gd:264-270`); the plane map that knows only `"ace"`
  (`Core/GameState/PlaneRegistry.gd:227-232`); `_time_peek` unpausing on F for every hat, and
  pausing on E for every hat whose E has no verb (`UI/PlayerShell.gd:195-232`); hard-coded `"ace"` checks outside the tables;
  `UI/Widgets/ReapButton.gd`, `VerbGrammar.is_reap_chord` (`UI/Core/VerbGrammar.gd:52`).
- **Proves:** the verb chip, grammar and reap route tests restated; every unlock from the
  compiled table; the drive green with its hop count. Update 2026-12-20: Ctrl+Shift+Q is Firefox's
  Exit and a page cannot stop it, and every Ctrl+Shift letter on Q, E, R, F belongs to some browser,
  so the Ctrl+Shift chord is retired: Reap is a held Shift+Q (one hold rule in the chord table).
  Then a Windows build.

### Stage 1c: the multiplier, ×6 to ×4

- **Lands:** `MULT_ICON_ON_TOP` from 3.0 to 2.0 (`ProbeActions.gd:537`), so the known-icon tier
  is ×2 times ×2 (`:532`).
- **Proves:** any test number that moves is re-measured from a run quoted in the PR.

### Stage 2: one recursive graph

This waits on the owner's go on the S1 table.

- **2a. One saved tree.** Lands the tree, save version 12 (from 11, `Core/GameState/GameState.gd:71`)
  with an explicit version 11 branch. `campaign.json` carries the S1 table. The validator checks
  that each authored inside hangs from an icon its parent really has, and that each story door
  opens a node of a graph charted before it.
- **2b. Chart is the one way in.** `Farm.discover_biome` and `Farm.open_biome`
  (`Core/Farm.gd:2083`, `:2150`) and `FractalWorldService.enter_icon` merge into one path: gate,
  pay, build, enter. Chart pays once; entering again and Up are free. A price is the campaign's
  (5📜 for the chart doors, `campaign.json:214`) or else today's formula, (depth + 1) times the
  icon's injection cost (`FractalWorldService.gd:118-122`), with depth counted from the nearest authored graph so no price or cap
  moves. The incorporate gate stays. Retires random discovery, Compass, `unload_off_path`, the
  slot store and `]` / Shift+`]`.
- **2c. A charted icon stays attended.** Chart binds a probe marked as held by the chart. Gather
  and Reap pay its bank and leave it attended; Cull releases it. So the world sleeps only when
  the Ace pauses it.
- **2d. Grow and Cull on the Captain.** Grow is today's Add Icon at the same cost. Cull is
  today's Trim cost plus today's biome liquidation, as one function for every kind of inside.
  Cull refusals move from `Farm._cull_gate_for` (`Core/Farm.gd:1993`) to data.
- **Proves:** the tree, generated insides included, survives save and load; Chart, Up, Grow and
  Cull at each depth; prices and the depth cap unchanged on a table of cases; a charted icon keeps
  its reading through Gather and Reap; frame cost with every charted inside evolving; the drive
  green with its navigation presses. Then a Windows build.

### Stage 3: time is real

- **Lands:** one monotonic session clock in simulation seconds, saved. A `FieldHistory`, in
  memory only, sampled for the graph being drawn: each attended node's position, population,
  purity and phase, and strikes with their pole. Unattended stretches are dark. It is capped and
  not saved, so after a reload the past shows story marks with dark between them. At every story
  flag a full save goes onto a snapshot shelf, outside the autosave ring and its 60-second
  throttle (`Core/GameState/SaveLoadCoordinator.gd:20`; beat hook at
  `Core/Boot/RuntimeMount.gd:474-495`). Snapshots load like any save. The time bar becomes a
  real slider with beats and strikes as marks. The `−` `=` speed keys stay, relabelled so they do
  not read as rewind. The Ace transport of section 6.
- **Retires:** the drawn-only time bar and the wrapping clock as the game's time.
- **Proves:** the clock never wraps and survives save and load; fast-forward leaves no gap;
  unattended stretches are dark; one snapshot per flag; the playhead at t shows what was recorded
  at t; the right end restores the live view exactly.

### Stage 4: the waterfall

- **Lands:** the past extruded behind the present along the camera's depth. Each node is a vine:
  its path through the force layout, thick with population, marked where struck, dark where
  unattended. The time bar drives the camera down the vines.
- **Retires:** the classic 2D renderer and its switches, `SW_CLASSIC_2D`, `--classic-2d` and
  `SW_FIELD_3D`.
- **Proves:** vine geometry from a scripted history; dark drawn dark; the camera locks at the
  present; frame cost under the existing keys. Then a Windows build.

### Stage 5: one menu, pages per hat

- **Lands:** comma and period step through the worn hat's pages, the farm first; Escape stays
  apart. One host, a page list per hat in `UI/Core/MenuRegistry.gd`; touch gets two step arrows.
  A bottom strip shows one glyph line of what the worn hat cares about. After stage 2 some
  Captain pages may repeat what the layers show; the owner picks which retire, from screenshots.
- **Hat order and pages.** Today's pages other than Escape, laid over the personal-to-abstract
  order. Keys 4 to 0 follow this order: 4 Icon, 5 Merchant, 6 Druid, 7 Operator, 8 Spark,
  9 Ace, 0 Captain. Keys 1 to 3 stay modes. The Demos is a hat with no verbs, on backquote.
  Everyone's pages come after the farm in every hat's list.

  | Hat, in order | Pages after the farm |
  |---|---|
  | Everyone | Arc, Deals, Guide |
  | Icon | Self, Lexicon, Affinity, Alignment, Coverage, Hints |
  | Merchant | (Deals leads its list) |
  | Druid | Biome microscope, Subspace, Whole, Matrix |
  | Operator | Manifold, Bridges |
  | Spark | Bridges |
  | Ace | The time page (the waterfall with the event list) |
  | Captain | Network, Selector, Map atlas, Map graph, Neighborhood graph |
  | The Demos | Vectors, Eigenstate, Drift, Bits, Story, Live |

  Today the keys are 4 Spark, 5 Icon, 6 Merchant, 7 Captain, 8 Ace, 9 Operator, 0 Druid
  (`ToolConfig.gd:42-50`).
- **Retires:** the X, C, V, B, N, M and `[` openers, each overlay's own tab keys, and inert
  bindings.
- **Proves:** every page is reachable from a hat and by no letter key; Act 0 can be finished with
  the hats it has; the drive's menu presses against stage 0's. Then a Windows build.

### Stage 6: a faction is its icon

- **Lands:** a `name_icon` per real faction, from pairs no other faction uses; one display
  function for the quoted name; the form in the glyph language and the parser. Stored keys stay
  the English names.
- **Proves:** each faction has one unique pair; every printed name parses.

### Stage 7: the story in the same shape

Each part merges only after the owner's go on its table.

- **7a. The form.** An arc names its node (`at`, a path of icon pairs) and each beat names the
  hat that advances it. The spec, compiler and validator carry and check both. Arcs sit on
  authored nodes only in this pass. The path form and its grammar rule land.
- **7b. The Demos, consolidated.** Its 44 arcs (`campaign.json:242`), each one charge wide
  today, regrouped into nested arcs that follow the tree. Act 0's six lessons become charges,
  re-taught for the new instrument, starting with exploring. Story charges sign and pay
  themselves when met; deals stay a choice.
- **7c. The Membrane Story**, built from its own document as the owner rules.
- **7d. To the ending.** An honest keyboard drive from a fresh game to the ending, a snapshot per
  act, a build, and the `ready-for-human-playtest` issue with its session split.

## 8. The story track

Documents, written from the first day beside the code:

- **S1. The campaign tree.** Every node The Demos uses: icon, parent graph, authored or not,
  chart price, arcs. It says whether a faction layer sits between the root and the places. Stage
  2 waits on the owner's go on it.
- **S2. The Membrane Story** is retold in this form in a later document.
- **S3. This document.**

## 9. Deferred

Each needs its own go: acting in the past (resume from a past moment, recorded strikes replay
their results); a strike resolved through another game; each hat its own biome; the graph drawn
per hat; the Ace slowing time by degrees toward a stop.

## 10. Open decisions and their defaults

The default is what gets built unless the owner says otherwise.

| # | Question | Default |
|---|---|---|
| 1 | The root of the tree. | The inside of 👥/🌾, today's home biome. |
| 2 | Grow and Cull: biomes only, or icons too? | Both, on the graph you stand in. The Icon hat keeps Track and Incorporate. |
| 3 | Does a charted icon stay attended through Gather and Reap? | Yes. The world then sleeps only on pause. |
| 4 | Chart's price and gate. | Unchanged. The incorporate gate stays, so entering a pair still needs it incorporated. |
| 5 | Random discovery and Compass. | Both retire. |
| 6 | Does culling a generated inside pay out? | Yes, one liquidation function. This is a new payout. |
| 7 | The Membrane Story: one campaign with The Demos, or its own? | Decided on its own document. |
| 8 | Do hats share the place and the selection? | Yes. |
| 9 | "The dual list state." | The bound, lit and legacy measured flags become one. |
| 10 | The Captain worn from the first frame. | Yes, and the default hat. |
| 11 | The keyboard loop crosses hats twice; the mouse does not. | Accepted, measured in the drive. |
| 12 | Fast-forward cost, the past, history. | Fast-forward keeps its 1🍞; the past is free; history is not saved. |
| 13 | The classic 2D renderer. | Retires with the waterfall. |
| 14 | Hat order and the page table. | As stage 5 lays them out. |
| 15 | Each faction's naming pair. | Its first listed private pair, for the owner to correct. |
| 16 | Story charges sign and pay themselves. | Yes; deals stay a choice. |

## 11. Risks

- **Stage 2 is the largest piece**, touching saves, loading, input and the renderer. Hence 2a
  to 2d.
- **Bread per loop rises**, by ruling: every gather is followed by a paid attend.
- **The world no longer sleeps on its own**, and charted insides keep evolving. Frame cost is
  measured in stage 2.
- **Nothing here has been seen on a screen.** Builds go to the owner after stages 1b, 2, 4 and 5.
