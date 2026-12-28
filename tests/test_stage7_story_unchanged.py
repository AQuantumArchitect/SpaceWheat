"""Stage 7 regroups the story without rewriting it.

tests/fixtures/stage7_before/ holds the three compiled files as they were before
the regroup. Every difference from them must be either one of the exceptions
named below or an exact after-string pinned in the three tables here.
"""
import copy
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as S  # noqa: E402

HAT = S.hat_keys()  # the compiled text carries the table's keys
DATA = ROOT / "Core" / "Quests" / "data"
BEFORE = ROOT / "tests" / "fixtures" / "stage7_before"

# {(beat_id, field): after} for the arc_quest text a step changes.
FLAG_TEXT: dict = {
    ("arc_handover", "hint"): "Open the Arc. Tap a row to read it.",
    ("arc_handover", "math_note"): "Handshake, not a second reap. The old state_predicates asked for gate_sequence_contains reap×1 — the same durable ledger count first_harvest and the tutorial capstone already spent. The beat signs and pays itself when it fires. Parallel-dev leftover: a ready stall on C for work the player had just finished.",
    ("woodlot_contact", "hint"): "On Deals, accept a Millwright row, deliver.",
    ("lumber_flows", "hint"): "On Deals, keep deliveries.",
    ("timber_rhythm", "hint"): "Keep Millwright deliveries.",
    ("spring_contact", "hint"): "On Deals, accept a Hearth Keeper row, deliver.",
    ("spring_connects", "hint"): "Keep Hearth Keeper deliveries.",
    ("eagle_overhead", "hint"): "One more Village word: Icon [" + HAT["icon"] + "], track, ripen, [R].",
    ("serfs_ledger", "hint"): "One more Starter Forest word: Icon [" + HAT["icon"] + "], track, ripen, [R].",
    ("edge_of_the_enclave", "hint"): "Icon [" + HAT["icon"] + "] where a word still grows: track, ripen, [R]. When the ground refuses, finish a teaching on the Arc.",
    ("lantern_teaching", "hint"): "Lanternfall, Druid [" + HAT["druid"] + "]: [E] excites 🪔.",
    ("the_door_stays_open", "hint"): "The island grew most of them; the far countries carry the rest. Finish what the teachers still owe you — the eagle's (🩸/🦅), the serfs' (💸/💀), the Ledger's (📜/🏰) — and harvest the words the wet country grows in its own registers: Icon hat (" + HAT["icon"] + "), F tracks a loop, time ripens it, R incorporates, in any land where a word lives. 18 is the door's ask.",
}
# {(tutorial_teaches, field): after} for the lesson text a step changes.
LESSON_TEXT: dict = {
    ("wayfinding", "body"): "The Demos is one country on a wider island. Past the hedge, the Starter Forest keeps older words in fog. In the Demos, put the cursor on 🦅/🐇 and press Captain [" + HAT["captain"] + "] [R] Chart, which costs nothing. That opens the forest: stand under its canopy. Attend every bubble by hand: tap one to select it, tap again to open it (on the Captain, F does the same; on the Ace, R strikes; on the Captain, Q gathers). Then drag the empty dark to turn the graph and see it from every side. Last, hold Shift and tap bubbles to select many, then on the Ace Shift+R strikes them all, and on the Captain Shift+Q gathers what they banked and lets those plots go.",
    ("core_loop", "body"): "The Demos sleeps — wheat and people, waiting. Go Up to it with the Captain's Up. On the Captain [" + HAT["captain"] + "], press F to attend a plot. Wear the Ace [" + HAT["ace"] + "] and press R to strike its qubit and collapse it. The Ace also holds the clock: E pauses the world, F runs it on, Q plays it back. Return to the Captain [" + HAT["captain"] + "] and press Q to gather what the collapse leaves behind. With a mouse, tap a plot to attend it, tap again to strike it, and hold it to gather.",
    ("core_loop", "tutorial_hint"): "Up to the Demos. Captain F attends, Ace R strikes, Captain Q gathers.",
    ("entanglement", "body"): "A qubit alone is a wheel. Two qubits woven together are a loom — touch one and the other answers, however far apart they drift. The weave leaves you a 🍼: an age of effort, ensouled — the only thing that can turn a season.",
    ("contracts", "body"): "The Millwright's Union is buying wheat. In the Village, take one of their contracts on the Deals page and deliver it there. Kept contracts are how a small country eats — and how factions learn your name.",
    ("contracts", "tutorial_hint"): "In the Village, Deals: keep a Millwright contract.",
    ("contracts", "math_note"): "contracts_kept_gte counts market contracts kept for the faction; one Millwright 🌾 contract is guaranteed on the board while the lesson is open (lesson_offer: a standing deal on the lesson's own board, 2🌾 for 3🍞, held from the lesson's offer until the lesson closes).",
    ("wayfinding", "math_note"): "Five structural predicates (smooth_and), met in order of play. active_biome_is scores 1.0 the instant StarterForest is under your feet; biome_explored scores 1.0 once every plot of the forest is out of the fog (select each plot, then tap again or press F). The 'orbit' gate is recorded by the first meaningful click-drag on the 3D graph (QuantumField3D) — or, after QuestManager.ORBIT_GRACE_SEC with the field attended, by the lesson itself, so a keyboard-only player is never stuck. The .batch_strike. gate is recorded by one Mass Strike (Shift+R over two or more marked plots); the .batch_gather. gate is recorded by one Mass Gather (Shift+Q) after it. Mass Attend (Shift+F) is not taught here. The Mass Gather lets the probes go and returns the forest to fog, so biome_explored may end false at completion.",
    ("reap_season", "math_note"): "Fires on 1 recorded reap gate — a structural count over the durable gate ledger (survives save/load; a refused reap does not count). Reap only has material when attended plots are still in play (a gathered plot left the season). Reap costs follow the sequence 1,1,2,3,5,8,…🍼; the entanglement step paid your first.",
}
# {json_pointer: after} for named runtime values.
RUNTIME_EDITS: dict = {"/guide/walks/lesson:contracts": ["deliver_to"]}

