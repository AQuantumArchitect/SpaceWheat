# Luke's playtest notes, 2026-12-03: scoping (no code)

Scoped against commit d1facf57 (0.4.0-alpha). This is a design doc for work that is
planned, not a spec of shipped behaviour. Sizes: S under a day, M a few days, L a week or more.
Nothing here changes a cost, yield or quest predicate.

Terms the notes lean on: **Ace** is the base hat (Q Gather, E Pause, R Strike, F Fast-Fwd/Explore).
**Mass** and **multi** mean Shift (or the sticky MULTI chip) acting on `checked_plots`.
`explore` is also the word for discovering a whole biome (Captain chart, `biome_explored`);
that is a different sense and must not be renamed with the plot verb.

---

## 0. Mass explore cost: what was measured

Luke: "attend says it costs 1 bread but its not actually deducting when i'm doing mass attend."

`tests/mass_explore_cost_pin_probe.gd` boots the real game headless and compares one Explore
(`_run_action("explore")`) with `_mass_explore()` on the same kind of plot. Result:

| case | single Explore | Mass Explore, 3 plots |
|---|---|---|
| fresh plots | -1 bread | -3 bread |
| held plot back in fog (`Farm.unreveal_plot`) | 0 | 0 |

Both paths end in `ProbeActions.action_explore`, which preflights and commits the cost per call
(`ActionCostRuntime.commit_cost`). The mass walk is `QuantumInstrumentInput._mass_explore` ->
`_run_shift_batch` -> `_run_action` per target -> `QuantumInstrument.action_explore`. It charges per
target. **I could not reproduce a mass-only fault.** The one explore that is free is the heal branch
in `QuantumInstrument.action_explore` (register already bound, bubble still fogged: re-seat and
reveal, "no second cost"), and it is free for the single tap and the mass walk alike. Mass explore
hits it more often because it deliberately includes held-but-fogged plots (ds3 fix), so a mass press
over plots that already hold terminals (after a load, where `revealed_plots` is not saved, or after
`unreveal_plot`) shows bread unchanged. That is my best reading of what Luke saw; it needs his save
or exact steps to confirm. Charging the heal would double-charge terminals paid for at bind time,
so it is a design call, not a one-line fix. `tests/test_mass_explore_cost_pin.py` pins both rows.

Other mass verbs (`_perform_shift_key_action` -> `_run_shift_batch`): Mass Gather (pop) and Strike
use the same per-target `_run_action`, so they inherit the same per-target charge. The gate verbs
(`hadamard`, `rotate_up`, `rotate_down`) take `_perform_batch_gate_action` instead; that path charges
through `_cost_action` in `QuantumInstrument`, not through `_run_action`, and is not covered by the
probe.

---

## 1. Rename "explore" to "attend"; FF should cost bread

**What exists.** The plot verb id `explore` is threaded through: action id
(`ToolConfig` Ace F chip resolver `AceChipResolvers.resolve_f`, `ActionValidator`,
`QuantumInstrument.action_explore`, `ProbeActions.action_explore`), the cost key
(`action_costs.explore.🍞 = 1` in `Core/Config/FarmVariableGraph/default.jsonl`), player copy
(`VerbGrammar.MASS_EXPLORE_*`, `Guide.gd` ~46 mentions, `IntroVoice`, `PredicateGloss`, toasts in
`QuantumInstrumentInput` ~59, `ToolConfig` hints) and campaign text (`campaign.json` 13 lines, e.g.
"mass-explore every bubble", tutorial_hint "explore every bubble"). Counts of the substring
`explor`: Core 371, UI 144, tests 207, docs 93.

**FF.** Ace F's base action is `fast_forward` (label "Fast-Fwd", `ToolConfig` FRAME_ACE). In
`QuantumInstrumentInput._execute_action` it calls `QuantumInstrument.time_skip(120)`
(`ACE_FAST_FORWARD_PHRAMES`, 12 s of sim at 10 Hz) -> `Farm.time_skip_phrames`, and while a berry is
tracked and not ripe it loops that skip up to 900 phrames. **It costs nothing today**: no
`action_costs.fast_forward` row, no economy call in `time_skip`. When F lands on an unexplored plot
the chip resolver swaps it to Explore (1 bread).

