"""The world as one saved tree: WorldTree (Core/Instrumentation/WorldTree.gd), save version 12.

tests/world_tree_probe.gd boots the real game (demos_normal) and reports, one tagged JSON line
each; this file reads them. A missing Godot is a failure here, not a skip: the tree's save and
load are only proved by the engine.

- FRESH: the tree of a fresh boot is the campaign's authored rows, nothing generated, you stand in
  the root.
- FLOW: the control flow the retired atlas test pinned, through the real instrument: a failed
  injection mints no node, a successful one carries its fields, the incorporation gate refuses an
  injected-only icon, Chart charges the depth-scaled cost, Up is free.
- DEPTH / REFUSALS: a generated inside at depth 1 under the root and one at depth 2 under it; the
  depth cap, the incorporation gate and the uncharted parent are refusals as data.
- LOAD_*: save to a file, unload, load from the file: an authored place and every generated one pass
  the same assertion (built, charted, same physics signature, same rho to 1e-12).
- TREE_SAME: the tree after the load is the tree before the save, byte for byte.
- V11_LOAD: a version 11 save (no tree; the seeds on the biome states) loads the same generated
  worlds back under the same ids; an orphan no parent reproduces is dropped.
- POSITION: a probe saved in Village is restored on Village's row after StarterForest is un-charted in the saved tree
  swaps it with the Village's: plots restore by biome, not by row index.
- REINDEX: removing a lower register moves the registers above it and keeps every node id.
"""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT

PROBE = "tests/world_tree_probe.gd"
TAGS = ("CHILD_ID", "FRESH", "FLOW", "DEPTH", "REFUSALS", "SAVED", "LOAD_STATE", "TREE_SAME",
        "V11_LOAD", "REINDEX", "REINDEX_ALIAS", "PRICE_ROUTE", "POSITION", "CAP_AND_CLOSE")


def _godot_env(tmp):
    env = dict(os.environ)
    env["APPDATA"] = str(tmp)
    env["XDG_DATA_HOME"] = str(tmp)
    env["SW_PROBE_USER_DIR_PREFIX"] = str(tmp)
    return env


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("world_tree")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
        timeout=600, env=_godot_env(tmp))
    out = result.stdout + result.stderr
    lines = {}
    for line in out.splitlines():
        tag, _, payload = line.partition(" ")
        if tag in TAGS or tag.startswith("LOAD_") or tag.startswith("V11_FX_"):
            lines[tag] = json.loads(payload)
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    missing = [t for t in TAGS if t not in lines]
    assert not missing, (missing, out[-3000:])
    return lines


def test_child_id_is_the_real_class_and_stable(probe):
    c = probe["CHILD_ID"]
    assert c == {"stable": True, "prefixed": True, "differs": True}, c


def test_fresh_boot_tree_is_the_authored_rows(probe):
    f = probe["FRESH"]
    assert f["schema"] == "world_tree/v1", f
    assert f["authored"] == f["rows"] and len(f["rows"]) == 11, f
    assert f["generated"] == 0, f
    assert f["root"] == "TheDemos" and f["root_charted"] and f["path"] == ["TheDemos"], f
    # The tree owns the charted set: a fresh boot charts the root alone; the player charts
    # the Forest and the Village (free).
    assert f["charted"] == ["TheDemos"], f


def test_a_failed_injection_mints_no_node_and_the_full_flow_holds(probe):
    f = probe["FLOW"]
    assert f["fail_success"] is False and f["fail_error"] == "no_quantum_computer", f
    assert f["fail_minted"] == 0, f
    assert f["ok_success"] and f["ok_has_child"] and f["ok_has_cost"], f
    assert (f["ok_north"], f["ok_south"]) == ("☀", "⚡"), f
    assert f["register"] >= 0, f
    assert f["gated_success"] is False and f["gated_error"] == "not_incorporated", f
    assert f["incorporated"] and f["ledgered"], f
    assert f["enter_success"] and f["enter_cost_nonempty"] and f["charged"], f
    assert f["entered_active"], f
    assert f["node_depth"] == 1 and f["node_name_is_fx"], f
    assert f["ascend_success"] and f["ascend_active"] and f["ascend_free"], f
    # Up is a free step: it closes nothing (closing an inside is a later verb).
    assert f["child_charted_after_up"], f


def test_depth_one_and_depth_two_are_charted_under_their_parents(probe):
    d = probe["DEPTH"]
    assert d["enter1"] and d["enter2"], d
    assert (d["depth1"], d["depth2"]) == (1, 2), d
    assert d["parent1_is_root"] and d["parent2_is_1"], d
    assert d["path"] == 3 and d["path_ends_at_2"] and d["both_charted"], d


def test_can_chart_refuses_as_data(probe):
    r = probe["REFUSALS"]
    assert r["unknown"] == "unknown_world", r
    assert r["at_cap_depth"] == 3 and r["at_cap_ok"] is True, r
    assert r["past_cap_depth"] == 4 and r["past_cap"] == "depth_cap", r
    assert r["not_incorporated"] == "not_incorporated", r
    assert r["parent_uncharted"] == "parent_uncharted", r
    assert r["authored_ok"] is True, r
    assert r["messages_named"], r


