"""The 3D field as a force graph of the reading (docs/design/FIELD_AS_PROJECTION.md section 5).

Four fields of each register's GlyphReading place and size its mark, one mark each:
body size <- p * r, centrality <- target, distance <- ties, agitation <- news. Lit registers
are the graph (attended, struck or not); unattended and empty plots sit on a shelf row at their own slot. The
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

import sys

import pytest
from conftest import ROOT
from test_projection_table import load_surfaces, reads, record_fields

sys.path.insert(0, str(ROOT / "🍄" / "🧪"))
from hat_keys import Hats  # noqa: E402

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
    assert marks["ball"]["field"] == "r" and marks["ball"]["also"] == ["p"], "size <- p * r, one derived quantity"
    assert "BODY_FLOOR" in marks["ball"]["note"], "the clamp is stated in the table"
    assert marks["shelf"]["field"] == "lit", "shelf <- lit (dark `?`)"
    assert "duplicate_of" not in marks["shelf"]
    assert marks["slot letter"]["duplicate_of"] == {"lit": "shelf"}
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
    second = [dict(m) for m in marks]
    second.insert(0, {"name": "early lit mark", "field": "lit"})
    assert _check_table(second), "a mark that reads lit ahead of the shelf is a second mark for one field"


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

def _stand_in_the_forest(rig):
    """A new game stands in the root; the test reads a booted Forest, so walk there by key."""
    import sys
    from pathlib import Path
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "\U0001F344" / "\U0001F9EA"))
    from honest_opening import HonestDrive
    HonestDrive(rig, log=lambda *_a, **_k: None).to_biome("StarterForest")


def drive(rig_boot, tmp_path, attend, listeners=None):
    rig, proc = rig_boot(
        scenario_id="new_game_easy",
        allow_resource_injection=False,
        listener_log_path=tmp_path / "rig.log",
        extra_env={"RIG_UNLOCK_ALL": "0", "RIG_MOUNT_FIELD": "1"},
    )
    if listeners is not None:
        listeners.append((type(rig), proc))
    _stand_in_the_forest(rig)
    turns = count(10_000)

    def turn(action, **kwargs):
        kwargs.setdefault("timeout_s", 60)
        result = rig.run_turn(next(turns), action, **kwargs)
        assert result["ok"], result
        return result

    def look(settle=3):
        r = turn("bubble_state", settle_frames=settle)
        return r["bubbles"], r["field"]

    boot = look(settle=6)
    hats = Hats(turn)
    for key in attend:
        turn("press_key", key=key)
        hats.verb("captain", "attend")
    return turn, look, boot


def dist(a, b):
    return math.dist(a["layout"]["pos"], b["layout"]["pos"])


def test_dark_plots_sit_on_the_shelf_and_the_lit_are_the_graph(rig_boot, tmp_path):
    turn, look, (bubbles0, field0) = drive(rig_boot, tmp_path, "")
    hats = Hats(turn)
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
        hats.verb("captain", "attend")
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
        floor = b["layout"]["body_floor"]
        assert b["layout"]["size"] == pytest.approx(max(inp["p"] * inp["r"], floor), abs=0.05)
        # the body is the same object as its cage: the dot is inside the cage's ball (radius R),
        # and the body never shrinks below the floor (a fraction of R)
        assert b["layout"]["dot_r"] <= radius + 1e-4, b["layout"]
        assert b["layout"]["size"] * radius >= floor * radius - 1e-4, b["layout"]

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


TIED_BITS = 0.1  # mutual information, in bits, from which a tie holds two marks a distance apart


def reads_alike(x, y):
    """Two registers read the same state when p, r and target agree to 0.02 and every tie agrees to
    five percent of itself with the same partners. Ties are small (a hundredth of a bit up to a
    few tenths), so an absolute 0.02 on a tie is no test at all: a tie of 0.012 against 0.016 moved
    one pair by 0.6 and still passed it."""
    if not all(abs(x[k] - y[k]) < 0.02 for k in ("p", "r", "target")):
        return False
    if set(x["ties"]) != set(y["ties"]):
        return False
    return all(abs(v - y["ties"][k]) <= 0.05 * max(v, y["ties"][k]) for k, v in x["ties"].items())


MAX_BOOTS = 4  # boots to try before saying the run had nothing to compare


def compared_pairs(boot_x, boot_y):
    """The pairs two boots both read the same and both tie together (see TIED_BITS)."""
    (a, _fa), (b, _fb) = boot_x, boot_y
    for ra, rb in itertools.combinations(sorted(a), 2):
        close = all(reads_alike(a[r]["layout"]["inputs"], b[r]["layout"]["inputs"]) for r in (ra, rb))
        # only a pair the readings tie together is held to a distance; a pair with no tie, or a
        # hair of one, has nothing but the graph's soft modes between it and wherever its history
        # left it, so two boots a few steps apart place it differently and both are right
        tied = min(a[ra]["layout"]["inputs"]["ties"].get(str(rb), 0.0),
                   b[rb]["layout"]["inputs"]["ties"].get(str(ra), 0.0),
                   b[ra]["layout"]["inputs"]["ties"].get(str(rb), 0.0)) >= TIED_BITS
        if close and tied:
            yield ra, rb


def test_positions_agree_across_boots_at_the_same_seed_and_state(rig_boot, tmp_path):
    """Boots at the same seed rarely read the very same state (the simulation runs between them),
    so boots are added, one listener at a time, until a later boot shares a tied pair with an earlier
    one. If MAX_BOOTS boots share none the test is skipped and says so: it did not compare anything,
    and a pass would claim it had. Exact determinism of the maths is tests/test_field_force_graph.gd."""
    boots = []
    agree = 0
    for run in range(MAX_BOOTS):
        listeners = []
        try:
            _turn, look, _boot = drive(rig_boot, tmp_path, "ghjkl", listeners)
            bubbles, field = look(settle=300)
        except AssertionError as e:
            raise AssertionError(f"boot {run} of {MAX_BOOTS} failed: {e}") from e
        print(f"boot {run}: field cost {field['cost']}")
        boots.append(({b["register_id"]: b for b in bubbles}, field))
        # One listener at a time: a boot that is read and left running keeps ticking the whole
        # field beside the next boot, and on a loaded box the two starve each other
        for rig_cls, proc in listeners:
            rig_cls.terminate_listener(proc, timeout_s=5.0)
        for earlier in range(run):
            (a, fa), (b, fb) = boots[earlier], boots[run]
            assert set(a) == set(b), (earlier, run)
            # the shelf is a function of the plot index alone: identical
            for pa, pb in zip(fa["plots"], fb["plots"]):
                if pa["shelf"] and pb["shelf"]:
                    assert pa["world_pos"] == pytest.approx(pb["world_pos"], abs=1e-6), (earlier, run)
            # the graph is a function of the readings and the seed: boots that read the same state agree
            for ra, rb in compared_pairs(boots[earlier], boots[run]):
                agree += 1
                assert abs(dist(a[ra], a[rb]) - dist(b[ra], b[rb])) < 0.35, (
                    f"boot {earlier} vs boot {run}", ra, rb, dist(a[ra], a[rb]), dist(b[ra], b[rb]),
                    fa["cost"]["clock"], fb["cost"]["clock"],
                    a[ra]["layout"]["inputs"], b[ra]["layout"]["inputs"],
                    a[rb]["layout"]["inputs"], b[rb]["layout"]["inputs"])
        if agree:
            break
    print(f"boots: {len(boots)}, tied pairs compared: {agree}")
    if not agree:
        pytest.skip(f"{len(boots)} boots shared no tied pair that read alike: nothing was compared")


# --------------------------------------------------------------------- the clock

STEP_S = 0.02 / 3.0


def snapshot(look, settle):
    bubbles, field = look(settle=settle)
    return {b["register_id"]: tuple(b["layout"]["pos"]) for b in bubbles}, field["cost"]["clock"]


def test_the_layout_obeys_the_games_time_controls(rig_boot, tmp_path):
    turn, look, _boot = drive(rig_boot, tmp_path, "ghjkl")
    look(settle=200)
    turn("parity_reset", paused=True)

    # Paused time freezes the layout exactly: no drift, no agitation, no steps.
    snapshot(look, 20)
    pos_a, clock_a = snapshot(look, 5)
    pos_b, clock_b = snapshot(look, 90)
    assert pos_a == pos_b, "paused: positions are identical across frames"
    assert clock_a["steps"] == clock_b["steps"] and clock_a["sim_s"] == clock_b["sim_s"]

    # A time skip moves the layout's clock by the sim time the simulation advanced, whether it is
    # taken whole or in halves. The tolerance is one fixed step (the clock is whole steps).
    def skip(phrames):
        turn("time_skip", phrames=phrames, delta=0.1)  # wall dt of one phrame: 0.02 sim s
        return snapshot(look, 60)[1]

    c0 = snapshot(look, 5)[1]
    c1 = skip(50)
    whole = c1["sim_s"] - c0["sim_s"]
    c2 = skip(25)
    c3 = skip(25)
    halves = c3["sim_s"] - c1["sim_s"]
    assert whole == pytest.approx(50 * 0.02, abs=STEP_S), (whole, c0, c1)
    assert halves == pytest.approx(whole, abs=STEP_S), (whole, halves)
    assert c3["pending_s"] < STEP_S + 1e-9 and c3["pending_s"] >= 0.0, "nothing is left unspent"


# ------------------------------------------------------- one attention state

def test_a_struck_plot_stays_a_node_and_a_gathered_plot_leaves_for_its_shelf_slot(rig_boot, tmp_path):
    turn, look, _boot = drive(rig_boot, tmp_path, "ghjkl")
    hats = Hats(turn)
    bubbles, field = look(settle=200)
    assert all(b["lit"] and b["attended"] for b in bubbles)
    key0 = field["plots"][0]["key"]
    assert bubbles[0]["bank_badge"]["nodes"] == 0, ("nothing is banked before the strike", bubbles[0]["bank_badge"])

    # (a) strike the first plot: the Ace's Strike on the focused plot collapses and banks, and the plot stays
    # attended. Nothing goes dark: it is still a node of the graph, its cage is still drawn, its
    # bank badge shows, and the others have not moved in membership.
    turn("press_key", key="g")
    hats.verb("ace", "measure")
    # The initial G in drive() only focused the plot. Move the dial away to see its cage.
    assert turn("instrument_state")["checked_plots"] == []
    turn("press_key", key="h")
    bubbles, field = look(settle=30)
    struck = bubbles[0]
    assert struck["attended"] and struck["lit"], struck["layout"]
    assert not struck["layout"]["shelf"] and struck["layout"]["inputs"] != {}, "still a node of the graph"
    assert not field["plots"][0]["shelf"] and field["plots"][0]["key"] == key0
    assert struck["bank_badge"]["nodes"] > 0, struck["bank_badge"]
    assert struck["cage"]["rings"] == 3, ("its cage is still drawn", struck["cage"], struck["layout"], [p["dial"] for p in field["plots"]])
    assert all(b["lit"] and not b["layout"]["shelf"] for b in bubbles), "membership is unchanged: everyone is in the graph"
    com = [sum(b["layout"]["pos"][i] for b in bubbles) / len(bubbles) for i in range(3)]
    assert math.hypot(*com) < 5e-3, "the graph stays pinned on all of its nodes"

    # (b) gather the first plot: the Captain's Gather pays the bank and releases the plot. It is unattended now, so
    # it leaves the graph for its own shelf slot with no inputs and no cage ("dark is not
    # zero"), and the graph re-pins on the nodes that remain.
    turn("press_key", key="g")
    hats.verb("captain", "pop")
    bubbles, field = look(settle=30)
    gathered = bubbles[0]
    assert not gathered["attended"] and not gathered["lit"], gathered["layout"]
    assert gathered["layout"]["shelf"] and gathered["layout"]["inputs"] == {}
    assert gathered["cage"]["rings"] == 0 and gathered["cage"]["bars"] == [], "dark is not zero: no cage"
    assert gathered["bank_badge"]["nodes"] == 0, "the bank was paid out"
    assert field["plots"][0]["shelf"] and field["plots"][0]["key"] == key0, "its slot key is unchanged"
    slot_xy = field["plots"][0]["world_pos"]
    assert slot_xy[1] == pytest.approx(-2.3, abs=1e-4), "on the shelf row"
    assert all(b["lit"] and not b["layout"]["shelf"] for b in bubbles[1:]), "the others stay in the graph"
    com = [sum(b["layout"]["pos"][i] for b in bubbles[1:]) / len(bubbles[1:]) for i in range(3)]
    assert math.hypot(*com) < 5e-3, "the graph re-pins on the nodes that remain"

    # attend it again: the Captain's Attend on the released plot binds a probe and it returns to the graph
    hats.verb("captain", "attend")
    bubbles, field = look(settle=200)
    assert bubbles[0]["attended"] and bubbles[0]["lit"] and not bubbles[0]["layout"]["shelf"]
    assert field["plots"][0]["key"] == key0 and not field["plots"][0]["shelf"]
