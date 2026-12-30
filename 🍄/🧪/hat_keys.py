#!/usr/bin/env python3
"""Wear a hat and press a verb BY NAME through the rig.

The key for a hat and for a verb lives in one table, Core/GameState/ToolConfig.gd.
The rig's read-only verbs `hat_keys` and `hat_table` (🍄/🎛️/rig_listener.gd) report
what that table says, so a drive never spells "8" or "R" for a hat or a verb: when
a later stage moves a verb to another hat, no drive changes.

    hats = Hats(lambda action, **kw: rig.run_turn(next_id(), action, timeout_s=60, **kw))
    hats.wear("ace")                 # presses the Ace hat key unless already worn
    hats.verb("ace", "measure")      # wears Ace, selects the verb's mode, presses its key

`run(action, **kw)` is any callable that sends one rig verb and returns the result
dict. Reads here (`hat_keys`, `hat_table`, `confirm_state`, `parity_state`) are
orientation only; every key actually pressed goes through `press(key, settle,
shift, ctrl, kind)` so the caller can count it.

MENU keys (comma, period, escape, A/D pages, G/H/J row keys ...) are NOT hats. They are
named, one helper per menu action, in `MenuKeys` below, so a later stage that
changes the menu changes one place.
"""
from __future__ import annotations

import re
import time
from pathlib import Path
from typing import Callable, Dict, List, Optional