def test_the_save_holds_the_tree(probe):
    s = probe["SAVED"]
    assert s["ok"] and s["loaded"] and s["version"] == 12 and s["world_tree_saved"], s


def test_authored_and_generated_pass_the_same_load_assertion(probe):
    assert probe["LOAD_STATE"] == {"dropped": True, "tree_dropped": True}, probe["LOAD_STATE"]
    reports = [v for k, v in probe.items() if k.startswith("LOAD_") and k != "LOAD_STATE"]
    kinds = sorted(r["kind"] for r in reports)
    assert kinds == ["authored", "authored", "generated", "generated"], reports
    for r in reports:
        assert r["built"] and r["in_tree"] and r["charted"], r
        assert r["same_signature"] and r["in_batcher"], r
        assert r["rho_diff"] < 1e-12, r


def test_the_tree_after_the_load_is_the_tree_before_the_save(probe):
    t = probe["TREE_SAME"]
    assert t["same"] and t["standing_in"], t


def test_a_version_11_save_is_recovered_into_the_tree(probe):
    v = probe["V11_LOAD"]
    assert v["dropped"], v
    assert v["ids_same"] and v["registers_same"] and v["parents_same"] and v["seed_kept"], v
    assert v["depths"] == [1, 2] and v["standing_in"], v
    assert v["generated_nodes"] == 2, v  # the two recovered worlds and nothing else
    # a world no parent reproduces is not built, is not in the tree, and its state is dropped
    assert not v["orphan_in_tree"] and not v["orphan_built"] and v["orphan_state_dropped"], v
    reports = [r for k, r in probe.items() if k.startswith("V11_FX_")]
    assert len(reports) == 2, reports
    for r in reports:
        assert r["built"] and r["in_tree"] and r["charted"] and r["same_signature"], r
        assert r["rho_diff"] < 1e-12, r


def test_removing_a_lower_register_keeps_every_node_id(probe):
    r = probe["REINDEX"]
    assert r["ids_kept"] and r["found_by_register"], r
    assert r["registers_before"][:2] == [5, 6] and r["registers_after"][:2] == [4, 5], r
    assert r["registers_after"][2] == r["registers_before"][2], r  # below the removed one: untouched
    assert r["same_hash_would_differ"], r  # the id is minted once, never recomputed to find a node


def test_a_pair_put_back_on_a_register_a_node_left_is_a_new_node(probe):
    r = probe["REINDEX_ALIAS"]
    assert r["distinct"], r  # one inside never answers for two registers
    assert r["hi_a_register"] == 4 and r["again_register"] == 5, r
    assert r["again_keeps_pair"] and r["again_is_same_node_twice"], r
    assert r["node_at_4"], r


def test_price_kept_cull_route_and_ring(probe):
    p = probe["PRICE_ROUTE"]
    assert p["woodlot_price"] == {"\U0001f4dc": 5} and p["demos_free"], p
    assert p["generated_price_is_formula"], p
    assert p["cull_root"] and p["cull_on_path"] and p["cull_kept"] and p["cull_free_generated"], p
    assert p["cull_unknown"], p
    assert p["route_self"] == [], p
    # The root seats 👥/🌾, 🦅/🐇 (the Forest) and 💰/⚙ (the Village) at boot, so every route
    # reads a real register: the Village is register 2, the Forest register 1.
    assert p["route_down"] == [{"ring": "here", "index": 2, "verb": "chart"}], p
    assert p["route_sibling"] == [{"ring": "parent", "index": 1, "verb": "step"}], p
    assert p["route_up_and_over"] == [{"verb": "ascend"}, {"verb": "ascend"},
                                      {"ring": "here", "index": 1, "verb": "chart"}], p
    assert p["charted_names"][0] == "TheDemos" and "StarterForest" in p["charted_names"], p
    assert p["ring_root_registers"] == 4 and p["has_inside_injected"] and not p["is_kept_register0"], p
    assert p["seat_target_root"] == 0, p  # 1 and 2 are kept, 3 holds a charted inside, 0 is free


def test_a_saved_probe_follows_its_biome_when_the_rows_move(probe):
    p = probe["POSITION"]
    assert p["attended"] and p["row_moved"], p
    assert p["followed_biome"] == "Village" and p["followed_register"] == p["register_before"], p
    assert p["assignment_follows"], p
    # The old row now belongs to another place: nothing of the Village's probe is left on it. A
    # probe there is the one the chart holds for that place.
    assert p["left_behind_biome"] != "Village", p
    assert not p["left_behind_active"] or p["left_behind_held"], p


def test_a_seventh_inside_refuses_and_names_cull_and_close_keeps_the_node(probe):
    c = probe["CAP_AND_CLOSE"]
    # The cap is data (world_tree.generated.max_charted = 6); the refusal says what to do.
    assert c["cap_is_six"] and c["minted_to_cap"], c
    assert c["refused"] == "too_many_charted" and c["refusal_names_cull"], c
    assert c["already_charted_ok"] and c["room_again"], c
    # Close un-charts and unbuilds an inside and keeps its node.
    assert c["had_close_target"] and c["had_built"], c
    assert c["close_success"] and c["close_names_it"], c
    assert c["close_unbuilt"] and c["close_uncharted"] and c["close_kept_node"], c
    assert c["close_unknown"] == "unknown_world", c
