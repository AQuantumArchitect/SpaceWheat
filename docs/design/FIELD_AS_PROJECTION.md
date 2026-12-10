# The field as a projection of one reading

> **Status: planned work, not shipped behaviour.** Dated 2026-12-10.
> Nothing here is built. The `GlyphReading` record is built in a separate PR.
> Where a claim could not be checked in the code it says "not verified".
> No frame cost was measured for this note.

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
| Struck-dark dimming | collapsed plot | attention | `_update_attention_visual` | kept |
| Selection circle | the focus | focused plot | `_paint_camera_reticle` | kept, becomes the focused dial |
| Check circle (cyan) | multi-select member | checked plots | same | kept, becomes the checked dial |
| Empty-plot ring | plot without a register | none | same | retired, replaced by the shelf (section 5) |
| MI lines | tie strength | MI | `_recompute_mi_segs` | retired as lines. Ties become layout distance (section 5) |
| Metro lines | Hamiltonian wiring | icons.json couplings | metro draw | kept as a separate channel (see section 5) |
| Vectors and trails | state history | Bloch | `_vectors`, trail | kept |
| Lindblad arrows | pump and drain | plot flags | `_spawn_lindblad_glyph` | kept |
| Rail portals | other biomes | biome list | `_rebuild_portals` | retired in section 6 |

Not verified: the exact draw function for the metro lines and the trail. The row says what each is for, not where it lives.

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

Today a tap is hat-independent. The first tap on a plot focuses and arms it, the next runs `predict_tap_verb` (attend, measure or pop). Right click calls `handle_bubble_gather`, which is a no-op unless the verb is pop. Middle click is handled nowhere. `PlotTile.long_pressed` is emitted and nothing connects to it.

Put the grammar in `ToolConfig` as two fields per hat:

- `tap_cycle`: the verbs repeated taps walk through.
- `hold`: the verb of a long press or right click.

| Hat | tap_cycle | hold | Status |
|---|---|---|---|
| Ace | attend, measure (Strike) | pop (Gather) | owner's |
| Spark | select only | jolt_inspect | proposal |
| Icon | select only | inspect_qubit | proposal |
| Merchant | select only | read_price | proposal |
| Captain | none (acts on biomes) | forecast_biome_discovery | proposal |
| Operator | select only (build_gate needs a checked pair) | inspect | proposal |
| Druid | rotate_up | hadamard | proposal |

First PR: every non-Ace hat inherits the Ace cycle, so non-Ace behaviour does not change. The table above is for the owner to call later.

Other mouse rules:

- Middle click calls `PlayerShell._route_action_key("E")`, the existing pause peek.
- Wheel keeps zoom. Shift+wheel is reserved for time scrub and waits on the timeline store (#198).
- The hold timer lives in `_gui_input` in `QuantumField3D.gd`. Keep the pinch guard first.
- Add `can_gather(grid_pos)`. It must reuse `terminal.can_pop()` / `_can_execute_pop`, since a tap cycle no longer reaches pop.

Tests affected:

| Test | Pin | Change |
|---|---|---|
| `tests/test_right_click_gather.py` | `predict_tap_verb != "pop"` before `_focus_plot`; `handle_bubble_gather` has `_run_action("pop"` and no attend, measure or `_tap_armed_pos` | follow `can_gather` |
| `tests/test_pinch_zoom.py` | `_pinch_blocking` precedes `_try_pick` in `_gui_input`; the function ends at the first double blank line | new code goes inside, no double blank line |
| `tests/test_harvest_balloons.py` | gather semantics | must still pass. Current pass status: not verified |
| `tests/test_two_step_tap.py` | as above | as above |

Whether `ActionValidator` allows attend on a struck plot with an unpopped bank: not verified. The Ace description says F attends again after a strike, so the cycle should work. Read the validator before the work order.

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

Tuned: `k_c`, `k_r`, `k_mi`, drag. Derived: rest length from MI bits, the dark-plot rule, the centre-of-mass pin (kept from today).

Determinism: seed from the biome name and register ids. Same state and same seed give the same positions. The pytest check reads positions twice under a fixed seed.

Shelf: dark and empty plots do not enter the graph. They sit in a fixed row at the side, "like bowling balls on a shelf", one slot per plot index, so each stays a click target. This touches the 2026-08-11 ruling that the ball always draws and the biome shape is constant. Flag it for the owner (question 5). The shelf slot stays drawn as a fog ball; only its place changes.

MI cache: `get_mutual_information` returns 0.0 when `_mi_values` is empty, which is the rig's case (lookahead off, so the batcher never fills it, ~2516 of `BiomeEvolutionBatcher.gd`). Call `QuantumComputer.refresh_cached_mi()` on `FORCE_STRIDE` when the cache is empty. It is pinned in `tests/test_lane_minimalism.py` (~834). How it behaves per call at stride: not measured.

Attractor throttle: `get_attractor_state` runs an eigendecomposition per call (from the brief; not measured). Cache the result per biome and refresh no more than once per `LINDBLAD_STRIDE` frames, and on a gate or measurement.

Test change: `tests/test_empty_plot_slots.py` asserts that after `inject_icon` every plot's `screen_pos` equals its old value for all six plots. A graph moves occupied plots. Change it to: shelf slots are stable per slot index; graph nodes are not compared. Also keep: all `screen_pos` inside the viewport, spacing above zero, plain `h` focuses, a second `h` checks.

Rig checks: tied pairs sit closer than untied; dark plots are on the shelf; positions are stable under a fixed seed.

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

Related, not read for this note: `docs/design/HAT_POINTER_GESTURES.md` and `docs/design/MOUSE_PARITY_AUDIT.md`. Check them for overlap before step C.

Floor for every PR: `SW_SKIP_LONG=1 python3 -m pytest tests/ -q`. Godot tests need `godot` on PATH or they skip.

## 8. Open for the owner

| # | Question | Default taken |
|---|---|---|
| 1 | Which ring is the "tracker circle"? | the thin reticle stroke |
| 2 | Should hat NULL also exist, beside plot NULL? | no; the hat stays Ace |
| 3 | The 7th plot's key, now that `'` is NULL? | none; the plot keeps its number |
| 4 | Are miniatures fogged when unattended? | yes |
| 5 | May dark plots leave the biome shape for the shelf (touches the 2026-08-11 ruling)? | yes, as a fixed row |
| 6 | Non-Ace tap_cycle and hold (section 3 table)? | inherit Ace until called |
| 7 | An F3 frame budget? | none set |
