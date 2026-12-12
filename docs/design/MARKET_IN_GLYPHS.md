# Contracts in legs, and the market in glyphs

> **Update, 11 Dec 2026.** The "legs" model below is replaced by one operator shape, built in the Deals PR: a deal is `|pay⟩⟨ask|` (at most three emoji a side), each ask emoji is a *piece* delivered on its own (R lands the next piece the wallet covers), the pay lands with the last piece, and every undelivered piece holds one hand (`QuestManager.HANDS_MAX`). Today's contract is the 1-by-1 case and today's supply trade the many-by-1 case; the lattice still proposes only one-ask deals. The page is Deals on the C board (`UI/Overlays/QuestBoard.gd`, drawn by `GlyphPage`). Read what follows as the history of the idea.

**Date:** 2026-12-10. **Status:** planned work, nothing built. Section 1 describes `main` today; sections 2 to 8 are proposals. The owner approved the plan this comes from.

The owner's words:

> "how we do market contracts: we pick up multi emoji for multi emoji contracts on the market which resolve in pieces (up to 6) in commitments."

> "The market needs to get redesigned anyway, needs to be more simple and elegant. Look up glyph language and see if you can develop something. Maybe emojis with numbers above them."

His frame for all of it: "1 to 1 information from a source through projection." Here that means every mark on the market page is one field of one contract record, and each field has one mark. Where this note says "not verified", it was not checked.

## 1. Today, verified

A market contract is **one emoji**: one pole of one biome's qubit. That holds from `Core/Markets/Contract.gd` to `QuestManager.complete_quest`.

| Stage | What happens | Where |
|---|---|---|
| Deal | The lattice scores the emoji shared by the active biome and a neighbourhood spec, then makes one `MarketContract` per emoji. Each emoji gets its own issuer, picked at random among the factions admitted to the biome by signature that speak it. | `propose_neighborhood_offers_scoped`, `_resolve_neighborhood_issuer` |
| Quote | One price function. `price = (−kT·log p_live + arbitrage term) × standing_factor(issuer)`, capped by `ask_cap`. `p_live` is the emoji's marginal in the biome's ρ. The board heartbeat requotes every open offer, so the ask moves while you look. | `MarketLattice.quote`, `requote` |
| Lock | `F` freezes the quote and the board row for `LOCK_SECONDS` (60) of unpaused play. At most `LOCK_SLOTS` (3) contracts are locked at once. Free. A table-price trade cannot be locked. | `lock`, `tick_locks` |
| Accept | `R` on an offer calls `QuestManager.accept_quest`. The offer dict becomes the held quest, `mark_held` frees the lock slot and stops requoting. | `QuestBoard._accept_selected` |
| Hold | Held market stalls count against `HANDS_MAX = 6`. `_held_count` counts held deliveries that are fill stalls and not supply trades. At six, accept is refused with "hands full". | `QuestBoard._held_count` |
| Deliver | `R` on a held row calls `complete_quest`. It checks the wallet holds `quantity` of `resource`, then calls `synthesize_and_exercise(emoji, faction, biome)`. That **Born-samples** the qubit (roll seeded by `hash([id, phrame])`), pays the surprisal reward of the *outcome* emoji, and collapses the qubit (closed ground: projective; open ground: partial drain). Then `quantity` is removed from the wallet, and the pre-rolled `reward_resources`, icons and standing deltas are granted. | `QuestManager.complete_quest`, `MarketLattice.exercise` |
| Fail | `Q` then `F` calls `fail_quest`. The quest is moved to `failed_quests` and the failure standing deltas apply (for a delivery: debt 0.06, attention 0.03, trust −0.02). | `QuestBoard._abandon_selected` |
| Expire | A held commitment never expires: `from_market_contract` sets `time_limit = -1`. The contract's own `expiry_phrame` only sweeps unheld offers (`expire_old`). | `QuestPipeline.from_market_contract` |

**Supply trades** are a separate branch. `QuestPipeline.supply_offer` builds them with a multi-emoji `give` and a fixed `reward_resources`. `complete_quest` routes them to `_complete_supply_trade` before the lattice is touched, so there is no quote, no Born roll and no lock. They also take no hand.

