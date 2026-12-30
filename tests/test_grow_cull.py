"""Grow and Cull on the Captain (stage 2, step 2d).

tests/grow_cull_probe.gd boots the real game (demos_normal), charts the opening and reports the
facts this file pins:

- Grow (Captain R) in the root, in an authored inside and in a generated inside at depth 2 costs
  the Add Icon cost of that pair, taken from the wallet;
- Cull of a charted generated node at depth 1 with a charted depth-2 child closes both through
  the one liquidation: both biomes leave the grid and the batcher, the credit is the sum of what
  each inside pays, the Trim price is paid once, and both held probes let go;
- the refusals are data, each with its message: the root, a node on the path, every kept
  register, the last icon, and no target.

The hat table, the retired ids and the one-function rules are source checks below.
A missing Godot is a failure here, not a skip.
"""
import json
import os
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source

PROBE = "tests/grow_cull_probe.gd"
TAGS = ("GROW", "REFUSE", "CULL", "ROWS", "STORES_BEFORE", "STORES_CULL", "STORES", "FILL", "GAP")


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("grow_cull_probe")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=600, env=env)
    out = result.stdout + result.stderr
    lines = {}
    for line in out.splitlines():
        tag, _, payload = line.partition(" ")
        if tag in TAGS:
            lines[tag] = json.loads(payload)
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    missing = [t for t in TAGS if t not in lines]
    assert not missing, (missing, out[-3000:])
    return lines


# ── Grow ────────────────────────────────────────────────────────────────────

def test_grow_costs_the_add_icon_price_in_the_root_an_authored_inside_and_a_generated_inside_at_depth_2(probe):
    g = probe["GROW"]
    assert all(g["charted"]), g
    assert g["g1_depth"] == 1 and g["g2_depth"] == 2, g
    assert [r["where"] for r in g["rows"]] == ["root", "authored", "generated_depth_2"], g
    assert [r["depth"] for r in g["rows"]] == [0, 0, 2], g
    for row in g["rows"]:
        assert row["success"], row
        assert row["want"] and row["paid"] == row["want"], row
        assert row["qubits_after"] == row["qubits_before"] + 1, row


def test_grow_never_writes_over_a_seated_word_and_refuses_at_the_cap(probe):
    # The cursor sits on a register no probe is on: every word already seated, the ones an
    # authored place hangs from among them, stays where it was. A full ring refuses, free.
    for row in probe["FILL"]["rows"]:
        steps = row["steps"]
        grown, last = steps[:-1], steps[-1]
        assert grown, row
        for step in grown:
            assert step["success"], row
            assert step["after"][:-1] == step["before"], row
        assert not last["success"] and row["error"] == "qubit_cap_reached", row
        assert len(last["before"]) == row["cap"], row
        assert last["after"] == last["before"] and last["paid_nothing"], row


def test_the_gap_read_after_a_cull_is_the_gap_of_the_words_that_are_left(probe):
    # The ending reads this number: a Cull changes H, so the cached gap must not outlive it.
    rows = probe["GAP"]["rows"]
    assert len(rows) >= 2, rows
    for row in rows:
        assert row["read"] == pytest.approx(row["fresh"], abs=1e-6), rows
    assert len({round(row["fresh"], 4) for row in rows}) > 1, ("the Culls never moved the gap", rows)


# ── Cull packs the rows: the probes move with their places ─────────────────

def test_a_probe_in_a_place_charted_after_the_culled_ones_moves_up_with_its_row(probe):
    r = probe["ROWS"]
    assert r["attended"] and r["row_moved"] and r["row_after"] < r["row_before"], r
    assert r["probe_on_new_row"] and r["plot_holds_probe"] and r["plot_names_biome"], r
    assert r["bank_kept"] and r["nothing_left_behind"], r
    assert r["assignment_on_new_row"] and r["no_assignment_on_old_row"], r


def test_that_probe_and_its_bank_survive_a_save_and_load_on_its_biomes_row(probe):
    r = probe["ROWS"]
    assert r["save_ok"], r
    assert r["saved_probes"] == [{"y": r["row_after"], "strikes": 1}], r
    assert r["load_probe_bound"] and r["load_probe_on_biome_row"] and r["load_bank_kept"], r


