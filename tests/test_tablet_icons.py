"""Catalog, ordered identities and physical tablet metrics for the farm HUD."""
import json
from pathlib import Path
import re
import shutil
import subprocess

import pytest


ROOT = Path(__file__).resolve().parents[1]


def data(group, name):
    return json.loads((ROOT / "Core" / group / "data" / name).read_text(encoding="utf8"))


def key(icon):
    return f"{icon['pole_0']}|{icon['pole_1']}".replace("\ufe0f", "")


def test_identity_catalog_is_complete_and_has_no_ordered_collisions():
    source = (ROOT / "UI/Core/IconNames.gd").read_text(encoding="utf8")
    rows = re.findall(r'^\s*"([^"]+)": "([^"]+)",$', source, re.M)
    catalog = dict(rows)
    factions = data("Factions", "factions.json")
    words = {key(icon) for f in factions for icon in f["icons"] if icon["name"]}
    biomes = {b["name"] for b in data("Biomes", "biomes.json") if not b["name"].startswith("_")}
    expected = biomes - {"TheDemos"}
    for faction in factions:
        if "internal" in faction.get("tags", []):
            continue
        name = faction["name"]
        expected.add(name)
        assert catalog[name] in {key(icon) for icon in faction["icons"]}, name
    assert catalog.keys() == expected
    assert len(rows) == len(catalog) == len(set(catalog.values()))
    assert set(catalog.values()) <= words
    assert catalog["The Demos"] == "👥|🌾"
    assert catalog["PastoralCommons"] == "🐺|🐑"


def test_subsistence_and_predation_keep_their_own_physics():
    factions = data("Factions", "factions.json")
    physics = data("Factions", "icons.json")
    listings = [icon for f in factions for icon in f["icons"]]
    for records in (physics, listings):
        assert all(ic["name"] != "Bastion" and key(ic) != "🛡|🚪" for ic in records)
        assert not any(key(ic) == "🐑|🐺" for ic in records)
        (predation,) = [ic for ic in records if key(ic) == "🐺|🐑"]
        assert predation["name"] == "Predation"
    demos = next(f for f in factions if f["name"] == "The Demos")
    assert [key(ic) for ic in demos["icons"]] == ["👥|🌾"]
    wolf = next(ic for ic in physics if key(ic) == "🐺|🐑")
    assert (wolf["self_energy_0"], wolf["self_energy_1"]) == (-0.05, 0.16)
    assert wolf["rabi_coupling"] == 0.3
    assert wolf["energy_couplings"] == {"🐺": -0.3, "🛡": 0.25}
    assert wolf["hamiltonian_couplings"] == pytest.approx({
        "🛡": 0.62, "🛸": 0.48, "⚔": -0.22, "🌾": 0.2, "🦅": 0.02, "🐇": 0.6, "🦌": 0.5,
    })


def test_tablet_readout_and_glyph_metrics(tmp_path):
    import os

    if not shutil.which("godot"):
        pytest.skip("Godot unavailable")
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/tablet_icon_probe.gd"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf8", timeout=120,
        env=dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path)),
    )
    log = result.stdout + result.stderr
    assert result.returncode == 0 and "SCRIPT ERROR" not in log, log[-3000:]
    assert "TABLET_OK" in log, log[-3000:]
