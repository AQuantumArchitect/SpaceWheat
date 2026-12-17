"""Charting is free. The Ledger trade and the Throne still exist independently."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))

import spec as S  # noqa: E402
import validate as V  # noqa: E402

CAMPAIGN = ROOT / "Core" / "Campaign" / "campaign.json"
RUNTIME = ROOT / "Core" / "Quests" / "data" / "campaign_runtime.json"
JSONL = ROOT / "Core" / "Config" / "FarmVariableGraph" / "default.jsonl"
FACTIONS = ROOT / "Core" / "Factions" / "data" / "factions.json"
QB = ROOT / "UI" / "Overlays" / "QuestBoard.gd"
SCENARIO = ROOT / "Scenarios" / "demos_normal.tres"
DOC = ROOT / "docs" / "design" / "CAPTAIN_LEDGER_BAILIFFS.md"


def _spec() -> dict:
    return json.loads(CAMPAIGN.read_text(encoding="utf-8"))


def _chart_cost() -> dict:
    return {k: v for k, v in _spec()["chart_cost"].items() if not k.startswith("_")}


def test_chart_costs_nothing_at_every_depth():
    assert _chart_cost() == {}
    assert json.loads(RUNTIME.read_text(encoding="utf-8"))["chart_cost"] == {}
    service = (ROOT / "Core/Instrumentation/FractalWorldService.gd").read_text(encoding="utf-8")
    assert "commit_action" not in service
    assert "preflight_action" not in service


def test_doors_name_their_destination_without_charging_the_player():
    doors = [beat for _, _, _, beat in S.iter_beats(_spec()) if beat.get("chart")]
    assert doors
    for beat in doors:
        hint = beat["offer"]["hint"]
        assert hint and "21🦅" not in hint and "5📜" not in hint, beat["id"]


def test_ledger_is_sold_on_the_village_board_from_day_one():
    res = _spec()["resources"]
    assert "🦅" not in res, "nothing on the story path spends 🦅 any more"
    info = res["📜"]
    price = info["low_water"]
    assert price > 0
    village = [t for t in info["trades"] if t["biome"] == "Village"]
    assert village, "📜 needs a Village rescue trade"
    t = village[0]
    assert t["faction"] == "Carrion Throne"
    assert set(t["give"]) == {"🍞"}, "non-staples are bought with 🍞 only (owner ruling 2026-10-29)"
    assert t["get"] >= price, "one trade pays one commission"
    # Not quest-gated: the low-water rule keeps it up before Captain is taught.
    qb = QB.read_text(encoding="utf-8")
    gated = qb.split("const QUEST_GATED_RESCUES: Array = ")[1].split("\n")[0]
    assert "📜" not in gated and "🦅" not in gated
    # Reachable: the Village is a starting biome, the trade's ask grows there,
    # and 📜 is not simply handed over in the starting wallet.
    start = V.scenario_start(SCENARIO)
    assert "Village" in start["biomes"]
    assert start["wallet"].get("📜", 0) == 0
    fs, bs, _ = V.load_world()
    village_atoms = {x for p in V.boot_pairs(bs, fs, "Village") for x in p}
    assert "🍞" in village_atoms


def test_captain_is_taught_by_a_chart_beat_the_validator_accepts():
    spec = S.load()
    # Stage 1b: the Captain is a start hat; Chart, Compass and Cull unlock at the flags of the
    # two beats that teach the chart (woodlot_door, spring_door).
    teach = [b for _, _, _, b in S.iter_beats(spec) if b.get("id") in ("woodlot_door", "spring_door")]
    assert len(teach) == 2 and all(b.get("chart") for b in teach)
    assert "captain" in spec["hat_gates"]["start"]
    report = V.validate(spec)
    assert report.errors == [], report.errors


def test_eagle_is_still_the_thrones_emblem():
    data = json.loads(FACTIONS.read_text(encoding="utf-8"))
    items = data if isinstance(data, list) else data.get("factions", [])
    throne = next(f for f in items if f.get("name") == "Carrion Throne")
    poles = {(i["pole_0"], i["pole_1"]) for i in throne["icons"]}
    assert ("🦅", "🩸") in poles
    assert ("🏰", "📜") in poles
    assert "🦅" in throne["cloud"]


def test_bailiffs_sub_tangle_design_note():
    doc = DOC.read_text(encoding="utf-8")
    for word in ("Ledger Bailiffs", "BureaucraticAbyss", "Ink Wardens", "BloodLedger",
                 "Archives", "Threshold", "Consequences"):
        assert word in doc, word