Two details matter. The wallet delivery is `resource × quantity`; `cost_emoji` rides on the offer but delivery never reads it (`MarketLattice.buy` does, and nothing calls `buy`). And under issue #286 a delivery pays twice: the advertised `reward_resources`, plus the Born outcome's surprisal reward, which may be the *other* pole (💀 for a 🌱 delivery). The board never names the second payout.

### The offer dict, as the code builds it

`Contract.to_quest_offer_dict()` returns this. `QuestPipeline.from_market_contract` then replaces `reward_resources` with the pre-rolled plan, adds `type = DELIVERY`, `time_limit = -1`, `standing_reward_bonus` when trust pays, and voices `body`/`full_text`.

```
{ "id", "status": "offered", "biome", "biome_name", "faction",
  "resource": "🌾",                  # the emoji to deliver
  "quantity": 3,                     # max(1, round(cost_amount)): the live ask
  "reward_resources": {"🌾": 3},     # placeholder; the planner overwrites it
  "reward_multiplier": 1.0,
  "market_projection": {resource, base_cost, effective_cost, multiplier, ...},
  "_alignment", "_intensity", "_complexity", "_urgency", "_variety",
  "body", "full_text", "source": "market_lattice_pair",
  "market_offer_id": id, "pair_a", "pair_b", "tension",
  "cost_emoji", "cost_amount" }
```

### What a row shows today, as text

Market row (`_make_offer_row`), one line plus a provenance line:

```
[G] Hearth Keepers   🌾 × 3 ▲   → pays 🍞×4 ⭐+6%   ▮▮▮▯▯
    from Village ⊗ HearthKeepers · τ=0.12  ·  🔒 held 42s · now 4▲
```

Commitment row (`_make_commitment_row`, `_commitment_ask_text`):

```
[G] [ACTIVE] Hearth Keepers   🌾 3 of 2 held     (selected row adds `body`)
    ▮▮▯▯▯▯▯▯▯▯
```

The tab also carries `hands 2/6 · 4 open  ·  locks 1/3 [F]` and a header `selected: … · scope: … · source: …`.

## 2. Legs

A contract is **1 to 6 legs**. A leg is exactly today's single-emoji contract: one pole, one quote, one Born roll, so no new pricing rule. A multi-leg contract is a bundle of legs under one id and one issuer.

**The test for every rule below:** a bundle behaves like N single-emoji contracts of one issuer, held together. If a rule would make a bundle better or worse than the same N singles, the rule is wrong.

### 2.1 How legs are chosen

The lattice already does most of this. `propose_neighborhood_offers_scoped` builds a scored list: every emoji shared by the live biome and one named neighbourhood, scored `(tension + 0.05) × (0.5 + 0.5 (p_live + p_prior))`. It then makes one contract per emoji and gives each its own issuer.

**Rule:** group that same scored list by issuer.

1. Keep the scored list and the per-emoji issuer pick exactly as they are.
2. Group the emoji by issuer, keeping score order inside each group.
3. Cut each group into runs of at most 6. Each run is one contract.
4. A run of one is today's single-emoji contract.

Why this rule:

- It uses the lattice's own structure: one biome, one neighbourhood, one issuer who speaks every leg. No faction or emoji is named.
- The random issuer pick that cycles factions on a re-roll is kept.
- Six is the number of hands, so a full run fills them exactly.
- `propose_faction_offers` (the re-deal after a delivery) gets the same grouping: its taken emoji for one named faction form runs.
- `propose_pair_offers` stays single-leg in this work: its legs would live in two biomes.

Not verified: how many legs real boards would produce. That needs a rig run over the Village board. If an issuer mostly has one or two emoji in the overlap, most contracts stay one-leg.

### 2.2 The settlement rules

