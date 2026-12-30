"""The opening, played honestly — a fresh boot at PLAYER PARITY.

RIG_UNLOCK_ALL=0 (locked hats/menus redirect), resource injection OFF, and the
drive (🍄/🧪/honest_opening.py) may only send key presses plus the read verbs
a sighted player's eyes stand in for — no fire_flag, grant_standing,
time_skip, accept_quest or claim seams (it refuses them itself).

No lesson is taken by hand: each signs itself when offered and pays itself when
its gate holds, and so does every story beat. The only offer the drive accepts on
the Arc is one branch of a choice (a village path). Wayfinding is first: the drive
Charts the Starter Forest from the Demos, then uses the orbit grace period, Mass
Strike and Mass Gather.
The test requires progress through new_voices and prints the drive report
with the first stage that could not be reached and its reason.

Long (≈2–5 min headless): skip with SW_SKIP_LONG=1; fails without godot.
"""
import json
import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                          reason="SW_SKIP_LONG=1 — honest opening drive skipped")

REQUIRED = [
    "act0:wayfinding", "act0:core_loop", "act0:superposition",
    "act0:entanglement", "act0:contracts", "act0:reap_season",
    "first_harvest", "arc_handover:claimed",
    "village_stirs:signed", "village_stirs:claimed",
    "first_breath:signed", "first_breath:claimed",
    "spiral_breaks:claimed", "new_voices:claimed",
]


def test_the_honest_drive_never_reaches_for_a_seam():
    import honest_opening as H
    assert H.INPUT_VERBS == {"press_key"}
    banned = {"fire_flag", "grant_standing", "add_resource", "set_resource", "time_skip",
              "accept_quest", "accept_offer", "complete_quest", "complete_or_claim",
              "claim_quest", "consume_berry", "start_at_beat", "chart", "ascend", "inject_icon"}
    assert not (H.READ_VERBS & banned)
    # A resume loads a banked snapshot: one harness verb, kept apart from what the drive plays with.
    assert H.RESUME_VERBS == {"load_game_path"}
    assert not (H.RESUME_VERBS & (H.READ_VERBS | H.INPUT_VERBS))
    assert "load_game_path" not in H.READ_VERBS | H.INPUT_VERBS