ALL_STORES = ("plots_entangled", "records_on_both", "bell_gate_on_new_row", "gate_on_the_probe",
              "last_selected_on_new_row", "checked_on_new_row")


def test_an_entangled_pair_a_gate_and_the_selection_are_set_before_the_cull(probe):
    r = probe["STORES_BEFORE"]
    assert r["entangled"], r
    assert all(r[k] for k in ALL_STORES), r


def test_the_entangled_pair_the_gate_and_the_selection_follow_their_row_after_the_cull(probe):
    r = probe["STORES_CULL"]
    assert r["row_moved"], r
    assert all(r[k] for k in ALL_STORES), r


def test_the_views_keyed_by_position_are_told_the_selection_moved(probe):
    r = probe["STORES_CULL"]
    assert r["views_told_the_check_left_the_old_row"], r
    assert r["views_told_the_check_is_on_the_new_row"], r
    assert r["views_told_the_selection_moved"], r


def test_they_are_still_there_after_a_save_and_load(probe):
    r = probe["STORES"]
    assert r["row_after_load"] == r["row_after"], r
    assert all(r[k] for k in ALL_STORES), r


# ── Cull: the one liquidation ───────────────────────────────────────────────

def test_culling_a_charted_node_closes_it_and_the_charted_child_inside_it(probe):
    c = probe["CULL"]
    assert c["success"], c
    assert sorted(c["closed"]) == sorted([c["g1"], c["g2"]]), c
    assert c["in_grid_before"] == [True, True] and c["in_batcher_before"] == [True, True], c
    assert c["in_grid_after"] == [False, False], c
    assert c["in_batcher_after"] == [False, False], c
    assert c["node_removed"] and c["child_removed"], c
    assert c["stand"] == "StarterForest", c


def test_the_credit_is_the_sum_of_what_each_inside_pays_and_the_trim_price_is_paid_once(probe):
    c = probe["CULL"]
    assert c["total_credits"] > 0, c
    assert c["icon_totals"] == c["expect_icons"], c  # both insides' mass, summed
    assert c["cost"], c
    assert c["net"] == c["expect_net"], c  # the wallet moved by credit minus one Trim price
    for emoji, owed in c["cost"].items():
        assert c["net"].get(emoji, 0) == c["expect_net"][emoji], (emoji, c)


def test_the_held_probes_of_both_closed_insides_let_go(probe):
    c = probe["CULL"]
    assert c["held_before"] - c["held_after"] == 2, c


# ── Refusals as data ────────────────────────────────────────────────────────

def test_the_root_cannot_be_culled(probe):
    r = probe["REFUSE"]["root"]
    assert r == {"code": "cull_root", "message": "The root cannot be culled."}, r


def test_a_node_on_the_path_cannot_be_culled(probe):
    for key in ("on_path_g1", "on_path_g2"):
        r = probe["REFUSE"][key]
        assert r == {"code": "cull_on_path", "message": "You stand in it or under it. Go up first."}, r


def test_every_register_an_authored_place_hangs_from_is_kept(probe):
    kept = [row for row in probe["REFUSE"]["kept"] if row["error"] == "cull_kept"]
    assert len(kept) >= 3, probe["REFUSE"]["kept"]
    for row in kept:
        assert not row["ok"] and row["message"] == "A place hangs from this icon, so it stays.", row
    a = probe["REFUSE"]["kept_action"]
    assert a["success"] is False and a["error"] == "cull_kept", a
    assert a["wallet_same"] and a["biomes_same"], a


def test_a_kept_node_refuses_cull_by_every_path_that_reaches_one(probe):
    paths = probe["REFUSE"]["kept_paths"]
    assert len(paths) >= 3, paths
    for p in paths:
        assert p["tree"] == "cull_kept" and p["farm"] == "cull_kept", p
        assert p["action"] == [False, "cull_kept"] and p["macro"] == [False, "cull_kept"], p
        assert p["still_there"] and p["wallet_same"] and p["biomes_same"], p


def test_the_seed_state_refuses_a_name_with_no_row_and_names_it(probe):
    seed = probe["REFUSE"]["seed"]
    assert seed == {"ok": False, "error": "not_in_tree", "names": ["PastoralCommons", "Nowhere"], "charted_same": True}, seed


