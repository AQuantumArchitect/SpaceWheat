"""The arcs layer (docs/design/ARC_CHARGE_STRUCTURE.md, stage 7).

The Demos is 14 nested arcs on the places of the world tree, its lessons charges
in them; the postgame beats are still one charge each. The nesting moves nothing
in the compiled flags or lessons. The folding, the validator rules and the
runtime accessor are exercised on synthetic arcs, built from a flat copy of the
real campaign (`_flat`).
"""
import copy
import json
import subprocess
import sys
from pathlib import Path

import pytest
from conftest import godot_or_fail

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import build  # noqa: E402
import spec as S  # noqa: E402
import validate  # noqa: E402

DATA = ROOT / "Core" / "Quests" / "data"


def _arcs(sp, camp="demos"):
    return next(c for c in sp["campaigns"] if c["id"] == camp)["arcs"]


ROOT_AT = ["👥/🌾"]
FOREST_AT = ROOT_AT + ["🦅/🐇"]
VILLAGE_AT = ROOT_AT + ["💰/⚙"]
WOODLOT_AT = VILLAGE_AT + ["👥/🍞"]


def _arc(aid, steps, at=ROOT_AT):
    return {"id": aid, "title": aid, "at": list(at), "steps": steps}


def _named(sp, aid, camp="demos"):
    return next(a for a in _arcs(sp, camp) if a["id"] == aid)


def _set_arcs(sp, arcs, camp="demos"):
    next(c for c in sp["campaigns"] if c["id"] == camp)["arcs"] = arcs


def _beat(i):
    return {"beat": i}


def _errors(sp):
    return validate.validate(sp).errors


def _flat(sp):
    """A copy of the spec whose demos arcs are one per beat and one per lesson,
    each on the place the regrouped spec itself gives it."""
    out = copy.deepcopy(sp)
    places = S.place_of_beats(sp)
    demos = next(c for c in sp["campaigns"] if c["id"] == "demos")
    beats = [b["id"] for act in demos["acts"] for ch in act["chapters"] for b in ch.get("beats", [])]
    arcs = [_arc(b, [[_beat(b)]], places[b]) for b in beats if b in places]
    by_id = S.arcs_by_id(sp)
    arcs += [_arc("lesson_" + teaches, [[{"lesson": teaches}]], by_id[v["arc"]][1]["at"])
             for teaches, v in S.lesson_arc_index(sp).items()]
    _set_arcs(out, arcs)
    return out


# ------------------------------------------------------------ nothing moved

def test_nesting_adds_data_but_moves_nothing_in_the_compiled_files():
    sp = S.load()
    with_arcs = build.compile_all(sp)
    flat = build.compile_all(_flat(sp))
    assert with_arcs[build.OUT_FLAGS] == flat[build.OUT_FLAGS]
    assert with_arcs[build.OUT_TUTORIAL] == flat[build.OUT_TUTORIAL]
    nested_rt, flat_rt = dict(with_arcs[build.OUT_RUNTIME]), dict(flat[build.OUT_RUNTIME])
    for key in ("arcs", "beat_arcs", "lesson_arcs"):
        assert nested_rt.pop(key) and flat_rt.pop(key), key
    assert nested_rt == flat_rt
    # and the files on disk are those outputs
    for path, obj in with_arcs.items():
        assert json.loads(path.read_text(encoding="utf-8")) == obj, path.name


def test_the_real_campaign_folds_to_itself():
    sp = S.load()
    assert S.fold_arc_order(sp) == sp, "one-charge arcs must add no requires"


