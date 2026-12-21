"""Captain Chart costs 📜 (Carrion Throne paperwork), not 🦅 — issue #103.

- Chart charges the world tree row's price (5📜 on every priced row), and no 🦅. The random
  Add Biome (action_costs.discover_biome) is retired with the draw: its cost row is gone.
- 📜 is not in the starting wallet; the Village board sells it from the
  first day (low-water rescue, not quest-gated), so it is buyable before the
  beat that teaches Captain — no soft lock.
- 🦅 is still the Carrion Throne's emblem.
- The design note for the Ledger Bailiffs sub-tangle exists.
"""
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
    """The one price every priced row of the tree carries."""
    prices = {json.dumps(r["price"], sort_keys=True, ensure_ascii=False)
              for r in S.tree_rows(_spec()) if r["price"]}
    assert len(prices) == 1, prices
    return json.loads(next(iter(prices)))


def _discover_cost_rows() -> list:
    out = []
    for line in JSONL.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        row = json.loads(line)
        if "discover_biome" in str(row.get("path", "")):
            out.append(row)
    return out


def test_chart_costs_ledger_not_eagles_and_the_draw_has_no_price_row():
    assert _chart_cost() == {"📜": 5}
    assert _discover_cost_rows() == [], "the random draw is retired: it carries no cost row"
    runtime = json.loads(RUNTIME.read_text(encoding="utf-8"))
    assert "chart_cost" not in runtime, "the price is the tree's rows, not a runtime table"


def test_chart_hints_name_the_ledger_price():
    named = 0
    spec = _spec()
    doors = S.door_charts(spec)
    for _, _, _, b in S.iter_beats(spec):
        if b["id"] not in doors:
            continue
        hint = str((b.get("offer") or {}).get("hint", ""))
        assert "21🦅" not in hint, b["id"]
        if "Need " in hint:
            assert "Need 5📜" in hint, (b["id"], hint)
            named += 1
    assert named >= 6, "the door beats that teach the price name 📜"


def test_ledger_is_sold_on_the_village_board_from_day_one():
    res = _spec()["resources"]
    assert "🦅" not in res, "nothing on the story path spends 🦅 any more"
    info = res["📜"]
    price = _chart_cost()["📜"]
    village = [t for t in info["trades"] if t["biome"] == "Village"]
    assert village, "📜 needs a Village rescue trade"
    t = village[0]
    assert t["faction"] == "Carrion Throne"
    assert set(t["give"]) == {"🍞"}, "non-staples are bought with 🍞 only (owner ruling 2026-10-29)"
    assert t["get"] >= price, "one trade pays one commission"
    assert info["low_water"] >= price, "the notice stands until a full commission is held"
    # Not quest-gated: the low-water rule keeps it up before Captain is taught.
    qb = QB.read_text(encoding="utf-8")
    gated = qb.split("const QUEST_GATED_RESCUES: Array = ")[1].split("\n")[0]
    assert "📜" not in gated and "🦅" not in gated
    # Reachable: the Village is a starting biome, the trade's ask grows there,
    # and 📜 is not simply handed over in the starting wallet.
    start = V.scenario_start(SCENARIO)
    assert "Village" in S.start_biomes(_spec())
    assert start["wallet"].get("📜", 0) == 0
    fs, bs, _ = V.load_world()
    village_atoms = {x for p in V.boot_pairs(bs, fs, "Village") for x in p}
    assert "🍞" in village_atoms


def test_captain_is_taught_by_a_chart_beat_the_validator_accepts():
    spec = S.load()
    # Stage 1b: the Captain is a start hat; Chart, Compass and Cull unlock at the flags of the
    # two beats that teach the chart (woodlot_door, spring_door).
    teach = [b for _, _, _, b in S.iter_beats(spec) if b.get("id") in ("woodlot_door", "spring_door")]
    assert len(teach) == 2 and all(b["id"] in S.door_charts(spec) for b in teach)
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