def test_nothing_reaches_a_cull_without_the_one_gate():
    """The tree is changed in one place only: the instrument's action, after Farm.can_cull. The
    keyboard and the rig verb reach it through MacroActions.dispatch."""
    import re
    callers = {}
    for path in list((ROOT / "Core").rglob("*.gd")) + list((ROOT / "UI").rglob("*.gd")):
        text = path.read_text(encoding="utf-8")
        for needle in ("close_inside(", "world_tree.remove("):
            for m in re.finditer(re.escape(needle), text):
                line = text[:m.start()].count("\n") + 1
                if not text.splitlines()[line - 1].lstrip().startswith(("#", "func ")):
                    callers.setdefault(needle, set()).add(str(path.relative_to(ROOT)).replace("\\", "/"))
    assert callers == {"close_inside(": {"Core/Instrumentation/QuantumInstrument.gd"},
                       "world_tree.remove(": {"Core/Instrumentation/QuantumInstrument.gd"}}, callers
    action = read_source("Core/Instrumentation/QuantumInstrument.gd")
    body = action[action.index("func action_cull("):]
    body = body[:body.index("\nfunc ", 10)]
    assert body.index("farm.can_cull(") < body.index("close_inside(") < body.index("world_tree.remove(")
    macro = read_source("Core/GameState/MacroActions.gd")
    assert "instrument.action_cull(" in macro


def test_the_last_icon_is_refused_and_nothing_is_spent(probe):
    last = probe["REFUSE"]["last"]
    assert last["charted"] and last["qubits"] == 1, last
    assert len(last["culls"]) >= 3 and all(c["success"] for c in last["culls"]), last
    assert last["error"] == "cull_last" and last["message"] == "Cannot remove last icon", last
    assert last["action_success"] is False and last["action_error"] == "cull_last", last
    assert last["action_message"] == "Cannot remove last icon", last
    assert last["wallet_same"] and last["still_charted"], last


def test_no_focused_plot_is_a_refusal_with_its_message(probe):
    r = probe["REFUSE"]["no_target"]
    assert r == {"error": "cull_no_target",
                 "message": "Cull needs a focused plot in this graph. G H J K L ; picks one."}, r


# ── The shape of the change: one function, the hat table ────────────────────

def test_the_old_cull_paths_are_gone_from_the_source():
    farm = read_source("Core/Farm.gd")
    for retired in ("func remove_biome", "func can_remove_biome", "func _cull_gate_for",
                    "func identity_biome_name", "func _biome_is_wet"):
        assert retired not in farm, retired
    inst = read_source("Core/Instrumentation/QuantumInstrument.gd")
    assert "func action_remove_icon" not in inst and "func action_remove_biome" not in inst
    assert "func action_cull(" in inst
    macro = read_source("Core/GameState/MacroActions.gd")
    assert "KIND_REMOVE_BIOME" not in macro and "KIND_REMOVE_ICON" not in macro and "KIND_CULL" in macro


def test_there_is_one_liquidation_function_and_cull_goes_through_it():
    farm = read_source("Core/Farm.gd")
    assert farm.count("func _liquidate_biome_resources(") == 1
    assert farm.count("_liquidate_biome_resources(") == 2  # its definition and its one caller
    cull = read_source("Core/Instrumentation/QuantumInstrument.gd").split("func action_cull(")[1].split("\nfunc ")[0]
    assert "farm.close_inside(" in cull and "_liquidate" not in cull


def test_the_captain_wears_cull_on_q_and_grow_on_r_and_the_icon_hat_incorporates_on_r():
    tool = read_source("Core/GameState/ToolConfig.gd")
    assert re.search(r'"action":\s*"cull"', tool) and re.search(r'"action":\s*"incorporate_icon"', tool)
    assert "remove_icon" not in tool and "remove_biome" not in tool
    campaign = json.loads(read_source("Core/Campaign/campaign.json"))
    keys = campaign["guide"]["keymap"]["verbs"]
    assert keys["grow"] == "R" and keys["cull"] == "Q" and "plant" not in keys, keys
    rows = campaign["verb_unlocks"]
    assert "cull" in rows and "incorporate_icon" in rows, sorted(rows)
    assert "remove_biome" not in rows and "remove_icon" not in rows, sorted(rows)
    assert campaign["hat_gates"]["gate_hat"]["inject_icon"] == "captain"
