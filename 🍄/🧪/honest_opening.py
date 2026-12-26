#!/usr/bin/env python3
"""The campaign's first acts, played honestly from a fresh game, one snapshot per act.

HONEST means: player parity (below); time passes only by Hats.wait_sim (the session
clock) or the Ace's play verbs pressed through Hats, never by a wall-clock sleep;
resources only from play; places are reached by Chart and Up (tree_walk); the only
harness act is a RESUME, which loads one story-shelf snapshot with load_game_path
before the first key. The drive runs acts 0-6, to island_free.

PLAYER PARITY: RIG_UNLOCK_ALL=0 (locked hats/menus redirect), resource
injection OFF, no fire_flag / grant_standing / time_skip / accept_quest /
complete_or_claim. Every accept, delivery and mechanic is a KEY PRESS;
waiting is sim time passing (a world with nothing attended runs none, so the
drive attends a plot or plays on from a pause first, as a player would). Reads
(clock, story_flags, story_offers, active_quests, resource_snapshot, overlay_text,
biome_slots, board_state) are orientation only — what a sighted player reads
off the screen.

Stages, in order (the drive stops at the first that does not happen, and says
why):
  act0:<step>         each lesson signs itself, is done, and pays itself
  first_harvest       fired from the capstone reap
  arc_handover        signs and pays itself when it fires
  village_stirs       signs itself when it opens
  millwright:+N       kept Millwright deliveries via the Village board's market
  village_stirs:claimed   its bar filled and it paid itself (teaches 💨/🔨)
  first_breath … new_voices   the Icon hat: berry ritual, then plant a known word
  woodlot_door + spring_door  Captain R (Chart) until both biomes stand
  woodlot_contact, lumber_flows   kept Millwright deliveries (standing ladder)
  spring_contact, spring_connects kept Hearth Keepers deliveries
  woodlot_wakes, spring_wakes     Grow 🪵/🪓 and 💧/🌊 into the Village
  timber_rhythm, pond_depths, pond_breathes   deliveries, then the spring's two stills
  forest_evolving … loop_remembers   act 3: the forest's berries, then its banked angle
  mill_wakes, mill_master            the Village's second way of running, then eight words
  village_identity … serfs_ledger    act 4: more words; the commons path, Accepted on the Arc
  ledger_opens, edge_of_the_enclave  act 5: Chart the Ledger, then fourteen words
  empire_imposes, island_free        act 6: wait for both gaps (Cull a spare word if needed)
After each act the newest story-shelf row of that act's beats is banked. A row is
written when its beat FIRES, so a resume first finishes what the snapshot holds.
Gathering spends 🧺; when the baskets run dry the drive keeps the Hearth
Keepers' standing 👥→🧺 Village trade (the spec's rescue), as a player would.

    python3 🍄/🧪/honest_opening.py [--through act3]      # its own lane, prints JSON
    python3 🍄/🧪/honest_opening.py --resume-act act2 --resume-path <snapshot.tres>
Library use (tests/test_honest_opening.py, tests/test_honest_campaign.py):
drive(rig, through=..., resume={"act": .., "path": ..}) -> report dict.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import time
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from hat_keys import Hats, MenuKeys  # noqa: E402
import tree_walk  # noqa: E402

_RUNNER_ROOT = Path(__file__).resolve().parents[1] / "\U0001F39B️"  # 🍄/🎛️
_RUNTIME = Path(__file__).resolve().parents[2] / "Core" / "Quests" / "data" / "campaign_runtime.json"
SEL_KEYS = ["g", "h", "j", "k", "l", ";"]
ACT0 = ["wayfinding", "core_loop", "superposition", "entanglement", "contracts", "reap_season"]

# Verbs this drive is allowed to send. Everything else would be a seam a
# player does not have.
READ_VERBS = {"story_flags", "story_offers", "active_quests", "resource_snapshot",
              "overlay_text", "biome_slots", "board_state", "instrument_state",
              "confirm_state", "ui_unlocks", "berry_state", "plot_glance",
              "submenu_state", "quest_projection", "market_quote", "hint_ledger",
              "hat_keys", "hat_table", "parity_state", "world_tree", "menu_pages",
              "known_icons", "story_shelf", "clock", "quest_pred_scores", "energy_variance"}
INPUT_VERBS = {"press_key"}
# The one harness act: a resume loads a banked story-shelf snapshot, once, before the first key.
RESUME_VERBS = {"load_game_path"}


# Every key the drive sends is counted in one of three classes, per act:
#   menu  the quest board, market, deal rows, pages, the clock, escape
#   farm  verbs and plot selection (the work on the plots)
#   nav   hat changes and biome changes (moving the instrument, not working it)
PRESS_CLASSES = ("menu", "farm", "nav")
ACTS = ("setup", "act0", "act1", "act2", "act3", "act4", "act5", "act6")
DRIVEN_ACTS = ACTS[1:]
_FLAGS = _RUNTIME.parent / "story_flags.json"


def beats_of(act):
    """The beat ids of campaign act `act` ("act2" -> 2), as compiled."""
    data = json.loads(_FLAGS.read_text(encoding="utf-8"))
    flags = data.get("flags", data) if isinstance(data, dict) else data
    return {f["id"] for f in flags if f.get("act") == int(act[3:])}


def arc_places(quest):
    """The names from the place of the arc holding `quest` up to the root, as the compiled
    campaign has them: its lesson's arc, else its beat's (as ArcPage reads them); [] when it
    sits in no arc."""
    data = json.loads(_RUNTIME.read_text(encoding="utf-8"))
    held = (data["lesson_arcs"].get(str(quest.get("tutorial_teaches", "")))
            or data["beat_arcs"].get(str(quest.get("source_flag", ""))))
    if held is None:
        return []
    at = next(a["at"] for a in data["arcs"] if a["id"] == held["arc"])
    nodes = data["world_tree"]["nodes"]
    return [next(n["name"] for n in nodes if n["path"] == at[:depth]) for depth in range(len(at), 0, -1)]


class HonestDrive:
    def __init__(self, rig, log=print):
        self.rig = rig
        self.n = 0
        self.sent = 0          # every press_key sent, whatever its class
        self.act = "setup"
        self.counts = {a: {k: 0 for k in PRESS_CLASSES} for a in ACTS}
        # Hats and verbs are pressed by name: the keys come from ToolConfig via the rig.
        self.hats = Hats(self.t, press=self._hat_press)
        self.menu = MenuKeys(lambda k, settle=6: self.press(k, settle=settle, kind="menu"), read=self.t)
        self.hat_switches = {a: 0 for a in ACTS}       # every top-row hat key pressed
        self.loop_hat_switches = {a: 0 for a in ACTS}  # of those, inside attend / strike / gather / reap
        self.loop_verbs = {a: 0 for a in ACTS}         # attend / strike / gather / reap presses
        self._in_loop = False
        self._hat_key_set = None
        self.nav_keys = {}                             # key -> presses of kind "nav"
        self._ring_keys = set()                        # T Y U I O P keys the walks pressed
        # What the patient wait keeps (patient_pick starts it afresh for each purchase); here so
        # let_clock_run can be called on its own.
        self._sim_elapsed, self._sim_last = 0.0, None
        self._series, self._acts = [], {}
        self._attend_refused = self._resume_refused = None
        self.log = log
        self.report = {"reached": [], "stopped_at": None, "why": None, "notes": [], "shelf": {},
                       "deliveries": 0}

    # ---- the only two doors into the game -------------------------------
    def t(self, action, timeout=60, **kw):
        assert action in READ_VERBS | INPUT_VERBS, "honest drive refused verb %s" % action
        self.n += 1
        if action == "press_key":
            self.sent += 1
        return self.rig.run_turn(self.n, action, timeout_s=timeout, **kw)

    def press(self, k, settle=8, shift=False, ctrl=False, kind="menu", **how):
        """The one place a key is sent. `kind` classifies it: menu, farm or nav. `how` is
        whatever else the table's chord asks of the press; it is passed through."""
        assert kind in PRESS_CLASSES, "unclassified press %r" % kind
        self.counts[self.act][kind] += 1
        if kind == "nav":
            self.nav_keys[k] = self.nav_keys.get(k, 0) + 1
        return self.t("press_key", key=("ctrl+" + k) if ctrl else k, shift=shift, settle_frames=settle, **how)

    def _hat_press(self, key, settle=8, shift=False, ctrl=False, kind="farm", **how):
        # A press of a top-row hat key is a hat switch. Those made inside a farm verb
        # (the keyboard loop: attend, strike, gather, reap) are counted apart.
        if kind == "nav" and key in self._hat_keys():
            self.hat_switches[self.act] += 1
            if self._in_loop:
                self.loop_hat_switches[self.act] += 1
        return self.press(key, settle=settle, shift=shift, ctrl=ctrl, kind=kind, **how)

    def _hat_keys(self):
        if self._hat_key_set is None:
            self._hat_key_set = {h["hat_key"] for h in self.hats.table()}
        return self._hat_key_set

    def press_report(self):
        """Presses by act and class, with the totals; `total` equals every key sent."""
        per_act = {a: dict(c, total=sum(c.values())) for a, c in self.counts.items()}
        by_class = {k: sum(c[k] for c in self.counts.values()) for k in PRESS_CLASSES}
        return {"by_act": per_act, "by_class": by_class,
                "total": sum(by_class.values()), "sent": self.sent,
                "hat_switches": dict(self.hat_switches),
                "loop_hat_switches": dict(self.loop_hat_switches),
                "loop_verbs": dict(self.loop_verbs),
                "nav_keys": dict(self.nav_keys)}

    # ---- named presses (one place per kind of key) -------------------------
    def go_biome(self, key, settle=6):
        return self.press(key, settle=settle, kind="nav")

    def select_plot(self, key, settle=4, mark=False):
        return self.press(key, settle=settle, shift=mark, kind="farm")

    def unmark_plots(self):
        return self.press("'", settle=6, kind="farm")

    def _loop_verb(self, hat, verb, settle, chord=None):
        """One verb of the farm loop, pressed by hat and verb name: the hat is worn
        first when it is not already (a counted hat switch), then its key."""
        self._in_loop = True
        try:
            self.loop_verbs[self.act] += 1
            return self.hats.verb(hat, verb, settle=settle, chord=chord)
        finally:
            self._in_loop = False

    def attend(self, settle=8, mass=False):
        return self._loop_verb("captain", "attend", settle, "shift" if mass else None)

    def strike(self, settle=10, mass=False):
        return self._loop_verb("ace", "measure", settle, "shift" if mass else None)

    def gather_bank(self, settle=8, mass=False):
        return self._loop_verb("captain", "pop", settle, "shift" if mass else None)

    def reap_season(self, settle=12):
        return self._loop_verb("captain", "reap", settle)

    def wait(self, sim_s=0.2):
        """Let `sim_s` seconds of the session clock pass (Hats.wait_sim). A paused or
        dormant world runs no time, so it is woken first, as a player would; a world
        that cannot be woken has nothing to wait for, and the report says so."""
        if any(self.attention_state()) and not self.wake_world(
                self.t("biome_slots").get("active", "")):
            self.report["notes"].append("wait: the world stayed still (%s)" % (
                self._resume_refused or self._attend_refused))
            return
        self.hats.wait_sim(sim_s, timeout=self.WAIT_TIMEOUT_S)

    WAIT_TIMEOUT_S = 300.0       # wall-clock backstop of one wait, not a game number

    # ---- reads -----------------------------------------------------------
    def offers(self):
        return self.t("story_offers").get("story_offers", []) or []

    def actives(self):
        return self.t("active_quests", full=True).get("quests", []) or []

    def flags(self):
        return self.t("story_flags").get("flags_fired", {}) or {}

    def wallet(self):
        r = self.t("resource_snapshot").get("resources", {})
        return (r.get("resources", r) or {})

    def lines(self):
        return [str(x.get("text", "")).strip() for x in (self.t("overlay_text").get("lines", []) or [])]

    def is_charted(self, name):
        """Whether `name` is a charted place the player can stand in now."""
        return name in self.t("biome_slots").get("charted", [])

    def to_biome(self, name, settle=10):
        """Stand in `name` by the presses a player makes (tree_walk.walk_to reads the
        report, presses through the hat table and the ring keys, re-reads after each).
        The presses are reported through record_walk."""
        return tree_walk.walk_to(self, name)

    def record_walk(self, name, presses):
        """Every walk and Chart tree_walk presses for this drive, in the report and the log."""
        self.report.setdefault("walks", []).append(
            {"act": getattr(self, "act", ""), "to": name, "presses": [list(p) for p in presses]})
        self._ring_keys.update(str(v).lower() for k, v in presses if k == "ring")
        self.log("  walk to %s: %s" % (name, " ".join("%s:%s" % (k, v) for k, v in presses)))

    def reached(self, stage):
        self.log("  ✓ %s" % stage)
        self.report["reached"].append(stage)

    def stop(self, stage, why):
        self.log("  ✗ stopped at %s: %s" % (stage, why))
        self.report["stopped_at"] = stage
        self.report["why"] = why
        return self.report

    def step_live(self, teach):
        for q in self.offers():
            if str(q.get("tutorial_teaches", "")) == teach:
                return "offer", q
        for q in self.actives():
            if str(q.get("tutorial_teaches", "")) == teach:
                return "active", q
        return "", {}

    def past(self, teach):
        idx = ACT0.index(teach)
        live = {str(q.get("tutorial_teaches", "")) for q in self.offers() + self.actives()}
        if any(later in live for later in ACT0[idx + 1:]):
            return True
        return not any(s in live for s in ACT0) and "first_harvest" in self.flags()

    # ---- UI rows ---------------------------------------------------------
    def row_key_for(self, snippet):
        """Row key ([G]/[H]/…) whose rendered text contains snippet.
        A row's issuer header (`ledger/<beat name>@tag ...`) is drawn BEFORE its key
        chip, so scanning it would credit the beat name to the row above; a player
        reads the title under the chip, so the headers are skipped."""
        cur = None
        for s in self.lines():
            m = re.match(r"^\[([A-Z;])\]$", s)
            if m:
                cur = m.group(1)
                continue
            if re.match(r"^[^\s/]+/.+@[0-9a-f]{4}\b", s):
                continue
            if cur and snippet in s:
                return cur
        return None

    def screen_rows(self):
        """{row key: [text lines under it]} for the rows on screen now."""
        rows, cur = {}, None
        for s in self.lines():
            m = re.match(r"^\[([A-Z;])\]$", s)
            if m:
                cur = m.group(1)
                rows.setdefault(cur, [])
                continue
            if cur is not None and s:
                rows[cur].append(s)
        return rows

    def screen_deals(self):
        """{row key: [faction, operator line]} for the rows on the Deals page now. The page's
        header is the issuer's scope (`faction/<name>@tag`); each row is [key chip][glyph line]."""
        rows, cur, faction = {}, None, ""
        for s in self.lines():
            m = re.match(r"^faction/(.+?)@", s)
            if m:
                faction, cur = m.group(1), None
                continue
            m = re.match(r"^\[([A-Z;])\]$", s)
            if m:
                cur = m.group(1)
                continue
            if cur is not None and s.startswith("|"):
                rows[cur] = [faction, s]
                cur = None
        return rows

    def read_deals(self):
        """The Deals rows on the screen, read once as a player reads them. The page is one node
        kept across renders, so once the board reports rows its page is drawn: a board that
        holds offers or deals and a screen that shows no row is a fault, and it raises with what
        the screen showed instead of waiting for it to mend. No offers and no held deals is an
        empty read."""
        rows = self.screen_deals()
        if rows:
            return rows
        bs = self.t("board_state")
        if bs.get("offers") or bs.get("commitments"):
            raise RuntimeError(
                "the board holds %d offers and %d held deals but the Deals page shows no row; "
                "deal_page=%s; the overlay read: %s" % (
                    len(bs.get("offers") or []), len(bs.get("commitments") or []),
                    bs.get("deal_page"), json.dumps(self.lines(), ensure_ascii=False)))
        return rows

    def accept_on_arc(self, snippet, *, quest=None):
        return self.choose_story_row(snippet, quest=quest)

    def story_quest(self, snippet):
        """The offered or held story quest a row snippet names; {} when none does."""
        for q in self.offers() + self.actives():
            if snippet == self.snippet(q) or snippet in str(q.get("body", "")):
                return q
        return {}

    def walk_to_row_of(self, quest):
        """Stand where the Arc page lists `quest`: the place of its arc, or, while that
        place is not charted, the graph holding it (the page lists places directly under
        you). Standing there already presses nothing."""
        for name in arc_places(quest):
            if self.is_charted(name):
                self.to_biome(name)
                return

    def choose_story_row(self, snippet, *, quest=None):
        # The page shows the graph you stand in and the places under it: walk to
        # where this row is listed, then open the page once.
        self.walk_to_row_of(quest or self.story_quest(snippet))
        self.menu.open_arc()
        row = self.row_key_for(snippet)
        if row is not None:
            self.menu.pick_row(row.lower())
            self.menu.accept_row(12)
        self.menu.close()
        return row is not None

    def deal_row(self, qid):
        """The Deals page's own view of a held deal: its page and the key that addresses it
        there (the page groups held deals under their issuer, so the row is not a list index)."""
        for q in self.t("board_state").get("commitments", []) or []:
            if int(q.get("id", -1)) == int(qid):
                return q
        return None

    def claim_on_commitments(self, qid):
        # Held deals are lit among the offers on the Deals page.
        self.menu.open_market(6)
        bs = self.t("board_state")
        if str(bs.get("deals_view", "")) == "history":
            self.menu.leave_history()
        row = self.deal_row(qid)
        if row is None:
            self.menu.close()
            return False
        here = int(self.t("board_state").get("deal_page", 0))
        for _ in range(abs(int(row["page"]) - here)):
            self.menu.page(int(row["page"]) > here)
        self.menu.pick_row(SEL_KEYS[int(row["slot"])])
        self.menu.accept_row(12)
        self.menu.close()
        return True

    # ---- verbs -------------------------------------------------------------
    def strike_gather(self, biome, plot):
        self.to_biome(biome)
        self.select_plot(plot)
        self.attend()
        if not self.plot_attended(biome, plot):
            # Every probe is bound ("POP a measured terminal to free one"): strike and
            # gather what is held, then attend the wanted plot.
            self.release_probes()
            self.to_biome(biome)
            self.clear_marks()
            self.select_plot(plot)
            self.attend()
        self.strike()
        self.gather_bank()

    def baskets(self, wanted):
        """Hold `wanted` 🧺 for gathering: keep the board's standing 👥→🧺 trade while short."""
        for _ in range(4):
            if float(self.wallet().get("🧺", 0)) >= wanted or getattr(self, "_rescuing", False):
                break
            self._rescuing = True
            try:
                why = self.millwright_delivery("Hearth Keepers", pays="🧺")
            finally:
                self._rescuing = False
            if why:
                return "the baskets were not refilled: %s" % why
            self.report["notes"].append("basket rescue: Hearth Keepers 👥→🧺 trade kept")
        return None

    def release_probes(self):
        """Strike and gather every attended plot, place by place, so their probes are free
        again. A plot the chart holds keeps its probe."""
        for biome in self.t("biome_slots").get("charted", []):
            held = [p["key"] for p in self.field_plots(biome)
                    if p.get("attended") and not p.get("held_by_chart")]
            if not held:
                continue
            why = self.baskets(len(held))
            if why:
                self.report["notes"].append("release: " + why)
            self.to_biome(biome)
            self.clear_marks()
            for key in held:
                self.select_plot(key.lower(), settle=6, mark=True)
            self.strike(mass=True)
            self.gather_bank(mass=True)
        self.report["notes"].append("probes released: gathered every attended plot")

    def plot_attended(self, biome, plot):
        return any(p.get("attended") for p in self.field_plots(biome)
                   if p.get("key", "").lower() == plot.lower())

    def gather(self, resource, quantity, biome_names=("TheDemos", "Village"), rounds=60):
        for rnd in range(rounds):
            w = self.wallet()
            if float(w.get(resource, 0)) >= quantity:
                return True
            # Gathering spends 🧺. An empty basket is never a dead end: the
            # Hearth Keepers' standing Village trade (👥 → 🧺) is the rescue.
            # Attending spends bread; with none, the board's standing trade pays it (the
            # game's own line: "contracts pay it (Deals)").
            if float(w.get("🍞", 0)) < 2 and not getattr(self, "_rescuing", False):
                why = self.bread_rescue()
                if why:
                    self.report["notes"].append("bread rescue failed: " + why)
                    return False
            if float(w.get("🧺", 0)) < 2 and not getattr(self, "_rescuing", False):
                self._rescuing = True
                try:
                    why = self.millwright_delivery("Hearth Keepers", pays="🧺")
                finally:
                    self._rescuing = False
                if why:
                    self.report["notes"].append("basket rescue failed: " + why)
                    return False
                self.report["notes"].append("basket rescue: Hearth Keepers 👥→🧺 trade kept")
            held = self.holders(resource)
            if held:
                # The player reads which plot wears the word and works that one.
                self.strike_gather(*held[rnd % len(held)])
                continue
            for b in biome_names:
                if self.is_charted(b):
                    self.strike_gather(b, SEL_KEYS[rnd % 6])
        return float(self.wallet().get(resource, 0)) >= quantity

    # ---- acts 2-6: what a player fetches, grows and culls ------------------
    def holders(self, emoji):
        """(place, plot key) for every register of a charted place that carries `emoji`,
        as plot_glance shows the field (the axis is the word on the plot). The place
        you stand in is first."""
        here = self.t("biome_slots").get("active", "")
        out = []
        for p in self.t("plot_glance").get("plots", []):
            if p.get("empty") or emoji not in str(p.get("axis", "")):
                continue
            if self.is_charted(p.get("biome", "")):
                out.append((p["biome"], str(p["key"]).lower()))
        out.sort(key=lambda h: h[0] != here)
        return out

    def stock(self, emoji, quantity, tries=60):
        """Hold `quantity` of `emoji`: gather it from a register that carries it, or
        keep a trade that pays it. None when held, else why not."""
        for rnd in range(tries):
            if float(self.wallet().get(emoji, 0)) >= quantity:
                return None
            held = self.holders(emoji)
            if not held:
                faction = self.faction_paying(emoji)
                why = self.millwright_delivery(faction, pays=emoji) if faction else "no offer on the board pays it"
                if why:
                    return "no register carries %s and no trade paid it: %s" % (emoji, why)
                continue
            if emoji != "🍞" and float(self.wallet().get("🍞", 0)) < 2 and not getattr(self, "_rescuing", False):
                why = self.bread_rescue()
                if why:
                    return "out of 🍞 to attend with and no trade paid it: %s" % why
            if float(self.wallet().get("🧺", 0)) < 2:
                why = self.millwright_delivery("Hearth Keepers", pays="🧺")
                if why:
                    return "the baskets ran out and were not refilled: %s" % why
            biome, key = held[rnd % len(held)]
            self.strike_gather(biome, key)
        return "%s stayed at %s of %s after %d gathers (wallet %s)" % (
            emoji, self.wallet().get(emoji, 0), quantity, tries,
            json.dumps(self.wallet(), ensure_ascii=False))

    def faction_paying(self, emoji, biome="Village", looks=4):
        """The faction of some Deals row whose payout line names `emoji`, on `biome`'s board,
        re-dealing a few times as a player would; "" when none shows one."""
        self.open_deals(biome)
        for _ in range(looks):
            for _pg in range(8):
                for row in self.read_deals().values():
                    parsed = self.parse_deal_row(row) if row else None
                    if parsed and emoji in parsed[0]:
                        self.menu.close()
                        return row[0]
                before = int(self.t("board_state").get("deal_page", 0))
                self.menu.page(True)
                if int(self.t("board_state").get("deal_page", 0)) == before:
                    break
            self.menu.close()
            self.open_deals(biome)
        self.menu.close()
        return ""

    def bread_rescue(self):
        """Keep the board's trade that pays 🍞, as the refusal line says to. None when
        done, else why not."""
        self._rescuing = True
        try:
            faction = self.faction_paying("🍞")
            if not faction:
                return "no row on the board pays 🍞"
            why = self.millwright_delivery(faction, pays="🍞")
            if not why:
                self.report["notes"].append("bread rescue: a %s trade kept" % faction)
            return why
        finally:
            self._rescuing = False

    def overwritten(self, biome, before):
        """The words of `before` that `biome` no longer seats (a Grow must lose none)."""
        return list((Counter(before) - Counter(self.words_of(biome))).elements())

    def words_of(self, biome):
        """The (north, south) words seated in `biome`, in register order."""
        return [(q.get("north"), q.get("south"))
                for q in self.t("berry_state", biome=biome).get("qubits", []) or []]

    def atoms_of(self, biome):
        return {a for w in self.words_of(biome) for a in w}

    GROW_SEED = 5
    GROW_SOUTH = 13

    def grow(self, biome, word):
        """Captain Grow: seat the known word `word` (north, south) on a new register of
        `biome`. None on success, else why not."""
        north, south = word
        if (north, south) in self.words_of(biome):
            return None
        for emoji, qty in (("🌱", self.GROW_SEED), (south, self.GROW_SOUTH)):
            why = self.stock(emoji, qty)
            if why:
                return "could not stock %s×%d to grow %s/%s: %s" % (emoji, qty, north, south, why)
        self.to_biome(biome)
        self.clear_marks()
        before = self.words_of(biome)
        self.hats.verb("captain", "inject_icon", settle=10)
        seen = []
        for _page in range(6):
            sm = self.t("submenu_state")
            if not sm.get("in_submenu"):
                return "Grow opened no word picker in %s (wallet %s, seated %s)" % (
                    biome, json.dumps(self.wallet(), ensure_ascii=False), self.words_of(biome))
            for slot, o in (sm.get("slots") or {}).items():
                if not o or slot not in ("Q", "E", "R"):
                    continue
                seen.append("%s/%s" % (o.get("north"), o.get("south")))
                if o.get("north") == north and o.get("south") == south:
                    self.menu.pick_word(slot, settle=12)
                    lost = self.overwritten(biome, before)
                    if lost:
                        return "Grow %s/%s in %s destroyed %s (seated before %s, now %s)" % (
                            north, south, biome, lost, before, self.words_of(biome))
                    if (north, south) in self.words_of(biome):
                        self.log("  grew %s/%s in %s" % (north, south, biome))
                        return None
                    return "picked %s/%s but %s does not hold it (wallet %s)" % (
                        north, south, biome, json.dumps(self.wallet(), ensure_ascii=False))
            self.menu.next_words()
        self.menu.close()
        return "the picker in %s offers no %s/%s (saw %s)" % (biome, north, south, seen)

    CULL_BAIT, CULL_WOLF = 3, 13

    def cull(self, biome, word):
        """Captain Cull of `word`'s register in `biome`: cursor on its plot, the verb
        arms, the confirm key closes it. The price is 13 🐺 and 3 of each pole. None on
        success, else why not."""
        words = self.words_of(biome)
        if word not in words:
            return "%s does not hold %s/%s" % (biome, word[0], word[1])
        for emoji, qty in (("🐺", self.CULL_WOLF), (word[0], self.CULL_BAIT), (word[1], self.CULL_BAIT)):
            why = self.stock(emoji, qty)
            if why:
                return "could not stock %s×%d to cull %s/%s: %s" % (emoji, qty, word[0], word[1], why)
        self.to_biome(biome)
        self.clear_marks()
        self.select_plot(SEL_KEYS[words.index(word)])
        self.hats.verb("captain", "cull", settle=6)
        for _ in range(4):
            self.menu.confirm(6)
            if word not in self.words_of(biome):
                self.log("  culled %s/%s from %s" % (word[0], word[1], biome))
                return None
        return "Cull did not close %s/%s in %s: %s" % (
            word[0], word[1], biome, [str(h.get("text", "")) for h in self.t("hint_ledger").get("entries", [])[-2:]])

    def known_words(self):
        return [(i.get("north"), i.get("south")) for i in self.t("known_icons").get("icons", []) or []]

    # ---- act 0 ------------------------------------------------------------
    def run_lesson(self, teach, work):
        """Wait for the lesson to sign itself, then do its work until it is paid."""
        for _ in range(10):
            where, quest = self.step_live(teach)
            if where == "active" or (not where and self.past(teach)):
                break
            self.wait(0.1)
        if not where and self.past(teach):
            return None
        if where != "active":
            return f"{teach} did not sign itself ({where or 'missing'})"
        self.reached("act0:" + teach + ":signed")

        for rnd in range(12):
            why = work(rnd)
            if why:
                return why
            self.wait(0.1)
            where, quest = self.step_live(teach)
            if not where and self.past(teach):
                return None
        return f"{teach} never advanced (status {quest.get('status')}, progress {quest.get('progress')})"

    def clear_marks(self):
        if self.t("instrument_state").get("checked_plots"):
            self.unmark_plots()

    def field_plots(self, biome):
        return [p for p in self.t("plot_glance").get("plots", [])
                if p.get("biome") == biome and not p.get("empty")]

    def attend_field(self, biome):
        self.clear_marks()
        plots = self.field_plots(biome)
        focused = next((p["key"] for p in plots if p.get("focused")), None)
        for plot in plots:
            # Attended means a probe is bound; being in view is not the same.
            if not plot.get("attended"):
                key = plot["key"]
                if key != focused:
                    self.select_plot(key.lower())
                    focused = key
                self.attend()
        return [p["key"] for p in self.field_plots(biome) if not p.get("attended")]

    def wayfinding(self):
        # The lesson begins at home: Chart the Forest from the Demos.
        why = tree_walk.chart_here(self, "StarterForest")
        if why:
            return why
        plots = self.field_plots("StarterForest")
        if len(plots) < 2:
            return "StarterForest has fewer than two selectable plots"
        dark = self.attend_field("StarterForest")
        if dark:
            return f"StarterForest plots still dark before orbit grace: {dark}"

        # The lesson grants orbit after 25 seconds with the whole forest revealed.
        self.wait(6.0)   # QuestManager.ORBIT_GRACE_SEC (25 s) at 0.2 sim-s a second
        self.clear_marks()
        for plot in plots:
            self.select_plot(plot["key"].lower(), settle=6, mark=True)
        self.strike(settle=10, mass=True)
        self.gather_bank(settle=12, mass=True)
        # Mass Gather lets every probe go, so the forest is fog again. Attend it
        # again for Charge.
        dark = self.attend_field("StarterForest")
        if dark:
            return f"StarterForest plots still dark after Mass Gather: {dark}"

    def act0(self):
        self.act = "act0"
        dk, fk = "TheDemos", "StarterForest"

        def core_loop(rnd):
            tree_walk.walk_to(self, dk)
            self.strike_gather(dk, SEL_KEYS[rnd % len(SEL_KEYS)])

        def contracts(rnd):
            if rnd == 0:
                self.to_biome("Village")
                return self.millwright_delivery(pays="🍞", biome="Village")

        def wayfinding(rnd):
            if rnd == 0:
                return self.wayfinding()

        def superposition(rnd):
            self.to_biome(fk)
            self.select_plot(SEL_KEYS[rnd % len(SEL_KEYS)])
            self.attend()
            self.hats.verb("druid", "hadamard", settle=8)

        def entanglement(_rnd):
            self.to_biome(fk)
            self.hats.wear("operator", settle=4)
            self.clear_marks()
            self.select_plot("g", settle=6, mark=True)
            self.select_plot("h", settle=6, mark=True)
            self.hats.verb("operator", "build_gate", settle=10, wear=False)
            self.hats.verb("operator", "remove_gates", settle=12, wear=False)
            self.wait(0.2)

        def reap_season(rnd):
            if rnd == 0:
                for biome in (fk, dk):
                    self.to_biome(biome)
                    dark = self.attend_field(biome)
                    if dark:
                        return f"{biome} plots still dark before the reap: {dark}"
                self.reap_season(settle=12)

        works = {"wayfinding": wayfinding, "core_loop": core_loop,
                 "superposition": superposition, "entanglement": entanglement,
                 "contracts": contracts, "reap_season": reap_season}
        for lesson in ACT0:
            before = self.sent
            why = self.run_lesson(lesson, works[lesson])
            # A lesson already met when it is offered takes no press: the report says which.
            self.report.setdefault("lesson_presses", {})[lesson] = self.sent - before
            if why:
                return why
            self.reached("act0:" + lesson)
        return None

    # ---- act 1 ------------------------------------------------------------
    def wait_flag(self, fid, tries=10):
        for _ in range(tries):
            if fid in self.flags():
                return True
            self.wait(0.1)
        return fid in self.flags()

    def offer_for(self, fid):
        for q in self.offers():
            if str(q.get("source_flag", "")) == fid:
                return q
        return {}

    def active_for(self, fid):
        for q in self.actives():
            if str(q.get("source_flag", "")) == fid:
                return q
        return {}

    def snippet(self, q):
        name = str(q.get("display_name", "")).strip()
        body = str(q.get("body", "")).strip()
        return name or body.split(" — ")[0][:24].rstrip(".") or str(q.get("faction", ""))

    def accept_beat(self, fid):
        """Accept fid's offer on the Arc tab: select the row titled with the
        beat's name, press R. If R signs a DIFFERENT offer than the row shown
        (seen: the Arc cursor can sit on another row than the one drawn as
        open), note it as a finding and try again — that offer is on the road
        too, so the drive keeps going the way a player would."""
        for _attempt in range(4):
            q = self.offer_for(fid)
            if not q:
                return True
            before = {str(o.get("source_flag", "")) for o in self.offers()}
            title = self.snippet(q)
            self.accept_on_arc(title, quest=q)
            after = {str(o.get("source_flag", "")) for o in self.offers()}
            if fid not in after:
                return True
            other = sorted(before - after)
            if other:
                self.report["notes"].append(
                    "Arc R on the row titled %r signed %s instead" % (title, ", ".join(other)))
        return not self.offer_for(fid)

    # ---- patience: a price is read over time, as a player reads a board ------------
    # A board's asks are live quotes of the Village's own state (MarketLattice.quote), so a
    # price that is out of reach now is a bad moment, not a verdict. Measured
    # (docs/history/2026-12-12-market-dynamics.md): asks swing with a ~3.3 sim-s period; the
    # board is re-dealt, with fresh random issuers, every time it is closed and reopened (E
    # does NOT re-deal: it pauses the world); a re-deal costs no sim time. So a player looks,
    # re-deals a few times, and only then lets the clock run and watches for the swing.
    SIM_WRAP_S = 20.0            # market_quote.sim_s is the Village clock modulo this
    PATIENT_BUDGET_SIM_S = 1200.0  # 20 sim-minutes of looking per purchase, then report
    PATIENT_BUDGET_WALL_S = 1500.0
    REDEALS_PER_WAIT = 6
    NEAR = 6                     # a contract the wallet covers, or one a few strikes away
    GATHER_REACH = 60            # the most a player gathers to keep one contract

    def sim_poll(self):
        """Read the quote inputs and keep a running count of simulated seconds passed."""
        q = self.t("market_quote")
        s = float(q.get("sim_s", -1.0))
        if s >= 0.0:
            last = getattr(self, "_sim_last", None)
            if last is not None:
                self._sim_elapsed = getattr(self, "_sim_elapsed", 0.0) + (s - last) % self.SIM_WRAP_S
            self._sim_last = s
        return q

    def open_deals(self, biome):
        self.to_biome(biome)
        self.menu.open_market(8)

    @staticmethod
    def parse_deal_row(row):
        """(pay side, ask resource, ask quantity) off one Deals row [faction, operator line
        |pay>< ask|], or None for a row that is not a one-ask offer line."""
        m = re.match(r"^\|(.+?)⟩⟨(\d+)~?(\S+?)\|", row[1] if row and len(row) > 1 else "")
        return (m.group(1), m.group(3), int(m.group(2))) if m else None

    def deal_detail(self):
        """The selected row's muted detail line, read off the page as a player reads it."""
        return " ".join(str(x.get("text", "")).strip()
                        for x in (self.t("overlay_text", under="DealDetail").get("lines", []) or [])).strip()

    def find_offer_row(self, faction, pays, res, qty):
        """Read the Deals page as it is now, from its first page forward, and return
        (key, page, qty on the row) for the row of `faction` that pays `pays` (when given)
        and asks `res`, the quantity nearest `qty`; None when no page shows one."""
        for _ in range(8):
            if int(self.t("board_state").get("deal_page", 0)) == 0:
                break
            self.menu.page(False)
        found = None
        for pg in range(8):
            for key, row in self.read_deals().items():
                parsed = self.parse_deal_row(row) if key in "GHJKL;" and row and row[0] == faction else None
                if parsed is None or parsed[1] != res or (pays and pays not in parsed[0]):
                    continue
                if found is None or abs(parsed[2] - qty) < abs(found[2] - qty):
                    found = (key, pg, parsed[2])
            if found is not None:
                return found
            before_pg = int(self.t("board_state").get("deal_page", 0))
            self.menu.page(True)
            if int(self.t("board_state").get("deal_page", 0)) == before_pg:
                break
        return None

    def scan_deals(self, faction, pays):
        """One look at the board: (best, seen) where best = (short, key, {resource, quantity}, page)
        for the offer of `faction` nearest the wallet."""
        have = self.wallet()
        best, seen = None, []
        # The page shows one issuer's slice: walk the pages (d) from the first (a).
        for _ in range(8):
            if int(self.t("board_state").get("deal_page", 0)) == 0:
                break
            self.menu.page(False)
        for pg in range(8):
            for key, row in self.read_deals().items():
                if key not in "GHJKL;" or not row or row[0] != faction:
                    continue
                # row = [faction, operator line]: |pay⟩⟨ask|, one-ask offers only here
                parsed = self.parse_deal_row(row)
                if parsed is None:
                    continue
                pay_side, res, qty = parsed
                if pays and pays not in pay_side:
                    continue
                seen.append("%d%s" % (qty, res))
                short = qty - float(have.get(res, 0))
                if res == "🧺" and pays == "🧺":
                    continue
                if best is None or short < best[0]:
                    best = (short, key, {"resource": res, "quantity": qty}, pg)
            if best is not None and best[0] <= self.NEAR:
                break
            before_pg = int(self.t("board_state").get("deal_page", 0))
            self.menu.page(True)
            if int(self.t("board_state").get("deal_page", 0)) == before_pg:
                break
        return best, seen

    def quotes_of(self, faction):
        """The board's live asks for `faction` as [(resource, ask)] — read off the quote, no keys."""
        q = self.sim_poll()
        return [(o["resource"], int(o["ask"])) for o in q.get("offers", []) if o.get("faction") == faction]

    WATCH_STEP_S = 0.05          # session sim-s between two looks at the asks

    def watch_asks(self, faction, sim_s):
        """Watch `faction`'s asks while `sim_s` of the session clock passes. True the moment
        some ask is within NEAR of its resource in the wallet. A still world is looked at
        once: nothing on it can move."""
        start = None
        while True:
            have = self.wallet()
            asks = self.quotes_of(faction)
            self._series.append((round(getattr(self, "_sim_elapsed", 0.0), 1), ["%d%s" % (a[1], a[0]) for a in asks]))
            if any(ask - float(have.get(res, 0)) <= self.NEAR for res, ask in asks):
                return True
            if start is None:
                if any(self.attention_state()):
                    return False
                start = float(self.hats.clock()["session_clock_s"])
            if float(self.hats.clock()["session_clock_s"]) - start >= sim_s:
                return False
            self.hats.wait_sim(self.WATCH_STEP_S, timeout=self.WAIT_TIMEOUT_S)

    def attention_state(self):
        """(paused, dormant), read as a player reads the banner and the field: the pause flag,
        and whether any plot is attended. Nothing attended parks the whole world."""
        paused = bool(self.t("parity_state").get("paused"))
        dormant = not any(p.get("attended") for p in self.t("plot_glance").get("plots", []))
        return paused, dormant

    def wake_world(self, biome):
        """Make a still world run, as a player does, decided by reading it: PAUSED -> the pause
        verb (looked up on the hat that carries it) plays on; DORMANT -> the Captain's Attend on
        one plot of `biome`; neither -> nothing. The hat worn before is worn again. Returns True
        if a key was pressed. Each remedy is tried once: a pause that did not clear, or an attend
        that was refused, is written down and not pressed again. True when the world runs after."""
        paused, dormant = self.attention_state()
        resume = paused and self._resume_refused is None
        attend = dormant and self._attend_refused is None
        if not (resume or attend):
            return False
        worn = self.hats.worn()
        if resume:
            self.hats.verb(self.hats.carrier("pause"), "pause", settle=6)
            if self.attention_state()[0]:
                self._resume_refused = "pause did not clear (parity_state.paused still true)"
            else:
                self._acts["resume"] = self._acts.get("resume", 0) + 1
        if attend:
            plots = self.field_plots(biome)
            seen0 = len(self.t("hint_ledger").get("entries", []))
            if plots:
                plot = next((p for p in plots if p.get("focused")), plots[0])
                # A second press on the focused plot's key only toggles its check mark.
                if not plot.get("focused"):
                    self.select_plot(plot["key"].lower())
                self.attend()
            if any(p.get("attended") for p in self.t("plot_glance").get("plots", [])):
                self._acts["attend"] = self._acts.get("attend", 0) + 1
            else:
                said = [str(h.get("text", "")) for h in self.t("hint_ledger").get("entries", [])[seen0:]]
                self._attend_refused = " / ".join(said) or ("no plot to attend in %s" % biome if not plots
                                                            else "attend refused, no toast")
        if worn and self.hats.worn() != worn:
            self.hats.wear(worn)
        return not any(self.attention_state())

    def unstall_clock(self, biome):
        """The clock did not run under an open board: close it (hat and plot keys do not reach
        the field through a menu), wake the world, reopen it. False, with nothing pressed, when
        the world is not still or its only remedy was already refused."""
        paused, dormant = self.attention_state()
        if not ((paused and self._resume_refused is None) or (dormant and self._attend_refused is None)):
            return False
        self.menu.close()
        self.wake_world(biome)
        self.open_deals(biome)
        return True

    def let_clock_run(self, faction, biome, sim_s=1.2):
        """Let sim time pass at a fast stride and watch `faction`'s asks for a swing into reach.
        Returns True the moment some ask is within NEAR of its resource in the wallet. When the
        simulated clock has not moved, the world is paused or dormant: unstall_clock acts as a
        player would, then the asks are watched once more."""
        if not getattr(self, "_fast_clock", False):
            for _ in range(3):
                self.menu.clock_faster(4)   # stride 8: one swing is ~2 s of wall time
            self._fast_clock = True
        sim0 = getattr(self, "_sim_elapsed", 0.0)
        if self.watch_asks(faction, sim_s):
            return True
        if getattr(self, "_sim_elapsed", 0.0) - sim0 < 0.5 and self.unstall_clock(biome):
            return self.watch_asks(faction, sim_s)
        return False

    def patient_pick(self, faction, pays, biome):
        """Look at the board until an offer of `faction` is in reach, as a player does: re-deal
        (close and reopen the board), and after a few re-deals let the clock run and watch the
        asks swing. Bounded by PATIENT_BUDGET_SIM_S of simulated time (and a wall backstop).
        Returns (pick, seen, why): pick = (slot index, {resource, quantity}, page) or None, with
        `why` the report line (price series, actions, wallet) when the budget runs out."""
        self.open_deals(biome)
        self._sim_elapsed, self._sim_last = 0.0, None
        self._series, self._acts, self._attend_refused, self._resume_refused = [], {}, None, None
        self.sim_poll()
        wall0 = time.time()
        looks, redeals, seen_all, dear = 0, 0, [], False
        while True:
            best, seen = self.scan_deals(faction, pays)
            seen_all += seen
            looks += 1
            have = self.wallet()
            self._series.append((round(self._sim_elapsed, 1), seen[:6]))
            take = best is not None and best[0] <= self.NEAR
            # A price the wallet does not cover yet is still a contract a player takes when
            # the asked word sits on a plot: gather it first, then claim.
            if not take and best is not None and redeals >= self.REDEALS_PER_WAIT // 2 \
                    and best[2]["quantity"] <= self.GATHER_REACH and self.holders(best[2]["resource"]):
                take = True
            if take:
                rec = {"faction": faction, "biome": biome, "pays": pays or "", "looks": looks, "redeals": self._acts.get("redeal", 0),
                       "waits": self._acts.get("wait", 0), "sim_s": round(self._sim_elapsed, 1),
                       "wall_s": round(time.time() - wall0, 1), "dear_on_arrival": dear,
                       "attends": self._acts.get("attend", 0), "resumes": self._acts.get("resume", 0),
                       "attend_refused": self._attend_refused, "resume_refused": self._resume_refused,
                       "took": "%d%s" % (best[2]["quantity"], best[2]["resource"])}
                self.report.setdefault("patience", []).append(rec)
                if dear:
                    self.report["notes"].append("patient: " + json.dumps(rec, ensure_ascii=False))
                return (SEL_KEYS.index(best[1].lower()), best[2], best[3]), seen_all, None
            if looks == 1:
                dear = True
            self.sim_poll()
            if self._sim_elapsed >= self.PATIENT_BUDGET_SIM_S or time.time() - wall0 >= self.PATIENT_BUDGET_WALL_S:
                break
            if redeals < self.REDEALS_PER_WAIT:
                redeals += 1
                self._acts["redeal"] = self._acts.get("redeal", 0) + 1
                self.menu.close()
                self.open_deals(biome)
            else:
                redeals = 0
                self._acts["wait"] = self._acts.get("wait", 0) + 1
                if not self.let_clock_run(faction, biome) and any(self.attention_state()):
                    break   # a world that cannot be woken: no price on it will move
                self.menu.close()
                self.open_deals(biome)
        self.report["notes"].append("deals page at failure: " + " | ".join(s[:70] for s in self.lines() if s.startswith(("|", "[", "faction")) or "page" in s))
        self.menu.close()
        w = self.wallet()
        needed = ""
        if self._acts.get("attend") or self._attend_refused:
            needed = " [the wait needed an attended plot: attended %d%s]" % (
                self._acts.get("attend", 0), "; attend refused: " + self._attend_refused if self._attend_refused else "")
        if self._acts.get("resume") or self._resume_refused:
            needed += " [the wait needed the world resumed: resumed %d%s]" % (
                self._acts.get("resume", 0), "; " + self._resume_refused if self._resume_refused else "")
        series = "; ".join("t=%s %s" % (t, ",".join(a) or "-") for t, a in self._series[-14:])
        why = "%sPRICE UNREACHABLE in %.0f sim-s (%d looks; actions %s%s; wall %.0f s): saw %s; series [%s]; wallet %s" % (
            "MILLWRIGHT-UNLOCKABLE (issue 315): " if "Millwright" in faction else "",
            self._sim_elapsed, looks, json.dumps(self._acts), needed, time.time() - wall0,
            ", ".join(seen_all[-8:]) or "none", series,
            json.dumps({k: w.get(k, 0) for k in ("👥", "🧺", "🌱", "🔨", "📜")}, ensure_ascii=False))
        return None, seen_all, why

    def millwright_delivery(self, faction="Millwright's Union", pays=None, biome="Village"):
        """One kept contract for `faction` from a biome board's market
        (optionally one whose payout line names `pays`)."""
        pick, seen, why = self.patient_pick(faction, pays, biome)
        if not pick:
            return why
        o = pick[1]
        shopped = "%d%s" % (o["quantity"], o["resource"])
        before = {int(a.get("id", -1)) for a in self.actives()}
        chosen, last = None, "no row found"
        for attempt in range(3):
            # A player reads the highlighted row and its detail line before pressing R, and the
            # board re-sorts live: find the row on the screen as it is, press its key, read the
            # screen again, and only then accept. Anything else goes back to the board.
            found = self.find_offer_row(faction, pays, o["resource"], o["quantity"])
            if found is None:
                last = "no row for %s%s on the screen: %s; overlay %s" % (
                    o["quantity"], o["resource"], json.dumps(self.screen_deals(), ensure_ascii=False),
                    json.dumps(self.lines()[:8], ensure_ascii=False))
                if attempt == 2:
                    break  # the last look: a new pick would never be tried, so none is made
                pick, seen, why = self.patient_pick(faction, pays, biome)
                if not pick:
                    return why
                o = pick[1]
                shopped = "%d%s" % (o["quantity"], o["resource"])
                continue
            key = found[0]
            self.menu.pick_row(key.lower())
            row = self.read_deals().get(key)
            parsed = self.parse_deal_row(row) if row and row[0] == faction else None
            detail = self.deal_detail()
            last = "key %s read back %s, detail %r" % (key, row, detail)
            if parsed is None or parsed[1] != o["resource"] or (pays and pays not in parsed[0]) or not detail:
                self.menu.close()
                self.open_deals(biome)
                continue
            chosen = "%s %s %s ask %d%s (%s)" % (faction, row[1], key, parsed[2], parsed[1], detail)
            self.menu.accept_row(10)  # accept
            break
        self.menu.close()
        if chosen is None:
            return "could not read the %s offer for %s on the Deals page before accepting it (last look: %s)" % (
                faction, shopped, last)
        new = [a for a in self.actives() if int(a.get("id", -1)) not in before]
        if not new:
            # The row accepted was already held (the board lights held deals among the
            # offers): finish the deal that is held.
            new = [a for a in self.actives() if str(a.get("faction", "")) == faction
                   and str(a.get("resource", "")) == o["resource"]
                   and (not pays or pays in (a.get("pay") or a.get("reward_resources") or {}))]
        if not new:
            return "accepting the %s offer added no commitment" % faction
        q = new[0]
        got_pay = q.get("pay") or q.get("reward_resources") or {}
        if (str(q.get("faction", "")) != faction or str(q.get("resource", "")) != o["resource"]
                or (pays and pays not in got_pay)):
            return "accepted a different offer than the one chosen: chose %s; the board gave %s ask %s×%s pay %s" % (
                chosen, q.get("faction"), q.get("quantity"), q.get("resource"),
                json.dumps(got_pay, ensure_ascii=False))
        res, qty = str(q.get("resource", "")), float(q.get("quantity", 1) or 1)
        gather_biomes = ("TheDemos", "Village") if biome == "Village" else (biome,)
        if res and not self.gather(res, qty, biome_names=gather_biomes):
            return "could not gather %s×%d honestly (wallet %s)" % (
                res, qty, json.dumps(self.wallet(), ensure_ascii=False))
        if not self.claim_on_commitments(int(q.get("id", -1))):
            return "commitment row not selectable"
        if any(int(a.get("id", -1)) == int(q.get("id", -2)) for a in self.actives()):
            return "delivery did not settle (%s×%d)" % (res, qty)
        self.report["deliveries"] += 1
        return None

    def act1(self, deliveries=4):
        self.act = "act1"
        if not self.wait_flag("first_harvest"):
            return self.stop("first_harvest", "did not fire after the capstone reap")
        self.reached("first_harvest")
        if not self.wait_flag("arc_handover"):
            return self.stop("arc_handover", "did not fire (first_harvest ∧ loom_opens)")
        if not self.wait_done("arc_handover"):
            return self.stop("arc_handover:claimed", "did not sign and pay itself when it fired")
        self.reached("arc_handover:claimed")
        if not self.wait_flag("village_stirs"):
            return self.stop("village_stirs", "did not open after the handover")
        if not self.wait_signed("village_stirs"):
            return self.stop("village_stirs:signed", "fired but not held")
        self.reached("village_stirs:signed")
        for _ in range(deliveries):
            if self.done("village_stirs"):
                break
            why = self.millwright_delivery()
            if why:
                return self.stop("millwright:+%d" % (self.report["deliveries"] + 1), why)
            self.reached("millwright:+%d" % self.report["deliveries"])
            self.wait(0.1)
        if not self.wait_done("village_stirs"):
            q = self.active_for("village_stirs")
            return self.stop("village_stirs:claimed", "bar not full after %d deliveries (progress %.2f)"
                             % (self.report["deliveries"], float(q.get("progress", 0) or 0)))
        self.reached("village_stirs:claimed")
        if not self.wait_flag("first_breath"):
            return self.stop("first_breath", "did not open after the mill teaching was paid")
        if not self.wait_signed("first_breath"):
            return self.stop("first_breath:signed", "fired but not held")
        self.reached("first_breath:signed")
        return None

    # ---- act 1 (the first taste) and act 2's doors -------------------------
    def axis_keys(self, biome, axis):
        """Plot keys (as SEL_KEYS indices) whose bubble wears `axis` (e.g. 🦅🐇).
        A sighted player reads the word off the bubble; plot_glance is that
        read, and only revealed plots wear one."""
        return [SEL_KEYS.index(p["key"].lower()) for p in self.t("plot_glance").get("plots", [])
                if p.get("biome") == biome and p.get("axis") == axis
                and p.get("key", "").lower() in SEL_KEYS]

    def wear(self, hat):
        """Don a hat only if it is not already worn: a hat key pressed while
        wearing that hat does not re-don it (the player reads the hat off the chip
        row; confirm_state is that read). The key comes from ToolConfig."""
        return self.hats.wear(hat, settle=6)

    def reveal_for_track(self, biome, i):
        """Icon hat F tracks only a plot you can see. A plot nobody attends (a Gather
        or a Reap lets its probe go; nothing attended also parks the whole
        world, so no berry ripens) is attended first, with the Captain's F,
        exactly as the banner says: "attend it first, so you can see it"."""
        row = next((p for p in self.field_plots(biome) if p["key"].lower() == SEL_KEYS[i]), None)
        if row is None or row.get("attended"):
            return
        self.select_plot(SEL_KEYS[i])
        self.attend()
        self.wear("icon")

    def berry_ritual(self, biome, target, rounds=40, axis=None):
        """Icon hat: F tracks a plot, the clock runs fast, R incorporates
        every ripe loop — until the biome has consumed `target` berries.
        With `axis`, the ritual works only the plot wearing that word (the
        beat names it: "[F] tracks the 🦅/🐇 plot"); any other berry would
        satisfy the count and miss the word."""
        self.to_biome(biome)
        self.wear("icon")
        for _ in range(5):
            self.menu.clock_faster()  # clock to max
        only = None
        for rnd in range(rounds):
            bs = self.t("berry_state", biome=biome)
            if int(bs.get("consumed_count", 0)) >= target:
                self.log("  ritual %s: %d consumed after %d rounds" % (biome, target, rnd))
                return True
            if axis is not None and not only:
                only = self.axis_keys(biome, axis)
                if not only:
                    # A word is read off a plot you can see: attend the field
                    # first (the Captain's F), as the banner says, then read again.
                    self.attend_field(biome)
                    self.wear("icon")
                    only = self.axis_keys(biome, axis)
                if not only:
                    self.log("  no revealed plot wears %s yet" % axis)
            if rnd % 5 == 4:
                self.log("  ritual %s: consumed %s, phases %s" % (biome, bs.get("consumed_count"),
                         [round(float(q.get("phase", 0)), 1) for q in (bs.get("qubits") or [])]))
            for i, q in enumerate((bs.get("qubits", []) or [])[:6]):
                if axis is not None and i not in only:
                    continue
                if q.get("ripe"):
                    self.select_plot(SEL_KEYS[i])
                    self.hats.verb("icon", "incorporate_icon", settle=8, wear=False)
                elif not q.get("tracked"):
                    self.reveal_for_track(biome, i)
                    self.select_plot(SEL_KEYS[i])
                    self.hats.verb("icon", "toggle_berry_track", settle=4, wear=False)
            self.wait(0.6)
        return int(self.t("berry_state", biome=biome).get("consumed_count", 0)) >= target

    def done(self, fid):
        """Fired, and its door no longer open (paid — nothing left on the board)."""
        return fid in self.flags() and not self.offer_for(fid) and not self.active_for(fid)

    def wait_done(self, fid, tries=10):
        """A story charge pays itself: wait until nothing of it is left."""
        for _ in range(tries):
            if self.done(fid):
                return True
            self.wait(0.1)
        return self.done(fid)

    def wait_signed(self, fid, tries=10):
        """A story charge takes itself on: wait until it is held, or already paid."""
        for _ in range(tries):
            if self.active_for(fid) or self.done(fid):
                return True
            self.wait(0.1)
        return bool(self.active_for(fid)) or self.done(fid)

    def take_beat(self, fid, work, label=None):
        label = label or fid
        if not self.wait_flag(fid):
            return self.stop(label, "never opened")
        if self.offer_for(fid) and not self.accept_beat(fid):
            return self.stop(label + ":accepted", "Arc tab row not found / R did not accept")
        if self.active_for(fid):
            self.reached(label + ":signed")
        why = work() if work else None
        if why:
            return self.stop(label, why)
        for _ in range(6):
            q = self.active_for(fid)
            self.log("  wait %s: %s" % (fid, json.dumps(q, ensure_ascii=False)[:600]))
            if not q:
                break
            self.wait(0.1)
        if not self.done(fid):
            q = self.active_for(fid)
            return self.stop(label + ":claimed", "still open (status %s, progress %.2f)" % (
                q.get("status"), float(q.get("progress", 0) or 0)))
        self.reached(label + ":claimed")
        return None

    def inject_known_word(self):
        w0 = self.wallet()
        self.log("  plant: wallet 🌱=%s 🔨=%s 🧺=%s 👥=%s" % tuple(
            w0.get(k, 0) for k in ("🌱", "🔨", "🧺", "👥")))
        if float(w0.get("🌱", 0)) < 5:
            why = self.millwright_delivery("Hearth Keepers", pays="🌱")
            if why:
                return "could not buy 🌱×5 for the plant: " + why
        self.to_biome("Village")
        self.wear("captain")
        empty = [p["key"] for p in self.t("plot_glance").get("plots", [])
                 if p.get("biome") == "Village" and p.get("empty")]
        if not empty:
            return "no empty Village plot to plant a word in"
        self.hats.verb("captain", "inject_icon", settle=10, wear=False)   # Grow → word picker
        # A player reads the picker's words and their price (🌱×5 plus 13 of
        # the south emoji) and takes one the wallet covers. The word in the
        # E slot is whichever sorts second by affinity, so it is not fixed.
        picked = None
        picked_page = 0
        seen = []
        for page in range(4):
            sm = self.t("submenu_state")
            if not sm.get("in_submenu"):
                return "Grow opened no word picker (wallet %s)" % json.dumps(
                    self.wallet(), ensure_ascii=False)
            have = self.wallet()
            for slot in ("Q", "E", "R"):
                o = (sm.get("slots") or {}).get(slot)
                if not o or not o.get("south"):
                    continue
                south = o["south"]
                ok = float(have.get("🌱", 0)) >= 5 and float(have.get(south, 0)) >= 13
                seen.append("p%d/%s %s/%s %s=%s %s" % (page, slot, o["north"], south, south,
                            have.get(south, 0), "ok" if ok else "short"))
                if ok and picked is None:
                    picked = slot
                    picked_page = page
            if picked is not None:
                break
            self.menu.next_words()   # next page of words
        self.log("  plant: picker %s; wallet 🌱=%s; taking %s" % (seen, self.wallet().get("🌱", 0), picked))
        if picked is None:
            return "no word in the picker is affordable: %s" % "; ".join(seen)
        if picked != "E" or picked_page:
            self.report["notes"].append("plant: E slot not the pick, took p%d/%s (%s)" % (
                picked_page, picked, seen))
        before = self.words_of("Village")
        self.menu.pick_word(picked, settle=12)
        lost = self.overwritten("Village", before)
        if lost:
            return "Grow destroyed %s in the Village (seated before %s)" % (lost, before)
        qp = self.t("quest_projection")
        self.log("  plant: gate_counters %s" % json.dumps(qp.get("gate_counters", {}), ensure_ascii=False))
        return None

    def chart_story_biomes(self, wanted):
        """Chart each wanted place from the graph that holds it: stand there, cursor
        on its pair, Captain Chart (the one way in)."""
        for name in wanted:
            # The chart price is 📜 (Carrion Throne paperwork, #103): no register
            # at home carries it, so keep the Throne's standing Village trade.
            node = tree_walk.node_named(self, name)
            if node is not None and node.get("charted"):
                continue
            why = None
            for _ in range(5):
                if float(self.wallet().get("📜", 0)) >= 5 or why:
                    break
                why = self.millwright_delivery("Carrion Throne", pays="📜")
            if float(self.wallet().get("📜", 0)) < 5:
                return "could not buy 📜×5 to chart (%s; wallet %s)" % (
                    why or "five trades kept, still short", json.dumps(self.wallet(), ensure_ascii=False))
            why = tree_walk.chart_here(self, name)
            if why:
                return why
        return None

    def act2_doors(self, through="act2"):
        self.act = "act2"
        if self.take_beat("first_breath", lambda: None if self.berry_ritual("StarterForest", 1, axis="🦅🐇")
                          else "no berry ripened in StarterForest"):
            return self.report
        if self.take_beat("spiral_breaks", lambda: None if self.berry_ritual("StarterForest", 2)
                          else "second berry never ripened"):
            return self.report
        if self.take_beat("new_voices", self.inject_known_word):
            return self.report
        if through == "new_voices":
            return self.report
        # Both doors open together; accept both, then chart until both biomes stand.
        for fid in ("woodlot_door", "spring_door"):
            if not self.wait_flag(fid):
                return self.stop(fid, "never opened after new_voices")
            if self.offer_for(fid) and not self.accept_beat(fid):
                return self.stop(fid + ":accepted", "Arc tab row not found")
        why = self.chart_story_biomes(["Woodlot", "FreshwaterSpring"])
        if why:
            return self.stop("woodlot_door+spring_door", why)
        for fid in ("woodlot_door", "spring_door"):
            if self.take_beat(fid, None):
                return self.report
        for fid in ("woodlot_contact", "spring_contact"):
            if not self.wait_flag(fid):
                return self.stop(fid, "never opened after its door")
            self.reached(fid + ":open")
        # The standing ladder: each gate is a few kept deliveries on the Village board.
        def deliveries(fid, faction, cap=5):
            def work():
                for _ in range(cap):
                    q = self.active_for(fid)
                    if not q:
                        return None
                    why = self.millwright_delivery(faction)
                    if why:
                        return why
                    self.reached("%s:+%d" % ("millwright" if faction.startswith("Mill") else "hearth",
                                             self.report["deliveries"]))
                    self.wait(0.1)
                return None
            return work
        if self.take_beat("woodlot_contact", deliveries("woodlot_contact", "Millwright's Union")):
            return self.report
        for fid in ("lumber_flows",):
            if not self.wait_flag(fid):
                return self.stop(fid, "never opened after woodlot_contact")
            self.reached(fid + ":open")
        if self.take_beat("lumber_flows", deliveries("lumber_flows", "Millwright's Union")):
            return self.report
        if not self.wait_flag("woodlot_wakes"):
            return self.stop("woodlot_wakes", "never opened after lumber_flows")
        self.reached("woodlot_wakes:open")
        if self.take_beat("spring_contact", deliveries("spring_contact", "Hearth Keepers")):
            return self.report
        if not self.wait_flag("spring_connects"):
            return self.stop("spring_connects", "never opened after spring_contact")
        self.reached("spring_connects:open")
        # spring_connects: Hearth Keepers trust 0.65, teaches 💧/🌊.
        if self.take_beat("spring_connects", deliveries("spring_connects", "Hearth Keepers", cap=8)):
            return self.report
        if through == "act2_doors":
            return self.report
        # Each country's word is Grown into the Village, the register still missing it.
        for fid, word in (("woodlot_wakes", ("🪵", "🪓")), ("spring_wakes", ("💧", "🌊"))):
            if self.take_beat(fid, lambda word=word: self.seat("Village", word)):
                return self.report
        if self.take_beat("timber_rhythm", deliveries("timber_rhythm", "Millwright's Union", cap=8)):
            return self.report
        if self.take_beat("pond_depths", self.still_the_spring):
            return self.report
        if self.take_beat("pond_breathes", self.wake_the_spring):
            return self.report
        return None

    # Village words the drive never Culls: Labor holds the Woodlot, Hearth the Spring,
    # and the three the beats ask for by atom.
    NEEDED_WORDS = (("👥", "🍞"), ("🔥", "❄"), ("💨", "🔨"), ("🏭", "⚙"), ("💧", "🌊"))

    def kept_registers(self, biome):
        """The registers of `biome` an authored place hangs from (the tree's kept ones)."""
        graph = tree_walk.node_named(self, biome)["id"]
        return {int(n.get("register", -1)) for n in tree_walk.tree(self).get("nodes", {}).values()
                if n.get("authored") and n.get("parent") == graph}

    def cull_spare(self, biome):
        """Cull the last seated word of `biome` that no place hangs from and no beat asks for."""
        words, kept = self.words_of(biome), self.kept_registers(biome)
        said = []
        for register in reversed(range(len(words))):
            victim = words[register]
            if register in kept or victim in self.NEEDED_WORDS:
                continue
            why = self.cull(biome, victim)
            if why is None:
                self.report["notes"].append("culled %s/%s from %s to make room" % (victim[0], victim[1], biome))
                return None
            said.append(why)
            if "refused" not in why:
                break
        return "%s holds no word the drive can Cull (kept registers %s): %s %s" % (
            biome, sorted(kept), self.words_of(biome), said)

    def seat(self, biome, word):
        """Grow `word` into `biome`. A full ring first Culls a word nobody needs."""
        words = self.words_of(biome)
        if word in words:
            return None
        if len(words) >= len(SEL_KEYS):
            why = self.cull_spare(biome)
            if why:
                return why
        return self.grow(biome, word)

    def spring_plots(self):
        """Stand in the spring with every plot attended and unmarked."""
        self.to_biome("FreshwaterSpring")
        self.attend_field("FreshwaterSpring")
        self.clear_marks()
        return [p["key"].lower() for p in self.field_plots("FreshwaterSpring") if p.get("attended")]

    def still_the_spring(self):
        """pond_depths: gathering a plot settles the spring's churn."""
        for _ in range(4):
            if not self.active_for("pond_depths"):
                return None
            why = self.baskets(2)
            if why:
                return why
            for key in self.spring_plots():
                self.select_plot(key, mark=True)
            self.strike(mass=True)
            self.gather_bank(mass=True)
            self.wait(0.2)
        return None

    def wake_the_spring(self):
        """pond_breathes: the Druid turns each plot off its pole."""
        for _ in range(4):
            if not self.active_for("pond_breathes"):
                return None
            for key in self.spring_plots():
                self.select_plot(key)
                self.hats.verb("druid", "hadamard", settle=6)
                self.wait(0.1)
                if not self.active_for("pond_breathes"):
                    return None
        return None

    def why_held(self, fid, biome):
        """What a held charge still wants: each predicate beside its score (1 is met),
        the berries counted and the words seated in `biome`."""
        q = self.active_for(fid)
        scored = self.t("quest_pred_scores", quest_id=int(q.get("id", -1)))
        preds = [dict(p, score=round(float(row.get("score", -1)), 3))
                 for p, row in zip(q.get("state_predicates", []), scored.get("scores", []))]
        return "progress %s, predicates %s, %s holds %s (%s berries consumed)" % (
            q.get("progress"), json.dumps(preds or scored.get("scores"), ensure_ascii=False),
            biome, self.words_of(biome), self.t("berry_state", biome=biome).get("consumed_count"))

    def ritual_until(self, fid, biome, more=10):
        """Keep incorporating `biome`'s ripe loops until `fid` is no longer held
        (a story charge pays itself once its counts and banked angle are met)."""
        for _ in range(more):
            if not self.active_for(fid):
                return None
            have = int(self.t("berry_state", biome=biome).get("consumed_count", 0))
            if not self.berry_ritual(biome, have + 1):
                return "no berry ripened in %s (%d consumed)" % (biome, have)
            self.wait(0.2)
        if not self.active_for(fid):
            return None
        return "%s still held after %d more berries: %s" % (fid, more, self.why_held(fid, biome))

    def act3(self):
        self.act = "act3"
        for fid in ("forest_evolving", "forest_listener", "forest_communion", "loop_remembers"):
            if self.take_beat(fid, lambda fid=fid: self.ritual_until(fid, "StarterForest")):
                return self.report

        def mill():
            for word in (("💨", "🔨"), ("🏭", "⚙")):
                why = self.seat("Village", word)
                if why:
                    return why
            return self.ritual_until("mill_wakes", "Village")
        if self.take_beat("mill_wakes", mill):
            return self.report
        if self.take_beat("mill_master", lambda: self.ritual_until("mill_master", "Village", more=20)):
            return self.report
        return None

    # Where the drive goes looking for a word it has not taken yet.
    WORD_GROUNDS = ("Woodlot", "FreshwaterSpring", "StarterForest", "Village", "TheDemos", "BloodLedger")

    def learn_words(self, fid, passes=4):
        """Take one more ripe loop in each charted place until `fid` is no longer held."""
        for _ in range(passes):
            for biome in self.WORD_GROUNDS:
                if not self.active_for(fid):
                    return None
                if not self.is_charted(biome):
                    continue
                have = int(self.t("berry_state", biome=biome).get("consumed_count", 0))
                if not self.berry_ritual(biome, have + 1, rounds=12):
                    self.log("  no loop ripened in %s" % biome)
                self.wait(0.2)
        if not self.active_for(fid):
            return None
        return "%s still held after %d passes over every place: %s" % (
            fid, passes, self.why_held(fid, "Village"))

    PATH_BEAT = "village_path_commons"

    def village_path(self):
        """five_doors: take the commons path on the Arc and take its five words."""
        self.to_biome("Village")
        if not self.wait_flag(self.PATH_BEAT):
            return "%s was never offered (Village holds %s)" % (self.PATH_BEAT, self.words_of("Village"))
        if self.offer_for(self.PATH_BEAT) and not self.accept_beat(self.PATH_BEAT):
            return "%s: Arc tab row not found / R did not accept" % self.PATH_BEAT
        return self.ritual_until(self.PATH_BEAT, "Village")

    def act4(self):
        self.act = "act4"
        if not self.wait_flag("island_lives"):
            return self.stop("island_lives", "never opened after mill_wakes")
        self.reached("island_lives")
        for fid, work in (
                ("village_identity", lambda: self.learn_words("village_identity")),
                ("five_doors", self.village_path),
                ("eagle_overhead", lambda: self.ritual_until("eagle_overhead", "Village")),
                ("serfs_ledger", lambda: self.ritual_until("serfs_ledger", "StarterForest"))):
            if self.take_beat(fid, work):
                return self.report
        return None

    def act5(self):
        self.act = "act5"

        def ledger():
            why = self.chart_story_biomes(["BloodLedger"])
            if why:
                return why
            return self.ritual_until("ledger_opens", "BloodLedger", more=4)
        if self.take_beat("ledger_opens", ledger):
            return self.report
        if self.take_beat("edge_of_the_enclave", lambda: self.learn_words("edge_of_the_enclave")):
            return self.report
        return None

    def let_the_ledger_stand(self):
        """empire_imposes: the Ledger's gap opens by itself; the drive waits on the sim."""
        self.to_biome("BloodLedger")
        for _ in range(24):
            if not self.active_for("empire_imposes"):
                return None
            self.wait(2.0)
        return "the Ledger's gap never passed its bar: %s" % json.dumps(
            self.active_for("empire_imposes"), ensure_ascii=False)[:600]

    def read_gap(self, when):
        """The Village's live gap (the Microscope page's number) beside the ending's bar,
        written into the report."""
        gap = float(self.t("energy_variance", biome="Village").get("h_gap", -1.0))
        bar = next((float(p["value"]) for q in self.actives() if q.get("source_flag") == "island_free"
                    for p in q.get("state_predicates", []) if p.get("type") == "biome_spectral_gap_lte"), None)
        if bar is None:
            flags = json.loads(_FLAGS.read_text(encoding="utf-8"))
            flag = next(f for f in flags.get("flags", flags) if f["id"] == "island_free") \
                if isinstance(flags, dict) else next(f for f in flags if f["id"] == "island_free")
            bar = next(float(p["value"]) for p in flag["arc_quest"]["state_predicates"]
                       if p["type"] == "biome_spectral_gap_lte")
        row = {"when": when, "village_gap": round(gap, 5), "bar": bar,
               "words": ["%s/%s" % w for w in self.words_of("Village")]}
        self.report.setdefault("gap", []).append(row)
        self.log("  gap: " + json.dumps(row, ensure_ascii=False))
        return gap, bar

    def free_the_island(self):
        """island_free: wait. While the gap reads above its bar, Cull the last seated
        word no place hangs from and wait again; a gap under the bar Culls nothing."""
        self.to_biome("Village")
        for _ in range(4):
            for _ in range(12):
                if not self.active_for("island_free"):
                    return None
                self.wait(2.0)
            gap, bar = self.read_gap("held")
            if gap <= bar:
                break
            why = self.cull_spare("Village")
            if why:
                return why
        return "island_free still held: %s" % self.why_held("island_free", "Village")

    def act6(self):
        self.act = "act6"
        if self.take_beat("empire_imposes", self.let_the_ledger_stand):
            return self.report
        self.read_gap("before island_free")
        if self.take_beat("island_free", self.free_the_island):
            return self.report
        self.read_gap("island_free claimed")
        return None

    def carried_work(self):
        """The work each story charge of acts 2-5 asks for, in campaign order."""
        return (
            ("pond_depths", self.still_the_spring),
            ("pond_breathes", self.wake_the_spring),
            *((fid, lambda fid=fid: self.ritual_until(fid, "StarterForest"))
              for fid in ("forest_evolving", "forest_listener", "forest_communion", "loop_remembers")),
            ("mill_wakes", lambda: self.ritual_until("mill_wakes", "Village")),
            ("mill_master", lambda: self.ritual_until("mill_master", "Village", more=20)),
            ("village_identity", lambda: self.learn_words("village_identity")),
            ("five_doors", self.village_path),
            ("eagle_overhead", lambda: self.ritual_until("eagle_overhead", "Village")),
            ("serfs_ledger", lambda: self.ritual_until("serfs_ledger", "StarterForest")),
            ("ledger_opens", lambda: self.ritual_until("ledger_opens", "BloodLedger", more=4)),
            ("edge_of_the_enclave", lambda: self.learn_words("edge_of_the_enclave")))

    def catch_up(self, upto):
        """A shelf snapshot is taken when a beat FIRES, so the one that ends an act still
        holds that beat's work (and any other not yet done). Do it before going on."""
        early = set().union(*(beats_of(a) for a in DRIVEN_ACTS[:DRIVEN_ACTS.index(upto) + 1]))
        for fid, work in self.carried_work():
            if fid in early and self.active_for(fid):
                self.report["notes"].append("resume: finishing %s, still held in the snapshot" % fid)
                if self.take_beat(fid, work):
                    return self.report
        return None

    def bank(self, act):
        """Record the newest shelf snapshot among `act`'s beats."""
        ids = beats_of(act)
        rows = [r for r in self.t("story_shelf").get("rows", []) if r.get("beat_id") in ids]
        if not rows:
            return self.stop(act + ":shelf", "no story-shelf snapshot for any beat of %s" % act)
        row = rows[-1]
        self.report["shelf"][act] = {"beat_id": row["beat_id"], "path": row["abs"],
                                     "clock_s": row.get("clock_s")}
        self.log("  banked %s: %s" % (act, row["beat_id"]))
        return None

    def resume(self, act, path):
        """Load the snapshot that ended `act`. The one harness act, before any key."""
        assert self.sent == 0, "a resume comes before the first key"
        assert "load_game_path" in RESUME_VERBS
        self.n += 1
        res = self.rig.run_turn(self.n, "load_game_path", timeout_s=240, path=path)
        if not res.get("loaded", res.get("ok")):
            return self.stop(act + ":resume", "the snapshot did not load: %s" % res)
        self.wait(0.6)
        self.report["resumed_from"] = {"act": act, "path": path}
        return None

    def drive(self, through="island_free", resume=None):
        try:
            return self._drive(through, resume)
        finally:
            try:
                self.report["fired"] = sorted(self.flags())
                self.report["offered"] = sorted({str(q.get("source_flag", "")) for q in self.offers()} - {""})
                self.report["held"] = sorted({str(q.get("source_flag", "")) for q in self.actives()} - {""})
            except Exception:
                self.report.setdefault("fired", [])
            self.report["presses"] = self.press_report()
            try:
                self.report["slot_keys"] = sorted(self._ring_keys | {
                    str(sl["key"]).lower() for sl in self.t("biome_slots").get("parent_ring", []) if sl.get("charted")})
            except Exception:
                self.report["slot_keys"] = []
            self.report["hat_keys"] = sorted(str(k).lower() for k in self._hat_keys()) if self._hat_key_set is not None else []
            try:
                self.report["mode_keys"] = sorted(str(k).lower() for k in self.hats.mode_keys())
            except Exception:
                self.report["mode_keys"] = []
            self.log("  presses: " + json.dumps(self.report["presses"], ensure_ascii=False))

    def act0_all(self):
        why = self.act0()
        if why:
            stage = next((s for s in ACT0 if "act0:" + s not in self.report["reached"]), "act0")
            return self.stop("act0:" + stage, why)
        return None

    def _drive(self, through="island_free", resume=None):
        """Run the acts in order, banking each. `through` is the last act run, or one of
        the two marks inside act 2 ("new_voices", "act2_doors"), which bank nothing."""
        through = "act6" if through == "island_free" else through
        inside = through if through in ("new_voices", "act2_doors") else None
        last = "act2" if inside else through
        assert last in DRIVEN_ACTS, "the drive covers %s, not %r" % (DRIVEN_ACTS, through)
        start = 0
        if resume:
            if self.resume(resume["act"], resume["path"]):
                return self.report
            start = DRIVEN_ACTS.index(resume["act"]) + 1
            self.act = DRIVEN_ACTS[min(start, len(DRIVEN_ACTS) - 1)]
            if self.catch_up(resume["act"]):
                return self.report
        steps = {"act0": self.act0_all, "act1": self.act1,
                 "act2": lambda: self.act2_doors(inside or "act2"), "act3": self.act3,
                 "act4": self.act4, "act5": self.act5, "act6": self.act6}
        for act in DRIVEN_ACTS[start:DRIVEN_ACTS.index(last) + 1]:
            steps[act]()
            if self.report["stopped_at"] is not None or (inside and act == "act2"):
                break
            if self.bank(act):
                break
        return self.report