**Smallest general design.** Split player word from internal id. Keep the id `explore` in code, saves
and the jsonl; change only labels and prose to "attend" (a one-line change in `VerbGrammar`,
`AceChipResolvers`, `ToolConfig` labels/hints, `Guide._verb` strings, `campaign.json` prose, then
`build.py`). That avoids touching saves, quest predicates and tests that key on the id. For FF: add
`action_costs.fast_forward.🍞` to the jsonl and have the `fast_forward` branch of `_execute_action`
run `ActionCostRuntime.preflight_action` / `commit_action` once per press (not per 120-phrame
chunk of the berry loop), with the standard `insufficient_resources` refusal and supply route
(`STAPLE_FOR_VERB`). Decision needed from Luke: how much (1 bread per press is the obvious match), and
whether the berry-ripen loop and the rig's own `time_skip` callers stay free (they should: only the
player verb is charged).

**Size.** Rename S-M (mostly mechanical, many strings; tests that assert literal "Mass Explore" /
"explore" copy need updating: `test_verb_grammar.py`, `test_owner_calls_2026_11_11.py`,
`test_editorial_pass_2026_10_26.py`, `test_player_does_it.py`). FF cost S, plus a balance pass (the
intro never needed bread for FF; contracts and the tutorial economy assume it is free).
**Risks.** A grep rename would also hit biome "explored"; Guide walks key on verb names; FF cost can
strand the berry tutorial for a player with zero bread. **Tests:** `test_verb_grammar.py`,
`test_druid_chip_costs.py`, `test_campaign_spec.py`, `test_player_does_it.py`,
`test_owner_calls_*.py`, `test_mass_explore_cost_pin.py`, the headless campaign drives (skipped under
`SW_SKIP_LONG`).

---

## 2. One clickable-text standard across the information planes

**Inventory** (how each is drawn and how it takes input today). There is no `meta_clicked` anywhere
and no inline hyperlink in any `RichTextLabel`; "a link" is always a whole control.

| Plane | Where | Drawn | Input today |
|---|---|---|---|
| Quest/hint toast | `UI/Widgets/HintToast.gd` (stack via `PlayerShell.show_hint`) | styled panel + BBCode label (`UIStyleFactory.create_toast_style`) | own `_gui_input`; `ClickLadder` rungs (detail, home, scoot); `route` string e.g. `supply:🍞` |
| Act filament / objective banner | `ActFilament.gd`, `ObjectiveSpotlight.gd` | label strip | `_gui_input` in ActFilament, link only for fill/claim asks; Spotlight none |
| Contract chip | `ContractChip.gd` | chip | `_gui_input`, ClickLadder home -> C board |
| Resource counters | `ResourcePanel.gd` | labels | none (watch-only) |
| FPS chip | `HUD/FpsDisplay.gd` | label | `_gui_input` (tap pauses) |
| Action bar | `ActionPreviewRow.gd` (QERF chips) | custom chip panels: glyph, label, cost lane | `_gui_input`, emits `action_pressed(key, shift)` |
| Selection rows | `SelectionButtonRow.gd` and subclasses `ModeSelectionRow`, `ToolSelectionRow`, `MenuSelectionRow`, `ClockSpeedRow`, `MultiSelectToggle`; `ReapButton.gd` | chips with casing (`UIStyleFactory.draw_casing`) | `_gui_input` per base class |
| Bubbles/plots | `PlotTile.gd`, `QuantumField3D` orbs | drawn | `_gui_input` / pick -> `handle_bubble_tap` |
| Menus and panels | `EscapeMenu` (10 `ClickWire.attach`), `ControlsOverlay` (12), `QubitAtlasOverlay` (3), `QuestBoard` rows (own `_gui_input`), `InspectorOverlay`, `MapMetaOverlay`, `Surface.gd` | Labels/containers | `ClickWire.attach` (sets `MOUSE_FILTER_STOP`, pointing-hand cursor, fires on left release) |
| Accept ("[R] Accept" on Arc offers) | Arc rows in `ControlsOverlay` / `QuestBoard` | row text with key chip | tap selects, confirm tap accepts (`ClickLadder` doc); stays as is |

