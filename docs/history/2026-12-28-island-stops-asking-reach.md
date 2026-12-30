# Can `island_stops_asking` be met? (2026-12-28)

A measurement. No number, predicate, rule or story line was changed.

**Answer: yes. One route is shown to work, and it is not the one the beat
describes.** Forgetting one word in the Atlas and incorporating it again, nine
times, reads 0.69 and completes the beat. On main the same pump gives the same
curve.

- The route the hint names, words from one faction, does not get there for any
  named faction (0.254 at most).
- Incorporating the new words on the registers of the places then loaded does not
  either (0.074 or below).
- **One route is not ruled out**: collecting many words that no faction claims
  (`orphaned_icons`) out of places and their insides. Whether a player can do it
  in play is dark (see "Which words", below).

The probe is [`tests/island_purity_probe.gd`](../../tests/island_purity_probe.gd):

    godot --headless --script tests/island_purity_probe.gd -- snapshot <save.tres>
    godot --headless --script tests/island_purity_probe.gd -- fixture island_stops_asking
    godot --headless --script tests/island_purity_probe.gd -- words <save.tres or beat>
    godot --headless --script tests/island_purity_probe.gd -- reach <save.tres or beat>

The first two call the functions the verbs call (the instrument's actions, the
Atlas forget, the paid skip). `words` and `reach` learn words through
`Farm.discover_icon` alone, without ripening, paying or charting. None presses
keys.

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
  (`Farm.discover_icon`, `_pump_for_icon`): a verb or a story deal's reward.
  Each owner faction of the pair gets +0.1 of the diagonal weight; every faction
  whose cloud holds either emoji, except the first owner, gets +0.02; each is
  taken in proportion from the rest. A pair whose north is already in a known
  word is refused.
- **Nothing creates an off-diagonal entry.** `faction_kick_coherence` and
  `apply_icon_learned` have no caller in the game's scripts, and every reading
  here had exactly 0 off the diagonal. The 300 s decay only multiplies
  off-diagonal entries, so **it changes nothing**. The beat's "stand still five
  minutes and the fog files its claim", and the hint's "purity fades in ~5 min",
  do not happen.
- Incorporating a word already known consumes the ripened loop and pumps
  nothing.
- So the ceiling is set by which pairs can be learned, how often, and how many
  factions share their emoji. No Lindblad term of any biome enters. `K_TIE`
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
| incorporate every new word on a register | 0.053 to 0.074 | 0.028 to 0.061 | 0.028 to 0.043 |
| one Cull of a neighbour, then hold 10 sim-s (run after the loop) | unchanged at 0.961 | unchanged at 0.961 (one earlier run could not afford the Cull) | dark (probe cannot call it) |
| hold after the loop, 20 sim-s | 0.961 | 0.961 | 0.961 |

The waits are short because the reading is flat: nothing in them writes ρ.

Forget one word (Atlas, Lexicon page, Q), track it, let it ripen, incorporate
(Icon F, R), and repeat. The word is 🐺🦌 (two factions share its emoji):

| Round | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| purity, act 5 snapshot | 0.056 | 0.079 | 0.122 | 0.181 | 0.256 | 0.346 | 0.449 | 0.564 | 0.691 | 0.828 | 0.961 |
| purity, fixture | 0.047 | 0.070 | 0.116 | 0.179 | 0.257 | 0.349 | 0.455 | 0.571 | 0.699 | 0.838 | 0.961 |

The quest completed in round 9 (act 5 and fixture). Each round needed one
ripening: 0 to 20 sim-s on the snapshots, 70 to 240 sim-s on the fixture, in
steps of 10, stepping that biome alone; it varies between runs. A wait that
passed 300 sim-s without ripening added nothing and was tried again the next
round (one act 6 run lost round 9 that way and completed in round 10).

Where thirty relearns of one word level off (no ripening waited for; the
highest of the branch runs, which differ only in the third decimal):

| Word | 🐺🦌 | 💨🔨 | 🪵🪓 | 🦅🐇 | 🦅🩸 | ⚜👥 | ☀🌙 | 💧🌊 | 🫧🌿 | 🔥❄ | 💰⚙ |
|---|---|---|---|---|---|---|---|---|---|---|---|
| limit | 0.961 | 0.887 | 0.887 | 0.887 | 0.790 | 0.555 | 0.549 | 0.257 | 0.213 | 0.156 | 0.058 |