# The Demos: {arc: (place, parent, steps)}; a step's charges apart by spaces,
# "L:" a lesson, "A:" a nested arc.
DEMOS_ARCS = {
    "demos": (ROOT_AT, "", ["A:season A:milk A:voice A:forest A:village A:ledger"]),
    "season": (ROOT_AT, "demos", ["L:core_loop", "L:reap_season", "first_harvest", "arc_handover"]),
    "milk": (ROOT_AT, "demos", ["milk_runs_out", "find_the_milk", "milk_at_home"]),
    "voice": (ROOT_AT, "demos", ["new_voices", "island_stops_asking edge_of_the_enclave"]),
    "forest": (FOREST_AT, "demos", ["L:wayfinding", "druid_opens", "L:superposition", "loom_opens",
                                    "L:entanglement", "A:breath A:druids_loop serfs_ledger"]),
    "breath": (FOREST_AT, "forest", ["first_breath", "spiral_breaks"]),
    "druids_loop": (FOREST_AT, "forest", ["forest_evolving", "forest_listener", "forest_communion",
                                          "loop_remembers"]),
    "village": (VILLAGE_AT, "demos", ["A:mill A:paths A:character A:timber A:spring two_tables"]),
    "mill": (VILLAGE_AT, "village", ["L:contracts", "village_stirs", "mill_wakes", "mill_master"]),
    "paths": (VILLAGE_AT, "village", ["five_doors village_path_commons village_path_industrial "
                                      "village_path_artisan village_path_watched village_path_cemetery"]),
    "character": (VILLAGE_AT, "village", ["island_lives", "village_identity", "eagle_overhead island_free"]),
    "timber": (WOODLOT_AT, "village", ["woodlot_door", "woodlot_contact", "lumber_flows", "woodlot_wakes",
                                       "timber_rhythm"]),
    "spring": (VILLAGE_AT + ["🔥/❄"], "village", ["spring_door", "spring_contact", "spring_connects",
                                                  "spring_wakes", "pond_depths", "pond_breathes"]),
    "ledger": (ROOT_AT + ["🦅/🩸"], "demos", ["ledger_opens", "empire_imposes"]),
}


def _charge(word):
    kind = {"L:": "lesson", "A:": "arc"}.get(word[:2])
    return {kind: word[2:]} if kind else _beat(word)


def test_the_demos_arcs_follow_the_tree():
    sp = S.load()
    built = {a["id"]: a for a in build.compile_arcs(sp)["arcs"] if a["campaign"] == "demos"}
    assert [a["id"] for a in _arcs(sp)] == list(DEMOS_ARCS)
    for aid, (at, parent, steps) in DEMOS_ARCS.items():
        assert built[aid]["at"] == at and built[aid]["parent"] == parent, aid
        assert built[aid]["steps"] == [[_charge(w) for w in s.split()] for s in steps], aid
    held = [ch for _c, a in S.iter_arcs(sp) if _c["id"] == "demos" for s in a["steps"] for ch in s]
    beats = [ch["beat"] for ch in held if "beat" in ch]
    lessons = [ch["lesson"] for ch in held if "lesson" in ch]
    assert sorted(beats) == sorted(b["id"] for c, _a, _ch, b in S.iter_beats(sp) if c["id"] == "demos")
    assert len(beats) == 44
    assert sorted(lessons) == sorted(s["tutorial_teaches"] for s in S.tutorial_steps(sp)) and len(lessons) == 6
    assert S.arc_of(sp, "first_breath") == {"arc": "breath", "step": 0}
    # the postgame arcs are still one charge each, under their beat's id
    post = [a for c, a in S.iter_arcs(sp) if c["id"] != "demos"]
    assert len(post) == 27
    for a in post:
        assert a["steps"] == [[_beat(a["id"])]], a["id"]


