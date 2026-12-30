# SpaceWheat — Game Codex

> **This is the single canonical entry point for understanding SpaceWheat.**
> Read it top to bottom and you will hold the whole game: its thesis, its physics,
> its controls, its loop, and the honest open questions about its elegance and its
> fun. It is written for a fresh reviewer (human or AI) arriving with no context.
> Every claim points at the file that is the authority for it, so you can verify
> rather than trust.
>
> Provenance: written 2026-07-03 after a long deslopification effort — a
> closed-system physics migration, ~15 dead-code purge rounds, a UI/menu re-org,
> and a nine-item UX bug sweep. The codebase you are reading is deliberately
> smaller and more honest than it was; this doc is the synthesis of that work.
>
> Refreshed 2026-08-03 (doc-truth pass, claims re-verified in code): the default
> renderer is now the 3D cognifold field (§5.6); the M surface tab row updated
> (§5.4); the ending's spectral-gap number corrected in §8; and §5.6 now names
> the Witness organ and the cognifold transparency instrument, which post-date
> the original writing. Everything else stands as written.
>
> Refreshed 2026-08-04 (campaign fable push): §8's fun/legibility questions
> carry per-item status — the gap is legible (live glosses, B campaign marker,
> SpectralPreview what-if), the fork is a persistent choice quest, soft-gate
> scores are on the Arc tab, and Q2's premise correction is recorded (planting
> was never a DELIVER side-effect). Acts are announced + ambient (StoryAtlas);
> planting now PRESERVES the biome's state (owner ruling — the tensor
> extension stands; the ground-state reset is gone).

---

## 1. The one-paragraph pitch

SpaceWheat is a **quantum farming game where the story IS the physics**. Each
plot of your island is a real qubit; each biome is a small quantum computer
evolving under its own Hamiltonian. You grow your "signature" — a personal set of
physics axes — by watching qubits ripen and incorporating them, you trade the
rare measurement outcomes for resources, and you compose biomes by choosing which
emoji-atoms to plant in them. The narrative advances not through dialogue trees
but through **thresholds on live quantum observables**: a story beat fires when a
biome's energy spectrum, your signature's growth, or an ecology's diversity crosses
a soft continuous gate. The campaign's ending is a literal spectral-gap condition —
you win a plural, un-collapsible island not by picking "the good option" but by
composing a Hamiltonian that physically cannot fall into a single dominant mode.

---

## 2. The mental model: "story is the physics"

Hold these five ideas and everything else follows.

1. **A biome is a quantum computer.** Each biome owns exactly one density matrix
   `ρ` (pure state, closed system) evolving under a Hamiltonian `H`. Authority:
   `Core/QuantumSubstrate/QuantumComputer.gd`.

2. **Icons are the physics vocabulary (H).** An *icon* is a two-emoji axis
   (a qubit) with self-energies, a Rabi coupling, and cross-couplings to other
   icons. Planting an icon in a biome adds a qubit and its `H` terms. Authority:
   `Core/Factions/data/icons.json` → `Core/QuantumSubstrate/HamiltonianBuilder.gd`.

3. **Factions are loadouts, biomes are scaffolds.** A biome ships bare (a set of
   emojis + visual slots). A *faction* supplies a *signature* (a set of icons)
   that gets *realized* into the biome at runtime, giving it its live physics.
   Authority: `Core/Factions/data/factions.json`,
   `Core/Biomes/data/biomes.json`, `Core/Environment/Components/BiomeQuantumSystemBuilder.gd`.

4. **Story flags fire from soft thresholds on observables, not from scripts.**
   Every narrative beat is a set of predicates over live quantities (spectral gap,
   Var(H), signature growth, atom diversity, berry phase, faction standing),
   combined with a smooth geometric-mean gate. Authority:
   `Core/Quests/data/story_flags.json` + `Core/Quests/QuestManager.gd` +
   `Core/Quests/QuestMath.gd`.

5. **The system is closed and unitary by default.** `ρ` stays pure (`Tr(ρ²) = 1`)
   forever; evolution is the exact propagator `U = exp(−iH·dt)`. The dissipative
   (open / Lindblad) path is fully built and wakes **per biome**: a biome whose
   `regime_override` is `"open"` runs dissipative while the island stays unitary.
   The wet country is the post-game campaign *What Fades*, which is in development.
   Authority: `QuantumComputer.is_open_here()`, `Core/GameMechanics/BalanceConfig.gd`
   (`physics_switches`), `docs/CLOSED_SYSTEM.md`.

The design consequence of #4 + #5: **the player authors narrative by authoring
physics.** They cannot talk their way to an ending; they build a Hamiltonian whose
spectrum has the shape the ending requires.

---

## 3. Locked vocabulary

These terms are **locked** — use them exactly. The authority is `Core/Documentation/glossary/`.

