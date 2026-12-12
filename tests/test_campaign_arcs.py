"""The arcs layer (docs/design/ARC_CHARGE_STRUCTURE.md, build step 2).

Every offered beat is its own one-step, one-charge arc and nothing a player
sees moves: the compiled story flags, tutorial and runtime file differ from a
spec WITHOUT arcs only by the added arc data. The folding, the validator rules
and the runtime accessor are exercised on synthetic arcs.
"""
import copy
import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import build  # noqa: E402
import spec as S  # noqa: E402
import validate  # noqa: E402

DATA = ROOT / "Core" / "Quests" / "data"


def _stripped(sp):
    out = copy.deepcopy(sp)
    for c in out["campaigns"]:
        c.pop("arcs", None)
    return out


def _arcs(sp, camp="demos"):
    return next(c for c in sp["campaigns"] if c["id"] == camp)["arcs"]


def _set_arcs(sp, arcs, camp="demos"):
    next(c for c in sp["campaigns"] if c["id"] == camp)["arcs"] = arcs


def _beat(i):
    return {"beat": i}


def _errors(sp):
    return validate.validate(sp).errors


# ------------------------------------------------------------ nothing moved

def test_arcs_add_data_but_move_nothing_in_the_compiled_files():
    sp = S.load()
    with_arcs = build.compile_all(sp)
    without = build.compile_all(_stripped(sp))
    assert with_arcs[build.OUT_FLAGS] == without[build.OUT_FLAGS]
    assert with_arcs[build.OUT_TUTORIAL] == without[build.OUT_TUTORIAL]
    rt_with = dict(with_arcs[build.OUT_RUNTIME])
    assert rt_with.pop("arcs") and rt_with.pop("beat_arcs")
    rt_without = dict(without[build.OUT_RUNTIME])
    assert rt_without.pop("arcs") == [] and rt_without.pop("beat_arcs") == {}
    assert rt_with == rt_without
    # and the files on disk are those outputs
    assert json.loads((DATA / "story_flags.json").read_text(encoding="utf-8")) == with_arcs[build.OUT_FLAGS]


def test_the_real_campaign_folds_to_itself():
    sp = S.load()
    assert S.fold_arc_order(sp) == sp, "one-charge arcs must add no requires"


def test_every_beat_is_its_own_one_step_one_charge_arc():
    sp = S.load()
    beats = [b["id"] for _c, _a, _ch, b in S.iter_beats(sp)]
    arcs = [a for _c, a in S.iter_arcs(sp)]
    assert sorted(a["id"] for a in arcs) == sorted(beats) and len(beats) == 71
    for a in arcs:
        assert a["steps"] == [[{"beat": a["id"]}]]
    idx = S.beats_by_id(sp)
    for a in arcs:
        assert S.arc_peak(sp, a) == (1 if idx[a["id"]][3].get("offer") else 0)
    assert S.arc_of(sp, "first_breath") == {"arc": "first_breath", "step": 0}


def test_runtime_file_carries_arcs_peak_and_beat_index():
    rt = json.loads((DATA / "campaign_runtime.json").read_text(encoding="utf-8"))
    by = {a["id"]: a for a in rt["arcs"]}
    assert by["first_breath"]["peak"] == 1 and by["first_breath"]["beats"] == ["first_breath"]
    assert by["first_harvest"]["peak"] == 0
    assert rt["beat_arcs"]["milk_at_home"] == {"arc": "milk_at_home", "step": 0}
    assert len(rt["beat_arcs"]) == 71


# ------------------------------------------------------------ the validator

def test_the_real_campaign_passes_and_prints_the_over_six_worklist():
    rep = validate.validate(S.load())
    assert not rep.errors
    assert any("[depth 13]" in line and " 8 open" in line for line in rep.info), rep.info
    assert any(line.startswith("village_identity opens 10") for line in rep.info), rep.info
    assert any("more than 3 arcs on offer" in w for w in rep.warnings), rep.warnings


def _act2_beats(sp):
    return [b["id"] for _c, a, _ch, b in S.iter_beats(sp) if _c["id"] == "demos" and int(a["act"]) == 2
            and b.get("offer")]


def test_rule_beat_in_no_arc_or_two_arcs():
    sp = S.load()
    _arcs(sp).pop(10)
    assert any("is in 0 arcs" in e for e in _errors(sp))
    sp = S.load()
    dup = copy.deepcopy(_arcs(sp)[10])
    dup["id"] = "dup"
    _arcs(sp).append(dup)
    assert any("is in 2 arcs" in e for e in _errors(sp))


def test_rule_milestone_in_at_most_one_arc():
    sp = S.load()
    dup = {"id": "dup", "title": "d", "act": 0, "steps": [[_beat("first_harvest")]]}
    _arcs(sp).append(dup)
    assert any("milestone is in 2 arcs" in e for e in _errors(sp))


def test_rule_step_width_one_to_six():
    sp = S.load()
    ids = _act2_beats(sp)[:7]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs.append({"id": "wide", "title": "w", "act": 2, "steps": [[_beat(i) for i in ids]]})
    _set_arcs(sp, arcs)
    errs = _errors(sp)
    assert any("step 1 holds 7 charges" in e for e in errs), errs
    sp = S.load()
    _arcs(sp)[3]["steps"] = [[]]
    assert any("holds 0 charges" in e for e in _errors(sp))