@LONG
@pytest.mark.timeout(2700)  # the suite runs --timeout=300; this drive plays minutes of real time
def test_fresh_boot_plays_the_opening_at_player_parity(rig_boot):
    import honest_opening as H
    rig, _proc = rig_boot(prefix="sw_honest_opening_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    rep = H.drive(rig, log=print, through="new_voices")
    print("HONEST OPENING:", json.dumps(rep, ensure_ascii=False))
    missing = [s for s in REQUIRED if s not in rep["reached"]]
    assert not missing, "honest drive stopped at %s: %s (reached %s)" % (
        rep.get("stopped_at"), rep.get("why"), rep["reached"])
    pr = rep["presses"]
    assert pr["total"] == pr["sent"] > 0
    assert set(pr["by_class"]) == {"menu", "farm", "nav"}
    for act in ("act0", "act1"):
        assert pr["by_act"][act]["total"] > 0, act
    # Stage 0 measured 62 menu presses in act 0, by this count. Paged menus must stay under it
    # (docs/history/2026-12-24-stage5-menu-presses.md).
    assert pr["by_act"]["act0"]["menu"] < 62, pr["by_act"]["act0"]
    # The one way between graphs is a slot key (the rail), Up (ascend) or Chart, the last two
    # reached by wearing their hat. Every navigation press the drive reports is a slot key or
    # a hat key or the mode key of a hat (Grow and Cull are the Captain's shaping mode, 2), never
    # a bracket or an arrow; Up and Chart are pressed as verbs of a hat.
    nav = {str(k).lower() for k in pr["nav_keys"]}
    assert nav, "the drive pressed no navigation key"
    assert rep["mode_keys"], "the report names no mode key"
    assert nav <= set(rep["slot_keys"]) | set(rep["hat_keys"]) | set(rep["mode_keys"]), (
        sorted(nav), rep["slot_keys"], rep["hat_keys"], rep["mode_keys"])
    assert nav & set(rep["slot_keys"]), "the drive never stood in a graph by its slot key"
    # A fresh boot charts the root alone. The Forest and the Village are reached by a free
    # Captain Chart from the cursor on their register in the Demos: the first walk to each ends
    # in a plot key then Chart. The Forest comes first, charted from home by those two presses
    # alone (the wayfinding lesson), the Village second (the contracts lesson delivers there),
    # and act 0 charts nothing else.
    walks = rep["walks"]
    first = {}
    for w in walks:
        first.setdefault(w["to"], w)
    for place in ("StarterForest", "Village"):
        assert place in first, "the drive never walked to %s (walks: %s)" % (place, walks)
        presses = first[place]["presses"]
        assert presses[-2][0] == "plot" and presses[-1] == ["verb", "chart"], (place, presses)
    assert walks[0]["to"] == "StarterForest" and walks[0]["act"] == "act0", walks[0]
    assert [p[0] for p in walks[0]["presses"]] == ["plot", "verb"], walks[0]
    act0 = [w for w in walks if w["act"] == "act0"]
    charted = list(dict.fromkeys(w["to"] for w in act0 if w["to"] != "TheDemos"))
    assert charted == ["StarterForest", "Village"], "act 0 charts the Forest, then the Village: %s" % act0
    # The root is never charted: the way back to it is Up alone.
    for w in act0:
        if w["to"] == "TheDemos":
            assert w["presses"] == [["verb", "ascend"]], w
    # Each lesson's presses are counted; one that was met when offered reads 0.
    assert set(rep["lesson_presses"]) == set(H.ACT0), rep["lesson_presses"]


# ---- the patient purchase (2026-12-12): watch the price, re-deal, wait, report -------------
# Owner: "we're trying to time the market because the market is attached to the state". A
# price out of reach is a bad moment to buy, not a bug; the drive neither gives up after a
# few refreshes nor reaches for a seam. These run on a scripted rig (no Godot): they pin the
# routine's bounds and its report line. The real-game evidence is the drive above and
# docs/history/2026-12-12-market-dynamics.md.

PAGES = ["play", "controls/arc", "quests/deals", "controls/guide"]


def _stepped(page, key):
    """The page a key leaves on screen: the step keys walk PAGES, escape goes home."""
    if key == "escape":
        return "play"
    step = {".": 1, ",": -1}.get(key, 0)
    return PAGES[(PAGES.index(page) + step) % len(PAGES)]


class _ScriptedRig:
    """A board that shows one Millwright offer; `cheap_after` closes-and-reopens turn it
    into one the wallet covers. The Village clock advances 3 sim-s per quote read, but only
    while the world runs: not paused, and one plot attended (nothing attended is dormant).
    The hats are the real table's shape: the Captain [0] attends on F, the Ace [9] pauses on
    E (a toggle). E and F pressed on any other hat do nothing to time. A plot key moves the
    focus to that plot; a second press on the plot already focused only toggles its check
    mark (UI/Core/QuantumInstrumentInput.gd), and checked plots are what mass verbs sweep.
    Measured on the real game (after #328): the first G pressed with nothing focused only
    focuses plot 0; it is never checked by that press.
    The apostrophe key unmarks every plot."""

    HATS = [{"hat": "captain", "hat_key": "0", "modes": [
                {"mode": "tending", "mode_index": 0, "mode_key": "1", "verbs": [
                    {"key": "F", "verb": "attend", "label": "Attend"}]}]},
            {"hat": "ace", "hat_key": "9", "modes": [
                {"mode": "probe", "mode_index": 0, "mode_key": "1", "verbs": [
                    {"key": "E", "verb": "pause", "label": "Pause"}]}]}]
    VERB_KEYS = {("captain", "attend"): "F", ("ace", "pause"): "E"}

    def __init__(self, cheap_after=None, paused=False, attended=True, refuse_attend=False):
        self.sim, self.keys, self.escapes, self.cheap_after = 0.0, [], 0, cheap_after
        self.session = 0.0     # the session clock: it moves only while the world runs
        self.wall = 0.0
        self.paused, self.attended, self.refuse_attend = paused, attended, refuse_attend
        self.worn = "captain"
        self.page = "play"
        self.presses = []      # (key, hat worn when it was pressed)
        self.toasts = []
        self.focus, self.checked = "G", set()
        self.pause_sticks = False   # a pause verb that does not clear

    def run_turn(self, n, action, timeout_s=0, **kw):
        if action == "press_key":
            key = kw.get("key")
            self.keys.append(key)
            self.presses.append((key, self.worn))
            self.escapes += key == "escape"
            self.page = _stepped(self.page, key)
            for h in self.HATS:
                if key == h["hat_key"]:
                    self.worn = h["hat"]
            if key == "'":
                self.checked = set()
            if key.upper() in ("G", "H"):
                if key.upper() == self.focus:
                    self.checked ^= {self.focus}
                else:
                    self.focus = key.upper()
            if key == "E" or key == "e":
                if self.worn == "ace" and not (self.paused and self.pause_sticks):
                    self.paused = not self.paused
            elif key in ("F", "f") and self.worn == "captain":
                if self.refuse_attend:
                    self.toasts.append({"text": "no bread to attend with", "importance": 2})
                else:
                    self.attended = True
            return {"ok": True}
        if action == "menu_pages":
            return {"hat": self.worn, "pages": PAGES, "page": self.page,
                    "next_key": ".", "prev_key": ",", "close_key": "ESC"}
        if action == "clock":
            if not self.paused and self.attended:
                self.session += 0.5
            return {"session_clock_s": self.session}
        if action == "market_quote":
            if not self.paused and self.attended:
                self.sim = (self.sim + 3.0) % 20.0
            return {"sim_s": self.sim, "stride": 1, "offers": [
                {"faction": "Millwright's Union", "resource": "\U0001F465", "ask": 250}]}
        if action == "confirm_state":
            return {"current_frame": self.worn}
        if action == "parity_state":
            return {"mode": 0, "paused": self.paused, "frame": self.worn}
        if action == "plot_glance":
            return {"plots": [{"key": "G", "biome": "Village", "attended": self.attended,
                               "focused": self.focus == "G"},
                              {"key": "H", "biome": "Village", "empty": True, "focused": self.focus == "H"}]}
        if action == "instrument_state":
            return {"checked_plots": sorted(self.checked)}
        if action == "hat_table":
            return {"hats": self.HATS}
        if action == "hat_keys":
            key = self.VERB_KEYS[(kw["hat"], kw["verb"])]
            return {"ok": True, "verb_key": key, "mode_index": 0, "mode_key": "1", "chord": "",
                    "presses": [{"mode_index": 0, "mode_key": "1", "key": key, "chord": ""}]}
        if action == "hint_ledger":
            return {"entries": list(self.toasts)}
        if action == "board_state":
            return {"deal_page": 0}
        if action == "resource_snapshot":
            return {"resources": {"resources": {"\U0001F465": 85, "\U0001F35E": 100}}}
        if action == "biome_slots":
            names = ["TheDemos", "StarterForest", "Village"]
            return {"active": "Village", "path": ["TheDemos", "Village"], "charted": names, "seated": names,
                    "parents": {"StarterForest": "TheDemos", "Village": "TheDemos", "TheDemos": ""},
                    "parent_ring": [{"register": 0, "key": "T", "name": "StarterForest", "charted": True},
                                    {"register": 1, "key": "Y", "name": "Village", "charted": True, "here": True}],
                    "inside_ring": []}
        if action == "overlay_text":
            cheap = self.cheap_after is not None and self.escapes >= self.cheap_after
            row = "|\U0001F35E\u27e9\u27e88~\U0001F35E|" if cheap else "|\U0001F35E\u27e9\u27e8250~\U0001F465|"
            return {"lines": [{"text": "faction/Millwright's Union@x"}, {"text": "[G]"}, {"text": row}]}
        return {"ok": True}


def _drive(monkeypatch, rig):
    import types
    import honest_opening as H
    clock = types.SimpleNamespace(now=0.0)
    stub = types.SimpleNamespace(time=lambda: clock.now,
                                 sleep=lambda s: setattr(clock, "now", clock.now + s))
    monkeypatch.setattr(H, "time", stub)
    d = H.HonestDrive(rig, log=lambda *a: None)
    d.PATIENT_BUDGET_SIM_S, d.PATIENT_BUDGET_WALL_S = 120.0, 600.0
    return d


def test_patient_pick_redeals_then_takes_the_offer_that_comes_into_reach(monkeypatch):
    rig = _ScriptedRig(cheap_after=3)
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is not None and why is None
    rec = d.report["patience"][-1]
    assert rec["dear_on_arrival"] is True and rec["redeals"] == 3 and rec["waits"] == 0
    assert "e" not in rig.keys, "E pauses the world and re-deals nothing; the drive never presses it"


def test_patient_pick_that_never_comes_reports_the_price_series_and_stops(monkeypatch):
    rig = _ScriptedRig(cheap_after=None)
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is None
    assert "PRICE UNREACHABLE" in why and "MILLWRIGHT-UNLOCKABLE" in why
    assert "redeal" in why and "wait" in why and "series [" in why and "wallet" in why
    assert "250\U0001F465" in why
    assert d._sim_elapsed >= d.PATIENT_BUDGET_SIM_S, "it must spend its sim-time budget, not give up early"


def test_a_paused_world_is_resumed_by_the_pause_verb_not_by_a_raw_key(monkeypatch):
    rig = _ScriptedRig(cheap_after=None, paused=True)
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is None and "PRICE UNREACHABLE" in why
    assert d._acts.get("resume") == 1 and not d._acts.get("attend")
    # The one press that ends the pause is the pause verb's key, pressed on the hat that
    # carries it (looked up from the hat table), and the hat worn before is worn again.
    assert [p for p in rig.presses if p[0].lower() == "e"] == [("e", "ace")]
    assert not any(k.lower() == "f" for k, _ in rig.presses), "no raw F: F is Attend on the Captain"
    assert rig.worn == "captain" and rig.paused is False
    assert d._sim_elapsed >= d.PATIENT_BUDGET_SIM_S, "once resumed the clock runs and the budget is spent"


def test_a_dormant_world_gets_one_attend_by_the_captains_verb_and_the_record_says_so(monkeypatch):
    rig = _ScriptedRig(cheap_after=8, attended=False)
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is not None and why is None
    rec = d.report["patience"][-1]
    assert rec["attends"] == 1 and rec["resumes"] == 0 and rec["attend_refused"] is None
    assert any('"attends": 1' in n for n in d.report["notes"]), "the patient note carries the attend"
    assert [p for p in rig.presses if p[0].lower() == "f"] == [("f", "captain")]
    assert not any(k.lower() == "e" for k, _ in rig.presses), "nothing paused, nothing to resume"
    assert rig.attended is True and rig.worn == "captain"


def test_a_dormant_world_that_refuses_the_attend_is_tried_once_and_the_failure_line_says_so(monkeypatch):
    rig = _ScriptedRig(cheap_after=None, attended=False, refuse_attend=True)
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is None and "PRICE UNREACHABLE" in why
    assert "the wait needed an attended plot" in why and "no bread to attend with" in why
    assert len([p for p in rig.presses if p[0].lower() == "f"]) == 1, "refused once, never retried"
    assert d._acts.get("attend", 0) == 0


def test_an_unstall_leaves_no_plot_checked_whether_or_not_the_plot_is_already_focused(monkeypatch):
    # The scripted focus starts on G: pressing G again would toggle its check mark.
    rig = _ScriptedRig(cheap_after=None, attended=False)
    d = _drive(monkeypatch, rig)
    assert d.unstall_clock("Village") is True
    assert rig.attended is True and rig.checked == set()
    assert not any(k.lower() == "g" for k, _ in rig.presses), "the focused plot's key is not pressed again"
    # Nothing focused (as a fresh board leaves it): the first G only focuses plot 0, so nothing
    # is checked and the unmark key is never pressed.
    rig = _ScriptedRig(cheap_after=None, attended=False)
    rig.focus = None
    d = _drive(monkeypatch, rig)
    assert d.unstall_clock("Village") is True
    assert rig.attended is True and rig.checked == set() and rig.focus == "G"
    assert "'" not in [k for k, _ in rig.presses], "no unmark key: the pick checks nothing"
    # With the focus elsewhere the plot is selected once: a move of focus, not a check.
    rig = _ScriptedRig(cheap_after=None, attended=False)
    rig.focus = "H"
    d = _drive(monkeypatch, rig)
    assert d.unstall_clock("Village") is True
    assert rig.focus == "G" and rig.checked == set() and rig.attended is True


def test_a_dormant_world_whose_attend_was_refused_presses_nothing_and_returns_false(monkeypatch):
    rig = _ScriptedRig(cheap_after=None, attended=False, refuse_attend=True)
    d = _drive(monkeypatch, rig)
    assert d.unstall_clock("Village") is True and d._attend_refused
    sent, escapes = len(rig.keys), rig.escapes
    assert d.unstall_clock("Village") is False
    assert len(rig.keys) == sent and rig.escapes == escapes, "no key, no board closed and reopened"
    # and let_clock_run does not watch the asks a second time for nothing
    polls, d._fast_clock = [], True   # the stride is already set: only the wait itself is counted
    orig = d.watch_asks
    d.watch_asks = lambda *a, **k: polls.append(1) or orig(*a, **k)
    d.let_clock_run("Millwright's Union", "Village")
    assert len(polls) == 1 and len(rig.keys) == sent


def test_a_pause_that_does_not_clear_is_not_counted_as_a_resume_and_is_written_down(monkeypatch):
    rig = _ScriptedRig(cheap_after=None, paused=True)
    rig.pause_sticks = True
    d = _drive(monkeypatch, rig)
    pick, _seen, why = d.patient_pick("Millwright's Union", None, "Village")
    assert pick is None and "PRICE UNREACHABLE" in why
    assert not d._acts.get("resume"), "a pause that is still on is not a resume"
    assert "pause did not clear" in why and "needed the world resumed" in why
    assert len([p for p in rig.presses if p[0].lower() == "e"]) == 1, "refused once, never retried"


def test_the_patient_record_carries_a_pause_that_did_not_clear(monkeypatch):
    rig = _ScriptedRig(cheap_after=8, paused=True)
    rig.pause_sticks = True
    d = _drive(monkeypatch, rig)
    d.PATIENT_BUDGET_SIM_S = 30.0
    d.patient_pick("Millwright's Union", None, "Village")
    assert d._resume_refused and "pause did not clear" in d._resume_refused


def test_a_world_that_runs_is_left_alone_while_the_drive_waits(monkeypatch):
    rig = _ScriptedRig(cheap_after=None)
    d = _drive(monkeypatch, rig)
    d.patient_pick("Millwright's Union", None, "Village")
    assert not d._acts.get("resume") and not d._acts.get("attend")
    assert not any(k.lower() in ("e", "f") for k, _ in rig.presses)


class _CountingRig:
    """Answers the reads the named presses make (two hats, the Captain worn first);
    records every key sent and wears the hat a hat key names."""

    HATS = [{"hat": "captain", "hat_key": "0", "modes": [{"mode": "tending", "mode_index": 0, "mode_key": "1"},
                                                          {"mode": "shaping", "mode_index": 1, "mode_key": "2"}]},
            {"hat": "ace", "hat_key": "9", "modes": [{"mode": "probe", "mode_index": 0, "mode_key": "1"}]}]
    VERBS = {("captain", "attend"): "F", ("captain", "pop"): "Q", ("ace", "measure"): "R",
             ("captain", "reap"): "Q"}

    def __init__(self):
        self.keys = []
        self.worn = "captain"
        self.page = "play"

    def run_turn(self, n, action, timeout_s=60, **kw):
        if action == "press_key":
            self.keys.append((kw["key"], kw.get("shift", False)))
            self.page = _stepped(self.page, kw["key"])
            for h in self.HATS:
                if kw["key"] == h["hat_key"]:
                    self.worn = h["hat"]
            return {}
        if action == "menu_pages":
            return {"hat": self.worn, "pages": PAGES, "page": self.page,
                    "next_key": ".", "prev_key": ",", "close_key": "ESC"}
        if action == "confirm_state":
            return {"current_frame": self.worn}
        if action == "parity_state":
            return {"mode": 0}
        if action == "hat_table":
            return {"hats": self.HATS}
        if action == "hat_keys":
            key = self.VERBS[(kw["hat"], kw["verb"])]
            chord = "shift+hold" if kw["verb"] == "reap" else ""
            return {"ok": True, "verb_key": key, "mode_index": 0, "mode_key": "1", "chord": chord,
                    "presses": [{"mode_index": 0, "mode_key": "1", "key": key, "chord": chord}]}
        raise AssertionError(action)


def test_the_drive_lets_time_pass_only_on_the_session_clock(monkeypatch):
    """A wait is Hats.wait_sim on a running world. A dormant one is woken first by the
    Captain's Attend; one that cannot be woken is not waited on, and the report says so."""
    import inspect
    import honest_opening as H
    assert "time.sleep" not in inspect.getsource(H)

    rig = _ScriptedRig(attended=False)
    d = _drive(monkeypatch, rig)
    d.wait(2.0)
    assert rig.attended and rig.session >= 2.0 and rig.worn == "captain"
    assert [p for p in rig.presses if p[0].lower() == "f"] == [("f", "captain")]

    rig = _ScriptedRig(attended=False, refuse_attend=True)
    d = _drive(monkeypatch, rig)
    d.wait(2.0)
    assert rig.session == 0.0
    assert any("the world stayed still" in n for n in d.report["notes"]), d.report["notes"]


def test_a_grow_that_destroys_a_seated_word_stops_the_drive():
    H, d = _bare_drive()
    before = [("a", "b"), ("c", "d"), ("a", "b")]
    d.words_of = lambda biome: [("a", "b"), ("c", "d"), ("a", "b"), ("e", "f")]
    assert d.overwritten("Village", before) == []
    d.words_of = lambda biome: [("a", "b"), ("e", "f"), ("a", "b")]
    assert d.overwritten("Village", before) == [("c", "d")]
    d.words_of = lambda biome: [("a", "b"), ("c", "d")]
    assert d.overwritten("Village", before) == [("a", "b")]     # one of two twins lost


def test_cull_spare_takes_the_last_seated_word_no_place_or_beat_holds():
    H, d = _bare_drive()
    words = [("k", "k"), ("x", "y"), ("m", "n"), ("\U0001F4A8", "\U0001F528")]
    d.words_of = lambda biome: list(words)
    d.kept_registers = lambda biome: {2}
    culled = []
    d.cull = lambda biome, word: culled.append(word)
    assert d.cull_spare("Village") is None
    assert culled == [("x", "y")]          # not the needed last word, not the kept one


def test_presses_are_counted_by_class_and_act_and_add_up_to_the_total_sent():
    import honest_opening as H
    rig = _CountingRig()
    d = H.HonestDrive(rig, log=lambda *_: None)
    d.act = "act0"
    d.menu.open_arc()                     # menu
    d.menu.close()                        # menu
    d.go_biome("b")                       # nav
    d.select_plot("g")                    # farm
    d.attend()                            # farm: the Captain is worn first, no hat switch
    d.act = "act1"
    d.go_biome("b")                       # nav
    d.strike()                            # nav (wear the Ace) + farm
    d.gather_bank()                       # nav (back to the Captain) + farm
    rep = d.press_report()
    assert rep["by_act"]["act0"] == {"menu": 2, "farm": 2, "nav": 1, "total": 5}
    assert rep["by_act"]["act1"] == {"menu": 0, "farm": 2, "nav": 3, "total": 5}
    assert rep["by_class"] == {"menu": 2, "farm": 4, "nav": 4}
    assert rep["total"] == rep["sent"] == len(rig.keys) == 10
    # The keyboard loop crosses hats twice per attend, strike, gather; the report counts them.
    assert rep["hat_switches"] == {"setup": 0, "act0": 0, "act1": 2, "act2": 0, "act3": 0, "act4": 0, "act5": 0, "act6": 0}
    assert rep["loop_hat_switches"] == rep["hat_switches"]
    assert rep["loop_verbs"] == {"setup": 0, "act0": 1, "act1": 2, "act2": 0, "act3": 0, "act4": 0, "act5": 0, "act6": 0}


def test_every_press_the_drive_sends_has_a_class():
    import honest_opening as H
    d = H.HonestDrive(_CountingRig(), log=lambda *_: None)
    with pytest.raises(AssertionError):
        d.press("x", kind="other")


# ---- the Deals read and the delivery retries (2026-12-22): no rig, the drive's own logic ----

def _bare_drive():
    import honest_opening as H
    d = object.__new__(H.HonestDrive)
    d.report = {"notes": []}
    return H, d


def test_read_deals_reads_once_and_fails_loudly_when_the_board_has_rows_the_screen_lacks():
    """The Deals page is one node kept across renders, so the rows are drawn once the board
    holds any. The read looks once: rows return as they are; a board with offers and a screen
    with none raises with what the screen showed; a board with nothing is an empty read."""
    H, d = _bare_drive()
    looks = []
    row = {"G": ["Millwright's Union", "|🌾⟩⟨2🌾|"]}
    d.screen_deals = lambda: looks.append(1) or row
    d.t = lambda action: pytest.fail("a drawn page needs no second look")
    assert d.read_deals() == row and len(looks) == 1
    d.screen_deals = lambda: {}
    d.lines = lambda: ["resource strip"]
    d.t = lambda action: {"offers": [{"id": 1}], "commitments": [], "deal_page": 0}
    with pytest.raises(RuntimeError, match="1 offers and 0 held deals.*resource strip"):
        d.read_deals()
    d.t = lambda action: {"offers": [], "commitments": []}
    assert d.read_deals() == {}


def test_millwright_delivery_tries_every_pick_it_finds_and_names_the_one_it_last_tried():
    """A pick patient_pick returns is tried on the next pass; the last pass makes no new pick,
    so the stop line names the offer that was actually looked for and failed."""
    H, d = _bare_drive()
    picks = iter([(0, {"resource": "🍞", "quantity": 44}, 0), (0, {"resource": "👥", "quantity": 7}, 0),
                  (0, {"resource": "🌾", "quantity": 2}, 0), (0, {"resource": "🔨", "quantity": 9}, 0)])
    called = {"pick": 0, "find": []}

    def patient_pick(faction, pays, biome):
        called["pick"] += 1
        return next(picks), [], None
    d.patient_pick = patient_pick
    d.actives = lambda: []
    d.find_offer_row = lambda f, p, res, qty: called["find"].append(res) or None
    d.screen_deals = lambda: {}
    d.lines = lambda: ["110🌾"]

    class _Menu:
        def close(self, *a, **k):
            pass
    d.menu = _Menu()
    out = d.millwright_delivery()
    assert called["find"] == ["🍞", "👥", "🌾"], called
    assert called["pick"] == 3, called    # the first pick plus one fresh pick per failed look except the last
    assert "for 2🌾" in out and "no row for 2🌾" in out, out
    assert "7👥" not in out and "35🍞" not in out


def test_a_row_off_the_page_is_looked_for_at_its_arcs_place():
    """The Arc page lists the graph you stand in and the places under it, so the drive walks to
    the place of the arc holding the beat, or, while that place is not charted, to the graph
    holding it. No rig: the walk is recorded."""
    H, d = _bare_drive()
    walked = []
    d.to_biome = lambda name: walked.append(name)
    charted = {"TheDemos", "StarterForest", "Village"}
    d.is_charted = lambda name: name in charted
    d.walk_to_row_of({"source_flag": "first_breath"})     # on the Forest
    d.walk_to_row_of({"source_flag": "woodlot_door"})     # its place is not charted yet
    charted.add("Woodlot")
    d.walk_to_row_of({"source_flag": "woodlot_contact"})  # two levels below the root
    assert walked == ["StarterForest", "Village", "Woodlot"]

    # A lesson sits in an arc like any beat, so it is looked for at that arc's place.
    del walked[:]
    d.walk_to_row_of({"tutorial_teaches": "wayfinding", "source_flag": ""})
    d.walk_to_row_of({"tutorial_teaches": "contracts", "source_flag": ""})
    d.walk_to_row_of({"tutorial_teaches": "reap_season", "source_flag": ""})
    assert walked == ["StarterForest", "Village", "TheDemos"]
    del walked[:]
    charted.remove("StarterForest")
    d.walk_to_row_of({"tutorial_teaches": "wayfinding", "source_flag": ""})
    assert walked == ["TheDemos"]                         # the Forest uncharted: the root lists it
    del walked[:]
    d.walk_to_row_of({"source_flag": ""})                 # in no arc: on every page, no walk
    assert walked == []


def test_the_arc_page_is_opened_once_and_only_after_the_walk():
    """The walk comes before the page opens, so a row elsewhere costs no second open."""
    H, d = _bare_drive()
    did = []
    d.walk_to_row_of = lambda q: did.append("walk " + q["tutorial_teaches"])
    d.row_key_for = lambda snippet: "G"

    class _Menu:
        def __getattr__(self, name):
            return lambda *a, **k: did.append(name)
    d.menu = _Menu()
    assert d.choose_story_row("x", quest={"tutorial_teaches": "wayfinding"})
    assert did == ["walk wayfinding", "open_arc", "pick_row", "accept_row", "close"]


def test_a_page_is_reached_by_counted_step_presses(monkeypatch):
    import honest_opening as H
    rig = _CountingRig()
    d = H.HonestDrive(rig, log=lambda *_: None)
    d.menu.open_arc()
    assert [k for k, _ in rig.keys] == ["."]
    d.menu.close()
    del rig.keys[:]
    d.menu.open_market()
    assert [k for k, _ in rig.keys] == [".", "."]
    del rig.keys[:]
    d.menu.show("controls/guide")   # one step on from Deals
    assert [k for k, _ in rig.keys] == ["."]
    d.menu.close()
    del rig.keys[:]
    d.menu.show("controls/guide")   # the shorter way round is back
    assert [k for k, _ in rig.keys] == [","]
    with pytest.raises(ValueError):
        d.menu.show("atlas/hints")
