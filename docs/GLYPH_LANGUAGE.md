# The glyph language, in SpaceWheat

**Status:** live doc. It describes `Core/Story/GlyphLanguage.gd` and
`Core/Story/FactionChatter.gd` as they are now. It is also **SpaceWheat's proposal back
to Semantica** (§11): verbs, scope tags, dark pairs, ties, and a rule for when to speak,
worked out here against a real emoji world for the Semantica team to adopt. The grammar
comes from Luke's glyph language (v0.1 to v0.4, 2026-11-08/09; upstream: The
Broadcast's `docs/GLYPH-LANGUAGE.md` @ `79645fb4cf32`, which Semantica3's
`S3_SCOPED_LANGUAGE.md` points to). Luke's rulings are in §10, and the experiments
behind §8's rules are in `docs/history/2026-11-10_GLYPH_CHATTER_EXPERIMENTS.md`.

The one-line version: **an emoji is a pole of a qubit, a ket is a statement, a bra is
a question, nesting is conditioning, and nothing means anything until a scope has
declared the space.**

SpaceWheat doesn't need an analogy for this. A biome *is* a declared space: a
`QuantumComputer` holding a real density matrix ρ over qubits whose two poles are named
emoji (`icons.json` `pole_0` / `pole_1`). Everywhere else the language has to argue
that its glyphs point at a Bloch sphere. Here the sphere is being simulated.

Rendering a sentence never measures or changes a state. `GlyphLanguage.gd` is pure and
takes its random draws from the caller, so it can't break that rule.

---

## 1. The scope rule: three kinds of scope (a fourth, `ledger/`, is §15)

| Scope | Example | Its registers |
|---|---|---|
| biome | `spacewheat/Village@7fc7` | the biome's qubits, in qubit order |
| faction | `faction/Swift Herd@9985` | the faction's signature icons, wherever in the world they live |
| product | `spacewheat/BioticFlux⊗StarterForest@408a` | two biomes read together (upstream §19) |

**The `@tag` is the scope's version:** the first four hex digits of SHA-256 over its
ordered pole pairs, written `north/south` and joined by commas, after normalisation (§5).
Village's `🔥/❄,👥/🍞,⚙/💨` hashes to `4ed9`. Add or trim an icon and the tag changes, so
a biome's dialect visibly shifts with its vocabulary. The pytest recomputes tags with
`hashlib`.

Sharing a glyph is not a mapping. Cross-scope juxtaposition is undefined, except in a
product scope, which exists to declare it. A faction scope is a declared bundle of
registers drawn from many biomes, which is what lets a faction's line run across them.
Outside any scope the language is *undefined*: every glyph is written dark.

## 2. Glyphs are poles

```
Solar        ☀ = |0⟩   🌙 = |1⟩
Land         ✊ = |0⟩   🌾 = |1⟩
Antimatter   ⚫ = |0⟩   ✨ = |1⟩      (the verbs null and creation, §7)
```

Saying 👥 inside `spacewheat/Village@7fc7` points at *that* sphere and picks *that*
direction. A register written as its pole pair (`👥🍞`) means the sphere, not a
direction. Darks use the pair form.

## 3. Six sentence forms

| Form | Example | Reading | In SpaceWheat |
|---|---|---|---|
| **ket** | `\|🐺⌢🦅💀⟩` | registers read together, each at a pole; ⌢ = these two not independent | one joint draw per biome |
| **population** | `[.76]👥` ≡ `[.24]🍞` | support along a pole, read off ρ | a qubit marginal, measured |
| **evidence** | `🦅!1`, `🦅!η` | observed 🦅 at efficiency η | a strike: projective (η = 1) in a closed biome, a partial drain at `drain_eta` in an open one (`ProbeActions.action_measure`) |
| **Bloch vector** | `[r,θ,φ]👥🍞` | how sure, which pole, which phase | the Bloch inspector |
| **dark** | `🌾?`, `🐇🦌?` | nothing measures it | a fogged plot; for a faction, an icon you hold nowhere |
| **bra** | `⟨🌾\|` | how much 🌾? | what a speaker wonders about; every quest gate (§9) |

Chatter is not evidence: drawing a line collapses nothing, only a strike does.

## 4. Nesting is conditioning: fractal worlds are descent

