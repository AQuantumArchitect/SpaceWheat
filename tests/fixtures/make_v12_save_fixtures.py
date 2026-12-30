#!/usr/bin/env python3
"""Regenerate tests/fixtures/v12_tree_c.tres, the version 12 save of the world tree.

A headless rig plays the way a player does, through the keys and the rig's read-only
reports, and writes the save with save_game_path:

- it starts at the beat `spring_wakes` (the Forest, the Village and the Spring are charted),
  then charts the Woodlot from the Village: the root and four places are charted;
- in the Forest it makes the 🦅/🐇 inside chartable the player's way (wear Druid, excite;
  wear Icon, track, let the loop ripen, incorporate), charts it (a generated inside at
  depth 1), does the same inside it and charts a second one (depth 2);
- every chart holds a probe on the register it hangs from (stage 2c); one of those held
  probes is then struck from the parent graph (Ace) so that it carries a bank;
- the saved file's session clock and run id are then written as SESSION_CLOCK_S and RUN_ID,
  so the loader is tested against known values (the rig has no verb that sets either).

    python3 tests/fixtures/make_v12_save_fixtures.py            (godot on PATH)

The same helpers build the worst case for the frame-cost measure (every authored place
charted and `max_charted` generated insides): `build_worst_case(drive)`, called on a game
started at the beat `spring_wakes`.
tests/test_save_format_freeze.py loads the file and asserts the shape below. Stage 3 adds
its fields to the same version 12 schema and regenerates this fixture.
"""
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "🍄" / "🎛️"))
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))
HERE = Path(__file__).resolve().parent
FIXTURE = HERE / "v12_tree_c.tres"

START_BEAT = "spring_wakes"
SESSION_CLOCK_S = "123.46"
RUN_ID = "fixture_run"
FOREST = "StarterForest"
OPENING = ("StarterForest", "Village", "FreshwaterSpring", "Woodlot")
FUNDS_RE = re.compile(r"needs (\d+)(\S+) \(have (\d+)\)")


class Drive:
    """What tree_walk needs (.t, .hats, .go_biome, .select_plot) over a rig `run`."""

    def __init__(self, run):
        from hat_keys import Hats
        self.t = run
        self.hats = Hats(run)

    def go_biome(self, key, settle=6):
        return self.t("press_key", key=key, settle_frames=settle)

    def select_plot(self, key, settle=4):
        return self.t("press_key", key=key, settle_frames=settle)


def tree(drive) -> dict:
    import tree_walk
    return tree_walk.tree(drive)


def generated_below(drive, graph: str) -> list:
    """The uncharted generated nodes that hang from `graph`'s registers: (register, name)."""
    t = tree(drive)
    nodes = t.get("nodes", {})
    ids = {n.get("name"): i for i, n in nodes.items()}
    holder = ids.get(graph)
    out = []
    for i, n in nodes.items():
        if n.get("authored") or n.get("charted") or n.get("parent") != holder:
            continue
        out.append((int(n.get("register", -1)), str(n.get("name"))))
    return sorted(out)


def charted_generated(drive) -> list:
    return [str(n.get("name")) for n in tree(drive).get("nodes", {}).values()
            if not n.get("authored") and n.get("charted")]


def plot_keys(drive, graph: str) -> list:
    return [str(p["key"]).lower() for p in drive.t("plot_glance")["plots"] if p["biome"] == graph]