def test_runtime_file_carries_arcs_peak_and_beat_index():
    rt = json.loads((DATA / "campaign_runtime.json").read_text(encoding="utf-8"))
    by = {a["id"]: a for a in rt["arcs"]}
    sp = S.load()
    assert by["breath"]["peak"] == 1 and by["breath"]["beats"] == ["first_breath", "spiral_breaks"]
    season = S.arcs_by_id(sp)["season"][1]
    assert S.step_slots(sp, season["steps"][2]) == 0   # first_harvest: a milestone takes no slot
    assert rt["beat_arcs"]["milk_at_home"] == {"arc": "milk", "step": 2}
    assert len(rt["beat_arcs"]) == 71
    assert rt["lesson_arcs"]["contracts"] == {"arc": "mill", "step": 0}
    assert rt["lesson_arcs"]["wayfinding"] == {"arc": "forest", "step": 0}
    assert len(rt["lesson_arcs"]) == 6
    assert by["demos"]["depth"] == 3
    # each arc carries its place and its derived act, each beat its hat
    assert by["breath"]["at"] == FOREST_AT and by["breath"]["act"] == 1
    assert by["timber"]["at"] == WOODLOT_AT and by["timber"]["act"] == 2
    flags = {f["id"]: f for f in json.loads((DATA / "story_flags.json").read_text(encoding="utf-8"))}
    assert flags["first_breath"]["hat"] == flags["first_breath"]["arc_quest"]["hat"] == "icon"
    assert flags["first_harvest"]["hat"] == "captain" and flags["first_harvest"]["arc_quest"] is None
    steps = json.loads((DATA / "tutorial_arc.json").read_text(encoding="utf-8"))["steps"]
    assert {s["tutorial_teaches"]: s["hat"] for s in steps}["superposition"] == "druid"
    # a lesson's compiled place is the name of its arc's row
    assert {s["tutorial_teaches"]: s["biome"] for s in steps} == {
        "core_loop": "TheDemos", "reap_season": "TheDemos", "contracts": "Village",
        "wayfinding": "StarterForest", "superposition": "StarterForest", "entanglement": "StarterForest"}


# ------------------------------------------------------------ the validator

def test_the_real_campaign_passes_and_prints_the_over_six_worklist():
    rep = validate.validate(S.load())
    assert not rep.errors
    assert any("[depth 13]" in line and " 8 open" in line for line in rep.info), rep.info
    assert any(line.startswith("village_identity opens 10") for line in rep.info), rep.info
    # innermost arcs: counted by top arc the campaign would only ever offer one
    assert any("more than 3 arcs on offer" in w and "most: 5 at [depth 13]" in w for w in rep.warnings), rep.warnings


def _act2_beats(sp):
    return [b["id"] for _c, a, _ch, b in S.iter_beats(sp) if _c["id"] == "demos" and int(a["act"]) == 2
            and b.get("offer")]


def test_rule_beat_in_no_arc_or_two_arcs():
    sp = _flat(S.load())
    _arcs(sp).pop(10)
    assert any("is in 0 arcs" in e for e in _errors(sp))
    sp = _flat(S.load())
    dup = copy.deepcopy(_arcs(sp)[10])
    dup["id"] = "dup"
    _arcs(sp).append(dup)
    assert any("is in 2 arcs" in e for e in _errors(sp))


def test_rule_milestone_in_at_most_one_arc():
    sp = _flat(S.load())
    _arcs(sp).append(_arc("dup", [[_beat("first_harvest")]]))
    assert any("milestone is in 2 arcs" in e for e in _errors(sp))


def test_rule_step_width_one_to_six():
    sp = _flat(S.load())
    ids = _act2_beats(sp)[:7]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs.append(_arc("wide", [[_beat(i) for i in ids]]))
    _set_arcs(sp, arcs)
    errs = _errors(sp)
    assert any("step 1 holds 7 charges" in e for e in errs), errs
    sp = _flat(S.load())
    _arcs(sp)[3]["steps"] = [[]]
    assert any("holds 0 charges" in e for e in _errors(sp))


def _merge(sp, ids, new_id, at, steps):
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs.append(_arc(new_id, steps, at))
    _set_arcs(sp, arcs)