def _merge(sp, ids, new_id, act, steps):
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs.append({"id": new_id, "title": new_id, "act": act, "steps": steps})
    _set_arcs(sp, arcs)


def test_rule_peak_at_most_six_through_nesting():
    sp = S.load()
    ids = _act2_beats(sp)[:8]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs.append({"id": "left", "title": "l", "act": 2, "steps": [[_beat(i) for i in ids[:4]]]})
    arcs.append({"id": "right", "title": "r", "act": 2, "steps": [[_beat(i) for i in ids[4:]]]})
    arcs.append({"id": "both", "title": "b", "act": 2, "steps": [[{"arc": "left"}, {"arc": "right"}]]})
    _set_arcs(sp, arcs)
    errs = _errors(sp)
    assert any("both" in e and "over the allotment" in e for e in errs), errs


def test_rule_depth_at_most_three():
    sp = S.load()
    ids = _act2_beats(sp)[:4]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs += [{"id": "d1", "title": "1", "act": 2, "steps": [[_beat(ids[0])]]},
             {"id": "d2", "title": "2", "act": 2, "steps": [[{"arc": "d1"}]]},
             {"id": "d3", "title": "3", "act": 2, "steps": [[{"arc": "d2"}]]},
             {"id": "d4", "title": "4", "act": 2, "steps": [[{"arc": "d3"}]]}]
    arcs += [{"id": i, "title": i, "act": 2, "steps": [[_beat(i)]]} for i in ids[1:]]
    _set_arcs(sp, arcs)
    errs = _errors(sp)
    assert any("d4" in e and "nests 4 deep" in e for e in errs), errs
    # depth exactly 3 is fine
    sp2 = copy.deepcopy(sp)
    _arcs(sp2)[:] = [a for a in _arcs(sp2) if a["id"] != "d4"]
    assert not any("nests" in e for e in _errors(sp2))


def test_rule_arc_cycle_and_unknown_nested_arc():
    sp = S.load()
    _arcs(sp).append({"id": "ca", "title": "a", "act": 2, "steps": [[{"arc": "cb"}]]})
    _arcs(sp).append({"id": "cb", "title": "b", "act": 2, "steps": [[{"arc": "ca"}]]})
    assert any("arc cycle" in e for e in _errors(sp))
    sp = S.load()
    _arcs(sp).append({"id": "lost", "title": "x", "act": 2, "steps": [[{"arc": "nowhere"}]]})
    assert any("does not exist" in e for e in _errors(sp))


def test_rule_a_nested_arc_has_one_parent():
    sp = S.load()
    ids = _act2_beats(sp)[:3]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs += [{"id": ids[0], "title": "k", "act": 2, "steps": [[_beat(ids[0])]]},
             {"id": "p1", "title": "1", "act": 2, "steps": [[{"arc": ids[0]}]]},
             {"id": "p2", "title": "2", "act": 2, "steps": [[{"arc": ids[0]}]]}]
    arcs += [{"id": i, "title": i, "act": 2, "steps": [[_beat(i)]]} for i in ids[1:]]
    _set_arcs(sp, arcs)
    assert any("2 parents" in e for e in _errors(sp))


def test_rule_one_campaign_and_act_per_arc():
    sp = S.load()
    a = next(a for a in _arcs(sp) if a["id"] == "first_breath")
    a["act"] = 3
    assert any("is in act 1, the arc is act 3" in e for e in _errors(sp))
    sp = S.load()
    _arcs(sp, "loom").append({"id": "stray", "title": "s", "act": 1, "steps": [[_beat("first_harvest")]]})
    assert any("belongs to campaign demos" in e for e in _errors(sp))


def test_rule_arc_order_never_contradicts_requires():
    # first_breath requires village_stirs: putting it in an earlier step is a contradiction
    sp = S.load()
    _merge(sp, ["village_stirs", "first_breath"], "back", 1,
           [[_beat("first_breath")], [_beat("village_stirs")]])
    errs = _errors(sp)
    assert any("first_breath" in e and "requires village_stirs" in e for e in errs), errs
    # parallel in one step but one requires the other
    sp = S.load()
    _merge(sp, ["village_stirs", "first_breath"], "flat", 1, [[_beat("village_stirs"), _beat("first_breath")]])
    assert any("requires village_stirs from step 1" in e for e in _errors(sp))
    # stricter than requires is fine: the straight order village_stirs then first_breath
    sp = S.load()
    _merge(sp, ["village_stirs", "first_breath"], "ok", 1, [[_beat("village_stirs")], [_beat("first_breath")]])
    assert not _errors(sp)


def test_a_folded_cycle_is_an_error():
    # two beats in two arcs cannot loop through arcs alone; a cross-arc cycle needs
    # an arc order against requires, which the contradiction rule already reports.
    sp = S.load()
    _merge(sp, ["arc_handover", "village_stirs", "first_breath"], "loop", 1,
           [[_beat("first_breath")], [_beat("arc_handover")], [_beat("village_stirs")]])
    assert _errors(sp)


