"""The committed version 12 save: tests/fixtures/v12_tree_c.tres.

It was played by tests/fixtures/make_v12_save_fixtures.py: the root, the Forest, the Village,
the Woodlot and the Spring are charted; one generated inside of the Forest at depth 1 and one
inside it at depth 2; every charted place holds a probe on the register it hangs from, and one
held probe carries a bank. The file also carries the session clock and the run id, written
by the generator as known values.

The first group reads the file as text (no Godot). The second boots the real game, loads the
file and reports what the loader makes of it; it fails, not skips, when Godot is missing.
"""
import os
import re
import shutil
from pathlib import Path

import pytest

from test_save_format_freeze import FROZEN_SCHEMAS, _declared_version

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "tests" / "fixtures" / "v12_tree_c.tres"

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1", reason="SW_SKIP_LONG=1")

FIVE = {"TheDemos", "StarterForest", "Village", "Woodlot", "FreshwaterSpring"}


def _text() -> str:
    return FIXTURE.read_text(encoding="utf-8")


def _resource_keys(text: str) -> set:
    return set(re.findall(r"^(\w+) = ", text.split("[resource]\n", 1)[1], re.M)) - {"script"}


def _nodes(text: str) -> list:
    """The saved world_tree nodes, read from the file: (name, authored, charted, depth)."""
    body = text[text.index("world_tree = {"):]
    out = []
    for m in re.finditer(
            r'"authored": (true|false),\n"charted": (true|false),\n"depth": (\d+),\n(?:"[a-z_]+": [^\n]*\n)*?"name": "([^"]+)"',
            body):
        out.append((m.group(4), m.group(1) == "true", m.group(2) == "true", int(m.group(3))))
    return out


def test_the_fixture_is_a_current_version_save_that_writes_only_frozen_fields():
    t = _text()
    assert int(re.search(r"^save_version = (\d+)$", t, re.M).group(1)) == 12 == _declared_version()
    assert _resource_keys(t) <= FROZEN_SCHEMAS[12], sorted(_resource_keys(t) - FROZEN_SCHEMAS[12])
    # The world lives in the tree: the old lists are written empty (or elided).
    assert "unlocked_biomes" not in _resource_keys(t) and "active_biome_name" not in _resource_keys(t)
    assert re.search(r"^unexplored_biome_pool = Array\[String\]\(\[\]\)$", t, re.M)


def test_the_fixture_tree_charts_five_places_and_two_generated_insides():
    nodes = _nodes(_text())
    charted_authored = {n for n, authored, charted, _ in nodes if authored and charted}
    assert charted_authored == FIVE, charted_authored
    gen = sorted(depth for n, authored, charted, depth in nodes if not authored and charted)
    assert gen == [1, 2], gen


def test_the_fixture_holds_six_probes_and_one_bank():
    t = _text()
    assert t.count('"is_planted": true') == 6
    assert t.count('"strikes": [{') == 1


def test_the_fixture_carries_a_known_session_clock_and_run_id():
    t = _text()
    assert re.search(r"^session_clock_s = 123\.46$", t, re.M)
    assert re.search(r'^run_id = "fixture_run"$', t, re.M)
    assert "game_time" not in _resource_keys(t)


@LONG
def test_the_fixture_loads_into_the_tree_it_was_saved_from(rig_boot, tmp_path):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    rig, _proc = rig_boot(prefix="sw_fixture_v12_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0", "RIG_QUEUE_POLL_MS": "60"},
                          sentinel_timeout_s=240.0)
    r = rig.run_turn(1, "load_game_path", path=str(FIXTURE), timeout_s=120)
    assert r.get("loaded"), r
    report = rig.run_turn(2, "biome_slots", timeout_s=60)
    charted = set(report["charted"])
    assert FIVE <= charted and len(charted) == 7, report["charted"]
    generated = charted - FIVE
    assert all(name.startswith("FX_") for name in generated), generated
    # The two generated insides hang one under the other, the first under the Forest.
    parents = report["parents"]
    first = next(n for n in generated if parents[n] == "StarterForest")
    second = next(n for n in generated if n != first)
    assert parents[second] == first, parents
    # Standing where the save stood: the root.
    assert report["active"] == "TheDemos" and report["path"] == ["TheDemos"], report
    tree = rig.run_turn(3, "world_tree", timeout_s=60)["world_tree"]
    tree = tree.get("world_tree") or tree
    depths = sorted(n["depth"] for n in tree["nodes"].values() if n.get("charted") and not n.get("authored"))
    assert depths == [1, 2], depths
    # One held probe per charted place that hangs from a register: six of them, one banked.
    terms = [t for t in rig.run_turn(4, "terminal_state", timeout_s=60)["terminals"] if t["bound"]]
    assert len(terms) == 6, terms
    banked = [t for t in terms if t["strikes"]]
    assert len(banked) == 1 and banked[0]["biome"] == "StarterForest", banked
    assert int(banked[0]["strikes"][0]["amount"]) >= 1
    # The loaded farm carries the saved run id and clock on into its next save (the world has
    # run since the load, so the clock is at or past the saved one; tests/test_session_clock.py
    # reads it exactly, in the same frame as the load).
    again = tmp_path / "resaved.tres"
    assert rig.run_turn(5, "save_game_path", path=str(again), timeout_s=60).get("saved")
    resaved = again.read_text(encoding="utf-8")
    assert re.search(r'^run_id = "fixture_run"$', resaved, re.M)
    assert 123.46 <= float(re.search(r"^session_clock_s = (\S+)$", resaved, re.M).group(1)) < 1000.0


