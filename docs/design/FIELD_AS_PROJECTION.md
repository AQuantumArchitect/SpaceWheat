# The field as a projection of one reading

> **Status: planned work, not shipped behaviour.** Dated 2026-12-10.
> Nothing here is built. The `GlyphReading` record is built in a separate PR.
> Where a claim could not be checked in the code it says "not verified".
> No frame cost was measured for this note.
>
> Update 2026-12-11: step D (section 4, the cage) is built as 3D line meshes, not 2D strokes: the rings
> are fixed to the bubble and foreshorten, the dial stays a camera stroke. The equator torus, axis line,
> phase light, ripeness torus and selection light are gone; ripeness is `ask`, the cage's brightness.
> The table in section 1 is now `Core/Story/ProjectionTable.gd`.

## The brief

The owner's words, kept as given:

- "1 to 1 information from a source through projection. Not a videogame per se."
- "wrap the qubits with 3 rings made just like the tracker circle ... replacing the 3-ring cages with a 1 ring dial that faces the user ... the bars and dial of the active should glow ... also hold for multi select toggle on or while the shift key is down."
- "imagine the force graphs themselves as the information source that express what is dominant in the biome ... empty plots need to remain selectable (and maybe visually off to the side, like bowling balls on a shelf)."
- "the same style bubble/buttons across the top of the screen for the plot selection ... put all the emoji information into the buttons and let the visualizer be arbitrarily expressive ... all the biomes rendered at once in nested force clusters."

Also asked for:

- The game starts with nothing selected ("NULL"). The `'` key returns there and still clears multi select. G or a tap brings the selection circle back.
- Mouse: repeated clicks under the Ace hat alternate Attend and Strike. Gather is long-press or right-click. Middle click pauses time. The wheel may later scrub time.

Files named below are relative to the repo root. Line numbers are from `origin/main` at 06f907d6 and will drift.

## 1. The rule

One `GlyphReading` record per register. One mark reads one field. One field has one mark per surface.

| Field | Meaning | Source |
|---|---|---|
| lit / dark | the words the register shows, or `?` | [GLYPH_LANGUAGE.md](../GLYPH_LANGUAGE.md) |
| pole | which pole leads | p0, p1 |
| p | probability of the north pole | `QuantumVizCache.get_snapshot` |
| r, theta, phi | Bloch length and angles | same snapshot |
| ask | `h(p)`, binary entropy in bits | `GlyphLanguage.ask_probability` |
| news | `1 - e^(-D)`, D in nats | `GlyphLanguage.mention_probability` |
| ties | mutual information with each other register, in bits | `QuantumVizCache.get_mutual_information` |
| target~ | the attractor forecast, marked `x~` | `BiomeBase.get_attractor_state` |
| kind | which sort of register | the record builder |

A surface that shows a field shows it through the one mark for that field. Two marks for one field is a bug. One mark for two fields is a bug.

### Today's marks in the 3D field

All in `Core/Visualization/QuantumField3D.gd`.