| Term | Meaning (glossary) |
|------|--------------------|
| **atom** | A single emoji. The smallest named unit of matter. |
| **cloud** | A set of atoms — "everything that touches a thing." (A faction's emoji set.) |
| **icon** | A named two-atom physics record; **provides H** to a neighborhood. (= one qubit axis, `pole_0`/`pole_1`.) The pair is **ordered**: the south pole is what the word provides, and `B/A` can be a different word from `A/B` (Commerce `⚖/💰`, Levy `💰/⚖`). See `Core/Documentation/glossary/icon.md`. |
| **sibling** | The two atoms that share one icon's axis (north & south pole of one qubit). |
| **signature** | **A set of icons.** The icon side of a faction or neighborhood. This is the player's growing "vocabulary of physics." |
| **family** | All atoms reachable by (open-system) Lindblad transfers — the weak-coupling graph. |
| **neighborhood** | A configured `(biome, induced signature)` cluster. **Factions own neighborhoods.** |
| **faction** | A named agent = a signature (icons) + a cloud (atoms) + alignment couplings + standing. The player is one: **The Demos** `'🌾👥'`. A faction is written as its name and its own pair, south then north (`docs/GLYPH_LANGUAGE.md` section 17). |
| **webway** | See `Core/Documentation/glossary/webway.md` — inter-node coherent edge concept. |

Traps a fresh reviewer will hit:
- *signature ≠ atoms.* A signature is icons; a cloud is atoms. Do not conflate.
- The faction JSON also has a 12-element `bits` array (a faction-space coordinate);
  that is **not** the game-term "signature." When this doc says "signature," it
  means the set of icons.
- "vocabulary" is a **retired** informal synonym for signature; you may still see
  it in a few comments. Prefer "signature."

---

## 4. Physics: H (icons), L (biomes), closed unitary

### 4.1 The substrate
- One `QuantumComputer` per biome owns a dense `ComplexMatrix` density matrix `ρ`
  and a `RegisterMap` (emoji ↔ qubit index). `Core/QuantumSubstrate/QuantumComputer.gd`.
- Closed evolution is **exact**, not integrated: eigendecompose `H = VΛV†`, build
  `U = V·diag(e^{−iλ·dt})·V†`, apply `ρ ← UρU†`. No Euler drift; purity is
  conserved by geometry. GDScript path in `QuantumComputer.gd`; C++ kernel in
  `native/src/quantum_evolution_engine.h`.

### 4.2 Hamiltonian authority — `icons.json`
Each icon is a qubit axis:
```json
{ "name": "Void", "pole_0": "🕳", "pole_1": "🪐",
  "self_energy_0": 0.35, "self_energy_1": 0.1,
  "rabi_coupling": 0.5,
  "hamiltonian_couplings": { "⚫": [1.1, -0.5], "🌀": 1.1 } }
```
`HamiltonianBuilder.gd` assembles: diagonal self-energies (σz), Rabi (σx, same
qubit), cross-icon couplings (ZZ-like), scales by `hamiltonian_coupling_scale`,
then Hermitianizes `H = (H + H†)/2`. Some icons carry a periodic `driver`
(e.g. the sun/moon Solar axis) that modulates `H`'s diagonal each frame.

### 4.3 Dissipative authority — `biomes.json` (inert until a biome opens)
When `dissipative_dynamics = true`, `LindbladBuilder.gd` reads a biome's
`atom_components` (`lindblad_outgoing/incoming`, `decay`, `gated_lindblad_source`)
and builds jump operators `L_k`. **In the shipped closed mode this returns an
empty operator set** — biomes carry L as *primed, dormant* content. Design
guidance (see memory / `docs/CLOSED_SYSTEM.md`): L should be sparse; ecology
belongs in `H` (icon couplings), not in dense dissipators.

### 4.4 Realization — how the three layers compose
A biome boots as a bare scaffold. When a faction icon is planted:
`expand_quantum_system(north, south)` adds a qubit, looks up that pole-pair in
`icons.json`, loads its `H`, activates any primed `L` whose poles now exist,
rebuilds the operators, and re-grounds `ρ`. Authority:
`Core/Environment/Components/BiomeQuantumSystemBuilder.gd`. A `physics_signature`
(hash of all builder inputs) guards against the C++ twin drifting from the source.

### 4.5 Economy — Boltzmann pricing
Value is surprisal: `E = −kT·log p`, where `p` is a measured outcome's marginal
probability. Rarer collapses pay more. `Core/Markets/EnergyPricing.gd`;
market/contracts in `Core/Markets/MarketLattice.gd`.
- **Caveat worth knowing:** per-biome `kT` is derived from the biome's *von-Neumann
  entropy*, which is ≈0 for a pure closed state — so in the shipped mode `kT` is
  effectively constant (`market_temperature`, default 10). Prices still vary,
  but through the per-emoji marginal `p`, not through temperature. (This is the
  same "closed-state degeneracy" family as several retired predicates; see §8.)

### 4.6 Who mutates state / the C++ twin
ρ lives on each biome's `QuantumComputer`. The native `MultiBiomeLookaheadEngine`
(`native/src/`) is the only integrator: it batches all biomes × ~13 phrames across
one bridge crossing and returns evolved ρ, Bloch metrics, purity and mutual
information, which `BiomeEvolutionBatcher` plays back into ρ one phrame at a time.
It keeps its own copy of the builders' H/L: every write to `hamiltonian` or
`lindblad_operators` stamps `QuantumComputer.operator_epoch`, and the batcher
re-registers a biome whose epoch moved (holding it still, frames dropped, until
the engine is free to take the new operators). A time skip steps at once, so it
first discards the packet being computed and re-registers: a Cull or a Grow just
before it never leaves the engine at the old size (`tests/test_cull_steps.py`). A
physics-signature check is the backstop.

Everything else that writes ρ (a strike, a gate, a Spark jolt, a standing
contract's tick, a load, a rig driver) stamps `QuantumComputer.state_epoch`. When
the epoch has moved past the one the buffered frames were forecast from, the
batcher evolves the live ρ that phrame instead of replaying a stale frame, and
forecasts again from there. No caller invalidates the lookahead by hand; the input
layer holds no buffer code (`tests/test_lookahead_follows_writes.py`).

**One clock.** Every biome advances `PhysicsConfig.PHRAME_SIM_DT` (0.02 sim-s)
per phrame, times its `observation_stride` (the `−`/`=` clock), in both lanes:
the player's lookahead and the rig's direct stepping (lookahead off). Standing
contracts and gated channels tick on the same clock. A biome's
`max_evolution_dt` is its resolution: it caps the integrator substep and never
sets how much time passes. Refills continue the buffer from its last frame. So
a biome's state depends only on how long it has run, not on which biomes shared
its packet or which lane ran it: a state can be found again
(`tests/test_shared_clock.py`; owner ruling 2026-11-13).

### 4.7 The world tree

The world is one tree of graphs (`Core/Instrumentation/WorldTree.gd`, saved whole as
`world_tree` in save version 12). Every icon in a graph is a door to the graph inside it.
The **root** (the Demos) is the only place charted on a fresh boot; the Forest and the
Village are its first doors, charted by the player, free. **Chart** (Captain R) charts the
icon under the cursor and steps in; **Up** (Captain E) steps out to the graph that holds
you. The authored places (`world_tree` in `campaign.json`: name, the chain of icon pairs
from the root, the beat that seats the pair, the beats that open the door, the price in 📜)
are **kept**: a register an authored place hangs from can never be culled. Every other icon
is a **generated inside**, minted once from the register's live axis and stored; it opens
only to an incorporated word, costs by its depth from the nearest authored graph (the one
entry formula), goes no deeper than `depth_cap` (3), and no more than `max_charted` (6) are
open at once (Cull one to chart another). Charting a place **holds a probe** on the
register of its parent that it hangs from, so a charted place and the graph above it keep
evolving while you are elsewhere; Gather pays a held probe's bank and leaves it held, and
Cull closes an inside, pays its bank and lets the probe go. A plot's column is its register, so the probes, fog, picks and
records right of a culled column move one left with their registers.

---

## 5. UI: surfaces, archetype frames, QERF

The whole interface is **one keyboard algebra**: `SELECTION × ACTION`. Authority:
`UI/Core/KEYBOARD_GRAMMAR.md`, `Core/GameState/ToolConfig.gd`,
`UI/Core/QuantumInstrumentInput.gd`, `UI/PlayerShell.gd`.

### 5.1 The cursor ring (SELECTION)
A four-layer cylinder; the active layer decides what a letter row selects.

| Layer | Ring | Keys | Selects |
|------:|------|------|---------|
| 0 | surface | `,` `.` | which page of the worn hat (the farm is one stop) |
| 1 | frame | ``4 5 6 7 8 9 0 ` `` | which archetype hat |
| 2 | parent ring | `T Y U I O P` | which icon of the graph above you (a charted one moves you there) |
| 3 | plot | `G H J K L ;` | which plot/qubit |

Direct plot keys pick the requested plot first. From a fresh start, `G`
focuses plot 0, a second `G` checks it, and `Shift+G` toggles its check
without moving focus. Leaving the ring clears the live cursor.
`QuantumInstrumentInput` keeps `last_selected_position`
for single-plot actions.

### 5.2 The archetype frames (the hats)
Hat row `4–0` and backquote selects a hat, from the personal to the abstract; `1/2/3` pick a sub-mode; `Q/E/R/F` are the verbs.
Re-pressing the active hat returns to the Captain (`0`). No hat = **Captain** (default, worn on the first frame).

| Key | Hat | Q / E / R / F | Notes |
|----:|-----|---------------|-------|
| 4 | **Icon** 📖 | Loops (inspect) / **Incorporate** / **Track** (Berry) | the progression tool |
| 5 | **Merchant** 🤝 | Export / Price (order book) / Import / Settle — channels, wet ground only | unlocks in Act 1 (`village_stirs`) |
| 6 | **Druid** V | rot− / **Hadamard** / rot+ / — | single-qubit unitary; `1/2/3` = X/Y/Z axis |
| 7 | **Operator** ⚙ | Break / Inspect / Build gate / — | entangling gates |
| 8 | **Spark** ⚡ | pole shift (Lindblad jolt) | unlocks in Act 5 (`edge_of_the_enclave`); fires only on open ground |
| 9 | **Ace** ○ | **Back** (free) / **Pause** / **Strike (measure, 👥; plot stays attended; Shift+R mass)** / **Play** (Fast-Fwd at the present, 🍞) | the vantage over time; works in every mode |
| 0 | **Captain** ✳ | Mode 1 (tending): **Gather** (🧺, never measures; Shift+Q mass, hold Shift+Q **Reap**) / **Up** (to the graph above) / **Chart** (the icon under the cursor opens the graph inside it: a story door once its beat opens it, 5📜; any other icon only once it is incorporated) / **Attend** (🍞; Shift+F mass). Mode 2 (shaping): **Cull** (the icon under the cursor and every place charted inside it, one liquidation, the Trim price) / **Up** / **Grow** (a new icon in the graph you stand in, the Add Icon price) / **Attend** | tends the field; biome lifecycle |
| `` ` `` | **The Demos** 👥 | — / — / — / — (no verbs) | the hat that reads the world |

**One chord rule for Q, E, R, F** (`ToolConfig.chord_of`, `chord_verb`, `has_hold`): the plain key runs the entry's `action`, Shift runs its `shift_action` (the batch over the marked plots), and Shift held past the pointer's hold-to-gather time (`PlotTile.LONG_PRESS_TIME`, half a second) runs its `shift_hold_action`. An entry with a hold verb the player has (`QuantumInstrumentInput.hold_verb_live`: the entry names one and `UIProgression.is_verb_active` says it is unlocked) fires its Shift verb on key release (a tap) and its hold verb once at the threshold; an entry without one, or whose hold verb is still locked (Reap before its tutorial step), fires on press and shows its tap verb. The threshold is counted in frame time: the hold fires from `_process`, on the `delta` accumulated while the key is down (the frame the key went down adds nothing), and only if the key is still down at that tick. A release that arrives before it fired is always the tap, so one slow frame between press and release cannot turn Mass Gather into Reap; the chip's pointer hold counts the same way. A hold also ends, firing nothing, when its Shift, hat or mode changes under it, when a menu or overlay opens (`PlayerShell.menu_owns_gameplay_keys`), or when a submenu opens. Gather's entry carries `shift_hold_action: reap`, so Q gathers one, Shift+Q gathers the marked batch, and holding Shift+Q reaps the season. On the pointer the same: hold a chip under Shift or Multi. Ctrl is not a chord key (browsers own the Ctrl-modified letters).

**Hats unlock with the story.** The unlock table is compiled from
`Core/Campaign/campaign.json` (`on_open.unlock.hats`) into
`campaign_runtime.json`; a new game starts with Captain, Ace, Icon and Druid and earns the
rest. Verbs unlock separately (`verb_unlocks`, by action id): Chart and Up are always live (a place's door is what its first Chart waits on: the beat that opens it), Cull waits on the first story door (`woodlot_door` or `spring_door`), Reap on tutorial step 5. A hat that is still locked on a fresh save is the campaign, not a bug.

### 5.3 The QERF cross (ACTION)
```
            F  (time+: play / advance / flatten)
            |
  Q --------●-------- R   (depth: screw out | screw in)
            |
            E  (time−: pause / inspect / snapshot)
```
- **Q** = gather / withdraw. **R** = invest / commit.
- **E** = pause + inspect. **F** = play + advance (also confirms armed destructive
  actions, and closes submenus). Only the Ace's E stops the clock; while the
  playhead is in the past it holds or plays the playhead.
Meaning is contextual: the active **hat** and **surface** decide what Q/E/R/F do.

Beside the chips the bottom strip reads one line of the glyph language: what the
worn hat cares about (`Core/UI/HatReadings.gd`, named per hat in ToolConfig as
`reading`). Captain, Ace, Druid and Spark read the focused register of the graph
you stand in; the Operator its marked registers, at most six; the Icon the words
you know; the Merchant the deals and channels you hold; The Demos the story beats
remembered. An unattended register is dark (`👥🍞?`), never a number. In the past a
register reads what the record held at the playhead, dark where it holds no row.

**Shift or MULTI** shows the full price at the current state of the field.
Five checked, measurable plots cost 5👥 to strike. If one of them is dark,
the same press costs 4👥. Gathering releases an empty bank for free. With
no marks or tapped plot, Mass Attend sweeps the current biome. A partial
batch reports how many plots ran and what the whole batch would have cost.

### 5.4 Surfaces and pages
All extend `UI/Core/Surface.gd` and emit one snapshot contract the action bar reads.
No page has a letter: `.` steps forward and `,` back through the worn hat's list,
with the farm on the walk, and the menu row and every panel carry the same arrows
(`UI/Core/MenuRegistry.gd`, `OverlayManager.step_page`). Arc, Deals and Guide are
on every hat; locked pages are skipped.

**Pages per hat** (after the shared Arc / Deals / Guide):

| Hat | Its own pages |
|-----|---------------|
| Icon | Self, atlas (Lexicon / Affinity / Alignment / Coverage / Hints) |
| Merchant | (leads with Deals) |
| Druid | Microscope, Subspace, Whole, Matrix |
| Operator | Manifold, Bridges |
| Spark | Bridges |
| Ace | Time |
| Captain | Network, Selector, Map atlas, Map graph, Neighborhood graph |
| Demos | Vectors, Eigenstate, Drift, Bits, Story, Live |

The **system menu** (Now / Save / New / Balance / Dev) is not a page: `Z` opens it
anywhere, `ESC` closes a page first and opens the system menu on the bare farm.

### 5.5 Input path (one decoder)
`PlayerShell._input` takes F for a toast that offers a page, forwards the cursor anchor to
`QuantumInstrumentInput`, and routes to an open overlay or the shell. Otherwise it
falls through to `QuantumInstrumentInput._unhandled_key_input`, the single decoder:
hat / sub-mode / biome / plot / subspace / QERF. A QERF press →
`ToolConfig.get_action(frame, key)` → `ChipResolverRegistry.resolve` (contextual
override, e.g. Icon-R "Add" vs "Incorporate") → `_run_action` →
`QuantumInstrument` → a handler. Destructive verbs arm a confirm and wait for `F`.

### 5.6 Renderer, the Witness, and the transparency instrument

- **The renderer is the 3D cognifold field**,
  `Core/Visualization/QuantumField3D.gd`, mounted by `scenes/GameRoot.gd`. There is
  no other renderer and no switch. Each
  assigned plot has a place on the 3D shell. Occupied plots draw orbs and empty
  plots draw labeled rings. Both tap through `handle_bubble_tap`.
  **The game starts at NULL** (`current_plot_idx = -1`, no selection circle);
  G H J K L ; or a tap brings the circle back, and `'` returns to NULL (clears
  checks and multi-select too; Shift+`'` is the bulk-check).
  **Taps are two-step:** the first tap focuses the plot. Further taps on that
  focus walk the pointer's `tap_cycle` (Attend, Strike, Attend...) on an occupied
  plot. On empty ground a second tap toggles the check, like a second key press.
  Holding the button for half a second, or a right click, fires the hat's `hold`
  verb (Gather); middle click is the Pause verb. Both lists live in
  `ToolConfig.POINTER_GRAMMAR` and are the same on every hat: the tap dispatches each verb by its action id, so the pointer loop needs no hat switch. Shift-tap or
  MULTI can toggle a check in one tap. Moving focus by key or switching biomes
  disarms the second tap.
  Authority: `UI/Core/QuantumInstrumentInput.gd`, `_tap_armed_pos`.
- **The waterfall.** `Core/Visualization/FieldWaterfall.gd` draws the graph you
  stand in with its past extruded along one fixed axis (the camera's home view
  direction). Each register, known by its pair of poles, is a vine through its
  recorded layout positions: half-width from its north population, brightness from
  its purity, a diamond where it was struck (coloured by the pole), and a thin dark
  strand wherever it was unattended or unrecorded (before its first attendance,
  between, after its last; a register never recorded is one dark line at its orb).
  Depth per second follows FieldHistory's thinning tiers, so the whole session
  fits. Thinning never drops the edges of an attended stretch or the frame a
  strike was read from, so dark stays dark and a short visit keeps its vine; only
  the per-graph cap drops frames outright, oldest first. Entering a graph draws
  its newest stretch at once and the older blocks one a frame. Orbit turns the
  graph, never the axis. In the past the view travels down
  the vines to the playhead; live, the vines end on the orbs. The Ace's time page
  lists the story and strike marks over the field, see-through, so the vines show
  behind the list; a story mark at a moment the graph on screen was not recorded
  is a dark row (`?`).
- **The Witness organ** (`Core/Witness/WitnessOrgan.gd`, autoload) is an
  advisory belief field: one small density-matrix cluster per discovered biome
  plus a self cluster, relaxing toward uncertainty and moved only by weak
  observations of player-visible events. Advisory *by law* — nothing gates,
  vetoes, or prices off it; it exists to be projected (today mostly to the rig
  and LLM lanes). Topology and rates live in `witness_spec.json`.
- **The cognifold transparency instrument** — SpaceWheat's renderer doubling as
  a reasoning-transparency lens. `scenes/CognifoldTraceView.tscn` runs
  `Core/Visualization/CognifoldForecastField.gd` (a `QuantumField3D` subclass)
  over an umwelt trace or a live daemon (`SW_COGNIFOLD_URL` /
  `SW_COGNIFOLD_TRACE`); extra channels (gauge, Berry-phase odometer, surprise
  flare) light up only when the trace exposes them, so the shipped game is
  unaffected. The channel legend — every visual channel, its data source, and
  its honesty caveat — is `docs/design/COGNIFOLD_CHANNELS.md`.

---

## 6. The core loop (minute to minute)

**The immediate verb triad (Attend and Gather on the Captain, Strike on the Ace, on a plot) is an attention loop.** A plot is
either *attended* (a probe is bound to it) or *unattended*; unattended is the resting
state and reads dark (`?`). The bank (what strikes have collected) is separate from
attention, and there is no third state.
1. **F = Attend** (Captain) — point a terminal at a qubit; a bubble
   appears showing its icon-pair. Attending an attended plot is a free no-op. On the Ace, F plays; at the present, running, it fast-forwards.
2. **R = Measure (Strike)** (Ace) — Born-sample the qubit; it collapses to one emoji;
   the probability bar shows how rare that outcome was. Closed mode projects
   (purity stays 1). The yield is **banked on the plot** and the plot **stays
   attended**: strike again to bank another, or gather.
3. **Q = Gather (`pop`)** (Captain) — pay the bank out; reward is the surprisal
   `−kT·log p`, scaled by the vocabulary tier described below.
   Gather **never touches ρ**: no
   measurement, no projection. Gather on an attended plot with a bank pays
   the bank for 1🧺 and **releases the probe**; with an empty bank it releases the
   probe and charges nothing. Gather never leaves a probe it releases bound, so the plot
   returns to fog; a probe the chart holds (below) is paid and stays bound, and Gather
   on a held plot with an empty bank does nothing. Reap (Captain, hold Shift+Q) pays every bank, runs its rite, then releases every probe the player attended that the chart does not hold. The keyboard loop crosses hats twice (attend on the Captain, strike on the Ace, gather on the Captain); the pointer loop crosses none.

**A charted icon stays attended.** Charting a place (Captain R) makes the chart hold a probe on the
register of the parent graph that the icon hangs from (`Terminal.held_by_chart`, `Farm.hold_chart_probe`;
derived on every chart and load, never saved). Gather and Reap pay a held probe's bank and leave it on,
and a graph attended only by held probes is not in Reap's season. A held plot wears the glyph 📌 (the glyph language's verb commit) under its ball. Only closing the place (Cull) lets a
held probe go, and it pays the bank out first.

**Nothing attended = dormant** (a fresh boot, before anything is charted: a charted world is never
dormant unless paused). When no plot anywhere is attended, the batcher stops stepping
ρ (`BiomeEvolutionBatcher.is_attention_dormant`), so the world parks exactly
where you left it (and stays parked across save/load). Music follows one
signal only, `BiomeEvolutionBatcher.evolution_running(bool)`: it plays while ρ
is actually evolving and stops whenever anything halts it (pause, E peek,
dormant, menus).

**Your vocabulary pays in tiers.** `ProbeActions.vocabulary_tier` is the one
rule: the glow, the faint highlight and every payout read it, in every biome.
Your vocabulary is the home biome's (the Demos) own axes plus
`farm.incorporated_icons`; taught faction words (`known_icons`) stay out until
incorporated. A plot whose full axis is known glows (`bubble.known_word`) and
pays **×4** (×2 for sharing its emojis, ×2 on top for the icon). A plot with one
vocabulary emoji on a pole but an unknown axis gets a faint highlight
(`bubble.shared_emoji`) and pays **×2**. Anything else pays ×1. The strike's
floating receipt names the tier ("+N  ×4 known word" / "+N  ×2 shared emoji").
No r-dependence: `signature_r_bonus` and `signature_reward_exponent` are unused.

Verbs live in `Core/Actions/ProbeActions.gd`; rewards route through
`Core/Markets/EnergyPricing.gd`.

**Feedback is cosmetic and one file tunes it.** Gather is the payoff: the orb
squashes and stretches, the Pop-Harvest badge pops, sparks burst, "+N" flies
to the resource bar, and the sound stacks (thump, a sparkle faded in by
surprisal, a bell on rare payouts). The whole stack climbs a pentatonic step
per Gather inside the combo window. Planting and a fresh ripening only get a
quiet ring and a soft cue. Ripe plots breathe until incorporated. Size is the
payout itself (`FeedbackTuning.harvest_size`), so rarer harvests land bigger.
Every knob, and the player's persisted *Feedback* intensity and *Reduced
motion* (Esc → Balance), live in `Core/Audio/FeedbackTuning.gd`.
`SFXRegistry` and `UI/Widgets/FloatingRewardLayer.gd` read it. Neither one
touches ρ or the economy.

**The progression verb (Icon hat):** the only way your *signature* grows.
- **F = Track** a qubit: under the live `H` it accumulates Berry phase (solid
  angle) until it **ripens** (phase → 2π). Berry phase is the game's XP;
  `Core/Documentation/glossary/berry.md`.
- **R = Incorporate** a ripe qubit: adds its icon to your signature via
  `farm.discover_icon(north, south)` — *not* a biome injection. Signature grows →
  `signature_growth` predicate rises → story flags fire. (On an *empty* plot, Icon-R
  instead injects a new icon into the biome — that is how you compose a biome.)

**Time:** one session clock counts every simulated second the world has run; it
never wraps and is saved (`Farm.session_clock_s`). The renderer records what the
attended registers of the drawn graph read (`FieldHistory`, memory only, never
saved), and the Ace's Back and Play, or the bar along the top, move a playhead over
that record. A register nobody attended at that time, or in a graph not being drawn, is dark there. The
field shows the record as the waterfall (§5.6). The past is
read-only: the world holds (`Farm.world_held`), live pages are veiled, and every
verb but the transport refuses (`Farm.refusal_in_past`). Each story flag leaves one
full save on a shelf outside the autosave ring, listed on the Save page and marked
on the bar; the first 🍼 the player learns leaves one there too. A save the game
makes on its own goes to the ring or the shelf, never to a slot the player saves to.
The system menu's save-and-resume and save-and-quit buttons write the run's own slot (the one it
loaded or saved), else the first empty one; with neither, they write nothing and open the Save page.

**Seasons:** `Reap` fast-forwards biome evolution (coherences build, populations
shift) and mass-measures for a seasonal payout. Story counters advance on real
harvests, not on Reap.

**Trade:** the **QuestBoard/Market** offers contracts priced off a biome's live
marginals; a biome must have a live `QuantumComputer` (and a neighborhood anchor
faction) to make offers. **Resources come from the market; icons come from
incorporation** — do not confuse the two economies.
- **Prices are live.** `MarketLattice.quote()` is the one price function:
  (−kT·log p_live + kT·|log p_live − log p_prior|) × the issuer's standing factor.
  The board's 1 s heartbeat requotes every open offer, so asks move with ρ while
  the board is open.
- **Lock** (F on Market) freezes an offer's quote without accepting it. It is
  free, 3 at once, and lasts 60 s of play (`Farm._physics_process` runs the clock,
  so pausing stops it). Locks survive a re-deal and a save (GameState v8
  `market_state`). **Accept** (R) takes the quote on the row; delivery settles
  on the contract's own biome, collapsing it per that biome's regime.
- **Channels** (the Merchant hat, 6) are contracts in the same lattice: they
  settle by *flow* instead of one delivery. The biome's native faction issues
  them, and the stake is `MarketLattice.channel_quote()`: quote() on the
  driven pole, plus the 📜/🧺 fee. The physical counterparty is still the Bath.
  Held channels show on Commitments with their flow, and Q there (or Merchant
  F) closes one, free and standing-neutral. On open ground the Market tab
  offers them, live and lockable; Merchant E shows the same quote.
- **Trades** (the campaign's supply `trades`) are table-priced, never requote,
  can't be locked, and stand on the board only while you're short.
- **No dead-end wallet.** Attend (🍞), Strike (👥) and Gather (🧺) each spend a
  staple that a Village trade buys back (🧺 with 👥, 👥 and 🍞 with 🌾). When
  no chain of those trades can pay a verb's fee (0🧺 · 3👥 · 0🌾), the wallet
  is *stranded* and the fee is waived until a trade could pay it again
  (`Core/GameMechanics/StapleRescue.gd`, applied in `FarmEconomy.get_action_cost`).
  The Guide checks every step against the wallet (`Guide._afford`): while a fee
  is short, the banner walks to its trade from the lap's first key, and stays
  until the wallet can pay. Visiting the Market without buying changes nothing.
- "Standing" means reputation only: channel, trade and offer are the three
  kinds of contract.

**Ambient life:** six faction *socialites* speak by **measuring** a biome they are
native to and emitting the outcome emojis. Cadence and biome-choice are now driven
by the biome's measurement-distribution entropy ("liveliness") — a settled biome
is quiet, a biome in rich superposition babbles. `Core/Story/SocialiteCluster.gd`,
`Core/Story/BiomeMeasurementSampler.gd`.

**The loop closes:** measure/harvest → track/ripen → incorporate → signature grows
→ story beats fire → new quests + standings → compose biomes (plant atoms) →
biome Hamiltonians change → spectral observables move → the ending condition
becomes reachable.

---

## 7. The campaign, and the fun thesis

### 7.1 Story-as-physics, mechanically
`QuestManager` evaluates every unfired flag each physics frame. Each predicate is a
**soft gate** `0.5·(1 + tanh((x − center)/width))`; a flag's predicates combine via
`smooth_and` (geometric mean) and fire at score ≥ **0.85**. The progress you see in
the Arc tab *is* that score, rising continuously — there is no boolean "ding."
Predicate families (`QuestManager.gd`):
- **Actions:** `berry_consumed_count_gte`, `berry_total_phase_gte`,
  `signature_size_gte`, `signature_growth_gte`.
- **Composition/ecology:** `atom_in_biome`, `atom_count_gte`, `atom_diversity_gte`,
  `home_biome_has_emoji` (a planted icon with that pole in one of the player
  faction's `governs` biomes; the demo's 🍼 win rides it).
- **Quantum observables (composition-intrinsic):** `biome_spectral_gap_gte/_lte`
  (the `H`'s own gap `E₁−E₀` — wide = one rigid attractor, small = many competing
  modes), `biome_energy_variance_gte/_lte` (Var(H), state restlessness).
- **Reputation:** `standing_gte` (6 channels: trust/debt/attention/access/
  legitimacy/entanglement).

### 7.2 The arc (The Demos playthrough)

[CAMPAIGN.md](CAMPAIGN.md) lists the current acts, chapters and beats from
`Core/Campaign/campaign.json`. Act 0 (*The Loop*) starts with exploring (Chart the Forest from home), then teaches
the farm verbs, superposition, entanglement, contracts in the Village and the reap.
Its lessons are charges in the arcs of the places they happen; story charges sign and
pay themselves, while deals and the village paths stay a choice. Act 1 (*The Village*) teaches Berry tracking and incorporation in
*First Breath* (`first_breath`). The next beat, `spiral_breaks`, asks for a
strike on a glowing word and a second incorporation. The vocabulary payout is
**×4** for a known word and **×2** for a shared emoji, as described in §6.
Act 3 (*What the Land Remembers*) builds on the berry practice in *The Forest
Listens*.

### 7.3 What the design claims is elegant
- One keyboard algebra spans ~40 verbs; muscle memory transfers across tools.
- One physics law (`E = −kT·log p`) prices all scarcity.
- One narrative mechanism (soft gates over observables) drives every beat.
- The ending is **agency through composition**: the win condition is a conserved
  property of the Hamiltonian *you* authored, not a flag a designer set.
- Faction chatter is not flavor text — it is literally a measurement of the state.

---

## 8. Open questions for a fresh reviewer (elegance & fun)

The game is **mechanically sound but narratively quiet**. A reviewer who plays with
the Arc tab open, reads biome detail, and tries to win the ending *deliberately*
will see "story is the physics." A reviewer who just clicks will find Acts 1–3
engaging and Acts 4–5 grindy. The most valuable fresh perspective would probe:

**Fun / legibility** *(status refreshed after the 2026-08-04 fable push — see
`docs/history/2026-08-04_CAMPAIGN_STATE.md`'s addendum for the change list)*
1. **Does the loop scale?** R/E/Q is crisp with 1–2 biomes; by Act 5 there are ~6
   and it turns repetitive. *Partially addressed:* the per-biome `−`/`=` clock
   dial is now taught at first berry-track, and tracked plots show a ripening
   ETA — waiting is legible. Deliberately NOT auto-paced (an untested heuristic
   would be silent hindrance). Still open: whether a macro affordance is wanted.
2. **Is composition felt?** *(The premise here was wrong — planting was never a
   DELIVER side-effect; it has always been the deliberate Icon-hat (4) R verb.
   DELIVER quests teach icons; a learned icon is then planted separately.)*
   *Addressed:* the picker now shows the slot budget ("Village: 4/6 axes"),
   "+N new atoms" per candidate, and the what-if gap ("0.61→0.54 ▼"); the
   Act-5 fork is a persistent "choose one door" quest (`five_doors`).
3. **Is the spectral gap a black box?** *Addressed (owner ruling: full what-if):*
   gap glosses show live now→target, the B microscope carries a campaign-target
   marker row + bar tick, and the icon picker / trim confirm preview the gap a
   composition WOULD produce (`SpectralPreview`, proven bit-identical to live).
4. **Are the soft gates too invisible?** *Largely addressed:* the Arc tab shows
   per-flag `x/0.85` score bars + per-predicate breakdowns with real fire
   points; glosses carry live have/target values (berries, atoms, standing, gap).
5. **Is the chatter readable or noise?** Still open. It carries real state but
   scrolls by (no history surface). *Partially addressed:* chatter now speaks
   the glyph language (`docs/GLYPH_LANGUAGE.md`). Factions speak their own scope,
   and dark `🐇🦌?` registers hint at icons you lack. It lives in the Story room
   (by standing), B (factions connected to the biome) and N (biomes, and
   between biomes), never on the farm.

**Elegance / architecture**
6. **Standing feeds `PriceModel`.** The six channels are not cosmetic: they
   move prices. They are not a closed-campaign win condition. Say that, don't
   say "inert."
7. **The story graph is dormant** — socialites walk it but its density rarely feeds
   back into gameplay. Cut it, or activate it (couple standing ↔ topic density)?
8. **Closed-state degeneracies** — several natural observables (von-Neumann entropy,
   purity, and therefore market `kT`) are constant for a pure state. The campaign
   already retired degenerate predicates in favor of spectral gap / Var(H); is any
   residual degeneracy (e.g. constant market temperature) worth addressing?
9. **One evolution path.** The GDScript integrator was deleted. Native
   `MultiBiomeLookaheadEngine` is the only evolver; BootManager refuses to boot
   without it. `physics_signature` is the drift check between live H/L and the
   C++ copy, not a dual-kernel proof.
10. **The open system** (Lindblad, drain, the Spark hat on open ground) is a
    large conditional surface that only the in-development post-game exercises,
    so it is less tested than the closed core.

*(Raw material for these: the four internal comprehension maps this codex was
built from; the loop/UI/physics agents' honest reads are distilled here.)*

---

## 9. Repo map, build & run

**Authority data (source of truth for physics/story):**
- `Core/Factions/data/icons.json` — H (icon axes) · `axes.json` — 12-axis space
- `Core/Biomes/data/biomes.json` — biome scaffolds + L (dormant)
- `Core/Factions/data/factions.json` — faction signatures/clouds/standing
- `Core/Quests/data/story_flags.json` — the campaign · `tutorial_arc.json` — Act 0
- `Core/GameMechanics/BalanceConfig.gd` — physics switches + tuning knobs

**Code shape:** `Core/` (166 files, ~55k LOC) = engine/logic; `UI/` (52 files,
~26k LOC) = thin key-in / projection-out surfaces; `native/` = C++ derived
predictor; `scenes/Main.tscn` = entry scene.

**Run / build / test:**
- Play (Linux headed): `./scripts/launch_game.sh`  ·  editor: `./scripts/editor_launch.sh`
- Headless rig (LLM/automation lane): `🍄/🎛️/🟢.sh`; harness docs in `🍄/README.txt`
- Python tests: `python3 -m pytest tests/ -q` (rig-driven + source-contract)
- GDScript smoke tests: `godot --headless --path . --script tests/<name>_smoke.gd`
- Boot-error gate: `godot --headless --audio-driver Dummy --path . --quit 2>&1 |
  grep -cE "SCRIPT ERROR|Parse Error|ERROR: Failed to"` must print `0`
- Build/deploy: `docs/release/DESKTOP_RELEASE_WORKFLOW.md`, `BUILDING.md`

---

## 10. Canonical docs (what to read next, by concern)

The following are the surviving canonical references (this codex supersedes the
sprawl that was pruned alongside it — see the same commit).

- **Controls:** `UI/Core/KEYBOARD_GRAMMAR.md`, `UI/Core/SURFACE_MANIFEST.md`
- **Archetypes:** `docs/design/ARCHETYPE_FRAMES.md`, `docs/design/CHARACTER_ARCHETYPES.md`
- **Physics:** `docs/CLOSED_SYSTEM.md`, `docs/FOR_PHYSICISTS.md`
- **Campaign status snapshot:** `docs/history/2026-08-04_CAMPAIGN_STATE.md` — act-by-act
  flag map, biome ship-status, known-issues ledger, test-coverage verdict
  (a fable-push briefing; re-verify before trusting if stale).
- **Narrative content:** `docs/biomemissions/` (biome arcs — post-game, open-system scope;
  see each file's banner), `docs/design/QUEST_SYSTEM_PLAN.md`
  (The December-2025 `reference/` and `architecture/` docs were archived
  2026-07-11 — see `docs/history/2026-07-11_DOC_ROT.md`; they predate the
  closed-system migration and the hat/QERF grammar.)
- **Vocabulary:** `Core/Documentation/glossary/`
- **Player-facing:** `docs/HOW_TO_PLAY.md`
- **Build/ops:** `BUILDING.md`, `docs/design/EXPORT_HEALTH.md`,
  `docs/release/DESKTOP_RELEASE_WORKFLOW.md`, `docs/performance/`
- **Agent onboarding:** `docs/agents/BIOME_AGENTS.md`, `🍄/README.txt`
