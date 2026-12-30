"""tree_walk.walk_to reads only the rig's biome_slots report and presses what a player presses.

A fake rig answers biome_slots from a small world tree and moves the player when a ring
key, Up (ascend) or Chart is pressed. Each press goes through the drive's own press
methods, so the presses the walk returns are the presses made.
"""
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "\U0001F344" / "\U0001F9EA"))

import tree_walk  # noqa: E402

# name -> (parent, register). TheDemos is the root; Forest and Village are its first two.
TREE = {
    "TheDemos": ("", -1),
    "StarterForest": ("TheDemos", 0),
    "Village": ("TheDemos", 1),
    "Woodlot": ("Village", 0),
}
RING_KEYS = ["T", "Y", "U", "I", "O", "P"]
PLOT_KEYS = ["G", "H", "J", "K", "L", ";"]


class FakeRig:
    """A drive double: .t, .go_biome, .select_plot and .hats.verb, with a tree behind them."""

    def __init__(self, charted, here="TheDemos"):
        self.charted = list(charted)
        self.here = here
        self.cursor = None
        self.pressed = []
        self.hats = self

    @property
    def seated(self):
        """Charted places and the doors on the rings of charted graphs."""
        return [n for n, (p, _r) in TREE.items() if n in self.charted or (p and p in self.charted)]

    def _children(self, name):
        return [n for n, (p, _r) in TREE.items() if p == name]

    def t(self, action, **_kw):
        assert action == "biome_slots"
        up = TREE[self.here][0]
        ring = [{"register": TREE[n][1], "key": RING_KEYS[TREE[n][1]], "name": n,
                 "charted": n in self.charted, "built": n in self.charted, "here": n == self.here}
                for n in self._children(up)] if up else []
        inside = [{"register": TREE[n][1], "key": PLOT_KEYS[TREE[n][1]], "name": n,
                   "charted": n in self.charted, "built": n in self.charted}
                  for n in self._children(self.here)]
        path, cur = [], self.here
        while cur:
            path.insert(0, cur)
            cur = TREE[cur][0]
        return {"active": self.here, "path": path, "parent_ring": ring, "inside_ring": inside,
                "charted": self.charted, "seated": self.seated,
                "parents": {n: TREE[n][0] for n in self.seated}}

    def go_biome(self, key, settle=6):
        self.pressed.append(("ring", key.upper()))
        up = TREE[self.here][0]
        for n in self._children(up):
            if RING_KEYS[TREE[n][1]] == key.upper() and n in self.charted:
                self.here = n

    def select_plot(self, key, settle=4):
        self.pressed.append(("plot", key.upper()))
        self.cursor = key.upper()

    def verb(self, hat, verb, settle=0):
        assert hat == "captain"
        self.pressed.append(("verb", verb))
        if verb == "ascend" and TREE[self.here][0]:
            self.here = TREE[self.here][0]
        elif verb == "chart":
            for n in self._children(self.here):
                if PLOT_KEYS[TREE[n][1]] == self.cursor:
                    if n not in self.charted:
                        self.charted.append(n)  # Chart pays and charts a seated door
                    self.here = n


def test_root_to_village_to_woodlot_is_chart_chart():
    rig = FakeRig(["TheDemos", "StarterForest", "Village", "Woodlot"])
    presses = tree_walk.walk_to(rig, "Woodlot")
    assert presses == [("plot", "H"), ("verb", "chart"), ("plot", "G"), ("verb", "chart")]
    assert rig.here == "Woodlot"


def test_up_then_the_sibling_ring_key():
    rig = FakeRig(["TheDemos", "StarterForest", "Village", "Woodlot"], here="Woodlot")
    presses = tree_walk.walk_to(rig, "StarterForest")
    assert presses == [("verb", "ascend"), ("ring", "T")]
    assert rig.here == "StarterForest"


def test_a_sibling_is_one_ring_key_and_standing_there_is_no_press():
    rig = FakeRig(["TheDemos", "StarterForest", "Village"], here="StarterForest")
    assert tree_walk.walk_to(rig, "Village") == [("ring", "Y")]
    assert tree_walk.walk_to(rig, "Village") == []


def test_a_seated_door_that_is_not_charted_is_charted_from_its_parent():
    rig = FakeRig(["TheDemos", "StarterForest", "Village"], here="StarterForest")
    assert "Woodlot" in rig.seated and "Woodlot" not in rig.charted
    presses = tree_walk.walk_to(rig, "Woodlot")
    assert presses == [("ring", "Y"), ("plot", "G"), ("verb", "chart")]
    assert rig.here == "Woodlot" and "Woodlot" in rig.charted


def test_a_target_that_is_neither_charted_nor_seated_is_refused_and_nothing_is_pressed():
    # The Village is not charted, so the door on its ring is not on any charted graph.
    rig = FakeRig(["TheDemos", "StarterForest"])
    assert "Woodlot" not in rig.seated
    with pytest.raises(tree_walk.WalkError, match="not charted or seated"):
        tree_walk.walk_to(rig, "Woodlot")
    assert rig.pressed == []


def test_a_press_that_moves_nothing_fails_loudly():
    rig = FakeRig(["TheDemos", "StarterForest", "Village"], here="Village")

    def stuck(key, settle=6):
        rig.pressed.append(("ring", key.upper()))
    rig.go_biome = stuck
    with pytest.raises(tree_walk.WalkError, match="did not move"):
        tree_walk.walk_to(rig, "StarterForest")
