"""The classic 2D renderer and its switches are gone (the field is the one renderer)."""

import re

from conftest import ROOT

VIS = ROOT / "Core" / "Visualization"

RETIRED_SCRIPTS = (
    "QuantumForceGraph", "BatchedBubbleRenderer", "QuantumEdgeRenderer", "QuantumRegionRenderer",
    "QuantumProjectionBuilder", "QuantumProjectionFieldRenderer", "QuantumInfraRenderer",
    "QuantumEffectsRenderer", "QuantumNodeManager", "GeometryBatcher", "EmojiAtlasBatcher",
    "BubbleAtlasBatcher", "QuantumNode", "BiomeBackground", "ZoneBackgroundPanel",
    "VisualizationConstants",
)

RETIRED_FILES = (
    "tools/probe_bubble_radius.gd",
    "\U0001F344/\U0001F9EA/perf_stage_probe.py",
    "tests/sun_qubit_renderer_smoke.gd",
    "tests/test_headed_boot_attend.gd",
    "\U0001F344/\U0001F9EA/station_layout_probe.py",
    "\U0001F344/\U0001F9EA/biome_carousel_probe.py",
)

BANNED = re.compile(
    r"QuantumForceGraph|quantum_viz|SW_CLASSIC_2D|classic-2d|classic_2d|--field3d|field_3d_forced"
    r"|_field3d_enabled|SW_BUBBLE_QUALITY|SW_FIELD_3D(?!_)"
)


def _text(path):
    return path.read_text(encoding="utf-8", errors="replace")


def _files(tops, suffixes):
    for top in tops:
        for path in (ROOT / top).rglob("*"):
            if path.suffix in suffixes and path.is_file() and "__pycache__" not in path.parts:
                yield path


def _func(path, name):
    parts = _text(path).split("func %s(" % name)
    assert len(parts) == 2, "%s() is not in %s exactly once" % (name, path.name)
    return re.split(r"\n(?=(?:static )?func |## )", parts[1])[0]


def test_no_code_line_names_the_classic_renderer_or_its_switches():
    hits = []
    for path in _files(("Core", "UI", "scenes", "tools", "scripts", "\U0001F344", "tests"),
                       (".gd", ".py", ".sh")):
        if path.name == "test_classic_2d_retired.py":
            continue
        for number, line in enumerate(_text(path).splitlines(), 1):
            if not line.strip().startswith("#") and BANNED.search(line):
                hits.append("%s:%d: %s" % (path.relative_to(ROOT), number, line.strip()))
    assert not hits, "\n".join(hits)


def test_the_classic_closure_is_deleted():
    gone = [VIS / (name + ".gd") for name in RETIRED_SCRIPTS] + [ROOT / rel for rel in RETIRED_FILES]
    assert len(RETIRED_SCRIPTS) == 16
    for path in gone:
        assert not path.exists(), path
        assert not path.with_name(path.name + ".uid").exists(), str(path) + ".uid"
    names = ("func set_biome_center", "func get_biome_oval", "BACKGROUND_LAYER",
             "biome_transition_requested", "set_transitioning", "_transitioning",
             "drag_started", "drag_moved", "drag_ended")
    hits = [(str(path.relative_to(ROOT)), name)
            for path in _files(("Core", "UI", "scenes", "\U0001F344", "tools"), (".gd",))
            for name in names if name in _text(path)]
    assert not hits, hits


def test_one_renderer_is_mounted():
    root = ROOT / "scenes" / "GameRoot.gd"
    mount = _func(root, "_mount_quantum_visualization")
    assert "res://Core/Visualization/QuantumField3D.gd" in mount
    assert not re.search(r"^\s*(if|elif|match)\b", mount.split("QuantumField3D.gd")[0], re.M), (
        "nothing may choose whether the field mounts"
    )
    view = _text(ROOT / "UI" / "FarmView.gd")
    assert "var field3d" in view
    slots = re.findall(r"^var (\w*(?:viz|field\w*|renderer\w*|graph\w*|background\w*))\b", view, re.M)
    assert slots == ["field3d"], slots
    assert "return field3d" in _func(ROOT / "UI" / "FarmView.gd", "get_field_renderer")
    describe = _func(ROOT / "Core" / "Config" / "RuntimeEnv.gd", "describe")
    for key in ("classic_2d", "field_3d_forced", "bubble_quality_override"):
        assert key not in describe
    sampler = _text(ROOT / "Core" / "Debug" / "PerfSampler.gd")
    viz_top = sampler.split("var viz_top := [")[1].split("]")[0]
    assert '"viz_field3d"' in viz_top and "viz_force_" not in viz_top


def test_the_batcher_lost_only_renderer_getters():
    batcher = _text(ROOT / "Core" / "Environment" / "BiomeEvolutionBatcher.gd")
    for gone in ("get_interpolated_snapshot", "get_interpolated_force_positions",
                 "update_biome_center", "_biome_centers_cache"):
        assert gone not in batcher, gone
    assert "func get_viz_snapshot(" in batcher