| Question | Rule | Why |
|---|---|---|
| Hands | Each undelivered leg takes one hand. `_held_count` becomes the number of open legs across held market contracts. A delivered leg frees its hand at once. Supply trades take none, as today. | A leg is a contract. Six legs is six hands. |
| Accept with fewer hands than legs | Refuse the whole contract: "needs 4 hands, 2 free". No partial acceptance. | The offer on the board must stay the offer the player saw. A half-taken bundle changes under them. Partial acceptance is listed for the owner in §8. |
| Delivery | One press of `R` delivers the **next leg in leg order that the wallet covers**. That is one Born roll and one collapse per press. The contract stays open as "2 of 4". A click on a leg tile (after #288) delivers that leg. | No new selection state. One press, one measurement. Order matters a little, since a collapse can move a correlated qubit's marginal, so the tile click lets the player choose it. |
| Pay | Each delivered leg pays its own `reward_resources` (planned per leg with the existing `plan_resource_rewards`, so no new reward rule) and its own Born outcome under #286's answer. | A leg is a single-emoji contract. |
| Standing | Each delivered leg applies the ordinary DELIVERY success deltas once. | Same as N singles. |
| Abandon, expiry | `fail_quest` applies the failure deltas **once per undelivered leg**. Delivered legs keep what they paid. Held commitments have no clock today; if one is added it follows the same per-leg rule. | Same as N singles. |
| Counts | `contracts_kept_gte` counts the contract once, when its last leg lands. | The campaign gate counts completed quests, and one bundle is one quest. Not verified against every campaign predicate. |
| Lock | The lock applies to the **contract**: one slot freezes every leg's quote, with one 60 s clock. | One row on the board is one lock. Locking per leg would spend all 3 slots on one 4-leg row. `lock_seconds_left` and `locked_view` already live on the contract. |

### 2.3 Issue #286 sits underneath

Issue #286 is an **open owner decision**: does a delivery also pay the hidden Born-roll outcome on top of the advertised reward? The options are (a) advertised only, (b) keep the extra roll but show it before the deal, (c) as it is now.

This design does not choose. Per-leg settlement is written so it works under any answer:

- One function settles one leg: `settle_leg(contract, leg_index, pay_born: bool)`. It runs the Born roll and the collapse, and returns `{outcome, born_reward, ...}`.
- The caller decides whether `born_reward` reaches the wallet: the `pay_wallet` flag #286 describes.
- The tile follows the answer: (a) only the advertised kets; (b) one extra dark tile `|?⟩` (§4); (c) no change, and the extra payout stays unnamed.

## 3. Data and saves

### 3.1 The `legs` array

A leg holds the fields that are per-emoji on `Contract.gd` today:

| Leg field | Today's field on `Contract.gd` |
|---|---|
| `resource` | `resource` |
| `qubit_pole` | `qubit_pole` |
| `cost_amount`, `price_paid`, `cost_emoji` | same |
| `quote_p`, `quote_kT`, `last_ask` | same |
| `p_prior`, `prior_biome`, `ask_cap` | same |
| `status`: `open` or `delivered` | new |

Everything else stays on the contract: `id`, `faction`, `biome_name`, `pricing`, `settle`, `lock_seconds_left`, `locked_view`, the expiry fields. `quote(c)` becomes `quote_leg(c, leg)`. `requote` loops the legs. A leg's Born roll key is `hash([contract id, leg index])`, so two legs never share a roll (`exercise` already supports a separate `roll_id`).

**Existing call sites keep working** because `resource`, `quantity`, `cost_amount` and the rest mirror the **next open leg** (the first leg while none is delivered). One function writes the mirror, so it cannot drift. A one-leg contract is unchanged field for field.

Call sites that read `resource`/`quantity` and so depend on the mirror: `QuestBoard.gd` (about 32 reads), `Guide.gd` (15), `QuestManager.gd` (10, including `complete_quest` and the supply path), `QuestVoice.gd`, `QuestRewards.gd` (the plan reads `quantity`), `ContractChip.gd`, `MarketView.gd` (`annotate`, `sort_view`), `FloatingRewardLayer.gd`, `UIProgression.gd`, `PlayerEventBridge.gd`, `SpineRecipe.gd`, `ProbeActions.gd`. This is a grep count, not a read of each site. Each needs a look in step 3 of §6.

### 3.2 The chain

| Step | Change |
|---|---|
| `Contract.to_dict`/`from_dict` | Write and read `legs`. A missing `legs` reads as one leg built from the single-emoji fields. |
| `to_quest_offer_dict` | Emit `legs` (resource, quantity, pole, per-leg quote) next to the mirrored `resource`/`quantity`. |
| `Quest.defaults()` | Add `"legs": []`; empty means a one-leg contract. |
| `QuestPipeline.from_market_contract` | Plan `reward_resources` per leg and store it on the leg. Top-level `reward_resources` is their sum, for display. |
| `QuestManager.complete_quest` | If `legs` is empty or has one entry, the existing path runs unchanged. Otherwise it calls a new `complete_leg(quest_id, index)`: wallet check for that leg, `settle_leg`, remove that leg's quantity, grant that leg's rewards and standing, mark it delivered, re-mirror. Only the last leg calls `_finalize_quest_completion`. |
| `QuestManager.fail_quest` | Failure deltas are applied once per undelivered leg (a loop over the same call). |
| New signal | `quest_leg_delivered(quest_id, index)`, so the board redraws without a completion. |

`_complete_supply_trade` is left alone. It is not a bundle of legs: no quote, no Born roll, no hand.

### 3.3 Saves

Held quests are saved as plain dictionaries (`_quest_save_copy`) inside `quest_state`. Locks are saved inside `market_state`. No new `@export` field is needed, so `tests/test_save_format_freeze.py` (which ratchets the set of `@export` fields per version, currently version 10) would not fail.

The precedent in the freeze test's comments is that an additive section still got a bump (v8, market locks). The same reasoning applies here: an older build would load a half-delivered bundle and settle only its mirrored leg. **Proposal:** bump `CURRENT_SAVE_VERSION` to 11 in the step that first persists a multi-leg dict (step 3), add the v11 entry to `FROZEN_SCHEMAS` with the same field list as v10, and add a no-op migration (an absent `legs` means one leg). Not verified: whether `GameStateSerializer` needs a branch beyond the existing floor-to-current check.

`Quest.make`/`normalize` must keep a `legs` key. `give` survives today, so a new key very likely does. Not verified in `normalize` itself.

### 3.4 Tests that pin single-emoji behaviour

| Test | Pins | Change |
|---|---|---|
| `tests/test_market_live_quotes.py` | the exact call `synthesize_and_exercise(required_emoji, faction_name, settle_biome)` in `complete_quest`; `_qc_open(qc)` in the propose functions | Keep the one-leg path textually intact, so these stay green. Add a test for `settle_leg`. |
| `tests/quest_manager_strict_completion_smoke.gd`, `quest_market_lattice_smoke.gd` | one-emoji completion with a mock lattice | Keep as the one-leg regression. Add a mock for a 3-leg quest. |
| New | leg order, hands arithmetic, per-leg standing, abandon per leg left, save round trip of a half-delivered bundle | Added with their step. |

## 4. The tile

One new widget: `UI/Widgets/GlyphTile.gd`. A small `VBoxContainer`: a number `Label` over an `EmojiDisplay`. For a bra or ket the emoji row also carries `⟨` `|` or `|` `⟩` as small labels either side.

```
 −3~        +4
⟨🌾|       |🍞⟩
```

- **Size.** At least 44 × 44 px (`UILayoutManager.TOUCH_MIN_HIT_PX`). Cost chips use a 26 px glyph (`ActionPreviewRow.COST_GLYPH_PX`); a tile is a tap target. The geometry test checks it.
- **Number text.** One helper formats it, beside `CostFormat`'s `neg_tight` so rounding is shared. `GlyphLanguage.fmt_number` is for probabilities and is not used.

### States, in the glyph language's terms (§6 of the language doc)

| State | Number slot shows | Used for |
|---|---|---|
| measured | `−3` | a fixed number: a locked quote, a held contract's ask, a table price, a planned pay |
| forecast | `−3~` | a live quote that will move at the next requote |
| dark | `?` | unknown: a hidden payout (#286 option b), a leg whose biome cannot price it |
| delivered | `✅` | a leg that has landed; the tile is lit |

The ▲ ▼ price arrows carry over from today's rows and sit beside the number. The 🔒 stays a row mark.
**Sign.** `CostFormat` makes signs law: what the wallet loses is signed `−` (`neg_tight` rounds, so 0.6 reads −1), because a bare number reads as either cost or reward. Ask tiles write `−n`; pay tiles write `+n`. `+` is new: `CostFormat` has no gain variant. The bracket already says direction; the sign is the second witness.

The tile is **the only place a quantity-of-an-emoji is drawn on the board**. Cost chips (#188) and the wallet could adopt it later; that is not part of this work.

## 5. The market page, in the glyph language

### 5.1 Layout

Each issuer's offers sit under its scope line, as the doc defines it: `faction/<Name>@<tag>`. The tag is the first four hex digits of SHA-256 over the faction's ordered pole pairs (`GlyphLanguage.faction_scope`). The page reads the scope string the way `FactionChatter` builds it. An offer is **one row of tiles**: asks as bras, pays as kets. Keys stay: **G H J K L ;** select, **R** accepts or delivers, **Q** then **F** abandons, **E** is info, **F** locks on the Market tab.

Emoji and numbers below are illustrative, not from a real board. The tags other than `3fce` are placeholders. Not verified: which factions speak which emoji.

**A single-leg contract** (today's contract, drawn in tiles):

```
faction/Hearth Keepers@xxxx
 G   −3~        +4
    ⟨🌾|  →   |🍞⟩   ▲
```

**A 4-leg contract**: each leg is an ask and a pay, left to right in leg order, one hand each.

```
faction/Pack Lords@3fce
 H   −3~       +4      −2~       +1      −5~       +2      −1~       +3
    ⟨🌾|  →  |🍞⟩    ⟨🧺|  →  |👥⟩    ⟨🐺|  →  |🌾⟩    ⟨🦅|  →  |🧺⟩   🔒
```

**A supply trade**: fixed numbers, so no `~`, no arrows, no lock. The ask is the whole `give`.

```
faction/Hearth Keepers@xxxx
 J   −2        −3        +4
    ⟨🌾|      ⟨🐇|  →  |🍞⟩   ⇄
```

(The owner's example `⟨🌾|` 3, `⟨🧺|` 1 → `|🍞⟩` 4 has several asks and one pay. In the code that shape is a supply trade, whose `give` is multi-emoji and whose `get` is one emoji. A bundle of legs has one pay per leg.)

**The same 4-leg contract in Commitments, half delivered** (the header reads `2 of 4`; delivered legs are lit by ✅; the two open legs hold two hands):

```
 H  [ACTIVE]  Pack Lords   2 of 4
      ✅         ✅       −5        −1
    ⟨🌾|  →  ⟨🧺|  →   ⟨🐺|  →   ⟨🦅|
```

In Commitments the numbers are measured (the ask was frozen at accept). A leg the wallet cannot cover yet has its number dimmed. That is presentation, not a new mark.

### 5.2 What was removed from today's rows, and where it went

| Today | Now |
|---|---|
| `🌾 × 3 ▲` text | the ask tile, with `~` and the arrow |
| `→ pays 🍞×4 ⭐+6%` text | the pay tiles. The `⭐+n%` stays as one trailing mark on the row, because the reputation loop was made legible on purpose. |
| faction label column on every row | the scope line above its rows (it appears once per issuer) |
| comfort bar `▮▮▮▯▯` and its tooltip (share, depth, comfort) | dropped from the face. `MarketView` still computes them for sorting, and the numbers move to E. |
| `from X ⊗ Y · τ=0.12` provenance line | to E |
| `🔒 held 42s · now 4▲` | 🔒 stays on the row. Seconds left and the live price move to the selected row's one muted line. |
| `🌾 3 of 2 held` | the tile's dimming says short. The held count goes to the same muted line. |
| `hands 2/6 · 4 open · locks 1/3 [F]` | kept, as one line. A bundle row says how many hands it needs. |
| voiced `body` / `full_text` | selected row only, as the Commitments face already does |

The `[ACTIVE]` chip and the 10-block bar on commitment rows give way to `2 of 4` and the lit tiles.

### 5.3 Clickable parts

Per `CLICKABLE_TEXT.md`: **link** goes somewhere, **action** does something. A scope line is a link (to the faction's page). A leg tile on a held row is an action (deliver this leg). Offer rows keep press-edge selection and never accept on a press. All of this waits for #288, which moves the board's verb cells, rows and page arrows to `ClickableText` first.

### 5.4 When to speak

The language's rule (§8 of the doc) is one information law per element: a statement comes up with probability 1 − e^(−D), D being the relative entropy of the reading from what was last said. Applied to the page:

- **Baseline.** Each leg remembers `shown_p`: its marginal when the row was last selected, locked or accepted (which resets it). Board state, not saved.
- **News.** A leg's news is `D = relative_entropy(quote_p, shown_p)` (`GlyphLanguage.relative_entropy`). A row is news when the legs' D sum makes 1 − e^(−D) exceed one half, which is D > ln 2, about 0.69 nats. That is a coin wobbling (.5 to .6 is 0.02: quiet) against a certainty breaking (.9 to .1 is 1.8: news). The cut is the point where a mention is more likely than not. It is the one number in this section I chose. A page that must be the same for the rig and the player cannot use the random draw the chatter uses.
- **Shown.** A news row gets its ▲ or ▼ and nothing else: no flash, no sound, no animation, no reordering. Quiet rows show no arrow. Today an arrow shows whenever the *integer* ask changed on the last 1 s heartbeat (`_quote_arrow` reads `quote_moved`), so small drift flickers every second. The arrow now means "moved since you last looked".
- **Settled or not.** A live quote is a forecast (`~`). A locked or table number is settled and carries no `~`.

## 6. Order of work

Each step is separately mergeable with its tests. `QuestBoard.gd` has **one writer at a time**, and #288 goes first.

| # | Step | Touches | Tests | Moves in play? |
|---|---|---|---|---|
| 1 | `GlyphTile` alone | `UI/Widgets/GlyphTile.gd`; a number helper beside `CostFormat` | geometry: minimum 44 px, number above emoji, each of the four states, sign | No. Nothing uses it yet. |
| 2 | Legs in the data model; every existing contract is a one-leg contract | `Contract.gd`, `MarketLattice.quote_leg`/`requote`, `Quest.defaults`, `QuestPipeline` | one-leg contract equals today's dict, field for field; `legs` round trip; every test in §3.4 still passes unedited | No. |
| 3 | Per-leg delivery in Commitments | `QuestManager.complete_leg`, `fail_quest`, `_held_count`, save version 11, `quest_leg_delivered` | hands arithmetic; per-leg standing; abandon per leg left; save round trip of a half-delivered bundle; `settle_leg` under `pay_born` true and false | Only for a bundle, and none exist yet. |
| 4 | The lattice proposes multi-leg contracts | `propose_neighborhood_offers_scoped`, `propose_faction_offers` (the grouping in §2.1) | grouping is deterministic given a seed; runs of at most 6; a one-emoji overlap yields today's contract; a rig run counts legs per board | Yes. The market starts offering bundles. |
| 5 | The market page redrawn in tiles | `QuestBoard.gd` (after #288), scope lines, news rule | text-form snapshot of the three rows in §5.1; the news rule on fixed marginals; keys unchanged | Yes. The page changes. |

Steps 1 to 3 change nothing a player sees. Drive step 4 through the rig before step 5.
## 7. Risks and what is not known

| Risk | Detail |
|---|---|
| #286 undecided | Per-leg settlement carries the decision as a flag. Until it is answered, a tile cannot say whether a hidden payout exists. |
| Born correlation | Delivering one leg collapses its qubit and can move a correlated qubit's marginal, so a later leg's Born outcome depends on delivery order. This is true of N separate contracts too. Not measured. |
| Hand pressure | A 6-leg contract fills the hands, so every other accept is refused until a leg lands. Not verified in play. |
| Two truths for the head leg | `resource`/`quantity` mirror the next open leg. One writer and a test keep them in step. Any site that writes them directly would break the mirror. |
| Reward plan per leg | N legs mean N reward plans, so a bundle can pay more than one contract of the summed quantity. The same holds for N singles. Not checked against the economy. |
| `+` and ln 2 | Two chosen conventions: `+` on pay tiles (§4) and the news cut (§5.4). Both are easy to replace. |

## 8. Open for the owner

Only real choices. Each has the default taken.

| # | Choice | Default taken |
|---|---|---|
| 1 | Issue #286: does a delivery also pay the hidden Born outcome? (a) advertised only, (b) show the extra roll before the deal, (c) as now. | None. Settlement takes a flag and works under any answer. |
| 2 | Does a leg take a hand? | Yes. Six is one number: six hands, six legs, six per step. |
| 3 | Can a bundle be partly accepted when hands are short? | No. The whole contract is refused with the shortfall named. |
| 4 | Is the lock on the contract or on its legs? | The contract. One row, one slot. |
| 5 | Do the pay tiles carry `+`? | Yes, so the sign law covers both sides. |