# Runtime keys the regroup owns. The unlock tables are compared by lesson below.
REGROUPED = ("arcs", "beat_arcs", "lesson_arcs", "verb_unlocks", "menu_steps")


def _load(folder: Path, name: str):
    return json.loads((folder / f"{name}.json").read_text(encoding="utf-8"))


def _pair(name: str):
    return _load(BEFORE, name), _load(DATA, name)


def _lessons(tutorial: dict) -> dict:
    out = {s["tutorial_teaches"]: s for s in tutorial["steps"]}
    assert len(out) == len(tutorial["steps"]), "two lessons teach the same thing"
    return out


def _lesson_at(tutorial: dict, step: int) -> str:
    by_step = {int(s["tutorial_step"]): s["tutorial_teaches"] for s in tutorial["steps"]}
    assert len(by_step) == len(tutorial["steps"]), "two lessons share a step number"
    if step == max(by_step) + 1:
        return "after_tutorial"
    assert step in by_step, f"no lesson at step {step}"
    return by_step[step]


def _fields_equal(where: str, before: dict, now: dict, pins: dict, key: str, skip=()):
    """Field by field, so a failure names the field. `pins` is one of the tables."""
    pinned = {field for k, field in pins if k == key}
    names = (set(before) | set(now)) - set(skip)
    assert pinned <= names, f"{where}: pinned fields that do not exist: {sorted(pinned - names)}"
    for field in sorted(names):
        if (key, field) in pins:
            assert now.get(field) == pins[(key, field)], f"{where}.{field} is not the pinned text"
        else:
            assert field in before, f"{where}.{field} is new"
            assert field in now, f"{where}.{field} is gone"
            assert now[field] == before[field], f"{where}.{field} moved"


def test_no_flag_field_moved():
    before, now = _pair("story_flags")
    ids = [f["id"] for f in before]
    assert [f["id"] for f in now] == ids
    assert {b for b, _ in FLAG_TEXT} <= set(ids), "a pinned beat that does not exist"
    for old, new in zip(before, now):
        bid = old["id"]
        new = {k: v for k, v in new.items() if k != "hat"}
        _fields_equal(bid, old, new, {}, bid, skip=("arc_quest",))
        old_q, new_q = old["arc_quest"], new["arc_quest"]
        if old_q is None:
            assert new_q is None, f"{bid} gained a quest"
            assert bid not in {b for b, _ in FLAG_TEXT}, f"{bid} has no quest to pin"
            continue
        assert new_q is not None, f"{bid} lost its quest"
        new_q = {k: v for k, v in new_q.items() if k != "hat"}
        _fields_equal(f"{bid}.arc_quest", old_q, new_q, FLAG_TEXT, bid)