class Hats:
    def __init__(self, run: Callable[..., dict], press: Optional[Callable[..., object]] = None):
        self.run = run
        self._press = press
        self._keys: Dict[tuple, dict] = {}
        self._table: Optional[List[dict]] = None

    # ---- reads from ToolConfig through the rig -------------------------
    def keys(self, hat: str, verb: str, chord: Optional[str] = None) -> dict:
        """{hat_key, verb_key, mode, mode_index, mode_key, chord, presses} for hat+verb.
        With `chord` ("", "shift", "shift+hold") the answer is the press that uses
        that chord (Mass Strike is measure with chord "shift")."""
        k = (hat, verb)
        if k not in self._keys:
            r = self.run("hat_keys", hat=hat, verb=verb)
            if r.get("ok") is False or "verb_key" not in r:
                raise KeyError("rig has no verb %r on hat %r: %s" % (verb, hat, r.get("error")))
            self._keys[k] = r
        r = self._keys[k]
        if chord is None:
            return r
        hits = [p for p in r["presses"] if p["chord"] == chord]
        if not hits:
            raise KeyError("verb %r on hat %r has no %r chord" % (verb, hat, chord))
        return dict(r, verb_key=hits[0]["key"], mode=hits[0].get("mode", r.get("mode")),
                    mode_index=hits[0]["mode_index"], mode_key=hits[0]["mode_key"],
                    chord=chord, presses=hits)

    def clock(self) -> dict:
        """{session_clock_s, playhead_s, rate, past, held, paused} from the rig."""
        r = self.run("clock")
        if r.get("ok") is False or "session_clock_s" not in r:
            raise KeyError("rig gave no clock: %s" % r.get("error"))
        return r

    def wait_sim(self, seconds: float, timeout: float = 60.0) -> dict:
        """Poll until the session clock has moved by `seconds`: tests wait on sim time,
        never on wall time (`timeout` only bounds a world that is not running)."""
        start = float(self.clock()["session_clock_s"])
        deadline = time.monotonic() + timeout
        while True:
            now = self.clock()
            if float(now["session_clock_s"]) - start >= seconds:
                return now
            if time.monotonic() >= deadline:
                raise TimeoutError("sim clock moved %.3f of %.3f s in %.0f s: %r" % (
                    float(now["session_clock_s"]) - start, seconds, timeout, now))
            time.sleep(0.1)

    def hat_key(self, hat: str) -> str:
        for h in self.table():
            if h["hat"] == hat:
                return h["hat_key"]
        raise KeyError("rig has no hat %r" % hat)

    def table(self) -> List[dict]:
        """Every hat with its key, modes and verbs, as ToolConfig declares them."""
        if self._table is None:
            self._table = self.run("hat_table").get("hats", [])
        return self._table

    def worn(self) -> str:
        return str(self.run("confirm_state").get("current_frame", ""))

    def mode(self) -> int:
        return int(self.run("parity_state").get("mode", 0))

    # ---- presses -------------------------------------------------------
    def press(self, key, settle=8, shift=False, ctrl=False, kind="farm", hold=False):
        """One key. `hold` keeps it down past the game's hold time (the rig waits on
        the game's own clock); it is only set when the table's chord for the verb says so."""
        if self._press is not None:
            if hold:
                return self._press(key, settle=settle, shift=shift, ctrl=ctrl, kind=kind, hold=True)
            return self._press(key, settle=settle, shift=shift, ctrl=ctrl, kind=kind)
        extra = {"hold": True} if hold else {}
        return self.run("press_key", key=("ctrl+" + key) if ctrl else key,
                        shift=shift, settle_frames=settle, **extra)

    def wear(self, hat: str, settle=6, force=False):
        """Press the hat's key unless the hat is already worn (a hat key pressed
        while wearing that hat falls back to the default hat, it does not re-don)."""
        if not force and self.worn() == hat:
            return False
        self.press(self.hat_key(hat), settle=settle, kind="nav")
        return True

    def carrier(self, verb: str) -> str:
        """The hat that carries verb `verb` on a plain key (the first one in the table's
        order). A drive that needs "the hat that attends" asks here and names no hat."""
        for h in self.table():
            for m in h["modes"]:
                if any(v["verb"] == verb for v in m["verbs"]):
                    return h["hat"]
        raise KeyError("no hat carries verb %r" % verb)

    def modes(self, hat: str) -> int:
        for h in self.table():
            if h["hat"] == hat:
                return len(h["modes"])
        raise KeyError("rig has no hat %r" % hat)

    def key_for_label(self, hat: str, label: str) -> str:
        """The key of the verb chip labelled `label`, for a caller that knows the chip by its
        text rather than its verb id (the Ace's Pause is declared with action "pause" and is
        better pressed by that name: Hats.verb(hat, "pause"))."""
        for h in self.table():
            if h["hat"] == hat:
                for m in h["modes"]:
                    for v in m["verbs"]:
                        if v["label"] == label:
                            return v["key"]
        raise KeyError("hat %r has no chip labelled %r" % (hat, label))

    def verb_row_keys(self) -> List[str]:
        """The keys of the four-chip action row, as the table declares them."""
        return sorted({v["key"].lower() for h in self.table() for m in h["modes"] for v in m["verbs"]})

    def mode_keys(self) -> List[str]:
        return sorted({m["mode_key"] for h in self.table() for m in h["modes"]})

    def press_for(self, hat: str, verb: str, chord: Optional[str] = None) -> tuple:
        """(key, shift) as press_key takes them."""
        info = self.keys(hat, verb, chord)
        c = str(info["presses"][0]["chord"])
        return (str(info["presses"][0]["key"]).lower(), c.startswith("shift"))

    def press_how(self, hat: str, verb: str, chord: Optional[str] = None) -> tuple:
        """(key, shift, hold) as the table's chord for the verb asks them."""
        info = self.keys(hat, verb, chord)
        c = str(info["presses"][0]["chord"])
        return (str(info["presses"][0]["key"]).lower(), c.startswith("shift"), c.endswith("+hold"))

    def select_mode(self, hat: str, mode: str, settle=3):
        """Press the key that selects the named mode of `hat` (the table's order)."""
        for h in self.table():
            if h["hat"] == hat:
                for m in h["modes"]:
                    if m["mode"] == mode:
                        return self.press(m["mode_key"], settle=settle, kind="nav")
        raise KeyError("hat %r has no mode %r" % (hat, mode))

    def verb(self, hat: str, verb: str, settle=8, wear=True, chord: Optional[str] = None):
        """Wear the hat (unless wear=False: the caller already has), press the verb's
        key with its chord (plain, Shift, or Shift held) as the table declares. A hat with
        several modes presses the verb in the live mode when that mode offers it,
        else selects the first mode that does."""
        info = self.keys(hat, verb, chord)
        if wear:
            self.wear(hat)
        pick = info["presses"][0]
        if self.modes(hat) > 1:
            live = self.mode()
            pick = next((p for p in info["presses"] if p["mode_index"] == live
                         and (chord is not None or p["chord"] == info["chord"])), pick)
            if int(pick["mode_index"]) != live:
                self.press(pick["mode_key"], settle=4, kind="nav")
        c = str(pick["chord"])
        return self.press(str(pick["key"]).lower(), settle=settle,
                          shift=c.startswith("shift"), kind="farm", hold=c.endswith("+hold"))