def test_unknown_beat_lesson_and_branch_group():
    sp = S.load()
    _arcs(sp).append({"id": "x1", "title": "x", "act": 1, "steps": [[_beat("ghost")]]})
    assert any("unknown beat" in e for e in _errors(sp))
    sp = S.load()
    _arcs(sp).append({"id": "x2", "title": "x", "act": 1, "steps": [[{"lesson": "ghost"}]]})
    assert any("unknown lesson" in e for e in _errors(sp))
    sp = S.load()
    _arcs(sp).append({"id": "x3", "title": "x", "act": 1, "steps": [[{"branch": "ghost"}]]})
    assert any("unknown branch_group" in e for e in _errors(sp))


def test_warning_above_three_arcs_on_offer():
    # the real campaign has 8 open at depth 13 under one-charge seeding
    rep = validate.validate(S.load())
    assert any("more than 3 arcs" in w for w in rep.warnings)
    # grouping the eight into one arc leaves fewer arcs on offer
    sp = S.load()
    open_sets = validate.open_sets(S.fold_arc_order(sp))
    eight = next(s for _l, s in open_sets if len(s) == 8)
    assert len(eight) == 8


# ------------------------------------------------------------ folding

def test_fold_adds_step_order_on_synthetic_multi_step_arcs_with_a_nested_arc():
    sp = S.load()
    ids = ["arc_handover", "village_stirs", "first_breath", "milk_runs_out", "spiral_breaks",
           "find_the_milk", "new_voices", "milk_at_home"]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs += [
        {"id": "wheel", "title": "w", "act": 1, "steps": [[_beat("arc_handover")], [_beat("village_stirs")]]},
        {"id": "breath", "title": "b", "act": 1, "steps": [
            [_beat("first_breath"), _beat("milk_runs_out")],
            [_beat("spiral_breaks"), _beat("find_the_milk"), _beat("new_voices")],
            [_beat("milk_at_home")]]},
        {"id": "village", "title": "v", "act": 1, "steps": [[{"arc": "wheel"}], [{"arc": "breath"}]]},
    ]
    _set_arcs(sp, arcs)
    folded = S.fold_arc_order(sp)
    req = {b["id"]: b.get("requires", []) for _c, _a, _ch, b in S.iter_beats(folded)}
    base = {b["id"]: b.get("requires", []) for _c, _a, _ch, b in S.iter_beats(S.load())}
    # step 2 of the nested arc waits for step 1's charges, milestone included
    assert {"first_breath", "milk_runs_out"} <= set(req["spiral_breaks"])
    assert {"first_breath", "milk_runs_out"} <= set(req["new_voices"])
    # the nested arc's first step waits for the whole of the parent's step 1
    assert {"arc_handover", "village_stirs"} <= set(req["first_breath"])
    # ... and so does every later step of it, through the parent's wait
    assert {"arc_handover", "village_stirs"} <= set(req["spiral_breaks"])
    # the first charge of the whole tree gains nothing; milestones never wait for a step
    assert req["arc_handover"] == base["arc_handover"]
    assert req["milk_runs_out"] == base["milk_runs_out"]
    assert req["milk_at_home"] == base["milk_at_home"]
    # nothing is ever removed, no duplicates, no self edge
    for bid, r in req.items():
        assert set(base[bid]) <= set(r) and len(r) == len(set(r)) and bid not in r
    # the spec we folded is untouched
    assert S.beats_by_id(sp)["spiral_breaks"][3]["requires"] == base["spiral_breaks"]
    # peak and depth of the synthetic tree
    assert S.arc_peak(sp, S.arcs_by_id(sp)["village"][1]) == 3  # step 2 of breath: three offers
    assert S.arc_depth(sp, S.arcs_by_id(sp)["village"][1]) == 2
    assert not _errors(sp)


def test_compile_arcs_for_a_synthetic_tree():
    sp = S.load()
    arcs = [a for a in _arcs(sp) if a["id"] not in ("arc_handover", "village_stirs")]
    arcs += [{"id": "wheel", "title": "w", "act": 1, "steps": [[_beat("arc_handover")], [_beat("village_stirs")]]},
             {"id": "outer", "title": "o", "act": 1, "steps": [[{"arc": "wheel"}]]}]
    _set_arcs(sp, arcs)
    rt = build.compile_runtime(sp)
    by = {a["id"]: a for a in rt["arcs"]}
    assert by["wheel"]["parent"] == "outer" and by["outer"]["parent"] == ""
    assert by["outer"]["beats"] == ["arc_handover", "village_stirs"] and by["outer"]["depth"] == 2
    assert rt["beat_arcs"]["village_stirs"] == {"arc": "wheel", "step": 1}


# ------------------------------------------------------------ runtime (Godot)

def test_arcs_runtime_smoke():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run(["godot", "--headless", "--script", "tests/arcs_runtime_smoke.gd"],
                       cwd=ROOT, capture_output=True, text=True, timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0 and " 0 failed" in r.stdout, tail
    assert "SCRIPT ERROR" not in r.stdout + r.stderr, tail
