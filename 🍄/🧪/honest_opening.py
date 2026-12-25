#!/usr/bin/env python3
"""The opening, played honestly: Act 0's six lessons and Act 1's first beats.

PLAYER PARITY: RIG_UNLOCK_ALL=0 (locked hats/menus redirect), resource
injection OFF, no fire_flag / grant_standing / time_skip / accept_quest /
complete_or_claim. Every accept, claim, delivery and mechanic is a KEY PRESS;
waiting is real time passing (frames settling, or a short sleep). Reads
(story_flags, story_offers, active_quests, resource_snapshot, overlay_text,
biome_slots, board_state) are orientation only — what a sighted player reads
off the screen.

Stages, in order (the drive stops at the first that does not happen, and says
why):
  act0:<step>         Core Loop signs itself; five lessons are signed and claimed
  first_harvest       fired from the capstone reap
  arc_handover        offered on the Arc tab, then accepted there (handshake:
                      Accept IS the beat)
  village_stirs       offered (its door rule: arc_handover claimed)
  village_stirs:accepted   accepted on the Arc tab
  millwright:+N       kept Millwright deliveries via the Village board's market
  village_stirs:ready  access ≥ 0.06 — the teaching's bar fills
  village_stirs:claimed claimed on the Arc page (teaches 💨/🔨)
  first_breath … new_voices   the Icon hat: berry ritual, then plant a known word
  woodlot_door + spring_door  Captain R (Chart) until both biomes stand
  woodlot_contact, lumber_flows   kept Millwright deliveries (standing ladder)
  spring_contact, spring_connects kept Hearth Keepers deliveries
  forest_evolving     the forest's third berry; ends at forest_listener offered
Gathering spends 🧺; when the baskets run dry the drive keeps the Hearth
Keepers' standing 👥→🧺 Village trade (the spec's rescue), as a player would.

    python3 🍄/🧪/honest_opening.py            # boots its own lane, prints JSON
Library use (tests/test_honest_opening.py): drive(rig) -> report dict.
"""
from __future__ import annotations

import json
import re
import sys
import time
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
              "hat_keys", "hat_table", "parity_state", "world_tree", "menu_pages"}
INPUT_VERBS = {"press_key"}


