# Known Issues

A published, honest list of what's open, instead of a growing internal
backlog nobody outside the repo reads. This is the right shape for an
Early-Access-style release: ship with a stated roadmap, not silence.

Sourced from `docs/history/2026-08-10_PLAYTEST_SWEEP.md`, `docs/design/MOUSE_PARITY_AUDIT.md`,
`docs/history/2026-07-29_SLOP_PATROL.md`, `docs/history/2026-08-04_CAMPAIGN_STATE.md`, and
`docs/performance/PROFILE_2026-08-16.md`. Each item links back to its source
doc for full context.

## Player-facing

- **The post-game is unfinished.** *What Fades* and *The Loom* open after the
  Demos ending and are playable in part; expect rough edges and acts that do
  not close yet. The game says so at the ending and in the campaign headers.

- **Two beats write a gate width that is not read.** The Mill Runs (`mill_wakes`,
  Village 💨 ≥ 0.12) and `lantern_teaching` (Lanternfall 🪔 ≥ 0.55) each write
  `width: 0.02`, but a population gate is scored at width 0.05, so they complete at
  0.163 and 0.593. At the written width they would complete at 0.137 and 0.567.
  Which one is wanted is a pacing decision that has not been made.
- **Stay Yourself (`island_stops_asking`): the only route shown to meet it is
  forgetting a word and learning it again.** The quest needs purity Tr(ρ²) of
  0.637 (the beat says 0.55; the gloss names 0.64). Forgetting one word in the
  Atlas and incorporating it again nine times completes it. The hint's route,
  words from one faction, reads 0.254 at most for a named faction (the 0.505 at
  7 words and 0.656 at 8 recorded earlier left out the +0.02 every learn pays
  other factions). New words on the loaded registers read 0.074 or below.
  Collecting many unowned words from places and their insides is not ruled out
  and not shown. The 300 s decay changes nothing, so the fade the beat describes
  does not happen. Main has the same pump and bar. It is a side beat: the ending
  does not wait on it, and no number was changed. Measurements and the owner's
  options: `docs/history/2026-12-28-island-stops-asking-reach.md`.
- **Three open places do not dissipate.** ZenoLatch, ShrineOfAshes and
  NullingChamber are marked `regime: open` and carry `atom_components`, but each
  builds no Lindblad operators and logs "is OPEN with atom_components but zero
  Lindblad operators built" when it loads. Each seats one register, and every
  static jump in its data has an end that register does not hold, so none is
  built. Loaded on a fresh game and skipped 200 phrames, this tree and main
  (3cbd2eff) print the line for all three and read the same, unchanged:

  | Place | Register | Purity, step 0 and 200 | Populations, step 0 and 200 |
  |---|---|---|---|
  | ZenoLatch | 🪔/📯 | 1.000000, 1.000000 | 0.4380/0.5620, 0.4380/0.5620 |
  | ShrineOfAshes | 💀/⚱ | 1.000000, 1.000000 | 1.0000/0.0000, 1.0000/0.0000 |
  | NullingChamber | 🔭/📍 | 0.999550, 0.999550 | 0.0002/0.9998, 0.0002/0.9998 |

  ShrineOfAshes' one gated jump (💀→⚱, gated on ⚱) does have both ends, but its
  gate reads 0 in that state. So the drain and dark-state behaviour these places'
  descriptions tell of does not happen at load. Which registers they should seat,
  or what their data should say, is undecided; no physics was changed.

  A second run in review added three readings, the same on both trees. Once ⚱
  holds population (a 1.0 rad ry kick), ShrineOfAshes' gated jump does work:
  purity falls from 1.000000 to 0.931166 over 200 phrames and ⚱ grows from
  0.2298 to 0.2775. NullingChamber's populations stay at 0.2300/0.7700 after
  the same kick, so its Hamiltonian does not move them either. And five more
  open places in `biomes.json` print the same line with zero operators:
  WheelOfHours, LaserGlint, TwofacedTide, BrittleDawn and MothGarden. The
  campaign seats none of those five, so three is the count for the campaign's
  world and eight of the ten open places is the count for the data.
