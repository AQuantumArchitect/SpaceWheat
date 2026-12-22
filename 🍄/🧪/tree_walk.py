#!/usr/bin/env python3
"""Chart a place the way a player does: stand in the graph that holds it, put the
cursor on the register that carries its pair, wear Captain, press Chart.

There is one way in (Core/Farm.gd `chart`), and this is the keyboard road to it.
The tree comes from the rig's read-only verb `world_tree`; no key is spelled here:
the biome key comes from `biome_slots` (parent_ring), the plot key from `plot_glance`, and the Chart
key from the hat table (`Hats.verb("captain", "chart")`).

    from tree_walk import chart_here, go_up
    why = chart_here(drive, "Woodlot")        # None on success, else the reason
    go_up(drive)                              # Captain Up, one graph toward the root

`drive` is anything with `.t(action, **kw)` (a rig verb), `.press(key, ...)`,
`.hats` (a Hats) and, optionally, `.go_biome(key)` / `.select_plot(key)`.
"""
from __future__ import annotations

from typing import Optional



def tree(drive) -> dict:
    """The saved shape of the world tree: {"path": [...], "nodes": {id: {...}}}."""
    r = drive.t("world_tree")
    return (r.get("world_tree") or {}).get("world_tree") or r.get("world_tree") or {}


def node_named(drive, name: str) -> Optional[dict]:
    nodes = tree(drive).get("nodes", {})
    for nid, n in nodes.items():
        if n.get("name") == name:
            return dict(n, id=nid)
    return None


def _plot_key(drive, holder: str, register: int) -> Optional[str]:
    """The ring key of the plot that sits on `register` of `holder` (plot_glance names it)."""
    for p in drive.t("plot_glance").get("plots", []):
        if p.get("biome") == holder and int(p.get("pos", [-1, -1])[0]) == register:
            return str(p.get("key", "")).lower()
    return None


def _slot_key(drive, biome: str) -> Optional[str]:
    for s in drive.t("biome_slots").get("parent_ring", []):
        if s.get("name") == biome and s.get("charted") and s.get("key"):
            return str(s.get("key"))
    return None


def stand_in(drive, biome: str, settle: int = 6) -> bool:
    """Press the biome key of a graph the rail already holds. False if it is not on the rail."""
    active = drive.t("biome_slots").get("active", "")
    if active == biome:
        return True
    key = _slot_key(drive, biome)
    if key is None:
        return False
    drive.go_biome(key, settle=settle)
    return drive.t("biome_slots").get("active", "") == biome


class WalkError(RuntimeError):
    """A press did not take the player where the report said it would."""


def _report(drive) -> dict:
    return drive.t("biome_slots")


def _chain(parents: dict, name: str) -> list:
    """name, its parent, ... the root (names)."""
    out = []
    while name and name not in out:
        out.append(name)
        name = parents.get(name, "")
    return out


def walk_to(drive, name: str, max_presses: int = 24) -> list:
    """Stand in the charted place `name` by pressing only what a player presses.

    Reads nothing but the rig's `biome_slots` report (active, path, here, parent_ring,
    inside_ring, charted, seated, parents) and re-reads it after every press. A sibling
    on the ring is one ring key; anything else is Up toward the place that holds it, then
    Chart from the plot that carries it (a charted place is entered, a seated one that
    is not charted yet is charted there and then). Fails loudly (WalkError) if the name
    is neither charted nor seated, or a press does not move the report where it should. Returns the presses: [("ring", key) | ("plot", key) | ("verb", name)].
    """
    presses: list = []
    for _ in range(max_presses):
        rep = _report(drive)
        here = rep.get("active", "")
        if here == name:
            return presses
        charted = rep.get("charted", [])
        if name not in charted and name not in rep.get("seated", []):
            raise WalkError("%s is not charted or seated, so no press reaches it (charted: %s)" % (name, ", ".join(charted)))
        chain = _chain(rep.get("parents", {}), name)
        for e in rep.get("parent_ring", []):
            # A charted sibling that is the target, or holds it, is one ring key away.
            if e.get("name") in chain and e.get("charted") and e.get("key") and not e.get("here"):
                drive.go_biome(str(e["key"]).lower())
                presses.append(("ring", str(e["key"])))
                break
        else:
            path = rep.get("path", [])
            if here in chain[1:]:
                child = chain[chain.index(here) - 1]
                plot = next((i for i in rep.get("inside_ring", []) if i.get("name") == child), None)
                if plot is None or not plot.get("key"):
                    raise WalkError("%s sits on no plot of %s" % (child, here))
                drive.select_plot(str(plot["key"]).lower(), settle=4)
                presses.append(("plot", str(plot["key"])))
                drive.hats.verb("captain", "chart", settle=30)
                presses.append(("verb", "chart"))
            elif len(path) > 1:
                drive.hats.verb("captain", "ascend", settle=20)
                presses.append(("verb", "ascend"))
            else:
                raise WalkError("the root has no parent; %s is not below %s" % (name, here))
        after = _report(drive)
        if after.get("active") == here and after.get("path") == rep.get("path"):
            raise WalkError("the press did not move you from %s toward %s: %s (path %s)" % (
                here, name, presses[-1], rep.get("path")))
    raise WalkError("%s not reached after %d presses: %s" % (name, max_presses, presses))


def chart_here(drive, name: str, settle: int = 30) -> Optional[str]:
    """Chart the place `name` from the graph that holds it. None on success, else why not."""
    node = node_named(drive, name)
    if node is None:
        return "the world tree has no place named %s" % name
    if node.get("charted"):
        return None
    parent = (tree(drive).get("nodes", {}) or {}).get(node.get("parent", ""), {})
    holder = parent.get("name", "")
    if holder == "":
        return "%s has no parent graph to chart it from" % name
    try:
        walk_to(drive, holder)
    except WalkError as e:
        return "could not stand in %s to chart %s: %s" % (holder, name, e)
    reg = int(node.get("register", -1))
    if reg < 0:
        return "%s sits on no register of %s" % (name, holder)
    key = _plot_key(drive, holder, reg)
    if key is None:
        return "no plot of %s sits on register %d" % (holder, reg)
    drive.select_plot(key, settle=4)
    drive.hats.verb("captain", "chart", settle=settle)
    again = node_named(drive, name)
    if again is None or not again.get("charted"):
        return "Chart did not open %s from %s (register %d)" % (name, holder, reg)
    standing = drive.t("biome_slots").get("active", "")
    path = tree(drive).get("path", [])
    if standing != name or not path or path[-1] != again.get("id"):
        return "Chart opened %s but the active graph is %s (path ends at %s), not the inside" % (
            name, standing or "none", path[-1] if path else "nothing")
    return None


def go_up(drive, settle: int = 20) -> None:
    """Captain Up: one graph toward the root."""
    drive.hats.verb("captain", "ascend", settle=settle)


class Walker:
    """The drive surface tree_walk needs, built from the three things every drive
    already has: `go(action, **kw)` (one rig verb), `press(key, settle)` and a Hats."""

    def __init__(self, go, press, hats):
        self._go, self._press, self.hats = go, press, hats

    def t(self, action, **kw):
        return self._go(action, **kw)

    def go_biome(self, key, settle=6):
        return self._press(key, settle)

    def select_plot(self, key, settle=4):
        return self._press(key, settle)