# Every key the drive sends is counted in one of three classes, per act:
#   menu  the quest board, market, deal rows, pages, the clock, escape
#   farm  verbs and plot selection (the work on the plots)
#   nav   hat changes and biome changes (moving the instrument, not working it)
PRESS_CLASSES = ("menu", "farm", "nav")
ACTS = ("setup", "act0", "act1", "act2")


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
        self.report = {"reached": [], "stopped_at": None, "why": None, "notes": [],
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

    def wait(self, seconds=1.0):
        # Real time passing — the game runs on while nobody touches it.
        time.sleep(seconds)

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

    def claim_on_charge(self, quest):
        return self.choose_story_row(self.snippet(quest), quest=quest)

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
        self.strike()
        self.gather_bank()

    def gather(self, resource, quantity, biome_names=("TheDemos", "Village"), rounds=24):
        for rnd in range(rounds):
            w = self.wallet()
            if float(w.get(resource, 0)) >= quantity:
                return True
            # Gathering spends 🧺. An empty basket is never a dead end: the
            # Hearth Keepers' standing Village trade (👥 → 🧺) is the rescue.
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
            for b in biome_names:
                if self.is_charted(b):
                    self.strike_gather(b, SEL_KEYS[rnd % 6])
        return float(self.wallet().get(resource, 0)) >= quantity

    # ---- act 0 ------------------------------------------------------------
    def run_lesson(self, teach, work):
        """Sign an offered lesson, do its work, and claim it once ready."""
        where, quest = self.step_live(teach)
        if not where and self.past(teach):
            return None
        if where == "offer":
            self.accept_on_arc(self.snippet(quest), quest=quest)
            where, quest = self.step_live(teach)
        if where != "active":
            return f"{teach} did not become active ({where or 'missing'})"

        for rnd in range(12):
            if quest.get("status") == "ready":
                if not self.claim_on_charge(quest):
                    return f"{teach} row missing on the Arc page"
            else:
                why = work(rnd)
                if why:
                    return why
            self.wait(0.5)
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
        self.wait(30)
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
                # Attend to the Arc page before leaving for the lesson's Market.
                self.menu.open_arc()
                self.menu.close()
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
            self.wait(1.0)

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
            self.wait(0.5)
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

    def watch_asks(self, faction, seconds):
        """Watch `faction`'s asks for `seconds` of wall time. True the moment some ask is
        within NEAR of its resource in the wallet."""
        end = time.time() + seconds
        while time.time() < end:
            have = self.wallet()
            asks = self.quotes_of(faction)
            self._series.append((round(getattr(self, "_sim_elapsed", 0.0), 1), ["%d%s" % (a[1], a[0]) for a in asks]))
            if any(ask - float(have.get(res, 0)) <= self.NEAR for res, ask in asks):
                return True
            time.sleep(0.25)
        return False

    def attention_state(self):
        """(paused, dormant), read as a player reads the banner and the field: the pause flag,
        and whether any plot is attended. Nothing attended parks the whole world."""
        paused = bool(self.t("parity_state").get("paused"))
        dormant = not any(p.get("attended") for p in self.t("plot_glance").get("plots", []))
        return paused, dormant

    def unstall_clock(self, biome):
        """The clock did not run. Do what a player who wants the market to move does, decided
        by reading the world: PAUSED -> the pause verb (looked up on the hat that carries it)
        plays on; DORMANT -> the Captain's Attend on one plot; neither -> nothing. The board
        is closed for the keys (hat and plot keys do not reach the field through a menu) and
        reopened after; the hat worn before is worn again. Returns True if a key was pressed.
        Each remedy is tried once: a pause that did not clear, or an attend that was refused,
        is written down and not pressed again, and a world whose only fault is such a remedy
        already refused is left alone (nothing pressed, False)."""
        paused, dormant = self.attention_state()
        resume = paused and self._resume_refused is None
        attend = dormant and self._attend_refused is None
        if not (resume or attend):
            return False
        worn = self.hats.worn()
        self.menu.close()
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
        self.open_deals(biome)
        return True

    def let_clock_run(self, faction, biome, seconds=6.0):
        """Let sim time pass at a fast stride and watch `faction`'s asks for a swing into reach.
        Returns True the moment some ask is within NEAR of its resource in the wallet. When the
        simulated clock has not moved, the world is paused or dormant: unstall_clock acts as a
        player would, then the asks are watched once more."""
        if not getattr(self, "_fast_clock", False):
            for _ in range(3):
                self.menu.clock_faster(4)   # stride 8: one swing is ~2 s of wall time
            self._fast_clock = True
        sim0 = getattr(self, "_sim_elapsed", 0.0)
        if self.watch_asks(faction, seconds):
            return True
        if getattr(self, "_sim_elapsed", 0.0) - sim0 < 0.5 and self.unstall_clock(biome):
            return self.watch_asks(faction, seconds)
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
            if best is not None and best[0] <= self.NEAR:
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
                self.let_clock_run(faction, biome)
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
        if not self.offer_for("arc_handover"):
            return self.stop("arc_handover", "fired but no offer on the Arc tab")
        self.reached("arc_handover:offered")
        if not self.accept_beat("arc_handover"):
            return self.stop("arc_handover:accepted", "Arc tab row not found / R did not accept")
        self.reached("arc_handover:accepted")
        if not self.wait_flag("village_stirs"):
            return self.stop("village_stirs", "did not open after the handover was accepted")
        if not (self.offer_for("village_stirs") or self.active_for("village_stirs")):
            return self.stop("village_stirs", "fired but not offered")
        self.reached("village_stirs:offered")
        if not self.accept_beat("village_stirs"):
            return self.stop("village_stirs:accepted", "Arc tab row not found / R did not accept")
        self.reached("village_stirs:accepted")
        for _ in range(deliveries):
            q = self.active_for("village_stirs")
            if q.get("status") == "ready":
                break
            why = self.millwright_delivery()
            if why:
                return self.stop("millwright:+%d" % (self.report["deliveries"] + 1), why)
            self.reached("millwright:+%d" % self.report["deliveries"])
            self.wait(0.5)
        q = self.active_for("village_stirs")
        if q.get("status") != "ready":
            return self.stop("village_stirs:ready", "bar not full after %d deliveries (progress %.2f)"
                             % (self.report["deliveries"], float(q.get("progress", 0) or 0)))
        self.reached("village_stirs:ready")
        if not self.claim_on_charge(q) or self.active_for("village_stirs"):
            return self.stop("village_stirs:claimed", "claim on the Arc page did not land")
        self.reached("village_stirs:claimed")
        if not self.wait_flag("first_breath"):
            return self.stop("first_breath", "did not open after the mill teaching was claimed")
        self.reached("first_breath:offered")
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
            self.wait(3.0)
        return int(self.t("berry_state", biome=biome).get("consumed_count", 0)) >= target

    def done(self, fid):
        """Fired, and its door no longer open (claimed — nothing left on the board)."""
        return fid in self.flags() and not self.offer_for(fid) and not self.active_for(fid)

    def take_beat(self, fid, work, label=None):
        label = label or fid
        if not self.wait_flag(fid):
            return self.stop(label, "never opened")
        if self.offer_for(fid) and not self.accept_beat(fid):
            return self.stop(label + ":accepted", "Arc tab row not found / R did not accept")
        why = work() if work else None
        if why:
            return self.stop(label, why)
        for _ in range(6):
            q = self.active_for(fid)
            self.log("  wait %s: %s" % (fid, json.dumps(q, ensure_ascii=False)[:600]))
            if not q:
                break
            if q.get("status") == "ready":
                self.claim_on_charge(q)
            self.wait(0.5)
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
        self.menu.pick_word(picked, settle=12)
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
            if float(self.wallet().get("📜", 0)) < 5:
                why = self.millwright_delivery("Carrion Throne", pays="📜")
                if why or float(self.wallet().get("📜", 0)) < 5:
                    return "could not buy 📜×5 to chart (%s; wallet %s)" % (
                        why or "trade kept, still short", json.dumps(self.wallet(), ensure_ascii=False))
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
            self.reached(fid + ":offered")
        # The standing ladder: each gate is a few kept deliveries on the Village board.
        def deliveries(fid, faction, cap=5):
            def work():
                for _ in range(cap):
                    q = self.active_for(fid)
                    if not q or q.get("status") == "ready":
                        return None
                    why = self.millwright_delivery(faction)
                    if why:
                        return why
                    self.reached("%s:+%d" % ("millwright" if faction.startswith("Mill") else "hearth",
                                             self.report["deliveries"]))
                    self.wait(0.5)
                return None
            return work
        if self.take_beat("woodlot_contact", deliveries("woodlot_contact", "Millwright's Union")):
            return self.report
        for fid in ("lumber_flows",):
            if not self.wait_flag(fid):
                return self.stop(fid, "never opened after woodlot_contact")
            self.reached(fid + ":offered")
        if self.take_beat("lumber_flows", deliveries("lumber_flows", "Millwright's Union")):
            return self.report
        if not self.wait_flag("woodlot_wakes"):
            return self.stop("woodlot_wakes", "never opened after lumber_flows")
        self.reached("woodlot_wakes:offered")
        if self.take_beat("spring_contact", deliveries("spring_contact", "Hearth Keepers")):
            return self.report
        if not self.wait_flag("spring_connects"):
            return self.stop("spring_connects", "never opened after spring_contact")
        self.reached("spring_connects:offered")
        # spring_connects: Hearth Keepers trust 0.65, teaches 💧/🌊.
        if self.take_beat("spring_connects", deliveries("spring_connects", "Hearth Keepers", cap=8)):
            return self.report
        # Act 3 opens on lumber_flows ∧ spring_connects: the forest chapter.
        if not self.wait_flag("forest_evolving"):
            return self.stop("forest_evolving", "never opened after lumber_flows and spring_connects")
        self.reached("forest_evolving:offered")
        if self.take_beat("forest_evolving", lambda: None if self.berry_ritual("StarterForest", 3)
                          else "third forest berry never ripened"):
            return self.report
        if not self.wait_flag("forest_listener"):
            return self.stop("forest_listener", "never opened after forest_evolving")
        self.reached("forest_listener:offered")
        return self.report

    def drive(self, through="act2"):
        try:
            return self._drive(through)
        finally:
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

    def _drive(self, through="act2"):
        why = self.act0()
        if why:
            stage = next((s for s in ACT0 if "act0:" + s not in self.report["reached"]), "act0")
            return self.stop("act0:" + stage, why)
        stopped = self.act1()
        if stopped is not None or through == "act1":
            return self.report
        return self.act2_doors(through)


def drive(rig, log=print, through="act2") -> dict:
    return HonestDrive(rig, log=log).drive(through=through)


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
    sys.path.insert(0, str(_RUNNER_ROOT))
    from rig_client import RigClient  # noqa: E402
    c = RigClient(root_from_file=_RUNNER_ROOT / "milk_hunt_runner.py")
    c.clear_rig_files(preserve_live_sentinel=False)
    proc = c.start_listener(scenario_id="demos_normal", display_mode="headless",
                            allow_resource_injection=False,
                            extra_env={"RIG_UNLOCK_ALL": "0"})
    try:
        c.wait_for_ready(proc, timeout_s=240)
        rep = drive(c)
        print(json.dumps(rep, ensure_ascii=False, indent=1))
        return 0 if rep.get("stopped_at") is None else 1
    finally:
        c.terminate_listener(proc)


if __name__ == "__main__":
    sys.exit(main())
