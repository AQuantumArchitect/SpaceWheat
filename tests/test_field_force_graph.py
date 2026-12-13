"""The 3D field as a force graph of the reading (docs/design/FIELD_AS_PROJECTION.md section 5).

Four fields of each register's GlyphReading place and size its mark, one mark each:
body size <- p * r, centrality <- target, distance <- ties, agitation <- news. Lit registers
are the graph; dark, unattended and empty plots sit on a shelf row at their own slot. The
maths is pure (Core/Visualization/FieldForceLayout.gd) and is tested on synthetic readings in
tests/test_field_force_graph.gd; the drives here read what the mounted field DRAWS through
`bubble_state` (positions, sizes, shelf membership and the inputs that produced them).
"""
import itertools
import json
import math
import re
import shutil
import subprocess
from itertools import count
from pathlib import Path

import pytest
from test_projection_table import load_surfaces, reads, record_fields

ROOT = Path(__file__).resolve().parent.parent
FIELD = ROOT / "Core/Visualization/QuantumField3D.gd"
LAYOUT = ROOT / "Core/Visualization/FieldForceLayout.gd"


def body(name, path=FIELD):
    parts = path.read_text(encoding="utf-8").split("func %s(" % name)
    assert len(parts) > 1, name
    return parts[1].split("\nfunc ")[0]


# ---------------------------------------------------------------- source pins

def test_the_fixed_shell_is_gone():
    src = FIELD.read_text(encoding="utf-8")
    for gone in ("_layout_pos", "SHELL", "DRIFT_MAX", "DRIFT_SMOOTH", "REPEL_MARGIN",
                 "_apply_force_dynamics", "_recompute_attraction", "_attract_pairs", '"anchor"'):
        assert gone not in src, f"{gone} belonged to the fixed shell"


def test_one_rule_for_every_register_no_branch_on_who_it_is_and_no_unseeded_random():
    layout = LAYOUT.read_text(encoding="utf-8")
    force = body("_apply_force_layout")
    for src in (layout, force, body("_sample_inputs"), body("_read_bubble")):
        assert not re.search(r"randf|randi|randomize|RandomNumberGenerator", src), "no unseeded RNG"
        assert not re.search(r'==\s*"(Starter|Village|Demos|TheDemos|Kitchen|Forest|Market)', src), \
            "no per-biome branch"
    assert "FFL.STEP_S" in force, "the graph steps on its own fixed clock"
    assert "Time.get_ticks" not in layout and "OS.get_ticks" not in layout
    # the frame's dt feeds the clock accumulator only, never a force
    assert "FFL.step(nodes, pos, R, seed_name)" in force


def test_ties_and_the_attractor_are_read_on_a_stride_not_per_frame():
    tick = body("_tick_field")
    assert "_sample_inputs" not in tick and "get_attractor_state" not in tick
    force = body("_apply_force_layout")
    assert "_sample_due" in force and "SAMPLE_STEPS" in force
    assert "get_attractor_state" in body("_sample_inputs")
    assert "refresh_cached_mi" in body("_sample_inputs")
    assert "get_attractor_state" not in body("_read_bubble")


# ------------------------------------------------------- the projection table

FIELD_MARKS = lambda: {m["name"]: m for m in load_surfaces()["field3d"]["marks"]}  # noqa: E731


def test_each_new_dependence_is_a_row_with_one_field():
    marks = FIELD_MARKS()
    assert marks["centrality"]["field"] == "target"
    assert marks["tie distance"]["field"] == "ties"
    assert marks["agitation"]["field"] == "news"
    assert marks["ball"]["field"] == "r" and "p" in marks["ball"]["also"], "size <- p * r"
    for fld in ("p", "r", "target", "ties", "news"):
        readers = [m["name"] for m in marks.values() if fld in reads(m)]
        assert len(readers) == 1, f"{fld} is read by {readers}"
    for name in ("centrality", "tie distance", "agitation"):
        assert "duplicate_of" not in marks[name]


