#!/usr/bin/env python3
"""Chart a place the way a player does: stand in the graph that holds it, put the
cursor on the register that carries its pair, wear Captain, press Chart.

There is one way in (Core/Farm.gd `chart`), and this is the keyboard road to it.
The tree comes from the rig's read-only verb `world_tree`; no key is spelled here:
the biome key comes from `biome_slots`, the plot key from `plot_glance`, and the Chart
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
    for s in drive.t("biome_slots").get("slots", []):
        if s.get("biome") == biome:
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
    if not stand_in(drive, holder):
        return "could not stand in %s to chart %s" % (holder, name)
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