- **Three action chips read fully silent**: spark.R (act 6), operator.F
  (act 7), druid.F (act 8). Not yet confirmed real vs. a phantom (see the
  project's own precedent for that diagnosis in `docs/design/PRE_LAUNCH_GAPS.md`) —
  `docs/design/MOUSE_PARITY_AUDIT.md`, Wave 15.
- **Mouse-vs-keyboard refusal/toast text parity** is now one automated check,
  `tests/test_key_click_refusal_parity.py`: every gameplay action key at the
  Act 0 opening and the Act 4 hub, by key and by a real click on its chip.
  Three click paths that spoke differently from their keys were fixed at the
  shared authority (disabled verb chips, the ⏸ Pause / ▶ Play chips, the
  fractal descend/ascend portals). The first live run of the check was not
  possible on the machine that wrote it, so its verdict comes from CI —
  `docs/design/MOUSE_PARITY_AUDIT.md`, "Key/click words".
- **Arc-offer queueing at the Act-4 fork** buries 4 quest offers behind one
  banner line, 12 pages deep — `docs/history/2026-08-10_PLAYTEST_SWEEP.md`.
- **Hat-key toggles (number row) have no visual affordance** for which hat
  is currently worn — a deliberate, still-open design question, not a bug —
  `docs/history/2026-08-10_PLAYTEST_SWEEP.md`.

Closed 2026-08-13. The Act-7 purity gate gained a live gloss, an objective banner, and an Icon spotlight.
[Playtest sweep, Closed after this sweep](history/2026-08-10_PLAYTEST_SWEEP.md#closed-after-this-sweep-do-not-rebuild)

## Performance

- **The A2 frame-time target is not yet met.** p95 is 38.5ms against a
  <33ms target (worst-frame 63ms and 1%-low 22.4fps already clear their
  targets). Most of the remaining hitch time is still uninstrumented —
  this needs deeper profiling attribution before another fix attempt, not
  guessing. Don't advertise a specific late-game frame rate until this
  closes — `docs/performance/PROFILE_2026-08-16.md`.

## Web export

- **One rebuild-and-gate cycle is owed against current HEAD.** The two
  2026-08-14/15 web blockers (isolation-loader silence, Emscripten toolchain
  mismatch) are fixed and were verified twice in real Chromium, but a later
  same-day commit (`a8986d0`) touched native C++ again ("Web stays sync" per
  its own message — the change is desktop-only) without rebuilding the
  committed wasm. CI now runs `build-all-platforms.sh --web-only --clean` on
  every push touching `native/**`, so this should self-heal going forward —
  see `docs/release/WEB_DOOR.md` for full detail.

## Design questions (not bugs, need an owner decision)

- **`FarmEconomy.preflight_gate`/`commit_gate`** (and their `EconomyConstants`
  twins) have zero gameplay callers — gates are currently honestly free.
  Whether they should cost anything is a balance decision, not a bug —
  `docs/history/2026-07-29_SLOP_PATROL.md` knot #38.
- **`docs/design/STATE_VECTOR_PLAN.md`** (replacing the closed-system density matrix
  ρ with a pure state `|ψ⟩` behind a `QuantumState` interface) is fully
  scoped, five-stage migration planned, zero code written. No player-facing
  payoff on its own — owner call on whether/when to start it.

Closed 2026-08-17. The Game Codex documents how Standing affects prices through `PriceModel`.
[Game Codex, Elegance / architecture item 6](GAME_CODEX.md#8-open-questions-for-a-fresh-reviewer-elegance--fun)

## Technical debt (dev-facing, low live risk)

- **Four dead, unreferenced GDScript test harnesses** (`SimplifiedQuestBoardTest.gd`
  and siblings) reimplement the same "quest completion nukes the pool" check.
  Safe to delete once the live-coverage question is confirmed —
  `docs/history/2026-07-29_SLOP_PATROL.md` knot #31.
- **Two unmerged native-engine proposals in `llm_inbox/`** independently
  redefine the same math (`AxialField`/`FactionField`/`IconEdge`) two
  incompatible ways. Unbuilt, not live — flagged for whoever picks either
  seed up — `docs/history/2026-07-29_SLOP_PATROL.md` knot #36.

Closed 2026-12-07. The unused executor API was removed (knot #27), and
`rig_bubble_state` reads the plot's measured state (knot #40).
[Slop Patrol, 2026-07-29](history/2026-07-29_SLOP_PATROL.md)

## Test-suite gap found during this pass

- ~~**`tests/test_field_shows_the_right_country.py::test_the_endgame_checkpoints_are_not_all_the_same_state`
  fails on any fresh clone**, including CI, because its two required fixtures
  (`🍄/🧪/checkpoints/endrun_act7.json`, `endrun_act8.json`) are gitignored
  ... Needs one of: (a) a real Godot campaign run to Act 7 and Act 8 to
  regenerate the two fixtures ..., or (b) a skip guard on the test.~~
  **Superseded 2026-10-17 — the claim below no longer stands.** That
  "real headless campaign" ran `act3_5_drive.py` with `RIG_UNLOCK_ALL=1`
  (progressive disclosure bypassed) and resource injection ON, on the
  pre-restructure story graph; it proved the flags could be reached by a
  driver that skipped the economy, not that the campaign plays. The banked
  `endrun_act7/act8/ending` saves are deleted. Late-game states now come from
  spec-built `start_at_beat` fixtures (`Core/Campaign/CampaignFixture.gd`,
  `tests/test_campaign_fixtures.py`, `tests/test_campaign_checkpoints.py`),
  and the honest, player-parity drive
  (`🍄/🧪/honest_opening.py`, `tests/test_honest_opening.py`,
  `tests/test_honest_campaign.py`), which plays a fresh game by keys alone to
  `island_free`. It does not cover the milk arc, four of the five village
  paths, or postgame. `island_stops_asking` is not met on its road (see
  Player-facing above).
  ~~**Fixed 2026-08-16**: (a) happened. `🍄/🧪/act3_5_drive.py`'s `ACT35_ENDGAME=1`
  block drives a real headless campaign from a fresh boot through
  `the_door_stays_open`; two bugs blocked it from ever reaching Act 8 before
  this pass — `discover_target()` always retried the same un-cullable biome
  (`TheDemos`) instead of trying the next candidate, permanently starving
  ShrineOfAshes/NullingChamber discovery (and everything chained behind
  them: `the_basin` → `the_chain_tested` → `hiding_in_the_light` →
  `the_rite` → `the_door_stays_open`); and no code path banked the fixtures
  at all. Both fixed (commit `7e09958`); the driver now banks
  `endrun_act7`/`endrun_act8` itself the moment each one's required flags go
  live. The two fixtures are minted from that real run and committed
  (commit `f43a4f0`), with a `.gitignore` exception carved out for just
  those two files, mirroring the `native/bin/` pattern — everything else
  under `🍄/🧪/checkpoints/` stays ignored as re-mintable runtime output.
  `python3 -m pytest tests/ -q` now reads 298 passed, 0 failed, 17 skipped.~~
- **Fixed during this pass**: 11 files across `🍄/` hardcoded the original
  developer's absolute machine path (`/home/primearchitect/ws/SpaceWheat/...`)
  instead of deriving it from the script's own location — silently breaking
  `player_seat.py`, `mouse_seat.py`, `mint_checkpoint.py`, and 8 other rig
  scripts for anyone checked out anywhere else. Found because it broke
  `tests/test_mouse_seat_contract.py` in this sandbox; all 11 now resolve
  their root via `Path(__file__).resolve()` (or the bash equivalent). See
  `docs/history/2026-07-29_SLOP_PATROL.md`, which already flagged this as a known
  portability gap.

## Test suite baseline (2026-11-29)

The Linux audit on Godot 4.6.2 with `SW_SKIP_LONG=1` left 73 entries in
`tests/known_failures.txt`. Each entry records why the test still fails.
CI runs these tests as non-strict xfails. Remove an entry when the test
reports XPASS or pytest no longer collects it. Failures outside the list
fail the suite. Never add an entry for a new failure.