| Mark | Meaning | Data | Drawn by | Fate |
|---|---|---|---|---|
| Fog ball (alpha .12) | the register exists | none | `_spawn` mesh | kept. Owner ruling 2026-08-11: it always draws (#513) |
| Known-word halo | the register shows a known word | known flag | `_apply_known_glow` | kept |
| Equator torus | phase circle | phi | `_spawn` eq | folded into cage (ring 1) |
| Axis line | measurement axis | pole pair | `_spawn` axisline | folded into cage (bars) |
| Pole sprites | the two pole emoji | lit words | `_pole_sprite` | moves to chip |
| State dot | live Bloch point | r, theta, phi | `_spawn` dot, `_update_bloch_lights` | kept |
| Gold ripeness ring | worth popping | `ripeness(p0,p1)` = ask | `_spawn` ring | folded into cage (brightness) |
| Slot label | which key picks it | plot index | `_spawn_slot_label` | moves to chip |
| Bank badge | banked pops, "x N" | bank count | `_update_bank_badge` | moves to chip |
| Attention | a bound probe (struck or not) | attention | `_update_attention_visual` | kept; one state, a struck plot does not dim |
| Selection circle | the focus | focused plot | `_paint_camera_reticle` | kept, becomes the focused dial |
| Check circle (cyan) | multi-select member | checked plots | same | kept, becomes the checked dial |
| Empty-plot ring | plot without a register | none | same | retired, replaced by the shelf (section 5) |
| MI lines | tie strength | MI | `_recompute_mi_segs` | retired as lines. Ties become layout distance (section 5) |
| Metro lines | Hamiltonian wiring | icons.json couplings | metro draw | kept as a separate channel (see section 5) |
| Vectors and trails | state history | Bloch | `_vectors`, trail | kept |
| Lindblad arrows | pump and drain | plot flags | `_spawn_lindblad_glyph` | kept |
| Rail portals | other biomes | biome list | `_rebuild_portals` | retired in section 6 |
Not verified: the exact draw function for the metro lines and the trail.

A test pins the table: `tests/test_projection_table.py` (new). It reads this table's names and fails when a mark in the field source has no row, or a row has no mark.

## 2. NULL and selection

### Today

- The instrument starts with `current_plot_idx = 0` (`Core/Instrumentation/QuantumInstrument.gd:49`). So the ring shows at boot.
- `FarmView.gd` calls `set_focused_plot` on connect with `get_current_selection()` when the index is 0 or more.
- `'` calls `_toggle_bulk_check_active_biome()` in `UI/Core/QuantumInstrumentInput.gd`. It checks all registers of the biome, or clears all checks if any exist. It does not touch multi mode.
- `ToolConfig.FRAME_NULL` exists and `select_frame("")` is allowed. A code comment calls hat NULL a dead state, because re-pressing a hat falls back to Ace. Whether anything consumes hat NULL today: not verified.

### Target

- Boot with `current_plot_idx = -1`, `last_selected_position` invalid, no checks.
- `'` returns to NULL and also clears multi select.
- G, H, J, K, L, `;` or a tap on a plot brings the circle back.
- Bulk-check moves to Shift+`'`. The key arrives as `'` with `is_shift_pressed()`, so no new keycode is needed. Whether Shift+`'` works on every keyboard layout: not verified.
- The hat stays Ace. A hat NULL is open question 2.

Conflict: `InputBindingRegistry.PLOT_ROW_KEYCODES` lists `'` (`KEY_APOSTROPHE`) as a 7th plot key, while `_handle_plot_row_input` only reaches six plots and its comment calls the 7th key bulk-select, not a plot. The brief makes `'` the return-to-NULL key. Resolution: `'` is NULL and Shift+`'` is bulk-check. `KEY_APOSTROPHE` leaves the plot-row list. The 7th plot has no key until the owner names one (open question 3).

### Every reader of a focus, and what it does at -1

| Reader | Today at -1 | Target |
|---|---|---|
| `_get_grid_position()` | clamps to 0 | return invalid; callers must cope |
| `_get_selected_positions()` | falls back to `last_selected_position` | fall back only to checks; NULL resets `last_selected_position` |
| `_sticky_qubit_id` (~896) | same fallback | same |
| ~999 | returns `{}` | unchanged |
| `_descend_into_focused_register` (~1180) | refuses with a toast | unchanged |
| `_apply_biome_switch` (~1418) | slot below 0 becomes 0, focuses it | stay at NULL when entering from NULL |
| `step_active_plot` (1551) | -1 becomes 0 | first step from NULL lands on plot 0 (deliberate) |
| `enter_plot_ring()` | selects plot 0 | unchanged; entering the ring is a choice |
| `_run_shift_batch` (~2555) | uses checks, else focus | uses checks, else all of the biome as today. Not verified in detail |
| `get_current_selection` (3361) | returns the idx | unchanged |
| `can_execute_action` (3372) | false at -1 | unchanged |
| `QuantumInstrument.gd` 719, 967, 1063 | 967 errors "Incorporate needs a focused plot" | unchanged |
| `Core/Campaign/Guide.gd` `_live_col` (796-814) | needs a valid `last_selected_position` | guide must not point at a column at NULL |
| `UI/Overlays/BiomeInspectorOverlay.gd` 135-150 | falls back to `last_plot_idx`, then the first plot | decide if NULL resets `last_plot_idx`. Not verified |
| `UI/Core/UIProgression.gd` 1553, 1611, 1917, 1994 | reads focus | not verified; read each before the change |

`leave_plot_ring()` clears the instrument focus but does not emit `selection_changed`. NULL needs one emission so `FarmView` drops the circle.

### Tests

| Test | Change |
|---|---|
| `tests/test_title_boot_path.py` ~136 | Its comment on `'` is stale. Marks by Shift+key need no focus, so the path still works. Re-read the later steps that press a plot key before F. |
| `tests/test_two_step_tap.py` | Source pins on `_tap_armed_pos`, `already_selected`, and the select branch before `match verb:`. Keep these shapes or rewrite the pins in the same PR. |
| `tests/test_verb_grammar.py` | Splits the source between `func set_multi_select_mode` and `func _toggle_bulk_check_active_biome`. Do not rename or move that function. |
| `tests/test_empty_plot_slots.py` | See section 5. |
| Rig drivers using `'` | `🍄/🧪/play_the_game.py:89` ("bulk-select all plots") changes to Shift+`'`. `perturbed_walk.py:62` and `tutorial_stranger_probe.py:167` clear marks and stay. `mint_checkpoint.py`: not verified. |

## 3. Mouse grammar as data

Today a tap is hat-independent. The first tap on a plot focuses and arms it, the next runs `predict_tap_verb` (attend, measure or pop). Right click called `handle_bubble_gather` (now `handle_bubble_hold`, firing the hat's `hold` verb; see `ToolConfig.POINTER_GRAMMAR`). Middle click is handled nowhere. `PlotTile.long_pressed` is emitted and nothing connects to it.

### What already exists on this

Two design docs came first. Neither is shipped code.

| Doc | Proposes | Shipped? |
|---|---|---|
| [HAT_POINTER_GESTURES.md](HAT_POINTER_GESTURES.md) (design for #197, owner picks bindings) | A data table `{frame: {tap, drag}}` next to `ToolConfig`; missing rows inherit Ace; `node_dragged(grid_pos, delta)` for a one-orb drag; Druid drag quantised into golden-angle spin steps priced per step or per drag; one drag-vs-orbit-vs-chain rule | No. A grep of the code finds no `node_dragged` and no gesture table. `handle_bubble_tap` still uses only the Ace loop. Camera orbit, `chain_swiped` and right-click Gather do exist |
| [MOUSE_PARITY_AUDIT.md](MOUSE_PARITY_AUDIT.md) (1452 lines, mostly a wave-by-wave history) | Nothing about gestures. It records why taps ignore the hat: the 2026-08-05 mouse-only campaign needed one verb loop. It also pins key/click twins (`test_key_click_refusal_parity.py`) | Its checks are live. It says nothing on middle click, wheel or long press |

Where this note agrees with them:

- Gestures are data next to `ToolConfig`, not branches. Missing rows inherit Ace. An explicit empty binding turns a gesture off.
- Biome switch, first-tap selection and Shift/multi checking run before verb dispatch.
- Every gesture goes through `_run_action` and `ActionValidator`.
- The pinch guard comes first in `_gui_input`.

Where this note differs or supersedes:

- Ace tap. The doc keeps today's state-driven loop. The owner's 9 Dec words win: repeated taps alternate Attend and Strike, and Gather is long-press or right-click. So Ace's `tap` becomes a cycle, not the predictor.
- A third axis, `hold` (long press, same verb as right click). The doc has no such axis. Only Ace gets an entry, from the owner. The other hats get none until the owner names one. Per-hat `hold` entries for them would have no owner words or doc behind them.
- Middle click (pause) and the wheel (zoom now, time scrub later) are new. The docs are silent.
- Every other hat keeps the doc's tap and drag entries, because the owner's words do not touch them. The doc's own caveat stands: the owner chooses, and a non-Ace row does not ship until adopted.

Put the grammar in `ToolConfig` as three fields per hat:

- `tap_cycle`: the verbs repeated taps walk through. A one-entry cycle repeats that verb.
- `drag`: the verb of a one-orb drag (the doc's field; reported as `node_dragged`).
- `hold`: the verb of a long press or right click.

| Hat | tap_cycle | drag | hold | Source |
|---|---|---|---|---|
| Ace | attend, measure (Strike) | none | pop (Gather) | owner, 9 Dec |
| Druid | hadamard (Superpose) | left = rotate_down, right = rotate_up (priced per step first) | none | doc; owner 3 Dec |
| Operator | inspect | orb to orb builds a gate; drag off to a visible target breaks one | none | doc |
| Spark | north-pole push (south push on secondary click is an option) | push toward the shown pole | none | doc |
| Icon | track (`toggle_berry_track`) or loops | plot to icon list opens Add Icon | none | doc |
| Merchant | price (`read_price`) | drag out = Export, in = Import | none | doc |
| Captain | none | none | none | doc |

Ace's `hold` and right click are one verb, with the Ace eligibility check kept.

First PR: only the Ace row and the table plumbing. Other hats keep inheriting Ace until the owner adopts their rows, which matches the doc.

Other mouse rules:

- Middle click calls `PlayerShell._route_action_key("E")`, the existing pause peek.
- Wheel keeps zoom. Shift+wheel is reserved for time scrub and waits on the timeline store (#198).
- The hold timer lives in `_gui_input` in `QuantumField3D.gd`. Keep the pinch guard first.
- Add `can_gather(grid_pos)`. It must reuse `terminal.can_pop()` / `_can_execute_pop`, since a tap cycle no longer reaches pop.

Tests affected:

| Test | Pin | Change |
|---|---|---|
| `tests/test_right_click_gather.py` | (done in the NULL/mouse-grammar PR) now pins `handle_bubble_hold`: `can_gather` before `_focus_plot`, the hold verb read from `ToolConfig.get_hold_verb()` | none |
| `tests/test_pinch_zoom.py` | `_pinch_blocking` precedes `_try_pick` in `_gui_input`; the function ends at the first double blank line | new code goes inside, no double blank line |
| `tests/test_harvest_balloons.py` | gather semantics | must still pass. Current pass status: not verified |
| `tests/test_two_step_tap.py` | as above | as above |

Whether `ActionValidator` allows attend on a struck plot with an unpopped bank: not verified. The Captain's Attend verb attends again after a strike (the Ace strikes, the Captain attends), so the cycle should work. Read the validator before the work order.

## 4. The cage

Each lit qubit gets three great-circle rings (one per axis), bars, and a brightness. Replace the 3-ring cages with one dial facing the user.

| Part | Draws | Data |
|---|---|---|
| Ring set | three great circles, thin, like the reticle stroke | pole axes |
| Bars | measurement axis and the p split | pole, p |
| Brightness | opacity of rings and bars | ask (bits) |
| Focused dial | one ring facing the camera, gold | focus |
| Checked dial | same ring, cyan (`CHECK_CYAN`) | checks |
| Glow | the active dial and bars brighten | `is_multi_live` |

Glow while multi is live: `UIContextController` is the one call site of `VerbGrammar.is_multi_live` (`test_verb_grammar.py` pins the count at 1). Push the state to the field from there. Do not add a second call.

### 2D strokes or 3D meshes

Use 2D camera-space strokes, as `_paint_camera_reticle` and `_stroke_camera_circle` already do. Reasons: no depth fight with the ball, constant screen width, same code as the reticle. Structural counts, not measured:

| Case | Rings | `draw_arc` calls (dark under + colour, 2 per ring) | 3D alternative |
|---|---|---|---|
| 7 bubbles | 21 | 42 | 21 `MeshInstance3D` |
| 6 biomes x 7 | 126 | 252 | 126 `MeshInstance3D`, or one MultiMesh |

Cost of either: not measured. Section 6 has the plan.

Node keys to add to the bubble dict: `cage` (data for the ring strokes), `dial` (focused/checked state). Add them to `_clear_bubbles`'s key list and `_reposition_bubble_visuals` as needed. Keep `eq`, `axisline` and `ring` reveal-gated: `tests/test_unattended_fog_orbs.py` pins that those six keys are hidden when unattended and that the ball is not.

## 5. The field as a force graph

The layout is the information. Today `_layout_pos` is a Fibonacci sphere (`SHELL = 2.35`) and `_apply_force_dynamics` only nudges orbs from it, up to `DRIFT_MAX = R*1.6`. Make the graph the source of position.

Equations, per frame, in 3D, scaled by dt (the retired `QuantumForceGraph` used a per-frame drag; do not copy that):

| Force | Form | Constant, starting value |
|---|---|---|
| Spring to cluster centre | `-k_c * (x - c)` | `k_c = 2.7` (old graph) |
| Repulsion | `k_r / d^2`, capped | `k_r = spread^2 * 4`, cap 170, `spread = 68` in old pixels; re-derive for `R = 0.34` |
| Tie attraction | rest length falls as MI (bits) rises; strength grows with MI | `k_mi = 3.2` (old graph) |
| Drag | `v *= exp(-DRAG * dt)` | tune; old was 0.92 per frame |
| Smoothing | `pos = lerp(pos, target, 1 - exp(-DRIFT_SMOOTH * dt))` | `DRIFT_SMOOTH = 2.2` (exists) |

Today's `_recompute_attraction` weight is `clamp(MI*3,0,1)*0.7 + clamp(H coupling/median,0,1)*0.3`. The Hamiltonian term is not in `GlyphReading`. Drop it from the layout and keep the metro lines as their own channel.

Tuned: `k_c`, `k_r`, `k_mi`, drag. Derived: rest length from MI bits, the unattended-plot rule, the centre-of-mass pin (kept from today).

Determinism: seed from the biome name and register ids. Same state and same seed give the same positions. The pytest check reads positions twice under a fixed seed.

Shelf: unattended and empty plots do not enter the graph. They sit in a fixed row at the side, "like bowling balls on a shelf", one slot per plot index, so each stays a click target. This touches the 2026-08-11 ruling that the ball always draws and the biome shape is constant. Flag it for the owner (question 5). The shelf slot stays drawn as a fog ball; only its place changes.

MI cache: `get_mutual_information` returns 0.0 when `_mi_values` is empty, which is the rig's case (lookahead off, so the batcher never fills it, ~2516 of `BiomeEvolutionBatcher.gd`). Call `QuantumComputer.refresh_cached_mi()` on `FORCE_STRIDE` when the cache is empty. It is pinned in `tests/test_lane_minimalism.py` (~834). How it behaves per call at stride: not measured.

Attractor throttle: `get_attractor_state` runs an eigendecomposition per call (from the brief; not measured). Cache the result per biome and refresh no more than once per `LINDBLAD_STRIDE` frames, and on a gate or measurement.

Test change: `tests/test_empty_plot_slots.py` asserts that after `inject_icon` every plot's `screen_pos` equals its old value for all six plots. A graph moves occupied plots. Change it to: shelf slots are stable per slot index; graph nodes are not compared. Also keep: all `screen_pos` inside the viewport, spacing above zero, plain `h` focuses, a second `h` checks.

Rig checks: tied pairs sit closer than untied; unattended plots are on the shelf, a struck plot is not; positions are stable under a fixed seed.

### As built (force graph, 12 Dec 2026)

Built as `Core/Visualization/FieldForceLayout.gd` (pure maths, tested on synthetic readings in `tests/test_field_force_graph.gd`) and driven from `QuantumField3D._apply_force_layout`. It is not the section's equation table: the form is simpler and the deviations are these.

- **Four dependences, one mark each** (rows in `ProjectionTable`): body size is `p * r` (the ball, `_smooth_bloch`); centrality is `target` (a pull to the middle, `K_CENTRE * target`; no forecast reads as one half, `CENTRE_UNKNOWN`); distance is `ties` (a spring on every pair, tied or not: rest length falling from `TIE_SPAN_R` radii to touching as the tie's bits rise to `MI_FULL`, stiffness `K_TIE * (TIE_FLOOR + (1 - TIE_FLOOR) * share)`, so a pair that shares nothing is held apart at the untied rest length at `TIE_FLOOR` of a Bell pair's stiffness; `K_TIE` is bounded by the step, `MOBILITY` times the summed stiffness on a node staying under 2); agitation is `news` (a force `K_AGITATE * news` turning with the Bloch phase). Plus a `K_REPEL / d^2` repulsion, a hard no-overlap floor, and the centre of mass pinned (the mean force is taken out of every step).
- **Overdamped, not drag-and-smooth.** Each step moves a node by `force * MOBILITY` (at most `MAX_MOVE`); there is no velocity, no `DRAG` and no `DRIFT_SMOOTH`. The motion is the glide.
- **Clock.** The field accumulates its own time (`dt * time flow`, capped at 1) and takes whole `STEP_S` (1/30 s) steps, at most `MAX_STEPS_PER_FRAME` a frame. It is not the phrame clock: the field does not know phrames. A lit register that joins the graph is placed at once (`settle`, to rest or `SETTLE_STEPS`); after that only fixed steps move it.
- **Seed.** A new node starts `1.5` radii from the middle along a direction hashed from the biome name and register id (`seed_dir`). No RNG.
- **News.** The field keeps `shown_p0` per register, the north marginal it last showed; it catches up with the reading over `NEWS_MEMORY_S` of field time. First sight shows the reading as it is (news 0), so only a change moves a register. This is the field's own "last shown" for `GlyphReading.of`.
- **Inputs are sampled, not read per frame.** Every `SAMPLE_STEPS` steps (half a second) and whenever the set of lit registers changes, `_sample_inputs` re-reads ties and the attractor into per-register caches. The batcher's MI cache is the source; with lookahead off it is empty, so the sample scores the live state once (`refresh_cached_mi`, the call a gate makes). The attractor is one eigendecomposition per sample; it is not re-run on a gate or a measurement except through the change in who is lit.
- **Units.** `MI_FULL` is one bit: a full tie. A Bell pair (two bits) is past it and sits together too.
- **Shelf.** Unattended and empty plots are not nodes; a struck plot is still attended and stays a node, and a gathered plot is released and goes to the shelf. Each sits at `shelf_position(slot, count)`: one row at `SHELF_Y`, one slot per plot index, whoever is lit. A plot on the shelf is a fog ball at full size, with no dot and no cage; MI web, metro lines, vectors and flow arrows (`_in_graph`) join graph nodes only. Pointing and keys are unchanged: they read the node's live position.
- **Retired.** `_layout_pos` and `SHELL`, `DRIFT_MAX`, `DRIFT_SMOOTH`, `REPEL_MARGIN`, `_apply_force_dynamics`, `_recompute_attraction`, the bubble `anchor`, and the Hamiltonian-coupling term in the attraction (the metro lines keep drawing that wiring as their own channel). The orbit pivot needs no offset any more: a lone register sits on it.
- **Not verified.** Nobody has looked at this on a screen. The constants are tuned on one biome by number (`tests/test_field_force_graph.py`), not by eye. The dot lies on the cage's unit ball (radius `R`) while the body shrinks to `p * r`, so at `p = .5, r = 1` the dot sits outside the body, on the cage.

## 6. Plot chips, then all biomes at once

### Chips

Add `PlotChipRow` as a `SelectionButtonRow` subclass, built like the retired `UI/Widgets/BiomeSelectionRow.gd` (see `git show df4d61f2^:UI/Widgets/BiomeSelectionRow.gd`). Specs are `{id: slot_idx, text, enabled}`, `set_selected` for the focus. Each chip carries the emoji: both poles, the slot key, the bank count. The field then draws shapes only.

Placement: `ActionBarManager` top idx 0 is the menu row on the right half and empty on the left. A chip row can share the left half, or take its own band. Either way it must be added to `get_free_band()`, which lists only `menu_selection_row` among the top rows. The row must defer to the field: `SelectionButtonRow` already does this through the `quantum_field_3d` group.

The 7th plot: `SLOT_KEYS` has six entries and the 7th falls back to its column number. `'` is now NULL, so the key stays unnamed until the owner picks one (question 3).

### All biomes at once (F1, F2, F3)

- F1: miniatures. Other biomes render as small nested clusters beside the active one. Replace the rail portals.
- F2: unattended miniatures are fogged, like unattended orbs.
- F3: all six biomes live, each a nested cluster.

Old reference: `git show f5b5647a:Core/Visualization/QuantumForceGraph.gd`, `_apply_biome_cluster_forces`. Cluster centres on a turntable; only same-biome forces act.

### F3 cost plan

1. Boot the rig with six biomes populated.
2. Read `rig_field_status` and `bubble_state` for plot count and screen positions.
3. Sample the perf sampler and the `FrameCostLedger` keys `viz_field3d`, `viz_field3d_force`, `viz_field3d_bubbles`, edges, vectors, Lindblad, for 600 frames at F1, F2, F3.
4. Report the median and 95th percentile per key. Do not ship F3 if `viz_field3d` exceeds the budget the owner names (open: no budget is set in this note).

## 7. Order and collisions

Two files have one writer at a time: `Core/Visualization/QuantumField3D.gd` and `UI/Core/QuantumInstrumentInput.gd`.

| Step | Work | Writes |
|---|---|---|
| A | `GlyphReading` (separate PR) | new files |
| B | NULL (section 2) | `QuantumInstrumentInput.gd`, `FarmView.gd` |
| C | mouse grammar (section 3) | `ToolConfig.gd`, `QuantumInstrumentInput.gd`, then `QuantumField3D.gd` `_gui_input` |
| D | cage (section 4) | `QuantumField3D.gd` |
| E | force graph (section 5) | `QuantumField3D.gd` |
| F | chips, all biomes (section 6) | `QuantumField3D.gd`, `ActionBarManager.gd` |

B before C (same file). D before E before F (same file). B and D can run together.

Step C builds on [HAT_POINTER_GESTURES.md](HAT_POINTER_GESTURES.md) (see section 3). The Druid drag and its pricing are part of that doc's work, not this note's first PR.

Floor for every PR: `SW_SKIP_LONG=1 python3 -m pytest tests/ -q`. Godot tests need `godot` on PATH: rig-backed ones fail without it (`SW_ALLOW_NO_GODOT=1` skips them instead).

## 8. Open for the owner

| # | Question | Default taken |
|---|---|---|
| 1 | Which ring is the "tracker circle"? | the thin reticle stroke |
| 2 | Should hat NULL also exist, beside plot NULL? | no; the hat stays Ace |
| 3 | `'` is in `PLOT_ROW_KEYCODES` as the 7th plot key and is also NULL. Which wins, and what is the 7th plot's key? | `'` is NULL; the 7th plot has no key until named |
| 4 | Are miniatures fogged when unattended? | yes |
| 5 | May dark plots leave the biome shape for the shelf (touches the 2026-08-11 ruling)? | yes, as a fixed row |
| 6 | Adopt the non-Ace rows of the section 3 table (from the #197 design doc)? | inherit Ace until adopted |
| 7 | Druid drag to rotate ("click and drag for druid rotations", #197): per step or per drag pricing, and live or release-time spin? | per step, resolved on release (the doc's first proposal) |
| 8 | Do other hats get a `hold` verb? | no; only Ace |
| 9 | An F3 frame budget? | none set |

Note on question 5: since one attention state a struck plot stays attended, so the shelf holds unattended and empty plots.
