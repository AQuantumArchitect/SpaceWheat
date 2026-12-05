# Hat-aware bubble gestures

Design proposal for [#197](https://github.com/AQuantumArchitect/SpaceWheat/issues/197).
The owner will choose the bindings and drag pricing before implementation.
The goal is for a Druid drag to feel like turning a toy in your hand, with
the orb showing which way it will spin as you pull.

[Playtest scoping, section 7](2026-12-03-luke-playtest-notes.md#7-mouse-actions-on-bubbles-follow-the-worn-hat) ·
[Scoping PR #184](https://github.com/AQuantumArchitect/SpaceWheat/pull/184) ·
[Mouse parity audit](MOUSE_PARITY_AUDIT.md)

## Resolve gestures from the equipped hat

Today, 2D tile taps and 3D orb clicks go through `FarmView` to
`QuantumInstrumentInput.handle_bubble_tap`. Its verb predictor always uses the
Ace loop. The 3D field already supports camera orbit from empty space and a gate
chain across orbs. A drag on a single orb has no action.

Put a shared `{frame: {tap: verb, drag: verb}}` table next to `ToolConfig`.
`handle_bubble_tap` reads the row for `ToolConfig.get_current_frame()`. Missing
rows or fields inherit Ace. An explicit empty binding disables that gesture.
Ace's tap binding delegates to the existing state-dependent predictor.
Directional and drop-target bindings can name a resolver in the table, with
gesture geometry and destination supplied as input. Both renderers use the same
rules for every plot.

Keep biome switch and focus on a tap into another biome, first-tap selection,
and Shift/MULTI checking ahead of verb dispatch. Use the same tap resolver for
the next-verb preview and the armed tap. Preserve the explicit right-click
Gather route and its Ace eligibility check unless a secondary binding is
adopted. This keeps the mouse-only Ace loop and its selection feedback available.
Keep Attend's already-measured refusal tied to plot state as well.

## Candidate bindings

| Hat | Tap option | Drag option |
| --- | --- | --- |
| Ace | Existing loop. Attend if there is no terminal. Otherwise Gather if `can_pop()`, Strike if `can_measure()`, or Attend if neither applies. | No single-orb action |
| Druid | Superpose (Hadamard) | Left = Spin −, right = Spin + |
| Operator | Inspect | Orb to orb builds a gate. Drag off to an eligible drop target to Break. |
| Spark | North-pole push, with south-pole push on secondary click as an option | Push toward the indicated pole |
| Icon | Track or Loops | Plot to icon list opens Add Icon |
| Merchant | Price | Drag out to Export, drag in to Import |
| Captain | None on bubbles | None |

For Operator, Icon and Merchant, the owner should choose visible drop targets
and what each valid drop opens or submits. In particular, Break needs an
explicit target so releasing outside the field by accident cannot break a gate.
Spark needs a visible pole direction. Keep existing action eligibility,
pickers and confirmations for any adopted binding.

## Gesture ownership

- A press on empty 3D field space owns camera orbit for that pointer sequence.
  Crossing an orb during orbit leaves ownership with the camera. UI controls,
  portal targets and blocking overlays retain their own input.
- An orb press captures the origin. Below movement slop, release is a tap.
  Above slop, the sequence stays a drag even if the pointer returns to the
  origin. Track hits by plot identity so re-entering the origin alone cannot
  produce a chain.
- For the Druid proposal, show a reversible drag preview and resolve on release.
  A swipe across at least two distinct eligible orbs takes the existing
  `chain_swiped` route (Bell for two, Cluster for more). A one-orb drag reports
  `node_dragged(grid_pos, delta)` with signed screen displacement from the
  press. A one-orb drag may end over empty field space. A sequence resolves at
  most one of tap, orbit, chain or single-orb drag. Live gate application would
  require claiming Spin before any steps fire and giving up chain recognition
  for that sequence.
- `QuantumField3D` and the `PlotTile` path expose the same drag contract.
  `PlotGridDisplay` can capture and forward tile gestures using its existing
  hit testing. `FarmView` routes the result to the live instrument input.
  Cancel pending gestures on interruption, a blocking overlay, or a change
  of hat, mode, active biome or farm during capture. Recheck the captured
  target at dispatch.
- Use the same classification and logical-pixel thresholds for mouse and
  single-finger touch. Coordinate with `TouchInputManager` so a sequence is
  handled once even when the platform emits both touch and emulated mouse
  events. A pinch cancels a pending orb gesture. A handled swipe never emits
  a release tap.

## Spin and cost

After movement slop, quantize the signed horizontal displacement into whole
steps of N logical pixels toward zero. Vertical travel alone yields zero
steps. Keep N and any step cap tunable and show the resulting step count in
the preview. With release-time dispatch, pulling back before release reduces
the pending count. A committed reverse step is a new gate.

Each signed step uses `rotate_down` (left) or `rotate_up` (right).
`QuantumInstrumentInput._execute_action` calls
`QuantumInstrument.action_rotate`, which uses
`GateActionHandler.apply_golden_gate` with the Druid's X, Y or Z mode from
`ToolConfig.get_frame_mode_name(FRAME_DRUID)`. One call applies one signed
golden-angle gate. Bind Spin to the captured plot, independently of checked
plots. Preserve readiness, modality, verb unlock checks and pending-confirm
cancellation, then run
`ActionValidator` on the actual action and target before `_run_action`.
Every new mapped drag, including a future Operator chain, uses this same
validated dispatch. Keep the current chain gesture available in the Druid
pass and route its build through the common validation and dispatch seam.

- **Per step.** Each completed gate pays the existing `_cost_action` price.
  Preview the total cost. Validate each step and stop at the first refusal
  with the normal feedback. Successfully applied steps and their charges
  remain. This is the proposed first implementation because it reuses the
  keyboard action's pricing and accounting.
- **Per drag.** Charge once for a bounded batch and preview the price and
  cap. This needs a shared batch action with a defined failure policy. One
  option is to validate and reserve the price up front, prepare all steps,
  and commit the state and charge together only when the entire batch
  succeeds. Keep per-gate ledger semantics explicit so flat pricing does
  not change progression credit. A canceled or zero-step drag costs nothing
  under either pricing option.

## Implementation size

**M** for the shared table and Druid drag, including mouse and touch capture,
preview, validated dispatch and regression coverage. **L** for all hats,
including drop targets, secondary-click policy and the additional action
flows. The owner can choose Druid bindings, release-time versus live Spin,
and pricing independently of the remaining hats.

## Test plan for implementation

- `test_mouse_seat_contract.py` — preserve the helper's pointer-only operation
  and ambiguity refusal. Drive in-game pointer events through the seat to
  cover Ace fallback, explicit empty bindings, two-step selection, Shift/MULTI,
  right-click Gather and preview agreement with the dispatched hat verb.
- `click_ladder_smoke.gd` — retain release routing and UI ownership checks.
  Exercise tap, drag across two or more orbs, orbit from empty space, and
  canceled drags. Verify raw touch and emulated mouse produce one outcome,
  and a pinch produces no bubble action.
- `gate_ledger_smoke.gd` — check that a successful Spin records the usual
  gate credit and that refused steps add no successful gates. Verify total
  spend and partial completion at a resource boundary under the chosen
  pricing policy.
- Add a synthetic drag smoke through press, motion and release on the normal
  input path. Pause evolution and seed a known Bloch vector perpendicular to
  the selected Druid axis. Drag across exactly one step and compare the
  captured register's Bloch vector to the initial vector rotated around that
  axis by the signed `QuantumGateLibrary.GOLDEN_ANGLE`, within numerical
  tolerance. Exercise both directions, just below a step, and multiple
  steps. Verify a checked neighboring plot receives no Spin and a validator
  refusal leaves the target state and wallet intact.
