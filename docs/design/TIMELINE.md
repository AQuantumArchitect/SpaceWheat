# Scrollable timeline

Design proposal for [#198](https://github.com/AQuantumArchitect/SpaceWheat/issues/198).
**Design only: no gameplay code in this PR.** The owner will choose the open
questions at the bottom before Stage 1 starts.

Owner note, 3 Dec 2026: "a visual line across the top of the page that will
eventually be scrollable so you can zoom back in time and make different choices
at different time and watch how it cascades probabilities down through the
systems."

[Playtest scoping, section 8b](2026-12-03-luke-playtest-notes.md) ·
[Scoping PR #184](https://github.com/AQuantumArchitect/SpaceWheat/pull/184) ·
[Engine frontier (determinism)](ENGINE_FRONTIER.md)

> **Owner reference missing.** The note was inspired by an "RTS" reference
> file that is not in the repo. Ask the owner for it so this doc can quote it
> and the scrubber can borrow its feel (drag, zoom, branch markers).

## The one rule

**Time is the number of phrames run. A moment is `(keyframe, input log up to
phrame N)`. Going back means restoring a moment; choosing differently means
writing a new save slot from it.** Everything below follows from that. No
per-system rewind code, no special cases per biome or quest.

## What exists today

| Piece | Where | State |
|---|---|---|
| The strip | `UI/Widgets/TimeBar.gd` | Scaffold. Ticks are evenly spaced chrome, the gold "now" head is pinned right, nothing reads sim time. Its header says the first honest change is `_ticks_for()` answering from history. `ClockSpeedRow` rides the left end. Future is off the right end, past runs left. |
| Snapshots | `SaveStore`, `SaveLoadCoordinator.autosave()` | Autosave ring (`autosave_N.tres`, 3 rotating slots, fired on story flags and a timer, rate-limited by `AUTOSAVE_MIN_INTERVAL_MS`) beside 3 manual slots. Each is a full `GameState` resource. |
| Act log | `GameState.story_flags_fired`, `story_log` | Flag id to phrame index; ordered log. Already a time-indexed record of story. |
| Inputs | `QuantumInstrumentInput.dispatch_ledger`, gate ledger | In memory only, not saved, not keyed to phrame. |
| Clock | `PhysicsConfig.PHRAME_SIM_DT`, `tests/test_shared_clock.py` | One `PHRAME_SIM_DT` per phrame, in both lanes. Sim time is a function of phrames run. |
| Determinism | `Core/Actions/ProbeActions.gd`, `Core/QuantumSubstrate/QuantumComputer.gd` | Measurement draws from Godot's global RNG. Replaying the same outcomes requires a seeded source whose state can be restored first. |
| Replay | `CampaignFixture.replaying` | Re-plays ancestors to start at a beat. |
| Staleness guard | `QuantumComputer.state_epoch` | Bumped on every ρ write; the batcher drops buffered frames older than it. |

## What is missing, sized

Sizes are S/M/L effort. Byte figures are **DARK** (not measured); the first
task of Stage 1 is to measure them.

| Gap | Size | Notes |
|---|---|---|
| **Input log keyed by phrame.** Every player action, plus rig verbs, as `{phrame, verb, args}`. | S–M | Extend the ledger idea: one append point shared by keyboard, mouse and rig lanes, so there is one rule. Must be saved with the keyframe it follows. |
| **Keyframe ring at a fixed cadence.** Full state for every biome, not only the active one. | M | ρ is dense: a biome with n qubits holds a 2ⁿ×2ⁿ complex matrix, so size grows as 4ⁿ per biome. Per-keyframe bytes: **DARK**. Cap by memory budget, thin older keyframes (keep every Nth) rather than dropping the oldest. |
| **Restore without clobbering the main save.** | M | Restore into the live farm from a keyframe, never writing `save_slot_N`/`autosave_N` until the player commits a branch. |
| **Lookahead invalidation on restore.** | S | Restoring writes ρ, which moves `state_epoch`; the batcher already discards older frames. Verify rather than add. Tested by `test_lookahead_follows_writes.py`. |
| **Observables over time** for the cascade view. | M | Sample per-biome scalars (e.g. purity, populations of the shown registers) every K phrames into the keyframe's sidecar. The clock probe (`lookahead_clock_probe.gd`) already samples offline. For the preview of a *future* branch this is only available after replay (see Stage 2). |
| **Quest and faction state in the snapshot.** | S–M | `QuestManager` and faction standings must serialise through `GameStateSerializer`; audit what is missing today. |
| **Story-flag reversal rule.** | S (rule), M (audit) | See below. |
| **Replay equals original.** | M | The [global RNG inventory](../../tests/test_rng_call_sites.py) classifies callers under `Core/`. Move sim-affecting draws to a seeded source isolated from cosmetic draws and restore its state with the keyframe. |
| **Two lanes agree.** | S | Rig and player lanes agree on the clock only since PR #68, so every replay claim is tested against both. |
| **New disk writer.** | S | `test_every_write_site_is_whitelisted` fails on any new `FileAccess.open(... WRITE)` outside `WRITE_WHITELIST`. Keyframes persisted to disk go through `SaveStore` if possible; otherwise `TimelineStore` is added to the whitelist consciously, with its write frequency stated. |

## Story flags: which revert

One rule: **a flag is a fact about a moment, so restoring a moment restores
exactly the flags fired at or before it.** `story_flags_fired` already stores
the phrame index, so "revert" is "drop entries with index > cut". There is no
list of exceptions. Consequences to accept knowingly:

- The campaign stays one timeline *per branch*. Branches are separate saves; a
  flag fired in one never leaks into another.
- Anything that lives outside `GameState` (itch/Steam-style achievements,
  tutorial-seen markers kept as player progress in `PlayerProgress`) is
  player-level, not world-level, and does not revert. If a flag turns out to
  gate something that must not repeat (a one-time reward), that is a bug in
  where the reward's state is stored, to be fixed by moving it into
  `GameState`, not by an exception in the timeline.

## Stage 1: record and look (size M)

New `TimelineStore` (Core/GameState), owner of the keyframe ring and input log.

1. Every `K` phrames (cadence a constant in `PhysicsConfig` or the store),
   capture a keyframe using the existing `GameStateSerializer` path, so a
   keyframe is a save in memory. Keep it in RAM; spill to disk only if the
   budget forces it.
2. Append inputs to the log at the single dispatch choke point, stamped with
   the current phrame.
3. `TimeBar` becomes a read-only scrubber. `_ticks_for()` answers from the
   ring; ticks sit at keyframes, story-flag marks at their phrame index, the
   "now" head tracks the live phrame. Dragging the head previews that moment's
   story flags and sampled observables. It does **not** change the live game.
   Zoom changes the phrame-per-pixel scale. `TimeBar` keeps its pure-`_draw()`,
   mouse-filter-IGNORE contract; the hit target is a sibling control, like
   `ClockSpeedRow`.
4. First: measure keyframe size, capture cost, and observable sampling cost.
   Report them; do not guess.

**Done when:** scrubbing shows true history; no write to any save; the
whitelist test passes.

## Stage 2: branch here (size L)

Before replaying inputs, give simulation draws a seeded RNG source and store its
state in each keyframe so replay can resume from the same point in the sequence.

"Branch here" at phrame N:

1. Load the nearest keyframe at or before N.
2. Replay the input log up to N using the normal dispatch path.
3. Pause. The player now plays new input.
4. Write a **new save slot**; the original save and ring are untouched. The
   log after N in the old line is kept as a ghost for comparison.
5. **Cascade view:** the old line's sampled observables are drawn behind the
   new line's as they diverge. Replay of the old inputs onto the new state is
   not needed: the divergence is shown by the two sampled series.

**Done when:** restore, replay and compare equals the original at phrame N on
every biome's ρ (within the engine's tolerance), in both lanes.

## Tests to plan

- `tests/test_shared_clock.py`: unchanged; extended to cover a restore.
- `tests/test_lookahead_follows_writes.py`: restore invalidates buffered frames.
- `tests/save_floor_smoke.gd`: keyframe serialise/deserialise round trip.
- **New** save/restore/replay-equals-original probe: run A phrames, keyframe at
  B, continue to C and record ρ; restore at B, replay the log to C, assert
  equal. Run on the rig lane and the player lane.
- `tests/test_rng_call_sites.py`: tracks which `Core/` files draw from the global
  RNG. For Stage 2, require all sim-affecting draws to use the restorable source.
- `test_every_write_site_is_whitelisted`: stays green.

## Risks

- **Memory.** Dense ρ across all biomes per keyframe. Mitigation: cadence and
  thinning; measure first (DARK until then).
- **Nondeterminism leaks** break replay silently. The probe above is the
  guard, and it comes before Stage 2 ships.
- **Save format drift.** A keyframe is only replayable on the build that made
  it; keyframes carry the save version and are discarded on mismatch, never
  migrated.
- **Cheating surface.** Branching is a save-scum; `docs/GAME_CODEX.md` has no
  stance. Open question below.

## Open questions for the owner

1. The RTS reference file: please add it to the repo or paste the relevant part.
2. Does branching cost anything (a resource, a limited number of rewinds), or is it free?
3. How far back may the player go: the whole run, or the keyframe ring window?
4. Should abandoned branches be kept as slots, or collapse into one "ghost" line?