def test_rule_six_charges_open_on_one_place_at_most():
    sp = _flat(S.load())
    eight = dict(validate.open_sets(S.fold_arc_order(sp)))["depth 13"]
    assert eight == ["eagle_overhead", "five_doors", "island_stops_asking", "ledger_opens", "serfs_ledger",
                     "village_path_artisan", "village_path_commons", "village_path_industrial"]
    arcs = [a for a in _arcs(sp) if a["id"] not in eight]
    arcs += [_arc("left", [[_beat(i) for i in eight[:4]]], VILLAGE_AT),
             _arc("right", [[_beat(i) for i in eight[4:]]], VILLAGE_AT),
             _arc("both", [[{"arc": "left"}, {"arc": "right"}]], VILLAGE_AT)]
    _set_arcs(sp, arcs)
    errs = _errors(sp)
    assert any("8 charges open at once on 👥🌾›💰⚙ at [depth 13]" in e for e in errs), errs
    assert S.arc_peak(sp, _named(sp, "both")) == 0   # nested arcs take no slot
    assert not any("over the allotment" in e for e in errs), errs
    # one arc's own step of 7 offered beats is still too wide
    sp = _flat(S.load())
    seven = eight[:7]
    arcs = [a for a in _arcs(sp) if a["id"] not in seven]
    _set_arcs(sp, arcs + [_arc("wide", [[_beat(i) for i in seven]], VILLAGE_AT)])
    errs = _errors(sp)
    assert any("wide" in e and "step 1 holds 7 charges" in e for e in errs), errs
    assert S.arc_peak(sp, _named(sp, "wide")) == 7


def test_rule_every_lesson_in_exactly_one_arc():
    sp = _flat(S.load())
    _set_arcs(sp, [a for a in _arcs(sp) if a["id"] != "lesson_contracts"])
    assert any("lesson is in 0 arcs" in e for e in _errors(sp))
    with pytest.raises(S.SpecError, match="lesson contracts sits in no arc"):
        build.compile_all(sp)
    sp = _flat(S.load())
    _arcs(sp).append(_arc("again", [[{"lesson": "contracts"}]], VILLAGE_AT))
    assert any("contracts" in e and "lesson is in 2 arcs" in e for e in _errors(sp))


def test_rule_depth_at_most_three():
    sp = _flat(S.load())
    ids = _act2_beats(sp)[:4]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs += [_arc("d1", [[_beat(ids[0])]]),
             _arc("d2", [[{"arc": "d1"}]]),
             _arc("d3", [[{"arc": "d2"}]]),
             _arc("d4", [[{"arc": "d3"}]])]
    arcs += [_arc(i, [[_beat(i)]]) for i in ids[1:]]
    _set_arcs(sp, arcs)
    errs = _errors(sp)
    assert any("d4" in e and "nests 4 deep" in e for e in errs), errs
    # depth exactly 3 is fine
    sp2 = copy.deepcopy(sp)
    _arcs(sp2)[:] = [a for a in _arcs(sp2) if a["id"] != "d4"]
    assert not any("nests" in e for e in _errors(sp2))


def test_rule_arc_cycle_and_unknown_nested_arc():
    sp = _flat(S.load())
    _arcs(sp).append(_arc("ca", [[{"arc": "cb"}]]))
    _arcs(sp).append(_arc("cb", [[{"arc": "ca"}]]))
    assert any("arc cycle" in e for e in _errors(sp))
    sp = _flat(S.load())
    _arcs(sp).append(_arc("lost", [[{"arc": "nowhere"}]]))
    assert any("does not exist" in e for e in _errors(sp))


def test_rule_a_nested_arc_has_one_parent():
    sp = _flat(S.load())
    ids = _act2_beats(sp)[:3]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs += [_arc(ids[0], [[_beat(ids[0])]]),
             _arc("p1", [[{"arc": ids[0]}]]),
             _arc("p2", [[{"arc": ids[0]}]])]
    arcs += [_arc(i, [[_beat(i)]]) for i in ids[1:]]
    _set_arcs(sp, arcs)
    assert any("2 parents" in e for e in _errors(sp))