def ripen_round(drive, graph: str, only=None, phrames=900) -> None:
    """Druid excites, Icon tracks the untracked, the loop ripens, Icon incorporates."""
    keys = plot_keys(drive, graph)
    pick = keys if only is None else [keys[i % len(keys)] for i in only]
    for k in pick:
        drive.select_plot(k, 3)
        drive.hats.verb("druid", "hadamard", 3)
    tracked = [bool(q.get("tracked")) for q in drive.t("berry_state", biome=graph).get("qubits", [])]
    for i, k in enumerate(keys):
        if k in pick and not (i < len(tracked) and tracked[i]):
            drive.select_plot(k, 3)
            drive.hats.verb("icon", "toggle_berry_track", 3)
    # In slices: a late world is heavy, and one long skip would starve the rig's heartbeat.
    for _ in range(phrames // 100):
        drive.t("time_skip", phrames=100)
    for k in pick:
        drive.select_plot(k, 3)
        drive.hats.verb("icon", "incorporate_icon", 4)


def chart_register(drive, graph: str, register: int) -> dict:
    """Chart the inside at `register` of `graph` (the rig's `chart` is the Captain's R),
    paying a shortfall the way a player would earn it: by adding the missing word."""
    res = {}
    for _ in range(3):
        res = drive.t("chart", biome=graph, register_id=register).get("chart", {})
        m = FUNDS_RE.search(str(res.get("message", "")))
        if res.get("success") or res.get("error") != "insufficient_funds" or not m:
            return res
        drive.t("add_resource", emoji=m.group(2), amount=int(m.group(1)) * 2)
    return res


def grow_inside(drive, graph: str, avoid=()) -> str:
    """Make an inside of `graph` chartable and chart it; stand in it. The name, or ""."""
    import tree_walk
    tree_walk.walk_to(drive, graph)
    for rnd in range(5):
        for register, name in generated_below(drive, graph):
            if name in avoid:
                continue
            res = chart_register(drive, graph, register)
            if res.get("success"):
                return str(res.get("biome_name", name))
        ripen_round(drive, graph, only=None if rnd == 0 else [rnd - 1])
    return ""


def hold_a_bank(drive, parent: str, child: str) -> bool:
    """Strike, from `parent`, the probe the chart holds on the register `child` hangs from."""
    import tree_walk
    node = tree_walk.node_named(drive, child)
    holder = tree(drive)["nodes"][node["parent"]]["name"]
    tree_walk.walk_to(drive, holder)
    key = tree_walk._plot_key(drive, holder, int(node["register"]))
    drive.select_plot(key, 4)
    drive.hats.verb("ace", "measure")
    terms = drive.t("terminal_state").get("terminals", [])
    return any(t.get("bound") and t.get("strikes") for t in terms)


def build_fixture_world(drive) -> dict:
    """The world the fixture saves. Returns what it made (for the script's own check)."""
    import tree_walk
    why = tree_walk.chart_here(drive, "Woodlot")
    assert why is None, why
    first = grow_inside(drive, FOREST)
    assert first, "no inside of the Forest could be charted"
    second = grow_inside(drive, first, avoid=(first,))
    assert second, "no inside of %s could be charted" % first
    banked = hold_a_bank(drive, FOREST, first)
    tree_walk.walk_to(drive, "TheDemos")
    return {"first": first, "second": second, "banked": banked}


def build_worst_case(drive, generated: int = 6, late_beat: str = "hiding_in_the_light") -> dict:
    """The frame-cost worst case, from a game started at `spring_wakes`: chart `generated`
    insides (spread over the charted graphs, nested ones too) while the world is light, then
    start at a late beat, which loads every authored place its doors have opened, and chart
    the rest. Every authored place and `max_charted` generated insides are then charted, held
    and evolving. (Ripening a word in a ten-graph world costs minutes of rig time a graph.)"""
    import tree_walk
    made = []
    graphs = [str(n["name"]) for n in tree(drive).get("nodes", {}).values() if n.get("charted")]
    guard = 0
    while len(charted_generated(drive)) < generated and guard < 4 * generated:
        guard += 1
        for g in graphs + made:
            if len(charted_generated(drive)) >= generated:
                break
            name = grow_inside(drive, g, avoid=tuple(made))
            if name:
                made.append(name)
    tree_walk.walk_to(drive, "TheDemos")
    r = drive.t("start_at_beat", id=late_beat)
    assert r.get("ok"), r
    for n in list(tree(drive).get("nodes", {}).values()):
        if n.get("authored") and not n.get("charted"):
            why = tree_walk.chart_here(drive, str(n["name"]))
            assert why is None, why
    tree_walk.walk_to(drive, "TheDemos")
    return {"made": made, "charted_generated": len(charted_generated(drive)),
            "charted": sorted(drive.t("biome_slots").get("charted", []))}


def stamp_header(path: Path) -> None:
    text = path.read_bytes().decode("utf-8")
    for key, value in (("session_clock_s", SESSION_CLOCK_S), ("run_id", '"%s"' % RUN_ID)):
        text, n = re.subn(r"(?m)^%s = [^\r\n]*" % key, "%s = %s" % (key, value), text)
        assert n == 1, "the save must carry one %s line, found %d" % (key, n)
    path.write_bytes(text.encode("utf-8"))


def make_fixture() -> None:
    from rig_client import RigClient
    xdg = Path(tempfile.mkdtemp(prefix="sw_fixture_v12_"))
    rig = RigClient(xdg=xdg, root_from_file=ROOT / "🍄" / "🎛️" / "milk_hunt_runner.py")
    rig.clear_rig_files()
    proc = rig.start_listener(scenario_id="demos_normal", display_mode="headless",
                              allow_resource_injection=True, listener_stdout="null",
                              rig_log_profile="quiet",
                              extra_env={"RIG_UNLOCK_ALL": "0", "RIG_QUEUE_POLL_MS": "60"})
    n = [0]

    def run(action, **kw):
        n[0] += 1
        return rig.run_turn(n[0], action, timeout_s=300, **kw)

    try:
        assert RigClient.wait_for_bridge_sentinel(timeout_s=240, xdg=rig.xdg_root)
        r = run("start_at_beat", id=START_BEAT)
        assert r.get("ok"), r
        made = build_fixture_world(Drive(run))
        print("made", made)
        r = run("save_game_path", path=str(FIXTURE))
        assert r.get("saved"), r
        stamp_header(FIXTURE)
    finally:
        RigClient.terminate_listener(proc, timeout_s=5.0)


if __name__ == "__main__":
    make_fixture()
    print("wrote", FIXTURE)
