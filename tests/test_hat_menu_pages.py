"""Audit the page list against the tabs the existing panels actually mount."""
import ast
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = (ROOT / "UI/Core/MenuRegistry.gd").read_text(encoding="utf-8")
SHARED = ast.literal_eval(REGISTRY.split("const SHARED_PAGES := ")[1].splitlines()[0])
HATS = ast.literal_eval(REGISTRY.split("const HAT_PAGES := ")[1].split("\n\n")[0])
SURFACES = {
    "controls": "ControlsOverlay",
    "quests": "QuestBoard",
    "atlas": "QubitAtlasOverlay",
    "biome_detail": "BiomeInspectorOverlay",
    "inspector": "InspectorOverlay",
    "map_meta": "MapMetaOverlay",
}


def test_hat_pages_cover_every_information_frame():
    actual = {"neighborhood_graph"}
    for menu, panel in SURFACES.items():
        src = (ROOT / f"UI/Overlays/{panel}.gd").read_text(encoding="utf-8")
        frames = dict(re.findall(r'const (FRAME_\w+)\s*:=\s*"(\w+)"', src))
        mounted = re.search(r"(?m)^\s*frame_ids = \[([^\]]+)\]", src).group(1)
        actual.update(f"{menu}/{frames[key.strip()]}" for key in mounted.split(","))
    pages = set(SHARED).union(*HATS.values())
    assert pages == actual
    for menu in {page.split("/")[0] for page in pages}:
        assert f'"overlay_name": "{menu}"' in REGISTRY


def test_hat_order_and_page_ownership():
    assert SHARED == ["controls/arc", "quests/deals", "controls/guide"]
    assert list(HATS) == ["icon", "merchant", "druid", "operator", "spark", "ace", "captain", "demos"]
    for pages in HATS.values():
        assert len(set(SHARED + pages)) == len(SHARED + pages)
    assert HATS["icon"][:2] == ["controls/self", "atlas/lexicon"]
    assert HATS["druid"][0] == "biome_detail/supports"
    assert HATS["operator"] == ["quests/manifold", "inspector/bridges"]
    assert HATS["spark"] == ["inspector/bridges"]
    assert "biome_detail/supports" in HATS["ace"]
    assert HATS["captain"][-1] == "neighborhood_graph"
    assert "controls/story" in HATS["demos"]


def test_hat_menu_pages_smoke():
    if not shutil.which("godot"):
        pytest.skip("Godot unavailable")
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/hat_menu_pages_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=120,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0 and "SCRIPT ERROR" not in output, output[-4000:]
    assert "Hat menu pages:" in output, output[-4000:]