def test_rule_one_campaign_per_arc_and_act_is_derived():
    sp = _flat(S.load())
    _arcs(sp, "loom").append(_arc("stray", [[_beat("first_harvest")]], FOREST_AT))
    assert any("belongs to campaign demos" in e for e in _errors(sp))
    # ... and the same through nesting
    sp = _flat(S.load())
    _arcs(sp, "loom").append(_arc("over", [[{"arc": "new_voices"}]]))
    errs = _errors(sp)
    assert any("nested arc new_voices is not in the same campaign" in e for e in errs), errs
    sp = _flat(S.load())
    _named(sp, "first_breath")["act"] = 1
    assert any("first_breath" in e and "arc act is derived" in e for e in _errors(sp))
    by = {a["id"]: a for a in build.compile_arcs(_flat(S.load()))["arcs"]}
    assert by["first_breath"]["act"] == 1
    # campaign-local: a lanternfall arc carries its own campaign's act, not the global 7
    assert by["lantern_door"]["act"] == 1


def test_a_lesson_counts_as_act_zero():
    sp = _flat(S.load())
    inner = _arc("inner", [[{"lesson": "core_loop"}]])
    outer = _arc("outer", [[_beat("first_breath")], [{"arc": "inner"}]])
    _set_arcs(sp, _arcs(sp) + [inner, outer])
    assert S.arc_act(sp, outer) == 0 and S.arc_act(sp, _named(sp, "first_breath")) == 1


def test_rule_an_arc_sits_on_an_authored_place():
    missing = object()
    for bad in (["👥/🌾", "🐇/🦅"], ["🦅/🐇"], [], None, "👥/🌾", [1], ["👥/🌾", None], missing):
        sp = _flat(S.load())
        if bad is missing:
            del _named(sp, "first_breath")["at"]
        else:
            _named(sp, "first_breath")["at"] = bad
        errs = _errors(sp)
        assert any("first_breath" in e and "no authored place" in e for e in errs), (bad, errs)
        if not S.is_place_path(bad):   # the compiler names the arc too
            with pytest.raises(S.SpecError, match="first_breath"):
                build.compile_all(sp)


def test_rule_arcs_nest_as_places_nest():
    for parent_at, ok in ((FOREST_AT, False), (ROOT_AT, False), (VILLAGE_AT, True), (WOODLOT_AT, True)):
        sp = _flat(S.load())
        arcs = [a for a in _arcs(sp) if a["id"] != "woodlot_door"]
        arcs += [_arc("woodlot_door", [[_beat("woodlot_door")]], WOODLOT_AT),
                 _arc("over", [[{"arc": "woodlot_door"}]], parent_at)]
        _set_arcs(sp, arcs)
        nest = [e for e in _errors(sp) if "nest as places nest" in e]
        assert bool(nest) is not ok, (parent_at, nest)


def test_rule_a_door_beat_sits_on_its_door_and_its_parent_is_charted_first():
    sp = _flat(S.load())
    _named(sp, "woodlot_door")["at"] = list(VILLAGE_AT)
    errs = _errors(sp)
    assert any("woodlot_door" in e and "not on its door" in e for e in errs), errs
    # Gilded Rot hangs from Lanternfall: a door beat that does not wait for
    # either of Lanternfall's doors would open a child before its parent
    sp = _flat(S.load())
    next(b for *_, b in S.iter_beats(sp, resolved=False) if b["id"] == "the_crossing")["requires"] = ["island_free"]
    errs = _errors(sp)
    assert any("GildedRot" in e and "parent not charted before the_crossing" in e for e in errs), errs


