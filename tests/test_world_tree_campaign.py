"""The world tree is campaign data (stage 2a.1).

`world_tree` in Core/Campaign/campaign.json is the one place a node's parent,
hanging icon, seat, door and price are written. The validator reads the rows;
the compiled story flags and runtime file are what they were before the tree
existed, plus the tree itself.
"""
from __future__ import annotations

import copy
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as S  # noqa: E402
import validate as V  # noqa: E402

# The doors as they were compiled before the tree was authored as data.
DOORS = {
    "woodlot_door": "Woodlot",
    "spring_door": "FreshwaterSpring",
    "ledger_opens": "BloodLedger",
    "lantern_door": "Lanternfall",
    "the_crossing": "GildedRot",
    "watching_keeps": "ZenoLatch",
    "the_basin": "ShrineOfAshes",
    "the_chain_tested": "Lanternfall",
    "hiding_in_the_light": "NullingChamber",
}


def _tree_errors(mutate=None) -> list:
    sp = copy.deepcopy(S.load())
    if mutate:
        mutate(sp)
    R = V.Report()
    V.check_world_tree(sp, R, S.beats_by_id(sp))
    return R.errors


def _row(sp, name):
    return next(r for r in sp["world_tree"]["nodes"] if r["name"] == name)


def test_the_real_tree_has_no_error():
    assert _tree_errors() == []
    assert not [e for e in V.validate(S.load()).errors if "world_tree" in e or "world tree" in e]


def test_the_tree_has_one_root_and_every_door_beat_is_a_row():
    sp = S.load()
    rows = S.tree_rows(sp)
    assert [r["name"] for r in rows if len(r["path"]) == 1] == ["TheDemos"]
    doors = S.door_charts(sp)
    assert set(doors.values()) == {r["name"] for r in rows if r["door"] != ["boot"]}
    assert S.start_biomes(sp) == ["TheDemos", "StarterForest", "Village"]
    assert S.parent_row(sp, _row(sp, "Woodlot"))["name"] == "Village"
    assert S.parent_row(sp, rows[0]) is None


def test_a_seat_after_its_door_is_refused():
    def late_seat(sp):
        _row(sp, "BloodLedger")["seat"] = "island_free"
    errs = _tree_errors(late_seat)
    assert errs and all("not a register of TheDemos when ledger_opens opens" in e for e in errs), errs


def test_a_parent_charted_after_its_child_is_refused():
    def late_parent(sp):
        _row(sp, "Village")["door"] = ["island_free"]
    # Village no longer boots charted, so the scenario file disagrees too: that is its own error
    errs = [e for e in _tree_errors(late_parent) if "starting graphs differ" not in e]
    assert errs and all("parent not charted before" in e for e in errs), errs
    assert any(e.startswith("Woodlot:") for e in errs)


def test_a_seventh_register_is_refused():
    def crowd(sp):
        rows = sp["world_tree"]["nodes"]
        for name, pair in (("Battlefield", "🌑/🌕"), ("HorizonFracture", "🌒/🌘"), ("Rose Wardens", "🌓/🌗")):
            rows.append({"name": name, "path": ["👥/🌾", "💰/⚙", pair], "seat": "woodlot_door",
                         "door": ["woodlot_door"], "price": {}})
    errs = _tree_errors(crowd)
    assert errs and all("more than 6 registers" in e for e in errs), errs


def test_a_biome_outside_the_tree_is_refused():
    def stray(sp):
        for _c, _a, _ch, b in S.iter_beats(sp, resolved=False):
            if b["id"] == "forest_evolving":
                b["objective"] = list(b["objective"]) + [{"type": "biome_evolving", "biome": "PastoralCommons"}]
    errs = _tree_errors(stray)
    assert errs and all("PastoralCommons is not part of the world tree" in e for e in errs), errs


def test_two_roots_are_refused():
    def second_root(sp):
        sp["world_tree"]["nodes"].append({"name": "Battlefield", "path": ["🌑/🌕"], "seat": "woodlot_door",
                                          "door": ["woodlot_door"], "price": {}})
    errs = _tree_errors(second_root)
    assert errs and all("more than one root" in e for e in errs), errs


def test_a_row_that_is_not_a_biome_is_refused():
    errs = _tree_errors(lambda sp: _row(sp, "Woodlot").__setitem__("name", "NoSuchPlace"))
    assert any("NoSuchPlace: is not a biome" in e for e in errs), errs


def test_rows_that_disagree_on_price_do_not_build():
    sp = copy.deepcopy(S.load())
    _row(sp, "Woodlot")["price"] = {"📜": 6}
    try:
        S.door_price(sp)
    except S.SpecError as e:
        assert "rows disagree on the chart price" in str(e)
    else:
        raise AssertionError("two prices compiled")


def test_a_hint_that_names_another_price_is_refused():
    sp = copy.deepcopy(S.load())
    _row(sp, "Woodlot")["price"] = {"📜": 6}
    errs = V.validate(sp).errors
    assert any("woodlot_door" in e and "hint asks 5📜" in e for e in errs), errs


def _now(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8").replace("\r\n", "\n")


def test_story_flags_carry_the_same_doors_as_before_the_tree():
    flags = json.loads(_now("Core/Quests/data/story_flags.json"))
    assert {f["id"]: f["chart"] for f in flags if "chart" in f} == DOORS
    assert [f["id"] for f in flags if "chart" in f] == list(DOORS)


def test_runtime_file_is_what_it_was_plus_the_tree():
    now = json.loads(_now("Core/Quests/data/campaign_runtime.json"))
    tree = now.pop("world_tree")
    assert now["charts"] == DOORS
    assert list(now["charts"]) == list(DOORS)
    cost = now["chart_cost"]
    assert {k: v for k, v in cost.items() if k != "_doc"} == {"\U0001f4dc": 5}
    assert cost["_doc"].startswith("Captain [7] Chart: the deliberate, non-random way")
    assert cost["_doc"].endswith("One Village \U0001f4dc trade (13\U0001f35e \u2192 5\U0001f4dc) is one commission.")
    assert [n["name"] for n in tree["nodes"]][:3] == ["TheDemos", "StarterForest", "Village"]
    assert {n["name"]: n["parent"] for n in tree["nodes"]}["GildedRot"] == "Lanternfall"
    assert all(n["depth"] == 0 for n in tree["nodes"])
    assert tree["nodes"][0]["parent"] == ""