def drive(rig, log=print, through="island_free", resume=None) -> dict:
    return HonestDrive(rig, log=log).drive(through=through, resume=resume)


def lane(fn, log=print):
    """Boot a private player-parity lane, call fn(HonestDrive, rig), shut it down.
    The one boot recipe for every drive that plays the campaign honestly."""
    sys.path.insert(0, str(_RUNNER_ROOT))
    from rig_client import RigClient  # noqa: E402
    c = RigClient(root_from_file=_RUNNER_ROOT / "milk_hunt_runner.py")
    c.clear_rig_files(preserve_live_sentinel=False)
    proc = c.start_listener(scenario_id="demos_normal", display_mode="headless",
                            allow_resource_injection=False,
                            extra_env={"RIG_UNLOCK_ALL": "0"})
    try:
        c.wait_for_ready(proc, timeout_s=240)
        return fn(HonestDrive(c, log=log), c)
    finally:
        c.terminate_listener(proc)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--through", default="island_free", choices=DRIVEN_ACTS + ("island_free",))
    ap.add_argument("--resume-act", choices=DRIVEN_ACTS)
    ap.add_argument("--resume-path")
    args = ap.parse_args()
    if bool(args.resume_act) != bool(args.resume_path):
        ap.error("--resume-act and --resume-path go together")
    resume = {"act": args.resume_act, "path": args.resume_path} if args.resume_act else None
    sys.path.insert(0, str(_RUNNER_ROOT))
    from rig_client import RigClient  # noqa: E402
    c = RigClient(root_from_file=_RUNNER_ROOT / "milk_hunt_runner.py")
    c.clear_rig_files(preserve_live_sentinel=False)
    proc = c.start_listener(scenario_id="demos_normal", display_mode="headless",
                            allow_resource_injection=False,
                            extra_env={"RIG_UNLOCK_ALL": "0"})
    try:
        c.wait_for_ready(proc, timeout_s=240)
        rep = drive(c, through=args.through, resume=resume)
        print(json.dumps(rep, ensure_ascii=False, indent=1))
        return 0 if rep.get("stopped_at") is None else 1
    finally:
        c.terminate_listener(proc)


if __name__ == "__main__":
    sys.exit(main())