def test_rule_arc_order_never_contradicts_requires():
    # first_breath requires village_stirs: putting it in an earlier step is a contradiction
    sp = _flat(S.load())
    _merge(sp, ["village_stirs", "first_breath"], "back", FOREST_AT,
           [[_beat("first_breath")], [_beat("village_stirs")]])
    errs = _errors(sp)
    assert any("first_breath" in e and "requires village_stirs" in e for e in errs), errs
    # parallel in one step but one requires the other
    sp = _flat(S.load())
    _merge(sp, ["village_stirs", "first_breath"], "flat", FOREST_AT, [[_beat("village_stirs"), _beat("first_breath")]])
    assert any("requires village_stirs from step 1" in e for e in _errors(sp))
    assert any("requires village_stirs" in e for e in _errors(sp))
    # beside a nested arc is not one moment: first_breath may wait on a beat inside it
    sp = _flat(S.load())
    arcs = [a for a in _arcs(sp) if a["id"] not in ("village_stirs", "first_breath")]
    _set_arcs(sp, arcs + [_arc("inner", [[_beat("village_stirs")]], FOREST_AT),
                          _arc("side", [[{"arc": "inner"}, _beat("first_breath")]], FOREST_AT)])
    assert not _errors(sp), _errors(sp)
    # ... but a nested arc in a LATER step is still a contradiction
    _named(sp, "side")["steps"] = [[_beat("first_breath")], [{"arc": "inner"}]]
    errs = _errors(sp)
    assert any("first_breath" in e and "requires village_stirs from step 2" in e for e in errs), errs
    # stricter than requires is fine: the straight order village_stirs then first_breath
    sp = _flat(S.load())
    _merge(sp, ["village_stirs", "first_breath"], "ok", FOREST_AT, [[_beat("village_stirs")], [_beat("first_breath")]])
    assert not _errors(sp)


def test_a_folded_cycle_is_an_error():
    # two beats in two arcs cannot loop through arcs alone; a cross-arc cycle needs
    # an arc order against requires, which the contradiction rule already reports.
    sp = _flat(S.load())
    _merge(sp, ["arc_handover", "village_stirs", "first_breath"], "loop", FOREST_AT,
           [[_beat("first_breath")], [_beat("arc_handover")], [_beat("village_stirs")]])
    assert _errors(sp)


def test_unknown_beat_lesson_and_branch_group():
    sp = _flat(S.load())
    _arcs(sp).append(_arc("x1", [[_beat("ghost")]]))
    assert any("unknown beat" in e for e in _errors(sp))
    sp = _flat(S.load())
    _arcs(sp).append(_arc("x2", [[{"lesson": "ghost"}]]))
    assert any("unknown lesson" in e for e in _errors(sp))
    sp = _flat(S.load())
    _arcs(sp).append(_arc("x3", [[{"branch": "ghost"}]]))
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
    sp = _flat(S.load())
    ids = ["arc_handover", "village_stirs", "first_breath", "milk_runs_out", "spiral_breaks",
           "find_the_milk", "new_voices", "milk_at_home"]
    arcs = [a for a in _arcs(sp) if a["id"] not in ids]
    arcs += [
        _arc("wheel", [[_beat("arc_handover")], [_beat("village_stirs")]]),
        _arc("breath", [
            [_beat("first_breath"), _beat("milk_runs_out")],
            [_beat("spiral_breaks"), _beat("find_the_milk"), _beat("new_voices")],
            [_beat("milk_at_home")]]),
        _arc("village", [[{"arc": "wheel"}], [{"arc": "breath"}]]),
    ]
    _set_arcs(sp, arcs)
    folded = S.fold_arc_order(sp)
    req = {b["id"]: b.get("requires", []) for _c, _a, _ch, b in S.iter_beats(folded)}
    base = {b["id"]: b.get("requires", []) for _c, _a, _ch, b in S.iter_beats(_flat(S.load()))}
    # step 2 of the nested arc waits for step 1's charges, milestone included
    assert {"first_breath", "milk_runs_out"} <= set(req["spiral_breaks"])
    assert {"first_breath", "milk_runs_out"} <= set(req["new_voices"])
    # the nested arc's first step waits for the whole of the parent's step 1
    assert "village_stirs" in req["first_breath"]
    assert "arc_handover" not in req["first_breath"]   # implied through village_stirs, not added
    # ... and a later step of it is not given what requires already implies
    assert not ({"arc_handover", "village_stirs"} & (set(req["spiral_breaks"]) - set(base["spiral_breaks"])))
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
    assert S.arc_peak(sp, S.arcs_by_id(sp)["breath"][1]) == 3  # step 2 of breath: three offers
    assert S.arc_peak(sp, S.arcs_by_id(sp)["village"][1]) == 0  # nested arcs take no slot
    assert S.arc_depth(sp, S.arcs_by_id(sp)["village"][1]) == 2
    assert not _errors(sp)