Existing shared pieces to build on: `ClickWire` (the input half: one place for mouse filter, cursor,
release edge), `ClickLadder` (the meaning half: detail/home/scoot), `UIStyleFactory` (colors:
`COLOR_KEY_CHIP`, `COLOR_VERB_ACTIVE`, `COLOR_TEXT_HIGHLIGHT`). What is missing is the **look**: a
link and a button are indistinguishable from plain text until you hover, and each widget draws its own.

**Smallest general design.** A `ClickableText` helper in `UI/Core/` with two kinds, picked by what the
click does, never by who draws it: `LINK` (goes somewhere: underline plus link color, pointing hand;
used for ClickLadder HOME/SCOOT targets, toast "open the Arc", "tap to go there") and `ACTION`
(does something: bordered chip with fill, pressed state; used for Accept, Claim, Deliver, QERF,
toast supply routes). It owns: style constants in `UIStyleFactory`, `ClickWire`-style input, hover and
focus states, and BBCode `[url]` support for toasts via one shared `meta_clicked` handler so inline
words can be links. Migrate plane by plane, toast first (highest traffic), then Arc/Board rows, then
the rest. Acceptance check: a headless smoke that walks a registry of clickable controls and asserts
each has `MOUSE_FILTER_STOP`, a cursor and one of the two style tags (extends `click_ladder_smoke.gd`).
**Size L** (the standard is S, the migration across ~15 widgets is the weight). **Risks:** the
casing/trim chrome is custom-drawn (`draw_casing`) so chips will not accept a stock `StyleBox`;
touch tap-to-arm (two-step tap) must keep working; mouse filter changes can swallow clicks meant for
the 3D field. **Tests:** `test_click_ladder.py` + `click_ladder_smoke.gd`, `test_mouse_seat_contract.py`,
`test_submenu_paging.py`, `test_time_bar_and_corner_declutter.py`, `docs/design/MOUSE_PARITY_AUDIT.md`
as the checklist.

---

## 4. Shift-ed (multi) buttons show the full cost

**What exists.** A chip's cost badge is built in `UIContextController._get_cost_for_action`: it takes
the chip's `shift_action` if one exists, else the base action, and asks
`_get_cost_for_action_name` -> `QuantumInstrument.get_action_cost(action, context)` ->
`ActionCostRuntime.get_action_cost`. That is always the cost of **one** act. `ActionPreviewRow`
renders it as a signed amount (`_build_cost_entries`). There is **no multi-act total anywhere**: grep
finds no code that multiplies a cost by `checked_plots.size()`. Two near-misses: the Ace F chip's
`shift_action` is `reap` while the live verb is Explore, so the badge can price the wrong verb (the
`AceChipResolvers` comment records an earlier "-1 reap read as Explore's price" confusion); and
Druid chips already price per selected plot only for the first selected plot.

