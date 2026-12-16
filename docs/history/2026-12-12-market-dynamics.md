# Market dynamics at the Millwright's Union step (2026-12-12)

Owner's ruling (12 Dec): high prices stand. The market is attached to the state, so a
dear quote is a bad moment to buy, not a bug. Nothing here changes a price, cap, cost,
yield or predicate. This note measures how the quote moves and what a player can do.

Method: `🍄/🧪/market_time_probe.py` boots a fresh player-parity lane (RIG_UNLOCK_ALL=0, no
injection), drives the honest opening to the first Village Millwright delivery, then reads
the board with the read-only rig verb `market_quote` and presses honest keys. Headless,
one run at a time. 30+ boots. Every number is tagged **M** (measured) or **F** (forecast).
Unmeasured is **DARK**, never zero.

## 1. What an ask is (read from `MarketLattice.quote`, confirmed by readings)

`ask = round(min(cap, (kT*(-ln p_live) + kT*|ln p_live - ln p_prior|) * standing))`,
p floored at 1e-6, kT = 10*(1 + s_norm) from the Village's live entropy.

| Offer kind | p_prior | ask reduces to | Measured range (standing 1.0) |
|---|---|---|---|
| 👥 (Hearth/Millwright, uncapped) | 0.0 | `kT * 13.8155` (independent of p_live) | 191 to 272 (M, 999 samples, 320 sim-s) |
| 🍞 (uncapped) | 1.0 | `2 kT (-ln p_live)` | 2 to 75 (M) |
| any, `ask_cap` 8 (a re-dealt live-quest faction) | n/a | min(8, ...) | 2 to 8 (M); cap binds on 👥 and ⚙ |

- Standing factor read 1.0000 in every sample (M), including before and after one kept
  Millwright delivery. Delivering does not move the quote at this point of the opening (M, n=1).
- Wallet 👥 on arrival: 85 to 113 (M, 17 arrivals). The 👥 ask never came under 191, so the
  👥 offer is out of reach on every boot (M). The gap is at least 78.
- 👥×267 on a wallet of 85 reproduced: 👥 ask 252 to 272 at kT 18.2 to 19.7 (M).

## 2. (a) Left alone

| Quantity | Result |
|---|---|
| Clock | stride 1: 0.2 sim-s per wall-s; `=` x3 gives stride 8 (1.6); x5 gives 32 (6.4) (M) |
| Behaviour | oscillates around a fixed band; no drift over 320 sim-s (M: every 30 sim-s window has the same min and max) |
| Period | peaks 3.2 to 3.3 sim-s apart at stride 1 (M, 4 cycles); mean 2.6 over 123 peaks at stride 8, sub-peaks included (M). In wall time: about 16 s at normal, 2 s at x8, 0.5 s at x32 |
| kT amplitude | 13.9 to 19.7, so the 👥 ask 191 to 272 (M) |
| 🍞 amplitude | p_live 0.02 to 0.98, so the 🍞 ask 2 to 75 (M) |
| Normal vs max clock | same band, same shape; only wall time per cycle changes (M) |
| Boot to boot | the trajectory is the same: identical p(👥) windows in every control and action boot (M, 10 boots). Randomness lives in the deal, not the state |
| E key on the Deals page | **pauses the whole world** ("time paused, F plays on") and re-deals nothing. Sim clock froze at the first E and stayed frozen through further E, Escape, reopen (M, 4 boots). F resumed it (M) |
| Reopening the board (Escape, C, Y) | **re-deals the pool with fresh random issuers**; no sim time spent (M, 17 reopens in one boot) |

So the old drive's "refresh" (E x10) did the opposite of refreshing: it froze the price.

## 3. (b) Honest actions, each alone (n=1 per action, against a 20-sample control)

Effect on the 👥 ask is kT*13.8155; compare with the control's after-window
(kT 14.0 to 18.4, mean 16.5, M).