def test_compile_arcs_for_a_synthetic_tree():
    sp = _flat(S.load())
    arcs = [a for a in _arcs(sp) if a["id"] not in ("arc_handover", "village_stirs")]
    arcs += [_arc("wheel", [[_beat("arc_handover")], [_beat("village_stirs")]]),
             _arc("outer", [[{"arc": "wheel"}]])]
    _set_arcs(sp, arcs)
    rt = build.compile_runtime(sp)
    by = {a["id"]: a for a in rt["arcs"]}
    assert by["wheel"]["parent"] == "outer" and by["outer"]["parent"] == ""
    assert by["outer"]["beats"] == ["arc_handover", "village_stirs"] and by["outer"]["depth"] == 2
    assert rt["beat_arcs"]["village_stirs"] == {"arc": "wheel", "step": 1}


# ------------------------------------------------------------ runtime (Godot)

def test_rule_a_beat_is_asked_only_on_a_charted_path():
    """Each place on an arc's path is a boot place, or its door is the beat or comes before it."""
    sp = S.load()
    report = validate.Report()
    validate.check_arc_paths(sp, report)
    assert report.errors == []
    # first_breath comes before woodlot_door: asked on the Woodlot, its ground is not charted yet.
    sp = _flat(sp)
    _named(sp, "first_breath")["at"] = list(WOODLOT_AT)
    errs = [e for e in _errors(sp) if "not charted by then" in e]
    assert len(errs) == 1 and errs[0].startswith("first_breath:") and "Woodlot" in errs[0], errs
    # The door beat itself is on charted ground.
    sp = _flat(S.load())
    _named(sp, "woodlot_door")["at"] = list(WOODLOT_AT)
    assert not [e for e in _errors(sp) if "not charted by then" in e]


def test_rule_lessons_are_in_tutorial_step_order_and_share_none():
    def errs(sp):
        report = validate.Report()
        validate.check_lesson_order(sp, report)
        return report.errors

    assert errs(S.load()) == []
    lesson = lambda name: {"lesson": name}
    sp = S.load()
    _set_arcs(sp, [_arc("a", [[lesson("superposition")], [lesson("core_loop")]])])
    assert errs(sp) == ["a: lesson core_loop comes after superposition but its tutorial_step is not higher"]
    _set_arcs(sp, [_arc("a", [[lesson("core_loop"), lesson("superposition")]])])
    assert errs(sp) == ["a: step 1 holds two lessons: core_loop, superposition"]
    sp = S.load()
    steps = S.tutorial_chapter(sp)["steps"]
    # contracts takes entanglement's number (no verb row names step 4, so nothing else objects first)
    steps[4]["tutorial_step"] = steps[3]["tutorial_step"]
    assert any("share tutorial_step 3" in e for e in errs(sp))
    assert any("share tutorial_step 3" in e for e in _errors(sp))


def test_arcs_runtime_smoke():
    godot_or_fail()
    r = subprocess.run(["godot", "--headless", "--script", "tests/arcs_runtime_smoke.gd"],
                       cwd=ROOT, capture_output=True, text=True, timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0 and " 0 failed" in r.stdout, tail
    assert "SCRIPT ERROR" not in r.stdout + r.stderr, tail