def _check_table(marks):
    """The table's two rules, run on a list of marks: a mark names a real record field (or says
    what it reads), and no field is read by two marks."""
    fields = record_fields()
    problems = []
    seen = {}
    for m in marks:
        if m.get("field") == "" and not m.get("source", "").strip():
            problems.append(f"{m['name']}: no field and no source")
        for f in reads(m):
            if f not in fields:
                problems.append(f"{m['name']}: {f} is not a record field")
            elif f in seen and f not in m.get("duplicate_of", {}):
                problems.append(f"{m['name']} and {seen[f]} both read {f}")
            seen.setdefault(f, m["name"])
    return problems


def test_the_table_check_fails_on_a_mark_with_no_field_or_two_marks_for_one_field():
    marks = load_surfaces()["field3d"]["marks"]
    assert _check_table(marks) == []
    assert _check_table(marks + [{"name": "wobble", "field": ""}])
    assert _check_table(marks + [{"name": "second ties mark", "field": "ties"}])
    assert _check_table(marks + [{"name": "second news mark", "field": "p"}])


# ------------------------------------------------------------- pure layout

def test_the_layout_maths_headless():
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run([godot, "--headless", "--path", str(ROOT), "--script",
                        "res://tests/test_field_force_graph.gd"],
                       capture_output=True, text=True, timeout=180)
    assert r.returncode == 0, r.stdout + r.stderr
    assert "0 failed" in r.stdout


# ------------------------------------------------------------------- the drive

def drive(rig_boot, tmp_path, attend):
    rig, _ = rig_boot(
        scenario_id="new_game_easy",
        allow_resource_injection=False,
        listener_log_path=tmp_path / "rig.log",
        extra_env={"RIG_UNLOCK_ALL": "0", "RIG_MOUNT_FIELD": "1"},
    )
    turns = count(1)

    def turn(action, **kwargs):
        kwargs.setdefault("timeout_s", 60)
        result = rig.run_turn(next(turns), action, **kwargs)
        assert result["ok"], result
        return result

    def look(settle=3):
        r = turn("bubble_state", settle_frames=settle)
        return r["bubbles"], r["field"]

    boot = look(settle=6)
    for key in attend:
        turn("press_key", key=key)
        turn("press_key", key="f")
    return turn, look, boot


def dist(a, b):
    return math.dist(a["layout"]["pos"], b["layout"]["pos"])


