# Can `island_stops_asking` be met? (2026-12-28)

A measurement. No number, predicate, rule or story line was changed.

**Answer: yes, by one route only, and it is not the one the beat describes.**
Incorporating new words does not get there (the reading stayed at or below
0.074). Forgetting one word in the Atlas and incorporating it again, nine times,
does: 0.69, and the beat completes. On main the same pump gives the same curve.

The probe is [`tests/island_purity_probe.gd`](../../tests/island_purity_probe.gd):

    godot --headless --script tests/island_purity_probe.gd -- snapshot <save.tres>
    godot --headless --script tests/island_purity_probe.gd -- fixture island_stops_asking

It calls the functions the verbs call (the instrument's actions, the Atlas
forget, the paid skip). It does not press keys.

## What the predicate reads

- `soul_purity_gte` reads `Farm.faction_density.get_purity()`: Tr(ρ²) of one
  state over the 102 factions. It is one state for the whole farm. No biome and
  no register of a biome enters it.
- The beat opens on `village_identity`. It is then an active quest, scored every
  frame it runs, until it is met. It is not read at one moment.
- The score is `soft_gate(purity, 0.55, 0.1)` and the quest completes at 0.85,
  so **the purity really needed is 0.637**, not 0.55. At 0.564 the score was
  0.57. The gloss on the Arc page computes its target with a width of 0.05
  instead of 0.1 (`QuestManager.predicate_fire_target`), so it names 0.59 (read
  from the code, not read off a screen).

## What can move it

- ρ starts uniform (1/102 on the diagonal, nothing off it).
- One thing writes it in play: learning a pair that is not already known
  (`Farm.discover_icon`, `_pump_for_icon`). Each owner faction of the pair gets
  +0.1 of the diagonal weight, every other faction whose cloud holds either
  emoji gets +0.02, taken in proportion from the rest.
- **Nothing creates an off-diagonal entry.** `faction_kick_coherence` and
  `apply_icon_learned` have no caller in the game's scripts, and every reading
  here had exactly 0 off the diagonal. The 300 s decay only multiplies
  off-diagonal entries, so **it changes nothing**. The beat's "stand still five
  minutes and the fog files its claim", and the hint's "purity fades in ~5 min",
  do not happen.
- Incorporating a word already known consumes the ripened loop and pumps
  nothing.
- So the ceiling is set by how often one pair can be learned, and by how many
  factions share its two emoji. No Lindblad term of any biome enters. `K_TIE`
  and `TIE_FLOOR` (stage 1) are spring stiffnesses of the field drawing
  (`Core/Visualization/FieldForceLayout.gd`); nothing here reads them.

## Readings

Snapshots are the honest keyboard drive's shelf saves at the end of act 5 and
of act 6 (11 incorporations, 16 known words, 22 registers on screen). The
fixture is `start_at_beat island_stops_asking`. Both snapshots read alike.

| Route | act 5 / act 6 snapshot | fixture | main fixture |
|---|---|---|---|
| as loaded | 0.0735 | 0.0539 | 0.0539 |
| attend every plot, hold 20 sim-s | 0.0735 | 0.0539 | 0.0539 |
| strike every plot, hold 10 sim-s | 0.0735 | 0.0539 | 0.0539 |
| pause, 120 physics frames | 0.0735 | 0.0539 | 0.0539 |
| the past and back | 0.0735 | 0.0539 | dark (no past on main) |
| incorporate every new word on a register | 0.053 to 0.074 | 0.026 to 0.061 | 0.028 to 0.043 |
| one Cull of a neighbour, then hold 10 sim-s (run after the loop) | unchanged at 0.961 | refused (not affordable) | dark (probe cannot call it) |
| hold after the loop, 20 sim-s | 0.961 | 0.961 | 0.961 |

The waits are short because the reading is flat: nothing in them writes ρ.

Forget one word (Atlas, Lexicon page, Q), track it, let it ripen, incorporate
(Icon F, R), and repeat. The word is 🐺🦌 (two factions share its emoji):

| Round | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| purity, act 5 snapshot | 0.056 | 0.079 | 0.122 | 0.181 | 0.256 | 0.346 | 0.449 | 0.564 | 0.691 | 0.828 | 0.961 |
| purity, fixture | 0.046 | 0.070 | 0.116 | 0.179 | 0.257 | 0.349 | 0.455 | 0.571 | 0.699 | 0.838 | 0.961 |

The quest completed in round 9 (act 5 and fixture). Each round needed one
ripening: 0 to 10 sim-s on the snapshots, 70 to 130 sim-s on the fixture, in
steps of 10, stepping that biome alone. A wait that passed 300 sim-s without
ripening added nothing and was tried again the next round (the act 6 run lost
round 9 that way and completed in round 10).

Where thirty relearns of one word level off (no ripening waited for; the
highest of the branch runs, which differ only in the third decimal):

| Word | 🐺🦌 | 💨🔨 | 🪵🪓 | 🦅🐇 | 🦅🩸 | ⚜👥 | ☀🌙 | 💧🌊 | 🫧🌿 | 🔥❄ | 💰⚙ |
|---|---|---|---|---|---|---|---|---|---|---|---|
| limit | 0.961 | 0.887 | 0.887 | 0.887 | 0.790 | 0.555 | 0.549 | 0.257 | 0.213 | 0.156 | 0.058 |

Five of these pass 0.637.

## Main at 3cbd2eff

Run from a `git archive` export, from the same fixture. The bar, the width, the
pump, its rates and every faction's cloud are the same as on this branch
(`factions.json` differs only in `name_icon` and the governed places). The
forget and relearn route raises the reading along the same curve. In that run
about every other ripening did not finish inside 300 sim-s, so it stood at 0.476
after fourteen rounds; thirty relearns without waiting read 0.961. **So the
purity was reachable on main.** Whether main's quest then completes is dark: on
main the beat's quest had to be accepted and the probe did not accept it. Main's
drive snapshots were not used.

## Also seen

After a Cull on the Blood Ledger through `action_cull`, the paid skip printed
`[Stepper] BloodLedger: engine dim 16 != qc dim 8 ... step skipped` for every
step, in two of the probe's runs and not in the others. That biome does not
evolve while it prints. It was not reproduced by keys and was not fixed.

## Options for the owner

1. **Say the route, change nothing else.** One hint line. Cost: the story then
   teaches forgetting a word to learn it again nine times, and "stay yourself
   ... keep taking" still promises a fade that does not happen.
2. **A completed ripening pumps, known word or not.** This is the orbit the
   beat's text describes, with no Atlas step: the same curve, so nine ripenings
   of one word. Cost: a rule change in the incorporation path; `faction_density`
   also prices market contracts, so repeated harvests would move prices (not
   measured). The fade stays absent unless option 3 goes with it.
3. **Make the fade real**: the decay draws the diagonal toward uniform too.
   Without option 2 this only makes the beat harder. Cost: a change in the
   native engine and a new build for every platform; identity bands and market
   affinity would fall while the player stands still; tau 300 s against a
   ripening of up to 130 s is not measured.

Lowering the bar alone is not on the list: without forgetting, the reading moves
between 0.026 and 0.074 and goes down as often as up, so no bar in that range
would mean a life lived on purpose.