_REGISTRY = (Path(__file__).resolve().parents[2] / "UI" / "Core" / "MenuRegistry.gd").read_text(encoding="utf-8")


def page_ids() -> List[str]:
    """Every page id of MenuRegistry.PAGES, for drivers that look at each page."""
    block = _REGISTRY.split("const PAGES := {")[1].split("\n}")[0]
    return re.findall(r'^\t"([^"]+)": \{', block, re.M)


class MenuKeys:
    """One named helper per menu action. A menu has no letter: a page is reached by
    stepping the worn hat's list, which `read("menu_pages")` returns.
    `press(key, settle)` is the caller's counted menu press."""

    STEP_NEXT = re.search(r'STEP_NEXT_KEY := "(.)"', _REGISTRY).group(1)
    STEP_PREV = re.search(r'STEP_PREV_KEY := "(.)"', _REGISTRY).group(1)
    ARC = "controls/arc"
    DEALS = "quests/deals"

    def __init__(self, press: Callable[..., object], read: Optional[Callable[..., dict]] = None):
        self._p = press
        self._read = read

    def show(self, page, settle=6):
        """Step to `page` the shorter way round, and check that it is on screen."""
        state = self._read("menu_pages")
        if state.get("page") == "":
            # The escape menu is up (a second Escape on the bare field opens it): close it.
            self.close(settle=settle)
            state = self._read("menu_pages")
        if state.get("page") == page:
            return state
        pages = list(state.get("pages") or [])
        if page not in pages:
            raise ValueError("%s is not on %s's list: %s" % (page, state.get("hat"), pages))
        at = pages.index(state["page"]) if state.get("page") in pages else 0
        to = pages.index(page)
        ahead, behind = (to - at) % len(pages), (at - to) % len(pages)
        key = state["next_key"] if ahead <= behind else state["prev_key"]
        for _ in range(min(ahead, behind)):
            self._p(key, settle=settle)
        state = self._read("menu_pages")
        if state.get("page") != page:
            raise RuntimeError("stepped to %r, wanted %r" % (state.get("page"), page))
        return state

    def open_arc(self, settle=6):          # the Arc page
        return self.show(self.ARC, settle=settle)

    def open_market(self, settle=8):       # the Deals page: offers and held deals
        return self.show(self.DEALS, settle=settle)

    def leave_history(self, settle=6):     # 4: back from the history view of Deals
        return self._p("4", settle=settle)

    def clock_faster(self, settle=4):      # =: the clock one step faster
        return self._p("=", settle=settle)

    def clock_slower(self, settle=4):      # -: the clock one step slower
        return self._p("-", settle=settle)

    def pick_word(self, slot, settle=12):  # Q / E / R: a word in the picker submenu
        return self._p(str(slot).lower(), settle=settle)

    def pick_row(self, key, settle=6):     # a row key (G H J K L ;)
        return self._p(key, settle=settle)

    def accept_row(self, settle=12):       # R on a menu: accept / sign
        return self._p("r", settle=settle)

    def refresh(self, settle=8):           # E on the market: refresh
        return self._p("e", settle=settle)

    def page(self, forward, settle=6):     # D / A: next / previous page
        return self._p("d" if forward else "a", settle=settle)

    def next_words(self, settle=8):        # F in the word picker: next page
        return self._p("f", settle=settle)

    def confirm(self, settle=4):           # F: confirm a destructive verb (Cull)
        return self._p("f", settle=settle)

    def close(self, settle=6):             # escape
        return self._p("escape", settle=settle)


def hats_from(go, press) -> "Hats":
    """Hats bound to a script's own `go(action, **kw)` and `press(key, settle)`
    helpers (the turn_driver idiom). A shifted or Ctrl chord goes through
    `go("press_key", ...)` because those helpers take no modifiers."""
    def _press(key, settle=8, shift=False, ctrl=False, kind="farm", hold=False):
        if shift or ctrl or hold:
            extra = {"hold": True} if hold else {}
            return go("press_key", key=("ctrl+" + key) if ctrl else key,
                      shift=shift, settle_frames=settle, **extra)
        return press(key, settle)
    return Hats(go, press=_press)