def test_dark_plots_sit_on_the_shelf_and_the_lit_are_the_graph(rig_boot, tmp_path):
    turn, look, (bubbles0, field0) = drive(rig_boot, tmp_path, "")
    plots0 = field0["plots"]
    # NULL start: nothing attended, nothing focused: every plot is on the shelf, none wears a dial,
    # and no mark implies a measurement.
    assert len(plots0) >= 5
    assert all(p["shelf"] for p in plots0), json.dumps(plots0)
    assert all(p["dial"] == "" for p in plots0), "NULL start: no dial until G or a tap"
    for b in bubbles0:
        assert not b["lit"] and b["layout"]["shelf"] and b["layout"]["inputs"] == {}
        assert b["cage"]["dial"] == "" and b["cage"]["rings"] == 0 and b["cage"]["bars"] == []
        assert b["layout"]["size"] == pytest.approx(1.0), "the shelf ball is the constant fog ground"
    ys = {round(p["world_pos"][1], 4) for p in plots0}
    assert len(ys) == 1, "one row"
    xs = [p["world_pos"][0] for p in sorted(plots0, key=lambda p: p["slot"])]
    assert xs == sorted(xs) and len(set(xs)) == len(xs), "one slot per plot index, left to right"
    shelf0 = {p["slot"]: p["world_pos"] for p in plots0}

    # attend every plot: the lit leave the shelf and become the graph
    for key in "ghjkl":
        turn("press_key", key=key)
        turn("press_key", key="f")
    bubbles, field = look(settle=300)
    lit = [b for b in bubbles if b["lit"]]
    assert len(lit) >= 4
    assert all(not b["layout"]["shelf"] for b in lit)
    for p in field["plots"]:
        if p["occupied"]:
            continue
        assert p["shelf"] and p["world_pos"] == pytest.approx(shelf0[p["slot"]], abs=1e-4), \
            "an empty plot keeps its slot on the shelf"

    radius = lit[0]["layout"]["radius"]
    # centre of mass pinned on the pivot
    com = [sum(b["layout"]["pos"][i] for b in lit) / len(lit) for i in range(3)]
    assert math.hypot(*com) < 5e-3, com
    # no two balls overlap at rest
    for a, b in itertools.combinations(lit, 2):
        assert dist(a, b) >= (a["layout"]["size"] + b["layout"]["size"]) * radius, (a["layout"], b["layout"])
    # the lit nodes are not on the shelf row
    assert all(abs(b["layout"]["pos"][1] - shelf0[0][1]) > 0.5 for b in lit)

    # every input the layout used is reported with the position
    for b in lit:
        inp = b["layout"]["inputs"]
        assert set(inp) >= {"p", "r", "target", "news", "ties"}, inp
        assert 0.5 <= inp["p"] <= 1.0 and 0.0 <= inp["r"] <= 1.0 and 0.0 <= inp["news"] <= 1.0
        assert b["layout"]["size"] == pytest.approx(inp["p"] * inp["r"], abs=0.05)

    # a tied pair sits closer than an untied pair in the same biome
    ties = {}
    for a, b in itertools.combinations(lit, 2):
        ties[(a["register_id"], b["register_id"])] = float(
            a["layout"]["inputs"]["ties"].get(str(b["register_id"]), 0.0))
    by_id = {b["register_id"]: b for b in lit}
    strong = max(ties, key=ties.get)
    weak = min(ties, key=ties.get)
    assert ties[strong] > ties[weak] + 0.1, ties
    assert dist(by_id[strong[0]], by_id[strong[1]]) < dist(by_id[weak[0]], by_id[weak[1]]), (ties, [
        (k, round(dist(by_id[k[0]], by_id[k[1]]), 3)) for k in ties])

    # clicks still land on the moved bubbles and the shelf plots: the rig taps the live screen position
    for b in lit[:2]:
        sx, sy = b["screen_pos"]
        assert 0 < sx < field["viewport"][0] and 0 < sy < field["viewport"][1], b["screen_pos"]
    for p in field["plots"]:
        sx, sy = p["screen_pos"]
        assert 0 < sx < field["viewport"][0] and 0 < sy < field["viewport"][1], p
    turn("press_key", key="g")
    focus_turn = turn("bubble_state", settle_frames=2)
    assert focus_turn["field"]["plots"][0]["dial"] == "focus"


def test_positions_agree_across_two_boots_at_the_same_seed_and_state(rig_boot, tmp_path):
    reads_ = []
    for run in range(2):
        _turn, look, _boot = drive(rig_boot, tmp_path, "ghjkl")
        bubbles, field = look(settle=300)
        reads_.append(({b["register_id"]: b for b in bubbles}, field))
    (a, fa), (b, fb) = reads_
    assert set(a) == set(b)
    # the shelf is a function of the plot index alone: identical
    for pa, pb in zip(fa["plots"], fb["plots"]):
        if pa["shelf"] and pb["shelf"]:
            assert pa["world_pos"] == pytest.approx(pb["world_pos"], abs=1e-6)
    # the graph is a function of the readings and the seed: two boots that read the same state
    # agree. The state itself evolves between boots, so compare the geometry: the pairwise
    # distances that follow from readings that agree.
    agree = 0
    for ra, rb in itertools.combinations(sorted(a), 2):
        ia, ib = a[ra]["layout"]["inputs"], b[ra]["layout"]["inputs"]
        close = all(abs(ia[k] - ib[k]) < 0.02 for k in ("p", "r", "target"))
        if not close:
            continue
        agree += 1
        assert abs(dist(a[ra], a[rb]) - dist(b[ra], b[rb])) < 0.35, (ra, rb)
    assert agree >= 1, "no register read alike across the two boots; nothing to compare"