**Smallest general design.** In `_get_cost_for_action`, take `n = checked_plots` in the active biome
(or the count `_mass_explore` would walk when none are checked) and, when multi is live, return
`cost * n` per emoji. For verbs whose cost depends on the target (drain/pump/spark use
`_live_drive_units` of the first plot) sum per target instead of multiplying. Put the multiplier in
one function (`ActionCostRuntime.get_multi_cost(source, action, targets)`) so the chip, the Guide
(`Guide._cost_or`) and the toast read one number. Feed `multi_live` from `VerbGrammar.is_multi_live`
(see note 6). **Size M.** **Risks:** the "n" for Mass Explore with no checks is every unexplored
plot, so the badge must call the same target-collection code as `_mass_explore` (extract it);
affordability coloring (can't afford 5 but can afford 3). **Tests:** `test_druid_chip_costs.py`,
`test_verb_grammar.py`, new test for the multiplier plus a probe that the badge equals the bread the
mass press spends (the mass probe in this PR already gives the spend side).

---

## 5. Druid intro beat: attend the qubit first

**Where.** `Core/Campaign/campaign.json`, tutorial beat `tutorial_step: 3`, "Both Poles at Once"
(`tutorial_teaches: superposition`, predicate `gate_sequence_contains hadamard count 1`), body "Pick one
of the bubbles you opened and superpose it with the Druid", hint "Pick one explored plot and superpose
it with the Druid." The guide walk that drives the pointer is `guide.walks["lesson:superposition"] =
["go:StarterForest", "hat:druid", "plot_verb:E"]`: it goes straight to the hat. Step 2 ("Past the
Hedge") needs `biome_explored`, so a player who explored everything is fine, but anyone who skipped,
loaded a save, or selected a fogged plot is sent to the hat with an unexplored entity under the cursor.

The gate-word path in `Guide.gd` (~line 1898) already handles this for ad hoc `hadamard` asks: it calls
`_reveal(0, q, [0, 1])` before `_hat("druid")`, with a comment that reveal must come before the hat.
The lesson walk bypasses it. A test (`test_player_does_it.py::test_forest_lessons_survey_the_field_first`)
pins `"survey" not in walks["lesson:superposition"]`.

**Inserting an objective.** Two sizes. (a) Walk-only (S): add a walk verb, e.g. `"reveal:0"`, mapped to
`Guide._reveal` in the walk dispatcher (the `match` near Guide.gd:480-540), and put it before
`hat:druid`; update the tutorial_hint/body text in `campaign.json`; the pinned test above changes to
require the reveal. (b) A real beat (M): a new `tutorial_step` between 2 and 3 with its own
`biome_explored`-style predicate for one plot ("attend one bubble, then watch what the Druid does"),
which renumbers steps 3 to 5 and everything keyed on them (`IntroVoice` strings, `spine_recipe`,
`test_story_cascade_pacing.py`, `test_spine_recipe.py`, checkpoint fixtures `CampaignFixture`,
`tutorial_arc.json`). Always: edit `campaign.json`, run `tools/campaign/build.py` and `validate.py`,
never the compiled JSON. Recommend (a) now. **Tests:** `test_campaign_spec.py`,
`test_player_does_it.py`, `test_intro_voice_and_spine.py`, `test_narrative_spine_face.py`,
`test_story_cascade_pacing.py`, and the long campaign drives.

---

## 6. While Shift is held, the one/multi display shows multi

**What exists.** `MultiSelectToggle` (right end of the TimeBar) shows "one" or "MULTI x N", but only from
the sticky bit `QuantumInstrumentInput.multi_select_mode` (signal `multi_select_mode_changed`). A held
Shift does not change it. The pieces for a live swap are already written but **unwired**:
`VerbGrammar.is_multi_live(qii)` (sticky mode or `Input.is_key_pressed(KEY_SHIFT)`) and
`VerbGrammar.project_chip(action_info, multi_live)` (swaps a chip to its `shift_action` and
"Mass ..." label) have no callers outside their definition.

**Smallest general design.** Poll `VerbGrammar.is_multi_live` once per frame in one place (the
`UIContextController` or `MultiSelectToggle._process`), and on change call `sync_from` for the chip
and re-project the action bar through `project_chip`. Key events for Shift do not reach
`_unhandled_key_input` as a verb, so polling is simpler than events; it must also clear on window
focus loss (a Shift released outside the window leaves a stuck state). **Size S.** **Risks:** the
chip must not flip `multi_select_mode` itself (sticky stays sticky); flicker if Shift is tapped as the
first half of a chord. **Tests:** `test_verb_grammar.py`, `test_time_bar_and_corner_declutter.py`.

---

## 7. Mouse actions on bubbles follow the worn hat

**Where clicks go.** Bubble taps from the 2D tiles (`PlotTile`, `PlotGridDisplay`) and the 3D orbs
(`QuantumField3D.node_clicked(grid_pos, button, shift)`) reach `FarmView` and then
`QuantumInstrumentInput.handle_bubble_tap(grid_pos, shift)`. It does the biome switch / two-step
select, then picks the verb with `predict_tap_verb`, which only knows the Ace cycle: explore if no
terminal, else strike if it can measure, else gather. It never reads `ToolConfig.get_current_frame()`.
That is why the Druid hat shows the "ace actions" on click: the hat is ignored by design (the 2026-08-05
mouse-only campaign needed one verb loop by tap). A drag that starts on empty space orbits the
camera; a drag across 2+ orbs fires `chain_swiped` -> `apply_chain_gate` (bell/cluster gate); a
drag on one orb does nothing.

**Smallest general design.** Introduce a hat -> pointer-gesture table next to `ToolConfig` (data, not
branches): `{frame: {tap: verb, drag: verb}}`, with Ace's row equal to today's behaviour so nothing
changes unless a hat opts in. `handle_bubble_tap` looks the verb up from the current frame (falling
back to Ace's), and `QuantumField3D`/`PlotTile` report a one-orb drag as `node_dragged(grid_pos,
delta)`. The existing `_run_action` / `ActionValidator` path stays the one dispatcher.

**Options per hat (not decisions).**

| Hat | Natural tap | Natural drag |
|---|---|---|
| Ace | explore/strike/gather loop (today) | none |
| Druid | Superpose (E, Hadamard) | drag left/right = Spin - / Spin + (golden-angle steps) |
| Operator | Inspect (E) | drag orb to orb = build a gate (already `chain_swiped`); Break by drag off |
| Spark | N.Pole push on tap, S.Pole on right-click | drag toward a pole = that pole's push |
| Icon | Track (F) / Loops (E) | drag from a plot to the icon list = Add Icon |
| Merchant | Price (E) | drag out = Export, drag in = Import |
| Captain | Compass (E) | none (biome-level hat) |

**Drag-to-rotate in the simulation.** It is the Druid's `rotate_up` / `rotate_down`:
`QuantumInstrumentInput._execute_action` -> `QuantumInstrument.action_rotate(positions, direction)` ->
`GateActionHandler.apply_golden_gate(farm, positions, axis, direction)` with the axis from
`ToolConfig.get_frame_mode_name(FRAME_DRUID)` (X, Y or Z). Each call applies one golden-angle gate
to the register and charges through `_cost_action`; a continuous drag would have to quantize into
steps (one per N pixels), so the cost model (each spin costs) needs a decision: charge per step, or per
drag. **Size M** for the table plus Druid drag; L to do every hat. **Risks:** drag vs camera orbit vs
chain swipe disambiguation (the 3D field already splits these three by where the press lands, so a
one-orb drag on an orb is the free slot); touch parity (`TouchInputManager`); the anti-gating law (a
mouse drag must not bypass `ActionValidator`). **Tests:** `test_mouse_seat_contract.py`,
`click_ladder_smoke.gd`, the Druid/gate probes in `tests/` (`gate_ledger_smoke.gd`), plus a new
smoke that a synthetic drag changes the register's Bloch angle by the expected step.

---

## 8. Time speed display and a scrollable timeline

**The inspiration file.** I searched the repo (names and contents: "RTS", "real-time strategy",
"timeline", "time speed", "zoom back", "back in time", "scrub", "rewind") across `docs/` (including
`docs/design/`, `docs/inspiration/`, `docs/engine_inspiration/`, `docs/history/`), `🍄/`, the other
worktrees and the media folder. **There is no file mentioning "RTS".** It is probably in Luke's notes
outside the repo, or under another name. The closest in-repo statement of the same idea is the
`TimeBar` scaffold header (`UI/Widgets/TimeBar.gd`), written 2026-08-25:

- "TimeBar - the full-width timeline strip under the resource bar."
- "What is still SCAFFOLD: the track itself. The ticks are evenly spaced chrome, not real keyframes,
  and the gold 'now' head is pinned to the right end rather than tracking a cursor. Nothing here reads
  or writes sim time - when the real scrubber lands, THAT is the moment to wire input, and the first
  honest change is `_ticks_for()` answering from history instead of from a constant."
- "The future is off the right end of the strip; the past runs left."

and `ClockSpeedRow.gd`: "Rides the LEFT end of the TimeBar's track (... 'the time controls need to
start getting integrated into the timebar')". `docs/design/ENGINE_FRONTIER.md` line 213 and 237 also
record "Deterministic measurement seeds: save-load replays the same universe". Luke should point me at
the RTS file so I quote the real lines.

### 8a. Now: display the current time speed

**What speeds exist.** `−` and `=` call `QuantumInstrumentInput._decrease_time_controls` /
`_increase_time_controls`, which move two things together via `GranularityController`: the target
biome's observation **stride** (frames skipped per tick; 0 freezes it, capped at 32 in the Guide's
words) and its **time scale** (`MIN_TIME_SCALE` 1/1024, `MAX_TIME_SCALE` 16); `Shift+−/=` change the
resolution (dt). Persisted by `_persist_runtime_timescale`. The ⏪ ⏸ ⏩ chips in `ClockSpeedRow` call
the same two methods. Note the 2026-11-12 time map (`docs/history/2026-11-12-lookahead-time-map.md`):
`quantum_time_scale` steps nothing in the physics now; stride is what changes sim time, and the base
rate is one `PHRAME_SIM_DT` per phrame for every biome since the shared clock (#68). So the number to
display is stride (x1, x2 ... x32) per biome, not `quantum_time_scale`. **Fast-forward is a different
thing**: Ace F is a one-shot skip of 120 phrames (`time_skip`), not a speed setting.

**Where the line lives.** `TimeBar` already is the strip across the top under the resource bar, with
the transport chips on the left and the MULTI chip on the right, drawn by `_draw()` with mouse filter
IGNORE. Smallest design: a speed readout label in `ClockSpeedRow` (between the chips) bound to the
target biome's stride and the paused state (`PlayerShell.paused_changed`), refreshed when
`_persist_runtime_timescale` runs. **Size S.** Risks: stride is per biome and the active biome changes,
so the label must follow `ActiveBiomeManager`; "frozen" (stride 0) must read as a state, not a speed.
Tests: `test_time_bar_and_corner_declutter.py`.

### 8b. Later: scrollable timeline, go back and choose differently

**What the game already records.** (1) Save snapshots: `SaveStore` keeps an autosave ring
(`autosave_N.tres`, fired on story flags and a timer) plus manual slots, full `GameState` resources.
(2) An act log: `GameState.story_flags_fired` maps flag id to phrame index and `story_log` is the
ordered list of fired flags (shown on the Story tab); QuantumInstrumentInput keeps a `dispatch_ledger`
of verbs and the gate ledger records gates. (3) Determinism: measurement seeds are deterministic
("save-load replays the same universe", ENGINE_FRONTIER), and the shared clock (one `PHRAME_SIM_DT` per
phrame, `tests/test_shared_clock.py`) makes sim time a function of phrames run. (4)
`CampaignFixture.replaying` already re-plays ancestors to start at a beat.

**What is missing.** A time-indexed record of **player inputs** (the dispatch ledger is in memory,
not saved, and not keyed to phrame); periodic **keyframe snapshots** at a fixed cadence rather than only
on flags/timer, with rho for every biome (large; ρ is dense); a way to **restore** a keyframe and
re-run from it into a *branch* without clobbering the main save; lookahead-lane invalidation on
restore (the batcher's buffered frames must be flushed; `state_epoch` exists for this); and the
cascade view ("watch probabilities cascade") needs per-biome observables sampled over time
(the clock probe already samples them offline). Also, the rig lane and player lane only agree on the
clock since #68, so any replay claim should be tested against both.

**Smallest general design.** Stage 1: ring of keyframes (save-sized snapshots every N phrames, cap
by memory) plus an input log keyed by phrame, both in a new `TimelineStore`; read-only scrubber
on `TimeBar` that previews story flags and observables. Stage 2: "branch here" = load keyframe, replay
the input log up to the cut, then accept new input, writing a new save slot so the original is
untouched. **Size L**, with the input log + keyframes alone M. **Risks:** save size and write
frequency (there is a whitelist test for disk writers, `test_every_write_site_is_whitelisted`);
nondeterminism leaks (any `randf` outside seeded paths breaks replay); quest state (`QuestManager`)
and faction standings must be in the snapshot; the campaign is meant to be a single timeline
(story flags are one-way), so "go back" needs a rule about which flags revert. **Tests:**
`test_shared_clock.py`, `test_lookahead_follows_writes.py`, `save_floor_smoke.gd`, a new
save/restore/replay-equals-original probe.

---

## Summary table

| # | Note | Size | Biggest risk |
|---|---|---|---|
| 0 | Mass explore cost | not reproduced; free path is held-fogged heal, same for single | needs Luke's steps |
| 1 | Rename to attend; FF costs bread | S-M rename, S FF | biome "explored" collision, berry tutorial stall |
| 2 | Clickable text standard | L | custom chrome, touch two-step tap |
| 4 | Multi cost display | M | target set must match the mass walk |
| 5 | Druid intro: attend first | S (walk) / M (new beat) | step renumbering |
| 6 | Shift swaps one/multi | S | stuck Shift on focus loss |
| 7 | Hat-aware mouse | M (Druid) / L (all) | drag vs orbit vs chain swipe |
| 8a | Time speed readout | S | per-biome stride |
| 8b | Scrollable timeline | L | storage, determinism, one-way story flags |
