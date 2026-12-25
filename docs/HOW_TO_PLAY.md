# How to Play SpaceWheat

SpaceWheat is a keyboard-first quantum farming game. Every field is a real
density matrix; planting, measuring, and harvesting are state preparation,
Born-rule collapse, and getting paid for what you learned. This page is the
first ten minutes; the full control grammar lives in
[UI/Core/KEYBOARD_GRAMMAR.md](../UI/Core/KEYBOARD_GRAMMAR.md) and the frame
reference in [docs/design/ARCHETYPE_FRAMES.md](design/ARCHETYPE_FRAMES.md).

## The first sixty seconds

You wake in **The Demos** — your own people, wheat and folk — wearing the **Captain** hat (the default —
that's the `0` key). A toast names the doors; the Hearth Keepers have left
you a chain of small asks; the first is to Chart the Forest from home.

1. Pick a plot: `G H J K L ;` (left to right) — or just tap it. **With a mouse or
   touch, the first tap on a plot only selects it; tapping the selected plot again
   does the recommended thing** (Attend, Strike or Gather — the pointer needs
   no hat; the chips name which). Keep tapping the same plot to walk the loop; tap a different plot to
   move the selection.
2. On the Captain, **F** attends — mount an expedition (costs 🍞: breaking bread opens
   doors). The register binds and its bubble wakes. (Tap the selected,
   unattended plot again to do the same.)
3. Wear the Ace (`9`) and **R** strikes — Born's rule picks an answer and the state collapses.
   The game's one irreversible act, a social encounter that costs 👥. The
   answer is *banked* on the plot and priced right then: the surprisal of
   the outcome, −kT·log p. Rare answers pay more, because you learned more;
   a certain answer pays the floor. The probe stays, so once the state has
   spread back out you can strike again and bank another. (Tapping the selected live
   bubble does the same.)
4. Back on the Captain (`0`), **Q** gathers (one flat 🧺) — pays out everything banked on the plot,
   and the plot goes back to fog. Attend it again before the next strike.
   (Tapping the selected struck bubble does the same.)
5. On the Ace, **E** pauses time (and on menu surfaces, E is "tell me more"); **F**
   plays a paused world on, and with time running it fast-forwards (1🍞): let the
   odds spin. **Q** plays back what you saw, free.
6. The **Deals** page (step to it with `.`) is the quest board: market offers to
   accept, and your active commitments. The lessons sit on the Arc page with the story, each
   in the place it happens; each takes itself on, teaches one mechanic, and its
   bar fills as the live state approaches the ask. The bar is the teacher.

That's the core loop. Everything else in the game is a deepening of it.

## The verb grammar (QERF)

Four verbs, same directions on every surface:

- **Q** — screw out: less, remove, retreat, gather, fuse.
- **E** — inspect: read the state or open detail (on the Ace it pauses time).
  **E is the universal "tell me more"** — press it on plots, offers,
  factions, bridges, anything.
- **R** — screw in: more, add, advance, strike, span.
- **F** — play + flatten: close what E opened, advance time. On the Captain,
  **F attends** a plot (1🍞) and **Shift+F attends every unattended plot in the
  country**; **hold Shift+Q to reap the season** — every plot settles and pays at
  once, the state is spent, and the round ends (costs 🍼). On the Ace, **F**
  plays: with time running it fast-forwards.

## The eight hats (number row 4–0, then backquote)

| Key | Hat | What it does |
|-----|-----|--------------|
| 4 | **Icon** | The vocabulary hat — **the story runs on it** (see Berries below). Mode **1** is inject: **F tracks** a plot's walk (⌖), **R incorporates** it when ripe. Mode **2** is the mirror 🪞 (see What Turns). Growing and culling icons is the Captain's shaping mode. |
| 5 | **Merchant** | Channels with the Bath (wet country only), issued by the biome's native faction. 1/2/3 picks the kind — thermal / dephase / damp. Q exports, E reads the order book (the price Deals quotes), R imports, **F settles**. Held channels show on Deals. |
| 6 | **Druid** | Rotations + Hadamard (E); 1/2/3 pick the X/Y/Z axis. |
| 7 | **Operator** | Gate building: Bell, CNOT, CZ, SWAP, GHZ. Mode **2** is the compass 🧭 (see What Turns). |
| 8 | **Spark** | One-shot Lindblad jolt — wet country only (chips grey on closed ground); the kick that can *re-purify*. **E** reads the gauge. Mode 2 (🌉): Majorana bridges — never sealed. |
| 9 | **Ace** | Time and strike: **Q** plays back what you saw (free), **E** pauses (again to play on), **R** strikes (banks; strike again when it spreads; Shift+R strikes all marked), **F** plays — with time running it fast-forwards (1🍞). |
| 0 | **Captain** | The default hat. Mode **1** tends: **F** attends (1🍞), **Q** gathers the bank (🧺; an attended plot is let go, a probe the chart holds is paid and stays), **E** goes up a graph, **R** charts the icon under the cursor (opens the graph inside it); Shift+Q gathers all marked, Shift+F attends every unattended plot, hold Shift+Q reaps the season. Mode **2** shapes the world: **Q** culls the icon under the cursor and everything inside it (the Trim price), **E** goes up, **R** grows an icon (the Add Icon price), **F** attends. |
| `` ` `` | **The Demos** | No verbs: the hat that reads the world. |

Re-press the active hat to fall back to the Captain. `Tab` cycles hats (not modes).
Keys `1`/`2`/`3` pick a hat's sub-mode. `Shift` + Q/E/R applies the verb to
every valid plot.

## What Turns — the mirror and the compass

A ripe loop comes home on the Bloch sphere with its spinor sign reversed.
Nothing local can see that. **Icon `4`, key `2` (🪞):** pick a traveler, **R**
marks a *different* plot stay-home, key `1` **F** tracks the traveler, wait
until ripe (**do not Incorporate first**), key `2` **E** compares. A ripe
traveler against a stay-home reads **−1**.

**Operator `7`, key `2` (🧭):** **E** reads the loop card (β₁, Wilson
products, frozen lifts), **R** turns a plot's convention (fences flip; every
closed loop holds), **Q** combs the tree flat, **F** scrambles. What a turn
can change was never physics.

## Contracts and teachings — how the early story moves

The early acts advance on **kept contracts**: accept a delivery on the board
(step to the **Deals** page), gather fresh, claim it on the same page.
Every kept contract raises that faction's standing — and standing is the
early game's whole ladder: factions **teach** you their words when they
count you reliable (finishing a teaching quest IS the lesson), taught
words **plant** (Icon-hat R on an empty plot authors the biome's
Hamiltonian), and a faction that trusts you **pays better** (the ⭐ bonus on
its board rows). The objective portal (top-right) always names the one live
task and the next door behind it; tap it for the Arc.

Market prices are live. Each second the board reprices every offer from the
biome's state, so an ask rises (▲) and falls (▼) while you watch: the rarer
the good is right now, the more it asks. **F** locks the selected offer's
price for 60 seconds of play without accepting it (three locks at once,
free; the clock stops while time is paused). The locked row shows the time
left and where the live price has gone. **R** accepts at whatever price the
row shows. Trades (the rescue stalls) have a fixed table price and never move.
On open (wet) ground the Market also offers **channels**: the Merchant's
import and export contracts on each free register, priced the same way and
lockable. A channel you sign runs on Deals until you close it (**Q**,
then **F**), which is free.

## Berries — tracking and incorporation

Act 1 (*The Village*) teaches incorporation in *First Breath*. Pick a plot
(`G H J K L ;`), put on the Icon hat (`4`), and press **F** to track its walk
(⌖). Let time run. On the Ace, F fast-forwards a running world. When the loop **ripens**, press
the Icon-hat **R** chip, *Incorporate*, to consume the berry and add its word
to your vocabulary.

Your payout vocabulary includes your home biome's words and the words you've
incorporated. Strike a glowing plot with a known word for **×4**. A faintly
highlighted plot that only shares an emoji pays **×2**. The Arc page
shows which biomes and berry counts the story asks for.

Three things the impatient learn the hard way: loops only ripen while **time
flows** (on the Ace, E pauses the world and F plays it on — the ⏸/▶ toast tells you which);
you can track **several plots at once** — they ripen together, then R
harvests them one after another; and **`=` doubles the active biome's clock**
(up to 256×, `-` slows it back) — a farmer who speeds the clock ripens a loop
in a few beats instead of a season.

## Looking back

The Ace's **Q** plays the record backward and **F** plays it forward again;
press the same one again to go faster, and **E** holds. The bar along the top
is the same record: drag it. The marks on it are story beats and your strikes.

While you are back the world holds still and nothing can be changed. A plot you
had not attended at that moment, and a place you were not looking at, are dark. **F** plays forward until you are
at the present again, or drag the bar to its right end. The record is not saved:
after a load it starts again.

Behind each orb runs its vine: where it has been, thick when it leaned north,
dark where nobody watched, marked where you struck. Back (**Q**) and the time bar
carry you down the vines; Play (**F**) brings you back to now.
The Ace's time page lists the story and strike marks over the field, so the vines
show behind the list.

## The pages

**`.`** steps forward through the pages of the hat you wear and **`,`** steps
back; the farm is one stop on the walk, and the arrows **‹ ›** on the bottom row
and on each page do the same. Arc, Deals and Guide are on every hat; wearing
another hat adds its own.

- **Deals** — offers, contracts, the tutorial chain. Press **E** on any offer to
  read the faction's *resonance* with this biome — which axiom sings, which
  grates, and how they sit with who *you* are becoming.
- **Icon hat** — the vocabulary atlas: the icons you know, and the ones you've seen.
- **Druid** — the microscope and the density matrix. **Captain** — the network
  view and the maps.
- **Demos** — the affinity hypercube: the world's factions plotted on their
  alignment axes — where *you* sit among them, read back as physics.
- **Guide** — an in-game version of all of this, plus the glossary (twenty
  canonical terms) and a list of experiments to try.
- **Z / ESC** — system menu: save, load, new run. The Save page also lists a
  story save for each story beat of this run; load one to go back to it.
- **F12** — postcard: captures the view with the physics watermark in the
  pixels and a certificate JSON beside it. The toast names the real folder path.

## Navigation

`T Y U I O P` — the icons of the graph above you; one moves you to that place if it is charted (or tap a biome's labelled orb on the field's
left rail). `G H J K L ;` — plots (the game starts with none picked; G or a tap picks
one). `'` — let go of the selection; `Shift+'` — select all plots.

## Where it goes from here

Wake the forest and the story takes over: loops that remember (ripeness is
Berry phase), depths that never move (the spectrum), a chain that protects
its ends, braids that care about order — and after the story's door opens,
the **wet country**, where the Bath drinks phase and looking becomes the
only way to keep. (The two post-game campaigns are still in development.) Ripe qubits teach you words; words make you somebody
(watch your purity resolve on the Demos' Eigenstate page); being somebody changes how
every faction treats you.

If a claim in the game sounds too good to be physics, check
[docs/FOR_PHYSICISTS.md](FOR_PHYSICISTS.md) — every concept is graded
exact / faithful / suggestive, and the tests are one command away.