| Action | Wallet change | Effect on the quote | How fast |
|---|---|---|---|
| Control (wait) | none | none | n/a |
| Attend Village plots (Ace F) | 🍞 -3 | none beyond control | n/a |
| Strike+attend+gather x3 plots | 👥 -3, 🧺 -3, 🍞 +8 | none beyond control (kT 14.2 to 19.6) | n/a |
| Mass strike (shift-select, R) | none seen; DARK whether the strike landed | none beyond control | n/a |
| Gather alone (Q) | none seen (needs an attended plot) | none | n/a |
| Druid spin on plot G (👥/🍞 register): R | none | p(👥) 0.42 to 0.22 at once, 🍞 ask up | gone in about 2 sim-s |
| Druid spin: Q | none | p(👥) 0.47 to 0.81 at once, 🍞 ask down | gone in about 3 sim-s |
| Plant (Icon, Add Icon 🌾/👥) | 🌱 -5, 👥 -13 | adds a qubit: kT mean 18.9 vs 16.5, so 👥 ask +33 (dearer) | holds across the 8 sim-s window (n=1) |
| One kept Millwright 🍞 delivery | 👥 +2 | standing 1.0000 before and after; none | n/a |

Nothing a player can do in 20 sim-minutes brings the 👥 ask near the wallet: asks are 191+
and the three wallet-moving actions move 👥 by single digits per round (M). Gathering 80
or more 👥 at that rate is not reachable; the yield at scale is **DARK** (not measured past
a few rounds).

## 4. (c) Cheap boot or dear boot

| Pool at arrival (Millwright slice) | Count (M) |
|---|---|
| Capped set: 👥, ⚙, 🍞 all at ask 8 | 4 of 17 |
| 🍞 only, uncapped (ask 16 to 33) | 5 of 17 |
| 🍞 and 👥 (👥 252 to 259) | 6 of 17 |
| 👥 only (256 to 263): **dear** | 2 of 17 |

Re-deals in one boot (17 reopens): capped 8, 🍞 only 2, 🍞+👥 1, 👥 only (**dear**) 6. Over
both samples: 8 of 34 dear (24%, M); the earlier "1 in 3" is within that scatter.

What separates them: the random issuer roll on the four neighbourhood offers (🔥 🍞 ❄ 👥).
The state is the same every boot and the drive's earlier play is the same every boot, so
neither separates them (M). When no Millwright issuer lands among the four, the live-quest
board adds three capped offers (ask <= 8). When Millwright lands only on 👥, nothing is
affordable.

## 5. (d) Cheapest honest route from a dear boot

Close and reopen the board (Escape, C, Y). Cost: zero sim time, about 3 wall-seconds.
Per reopen 11 of 17 pools held an affordable Millwright offer (65%, M, one boot);
so about 1.5 reopens on average and P(6 dear in a row) near 0.2% (F, independence assumed).
Waiting for a swing cannot help a 👥-only pool (the band is 191 to 272 against a wallet of
85 to 113, M). Waiting only helps an offer whose band overlaps the wallet; a 🍞 offer's
band always does.

## 6. The patient drive

`honest_opening.py: patient_pick` replaces "10 refreshes and give up": look, re-deal
(close and reopen) up to 6 times, then let the clock run at stride 8 and watch the asks
for a swing into reach, repeat. Budget 1200 sim-s (20 sim-minutes), 1500 wall-s backstop. A
budget spent ends in `PRICE UNREACHABLE in N sim-s (...)` with the price series, the
actions tried and the wallet. Same routine for every faction's offer. It sends no seam:
only key presses and read verbs (`market_quote` is read-only).

Eight full-drive runs (`tests/test_honest_opening.py`, SW_SKIP_LONG unset, through new_voices):

| Result | Count (M) |
|---|---|
| Passed | 8 of 8 (146 s to 204 s wall each) |
| Village Millwright price dear on arrival (first look had nothing in reach) | 3 of 8 (runs 4, 7, 8) |
| Brought into reach by re-dealing | 3 of 3: 3, 1 and 1 re-deals; no clock wait needed |
| Sim time spent on those | 2.3, 0.2, 0.3 sim-s (M); wall 13.6, 3.4, 4.8 s |
| Hearth Keepers 🌱 plant buy dear on arrival | 1 of 2 (run 7; 1 re-deal) |

The unreachable-price report path is pinned by a scripted-rig test, not yet seen in the real
game (DARK there): no real boot has stayed dear through six re-deals.