def _as_an_old_cull_left_it(text: str) -> str:
    """The fixture with probes off their registers' columns, as a Cull that packed the register
    list and left the columns saved them: the root's two one column right, the Forest's one on
    column 1. Their picks, an entangled pair and a bell-gate record stand where they stand."""
    head, rest = text.split("\nplots = Array[Dictionary]([{\n", 1)
    body, tail = rest.split("\n}])\n", 1)
    blocks = body.split("\n}, {\n")
    moves = {(1, 0): (2, 0), (2, 0): (3, 0), (3, 0): (1, 0), (0, 1): (1, 1), (1, 1): (0, 1)}
    linked = {(1, 0): (3, 0), (2, 0): (2, 0)}   # the pair, by the position each was saved at
    moved = 0
    for i, block in enumerate(blocks):
        at = tuple(int(n) for n in re.search(r'"position": Vector2i\((\d+), (\d+)\)', block).groups())
        if at in moves:
            block = block.replace('"position": Vector2i(%d, %d)' % at,
                                  '"position": Vector2i(%d, %d)' % moves[at])
            moved += 1
        if at in linked:
            assert '"entangled_with": []' in block, block
            block = block.replace('"entangled_with": []',
                                  '"entangled_with": [Vector2i(%d, %d)]' % linked[at])
        blocks[i] = block
    assert moved == len(moves), moved
    text = head + "\nplots = Array[Dictionary]([{\n" + "\n}, {\n".join(blocks) + "\n}])\n" + tail
    for key in ("revealed_plots", "selected_plot_positions"):
        line = re.search(r"^%s = .*$" % key, text, re.M).group(0)
        assert "Vector2i(0, 1)" in line, line
        text = text.replace(line, line.replace("Vector2i(0, 1)", "Vector2i(1, 1)"))
    before, root_state = text.split('\n"TheDemos": {\n', 1)
    assert '"bell_gates": [],' in root_state
    root_state = root_state.replace(
        '"bell_gates": [],', '"bell_gates": [[{"x": 2, "y": 0}, {"x": 3, "y": 0}]],', 1)
    return before + '\n"TheDemos": {\n' + root_state


@LONG
def test_a_save_with_probes_off_their_columns_loads_with_one_node_a_register(rig_boot, tmp_path):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    old = tmp_path / "old_cull.tres"
    old.write_text(_as_an_old_cull_left_it(_text()), encoding="utf-8")
    rig, _proc = rig_boot(prefix="sw_old_cull_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0", "RIG_QUEUE_POLL_MS": "60",
                                     "RIG_MOUNT_FIELD": "1"},
                          sentinel_timeout_s=240.0)
    r = rig.run_turn(1, "load_game_path", path=str(old), timeout_s=120)
    assert r.get("loaded"), r
    terms = {(t["biome"], t["register"]): t for t in
             rig.run_turn(2, "terminal_state", timeout_s=60)["terminals"] if t["bound"]}
    assert len(terms) == 6, terms
    for (_biome, register), term in terms.items():
        assert term["pos"][0] == register, terms
    assert terms[("StarterForest", 0)]["strikes"], terms
    field = rig.run_turn(3, "bubble_state", settle_frames=5, timeout_s=60)
    nodes = field["bubbles"]
    assert nodes and {n["biome"] for n in nodes} == {"TheDemos"}, nodes
    registers = sorted(n["register_id"] for n in nodes)
    assert registers == list(range(len(nodes))), nodes
    revealed = {tuple(p) for p in field["revealed_plots"]}
    assert (0, 1) in revealed and {(1, 0), (2, 0)} <= revealed, sorted(revealed)
    again = tmp_path / "resaved.tres"
    assert rig.run_turn(4, "save_game_path", path=str(again), timeout_s=60).get("saved")
    saved = again.read_text(encoding="utf-8")
    assert "Vector2i(0, 1)" in re.search(r"^selected_plot_positions = .*$", saved, re.M).group(0)
    root_state = saved.split('\n"TheDemos": {\n', 1)[1]
    gate = re.search(r'"bell_gates": (\[.*?\]),\n"', root_state, re.S).group(1)
    assert re.findall(r'"x": (\d+)', gate) == ["1", "2"], gate
    plots = saved.split("\nplots = Array[Dictionary]([{\n", 1)[1].split("\n}])\n", 1)[0].split("\n}, {\n")
    links = {}
    for block in plots:
        at = re.search(r'"position": Vector2i\((\d+), (\d+)\)', block).groups()
        found = re.search(r'"entangled_with": (?:Array\[Vector2i\]\()?\[([^\]]*)\]', block).group(1)
        if at[1] == "0" and found:
            links[int(at[0])] = found
    assert links == {1: "Vector2i(2, 0)", 2: "Vector2i(1, 0)"}, links