`›` writes a place: the registers from the root down to a graph, each written as its pole pair,
joined by `›` with no spaces. `👥🌾›💰⚙›👥🍞` is the Woodlot: the root graph 👥🌾, the inside of
its 💰⚙ register, the inside of that graph's 👥🍞 register. Stepping into a register's inside is
one `›` further (the Captain's Chart); going Up removes the last pair. An arc of the story names
its place this way, and the Arc page indents a section one `›` for each step below the graph you
stand in.

## 5. Normalisation

The canonical form strips variation selectors and skin-tone modifiers and keeps ZWJ
sequences whole (`GlyphLanguage.canonical`). It applies before hashing: `icons.json`
writes *Fitting* as `⚙️`/`🔧`, and every other gear as `⚙`.

## 6. Numbers: measured, forecast or dark

| Mark | Meaning | SpaceWheat example |
|---|---|---|
| `x` | measured | anything read off the simulated state (Luke's ruling) |
| `x~` | forecast | an attractor target, a ripening ETA, a what-if gap |
| `?` | dark | an unattended plot; a register no biome holds |

One `~` input makes a result `~`, and one `?` makes it `?`. Resolution is ε = 0.01:
`[.8]`, `[.05]`, `[1]`, `[0]`.

## 7. Verbs

Syntax is prefix: `VERB operands`. The Strand Dance keeps upstream's glyphs, except null.
The other verbs move off glyphs SpaceWheat already uses as content.

**Strand Dance**

| Verb | Glyph | SpaceWheat operation |
|---|---|---|
| creation | ✨ | Icon hat Add/Incorporate (`expand_quantum_system`) |
| null | **⚫** (was ∅) | the register goes dark: Icon hat Trim, Captain Cull |
| transform | T | closed evolution `ρ ← UρU†`; Druid rot± / Hadamard |
| push | → | Lindblad channels, time skip, the clock dial |
| pull | ← | load a save (ledger-only: there is no un-measure) |
| skip | ⤳ | save |
| fusion | ∇ | the Loom (Bell pair), Operator gates, `bridge_fuse` |
| fission | Δ | per-qubit marginals |

✨ and ⚫ are the two poles of the **Antimatter** icon, so creation and annihilation are
a qubit in the world. Those two collisions are deliberate.

**The other verbs**

| Verb | Upstream | SpaceWheat | SpaceWheat operation |
|---|---|---|---|
| observe | 📏 | **❗** | a strike; `❗ 🦅` ≡ `🦅!1` (the `!` mark made a verb) |
| attend | 👁 | **❔** | Inspect; chatter; dark stays the ASCII `?` suffix |
| verify | 🧪 | **🚦** | a gate check: ✅ green, ❌ red, unlit = dark |
| commit | 📍 | **📌** | gather after a strike (pays the bank); also the mark under a plot whose probe the chart holds (Gather pays it and it stays) |
| possibility | 🔮 | **⤵** | step into a fractal child world |
| resonance | 〰 | **🟰** | two readings agree |
| tension | ⚡ | **⚠** | two readings disagree |
| reflect | 🪞 | **↩** | an outcome grades a forecast |
| trace | 🧵 | **➰** | Berry phase tracking (Icon hat Track) |
| strand / braid | 🪢 / ≋ | **〰 / ➿** | one flow / two flows twisted together |

`GlyphLanguage.VERBS` holds the list. A test checks that every non-Strand verb is off
the atom set and that null/creation are Antimatter's poles.

## 8. Chatter: who speaks, about what, and where

Chatter gives an impression of what is happening. It never appears on the farm. It is
one stream of lines, and each surface filters it:

| Surface | Lines shown |
|---|---|
| **Story room** (O, on X) | every line from a faction you stand well with (`scalar()` > 0) or from your own people (The Demos), plus a standing-weighted draw that gives friends extra air |
| **B** (biome inspector) | the latest line of each faction **connected to this biome**, by the market's rule: it owns an icon matching one of the biome's qubit pairs (`FactionBiomeMap.factions_for_biome_by_signature`, as in `MarketLattice`). Lines lit when they mention the plot's poles |
| **N** (live) | each **biome's** own line (the socialite measurement), plus *Between biomes*: one icon read in two biomes |

A faction speaks its whole vocabulary: every icon in its signature, wherever it lives.
Icons you hold nowhere come out dark, as pole pairs. Lines from a real boot:

```
faction/Pack Lords@3fce  |🐺🦅💀⟩  [.87]🐺 [.87]🦅 [.92]💀  🌾🐑?  ⟨🐺| ⟨🦅|
faction/Millwright's Union@65c5  |👥⟩  [.66]👥  ⚙🏭? 💨🔨? 🪓🪵?
faction/Pack Lords@3fce  |💀⟩  [.2]💀  ⟨💀|
spacewheat/BioticFlux⊗StarterForest@06e0  ⚠ [.84]☀₁ [.1]☀₂
```

The Union keeps mentioning 🏭, 🔨 and 🪵, which you don't have. That's the hint about
which faction to chase for which emoji.

### The rules: three information quantities, one each

| Grammar element | Driven by | Rule |
|---|---|---|
| **what comes up** (and so length and cadence) | **relative entropy** D (nats) of the reading now from what *this faction* last said about the register | comes up with probability **1 − e^(−D)**; a faction speaks when something comes up |
| **what is asked** ⟨g\| | **entropy** h(p) (bits) of the drawn register | asked with probability **h(p)** |
| **what is tied** ⌢ (and what comes along) | **mutual information** (bits) of two registers' pole outcomes, from the biome's basis distribution | a register of the same biome joins one that came up, and adjacent same-biome registers are tied, with probability **MI** |

None of these rules has a tuned parameter. A faction stays quiet about a register about
as often as its last word still covers the truth. A coin wobbling (.5→.6, D ≈ 0.02) is
hardly news; a certainty breaking (.99→.9, D ≈ 0.15; .9→.1, D ≈ 1.8) is. The first time
a faction speaks, everything is news (D = ∞), so a faction introduces itself with its
whole lit vocabulary. Settled registers are stated; undecided ones are asked. A Bell pair
(1 bit) is always tied and always mentioned together; independent registers never are.
Registers in different biomes are separate states and are never tied.

**Poles are drawn jointly** per biome from the biome's basis distribution, so correlated
registers come out correlated. The ⌢ marks come from the same distribution the poles are
drawn from.

**Why relative entropy.** The closed system never stops moving: every marginal
oscillates. Measured by plain motion, the world is always news, and line length showed no
difference between a quiet world and a churned one. Relative entropy weighs change by
how much it would surprise the speaker. The experiments are in the history note.

### Your relationship lifts four of those chances

Each lift is q → q^(1/(1+c)) for a standing channel c: c = 0 leaves q alone, a positive
channel opens the speaker up (√q at c = 1), and a negative one closes them. 0 and 1 are
fixed points, so no channel invents what isn't there. Each channel lifts the grammar
element its own definition names (`FactionStanding.gd`):

| Channel | Its definition | Lifts |
|---|---|---|
| 🤝 trust | positive interactions | **mentions**: a trusted faction tells you more |
| 🧿 attention | "the faction is watching this player" | **asks**: a watching faction asks more (⟨\| *is* attend) |
| 🗝 access | "unlocked services… or hidden information" | **darks**: the icons you hold nowhere |
| 🕸 entanglement | "shared-secret ties… an entanglement edge" | **ties** and partner pull-ins |
| 🩸 debt, ⚖ legitimacy | through `scalar()` | whether a faction is in your Story room, and how loud |

**Darks** come up in proportion to how much of its lit vocabulary the faction brought
up, lifted by 🗝. A faction with nothing lit in your world has no news and stays silent
(§10).

**Between lines** compare one register read in two biomes, in their product scope, when
the gap is news (the same 1 − e^(−D), summed over both sides). ⚠ means the readings lean
to different poles (the biomes would collapse different ways); 🟰 means the same pole.

### Grammar

Pinned by `tests/test_glyph_language.py`, which has its own parser:

```
line      := scope { "  " clause }                    inside a scope
           | dark { " " dark }                         no scope: undefined, all dark
clause    := ket "  " pops | darks | asks              in that order, each at most once
scope     := ("spacewheat" | "faction") "/" Name { "⊗" Name } "@" hex4
ket       := "|" glyph { ["⌢"] glyph } "⟩"             ⌢: these two are not independent
pops      := "[" num "]" glyph { " " … }               spell the ket, glyph for glyph
darks     := glyphs "?" { " " … }                      a pole, or a register's pole pair
asks      := "⟨" glyph "|" { " " … }                   each a glyph the line brought up
num       := "0" | "1" | "." digit [digit]             ε = 0.01, no trailing zero
between   := product-scope "  " ("⚠" | "🟰") " " pop sub " " pop sub   one register, two biomes
```

The block forms (§12 to §16) have their own grammar block at the end of §16.

### Files

- `Core/Story/GlyphLanguage.gd`: pure; the grammar, the three information rules, the lifts.
- `Core/Story/FactionChatter.gd`: the faction voices. Its state is what each faction last
  said of each register, plus a ring of lines.
- `Core/Story/BiomeMeasurementSampler.gd`: `pole_states` and `pair_mutual_information`.
- `Core/Story/SocialiteCluster.gd`: biome lines.
- `Core/Story/StoryEngine.gd`: `story_chatter`, `faction_lines_for_biome`, `between_chatter`.
- `UI/Overlays/ControlsOverlay.gd` (Story room), `BiomeInspectorOverlay.gd` (B) and
  `InspectorOverlay.gd` (N).
- The rig's `story_chatter` action returns biome and faction lines.
- Tests: `tests/glyph_language_smoke.gd` (pure cases, mock voices, a Bell pair, lifts),
  `tests/glyph_chatter_ingame_probe.gd` (a real headless boot; its pytest is skipped under
  `SW_SKIP_LONG=1`), and `tests/test_glyph_language.py`.

Constants: `PLAYER_STORY_WEIGHT` = 0.25 (your own people's extra Story draw) and
`NEWS_CAP` = 20 nats (weighs "never spoken of" against finite news when choosing who
speaks). Nothing else is tuned.

## 9. Does it help the quests? (assessment; proposed, not done)

**Yes for gates and glosses, no for titles.** Most campaign predicates already *are*
lines in this language, written in JSON:

| Predicate (count) | Glyph line it already is |
|---|---|
| `biome_state_gte {Village, 💨, .12}` (8) | `spacewheat/Village@…  ⟨💨\| ≥ [.12]` |
| `biome_attractor_emoji_gte {Village, ⚙, .4}` | `⟨⚙\| ≥ [.4~]`: an attractor is a **forecast** |
| `atom_in_biome {Village, 🪵}` (7) | 🪵 is a pole in the scope (and the `@tag` changes) |
| `icon_incorporated {StarterForest, 🦅, 🐇}` | `✨ 🦅🐇` |
| `biome_explored {StarterForest}` | no register in the scope is `?` any more |
| `gate_sequence_contains measure` (15) | `❗` happened |
| `mutual_information_at_least` | a ⌢ the chatter would now write |
| `berry_*`, `standing_gte`, `contracts_kept_gte` | **no glyph form**: ledger counts, not registers |

**Proposal, cheapest first:**
1. **Render, don't author.** The Arc tab's per-predicate rows could show each state
   predicate as a live line. That is a GDScript renderer, with no change to
   `campaign.json`.
2. **Derive at build time.** `tools/campaign/build.py` could emit the glyph form, with
   `validate.py` parsing it.
3. **Author it.** Not recommended: it would duplicate the predicate.

The chatter could also carry quests: a gate register's news would naturally surface in
the quest-giver's lines. Titles and hints stay prose.

## 10. Rulings, and what's open

**Ruled (Luke, 2026-11-09):**
- Chatter can be whatever serves an impression of what's happening.
- A biome scope's version is the hash of its qubit list.
- Numbers read off the simulated state are measured.
- Collisions happen; language is messy. 🛑 Embargo and 🚧 Sealed stay content.
- Null is ⚫ and creation stays ✨; the other verbs take the SpaceWheat set.
- Factions speak their whole vocabulary, and the darks are hints.
- Chatter appears in the Story room (standing), B (connected factions) and N (in scope),
  never on the farm.
- Stable biomes ask less, chaotic ones more.
- Line length should have high dynamic range.

**Ruled (Luke, 2026-12-11):** a block is up to three qubits read together, and it is a
cube: d6 its six emoji (bras, populations), d8 its eight corners (kets, joint populations),
d12 its twelve edges (operators). A deal is an operator with counts, a verb an operator with
a cost, a charge a bra with a threshold (§12 to §16).

**Decided overnight (Claude, 2026-11-10; Luke asked for taste, so these are up for
review):**
1. **Line length** follows relative entropy (§8): one rule drives what comes up, how
   much, and how often. The range is heavy-tailed: mostly terse one-register news,
   occasional long lines when something breaks, full introductions.
2. **Joint draws** per biome, with ⌢ ties and partner pull-ins at P = pole MI.
3. **Standing channels** each lift the grammar element their definition names (§8).
4. **For Semantica:** §11.

**Open:**
1. **Dark-only factions stay silent.** A faction that shares nothing with your world
   never has news. Should rumours exist, e.g. a 🗝-gated chance to name what it deals in?
2. **The early Story room is quiet.** Before anyone stands well with you, only your own
   people talk there, and only when their registers move.
3. **The rig's world isn't the player's.** With lookahead off (the rig default) the
   simulation runs 5× faster than the player's lane and never fills the mutual-information
   cache. Chatter tuned against rig runs would be tuned against a different world.
   Found while tuning; see [PR #65](https://github.com/AQuantumArchitect/SpaceWheat/pull/65).
   Which speed is canonical is a design call.

## 11. For Semantica: what SpaceWheat proposes upstream

These came out of speaking the language about a world where every glyph is already
content:

1. **Verbs that stay off the content alphabet.** Of upstream's lexeme glyphs, ✨ 🧪 📍 🔮
   🪞 🧵 🪢 👁 🔍 and ⚡ were all already SpaceWheat atoms. A language spoken *about* an
   emoji world needs function glyphs the world isn't using. Proposed set: observe ❗
   (the `!η` mark as a verb), attend ❔, verify 🚦 (three lights for ✅ / ❌ / dark),
   commit 📌, possibility ⤵, resonance 🟰, tension ⚠, reflect ↩, trace ➰, strand 〰,
   braid ➿. Null as ⚫ is SpaceWheat's (Antimatter); upstream may prefer to keep ∅.
2. **Scope tags as content hashes.** `@` plus SHA-256 over the canonical ordered pole
   pairs (`n/s,n/s`, after §5 normalisation). Four hex digits suit display; use eight or
   more for identity across a hive. The version then *is* the vocabulary, with no
   counter to keep.
3. **A dark register is its pole pair with `?`** (`🐇🦌?`). §2 already lets a pole pair
   name a register; dark is then a property of the register, not of one pole.
4. **The tie ⌢ means "not independent in this basis".** It is earned by a joint receipt:
   here, the mutual information of the pole outcomes in the same distribution the
   statement is drawn from. That is weaker than entanglement: a classically correlated
   mixture is ⌢ but separable. Proposal: keep ⌢ for correlation, which any joint
   receipt can witness, and reserve a separate mark for entanglement proper, which needs
   a witness.
5. **When to speak: one information law per grammar element.** For any agent narrating a
   belief field (an ant, a seat, a faction):
   - write a statement about a register with probability 1 − e^(−D), where D is the
     relative entropy since you last wrote about it;
   - ask (⟨g|) with probability h(p);
   - tie with probability equal to the mutual information.

   These are parameter-free. They keep sentences about news, questions about uncertainty,
   and ties about structure, which matters most in the hive, where volume is cost.
6. **Between readings in a product scope:** for diagonal readings, ⚠ when the two lean to
   different poles and 🟰 when they lean the same way. Upstream's Uhlmann/Bures
   quantities give the magnitude when one is wanted.
7. **Clause order and number form:** scope, ket + populations, darks, asks, separated by
   two spaces; numbers at ε = 0.01 with no leading or trailing zeros.

SpaceWheat-specific, not proposed upstream: the relationship lifts (q^(1/(1+c)) per
standing channel). The pattern might map onto the hive's trust tiers, but that is
Semantica's call.
## 12. The block: up to three qubits read together

Six forms read one register at a time. A **block** reads up to three registers together,
and it is a cube. Three pole pairs have six poles (the faces), the eight ways to pick a
pole from each pair are the corners, and a single bit flip joins two corners along an edge:

| Die | Part of the cube | Count | What it is | Written as |
|---|---|---|---|---|
| d6 | faces | 6 | the six emoji: three pole pairs | bras `⟨🌾\|`, populations `[.76]🌾` (§3) |
| d8 | corners | 8 | the configurations | kets `\|🌾🐺☀⟩` with a joint population `[.41]\|🌾🐺☀⟩` |
| d12 | edges | 12 | single bit flips | operators `\|🍞⟩⟨🌾\|` (§13) |

A block of one qubit is a degenerate cube: 2 faces, 2 corners, 1 edge. Two qubits is a
square: 4 faces, 4 corners, 4 edges. The same
words and the same forms apply; there are just fewer of them. A fourth register is not a
block, and `GlyphLanguage.corner` writes nothing for it. (Six, which is also hands, pieces
and charges per step, is the faces.)

**A corner is a ket**, written exactly like any ket (§3), one pole from each register in
the block's register order: `|🌾🐺☀⟩`. **Its joint population is written before it**, the
way a population puts its number first (`[.76]🌾`): `[.41]|🌾🐺☀⟩`. The number comes before
the ket and not after it because a bare `[.41]` after a ket would read as a population of
nothing (§3's `pops` always name a glyph). A line states several corners, two spaces
apart, most probable first:

```
spacewheat/Village@4ed9  [.41]|🌾🐺☀⟩  [.2]|🌾🐺🌙⟩  [.1]|🌾🦌☀⟩
```

**Corner order.** `QuantumComputer.get_block_populations(qubits)` sums the diagonal of ρ
into 2^k joint populations. The first listed qubit is the most significant bit, and bit 0
is the north pole. For qubits `[a, b, c]` corner 0 is (north, north, north), corner 1 is
(north, north, south), corner 7 is (south, south, south). The qubit marginals are sums over
corners, so each single-qubit marginal derived from the joint equals `get_marginal`
(tested to 1e-6). `GlyphReading.block(registers, joint, opts)` turns the joint into up to
eight corner records, most probable first.

**Measured, forecast, dark.** A corner population is the same quantity as any marginal, so
it follows §6:

| Mark | Written | When |
|---|---|---|
| measured | `[.41]\|🌾🐺☀⟩` | read off ρ |
| forecast | `[.41~]\|🌾🐺☀⟩` | the joint comes from a lookahead; `~` inside the brackets, as for `[.4~]⚙` |
| dark | `🌾🍄? 🐺🦌?` | **one `?` makes it `?`**: if any register of the block is dark, or the diagonal is unavailable, the block is ONE dark record with no number |

A dark block is written as the pole pair of each register with `?` (§2), joined by spaces,
because a bare joined run like `🌾🍄🐺🦌?` would read as four poles. Unmeasured is dark,
never zero: `[0]` means a measured zero, and the exact zero is a different thing from not
knowing. A corner whose joint is exactly 0 is still written, `[0]|🌾🦌☀⟩`.

## 13. The operator form: the edges, a deal, a verb

An **operator** is a ket-bra: the ask on the right, the result on the left.

```
|🍞⟩⟨🌾|                      an edge: 🌾 goes in, 🍞 comes out
|4🍞⟩⟨3🌾 1🧺|              a deal: three 🌾 and one 🧺 for four 🍞
|👥⟩⟨👥|  1👥                a verb is an operator with a cost: measure, the projector on 👥
```

The ket is on the left because it is the output, as in `U|ψ⟩`; the bra on the right is what
it takes. Inside an operator, items are separated by single spaces (a count is glued to its
unit, so `4🍞1🐑` is not two counts); a side is all bare glyphs or all counts, and a
bare glyph on one side with counts on the other is fine (`|4🍞⟩⟨🌾|`: one 🌾 for four 🍞).
A **cost** is a count clause that follows the operator, two spaces away (§14).

No number says how likely an edge is: here an edge is *written*, not measured. Nothing in
ρ reads a single bit flip yet; a later form can put `[n]` in front. Counts are exact tallies,
not a reading (§14).

**The action chips (Q E R F) are written this way** (`Core/Story/VerbGlyph.gd`, drawn by
`ActionPreviewRow` with `GlyphLine`). With N and S the poles of the selected plot's register:
strike (measure) is `|N S⟩⟨N S|` (the projector family; the outcome is Born-drawn, so both poles
stand on both sides), gather (pop) is `|3🌾⟩⟨🌾|` (the banked pole in, the exact bank out; `?🌾`
when nothing is banked), superpose (hadamard) is `|N S⟩⟨N|` (the grammar has no superposition
form, so the result lists both poles), spin up/down and the Lindblad verbs (spark, pump, drain) are
the edges `|N⟩⟨S|` and `|S⟩⟨N|`. With no plot selected the poles are unknown and are written `❓`
(an operator side cannot hold a bare `?`). Every other verb (attend, pause, inspect, the ledgers,
time, biome lifecycle) is not an operator on the state: its chip is its icon, its name, and its
cost. A cost is the counts after the operator, drawn with a `-` mark that says they are spent.

The old grammar can not read an operator as something else: a ket must be followed by its
populations, and a bra clause ends in `|`, not `⟩⟨…|`. `tests/test_glyph_language.py` checks
that the old parser refuses every new form.

## 14. Counts: `n🍞`, number then unit

*On a deal line (Deals page, 11 Dec 2026):* a counts clause directly after the operator is, for an offer, where the ask stood when you last looked, closed by `▲` or `▼` (the trend mark follows counts only); for a held deal it is what is still owed. `~` after the ask digits marks a live quote; a locked quote or a table price carries none. The line closes on a light: green when the wallet covers a piece.

`3🍓` is three of something, a whole number. It is not a probability, and it is never
written inside `[ ]`. `GlyphLanguage.count(emoji, n)` writes it; `counts({emoji: n})` writes
several, space-joined, in the order given (`3🌾 1🧺`). The emoji is the unit and the number
stands in front of it, so `4🍞` reads "4 bread" (the owner's ruling, 12 Dec 2026). There is no
`×` in a count, and the old spelling `🍞×4` is read by nothing: no second grammar, no flag.

| Mark | Written | When |
|---|---|---|
| measured | `3🍓` | an exact tally: a wallet, a ledger, a cost |
| forecast | `3~🍓` | a tally that is predicted (a ripening count), `~` after the digits, before the unit |
| dark | `?🍓` | nobody has tallied it |

A count in a display is drawn inline: the number immediately before its emoji, on the same
baseline, tight, no space. That is how `GlyphLine` draws a `count` token; what it draws is
exactly the written form `3🍓`. (Before 12 Dec 2026 the number was drawn small above the
emoji.) After a count a line may carry a trend mark, `▲` rising or `▼` falling
(`3🌾 ▲`), which `GlyphLine` draws as a triangle.

## 15. The `ledger/` scope: counts and standing

`berry_*`, `standing_gte`, `contracts_kept_gte`, bridge and gate counts have no qubit to
read, so no biome, faction or product scope can declare them. A fourth kind of scope does:

| Scope | Example | Its registers |
|---|---|---|
| ledger | `ledger/StarterForest@6fc8` | none: counts and standing, which are **not a quantum reading** |

`ledger/<name>@tag`: the tag is the first four hex digits of SHA-256 over the declared
fields (their canonical emoji, comma-joined, `🍓` for the example above), the way a
biome's tag hashes its pole pairs (§1). A ledger line holds only counts, comparisons of
counts, and a light; **it has no kets, no populations, no operators and no darks of the
`🌾🍄?` kind.** Its numbers are tallies of things that happened (the same `x`, `x~`, `?` marks
apply, §14).

```
ledger/StarterForest@6fc8  3🍓 ≥ 8🍓  🚦
ledger/StarterForest@6fc8  ?🍓 ≥ 8🍓  🚦        nobody has counted yet: dark
```

Sharing a glyph is still not a mapping (§1): `🍓` in a ledger is a count of berries, not
a pole of any qubit. The scope tag is what says so.

### Pinned ledger forms (the Arc page and the Self tab)

`Core/Story/ChargeGlyph.gd` writes a charge's predicates, `ArcPage` a page of them. The forms
it uses are these, and no others; `tests/test_arc_page.py` feeds the examples below through the
reference parser.

**What is counted.** Whole-number tallies only, under a `ledger/` scope, as `glyph×have ≥ glyph×need`.
The glyph is a §7 verb where §7 has one, so the line says what was done: `❗` strikes, `❔` attends,
`📌` gathers (a kept delivery is a commit), `✨` icons (the signature), `→` reaps, `∇` fusions, `➰`
loops, `➿` braids (two loops linked, or a linking that holds); `🍓` is berries. A gate §7 has no
verb for is written under its own name, counting `📌`.

```
ledger/gates@072b  1❗ ≥ 1❗  🚦✅
ledger/gate hadamard@0a8c  0📌 ≥ 1📌  🚦❌
ledger/StarterForest linked@e05e  2➿ ≥ 2➿  🚦✅
```

**No glyph form.** A reading with no pinned form is NOT forced into a glyph and is shown as its
prose gloss: a scalar in hundredths (coherence, purity, mutual information, the H gap, a standing),
an angle (Berry phase), an order (`gate_order`), a tally with no verb (atoms, diversity), and the
receipts (`spinor_read`, `wilson_survived_flip`, `winding_changed_uncut`), `active_biome_is`,
`story_flag_any`. A charge whose every predicate is prose is a row `ledger/<title>@tag  🚦`: the
scope names it, the light is bare until it is ready.

**A faction's standing** (Self tab, `ChargeGlyph.standing_line`): its six channels as counts in
hundredths (the resolution of §6), `🤝` trust, `🗝` access, `👑` legitimacy, `👁` attention, `🪢`
entanglement, `🧾` debt, then the signature progress `✨×known ≤ ✨×total`. No light: nothing is asked.
This is a pinned addition, not a §7 verb: a standing is shown, never compared.

```
ledger/Millwright's Union@c43f  40🤝  2🗝  0👑  10👁  0🪢  10🧾  3✨ ≤ 5✨
```

**Doors ahead.** An arc that is not on offer yet is dark: its charges are written with no
measurement (`×?`, `now …?`), the light bare, nothing to accept.

## 16. The threshold: a charge

A charge is **a bra with a threshold and a live reading**, lit by verify (🚦):

```
spacewheat/Village@4ed9  ⟨💨| ≥ [.12]  now [.08]  🚦
```

`GlyphLanguage.threshold(bra_emoji, op, value, now, kind)` writes the first two clauses:
`⟨💨| ≥ [.12]` and `now [.08]`, two spaces apart. `op` is `≥` or `≤` (`>=` and `<=` are
accepted and written as `≥` `≤`; anything else writes nothing). The light is its own clause
(`GlyphLanguage.light`): `🚦` bare is unlit (dark), `🚦✅` green, `🚦❌` red (§7 verify).

| Mark | Written | When |
|---|---|---|
| measured | `⟨💨\| ≥ [.12]  now [.08]` | the reading is read off ρ |
| forecast | `⟨⚙\| ≥ [.4~]  now [.1~]` | the reading is a forecast (an attractor target, §9); both numbers carry `~` |
| dark | `⟨📯\| ≤ [.25]  now 📯?` | the reading is unmeasured; no number, the glyph with `?` (§3) |

The threshold is authored, so it is always a number; only the live reading can be dark. A
threshold clause `⟨g| ≥ [n]` is not an ask (an ask is the bare `⟨g|` of §3). The `now`
clause is the second half of its charge and may not stand alone.

### Grammar of the block forms

Pinned by `tests/test_glyph_language.py` (`parse_form`, beside the old `parse`):

```
line      := scope3 { "  " bclause }  |  operator { "  " counts }  |  counts
scope3    := scope | "ledger" "/" Name "@" hex4
glyph     := one emoji (a ZWJ sequence whole), never ⟨ ⟩ ⊗ ⌢ › ≥ ≤ × ▲ ▼ or ASCII (so a digit never begins a unit)
count     := ( digits [ "~" ] | "?" ) glyph          number then unit: 4🍞  4~🍞  ?🍞
counts    := count [ " " trend ] { " " count [ " " trend ] }       trend := "▲" | "▼"
operator  := "|" side "⟩⟨" side "|"             side := glyph { " " glyph } | count { " " count }
corner    := "[" num [ "~" ] "]" "|" glyph{1,3} "⟩"      one block: corners of one length, distinct, at most 8
darks     := (glyph{1,2} "?") { " " … }                  one per register of a dark block
gate      := "⟨" glyph "|" ( " ≥ " | " ≤ " ) "[" num [ "~" ] "]"
now       := "now " ( "[" num [ "~" ] "]" | glyph "?" )   follows its gate; a gate is followed by it
compare   := count ( " ≥ " | " ≤ " ) count               ledger scope only
light     := "🚦" [ "✅" | "❌" ]                         last, at most once
path      := pair { "›" pair }                           a place: registers from the root, no spaces
pair      := glyph glyph                                 a register, pole_0 first
```

**A count parses uniquely.** A count is a run of digits (then an optional `~`), or a lone `?`,
glued to the glyph after it. Counts in a clause are separated by a single space, and in the
display a count may start only at the start of the line, after a space, or after a stroke
symbol (`|` `⟨` `⟩`), never after `.` or `[`, so a population's digits (`[.76]🌾`) never read
as a count. A glyph is never ASCII, so no unit can begin with a digit: `3🌾 1🧺` is two
counts, never "31". The checked ambiguities: (1) keycap emoji (`1️⃣`) are ASCII plus a
combining mark and are not glyphs here; no emoji in the game's vocabulary is a digit or
starts with one (checked against the repo: no U+20E3 anywhere), so the question does not
arise. (2) `?` before a glyph is a dark count (`?🍞`); `?` after a glyph is a dark pole
(`🌾?`, §3). They differ by side, and darks are space-joined, so `🌾? 🍞` stays two darks.
(3) The light `🚦` takes `✅` or `❌`, never a number. If a keycap unit is ever added, the smallest
disambiguation is to refuse keycaps as a count's unit (they are already not glyphs); nothing
needs it today.

Outside any scope the language is undefined (§1), so a line with no scope can hold only a
deal or a cost (operators and counts), never a reading.

**Where the new spellings were chosen so the old forms did not move.** Nothing in §3 to §9
was changed. The new spellings sit beside the old ones: the joint population puts its
number before its ket instead of using a bare `[n]` after it; a dark block uses the existing
per-register dark (`🌾🍄?`) instead of a joined run; a ledger tag hashes the fields because
a ledger has no pole pairs; the operator sides separate items with single spaces because a
ket's glyphs are written without separators and counts have digits.

### Drawing it: `GlyphLine` and `GlyphPage`

`UI/Widgets/GlyphLine.gd` draws one sentence from tokens (scope, text, emoji, emoji with a
number above, bracket, light, arrow, subscript); `GlyphLine.tokens_from_text(line)` splits a
`GlyphLanguage` string and `text()` says it back. `⟨ ⟩ | ⊗ ⌢ › ≥ ≤` are drawn as strokes and
`▲ ▼` as polygons, because they are tofu in the web build (the default font lacks them, there
is no OS fallback, and no font may be added); so are the subscripts `₁ ₂` of a between line,
which are drawn as small low digits. `UI/Widgets/GlyphPage.gd` shows a scope header and up to
six lines per page with a selected row. `Core/Story/ProjectionTable.gd` has a `menus` surface
for the screens that will use them.

## 17. The quoted faction name: `Debt Wardens '⛓💸'`

A faction is written as its English name, a space, then its **naming pair** in single
quotes. The naming pair is one of the faction's own icons that no other faction lists
(`name_icon` in `Core/Factions/data/factions.json`, the first such pair in the faction's
icon list). **Inside the quotes the order is south pole, then north pole** (`pole_1`
then `pole_0` in `icons.json`). This is the one place the south pole comes first. Every
bare pole pair everywhere else in the language, such as `👥🍞` or a dark `🐇🦌?`, stays
north first.

```
Debt Wardens '⛓💸'        south ⛓ (pole_1), north 💸 (pole_0)
```

The poles are written canonical (§5: no variation selector), though the stored pair may
carry one. A scope and a glyph sentence never hold the quoted name; it stands beside
them. A label with no room for the name shows the quoted pair alone, `'⛓💸'`: the pair
is the faction's name.

Only a faction is written this way. A biome may carry the same English name as a faction,
and it prints its own label: the Atlas dresses a node by its kind, never by its name.

The quoted name is for display only. The stored key, save data, the scope string
(`faction/Debt Wardens@xxxx`, §1) and every lookup keep the bare English name.
`FactionRegistry.display_name(name)` writes the form (a name that is not a registered
faction with a naming pair comes back unchanged), and every place that prints a faction
to the player goes through it.

Grammar, pinned by `tests/test_glyph_language.py` (`parse_faction_name`):

```
fname     := [ Name " " ] fshort                       without the Name it is the short form
fshort    := "'" glyph [WJ] glyph "'"                  south glyph first, then north glyph, both canonical
Name      := letters, with ' and - and single spaces; it begins with a letter
WJ        := U+2060 WORD JOINER
```

`WJ` is layout only. It is not a glyph and changes nothing said: a label that wraps (the
Eigenstate roster) puts it between the two poles so the line cannot break inside the pair.
It is accepted in that one position and nowhere else. A scope's `Name` never holds a
quoted pair, so a dressed name used as a key does not parse.

## Not ported

Left out on purpose: the ledger efficiency tiers and the hive LAW gates behind each verb,
the vouch/override grading, the transmission-chain study, and the mixed-state
resonance/tension formulas. They concern the hive's belief ledger, not a game whose
state is exact.