def test_no_lesson_rule_moved():
    before, now = (_lessons(t) for t in _pair("tutorial_arc"))
    assert set(now) == set(before)
    assert {t for t, _ in LESSON_TEXT} <= set(before), "a pinned lesson that does not exist"
    for teaches, old in before.items():
        new = now[teaches]
        # `signed` retired: every lesson signs itself.
        skip = ["tutorial_step", "signed", "hat"]
        # The contracts lesson moves to the place its arc sits on, and nowhere else.
        if teaches == "contracts" and new.get("biome") == "Village" and old["biome"] == "TheDemos":
            skip.append("biome")
        assert "signed" not in new, f"{teaches} is still signed by hand"
        _fields_equal(teaches, old, new, LESSON_TEXT, teaches, skip=skip)


def test_every_verb_lock_keeps_its_lesson():
    old_t, new_t = _pair("tutorial_arc")
    old_r, new_r = _pair("campaign_runtime")
    old_v, new_v = old_r["verb_unlocks"], new_r["verb_unlocks"]
    assert set(new_v) == set(old_v)
    for action, old in old_v.items():
        new = new_v[action]
        assert set(new) == set(old), f"{action}: the kind of lock changed"
        if old.get("step") == 0:
            # Live from the first lesson, whichever lesson is first.
            assert new["step"] == 0, f"{action} left the first lesson"
        elif "step" in old:
            assert _lesson_at(new_t, new["step"]) == _lesson_at(old_t, old["step"]), \
                f"{action} waits on another lesson"
        assert new.get("flags") == old.get("flags"), f"{action}: flags moved"
    old_m, new_m = old_r["menu_steps"], new_r["menu_steps"]
    assert set(new_m) == set(old_m)
    for menu, step in old_m.items():
        assert _lesson_at(new_t, new_m[menu]) == _lesson_at(old_t, step), \
            f"menu {menu} waits on another lesson"


def _apply(doc: dict, pointer: str, value) -> None:
    """Set the existing value a JSON pointer names."""
    *parents, last = [p.replace("~1", "/").replace("~0", "~") for p in pointer.split("/")[1:]]
    for part in parents:
        doc = doc[int(part)] if isinstance(doc, list) else doc[part]
    if isinstance(doc, list):
        last = int(last)
    else:
        assert last in doc, f"{pointer} names nothing in the fixture"
    doc[last] = value


def test_runtime_moved_only_in_arcs():
    before, now = _pair("campaign_runtime")
    expected = copy.deepcopy(before)
    for pointer, value in RUNTIME_EDITS.items():
        _apply(expected, pointer, value)
    expected = {k: v for k, v in expected.items() if k not in REGROUPED}
    now = {k: v for k, v in now.items() if k not in REGROUPED}
    assert set(now) == set(expected)
    for key in expected:
        assert now[key] == expected[key], f"campaign_runtime.{key} moved"


def test_postgame_regroup_moves_no_beat():
    # The post-game arcs are grouped as main grouped them (test_campaign_arcs
    # pins the groups). Against the one-arc-per-beat fixture no beat is gained,
    # lost or doubled, none changes campaign or act, and none changes order
    # inside an arc.
    before, now = _pair("campaign_runtime")
    old = [a for a in before["arcs"] if a["campaign"] != "demos"]
    new = {a["id"]: a for a in now["arcs"] if a["campaign"] != "demos"}
    assert len(old) == 27 and all(a["beats"] == [a["id"]] for a in old)
    beats = [a["id"] for a in old]
    innermost = [ch["beat"] for a in new.values() for step in a["steps"] for ch in step if "beat" in ch]
    assert sorted(innermost) == sorted(beats)
    for a in old:
        holder = new[now["beat_arcs"][a["id"]]["arc"]]
        assert (holder["campaign"], holder["act"]) == (a["campaign"], a["act"]), a["id"]
    for aid, a in new.items():
        assert a["beats"] == sorted(a["beats"], key=beats.index), aid
