"""Captain R = Chart: the one way in (and Captain E = Up the one way out).

Chart opens the icon under the cursor: a place the campaign wrote, or an inside the
icon's own physics generates. An authored place is gated by its door beat (a fired
beat whose arc quest is not resolved, live); the price is the tree row's (5📜 since
#103). Slots full still refuses toward the cull while the slots hold authored places.

The godot battery (tests/captain_chart_smoke.gd) drives the REAL Farm.can_chart and
Farm.chart on a booted farm; the source pins keep the chip, the controls reference,
the refusal toast and the banner on the one authority (Farm.can_chart, Farm.door_is_open,
Farm.open_doors).
"""
import json
import subprocess
import sys
from pathlib import Path


from conftest import godot_or_fail

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as campaign_spec  # noqa: E402

HK = campaign_spec.hat_keys()
FARM = ROOT / "Core" / "Farm.gd"
PROG = ROOT / "UI" / "Core" / "UIProgression.gd"
QII = ROOT / "UI" / "Core" / "QuantumInstrumentInput.gd"
TOOLS = ROOT / "Core" / "GameState" / "ToolConfig.gd"
CHIPS = ROOT / "Core" / "UI" / "ChipResolverRegistry.gd"
CAPTAIN = ROOT / "Core" / "UI" / "CaptainChipResolvers.gd"
CONTROLS = ROOT / "UI" / "Overlays" / "ControlsOverlay.gd"
FLAGS = ROOT / "Core" / "Quests" / "data" / "story_flags.json"
RUNTIME = ROOT / "Core" / "Quests" / "data" / "campaign_runtime.json"


def src(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def test_chart_battery_drives_the_real_chart():
    godot_or_fail()
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/captain_chart_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, timeout=300,
    )
    tail = (result.stdout + result.stderr)[-3000:]
    assert result.returncode == 0, f"chart battery failed:\n{tail}"
    assert "Captain chart smoke:" in result.stdout, tail
    assert " 0 failed" in result.stdout, f"chart battery reported failures:\n{tail}"
    assert "SCRIPT ERROR" not in result.stdout + result.stderr, tail


def test_every_door_beat_charts_a_biome_at_the_chart_price():
    import sys
    sys.path.insert(0, str(ROOT / "tools" / "campaign"))
    import spec as S
    doors = S.door_charts(S.load())
    runtime = json.loads(src(RUNTIME))
    flags = json.loads(src(FLAGS))
    assert not [f for f in flags if "chart" in f], "flags no longer carry a door: the tree does"
    assert "charts" not in runtime and "chart_cost" not in runtime
    assert doors["woodlot_door"] == "Woodlot"
    assert doors["lantern_door"] == "Lanternfall"
    rows = {n["name"]: n for n in runtime["world_tree"]["nodes"]}
    for beat, name in doors.items():
        assert {k: v for k, v in rows[name]["price"].items()} == {"📜": 5}, (beat, name)


def test_chart_gates_on_the_tree_not_on_a_draw():
    farm = src(FARM)
    for retired in ("func chart_target()", "func chart_target_biome()", "func can_discover_biome",
                    "func discover_biome(", "func open_biome(", "func compute_discovery_forecast",
                    "func chart_shortfall_message", "weighted_random_pick"):
        assert retired not in farm, retired
    can = farm.split("func can_chart(node_id: String) -> Dictionary:")[1].split("\nfunc ")[0]
    assert "world_tree.can_chart(node_id, self)" in can
    # The tree's gate (the door, the parent, the cap on charted insides) speaks before the
    # price does: a refusal that is data wins over a shortfall.
    assert can.index("world_tree.can_chart(node_id, self)") < can.index("preflight_action")
    assert "Biome slots full" not in can
    tree = src(ROOT / "Core" / "Instrumentation" / "WorldTree.gd")
    tree_can = tree.split("func can_chart(")[1].split("\nfunc ")[0]
    assert "too_many_charted" in tree_can and "charted_generated_count()" in tree_can
    assert "Cull one to chart another" in tree
    assert 'ActionCostRuntime.preflight_action(self, "chart"' in can
    assert '"short": true' in can
    door = farm.split("func door_is_open(node_id: String) -> bool:")[1].split("\nfunc ")[0]
    assert "story_flags_fired" in door
    assert "flag_door_is_resolved" in door
    assert "flag_is_live" in door
    opens = farm.split("func open_doors()")[1].split("\nfunc ")[0]
    assert "get_all_story_flags" in opens  # file order
    chart = farm.split("func chart(node_id: String)")[1].split("\nfunc ")[0]
    assert chart.index("can_chart(node_id)") < chart.index("commit_cost")
    assert chart.index("commit_cost") < chart.index("restore_charted")
    assert chart.index("restore_charted") < chart.rindex("stand_in")
    assert '"Charted %s!"' in farm


def test_chip_and_controls_say_chart_when_r_will_chart():
    tools = src(TOOLS)
    captain_r = tools.split('"R": {"action": "chart"')[1].split("}")[0]
    assert '"chip_resolver": "captain.r_chart"' in captain_r
    captain_e = tools.split('"E": {"action": "ascend"')[1].split("}")[0]
    assert '"label": "Up"' in captain_e
    chips = src(CHIPS)
    assert '"captain.r_chart":' in chips
    assert "CaptainChipResolvers.resolve_r(ctx)" in chips
    cap = src(CAPTAIN)
    assert "node_at_cursor" in cap and "open_doors" in cap
    assert '"Chart %s"' in cap
    assert '"action"' not in cap.split("static func chart_patch")[1]  # same dispatch
    controls = src(CONTROLS)
    verbs = controls.split("func _guide_verbs_table")[1].split("\nfunc ")[0]
    assert "captain.r_chart" in verbs and "chart_patch(" in verbs


def test_chart_refusal_names_held_vs_needed_and_the_village_walk():
    qii = src(QII)
    arm = qii.split('"chart":')[1].split('"cull":')[0]
    assert "chart_short" in arm
    assert "slots_full_refusal" not in arm, "the slot cap is retired; the tree's cap refusal reaches the toast as data"
    assert "chart_short_refusal" in arm
    assert "21🦅" not in arm
    assert "nothing opens inside this icon" in arm


def test_banner_points_at_captain_then_r_chart():
    prog = src(PROG)
    walk = prog.split("static func _discover_walk_line()")[1].split("\nstatic func ")[0]
    assert "_chart_short" in walk and "_chart_supply_line" in walk
    assert walk.index("_chart_short") < walk.index("Chart")
    assert "_chart_target_biome()" in walk
    # The chart of a named place is the tree's route (Up, the plot key, Chart), asked of Guide:
    # the banner never says R charts a place it does not stand under.
    assert "_chart_walk(chart)" in walk
    assert "[R] Chart %s" not in walk and "[%s]" % HK["captain"] not in walk
    helper = prog.split("static func _chart_walk(")[1].split("\nstatic func ")[0]
    assert "chart_step(place)" in helper
    target = prog.split("static func objective_target()")[1].split("static func ")[0]
    assert "_slots_full" not in prog
    assert "_chart_target_biome()" in target
    flags = json.loads(src(FLAGS))
    lantern = next(f for f in flags if f.get("id") == "lantern_door")
    hint = str(lantern.get("arc_quest", {}).get("hint", ""))
    assert "[%s]" % HK["captain"] in hint and "[R] Chart Lanternfall" in hint
