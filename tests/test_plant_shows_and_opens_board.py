"""Register layout changes must reach the field and the market board."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIELD = ROOT / "Core" / "Visualization" / "QuantumField3D.gd"
GRAPH = ROOT / "Core" / "Visualization" / "QuantumForceGraph.gd"
NODES = ROOT / "Core" / "Visualization" / "QuantumNodeManager.gd"
INST = ROOT / "Core" / "Instrumentation" / "QuantumInstrument.gd"
BOARD = ROOT / "UI" / "Overlays" / "QuestBoard.gd"
BIOMES = ROOT / "Core" / "Biomes" / "data" / "biomes.json"


def src(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def body(path: Path, name: str) -> str:
    parts = src(path).split("func %s(" % name)
    assert len(parts) > 1, "%s() is gone from %s" % (name, path.name)
    return parts[1].split("\nfunc ")[0]


def test_field3d_rebuilds_when_register_layout_changes() -> None:
    tick = body(FIELD, "_tick_field")
    assert "register_layout_revision" in tick
    assert "_rebuild(biome" in tick


def test_force_graph_updates_bubbles_when_register_layout_changes() -> None:
    proc = body(GRAPH, "_process")
    assert "_register_layout_changed()" in proc
    assert "_ensure_register_bubbles()" in proc
    assert "register_layout_revision" in body(GRAPH, "_register_layout_changed")
    visual_update = body(NODES, "_update_node_visual_batched")
    assert "get_axis(node.register_id)" in visual_update
    assert "node.emoji_north = axis.get(" in visual_update
    assert "node.emoji_south = axis.get(" in visual_update


def test_inject_reveals_the_new_register_slot() -> None:
    inject = body(INST, "action_inject_icon_pair")
    assert "_reveal_injected_register(biome_name, _qid)" in inject
    reveal = body(INST, "_reveal_injected_register")
    assert "reveal_plot" in reveal
    assert "get_plot_biome_assignments" in reveal
    assert "pos.x" in reveal


def test_opening_board_refreshes_offers_after_register_layout_changes() -> None:
    assert "_sync_market_pool(true)" in body(BOARD, "_on_activated")
    layout = body(BOARD, "_market_layout")
    assert "sources[here] = current_biome" in layout
    assert "layouts[name] = qc.register_map.signature()" in layout
    sync = body(BOARD, "_sync_market_pool")
    assert sync.index("_market_layout() == _pool_layout") < sync.index("return false") < sync.index(
        "_refresh_pool()"
    )
    refresh = body(BOARD, "_refresh_pool")
    assert refresh.index("_refresh_market_pool()") < refresh.index("_pool_layout = _market_layout()")


def test_starter_forest_does_not_natively_seat_subsistence() -> None:
    """The Demos word is planted, not born in Wildwood/Forest axes."""
    import json
    biomes = json.loads(BIOMES.read_text(encoding="utf-8"))
    forest = next(b for b in biomes if b.get("name") == "StarterForest")
    emojis = set(forest.get("emojis", []))
    assert "👥" not in emojis
    assert "🌾" not in emojis
    natives = set(forest.get("native_factions", []))
    assert "The Demos" not in natives
    wildwood = next(b for b in biomes if b.get("name") == "Wildwood")
    wild_emojis = set(wildwood.get("emojis", []))
    assert "👥" not in wild_emojis
    assert "🌾" not in wild_emojis