Five of these pass 0.637.

## Which words

The quest needs 0.637. The act 5 and act 6 snapshots read alike.

**Story deals.** Eight words are taught as quest rewards (market contracts teach
none). On the snapshots seven are refused (known, or the north is taken) and the
eighth reads 0.071. On the fixture four are learned and it ends at 0.051. From a
uniform state with no words, all eight read 0.050, and never above 0.067.

**One faction's words.** Every word the faction owns, whether or not it can be
found anywhere, learned on an empty signature from the loaded state and from
uniform. Factions with up to eight words were searched over every set the north
rule allows (one order per set). The best named factions:

| Faction | Words | Best |
|---|---|---|
| Volcanic Foundry | 8 | 0.254 |
| Millwright's Union | 4 | 0.136 to 0.205 |
| Hearth Keepers | 6 | 0.182 to 0.191 |
| Carrion Throne | 4 | 0.181 |

**The figures recorded before.** This list said one faction's words read 0.505 at
7 words and 0.656 at 8, and that the largest faction owns 8. Those are the
owner's +0.1 alone (the probe prints the same series as `OWNER_PUMP_ONLY`). Every
learn also pays +0.02 to each other faction that shares an emoji, which takes
weight back from the owner. With that, the 8-word faction reads 0.248 even with
the north rule switched off. No verb pumps the owner alone, so 0.656 is not
reachable that way. "8" is the most among named factions.

**The unowned words.** `orphaned_icons` is one of the 102 factions and owns 103
words. A greedy search of them on an empty signature reads 0.93 (0.96 on the
fixture) with twelve words; a greedy over all words reads 0.93 to 0.96 from the
loaded state (from uniform the same greedy sticks at 0.154, so it is a weak
search). The words alone are therefore no limit. What limits them is finding
them. `reach` builds all eleven authored places, materializes every inside to the
depth cap, and searches the unowned words offered, on the signature as held:

| | act 5 / act 6 snapshot | fixture |
|---|---|---|
| unowned words offered anywhere | 34 | 37 |
| as if every inside were open | 0.723 | 0.852 |
| after learning the seed words that open the chosen insides | 0.237 | 0.386 |

The first row is above the bar but leaves out the cost of opening the insides,
and each inside opens only when its seed word is incorporated, which pays other
factions and takes norths. The second row counts that, in one order (all seeds
first), with one choice of seeds, by a greedy. It is not an upper bound. So
**whether a player can reach 0.637 with new words is dark**: a better choice or
order may pass it. Not measured either way: which of the eleven places are open
at this beat, the price of each inside, the cap of six charted insides, and
ripening. Nothing here was charted or ripened by a verb.

Both rows also move with what the lexicon already holds. An inside takes its
neighbour words from every pair registered there, up to a cap, so words
registered earlier change what it offers. The same search, run in one process
after the `words` searches, read 0.631 and 0.182 on the snapshots (under the
bar) and 0.826 and 0.368 on the fixture. That those searches registering new
pairs is the cause is read from the code; no run isolated it. The table is from
`reach` run alone.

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

1. **Say the route, change nothing else.** One hint line, replacing "take words
   from ONE faction", which does not work. Cost: the story then teaches
   forgetting a word to learn it again nine times, and "stay yourself ... keep
   taking" still promises a fade that does not happen.
2. **A completed ripening pumps, known word or not.** This is the orbit the
   beat's text describes, with no Atlas step: the same curve, so nine ripenings
   of one word. Cost: a rule change in the incorporation path; `faction_density`
   also prices market contracts, so repeated harvests would move prices (not
   measured). The fade stays absent unless option 3 goes with it.
3. **Make the fade real**: the decay draws the diagonal toward uniform too.
   Without option 2 this only makes the beat harder. Cost: a change in the
   native engine and a new build for every platform; identity bands and market
   affinity would fall while the player stands still; tau 300 s against a
   ripening of up to 240 s is not measured.

Lowering the bar alone is not on the list: what new words read depends on which
are picked and in what order, from 0.03 on the loaded registers to 0.39 in the
search above, and it goes down as often as up.
